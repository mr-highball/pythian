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

unit pythian.music.proposal;

{$mode delphi}
{$H+}

interface

uses pythian.audio, pythian.chord, pythian.music.pattern,
  pythian.music.observations, pythian.music.sound, pythian.progress;

const
  MusicalProposalVersion = 1;
  MusicalProposalPolicy = 'periodic-spectral-arrangement-bands-v3';

type
  TMusicalProposalPitchOrigin = (mppUnknown, mppSilence, mppPeriodic, mppSpectral);
  TMusicalProposalPitchOrigins = array of TMusicalProposalPitchOrigin;
  TMusicalProposalFlags = array of Boolean;
  TMusicalProposalFrames = array of TChordFrame;
  TMusicalProposalDrumCell = array[0..2] of Integer;
  TMusicalProposalDrums = array of TMusicalProposalDrumCell;
  TMusicalProposalNames = array of String;
  TProposedMusicalBlock = record
    FirstCell: Integer;
    CellCount: Integer;
  end;
  TProposedMusicalGrid = record
    Version: Integer;
    Policy: String;
    SampleRate: Integer;
    SourceFrames: Integer;
    TempoMicroseconds: Integer;
    RoleNames: TMusicalProposalNames;
    RoleOrigins: TMusicalProposalNames;
    Frames: TMusicalProposalFrames;
    Known: TMusicalProposalFlags;
    PitchOrigins: TMusicalProposalPitchOrigins;
    Drums: TMusicalProposalDrums;
    HasSound: Boolean;
    Sound: TMusicalSound;
  end;

{ Experimental arrangement, not stem separation or admitted musical truth.
  Reuses the primary pitch-span quantizer. Complete eighth-note cells use
  duration-weighted chroma to propose bass/harmony; stable periodic pitch drives
  lead where available, otherwise a marked spectral pitch-class proposal does.
  Unusable nonsilent cells remain unknown, never measured rests. Quantized
  low/mid/high positive flux proposes drum actions, not instrument identity.
  The explicit clock is supplied by the caller, not inferred by this function. }
function ProposeMusicalGrid(const AObservations: TMusicalObservations;
  const ASampleRate, ASourceFrames, ATempoMicroseconds: Integer;
  const AChannel: Integer = 0;
  const AProgress: TWorkProgressCallback = nil): TProposedMusicalGrid;
procedure ValidateProposedMusicalGrid(const AGrid: TProposedMusicalGrid;
  const AProgress: TWorkProgressCallback = nil);
function CopyProposedMusicalGrid(const AGrid: TProposedMusicalGrid): TProposedMusicalGrid;
{ A contiguous known block, preferring the largest supported length then the
  closest center to the requested cell. Excluded cells cannot be repeated.
  CellCount=0 means no supported material. No source gap is concatenated. }
function ChooseProposedMusicalBlock(const AGrid: TProposedMusicalGrid;
  const APreferredCell, AMaximumCells: Integer;
  const AExcluded: TMusicalProposalFlags = nil): TProposedMusicalBlock;

implementation

uses SysUtils, Math, pythian.time, pythian.pitch.track, pythian.analysis,
  pythian.tonal;

procedure Need(const ACondition: Boolean; const AMessage: String);
begin
  if not ACondition then
  begin
    raise EAudio.Create(AMessage);
  end;
end;

function SameTones(const ALeft, ARight: TChordTones): Boolean;
var
  I: Integer;
begin
  Result := Length(ALeft) = Length(ARight);
  if not Result then
  begin
    Exit;
  end;
  for I := 0 to High(ALeft) do
  begin
    if (ALeft[I].Pitch <> ARight[I].Pitch) or
      (ALeft[I].Velocity <> ARight[I].Velocity) then
    begin
      Exit(False);
    end;
  end;
end;

procedure ValidateProposedMusicalGrid(const AGrid: TProposedMusicalGrid;
  const AProgress: TWorkProgressCallback);
var
  I: Integer;
  J: Integer;
  K: Integer;
  LVoice: TChordVoice;
  LClock: TTempoMap;
