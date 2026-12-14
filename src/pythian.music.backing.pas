(*
Copyright (c) 2026 mr-highball
SPDX-License-Identifier: LicenseRef-Pythian-NC-1.0
Pythian - noncommercial research and use with attribution.
Commercial use requires written permission. See LICENSE and NOTICE.md.
*)

unit pythian.music.backing;

{$mode objfpc}{$H+}

interface

uses pythian.audio, pythian.music.proposal, pythian.progress;

{ Experimental. A bounded loss of low and lower-mid energy with sustained
  treble is evidence for a possible break, never identification of a stem.
  The caller decides which pitched observations can support this reading. }
function MeasureBackingBreaks(const AClip: TAudioClip;
  const AOffsets: TMusicalCellOffsets;
  const AProgress: TWorkProgressCallback = nil): TMusicalProposalFlags;

procedure MeasureBackingPerformance(const AClip: TAudioClip;
  var AGrid: TProposedMusicalGrid;
  const AProgress: TWorkProgressCallback = nil);

function MeasureHatDecays(const AClip: TAudioClip; const AGrid: TProposedMusicalGrid;
  const AProgress: TWorkProgressCallback = nil): THatDecays;

implementation

uses Math, pythian.chord, pythian.fourier;

type
  TCellPower = record
    Low, LowerMid, Middle, Total: Double;
  end;

  TBackingFilters = record
    Low, LowerMid, Middle, FilteredLow, FilteredLowerMid, FilteredMid: Double;
  end;

  TBackingSpectrum = record
    Size, First, Last: Integer;
    Window, Re, Im, Power: TFourierValues;
  end;

procedure PrepareSpectrum(var ASpectrum: TBackingSpectrum;
  const ARate, AFromHz, AToHz: Integer; const AWindowMS: Integer = 64);
var
  I: Integer;
begin
  with ASpectrum do
  begin
    Size := 256;
    while (Size < MaximumFourierSize) and (Size < ARate * (AWindowMS * 0.001)) do
      Size := Size * 2;
    First := Max(1, Ceil(AFromHz * ToFloat64(Size) / ARate));
    Last := Min(Size div 2, Floor(AToHz * ToFloat64(Size) / ARate));
    SetLength(Window, Size);
    SetLength(Re, Size);
    SetLength(Im, Size);
    SetLength(Power, Last + 1);
    for I := 0 to Size - 1 do Window[I] := PeriodicHannWeight(I, Size);
  end;
end;

procedure ReadSpectrum(var ASpectrum: TBackingSpectrum;
  const AClip: TAudioClip; const ACenter: Int64);
var
  J, C: Integer;
  LAt: Int64;
begin
  with ASpectrum do
  begin
    for J := First to Last do Power[J] := 0;
    for C := 0 to AClip.Channels - 1 do
    begin
      for J := 0 to Size - 1 do
      begin
        LAt := ACenter - Size div 2 + J;
        if (LAt >= 0) and (LAt < AClip.FrameCount) then
          Re[J] := AClip.SampleAt(LAt, C) * Window[J]
        else Re[J] := 0;
        Im[J] := 0;
      end;
      Fourier(Re, Im);
      for J := First to Last do Power[J] := Power[J] + Sqr(Re[J]) + Sqr(Im[J]);
    end;
  end;
end;

{ Experimental articulation evidence for an existing top-lane proposal.
  Use a short window to separate the attack from the ringing metal. A
  sustained guitar, a bright tonal partial, or a second attack in the
  tail must not turn missing evidence into a pedal instruction. }
function MeasureHatDecays(const AClip: TAudioClip; const AGrid: TProposedMusicalGrid;
  const AProgress: TWorkProgressCallback): THatDecays;
const
  Search = 8;  // 10 ms hops on either side of the proposed attack
