(*
Copyright (c) 2026 mr-highball
SPDX-License-Identifier: LicenseRef-Pythian-NC-1.0
Pythian - noncommercial research and use with attribution.
Commercial use requires written permission. See LICENSE and NOTICE.md.
*)

unit pythian.music.proposal;

{$mode delphi}
{$H+}

interface

uses pythian.audio, pythian.chord, pythian.music.pattern,
  pythian.music.observations, pythian.music.sound, pythian.music.articulation, pythian.progress;

const
  MusicalProposalVersion = 1;
  MusicalProposalPolicy = 'periodic-spectral-arrangement-bands-v21';

type
  TMusicalProposalPitchOrigin = (mppUnknown, mppSilence, mppPeriodic, mppSpectral, mppMovingEstimate);
  TMusicalProposalPitchOrigins = array of TMusicalProposalPitchOrigin;
  TMusicalProposalFlags = array of Boolean;
  TLowBandLevels = array of Integer;
  TChordReleases = array of Byte;
  TChordAttack = record
    Level: Integer;    { RMS of newly sustained partials in millionths, zero unknown }
    SpreadMS: Integer; { arrival of upper band relative to lower, zero unknown }
  end;
  TChordAttacks = array of TChordAttack;
  THatDecay = (hdUnknown, hdShort, hdRinging);
  THatDecays = array of THatDecay;
  { An ordered pair of disjoint backing breaks with similar spectral
    movement. The lag is in source samples. No note identity is implied. }
  TReplyLink = record
    First, Second, Span, Similarity1000: Integer;
    LagFrames: Int64;
  end;
  TReplyLinks = array of TReplyLink;
  { Experimental simultaneous fundamentals. Zeroes mean no supported pair.
    The second slot records a change within the same clocked cell. }
  TPitchPair = record
    Lower, Upper: Byte;
    { Optional second-half attack on one reinforced member of the first
      pair. Zero leaves its release unknown. This is not a second pair. }
    ResolveTo: Byte;
    { Member heard with its own harmonics in the preceding half-step. }
    Approach: Byte;
  end;
  TPitchPairCell = array[0..1] of TPitchPair;
  TPitchPairCells = array of TPitchPairCell;
  TMusicalProposalFrames = array of TChordFrame;
  TMusicalCellOffsets = array of Int64;
  TMusicalProposalDrumCell = array[0..2] of Integer;
  TMusicalProposalDrums = array of TMusicalProposalDrumCell;
  { Phase D4: Explicit per-step percussion evidence distinguishing missing/unknown,
    confirmed rest, ambiguous occluded candidate, and confirmed attack. }
  TDrumStepEvidence = (dseUnknown, dseConfirmedRest, dseAmbiguousCandidate, dseConfirmedAttack);
  TMusicalProposalDrumEvidenceCell = array[0..2] of TDrumStepEvidence;
  TMusicalProposalDrumEvidences = array of TMusicalProposalDrumEvidenceCell;
  TMusicalProposalDrumConfidenceCell = array[0..2] of Byte; { 0..100 }
  TMusicalProposalDrumConfidences = array of TMusicalProposalDrumConfidenceCell;
  { Phase D2: Signed local transient peak offset in ms relative to cell start
    (clamped to [-250..+250], 0 when unknown/rest). }
  TMusicalProposalDrumOffsetCell = array[0..2] of SmallInt;
  TMusicalProposalDrumOffsets = array of TMusicalProposalDrumOffsetCell;
  TMusicalProposalNames = array of String;
  TProposedMusicalBlock = record
    FirstCell: Integer;
    CellCount: Integer;
  end;
  const
    CLgfBend     = 1;
    CLgfLegato   = 2;
    CLgfStaccato = 4;
    CLgfMoving   = 8; { short-window moving harmonic series, experimental }
    { A mixed triplet joins just one transition. CLgfLegato still means
      the whole group, including previously saved pairs and triplets. }
    CLgfJoinSecond = 16;
    CLgfJoinThird  = 32;
    CLgfJoinFirst  = 64; { a measured approach from the preceding step }
    CLgfConnectionMask = CLgfJoinFirst or CLgfJoinSecond or CLgfJoinThird;

  type
    TLeadTouch = record
      ToneHz: TMusicToneCurve;
      PitchCents: TMusicPitchCurve;
      EntryPermille: Word; { measured inner attack, zero keeps the original subdivision }
      AccentPercent: Byte; { zero if the group lacks matched energy on any note }
    end;
    TLeadTouches = array[0..2] of TLeadTouch;
    TLeadSubCellGesture = record
      Touches: TLeadTouches;
      SubCount: Byte;       { 0/1 = single note, 2 = 16th pair, 3 = triplet flurry }
      SubOffsetQ: Byte;     { 0 = on-beat, 1 = +1/3, 2 = +1/2 (16th off-beat), 3 = +2/3 }
      SubDelta1: ShortInt;  { Semitone offset of 2nd sub-note relative to primary pitch }
      SubDelta2: ShortInt;  { Semitone offset of 3rd sub-note relative to primary pitch }
      VelRatio01: Single;   { Per-cell lead RMS / clip median active lead RMS (0.40..1.35) }
      ExprFlags: Byte;      { CLgf flags, including separate triplet transitions }
    end;
    TLeadSubCellGestures = array of TLeadSubCellGesture;
    TLeadConnections = array of Byte; { optional per-step CLgfJoin* evidence }

    TUpperAttackDiagnostic = record
      Frame: Integer; { window-relative FFT center, zero when no rise was found }
      ProposedHat: Boolean;
    end;

    TProposalBarDiagnostic = record
      StartFrame: Int64;
      EndFrame: Int64;
      LocalBpm: Double;
      BeatConfidence: Double;
      ChordConfidence: Double;
      KnownCells: Integer;
      UpperAttacks: array[0..7] of TUpperAttackDiagnostic;
    end;
    TProposalBarDiagnostics = array of TProposalBarDiagnostic;

    { Optional dedicated Vocal track cell mined when VocalMode = vmSplit.
      Carries lyric-ready syllable stress, breath phrase boundaries, and
      sub-beat melisma gestures without altering the 3-role Frames[] contract. }
    TVocalProposalCell = record
      Action: TChordAction;       { caRest, caAttack (new syllable), caHold (sustained vowel) }
      Pitch: Integer;             { MIDI 45..85 when sounding, 0 on rest }
      Velocity: Integer;          { 36..122 dynamics }
      Prominence01: Single;       { 0..1 center-vocal mask confidence }
      SyllableStress: Byte;       { 0=weak/hold, 1=secondary, 2=strong accented syllable }
      PhraseBreakAfter: Boolean;  { True when followed by >=2 rest cells or clip end }
      Gesture: TLeadSubCellGesture;
    end;
    TVocalProposalCells = array of TVocalProposalCell;

    TProposedMusicalGrid = record
      Version: Integer;
      Policy: String;
      SampleRate: Integer;
      SourceFrames: Integer;
      TempoMicroseconds: Integer;
      RoleNames: TMusicalProposalNames;
      RoleOrigins: TMusicalProposalNames;
      Frames: TMusicalProposalFrames;
      { Optional analysis geometry, relative to the selected audio window.
        The last boundary is exclusive. Unknown on older proposals. }
      CellOffsets: TMusicalCellOffsets;
      { Optional low-band contrast observed on this exact source clock. }
      BackingBreaks: TMusicalProposalFlags;
      { Per-cell low-band RMS in millionths of full scale. Zero supplies no
        accent evidence. Kept out of the compact chord vocabulary. }
      LowBandLevels: TLowBandLevels;
      { An upper voice may explain this cell without a separate bass.
        This is positive uncertainty, never measured silence. }
      WeakLowBand: TMusicalProposalFlags;
      { Percent of the source step at which the chord falls away.
        Zero means there is no release evidence for this step. }
      ChordReleases: TChordReleases;
      ChordAttacks: TChordAttacks;
      HatDecays: THatDecays;  { Optional upper-band envelope at a proposed strike. }
      LeadPairs: TPitchPairCells;
      ReplyLinks: TReplyLinks;  { indexed by the start of the earlier break }
      SourceOffset: Int64;
      SourceId: String;
      Known: TMusicalProposalFlags;
      PitchOrigins: TMusicalProposalPitchOrigins;
      Drums: TMusicalProposalDrums;
      DrumEvidence: TMusicalProposalDrumEvidences;
      DrumConfidence01: TMusicalProposalDrumConfidences;
      DrumOffsetsMs: TMusicalProposalDrumOffsets;
      HasSound: Boolean;
      Sound: TMusicalSound;
      { Optional per-bar beat/chord alignment telemetry (not part of binary hash). }
      BarDiagnostics: TProposalBarDiagnostics;
      { Optional per-cell sub-beat lead micro-gestures & dynamics (not part of binary hash). }
      LeadGestures: TLeadSubCellGestures;
      LeadConnections: TLeadConnections;
      { Optional experimental Vocal Separation metadata & dedicated Vocal track }
      VocalMode: TVocalSeparationMode;
      VocalMonoFallback: Boolean;
      VocalPresence01: Double;
      VocalCells: TVocalProposalCells;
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
function ValidReplyLink(const ALink: TReplyLink; const ACells: Integer;
  const AFrames: Int64): Boolean;
function ValidPitchPairCell(const ACell: TPitchPairCell; const AEligible: Boolean): Boolean;
function ValidLeadEntries(const ATouches: TLeadTouches; const ACount: Integer): Boolean;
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

function ValidLeadEntries(const ATouches: TLeadTouches; const ACount: Integer): Boolean;
var
  I, LAt, LPrev: Integer;
begin
  Result := False;
  if (ACount < 0) or (ACount > 3) or (ATouches[0].EntryPermille <> 0) then Exit;
  LPrev := 0;
  for I := 1 to 2 do
  begin
    LAt := ATouches[I].EntryPermille;
    if I >= ACount then
    begin
      if LAt <> 0 then Exit;
      Continue;
    end;
    if LAt = 0 then LAt := (I * 1000) div ACount;
    if (Abs(LAt * ACount - I * 1000) > 401) or
       ((LAt - LPrev) * ACount < 500) then Exit;
    LPrev := LAt;
  end;
  Result := True;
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
    Need(AGrid.PitchOrigins[I] in [mppUnknown, mppSilence, mppPeriodic, mppSpectral, mppMovingEstimate], 'Invalid pitch proposal origin');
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

function ValidReplyLink(const ALink: TReplyLink; const ACells: Integer;
  const AFrames: Int64): Boolean;
begin
  with ALink do
    Result := (First >= 0) and (Second > First) and (Span >= 2) and (Span <= 7) and
      (Second - First > Span) and (Second - First <= 16 - Span) and
      (Second <= ACells - Span) and (Similarity1000 >= 600) and (Similarity1000 <= 1000) and
      (LagFrames > 0) and (LagFrames < AFrames);
end;

function ValidPitchPairCell(const ACell: TPitchPairCell; const AEligible: Boolean): Boolean;
var
  H: Integer;
begin
  if (ACell[1].ResolveTo <> 0) or (ACell[1].Approach <> 0) then Exit(False);
  with ACell[0] do
    if (Approach <> 0) and (Approach <> Lower) and (Approach <> Upper) then Exit(False);
  with ACell[0] do
    if (ResolveTo <> 0) and ((Lower = 0) or (ACell[1].Lower <> 0) or
      ((ResolveTo <> Lower) and (ResolveTo <> Upper))) then Exit(False);
  for H := 0 to 1 do
    with ACell[H] do
    begin
      if (Lower = 0) and (Upper = 0) then Continue;
      if not AEligible or (Lower = 0) or (Upper > 127) or
        (Upper < Lower + 2) or (Upper > Lower + 10) then Exit(False);
    end;
  Result := (ACell[0].Lower = 0) or (ACell[0].Lower <> ACell[1].Lower) or
    (ACell[0].Upper <> ACell[1].Upper);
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
  Result.CellOffsets := Copy(AGrid.CellOffsets);
  Result.BackingBreaks := Copy(AGrid.BackingBreaks);
  Result.LowBandLevels := Copy(AGrid.LowBandLevels);
  Result.WeakLowBand := Copy(AGrid.WeakLowBand);
  Result.ChordReleases := Copy(AGrid.ChordReleases);
  Result.ChordAttacks := Copy(AGrid.ChordAttacks);
  Result.HatDecays := Copy(AGrid.HatDecays);
  Result.LeadPairs := Copy(AGrid.LeadPairs);
  Result.ReplyLinks := Copy(AGrid.ReplyLinks);
  Result.PitchOrigins := Copy(AGrid.PitchOrigins);
  Result.Drums := Copy(AGrid.Drums);
  Result.DrumEvidence := Copy(AGrid.DrumEvidence);
  Result.DrumConfidence01 := Copy(AGrid.DrumConfidence01);
  Result.DrumOffsetsMs := Copy(AGrid.DrumOffsetsMs);
  Result.BarDiagnostics := Copy(AGrid.BarDiagnostics);
  Result.LeadGestures := Copy(AGrid.LeadGestures);
  Result.LeadConnections := Copy(AGrid.LeadConnections);
  Result.VocalMode := AGrid.VocalMode;
  Result.VocalMonoFallback := AGrid.VocalMonoFallback;
  Result.VocalPresence01 := AGrid.VocalPresence01;
  Result.VocalCells := Copy(AGrid.VocalCells);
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

function PercentileDouble(const AValues: array of Double; const AFrac: Double): Double;
var
  LSorted: array of Double;
  I, J, N, LIdx: Integer;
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
  LIdx := Max(0, Min(N - 1, Round(Max(0.0, Min(1.0, AFrac)) * (N - 1))));
  Result := LSorted[LIdx];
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

procedure SortThreePitches(var P0, P1, P2: Integer);
var
  T: Integer;
begin
  if P0 > P1 then begin T := P0; P0 := P1; P1 := T; end;
  if P1 > P2 then begin T := P1; P1 := P2; P2 := T; end;
  if P0 > P1 then begin T := P0; P0 := P1; P1 := T; end;
end;

procedure SortTonePitches(var ATones: TChordTones);
var
  I, J: Integer;
  LTmp: TChordTone;
begin
  for I := 0 to High(ATones) - 1 do
    for J := I + 1 to High(ATones) do
      if ATones[J].Pitch < ATones[I].Pitch then
      begin
        LTmp := ATones[I];
        ATones[I] := ATones[J];
        ATones[J] := LTmp;
      end;
end;

function InDiatonicScale(const APc, AKeyRoot: Integer; const AKeyMode: TDiatonicMode): Boolean;
const
  CMaj: array[0..6] of Integer = (0, 2, 4, 5, 7, 9, 11);
  CMin: array[0..6] of Integer = (0, 2, 3, 5, 7, 8, 10);
var
  I, LRel: Integer;
begin
  LRel := ((APc - AKeyRoot) mod 12 + 12) mod 12;
  for I := 0 to 6 do
    if AKeyMode = dmMajor then
    begin
      if LRel = CMaj[I] then Exit(True);
    end
    else
    begin
      if LRel = CMin[I] then Exit(True);
    end;
  Result := False;
end;

function SnapMidiToScale(const AMidi, AKeyRoot: Integer; const AKeyMode: TDiatonicMode): Integer;
begin
  if InDiatonicScale(AMidi mod 12, AKeyRoot, AKeyMode) then Exit(AMidi);
  if (AMidi > 0) and InDiatonicScale((AMidi - 1) mod 12, AKeyRoot, AKeyMode) then Exit(AMidi - 1);
  if (AMidi < 127) and InDiatonicScale((AMidi + 1) mod 12, AKeyRoot, AKeyMode) then Exit(AMidi + 1);
  Result := AMidi;
end;

function SelectConsonantTriad(const AClasses: TPitchClassWeights;
  const ABassPc, AVelocity: Integer; const AHasKey: Boolean;
  const AKeyRoot: Integer; const AKeyMode: TDiatonicMode;
  out AScore: Double): TChordTones;
const
  { Major, Minor, Sus4, Sus2 interval templates (favor true triads over noisy overtone sus2) }
  CThirds: array[0..3] of Integer = (4, 3, 5, 2);
  CWeights: array[0..3] of Double = (1.00, 1.00, 0.80, 0.76);
var
  LRoot, LKind, LT3, LT5, LBestRoot, LBestKind: Integer;
  LScore, LBestScore, LTriadMean, LExtScore, LBestExtScore: Double;
  LExtInterval, LCandExtPc, P0, P1, P2, P3: Integer;
  LCands: array[0..2] of Integer;
  LCandCnt, K: Integer;