begin
  Need((AGrid.Version = MusicalProposalVersion) and (AGrid.Policy <> ''),
    'Musical proposal version/policy is missing');
  ValidateAudioFormat(AGrid.SampleRate, 1);
  Need((AGrid.SourceFrames > 0) and
    (AGrid.SourceFrames <= MaximumMusicalObservationFrames) and
    (AGrid.SourceFrames <= Int64(AGrid.SampleRate) * MusicalObservationSeconds) and
    (AGrid.SourceFrames = Trunc(AGrid.SourceFrames)) and
    (AGrid.TempoMicroseconds >= 250000) and (AGrid.TempoMicroseconds <= 1500000) and
    (AGrid.TempoMicroseconds = Trunc(AGrid.TempoMicroseconds)),
    'Musical proposal requires bounded source extent and an explicit 40..240 BPM clock');
  Need((Length(AGrid.RoleNames) in [1..6]) and
    (Length(AGrid.RoleOrigins) = Length(AGrid.RoleNames)), 'Proposal requires named roles and actual origins');
  for I := 0 to High(AGrid.RoleNames) do
  begin
    Need((AGrid.RoleNames[I] <> '') and (AGrid.RoleOrigins[I] <> ''), 'Proposal role identity/origin is missing');
    for J := 0 to I - 1 do
    begin
      Need(AGrid.RoleNames[I] <> AGrid.RoleNames[J], 'Proposal role names repeat');
    end;
  end;
  Need((Length(AGrid.Frames) >= 1) and (Length(AGrid.Frames) <= MaximumPitchPatternCells) and
    (Length(AGrid.Known) = Length(AGrid.Frames)) and
    (Length(AGrid.PitchOrigins) = Length(AGrid.Frames)) and
    (Length(AGrid.Drums) = Length(AGrid.Frames)), 'Proposal vectors have incompatible cell counts');
  LClock := TTempoMap.Create(PitchPatternPpq, Length(AGrid.Frames) * PitchPatternStepTicks,
    [MakeTempoChange(0, AGrid.TempoMicroseconds)]);
  try
    Need(LClock.FrameAtTick(LClock.LengthTicks, AGrid.SampleRate, frCeiling) <= AGrid.SourceFrames,
      'Proposal cells exceed their measured source window');
  finally
    LClock.Free;
  end;
  for I := 0 to High(AGrid.Frames) do
  begin
    ReportWork(AProgress, 'musical_proposal_validate', wuItems, I, Length(AGrid.Frames));
    Need(AGrid.PitchOrigins[I] in [mppUnknown, mppSilence, mppPeriodic, mppSpectral], 'Invalid pitch proposal origin');
    for J := 0 to 2 do
    begin
      Need((AGrid.Drums[I][J] >= 0) and (AGrid.Drums[I][J] <= 127) and
        (AGrid.Drums[I][J] = Trunc(AGrid.Drums[I][J])), 'Invalid proposed drum velocity');
    end;
    if not AGrid.Known[I] then
    begin
      Need((Length(AGrid.Frames[I]) = 0) and (AGrid.PitchOrigins[I] = mppUnknown),
        'Unknown musical cells must omit pitched proposals');
      Continue;
    end;
    Need(Length(AGrid.Frames[I]) = Length(AGrid.RoleNames), 'Proposal frame role count differs');
    for J := 0 to High(AGrid.Frames[I]) do
    begin
      LVoice := AGrid.Frames[I][J];
      Need(LVoice.Action in [caRest, caAttack, caHold], 'Invalid proposed voice action');
      Need(((LVoice.Action = caRest) and (Length(LVoice.Tones) = 0)) or
        ((LVoice.Action <> caRest) and (Length(LVoice.Tones) in [1..12])), 'Proposal voice tones disagree with action');
      for K := 0 to High(LVoice.Tones) do
      begin
        Need((LVoice.Tones[K].Pitch >= 0) and (LVoice.Tones[K].Pitch <= 127) and
          (LVoice.Tones[K].Velocity in [1..127]) and
          (LVoice.Tones[K].Pitch = Trunc(LVoice.Tones[K].Pitch)) and
          (LVoice.Tones[K].Velocity = Trunc(LVoice.Tones[K].Velocity)), 'Proposed tone is outside MIDI bounds');
        if K > 0 then
        begin
          Need(LVoice.Tones[K].Pitch > LVoice.Tones[K - 1].Pitch,
            'Proposed tones must be unique and sorted');
        end;
      end;
      if LVoice.Action = caHold then
      begin
        Need((I > 0) and AGrid.Known[I - 1], 'A proposal hold cannot cross an unknown boundary');
        Need(SameTones(LVoice.Tones, AGrid.Frames[I - 1][J].Tones), 'Proposed hold changes active tones');
      end;
    end;
  end;
  if AGrid.HasSound then
  begin
    ValidateMusicalSound(AGrid.Sound);
  end;
  ReportWork(AProgress, 'musical_proposal_validate', wuItems, Length(AGrid.Frames), Length(AGrid.Frames));
end;

function CopyProposedMusicalGrid(const AGrid: TProposedMusicalGrid): TProposedMusicalGrid;
var
  I: Integer;
  J: Integer;
begin
  Result := AGrid;
  Result.RoleNames := Copy(AGrid.RoleNames);
  Result.RoleOrigins := Copy(AGrid.RoleOrigins);
  Result.Known := Copy(AGrid.Known);
  Result.PitchOrigins := Copy(AGrid.PitchOrigins);
  Result.Drums := Copy(AGrid.Drums);
  Result.Frames := nil;
  SetLength(Result.Frames, Length(AGrid.Frames));
  for I := 0 to High(AGrid.Frames) do
  begin
    Result.Frames[I] := Copy(AGrid.Frames[I]);
    for J := 0 to High(AGrid.Frames[I]) do
    begin
      Result.Frames[I][J].Tones := Copy(AGrid.Frames[I][J].Tones);
    end;
  end;
end;

