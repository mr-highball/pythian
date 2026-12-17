(*
Copyright (c) 2026 mr-highball
SPDX-License-Identifier: LicenseRef-Pythian-NC-1.0
Pythian - noncommercial research and use with attribution.
Commercial use requires written permission. See LICENSE and NOTICE.md.
*)

unit pythian.tools.studio.transient.trace;

{$mode delphi}
{$H+}

{ Phase D1: Read-only pure-Pascal source-to-pattern transient diagnostic.
  Traces audio windows through:
    MeasureMusicalObservationsWithClips -> ProposeMusicalGrid ->
    MeasureBackingPerformance -> LearnProductionCorpusFromGrid
  Reports per-cell local peak timing offset (ms relative to quantized grid start),
  full-hop vs local-window flux sharpness, normalized band attack magnitudes
  (LLow/LBody/LAir), kick baseline ratios, bass flux/action/weak-low state, and
  mined DrumPatterns[] so universal measurement misses can be diagnosed from
  exact numbers rather than guesswork. }

interface

uses
  SysUtils, StrUtils, Classes, Math, fpjson,
  pythian.audio,
  pythian.chord,
  pythian.wave.read,
  pythian.music.observations,
  pythian.music.proposal,
  pythian.music.backing,
  pythian.acoustic.profile,
  pythian.wfc.style.learner;

const
  TransientTraceFormat = 'pythian.studio.transient.trace.v1';

type
  TTransientBandCellStat = record
    PeakOffsetMs: Double;       { PeakFrame - CellStart in ms }
    PeakFlux: Double;
    FullMeanFlux: Double;
    FullSharpness: Double;      { PeakFlux / FullMeanFlux across [-half_step,+half_step) }
    LocalBgMeanFlux: Double;    { Mean flux excluding +/-35ms around peak }
    LocalSharpness: Double;     { PeakFlux / LocalBgMeanFlux }
    BandMedRatio: Double;       { PeakFlux / WindowBandMed }
    AttackMag: Double;
    AttackNorm: Double;         { AttackMag / WindowBandP90 }
    ProposedVel: Integer;
  end;

  TTransientCellTrace = record
    CellIndex: Integer;
    BarIndex: Integer;
    StepInBar: Integer;
    StartFrame: Int64;          { Window-relative start frame }
    SourceFrame: Int64;         { Recording-absolute start frame }
    EndFrame: Int64;
    Known: Boolean;
    OriginName: String;
    HarmRms: Double;
    PercRms: Double;
    SubKickShare01: Double;
    BassAction: String;
    BassPitch: Integer;
    BassVel: Integer;
    BassFlux: Double;
    BassRms: Double;
    WeakLowBand: Boolean;
    Bands: array[0..2] of TTransientBandCellStat;
    CoincidentFailReason: String;
  end;
  TTransientCellTraces = array of TTransientCellTrace;

  TTransientWindowTrace = record
    WindowIndex: Integer;
    StartFrame: Int64;
    EndFrame: Int64;
    SampleRate: Integer;
    TempoBpm: Double;
    PercussiveRatio: Double;
    HasSeparated: Boolean;
    CellCount: Integer;
    BarCount: Integer;
    BandMed: array[0..2] of Double;
    BandMax: array[0..2] of Double;
    BandCrest: array[0..2] of Double;
    BandFloor: array[0..2] of Double;
    BandP90: array[0..2] of Double;
    BandContrast: array[0..2] of Boolean;
    KickCount: Integer;
    SnareCount: Integer;
    HatCount: Integer;
    KickBodyP25: Double;
    KickFluxP25: Double;
    BassFluxMed: Double;
    BassAttacks: Integer;
    BassHolds: Integer;
    BassRests: Integer;
    Cells: TTransientCellTraces;
    PatternSummaries: array of String;
  end;
  TTransientWindowTraces = array of TTransientWindowTrace;

  TTransientTraceReport = record
    WavPath: String;
    SampleRate: Integer;
    StartFrame: Int64;
    EndFrame: Int64;
    ForcedBpm: Double;
    Windows: TTransientWindowTraces;
  end;

function TraceSourceWavTransients(const AWavPath: String;
  const AStartFrame, AEndFrame: Int64;
  const AForcedBpm: Double = 0.0): TTransientTraceReport;
function EncodeTransientTraceJSON(const ARep: TTransientTraceReport): TJSONObject;
function FormatTransientTraceText(const ARep: TTransientTraceReport;
  const AMaxBarsPerWindow: Integer = 12): String;

implementation

