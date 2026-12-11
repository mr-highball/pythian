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

unit pythian.tools.studio.vocal.master;

{$mode delphi}
{$H+}

interface

uses
  fpjson,
  pythian.audio,
  pythian.vocal.blueprint;

{ Renders TVocalScoreEvents into stereo interleaved PCM using Pythian's real
  built-in vocal-formant / guide instrument recipes ('vocal-guide-ooh',
  'vocal-guide-aah', 'electric-piano'). Returns empty array when guide='off'
  or there are no events. }
function RenderVocalGuideStem(const AEvents: TVocalScoreEvents;
  const AGuideInstrumentId: String; const ASampleRate: Integer;
  const ATotalFrames: Int64; const ASeed: Cardinal = 1): TAudioSamples;

{ Mixes AVocalStem cleanly into AMaster while applying smooth sidechain presence
  ducking (ADuckDepthDb, e.g. 2.0..3.5 dB) to AHarmStem & ALeadStem whenever the
  vocal envelope is active, plus optional subtle stereo vocal air/reverb. }
procedure MixVocalStemWithPresenceDucking(var AMaster, AHarmStem, ALeadStem: TAudioSamples;
  const AVocalStem: TAudioSamples; const AVocalGain, ADuckDepthDb, AReverbPct,
  ADeltaScale: Double; const ASampleRate: Integer);

{ Exports a completed track's canonical Vocal Track (or performed Lead fallback)
  as a compact LLM Syllable-Slot Blueprint JSON and/or Standard MIDI (.mid) file. }
function ExportStudioVocalBlueprint(const ACatalogRoot, AJobId: String;
  const AFormat: String = 'both'; const AOutputDir: String = '';
  const AIncludeChords: Boolean = True): TJSONObject;