function ChooseProposedMusicalBlock(const AGrid: TProposedMusicalGrid;
  const APreferredCell, AMaximumCells: Integer;
  const AExcluded: TMusicalProposalFlags): TProposedMusicalBlock;
var
  I: Integer;
  LFirst: Integer;
  LCount: Integer;
  LStart: Integer;
  LDistance: Integer;
  LBestDistance: Integer;
begin
  ValidateProposedMusicalGrid(AGrid);
  Need((APreferredCell >= 0) and (APreferredCell < Length(AGrid.Frames)) and
    (APreferredCell = Trunc(APreferredCell)) and (AMaximumCells >= 1) and
    (AMaximumCells <= MaximumPitchPatternCells) and (AMaximumCells = Trunc(AMaximumCells)),
    'Representative musical block requires bounded integer cells');
  Need((Length(AExcluded) = 0) or (Length(AExcluded) = Length(AGrid.Frames)),
    'Representative exclusion mask differs from the measured grid');
  Result := Default(TProposedMusicalBlock);
  LBestDistance := High(Integer);
  I := 0;
  while I < Length(AGrid.Frames) do
  begin
    if not AGrid.Known[I] or ((Length(AExcluded) > 0) and AExcluded[I]) then
    begin
      Inc(I);
      Continue;
    end;
    LFirst := I;
    while (I < Length(AGrid.Frames)) and AGrid.Known[I] and
      ((Length(AExcluded) = 0) or not AExcluded[I]) do
    begin
      Inc(I);
    end;
    LCount := Min(AMaximumCells, I - LFirst);
    LStart := Max(LFirst, Min(I - LCount, APreferredCell - LCount div 2));
    LDistance := Abs(2 * LStart + LCount - 1 - 2 * APreferredCell);
    if (LCount > Result.CellCount) or
      ((LCount = Result.CellCount) and (LDistance < LBestDistance)) then
    begin
      Result.FirstCell := LStart;
      Result.CellCount := LCount;
      LBestDistance := LDistance;
    end;
  end;
end;

function MedianDouble(const AValues: array of Double): Double;
var
  LSorted: array of Double;
  I, J, N: Integer;
  LTmp: Double;
begin
  N := Length(AValues);
  if N = 0 then Exit(0);
  SetLength(LSorted, N);
  for I := 0 to N - 1 do LSorted[I] := AValues[I];
  for I := 0 to N - 2 do
    for J := I + 1 to N - 1 do
      if LSorted[J] < LSorted[I] then
      begin
        LTmp := LSorted[I];
        LSorted[I] := LSorted[J];
        LSorted[J] := LTmp;
      end;
  Result := LSorted[N div 2];
end;

function ChromaCosineSimilarity(const A, B: TPitchClassWeights): Double;
var
  I: Integer;
  LNum, LDenA, LDenB: Double;
begin
  LNum := 0;
  LDenA := 0;
  LDenB := 0;
  for I := 0 to 11 do
  begin
    LNum := LNum + A[I] * B[I];
    LDenA := LDenA + Sqr(A[I]);
    LDenB := LDenB + Sqr(B[I]);
  end;
  if (LDenA > 1E-18) and (LDenB > 1E-18) then
    Result := LNum / Sqrt(LDenA * LDenB)
  else
    Result := 0;
end;

function ProposeMusicalGrid(const AObservations: TMusicalObservations;
  const ASampleRate, ASourceFrames, ATempoMicroseconds, AChannel: Integer;
  const AProgress: TWorkProgressCallback): TProposedMusicalGrid;
const
  CMinBandPeak: array[0..2] of Double = (0.12, 0.14, 0.10);
  CMinBandCrest: array[0..2] of Double = (4.0, 4.0, 4.2);
