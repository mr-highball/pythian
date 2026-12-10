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

{ Single-pass pure-Pascal Rendered WAV Pattern, Self-Similarity, Artifact & Ending Analyzer:
  Inspects the actual rendered PCM across uniform time bins (default 16s, <=48 bins) to return
  compact timeline curves, WAV-level chroma+spectral self-similarity & repetition diagnostics,
  detected acoustic section boundaries, chapter-seam click/pop & narrow-band beating/flutter
  scans, and a final 12-second ending decay audit in ~2-4 KB (~100-300 ms on a 600s WAV). }
function AnalyzeStudioWaveStreamPatternAudit(const AStream: TStream;
  const AWindowSec: Double = 16.0; const APartForFlags: Integer = 6;
  const AIncludeTimeline: Boolean = True): TJSONObject;

function AnalyzeStudioWavPatternAudit(const ACatalogRoot, AJobId: String;
  const APart: Integer = 6; const AMasterId: String = '';
  const AWindowSec: Double = 16.0; const AIncludeTimeline: Boolean = True): TJSONObject;

{ Compact side-by-side WAV pattern & window-by-window delta audit between two Studio renders
  (supports raw mixes, isolated stems, or mastered takes). }
function CompareStudioWavPatterns(const ACatalogRoot, AJobIdA, AJobIdB: String;
  const APart: Integer = 6; const AMasterIdA: String = '';
  const AMasterIdB: String = ''; const AWindowSec: Double = 30.0): TJSONObject;

{ [v54-MCP-01] Pure-Pascal Score & Melodic Phrasing Critic:
  Audits 100% of rendered score cells (zero 2048 cap) to measure per-part beat-anchor
  entropy (start_cell mod 8), 1-cell blip %, orphan 1-2 note phrase %, stepwise vs leap
  ratios, Lead-vs-Harmony chord-tone fit & unresolved phrase-ending %, multi-bar
  chord stagnation / hold-collapse diagnostics, extended chord share, and top worst_bars
  hotspots in ~25 ms / ~2.5 KB. }
function AnalyzeStudioScoreAudit(const ACatalogRoot, AJobId: String): TJSONObject;

{ [v56 Stage C] Perceptual Style-Fidelity Audit: compares a rendered track against its
  collapsed Layer 0 Song Archetype (or root learned_style fallback) across tempo stability,
  feel consistency, harmony extension richness, spectral/stereo balance, and percussion kit
  alignment so AI collaborators optimize for genuine musical fidelity instead of blind DSP hygiene. }
function AnalyzeStudioStyleFidelity(const ACatalogRoot, AJobId: String): TJSONObject;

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
  pythian.phys.drum.types,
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
      Result.Add('dc_offset', RoundN(IfThen(LFramesDone > 0, 0.5 * (LSumL + LSumR) / Double(Max(Int64(1), LFramesDone)), 0.0), 5));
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
          Result := Result + IntToStr(LRow.Get('midi', 0)) + ':' +
            IfThen(LRow.Get('attack', False), '1', '0') + ':' + IntToStr(LRow.Get('vel', 0)) + ';';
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
  LHistA := BuildStudioInpaintHistory(ACatalogRoot, AJobIdA, 0);
  LHistB := nil;
  LMetA := nil;
  LMetB := nil;
  try
    LHistB := BuildStudioInpaintHistory(ACatalogRoot, AJobIdB, 0);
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

function AnalyzeStudioWaveStreamPatternAudit(const AStream: TStream;
  const AWindowSec: Double; const APartForFlags: Integer;
  const AIncludeTimeline: Boolean): TJSONObject;
const
  CFftN = 2048;
  CHiFftN = 16384;
  CBlockFrames = 8192;
  CMaxBins = 48;
  CPitchNames: array[0..11] of String = (
    'C', 'C#', 'D', 'Eb', 'E', 'F', 'F#', 'G', 'Ab', 'A', 'Bb', 'B'
  );
type
  TTimeBinAcc = record
    StartSec: Double;
    EndSec: Double;
    Frames: Int64;
    ClipCount: Int64;
    SilentFrames: Int64;
    Peak: Double;
    SumSq: Double;
    SumSqL: Double;
    SumSqR: Double;
    SumLR: Double;
    ESub: Double;
    EBass: Double;
    ELowMid: Double;
    EHighMid: Double;
    EAir: Double;
    CentSum: Double;
    SpecWins: Integer;
    Onsets: Double;
    Chroma: array[0..11] of Double;
    RmsDb: Double;
    PeakDb: Double;
    CentroidHz: Double;
    BassPct: Double;
    LowMidPct: Double;
    HighMidPct: Double;
    AirPct: Double;
    StereoCorr: Double;
    OnsetRate: Double;
    DomChroma: Integer;
    Active: Boolean;
    Feat: array[0..16] of Double;
    HiCaptured: Boolean;
  end;

  TClickHit = record
    TSec: Double;
    Jump: Double;
    Ratio: Double;
  end;

  TBeatingHit = record
    TSec: Double;
    F1Hz: Double;
    F2Hz: Double;
    DeltaHz: Double;
    LevelDb: Double;
  end;

  THiPeak = record
    FreqHz: Double;
    Db: Double;
  end;

  TMidCutoffHit = record
    TSec: Double;
    FromDb: Double;
    Drop14Ms: Double;
  end;
var
  LReader: TWaveFrameReader;
  LRate, LCh, LRead, I, J, K, B, NBins, LBinIdx: Integer;
  LTotalFrames, LPos, LRem, LFrameIdx, LBinFrames, LHopFrames, LHop20Frames, LHop20AccN: Int64;
  LHop20Sq: Double;
  LEnv20Db: array of Double;
  LEnv20Count, LEnv20Cap: Integer;
  LRelDrops: array of Double;
  LRelCount, LAbruptMidCount, LDropHops, LScanI, LScanK: Integer;
  LMedianDrop14Ms, LFastestDrop14Ms, LDropMs, LLaterMaxDb, LBaseActDb: Double;
  LMidCutoffs: array of TMidCutoffHit;
  LGlobalChroma: array[0..11] of Double;
  LGlobalChNorm: Double;
  LMidObj, LMidRow: TJSONObject;
  LMidArr, LChromaArr: TJSONArray;
  LDurSec, LWinSec, LSampleL, LSampleR, LMono, LAbsMax: Double;
  LPeakAll, LSumSqAll, LSumLAll, LSumRAll, LSumSqLAll, LSumSqRAll, LSumLRAll: Double;
  LClipAll, LSilentAll, LTrailSilent: Int64;
  LPrevL, LPrevR, LPrev2L, LPrev2R, LEnv, LJump, LSecondDiff, LClickThresh: Double;
  LTiltSub, LTiltLow, LTiltMid, LTiltHiMid, LTiltAir, LTiltTot: Double;
  LTiltObj: TJSONObject;
  LLastClickFrame: Int64;
  LClickCount: Integer;
  LClicks: array of TClickHit;
  LTailSq: array[0..11] of Double;
  LTailN: array[0..11] of Int64;
  LLast250Sq: Double;
  LLast250N, LLast250Start, LTailStartFrame: Int64;
  LBins: array of TTimeBinAcc;
  LRe, LIm, LHiRe, LHiIm: TFourierValues;
  LRing: array[0..CFftN - 1] of Double;
  LRingFill: Integer;
  LHiBuf: array of Double;
  LHiFill: Integer;
  LHiCapturingBin: Integer;
  LPrevFluxE: Double;
  LBeatingPairsCount, LBeatingWindows: Integer;
  LBeatings: array of TBeatingHit;
  LClipBuf: TAudioClip;
  LNorm, LChNorm, LSpecTot, LSim, LBestSim, LSimSum, LMaxPairSim: Double;
  LBestPairA, LBestPairB, LActiveBins, LPairCount: Integer;
  LNov: array of Double;
  LNovSum, LNovSqSum, LNovMean, LNovStd, LNovThresh: Double;
  LNovCount: Integer;
  LMinRms, LMaxRms, LMinCent, LMaxCent, LCentSumAll, LCorrMin, LCorrSum: Double;
  LCorrCount, LUniqueChroma: Integer;
  LChromaSeen: array[0..11] of Boolean;
  LRunSec, LLongestStaticSec: Double;
  LFinal1sDb, LFinal250Db, LRmsAllDb, LPeakAllDb, LTailDecayDb, LSilenceTailSec: Double;
  LAbruptCutoff: Boolean;
  LEndVerdict: String;
  LSummary, LRepObj, LArtObj, LEndObj, LPairObj, LRow: TJSONObject;
  LFlags, LSecBounds, LClipWins, LClicksArr, LBeatArr, LLast12Arr, LTimeline: TJSONArray;
  LSecIdx, LChIdx, LDom: Integer;

  procedure RecordClick(const ATSec, AJump, ARatio: Double);
  var
    WIdx, M: Integer;
  begin
    Inc(LClickCount);
    if Length(LClicks) < 6 then
    begin
      WIdx := Length(LClicks);
      SetLength(LClicks, WIdx + 1);
      LClicks[WIdx].TSec := ATSec;
      LClicks[WIdx].Jump := AJump;
      LClicks[WIdx].Ratio := ARatio;
    end
    else
    begin
      WIdx := 0;
      for M := 1 to High(LClicks) do
        if LClicks[M].Jump < LClicks[WIdx].Jump then WIdx := M;
      if AJump > LClicks[WIdx].Jump then
      begin
        LClicks[WIdx].TSec := ATSec;
        LClicks[WIdx].Jump := AJump;
        LClicks[WIdx].Ratio := ARatio;
      end;
    end;
  end;

  procedure RecordBeating(const ATSec, AF1, AF2, ADelta, ALevelDb: Double);
  var
    WIdx, M: Integer;
  begin
    Inc(LBeatingPairsCount);
    if Length(LBeatings) < 5 then
    begin
      WIdx := Length(LBeatings);
      SetLength(LBeatings, WIdx + 1);
      LBeatings[WIdx].TSec := ATSec;
      LBeatings[WIdx].F1Hz := AF1;
      LBeatings[WIdx].F2Hz := AF2;
      LBeatings[WIdx].DeltaHz := ADelta;
      LBeatings[WIdx].LevelDb := ALevelDb;
    end
    else
    begin
      WIdx := 0;
      for M := 1 to High(LBeatings) do
        if LBeatings[M].LevelDb < LBeatings[WIdx].LevelDb then WIdx := M;
      if ALevelDb > LBeatings[WIdx].LevelDb then
      begin
        LBeatings[WIdx].TSec := ATSec;
        LBeatings[WIdx].F1Hz := AF1;
        LBeatings[WIdx].F2Hz := AF2;
        LBeatings[WIdx].DeltaHz := ADelta;
        LBeatings[WIdx].LevelDb := ALevelDb;
      end;
    end;
  end;

  procedure AnalyzeBinFft(const ABin: Integer);
  var
    M, LMaxBin, LPC: Integer;
    LMag, LPow, LFreq, LSumP, LWeightF, LFlux, LMidi: Double;
  begin
    if (ABin < 0) or (ABin >= NBins) then Exit;
    for M := 0 to CFftN - 1 do
    begin
      LRe[M] := LRing[M] * PeriodicHannWeight(M, CFftN);
      LIm[M] := 0.0;
    end;
    Fourier(LRe, LIm, False);

    LMaxBin := CFftN div 2;
    LSumP := 0.0;
    LWeightF := 0.0;
    for M := 1 to LMaxBin - 1 do
    begin
      LPow := LRe[M] * LRe[M] + LIm[M] * LIm[M];
      LMag := Sqrt(LPow);
      LFreq := (Double(M) * Double(LRate)) / Double(CFftN);
      LSumP := LSumP + LPow;
      LWeightF := LWeightF + LFreq * LPow;
      if (LFreq >= 20.0) and (LFreq < 60.0) then LBins[ABin].ESub := LBins[ABin].ESub + LPow
      else if (LFreq >= 60.0) and (LFreq < 250.0) then LBins[ABin].EBass := LBins[ABin].EBass + LPow
      else if (LFreq >= 250.0) and (LFreq < 800.0) then LBins[ABin].ELowMid := LBins[ABin].ELowMid + LPow
      else if (LFreq >= 800.0) and (LFreq < 4000.0) then LBins[ABin].EHighMid := LBins[ABin].EHighMid + LPow
      else if LFreq >= 4000.0 then LBins[ABin].EAir := LBins[ABin].EAir + LPow;

      { Global 5-band perceptual tilt accumulation (matches source/mix tilt audit!) }
      if (LFreq >= 20.0) and (LFreq < 120.0) then LTiltSub := LTiltSub + LPow
      else if (LFreq >= 120.0) and (LFreq < 500.0) then LTiltLow := LTiltLow + LPow
      else if (LFreq >= 500.0) and (LFreq < 2000.0) then LTiltMid := LTiltMid + LPow
      else if (LFreq >= 2000.0) and (LFreq < 6000.0) then LTiltHiMid := LTiltHiMid + LPow
      else if (LFreq >= 6000.0) and (LFreq <= 16000.0) then LTiltAir := LTiltAir + LPow;
      if (LFreq >= 20.0) and (LFreq <= 16000.0) then LTiltTot := LTiltTot + LPow;

      if (LFreq >= 65.0) and (LFreq <= 2000.0) and (LMag > 1E-7) then
      begin
        LMidi := 69.0 + 12.0 * (Ln(LFreq / 440.0) / Ln(2.0));
        LPC := ((Round(LMidi) mod 12) + 12) mod 12;
        LBins[ABin].Chroma[LPC] := LBins[ABin].Chroma[LPC] + LPow;
      end;
    end;
    if LSumP > 1E-9 then
    begin
      LBins[ABin].CentSum := LBins[ABin].CentSum + (LWeightF / LSumP);
      Inc(LBins[ABin].SpecWins);
      LFlux := LSumP - LPrevFluxE;
      if (LPrevFluxE > 1E-7) and (LFlux > LPrevFluxE * 0.65) then
        LBins[ABin].Onsets := LBins[ABin].Onsets + 1.0;
      LPrevFluxE := 0.6 * LPrevFluxE + 0.4 * LSumP;
    end;
    LRingFill := 0;
  end;

  procedure AnalyzeHiResBeating(const ATSec: Double);
  var
    M, LLoBin, LHiBin, LPeakCount, P, Q, LNeighborN: Integer;
    LMagDb: array of Double;
    LPeaks: array of THiPeak;
    LScale, LMag, LFloor, LDen, LFrac, LFreq, LDelta, LPairDb, LWinSq, LWinRmsDb, LPeakMinDb, LPairMinDb: Double;
    LFoundInWin: Boolean;
  begin
    LWinSq := 0.0;
    for M := 0 to CHiFftN - 1 do
    begin
      LWinSq := LWinSq + LHiBuf[M] * LHiBuf[M];
      LHiRe[M] := LHiBuf[M] * PeriodicHannWeight(M, CHiFftN);
      LHiIm[M] := 0.0;
    end;
    LWinRmsDb := LinToDb(Sqrt(LWinSq / Double(CHiFftN)));
    { Level-normalized thresholds: gain changes (+/-6 dB) never fabricate spurious beating pairs! }
    LPeakMinDb := Max(-54.0, LWinRmsDb - 24.0);
    LPairMinDb := Max(-52.0, LWinRmsDb - 22.0);
    Fourier(LHiRe, LHiIm, False);

    LLoBin := Max(22, Round((350.0 * Double(CHiFftN)) / Double(LRate)));
    LHiBin := Min((CHiFftN div 2) - 22, Round((4200.0 * Double(CHiFftN)) / Double(LRate)));
    if LHiBin <= LLoBin + 24 then Exit;

    LScale := 1.0 / (Double(CHiFftN) * 0.25);
    SetLength(LMagDb, (CHiFftN div 2) + 1);
    for M := LLoBin - 20 to LHiBin + 20 do
    begin
      LMag := Sqrt(LHiRe[M] * LHiRe[M] + LHiIm[M] * LHiIm[M]) * LScale;
      LMagDb[M] := LinToDb(LMag);
    end;

    LPeaks := nil;
    LPeakCount := 0;
    for M := LLoBin to LHiBin do
    begin
      if (LMagDb[M] > LPeakMinDb) and (LMagDb[M] > LMagDb[M - 1]) and (LMagDb[M] >= LMagDb[M + 1]) then
      begin
        LFloor := 0.0;
        LNeighborN := 0;
        for P := M - 20 to M - 13 do begin LFloor := LFloor + LMagDb[P]; Inc(LNeighborN); end;
        for P := M + 13 to M + 20 do begin LFloor := LFloor + LMagDb[P]; Inc(LNeighborN); end;
        LFloor := LFloor / Max(1, LNeighborN);
        if (LMagDb[M] - LFloor) >= 10.5 then
        begin
          LDen := (LMagDb[M - 1] - 2.0 * LMagDb[M] + LMagDb[M + 1]);
          if Abs(LDen) > 1E-6 then
            LFrac := Max(-0.5, Min(0.5, 0.5 * (LMagDb[M - 1] - LMagDb[M + 1]) / LDen))
          else
            LFrac := 0.0;
          LFreq := ((Double(M) + LFrac) * Double(LRate)) / Double(CHiFftN);
          SetLength(LPeaks, LPeakCount + 1);
          LPeaks[LPeakCount].FreqHz := LFreq;
          LPeaks[LPeakCount].Db := LMagDb[M];
          Inc(LPeakCount);
        end;
      end;
    end;

    LFoundInWin := False;
    for P := 0 to LPeakCount - 2 do
      for Q := P + 1 to LPeakCount - 1 do
      begin
        LDelta := LPeaks[Q].FreqHz - LPeaks[P].FreqHz;
        if LDelta > 32.0 then Break;
        { Only flag sub-semitone / microtonal beating (< 0.045 * f1) above 400 Hz
          so legitimate musical chords never false-trigger! }
        if (LPeaks[P].FreqHz >= 400.0) and (LDelta >= 8.0) and
           (LDelta <= LPeaks[P].FreqHz * 0.045) and
           (Abs(LPeaks[P].Db - LPeaks[Q].Db) <= 10.0) then
        begin
          LPairDb := Min(LPeaks[P].Db, LPeaks[Q].Db);
          if LPairDb >= LPairMinDb then
          begin
            RecordBeating(ATSec, LPeaks[P].FreqHz, LPeaks[Q].FreqHz, LDelta, LPairDb);
            LFoundInWin := True;
          end;
        end;
      end;
    if LFoundInWin then Inc(LBeatingWindows);
  end;

  function CosineSim(const A, C: TTimeBinAcc): Double;
  var
    M: Integer;
    LDot: Double;
  begin
    LDot := 0.0;
    for M := 0 to 16 do
      LDot := LDot + A.Feat[M] * C.Feat[M];
    Result := Max(0.0, Min(1.0, LDot));
  end;

