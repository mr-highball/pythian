(*
Copyright (c) 2026 mr-highball
SPDX-License-Identifier: LicenseRef-Pythian-NC-1.0
Pythian - noncommercial research and use with attribution.
Commercial use requires written permission. See LICENSE and NOTICE.md.
*)
unit pythian.phys.performer.fretted;

{$mode delphi}
{$H+}

interface

uses
  pythian.phys.types, pythian.music.articulation;

type
  THeldTone = record
    StartFrame: Int64; { absolute frame in the performance }
    ToneHz: TMusicToneCurve;
  end;
  THeldTones = array of THeldTone;

  { Raw musical note input from WFC / MIDI / Studio score before biomechanical planning }
  TMusicalNoteRequest = record
    StartFrame: Int64;
    EndFrame: Int64;
    MidiNote: Integer;
    Velocity01: Double;
    Staccato01: Double;         { 0 = legato/sustained, 1 = tight staccato/palm-mute }
    Expressive01: Double;       { 0 = plain, 1 = peak expressive solo accent }
    ChordGroupId: Integer;      { Notes sharing same ChordGroupId >= 0 belong to one strum }
    StrumStepFrames: Integer;   { >0 downstroke stagger, <0 upstroke stagger, 0 auto }
    JoinPrevious: Boolean;    { Prefer one fretting-hand motion from the preceding note. }
    ToneHz: TMusicToneCurve;
    HeldTones: THeldTones;
    PitchCents: TMusicPitchCurve;
    RoleContinues: Boolean;     { A later attack belongs to another player in this role }
  end;
  TMusicalNoteRequests = array of TMusicalNoteRequest;

  { Offline fretted performer. Uses local phrase evidence, hand travel
    and one-note lookahead to choose:
      - Exact physical string index & fret coordinate (never stacking two chord
        tones onto the same physical string; honoring wound vs plain registers)
      - Continuous same-string hammer-on, pull-off, and legato finger slides
      - Realistic left-hand pitch bends & delayed vibrato on sustained accents
      - Alternating downstroke/upstroke right-hand pick mechanics & chord strums
      - Palm-heel bridge muting on tight rhythmic staccato/chug passages }
  TFrettedPerformerPlanner = class
  private
    FProfile: TPhysicalRigProfile;
    FSampleRate: Integer;
    FSeed: Cardinal;
    FExpressionVersion: Integer;
  public
    constructor Create(const AProfile: TPhysicalRigProfile;
      const ASampleRate: Integer; const ASeed: Cardinal = 1;
      const AExpressionVersion: Integer = 1);
    function PlanGestures(const ANotes: TMusicalNoteRequests): TStringGestureEvents;
  end;

