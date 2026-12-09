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
unit pythian.tools.studio.metrics;

{$mode delphi}
{$H+}

interface

uses
  Classes,
  fpjson;

{ Analyzes any RIFF WAVE stream directly and returns objective DSP metrics
  (peak/RMS dBFS, crest/dynamic range, clipping, silence, DC offset, stereo
  correlation/width, spectral centroid/flatness, onset rate, 5-band energy
  percentages, and diagnostic flags). Borrows AStream without freeing it. }
function AnalyzeStudioWaveStreamMetrics(const AStream: TStream;
  const AStartSec: Double = 0.0; const AEndSec: Double = 0.0;
  const APartForFlags: Integer = 6): TJSONObject;

{ Pure-Pascal Objective DSP Audio Critique Engine for AI Agents & Collaborators:
  Computes peak dBFS, RMS dBFS, crest factor, dynamic range, silence ratio,
  clipping count, stereo correlation/width, 5-band FFT spectral energy balance,
  spectral centroid, spectral flatness, onset rate, and automated diagnostic
  flags in ~15 ms with zero raw PCM bytes sent over LLM tokens! }
function AnalyzeStudioAudioMetrics(const ACatalogRoot, AJobId: String;
  const APart: Integer = 6; const AStartSec: Double = 0.0;
  const AEndSec: Double = 0.0; const AMasterId: String = ''): TJSONObject;

{ Exact cell-level + audio-level diff between two Studio revisions (A vs B). }
function CompareStudioRevisions(const ACatalogRoot, AJobIdA, AJobIdB: String): TJSONObject;

{ Exposes the complete 104-instrument built-in catalog, percussion kits, and
  curated hardware Pedalboard / Amp / Electronic FX presets in compact JSON. }
function BuildStudioInstrumentsAndRigsCatalog(const ARoleFilter: String = '';
  const AQuery: String = ''; const APhysicalOnly: Boolean = False): TJSONObject;

implementation

uses
  SysUtils,
  StrUtils,
  Math,
  pythian.audio,
  pythian.fourier,
  pythian.wave.read,
  pythian.percussion,
  pythian.instrument.recipe,
  pythian.instrument.catalog,
  pythian.phys.types,
  pythian.phys.rig,
  pythian.tone.rig,
  pythian.tools.studio.jobs,
  pythian.tools.studio.mastering,
  pythian.tools.studio.inpaint,
  pythian.tools.studio.tone;

function RoundN(const V: Double; const ADec: Integer): Double;
var
  LM: Double;
begin
  if IsNan(V) or IsInfinite(V) then Exit(0.0);
  LM := Power(10.0, ADec);
  Result := Round(V * LM) / LM;
end;

function LinToDb(const V: Double): Double;
begin
  if V <= 1E-7 then Exit(-120.0);
  Result := 20.0 * Log10(V);
end;

function AnalyzeStudioWaveStreamMetrics(const AStream: TStream;
  const AStartSec: Double; const AEndSec: Double;
  const APartForFlags: Integer): TJSONObject;
const
  CFftN = 2048;
  CBlockFrames = 8192;