begin
  if AStream = nil then
    raise EAudio.Create('WAVE stream is required for WAV pattern audit');
  AStream.Position := 0;
  LReader := TWaveFrameReader.Create(AStream);
  try
    LRate := Max(1, LReader.SampleRate);
    LCh := Max(1, LReader.Channels);
    LTotalFrames := LReader.FrameCount;
    LDurSec := Double(LTotalFrames) / Double(LRate);

    LWinSec := Max(4.0, Min(60.0, IfThen(AWindowSec > 0.0, AWindowSec, 16.0)));
    if LDurSec > 0.0 then
    begin
      if (LDurSec / LWinSec) > Double(CMaxBins) then
        LWinSec := Ceil(LDurSec / Double(CMaxBins));
      NBins := Max(1, Min(CMaxBins, Ceil(LDurSec / LWinSec)));
    end
    else
      NBins := 1;

    LBinFrames := Max(Int64(1), Round(LWinSec * Double(LRate)));
    SetLength(LBins, NBins);
    for B := 0 to NBins - 1 do
    begin
      LBins[B] := Default(TTimeBinAcc);
      LBins[B].StartSec := Double(B) * LWinSec;
      LBins[B].EndSec := Min(LDurSec, Double(B + 1) * LWinSec);
      LBins[B].DomChroma := -1;
    end;

    LPeakAll := 0.0;
    LSumSqAll := 0.0;
    LSumLAll := 0.0;
    LSumRAll := 0.0;
    LSumSqLAll := 0.0;
    LSumSqRAll := 0.0;
    LSumLRAll := 0.0;
    LClipAll := 0;
    LSilentAll := 0;
    LTrailSilent := 0;
    LPrevL := 0.0;
    LPrevR := 0.0;
    LPrev2L := 0.0;
    LPrev2R := 0.0;
    LEnv := 0.0;
    LTiltSub := 0.0; LTiltLow := 0.0; LTiltMid := 0.0; LTiltHiMid := 0.0; LTiltAir := 0.0; LTiltTot := 0.0;
    LClickThresh := IfThen(APartForFlags in [3, 4, 5], 0.68, 0.58);
    LLastClickFrame := -Int64(LRate);
    LClickCount := 0;
    LClicks := nil;
    LBeatings := nil;
    LBeatingPairsCount := 0;
    LBeatingWindows := 0;

    FillChar(LTailSq, SizeOf(LTailSq), 0);
    FillChar(LTailN, SizeOf(LTailN), 0);
    LLast250Sq := 0.0;
    LLast250N := 0;
    LLast250Start := Max(Int64(0), LTotalFrames - Int64(LRate div 4));
    LTailStartFrame := Max(Int64(0), LTotalFrames - Int64(LRate) * 12);

    SetLength(LRe, CFftN);
    SetLength(LIm, CFftN);
    SetLength(LHiRe, CHiFftN);
    SetLength(LHiIm, CHiFftN);
    SetLength(LHiBuf, CHiFftN);
    FillChar(LRing, SizeOf(LRing), 0);
    LRingFill := 0;
    LHiFill := 0;
    LHiCapturingBin := -1;
    LPrevFluxE := 0.0;
    LHopFrames := Max(Int64(CFftN), Int64(LRate div 4)); { ~250 ms spectral hop }
    LHop20Frames := Max(Int64(1), Int64(LRate div 50));  { 20 ms envelope tracker for mid-track cutoffs }
    LHop20AccN := 0;
    LHop20Sq := 0.0;
    LEnv20Cap := Max(256, Integer((LTotalFrames div LHop20Frames) + 8));
    SetLength(LEnv20Db, LEnv20Cap);
    LEnv20Count := 0;
    FillChar(LGlobalChroma, SizeOf(LGlobalChroma), 0);

    LPos := 0;
    LRem := LTotalFrames;
    LFrameIdx := 0;
    while LRem > 0 do
    begin
      LRead := Integer(Min(Int64(CBlockFrames), LRem));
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
          LAbsMax := Max(Abs(LSampleL), Abs(LSampleR));

          if LAbsMax > LPeakAll then LPeakAll := LAbsMax;
          if LAbsMax >= 0.998 then Inc(LClipAll);
          if LAbsMax < 0.001 then Inc(LSilentAll);
          if LAbsMax < 0.0018 then Inc(LTrailSilent) else LTrailSilent := 0;

          LSumSqAll := LSumSqAll + 0.5 * (LSampleL * LSampleL + LSampleR * LSampleR);
          LSumLAll := LSumLAll + LSampleL;
          LSumRAll := LSumRAll + LSampleR;
          LSumSqLAll := LSumSqLAll + LSampleL * LSampleL;
          LSumSqRAll := LSumSqRAll + LSampleR * LSampleR;
          LSumLRAll := LSumLRAll + LSampleL * LSampleR;

          { 20 ms envelope bin for mid-track phrase cutoff slope audit }
          LHop20Sq := LHop20Sq + 0.5 * (LSampleL * LSampleL + LSampleR * LSampleR);
          Inc(LHop20AccN);
          if LHop20AccN >= LHop20Frames then
          begin
            if LEnv20Count >= Length(LEnv20Db) then
              SetLength(LEnv20Db, Length(LEnv20Db) * 2);
            LEnv20Db[LEnv20Count] := LinToDb(Sqrt(LHop20Sq / Double(LHop20AccN)));
            Inc(LEnv20Count);
            LHop20Sq := 0.0;
            LHop20AccN := 0;
          end;

          { Transient-aware chapter-seam / click pop detector:
            - At frame 0, only flag a genuine DC start pop (|x[0]| > 0.35), never smooth ramps!
            - Skip 5 ms startup envelope warmup so initial downbeat attacks don't false-fire.
            - Require BOTH large 1st-order step AND sharp 2nd-order discontinuity curvature
              so legitimate acoustic drum transients pass while digital seam clicks trigger! }
          if (LFrameIdx = 0) and (LAbsMax > 0.35) then
          begin
            RecordClick(0.0, LAbsMax, LAbsMax / 0.01);
            LLastClickFrame := 0;
          end
          else if LFrameIdx >= Max(Int64(16), Int64(LRate div 200)) then
          begin
            LJump := Max(Abs(LSampleL - LPrevL), Abs(LSampleR - LPrevR));
            LSecondDiff := Max(Abs(LSampleL - 2.0 * LPrevL + LPrev2L), Abs(LSampleR - 2.0 * LPrevR + LPrev2R));
            if (LJump > LClickThresh) and (LSecondDiff > LJump * 1.15) and
               (LJump > Max(0.04, LEnv) * 9.0) and
               (LFrameIdx - LLastClickFrame >= (LRate div 20)) then
            begin
              RecordClick(Double(LFrameIdx) / Double(LRate), LJump, LJump / Max(0.01, LEnv));
              LLastClickFrame := LFrameIdx;
            end;
          end;
          LEnv := 0.996 * LEnv + 0.004 * LAbsMax;
          LPrev2L := LPrevL;
          LPrev2R := LPrevR;
          LPrevL := LSampleL;
          LPrevR := LSampleR;

          { Final 12s & 250ms ending trackers }
          if LFrameIdx >= LTailStartFrame then
          begin
            LSecIdx := Integer(Min(Int64(11), (LTotalFrames - 1 - LFrameIdx) div Int64(LRate)));
            LTailSq[LSecIdx] := LTailSq[LSecIdx] + 0.5 * (LSampleL * LSampleL + LSampleR * LSampleR);
            Inc(LTailN[LSecIdx]);
          end;
          if LFrameIdx >= LLast250Start then
          begin
            LLast250Sq := LLast250Sq + 0.5 * (LSampleL * LSampleL + LSampleR * LSampleR);
            Inc(LLast250N);
          end;

          LBinIdx := Integer(Min(Int64(NBins - 1), LFrameIdx div LBinFrames));
          Inc(LBins[LBinIdx].Frames);
          if LAbsMax > LBins[LBinIdx].Peak then LBins[LBinIdx].Peak := LAbsMax;
          if LAbsMax >= 0.998 then Inc(LBins[LBinIdx].ClipCount);
          if LAbsMax < 0.001 then Inc(LBins[LBinIdx].SilentFrames);
          LBins[LBinIdx].SumSq := LBins[LBinIdx].SumSq + 0.5 * (LSampleL * LSampleL + LSampleR * LSampleR);
          LBins[LBinIdx].SumSqL := LBins[LBinIdx].SumSqL + LSampleL * LSampleL;
          LBins[LBinIdx].SumSqR := LBins[LBinIdx].SumSqR + LSampleR * LSampleR;
          LBins[LBinIdx].SumLR := LBins[LBinIdx].SumLR + LSampleL * LSampleR;

          if LRingFill < CFftN then
          begin
            LRing[LRingFill] := LMono;
            Inc(LRingFill);
          end;
          if (LRingFill >= CFftN) and (((LFrameIdx + 1) mod LHopFrames) = 0) then
            AnalyzeBinFft(LBinIdx);

          { Capture one 8192-pt high-res FFT window near the middle of each bin }
          if (LHiCapturingBin < 0) and (not LBins[LBinIdx].HiCaptured) and
             (LBins[LBinIdx].Frames >= Max(Int64(1), (LBinFrames div 3))) then
          begin
            LHiCapturingBin := LBinIdx;
            LHiFill := 0;
          end;
          if LHiCapturingBin >= 0 then
          begin
            LHiBuf[LHiFill] := LMono;
            Inc(LHiFill);
            if LHiFill >= CHiFftN then
            begin
              LBins[LHiCapturingBin].HiCaptured := True;
              AnalyzeHiResBeating(Double(LFrameIdx - (CHiFftN div 2)) / Double(LRate));
              LHiCapturingBin := -1;
              LHiFill := 0;
            end;
          end;

          Inc(LFrameIdx);
        end;
      finally
        LClipBuf.Free;
      end;
      Inc(LPos, LRead);
      Dec(LRem, LRead);
    end;

    if LRingFill >= CFftN then
      AnalyzeBinFft(NBins - 1);

    { Finalize per-bin metrics & normalized 17-dim chroma+spectral feature vectors }
    LActiveBins := 0;
    LMinRms := 0.0;
    LMaxRms := -120.0;
    LMinCent := 1E9;
    LMaxCent := 0.0;
    LCentSumAll := 0.0;
    LCorrMin := 1.0;
    LCorrSum := 0.0;
    LCorrCount := 0;
    FillChar(LChromaSeen, SizeOf(LChromaSeen), 0);

    for B := 0 to NBins - 1 do
    begin
      if LBins[B].Frames > 0 then
      begin
        LBins[B].RmsDb := LinToDb(Sqrt(LBins[B].SumSq / Double(LBins[B].Frames)));
        LBins[B].PeakDb := LinToDb(LBins[B].Peak);
      end
      else
      begin
        LBins[B].RmsDb := -120.0;
        LBins[B].PeakDb := -120.0;
      end;
      if Sqrt(LBins[B].SumSqL * LBins[B].SumSqR) > 1E-12 then
        LBins[B].StereoCorr := Max(-1.0, Min(1.0, LBins[B].SumLR / Sqrt(LBins[B].SumSqL * LBins[B].SumSqR)))
      else
        LBins[B].StereoCorr := 1.0;

      if LBins[B].SpecWins > 0 then
        LBins[B].CentroidHz := LBins[B].CentSum / Double(LBins[B].SpecWins)
      else
        LBins[B].CentroidHz := 0.0;

      if (LBins[B].EndSec - LBins[B].StartSec) > 0.1 then
        LBins[B].OnsetRate := LBins[B].Onsets / (LBins[B].EndSec - LBins[B].StartSec)
      else
        LBins[B].OnsetRate := 0.0;

      LSpecTot := Max(1E-12, LBins[B].ESub + LBins[B].EBass + LBins[B].ELowMid + LBins[B].EHighMid + LBins[B].EAir);
      LBins[B].BassPct := (LBins[B].EBass / LSpecTot) * 100.0;
      LBins[B].LowMidPct := (LBins[B].ELowMid / LSpecTot) * 100.0;
      LBins[B].HighMidPct := (LBins[B].EHighMid / LSpecTot) * 100.0;
      LBins[B].AirPct := (LBins[B].EAir / LSpecTot) * 100.0;

      LChNorm := 0.0;
      LDom := 0;
      for K := 0 to 11 do
      begin
        LChNorm := LChNorm + LBins[B].Chroma[K] * LBins[B].Chroma[K];
        LGlobalChroma[K] := LGlobalChroma[K] + LBins[B].Chroma[K];
        if LBins[B].Chroma[K] > LBins[B].Chroma[LDom] then LDom := K;
      end;
      LChNorm := Sqrt(Max(1E-18, LChNorm));
      LBins[B].DomChroma := LDom;

      for K := 0 to 11 do
        LBins[B].Feat[K] := LBins[B].Chroma[K] / LChNorm;
      LBins[B].Feat[12] := (LBins[B].ESub / LSpecTot) * 1.2;
      LBins[B].Feat[13] := (LBins[B].EBass / LSpecTot) * 1.2;
      LBins[B].Feat[14] := (LBins[B].ELowMid / LSpecTot) * 1.2;
      LBins[B].Feat[15] := (LBins[B].EHighMid / LSpecTot) * 1.2;
      LBins[B].Feat[16] := (LBins[B].EAir / LSpecTot) * 1.2;

      LNorm := 0.0;
      for K := 0 to 16 do LNorm := LNorm + LBins[B].Feat[K] * LBins[B].Feat[K];
      LNorm := Sqrt(Max(1E-18, LNorm));
      for K := 0 to 16 do LBins[B].Feat[K] := LBins[B].Feat[K] / LNorm;

      LBins[B].Active := (LBins[B].RmsDb > -55.0) and (LBins[B].Frames > 0);
      if LBins[B].Active then
      begin
        Inc(LActiveBins);
        if LBins[B].RmsDb < LMinRms then LMinRms := LBins[B].RmsDb;
        if LBins[B].RmsDb > LMaxRms then LMaxRms := LBins[B].RmsDb;
        if LBins[B].CentroidHz < LMinCent then LMinCent := LBins[B].CentroidHz;
        if LBins[B].CentroidHz > LMaxCent then LMaxCent := LBins[B].CentroidHz;
        LCentSumAll := LCentSumAll + LBins[B].CentroidHz;
        if LBins[B].StereoCorr < LCorrMin then LCorrMin := LBins[B].StereoCorr;
        LCorrSum := LCorrSum + LBins[B].StereoCorr;
        Inc(LCorrCount);
        LChromaSeen[LDom] := True;
      end;
    end;
    if LActiveBins = 0 then
    begin
      LMinRms := -120.0; LMaxRms := -120.0;
      LMinCent := 0.0; LMaxCent := 0.0;
    end;

    LUniqueChroma := 0;
    for K := 0 to 11 do
      if LChromaSeen[K] then Inc(LUniqueChroma);

    { Self-similarity, repetition score, novelty curve, section boundaries, static run }
    LSimSum := 0.0;
    LPairCount := 0;
    LMaxPairSim := 0.0;
    LBestPairA := -1;
    LBestPairB := -1;
    for I := 0 to NBins - 1 do
    begin
      if not LBins[I].Active then Continue;
      LBestSim := -1.0;
      for J := 0 to NBins - 1 do
      begin
        if (not LBins[J].Active) or (Abs(I - J) < 2) then Continue;
        LSim := CosineSim(LBins[I], LBins[J]);
        if LSim > LBestSim then LBestSim := LSim;
        if (J > I) and (LSim > LMaxPairSim) then
        begin
          LMaxPairSim := LSim;
          LBestPairA := I;
          LBestPairB := J;
        end;
      end;
      if LBestSim >= 0.0 then
      begin
        LSimSum := LSimSum + LBestSim;
        Inc(LPairCount);
      end;
    end;

    SetLength(LNov, NBins);
    LNovSum := 0.0;
    LNovSqSum := 0.0;
    LNovCount := 0;
    LRunSec := 0.0;
    LLongestStaticSec := 0.0;
    for B := 0 to NBins - 1 do LNov[B] := 0.0;
    for B := 1 to NBins - 1 do
    begin
      if LBins[B - 1].Active and LBins[B].Active then
      begin
        LSim := CosineSim(LBins[B - 1], LBins[B]);
        LNov[B] := (1.0 - LSim) +
          Min(0.35, Abs(LBins[B].RmsDb - LBins[B - 1].RmsDb) / 12.0) +
          Min(0.25, Abs(LBins[B].CentroidHz - LBins[B - 1].CentroidHz) / 600.0);
        LNovSum := LNovSum + LNov[B];
        LNovSqSum := LNovSqSum + LNov[B] * LNov[B];
        Inc(LNovCount);

        if (LSim >= 0.96) and (Abs(LBins[B].RmsDb - LBins[B - 1].RmsDb) < 1.2) and
           (Abs(LBins[B].CentroidHz - LBins[B - 1].CentroidHz) < 80.0) then
        begin
          if LRunSec <= 0.0 then
            LRunSec := (LBins[B - 1].EndSec - LBins[B - 1].StartSec);
          LRunSec := LRunSec + (LBins[B].EndSec - LBins[B].StartSec);
          if LRunSec > LLongestStaticSec then LLongestStaticSec := LRunSec;
        end
        else
          LRunSec := 0.0;
      end
      else
        LRunSec := 0.0;
    end;
    if LNovCount > 0 then
    begin
      LNovMean := LNovSum / Double(LNovCount);
      LNovStd := Sqrt(Max(0.0, (LNovSqSum / Double(LNovCount)) - LNovMean * LNovMean));
    end
    else
    begin
      LNovMean := 0.0;
      LNovStd := 0.0;
    end;
    LNovThresh := Max(0.14, LNovMean + 0.65 * LNovStd);

    { [v54-MCP-02] Mid-track phrase-release decay slope & hard-cutoff audit }
    LRelDrops := nil;
    LRelCount := 0;
    LAbruptMidCount := 0;
    LFastestDrop14Ms := 0.0;
    LMedianDrop14Ms := 0.0;
    LMidCutoffs := nil;
    LScanI := 4;
    while LScanI <= LEnv20Count - 20 do
    begin
      if (LEnv20Db[LScanI] > -32.0) and (LEnv20Db[LScanI - 1] > -32.0) and
         (LEnv20Db[LScanI - 2] > -32.0) and (LEnv20Db[LScanI - 3] > -32.0) and
         (LEnv20Db[LScanI + 1] < LEnv20Db[LScanI] - 0.35) and
         (LEnv20Db[LScanI + 2] < LEnv20Db[LScanI] - 0.80) then
      begin
        LBaseActDb := LEnv20Db[LScanI];
        { Confirm a genuine phrase breath: either quiet at 240..360 ms (abrupt/short breath)
          or quiet at 560..720 ms (natural guitar ring-out into an open phrase rest). }
        LLaterMaxDb := -120.0;
        for LScanK := 12 to 18 do
          if LEnv20Db[LScanI + LScanK] > LLaterMaxDb then
            LLaterMaxDb := LEnv20Db[LScanI + LScanK];
        if (LLaterMaxDb > LBaseActDb - 14.0) and (LScanI + 36 < LEnv20Count) then
        begin
          LLaterMaxDb := -120.0;
          for LScanK := 28 to 36 do
            if LEnv20Db[LScanI + LScanK] > LLaterMaxDb then
              LLaterMaxDb := LEnv20Db[LScanI + LScanK];
        end;
        if LLaterMaxDb <= LBaseActDb - 14.0 then
        begin
          LDropHops := 1;
          while (LDropHops < 40) and (LScanI + LDropHops < LEnv20Count) and
                (LEnv20Db[LScanI + LDropHops] > LBaseActDb - 14.0) do
            Inc(LDropHops);
          LDropMs := Double(LDropHops) * 20.0;
          SetLength(LRelDrops, LRelCount + 1);
          LRelDrops[LRelCount] := LDropMs;
          Inc(LRelCount);
          if (LFastestDrop14Ms <= 0.0) or (LDropMs < LFastestDrop14Ms) then
            LFastestDrop14Ms := LDropMs;
          if LDropMs <= 120.0 then
          begin
            Inc(LAbruptMidCount);
            if Length(LMidCutoffs) < 5 then
            begin
              K := Length(LMidCutoffs);
              SetLength(LMidCutoffs, K + 1);
              LMidCutoffs[K].TSec := Double(LScanI) * 0.02;
              LMidCutoffs[K].FromDb := LBaseActDb;
              LMidCutoffs[K].Drop14Ms := LDropMs;
            end
            else
            begin
              K := 0;
              for J := 1 to High(LMidCutoffs) do
                if LMidCutoffs[J].Drop14Ms > LMidCutoffs[K].Drop14Ms then K := J;
              if LDropMs < LMidCutoffs[K].Drop14Ms then
              begin
                LMidCutoffs[K].TSec := Double(LScanI) * 0.02;
                LMidCutoffs[K].FromDb := LBaseActDb;
                LMidCutoffs[K].Drop14Ms := LDropMs;
              end;
            end;
          end;
          Inc(LScanI, Max(15, LDropHops + 6));
          Continue;
        end;
      end;
      Inc(LScanI);
    end;
    if LRelCount > 0 then
    begin
      for I := 0 to LRelCount - 2 do
        for J := I + 1 to LRelCount - 1 do
          if LRelDrops[J] < LRelDrops[I] then
          begin
            LDropMs := LRelDrops[I];
            LRelDrops[I] := LRelDrops[J];
            LRelDrops[J] := LDropMs;
          end;
      LMedianDrop14Ms := LRelDrops[LRelCount div 2];
    end;

    LGlobalChNorm := 0.0;
    for K := 0 to 11 do LGlobalChNorm := LGlobalChNorm + LGlobalChroma[K] * LGlobalChroma[K];
    LGlobalChNorm := Sqrt(Max(1E-18, LGlobalChNorm));
    for K := 0 to 11 do LGlobalChroma[K] := LGlobalChroma[K] / LGlobalChNorm;

    { Global levels & ending decay }
    LPeakAllDb := LinToDb(LPeakAll);
    if LTotalFrames > 0 then
      LRmsAllDb := LinToDb(Sqrt(LSumSqAll / Double(LTotalFrames)))
    else
      LRmsAllDb := -120.0;

    if LTailN[0] > 0 then
      LFinal1sDb := LinToDb(Sqrt(LTailSq[0] / Double(LTailN[0])))
    else
      LFinal1sDb := -120.0;
    if LLast250N > 0 then
      LFinal250Db := LinToDb(Sqrt(LLast250Sq / Double(LLast250N)))
    else
      LFinal250Db := -120.0;
    LTailDecayDb := Max(0.0, LRmsAllDb - LFinal1sDb);
    LSilenceTailSec := Double(LTrailSilent) / Double(LRate);
    LAbruptCutoff := (LDurSec >= 4.0) and (LSilenceTailSec < 0.15) and
      ((LFinal250Db > -24.0) or ((LRmsAllDb > -45.0) and (LFinal250Db >= LRmsAllDb - 6.0)));
    if LAbruptCutoff then LEndVerdict := 'abrupt_cutoff'
    else if LSilenceTailSec >= 4.0 then LEndVerdict := 'early_silence'
    else if LTailDecayDb >= 12.0 then LEndVerdict := 'smooth_ringout'
    else LEndVerdict := 'decisive_fade';

    Result := TJSONObject.Create;
    try
      LSummary := TJSONObject.Create;
      Result.Add('summary', LSummary);
      LSummary.Add('sample_rate', LRate);
      LSummary.Add('channels', LCh);
      LSummary.Add('duration_sec', RoundN(LDurSec, 2));
      LSummary.Add('window_sec', RoundN(LWinSec, 1));
      LSummary.Add('bin_count', NBins);
      LSummary.Add('active_bins', LActiveBins);
      LSummary.Add('peak_dbfs', RoundN(LPeakAllDb, 2));
      LSummary.Add('rms_dbfs', RoundN(LRmsAllDb, 2));
      LSummary.Add('crest_db', RoundN(Max(0.0, LPeakAllDb - LRmsAllDb), 2));
      LSummary.Add('rms_span_db', RoundN(Max(0.0, LMaxRms - LMinRms), 2));
      if LTiltTot > 1E-12 then
      begin
        LTiltObj := TJSONObject.Create;
        LTiltObj.Add('sub_20_120_db', RoundN(10.0 * Log10(Max(1E-12, LTiltSub / LTiltTot)), 1));
        LTiltObj.Add('low_120_500_db', RoundN(10.0 * Log10(Max(1E-12, LTiltLow / LTiltTot)), 1));
        LTiltObj.Add('mid_500_2k_db', RoundN(10.0 * Log10(Max(1E-12, LTiltMid / LTiltTot)), 1));
        LTiltObj.Add('himid_2k_6k_db', RoundN(10.0 * Log10(Max(1E-12, LTiltHiMid / LTiltTot)), 1));
        LTiltObj.Add('air_6k_16k_db', RoundN(10.0 * Log10(Max(1E-12, LTiltAir / LTiltTot)), 1));
        LSummary.Add('spectral_tilt_db', LTiltObj);
      end;
      LSummary.Add('centroid_mean_hz', RoundN(IfThen(LActiveBins > 0, LCentSumAll / Double(Max(1, LActiveBins)), 0.0), 1));
      LSummary.Add('centroid_span_hz', RoundN(Max(0.0, LMaxCent - LMinCent), 1));
      LSummary.Add('stereo_corr_mean', RoundN(IfThen(LCorrCount > 0, LCorrSum / Double(Max(1, LCorrCount)), 1.0), 3));
      LSummary.Add('stereo_corr_min', RoundN(LCorrMin, 3));
      LSummary.Add('silence_pct', RoundN(IfThen(LTotalFrames > 0, (Double(LSilentAll) / Double(Max(Int64(1), LTotalFrames))) * 100.0, 100.0), 1));
      LSummary.Add('dc_offset', RoundN(IfThen(LTotalFrames > 0, 0.5 * (LSumLAll + LSumRAll) / Double(Max(Int64(1), LTotalFrames)), 0.0), 5));
      LSummary.Add('unique_chroma_count', LUniqueChroma);
      LChromaArr := TJSONArray.Create;
      for K := 0 to 11 do LChromaArr.Add(RoundN(LGlobalChroma[K], 3));
      LSummary.Add('chroma_12', LChromaArr);

      LRepObj := TJSONObject.Create;
      Result.Add('repetition', LRepObj);
      LRepObj.Add('repetition_score_01', RoundN(IfThen(LPairCount > 0, LSimSum / Double(Max(1, LPairCount)), 0.0), 3));
      LRepObj.Add('novelty_mean', RoundN(LNovMean, 3));
      LRepObj.Add('longest_static_run_sec', RoundN(LLongestStaticSec, 1));
      LSecBounds := TJSONArray.Create;
      for B := 1 to NBins - 1 do
      begin
        if (LNov[B] >= LNovThresh) and
           ((B = 1) or (LNov[B] >= LNov[B - 1])) and
           ((B = NBins - 1) or (LNov[B] >= LNov[B + 1])) then
        begin
          if LSecBounds.Count < 12 then
            LSecBounds.Add(RoundN(LBins[B].StartSec, 1));
        end;
      end;
      LRepObj.Add('section_boundary_count', LSecBounds.Count);
      LRepObj.Add('section_boundaries_sec', LSecBounds);
      if (LBestPairA >= 0) and (LBestPairB >= 0) then
      begin
        LPairObj := TJSONObject.Create;
        LPairObj.Add('a_sec', RoundN(LBins[LBestPairA].StartSec, 1));
        LPairObj.Add('b_sec', RoundN(LBins[LBestPairB].StartSec, 1));
        LPairObj.Add('similarity', RoundN(LMaxPairSim, 3));
        LRepObj.Add('most_similar_pair', LPairObj);
      end;

      LArtObj := TJSONObject.Create;
      Result.Add('artifacts', LArtObj);
      LArtObj.Add('clipping_samples', LClipAll);
      LClipWins := TJSONArray.Create;
      for B := 0 to NBins - 1 do
        if (LBins[B].ClipCount > 0) and (LClipWins.Count < 12) then
          LClipWins.Add(RoundN(LBins[B].StartSec, 1));
      LArtObj.Add('clip_windows_sec', LClipWins);
      LArtObj.Add('click_count', LClickCount);
      LClicksArr := TJSONArray.Create;
      for I := 0 to High(LClicks) do
      begin
        LRow := TJSONObject.Create;
        LRow.Add('t_sec', RoundN(LClicks[I].TSec, 2));
        LRow.Add('jump', RoundN(LClicks[I].Jump, 3));
        LRow.Add('ratio', RoundN(LClicks[I].Ratio, 1));
        LClicksArr.Add(LRow);
      end;
      LArtObj.Add('worst_clicks', LClicksArr);
      LArtObj.Add('beating_pairs_count', LBeatingPairsCount);
      LArtObj.Add('beating_windows', LBeatingWindows);
      LBeatArr := TJSONArray.Create;
      for I := 0 to High(LBeatings) do
      begin
        LRow := TJSONObject.Create;
        LRow.Add('t_sec', RoundN(LBeatings[I].TSec, 2));
        LRow.Add('f1_hz', RoundN(LBeatings[I].F1Hz, 1));
        LRow.Add('f2_hz', RoundN(LBeatings[I].F2Hz, 1));
        LRow.Add('delta_hz', RoundN(LBeatings[I].DeltaHz, 1));
        LRow.Add('level_db', RoundN(LBeatings[I].LevelDb, 1));
        LBeatArr.Add(LRow);
      end;
      LArtObj.Add('worst_beating', LBeatArr);
      LMidObj := TJSONObject.Create;
      LMidObj.Add('phrase_releases_count', LRelCount);
      LMidObj.Add('abrupt_cutoff_count', LAbruptMidCount);
      LMidObj.Add('median_drop_14db_ms', RoundN(LMedianDrop14Ms, 0));
      LMidObj.Add('fastest_drop_14db_ms', RoundN(LFastestDrop14Ms, 0));
      LMidArr := TJSONArray.Create;
      for I := 0 to High(LMidCutoffs) do
      begin
        LMidRow := TJSONObject.Create;
        LMidRow.Add('t_sec', RoundN(LMidCutoffs[I].TSec, 2));
        LMidRow.Add('from_db', RoundN(LMidCutoffs[I].FromDb, 1));
        LMidRow.Add('drop_14db_ms', RoundN(LMidCutoffs[I].Drop14Ms, 0));
        LMidArr.Add(LMidRow);
      end;
      LMidObj.Add('worst_cutoffs', LMidArr);
      LArtObj.Add('midtrack_cutoffs', LMidObj);

      LEndObj := TJSONObject.Create;
      Result.Add('ending', LEndObj);
      LEndObj.Add('final_1s_rms_dbfs', RoundN(LFinal1sDb, 2));
      LEndObj.Add('final_250ms_rms_dbfs', RoundN(LFinal250Db, 2));
      LEndObj.Add('tail_decay_db', RoundN(LTailDecayDb, 2));
      LEndObj.Add('silence_tail_sec', RoundN(LSilenceTailSec, 2));
      LEndObj.Add('abrupt_cutoff', LAbruptCutoff);
      LEndObj.Add('verdict', LEndVerdict);
      LLast12Arr := TJSONArray.Create;
      for I := 11 downto 0 do
        if LTailN[I] > 0 then
          LLast12Arr.Add(RoundN(LinToDb(Sqrt(LTailSq[I] / Double(LTailN[I]))), 1));
      LEndObj.Add('last_12s_rms_db', LLast12Arr);

      LFlags := TJSONArray.Create;
      Result.Add('flags', LFlags);
      if (LTotalFrames = 0) or ((Double(LSilentAll) / Double(LTotalFrames)) >= 0.95) then
        LFlags.Add('near_silent');
      if LClipAll > 20 then LFlags.Add('clipping_detected');
      if LPeakAllDb > -0.15 then LFlags.Add('hot_peak_near_0dbfs');
      if (LCorrMin < 0.0) or ((LCorrCount > 0) and ((LCorrSum / Double(LCorrCount)) < 0.0)) then
        LFlags.Add('phase_issue');
      if LClickCount > 0 then LFlags.Add('click_or_seam_pop');
      if (LBeatingWindows >= 2) or (LBeatingPairsCount >= 4) then
        LFlags.Add('narrowband_beating');
      if LAbruptCutoff then LFlags.Add('abrupt_ending');
      if (APartForFlags in [0, 1, 2]) and (LAbruptMidCount >= 4) and
         (LMedianDrop14Ms > 0.0) and (LMedianDrop14Ms <= 125.0) then
        LFlags.Add('abrupt_midtrack_cutoffs');
      if (LActiveBins >= 6) and (LPairCount > 0) and ((LSimSum / Double(LPairCount)) >= 0.965) and
         (LLongestStaticSec >= Max(48.0, LDurSec * 0.35)) then
        LFlags.Add('high_repetition');
      if (LActiveBins >= 4) and ((LMaxRms - LMinRms) < 1.5) and (APartForFlags = 6) then
        LFlags.Add('flat_macro_dynamics');
      if (APartForFlags = 5) and (LPeakAllDb > -9.0) and
         (LActiveBins > 0) and ((LCentSumAll / Double(Max(1, LActiveBins))) > 8500.0) then
        LFlags.Add('overpowering_cymbal_peak');
      if LFlags.Count = 0 then LFlags.Add('healthy');

      if AIncludeTimeline then
      begin
        LTimeline := TJSONArray.Create;
        Result.Add('timeline', LTimeline);
        for B := 0 to NBins - 1 do
        begin
          LRow := TJSONObject.Create;
          LRow.Add('t', RoundN(LBins[B].StartSec, 1));
          LRow.Add('rms', RoundN(LBins[B].RmsDb, 1));
          LRow.Add('cent', RoundN(LBins[B].CentroidHz, 0));
          LRow.Add('bass', RoundN(LBins[B].BassPct, 1));
          LRow.Add('mid', RoundN(LBins[B].LowMidPct, 1));
          LRow.Add('hi', RoundN(LBins[B].HighMidPct, 1));
          LRow.Add('air', RoundN(LBins[B].AirPct, 1));
          LRow.Add('corr', RoundN(LBins[B].StereoCorr, 2));
          LRow.Add('onset', RoundN(LBins[B].OnsetRate, 2));
          LChIdx := LBins[B].DomChroma;
          if (LChIdx >= 0) and (LChIdx <= 11) then
            LRow.Add('dom', CPitchNames[LChIdx])
          else
            LRow.Add('dom', '-');
          LTimeline.Add(LRow);
        end;
      end;
    except
      Result.Free;
      raise;
    end;
  finally
    LReader.Free;
  end;