{ Imports an external synthesized speech / singing vocal WAV onto a completed
  Studio track, applies alignment/gain/air + smooth backing presence ducking on
  Harmony & Lead, runs Pythian's real 2-pass MasterWaveStream, and publishes
  the result non-destructively into the track's masters.json manifest. }
function ImportAndMasterStudioVocalStem(const ACatalogRoot: String;
  const ABody: TJSONObject): TJSONObject;

implementation

uses
  Classes,
  DateUtils,
  Math,
  SysUtils,
  pythian.acoustic.profile,
  pythian.chord,
  pythian.instrument,
  pythian.instrument.catalog,
  pythian.instrument.recipe,
  pythian.mastering,
  pythian.midi.smf,
  pythian.music.observations,
  pythian.resample,
  pythian.synth,
  pythian.wave.read,
  pythian.wave.stream,
  pythian.tools.listen.assets,
  pythian.tools.path,
  pythian.tools.studio.jobs,
  pythian.tools.studio.mastering,
  pythian.tools.studio.sounds;

function Round2(const V: Double): Double;
begin
  if IsNan(V) or IsInfinite(V) then Exit(0.0);
  Result := Round(V * 100.0) / 100.0;
end;

function SoftSat(const X: Double): Double; inline;
begin
  if X > 0.85 then Result := 0.85 + 0.14 * Tanh((X - 0.85) / 0.14)
  else if X < -0.85 then Result := -0.85 + 0.14 * Tanh((X + 0.85) / 0.14)
  else Result := X;
end;

function FindGuideRecipe(const AGuideId: String; out ARecipe: TInstrumentRecipe): Boolean;
var
  LCatalog: TInstrumentRecipes;
  LTarget: String;
  I: Integer;
begin
  Result := False;
  LTarget := LowerCase(Trim(AGuideId));
  if (LTarget = '') or (LTarget = 'auto') then
    LTarget := 'vocal-guide-ooh';
  LCatalog := BuiltInInstrumentRecipes;
  for I := 0 to High(LCatalog) do
    if LowerCase(LCatalog[I].Id) = LTarget then
    begin
      ARecipe := LCatalog[I];
      Exit(True);
    end;
  for I := 0 to High(LCatalog) do
    if LowerCase(LCatalog[I].Id) = 'vocal-guide-ooh' then
    begin
      ARecipe := LCatalog[I];
      Exit(True);
    end;
  if Length(LCatalog) > 0 then
  begin
    ARecipe := LCatalog[0];
    Result := True;
  end;
end;

function RenderVocalGuideStem(const AEvents: TVocalScoreEvents;
  const AGuideInstrumentId: String; const ASampleRate: Integer;
  const ATotalFrames: Int64; const ASeed: Cardinal): TAudioSamples;
var
  LGuide: String;
  LRecipe: TInstrumentRecipe;
  LComp: TRecipeInstrument;
  LAllTones, LNoteTones: TFrameTones;
  LClip: TAudioClip;
  I, J, K, LOutFrames, LCopyFrames: Integer;
  LGateFrames: Int64;
begin
  Result := nil;
  LGuide := LowerCase(Trim(AGuideInstrumentId));
  if (LGuide = 'off') or (Length(AEvents) = 0) or (ATotalFrames <= 0) or (ASampleRate < 8000) then
    Exit;
  if not FindGuideRecipe(LGuide, LRecipe) then
    Exit;

  LComp := TRecipeInstrument.Create(LRecipe, ASampleRate);
  LClip := nil;
  try
    LAllTones := nil;
    for I := 0 to High(AEvents) do
    begin
      if (AEvents[I].StartFrame >= ATotalFrames) or (AEvents[I].DurationFrames <= 0) then Continue;
      LGateFrames := Max(Int64(Round(ASampleRate * 0.04)),
        Min(AEvents[I].DurationFrames, ATotalFrames - AEvents[I].StartFrame));
      { Shorten gate slightly before non-legato fresh syllables for natural articulation }
      if (not AEvents[I].IsLegato) and (LGateFrames > Round(ASampleRate * 0.09)) then
        LGateFrames := Round(LGateFrames * 0.90);
      LNoteTones := LComp.Instrument.PlanNote(
        Max(36, Min(96, AEvents[I].MidiPitch)),
        Max(24, Min(124, AEvents[I].Velocity)),
        ASampleRate,
        AEvents[I].StartFrame,
        LGateFrames,
        ASeed xor Cardinal(I * 2654435761));
      if Length(LNoteTones) > 0 then
      begin
        K := Length(LAllTones);
        SetLength(LAllTones, K + Length(LNoteTones));
        for J := 0 to High(LNoteTones) do
          LAllTones[K + J] := LNoteTones[J];
      end;
    end;

    if Length(LAllTones) = 0 then Exit;
    LClip := RenderFrameTones(LAllTones, ASampleRate, ATotalFrames);
    LOutFrames := Integer(Min(ATotalFrames, Int64(High(Integer) div 2)));
    SetLength(Result, SizeInt(LOutFrames) * 2);
    LCopyFrames := Min(LOutFrames, LClip.FrameCount);
    for I := 0 to LCopyFrames - 1 do
    begin
      Result[SizeInt(I) * 2] := Single(SoftSat(LClip.SampleAt(I, 0) * 1.15));
      if LClip.Channels >= 2 then
        Result[SizeInt(I) * 2 + 1] := Single(SoftSat(LClip.SampleAt(I, 1) * 1.15))
      else
        Result[SizeInt(I) * 2 + 1] := Result[SizeInt(I) * 2];
    end;
  finally
    LClip.Free;
    LComp.Free;
  end;
end;

procedure MixVocalStemWithPresenceDucking(var AMaster, AHarmStem, ALeadStem: TAudioSamples;
  const AVocalStem: TAudioSamples; const AVocalGain, ADuckDepthDb, AReverbPct,
  ADeltaScale: Double; const ASampleRate: Integer);
var
  LFrames, I, LDlyL, LDlyR, LPosL, LPosR: Integer;
  LBufL, LBufR: array of Double;
  LEnv, LAtk, LRel, LMinGain, LDuckG, LVoxL, LVoxR, LVoxAbs, LWetMix: Double;
  LRevL, LRevR, LOutVoxL, LOutVoxR: Double;
  LOldHL, LOldHR, LOldLL, LOldLR, LNewHL, LNewHR, LNewLL, LNewLR: Double;
  LHasHarm, LHasLead, LUseRev: Boolean;
begin
  if (Length(AMaster) < 2) or (Length(AVocalStem) < 2) then Exit;
  LFrames := Min(Length(AMaster) div 2, Length(AVocalStem) div 2);
  LHasHarm := (Length(AHarmStem) div 2) >= LFrames;
  LHasLead := (Length(ALeadStem) div 2) >= LFrames;

  LAtk := 1.0 - Exp(-1.0 / Max(1.0, ASampleRate * 0.012)); { 12 ms smooth attack }
  LRel := 1.0 - Exp(-1.0 / Max(1.0, ASampleRate * 0.160)); { 160 ms smooth release }
  LMinGain := Power(10.0, -Max(0.0, Min(8.0, ADuckDepthDb)) / 20.0);
  LWetMix := Max(0.0, Min(0.35, (AReverbPct / 100.0) * 0.28));
  LUseRev := LWetMix > 0.005;

  LDlyL := Max(64, Round(ASampleRate * 0.031)); { 31 ms stereo vocal air tap L }
  LDlyR := Max(64, Round(ASampleRate * 0.047)); { 47 ms stereo vocal air tap R }
  LPosL := 0;
  LPosR := 0;
  if LUseRev then
  begin
    SetLength(LBufL, LDlyL);
    SetLength(LBufR, LDlyR);
  end;

  LEnv := 0.0;
  for I := 0 to LFrames - 1 do
  begin
    LVoxL := Double(AVocalStem[SizeInt(I) * 2]) * AVocalGain;
    LVoxR := Double(AVocalStem[SizeInt(I) * 2 + 1]) * AVocalGain;
    LVoxAbs := Max(Abs(LVoxL), Abs(LVoxR));
    if LVoxAbs > LEnv then
      LEnv := LEnv + LAtk * (LVoxAbs - LEnv)
    else
      LEnv := LEnv + LRel * (LVoxAbs - LEnv);

    { Map active vocal envelope (threshold ~0.018..0.14) to smooth presence ducking }
    LDuckG := 1.0 - (1.0 - LMinGain) * Max(0.0, Min(1.0, (LEnv - 0.012) / 0.11));

    if LUseRev then
    begin
      LRevL := LBufL[LPosL];
      LRevR := LBufR[LPosR];
      LBufL[LPosL] := LVoxL + 0.34 * LRevR;
      LBufR[LPosR] := LVoxR + 0.34 * LRevL;
      Inc(LPosL); if LPosL >= LDlyL then LPosL := 0;
      Inc(LPosR); if LPosR >= LDlyR then LPosR := 0;
      LOutVoxL := LVoxL + LWetMix * LRevL;
      LOutVoxR := LVoxR + LWetMix * LRevR;
    end
    else
    begin
      LOutVoxL := LVoxL;
      LOutVoxR := LVoxR;
    end;

    LOldHL := 0.0; LOldHR := 0.0; LNewHL := 0.0; LNewHR := 0.0;
    if LHasHarm then
    begin
      LOldHL := AHarmStem[SizeInt(I) * 2];
      LOldHR := AHarmStem[SizeInt(I) * 2 + 1];
      LNewHL := LOldHL * LDuckG;
      LNewHR := LOldHR * LDuckG;
      AHarmStem[SizeInt(I) * 2] := Single(LNewHL);
      AHarmStem[SizeInt(I) * 2 + 1] := Single(LNewHR);
    end;

    LOldLL := 0.0; LOldLR := 0.0; LNewLL := 0.0; LNewLR := 0.0;
    if LHasLead then
    begin
      LOldLL := ALeadStem[SizeInt(I) * 2];
      LOldLR := ALeadStem[SizeInt(I) * 2 + 1];
      LNewLL := LOldLL * LDuckG;
      LNewLR := LOldLR * LDuckG;
      ALeadStem[SizeInt(I) * 2] := Single(LNewLL);
      ALeadStem[SizeInt(I) * 2 + 1] := Single(LNewLR);
    end;

    AMaster[SizeInt(I) * 2] := Single(SoftSat(
      Double(AMaster[SizeInt(I) * 2]) +
      ADeltaScale * ((LNewHL - LOldHL) + (LNewLL - LOldLL)) +
      LOutVoxL * ADeltaScale));
    AMaster[SizeInt(I) * 2 + 1] := Single(SoftSat(
      Double(AMaster[SizeInt(I) * 2 + 1]) +
      ADeltaScale * ((LNewHR - LOldHR) + (LNewLR - LOldLR)) +
      LOutVoxR * ADeltaScale));
  end;
end;

function SynthesizeFallbackVocalFromJob(const ACatalogRoot, AJobId: String;
  out AEvents: TVocalScoreEvents; out AMeta: TVocalScoreMetadata): Boolean;
var
  LJob, LRes, LSet, LDec, LCellObj, LLeadObj, LHarmObj: TJSONObject;
  LCellsArr, LTonesArr: TJSONArray;
  LDecPath: String;
  I, LBar, LStepInBar, LPitch, LVel, LPhrId, LRestRun, LActiveIdx, LFrameCount: Integer;
  LStartF, LDurF: Int64;
  LAct, LChordLbl: String;
  LHarmTones: TChordTones;
  K: Integer;
begin
  Result := False;
  AEvents := nil;
  AMeta := DefaultVocalScoreMetadata;
  LJob := ReadStudioJob(ACatalogRoot, AJobId);
  try
    if (LJob.Find('results') = nil) or (LJob.Find('results').JSONType <> jtObject) then Exit;
    LRes := LJob.Objects['results'];
    if (LRes.Find('settings') <> nil) and (LRes.Find('settings').JSONType = jtObject) then
    begin
      LSet := LRes.Objects['settings'];
      AMeta.TempoBpm := Max(40.0, Min(240.0, LSet.Get('tempo_bpm', 120.0)));
      AMeta.KeyRootPc := LSet.Get('tonic', 0);
      AMeta.KeyMode := LSet.Get('mode', 'major');
    end;
    AMeta.DurationMs := LJob.Get('duration_ms', Int64(0));
    AMeta.VocalMode := vmInclude;
    AMeta.GuideInstrument := 'fallback-lead';

    LDecPath := StudioJobDirectory(ACatalogRoot, AJobId) + PathDelim + 'performed-decisions.json';
    if not FileExists(NativeFilePath(LDecPath)) then
      LDecPath := StudioJobDirectory(ACatalogRoot, AJobId) + PathDelim + 'decisions.json';
    if not FileExists(NativeFilePath(LDecPath)) then Exit;

    LDec := ReadStudioJSON(LDecPath);
    try
      if (LDec.Find('cells') = nil) or (LDec.Find('cells').JSONType <> jtArray) then Exit;
      LCellsArr := LDec.Arrays['cells'];
      AMeta.TotalBars := Max(1, (LCellsArr.Count + 7) div 8);
      LStartF := 0;
      LPhrId := 0;
      LRestRun := 0;
      LActiveIdx := -1;
      for I := 0 to LCellsArr.Count - 1 do
      begin
        if LCellsArr[I].JSONType <> jtObject then Continue;
        LCellObj := LCellsArr.Objects[I];
        LFrameCount := Max(1, LCellObj.Get('frame_count', 12000));
        LDurF := LFrameCount;
        LBar := I div 8;
        LStepInBar := I mod 8;
        if (LCellObj.Find('parts') <> nil) and (LCellObj.Find('parts').JSONType = jtArray) and
           (LCellObj.Arrays['parts'].Count >= 3) then
        begin
          LChordLbl := '';
          if LCellObj.Arrays['parts'][1].JSONType = jtObject then
          begin
            LHarmObj := LCellObj.Arrays['parts'].Objects[1];
            if (LHarmObj.Find('tones') <> nil) and (LHarmObj.Find('tones').JSONType = jtArray) then
            begin
              LTonesArr := LHarmObj.Arrays['tones'];
              SetLength(LHarmTones, LTonesArr.Count);
              for K := 0 to LTonesArr.Count - 1 do
                if LTonesArr[K].JSONType = jtObject then
                begin
                  LHarmTones[K].Pitch := LTonesArr.Objects[K].Get('pitch', 60);
                  LHarmTones[K].Velocity := LTonesArr.Objects[K].Get('velocity', 80);
                end;
              if Length(LHarmTones) > 0 then
                LChordLbl := DescribeChordLabel(LHarmTones);
            end;
          end;
          if LCellObj.Arrays['parts'][2].JSONType = jtObject then
          begin
            LLeadObj := LCellObj.Arrays['parts'].Objects[2];
            LAct := LowerCase(LLeadObj.Get('action', 'rest'));
            if (LAct <> 'rest') and (LLeadObj.Find('tones') <> nil) and
               (LLeadObj.Find('tones').JSONType = jtArray) and
               (LLeadObj.Arrays['tones'].Count > 0) then
            begin
              LPitch := LLeadObj.Arrays['tones'].Objects[0].Get('pitch', 64);
              LVel := LLeadObj.Arrays['tones'].Objects[0].Get('velocity', 84);
              if (LRestRun >= 2) and (Length(AEvents) > 0) then Inc(LPhrId);
              LRestRun := 0;
              if (LAct = 'hold') and (LActiveIdx >= 0) and (AEvents[LActiveIdx].MidiPitch = LPitch) then
                Inc(AEvents[LActiveIdx].DurationFrames, LDurF)
              else
              begin
                K := Length(AEvents);
                SetLength(AEvents, K + 1);
                AEvents[K].StartFrame := LStartF;
                AEvents[K].DurationFrames := LDurF;
                AEvents[K].BarIndex := LBar;
                AEvents[K].BeatInBar := LStepInBar * 0.5;
                AEvents[K].MidiPitch := LPitch;
                AEvents[K].Velocity := LVel;
                if LStepInBar = 0 then AEvents[K].Stress := 2
                else if LStepInBar = 4 then AEvents[K].Stress := 1
                else AEvents[K].Stress := 0;
                AEvents[K].PhraseId := LPhrId;
                AEvents[K].SectionRole := 'verse';
                AEvents[K].ChordLabel := LChordLbl;
                LActiveIdx := K;
              end;
            end
            else
            begin
              Inc(LRestRun);
              LActiveIdx := -1;
            end;
          end;
        end;
        Inc(LStartF, LDurF);
      end;
      if AMeta.DurationMs <= 0 then
        AMeta.DurationMs := Round((Double(LStartF) * 1000.0) / AMeta.SampleRate);
      Result := True;
    finally
      LDec.Free;
    end;
  finally
    LJob.Free;
  end;
end;

function ExportStudioVocalBlueprint(const ACatalogRoot, AJobId: String;
  const AFormat: String; const AOutputDir: String;
  const AIncludeChords: Boolean): TJSONObject;
var
  LScorePath, LFmt, LOutDir, LJsonOutPath, LMidiOutPath, LSourceKind: String;
  LScoreObj, LBlueprint: TJSONObject;
  LEvents: TVocalScoreEvents;
  LMeta: TVocalScoreMetadata;
  LMidiBytes: TMidiBytes;
  LFs: TFileStream;
begin
  LFmt := LowerCase(Trim(AFormat));
  if LFmt = '' then LFmt := 'both';
  if (LFmt <> 'both') and (LFmt <> 'json') and (LFmt <> 'midi') then
    raise EAudio.Create('Unsupported vocal export format (choose both, json, or midi)');

  LScorePath := StudioJobDirectory(ACatalogRoot, AJobId) + PathDelim + 'vocal-score.json';
  LEvents := nil;
  LMeta := DefaultVocalScoreMetadata;
  LSourceKind := 'vocal_track';
  if FileExists(NativeFilePath(LScorePath)) then
  begin
    LScoreObj := ReadStudioJSON(LScorePath);
    try
      if not DecodeVocalScoreJSON(LScoreObj, LEvents, LMeta) then
        raise EAudio.Create('Invalid vocal-score.json artifact');
    finally
      LScoreObj.Free;
    end;
  end
  else
  begin
    LSourceKind := 'lead_fallback';
    if not SynthesizeFallbackVocalFromJob(ACatalogRoot, AJobId, LEvents, LMeta) then
      raise EAudio.Create('Track has no vocal score or performed lead decisions to export');
  end;

  LBlueprint := BuildVocalBlueprintJSON(LEvents, LMeta, AIncludeChords);
  try
    Result := TJSONObject.Create;
    try
      Result.Add('job_id', AJobId);
      Result.Add('source_kind', LSourceKind);
      Result.Add('format', LFmt);
      Result.Add('total_phrases', LBlueprint.Get('total_phrases', 0));
      Result.Add('total_syllables', LBlueprint.Get('total_syllables', 0));
      Result.Add('vocal_range', LBlueprint.Get('vocal_range', 'none'));

      LOutDir := Trim(AOutputDir);
      if (LOutDir = '') and ((LFmt = 'midi') or (LFmt = 'both')) then
        LOutDir := StudioJobDirectory(ACatalogRoot, AJobId) + PathDelim + 'vocal-exports';

      if LOutDir <> '' then
      begin
        if not ForceDirectories(NativeFilePath(LOutDir)) then
          raise EAudio.Create('Cannot create vocal export directory: ' + LOutDir);
        if (LFmt = 'json') or (LFmt = 'both') then
        begin
          LJsonOutPath := IncludeTrailingPathDelimiter(LOutDir) + AJobId + '-vocal-blueprint.json';
          ReplaceStudioJSON(LJsonOutPath, LBlueprint);
          Result.Add('blueprint_json_path', LJsonOutPath);
        end;
        if (LFmt = 'midi') or (LFmt = 'both') then
        begin
          LMidiBytes := ExportVocalBlueprintMidiBytes(LEvents, LMeta);
          LMidiOutPath := IncludeTrailingPathDelimiter(LOutDir) + AJobId + '-vocal.mid';
          LFs := TFileStream.Create(NativeFilePath(LMidiOutPath), fmCreate);
          try
            if Length(LMidiBytes) > 0 then
              LFs.WriteBuffer(LMidiBytes[0], Length(LMidiBytes));
          finally
            LFs.Free;
          end;
          Result.Add('midi_path', LMidiOutPath);
          Result.Add('midi_bytes', Length(LMidiBytes));
        end;
      end;

      if (LFmt = 'json') or (LFmt = 'both') then
        Result.Add('blueprint', LBlueprint.Clone);
    except
      Result.Free;
      raise;
    end;
  finally
    LBlueprint.Free;
  end;
end;

function ReadFullStereoWav(const AStream: TStream; out ASampleRate: Integer): TAudioSamples;
var
  LReader: TWaveFrameReader;
  LClip: TAudioClip;
  I: Integer;
begin
  Result := nil;
  ASampleRate := 48000;
  LReader := TWaveFrameReader.Create(AStream);
  try
    ASampleRate := LReader.SampleRate;
    LClip := LReader.ReadClip(0, Integer(Min(LReader.FrameCount, Int64(High(Integer) div 4))));
    try
      SetLength(Result, SizeInt(LClip.FrameCount) * 2);
      for I := 0 to LClip.FrameCount - 1 do
      begin
        Result[SizeInt(I) * 2] := LClip.SampleAt(I, 0);
        if LClip.Channels >= 2 then
          Result[SizeInt(I) * 2 + 1] := LClip.SampleAt(I, 1)
        else
          Result[SizeInt(I) * 2 + 1] := LClip.SampleAt(I, 0);
      end;
    finally
      LClip.Free;
    end;
  finally
    LReader.Free;
  end;
end;

function ImportAndMasterStudioVocalStem(const ACatalogRoot: String;
  const ABody: TJSONObject): TJSONObject;
var
  LJobId, LVoxPath, LPresetStr, LLabel, LMasterId, LHash, LManifestPath: String;
  LOffsetMs, LVoxGainDb, LDuckDb, LRevPct, LVoxGain: Double;
  LSetDefault, LUseStems: Boolean;
  LStemBufs: array[0..5] of TAudioSamples;
  LMasterBuf, LVoxAligned: TAudioSamples;
  LTargetFrames, LTargetRate, LSr, I, S, LOffsetFrames, LSrcIdx: Integer;
  LSt: TStream;
  LVoxFs: TFileStream;
  LVoxReader: TWaveFrameReader;
  LVoxRawClip, LVoxResamp: TAudioClip;
  LTempMem: TMemoryStream;
  LTempSink: TStreamAudioSink;
  LMemWavWriter: TWavePcm16Writer;
  LMemWavReader: TWaveFrameReader;
  LAssetWriter, LVoxAssetWriter: TListeningAssetWriter;
  LVoxWavWriter: TWavePcm16Writer;
  LAsset, LVoxAsset, LEntry, LMetrics, LManifest: TJSONObject;
  LSettings: TMasteringSettings;
  LPreset: TMasteringPreset;
  LRep: TMasteringReport;
  LSourceProf: TAcousticProfile;
  LNowMs: Int64;
begin
  if ABody = nil then
    raise EAudio.Create('Vocal stem import requires a JSON payload');
  LJobId := Trim(ABody.Get('job_id', ''));
  LVoxPath := Trim(ABody.Get('vocal_wav_path', ''));
  if LJobId = '' then raise EAudio.Create('job_id is required');
  if (LVoxPath = '') or (not FileExists(NativeFilePath(LVoxPath))) then
    raise EAudio.Create('vocal_wav_path does not exist: ' + LVoxPath);

  LOffsetMs := Max(-60000.0, Min(60000.0, ABody.Get('offset_ms', 0.0)));
  LVoxGainDb := Max(-24.0, Min(18.0, ABody.Get('vocal_gain_db', 0.0)));
  LDuckDb := Max(0.0, Min(8.0, Abs(ABody.Get('duck_backing_db', 2.5))));
  LRevPct := Max(0.0, Min(100.0, ABody.Get('vocal_reverb_pct', 18.0)));
  LPresetStr := LowerCase(Trim(ABody.Get('master_preset', 'transparent_glue')));
  LLabel := Trim(ABody.Get('variant_label', ''));
  LSetDefault := ABody.Get('set_default', True);
  LVoxGain := Power(10.0, LVoxGainDb / 20.0);

  { 1. Read verified instrumental backing stems (0..5) cleanly; fall back to mix (6) on marathon tracks }
  LTargetFrames := 0;
  LTargetRate := 48000;
  LUseStems := True;
  for S := 0 to 5 do LStemBufs[S] := nil;
  try
    for S := 0 to 5 do
    begin
      LSt := OpenStudioInstrumentalAudio(ACatalogRoot, LJobId, S, LHash);
      try
        LStemBufs[S] := ReadFullStereoWav(LSt, LSr);
        if S = 0 then
        begin
          LTargetRate := LSr;
          LTargetFrames := Length(LStemBufs[0]) div 2;
        end
        else
          LTargetFrames := Min(LTargetFrames, Length(LStemBufs[S]) div 2);
      finally
        LSt.Free;
      end;
    end;
  except
    LUseStems := False;
    for S := 0 to 5 do LStemBufs[S] := nil;
  end;

  if LUseStems and (LTargetFrames > 0) then
  begin
    SetLength(LMasterBuf, SizeInt(LTargetFrames) * 2);
    for I := 0 to LTargetFrames - 1 do
    begin
      LMasterBuf[SizeInt(I) * 2] := Single(
        Double(LStemBufs[0][SizeInt(I) * 2]) + Double(LStemBufs[1][SizeInt(I) * 2]) +
        Double(LStemBufs[2][SizeInt(I) * 2]) + Double(LStemBufs[3][SizeInt(I) * 2]) +
        Double(LStemBufs[4][SizeInt(I) * 2]) + Double(LStemBufs[5][SizeInt(I) * 2]));
      LMasterBuf[SizeInt(I) * 2 + 1] := Single(
        Double(LStemBufs[0][SizeInt(I) * 2 + 1]) + Double(LStemBufs[1][SizeInt(I) * 2 + 1]) +
        Double(LStemBufs[2][SizeInt(I) * 2 + 1]) + Double(LStemBufs[3][SizeInt(I) * 2 + 1]) +
        Double(LStemBufs[4][SizeInt(I) * 2 + 1]) + Double(LStemBufs[5][SizeInt(I) * 2 + 1]));
    end;
  end
  else
  begin
    LSt := OpenStudioInstrumentalAudio(ACatalogRoot, LJobId, 6, LHash);
    try
      LMasterBuf := ReadFullStereoWav(LSt, LTargetRate);
      LTargetFrames := Length(LMasterBuf) div 2;
    finally
      LSt.Free;
    end;
  end;
  if LTargetFrames <= 0 then
    raise EAudio.Create('Parent track audio is empty');

  { 2. Read and resample external synthesized speech / vocal WAV to LTargetRate stereo }
  LVoxFs := TFileStream.Create(NativeFilePath(LVoxPath), fmOpenRead or fmShareDenyWrite);
  LVoxReader := nil;
  LVoxRawClip := nil;
  LVoxResamp := nil;
  try
    LVoxReader := TWaveFrameReader.Create(LVoxFs);
    LVoxRawClip := LVoxReader.ReadClip(0, Integer(Min(LVoxReader.FrameCount, Int64(High(Integer) div 4))));
    if LVoxRawClip.SampleRate <> LTargetRate then
      LVoxResamp := ResampleClip(LVoxRawClip, LTargetRate)
    else
      LVoxResamp := TAudioClip.Create(LVoxRawClip.SampleRate, LVoxRawClip.Channels, LVoxRawClip.CopySamples);

    SetLength(LVoxAligned, SizeInt(LTargetFrames) * 2);
    LOffsetFrames := Round((LOffsetMs / 1000.0) * LTargetRate);
    for I := 0 to LTargetFrames - 1 do
    begin
      LSrcIdx := I - LOffsetFrames;
      if (LSrcIdx >= 0) and (LSrcIdx < LVoxResamp.FrameCount) then
      begin
        LVoxAligned[SizeInt(I) * 2] := LVoxResamp.SampleAt(LSrcIdx, 0);
        if LVoxResamp.Channels >= 2 then
          LVoxAligned[SizeInt(I) * 2 + 1] := LVoxResamp.SampleAt(LSrcIdx, 1)
        else
          LVoxAligned[SizeInt(I) * 2 + 1] := LVoxResamp.SampleAt(LSrcIdx, 0);
      end;
    end;
  finally
    LVoxResamp.Free;
    LVoxRawClip.Free;
    LVoxReader.Free;
    LVoxFs.Free;
  end;

  { 3. Apply smooth sidechain presence ducking on Harmony/Lead & sum imported vocal cleanly }
  if LUseStems then
    MixVocalStemWithPresenceDucking(LMasterBuf, LStemBufs[1], LStemBufs[2],
      LVoxAligned, LVoxGain, LDuckDb, LRevPct, 1.0, LTargetRate)
  else
  begin
    { Marathon master-only fallback: still duck full mix slightly (60% depth) around vocal }
    MixVocalStemWithPresenceDucking(LMasterBuf, LStemBufs[1], LStemBufs[2],
      LVoxAligned, LVoxGain, LDuckDb * 0.6, LRevPct, 1.0, LTargetRate);
  end;

  { 4. Persist imported aligned stereo Vocal WAV + run real 2-pass MasterWaveStream }
  LNowMs := DateTimeToUnix(Now, False) * 1000;
  LMasterId := 'voxmaster-' + IntToStr(LNowMs) + '-' + IntToStr(Random(9000) + 1000);
  if LLabel = '' then
    LLabel := 'Vocal Master (' + ExtractFileName(LVoxPath) + ')';

  LVoxAssetWriter := TListeningAssetWriter.Create(ACatalogRoot, LJobId + '-' + LMasterId + '-vox');
  LVoxWavWriter := nil;
  LVoxAsset := nil;
  LTempMem := TMemoryStream.Create;
  LTempSink := TStreamAudioSink.Create(LTempMem);
  LMemWavWriter := nil;
  LMemWavReader := nil;
  LAssetWriter := nil;
  LAsset := nil;
  try
    LVoxWavWriter := TWavePcm16Writer.Create(LVoxAssetWriter, LTargetRate, 2, LTargetFrames);
    LVoxWavWriter.AppendSamples(LVoxAligned);
    LVoxWavWriter.Finish;
    LVoxAsset := LVoxAssetWriter.Finish;

    LMemWavWriter := TWavePcm16Writer.Create(LTempSink, LTargetRate, 2, LTargetFrames);
    LMemWavWriter.AppendSamples(LMasterBuf);
    LMemWavWriter.Finish;
    FreeAndNil(LMemWavWriter);
    LTempMem.Position := 0;

    LMemWavReader := TWaveFrameReader.Create(LTempMem);
    LAssetWriter := TListeningAssetWriter.Create(ACatalogRoot, LJobId + '-' + LMasterId);
    if (LPresetStr = 'warm_analog') then LPreset := mpWarmAnalog
    else if (LPresetStr = 'punchy_loud') or (LPresetStr = 'punchy_modern') then LPreset := mpPunchyLoud
    else if (LPresetStr = 'open_dynamic') or (LPresetStr = 'transparent_glue') then LPreset := mpOpenDynamic
    else if (LPresetStr = 'bass_club') then LPreset := mpBassClub
    else if (LPresetStr = 'auto') then LPreset := mpAuto
    else LPreset := mpStreamingBalanced;
    LSettings := DefaultMasteringSettings(LPreset);
    LSourceProf := DefaultAcousticProfile;
    LRep := MasterWaveStream(LMemWavReader, LAssetWriter, LSettings, LSourceProf);
    LAsset := LAssetWriter.Finish;

    LEntry := TJSONObject.Create;
    try
      LEntry.Add('master_id', LMasterId);
      LEntry.Add('label', LLabel);
      LEntry.Add('preset', MasteringPresetKey(LRep.Plan.Settings.Preset));
      LEntry.Add('origin', 'vocal_stem_import_master');
      LEntry.Add('summary', 'Imported Vocal Stem (' + ExtractFileName(LVoxPath) +
        ') + ' + Format('%.1f dB backing duck + %s', [LDuckDb, LRep.Plan.SummaryText]));
      LEntry.Add('created_at_ms', LNowMs);
      LEntry.Add('storage', 'listening');
      LEntry.Add('wav_sha256', LAsset.Strings['sha256']);
      LEntry.Add('wav_bytes', LAsset.Int64s['bytes']);
      LEntry.Add('sample_rate', LAsset.Integers['sample_rate']);
      LEntry.Add('channels', LAsset.Integers['channels']);
      LEntry.Add('frame_count', LAsset.Int64s['frames']);
      LEntry.Add('imported_vocal_sha256', LVoxAsset.Strings['sha256']);
      LEntry.Add('imported_vocal_bytes', LVoxAsset.Int64s['bytes']);
      LEntry.Add('vocal_gain_db', Round2(LVoxGainDb));
      LEntry.Add('duck_backing_db', Round2(LDuckDb));
      LEntry.Add('vocal_reverb_pct', Round2(LRevPct));
      LEntry.Add('offset_ms', Round2(LOffsetMs));
      LEntry.Add('used_stem_ducking', LUseStems);
      LEntry.Add('settings', TJSONObject.Create([
        'preset', MasteringPresetKey(LRep.Plan.Settings.Preset),
        'target_lufs', Round2(LRep.Plan.Settings.TargetLufs),
        'ceiling_dbtp', Round2(LRep.Plan.Settings.CeilingDbTp)
      ]));

      LMetrics := TJSONObject.Create;
      LMetrics.Add('input_lufs', Round2(LRep.InputMetrics.IntegratedLufs));
      LMetrics.Add('output_lufs', Round2(LRep.OutputMetrics.IntegratedLufs));
      LMetrics.Add('input_true_peak_dbtp', Round2(LRep.InputMetrics.TruePeakDbTp));
      LMetrics.Add('output_true_peak_dbtp', Round2(LRep.OutputMetrics.TruePeakDbTp));
      LMetrics.Add('input_lra_lu', Round2(LRep.InputMetrics.LoudnessRangeLu));
      LMetrics.Add('output_lra_lu', Round2(LRep.OutputMetrics.LoudnessRangeLu));
      LMetrics.Add('input_crest_db', Round2(LRep.InputMetrics.CrestFactorDb));
      LMetrics.Add('output_crest_db', Round2(LRep.OutputMetrics.CrestFactorDb));
      LMetrics.Add('gain_applied_db', Round2(LRep.GainAppliedDb));
      LMetrics.Add('max_limiter_gr_db', Round2(LRep.MaxLimiterGrDb));
      LEntry.Add('metrics', LMetrics);

      LManifest := ReadStudioJobMastersManifest(ACatalogRoot, LJobId);
      try
        LManifest.Arrays['masters'].Add(LEntry.Clone);
        if LSetDefault then
          LManifest.Strings['default_master_id'] := LMasterId;
        LManifestPath := StudioJobDirectory(ACatalogRoot, LJobId) + PathDelim + 'masters.json';
        ReplaceStudioJSON(LManifestPath, LManifest);
      finally
        LManifest.Free;
      end;

      Result := TJSONObject.Create;
      Result.Add('status', 'completed');
      Result.Add('job_id', LJobId);
      Result.Add('master_id', LMasterId);
      Result.Add('set_default', LSetDefault);
      Result.Add('used_stem_ducking', LUseStems);
      Result.Add('master', LEntry.Clone);
    finally
      LEntry.Free;
    end;
  finally
    LAsset.Free;
    LAssetWriter.Free;
    LMemWavReader.Free;
    LMemWavWriter.Free;
    LTempSink.Free;
    LTempMem.Free;
    LVoxAsset.Free;
    LVoxWavWriter.Free;
    LVoxAssetWriter.Free;
  end;
end;

end.