var
  LReader: TWaveFrameReader;
  LRate, LCh, LRead, I, LHop, LWinCount: Integer;
  LTotalFrames, LStartF, LEndF, LRem, LPos, LFramesDone, LClipCount, LSilentFrames: Int64;
  LDurSec, LWStart, LWEnd, LPeak, LSumSq, LSumL, LSumR, LSumSqL, LSumSqR, LSumLR, LSumDiffSq, LSumSumSq: Double;
  LSampleL, LSampleR, LMono, LMid, LSide: Double;
  LRe, LIm: TFourierValues;
  LRing: array[0..CFftN - 1] of Double;
  LRingFill: Integer;
  LMag, LFreq, LSpecSum, LWeightedFreq, LLogSum, LLinSum, LFlatSum, LCentSum: Double;
  LESub, LEBass, LELowMid, LEHighMid, LEAir, LETot: Double;
  LPrevFluxE, LFlux, LOnsets: Double;
  LWinRmsList: array of Double;
  LWinRmsCount: Integer;
  LShortSq: Double;
  LShortN, LShortTarget: Integer;
  LAbsPeakDb, LRmsDb, LCrestDb, LStereoCorr, LStereoWidthPct, LSilencePct: Double;
  LCentroidHz, LFlatness01, LDynRangeDb, LOnsetRate: Double;
  LFlags: TJSONArray;
  LBands: TJSONObject;
  LClipBuf: TAudioClip;
  LSwapTmp: Double;
  P20Idx, P95Idx, J: Integer;
  procedure AnalyzeRingWindow;
  var
    K, LBin, LMaxBin: Integer;
  begin
    for K := 0 to CFftN - 1 do
    begin
      LRe[K] := LRing[K] * PeriodicHannWeight(K, CFftN);
      LIm[K] := 0.0;
    end;
    Fourier(LRe, LIm, False);

    LMaxBin := CFftN div 2;
    LSpecSum := 0.0;
    LWeightedFreq := 0.0;
    LLogSum := 0.0;
    LLinSum := 0.0;
    for LBin := 1 to LMaxBin - 1 do
    begin
      LMag := Sqrt(LRe[LBin] * LRe[LBin] + LIm[LBin] * LIm[LBin]);
      LFreq := (Double(LBin) * Double(LRate)) / Double(CFftN);
      LSpecSum := LSpecSum + LMag * LMag;
      LWeightedFreq := LWeightedFreq + LFreq * (LMag * LMag);
      LLogSum := LLogSum + Ln(Max(1E-9, LMag));
      LLinSum := LLinSum + LMag;
      if (LFreq >= 20.0) and (LFreq < 60.0) then LESub := LESub + LMag * LMag
      else if (LFreq >= 60.0) and (LFreq < 250.0) then LEBass := LEBass + LMag * LMag
      else if (LFreq >= 250.0) and (LFreq < 800.0) then LELowMid := LELowMid + LMag * LMag
      else if (LFreq >= 800.0) and (LFreq < 4000.0) then LEHighMid := LEHighMid + LMag * LMag
      else if LFreq >= 4000.0 then LEAir := LEAir + LMag * LMag;
    end;
    if LSpecSum > 1E-9 then
    begin
      LCentSum := LCentSum + (LWeightedFreq / LSpecSum);
      if LLinSum > 1E-9 then
        LFlatSum := LFlatSum + (Exp(LLogSum / (LMaxBin - 1)) / (LLinSum / (LMaxBin - 1)));
      LFlux := LSpecSum - LPrevFluxE;
      if (LPrevFluxE > 1E-7) and (LFlux > LPrevFluxE * 0.65) then
        LOnsets := LOnsets + 1.0;
      LPrevFluxE := 0.6 * LPrevFluxE + 0.4 * LSpecSum;
      Inc(LWinCount);
    end;
    LRingFill := 0;
  end;