begin
  LBestRoot := 0;
  LBestKind := 0;
  LBestScore := -1.0;
  for LRoot := 0 to 11 do
  begin
    for LKind := 0 to 3 do
    begin
      LT3 := (LRoot + CThirds[LKind]) mod 12;
      LT5 := (LRoot + 7) mod 12;
      LScore := (1.15 * AClasses[LRoot] + 1.00 * AClasses[LT3] + 0.95 * AClasses[LT5]) *
        CWeights[LKind];
      if ABassPc = LRoot then
        LScore := LScore + 0.28 * AClasses[LRoot]
      else if ABassPc = LT5 then
        LScore := LScore + 0.08 * AClasses[LT5];
      if AHasKey and
        InDiatonicScale(LRoot, AKeyRoot, AKeyMode) and
        InDiatonicScale(LT3, AKeyRoot, AKeyMode) and
        InDiatonicScale(LT5, AKeyRoot, AKeyMode) then
        LScore := LScore * 1.16;
      if LScore > LBestScore then
      begin
        LBestScore := LScore;
        LBestRoot := LRoot;
        LBestKind := LKind;
      end;
    end;
  end;

  { Universal extended harmony preservation (v56 Stage A1): when the measured chroma
    carries genuine 7th or 9th harmonic energy above background overtone noise on a
    Major or Minor triad, admit the strongest diatonic extension (maj7, min7, dom7, add9)
    so lush synthwave/chillwave/jazz/lo-fi voicings aren't flattened into bare triads. }
  LExtInterval := -1;
  LBestExtScore := 0.0;
  if LBestKind in [0, 1] then
  begin
    LT3 := (LBestRoot + CThirds[LBestKind]) mod 12;
    LT5 := (LBestRoot + 7) mod 12;
    LTriadMean := (AClasses[LBestRoot] + AClasses[LT3] + AClasses[LT5]) / 3.0;
    if LBestKind = 0 then
    begin
      { Major triad: prefer maj7 (11), dom7 (10), add9 (2) }
      LCands[0] := 11; LCands[1] := 10; LCands[2] := 2;
      LCandCnt := 3;
    end
    else
    begin
      { Minor triad: prefer min7 (10), add9 (2) }
      LCands[0] := 10; LCands[1] := 2;
      LCandCnt := 2;
    end;
    for K := 0 to LCandCnt - 1 do
    begin
      LCandExtPc := (LBestRoot + LCands[K]) mod 12;
      if AHasKey and (not InDiatonicScale(LCandExtPc, AKeyRoot, AKeyMode)) then
        Continue;
      if (AClasses[LCandExtPc] >= Max(0.085, LTriadMean * 0.44)) then
      begin
        LExtScore := AClasses[LCandExtPc];
        { Slight preference for 7ths over 9ths when nearly tied }
        if LCands[K] in [10, 11] then LExtScore := LExtScore * 1.06;
        if LExtScore > LBestExtScore then
        begin
          LBestExtScore := LExtScore;
          LExtInterval := LCands[K];
        end;
      end;
    end;
  end;

  AScore := LBestScore + 0.14 * LBestExtScore;
  Result := nil;
  // Voice chord smoothly inside warm mid register F3..C5 (MIDI 53..72)
  P0 := 53 + ((LBestRoot - 5 + 12) mod 12);
  P1 := P0 + CThirds[LBestKind];
  P2 := P0 + 7;
  if P2 > 71 then Dec(P2, 12);
  if P1 > 71 then Dec(P1, 12);
  if LExtInterval >= 0 then
  begin
    P3 := P0 + LExtInterval;
    if P3 > 72 then Dec(P3, 12);
    if P3 < 53 then Inc(P3, 12);
    if (P3 <> P0) and (P3 <> P1) and (P3 <> P2) then
    begin
      SetLength(Result, 4);
      Result[0].Pitch := P0; Result[0].Velocity := AVelocity;
      Result[1].Pitch := P1; Result[1].Velocity := AVelocity;
      Result[2].Pitch := P2; Result[2].Velocity := AVelocity;
      Result[3].Pitch := P3; Result[3].Velocity := Max(36, AVelocity - 8);
      SortTonePitches(Result);
      Exit;
    end;
  end;
  SortThreePitches(P0, P1, P2);
  SetLength(Result, 3);
  Result[0].Pitch := P0; Result[0].Velocity := AVelocity;
  Result[1].Pitch := P1; Result[1].Velocity := AVelocity;
  Result[2].Pitch := P2; Result[2].Velocity := AVelocity;
end;

function ScoreExistingChord(const ATones: TChordTones;
  const AClasses: TPitchClassWeights; const ABassPc: Integer;
  const AHasKey: Boolean; const AKeyRoot: Integer;
  const AKeyMode: TDiatonicMode): Double;
var
  I, LPc: Integer;
  LHasBass, LAllDiatonic: Boolean;
begin
  Result := 0;
  LHasBass := False;
  LAllDiatonic := True;
  for I := 0 to High(ATones) do
  begin
    LPc := ATones[I].Pitch mod 12;
    if I = 0 then Result := Result + 1.05 * AClasses[LPc]
    else if I <= 2 then Result := Result + 1.00 * AClasses[LPc]
    else Result := Result + 0.14 * AClasses[LPc];
    if LPc = ABassPc then LHasBass := True;
    if AHasKey and not InDiatonicScale(LPc, AKeyRoot, AKeyMode) then
      LAllDiatonic := False;
  end;
  if LHasBass and (ABassPc >= 0) and (ABassPc <= 11) then
    Result := Result + 0.24 * AClasses[ABassPc];
  if AHasKey and LAllDiatonic then
    Result := Result * 1.16;
end;

function SamePitchSet(const ALeft, ARight: TChordTones): Boolean;
var
  I: Integer;
begin
  if Length(ALeft) <> Length(ARight) then Exit(False);
  for I := 0 to High(ALeft) do
    if ALeft[I].Pitch <> ARight[I].Pitch then Exit(False);
  Result := True;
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
  LPercPower: Double;
  LMaximumRms: Double;
  LMaximumHarmRms: Double;
  LActiveBassP90: Double;
  LActiveBassP90Share: Double;
  LBassHasContrast: Boolean;
  LPurePercWindow: Boolean;
  LHarmRestCells, LActiveHarmCells: Integer;
  LCellSubKickShare: array of Double;
  LBassRmsSamples: array of Double;
  LBassShareSamples: array of Double;
  LBassRmsCnt: Integer;
  LHasSubKickShare: Boolean;
  LRms: Double;
  LBassRms: Double;
  LPrevRms: Double;
  LPrevBassRms: Double;
  LRmsRise: Double;
  LHarmRmsRise: Double;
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
  LHarmRest: Boolean;
  LLeadInChord, LPrevLeadInChord: Boolean;
  LDrumRatio: Double;
  LBandHops, LDrumHops, LDrumFirst, LDrumLast: Integer;
  LCellRms: array of Double;
  LCellHarmRms: array of Double;
  LCellBassRms: array of Double;
  LCellPercRms: array of Double;
  LCellPower: array of Double;
  LCellHarmPower: array of Double;
  LCellBassPower: array of Double;
  LHarmPower: Double;
  LCellHarmFlux: array of Double;
  LCellBassFlux: array of Double;
  LCellChroma: array of TPitchClassWeights;
  LCellBassChroma: array of TPitchClassWeights;
  LCellBandPeak: array of array[0..2] of Double;
  LAttackLevel: array of array[0..2] of Double;
  LCellBandMean: array of array[0..2] of Double;
  LCellBandPeakFrame: array of array[0..2] of Int64;
  LCellStarts: TMusicalCellOffsets;
  LBarCountTrack, LBarIdxTrack, LDeltaStep, LBestDelta, LTrackHopStart, LTrackHopEnd, LCellSub: Integer;
  LCandOff, LCandScoreTrack, LBestTrackScore: Double;
  LBarStartFrame, LBarEndFrame, LPrevBarEndFrame, LMinBarFrames, LMaxBarFrames: Int64;
  LBoundaryGapFrames: Int64;
  LCellLeadMidi, LRawCellLead: array of Integer;
  LCellLeadRms, LLeadRmsSamples: array of Double;
  LLeadRmsMed, LHopMid, LU, LHalf0Rms, LHalf1Rms, LHalf0FluxPeak, LHalf1FluxPeak, LCellPeakHarmRms, LStrongLeadFrac: Double;
  LHalfVotes: array[0..1, 52..88] of Integer;
  LHalfHits: array[0..1] of Integer;
  LHalfRmsSum: array[0..1] of Double;
  LHalfCnt: array[0..1] of Integer;
  LThirdVotes: array[0..2, 52..88] of Integer;
  LThirdHits: array[0..2] of Integer;
  LFirstLeadFrac, LVoxFrac: Double;
  LVoxVotes, LVoxH0Votes, LVoxH1Votes: array[45..85] of Integer;
  LH0P, LH0V, LH1P, LH1V, LT0P, LT0V, LT1P, LT1V, LT2P, LT2V, LHIdx, LTIdx, LLeadRmsCnt, LD1, LD2: Integer;
  LGest: TLeadSubCellGesture;
  LLeadVotes: array[0..127] of Integer;
  LLeadHits, LLeadBestMidi, LLeadBestVotes, LMidiVal: Integer;
  LBandSamples: array of Double;
  LFluxSamples: array of Double;
  LBassFluxSamples: array of Double;
  LPhaseFlux: array of Double;
  LPhaseScore: array[0..23] of Double;
  LPhaseOffsetFrames, LBestPhase, LActivePhaseHops, LPitchShift, LPitchRem, LPrevSpanEnd, LNewSpanStart, LNewSpanEnd: Integer;
  LStepFrames, LMaxFeatFlux, LPhaseF, LPhaseFloor, LPhi, LHopFrame, LPhasePos, LPhaseFrac, LPhaseDist, LMeanPhaseScore, LZeroPhaseScore: Double;
  LShiftedSpans: TPitchSpans;
  LSpan: TPitchSpan;
  LActiveCount: Integer;
  LPrevActiveCell: Integer;
  LPrevBassBest: Integer;
  LHarmHoldRun, LBassHoldRun, LLeadHoldRun, LLeadActiveRun: Integer;
  LCanHoldPrev: Boolean;
  LWideBand: Boolean;
  LUseHiResLead, LMoving: Boolean;
  LHalfHarmFluxPeak: array[0..1] of Double;
  LThirdPeak: array[0..2] of Double;
  LQuietThird: array[0..2] of Boolean;
  LJoinSecond, LJoinThird: Boolean;
  LAttackFlux: Double;
  LMovingHits: Integer;
  LCandChord: TChordTones;
  LCandScore, LPrevChordScore: Double;
  LChordChanged: Boolean;
  LHasKey: Boolean;
  LKeyRoot: Integer;
  LKeyMode: TDiatonicMode;
  LSmoothChroma: TPitchClassWeights;
  LMinPeak, LMinCrest, LMinSharp, LMinRelMax, LBandRefPeak, LEffSharp: Double;
  LCellPeakRef: array[0..2] of Double;
  LCellPeaksTmp: array of Double;
  LSnareCrack, LIsLocalSnarePeak: Boolean;
  LKickHits, LSnareHits, LBarCount, LBarIdx: Integer;
  LSnareP75, LSnareRef: Double;
  LChordConf, LBeatConf, LMaxC, LSumC: Double;

  { Locate the switch between two sustained pitch runs. MovingFundamentals
    estimates pitch at the analysis window center, not the owned hop center.
    Keep the cell's outer clock and reject ambiguous or interrupted changes. }
  procedure MeasureLeadEntries;
  var
    H, P, I, J, LParts, LRun, LPrevious, LPreviousEnd, LFound: Integer;
    LWant: array[0..2] of Integer;
    LWidth, LCenter, LSwitch, LShift, LGap: Double;
    function CenterAt(const AIndex: Integer): Double;
    begin
      with AObservations.Features[AIndex] do
        Result := StartFrame + ValidFrames * 0.5 - LStart;
    end;
  begin
    LParts := LGest.SubCount;
    if not LMoving or (LParts < 2) then Exit;
    LWidth := (LEnd - LStart) / LParts;
    LWant[0] := LCellLeadMidi[LCell] - 12;
    LWant[1] := LWant[0] + LGest.SubDelta1;
    LWant[2] := LWant[0] + LGest.SubDelta2;
    for I := 1 to LParts - 1 do
    begin
      LFound := 0;
      LRun := 0;
      LPrevious := -1;
      LPreviousEnd := -1;
      for H := LFirst to LLast do
      begin
        LCenter := CenterAt(H);
        if LCenter < (I - 1) * LWidth then Continue;
        if LCenter >= (I + 1) * LWidth then Break;
        P := AObservations.MovingMidi[H];
        if AObservations.Features[H].Rms <= AObservations.AnalysisOptions.SilenceRms then
        begin
          LPreviousEnd := -1;
          LRun := 0;
          Continue;
        end;
        if (P >= 0) and (P <> LWant[I-1]) and (P <> LWant[I]) then
          LPreviousEnd := -1;
        if P = LPrevious then Inc(LRun) else LRun := 1;
        LPrevious := P;
        if (P = LWant[I-1]) and (LRun >= 2) then LPreviousEnd := H;
        if (P <> LWant[I]) or (LRun <> 2) or (LPreviousEnd < 0) then Continue;
        J := H - 1;
        LGap := CenterAt(J) - CenterAt(LPreviousEnd);
        LPreviousEnd := -1;
        if LGap > Min(LWidth * 0.5, ASampleRate * 0.05) then Continue;
        LSwitch := CenterAt(J) - LGap * 0.5;
        LShift := Abs(LSwitch - I * LWidth);
        if LShift > LWidth * 0.4 then Continue;
        Inc(LFound);
        if LShift > AObservations.AnalysisOptions.HopFrames * 0.5 then
          LGest.Touches[I].EntryPermille := Round(1000 * LSwitch / (LEnd - LStart));
      end;
      if LFound <> 1 then LGest.Touches[I].EntryPermille := 0;
    end;
    if not ValidLeadEntries(LGest.Touches, LParts) then
      for I := 1 to LParts - 1 do LGest.Touches[I].EntryPermille := 0;
  end;

  { A spectral window can appear in several feature hops. Give its
    power, color and tuning to one attack at its actual center, using
    the same measured boundaries as the player's subdivisions. }
  procedure MeasureLeadTouches;
  var
    A, B, H, P, LFirstBin, LLastBin, LPoints, LLastFrame, LSum, LFrom: Integer;
    LComplete: Boolean;
    LBegin, LFinish, U, LMean, LMin, LMax, LAt, LTotal, LPowerSum: Double;
    LValues, LMass: array[0..4] of Double;
    LCurve: TMusicPitchCurve;
    LStrength, LPowers, LCenters: array[0..2] of Double;
    LCounts: array[0..2] of Integer;
    function Boundary(const AIndex: Integer): Double;
    begin
      if (AIndex > 0) and (AIndex < LGest.SubCount) and
         (LGest.Touches[AIndex].EntryPermille <> 0) then
        Result := LGest.Touches[AIndex].EntryPermille * 0.001
      else Result := AIndex / LGest.SubCount;
    end;
  begin
    if not LMoving or (LGest.SubCount = 0) or (LEnd <= LStart) or
       (Length(AObservations.MovingSpectra) <> Length(AObservations.Features)) then Exit;
    { A feature starting before the cell can have its center inside it. }
    LFrom := Max(0, LFirst - 1 - AObservations.AnalysisOptions.WindowFrames div
      AObservations.AnalysisOptions.HopFrames);
    LTotal := 0;
    for A := 0 to LGest.SubCount - 1 do
    begin
      P := LCellLeadMidi[LCell] - 12;
      if A = 1 then Inc(P, LGest.SubDelta1)
      else if A = 2 then Inc(P, LGest.SubDelta2);
      LBegin := LStart + Boundary(A) * (LEnd - LStart);
      LFinish := LStart + Boundary(A+1) * (LEnd - LStart);
      LCounts[A] := 0;
      LPowerSum := 0;
      for B := 0 to 2 do
      begin
        LPowers[B] := 0;
        LCenters[B] := 0;
      end;
      LLastFrame := -1;
      LFirstBin := Length(LValues);
      LLastBin := -1;
      for B := 0 to High(LValues) do
      begin
        LValues[B] := 0;
        LMass[B] := 0;
      end;
      for H := LFrom to LLast do
        with AObservations.MovingSpectra[H] do
        begin
          if (Power <= 0) or (CenterFrame = LLastFrame) or
             (AObservations.MovingMidi[H] <> P) then Continue;
          LLastFrame := CenterFrame;
          U := (CenterFrame - LBegin) / (LFinish - LBegin);
          if (U < 0) or (U >= 1) then Continue;
          if (CenterHz >= 70) and (CenterHz <= 3100) then
          begin
            B := Trunc(U * 3);
            Inc(LCounts[A]);
            LPowerSum := LPowerSum + Power;
            LPowers[B] := LPowers[B] + Power;
            LCenters[B] := LCenters[B] + Power * CenterHz;
          end;
          if PitchHz <= 0 then Continue;
          LAt := 1200 * Log2(PitchHz / 440) + 100 * (69 - P);
          if Abs(LAt) > 90 then Continue;
          B := Trunc(U * Length(LValues));
          LFirstBin := Min(B, LFirstBin);
          LLastBin := Max(B, LLastBin);
          LValues[B] := LValues[B] + LAt * Power;
          LMass[B] := LMass[B] + Power;
        end;
      for B := 0 to 2 do
        if LPowers[B] > 0 then
          LGest.Touches[A].ToneHz[B] := Round(LCenters[B] / LPowers[B]);
      if LCounts[A] > 0 then
      begin
        LStrength[A] := Sqrt(LPowerSum / LCounts[A]);
        LTotal := LTotal + LStrength[A];
      end;
      { Remove the note's overall tuning. Only a contiguous run
        covering at least three fifths of the note can drive the hand. }
      LPoints := LLastBin - LFirstBin + 1;
      if LPoints < 3 then Continue;
      LMin := 100;
      LMax := -100;
      LMean := 0;
      LComplete := True;
      for B := LFirstBin to LLastBin do
      begin
        if LMass[B] = 0 then
        begin
          LComplete := False;
          Break;
        end;
        LValues[B] := LValues[B] / LMass[B];
        LMean := LMean + LValues[B];
        LMin := Min(LMin, LValues[B]);
        LMax := Max(LMax, LValues[B]);
      end;
      if not LComplete or (LMax - LMin < 12) then Continue;
      LMean := LMean / LPoints;
      if Max(LMax - LMean, LMean - LMin) > 100 then Continue;
      LCurve := Default(TMusicPitchCurve);
      LSum := 0;
      for B := LFirstBin to LLastBin do
      begin
        LCurve[B] := Round(LValues[B] - LMean);
        Inc(LSum, LCurve[B]);
      end;
      if Abs(LSum) <= 2 then LGest.Touches[A].PitchCents := LCurve;
    end;
    { Keep the WFC step's dynamic level. Only replace the relative
      subdivision accents when every attack has comparable observations. }
    if (LGest.SubCount = 1) or (LTotal <= 0) then Exit;
    for A := 0 to LGest.SubCount - 1 do
      if LCounts[A] < 2 then Exit;
    LMean := LTotal / LGest.SubCount;
    for A := 0 to LGest.SubCount - 1 do
      LGest.Touches[A].AccentPercent := Max(50, Min(150, Round(100 * LStrength[A] / LMean)));
  end;

  { A regular stream of short notes can have almost equal onsets on both
    sides of each eighth. The single-pulse phase score then cancels, making
    either extreme of the tempo search look better than an aligned clock.
    Use the midpoint between adjacent voiced runs as an independent check. }
  function MovingNotesOnGrid(const AFirst, ALast: Integer;
    const ABarStart, AStep: Double): Boolean;
  var
    I, LPrev, LSeen, LAligned: Integer;
    LFrame, LPreviousFrame, LPosition: Double;
  begin
    Result := False;
    if (Length(AObservations.MovingMidi) <> Length(AObservations.Features)) or
       (AStep <= 0) then Exit;
    LPrev := -1;
    LPreviousFrame := 0;
    LSeen := 0;
    LAligned := 0;
    for I := AFirst to ALast do
    begin
      if AObservations.MovingMidi[I] < 0 then Continue;
      LFrame := AObservations.Features[I].StartFrame + AObservations.Features[I].ValidFrames * 0.5;
      if LFrame < ABarStart then Continue;
      if LFrame >= ABarStart + 8 * AStep then Break;
      if (LPrev >= 0) and (LPrev <> AObservations.MovingMidi[I]) and
         (LFrame - LPreviousFrame < AStep * 0.5) then
      begin
        LPosition := (LFrame + LPreviousFrame - 2 * ABarStart) / AStep;
        Inc(LSeen);
        if Abs(LPosition - Round(LPosition)) <= 0.20 then Inc(LAligned);
      end;
      LPrev := AObservations.MovingMidi[I];
      LPreviousFrame := LFrame;
    end;
    Result := (LSeen >= 5) and (LAligned * 5 >= LSeen * 4);
  end;

  function IsHarmonicMaskedPluckNotKick(const ACell: Integer): Boolean;
  begin
    { Universal acoustic discriminator between a real low-frequency kick impact
      (45..105 Hz thump or strong percussive impact) and a plucked low-mid
      string (e.g. solo guitar pick transient at 105..2000 Hz masked by ringing
      harmonic sustain). }
    Result := False;
    if (not LWideBand) or (not LHasSubKickShare) or (ACell < 0) or (ACell >= Length(LCellSubKickShare)) then Exit;
    if LCellHarmRms[ACell] <= AObservations.AnalysisOptions.SilenceRms then Exit;
    if (LCellSubKickShare[ACell] < 0.30) and
       (LCellPercRms[ACell] < LCellHarmRms[ACell] * 0.48) then
      Exit(True);
    if (LCellPercRms[ACell] < LCellHarmRms[ACell] * 0.55) and
       (LAttackLevel[ACell][0] < LAttackLevel[ACell][1] * 0.58) then
      Exit(True);
  end;

  procedure ResolvePercussionLevels;
  var
    LFloor, LPeak: array[0..2] of Double;
    LContrast: array[0..2] of Boolean;
    LBand, C, H, LPkHop, LPreStart, LPreEnd, LAtkStart, LAtkEnd, LTailStart, LTailEnd: Integer;
    LKickBodyCnt, LKickTailCnt, LHatCnt, LFeatLast, LHopF, LPreCnt, LTailCnt: Integer;
    LLow, LBody, LAir, LAtkMag, LPreMag, LTailMag: Double;
    LKickBodySamples, LKickFluxSamples, LKickTailSamples: array of Double;
    LCellAirTailRatio, LCellAirAtkContrast: array of Double;
    LKickBodyP25, LKickFluxP25, LKickTailP25, LKickTailP80, LKickTailSplit: Double;
    LHasKickBaseline, LHasBimodalKickTail, LCoincidentCrack, LHasKitContext, LHasBand2Mag: Boolean;

    function Velocity(const AStrength: Double): Integer;
    begin
      Result := Min(122, Round(114.0 * AStrength));
    end;

  begin
    { Positive flux can be large even on a quiet change of pitch. When
      separated levels show a distinct population of loud attacks, use
      their strength to reject such changes and recover repeated hits
      with similar spectra. Keep the flux proposal on ambiguous bands. }
    SetLength(LResult.DrumEvidence, LCount);
    SetLength(LResult.DrumConfidence01, LCount);
    SetLength(LResult.DrumOffsetsMs, LCount);
    if not LWideBand or (LCount < 16) then Exit;
    SetLength(LCellPeaksTmp, LCount);
    for LBand := 0 to 2 do
    begin
      for C := 0 to LCount - 1 do
        LCellPeaksTmp[C] := LAttackLevel[C][LBand];
      LFloor[LBand] := PercentileDouble(LCellPeaksTmp, 0.25);
      LPeak[LBand] := Max(1E-8, PercentileDouble(LCellPeaksTmp, 0.90));
      LContrast[LBand] := (LPeak[LBand] > 1E-6) and
        (LPeak[LBand] > 2.1 * LFloor[LBand]) and (LBandCrest[LBand] >= 3.8);
    end;
    { Phase D2/D3: Measure offset-invariant post-onset broadband (>2 kHz) decay
      relative to each cell's actual transient peak frame (never truncated by the
      cell midpoint). Distinguishes brief metallic closed hats from sustained
      broadband snare/clap wire tails on coincident kick+snare hits without
      genre rules or beat-position assumptions. }
    SetLength(LCellAirTailRatio, LCount);
    SetLength(LCellAirAtkContrast, LCount);
    LFeatLast := High(AObservations.Features);
    LHopF := Max(1, AObservations.AnalysisOptions.HopFrames);
    LHasBand2Mag := LUseSep and (LFeatLast >= 4) and
      (Length(AObservations.PercussiveBands) = 3) and
      (Length(AObservations.PercussiveBands[2].Magnitude) = Length(AObservations.Features));
    if LHasBand2Mag then
    begin
      for C := 0 to LCount - 1 do
      begin
        LPkHop := Max(0, Min(LFeatLast,
          Integer((LCellBandPeakFrame[C][2] - (LHopF div 2)) div LHopF)));
        LPreStart := Max(0, LPkHop - Max(2, Round(0.070 * ASampleRate / LHopF)));
        LPreEnd := Max(0, LPkHop - Max(1, Round(0.020 * ASampleRate / LHopF)));
        LAtkStart := Max(0, LPkHop - Max(1, Round(0.015 * ASampleRate / LHopF)));
        LAtkEnd := Min(LFeatLast, LPkHop + Max(1, Round(0.025 * ASampleRate / LHopF)));
        LTailStart := Min(LFeatLast, LPkHop + Max(2, Round(0.045 * ASampleRate / LHopF)));
        LTailEnd := Min(LFeatLast, LPkHop + Max(4, Round(0.160 * ASampleRate / LHopF)));
        LAtkMag := 0.0;
        for H := LAtkStart to LAtkEnd do
          if AObservations.PercussiveBands[2].Magnitude[H] > LAtkMag then
            LAtkMag := AObservations.PercussiveBands[2].Magnitude[H];
        LPreMag := 0.0; LPreCnt := 0;
        for H := LPreStart to LPreEnd do
          if H < LAtkStart then
          begin
            LPreMag := LPreMag + AObservations.PercussiveBands[2].Magnitude[H];
            Inc(LPreCnt);
          end;
        if LPreCnt > 0 then LPreMag := LPreMag / LPreCnt;
        LTailMag := 0.0; LTailCnt := 0;
        if LTailEnd >= LTailStart then
          for H := LTailStart to LTailEnd do
          begin
            LTailMag := LTailMag + AObservations.PercussiveBands[2].Magnitude[H];
            Inc(LTailCnt);
          end;
        if LTailCnt > 0 then LTailMag := LTailMag / LTailCnt;
        LCellAirTailRatio[C] := LTailMag / Max(1E-8, LAtkMag);
        LCellAirAtkContrast[C] := LAtkMag / Max(1E-8, LPreMag);
      end;
    end;
    { Pass A: resolve kicks first (with plucked-string vs sub-105 Hz gating)
      and gather kick-active cells' Band-1 body and Band-2 post-onset decay baselines
      for coincident snare/clap detection. }
    SetLength(LKickBodySamples, LCount);
    SetLength(LKickFluxSamples, LCount);
    SetLength(LKickTailSamples, LCount);
    LKickBodyCnt := 0;
    LKickTailCnt := 0;
    LHatCnt := 0;
    for C := 0 to LCount - 1 do
    begin
      if LResult.Drums[C][2] > 0 then Inc(LHatCnt);
      if not LResult.Known[C] or (LResult.PitchOrigins[C] = mppSilence) then Continue;
      LLow := LAttackLevel[C][0] / LPeak[0];
      if IsHarmonicMaskedPluckNotKick(C) then
        LResult.Drums[C][0] := 0
      else if LContrast[0] then
      begin
        { Require genuine within-cell transient sharpness so flat sustained
          harmonic leakage across a chord change cannot impersonate a kick. }
        if (LLow >= 0.63) and (LCellBandPeak[C][0] > LBandMed[0] * 1.5) and
           (LCellBandPeak[C][0] >= LCellBandMean[C][0] * 2.5) then
          LResult.Drums[C][0] := Velocity(LLow)
        else if LLow < 0.52 then
          LResult.Drums[C][0] := 0;
      end;
      if LResult.Drums[C][0] > 0 then
      begin
        LKickBodySamples[LKickBodyCnt] := LAttackLevel[C][1] / LPeak[1];
        LKickFluxSamples[LKickBodyCnt] := LCellBandPeak[C][1];
        Inc(LKickBodyCnt);
        if LHasBand2Mag and
           ((LAttackLevel[C][2] / LPeak[2]) >= 0.45) and
           (LCellBandPeak[C][2] >= LBandMed[2] * 3.0) and
           (LCellAirAtkContrast[C] >= 1.6) then
        begin
          LKickTailSamples[LKickTailCnt] := LCellAirTailRatio[C];
          Inc(LKickTailCnt);
        end;
      end;
    end;
    LHasKickBaseline := LKickBodyCnt >= 4;
    LHasKitContext := (LKickBodyCnt * 100 >= LCount * 10) or
      ((LHatCnt * 100 >= LCount * 10) and LContrast[2]);
    LKickBodyP25 := 0.0;
    LKickFluxP25 := 0.0;
    if LHasKickBaseline then
    begin
      SetLength(LKickBodySamples, LKickBodyCnt);
      SetLength(LKickFluxSamples, LKickBodyCnt);
      LKickBodyP25 := PercentileDouble(LKickBodySamples, 0.25);
      LKickFluxP25 := PercentileDouble(LKickFluxSamples, 0.25);
    end;
    LHasBimodalKickTail := False;
    LKickTailP25 := 0.0;
    LKickTailP80 := 0.0;
    LKickTailSplit := 0.0;
    if LKickTailCnt >= 6 then
    begin
      SetLength(LKickTailSamples, LKickTailCnt);
      LKickTailP25 := PercentileDouble(LKickTailSamples, 0.25);
      LKickTailP80 := PercentileDouble(LKickTailSamples, 0.80);
      LHasBimodalKickTail := (LKickTailP80 >= LKickTailP25 * 1.40) and
        (LKickTailP80 >= 0.14);
      LKickTailSplit := LKickTailP25 + 0.46 * (LKickTailP80 - LKickTailP25);
    end;
    { Pass B: resolve snares/claps including coincident kick + broadband clap/snare
      (where a four-on-the-floor kick keeps LLow ~ 1.0 alongside a genuine mid+air crack). }
    for C := 0 to LCount - 1 do
    begin
      if not LResult.Known[C] or (LResult.PitchOrigins[C] = mppSilence) then Continue;
      { Reject narrowband string-pick / strum transients in strongly harmonic
        drumless or exposed-instrument passages:
        1) No real kit context while harmonic sustain dominates percussive RMS;
        2) Zero kicks with low percussive ratio while harmonic sustain dominates;
        3) Zero hats and zero high-band drum contrast across the entire window
           while harmonic sustain overwhelms percussive RMS without bright >2 kHz wire crack. }
      if (((not LHasKitContext) and
           (LCellHarmRms[C] > AObservations.AnalysisOptions.SilenceRms) and
           (LCellPercRms[C] < LCellHarmRms[C] * 0.85)) or
          ((LKickBodyCnt = 0) and (AObservations.PercussiveRatio < 0.26) and
           (LCellHarmRms[C] > AObservations.AnalysisOptions.SilenceRms) and
           (LCellPercRms[C] < LCellHarmRms[C] * 0.65)) or
          ((LHatCnt = 0) and (not LContrast[2]) and
           (LCellHarmRms[C] > AObservations.AnalysisOptions.SilenceRms) and
           (LCellPercRms[C] < LCellHarmRms[C] * 0.55) and
           (LAttackLevel[C][2] < LAttackLevel[C][1] * 0.25))) then
      begin
        LResult.Drums[C][1] := 0;
        Continue;
      end;
      LLow := LAttackLevel[C][0] / LPeak[0];
      LBody := LAttackLevel[C][1] / LPeak[1];
      LAir := LAttackLevel[C][2] / LPeak[2];
      if LContrast[1] then
      begin
        { A real snare/clap transient carries broadband upper-band wire/crack
          energy (>2 kHz), unlike narrowband mid-register tonal chord leakage. }
        if (LBody >= 0.70) and (LCellBandPeak[C][1] > LBandMed[1] * 1.5) and
           (LCellBandPeak[C][1] >= LCellBandMean[C][1] * 2.6) and
           (LAttackLevel[C][2] >= LAttackLevel[C][1] * 0.04) then
          LResult.Drums[C][1] := Velocity(LBody)
        else if LBody < 0.58 then
        begin
          LResult.Drums[C][1] := 0;
          if LHasKitContext and (LBody >= 0.48) and
             (LCellBandPeak[C][1] > LBandMed[1] * 1.4) and
             (LAttackLevel[C][2] >= LAttackLevel[C][1] * 0.04) then
          begin
            LResult.DrumEvidence[C][1] := dseAmbiguousCandidate;
            LResult.DrumConfidence01[C][1] := Byte(Max(25, Min(55, Round(50.0 * LBody))));
          end;
        end;
      end
      else if LContrast[0] and LContrast[2] then
      begin
        { Broadband crack with a mid-band body. Permit BOTH solo mid-dominant snares
          AND coincident kick+clap/snare hits separated either by bimodal post-onset
          broadband decay physics (tail > split over sharp attack + mid body) or,
          when no bimodal tail contrast exists, elevated Band-1 body & flux above
          bare-kick cells alongside a sharp >2 kHz wire/clap crack. }
        if LHasBimodalKickTail then
          LCoincidentCrack := (LResult.Drums[C][0] > 0) and
            (LAir >= 0.52) and (LBody >= 0.48) and
            (LAttackLevel[C][2] >= LAttackLevel[C][1] * 0.05) and
            (LCellBandPeak[C][2] >= LCellBandMean[C][2] * 2.4) and
            (LCellBandPeak[C][2] >= LBandMed[2] * 2.5) and
            (LCellBandPeak[C][1] >= LBandMed[1] * 1.40) and
            (LCellAirAtkContrast[C] >= 1.6) and
            ((LCellAirTailRatio[C] >= LKickTailSplit) or
             ((LBody >= LKickBodyP25 * 1.48) and (LCellBandPeak[C][1] >= LCellBandMean[C][1] * 2.5)))
        else
          LCoincidentCrack := (LResult.Drums[C][0] > 0) and
            (LAir >= 0.58) and (LBody >= 0.58) and
            (LAttackLevel[C][2] >= LAttackLevel[C][1] * 0.05) and
            (LCellBandPeak[C][1] >= LCellBandMean[C][1] * 2.3) and
            (LCellBandPeak[C][1] >= LBandMed[1] * 1.55) and
            (LCellBandPeak[C][2] >= LCellBandMean[C][2] * 2.4) and
            (LCellBandPeak[C][2] >= LBandMed[2] * 1.8) and
            ((not LHasKickBaseline) or
             ((LBody >= LKickBodyP25 * 1.18) and (LCellBandPeak[C][1] >= LKickFluxP25 * 1.28)) or
             (LBody >= LKickBodyP25 * 1.35));
        if ((LAir >= 0.55) and (LBody >= 0.55) and (LBody > LLow * 1.08) and
            (LCellBandPeak[C][1] >= LCellBandMean[C][1] * 2.4)) or
           LCoincidentCrack then
          LResult.Drums[C][1] := Velocity(Sqrt(LBody * LAir))
        else
        begin
          LResult.Drums[C][1] := 0;
          { Phase D4: Preserve borderline occluded coincident snare/clap evidence
            as dseAmbiguousCandidate instead of prematurely converting it to silence. }
          if LHasKitContext and (LResult.Drums[C][0] > 0) and
             (LAir >= 0.50) and (LBody >= 0.45) and
             (LCellBandPeak[C][2] >= LBandMed[2] * 2.0) and
             ((LHasBimodalKickTail and (LCellAirTailRatio[C] >= LKickTailP25 * 1.25)) or
              ((not LHasBimodalKickTail) and (LCellBandPeak[C][1] >= LBandMed[1] * 1.40))) then
          begin
            LResult.DrumEvidence[C][1] := dseAmbiguousCandidate;
            LResult.DrumConfidence01[C][1] := Byte(Max(28, Min(58, Round(55.0 * Sqrt(LBody * LAir)))));
          end;
        end;
      end
      else if (not LContrast[2]) and (LResult.Drums[C][1] > 0) and
              (LCellHarmRms[C] > AObservations.AnalysisOptions.SilenceRms) and
              (LCellPercRms[C] < LCellHarmRms[C] * 0.65) then
        LResult.Drums[C][1] := 0;
    end;
  end;

  procedure FinalizeDrumEvidenceAndOffsets;
  var
    C, J, LOffMs: Integer;
  begin
    SetLength(LResult.DrumEvidence, LCount);
    SetLength(LResult.DrumConfidence01, LCount);
    SetLength(LResult.DrumOffsetsMs, LCount);
    for C := 0 to LCount - 1 do
    begin
      for J := 0 to 2 do
      begin
        if not LResult.Known[C] then
        begin
          LResult.DrumEvidence[C][J] := dseUnknown;
          LResult.DrumConfidence01[C][J] := 0;
          LResult.DrumOffsetsMs[C][J] := 0;
        end
        else if LResult.PitchOrigins[C] = mppSilence then
        begin
          LResult.DrumEvidence[C][J] := dseConfirmedRest;
          LResult.DrumConfidence01[C][J] := 100;
          LResult.DrumOffsetsMs[C][J] := 0;
        end
        else if LResult.Drums[C][J] > 0 then
        begin
          LResult.DrumEvidence[C][J] := dseConfirmedAttack;
          LResult.DrumConfidence01[C][J] := Byte(Min(100, Max(55,
            Round(55.0 + 45.0 * (LResult.Drums[C][J] / 122.0)))));
          LOffMs := Round(1000.0 * (LCellBandPeakFrame[C][J] - LCellStarts[C]) / Max(1, ASampleRate));
          LResult.DrumOffsetsMs[C][J] := SmallInt(Max(-250, Min(250, LOffMs)));
        end
        else if LResult.DrumEvidence[C][J] = dseAmbiguousCandidate then
        begin
          if LResult.DrumConfidence01[C][J] = 0 then
            LResult.DrumConfidence01[C][J] := 35;
          LOffMs := Round(1000.0 * (LCellBandPeakFrame[C][J] - LCellStarts[C]) / Max(1, ASampleRate));
          LResult.DrumOffsetsMs[C][J] := SmallInt(Max(-250, Min(250, LOffMs)));
        end
        else
        begin
          LResult.DrumEvidence[C][J] := dseConfirmedRest;
          LResult.DrumConfidence01[C][J] := 80;
          LResult.DrumOffsetsMs[C][J] := 0;
        end;
      end;
    end;
  end;

  procedure RecoverUpperAttacks;
  var
    LStrength: TEnvelopeSeries;
    C, H, K: Integer;
    LCenter: Int64;
  begin
    if not LWideBand or (LCount < 2) or (Length(AObservations.UpperAttacks) = 0) then Exit;
    SetLength(LStrength, LCount);
    C := 0;
    for H := 0 to High(AObservations.UpperAttacks) do
    begin
      if AObservations.UpperAttacks[H] <= 0.0 then Continue;
      LCenter := AObservations.Features[H].StartFrame +
        AObservations.AnalysisOptions.WindowFrames div 2;
      { Assign to the nearest attack, including early strokes. Don't wrap
        a trailing partial cell into the last complete beat. }
      while (C < LCount) and
        (LCenter * 2 >= LCellStarts[C] + LCellStarts[C + 1]) do Inc(C);
      if C >= LCount then Break;
      if AObservations.UpperAttacks[H] > LStrength[C] then
      begin
        LStrength[C] := AObservations.UpperAttacks[H];
        if C div 8 < Length(LResult.BarDiagnostics) then
          LResult.BarDiagnostics[C div 8].UpperAttacks[C mod 8].Frame := LCenter;
      end;
    end;
    { Keep ambiguous rises available to inspect, outside the hat vote. }
    for C := 0 to LCount - 1 do
      if not LResult.Known[C] or (LResult.PitchOrigins[C] = mppSilence) or
         (LResult.Drums[C][1] <> 0) then LStrength[C] := 0.0;
    { A lone splash may be a pick or a snare wire. Require separate
      upper-band attacks nearby, never fill the gaps between them. }
    for C := 0 to LCount - 1 do
      if (LStrength[C] > 0.0) and (LResult.Drums[C][2] = 0) then
        for K := Max(0, C - 4) to Min(LCount - 1, C + 4) do
          if (K <> C) and (LStrength[K] > 0.0) then
          begin
            LResult.Drums[C][2] := Round(78 * Min(1.0, LStrength[C]));
            if C div 8 < Length(LResult.BarDiagnostics) then
              LResult.BarDiagnostics[C div 8].UpperAttacks[C mod 8].ProposedHat := True;
            Break;
          end;
  end;

  function SupportedBassAttack(const ACell: Integer): Boolean;
  var
    LMinimum: Double;
  begin
    { The high-resolution bass flux is the fraction of newly arrived
      spectral magnitude. Require genuinely elevated low-band articulation
      across neighboring cells so smooth sustained sub-bass stays sustained
      while steady equal-velocity driving eighth-note basslines keep every
      articulated attack without artificial alternation. }
    LMinimum := Max(0.24, 0.72 * LBassFluxMed);
    Result := (LBassFluxMed >= 0.24) and
      (LCellBassRms[ACell] > AObservations.AnalysisOptions.SilenceRms) and
      ((not LBassHasContrast) or (LCellBassRms[ACell] >= LActiveBassP90 * 0.40)) and
      (LCellBassFlux[ACell] >= LMinimum) and
      ((ACell = 0) or (LCellBassFlux[ACell - 1] >= LMinimum)) and
      ((ACell = High(LCellBassFlux)) or (LCellBassFlux[ACell + 1] >= LMinimum));
  end;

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
  Need((Length(AObservations.UpperAttacks) = 0) or
    ((ASampleRate >= 32000) and (Length(AObservations.UpperAttacks) = Length(AObservations.Features))),
    'Upper attacks require the full-rate feature clock');
  LMaximumRms := 0;
  for I := 0 to High(AObservations.Features) do
  begin
    if Length(AObservations.UpperAttacks) > 0 then
    begin
      RequireFinite(AObservations.UpperAttacks[I], 'Upper attack strength');
      Need((AObservations.UpperAttacks[I] >= 0.0) and (AObservations.UpperAttacks[I] <= 1.0),
        'Upper attack strength outside 0..1');
    end;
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
      begin
        LBandSamples[I] := AObservations.PercussiveBands[J].PositiveFlux[I];
        RequireFinite(LBandSamples[I], 'Percussive flux');
        Need(LBandSamples[I] >= 0, 'Percussive flux must be nonnegative');
        if Length(AObservations.PercussiveBands[J].Magnitude) = Length(AObservations.Features) then
        begin
          RequireFinite(AObservations.PercussiveBands[J].Magnitude[I], 'Percussive magnitude');
          Need(AObservations.PercussiveBands[J].Magnitude[I] >= 0, 'Percussive magnitude must be nonnegative');
        end;
      end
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

    // Sub-Beat Fractional Grid Phase Alignment: before Pass 1 cell aggregation, when LCount >= 16,
    // search 24 fractional phase offsets phi in [0, StepFrames) so rhythmic transients land cleanly
    // near frac = 0.08 inside each 8th-note cell rather than straddling cell boundaries.
    LPhaseOffsetFrames := 0;
    if ((LCount > 16) or ((LCount = 16) and (ASampleRate >= 16000))) and
       (Length(AObservations.Features) >= 16) then
    begin
      LStepFrames := (ASampleRate * 0.5) * (ATempoMicroseconds / 1000000.0);
      if LStepFrames >= 64.0 then
      begin
        LMaxFeatFlux := 0.0;
        for I := 2 to High(AObservations.Features) do
          if AObservations.Features[I].Flux > LMaxFeatFlux then
            LMaxFeatFlux := AObservations.Features[I].Flux;
        SetLength(LPhaseFlux, Length(AObservations.Features));
        LPhaseFlux[0] := 0.0;
        LPhaseFlux[1] := 0.0;
        LActivePhaseHops := 0;
        for I := 2 to High(AObservations.Features) do
        begin
          LPhaseF := 0.0;
          if LUseSep and (ASampleRate >= 16000) and (Length(AObservations.PercussiveBands) = 3) and
            (Length(AObservations.PercussiveBands[0].PositiveFlux) = Length(AObservations.Features)) and
            (Length(AObservations.PercussiveBands[1].PositiveFlux) = Length(AObservations.Features)) and
            (Length(AObservations.PercussiveBands[2].PositiveFlux) = Length(AObservations.Features)) then
          begin
            if LBandMax[0] > 1E-6 then
              LPhaseF := LPhaseF + 0.40 * (AObservations.PercussiveBands[0].PositiveFlux[I] / LBandMax[0]);
            if LBandMax[1] > 1E-6 then
              LPhaseF := LPhaseF + 0.35 * (AObservations.PercussiveBands[1].PositiveFlux[I] / LBandMax[1]);
            if LBandMax[2] > 1E-6 then
              LPhaseF := LPhaseF + 0.15 * (AObservations.PercussiveBands[2].PositiveFlux[I] / LBandMax[2]);
            if LMaxFeatFlux > 1E-6 then
              LPhaseF := LPhaseF + 0.10 * (AObservations.Features[I].Flux / LMaxFeatFlux);
            if (AObservations.PercussiveBands[0].PositiveFlux[I] >= 0.02) or
               (AObservations.PercussiveBands[1].PositiveFlux[I] >= 0.02) or
               (AObservations.PercussiveBands[2].PositiveFlux[I] >= 0.02) or
               (AObservations.Features[I].Flux >= 0.02) then
              Inc(LActivePhaseHops);
          end
          else
          begin
            if LBandMax[0] > 1E-6 then
              LPhaseF := LPhaseF + 0.35 * (AObservations.Bands[0].PositiveFlux[I] / LBandMax[0]);
            if LBandMax[1] > 1E-6 then
              LPhaseF := LPhaseF + 0.35 * (AObservations.Bands[1].PositiveFlux[I] / LBandMax[1]);
            if LBandMax[2] > 1E-6 then
              LPhaseF := LPhaseF + 0.15 * (AObservations.Bands[2].PositiveFlux[I] / LBandMax[2]);
            if LMaxFeatFlux > 1E-6 then
              LPhaseF := LPhaseF + 0.15 * (AObservations.Features[I].Flux / LMaxFeatFlux);
            if (AObservations.Bands[0].PositiveFlux[I] >= 0.02) or
               (AObservations.Bands[1].PositiveFlux[I] >= 0.02) or
               (AObservations.Bands[2].PositiveFlux[I] >= 0.02) or
               (AObservations.Features[I].Flux >= 0.02) then
              Inc(LActivePhaseHops);
          end;
          LPhaseFlux[I] := LPhaseF;
        end;

        if LActivePhaseHops >= 8 then
        begin
          { Subtract steady sustain/decay/reverb pedestal so only genuine onset
            transients drive the 24-phase concentration score (O(N), zero sort). }
          LPhaseFloor := 0.0;
          for I := 2 to High(AObservations.Features) do
            LPhaseFloor := LPhaseFloor + LPhaseFlux[I];
          LPhaseFloor := (LPhaseFloor / Max(1, Length(AObservations.Features) - 2)) * 1.15;
          for I := 2 to High(AObservations.Features) do
            LPhaseFlux[I] := Max(0.0, LPhaseFlux[I] - LPhaseFloor);

          LMeanPhaseScore := 0.0;
          LBestPhase := 0;
          for J := 0 to 23 do
          begin
            LPhi := (J * LStepFrames) / 24.0;
            LPhaseScore[J] := 0.0;
            for I := 2 to High(AObservations.Features) do
            begin
              if LPhaseFlux[I] <= 1E-9 then Continue;
              LHopFrame := AObservations.Features[I].StartFrame + AObservations.AnalysisOptions.HopFrames * 0.5;
              LPhasePos := (LHopFrame - LPhi) / LStepFrames;
              LPhaseFrac := LPhasePos - Floor(LPhasePos);
              LPhaseDist := Abs(LPhaseFrac - 0.16);
              if LPhaseDist > 0.5 then LPhaseDist := 1.0 - LPhaseDist;
              LPhaseScore[J] := LPhaseScore[J] + LPhaseFlux[I] * (0.5 * (1.0 + Cos(2.0 * Pi * LPhaseDist)));
            end;
            LMeanPhaseScore := LMeanPhaseScore + LPhaseScore[J];
            if LPhaseScore[J] > LPhaseScore[LBestPhase] then
              LBestPhase := J;
          end;
          LMeanPhaseScore := LMeanPhaseScore / 24.0;
          LZeroPhaseScore := LPhaseScore[0];
          if (LMeanPhaseScore > 1E-9) and
             (LPhaseScore[LBestPhase] > LMeanPhaseScore * 1.18) and
             (LBestPhase > 0) and
             ((LCount > 16) or (LPhaseScore[LBestPhase] > LZeroPhaseScore * 1.16)) then
          begin
            LPhaseOffsetFrames := Round((LBestPhase * LStepFrames) / 24.0);
            if LPhaseOffsetFrames >= Trunc(LStepFrames) then
              LPhaseOffsetFrames := Max(0, Trunc(LStepFrames) - 1);
            while (LCount > 1) and
              (LClock.FrameAtTick(LCount * PitchPatternStepTicks, ASampleRate, frCeiling) + LPhaseOffsetFrames > ASourceFrames) do
              Dec(LCount);
          end;
        end;
      end;
    end;

    if (AObservations.PitchFrames > 0) then
    begin
      if LPhaseOffsetFrames = 0 then
      begin
        if Int64(AObservations.PitchFrames) * 2000000 >= Int64(MusicalPitchRate) * ATempoMicroseconds then
          LPattern := QuantizePitchPattern(AObservations.ChannelPitches[AChannel], MusicalPitchRate,
            AObservations.PitchFrames, ATempoMicroseconds);
      end
      else
      begin
        LPitchShift := Round(LPhaseOffsetFrames * (MusicalPitchRate / ToFloat64(ASampleRate)));
        LPitchRem := AObservations.PitchFrames - LPitchShift;
        if (LPitchRem > 0) and
          (Int64(LPitchRem) * 2000000 >= Int64(MusicalPitchRate) * ATempoMicroseconds) then
        begin
          LShiftedSpans := nil;
          LPrevSpanEnd := 0;
          for I := 0 to High(AObservations.ChannelPitches[AChannel]) do
          begin
            LSpan := AObservations.ChannelPitches[AChannel][I];
            LNewSpanStart := Max(LPrevSpanEnd, Max(0, LSpan.StartFrame - LPitchShift));
            LNewSpanEnd := Min(LPitchRem, LSpan.EndFrame - LPitchShift);
            if LNewSpanEnd > LNewSpanStart then
            begin
              J := Length(LShiftedSpans);
              SetLength(LShiftedSpans, J + 1);
              LShiftedSpans[J] := LSpan;
              LShiftedSpans[J].StartFrame := LNewSpanStart;
              LShiftedSpans[J].EndFrame := LNewSpanEnd;
              LPrevSpanEnd := LNewSpanEnd;
            end;
          end;
          LPattern := QuantizePitchPattern(LShiftedSpans, MusicalPitchRate,
            LPitchRem, ATempoMicroseconds);
        end;
      end;
    end;

    SetLength(LResult.Frames, LCount);
    SetLength(LResult.Known, LCount);
    SetLength(LResult.PitchOrigins, LCount);
    SetLength(LResult.Drums, LCount);
    SetLength(LResult.LeadGestures, LCount);

    // Pass 1: Aggregate cell-level acoustic measurements and robust baselines
    SetLength(LCellRms, LCount);
    SetLength(LCellHarmRms, LCount);
    SetLength(LCellBassRms, LCount);
    SetLength(LCellPercRms, LCount);
    SetLength(LCellPower, LCount);
    SetLength(LCellHarmPower, LCount);
    SetLength(LCellBassPower, LCount);
    SetLength(LCellHarmFlux, LCount);
    SetLength(LCellBassFlux, LCount);
    SetLength(LCellChroma, LCount);
    SetLength(LCellBassChroma, LCount);
    SetLength(LCellBandPeak, LCount);
    SetLength(LAttackLevel, LCount);
    SetLength(LCellBandMean, LCount);
    SetLength(LCellBandPeakFrame, LCount);
    SetLength(LCellStarts, LCount + 1);
    for LCell := 0 to LCount do
      LCellStarts[LCell] := Min(Int64(ASourceFrames),
        LClock.FrameAtTick(LCell * PitchPatternStepTicks, ASampleRate, frCeiling) + LPhaseOffsetFrames);

    { Universal Per-Bar Adaptive Beat-Phase & Local-Tempo Tracker:
      Tracks natural human tempo breathing (+/-2..6% rubato over 30 s) incrementally
      bar-by-bar by searching local bar tempo scale [0.92..1.08] from each tracked
      bar downbeat, so cumulative rubato never walks off-grid and smears Kick/Snare
      anchors across steps. Strict monotonicity and source bounds are preserved;
      quiet/ambient windows stay locked to the nominal clock. }
    LBarCountTrack := LCount div 8;
    if (LActivePhaseHops >= 8) and (LBarCountTrack >= 2) and (Length(LPhaseFlux) = Length(AObservations.Features)) then
    begin
      { First refine Bar 0's local starting phase against the first 2 bars so a
        drifting clip's global average phase never starts Bar 0 off-beat. }
      LTrackHopStart := 2;
      LTrackHopEnd := Min(High(AObservations.Features),
        Trunc((LCellStarts[Min(LCount, 16)] + 2.0 * LStepFrames) / Max(1, AObservations.AnalysisOptions.HopFrames)));
      LBestDelta := 0;
      LBestTrackScore := -1.0;
      for LDeltaStep := -8 to 8 do
      begin
        LCandOff := LDeltaStep * (0.05 * LStepFrames);
        if (LCellStarts[0] + Round(LCandOff) < 0) or
           (LCellStarts[0] + Round(LCandOff) >= Trunc(LStepFrames)) then Continue;
        LCandScoreTrack := 0.0;
        for I := LTrackHopStart to LTrackHopEnd do
        begin
          if LPhaseFlux[I] <= 1E-9 then Continue;
          LHopFrame := AObservations.Features[I].StartFrame + AObservations.AnalysisOptions.HopFrames * 0.5;
          LPhasePos := (LHopFrame - (LCellStarts[0] + LCandOff)) / LStepFrames;
          LPhaseFrac := LPhasePos - Floor(LPhasePos);
          LPhaseDist := Abs(LPhaseFrac - 0.16);
          if LPhaseDist > 0.5 then LPhaseDist := 1.0 - LPhaseDist;
          LCandScoreTrack := LCandScoreTrack + LPhaseFlux[I] * (0.5 * (1.0 + Cos(2.0 * Pi * LPhaseDist)));
        end;
        LCandScoreTrack := LCandScoreTrack * (1.0 - 0.006 * Abs(LDeltaStep));
        if LCandScoreTrack > LBestTrackScore then
        begin
          LBestTrackScore := LCandScoreTrack;
          LBestDelta := LDeltaStep;
        end;
      end;
      LPrevBarEndFrame := Max(Int64(0), LCellStarts[0] + Round(LBestDelta * 0.05 * LStepFrames));
      LCellStarts[0] := LPrevBarEndFrame;

      LMinBarFrames := Max(Int64(8), Round(LStepFrames * 8.0 * 0.92));
      LMaxBarFrames := Max(LMinBarFrames + 8, Round(LStepFrames * 8.0 * 1.08));
      for LBarIdxTrack := 0 to LBarCountTrack - 1 do
      begin
        LBarStartFrame := LPrevBarEndFrame;
        LTrackHopStart := Max(2, Trunc((LBarStartFrame - 0.5 * LStepFrames) / Max(1, AObservations.AnalysisOptions.HopFrames)));
        LTrackHopEnd := Min(High(AObservations.Features), Trunc((LBarStartFrame + 9.2 * LStepFrames) / Max(1, AObservations.AnalysisOptions.HopFrames)));
        LBestDelta := 0;
        LBestTrackScore := -1.0;
        { Search local bar duration ratio 1.00 + LDeltaStep * 0.01 in [0.92..1.08] }
        for LDeltaStep := -8 to 8 do
        begin
          LCandOff := LStepFrames * (1.0 + LDeltaStep * 0.01); // local 8th-note step length for this bar
          LCandScoreTrack := 0.0;
          for I := LTrackHopStart to LTrackHopEnd do
          begin
            if LPhaseFlux[I] <= 1E-9 then Continue;
            LHopFrame := AObservations.Features[I].StartFrame + AObservations.AnalysisOptions.HopFrames * 0.5;
            LPhasePos := (LHopFrame - LBarStartFrame) / LCandOff;
            if (LPhasePos < -0.35) or (LPhasePos > 8.65) then Continue;
            LPhaseFrac := LPhasePos - Floor(LPhasePos);
            LPhaseDist := Abs(LPhaseFrac - 0.16);
            if LPhaseDist > 0.5 then LPhaseDist := 1.0 - LPhaseDist;
            LCandScoreTrack := LCandScoreTrack + LPhaseFlux[I] * (0.5 * (1.0 + Cos(2.0 * Pi * LPhaseDist)));
          end;
          { Gentle preference for nominal tempo keeps quiet/drumless bars rock-steady }
          LCandScoreTrack := LCandScoreTrack * (1.0 - 0.005 * Abs(LDeltaStep));
          if LCandScoreTrack > LBestTrackScore then
          begin
            LBestTrackScore := LCandScoreTrack;
            LBestDelta := LDeltaStep;
          end;
        end;
        if (LBestDelta <> 0) and MovingNotesOnGrid(LTrackHopStart, LTrackHopEnd,
          LBarStartFrame, LStepFrames) then LBestDelta := 0;
        LBarEndFrame := LBarStartFrame + Round(LStepFrames * 8.0 * (1.0 + LBestDelta * 0.01));
        if LBarEndFrame < LBarStartFrame + LMinBarFrames then
          LBarEndFrame := LBarStartFrame + LMinBarFrames
        else if LBarEndFrame > LBarStartFrame + LMaxBarFrames then
          LBarEndFrame := LBarStartFrame + LMaxBarFrames;
        if LBarEndFrame > Int64(ASourceFrames) - (LCount - (LBarIdxTrack + 1) * 8) then
          LBarEndFrame := Max(LBarStartFrame + 8, Int64(ASourceFrames) - (LCount - (LBarIdxTrack + 1) * 8));
        for LCellSub := 0 to 8 do
          LCellStarts[LBarIdxTrack * 8 + LCellSub] :=
            LBarStartFrame + ((LBarEndFrame - LBarStartFrame) * LCellSub) div 8;
        LPrevBarEndFrame := LBarEndFrame;
      end;
      { Smoothly distribute any trailing partial-bar cells up to ASourceFrames }
      if LBarCountTrack * 8 < LCount then
      begin
        LBarStartFrame := LCellStarts[LBarCountTrack * 8];
        LBarEndFrame := Min(Int64(ASourceFrames), LClock.FrameAtTick(LCount * PitchPatternStepTicks, ASampleRate, frCeiling) + LPhaseOffsetFrames);
        if LBarEndFrame <= LBarStartFrame + (LCount - LBarCountTrack * 8) then
          LBarEndFrame := Min(Int64(ASourceFrames), LBarStartFrame + Max(Int64(LCount - LBarCountTrack * 8), Round(LStepFrames * (LCount - LBarCountTrack * 8))));
        for LCellSub := 1 to LCount - LBarCountTrack * 8 do
          LCellStarts[LBarCountTrack * 8 + LCellSub] :=
            LBarStartFrame + ((LBarEndFrame - LBarStartFrame) * LCellSub) div (LCount - LBarCountTrack * 8);
      end;
    end;

    SetLength(LCellLeadMidi, LCount);
    SetLength(LCellLeadRms, LCount);
    SetLength(LCellSubKickShare, LCount);
    LHasSubKickShare := LUseSep and (Length(AObservations.SubKickShare01) = Length(AObservations.Features));
    SetLength(LLeadRmsSamples, LCount);
    LLeadRmsCnt := 0;
    SetLength(LFluxSamples, LCount);
    SetLength(LBassFluxSamples, LCount);
    LActiveCount := 0;
    LUseHiResLead := AObservations.HasHiResChroma and
      (Length(AObservations.LeadSpectralMidi) = Length(AObservations.Features));

    for LCell := 0 to LCount - 1 do
    begin
      LStart := LCellStarts[LCell];
      LEnd := LCellStarts[LCell + 1];
      if LEnd <= LStart then LEnd := Min(Int64(ASourceFrames), LStart + 1);
      LClasses := Default(TPitchClassWeights);
      LBassClasses := Default(TPitchClassWeights);
      LPower := 0;
      LHarmPower := 0;
      LBassPower := 0;
      LPercPower := 0;
      LWeight := 0;
      LFlux := 0;
      LBassFlux := 0;
      LBandHops := 0;
      LLeadHits := 0;
      LFirstLeadFrac := -1.0;
      LHalf0FluxPeak := 0.0;
      LHalf1FluxPeak := 0.0;
      LHalfHarmFluxPeak[0] := 0.0;
      LHalfHarmFluxPeak[1] := 0.0;
      LCellPeakHarmRms := 0.0;
      LStrongLeadFrac := -1.0;
      LCellLeadRms[LCell] := 0.0;
      for LHIdx := 0 to 1 do
      begin
        LHalfHits[LHIdx] := 0;
        LHalfRmsSum[LHIdx] := 0.0;
        LHalfCnt[LHIdx] := 0;
      end;
      for LTIdx := 0 to 2 do
      begin
        LThirdHits[LTIdx] := 0;
        LThirdPeak[LTIdx] := 0;
        LQuietThird[LTIdx] := False;
      end;
      if LUseHiResLead then
      begin
        for J := 0 to 127 do
          LLeadVotes[J] := 0;
        for J := 52 to 88 do
        begin
          LHalfVotes[0, J] := 0;
          LHalfVotes[1, J] := 0;
          LThirdVotes[0, J] := 0;
          LThirdVotes[1, J] := 0;
          LThirdVotes[2, J] := 0;
        end;
      end;
      for J := 0 to 2 do
      begin
        LCellBandPeak[LCell][J] := 0;
        LCellBandMean[LCell][J] := 0;
        LCellBandPeakFrame[LCell][J] := LStart;
      end;
      LFirst := Min(High(AObservations.Features), Max(0, LStart div AObservations.AnalysisOptions.HopFrames));
      LLast := Min(High(AObservations.Features), Max(LFirst, (LEnd - 1) div AObservations.AnalysisOptions.HopFrames));
      { Pick one estimator per cell. Mixing two registers during gaps would
        invent a melodic interval every time the shorter window lost lock. }
      LMovingHits := 0;
      if LUseHiResLead and (ASampleRate >= 16000) and
         (Length(AObservations.MovingMidi) = Length(AObservations.Features)) then
        for I := LFirst to LLast do
          if AObservations.MovingMidi[I] in [40..76] then Inc(LMovingHits);
      LMoving := LMovingHits * 100 >= (LLast - LFirst + 1) * 40;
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
        LHarmPower := LHarmPower + Sqr(LHarmFeat.Rms) * LOverlap;
        LBassPower := LBassPower + Sqr(LBassFeat.Rms) * LOverlap;
        if LUseSep and (I < Length(AObservations.PercussiveEnv)) then
          LPercPower := LPercPower + Sqr(AObservations.PercussiveEnv[I]) * LOverlap;
        for J := 0 to 11 do
        begin
          LClasses[J] := LClasses[J] + LHarmFeat.Chroma[J] * LOverlap;
          LBassClasses[J] := LBassClasses[J] + LBassFeat.Chroma[J] * LOverlap;
        end;
        LFlux := Max(LFlux, LHarmFeat.Flux);
        LBassFlux := Max(LBassFlux, LBassFeat.Flux);
        LHopMid := LFeature.StartFrame + AObservations.AnalysisOptions.HopFrames * 0.5;
        LU := (LHopMid - LStart) / Max(1.0, ToFloat64(LEnd - LStart));
        if LU < 0.0 then LU := 0.0 else if LU > 0.9999 then LU := 0.9999;
        if LU < 0.5 then LHIdx := 0 else LHIdx := 1;
        if LU < (1.0 / 3.0) then LTIdx := 0
        else if LU < (2.0 / 3.0) then LTIdx := 1
        else LTIdx := 2;
        LThirdPeak[LTIdx] := Max(LThirdPeak[LTIdx], LFeature.Flux);
        if LFeature.Rms <= AObservations.AnalysisOptions.SilenceRms then
          LQuietThird[LTIdx] := True;
        LHalfRmsSum[LHIdx] := LHalfRmsSum[LHIdx] + LFeature.Rms;
        Inc(LHalfCnt[LHIdx]);
        if LFeature.Rms > LCellPeakHarmRms then
          LCellPeakHarmRms := LFeature.Rms;
        { Keep the two scales separate. The harmonic analysis has a
          longer window and its peak may span both halves of a note. }
        LHalfHarmFluxPeak[LHIdx] := Max(LHalfHarmFluxPeak[LHIdx], LHarmFeat.Flux);
        if (LHIdx = 0) and (LFeature.Flux > LHalf0FluxPeak) then
          LHalf0FluxPeak := LFeature.Flux
        else if (LHIdx = 1) and (LFeature.Flux > LHalf1FluxPeak) then
          LHalf1FluxPeak := LFeature.Flux;
        if LUseHiResLead then
        begin
          if LMoving then
          begin
            LMidiVal := AObservations.MovingMidi[I];
            if not (LMidiVal in [40..76]) then LMidiVal := -1
            { Use one octave shift throughout the measured range. Folding
              individual notes at 79 would turn G to G# into a leap down. }
            else Inc(LMidiVal, 12);
          end
          else
          begin
            LMidiVal := AObservations.LeadSpectralMidi[I];
            if (LMidiVal >= 0) and (LMidiVal <= 127) then
            begin
              while LMidiVal < 60 do Inc(LMidiVal, 12);
              while LMidiVal > 79 do Dec(LMidiVal, 12);
            end;
          end;
          if (LMidiVal >= 52) and (LMidiVal <= 88) then
          begin
            Inc(LLeadVotes[LMidiVal]);
            Inc(LLeadHits);
            Inc(LHalfVotes[LHIdx, LMidiVal]);
            Inc(LHalfHits[LHIdx]);
            Inc(LThirdVotes[LTIdx, LMidiVal]);
            Inc(LThirdHits[LTIdx]);
            LCellLeadRms[LCell] := LCellLeadRms[LCell] + LHarmFeat.Rms;
            if LFirstLeadFrac < 0.0 then
              LFirstLeadFrac := LU;
          end;
        end;
        Inc(LBandHops);
      end;
      { A pitched note occupies the interval following its onset. A transient
        belongs to the nearest grid point, including hits just ahead of it.
        Split between adjacent grid points and assign each hop only once. }
      LDrumFirst := LFirst;
      LDrumLast := LLast;
      if LUseSep and (ASampleRate >= 16000) then
      begin
        if LCell = 0 then
          LDrumFirst := 0
        else
          LDrumFirst := (LCellStarts[LCell - 1] + LStart) div
            (2 * AObservations.AnalysisOptions.HopFrames);
        LDrumLast := Min(High(AObservations.Features), (LStart + LEnd) div
          (2 * AObservations.AnalysisOptions.HopFrames) - 1);
      end;
      LDrumHops := LDrumLast - LDrumFirst + 1;
      for I := LDrumFirst to LDrumLast do
      begin
        LFeature := AObservations.Features[I];
        for J := 0 to 2 do
        begin
          if LUseSep and (Length(AObservations.PercussiveBands[J].PositiveFlux) = Length(AObservations.Features)) then
          begin
            if Length(AObservations.PercussiveBands[J].Magnitude) = Length(AObservations.Features) then
              LAttackLevel[LCell][J] := Max(LAttackLevel[LCell][J],
                AObservations.PercussiveBands[J].Magnitude[I]);
            if AObservations.PercussiveBands[J].PositiveFlux[I] > LCellBandPeak[LCell][J] then
            begin
              LCellBandPeak[LCell][J] := AObservations.PercussiveBands[J].PositiveFlux[I];
              LCellBandPeakFrame[LCell][J] := LFeature.StartFrame + (AObservations.AnalysisOptions.HopFrames div 2);
              if (J = 0) and LHasSubKickShare then
                LCellSubKickShare[LCell] := AObservations.SubKickShare01[I];
            end;
            LCellBandMean[LCell][J] := LCellBandMean[LCell][J] + AObservations.PercussiveBands[J].PositiveFlux[I];
          end
          else
          begin
            if AObservations.Bands[J].PositiveFlux[I] > LCellBandPeak[LCell][J] then
            begin
              LCellBandPeak[LCell][J] := AObservations.Bands[J].PositiveFlux[I];
              LCellBandPeakFrame[LCell][J] := LFeature.StartFrame + (AObservations.AnalysisOptions.HopFrames div 2);
            end;
            LCellBandMean[LCell][J] := LCellBandMean[LCell][J] + AObservations.Bands[J].PositiveFlux[I];
          end;
        end;
      end;
      LCellLeadMidi[LCell] := -1;
      LGest := Default(TLeadSubCellGesture);
      LGest.VelRatio01 := 1.0;
      if LUseHiResLead and (LBandHops > 0) and (LLeadHits * 100 >= LBandHops * 30) then
      begin
        LLeadBestMidi := -1;
        LLeadBestVotes := 0;
        for J := 52 to 88 do
          if LLeadVotes[J] > LLeadBestVotes then
          begin
            LLeadBestVotes := LLeadVotes[J];
            LLeadBestMidi := J;
          end;
        LCellLeadMidi[LCell] := LLeadBestMidi;
        if LMoving then LGest.ExprFlags := CLgfMoving;
        LGest.SubCount := 1;

        if LLeadHits > 0 then
        begin
          LCellLeadRms[LCell] := LCellLeadRms[LCell] / LLeadHits;
          if LCellLeadRms[LCell] > AObservations.AnalysisOptions.SilenceRms then
          begin
            LLeadRmsSamples[LLeadRmsCnt] := LCellLeadRms[LCell];
            Inc(LLeadRmsCnt);
          end;
        end;

        { Mine universal sub-beat lead micro-gestures from ~21 ms hop trajectories:
          3-note triplet flurries, 2-note 16th runs, delayed off-beat pickups,
          smooth pitch-bend glides, legato slurs, and staccato tails. }
        LH0P := -1; LH0V := 0; LH1P := -1; LH1V := 0;
        LT0P := -1; LT0V := 0; LT1P := -1; LT1V := 0; LT2P := -1; LT2V := 0;
        for J := 52 to 88 do
        begin
          if LHalfVotes[0, J] > LH0V then begin LH0V := LHalfVotes[0, J]; LH0P := J; end;
          if LHalfVotes[1, J] > LH1V then begin LH1V := LHalfVotes[1, J]; LH1P := J; end;
          if LThirdVotes[0, J] > LT0V then begin LT0V := LThirdVotes[0, J]; LT0P := J; end;
          if LThirdVotes[1, J] > LT1V then begin LT1V := LThirdVotes[1, J]; LT1P := J; end;
          if LThirdVotes[2, J] > LT2V then begin LT2V := LThirdVotes[2, J]; LT2P := J; end;
        end;

        { Compute peak-relative strong-lead onset position & half-cell energy contrast so
          genuine off-beat lead entries over a ringing backing chord bed are detected
          cleanly instead of being masked by background chord overtones! }
        LHalf0Rms := 0.0;
        LHalf1Rms := 0.0;
        if LHalfCnt[0] > 0 then LHalf0Rms := LHalfRmsSum[0] / LHalfCnt[0];
        if LHalfCnt[1] > 0 then LHalf1Rms := LHalfRmsSum[1] / LHalfCnt[1];
        if LCellPeakHarmRms > AObservations.AnalysisOptions.SilenceRms then
        begin
          for I := LFirst to LLast do
          begin
            LFeature := AObservations.Features[I];
            if (AObservations.LeadSpectralMidi[I] >= 0) and
               (LFeature.Rms >= LCellPeakHarmRms * 0.62) then
            begin
              LHopMid := LFeature.StartFrame + AObservations.AnalysisOptions.HopFrames * 0.5;
              LU := (LHopMid - LStart) / Max(1.0, ToFloat64(LEnd - LStart));
              if LU < 0.0 then LU := 0.0 else if LU > 0.9999 then LU := 0.9999;
              LStrongLeadFrac := LU;
              Break;
            end;
          end;
        end;

        if (not LMoving) and (LStrongLeadFrac >= 0.30) and
           (LHalf1Rms >= Max(AObservations.AnalysisOptions.SilenceRms, LHalf0Rms * 1.32)) and
           ((LHalf1FluxPeak >= LHalf0FluxPeak * 1.15) or (LThirdHits[0] = 0)) then
        begin
          { Genuine delayed / off-beat pickup entry inside the 8th-note cell
            (works accurately even over a ringing rhythm chord bed!) }
          if LH1P >= 52 then
            LCellLeadMidi[LCell] := LH1P;
          LGest.SubCount := 1;
          if LStrongLeadFrac >= 0.60 then LGest.SubOffsetQ := 3
          else if LStrongLeadFrac >= 0.42 then LGest.SubOffsetQ := 2
          else LGest.SubOffsetQ := 1;
        end
        else if (LBandHops >= 6) and (LT0P >= 52) and (LT1P >= 52) and (LT2P >= 52) and
           (LT0V >= 2) and (LT1V >= 2) and (LT2V >= 2) and
           (LT1P <> LT0P) and (LT2P <> LT1P) and
           (Abs(LT1P - LT0P) <= 12) and (Abs(LT2P - LT1P) <= 12) then
        begin
          LD1 := LT1P - LT0P;
          LD2 := LT2P - LT0P;
          if (LD1 >= -12) and (LD1 <= 12) and (LD2 >= -12) and (LD2 <= 12) then
          begin
            LCellLeadMidi[LCell] := LT0P;
            LGest.SubCount := 3;
            LGest.SubDelta1 := ShortInt(LD1);
            LGest.SubDelta2 := ShortInt(LD2);
            { Compare each entry with the most recent attack. A strong
              middle note starts a new reference for a soft third note.
              Silence interrupts a join even if the flux is small. }
            LJoinSecond := not (LQuietThird[0] or LQuietThird[1]) and
              (LThirdPeak[1] < LThirdPeak[0] * 0.65);
            if LJoinSecond then LAttackFlux := LThirdPeak[0]
            else LAttackFlux := LThirdPeak[1];
            LJoinThird := not (LQuietThird[1] or LQuietThird[2]) and
              (LThirdPeak[2] < LAttackFlux * 0.65);
            if LJoinSecond and LJoinThird then
              LGest.ExprFlags := LGest.ExprFlags or CLgfLegato
            else if LJoinSecond then
              LGest.ExprFlags := LGest.ExprFlags or CLgfJoinSecond
            else if LJoinThird then
              LGest.ExprFlags := LGest.ExprFlags or CLgfJoinThird;
          end;
        end
        else if (LBandHops >= 4) and (LH0P >= 52) and (LH1P >= 52) and
                (LH0P <> LH1P) and (Abs(LH1P - LH0P) <= 12) and
                (((LBandHops >= 6) and (LH0V >= 2) and (LH1V >= 2)) or
                 ((LBandHops < 6) and (LH0V >= 1) and (LH1V >= 1))) and
                (LH0V * 100 >= Max(1, LHalfHits[0]) * 45) and
                (LH1V * 100 >= Max(1, LHalfHits[1]) * 45) then
        begin
          LD1 := LH1P - LH0P;
          LCellLeadMidi[LCell] := LH0P;
          LGest.SubCount := 2;
          LGest.SubDelta1 := ShortInt(LD1);
          { A soft second attack can suggest a join. Only propose an
            upward bend if the pitched component also supports it. }
          if (LD1 in [1, 2]) and (LHalf1FluxPeak < LHalf0FluxPeak * 0.60) and
             (LHalfHarmFluxPeak[1] < LHalfHarmFluxPeak[0] * 0.60) then
            LGest.ExprFlags := LGest.ExprFlags or CLgfBend or CLgfLegato
          else if LHalf1FluxPeak < LHalf0FluxPeak * 0.65 then
            LGest.ExprFlags := LGest.ExprFlags or CLgfLegato;
        end
        else if (LFirstLeadFrac >= 0.28) and
                ((LThirdHits[0] = 0) or (LHalfHits[0] * 2 < LHalfHits[1])) then
        begin
          if LFirstLeadFrac >= 0.60 then LGest.SubOffsetQ := 3
          else if LFirstLeadFrac >= 0.42 then LGest.SubOffsetQ := 2
          else LGest.SubOffsetQ := 1;
        end;

        { Detect crisp intra-cell staccato decay on single on-beat lead hits }
        if (LGest.SubCount <= 1) and (LGest.SubOffsetQ = 0) and
           (LHalfCnt[0] > 0) and (LHalfCnt[1] > 0) then
        begin
          if (LHalf0Rms > AObservations.AnalysisOptions.SilenceRms) and
             (LHalf1Rms < LHalf0Rms * 0.42) then
            LGest.ExprFlags := LGest.ExprFlags or CLgfStaccato;
        end;
      end;
      MeasureLeadEntries;
      MeasureLeadTouches;
      LResult.LeadGestures[LCell] := LGest;
      if LDrumHops > 0 then
        for J := 0 to 2 do
          LCellBandMean[LCell][J] := LCellBandMean[LCell][J] / LDrumHops;
      LCellPower[LCell] := LPower;
      LCellHarmPower[LCell] := LHarmPower;
      LCellBassPower[LCell] := LBassPower;
      if LWeight > 0 then
      begin
        LCellRms[LCell] := Sqrt(LPower / LWeight);
        LCellHarmRms[LCell] := Sqrt(LHarmPower / LWeight);
        LCellBassRms[LCell] := Sqrt(LBassPower / LWeight);
        LCellPercRms[LCell] := Sqrt(LPercPower / LWeight);
      end
      else
      begin
        LCellRms[LCell] := 0;
        LCellHarmRms[LCell] := 0;
        LCellBassRms[LCell] := 0;
        LCellPercRms[LCell] := 0;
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
    LMaximumHarmRms := 0.0;
    SetLength(LBassRmsSamples, LCount);
    SetLength(LBassShareSamples, LCount);
    LBassRmsCnt := 0;
    for LCell := 0 to LCount - 1 do
    begin
      if LCellHarmRms[LCell] > LMaximumHarmRms then
        LMaximumHarmRms := LCellHarmRms[LCell];
      if (LCellBassRms[LCell] > AObservations.AnalysisOptions.SilenceRms) and
         (LCellHarmPower[LCell] > 1E-12) then
      begin
        LBassRmsSamples[LBassRmsCnt] := LCellBassRms[LCell];
        LBassShareSamples[LBassRmsCnt] := LCellBassPower[LCell] / LCellHarmPower[LCell];
        Inc(LBassRmsCnt);
      end;
    end;
    LActiveBassP90 := 0.0;
    LActiveBassP90Share := 0.0;
    LBassHasContrast := False;
    if LBassRmsCnt >= 8 then
    begin
      SetLength(LBassRmsSamples, LBassRmsCnt);
      SetLength(LBassShareSamples, LBassRmsCnt);
      LActiveBassP90 := PercentileDouble(LBassRmsSamples, 0.90);
      LActiveBassP90Share := PercentileDouble(LBassShareSamples, 0.90);
      LBassHasContrast := (LActiveBassP90 > AObservations.AnalysisOptions.SilenceRms * 3.0) and
        (LActiveBassP90Share >= 0.25);
    end;
    SetLength(LFluxSamples, LActiveCount);
    SetLength(LBassFluxSamples, LActiveCount);
    LHarmFluxMed := MedianDouble(LFluxSamples);
    LBassFluxMed := MedianDouble(LBassFluxSamples);
    SetLength(LLeadRmsSamples, LLeadRmsCnt);
    LLeadRmsMed := MedianDouble(LLeadRmsSamples);
    if LLeadRmsMed > AObservations.AnalysisOptions.SilenceRms then
      for LCell := 0 to LCount - 1 do
        if LCellLeadMidi[LCell] >= 0 then
          LResult.LeadGestures[LCell].VelRatio01 :=
            ToFloat32(Max(0.42, Min(1.35, LCellLeadRms[LCell] / LLeadRmsMed)));
    { Compute robust 96th-percentile cell peak reference per percussion band so
      a single loud fill or crash transient cannot suppress normal backbeat hits. }
    SetLength(LCellPeaksTmp, LCount);
    for J := 0 to 2 do
    begin
      for LCell := 0 to LCount - 1 do
        LCellPeaksTmp[LCell] := LCellBandPeak[LCell][J];
      LCellPeakRef[J] := Max(LBandMax[J] * 0.58, PercentileDouble(LCellPeaksTmp, 0.96));
      if LCellPeakRef[J] <= 0 then
        LCellPeakRef[J] := LBandMax[J];
    end;

    // 1-cell isolated lead glitch debounce: suppress isolated single-cell >7 semitone spikes
    // where adjacent cells agree (or both rest) before Pass 2 emits lead notes.
    if LUseHiResLead and (LCount >= 3) then
    begin
      SetLength(LRawCellLead, LCount);
      for LCell := 0 to LCount - 1 do
        LRawCellLead[LCell] := LCellLeadMidi[LCell];
      for LCell := 1 to LCount - 2 do
      begin
        if (LRawCellLead[LCell] < 0) or
           ((LResult.LeadGestures[LCell].ExprFlags and CLgfMoving) <> 0) then Continue;
        { Never erase cells carrying genuine measured multi-note runs or off-beat pickups }
        if (LResult.LeadGestures[LCell].SubCount >= 2) or
           (LResult.LeadGestures[LCell].SubOffsetQ > 0) then Continue;
        if (LRawCellLead[LCell - 1] < 0) and (LRawCellLead[LCell + 1] < 0) then
          LCellLeadMidi[LCell] := -1
        else if (LRawCellLead[LCell - 1] >= 0) and (LRawCellLead[LCell + 1] >= 0) and
          (Abs(LRawCellLead[LCell - 1] - LRawCellLead[LCell + 1]) <= 2) and
          (Abs(LRawCellLead[LCell] - LRawCellLead[LCell - 1]) > 7) and
          (Abs(LRawCellLead[LCell] - LRawCellLead[LCell + 1]) > 7) then
        begin
          if LRawCellLead[LCell - 1] = LRawCellLead[LCell + 1] then
            LCellLeadMidi[LCell] := LRawCellLead[LCell - 1]
          else
            LCellLeadMidi[LCell] := -1;
        end;
      end;
    end;

    // Pass 2: Role articulation (Attack / Hold / Rest) and crest-gated percussion
    LWideBand := LUseSep and (ASampleRate >= 16000);
    LHarmRestCells := 0;
    LActiveHarmCells := 0;
    for LCell := 0 to LCount - 1 do
      if LCellRms[LCell] > AObservations.AnalysisOptions.SilenceRms then
      begin
        Inc(LActiveHarmCells);
        if LWideBand and
           (((LCellHarmPower[LCell] < LCellPower[LCell] * 0.06) and (LCellHarmRms[LCell] < LMaximumRms * 0.14)) or
            ((LMaximumHarmRms > 0.0) and (LCellHarmRms[LCell] < LMaximumHarmRms * 0.10) and
             (LCellHarmPower[LCell] < LCellPower[LCell] * 0.10)) or
            ((AObservations.PercussiveRatio >= 0.58) and
             (LCellPercRms[LCell] > AObservations.AnalysisOptions.SilenceRms) and
             (LCellHarmRms[LCell] < LCellPercRms[LCell] * 1.35))) then
          Inc(LHarmRestCells);
      end;
    LPurePercWindow := LWideBand and (AObservations.PercussiveRatio >= 0.58) and
      (LActiveHarmCells > 0) and (LHarmRestCells * 100 >= LActiveHarmCells * 80);
    LHasKey := (AObservations.Tonal.CandidateCount > 0) and (AObservations.Tonal.ScoreGap >= 0.015);
    if LHasKey then
    begin
      LKeyRoot := AObservations.Tonal.Fits[0].Root;
      LKeyMode := AObservations.Tonal.Fits[0].Mode;
    end
    else
    begin
      LKeyRoot := 0;
      LKeyMode := dmMajor;
    end;
    LPrevActiveCell := -1;
    LPrevBassBest := -1;
    LHarmHoldRun := 0;
    LBassHoldRun := 0;
    LLeadHoldRun := 0;
    LLeadActiveRun := 0;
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
        LHarmHoldRun := 0;
        LBassHoldRun := 0;
        LLeadHoldRun := 0;
        LLeadActiveRun := 0;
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
        LHarmHoldRun := 0;
        LBassHoldRun := 0;
        LLeadHoldRun := 0;
        LLeadActiveRun := 0;
        Continue;
      end;
      if (not LUseSep) or (LBassTotal <= 0) or (LBassMax / LBassTotal < 0.16) or
        (LBassPower < LPower * 0.04) then
        LBassBest := LBest;

      if LWideBand and AObservations.HasHiResChroma then
      begin
        // Canonical pitched velocities prevent 4x joint-context state explosion
        // across multi-minute recordings while preserving rich WFC recombination
        // and expressive drum/envelope dynamics.
        LVelocity := 96;
        LBassVel := 104;
      end
      else if LWideBand then
      begin
        if LRms >= LMaximumRms * 0.58 then
          LVelocity := 112
        else
          LVelocity := 80;
        if LBassRms >= LMaximumRms * 0.42 then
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
        LHarmRmsRise := LCellHarmRms[LCell] / Max(1E-6, LCellHarmRms[LCell - 1]);
        LBassRmsRise := LBassRms / LPrevBassRms;
      end
      else
      begin
        LChromaSim := 0;
        LRmsRise := 2.0;
        LHarmRmsRise := 2.0;
        LBassRmsRise := 2.0;
      end;

      // On wide-band recordings with high-res chroma, evaluate 3-cell smoothed
      // diatonic-guided triads so chord progressions sustain cleanly (1-2 bars)
      // instead of flickering on passing notes.
      LChordChanged := False;
      LCandChord := nil;
      if LWideBand and AObservations.HasHiResChroma then
      begin
        for J := 0 to 11 do
        begin
          LSmoothChroma[J] := 0.54 * LClasses[J];
          if LCell > 0 then LSmoothChroma[J] := LSmoothChroma[J] + 0.23 * LCellChroma[LCell - 1][J]
          else LSmoothChroma[J] := LSmoothChroma[J] + 0.23 * LClasses[J];
          if LCell + 1 < LCount then LSmoothChroma[J] := LSmoothChroma[J] + 0.23 * LCellChroma[LCell + 1][J]
          else LSmoothChroma[J] := LSmoothChroma[J] + 0.23 * LClasses[J];
        end;
        LCandChord := SelectConsonantTriad(LSmoothChroma, LBassBest, LVelocity,
          LHasKey, LKeyRoot, LKeyMode, LCandScore);
        if LCanHoldPrev and (LResult.Frames[LCell - 1][1].Action <> caRest) then
        begin
          if not SamePitchSet(LCandChord, LResult.Frames[LCell - 1][1].Tones) then
          begin
            LPrevChordScore := ScoreExistingChord(LResult.Frames[LCell - 1][1].Tones,
              LSmoothChroma, LBassBest, LHasKey, LKeyRoot, LKeyMode);
            if ((LHarmHoldRun >= 3) and (LCandScore > LPrevChordScore * 1.20)) or
              ((LHarmHoldRun >= 2) and (LBassBest <> LPrevBassBest) and (LCandScore > LPrevChordScore * 1.15)) or
              ((LHarmHoldRun >= 2) and (LChromaSim < 0.72)) or
              (LChromaSim < 0.58) then
              LChordChanged := True;
          end;
        end
        else
          LChordChanged := True;
      end;

      if LUseSep then
      begin
        if LWideBand and AObservations.HasHiResChroma then
        begin
          { Universal harmonic re-articulation across both compressed/dense mixes
            and sustained pads: track band-isolated harmonic RMS rise and flux so
            rhythmic comping/strums re-attack naturally every 4-8 cells while
            truly static ambient pads can still sustain up to 16 cells (2 bars). }
          LOnset := (not LCanHoldPrev) or LChordChanged or
            (LHarmHoldRun >= 16) or
            ((LHarmHoldRun >= 8) and
              ((LFlux >= Max(0.18, LHarmFluxMed * 1.15)) or (LHarmRmsRise >= 1.06) or (LBassBest <> LPrevBassBest))) or
            ((LHarmHoldRun >= 4) and (LFlux >= Max(0.24, LHarmFluxMed * 1.50)) and
              ((LHarmRmsRise >= 1.12) or (LRmsRise >= 1.16))) or
            ((LHarmHoldRun >= 2) and (LFlux >= Max(0.38, LHarmFluxMed * 2.10)) and (LHarmRmsRise >= 1.18));
          LBassOnset := LOnset or (LBassBest <> LPrevBassBest) or
            SupportedBassAttack(LCell) or
            (LBassHoldRun >= 8) or
            ((LBassHoldRun >= 2) and (LBassRmsRise >= 1.48) and (LBassFlux >= Max(0.32, LBassFluxMed * 1.65))) or
            ((LBassHoldRun >= 2) and (LBassFlux >= Max(0.48, LBassFluxMed * 2.25)) and (LBassRmsRise >= 1.18));
        end
        else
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
        end;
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
      LMoving := (LResult.LeadGestures[LCell].ExprFlags and CLgfMoving) <> 0;
      LPeriodic := (not LMoving) and (LCell < Length(LPattern)) and (LPattern[LCell].Kind = pskPitch);
      LResult.PitchOrigins[LCell] := mppSpectral;
      if LPeriodic then
      begin
        LLead := LPattern[LCell].Note;
        if LWideBand then
        begin
          while LLead < 60 do Inc(LLead, 12);
          while LLead > 79 do Dec(LLead, 12);
        end;
        if LPattern[LCell].Attack then
          LOnset := True;
        LResult.PitchOrigins[LCell] := mppPeriodic;
      end
      else if (LWideBand or LMoving) and LUseHiResLead and (LCellLeadMidi[LCell] >= 0) then
      begin
        LLead := LCellLeadMidi[LCell];
        if LHasKey and not LMoving then
          LLead := SnapMidiToScale(LLead, LKeyRoot, LKeyMode);
        { Retain moving-fundamental trajectory estimates under their own distinct
          origin rather than relabeling them as autocorrelation-verified mppPeriodic. }
        if LMoving then
          LResult.PitchOrigins[LCell] := mppMovingEstimate;
      end;
      LFrame := nil;
      SetLength(LFrame, 3);

      // Voice 1: Harmony / Chords FIRST so Bass & Lead align harmonically without semitone clashes!
      // Permit genuine independent Harmony rests on percussive-only or harmonic-dropout cells.
      LHarmRest := LWideBand and
        (((LCellHarmPower[LCell] < LPower * 0.06) and (LCellHarmRms[LCell] < LMaximumRms * 0.14)) or
         ((LMaximumHarmRms > 0.0) and (LCellHarmRms[LCell] < LMaximumHarmRms * 0.10) and
          (LCellHarmPower[LCell] < LPower * 0.10)) or
         ((AObservations.PercussiveRatio >= 0.58) and
          (LCellPercRms[LCell] > AObservations.AnalysisOptions.SilenceRms) and
          (LCellHarmRms[LCell] < LCellPercRms[LCell] * 1.35)));
      if LHarmRest then
      begin
        LFrame[1].Action := caRest;
        LFrame[1].Tones := nil;
        LHarmHoldRun := 0;
      end
      else if LWideBand and AObservations.HasHiResChroma then
      begin
        if LCanHoldPrev and (not LChordChanged) and (not LOnset) and
          (LResult.Frames[LCell - 1][1].Action <> caRest) then
        begin
          LFrame[1].Tones := Copy(LResult.Frames[LCell - 1][1].Tones);
          LFrame[1].Action := caHold;
          Inc(LHarmHoldRun);
        end
        else
        begin
          LFrame[1].Tones := LCandChord;
          LFrame[1].Action := caAttack;
          if LCanHoldPrev and (not LOnset) and (LHarmHoldRun < 16) and
            SamePitchSet(LFrame[1].Tones, LResult.Frames[LCell - 1][1].Tones) then
          begin
            LFrame[1].Tones := Copy(LResult.Frames[LCell - 1][1].Tones);
            LFrame[1].Action := caHold;
            Inc(LHarmHoldRun);
          end
          else
            LHarmHoldRun := 1;
        end;
      end
      else if LUseSep and LCanHoldPrev and (not LOnset) and (LChromaSim >= 0.86) and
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

      // Universal harmonic consonance alignment on wideband recordings:
      // Prevents noisy sub-bass bins or spectral peaks from colliding a semitone
      // against the held harmony triad (which poisons WFC harmony pitch-class sets).
      if LWideBand and AObservations.HasHiResChroma and
         (LFrame[1].Action <> caRest) and (Length(LFrame[1].Tones) > 0) then
      begin
        // 1. Align Bass pitch class to active chord when clashing or weakly unsupported
        LChosen := -1; // -1 = not in chord, >=0 = chord tone index
        K := 0;        // 1 = semitone clash against active chord
        for I := 0 to High(LFrame[1].Tones) do
        begin
          J := ((LFrame[1].Tones[I].Pitch mod 12) - LBassBest + 12) mod 12;
          if J = 0 then LChosen := I
          else if (J = 1) or (J = 11) then K := 1;
        end;
        if (K = 1) or (LChosen < 0) then
        begin
          LBest := LFrame[1].Tones[0].Pitch mod 12;
          LMaximum := -1.0;
          for I := 0 to High(LFrame[1].Tones) do
          begin
            J := LFrame[1].Tones[I].Pitch mod 12;
            LWeight := LBassClasses[J];
            if I = 0 then LWeight := LWeight * 1.18; // mild preference for triad lowest tone / root
            if LWeight > LMaximum then
            begin
              LMaximum := LWeight;
              LBest := J;
            end;
          end;
          if (K = 1) or (LBassClasses[LBassBest] < LMaximum * 1.35) then
          begin
            LBassBest := LBest;
            if LCanHoldPrev and (LBassBest <> LPrevBassBest) then
              LBassOnset := True;
          end;
        end;

        // 2. Prevent Lead semitone clash against active harmony triad
        K := 0;
        for I := 0 to High(LFrame[1].Tones) do
        begin
          J := ((LFrame[1].Tones[I].Pitch mod 12) - (LLead mod 12) + 12) mod 12;
          if (J = 1) or (J = 11) then K := 1;
        end;
        if (K = 1) and not LMoving then
        begin
          LBest := LLead;
          LChosen := 99;
          for I := 0 to High(LFrame[1].Tones) do
          begin
            J := ((LFrame[1].Tones[I].Pitch mod 12) - (LLead mod 12) + 12) mod 12;
            if J > 6 then J := J - 12;
            if Abs(J) < Abs(LChosen) then
            begin
              LChosen := J;
              LBest := Max(48, Min(88, LLead + J));
            end;
          end;
          LLead := LBest;
        end;
      end;

      LBass := 36 + LBassBest;

      // Voice 0: Bass (may rest cleanly during bassless airy pad intros, drum-only breaks,
      // or genuine low-band troughs between short bass stabs)
      if LWideBand and
        (((LBassPower < LPower * 0.020) and (LBassRms < LMaximumRms * 0.05)) or
         (LHarmRest and
          (LPurePercWindow or
           ((not SupportedBassAttack(LCell)) and
            (LBassPower < LPower * 0.22) and
            ((LCellPercRms[LCell] <= AObservations.AnalysisOptions.SilenceRms) or
             (LBassRms < LCellPercRms[LCell] * 0.42))))) or
         (LBassHasContrast and
          (not SupportedBassAttack(LCell)) and
          ((LBassRms < LActiveBassP90 * 0.22) or
           ((LBassRms < LActiveBassP90 * 0.35) and
            (LBassPower < LPower * 0.11) and
            ((LCellHarmPower[LCell] <= 1E-12) or (LBassPower < LCellHarmPower[LCell] * 0.24)))) and
          ((not LCanHoldPrev) or
           (LResult.Frames[LCell - 1][0].Action = caRest) or
           (LBassRms < LCellBassRms[LCell - 1] * 0.52)))) then
      begin
        LFrame[0].Action := caRest;
        LFrame[0].Tones := nil;
        LBassHoldRun := 0;
      end
      else
      begin
        Voice(0, [LBass], LBassVel, LBassOnset, LUseSep);
        if LFrame[0].Action = caHold then Inc(LBassHoldRun) else LBassHoldRun := 1;
      end;

      // Voice 2: Lead (phrases with real melodic contour across full 30s window, resting when no peak rises)
      if (LWideBand or LMoving) and LUseHiResLead and (not LPeriodic) then
      begin
        if LCellLeadMidi[LCell] < 0 then
        begin
          if LCanHoldPrev and (LResult.Frames[LCell - 1][2].Action <> caRest) and
            (not LChordChanged) and (LLeadHoldRun < 2) and (LLeadActiveRun < 6) and
            (LRmsRise >= 0.92) then
          begin
            LFrame[2].Tones := Copy(LResult.Frames[LCell - 1][2].Tones);
            LFrame[2].Action := caHold;
            Inc(LLeadHoldRun);
            Inc(LLeadActiveRun);
          end
          else
          begin
            LFrame[2].Action := caRest;
            LFrame[2].Tones := nil;
            LLeadHoldRun := 0;
            LLeadActiveRun := 0;
          end;
        end
        else if LCanHoldPrev and (LResult.Frames[LCell - 1][2].Action <> caRest) and
          (LLeadActiveRun >= 8) and (LRmsRise < 0.96) and
          (LResult.Frames[LCell - 1][2].Tones[0].Pitch = LLead) then
        begin
          // Natural phrase-end breathing rest when sustained lead energy settles
          LFrame[2].Action := caRest;
          LFrame[2].Tones := nil;
          LLeadHoldRun := 0;
          LLeadActiveRun := 0;
        end
        else
        begin
          { Suppress stationary chord-partial handoffs on a held chord when
            neither harmonic flux nor RMS rose: chorus/pad partial beating
            between two tones of the same held chord is not a new lead attack. }
          LLeadInChord := False;
          LPrevLeadInChord := False;
          if (not LMoving) and LCanHoldPrev and (not LChordChanged) and (not LOnset) and
             (LResult.LeadGestures[LCell].SubCount < 2) and
             (LResult.Frames[LCell - 1][2].Action <> caRest) and
             (Length(LResult.Frames[LCell - 1][2].Tones) > 0) and
             (LResult.Frames[LCell - 1][2].Tones[0].Pitch <> LLead) and
             (LFlux < Max(0.22, LHarmFluxMed * 1.25)) and (LRmsRise < 1.12) and
             (LFrame[1].Action <> caRest) then
          begin
            for I := 0 to High(LFrame[1].Tones) do
            begin
              if (LFrame[1].Tones[I].Pitch mod 12) = (LLead mod 12) then
                LLeadInChord := True;
              if (LFrame[1].Tones[I].Pitch mod 12) =
                 (LResult.Frames[LCell - 1][2].Tones[0].Pitch mod 12) then
                LPrevLeadInChord := True;
            end;
          end;
          if LLeadInChord and LPrevLeadInChord then
          begin
            if (LLeadHoldRun < 4) and (LLeadActiveRun < 8) then
            begin
              LFrame[2].Tones := Copy(LResult.Frames[LCell - 1][2].Tones);
              LFrame[2].Action := caHold;
              Inc(LLeadHoldRun);
              Inc(LLeadActiveRun);
            end
            else
            begin
              LFrame[2].Action := caRest;
              LFrame[2].Tones := nil;
              LLeadHoldRun := 0;
              LLeadActiveRun := 0;
            end;
          end
          else
          begin
            Voice(2, [LLead], LVelocity,
              (LResult.LeadGestures[LCell].SubCount >= 2) or
              LChordChanged or (LLeadHoldRun >= 6) or (LRmsRise >= 1.24) or
              (not LCanHoldPrev) or (LResult.Frames[LCell - 1][2].Action = caRest) or
              (LResult.Frames[LCell - 1][2].Tones[0].Pitch <> LLead),
              True);
            if LFrame[2].Action = caHold then Inc(LLeadHoldRun) else LLeadHoldRun := 1;
            Inc(LLeadActiveRun);
          end;
        end;
      end
      else if LUseSep and (not LPeriodic) and (AObservations.MeanCentroidHz < 950.0) and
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
      begin
        Voice(2, [LLead], LVelocity, LOnset and (LPeriodic or (LChromaSim < 0.88) or (LRmsRise >= 1.18)), LUseSep);
        if LFrame[2].Action = caHold then Inc(LLeadHoldRun) else LLeadHoldRun := 1;
      end;

      LResult.Frames[LCell] := LFrame;
      LResult.Known[LCell] := True;
      LPrevActiveCell := LCell;
      LPrevBassBest := LBassBest;

      // Percussion: within-cell impulse sharpness & robust P96 window crest-gated on real polyphonic audio
      // (preserves steady 8th-note hats, kicks & backbeat snares while suppressing flat synth pads)
      for J := 0 to 2 do
      begin
        if LUseSep then
        begin
          if LWideBand then
          begin
            LBandRefPeak := LCellPeakRef[J];
            if J = 0 then begin LMinPeak := 0.14; LMinCrest := 5.0; LMinSharp := 4.4; LMinRelMax := 0.42; end
            else if J = 1 then
            begin
              if (LBandMax[0] >= 0.14) and (LBandCrest[0] >= 5.0) then
                begin LMinPeak := 0.13; LMinCrest := 3.8; LMinSharp := 3.15; LMinRelMax := 0.44; end
              else
                begin LMinPeak := 0.16; LMinCrest := 5.0; LMinSharp := 4.0; LMinRelMax := 0.42; end;
            end
            else begin LMinPeak := 0.14; LMinCrest := 6.0; LMinSharp := 4.2; LMinRelMax := 0.48; end;
          end
          else
          begin
            LBandRefPeak := LBandMax[J];
            LMinPeak := CMinBandPeak[J];
            LMinCrest := CMinBandCrest[J];
            LMinSharp := 1.65;
            LMinRelMax := 0.36;
          end;
          if (LBandMax[J] >= LMinPeak) and (LBandCrest[J] >= LMinCrest) then
          begin
            if (J = 0) and IsHarmonicMaskedPluckNotKick(LCell) then
              Continue;
            LEffSharp := LMinSharp;
            LSnareCrack := False;
            if LWideBand and (J = 1) then
            begin
              { Dual-band snare wire crack confirmation (high band transient coincident with mid body) }
              LSnareCrack := (LCellBandMean[LCell][2] > 0) and
                (LCellBandPeak[LCell][2] >= LCellBandMean[LCell][2] * 3.0) and
                (LCellBandPeak[LCell][2] >= LBandMed[2] * 2.2);
              if (LBandMax[0] >= 0.14) and (LBandCrest[0] >= 5.0) and LSnareCrack then
                LEffSharp := Min(LEffSharp, 2.85);
              { A real snare/clap transient carries broadband upper-band energy
                (>2 kHz) alongside its mid-band body; pure narrowband mid-chord
                tonal leakage with negligible >2 kHz magnitude is not a snare. }
              if (LAttackLevel[LCell][1] > 0.0) and
                 (LAttackLevel[LCell][2] < LAttackLevel[LCell][1] * 0.04) then
                Continue;
              { Low-percussive / pad-heavy passages: reject tonal synth chord swells unless
                they exhibit sharp percussive impulse or coincident snare wire crack. }
              if (AObservations.PercussiveRatio < 0.18) and (not LSnareCrack) then
              begin
                LEffSharp := LEffSharp * 1.28;
                LMinRelMax := Max(LMinRelMax, 0.58);
              end
              else if LChordChanged and (not LSnareCrack) and
                (LCellBandPeak[LCell][1] < LBandRefPeak * 0.68) then
                LEffSharp := LEffSharp * 1.22;
            end;
            if (LCellBandPeak[LCell][J] >= LBandRefPeak * LMinRelMax) and
              (LCellBandPeak[LCell][J] >= LBandMed[J] * 2.2) and
              (LCellBandPeak[LCell][J] >= LCellBandMean[LCell][J] * LEffSharp) then
            begin
              { Suppress consecutive 8th-note snare reverb smear AND close (<60ms)
                boundary double-triggers across Kick/Snare/Hat unless the new hit is
                clearly stronger than the trailing edge of the previous hit. }
              if LWideBand and (LCell > 0) and (LResult.Drums[LCell - 1][J] > 0) then
              begin
                LBoundaryGapFrames := LCellBandPeakFrame[LCell][J] - LCellBandPeakFrame[LCell - 1][J];
                if ((J = 1) and (LCellBandPeak[LCell][1] < LCellBandPeak[LCell - 1][1] * 1.15)) or
                   ((LBoundaryGapFrames < Min(Round(0.060 * ASampleRate), Round(LStepFrames * 0.45))) and
                    (LCellBandPeak[LCell][J] < LCellBandPeak[LCell - 1][J] * 1.15)) then
                  Continue;
              end;
              LDrumRatio := Min(1.0, LCellBandPeak[LCell][J] / Max(1E-6, LBandRefPeak));
              if LDrumRatio >= 0.86 then
                LResult.Drums[LCell][J] := 118
              else if LDrumRatio >= 0.72 then
                LResult.Drums[LCell][J] := 100
              else if LDrumRatio >= 0.58 then
                LResult.Drums[LCell][J] := 82
              else if LDrumRatio >= 0.48 then
                LResult.Drums[LCell][J] := 62
              else
                LResult.Drums[LCell][J] := 42;
            end;
          end;
        end
        else if (LBandMax[J] > 0) and (LCellBandPeak[LCell][J] >= LBandMax[J] * 0.25) then
        begin
          LDrumRatio := Min(1.0, LCellBandPeak[LCell][J] / LBandMax[J]);
          if LDrumRatio >= 0.84 then
            LResult.Drums[LCell][J] := 118
          else if LDrumRatio >= 0.68 then
            LResult.Drums[LCell][J] := 100
          else if LDrumRatio >= 0.50 then
            LResult.Drums[LCell][J] := 82
          else if LDrumRatio >= 0.35 then
            LResult.Drums[LCell][J] := 62
          else
            LResult.Drums[LCell][J] := 42;
        end;
      end;
    end;

    // Pass 2.5 (Universal Sustain & Phrase-End Resolution Polish on Wide-Band Recordings):
    // 1) De-glitch isolated 1-cell spectral flickers on Bass (part 0) & Chords (part 1)
    //    when immediately flanked by identical pitches (A -> flicker -> A becomes A -> hold -> hold),
    //    preserving genuine riffs while cutting choppy 1-cell staccato chatter.
    // 2) Absorb isolated 1-cell non-chord spectral Lead blips flanked by rests on both sides.
    // 3) Gravitate spectral Lead phrase endings within <= 2 semitones to the active Harmony
    //    chord tone (preferring chord root/fifth) so learned phrases resolve musically!
    if LWideBand and AObservations.HasHiResChroma and (LCount >= 4) then
    begin
      { 1) Bass & Chords 1-cell spectral flicker smoothing }
      for J := 0 to 1 do
      begin
        for LCell := 1 to LCount - 2 do
        begin
          if (not LResult.Known[LCell - 1]) or (not LResult.Known[LCell]) or (not LResult.Known[LCell + 1]) then
            Continue;
          if (Length(LResult.Frames[LCell - 1]) <= J) or (Length(LResult.Frames[LCell]) <= J) or
             (Length(LResult.Frames[LCell + 1]) <= J) then Continue;
          if (J = 0) and SupportedBassAttack(LCell) then
            Continue;
          if (LResult.Frames[LCell - 1][J].Action <> caRest) and
             (LResult.Frames[LCell + 1][J].Action <> caRest) and
             (LResult.Frames[LCell][J].Action = caAttack) and
             SamePitchSet(LResult.Frames[LCell - 1][J].Tones, LResult.Frames[LCell + 1][J].Tones) then
          begin
            LResult.Frames[LCell][J].Tones := Copy(LResult.Frames[LCell - 1][J].Tones);
            LResult.Frames[LCell][J].Action := caHold;
            if (LResult.Frames[LCell + 1][J].Action = caAttack) and
               ((J <> 0) or not SupportedBassAttack(LCell + 1)) then
              LResult.Frames[LCell + 1][J].Action := caHold;
          end;
        end;
      end;

      { 2 & 3) Spectral Lead isolated 1-cell blip cleanup & phrase-end chord-tone magnet }
      for LCell := 0 to LCount - 1 do
      begin
        if (not LResult.Known[LCell]) or (Length(LResult.Frames[LCell]) < 3) then Continue;
        if LResult.PitchOrigins[LCell] = mppPeriodic then Continue;
        if (LResult.LeadGestures[LCell].ExprFlags and CLgfMoving) <> 0 then Continue;
        if (LResult.Frames[LCell][2].Action = caRest) or (Length(LResult.Frames[LCell][2].Tones) = 0) then Continue;
        if (LResult.Frames[LCell][1].Action = caRest) or (Length(LResult.Frames[LCell][1].Tones) = 0) then Continue;

        { Check if current Lead pitch is already a chord tone of active Harmony }
        K := 0;
        for I := 0 to High(LResult.Frames[LCell][1].Tones) do
          if ((LResult.Frames[LCell][1].Tones[I].Pitch mod 12) = (LResult.Frames[LCell][2].Tones[0].Pitch mod 12)) then
            K := 1;

        { Isolated 1-cell non-chord spectral Lead blip surrounded by rests or unknown/unpitched gaps -> rest
          (preserve genuine multi-note sub-beat runs and off-beat syncopated pickups!) }
        if (K = 0) and (LCell > 0) and (LCell < LCount - 1) and
           (LResult.LeadGestures[LCell].SubCount <= 1) and
           (LResult.LeadGestures[LCell].SubOffsetQ = 0) and
           ((not LResult.Known[LCell - 1]) or (Length(LResult.Frames[LCell - 1]) < 3) or
            (LResult.Frames[LCell - 1][2].Action = caRest)) and
           ((not LResult.Known[LCell + 1]) or (Length(LResult.Frames[LCell + 1]) < 3) or
            (LResult.Frames[LCell + 1][2].Action = caRest)) then
        begin
          LResult.Frames[LCell][2].Action := caRest;
          LResult.Frames[LCell][2].Tones := nil;
          Continue;
        end;

        { Phrase-end cell (followed by caRest, unknown gap, or end of track): gravitate <= 2 semitones to chord tone }
        if (K = 0) and
           ((LCell = LCount - 1) or (not LResult.Known[LCell + 1]) or
            (Length(LResult.Frames[LCell + 1]) < 3) or
            (LResult.Frames[LCell + 1][2].Action = caRest)) then
        begin
          LBest := LResult.Frames[LCell][2].Tones[0].Pitch;
          LChosen := 99;
          for I := 0 to High(LResult.Frames[LCell][1].Tones) do
          begin
            J := ((LResult.Frames[LCell][1].Tones[I].Pitch mod 12) - (LBest mod 12) + 12) mod 12;
            if J > 6 then J := J - 12;
            if (Abs(J) <= 2) and ((Abs(J) < Abs(LChosen)) or ((Abs(J) = Abs(LChosen)) and (I = 0))) then
              LChosen := J;
          end;
          if Abs(LChosen) <= 2 then
          begin
            LBest := Max(48, Min(88, LBest + LChosen));
            LResult.Frames[LCell][2].Tones[0].Pitch := LBest;
            if (LCell > 0) and (LResult.Frames[LCell][2].Action = caHold) and
               LResult.Known[LCell - 1] and (Length(LResult.Frames[LCell - 1]) >= 3) and
               (LResult.Frames[LCell - 1][2].Action <> caRest) and
               (Length(LResult.Frames[LCell - 1][2].Tones) > 0) and
               (LResult.Frames[LCell - 1][2].Tones[0].Pitch <> LBest) then
              LResult.Frames[LCell][2].Action := caAttack;
          end;
        end;
      end;
    end;

    // Pass 3: Reverberant / gated-snare rescue (wide-band grooves only).
    // When a real kick groove is clearly present (>= 15% of cells) yet heavily
    // reverbed snares caused the strict impulse gate to starve (< 14% of cells),
    // recover local-peak mid-band snare attacks without double-triggering on
    // adjacent reverb-tail cells.
    if LWideBand and (LCount >= 16) and (LBandMax[1] >= 0.11) and (LBandCrest[1] >= 2.8) then
    begin
      LKickHits := 0;
      LSnareHits := 0;
      for LCell := 0 to LCount - 1 do
      begin
        if LResult.Drums[LCell][0] > 0 then Inc(LKickHits);
        if LResult.Drums[LCell][1] > 0 then Inc(LSnareHits);
      end;
      if (LKickHits * 100 >= LCount * 15) and (LSnareHits * 100 < LCount * 14) then
      begin
        for LCell := 0 to LCount - 1 do
          LCellPeaksTmp[LCell] := LCellBandPeak[LCell][1];
        LSnareP75 := PercentileDouble(LCellPeaksTmp, 0.74);
        LSnareRef := Max(LSnareP75, PercentileDouble(LCellPeaksTmp, 0.94));
        for LCell := 0 to LCount - 1 do
        begin
          if (not LResult.Known[LCell]) or (LResult.Drums[LCell][1] > 0) then Continue;
          if LCellBandPeak[LCell][1] < Max(LSnareP75, LBandMed[1] * 2.15) then Continue;
          if LCellBandPeak[LCell][1] < LCellBandMean[LCell][1] * 2.35 then Continue;
          { Require true local peak across adjacent 8th-note cells so reverb tail
            wash in the next cell never double-triggers a ghost snare. }
          LIsLocalSnarePeak := True;
          if (LCell > 0) and (LCellBandPeak[LCell][1] < LCellBandPeak[LCell - 1][1] * 1.04) then
            LIsLocalSnarePeak := False;
          if (LCell + 1 < LCount) and (LCellBandPeak[LCell][1] < LCellBandPeak[LCell + 1][1] * 1.04) then
            LIsLocalSnarePeak := False;
          if not LIsLocalSnarePeak then Continue;
          LDrumRatio := Min(1.0, LCellBandPeak[LCell][1] / Max(1E-6, LSnareRef));
          if LDrumRatio >= 0.86 then
            LResult.Drums[LCell][1] := 118
          else if LDrumRatio >= 0.72 then
            LResult.Drums[LCell][1] := 100
          else if LDrumRatio >= 0.58 then
            LResult.Drums[LCell][1] := 82
          else if LDrumRatio >= 0.48 then
            LResult.Drums[LCell][1] := 62
          else
            LResult.Drums[LCell][1] := 42;
        end;
      end;
    end;
    ResolvePercussionLevels;
    SetLength(LResult.BarDiagnostics, LCount div 8);
    RecoverUpperAttacks;
    FinalizeDrumEvidenceAndOffsets;
    { Pass 4 (Experimental Vocal Split): Quantize vocal-isolated stream into
      syllable-aware, breath-segmented TVocalProposalCells when VocalMode = vmSplit. }
    LResult.VocalMode := AObservations.VocalMode;
    LResult.VocalMonoFallback := AObservations.VocalMonoFallback;
    LResult.VocalPresence01 := AObservations.VocalPresenceRatio;
    if (AObservations.VocalMode = vmSplit) and (LCount > 0) and
       (Length(AObservations.VocalSpectralMidi) = Length(AObservations.Features)) and
       (Length(AObservations.VocalEnv) = Length(AObservations.Features)) then
    begin
      SetLength(LResult.VocalCells, LCount);
      { Collect cell-level vocal pitches, envelopes, sub-half melisma splits, and median RMS }
      LLeadRmsCnt := 0;
      SetLength(LLeadRmsSamples, LCount);
      for LCell := 0 to LCount - 1 do
      begin
        LResult.VocalCells[LCell] := Default(TVocalProposalCell);
        LResult.VocalCells[LCell].Action := caRest;
        LResult.VocalCells[LCell].Gesture.VelRatio01 := 1.0;

        LStart := LCellStarts[LCell];
        LEnd := LCellStarts[LCell + 1];
        for J := Low(LVoxVotes) to High(LVoxVotes) do
        begin
          LVoxVotes[J] := 0;
          LVoxH0Votes[J] := 0;
          LVoxH1Votes[J] := 0;
        end;
        LHalfHits[0] := 0;
        LHalfHits[1] := 0;
        LHalf0Rms := 0.0;
        LHalf1Rms := 0.0;
        LHalfCnt[0] := 0;
        LHalfCnt[1] := 0;
        LPower := 0.0;
        LWeight := 0.0;
        LMaxC := 0.0; { reuse for prominence accumulator }
        LBandHops := 0;
        for I := 0 to High(AObservations.Features) do
        begin
          LOverlap := Min(LEnd, AObservations.Features[I].StartFrame + AObservations.Features[I].ValidFrames) -
            Max(LStart, AObservations.Features[I].StartFrame);
          if LOverlap <= 0 then Continue;
          Inc(LBandHops);
          LPower := LPower + Sqr(AObservations.VocalEnv[I]) * LOverlap;
          LWeight := LWeight + LOverlap;
          if I <= High(AObservations.VocalProminence) then
            LMaxC := LMaxC + AObservations.VocalProminence[I];
          LVoxFrac := ((AObservations.Features[I].StartFrame + AObservations.Features[I].ValidFrames * 0.5) - LStart) /
            Max(1.0, ToFloat64(LEnd - LStart));
          if LVoxFrac < 0.5 then
          begin
            LHalf0Rms := LHalf0Rms + AObservations.VocalEnv[I];
            Inc(LHalfCnt[0]);
          end
          else
          begin
            LHalf1Rms := LHalf1Rms + AObservations.VocalEnv[I];
            Inc(LHalfCnt[1]);
          end;
          J := AObservations.VocalSpectralMidi[I];
          if (J >= 45) and (J <= 85) then
          begin
            Inc(LVoxVotes[J]);
            if LVoxFrac < 0.5 then
            begin
              Inc(LVoxH0Votes[J]);
              Inc(LHalfHits[0]);
            end
            else
            begin
              Inc(LVoxH1Votes[J]);
              Inc(LHalfHits[1]);
            end;
          end;
        end;
        LBest := -1;
        LChosen := 0;
        for J := 45 to 85 do
          if LVoxVotes[J] > LChosen then
          begin
            LChosen := LVoxVotes[J];
            LBest := J;
          end;
        if LWeight > 0 then
          LRms := Sqrt(LPower / LWeight)
        else
          LRms := 0.0;
        if (LBest >= 45) and (LChosen >= 1) and (LRms > AObservations.AnalysisOptions.SilenceRms * 1.1) then
        begin
          LResult.VocalCells[LCell].Pitch := LBest;
          LResult.VocalCells[LCell].Prominence01 := ToFloat32(Max(0.0, Min(1.0, LMaxC / Max(1, LBandHops))));
          LResult.VocalCells[LCell].Action := caAttack;
          LLeadRmsSamples[LLeadRmsCnt] := LRms;
          Inc(LLeadRmsCnt);
          { Check 2-note sub-beat vocal melisma / slide within the eighth-note cell }
          LH0P := -1; LH0V := 0;
          LH1P := -1; LH1V := 0;
          for J := 45 to 85 do
          begin
            if LVoxH0Votes[J] > LH0V then begin LH0V := LVoxH0Votes[J]; LH0P := J; end;
            if LVoxH1Votes[J] > LH1V then begin LH1V := LVoxH1Votes[J]; LH1P := J; end;
          end;
          if (LH0P >= 45) and (LH1P >= 45) and (LH0P <> LH1P) and
             (Abs(LH1P - LH0P) <= 7) and (LH0V >= 1) and (LH1V >= 1) then
          begin
            LResult.VocalCells[LCell].Pitch := LH0P;
            LResult.VocalCells[LCell].Gesture.SubCount := 2;
            LResult.VocalCells[LCell].Gesture.SubDelta1 := ShortInt(LH1P - LH0P);
            LResult.VocalCells[LCell].Gesture.ExprFlags := CLgfLegato;
            if Abs(LH1P - LH0P) <= 2 then
              LResult.VocalCells[LCell].Gesture.ExprFlags :=
                LResult.VocalCells[LCell].Gesture.ExprFlags or CLgfBend;
          end
          else if (LHalfHits[0] = 0) and (LHalfHits[1] >= 1) then
            LResult.VocalCells[LCell].Gesture.SubOffsetQ := 2;
          LCellLeadRms[LCell] := LRms;
        end
        else
          LCellLeadRms[LCell] := 0.0;
      end;

      { Normalize vocal velocity, classify caHold vs fresh syllable caAttack,
        compute syllable stress (strong/secondary/weak), and mark breath phrase breaks! }
      SetLength(LLeadRmsSamples, LLeadRmsCnt);
      LLeadRmsMed := MedianDouble(LLeadRmsSamples);
      if LLeadRmsMed <= AObservations.AnalysisOptions.SilenceRms then
        LLeadRmsMed := Max(AObservations.AnalysisOptions.SilenceRms * 2.0, 0.05);
      LLeadHoldRun := 0;
      for LCell := 0 to LCount - 1 do
      begin
        if LResult.VocalCells[LCell].Action = caRest then
        begin
          LLeadHoldRun := 0;
          Continue;
        end;
        LVoxFrac := Max(0.45, Min(1.38, LCellLeadRms[LCell] / LLeadRmsMed));
        LResult.VocalCells[LCell].Gesture.VelRatio01 := ToFloat32(LVoxFrac);
        LResult.VocalCells[LCell].Velocity := Max(48, Min(118, Round(86.0 * LVoxFrac)));

        { Decide sustained vowel (caHold) vs fresh syllable attack (caAttack) }
        if (LCell > 0) and (LResult.VocalCells[LCell - 1].Action <> caRest) and
           (LResult.VocalCells[LCell - 1].Pitch = LResult.VocalCells[LCell].Pitch) and
           (LResult.VocalCells[LCell].Gesture.SubCount <= 1) and
           (LResult.VocalCells[LCell].Gesture.SubOffsetQ = 0) and
           (LLeadHoldRun < 6) and
           (LCellLeadRms[LCell] < LCellLeadRms[LCell - 1] * 1.24) then
        begin
          LResult.VocalCells[LCell].Action := caHold;
          LResult.VocalCells[LCell].Velocity := LResult.VocalCells[LCell - 1].Velocity;
          LResult.VocalCells[LCell].SyllableStress := 0;
          Inc(LLeadHoldRun);
        end
        else
        begin
          LResult.VocalCells[LCell].Action := caAttack;
          LLeadHoldRun := 1;
          { Syllable stress: 2 = strong (downbeat or loud accented pickup),
            1 = secondary (beat 3 / beat 2/4 strong), 0 = weak unstressed syllable }
          if ((LCell mod 8) = 0) or (LVoxFrac >= 1.14) then
            LResult.VocalCells[LCell].SyllableStress := 2
          else if ((LCell mod 8) = 4) or (((LCell mod 2) = 0) and (LVoxFrac >= 0.94)) then
            LResult.VocalCells[LCell].SyllableStress := 1
          else
            LResult.VocalCells[LCell].SyllableStress := 0;
        end;
      end;

      { Mark natural breath phrase breaks whenever >=2 rest cells follow a sung note }
      for LCell := 0 to LCount - 1 do
      begin
        if LResult.VocalCells[LCell].Action = caRest then Continue;
        if LCell = LCount - 1 then
          LResult.VocalCells[LCell].PhraseBreakAfter := True
        else if (LResult.VocalCells[LCell + 1].Action = caRest) and
                ((LCell + 2 >= LCount) or (LResult.VocalCells[LCell + 2].Action = caRest)) then
          LResult.VocalCells[LCell].PhraseBreakAfter := True;
      end;
    end;

    { Populate per-bar diagnostic alignment telemetry for Clip X-Ray inspection }
    if LCount >= 8 then
    begin
      LBarCount := Length(LResult.BarDiagnostics);
      for LBarIdx := 0 to LBarCount - 1 do
      begin
        LResult.BarDiagnostics[LBarIdx].StartFrame := LCellStarts[LBarIdx * 8];
        LResult.BarDiagnostics[LBarIdx].EndFrame := LCellStarts[Min(LCount, (LBarIdx + 1) * 8)];
        if (LResult.BarDiagnostics[LBarIdx].EndFrame > LResult.BarDiagnostics[LBarIdx].StartFrame) and
           (ASampleRate > 0) then
          LResult.BarDiagnostics[LBarIdx].LocalBpm :=
            (4.0 * 60.0 * ASampleRate) /
            ToFloat64(LResult.BarDiagnostics[LBarIdx].EndFrame - LResult.BarDiagnostics[LBarIdx].StartFrame)
        else
          LResult.BarDiagnostics[LBarIdx].LocalBpm := 60000000.0 / Max(1, ATempoMicroseconds);
        { Compute bar known-cell count, chord chroma concentration, and percussive alignment clarity }
        LKickHits := 0;
        LChordConf := 0.0;
        LBeatConf := 0.0;
        for J := 0 to 7 do
        begin
          LCell := LBarIdx * 8 + J;
          if LResult.Known[LCell] then Inc(LKickHits);
          LMaxC := 0.0;
          LSumC := 0.0;
          for I := 0 to 11 do
          begin
            LSumC := LSumC + LCellChroma[LCell][I];
            if LCellChroma[LCell][I] > LMaxC then LMaxC := LCellChroma[LCell][I];
          end;
          if LSumC > 1E-9 then
            LChordConf := LChordConf + Min(1.0, (LMaxC / LSumC) * 3.0);
          if (LResult.Drums[LCell][0] > 0) or (LResult.Drums[LCell][1] > 0) then
            LBeatConf := LBeatConf + 1.0;
        end;
        LResult.BarDiagnostics[LBarIdx].KnownCells := LKickHits;
        LResult.BarDiagnostics[LBarIdx].ChordConfidence := Max(0.0, Min(1.0, LChordConf / 8.0));
        LResult.BarDiagnostics[LBarIdx].BeatConfidence :=
          Max(0.0, Min(1.0, (LKickHits / 8.0) * 0.55 + Min(1.0, LBeatConf / 3.0) * 0.45));
      end;
    end;
  finally
    LClock.Free;
  end;
  LResult.CellOffsets := LCellStarts;
  LResult.HasSound := ProposeMusicalSound(AObservations.MeanCentroidHz,
    AObservations.MinimumRms, AObservations.MaximumRms, LResult.Sound);
  ValidateProposedMusicalGrid(LResult, AProgress);
  Result := LResult;
end;

end.