var
  LResult: TProposedMusicalGrid;
  LClock: TTempoMap;
  LPattern: TPitchPattern;
  LFrame: TChordFrame;
  LClasses: TPitchClassWeights;
  LBassClasses: TPitchClassWeights;
  LBandMax, LBandMed, LBandCrest: array[0..2] of Double;
  LFeature: TAudioFeature;
  LHarmFeat, LBassFeat: TAudioFeature;
  LUseSep: Boolean;
  LFirst: Integer;
  LLast: Integer;
  LCell: Integer;
  I: Integer;
  J: Integer;
  K: Integer;
  LCount: Integer;
  LChosen: Integer;
  LBest: Integer;
  LBassBest: Integer;
  LLeadBest: Integer;
  LStart: Integer;
  LEnd: Integer;
  LOwnedStart: Integer;
  LOwnedEnd: Integer;
  LOverlap: Integer;
  LWeight: Double;
  LPower: Double;
  LBassPower: Double;
  LMaximumRms: Double;
  LRms: Double;
  LBassRms: Double;
  LPrevRms: Double;
  LPrevBassRms: Double;
  LRmsRise: Double;
  LBassRmsRise: Double;
  LFlux: Double;
  LBassFlux: Double;
  LHarmFluxMed: Double;
  LBassFluxMed: Double;
  LChromaSim: Double;
  LTotal: Double;
  LMaximum: Double;
  LBassTotal: Double;
  LBassMax: Double;
  LVelocity: Integer;
  LBassVel: Integer;
  LLead: Integer;
  LBass: Integer;
  LSelected: array[0..11] of Boolean;
  LOnset: Boolean;
  LBassOnset: Boolean;
  LPeriodic: Boolean;
  LDrumRatio: Double;
  LBandHops: Integer;
  LCellRms: array of Double;
  LCellBassRms: array of Double;
  LCellPower: array of Double;
  LCellBassPower: array of Double;
  LCellHarmFlux: array of Double;
  LCellBassFlux: array of Double;
  LCellChroma: array of TPitchClassWeights;
  LCellBassChroma: array of TPitchClassWeights;
  LCellBandPeak: array of array[0..2] of Double;
  LCellBandMean: array of array[0..2] of Double;
  LBandSamples: array of Double;
  LFluxSamples: array of Double;
  LBassFluxSamples: array of Double;
  LActiveCount: Integer;
  LPrevActiveCell: Integer;
  LPrevBassBest: Integer;
  LCanHoldPrev: Boolean;
  LWideBand: Boolean;
  LMinPeak, LMinCrest, LMinSharp, LMinRelMax: Double;
  procedure Voice(const AIndex: Integer; const APitches: array of Integer;
    const AVel: Integer; const ARoleOnset: Boolean; const AAllowHysteresisHold: Boolean);
  var
    P: Integer;
  begin
    LFrame[AIndex].Action := caAttack;
    SetLength(LFrame[AIndex].Tones, Length(APitches));
    for P := 0 to High(APitches) do
    begin
      LFrame[AIndex].Tones[P].Pitch := APitches[P];
      LFrame[AIndex].Tones[P].Velocity := AVel;
    end;
    if (LCell > 0) and LResult.Known[LCell - 1] and not ARoleOnset and
      (LResult.Frames[LCell - 1][AIndex].Action <> caRest) then
    begin
      if SameTones(LFrame[AIndex].Tones, LResult.Frames[LCell - 1][AIndex].Tones) then
      begin
        LFrame[AIndex].Action := caHold;
      end
      else if AAllowHysteresisHold and
        (Length(LFrame[AIndex].Tones) = Length(LResult.Frames[LCell - 1][AIndex].Tones)) and
        (Length(LFrame[AIndex].Tones) = 1) and
        (LFrame[AIndex].Tones[0].Pitch = LResult.Frames[LCell - 1][AIndex].Tones[0].Pitch) then
      begin
        // Preserve sustained pitch across slight RMS velocity tier wobble
        LFrame[AIndex].Tones := Copy(LResult.Frames[LCell - 1][AIndex].Tones);
        LFrame[AIndex].Action := caHold;
      end;
    end;
  end;