begin
  if AStream = nil then
    raise EAudio.Create('WAVE stream is required for audio metrics analysis');
  AStream.Position := 0;
  LReader := TWaveFrameReader.Create(AStream);
  try
    LRate := Max(1, LReader.SampleRate);
    LCh := Max(1, LReader.Channels);
    LTotalFrames := LReader.FrameCount;
    LDurSec := Double(LTotalFrames) / Double(LRate);

    LWStart := Max(0.0, Min(LDurSec, AStartSec));
    if (AEndSec > LWStart) and (AEndSec <= LDurSec + 0.5) then
      LWEnd := Min(LDurSec, AEndSec)
    else
      LWEnd := LDurSec;

    LStartF := Max(Int64(0), Min(LTotalFrames, Round(LWStart * LRate)));
    LEndF := Max(LStartF, Min(LTotalFrames, Round(LWEnd * LRate)));
    LRem := LEndF - LStartF;

    LPeak := 0.0;
    LSumSq := 0.0;
    LSumL := 0.0;
    LSumR := 0.0;
    LSumSqL := 0.0;
    LSumSqR := 0.0;
    LSumLR := 0.0;
    LSumDiffSq := 0.0;
    LSumSumSq := 0.0;
    LClipCount := 0;
    LSilentFrames := 0;
    LFramesDone := 0;

    LESub := 0.0; LEBass := 0.0; LELowMid := 0.0; LEHighMid := 0.0; LEAir := 0.0;
    LCentSum := 0.0;
    LFlatSum := 0.0;
    LWinCount := 0;
    LPrevFluxE := 0.0;
    LOnsets := 0.0;
    LRingFill := 0;
    FillChar(LRing, SizeOf(LRing), 0);
    SetLength(LRe, CFftN);
    SetLength(LIm, CFftN);

    LShortTarget := Max(1, LRate div 4); { 250ms short-term windows for dynamic range }
    LShortSq := 0.0;
    LShortN := 0;
    LWinRmsList := nil;
    LWinRmsCount := 0;

    LHop := CFftN * 2; { sample spectral windows every ~85ms for fast <15ms analysis }
    LPos := LStartF;
    while LRem > 0 do
    begin
      LRead := Min(Int64(CBlockFrames), LRem);
      LClipBuf := LReader.ReadClip(LPos, LRead);
      try
        for I := 0 to LClipBuf.FrameCount - 1 do
        begin
          if LCh >= 2 then
          begin
            LSampleL := LClipBuf.SampleAt(I, 0);
            LSampleR := LClipBuf.SampleAt(I, 1);
          end
          else
          begin
            LSampleL := LClipBuf.SampleAt(I, 0);
            LSampleR := LSampleL;
          end;
          LMono := 0.5 * (LSampleL + LSampleR);
          LMid := LMono;
          LSide := 0.5 * (LSampleL - LSampleR);

          if Abs(LSampleL) > LPeak then LPeak := Abs(LSampleL);
          if Abs(LSampleR) > LPeak then LPeak := Abs(LSampleR);
          if (Abs(LSampleL) >= 0.998) or (Abs(LSampleR) >= 0.998) then Inc(LClipCount);
          if (Abs(LSampleL) < 0.001) and (Abs(LSampleR) < 0.001) then Inc(LSilentFrames);

          LSumSq := LSumSq + 0.5 * (LSampleL * LSampleL + LSampleR * LSampleR);
          LSumL := LSumL + LSampleL;
          LSumR := LSumR + LSampleR;
          LSumSqL := LSumSqL + LSampleL * LSampleL;
          LSumSqR := LSumSqR + LSampleR * LSampleR;
          LSumLR := LSumLR + LSampleL * LSampleR;
          LSumSumSq := LSumSumSq + LMid * LMid;
          LSumDiffSq := LSumDiffSq + LSide * LSide;

          LShortSq := LShortSq + LMono * LMono;
          Inc(LShortN);
          if LShortN >= LShortTarget then
          begin
            SetLength(LWinRmsList, LWinRmsCount + 1);
            LWinRmsList[LWinRmsCount] := LinToDb(Sqrt(LShortSq / LShortN));
            Inc(LWinRmsCount);
            LShortSq := 0.0;
            LShortN := 0;
          end;

          if LRingFill < CFftN then
          begin
            LRing[LRingFill] := LMono;
            Inc(LRingFill);
          end;
          Inc(LFramesDone);

          if (LRingFill >= CFftN) and ((LFramesDone mod LHop) = 0) then
            AnalyzeRingWindow;
        end;
      finally
        LClipBuf.Free;
      end;
      Inc(LPos, LRead);
      Dec(LRem, LRead);
    end;
    if (LWinCount = 0) and (LRingFill >= CFftN) then
      AnalyzeRingWindow;

    LAbsPeakDb := LinToDb(LPeak);
    if LFramesDone > 0 then
    begin
      LRmsDb := LinToDb(Sqrt(LSumSq / LFramesDone));
      LSilencePct := (Double(LSilentFrames) / Double(LFramesDone)) * 100.0;
    end
    else
    begin
      LRmsDb := -120.0;
      LSilencePct := 100.0;
    end;
    LCrestDb := Max(0.0, LAbsPeakDb - LRmsDb);
    if Sqrt(LSumSqL * LSumSqR) > 1E-12 then
      LStereoCorr := Max(-1.0, Min(1.0, LSumLR / Sqrt(LSumSqL * LSumSqR)))
    else
      LStereoCorr := 1.0;
    if (LSumSumSq + LSumDiffSq) > 1E-12 then
      LStereoWidthPct := (LSumDiffSq / (LSumSumSq + LSumDiffSq)) * 200.0
    else
      LStereoWidthPct := 0.0;

    if LWinCount > 0 then
    begin
      LCentroidHz := LCentSum / LWinCount;
      LFlatness01 := Max(0.0, Min(1.0, LFlatSum / LWinCount));
    end
    else
    begin
      LCentroidHz := 0.0;
      LFlatness01 := 0.0;
    end;
    if (LWEnd - LWStart) > 0.1 then
      LOnsetRate := LOnsets / (LWEnd - LWStart)
    else
      LOnsetRate := 0.0;

    { Dynamic range P95 - P20 over active short-term windows }
    LDynRangeDb := 0.0;
    if LWinRmsCount >= 4 then
    begin
      for I := 0 to LWinRmsCount - 2 do
        for J := I + 1 to LWinRmsCount - 1 do
          if LWinRmsList[J] < LWinRmsList[I] then
          begin
            LSwapTmp := LWinRmsList[I];
            LWinRmsList[I] := LWinRmsList[J];
            LWinRmsList[J] := LSwapTmp;
          end;
      P20Idx := Max(0, Min(LWinRmsCount - 1, Round(0.20 * (LWinRmsCount - 1))));
      P95Idx := Max(0, Min(LWinRmsCount - 1, Round(0.95 * (LWinRmsCount - 1))));
      LDynRangeDb := Max(0.0, LWinRmsList[P95Idx] - LWinRmsList[P20Idx]);
    end;

    LETot := Max(1E-12, LESub + LEBass + LELowMid + LEHighMid + LEAir);
    Result := TJSONObject.Create;
    try
      LBands := TJSONObject.Create;
      Result.Add('sample_rate', LRate);
      Result.Add('channels', LCh);
      Result.Add('duration_sec', RoundN(LDurSec, 2));
      Result.Add('window_start_sec', RoundN(LWStart, 2));
      Result.Add('window_end_sec', RoundN(LWEnd, 2));
      Result.Add('peak_dbfs', RoundN(LAbsPeakDb, 2));
      Result.Add('rms_dbfs', RoundN(LRmsDb, 2));
      Result.Add('crest_factor_db', RoundN(LCrestDb, 2));
      Result.Add('dynamic_range_db', RoundN(LDynRangeDb, 2));
      Result.Add('clipping_samples', LClipCount);
      Result.Add('silence_pct', RoundN(LSilencePct, 1));
      Result.Add('dc_offset', RoundN(IfThen(LFramesDone > 0, 0.5 * (LSumL + LSumR) / LFramesDone, 0.0), 5));
      Result.Add('stereo_correlation', RoundN(LStereoCorr, 3));
      Result.Add('stereo_width_pct', RoundN(LStereoWidthPct, 1));
      Result.Add('spectral_centroid_hz', RoundN(LCentroidHz, 1));
      Result.Add('spectral_flatness_01', RoundN(LFlatness01, 4));
      Result.Add('onset_rate_per_sec', RoundN(LOnsetRate, 2));

      LBands.Add('sub_20_60_pct', RoundN((LESub / LETot) * 100.0, 1));
      LBands.Add('bass_60_250_pct', RoundN((LEBass / LETot) * 100.0, 1));
      LBands.Add('lowmid_250_800_pct', RoundN((LELowMid / LETot) * 100.0, 1));
      LBands.Add('highmid_800_4k_pct', RoundN((LEHighMid / LETot) * 100.0, 1));
      LBands.Add('air_4k_20k_pct', RoundN((LEAir / LETot) * 100.0, 1));
      Result.Add('band_energy', LBands);

      LFlags := TJSONArray.Create;
      Result.Add('flags', LFlags);
      if LSilencePct >= 95.0 then LFlags.Add('near_silent');
      if LClipCount > 20 then LFlags.Add('clipping_detected');
      if LAbsPeakDb > -0.15 then LFlags.Add('hot_peak_near_0dbfs');
      if LStereoCorr < 0.0 then LFlags.Add('stereo_phase_cancellation');
      if ((LELowMid / LETot) > 0.50) and (LCentroidHz < 650.0) then LFlags.Add('muddy_lowmid');
      if ((LEAir / LETot) > 0.35) or (LCentroidHz > 4200.0) then LFlags.Add('bright_or_harsh_top');
      if (LFlatness01 > 0.35) and (APartForFlags < 3) then LFlags.Add('noisy_or_fizzy_spectrum');
      if LFlags.Count = 0 then LFlags.Add('healthy');
    except
      Result.Free;
      raise;
    end;
  finally
    LReader.Free;
  end;