end;

function AnalyzeStudioWavPatternAudit(const ACatalogRoot, AJobId: String;
  const APart: Integer; const AMasterId: String;
  const AWindowSec: Double; const AIncludeTimeline: Boolean): TJSONObject;
type
  TChroma12 = array[0..11] of Double;
  procedure ComputeFastStreamChroma12(const ARefStream: TStream; out AChroma: TChroma12; out AUniq: Integer);
  const
    CN = 2048;
    CSamples = 96;
  var
    LR: TWaveFrameReader;
    LClip: TAudioClip;
    LRe, LIm: TFourierValues;
    LStep, LPos, LTotal: Int64;
    W, M, LRate, LCh, LPC, LDom, LWinCount: Integer;
    LPow, LFreq, LMidi, LNorm, LVal: Double;
    LSeen: array[0..11] of Boolean;
    LWinCh: array[0..11] of Double;
  begin
    FillChar(AChroma, SizeOf(AChroma), 0);
    FillChar(LSeen, SizeOf(LSeen), 0);
    AUniq := 0;
    ARefStream.Position := 0;
    LR := TWaveFrameReader.Create(ARefStream);
    try
      LRate := Max(1, LR.SampleRate);
      LCh := Max(1, LR.Channels);
      LTotal := LR.FrameCount;
      if LTotal < CN then Exit;
      SetLength(LRe, CN);
      SetLength(LIm, CN);
      LWinCount := Min(CSamples, Integer(LTotal div CN));
      LStep := Max(Int64(CN), (LTotal - CN) div Max(1, LWinCount));
      for W := 0 to LWinCount - 1 do
      begin
        LPos := Int64(W) * LStep;
        if LPos + CN > LTotal then Break;
        LClip := LR.ReadClip(LPos, CN);
        try
          for M := 0 to CN - 1 do
          begin
            if LCh >= 2 then
              LVal := 0.5 * (LClip.SampleAt(M, 0) + LClip.SampleAt(M, 1))
            else
              LVal := LClip.SampleAt(M, 0);
            LRe[M] := LVal * PeriodicHannWeight(M, CN);
            LIm[M] := 0.0;
          end;
        finally
          LClip.Free;
        end;
        Fourier(LRe, LIm, False);
        FillChar(LWinCh, SizeOf(LWinCh), 0);
        for M := 1 to (CN div 2) - 1 do
        begin
          LFreq := (Double(M) * Double(LRate)) / Double(CN);
          if (LFreq >= 65.0) and (LFreq <= 2000.0) then
          begin
            LPow := LRe[M] * LRe[M] + LIm[M] * LIm[M];
            if LPow > 1E-12 then
            begin
              LMidi := 69.0 + 12.0 * (Ln(LFreq / 440.0) / Ln(2.0));
              LPC := ((Round(LMidi) mod 12) + 12) mod 12;
              LWinCh[LPC] := LWinCh[LPC] + LPow;
              AChroma[LPC] := AChroma[LPC] + LPow;
            end;
          end;
        end;
        LDom := 0;
        for LPC := 1 to 11 do
          if LWinCh[LPC] > LWinCh[LDom] then LDom := LPC;
        if LWinCh[LDom] > 1E-8 then LSeen[LDom] := True;
      end;
    finally
      LR.Free;
    end;
    LNorm := 0.0;
    for LPC := 0 to 11 do
    begin
      LNorm := LNorm + AChroma[LPC] * AChroma[LPC];
      if LSeen[LPC] then Inc(AUniq);
    end;
    LNorm := Sqrt(Max(1E-18, LNorm));
    for LPC := 0 to 11 do AChroma[LPC] := AChroma[LPC] / LNorm;
  end;