begin
  Need((ASampleRate >= 8000) and (ASampleRate <= 192000) and
    (ASampleRate = Trunc(ASampleRate)) and (ASourceFrames = Trunc(ASourceFrames)) and
    (ASourceFrames > 0) and (ASourceFrames <= MaximumMusicalObservationFrames) and
    (ASourceFrames <= Int64(ASampleRate) * MusicalObservationSeconds), 'Proposal requires bounded measured audio');
  Need((ATempoMicroseconds >= 250000) and (ATempoMicroseconds <= 1500000) and
    (ATempoMicroseconds = Trunc(ATempoMicroseconds)), 'Proposal clock must be 40..240 BPM');
  Need((AChannel >= 0) and (AChannel < Length(AObservations.ChannelPitches)) and
    (AChannel = Trunc(AChannel)), 'Choose a measured pitch channel');
  { Validate feature geometry through the primary duration-weighting contract. }
  FeaturePitchClassWeights(AObservations.Features,
    AObservations.AnalysisOptions, ASourceFrames, True);
  Need(Length(AObservations.Bands) = 3, 'Proposal requires the shared low/mid/high band measurements');
  LMaximumRms := 0;
  for I := 0 to High(AObservations.Features) do
  begin
    LMaximumRms := Max(LMaximumRms, AObservations.Features[I].Rms);
  end;
  LUseSep := AObservations.HasSeparatedFeatures and
    (AObservations.PercussiveRatio >= 0.10) and
    (Length(AObservations.HarmonicFeatures) = Length(AObservations.Features)) and
    (Length(AObservations.BassFeatures) = Length(AObservations.Features)) and
    (Length(AObservations.PercussiveBands) = 3);
  for J := 0 to 2 do
  begin
    LBandMax[J] := 0;
    Need(Length(AObservations.Bands[J].PositiveFlux) = Length(AObservations.Features), 'Band measurements differ from feature count');
    SetLength(LBandSamples, Length(AObservations.Features));
    for I := 0 to High(AObservations.Features) do
    begin
      RequireFinite(AObservations.Bands[J].PositiveFlux[I], 'Band flux');
      Need(AObservations.Bands[J].PositiveFlux[I] >= 0, 'Band flux must be nonnegative');
      if LUseSep and (Length(AObservations.PercussiveBands[J].PositiveFlux) = Length(AObservations.Features)) then
        LBandSamples[I] := AObservations.PercussiveBands[J].PositiveFlux[I]
      else
        LBandSamples[I] := AObservations.Bands[J].PositiveFlux[I];
      LBandMax[J] := Max(LBandMax[J], LBandSamples[I]);
    end;
    LBandMed[J] := MedianDouble(LBandSamples);
    if LBandMed[J] > 1E-6 then
      LBandCrest[J] := LBandMax[J] / LBandMed[J]
    else if LBandMax[J] > 0 then
      LBandCrest[J] := 100.0
    else
      LBandCrest[J] := 0;
  end;
  Need((AObservations.Bands[0].LowerHz = 0) and (AObservations.Bands[0].UpperHz = 200) and
    (AObservations.Bands[1].LowerHz = 200) and (AObservations.Bands[1].UpperHz = 2000) and
    (AObservations.Bands[2].LowerHz = 2000) and (AObservations.Bands[2].UpperHz = ASampleRate / 2),
    'Musical proposal band meanings differ from the measurement policy');
  LResult := Default(TProposedMusicalGrid);
  LResult.Version := MusicalProposalVersion;
  LResult.Policy := MusicalProposalPolicy;
  LResult.SampleRate := ASampleRate;
  LResult.SourceFrames := ASourceFrames;
  LResult.TempoMicroseconds := ATempoMicroseconds;
  LResult.RoleNames := ['bass', 'harmony-voice', 'lead'];
  LResult.RoleOrigins := ['Arranged bass from spectral pitch class',
    'Spectral harmony candidates', 'Periodic pitch or marked spectral lead candidate'];
  LPattern := nil;
  if (AObservations.PitchFrames > 0) and
    (Int64(AObservations.PitchFrames) * 2000000 >= Int64(MusicalPitchRate) * ATempoMicroseconds) then
  begin
    LPattern := QuantizePitchPattern(AObservations.ChannelPitches[AChannel], MusicalPitchRate,
      AObservations.PitchFrames, ATempoMicroseconds);
  end;
  LClock := TTempoMap.Create(PitchPatternPpq, MaximumPitchPatternCells * PitchPatternStepTicks,
    [MakeTempoChange(0, ATempoMicroseconds)]);
  try
    Need(LClock.FrameAtTick(LClock.LengthTicks, ASampleRate, frCeiling) >= ASourceFrames, 'Proposal exceeds its finite grid budget');
    LCount := LClock.NextGridTick(ASourceFrames, ASampleRate, PitchPatternStepTicks) div PitchPatternStepTicks;
    if LClock.FrameAtTick(LCount * PitchPatternStepTicks, ASampleRate, frCeiling) > ASourceFrames then
    begin
      Dec(LCount);
    end;
    Need(LCount > 0, 'Audio does not contain one complete musical cell');
    SetLength(LResult.Frames, LCount);
    SetLength(LResult.Known, LCount);
    SetLength(LResult.PitchOrigins, LCount);
    SetLength(LResult.Drums, LCount);

    // Pass 1: Aggregate cell-level acoustic measurements and robust baselines
    SetLength(LCellRms, LCount);
    SetLength(LCellBassRms, LCount);
    SetLength(LCellPower, LCount);
    SetLength(LCellBassPower, LCount);
    SetLength(LCellHarmFlux, LCount);
    SetLength(LCellBassFlux, LCount);
    SetLength(LCellChroma, LCount);
    SetLength(LCellBassChroma, LCount);
    SetLength(LCellBandPeak, LCount);
    SetLength(LCellBandMean, LCount);
    SetLength(LFluxSamples, LCount);
    SetLength(LBassFluxSamples, LCount);
    LActiveCount := 0;

    for LCell := 0 to LCount - 1 do
    begin
      LStart := LClock.FrameAtTick(LCell * PitchPatternStepTicks, ASampleRate, frCeiling);
      LEnd := LClock.FrameAtTick((LCell + 1) * PitchPatternStepTicks, ASampleRate, frCeiling);
      LClasses := Default(TPitchClassWeights);
      LBassClasses := Default(TPitchClassWeights);
      LPower := 0;
      LBassPower := 0;
      LWeight := 0;
      LFlux := 0;
      LBassFlux := 0;
      LBandHops := 0;
      for J := 0 to 2 do
      begin
        LCellBandPeak[LCell][J] := 0;
        LCellBandMean[LCell][J] := 0;
      end;
      LFirst := LStart div AObservations.AnalysisOptions.HopFrames;
      LLast := Min(High(AObservations.Features), (LEnd - 1) div AObservations.AnalysisOptions.HopFrames);
      for I := LFirst to LLast do
      begin
        LFeature := AObservations.Features[I];
        if LUseSep then
        begin
          LHarmFeat := AObservations.HarmonicFeatures[I];
          LBassFeat := AObservations.BassFeatures[I];
        end
        else
        begin
          LHarmFeat := LFeature;
          LBassFeat := LFeature;
        end;
        LOwnedStart := Max(LStart, LFeature.StartFrame);
        LOwnedEnd := Min(LEnd, Min(ASourceFrames,
          LFeature.StartFrame + AObservations.AnalysisOptions.HopFrames));
        LOverlap := Max(0, LOwnedEnd - LOwnedStart);
        LWeight := LWeight + LOverlap;
        LPower := LPower + Sqr(LFeature.Rms) * LOverlap;
        LBassPower := LBassPower + Sqr(LBassFeat.Rms) * LOverlap;
        for J := 0 to 11 do
        begin
          LClasses[J] := LClasses[J] + LHarmFeat.Chroma[J] * LOverlap;
          LBassClasses[J] := LBassClasses[J] + LBassFeat.Chroma[J] * LOverlap;
        end;
        LFlux := Max(LFlux, LHarmFeat.Flux);
        LBassFlux := Max(LBassFlux, LBassFeat.Flux);
        Inc(LBandHops);
        for J := 0 to 2 do
        begin
          if LUseSep and (Length(AObservations.PercussiveBands[J].PositiveFlux) = Length(AObservations.Features)) then
          begin
            LCellBandPeak[LCell][J] := Max(LCellBandPeak[LCell][J], AObservations.PercussiveBands[J].PositiveFlux[I]);
            LCellBandMean[LCell][J] := LCellBandMean[LCell][J] + AObservations.PercussiveBands[J].PositiveFlux[I];
          end
          else
          begin
            LCellBandPeak[LCell][J] := Max(LCellBandPeak[LCell][J], AObservations.Bands[J].PositiveFlux[I]);
            LCellBandMean[LCell][J] := LCellBandMean[LCell][J] + AObservations.Bands[J].PositiveFlux[I];
          end;
        end;
      end;
      if LBandHops > 0 then
        for J := 0 to 2 do
          LCellBandMean[LCell][J] := LCellBandMean[LCell][J] / LBandHops;
      LCellPower[LCell] := LPower;
      LCellBassPower[LCell] := LBassPower;
      if LWeight > 0 then
      begin
        LCellRms[LCell] := Sqrt(LPower / LWeight);
        LCellBassRms[LCell] := Sqrt(LBassPower / LWeight);
      end
      else
      begin
        LCellRms[LCell] := 0;
        LCellBassRms[LCell] := 0;
      end;
      LCellHarmFlux[LCell] := LFlux;
      LCellBassFlux[LCell] := LBassFlux;
      LCellChroma[LCell] := LClasses;
      LCellBassChroma[LCell] := LBassClasses;
      if LCellRms[LCell] > AObservations.AnalysisOptions.SilenceRms then
      begin
        LFluxSamples[LActiveCount] := LFlux;
        LBassFluxSamples[LActiveCount] := LBassFlux;
        Inc(LActiveCount);
      end;
    end;
    SetLength(LFluxSamples, LActiveCount);
    SetLength(LBassFluxSamples, LActiveCount);
    LHarmFluxMed := MedianDouble(LFluxSamples);
    LBassFluxMed := MedianDouble(LBassFluxSamples);

    // Pass 2: Role articulation (Attack / Hold / Rest) and crest-gated percussion
    LWideBand := LUseSep and (ASampleRate >= 16000);
    LPrevActiveCell := -1;
    LPrevBassBest := -1;
    for LCell := 0 to LCount - 1 do
    begin
      ReportWork(AProgress, 'musical_propose_cells', wuItems, LCell, LCount);
      LRms := LCellRms[LCell];
      LBassRms := LCellBassRms[LCell];
      LPower := LCellPower[LCell];
      LBassPower := LCellBassPower[LCell];
      LFlux := LCellHarmFlux[LCell];
      LBassFlux := LCellBassFlux[LCell];
      LClasses := LCellChroma[LCell];
      LBassClasses := LCellBassChroma[LCell];

      if LRms <= AObservations.AnalysisOptions.SilenceRms then
      begin
        LResult.Known[LCell] := True;
        LResult.PitchOrigins[LCell] := mppSilence;
        SetLength(LResult.Frames[LCell], 3);
        LPrevActiveCell := -1;
        LPrevBassBest := -1;
        Continue;
      end;
      LTotal := 0;
      LMaximum := 0;
      LBest := 0;
      LBassTotal := 0;
      LBassMax := 0;
      LBassBest := 0;
      for J := 0 to 11 do
      begin
        LTotal := LTotal + LClasses[J];
        if LClasses[J] > LMaximum then
        begin
          LMaximum := LClasses[J];
          LBest := J;
        end;
        LBassTotal := LBassTotal + LBassClasses[J];
        if LBassClasses[J] > LBassMax then
        begin
          LBassMax := LBassClasses[J];
          LBassBest := J;
        end;
      end;
      if (LTotal <= 0) or (LMaximum / LTotal < 0.12) then
      begin
        LPrevActiveCell := -1;
        LPrevBassBest := -1;
        Continue;
      end;
      if (not LUseSep) or (LBassTotal <= 0) or (LBassMax / LBassTotal < 0.16) or
        (LBassPower < LPower * 0.08) then
        LBassBest := LBest;

      if LWideBand then
      begin
        // Two clean musical dynamic tiers on wide-band recordings: preserves dynamic
        // contrast & healthy output RMS while avoiding sparse context-token fragmentation.
        if LRms >= LMaximumRms * 0.58 then
          LVelocity := 112
        else
          LVelocity := 80;
        if LBassRms >= LMaximumRms * 0.48 then
          LBassVel := 112
        else
          LBassVel := 80;
      end
      else
      begin
        LVelocity := 48;
        if LRms >= LMaximumRms * 0.35 then
          LVelocity := 80;
        if LRms >= LMaximumRms * 0.7 then
          LVelocity := 112;
        LBassVel := LVelocity;
        if LUseSep and (LMaximumRms > 0) then
        begin
          if LBassRms >= LMaximumRms * 0.55 then
            LBassVel := 112
          else if LBassRms >= LMaximumRms * 0.25 then
            LBassVel := 80
          else
            LBassVel := 48;
        end;
      end;

      LCanHoldPrev := (LCell > 0) and LResult.Known[LCell - 1] and (LPrevActiveCell = LCell - 1);
      if LCanHoldPrev then
      begin
        LChromaSim := ChromaCosineSimilarity(LCellChroma[LCell - 1], LClasses);
        LPrevRms := Max(1E-6, LCellRms[LCell - 1]);
        LPrevBassRms := Max(1E-6, LCellBassRms[LCell - 1]);
        LRmsRise := LRms / LPrevRms;
        LBassRmsRise := LBassRms / LPrevBassRms;
      end
      else
      begin
        LChromaSim := 0;
        LRmsRise := 2.0;
        LBassRmsRise := 2.0;
      end;

      if LUseSep then
      begin
        // Real polyphonic recording: trigger harmonic attack on genuine spectral change or transient spike,
        // allowing sustained chords and pads to emit caHold across steady harmonic spans.
        LOnset := (not LCanHoldPrev) or
          (LChromaSim < 0.86) or
          ((LFlux >= Max(0.24, LHarmFluxMed * 1.45)) and (LRmsRise >= 1.15)) or
          (LFlux >= Max(0.36, LHarmFluxMed * 1.95));
        if LWideBand then
          LBassOnset := LOnset or (LBassBest <> LPrevBassBest) or (LBassRmsRise >= 1.38)
        else
          LBassOnset := (not LCanHoldPrev) or
            (LChromaSim < 0.84) or
            (LBassRmsRise >= 1.24) or
            (LBassFlux >= Max(0.28, LBassFluxMed * 1.55));
      end
      else
      begin
        LOnset := LFlux >= 0.12;
        LBassOnset := LOnset;
      end;

      // Distinct spectral lead tone if a strong upper pitch class differs from bass root
      LLeadBest := LBest;
      if LUseSep then
      begin
        for J := 0 to 11 do
          if (J <> LBassBest) and (LClasses[J] >= LMaximum * 0.55) and
            ((LLeadBest = LBassBest) or (LClasses[J] > LClasses[LLeadBest])) then
            LLeadBest := J;
      end;
      if LWideBand and (AObservations.MeanCentroidHz < 2400.0) then
        LLead := 60 + LLeadBest
      else if LUseSep and (AObservations.MeanCentroidHz < 1150.0) then
        LLead := 60 + LLeadBest
      else
        LLead := 72 + LLeadBest;
      LPeriodic := (LCell < Length(LPattern)) and (LPattern[LCell].Kind = pskPitch);
      LResult.PitchOrigins[LCell] := mppSpectral;
      if LPeriodic then
      begin
        LLead := LPattern[LCell].Note;
        if LWideBand then
        begin
          while LLead < 55 do Inc(LLead, 12);
          while LLead > 76 do Dec(LLead, 12);
        end;
        if LPattern[LCell].Attack then
          LOnset := True;
        LResult.PitchOrigins[LCell] := mppPeriodic;
      end;
      LBass := 36 + LBassBest;
      LFrame := nil;
      SetLength(LFrame, 3);

      // Voice 0: Bass (may rest cleanly during bassless airy pad intros on wide-band mixes)
      if LWideBand and
        (LBassPower < LPower * 0.025) and (LBassRms < LMaximumRms * 0.06) then
      begin
        LFrame[0].Action := caRest;
        LFrame[0].Tones := nil;
      end
      else
        Voice(0, [LBass], LBassVel, LBassOnset, LUseSep);

      // Voice 2: Lead (rests when warm polyphonic pad lacks a distinct lead contour)
      if LUseSep and (not LPeriodic) and (AObservations.MeanCentroidHz < 950.0) and
        ((LLeadBest = LBassBest) or (LClasses[LLeadBest] < LMaximum * 0.60)) and
        (not LOnset) then
      begin
        if LCanHoldPrev and (LResult.Frames[LCell - 1][2].Action <> caRest) and (LChromaSim >= 0.90) then
        begin
          LFrame[2].Tones := Copy(LResult.Frames[LCell - 1][2].Tones);
          LFrame[2].Action := caHold;
        end
        else
        begin
          LFrame[2].Action := caRest;
          LFrame[2].Tones := nil;
        end;
      end
      else if LUseSep and (not LPeriodic) and LCanHoldPrev and (not LOnset) and
        (LResult.Frames[LCell - 1][2].Action <> caRest) and (LChromaSim >= 0.88) then
      begin
        LFrame[2].Tones := Copy(LResult.Frames[LCell - 1][2].Tones);
        LFrame[2].Action := caHold;
      end
      else
        Voice(2, [LLead], LVelocity, LOnset and (LPeriodic or (LChromaSim < 0.88) or (LRmsRise >= 1.18)), LUseSep);

      // Voice 1: Harmony / Chords (sustains cleanly via chroma stability hysteresis)
      if LUseSep and LCanHoldPrev and (not LOnset) and (LChromaSim >= 0.86) and
        (LResult.Frames[LCell - 1][1].Action <> caRest) then
      begin
        LFrame[1].Tones := Copy(LResult.Frames[LCell - 1][1].Tones);
        LFrame[1].Action := caHold;
      end
      else
      begin
        for J := 0 to 11 do
          LSelected[J] := False;
        for K := 0 to 2 do
        begin
          LChosen := -1;
          for J := 0 to 11 do
            if not LSelected[J] and ((LChosen < 0) or (LClasses[J] > LClasses[LChosen])) then
              LChosen := J;
          if (LChosen < 0) or (LClasses[LChosen] < LMaximum * 0.35) then
            Break;
          LSelected[LChosen] := True;
        end;
        LFrame[1].Tones := nil;
        for J := 0 to 11 do
          if LSelected[J] then
          begin
            I := Length(LFrame[1].Tones);
            SetLength(LFrame[1].Tones, I + 1);
            LFrame[1].Tones[I].Pitch := 60 + J;
            LFrame[1].Tones[I].Velocity := LVelocity;
          end;
        LFrame[1].Action := caAttack;
        if (LCell > 0) and LResult.Known[LCell - 1] and not LOnset and
          SameTones(LFrame[1].Tones, LResult.Frames[LCell - 1][1].Tones) then
          LFrame[1].Action := caHold;
      end;

      LResult.Frames[LCell] := LFrame;
      LResult.Known[LCell] := True;
      LPrevActiveCell := LCell;
      LPrevBassBest := LBassBest;

      // Percussion: within-cell impulse sharpness & window crest-gated on real polyphonic audio
      // (preserves steady 8th-note hats and 4-on-the-floor kicks while suppressing flat synth pads)
      for J := 0 to 2 do
      begin
        if LUseSep then
        begin
          if LWideBand then
          begin
            if J = 0 then begin LMinPeak := 0.14; LMinCrest := 5.0; LMinSharp := 4.4; LMinRelMax := 0.42; end
            else if J = 1 then begin LMinPeak := 0.16; LMinCrest := 5.0; LMinSharp := 4.0; LMinRelMax := 0.42; end
            else begin LMinPeak := 0.14; LMinCrest := 6.0; LMinSharp := 4.2; LMinRelMax := 0.48; end;
          end
          else
          begin
            LMinPeak := CMinBandPeak[J];
            LMinCrest := CMinBandCrest[J];
            LMinSharp := 1.65;
            LMinRelMax := 0.36;
          end;
          if (LBandMax[J] >= LMinPeak) and (LBandCrest[J] >= LMinCrest) then
          begin
            if (LCellBandPeak[LCell][J] >= LBandMax[J] * LMinRelMax) and
              (LCellBandPeak[LCell][J] >= LBandMed[J] * 2.2) and
              (LCellBandPeak[LCell][J] >= LCellBandMean[LCell][J] * LMinSharp) then
            begin
              LDrumRatio := Min(1.0, LCellBandPeak[LCell][J] / LBandMax[J]);
              if LDrumRatio >= 0.78 then
                LResult.Drums[LCell][J] := 112
              else if LDrumRatio >= 0.58 then
                LResult.Drums[LCell][J] := 84
              else
                LResult.Drums[LCell][J] := 56;
            end;
          end;
        end
        else if (LBandMax[J] > 0) and (LCellBandPeak[LCell][J] >= LBandMax[J] * 0.25) then
        begin
          LDrumRatio := Min(1.0, LCellBandPeak[LCell][J] / LBandMax[J]);
          if LDrumRatio >= 0.72 then
            LResult.Drums[LCell][J] := 112
          else if LDrumRatio >= 0.38 then
            LResult.Drums[LCell][J] := 84
          else
            LResult.Drums[LCell][J] := 56;
        end;
      end;
    end;
  finally
    LClock.Free;
  end;
  LResult.HasSound := ProposeMusicalSound(AObservations.MeanCentroidHz,
    AObservations.MinimumRms, AObservations.MaximumRms, LResult.Sound);
  ValidateProposedMusicalGrid(LResult, AProgress);
  Result := LResult;
end;

end.