end;

function AnalyzeStudioAudioMetrics(const ACatalogRoot, AJobId: String;
  const APart: Integer; const AStartSec, AEndSec: Double;
  const AMasterId: String): TJSONObject;
var
  LStream: TStream;
  LMetrics: TJSONObject;
  LHash, LMasterLabel, LKey: String;
  LItem: TJSONData;
begin
  LStream := nil;
  LMetrics := nil;
  LHash := '';
  LMasterLabel := '';
  if Trim(AMasterId) <> '' then
    LStream := OpenStudioMasterAudio(ACatalogRoot, AJobId, Trim(AMasterId), LHash, LMasterLabel)
  else
    LStream := OpenStudioInstrumentalAudio(ACatalogRoot, AJobId, APart, LHash);
  try
    LMetrics := AnalyzeStudioWaveStreamMetrics(LStream, AStartSec, AEndSec, APart);
    Result := TJSONObject.Create;
    try
      Result.Add('format', 'pythian.studio.audio.metrics.v1');
      Result.Add('job_id', AJobId);
      Result.Add('part', APart);
      if Trim(AMasterId) <> '' then
      begin
        Result.Add('master_id', Trim(AMasterId));
        Result.Add('master_label', LMasterLabel);
      end;
      Result.Add('wav_sha256', LHash);
      while LMetrics.Count > 0 do
      begin
        LKey := LMetrics.Names[0];
        LItem := LMetrics.Extract(0);
        Result.Add(LKey, LItem);
      end;
    except
      Result.Free;
      raise;
    end;
  finally
    LMetrics.Free;
    LStream.Free;
  end;