var
  Spectrum: TBackingSpectrum;
  Edge: array[0..3] of Integer;
  Level, Spread: array[-Search - 6..Search + 13, 0..2] of Double;
  Cell, Hop: Integer;

  function Mean(const Band, First, Last: Integer): Double;
  var
    I: Integer;
  begin
    Result := 0;
    for I := First to Last do Result := Result + Level[I, Band];
    Result := Result / (Last - First + 1);
  end;

  function Observe(const Center, Stop: Int64): THatDecay;
  var
    T, B, K, Peak, N, Radius: Integer;
    M, PowerSum, Rise, Best, Attack, Early, Late: Double;
  begin
    Result := hdUnknown;
    Radius := Min(Search, (Stop - Center) div (2 * Hop));
    if (Center < (Radius + 6) * Hop + Spectrum.Size div 2) or
       (Stop - Center < 13 * Hop + Spectrum.Size div 2) then Exit;
    for T := -Radius - 6 to Radius + 13 do
    begin
      ReadSpectrum(Spectrum, AClip, Center + T * Hop);
      for B := 0 to 2 do
      begin
        M := 0;
        PowerSum := 0;
        N := Edge[B + 1] - Edge[B];
        for K := Edge[B] to Edge[B + 1] - 1 do
        begin
          M := M + Sqrt(Spectrum.Power[K]);
          PowerSum := PowerSum + Spectrum.Power[K];
        end;
        Level[T, B] := 20 * Log10(M / N + 1e-9);
        Spread[T, B] := Sqr(M) / (N * PowerSum + 1e-12);
      end;
    end;
    Best := 0;
    Peak := 0;
    for T := -Radius to Radius do
    begin
      Rise := Min(Mean(1, T, T + 1) - Mean(1, T - 6, T - 3),
                  Mean(2, T, T + 1) - Mean(2, T - 6, T - 3));
      if Rise > Best then
      begin
        Peak := T;
        Best := Rise;
      end;
    end;
    if (Best < 5) or (Center + (Peak + 13) * Hop + Spectrum.Size div 2 > Stop) or
       (Mean(2, Peak, Peak + 2) < Mean(1, Peak, Peak + 2) - 8) or
       (Mean(2, Peak, Peak + 2) < Mean(0, Peak, Peak + 2) - 12) then Exit;
    Early := 0;
    Late := 0;
    for B := 1 to 2 do
    begin
      Attack := Mean(B, Peak, Peak + 2);
      if (Attack < -55) or (Spread[Peak + 1, B] < 0.45) then Exit;
      for T := Peak + 4 to Peak + 11 do
        if Mean(B, T, T + 2) - Mean(B, T - 3, T - 1) > 4 then Exit;
      Early := Max(Early, Attack - Mean(B, Peak + 5, Peak + 8));
      Late := Max(Late, Attack - Mean(B, Peak + 10, Peak + 13));
    end;
    if Late < 3 then Exit;
    if (Early <= 8) and (Late <= 18) then Result := hdRinging
    else if Early >= 10 then Result := hdShort;
  end;

begin
  Result := nil;
  if (AClip = nil) or (Length(AGrid.CellOffsets) <> Length(AGrid.Frames) + 1) then Exit;
  SetLength(Result, Length(AGrid.Frames));
  if (AClip.SampleRate < 32000) or (Length(AGrid.Known) <> Length(Result)) or
     (Length(AGrid.Drums) <> Length(Result)) then Exit;
  PrepareSpectrum(Spectrum, AClip.SampleRate, 4100, 14500, 20);
  Edge[0] := Spectrum.First;
  Edge[1] := Round(6200 * Spectrum.Size / AClip.SampleRate);
  Edge[2] := Round(9400 * Spectrum.Size / AClip.SampleRate);
  Edge[3] := Spectrum.Last + 1;
  Hop := Round(AClip.SampleRate * 0.010);
  for Cell := 0 to High(Result) do
    if AGrid.Known[Cell] and (AGrid.Drums[Cell][2] > 0) and
       (AGrid.Drums[Cell][1] = 0) and (AGrid.CellOffsets[Cell] >= 0) and
       (AGrid.CellOffsets[Cell + 1] > AGrid.CellOffsets[Cell]) and
       (AGrid.CellOffsets[Cell + 1] <= AClip.FrameCount) then
    begin
      ReportWork(AProgress, 'hat_decays', wuFrames, AGrid.CellOffsets[Cell], AClip.FrameCount);
      Result[Cell] := Observe(AGrid.CellOffsets[Cell], AGrid.CellOffsets[Cell + 1]);
    end;
  ReportWork(AProgress, 'hat_decays', wuFrames, AClip.FrameCount, AClip.FrameCount);
end;

{ A bass stop can pull both filtered meters down even when another
  instrument sustains a note. Compare the lower partials present at
  two points before the break to those surviving both opening steps. }
function LowerVoiceContinues(const AClip: TAudioClip; const AOffsets: TMusicalCellOffsets;
  const AFirst: Integer; var ASpectrum: TBackingSpectrum): Boolean;