function OriginLabel(const AO: TMusicalProposalPitchOrigin): String;
begin
  case AO of
    mppSilence:        Result := 'sil';
    mppPeriodic:       Result := 'per';
    mppSpectral:       Result := 'spc';
    mppMovingEstimate: Result := 'mov';
  else
    Result := 'unk';
  end;
end;

function ActionLabel(const A: TChordAction): String;
begin
  case A of
    caAttack: Result := 'A';
    caHold:   Result := 'H';
  else
    Result := 'R';
  end;
end;

type
  TDoubleArray = array of Double;

function SortCopyDouble(const A: array of Double): TDoubleArray;
var
  I, J: Integer;
  T: Double;
begin
  Result := nil;
  SetLength(Result, Length(A));
  for I := 0 to High(A) do Result[I] := A[I];
  for I := 1 to High(Result) do
  begin
    T := Result[I];
    J := I - 1;
    while (J >= 0) and (Result[J] > T) do
    begin
      Result[J + 1] := Result[J];
      Dec(J);
    end;
    Result[J + 1] := T;
  end;
end;

function PctDouble(const A: array of Double; const AP: Double): Double;
var
  LS: TDoubleArray;
  Idx: Integer;
begin
  if Length(A) = 0 then Exit(0.0);
  LS := SortCopyDouble(A);
  Idx := Round(Max(0.0, Min(1.0, AP)) * High(LS));
  if Idx < 0 then Idx := 0;
  if Idx > High(LS) then Idx := High(LS);
  Result := LS[Idx];
end;

function FormatStepVec8(const ASteps: array of Byte): String;
var
  S: Integer;
begin
  Result := '';
  for S := 0 to High(ASteps) do
  begin
    if S > 0 then Result := Result + ',';
    Result := Result + IntToStr(ASteps[S]);
  end;
end;

function TraceSourceWavTransients(const AWavPath: String;
  const AStartFrame, AEndFrame: Int64;
  const AForcedBpm: Double): TTransientTraceReport;
var
  LFile: TFileStream;
  LReader: TWaveFrameReader;
  LSr, LWinCount, W, I, J, C, LBestCh, LTempoUs, LCount, LFeatCount: Integer;
  LStartF, LEndF, LTotalF, LWinLimit, LWinStart, LWinLen: Int64;
  LClip, LHarmClip, LPercClip: TAudioClip;
  LObs: TMusicalObservations;
  LProf: TAcousticProfile;
  LGrid: TProposedMusicalGrid;
  LCorp: TLearnedProductionCorpus;
  LCandBpms, LCandScores: array of Double;
  LBestScore, LWConf, LConsensusBpm: Double;
  LUseSep: Boolean;
  LBandSamples, LAttackTmp, LKickBodySamples, LKickFluxSamples, LBassFluxSamples: array of Double;
  LKickBodyCnt, LDrumFirst, LDrumLast, LFirst, LLast, LPeakHop, LWinRadiusHops, LBgCnt, LHopCnt: Integer;
  LCellStart, LCellEnd, LPeakFrame, LHopMid: Int64;
  LFluxVal, LMagVal, LMeanSum, LBgSum, LLow, LBody, LAir, LSubKick, LHarmSum, LPercSum: Double;
  LBassFluxSum, LBassRmsSum, LPeakBassFlux: Double;
  LReasons: String;
  LWT: TTransientWindowTrace;
  LP: TLearnedDrumPattern;
  S, PK, PS, PH, PB: Integer;