end;

function CompareStudioRevisions(const ACatalogRoot, AJobIdA, AJobIdB: String): TJSONObject;
const
  CParts: array[0..5] of String = ('bass', 'chords', 'lead', 'kick', 'snare', 'hat');
var
  LHistA, LHistB, LMetA, LMetB, LDelta, LPartDiffs: TJSONObject;
  LCellsA, LCellsB, LNotesA, LNotesB: TJSONArray;
  I, N, P, LTotalDiff, LPartDiff: Integer;
  LPartCounts: array[0..5] of Integer;
  LCellA, LCellB: TJSONObject;
  LKeyA, LKeyB: String;
  function CellPartSig(const ACell: TJSONObject; const APartIdx: Integer): String;
  var
    LArr: TJSONArray;
    J: Integer;
    LRow: TJSONObject;
  begin
    Result := '';
    if ACell = nil then Exit;
    if APartIdx < 3 then
    begin
      if (ACell.Find('notes') = nil) or (ACell.Find('notes').JSONType <> jtArray) then Exit;
      LArr := ACell.Arrays['notes'];
      for J := 0 to LArr.Count - 1 do
      begin
        LRow := LArr.Objects[J];
        if LRow.Get('role', -1) = APartIdx then
          Result := Result + IntToStr(LRow.Get('midi', 0)) + ':' + IntToStr(LRow.Get('act', 0)) + ';';
      end;
    end
    else
    begin
      if (ACell.Find('drums') = nil) or (ACell.Find('drums').JSONType <> jtArray) then Exit;
      LArr := ACell.Arrays['drums'];
      for J := 0 to LArr.Count - 1 do
      begin
        LRow := LArr.Objects[J];
        if LRow.Get('drum', -1) = (APartIdx - 3) then
          Result := Result + IntToStr(LRow.Get('vel', 0)) + ';';
      end;
    end;
  end;