{ Keep the player's legato window and the physical string handoff in sync. }
function FrettedLegatoGap(const AGapSec: Double): Boolean;

{ Last index of the onset group beginning at AFirst, inclusive. }
function FrettedChordEnd(const ANotes: TMusicalNoteRequests;
  const AFirst, ASampleRate: Integer): Integer;

implementation

uses
  pythian.audio,
  Math;

function FrettedLegatoGap(const AGapSec: Double): Boolean;
begin
  Result := (AGapSec >= -0.025) and (AGapSec <= 0.020);
end;

function FrettedChordEnd(const ANotes: TMusicalNoteRequests;
  const AFirst, ASampleRate: Integer): Integer;
begin
  Result := AFirst;
  while (Result < High(ANotes)) and
    ((Abs(ANotes[Result + 1].StartFrame - ANotes[AFirst].StartFrame) <= ASampleRate div 400) or
     ((ANotes[AFirst].ChordGroupId >= 0) and
      (ANotes[Result + 1].ChordGroupId = ANotes[AFirst].ChordGroupId) and
      (Abs(ANotes[Result + 1].StartFrame - ANotes[AFirst].StartFrame) <= ASampleRate div 8))) do
    Inc(Result);
end;

function PlanRand01(var AState: Cardinal): Double; inline;
begin
  if AState = 0 then AState := $9E3779B9;
  AState := AState xor (AState shl 13);
  AState := AState xor (AState shr 17);
  AState := AState xor (AState shl 5);
  Result := AState / 4294967295.0;
end;

constructor TFrettedPerformerPlanner.Create(const AProfile: TPhysicalRigProfile;
  const ASampleRate: Integer; const ASeed: Cardinal;
  const AExpressionVersion: Integer);
begin
  inherited Create;
  FProfile := AProfile;
  FSampleRate := Max(8000, ASampleRate);
  FSeed := ASeed xor $517CC1B7;
  FExpressionVersion := AExpressionVersion;
end;

function TFrettedPerformerPlanner.PlanGestures(
  const ANotes: TMusicalNoteRequests): TStringGestureEvents;
var
  LPlayableIdx: array of Integer;
  LPlayCount, N, I, J, S, LBestS, LChordEnd, K, LStrIdx: Integer;
  LHandFret, LBestCost, LCost, LFret, LNoteDurSec, LGapSec: Double;
  LUsedString: array of Boolean;
  LLastNoteOnString: array of Integer;
  LLastEndOnString: array of Int64;
  LLastFretOnString: array of Double;
  LDownStroke, LIsBass, LIsLead, LIsSlap, LIsFingerStyle, LLastWasLegato: Boolean;
  LOutCount, LOutCap, LStepFrames, LNotesSinceBend, LLegatoRunLen: Integer;
  LEv: TStringGestureEvent;
  LRng: Cardinal;
  LTargetMidi, LDiffSemi, LPreviousString: Integer;
  LCanJoin: Boolean;

  procedure AppendEvent(const AEv: TStringGestureEvent);
  begin
    if LOutCount >= LOutCap then
    begin
      LOutCap := Max(32, LOutCap * 2);
      SetLength(Result, LOutCap);
    end;
    Result[LOutCount] := AEv;
    Inc(LOutCount);
  end;

  function PickDistance(const AVelocity: Double): Double;
  begin
    case FProfile.Kind of
      pikElectricGuitarFuzz: Result := 0.19 + 0.06 * (1.0 - AVelocity);
      pikElectricGuitarCrunch: Result := 0.125 + 0.045 * (1.0 - AVelocity);
    else
      Result := 0.19 + 0.08 * (1.0 - AVelocity);
    end;
  end;

  { Estimate the relative power of the plucked string's partials before
    distortion. For a triangular pluck the displacement falls as 1/h².
    The pickup senses velocity, giving 1/h before the position factors.
    Use the same harmonic range as the moving-pitch measurement. }
  function PickupCenter(const AString: TStringSpec; const ARequest: TMusicalNoteRequest): Double;
  var
    LHz, LLength, LPick, LMix, LWave, LGain, LPower, LMass, LTotal: Double;
    H: Integer;
  begin
    LHz := MidiNoteToHz(ARequest.MidiNote);
    LLength := AString.LengthM * Power(2.0, (AString.OpenMidiNote - ARequest.MidiNote) / 12.0);
    LPick := AString.LengthM * PickDistance(Max(0.08, Min(1.0, ARequest.Velocity01)));
    LMix := FProfile.Pickup.SecondPickupMix;
    if FProfile.Pickup.SecondPositionFromBridgeM <= 0.01 then LMix := 0;
    LMass := 0;
    LTotal := 0;
    for H := 1 to 12 do
    begin
      if H * LHz > 3100 then Break;
      LWave := Pi * H / LLength;
      LGain := (1.0 - LMix) * Sin(LWave * FProfile.Pickup.PositionFromBridgeM) +
        LMix * Sin(LWave * FProfile.Pickup.SecondPositionFromBridgeM);
      LPower := Sqr(Sin(LWave * LPick) * LGain / H);
      LTotal := LTotal + LPower;
      LMass := LMass + LPower * H;
    end;
    if LTotal > 1e-12 then Result := LHz * LMass / LTotal
    else Result := LHz;
  end;

  procedure PlaceHand(const AFirst: Integer);
  var
    LLast, LAt, LSlot, LPart, LSupport, LPosition, LChosen, LReadings: Integer;
    LEnd: Int64;
    LString: TStringSpec;
    LDistance, LBest, LCenter: Double;
    LValid: Boolean;
    LCosts: array of Double;
  begin
    if not (FProfile.Kind in [pikElectricGuitarClean, pikElectricGuitarCrunch,
      pikElectricGuitarFuzz]) or not FProfile.Pickup.Enabled then Exit;
    { An earlier string may still be sounding after the last attack.
      Give the hand half a second of clear space to move freely. }
    if AFirst > 0 then
    begin
      LEnd := 0;
      for LSlot := 0 to LPlayCount - 1 do
        LEnd := Max(LEnd, LLastEndOnString[LSlot]);
      if ANotes[AFirst].StartFrame - LEnd < FSampleRate div 2 then Exit;
    end;
    { Listen to the start of one connected figure. A leap, gap or
      chord ends the comparison. A single estimate cannot place a run. }
    LLast := AFirst;
    while (LLast + 1 < N) and (LLast < AFirst + 3) and
      (FrettedChordEnd(ANotes, LLast + 1, FSampleRate) = LLast + 1) and
      (Abs(ANotes[LLast + 1].MidiNote - ANotes[LLast].MidiNote) <= 4) and
      FrettedLegatoGap((ANotes[LLast + 1].StartFrame - ANotes[LLast].EndFrame) / FSampleRate) do
      Inc(LLast);
    LSupport := 0;
    LReadings := 0;
    for LAt := AFirst to LLast do
      if HasMusicTone(ANotes[LAt].ToneHz) then
      begin
        Inc(LSupport);
        for LPart := 0 to High(TMusicToneCurve) do
          if ANotes[LAt].ToneHz[LPart] > 0 then Inc(LReadings);
      end;
    if LSupport < 2 then Exit;
    LBest := 1e9;
    SetLength(LCosts, LPlayCount);
    for LSlot := 0 to LPlayCount - 1 do
    begin
      LString := FProfile.Strings[LPlayableIdx[LSlot]];
      LCosts[LSlot] := -1;
      if LString.LengthM <= 0 then Continue;
      LDistance := 0;
      LValid := True;
      for LAt := AFirst to LLast do
      begin
        LPosition := ANotes[LAt].MidiNote - LString.OpenMidiNote;
        if (LPosition < 1) or (LPosition > LString.MaxFret) then
        begin
          LValid := False;
          Break;
        end;
        if not HasMusicTone(ANotes[LAt].ToneHz) then Continue;
        LCenter := PickupCenter(LString, ANotes[LAt]);
        for LPart := 0 to High(TMusicToneCurve) do
          if ANotes[LAt].ToneHz[LPart] > 0 then
            LDistance := LDistance + Abs(Log2(LCenter / ANotes[LAt].ToneHz[LPart]));
      end;
      if not LValid then Continue;
      { Above fret 17 a small improvement in tone alone should not
        send the hand up the neck. Charge one semitone of fit per
        extra fret at the start. High notes remain fully reachable. }
      LPosition := ANotes[AFirst].MidiNote - LString.OpenMidiNote;
      LCosts[LSlot] := LDistance / LReadings + Max(0, LPosition - 17) / 12.0;
      LBest := Min(LBest, LCosts[LSlot]);
    end;

    { Within a semitone of the best mean fit, prefer the lower fret.
      This is a starting position. Joins and actual reach still decide. }
    LChosen := MaxInt;
    for LSlot := 0 to LPlayCount - 1 do
      if (LCosts[LSlot] >= 0) and (LCosts[LSlot] <= LBest + 1.0 / 12.0) then
        LChosen := Min(LChosen, ANotes[AFirst].MidiNote -
          FProfile.Strings[LPlayableIdx[LSlot]].OpenMidiNote);
    if LChosen <> MaxInt then LHandFret := LChosen;
  end;

  function FindStringCost(const AStrArrIdx, AMidi: Integer;
    const AHandPos: Double; const APreferHighNeck: Boolean): Double;
  var
    LSpec: TStringSpec;
    LF: Double;
  begin
    LSpec := FProfile.Strings[AStrArrIdx];
    LF := ToFloat64(AMidi - LSpec.OpenMidiNote);
    if (LF < 0.0) or (LF > ToFloat64(LSpec.MaxFret)) then
      Exit(1e9);
    { Biomechanical hand-travel cost + ergonomic mid-neck preference }
    if LF < 0.5 then
      Result := Abs(AHandPos - 2.0) * 0.45 { Open strings are effortless near nut }
    else
      Result := Abs(LF - AHandPos) * 1.15;
    { Avoid extreme high frets > 17 unless lead soloing requires it }
    if (not APreferHighNeck) and (LF > 14.0) then
      Result := Result + (LF - 14.0) * 1.8;
    { Singing lead guitars sound richest on frets 5..15 (warmer scale ratio, easy bends) }
    if APreferHighNeck and (LF >= 5.0) and (LF <= 15.0) then
      Result := Result - 1.4;
    { Slight preference for thicker warm strings on low notes }
    Result := Result + 0.12 * Abs(LF - 5.5);
  end;

begin
  Result := nil;
  N := Length(ANotes);
  if (N = 0) or (Length(FProfile.Strings) = 0) then Exit;

  { Collect directly playable (non-sympathetic, primary course) strings }
  SetLength(LPlayableIdx, Length(FProfile.Strings));
  LPlayCount := 0;
  for I := 0 to High(FProfile.Strings) do
  begin
    if FProfile.Strings[I].IsSympathetic then Continue;
    { For double-course instruments (mandolin/charango), plan on first string of each course;
      we will automatically mirror the gesture onto the paired course string below! }
    if (FProfile.Strings[I].CoupledCourseGroup >= 0) and (I > 0) and
       (FProfile.Strings[I - 1].CoupledCourseGroup = FProfile.Strings[I].CoupledCourseGroup) then
      Continue;
    LPlayableIdx[LPlayCount] := I;
    Inc(LPlayCount);
  end;
  if LPlayCount = 0 then Exit;

  SetLength(LUsedString, LPlayCount);
  SetLength(LLastNoteOnString, LPlayCount);
  SetLength(LLastEndOnString, LPlayCount);
  SetLength(LLastFretOnString, LPlayCount);
  for S := 0 to LPlayCount - 1 do
  begin
    LLastNoteOnString[S] := -1;
    LLastEndOnString[S] := -999999;
    LLastFretOnString[S] := 0.0;
  end;

  LIsBass := FProfile.Kind in [pikElectricBassPicked, pikElectricBassFingered,
    pikElectricBassSlap, pikUprightBass, pikGuitarron];
  LIsLead := FProfile.Kind in [pikElectricGuitarFuzz, pikSitar, pikOud, pikBiwa];
  LIsSlap := FProfile.Kind = pikElectricBassSlap;
  LIsFingerStyle := FProfile.Kind in [pikClassicalNylonGuitar, pikElectricBassFingered,
    pikUprightBass, pikGuitarron, pikConcertHarp, pikKora, pikKoto, pikPizzicatoEnsemble];

  LHandFret := 5.0;
  LDownStroke := True;
  LLastWasLegato := False;
  LLegatoRunLen := 0;
  LPreviousString := -1;
  LNotesSinceBend := 5;
  LRng := FSeed;
  LOutCount := 0;
  LOutCap := N * 2;
  SetLength(Result, LOutCap);

  I := 0;
  while I < N do
  begin
    LChordEnd := FrettedChordEnd(ANotes, I, FSampleRate);
    if LChordEnd = I then PlaceHand(I);

    for S := 0 to LPlayCount - 1 do LUsedString[S] := False;

    { Determine chord strum direction & stagger }
    if ANotes[I].StrumStepFrames <> 0 then
    begin
      LStepFrames := ANotes[I].StrumStepFrames;
      { Contact force and polarity must agree with the order of the strings. }
      if LChordEnd > I then LDownStroke := LStepFrames > 0;
    end
    else if LChordEnd > I then
    begin
      if LDownStroke then LStepFrames := Round(FSampleRate * (0.013 + 0.009 * PlanRand01(LRng)))
      else LStepFrames := -Round(FSampleRate * (0.011 + 0.007 * PlanRand01(LRng)));
    end
    else
      LStepFrames := 0;

    for J := I to LChordEnd do
    begin
      LTargetMidi := ANotes[J].MidiNote;
      { Octave-wrap only if strictly below instrument's lowest physical open string }
      while LTargetMidi < FProfile.Strings[LPlayableIdx[0]].OpenMidiNote do
        Inc(LTargetMidi, 12);
      while LTargetMidi > FProfile.Strings[LPlayableIdx[LPlayCount - 1]].OpenMidiNote +
                          FProfile.Strings[LPlayableIdx[LPlayCount - 1]].MaxFret do
        Dec(LTargetMidi, 12);

      { A cue is local to a single-note transition. Never reach back to
        an earlier string across a chord or a released note. }
      LCanJoin := (J > 0) and ANotes[J].JoinPrevious and (LChordEnd = I) and
        (LPreviousString >= 0) and not LIsBass and FProfile.Fretboard.Fretted and
        (ANotes[J].Staccato01 < 0.15) and (ANotes[J-1].Staccato01 < 0.15) and
        (Abs(LTargetMidi - LLastNoteOnString[LPreviousString]) in [1..4]) and
        FrettedLegatoGap(ToFloat64(ANotes[J].StartFrame -
          LLastEndOnString[LPreviousString]) / ToFloat64(FSampleRate));

      { Pick optimal unused physical string via biomechanical cost + 1-note lookahead }
      LBestS := -1;
      LBestCost := 1e12;
      for S := 0 to LPlayCount - 1 do
      begin
        if LUsedString[S] then Continue;
        LCost := FindStringCost(LPlayableIdx[S], LTargetMidi, LHandFret, LIsLead);
        if LCanJoin and (S = LPreviousString) and (LCost < 1e8) then
        begin
          LBestS := S;
          Break;
        end;
        { Reward staying on the same string for melodic legato phrases (enables hammer-on/slide!) }
        if (LChordEnd = I) and (LLastNoteOnString[S] >= 0) and
           (Abs(ANotes[J].StartFrame - LLastEndOnString[S]) <= FSampleRate div 6) and
           (Abs(LTargetMidi - LLastNoteOnString[S]) <= 5) then
        begin
          if ANotes[J].Staccato01 < 0.15 then
            LCost := LCost - 4.2
          else
            LCost := LCost - 2.6;
        end;
        { 1-step lookahead to next note minimizes awkward position jumps }
        if (LChordEnd + 1 < N) and (LCost < 1e8) then
        begin
          LFret := ToFloat64(LTargetMidi - FProfile.Strings[LPlayableIdx[S]].OpenMidiNote);
          LCost := LCost + 0.25 * Min(12.0, Abs(LFret -
            Max(0.0, ToFloat64(ANotes[LChordEnd + 1].MidiNote - FProfile.Strings[LPlayableIdx[S]].OpenMidiNote))));
        end;
        if LCost < LBestCost then
        begin
          LBestCost := LCost;
          LBestS := S;
        end;
      end;

      { Fallback: if all strings occupied in a dense chord, reuse nearest string }
      if LBestS < 0 then
      begin
        LBestS := 0;
        LBestCost := 1e12;
        for S := 0 to LPlayCount - 1 do
        begin
          LCost := FindStringCost(LPlayableIdx[S], LTargetMidi, LHandFret, LIsLead);
          if LCost < LBestCost then
          begin
            LBestCost := LCost;
            LBestS := S;
          end;
        end;
      end;

      LUsedString[LBestS] := True;
      LStrIdx := LPlayableIdx[LBestS];
      LFret := Max(0.0, Min(ToFloat64(FProfile.Strings[LStrIdx].MaxFret),
        ToFloat64(LTargetMidi - FProfile.Strings[LStrIdx].OpenMidiNote)));

      LEv := Default(TStringGestureEvent);
      LEv.StringIndex := LStrIdx;
      LEv.MidiNote := LTargetMidi;
      LEv.FretIndex := LFret;
      LEv.SlideFromFret := -1.0;
      LEv.Velocity01 := Max(0.08, Min(1.0, ANotes[J].Velocity01));

      { Apply natural strum micro-stagger for multi-note chords }
      LEv.StartFrame := ANotes[J].StartFrame +
        MusicAttackOffset(0, LStepFrames, J - I, LChordEnd - I + 1);
      LEv.EndFrame := Max(LEv.StartFrame + FSampleRate div 40, ANotes[J].EndFrame);

      LNoteDurSec := ToFloat64(LEv.EndFrame - LEv.StartFrame) / ToFloat64(FSampleRate);
      LGapSec := ToFloat64(LEv.StartFrame - LLastEndOnString[LBestS]) / ToFloat64(FSampleRate);
      { A written rest still needs a fretting-hand release. Only the last
        onset group has open space for an unconstrained ring-out. }
      LEv.PhraseFinal := (LChordEnd = N - 1) and not ANotes[J].RoleContinues and
        (ANotes[J].Staccato01 < 0.45);
      LDiffSemi := LTargetMidi - LLastNoteOnString[LBestS];
      LCanJoin := LCanJoin and (LBestS = LPreviousString);

      { Choose authentic articulation: allow fluent 2..4 note chained hammer-ons,
        pull-offs & finger slides on contiguous legato lead phrases while keeping
        rhythmic notes crisply picked! }
      if (LChordEnd = I) and (LLastNoteOnString[LBestS] >= 0) and
         FrettedLegatoGap(LGapSec) and
         (LDiffSemi <> 0) and (Abs(LDiffSemi) <= 4) and
         (not LIsSlap) and (not LIsBass) and
         (((ANotes[J].Staccato01 < 0.15) and (LLegatoRunLen < 4) and (LIsLead or (not FProfile.Fretboard.Fretted)) and
           ((ANotes[J].Velocity01 < 0.84) or (LLegatoRunLen >= 1)) and (PlanRand01(LRng) < 0.78)) or
          ((not LLastWasLegato) and (Abs(LDiffSemi) <= 3) and (ANotes[J].Velocity01 < 0.72) and
           ((not FProfile.Fretboard.Fretted) or (PlanRand01(LRng) < 0.30))) or
          LCanJoin) then
      begin
        if (Abs(LDiffSemi) >= 2) and ((not FProfile.Fretboard.Fretted) or ((ANotes[J].Expressive01 >= 0.75) and (PlanRand01(LRng) < 0.42))) then
        begin
          LEv.Articulation := saSlideLegato;
          LEv.SlideFromFret := LLastFretOnString[LBestS];
          LEv.SlideDurationSec := Min(0.085, Max(0.030, LNoteDurSec * 0.22));
        end
        else if LDiffSemi > 0 then
          LEv.Articulation := saHammerOn
        else
          LEv.Articulation := saPullOff;
        LLastWasLegato := True;
        Inc(LLegatoRunLen);
      end
      else if LIsSlap then
      begin
        if (LTargetMidi <= 38) or (ANotes[J].Velocity01 >= 0.78) then
          LEv.Articulation := saThumbSlap
        else
          LEv.Articulation := saPopPull;
        LLastWasLegato := False;
        LLegatoRunLen := 0;
      end
      else if LIsFingerStyle then
      begin
        LEv.Articulation := saFingerPluck;
        LLastWasLegato := False;
        LLegatoRunLen := 0;
      end
      else if (ANotes[J].Staccato01 >= 0.50) and
              ((not LIsLead) or ((FExpressionVersion >= 1) and (FProfile.Kind = pikElectricGuitarFuzz))) then
      begin
        LEv.Articulation := saPalmMute;
        if FExpressionVersion >= 1 then
          LEv.PalmMuteAmount := 0.38 + 0.44 * ANotes[J].Staccato01
        else
          LEv.PalmMuteAmount := 0.40 + 0.42 * ANotes[J].Staccato01;
        LLastWasLegato := False;
        LLegatoRunLen := 0;
      end
      else
      begin
        if LDownStroke then LEv.Articulation := saPickDown
        else LEv.Articulation := saPickUp;
        LLastWasLegato := False;
        LLegatoRunLen := 0;
      end;

      { Pluck coordinate varies organically with expression, pick position & repeated-note variation }
      if FProfile.Kind = pikElectricGuitarFuzz then
        LEv.ExcitePosRatio := PickDistance(LEv.Velocity01) + 0.025 * (PlanRand01(LRng) - 0.5)
      else if FProfile.Kind = pikElectricGuitarCrunch then
        LEv.ExcitePosRatio := PickDistance(LEv.Velocity01) + 0.022 * (PlanRand01(LRng) - 0.5)
      else if LIsBass then
      begin
        LEv.ExcitePosRatio := 0.20 + 0.07 * (1.0 - LEv.Velocity01);
        if FExpressionVersion >= 1 then
          LEv.ExcitePosRatio := LEv.ExcitePosRatio +
            0.016 * ((((FSeed xor Cardinal((J + 1) * 2654435761)) shr 16) and 255) / 255.0 - 0.5);
      end
      else
        LEv.ExcitePosRatio := PickDistance(LEv.Velocity01);
      { Subtle deterministic pick-point micro-variation across consecutive repeated strikes on same fret }
      if (FExpressionVersion >= 1) and (LChordEnd = I) and (LPreviousString = LBestS) and (LDiffSemi = 0) and
         (LEv.Articulation in [saPickDown, saPickUp, saPalmMute, saFingerPluck]) then
        LEv.ExcitePosRatio := Max(0.08, Min(0.36, LEv.ExcitePosRatio +
          IfThen(LDownStroke, -0.014, 0.014) +
          0.014 * ((((FSeed xor Cardinal((J + 17) * 2246822519)) shr 16) and 255) / 255.0 - 0.5)));

      { Expressive singing electric guitar bends (1..2 semitone scoop up into target)
        and authentic hand vibrato (13..21 cents on sustained electric leads!) }
      Inc(LNotesSinceBend);
      if (LChordEnd = I) and (LFret >= 3.0) and (LNoteDurSec >= 0.38) and
         (FProfile.Kind in [pikElectricGuitarFuzz, pikElectricGuitarClean, pikElectricGuitarCrunch, pikSitar]) then
      begin
        if (LEv.Velocity01 >= 0.84) and (ANotes[J].Expressive01 >= 0.82) and
           (LNotesSinceBend >= 3) and (LFret >= 4.0) and (PlanRand01(LRng) < 0.72) then
        begin
          if (LFret >= 5.0) and (PlanRand01(LRng) < 0.50) then
          begin
            LEv.FretIndex := LFret - 2.0; { Classic whole-step blues scoop bend up to target }
            LEv.TargetBendSemitones := 2.0;
          end
          else
          begin
            LEv.FretIndex := LFret - 1.0; { Expressive half-step vocal bend up to target }
            LEv.TargetBendSemitones := 1.0;
          end;
          LEv.BendSemitones := 0.0;
          LEv.BendStartFrac := 0.04;
          LEv.BendPeakFrac := Min(0.32, 0.17 / Max(0.32, LNoteDurSec));
          LEv.VibratoRateHz := 4.8 + 0.8 * PlanRand01(LRng);
          LEv.VibratoDepthCents := 15.0 + 6.0 * PlanRand01(LRng);
          LEv.VibratoDelaySec := Min(0.30, LNoteDurSec * 0.42);
          LNotesSinceBend := 0;
        end
        else if LNoteDurSec >= 0.48 then
        begin
          LEv.VibratoRateHz := 4.8 + 0.7 * PlanRand01(LRng);
          LEv.VibratoDepthCents := 13.0 + 5.5 * PlanRand01(LRng);
          LEv.VibratoDelaySec := Min(0.32, LNoteDurSec * 0.44);
        end;
      end;

      { Keep the seeded hand plan identical for later notes. Where the
        source supplied motion, replace the fallback scoop and vibrato.
        The planned slide, if any, still carries the interval. }
      if (LChordEnd = I) and FProfile.Fretboard.Fretted and not LIsBass and
         HasMusicPitchMotion(ANotes[J].PitchCents) then
      begin
        LEv.FretIndex := LFret;
        LEv.BendSemitones := 0;
        LEv.TargetBendSemitones := 0;
        LEv.VibratoDepthCents := 0;
        LEv.HasPitchMotion := True;
        LEv.PitchCents := ANotes[J].PitchCents;
      end;
      if (FProfile.Kind = pikElectricGuitarCrunch) and LIsLead and (not LLastWasLegato) then
        LEv.PickAngleRad := 0.24 + 0.10 * PlanRand01(LRng)
      else
        LEv.PickAngleRad := 0.34 + 0.14 * (PlanRand01(LRng) - 0.5);
      { The pick can touch a ringing string before it strikes again.
        Keep both attack times and the written end. Only two contiguous
        single picks on the same fret provide a preparation window.
        Limit that window to the final quarter of the outgoing note. }
      if (FProfile.PickSeparation > 0) and IsPhysicalPickSeparationKind(FProfile.Kind) and
         FProfile.Fretboard.Fretted and
         (FProfile.ExciterFamily = pefPlucked) and (LChordEnd = I) and
         (LPreviousString = LBestS) and (LOutCount > 0) and
         (LEv.Articulation in [saPickDown, saPickUp, saPalmMute]) then
        with Result[LOutCount - 1] do
          if (StringIndex = LEv.StringIndex) and (MidiNote = LEv.MidiNote) and
             (EndFrame = LEv.StartFrame) and
             (Articulation in [saPickDown, saPickUp, saPalmMute]) then
            PreparePickFrames := Round(Min(1.0, FProfile.PickSeparation) *
              Min(Int64(FSampleRate * 45 div 1000), (EndFrame - StartFrame) div 4));

      { A single picked line can change strings with no gap. Dampen
        the departing string at its written end so it does not keep
        driving the same amp through the next attack. Leave deliberate
        overlap, space, chords and same-string connections alone. }
      if (LChordEnd = I) and (LPreviousString >= 0) and (LPreviousString <> LBestS) and
         (FProfile.Kind in [pikElectricGuitarClean, pikElectricGuitarCrunch,
           pikElectricGuitarFuzz, pikHollowbodyJazzGuitar]) and
         (LEv.Articulation in [saPickDown, saPickUp, saPalmMute]) and
         (LOutCount > 0) and (Result[LOutCount - 1].EndFrame = LEv.StartFrame) then
        Result[LOutCount - 1].MuteAtEnd := True;
      AppendEvent(LEv);

      { Mirror double-course instruments (mandolin/charango) with tiny 1.5 ms physical pick sweep lag! }
      if (FProfile.Strings[LStrIdx].CoupledCourseGroup >= 0) and
         (LStrIdx + 1 <= High(FProfile.Strings)) and
         (FProfile.Strings[LStrIdx + 1].CoupledCourseGroup = FProfile.Strings[LStrIdx].CoupledCourseGroup) then
      begin
        LEv.StringIndex := LStrIdx + 1;
        LEv.StartFrame := LEv.StartFrame + Max(8, Round(FSampleRate * 0.0014));
        LEv.Velocity01 := LEv.Velocity01 * 0.94;
        AppendEvent(LEv);
      end;

      if LChordEnd = I then LPreviousString := LBestS
      else LPreviousString := -1;
      LLastNoteOnString[LBestS] := LTargetMidi;
      LLastEndOnString[LBestS] := LEv.EndFrame;
      LLastFretOnString[LBestS] := LFret;
      if LFret > 0.5 then
        LHandFret := LHandFret * 0.45 + LFret * 0.55;
    end;

    LDownStroke := not LDownStroke;
    I := LChordEnd + 1;
  end;

  SetLength(Result, LOutCount);
end;

end.