var
  I: Integer;
  LReference, LRemaining: TFourierValues;
  LTotal, LKept: Double;

  procedure SampleAt(const AStep, ANum, ADen: Integer);
  begin
    ReadSpectrum(ASpectrum, AClip, AOffsets[AStep] +
      (AOffsets[AStep + 1] - AOffsets[AStep]) * ANum div ADen);
  end;

begin
  Result := False;
  if (AFirst < 1) or (AFirst + 2 > High(AOffsets)) then Exit;
  if ASpectrum.Size = 0 then PrepareSpectrum(ASpectrum, AClip.SampleRate, 160, 500);
  for I := AFirst - 1 to AFirst + 1 do
    if AOffsets[I + 1] - AOffsets[I] < 2 * ASpectrum.Size then Exit;

  SampleAt(AFirst - 1, 1, 3);
  LReference := Copy(ASpectrum.Power);
  SampleAt(AFirst - 1, 2, 3);
  LTotal := 0;
  for I := ASpectrum.First to ASpectrum.Last do
  begin
    LReference[I] := Min(LReference[I], ASpectrum.Power[I]);
    LTotal := LTotal + LReference[I];
  end;
  if LTotal < 1E-6 * Sqr(ToFloat64(ASpectrum.Size)) * AClip.Channels then Exit;
  SampleAt(AFirst, 5, 8);
  LRemaining := Copy(ASpectrum.Power);
  SampleAt(AFirst + 1, 5, 8);
  LKept := 0;
  for I := ASpectrum.First to ASpectrum.Last do
    LKept := LKept + Min(LReference[I], Min(LRemaining[I], ASpectrum.Power[I]));
  Result := LKept >= 0.5 * LTotal;
end;

function Contrast(const ACell, ABody: TCellPower): Boolean;
begin
  { Require a 9 dB bass drop. A lead can carry the upper part of the
    600 Hz band through a stop. In that case require at least 3 dB of
    broad mid loss and 5 dB below 360 Hz. Keep the relative-power
    checks so pulling a fader down cannot create a break. }
  Result := (ABody.Total > 1e-10) and (ACell.Total >= 0.10 * ABody.Total) and
    (ACell.Low < 0.126 * ABody.Low) and
    (ACell.Low * ABody.Total < 0.32 * ABody.Low * ACell.Total) and
    (ACell.Middle * ABody.Total < 0.72 * ABody.Middle * ACell.Total) and
    ((ACell.Middle < 0.316 * ABody.Middle) or
     ((ACell.Middle < 0.5 * ABody.Middle) and
      (ACell.LowerMid < 0.316 * ABody.LowerMid) and
      (ACell.LowerMid * ABody.Total < 0.72 * ABody.LowerMid * ACell.Total)));
end;

function ObserveBacking(const AClip: TAudioClip;
  const AOffsets: TMusicalCellOffsets; out ALevels: TLowBandLevels;
  out AWeakLow: TMusicalProposalFlags; const AProgress: TWorkProgressCallback): TMusicalProposalFlags;