begin
  LHistA := BuildStudioInpaintHistory(ACatalogRoot, AJobIdA);
  LHistB := nil;
  LMetA := nil;
  LMetB := nil;
  try
    LHistB := BuildStudioInpaintHistory(ACatalogRoot, AJobIdB);
    LCellsA := LHistA.Objects['score'].Arrays['cells'];
    LCellsB := LHistB.Objects['score'].Arrays['cells'];
    N := Min(LCellsA.Count, LCellsB.Count);
    LTotalDiff := 0;
    for P := 0 to 5 do LPartCounts[P] := 0;

    for I := 0 to N - 1 do
    begin
      LCellA := LCellsA.Objects[I];
      LCellB := LCellsB.Objects[I];
      LPartDiff := 0;
      for P := 0 to 5 do
      begin
        LKeyA := CellPartSig(LCellA, P);
        LKeyB := CellPartSig(LCellB, P);
        if LKeyA <> LKeyB then
        begin
          Inc(LPartCounts[P]);
          Inc(LPartDiff);
        end;
      end;
      if LPartDiff > 0 then Inc(LTotalDiff);
    end;

    LPartDiffs := TJSONObject.Create;
    for P := 0 to 5 do
      LPartDiffs.Add(CParts[P], LPartCounts[P]);

    LMetA := AnalyzeStudioAudioMetrics(ACatalogRoot, AJobIdA, 6, 0.0, 0.0, '');
    LMetB := AnalyzeStudioAudioMetrics(ACatalogRoot, AJobIdB, 6, 0.0, 0.0, '');

    LDelta := TJSONObject.Create;
    LDelta.Add('rms_db_delta', RoundN(LMetB.Floats['rms_dbfs'] - LMetA.Floats['rms_dbfs'], 2));
    LDelta.Add('peak_db_delta', RoundN(LMetB.Floats['peak_dbfs'] - LMetA.Floats['peak_dbfs'], 2));
    LDelta.Add('centroid_hz_delta', RoundN(LMetB.Floats['spectral_centroid_hz'] - LMetA.Floats['spectral_centroid_hz'], 1));
    LDelta.Add('wav_identical', LMetA.Get('wav_sha256', '') = LMetB.Get('wav_sha256', ''));

    Result := TJSONObject.Create;
    Result.Add('format', 'pythian.studio.inpaint.compare.v1');
    Result.Add('job_a', AJobIdA);
    Result.Add('job_b', AJobIdB);
    Result.Add('compared_cells', N);
    Result.Add('changed_cells', LTotalDiff);
    Result.Add('changed_cells_by_part', LPartDiffs);
    Result.Add('audio_delta', LDelta);
    Result.Add('metrics_a', LMetA); LMetA := nil;
    Result.Add('metrics_b', LMetB); LMetB := nil;
    LNotesA := nil; LNotesB := nil;
    if (LNotesA <> nil) or (LNotesB <> nil) then ;
  finally
    LMetB.Free;
    LMetA.Free;
    LHistB.Free;
    LHistA.Free;
  end;