begin
  Result := Default(TTransientTraceReport);
  Result.WavPath := AWavPath;
  Result.ForcedBpm := AForcedBpm;
  if not FileExists(AWavPath) then
    raise EAudio.Create('Source WAV not found: ' + AWavPath);

  LFile := TFileStream.Create(AWavPath, fmOpenRead or fmShareDenyNone);
  try
    LReader := TWaveFrameReader.Create(LFile);
    try
      LSr := LReader.SampleRate;
      Result.SampleRate := LSr;
      LStartF := Max(Int64(0), AStartFrame);
      if (AEndFrame > LStartF) and (AEndFrame <= LReader.FrameCount) then
        LEndF := AEndFrame
      else
        LEndF := LReader.FrameCount;
      Result.StartFrame := LStartF;
      Result.EndFrame := LEndF;
      LTotalF := LEndF - LStartF;
      if LTotalF < Int64(LSr) then
        raise EAudio.Create('Window must be at least 1 second long');

      LWinLimit := Min(Int64(MaximumMusicalObservationFrames), Int64(LSr) * MusicalObservationSeconds);
      LWinCount := Integer((LTotalF + LWinLimit - 1) div LWinLimit);
      SetLength(Result.Windows, LWinCount);

      for W := 0 to LWinCount - 1 do
      begin
        LWinStart := LStartF + Int64(W) * LWinLimit;
        LWinLen := Min(LWinLimit, LEndF - LWinStart);
        LClip := nil; LHarmClip := nil; LPercClip := nil;
        try
          LClip := LReader.ReadClip(LWinStart, Integer(LWinLen));
          LObs := MeasureMusicalObservationsWithClips(LClip, LHarmClip, LPercClip);

          LBestCh := 0;
          LBestScore := -1.0;
          for I := 0 to High(LObs.ChannelBeats) do
            if (Length(LObs.ChannelBeats[I].Grid.Candidates) > 0) and
               (LObs.ChannelBeats[I].Grid.Candidates[0].Score > LBestScore) then
            begin
              LBestScore := LObs.ChannelBeats[I].Grid.Candidates[0].Score;
              LBestCh := I;
            end;
          LCandBpms := nil; LCandScores := nil;
          if (LBestScore >= 0.0) and (LBestCh <= High(LObs.ChannelBeats)) and
             (Length(LObs.ChannelBeats[LBestCh].Grid.Candidates) > 0) then
          begin
            SetLength(LCandBpms, Length(LObs.ChannelBeats[LBestCh].Grid.Candidates));
            SetLength(LCandScores, Length(LCandBpms));
            for I := 0 to High(LCandBpms) do
            begin
              LCandBpms[I] := LObs.ChannelBeats[LBestCh].Grid.Candidates[I].Bpm;
              LCandScores[I] := LObs.ChannelBeats[LBestCh].Grid.Candidates[I].Score;
            end;
          end;
          LWConf := 0.0;
          LConsensusBpm := EstimateWindowTempoConsensusBpm(LClip, LCandBpms, LCandScores, LWConf);
          if AForcedBpm > 0.0 then
          begin
            LTempoUs := Round(60000000.0 / AForcedBpm);
            LProf := MeasureAcousticProfileSeparated(LClip, LHarmClip, LPercClip, LTempoUs);
          end
          else
          begin
            LTempoUs := Round(60000000.0 / Max(40.0, Min(240.0, LConsensusBpm)));
            LProf := MeasureAcousticProfileSeparated(LClip, LHarmClip, LPercClip, LTempoUs);
            ResolveHarmonicTempoFold(LClip, LHarmClip, LPercClip, LTempoUs, LProf);
          end;

          LGrid := ProposeMusicalGrid(LObs, LSr, LClip.FrameCount, LTempoUs, LBestCh);
          LGrid.SourceOffset := LWinStart;
          LGrid.SourceId := ExtractFileName(AWavPath);
          MeasureBackingPerformance(LClip, LGrid);
          LCorp := LearnProductionCorpusFromGrid(LGrid, LProf, 'trace-win-' + IntToStr(W));

          LWT := Default(TTransientWindowTrace);
          LWT.WindowIndex := W;
          LWT.StartFrame := LWinStart;
          LWT.EndFrame := LWinStart + LWinLen;
          LWT.SampleRate := LSr;
          LWT.TempoBpm := 60000000.0 / Max(1, LTempoUs);
          LWT.PercussiveRatio := LObs.PercussiveRatio;
          LUseSep := LObs.HasSeparatedFeatures and (LObs.PercussiveRatio >= 0.10) and
            (Length(LObs.HarmonicFeatures) = Length(LObs.Features)) and
            (Length(LObs.BassFeatures) = Length(LObs.Features)) and
            (Length(LObs.PercussiveBands) = 3);
          LWT.HasSeparated := LUseSep;
          LCount := Length(LGrid.Frames);
          LWT.CellCount := LCount;
          LWT.BarCount := LCount div 8;

          LFeatCount := Length(LObs.Features);
          SetLength(LBandSamples, LFeatCount);
          for J := 0 to 2 do
          begin
            LWT.BandMax[J] := 0.0;
            for I := 0 to LFeatCount - 1 do
            begin
              if LUseSep and (Length(LObs.PercussiveBands[J].PositiveFlux) = LFeatCount) then
                LFluxVal := LObs.PercussiveBands[J].PositiveFlux[I]
              else
                LFluxVal := LObs.Bands[J].PositiveFlux[I];
              LBandSamples[I] := LFluxVal;
              if LFluxVal > LWT.BandMax[J] then LWT.BandMax[J] := LFluxVal;
            end;
            LWT.BandMed[J] := PctDouble(LBandSamples, 0.50);
            if LWT.BandMed[J] > 1e-6 then
              LWT.BandCrest[J] := LWT.BandMax[J] / LWT.BandMed[J]
            else if LWT.BandMax[J] > 0 then
              LWT.BandCrest[J] := 100.0
            else
              LWT.BandCrest[J] := 0.0;
          end;

          SetLength(LWT.Cells, LCount);
          SetLength(LBassFluxSamples, LCount);
          LWinRadiusHops := Max(1, Round((0.035 * LSr) / Max(1, LObs.AnalysisOptions.HopFrames)));
          for C := 0 to LCount - 1 do
          begin
            LWT.Cells[C] := Default(TTransientCellTrace);
            LWT.Cells[C].CellIndex := C;
            LWT.Cells[C].BarIndex := C div 8;
            LWT.Cells[C].StepInBar := C mod 8;
            if C + 1 < Length(LGrid.CellOffsets) then
            begin
              LCellStart := LGrid.CellOffsets[C];
              LCellEnd := LGrid.CellOffsets[C + 1];
            end
            else
            begin
              LCellStart := 0;
              LCellEnd := 0;
            end;
            LWT.Cells[C].StartFrame := LCellStart;
            LWT.Cells[C].SourceFrame := LWinStart + LCellStart;
            LWT.Cells[C].EndFrame := LCellEnd;
            LWT.Cells[C].Known := (C < Length(LGrid.Known)) and LGrid.Known[C];
            if C < Length(LGrid.PitchOrigins) then
              LWT.Cells[C].OriginName := OriginLabel(LGrid.PitchOrigins[C])
            else
              LWT.Cells[C].OriginName := 'unk';
            if C < Length(LGrid.WeakLowBand) then
              LWT.Cells[C].WeakLowBand := LGrid.WeakLowBand[C];
            if Length(LGrid.Frames[C]) > 0 then
            begin
              LWT.Cells[C].BassAction := ActionLabel(LGrid.Frames[C][0].Action);
              case LGrid.Frames[C][0].Action of
                caAttack: Inc(LWT.BassAttacks);
                caHold:   Inc(LWT.BassHolds);
              else
                Inc(LWT.BassRests);
              end;
              if Length(LGrid.Frames[C][0].Tones) > 0 then
              begin
                LWT.Cells[C].BassPitch := LGrid.Frames[C][0].Tones[0].Pitch;
                LWT.Cells[C].BassVel := LGrid.Frames[C][0].Tones[0].Velocity;
              end;
            end;

            { Pitched / bass cell hops [LCellStart, LCellEnd) }
            LFirst := Max(0, Integer(LCellStart div Max(1, LObs.AnalysisOptions.HopFrames)));
            LLast := Min(LFeatCount - 1, Integer(Max(Int64(LFirst), (LCellEnd - 1) div Max(1, LObs.AnalysisOptions.HopFrames))));
            LHarmSum := 0.0; LPercSum := 0.0; LBassFluxSum := 0.0; LBassRmsSum := 0.0;
            LPeakBassFlux := 0.0; LHopCnt := 0;
            for I := LFirst to LLast do
            begin
              if LUseSep then
              begin
                LHarmSum := LHarmSum + LObs.HarmonicFeatures[I].Rms;
                if I < Length(LObs.PercussiveEnv) then LPercSum := LPercSum + LObs.PercussiveEnv[I];
                LBassRmsSum := LBassRmsSum + LObs.BassFeatures[I].Rms;
                LBassFluxSum := LBassFluxSum + LObs.BassFeatures[I].Flux;
                if LObs.BassFeatures[I].Flux > LPeakBassFlux then LPeakBassFlux := LObs.BassFeatures[I].Flux;
              end
              else
              begin
                LHarmSum := LHarmSum + LObs.Features[I].Rms;
                LBassRmsSum := LBassRmsSum + LObs.Features[I].Rms;
                if LObs.Features[I].Flux > LPeakBassFlux then LPeakBassFlux := LObs.Features[I].Flux;
              end;
              Inc(LHopCnt);
            end;
            if LHopCnt > 0 then
            begin
              LWT.Cells[C].HarmRms := LHarmSum / LHopCnt;
              LWT.Cells[C].PercRms := LPercSum / LHopCnt;
              LWT.Cells[C].BassRms := LBassRmsSum / LHopCnt;
              LWT.Cells[C].BassFlux := LPeakBassFlux;
            end;
            LBassFluxSamples[C] := LWT.Cells[C].BassFlux;

            { Drum hops [-half_step, +half_step) matching ProposeMusicalGrid }
            if LUseSep and (LSr >= 16000) and (C + 1 < Length(LGrid.CellOffsets)) then
            begin
              if C = 0 then LDrumFirst := 0
              else LDrumFirst := Integer((LGrid.CellOffsets[C - 1] + LCellStart) div (2 * LObs.AnalysisOptions.HopFrames));
              LDrumLast := Min(LFeatCount - 1, Integer((LCellStart + LCellEnd) div (2 * LObs.AnalysisOptions.HopFrames) - 1));
              if LDrumFirst > LDrumLast then LDrumFirst := LDrumLast;
            end
            else
            begin
              LDrumFirst := LFirst;
              LDrumLast := LLast;
            end;

            LSubKick := 0.0;
            for J := 0 to 2 do
            begin
              LWT.Cells[C].Bands[J].ProposedVel := LGrid.Drums[C][J];
              LPeakHop := LDrumFirst;
              LWT.Cells[C].Bands[J].PeakFlux := 0.0;
              LWT.Cells[C].Bands[J].AttackMag := 0.0;
              LMeanSum := 0.0;
              for I := LDrumFirst to LDrumLast do
              begin
                if LUseSep and (Length(LObs.PercussiveBands[J].PositiveFlux) = LFeatCount) then
                begin
                  LFluxVal := LObs.PercussiveBands[J].PositiveFlux[I];
                  if Length(LObs.PercussiveBands[J].Magnitude) = LFeatCount then
                    LMagVal := LObs.PercussiveBands[J].Magnitude[I]
                  else
                    LMagVal := 0.0;
                end
                else
                begin
                  LFluxVal := LObs.Bands[J].PositiveFlux[I];
                  if Length(LObs.Bands[J].Magnitude) = LFeatCount then
                    LMagVal := LObs.Bands[J].Magnitude[I]
                  else
                    LMagVal := 0.0;
                end;
                if LMagVal > LWT.Cells[C].Bands[J].AttackMag then
                  LWT.Cells[C].Bands[J].AttackMag := LMagVal;
                if LFluxVal > LWT.Cells[C].Bands[J].PeakFlux then
                begin
                  LWT.Cells[C].Bands[J].PeakFlux := LFluxVal;
                  LPeakHop := I;
                  if (J = 0) and (I < Length(LObs.SubKickShare01)) then
                    LSubKick := LObs.SubKickShare01[I];
                end;
                LMeanSum := LMeanSum + LFluxVal;
              end;
              if LDrumLast >= LDrumFirst then
                LWT.Cells[C].Bands[J].FullMeanFlux := LMeanSum / (LDrumLast - LDrumFirst + 1);
              if LWT.Cells[C].Bands[J].FullMeanFlux > 1e-9 then
                LWT.Cells[C].Bands[J].FullSharpness :=
                  LWT.Cells[C].Bands[J].PeakFlux / LWT.Cells[C].Bands[J].FullMeanFlux;
              if LWT.BandMed[J] > 1e-9 then
                LWT.Cells[C].Bands[J].BandMedRatio := LWT.Cells[C].Bands[J].PeakFlux / LWT.BandMed[J];

              { Local background excluding +/- 35 ms around peak }
              LBgSum := 0.0; LBgCnt := 0;
              for I := LDrumFirst to LDrumLast do
                if Abs(I - LPeakHop) > LWinRadiusHops then
                begin
                  if LUseSep and (Length(LObs.PercussiveBands[J].PositiveFlux) = LFeatCount) then
                    LBgSum := LBgSum + LObs.PercussiveBands[J].PositiveFlux[I]
                  else
                    LBgSum := LBgSum + LObs.Bands[J].PositiveFlux[I];
                  Inc(LBgCnt);
                end;
              if LBgCnt > 0 then
              begin
                LWT.Cells[C].Bands[J].LocalBgMeanFlux := LBgSum / LBgCnt;
                if LWT.Cells[C].Bands[J].LocalBgMeanFlux > 1e-9 then
                  LWT.Cells[C].Bands[J].LocalSharpness :=
                    LWT.Cells[C].Bands[J].PeakFlux / LWT.Cells[C].Bands[J].LocalBgMeanFlux
                else if LWT.Cells[C].Bands[J].PeakFlux > 0 then
                  LWT.Cells[C].Bands[J].LocalSharpness := 99.0;
              end;

              LHopMid := LObs.Features[LPeakHop].StartFrame + (LObs.AnalysisOptions.HopFrames div 2);
              LPeakFrame := LHopMid;
              LWT.Cells[C].Bands[J].PeakOffsetMs := 1000.0 * (LPeakFrame - LCellStart) / LSr;
            end;
            LWT.Cells[C].SubKickShare01 := LSubKick;
          end;
          LWT.BassFluxMed := PctDouble(LBassFluxSamples, 0.50);

          { Compute window Floor/P90/Contrast & Kick baseline identical to ResolvePercussionLevels }
          SetLength(LAttackTmp, LCount);
          for J := 0 to 2 do
          begin
            for C := 0 to LCount - 1 do
              LAttackTmp[C] := LWT.Cells[C].Bands[J].AttackMag;
            LWT.BandFloor[J] := PctDouble(LAttackTmp, 0.25);
            LWT.BandP90[J] := Max(1e-8, PctDouble(LAttackTmp, 0.90));
            LWT.BandContrast[J] := (LWT.BandP90[J] > 1e-6) and
              (LWT.BandP90[J] > 2.1 * LWT.BandFloor[J]) and (LWT.BandCrest[J] >= 3.8);
            for C := 0 to LCount - 1 do
              LWT.Cells[C].Bands[J].AttackNorm := LWT.Cells[C].Bands[J].AttackMag / LWT.BandP90[J];
          end;

          SetLength(LKickBodySamples, LCount);
          SetLength(LKickFluxSamples, LCount);
          LKickBodyCnt := 0;
          for C := 0 to LCount - 1 do
          begin
            if LGrid.Drums[C][0] > 0 then
            begin
              Inc(LWT.KickCount);
              LKickBodySamples[LKickBodyCnt] := LWT.Cells[C].Bands[1].AttackNorm;
              LKickFluxSamples[LKickBodyCnt] := LWT.Cells[C].Bands[1].PeakFlux;
              Inc(LKickBodyCnt);
            end;
            if LGrid.Drums[C][1] > 0 then Inc(LWT.SnareCount);
            if LGrid.Drums[C][2] > 0 then Inc(LWT.HatCount);
          end;
          if LKickBodyCnt >= 4 then
          begin
            SetLength(LKickBodySamples, LKickBodyCnt);
            SetLength(LKickFluxSamples, LKickBodyCnt);
            LWT.KickBodyP25 := PctDouble(LKickBodySamples, 0.25);
            LWT.KickFluxP25 := PctDouble(LKickFluxSamples, 0.25);
          end;

          { Annotate exact LCoincidentCrack / Snare gate fail reasons on kick-active cells with snare=0 }
          for C := 0 to LCount - 1 do
          begin
            if (LGrid.Drums[C][1] > 0) or (not LWT.Cells[C].Known) then Continue;
            LLow := LWT.Cells[C].Bands[0].AttackNorm;
            LBody := LWT.Cells[C].Bands[1].AttackNorm;
            LAir := LWT.Cells[C].Bands[2].AttackNorm;
            LReasons := '';
            if LWT.BandContrast[1] then
            begin
              if LBody < 0.70 then LReasons := LReasons + 'body<0.70 ';
              if LWT.Cells[C].Bands[1].BandMedRatio <= 1.5 then LReasons := LReasons + 'b1Med<=1.5 ';
              if LWT.Cells[C].Bands[1].FullSharpness < 2.6 then LReasons := LReasons + 'b1Shp<2.6 ';
              if LWT.Cells[C].Bands[2].AttackMag < LWT.Cells[C].Bands[1].AttackMag * 0.04 then LReasons := LReasons + 'airRatio<0.04 ';
            end
            else if LWT.BandContrast[0] and LWT.BandContrast[2] then
            begin
              if LGrid.Drums[C][0] > 0 then
              begin
                if LAir < 0.58 then LReasons := LReasons + 'air<0.58 ';
                if LBody < 0.58 then LReasons := LReasons + 'body<0.58 ';
                if LWT.Cells[C].Bands[1].FullSharpness < 2.3 then LReasons := LReasons + 'b1Shp<2.3 ';
                if LWT.Cells[C].Bands[1].BandMedRatio < 1.55 then LReasons := LReasons + 'b1Med<1.55 ';
                if LWT.Cells[C].Bands[2].FullSharpness < 2.4 then LReasons := LReasons + 'b2Shp<2.4 ';
                if LWT.Cells[C].Bands[2].BandMedRatio < 1.8 then LReasons := LReasons + 'b2Med<1.8 ';
                if (LKickBodyCnt >= 4) and
                   (not (((LBody >= LWT.KickBodyP25 * 1.18) and (LWT.Cells[C].Bands[1].PeakFlux >= LWT.KickFluxP25 * 1.28)) or
                         (LBody >= LWT.KickBodyP25 * 1.35))) then
                  LReasons := LReasons + 'kickBase ';
              end
              else if (LBody >= 0.45) or (LAir >= 0.45) then
              begin
                if LBody <= LLow * 1.08 then LReasons := LReasons + 'body<=1.08low ';
                if LWT.Cells[C].Bands[1].FullSharpness < 2.4 then LReasons := LReasons + 'b1Shp<2.4 ';
              end;
            end;
            LWT.Cells[C].CoincidentFailReason := Trim(LReasons);
          end;

          SetLength(LWT.PatternSummaries, Length(LCorp.DrumPatterns));
          for I := 0 to High(LCorp.DrumPatterns) do
          begin
            LP := LCorp.DrumPatterns[I];
            PK := 0; PS := 0; PH := 0; PB := 0;
            for S := 0 to 7 do
            begin
              if LP.Steps[0, S] > 0 then Inc(PK);
              if LP.Steps[1, S] > 0 then Inc(PS);
              if LP.Steps[2, S] > 0 then Inc(PH);
              if (LP.BassSteps[S] >= 1) and (LP.BassSteps[S] <= 127) then Inc(PB);
            end;
            LWT.PatternSummaries[I] := Format(
              'gp%d: w=%.3f unk=%s K(%d)=[%s] S(%d)=[%s] H(%d)=[%s] B(%d)=[%s] frames=%d..%d',
              [I, LP.Weight, BoolToStr(LP.KitUnknown, True),
               PK, FormatStepVec8(LP.Steps[0]),
               PS, FormatStepVec8(LP.Steps[1]),
               PH, FormatStepVec8(LP.Steps[2]),
               PB, FormatStepVec8(LP.BassSteps),
               LP.Example.FirstFrame, LP.Example.EndFrame]);
          end;

          Result.Windows[W] := LWT;
        finally
          LPercClip.Free;
          LHarmClip.Free;
          LClip.Free;
        end;
      end;
    finally
      LReader.Free;
    end;
  finally
    LFile.Free;
  end;