var
  LStream, LRefStream: TStream;
  LAudit, LCrossObj: TJSONObject;
  LHash, LRefHash, LMasterLabel, LKey: String;
  LItem: TJSONData;
  LRefCh: TChroma12;
  LRefUniq, LStemUniq, K, LMaskedClicks, LUnexplainedClicks, LClkIdx, LOnIdx: Integer;
  LCos, LClkSec: Double;
  LStemChArr, LFlagsArr, LClicksArr, LScoreCellsArr, LCellDrums, LCellNotes: TJSONArray;
  LOnsetHist, LArtObj, LClkObj, LCellObj: TJSONObject;
  LOnsetTimes: array of Double;
  LOnsetCount: Integer;
  LAlignedOnset, LHasBassAtt: Boolean;
begin
  LStream := nil;
  LAudit := nil;
  LHash := '';
  LMasterLabel := '';
  if Trim(AMasterId) <> '' then
    LStream := OpenStudioMasterAudio(ACatalogRoot, AJobId, Trim(AMasterId), LHash, LMasterLabel)
  else
    LStream := OpenStudioInstrumentalAudio(ACatalogRoot, AJobId, APart, LHash);
  try
    LAudit := AnalyzeStudioWaveStreamPatternAudit(LStream, AWindowSec, APart, AIncludeTimeline);
    Result := TJSONObject.Create;
    try
      Result.Add('format', 'pythian.studio.wav.pattern.audit.v1');
      Result.Add('job_id', AJobId);
      Result.Add('part', APart);
      if Trim(AMasterId) <> '' then
      begin
        Result.Add('master_id', Trim(AMasterId));
        Result.Add('master_label', LMasterLabel);
      end;
      Result.Add('wav_sha256', LHash);
      while LAudit.Count > 0 do
      begin
        LKey := LAudit.Names[0];
        LItem := LAudit.Extract(0);
        Result.Add(LKey, LItem);
      end;

      { [v54-MCP-02] Fast 15ms cross-stem chroma coherence when auditing isolated melodic stems }
      if (Trim(AMasterId) = '') and (APart in [0, 1, 2]) and
         (Result.Find('summary') <> nil) and (Result.Objects['summary'].Find('chroma_12') <> nil) then
      begin
        LRefStream := nil;
        try
          LRefStream := OpenStudioInstrumentalAudio(ACatalogRoot, AJobId, 6, LRefHash);
          ComputeFastStreamChroma12(LRefStream, LRefCh, LRefUniq);
          LStemChArr := Result.Objects['summary'].Arrays['chroma_12'];
          LCos := 0.0;
          for K := 0 to Min(11, LStemChArr.Count - 1) do
            LCos := LCos + LStemChArr.Floats[K] * LRefCh[K];
          LCos := Max(0.0, Min(1.0, LCos));
          LStemUniq := Result.Objects['summary'].Get('unique_chroma_count', 0);
          LCrossObj := TJSONObject.Create;
          LCrossObj.Add('ref_part', 6);
          LCrossObj.Add('chroma_cosine_01', RoundN(LCos, 3));
          LCrossObj.Add('stem_unique_chroma', LStemUniq);
          LCrossObj.Add('ref_unique_chroma', LRefUniq);
          Result.Add('cross_stem_coherence', LCrossObj);
          if (APart = 2) and ((LCos < 0.55) or ((LStemUniq >= 10) and (LRefUniq <= 4))) then
          begin
            LFlagsArr := Result.Arrays['flags'];
            if (LFlagsArr.Count = 1) and (LFlagsArr.Strings[0] = 'healthy') then
              LFlagsArr.Delete(0);
            LFlagsArr.Add('cross_stem_harmonic_drift');
          end;
        except
          { Ignore if backing mix WAV is unavailable }
        end;
        LRefStream.Free;
      end;

      { [OBS-CW-12] Score-onset-aware click masking: classify discontinuity candidates
        within <= 14 ms of a scored drum or bass attack as aligned musical transients so
        clean mastered percussion attacks don't false-positive click_or_seam_pop! }
      if (APart in [3, 4, 5, 6]) and
         (Result.Find('artifacts') <> nil) and (Result.Find('artifacts').JSONType = jtObject) then
      begin
        LArtObj := Result.Objects['artifacts'];
        if (LArtObj.Find('clicks') <> nil) and (LArtObj.Find('clicks').JSONType = jtArray) and
           (LArtObj.Arrays['clicks'].Count > 0) then
        begin
          LClicksArr := LArtObj.Arrays['clicks'];
          LOnsetHist := nil;
          LOnsetTimes := nil;
          LOnsetCount := 0;
          try
            LOnsetHist := BuildStudioInpaintHistory(ACatalogRoot, AJobId, 0);
            if (LOnsetHist <> nil) and (LOnsetHist.Find('score') <> nil) and
               (LOnsetHist.Objects['score'].Find('cells') <> nil) and
               (LOnsetHist.Objects['score'].Find('cells').JSONType = jtArray) then
            begin
              LScoreCellsArr := LOnsetHist.Objects['score'].Arrays['cells'];
              SetLength(LOnsetTimes, LScoreCellsArr.Count);
              for K := 0 to LScoreCellsArr.Count - 1 do
              begin
                LCellObj := LScoreCellsArr.Objects[K];
                LHasBassAtt := False;
                if (LCellObj.Find('drums') <> nil) and (LCellObj.Find('drums').JSONType = jtArray) then
                begin
                  LCellDrums := LCellObj.Arrays['drums'];
                  if LCellDrums.Count > 0 then LHasBassAtt := True;
                end;
                if (not LHasBassAtt) and (LCellObj.Find('notes') <> nil) and
                   (LCellObj.Find('notes').JSONType = jtArray) then
                begin
                  LCellNotes := LCellObj.Arrays['notes'];
                  for LOnIdx := 0 to LCellNotes.Count - 1 do
                    if (LCellNotes.Objects[LOnIdx].Get('role', -1) = 0) and
                       LCellNotes.Objects[LOnIdx].Get('attack', False) then
                    begin
                      LHasBassAtt := True;
                      Break;
                    end;
                end;
                if LHasBassAtt then
                begin
                  LOnsetTimes[LOnsetCount] := LCellObj.Get('start_sec', -1.0);
                  Inc(LOnsetCount);
                end;
              end;
            end;
          except
            LOnsetCount := 0;
          end;
          LOnsetHist.Free;

          if LOnsetCount > 0 then
          begin
            LMaskedClicks := 0;
            LUnexplainedClicks := 0;
            for LClkIdx := 0 to LClicksArr.Count - 1 do
            begin
              if LClicksArr[LClkIdx].JSONType <> jtObject then Continue;
              LClkObj := LClicksArr.Objects[LClkIdx];
              LClkSec := LClkObj.Get('time_sec', -1.0);
              LAlignedOnset := False;
              for LOnIdx := 0 to LOnsetCount - 1 do
                if Abs(LOnsetTimes[LOnIdx] - LClkSec) <= 0.014 then
                begin
                  LAlignedOnset := True;
                  Break;
                end;
              LClkObj.Booleans['aligned_musical_onset'] := LAlignedOnset;
              if LAlignedOnset then Inc(LMaskedClicks) else Inc(LUnexplainedClicks);
            end;
            LArtObj.Integers['musical_onset_masked_clicks'] := LMaskedClicks;
            LArtObj.Integers['unexplained_click_count'] := LUnexplainedClicks;
            if (LUnexplainedClicks = 0) and (Result.Find('flags') <> nil) and
               (Result.Find('flags').JSONType = jtArray) then
            begin
              LFlagsArr := Result.Arrays['flags'];
              for K := LFlagsArr.Count - 1 downto 0 do
                if LFlagsArr.Strings[K] = 'click_or_seam_pop' then
                  LFlagsArr.Delete(K);
              if LFlagsArr.Count = 0 then
                LFlagsArr.Add('healthy');
            end;
          end;
        end;
      end;
    except
      Result.Free;
      raise;
    end;
  finally
    LAudit.Free;
    LStream.Free;
  end;
end;

function CompareStudioWavPatterns(const ACatalogRoot, AJobIdA, AJobIdB: String;
  const APart: Integer; const AMasterIdA, AMasterIdB: String;
  const AWindowSec: Double): TJSONObject;
var
  LA, LB, LSumA, LSumB, LRepA, LRepB, LArtA, LArtB, LDelta, LRow, LBA, LBB: TJSONObject;
  LTimA, LTimB, LWinDeltas: TJSONArray;
  I, N: Integer;
begin
  LA := nil;
  LB := nil;
  LDelta := nil;
  LWinDeltas := nil;
  try
    LA := AnalyzeStudioWavPatternAudit(ACatalogRoot, AJobIdA, APart, AMasterIdA, AWindowSec, True);
    LB := AnalyzeStudioWavPatternAudit(ACatalogRoot, AJobIdB, APart, AMasterIdB, AWindowSec, True);
    LSumA := LA.Objects['summary'];
    LSumB := LB.Objects['summary'];
    LRepA := LA.Objects['repetition'];
    LRepB := LB.Objects['repetition'];
    LArtA := LA.Objects['artifacts'];
    LArtB := LB.Objects['artifacts'];

    LDelta := TJSONObject.Create;
    LDelta.Add('wav_identical', LA.Get('wav_sha256', '') = LB.Get('wav_sha256', ''));
    LDelta.Add('duration_sec_delta', RoundN(LSumB.Floats['duration_sec'] - LSumA.Floats['duration_sec'], 2));
    LDelta.Add('rms_db_delta', RoundN(LSumB.Floats['rms_dbfs'] - LSumA.Floats['rms_dbfs'], 2));
    LDelta.Add('rms_span_delta', RoundN(LSumB.Floats['rms_span_db'] - LSumA.Floats['rms_span_db'], 2));
    LDelta.Add('centroid_hz_delta', RoundN(LSumB.Floats['centroid_mean_hz'] - LSumA.Floats['centroid_mean_hz'], 1));
    LDelta.Add('stereo_corr_delta', RoundN(LSumB.Floats['stereo_corr_mean'] - LSumA.Floats['stereo_corr_mean'], 3));
    LDelta.Add('repetition_delta', RoundN(LRepB.Floats['repetition_score_01'] - LRepA.Floats['repetition_score_01'], 3));
    LDelta.Add('static_run_sec_delta', RoundN(LRepB.Floats['longest_static_run_sec'] - LRepA.Floats['longest_static_run_sec'], 1));
    LDelta.Add('beating_pairs_delta', LArtB.Integers['beating_pairs_count'] - LArtA.Integers['beating_pairs_count']);
    LDelta.Add('click_count_delta', LArtB.Integers['click_count'] - LArtA.Integers['click_count']);

    LWinDeltas := TJSONArray.Create;
    LTimA := LA.Arrays['timeline'];
    LTimB := LB.Arrays['timeline'];
    N := Min(LTimA.Count, LTimB.Count);
    for I := 0 to N - 1 do
    begin
      LBA := LTimA.Objects[I];
      LBB := LTimB.Objects[I];
      LRow := TJSONObject.Create;
      LRow.Add('t', LBA.Floats['t']);
      LRow.Add('d_rms', RoundN(LBB.Floats['rms'] - LBA.Floats['rms'], 1));
      LRow.Add('d_cent', RoundN(LBB.Floats['cent'] - LBA.Floats['cent'], 0));
      LRow.Add('d_bass', RoundN(LBB.Floats['bass'] - LBA.Floats['bass'], 1));
      LRow.Add('d_hi', RoundN(LBB.Floats['hi'] - LBA.Floats['hi'], 1));
      LRow.Add('d_corr', RoundN(LBB.Floats['corr'] - LBA.Floats['corr'], 2));
      LWinDeltas.Add(LRow);
    end;

    Result := TJSONObject.Create;
    try
      Result.Add('format', 'pythian.studio.wav.compare.v1');
      Result.Add('job_a', AJobIdA);
      Result.Add('job_b', AJobIdB);
      Result.Add('part', APart);
      if Trim(AMasterIdA) <> '' then Result.Add('master_a', Trim(AMasterIdA));
      if Trim(AMasterIdB) <> '' then Result.Add('master_b', Trim(AMasterIdB));
      Result.Add('deltas', LDelta); LDelta := nil;
      Result.Add('summary_a', LSumA.Clone);
      Result.Add('summary_b', LSumB.Clone);
      Result.Add('repetition_a', LRepA.Clone);
      Result.Add('repetition_b', LRepB.Clone);
      Result.Add('ending_a', LA.Objects['ending'].Clone);
      Result.Add('ending_b', LB.Objects['ending'].Clone);
      Result.Add('flags_a', LA.Arrays['flags'].Clone);
      Result.Add('flags_b', LB.Arrays['flags'].Clone);
      Result.Add('window_deltas', LWinDeltas); LWinDeltas := nil;
    except
      Result.Free;
      raise;
    end;
  finally
    LWinDeltas.Free;
    LDelta.Free;
    LB.Free;
    LA.Free;
  end;
end;

function AnalyzeStudioScoreAudit(const ACatalogRoot, AJobId: String): TJSONObject;
type
  TScoreNote = record
    Midi: Integer;
    PC: Integer;
    StartCell: Integer;
    EndCell: Integer;
    BarIdx: Integer;
    BeatSlot: Integer;
    HarmMask: Word;
  end;
  TScoreNotes = array of TScoreNote;
  TBarHotspot = record
    BarIdx: Integer;
    StartSec: Double;
    Score: Double;
    Blips: Integer;
    NonChord: Integer;
    Clashes: Integer;
    BigLeaps: Integer;
  end;
const
  CRoleNames: array[0..2] of String = ('bass', 'chords', 'lead');
var
  LHist, LPartsObj, LHarmObj, LDrumsObj, LCellObj, LNoteObj, LBarObj: TJSONObject;
  LCellsArr, LNotesArr, LDrumsArr, LBarsArr, LFlags: TJSONArray;
  LNotes: array[0..2] of TScoreNotes;
  LOpenIdx: array[0..2] of Integer;
  LDrumCounts: array[0..2] of Integer;
  I, J, R, NCells, LRole, LMidi, LPC, LDIdx, LBarIdx, LBeatSlot: Integer;
  LCellStartF, LBarStartF, LBarEndF: Int64;
  LAtt: Boolean;
  LHarmMask: Word;
  LUniqueChords, LCurRun, LMaxRun, LChordChanges, LBarCount: Integer;
  LPrevChord, LCurChord, LMaxChord: String;
  LSeenChords: TStringList;
  LLeadMetrics: TJSONObject;
  LChordsNoteCount, LExtChordBars, LChordBarsChecked, LCurChordToneCnt, K2: Integer;
  LHotspots: array of TBarHotspot;
  LHotTmp: TBarHotspot;
  LWorstArr, LReasonsArr: TJSONArray;
  LWorstObj: TJSONObject;
  LBarHasExt: array of Boolean;
  LBarHasChord: array of Boolean;

  function BuildRoleMetrics(const ARoleIdx: Integer; const ANotes: TScoreNotes): TJSONObject;
  var
    K, NN, LOneCell, LCellSum, LPhrCount, LOrphanPhr, LPhrLen, LGap: Integer;
    LBeatCounts: array[0..7] of Integer;
    LStrongBeats, LIntTotal, LIntRep, LIntStep, LIntMid, LIntBig, LIntSum, LDiff: Integer;
    LChordTones, LM2Clash, LTritone, LPhrEndChord, LPhrEndUnres, LPhrEndClash: Integer;
    LUniqPC, B: Integer;
    LSeenPC: array[0..11] of Boolean;
    LBeatProb, LEnt, LMetricEnt01: Double;
    LBeatArr: TJSONArray;
    LMetObj, LContObj, LHarmFitObj: TJSONObject;
    LNote: TScoreNote;
    LIsChord, LIsM2, LIsTri: Boolean;
    procedure CheckHarm(const AN: TScoreNote; out AChord, AM2, ATri: Boolean);
    var
      P, D: Integer;
    begin
      AChord := False; AM2 := False; ATri := False;
      if AN.HarmMask = 0 then Exit;
      if (AN.HarmMask and (Word(1) shl AN.PC)) <> 0 then
      begin
        AChord := True;
        Exit;
      end;
      for P := 0 to 11 do
        if (AN.HarmMask and (Word(1) shl P)) <> 0 then
        begin
          D := ((AN.PC - P) + 12) mod 12;
          if (D = 1) or (D = 11) then AM2 := True
          else if D = 6 then ATri := True;
        end;
    end;
  begin
    NN := Length(ANotes);
    LOneCell := 0;
    LCellSum := 0;
    LPhrCount := 0;
    LOrphanPhr := 0;
    LPhrLen := 0;
    LStrongBeats := 0;
    LIntTotal := 0; LIntRep := 0; LIntStep := 0; LIntMid := 0; LIntBig := 0; LIntSum := 0;
    LChordTones := 0; LM2Clash := 0; LTritone := 0;
    LPhrEndChord := 0; LPhrEndUnres := 0; LPhrEndClash := 0;
    FillChar(LBeatCounts, SizeOf(LBeatCounts), 0);
    FillChar(LSeenPC, SizeOf(LSeenPC), 0);

    for K := 0 to NN - 1 do
    begin
      LNote := ANotes[K];
      if (LNote.EndCell - LNote.StartCell + 1) <= 1 then Inc(LOneCell);
      Inc(LCellSum, LNote.EndCell - LNote.StartCell + 1);
      Inc(LBeatCounts[LNote.BeatSlot and 7]);
      if (LNote.BeatSlot and 7) in [0, 4, 7] then Inc(LStrongBeats);
      LSeenPC[LNote.PC] := True;

      if ARoleIdx = 2 then
      begin
        CheckHarm(LNote, LIsChord, LIsM2, LIsTri);
        if LIsChord then Inc(LChordTones)
        else if LIsM2 then Inc(LM2Clash)
        else if LIsTri then Inc(LTritone);
      end;

      if K = 0 then
      begin
        LPhrCount := 1;
        LPhrLen := 1;
      end
      else
      begin
        LGap := LNote.StartCell - ANotes[K - 1].EndCell - 1;
        if LGap >= 2 then
        begin
          if LPhrLen <= 2 then Inc(LOrphanPhr);
          if ARoleIdx = 2 then
          begin
            CheckHarm(ANotes[K - 1], LIsChord, LIsM2, LIsTri);
            if LIsChord then Inc(LPhrEndChord)
            else
            begin
              Inc(LPhrEndUnres);
              if LIsM2 or LIsTri then Inc(LPhrEndClash);
            end;
          end;
          Inc(LPhrCount);
          LPhrLen := 1;
        end
        else
        begin
          Inc(LPhrLen);
          LDiff := Abs(LNote.Midi - ANotes[K - 1].Midi);
          Inc(LIntTotal);
          Inc(LIntSum, LDiff);
          if LDiff = 0 then Inc(LIntRep)
          else if LDiff <= 2 then Inc(LIntStep)
          else if LDiff <= 5 then Inc(LIntMid)
          else Inc(LIntBig);
        end;
      end;
    end;
    if NN > 0 then
    begin
      if LPhrLen <= 2 then Inc(LOrphanPhr);
      if ARoleIdx = 2 then
      begin
        CheckHarm(ANotes[NN - 1], LIsChord, LIsM2, LIsTri);
        if LIsChord then Inc(LPhrEndChord)
        else
        begin
          Inc(LPhrEndUnres);
          if LIsM2 or LIsTri then Inc(LPhrEndClash);
        end;
      end;
    end;

    LUniqPC := 0;
    for B := 0 to 11 do if LSeenPC[B] then Inc(LUniqPC);

    LEnt := 0.0;
    if NN > 0 then
      for B := 0 to 7 do
        if LBeatCounts[B] > 0 then
        begin
          LBeatProb := Double(LBeatCounts[B]) / Double(NN);
          LEnt := LEnt - LBeatProb * Ln(LBeatProb);
        end;
    LMetricEnt01 := Max(0.0, Min(1.0, LEnt / Ln(8.0)));

    Result := TJSONObject.Create;
    Result.Add('note_count', NN);
    Result.Add('one_cell_blip_count', LOneCell);
    Result.Add('one_cell_blip_pct', RoundN(IfThen(NN > 0, (Double(LOneCell) / Double(Max(1, NN))) * 100.0, 0.0), 1));
    Result.Add('mean_note_cells', RoundN(IfThen(NN > 0, Double(LCellSum) / Double(Max(1, NN)), 0.0), 2));
    Result.Add('phrase_count', LPhrCount);
    Result.Add('orphan_phrase_count', LOrphanPhr);
    Result.Add('orphan_phrase_pct', RoundN(IfThen(LPhrCount > 0, (Double(LOrphanPhr) / Double(Max(1, LPhrCount))) * 100.0, 0.0), 1));
    Result.Add('mean_phrase_notes', RoundN(IfThen(LPhrCount > 0, Double(NN) / Double(Max(1, LPhrCount)), 0.0), 2));
    Result.Add('unique_pitch_classes', LUniqPC);

    LMetObj := TJSONObject.Create;
    LBeatArr := TJSONArray.Create;
    for B := 0 to 7 do LBeatArr.Add(LBeatCounts[B]);
    LMetObj.Add('beat_mod8_counts', LBeatArr);
    LMetObj.Add('strong_beat_pct', RoundN(IfThen(NN > 0, (Double(LStrongBeats) / Double(Max(1, NN))) * 100.0, 0.0), 1));
    LMetObj.Add('metric_entropy_01', RoundN(LMetricEnt01, 3));
    Result.Add('metric_anchor', LMetObj);

    LContObj := TJSONObject.Create;
    LContObj.Add('interval_count', LIntTotal);
    LContObj.Add('repeat_pct', RoundN(IfThen(LIntTotal > 0, (Double(LIntRep) / Double(Max(1, LIntTotal))) * 100.0, 0.0), 1));
    LContObj.Add('stepwise_pct', RoundN(IfThen(LIntTotal > 0, (Double(LIntStep) / Double(Max(1, LIntTotal))) * 100.0, 0.0), 1));
    LContObj.Add('mid_interval_pct', RoundN(IfThen(LIntTotal > 0, (Double(LIntMid) / Double(Max(1, LIntTotal))) * 100.0, 0.0), 1));
    LContObj.Add('big_leap_pct', RoundN(IfThen(LIntTotal > 0, (Double(LIntBig) / Double(Max(1, LIntTotal))) * 100.0, 0.0), 1));
    LContObj.Add('mean_abs_interval_st', RoundN(IfThen(LIntTotal > 0, Double(LIntSum) / Double(Max(1, LIntTotal)), 0.0), 2));
    Result.Add('contour', LContObj);

    if ARoleIdx = 2 then
    begin
      LHarmFitObj := TJSONObject.Create;
      LHarmFitObj.Add('chord_tone_pct', RoundN(IfThen(NN > 0, (Double(LChordTones) / Double(Max(1, NN))) * 100.0, 0.0), 1));
      LHarmFitObj.Add('minor2nd_clash_pct', RoundN(IfThen(NN > 0, (Double(LM2Clash) / Double(Max(1, NN))) * 100.0, 0.0), 1));
      LHarmFitObj.Add('tritone_clash_pct', RoundN(IfThen(NN > 0, (Double(LTritone) / Double(Max(1, NN))) * 100.0, 0.0), 1));
      LHarmFitObj.Add('phrase_end_chord_tone_pct', RoundN(IfThen(LPhrCount > 0, (Double(LPhrEndChord) / Double(Max(1, LPhrCount))) * 100.0, 0.0), 1));
      LHarmFitObj.Add('unresolved_phrase_end_pct', RoundN(IfThen(LPhrCount > 0, (Double(LPhrEndUnres) / Double(Max(1, LPhrCount))) * 100.0, 0.0), 1));
      LHarmFitObj.Add('phrase_end_clash_pct', RoundN(IfThen(LPhrCount > 0, (Double(LPhrEndClash) / Double(Max(1, LPhrCount))) * 100.0, 0.0), 1));
      Result.Add('harmony_fit', LHarmFitObj);
    end;
  end;

begin
  LHist := BuildStudioInpaintHistory(ACatalogRoot, AJobId, 0);
  LSeenChords := TStringList.Create;
  LSeenChords.Sorted := True;
  LSeenChords.Duplicates := dupIgnore;
  try
    for R := 0 to 2 do
    begin
      LNotes[R] := nil;
      LOpenIdx[R] := -1;
      LDrumCounts[R] := 0;
    end;

    LBarsArr := nil;
    if (LHist.Find('bars') <> nil) and (LHist.Find('bars').JSONType = jtArray) then
      LBarsArr := LHist.Arrays['bars'];
    LBarCount := 0;
    if LBarsArr <> nil then LBarCount := LBarsArr.Count;
    SetLength(LBarHasExt, Max(1, LBarCount));
    SetLength(LBarHasChord, Max(1, LBarCount));
    SetLength(LHotspots, Max(1, LBarCount));
    for I := 0 to High(LHotspots) do
    begin
      LBarHasExt[I] := False;
      LBarHasChord[I] := False;
      LHotspots[I] := Default(TBarHotspot);
      LHotspots[I].BarIdx := I;
      if (LBarsArr <> nil) and (I < LBarsArr.Count) then
        LHotspots[I].StartSec := LBarsArr.Objects[I].Get('start_sec', 0.0);
    end;

    LCellsArr := LHist.Objects['score'].Arrays['cells'];
    NCells := LCellsArr.Count;
    for I := 0 to NCells - 1 do
    begin
      LCellObj := LCellsArr.Objects[I];
      LBarIdx := LCellObj.Get('bar', -1);
      LCellStartF := LCellObj.Get('start_frame', Int64(-1));
      if (LBarsArr <> nil) and (LBarIdx >= 0) and (LBarIdx < LBarsArr.Count) and (LCellStartF >= 0) then
      begin
        LBarStartF := LBarsArr.Objects[LBarIdx].Get('start_frame', Int64(0));
        LBarEndF := LBarsArr.Objects[LBarIdx].Get('end_frame', LBarStartF + 1);
        if LBarEndF > LBarStartF then
          LBeatSlot := Max(0, Min(7, Floor(Double(LCellStartF - LBarStartF) * 8.0 / Double(LBarEndF - LBarStartF) + 0.05)))
        else
          LBeatSlot := I and 7;
      end
      else
        LBeatSlot := I and 7;

      LHarmMask := 0;
      if (LCellObj.Find('notes') <> nil) and (LCellObj.Find('notes').JSONType = jtArray) then
      begin
        LNotesArr := LCellObj.Arrays['notes'];
        { First gather active bass + chords pitch classes for this cell }
        LCurChordToneCnt := 0;
        for J := 0 to LNotesArr.Count - 1 do
        begin
          LNoteObj := LNotesArr.Objects[J];
          LRole := LNoteObj.Get('role', -1);
          if (LRole = 0) or (LRole = 1) then
          begin
            LPC := ((LNoteObj.Get('midi', 0) mod 12) + 12) mod 12;
            LHarmMask := LHarmMask or (Word(1) shl LPC);
            if LRole = 1 then Inc(LCurChordToneCnt);
          end;
        end;
        if (LBarIdx >= 0) and (LBarIdx <= High(LBarHasChord)) and (LCurChordToneCnt > 0) then
        begin
          LBarHasChord[LBarIdx] := True;
          if LCurChordToneCnt >= 4 then LBarHasExt[LBarIdx] := True;
        end;
        { Track first/top voice per role across cells }
        for R := 0 to 2 do
        begin
          LMidi := -1;
          LAtt := False;
          for J := 0 to LNotesArr.Count - 1 do
          begin
            LNoteObj := LNotesArr.Objects[J];
            if LNoteObj.Get('role', -1) = R then
            begin
              LMidi := LNoteObj.Get('midi', 0);
              LAtt := LNoteObj.Get('attack', False);
              if R <> 1 then Break; { Take lowest/main for Bass/Lead; top for Chords }
            end;
          end;
          if LMidi >= 0 then
          begin
            if LAtt or (LOpenIdx[R] < 0) or (LNotes[R][LOpenIdx[R]].Midi <> LMidi) then
            begin
              LOpenIdx[R] := Length(LNotes[R]);
              SetLength(LNotes[R], LOpenIdx[R] + 1);
              LNotes[R][LOpenIdx[R]].Midi := LMidi;
              LNotes[R][LOpenIdx[R]].PC := ((LMidi mod 12) + 12) mod 12;
              LNotes[R][LOpenIdx[R]].StartCell := I;
              LNotes[R][LOpenIdx[R]].EndCell := I;
              LNotes[R][LOpenIdx[R]].BarIdx := IfThen(LBarIdx >= 0, LBarIdx, I div 8);
              LNotes[R][LOpenIdx[R]].BeatSlot := LBeatSlot;
              LNotes[R][LOpenIdx[R]].HarmMask := LHarmMask;
            end
            else
              LNotes[R][LOpenIdx[R]].EndCell := I;
          end
          else
            LOpenIdx[R] := -1;
        end;
      end
      else
        for R := 0 to 2 do LOpenIdx[R] := -1;

      if (LCellObj.Find('drums') <> nil) and (LCellObj.Find('drums').JSONType = jtArray) then
      begin
        LDrumsArr := LCellObj.Arrays['drums'];
        for J := 0 to LDrumsArr.Count - 1 do
        begin
          LDIdx := LDrumsArr.Objects[J].Get('drum', -1);
          if (LDIdx >= 0) and (LDIdx <= 2) then Inc(LDrumCounts[LDIdx]);
        end;
      end;
    end;

    { Harmonic progression & stagnation analysis across all bars }
    LBarCount := 0;
    LMaxRun := 0;
    LCurRun := 0;
    LChordChanges := 0;
    LPrevChord := '';
    LMaxChord := '';
    if (LHist.Find('bars') <> nil) and (LHist.Find('bars').JSONType = jtArray) then
    begin
      LBarsArr := LHist.Arrays['bars'];
      LBarCount := LBarsArr.Count;
      for I := 0 to LBarCount - 1 do
      begin
        LBarObj := LBarsArr.Objects[I];
        LCurChord := Trim(LBarObj.Get('chord', ''));
        if LCurChord <> '' then
        begin
          LSeenChords.Add(LCurChord);
          if LCurChord = LPrevChord then
            Inc(LCurRun)
          else
          begin
            if LPrevChord <> '' then Inc(LChordChanges);
            LCurRun := 1;
            LPrevChord := LCurChord;
          end;
          if LCurRun > LMaxRun then
          begin
            LMaxRun := LCurRun;
            LMaxChord := LCurChord;
          end;
        end;
      end;
    end;
    LUniqueChords := LSeenChords.Count;

    Result := TJSONObject.Create;
    try
      Result.Add('format', 'pythian.studio.score.audit.v1');
      Result.Add('job_id', AJobId);
      Result.Add('root_job_id', LHist.Get('root_job_id', AJobId));
      Result.Add('total_cells', NCells);
      Result.Add('bar_count', LBarCount);
      Result.Add('duration_sec', LHist.Get('duration_sec', 0.0));
      Result.Add('tempo_bpm', LHist.Get('tempo_bpm', 0));

      LPartsObj := TJSONObject.Create;
      Result.Add('parts', LPartsObj);
      for R := 0 to 2 do
        LPartsObj.Add(CRoleNames[R], BuildRoleMetrics(R, LNotes[R]));

      LDrumsObj := TJSONObject.Create;
      LDrumsObj.Add('kick_hits', LDrumCounts[0]);
      LDrumsObj.Add('snare_hits', LDrumCounts[1]);
      LDrumsObj.Add('hat_hits', LDrumCounts[2]);
      Result.Add('drums', LDrumsObj);

      LChordsNoteCount := Length(LNotes[1]);
      LExtChordBars := 0;
      LChordBarsChecked := 0;
      for I := 0 to Min(LBarCount - 1, High(LBarHasChord)) do
        if LBarHasChord[I] then
        begin
          Inc(LChordBarsChecked);
          if LBarHasExt[I] then Inc(LExtChordBars);
        end;
      LHarmObj := TJSONObject.Create;
      LHarmObj.Add('unique_chords', LUniqueChords);
      LHarmObj.Add('longest_chord_run_bars', LMaxRun);
      LHarmObj.Add('longest_chord_name', LMaxChord);
      LHarmObj.Add('chord_change_pct', RoundN(IfThen(LBarCount > 1, (Double(LChordChanges) / Double(Max(1, LBarCount - 1))) * 100.0, 0.0), 1));
      LHarmObj.Add('extended_chord_pct', RoundN(IfThen(LChordBarsChecked > 0, (Double(LExtChordBars) / Double(Max(1, LChordBarsChecked))) * 100.0, 0.0), 1));
      LHarmObj.Add('chord_hold_collapse', (LBarCount >= 16) and (LChordsNoteCount < Max(4, LBarCount div 8)));
      Result.Add('harmony_progression', LHarmObj);

      { [MCP-CW-01] Per-bar worst_bars hotspots so Producer & Collaborator can aim Guided Inpaint directly }
      for I := 0 to High(LNotes[2]) do
      begin
        LBarIdx := LNotes[2][I].BarIdx;
        if (LBarIdx < 0) or (LBarIdx > High(LHotspots)) then Continue;
        if (LNotes[2][I].EndCell - LNotes[2][I].StartCell + 1) <= 1 then
        begin
          Inc(LHotspots[LBarIdx].Blips);
          LHotspots[LBarIdx].Score := LHotspots[LBarIdx].Score + 1.0;
        end;
        if (LNotes[2][I].HarmMask <> 0) and
           ((LNotes[2][I].HarmMask and (Word(1) shl LNotes[2][I].PC)) = 0) then
        begin
          Inc(LHotspots[LBarIdx].NonChord);
          LHotspots[LBarIdx].Score := LHotspots[LBarIdx].Score + 1.4;
          for J := 0 to 11 do
            if ((LNotes[2][I].HarmMask and (Word(1) shl J)) <> 0) and
               ((((LNotes[2][I].PC - J) + 12) mod 12) in [1, 6, 11]) then
            begin
              Inc(LHotspots[LBarIdx].Clashes);
              LHotspots[LBarIdx].Score := LHotspots[LBarIdx].Score + 2.5;
              Break;
            end;
        end;
        if (I > 0) and ((LNotes[2][I].StartCell - LNotes[2][I - 1].EndCell) <= 3) and
           (Abs(LNotes[2][I].Midi - LNotes[2][I - 1].Midi) > 7) then
        begin
          Inc(LHotspots[LBarIdx].BigLeaps);
          LHotspots[LBarIdx].Score := LHotspots[LBarIdx].Score + 1.6;
        end;
      end;
      for I := 0 to High(LHotspots) - 1 do
        for K2 := I + 1 to High(LHotspots) do
          if LHotspots[K2].Score > LHotspots[I].Score then
          begin
            LHotTmp := LHotspots[I];
            LHotspots[I] := LHotspots[K2];
            LHotspots[K2] := LHotTmp;
          end;
      LWorstArr := TJSONArray.Create;
      for I := 0 to Min(7, High(LHotspots)) do
      begin
        if LHotspots[I].Score < 2.0 then Break;
        LWorstObj := TJSONObject.Create;
        LWorstObj.Add('bar', LHotspots[I].BarIdx);
        LWorstObj.Add('start_sec', RoundN(LHotspots[I].StartSec, 2));
        LWorstObj.Add('issue_score', RoundN(LHotspots[I].Score, 1));
        LReasonsArr := TJSONArray.Create;
        if LHotspots[I].Blips > 0 then LReasonsArr.Add('blips:' + IntToStr(LHotspots[I].Blips));
        if LHotspots[I].NonChord > 0 then LReasonsArr.Add('non_chord:' + IntToStr(LHotspots[I].NonChord));
        if LHotspots[I].Clashes > 0 then LReasonsArr.Add('clashes:' + IntToStr(LHotspots[I].Clashes));
        if LHotspots[I].BigLeaps > 0 then LReasonsArr.Add('big_leaps:' + IntToStr(LHotspots[I].BigLeaps));
        LWorstObj.Add('reasons', LReasonsArr);
        LWorstArr.Add(LWorstObj);
      end;
      Result.Add('worst_bars', LWorstArr);

      LFlags := TJSONArray.Create;
      Result.Add('flags', LFlags);
      LLeadMetrics := LPartsObj.Objects['lead'];
      if LLeadMetrics.Integers['note_count'] >= 16 then
      begin
        if (LLeadMetrics.Objects['metric_anchor'].Floats['metric_entropy_01'] >= 0.965) and
           (LLeadMetrics.Objects['metric_anchor'].Floats['strong_beat_pct'] < 44.0) then
          LFlags.Add('lead_unanchored_rhythm');
        if (LLeadMetrics.Floats['one_cell_blip_pct'] >= 40.0) or
           (LLeadMetrics.Floats['orphan_phrase_pct'] >= 28.0) then
          LFlags.Add('lead_fragmented_phrases');
        if (LLeadMetrics.Integers['phrase_count'] >= 6) and
           (LLeadMetrics.Objects['harmony_fit'].Floats['unresolved_phrase_end_pct'] >= 25.0) then
          LFlags.Add('lead_unresolved_endings');
        if (LLeadMetrics.Objects['harmony_fit'].Floats['chord_tone_pct'] < 55.0) or
           (LLeadMetrics.Objects['harmony_fit'].Floats['minor2nd_clash_pct'] >= 8.0) or
           (LLeadMetrics.Integers['unique_pitch_classes'] >= 10) then
          LFlags.Add('lead_harmonic_drift');
        if (LLeadMetrics.Objects['contour'].Floats['big_leap_pct'] >= 20.0) or
           (LLeadMetrics.Objects['contour'].Floats['stepwise_pct'] < 25.0) then
          LFlags.Add('lead_excessive_leaps');
      end;
      if (LBarCount >= 16) and (LMaxRun >= 16) then
        LFlags.Add('harmony_chord_stagnation');
      if (LBarCount >= 16) and (LChordsNoteCount < Max(4, LBarCount div 8)) then
        LFlags.Add('harmony_hold_collapse');
      if LFlags.Count = 0 then
        LFlags.Add('healthy');
    except
      Result.Free;
      raise;
    end;
  finally
    LSeenChords.Free;
    LHist.Free;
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
  LDrumPresets: TPhysicalDrumPresets;
  LDrumArr: TJSONArray;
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
  LDrumPresets := BuiltInPhysicalDrumPresets;
  LDrumArr := TJSONArray.Create;
  for I := 0 to High(LDrumPresets) do
  begin
    LRigObj := TJSONObject.Create;
    LRigObj.Add('id', LDrumPresets[I].Id);
    LRigObj.Add('label', LDrumPresets[I].LabelText);
    LRigObj.Add('category', LDrumPresets[I].Category);
    LRigObj.Add('description', LDrumPresets[I].Description);
    LRigObj.Add('kit', PercussionCharacterKey(LDrumPresets[I].KitCharacter));
    LRigObj.Add('rig', EncodePhysicalDrumRig(LDrumPresets[I].Rig));
    LDrumArr.Add(LRigObj);
  end;
  Result.Add('physical_drum_presets', LDrumArr);
end;

function AnalyzeStudioStyleFidelity(const ACatalogRoot, AJobId: String): TJSONObject;
const
  CFeelNames: array[0..6] of String = ('steady', 'halftime', 'doubletime', 'pullback', 'push', 'ritard', 'breakdown');
  CKitKeys: array[0..6] of String = ('standard', 'rich_studio', 'live_rock', 'brushed_jazz', 'world_hand', 'orchestral', 'analog_808');
var
  LJob, LRes, LStyleObj, LProdGraph, LLearnedProd, LSrcProf, LOrchObj: TJSONObject;
  LScoreAud, LAudMet, LBandsObj, LTempoObj, LFeelObj, LHarmObj, LSpecObj, LKitObj: TJSONObject;
  LArchArr, LFeelWArr, LKitWArr, LPercArr, LDriftFlags: TJSONArray;
  LArchId, LArchLabel, LSecSummary, LRenderedFeel, LSrcDomFeel, LSrcTopKit, LRenderedKit: String;
  LBaseBpm, LMinBpm, LMaxBpm, I, LBestF, LBestK, LBaseStyleWeight: Integer;
  LSrcSpread, LRendSpread, LTempoMatch, LFeelMatch, LHarmMatch, LSpecMatch, LKitMatch, LFidelity: Double;
  LSrcExtPct, LSrcExtEff, LRendExtPct, LSrcSubPct, LRendLowPct, LSrcWidthPct, LRendWidthPct, LBestW: Double;
  LReqObj, LPhysModObj, LStyleBlendObj: TJSONObject;
begin
  LJob := ReadStudioJob(ACatalogRoot, AJobId);
  if (LJob = nil) or (LJob.Find('results') = nil) or (LJob.Find('results').JSONType <> jtObject) then
  begin
    LJob.Free;
    raise EAudio.Create('Style fidelity audit requires a completed Studio job: ' + AJobId);
  end;
  LScoreAud := nil;
  LAudMet := nil;
  try
    LRes := LJob.Objects['results'];
    LScoreAud := AnalyzeStudioScoreAudit(ACatalogRoot, AJobId);
    LAudMet := AnalyzeStudioAudioMetrics(ACatalogRoot, AJobId, 6, 0.0, 0.0, '');

    LProdGraph := nil;
    if (LRes.Find('production_graph') <> nil) and (LRes.Find('production_graph').JSONType = jtObject) then
      LProdGraph := LRes.Objects['production_graph'];

    LStyleObj := nil;
    if (LRes.Find('learned_style') <> nil) and (LRes.Find('learned_style').JSONType = jtObject) then
      LStyleObj := LRes.Objects['learned_style'];

    LReqObj := nil;
    if (LJob.Find('request') <> nil) and (LJob.Find('request').JSONType = jtObject) then
      LReqObj := LJob.Objects['request'];
    LBaseStyleWeight := 100;
    LStyleBlendObj := nil;
    if (LRes.Find('style_blend') <> nil) and (LRes.Find('style_blend').JSONType = jtObject) then
      LStyleBlendObj := LRes.Objects['style_blend'];
    if LStyleBlendObj <> nil then
      LBaseStyleWeight := Max(0, Min(100, LStyleBlendObj.Get('base_style_weight', 100)))
    else if (LReqObj <> nil) and (LReqObj.Find('base_style_weight') <> nil) then
      LBaseStyleWeight := Max(0, Min(100, LReqObj.Get('base_style_weight', 100)));

    LArchId := '';
    LArchLabel := '';
    LSecSummary := '';
    if LProdGraph <> nil then
    begin
      LArchId := LProdGraph.Get('archetype_id', '');
      LArchLabel := LProdGraph.Get('archetype_label', '');
      LSecSummary := LProdGraph.Get('section_summary', '');
    end;
    if (LArchId = '') and (LStyleObj <> nil) then
    begin
      LArchId := LStyleObj.Get('archetype_id', '');
      if LArchLabel = '' then LArchLabel := LStyleObj.Get('archetype_label', '');
    end;
    if LArchId = '' then
    begin
      if LBaseStyleWeight < 50 then
      begin
        LArchId := 'clip_anchored';
        if LArchLabel = '' then LArchLabel := Format('Clip-Anchored (%d%% style prior)', [LBaseStyleWeight]);
      end
      else
        LArchId := 'primary_corpus';
    end;

    LLearnedProd := nil;
    LSrcProf := nil;
    LOrchObj := nil;
    if LStyleObj <> nil then
    begin
      if (LArchId <> '') and (LStyleObj.Find('archetypes') <> nil) and
         (LStyleObj.Find('archetypes').JSONType = jtArray) then
      begin
        LArchArr := LStyleObj.Arrays['archetypes'];
        for I := 0 to LArchArr.Count - 1 do
          if (LArchArr[I].JSONType = jtObject) and
             (LArchArr.Objects[I].Get('archetype_id', '') = LArchId) then
          begin
            if LArchArr.Objects[I].Find('production_corpus') <> nil then
              LLearnedProd := LArchArr.Objects[I].Objects['production_corpus'];
            if LArchArr.Objects[I].Find('acoustic_profile') <> nil then
              LSrcProf := LArchArr.Objects[I].Objects['acoustic_profile'];
            if LArchArr.Objects[I].Find('orchestration_corpus') <> nil then
              LOrchObj := LArchArr.Objects[I].Objects['orchestration_corpus'];
            Break;
          end;
      end;
      if (LLearnedProd = nil) and (LStyleObj.Find('production_corpus') <> nil) and
         (LStyleObj.Find('production_corpus').JSONType = jtObject) then
        LLearnedProd := LStyleObj.Objects['production_corpus'];
      if (LSrcProf = nil) and (LStyleObj.Find('acoustic_profile') <> nil) and
         (LStyleObj.Find('acoustic_profile').JSONType = jtObject) then
        LSrcProf := LStyleObj.Objects['acoustic_profile'];
      if (LOrchObj = nil) and (LStyleObj.Find('orchestration_corpus') <> nil) and
         (LStyleObj.Find('orchestration_corpus').JSONType = jtObject) then
        LOrchObj := LStyleObj.Objects['orchestration_corpus'];
    end;
    if (LSrcProf = nil) and (LRes.Find('acoustic_profile') <> nil) and
       (LRes.Find('acoustic_profile').JSONType = jtObject) then
      LSrcProf := LRes.Objects['acoustic_profile'];

    LDriftFlags := TJSONArray.Create;

    // 1. Tempo stability match
    LBaseBpm := 120; LMinBpm := 120; LMaxBpm := 120;
    if LProdGraph <> nil then
    begin
      LBaseBpm := Max(40, LProdGraph.Get('base_bpm', 120));
      LMinBpm := Max(40, LProdGraph.Get('min_bpm', LBaseBpm));
      LMaxBpm := Max(LMinBpm, LProdGraph.Get('max_bpm', LBaseBpm));
    end;
    LRendSpread := Double(LMaxBpm - LMinBpm) / Double(Max(1, LBaseBpm));
    LSrcSpread := 0.02;
    if LLearnedProd <> nil then
      LSrcSpread := Max(0.0, LLearnedProd.Get('within_song_tempo_spread', LLearnedProd.Get('tempo_spread_ratio', 0.02)));
    LTempoMatch := Max(0.0, Min(1.0, 1.0 - Max(0.0, Abs(LRendSpread - LSrcSpread) - 0.015) * 8.0));
    if (LSrcSpread < 0.025) and (LRendSpread > 0.04) then
      LDriftFlags.Add('excessive_tempo_drift');

    // 2. Feel consistency match
    LSrcDomFeel := 'steady';
    if (LLearnedProd <> nil) and (LLearnedProd.Find('feel_weights') <> nil) and
       (LLearnedProd.Find('feel_weights').JSONType = jtArray) then
    begin
      LFeelWArr := LLearnedProd.Arrays['feel_weights'];
      LBestF := 0; LBestW := -1.0;
      for I := 0 to Min(6, LFeelWArr.Count - 1) do
        if LFeelWArr[I].AsFloat > LBestW then
        begin
          LBestW := LFeelWArr[I].AsFloat;
          LBestF := I;
        end;
      LSrcDomFeel := CFeelNames[LBestF];
    end;
    LRenderedFeel := '';
    if LProdGraph <> nil then LRenderedFeel := LProdGraph.Get('feel_summary', '');
    if (LRenderedFeel = '') or (Pos(LSrcDomFeel, LowerCase(LRenderedFeel)) > 0) then
      LFeelMatch := 0.92
    else
      LFeelMatch := 0.45;
    if (LSrcDomFeel = 'steady') and (Pos('doubletime', LowerCase(LRenderedFeel)) > 0) and
       (Pos('halftime', LowerCase(LRenderedFeel)) > 0) then
    begin
      LFeelMatch := 0.35;
      LDriftFlags.Add('feel_whiplash');
    end;

    // 3. Harmony extension color match (scaled by base_style_weight when clip-anchored!)
    LSrcExtPct := 0.0;
    if LLearnedProd <> nil then
      LSrcExtPct := LLearnedProd.Get('chord_extension_ratio', 0.0) * 100.0;
    LRendExtPct := 0.0;
    if (LScoreAud <> nil) and (LScoreAud.Find('harmony_progression') <> nil) then
      LRendExtPct := LScoreAud.Objects['harmony_progression'].Get('extended_chord_pct', 0.0);
    LSrcExtEff := LSrcExtPct;
    if LBaseStyleWeight < 40 then
      LSrcExtEff := LSrcExtPct * (Double(LBaseStyleWeight) / 100.0);
    if LSrcExtEff >= 15.0 then
    begin
      LHarmMatch := Max(0.0, Min(1.0, 1.0 - Abs(LSrcExtEff - LRendExtPct) / 60.0));
      if LRendExtPct < 8.0 then
        LDriftFlags.Add('harmony_extension_collapsed');
    end
    else
      LHarmMatch := 0.90;

    // 4. Spectral & stereo space alignment
    LSrcSubPct := 45.0; LSrcWidthPct := 45.0;
    if LSrcProf <> nil then
    begin
      LSrcSubPct := LSrcProf.Get('sub_weight', 0.45) * 100.0;
      LSrcWidthPct := Max(LSrcProf.Get('stereo_width', 0.40), LSrcProf.Get('mid_stereo_width', 0.40)) * 100.0;
    end;
    LRendLowPct := 45.0; LRendWidthPct := 45.0;
    if LAudMet <> nil then
    begin
      LRendWidthPct := LAudMet.Get('stereo_width_pct', 45.0);
      if (LAudMet.Find('band_energy') <> nil) and (LAudMet.Find('band_energy').JSONType = jtObject) then
      begin
        LBandsObj := LAudMet.Objects['band_energy'];
        LRendLowPct := LBandsObj.Get('sub_20_60_pct', 0.0) + LBandsObj.Get('bass_60_250_pct', 0.0);
      end;
    end;
    LSpecMatch := Max(0.0, Min(1.0, 1.0 - (Abs(LRendLowPct - LSrcSubPct) / 90.0 + Abs(LRendWidthPct - LSrcWidthPct) / 110.0) * 0.55));
    if LRendLowPct > 68.0 then LDriftFlags.Add('low_end_heavy');
    if (LSrcWidthPct >= 35.0) and (LRendWidthPct < 10.0) then LDriftFlags.Add('stereo_width_collapsed');

    // 5. Percussion kit character alignment
    LSrcTopKit := 'rich_studio';
    if (LOrchObj <> nil) and (LOrchObj.Find('kit_weights') <> nil) and
       (LOrchObj.Find('kit_weights').JSONType = jtArray) then
    begin
      LKitWArr := LOrchObj.Arrays['kit_weights'];
      LBestK := 1; LBestW := -1.0;
      for I := 0 to Min(6, LKitWArr.Count - 1) do
        if LKitWArr[I].AsFloat > LBestW then
        begin
          LBestW := LKitWArr[I].AsFloat;
          LBestK := I;
        end;
      LSrcTopKit := CKitKeys[LBestK];
    end;
    LRenderedKit := '';
    if (LRes.Find('physical_modeling') <> nil) and (LRes.Find('physical_modeling').JSONType = jtObject) then
    begin
      LPhysModObj := LRes.Objects['physical_modeling'];
      if (LPhysModObj.Find('drums') <> nil) and (LPhysModObj.Find('drums').JSONType = jtObject) then
        LRenderedKit := Trim(LPhysModObj.Objects['drums'].Get('kit', ''));
    end;
    if (LRenderedKit = '') and (LRes.Find('percussion') <> nil) and (LRes.Find('percussion').JSONType = jtArray) then
    begin
      LPercArr := LRes.Arrays['percussion'];
      if (LPercArr.Count > 0) and (LPercArr[0].JSONType = jtObject) then
        LRenderedKit := PercussionCharacterKey(TPercussionCharacter(
          Max(0, Min(Ord(High(TPercussionCharacter)), LPercArr.Objects[0].Get('character', 1)))));
    end;
    if (LRenderedKit = '') and (LRes.Find('orchestration') <> nil) and (LRes.Find('orchestration').JSONType = jtObject) then
      LRenderedKit := Trim(LRes.Objects['orchestration'].Get('percussion_kit', ''));
    if (LRenderedKit = '') and (LReqObj <> nil) then
      LRenderedKit := Trim(LReqObj.Get('percussion_kit', ''));
    if (LRenderedKit = '') or (LRenderedKit = LSrcTopKit) then
      LKitMatch := 1.0
    else if ((LSrcTopKit = 'analog_808') and (LRenderedKit <> 'analog_808')) then
    begin
      LKitMatch := 0.45;
      LDriftFlags.Add('percussion_kit_mismatch');
    end
    else
      LKitMatch := 0.78;

    LFidelity := Max(0.0, Min(1.0,
      0.24 * LTempoMatch + 0.22 * LFeelMatch + 0.18 * LHarmMatch +
      0.20 * LSpecMatch + 0.16 * LKitMatch));

    Result := TJSONObject.Create;
    Result.Add('format', 'pythian.studio.style.fidelity.v1');
    Result.Add('job_id', AJobId);
    Result.Add('archetype_id', LArchId);
    Result.Add('archetype_label', LArchLabel);
    Result.Add('base_style_weight', LBaseStyleWeight);
    Result.Add('section_summary', LSecSummary);
    Result.Add('fidelity_score_01', RoundN(LFidelity, 3));
    if LFidelity >= 0.78 then Result.Add('verdict', 'high_fidelity')
    else if LFidelity >= 0.56 then Result.Add('verdict', 'moderate_drift')
    else Result.Add('verdict', 'style_mismatch');
    Result.Add('drift_flags', LDriftFlags);

    LTempoObj := TJSONObject.Create;
    LTempoObj.Add('source_within_song_spread', RoundN(LSrcSpread, 4));
    LTempoObj.Add('rendered_spread', RoundN(LRendSpread, 4));
    LTempoObj.Add('base_bpm', LBaseBpm);
    LTempoObj.Add('min_bpm', LMinBpm);
    LTempoObj.Add('max_bpm', LMaxBpm);
    LTempoObj.Add('match_01', RoundN(LTempoMatch, 3));
    Result.Add('tempo_stability', LTempoObj);

    LFeelObj := TJSONObject.Create;
    LFeelObj.Add('source_dominant_feel', LSrcDomFeel);
    LFeelObj.Add('rendered_feel_summary', LRenderedFeel);
    LFeelObj.Add('match_01', RoundN(LFeelMatch, 3));
    Result.Add('feel_consistency', LFeelObj);

    LHarmObj := TJSONObject.Create;
    LHarmObj.Add('source_extended_chord_pct', RoundN(LSrcExtPct, 1));
    LHarmObj.Add('rendered_extended_chord_pct', RoundN(LRendExtPct, 1));
    LHarmObj.Add('match_01', RoundN(LHarmMatch, 3));
    Result.Add('harmony_color', LHarmObj);

    LSpecObj := TJSONObject.Create;
    LSpecObj.Add('source_sub_pct', RoundN(LSrcSubPct, 1));
    LSpecObj.Add('rendered_low_pct', RoundN(LRendLowPct, 1));
    LSpecObj.Add('source_stereo_width_pct', RoundN(LSrcWidthPct, 1));
    LSpecObj.Add('rendered_stereo_width_pct', RoundN(LRendWidthPct, 1));
    LSpecObj.Add('match_01', RoundN(LSpecMatch, 3));
    Result.Add('spectral_and_space', LSpecObj);

    LKitObj := TJSONObject.Create;
    LKitObj.Add('source_top_kit', LSrcTopKit);
    LKitObj.Add('rendered_kit', LRenderedKit);
    LKitObj.Add('match_01', RoundN(LKitMatch, 3));
    Result.Add('percussion_kit', LKitObj);
  finally
    LAudMet.Free;
    LScoreAud.Free;
    LJob.Free;
  end;
end;

end.