end;

function BuildStudioInstrumentsAndRigsCatalog(const ARoleFilter, AQuery: String;
  const APhysicalOnly: Boolean): TJSONObject;
var
  LRecipes: TInstrumentRecipes;
  LInstArr, LKitsArr, LRigArr: TJSONArray;
  LRow, LRigObj: TJSONObject;
  I, J: Integer;
  LFam: TToneRigFamily;
  LPresets: TToneRigPresets;
  LPhysKind: TPhysicalInstrumentKind;
  LHasPhys: Boolean;
  LRoleNorm, LQNorm, LHay: String;
  LPerc: TPercussionCharacter;
begin
  LRoleNorm := LowerCase(Trim(ARoleFilter));
  LQNorm := LowerCase(Trim(AQuery));
  LRecipes := BuiltInInstrumentRecipes;

  LInstArr := TJSONArray.Create;
  for I := 0 to High(LRecipes) do
  begin
    LHasPhys := TryMapRecipeIdToPhysicalKind(LRecipes[I].Id, LPhysKind);
    if APhysicalOnly and (not LHasPhys) then Continue;
    LHay := LowerCase(LRecipes[I].Id + ' ' + LRecipes[I].Caption + ' ' + LRecipes[I].Origin);
    if (LQNorm <> '') and (Pos(LQNorm, LHay) = 0) then Continue;
    if (LRoleNorm = 'bass') and (Pos('bass', LHay) = 0) and (Pos('sub', LHay) = 0) and (Pos('tuba', LHay) = 0) then Continue;
    LRow := TJSONObject.Create;
    LRow.Add('id', LRecipes[I].Id);
    LRow.Add('caption', LRecipes[I].Caption);
    LRow.Add('physical_string_capable', LHasPhys);
    LRow.Add('tone_family', ToneRigFamilyLabel(ClassifyInstrumentToneFamily(LRecipes[I].Id)));
    LInstArr.Add(LRow);
  end;

  LKitsArr := TJSONArray.Create;
  for LPerc := Low(TPercussionCharacter) to High(TPercussionCharacter) do
    LKitsArr.Add(TJSONObject.Create(['key', PercussionCharacterKey(LPerc), 'label', PercussionCharacterLabel(LPerc)]));

  LRigArr := TJSONArray.Create;
  for LFam := Low(TToneRigFamily) to High(TToneRigFamily) do
  begin
    LPresets := ToneRigPresetsForFamily(LFam);
    for J := 0 to High(LPresets) do
    begin
      if (LQNorm <> '') and
         (Pos(LQNorm, LowerCase(LPresets[J].Id + ' ' + LPresets[J].Caption + ' ' + LPresets[J].Tagline + ' ' + ToneRigFamilyLabel(LFam))) = 0) then
        Continue;
      LRigObj := TJSONObject.Create;
      LRigObj.Add('id', LPresets[J].Id);
      LRigObj.Add('caption', LPresets[J].Caption);
      LRigObj.Add('tagline', LPresets[J].Tagline);
      LRigObj.Add('family', ToneRigFamilyLabel(LFam));
      LRigObj.Add('rig', EncodeRoleToneRig(LPresets[J].Rig));
      LRigArr.Add(LRigObj);
    end;
  end;

  Result := TJSONObject.Create;
  Result.Add('format', 'pythian.studio.catalog.instruments.v1');
  Result.Add('instrument_count', LInstArr.Count);
  Result.Add('instruments', LInstArr);
  Result.Add('percussion_kits', LKitsArr);
  Result.Add('tone_rig_preset_count', LRigArr.Count);
  Result.Add('tone_rig_presets', LRigArr);
end;

end.