end;

function EncodeTransientTraceJSON(const ARep: TTransientTraceReport): TJSONObject;
var
  LWinsArr, LCellsArr, LPatsArr: TJSONArray;
  LWObj, LCObj: TJSONObject;
  W, C, J: Integer;
begin
  Result := TJSONObject.Create;
  Result.Add('format', TransientTraceFormat);
  Result.Add('wav_path', ExtractFileName(ARep.WavPath));
  Result.Add('sample_rate', ARep.SampleRate);
  Result.Add('start_frame', ARep.StartFrame);
  Result.Add('end_frame', ARep.EndFrame);
  LWinsArr := TJSONArray.Create;
  Result.Add('windows', LWinsArr);
  for W := 0 to High(ARep.Windows) do
  begin
    LWObj := TJSONObject.Create;
    LWinsArr.Add(LWObj);
    LWObj.Add('window_index', ARep.Windows[W].WindowIndex);
    LWObj.Add('start_frame', ARep.Windows[W].StartFrame);
    LWObj.Add('end_frame', ARep.Windows[W].EndFrame);
    LWObj.Add('tempo_bpm', ARep.Windows[W].TempoBpm);
    LWObj.Add('percussive_ratio', ARep.Windows[W].PercussiveRatio);
    LWObj.Add('kick_count', ARep.Windows[W].KickCount);
    LWObj.Add('snare_count', ARep.Windows[W].SnareCount);
    LWObj.Add('hat_count', ARep.Windows[W].HatCount);
    LWObj.Add('bass_attacks', ARep.Windows[W].BassAttacks);
    LWObj.Add('bass_holds', ARep.Windows[W].BassHolds);
    LWObj.Add('bass_rests', ARep.Windows[W].BassRests);
    LWObj.Add('band_contrast', TJSONArray.Create([
      ARep.Windows[W].BandContrast[0], ARep.Windows[W].BandContrast[1], ARep.Windows[W].BandContrast[2]]));
    LPatsArr := TJSONArray.Create;
    LWObj.Add('patterns', LPatsArr);
    for J := 0 to High(ARep.Windows[W].PatternSummaries) do
      LPatsArr.Add(ARep.Windows[W].PatternSummaries[J]);
    LCellsArr := TJSONArray.Create;
    LWObj.Add('cells', LCellsArr);
    for C := 0 to High(ARep.Windows[W].Cells) do
    begin
      LCObj := TJSONObject.Create;
      LCellsArr.Add(LCObj);
      LCObj.Add('bar', ARep.Windows[W].Cells[C].BarIndex);
      LCObj.Add('step', ARep.Windows[W].Cells[C].StepInBar);
      LCObj.Add('source_frame', ARep.Windows[W].Cells[C].SourceFrame);
      LCObj.Add('bass_action', ARep.Windows[W].Cells[C].BassAction);
      LCObj.Add('b1_offset_ms', ARep.Windows[W].Cells[C].Bands[1].PeakOffsetMs);
      LCObj.Add('b1_full_sharp', ARep.Windows[W].Cells[C].Bands[1].FullSharpness);
      LCObj.Add('b1_local_sharp', ARep.Windows[W].Cells[C].Bands[1].LocalSharpness);
      LCObj.Add('b1_norm', ARep.Windows[W].Cells[C].Bands[1].AttackNorm);
      LCObj.Add('b2_norm', ARep.Windows[W].Cells[C].Bands[2].AttackNorm);
      LCObj.Add('drums', TJSONArray.Create([
        ARep.Windows[W].Cells[C].Bands[0].ProposedVel,
        ARep.Windows[W].Cells[C].Bands[1].ProposedVel,
        ARep.Windows[W].Cells[C].Bands[2].ProposedVel]));
      LCObj.Add('fail_reason', ARep.Windows[W].Cells[C].CoincidentFailReason);
    end;
  end;