var
  LPower, LAfter: array of TCellPower;
  LShortAttack: TMusicalProposalFlags;
  LFilters: array of TBackingFilters;
  LSlow, LBody, LFast: Double;
  I, J, K, N: Integer;
  LSplit: Int64;
  LSpectrum: TBackingSpectrum;

  procedure Accumulate(const AStart, AStop: Int64; var ACell: TCellPower);
  var
    F: Int64;
    C: Integer;
    LSample: Double;
  begin
    { Carry the filters across boundaries. Accumulate power per channel
      so opposite stereo phases cannot manufacture a rest. }
    for F := AStart to AStop - 1 do
      for C := 0 to High(LFilters) do
        with LFilters[C] do
        begin
          LSample := AClip.SampleAt(F, C);
          Low := Low + LSlow * (LSample - Low);
          FilteredLow := FilteredLow + LSlow * (Low - FilteredLow);
          LowerMid := LowerMid + LBody * (LSample - LowerMid);
          FilteredLowerMid := FilteredLowerMid + LBody * (LowerMid - FilteredLowerMid);
          Middle := Middle + LFast * (LSample - Middle);
          FilteredMid := FilteredMid + LFast * (Middle - FilteredMid);
          ACell.Low := ACell.Low + Sqr(FilteredLow);
          ACell.LowerMid := ACell.LowerMid + Sqr(FilteredLowerMid - FilteredLow);
          ACell.Middle := ACell.Middle + Sqr(FilteredMid - FilteredLow);
          ACell.Total := ACell.Total + Sqr(LSample);
        end;
  end;

  procedure Average(var ACell: TCellPower; const AFrames: Int64);
  var
    LScale: Double;
  begin
    LScale := 1.0 / AFrames;
    ACell.Low := ACell.Low * LScale;
    ACell.LowerMid := ACell.LowerMid * LScale;
    ACell.Middle := ACell.Middle * LScale;
    ACell.Total := ACell.Total * LScale;
  end;

  function PulsedBody(const ACell, AFirst, ABetween, ALast: TCellPower): Boolean;
  var
    LPair: TCellPower;
  begin
    { Two strong pulses can straddle a softer beat.
      Both must clear the same bass threshold. The middle must still
      carry the body, so two isolated hits cannot count as a passage. }
    Result := False;
    if (ACell.Low >= 0.126 * Min(AFirst.Low, ALast.Low)) or
       (ACell.Total < 0.10 * Max(AFirst.Total, ALast.Total)) or
       (ACell.Low * AFirst.Total >= 0.32 * AFirst.Low * ACell.Total) or
       (ACell.Low * ALast.Total >= 0.32 * ALast.Low * ACell.Total) then Exit;
    LPair.Low := (AFirst.Low + ALast.Low) * 0.5;
    LPair.LowerMid := (AFirst.LowerMid + ALast.LowerMid) * 0.5;
    LPair.Middle := (AFirst.Middle + ALast.Middle) * 0.5;
    LPair.Total := (AFirst.Total + ALast.Total) * 0.5;
    { Allow 6 dB of bass movement and 3 dB in the mids between
      the two pulses. A silent or treble-only gap is insufficient. }
    Result := (ABetween.Low >= 0.25 * LPair.Low) and
      (ABetween.LowerMid >= 0.5 * LPair.LowerMid) and
      (ABetween.Middle >= 0.5 * LPair.Middle) and Contrast(ACell, LPair);
  end;

  function HasBody(const ACell: TCellPower; const AStep, ADirection: Integer): Boolean;
  var
    LIndex, LDistance: Integer;
  begin
    { Require two supporting cells on each side. Do not bridge a
      missing grid boundary, even in the middle of a pulse pair. }
    Result := False;
    for LDistance := 1 to 6 do
    begin
      LIndex := AStep + LDistance * ADirection;
      if (LIndex < 0) or (LIndex >= N) or
         (AOffsets[LIndex + 1] <= AOffsets[LIndex]) then Exit;
      if (LDistance >= 2) and Contrast(ACell, LPower[LIndex]) and
         Contrast(ACell, LPower[LIndex - ADirection]) then Exit(True);
      if (LDistance >= 3) and PulsedBody(ACell, LPower[LIndex],
         LPower[LIndex - ADirection], LPower[LIndex - 2 * ADirection]) then Exit(True);
    end;
  end;