end;

function FormatTransientTraceText(const ARep: TTransientTraceReport;
  const AMaxBarsPerWindow: Integer): String;
var
  SL: TStringList;
  W, C, I, LMaxCells: Integer;
begin
  SL := TStringList.Create;
  try
    SL.Add(Format('Transient Diagnostic Trace: %s (sr=%d, frames=%d..%d, windows=%d)',
      [ExtractFileName(ARep.WavPath), ARep.SampleRate, ARep.StartFrame, ARep.EndFrame, Length(ARep.Windows)]));
    for W := 0 to High(ARep.Windows) do
    begin
      with ARep.Windows[W] do
      begin
        SL.Add(Format('=== Window %d [%d..%d] bpm=%.2f sep=%s percRatio=%.3f cells=%d bars=%d ===',
          [WindowIndex, StartFrame, EndFrame, TempoBpm, BoolToStr(HasSeparated, True),
           PercussiveRatio, CellCount, BarCount]));
        SL.Add(Format('  Proposed totals: K=%d S=%d H=%d | Bass A=%d H=%d R=%d (bassFluxMed=%.3f)',
          [KickCount, SnareCount, HatCount, BassAttacks, BassHolds, BassRests, BassFluxMed]));
        SL.Add(Format('  BandContrast=[%s,%s,%s] Crest=[%.2f,%.2f,%.2f] P90/Flr=[%.2f,%.2f,%.2f] KickBodyP25=%.3f KickFluxP25=%.4f',
          [BoolToStr(BandContrast[0], True), BoolToStr(BandContrast[1], True), BoolToStr(BandContrast[2], True),
           BandCrest[0], BandCrest[1], BandCrest[2],
           BandP90[0] / Max(1e-9, BandFloor[0]),
           BandP90[1] / Max(1e-9, BandFloor[1]),
           BandP90[2] / Max(1e-9, BandFloor[2]),
           KickBodyP25, KickFluxP25]));
        for I := 0 to High(PatternSummaries) do
          SL.Add('  ' + PatternSummaries[I]);
        SL.Add('  Bar:S | K/S/H      | B0(off,shp/loc,nrm) | B1(off,shp/loc,med,nrm) | B2(off,shp/loc,med,nrm) | Bass(act,flx) | SnareFailReason');
        LMaxCells := Min(Length(Cells), Max(1, AMaxBarsPerWindow) * 8);
        for C := 0 to LMaxCells - 1 do
          with Cells[C] do
            SL.Add(Format(
              '  %2d:%d  | %3d/%3d/%3d | %5.0fms %4.2f/%4.2f %.2f | %5.0fms %4.2f/%4.2f %4.2f %.2f | %5.0fms %4.2f/%4.2f %4.2f %.2f | %s %.2f%s | %s',
              [BarIndex, StepInBar,
               Bands[0].ProposedVel, Bands[1].ProposedVel, Bands[2].ProposedVel,
               Bands[0].PeakOffsetMs, Bands[0].FullSharpness, Bands[0].LocalSharpness, Bands[0].AttackNorm,
               Bands[1].PeakOffsetMs, Bands[1].FullSharpness, Bands[1].LocalSharpness, Bands[1].BandMedRatio, Bands[1].AttackNorm,
               Bands[2].PeakOffsetMs, Bands[2].FullSharpness, Bands[2].LocalSharpness, Bands[2].BandMedRatio, Bands[2].AttackNorm,
               BassAction, BassFlux, StrUtils.IfThen(WeakLowBand, 'w', ' '),
               CoincidentFailReason]));
      end;
    end;
    Result := SL.Text;
  finally
    SL.Free;
  end;
end;

end.