begin
  Result := nil;
  ALevels := nil;
  AWeakLow := nil;
  N := Length(AOffsets) - 1;
  if (AClip = nil) or (N < 1) then Exit;
  for I := 0 to N do
    if (AOffsets[I] < 0) or (AOffsets[I] > AClip.FrameCount) or
       ((I > 0) and (AOffsets[I] < AOffsets[I - 1])) then
      raise EAudio.Create('Invalid backing observation clock');
  SetLength(Result, N);
  SetLength(ALevels, N);
  SetLength(AWeakLow, N);
  if AClip.SampleRate < 4000 then Exit;
  SetLength(LPower, N);
  LSpectrum := Default(TBackingSpectrum);
  SetLength(LAfter, N);
  SetLength(LShortAttack, N);
  SetLength(LFilters, AClip.Channels);
  LSlow := 1.0 - Exp(-2.0 * Pi * 145 / AClip.SampleRate);
  LBody := 1.0 - Exp(-2.0 * Pi * 360 / AClip.SampleRate);
  LFast := 1.0 - Exp(-2.0 * Pi * 600 / AClip.SampleRate);
  for I := 0 to N - 1 do
  begin
    ReportWork(AProgress, 'backing_contrast', wuFrames, AOffsets[I], AClip.FrameCount);
    if AOffsets[I] = AOffsets[I + 1] then Continue;
    LSplit := AOffsets[I] + (AOffsets[I + 1] - AOffsets[I]) div 4;
    Accumulate(AOffsets[I], LSplit, LPower[I]);
    Accumulate(LSplit, AOffsets[I + 1], LAfter[I]);
    { A double 145 Hz low pass still passes some of an upper voice.
      Require weak relative power in BOTH the opening quarter and the
      body. A clear short attack, late arrival or silent segment earns
      no rest option. Keep the filter history and independent channels. }
    AWeakLow[I] := (LSplit > AOffsets[I]) and
      (LPower[I].Total > 1e-10 * AClip.Channels * (LSplit - AOffsets[I])) and
      (LAfter[I].Total > 1e-10 * AClip.Channels * (AOffsets[I + 1] - LSplit)) and
      (LPower[I].Low < 0.08 * LPower[I].Total) and
      (LAfter[I].Low < 0.08 * LAfter[I].Total);
    { A short note can move up in register and lose most of its bass
      in the step average. If the first quarter carries more energy
      than the remaining three in both bands, it cannot establish
      a full quiet step. It may still precede two confirmed ones. }
    LShortAttack[I] := (LPower[I].Low > LAfter[I].Low) and
      (LPower[I].LowerMid > LAfter[I].LowerMid);
    with LPower[I] do
    begin
      Low := Low + LAfter[I].Low;
      LowerMid := LowerMid + LAfter[I].LowerMid;
      Middle := Middle + LAfter[I].Middle;
      Total := Total + LAfter[I].Total;
    end;
    Average(LPower[I], AOffsets[I + 1] - AOffsets[I]);
    Average(LAfter[I], AOffsets[I + 1] - LSplit);
    ALevels[I] := Round(1000000 * Min(1.0, Sqrt(LPower[I].Low / AClip.Channels)));
  end;
  I := 0;
  while I < N do
  begin
    J := I;
    while (I < N) and not LShortAttack[I] and
      HasBody(LPower[I], I, -1) and HasBody(LPower[I], I, 1) do Inc(I);
    if I - J >= 2 then
    begin
      { A previous chord can ring briefly into the first lead attack.
        Only extend a confirmed run by one cell, never across missing time. }
      K := J - 1;
      if (K >= 0) and (AOffsets[K + 1] > AOffsets[K]) and
         HasBody(LAfter[K], K, -1) and HasBody(LAfter[K], K, 1) then Dec(J);
      if not LowerVoiceContinues(AClip, AOffsets, J, LSpectrum) then
        for K := J to I - 1 do Result[K] := True;
    end;
    Inc(I);
  end;
  ReportWork(AProgress, 'backing_contrast', wuFrames, AClip.FrameCount, AClip.FrameCount);
end;

function MeasureBackingBreaks(const AClip: TAudioClip;
  const AOffsets: TMusicalCellOffsets;
  const AProgress: TWorkProgressCallback): TMusicalProposalFlags;
var
  LLevels: TLowBandLevels;
  LWeakLow: TMusicalProposalFlags;
begin
  Result := ObserveBacking(AClip, AOffsets, LLevels, LWeakLow, AProgress);
end;

{ Compare the body of a proposed chord with the spectrum immediately
  before its step. Count only newly sustained power. The relative
  arrival of lower and higher bands is a possible roll across the
  voicing, never a classification of an instrument or a player's hand. }
function ObserveChordAttack(const AClip: TAudioClip; const AStart, ABody: Int64;
  const AReference: TFourierValues; const ATotal: Double;
  var ASpectrum: TBackingSpectrum): TChordAttack;
var
  K, Band, Split, Hop, Gap: Integer;
  AtFrame: Int64;
  Base: TFourierValues;
  Power, Arrived: array[0..1] of Double;
  Crossing: array[0..1] of Int64;
  Fresh, Scale: Double;
begin
  Result := Default(TChordAttack);
  if (AStart < ASpectrum.Size) or (ATotal <= 0) then Exit;
  ReadSpectrum(ASpectrum, AClip, AStart - ASpectrum.Size div 2);
  Base := Copy(ASpectrum.Power);
  Split := Round(380.0 * ASpectrum.Size / AClip.SampleRate);
  Power[0] := 0;
  Power[1] := 0;
  for K := ASpectrum.First to ASpectrum.Last do
  begin
    Band := Ord(K >= Split);
    Power[Band] := Power[Band] + Max(0.0, AReference[K] - Base[K]);
  end;
  Fresh := Power[0] + Power[1];
  { For a periodic Hann window the mean square weight is 3/8.
    The positive-frequency half carries half the power. }
  Scale := 16.0 / (3 * Sqr(ToFloat64(ASpectrum.Size)) * AClip.Channels);
  if (Fresh < 0.12 * ATotal) or (Fresh * Scale < 1e-7) then Exit;
  Result.Level := Min(1000000, Round(1000000 * Sqrt(Fresh * Scale)));

  { Require both regions to contribute. Time their half-power crossings
    on a common clock. A dip back below threshold resets the estimate. }
  if Min(Power[0], Power[1]) < 0.12 * Fresh then Exit;
  Hop := Max(1, Round(AClip.SampleRate * 0.005));
  Crossing[0] := -1;
  Crossing[1] := -1;
  AtFrame := AStart - ASpectrum.Size div 2 + Hop;
  while (AtFrame <= ABody) and (AtFrame - AStart <= AClip.SampleRate div 5) do
  begin
    ReadSpectrum(ASpectrum, AClip, AtFrame);
    Arrived[0] := 0;
    Arrived[1] := 0;
    for K := ASpectrum.First to ASpectrum.Last do
    begin
      Band := Ord(K >= Split);
      Arrived[Band] := Arrived[Band] +
        Max(0.0, Min(AReference[K], ASpectrum.Power[K]) - Base[K]);
    end;
    for Band := 0 to 1 do
      if Arrived[Band] < 0.5 * Power[Band] then Crossing[Band] := -1
      else if Crossing[Band] < 0 then Crossing[Band] := AtFrame;
    if (Crossing[0] >= 0) and (Crossing[1] >= 0) and
       (AtFrame - Max(Crossing[0], Crossing[1]) >= 2 * Hop) then
    begin
      Gap := Round((Crossing[1] - Crossing[0]) * 1000.0 / AClip.SampleRate);
      if (Abs(Gap) >= 5) and (Abs(Gap) <= 40) then Result.SpreadMS := Gap;
      Exit;
    end;
    Inc(AtFrame, Hop);
  end;
end;

{ Track power that persists across the body of a proposed chord. A new
  solo note or cymbal can raise the total level after those partials stop.
  Add channel powers, then cap each bin at its own reference level.
  The mixture can suggest a release without identifying a stem. }
function MeasureChordReleases(const AClip: TAudioClip; const AGrid: TProposedMusicalGrid;
  const AProgress: TWorkProgressCallback; out AAttacks: TChordAttacks): TChordReleases;
const
  Slices = 6;
var
  LSize, LFirst, LLast, LCell, LStart, LPhase, I, LDrop, LWeak, LStrong: Integer;
  LCenter, LBodyCenter: Int64;
  LTotal, LMatch: Double;
  LSpectrum, LFull, LShort: TBackingSpectrum;
  LEarly, LBody, LReference: TFourierValues;

  function Sounding(const ACell: Integer): Boolean;
  begin
    Result := AGrid.Known[ACell] and (Length(AGrid.Frames[ACell]) >= 2) and
      (AGrid.Frames[ACell][1].Action <> caRest) and
      (Length(AGrid.Frames[ACell][1].Tones) > 0) and
      (AGrid.CellOffsets[ACell + 1] - AGrid.CellOffsets[ACell] >= 2 * LShort.Size);
  end;

  procedure BeginChord;
  var
    J: Integer;
  begin
    { A release compares the same frequency bins from the attack
      through the last tie. Choose one window for that entire run.
      Each join is visited once. A gap ends the observation. }
    LStart := LCell;
    LSpectrum := LFull;
    J := LStart;
    repeat
      if AGrid.CellOffsets[J + 1] - AGrid.CellOffsets[J] < 2 * LFull.Size then
      begin
        LSpectrum := LShort;
        Break;
      end;
      Inc(J);
    until (J >= Length(AGrid.Frames)) or not Sounding(J) or
      (AGrid.Frames[J][1].Action <> caHold);
    LSize := LSpectrum.Size;
    LFirst := LSpectrum.First;
    LLast := LSpectrum.Last;
  end;

  procedure Finish;
  var
    J: Integer;
  begin
    { Require at least three low readings, allowing one transient in
      four. A two-slice recovery cancels a dip before the next attack. }
    if (LDrop >= 0) and (LWeak >= 3) then
    begin
      J := (LDrop - 1) div Slices;
      Result[J] := ((LDrop - J * Slices) * 100 + Slices div 2) div Slices;
    end;
    LStart := -1;
    LDrop := -1;
    LWeak := 0;
    LStrong := 0;
    LTotal := 0;
  end;

begin
  Result := nil;
  AAttacks := nil;
  if (AClip = nil) or (Length(AGrid.CellOffsets) <> Length(AGrid.Frames) + 1) then Exit;
  SetLength(Result, Length(AGrid.Frames));
  SetLength(AAttacks, Length(AGrid.Frames));
  LBodyCenter := 0;
  if (AClip.SampleRate < 4000) or (Length(AGrid.Known) <> Length(Result)) then Exit;
  { The first reading is centred a quarter step after the onset.
    Keep the entire window inside the step, down to roughly four
    periods at the 125 Hz lower edge. }
  PrepareSpectrum(LFull, AClip.SampleRate, 125, 1190);
  PrepareSpectrum(LShort, AClip.SampleRate, 125, 1190, 32);
  SetLength(LReference, LFull.Last + 1);
  LStart := -1;
  LDrop := -1;
  LWeak := 0;
  LStrong := 0;
  LTotal := 0;
  for LCell := 0 to High(Result) do
  begin
    ReportWork(AProgress, 'chord_releases', wuFrames, AGrid.CellOffsets[LCell], AClip.FrameCount);
    if not Sounding(LCell) then
    begin
      Finish;
      Continue;
    end;
    if AGrid.Frames[LCell][1].Action = caAttack then
    begin
      Finish;
      BeginChord;
    end;
    if LStart < 0 then Continue;
    for LPhase := 0 to Slices - 1 do
    begin
      if (LStart = LCell) and (LPhase = 0) then Continue;
      LCenter := AGrid.CellOffsets[LCell] + (2 * LPhase + 1) *
        (AGrid.CellOffsets[LCell + 1] - AGrid.CellOffsets[LCell]) div (2 * Slices);
      if (LCenter < LSize div 2) or (LCenter + LSize div 2 > AClip.FrameCount) then Continue;
      ReadSpectrum(LSpectrum, AClip, LCenter);
      if (LStart = LCell) and (LPhase <= 3) then
      begin
        case LPhase of
          1: LEarly := Copy(LSpectrum.Power);
          2: begin
            LBody := Copy(LSpectrum.Power);
            LBodyCenter := LCenter;
          end;
          3: for I := LFirst to LLast do
            begin
              LReference[I] := 0.5 * (Min(LEarly[I], LBody[I]) + Min(LSpectrum.Power[I], LBody[I]));
              LTotal := LTotal + LReference[I];
            end;
        end;
        if LPhase = 3 then
          AAttacks[LCell] := ObserveChordAttack(AClip, AGrid.CellOffsets[LCell],
            LBodyCenter, LReference, LTotal, LSpectrum);
        Continue;
      end;
      if LTotal < 1E-8 * Sqr(ToFloat64(LSize)) * AClip.Channels then Continue;
      LMatch := 0;
      for I := LFirst to LLast do LMatch := LMatch + Min(LReference[I], LSpectrum.Power[I]);
      if LMatch <= 0.25 * LTotal then
      begin
        if LDrop < 0 then LDrop := LCell * Slices + LPhase;
        Inc(LWeak);
        LStrong := 0;
      end
      else if LDrop >= 0 then
      begin
        Inc(LStrong);
        if (LStrong >= 2) or ((LWeak < 3) and (LCell * Slices + LPhase - LDrop >= 3)) then
        begin
          LDrop := -1;
          LWeak := 0;
          LStrong := 0;
        end;
      end;
    end;
  end;
  Finish;
  ReportWork(AProgress, 'chord_releases', wuFrames, AClip.FrameCount, AClip.FrameCount);
end;

procedure MeasureBackingPerformance(const AClip: TAudioClip;
  var AGrid: TProposedMusicalGrid; const AProgress: TWorkProgressCallback);
begin
  AGrid.BackingBreaks := ObserveBacking(AClip, AGrid.CellOffsets,
    AGrid.LowBandLevels, AGrid.WeakLowBand, AProgress);
  AGrid.ChordReleases := MeasureChordReleases(AClip, AGrid, AProgress, AGrid.ChordAttacks);
  AGrid.HatDecays := MeasureHatDecays(AClip, AGrid, AProgress);
end;

end.
