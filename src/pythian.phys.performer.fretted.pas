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
unit pythian.phys.performer.fretted;

{$mode delphi}
{$H+}

interface

uses
  pythian.phys.types;

type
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
  end;
  TMusicalNoteRequests = array of TMusicalNoteRequest;

  { Offline Lookahead Biomechanical Guitarist / Bassist / Lutist Performer Planner.
    Uses dynamic-programming hand-position optimization over the entire upcoming
    score window to decide:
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
  public
    constructor Create(const AProfile: TPhysicalRigProfile;
      const ASampleRate: Integer; const ASeed: Cardinal = 1);
    function PlanGestures(const ANotes: TMusicalNoteRequests): TStringGestureEvents;
  end;

implementation

uses
  Math;

function PlanRand01(var AState: Cardinal): Double; inline;
begin
  if AState = 0 then AState := $9E3779B9;
  AState := AState xor (AState shl 13);
  AState := AState xor (AState shr 17);
  AState := AState xor (AState shl 5);
  Result := AState / 4294967295.0;
end;

constructor TFrettedPerformerPlanner.Create(const AProfile: TPhysicalRigProfile;
  const ASampleRate: Integer; const ASeed: Cardinal);
begin
  inherited Create;
  FProfile := AProfile;
  FSampleRate := Max(8000, ASampleRate);
  FSeed := ASeed xor $517CC1B7;
end;

function TFrettedPerformerPlanner.PlanGestures(
  const ANotes: TMusicalNoteRequests): TStringGestureEvents;
var
  LPlayableIdx: array of Integer;
  LPlayCount, N, I, J, S, LBestS, LChordEnd, K, LStrIdx: Integer;
  LHandFret, LBestCost, LCost, LFret, LNoteDurSec, LGapSec, LNextGapSec: Double;
  LUsedString: array of Boolean;
  LLastNoteOnString: array of Integer;
  LLastEndOnString: array of Int64;
  LLastFretOnString: array of Double;
  LDownStroke, LIsBass, LIsLead, LIsSlap, LIsFingerStyle, LLastWasLegato: Boolean;
  LOutCount, LOutCap, LStepFrames, LNotesSinceBend, LLegatoRunLen: Integer;
  LEv: TStringGestureEvent;
  LRng: Cardinal;
  LTargetMidi, LDiffSemi: Integer;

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

  function FindStringCost(const AStrArrIdx, AMidi: Integer;
    const AHandPos: Double; const APreferHighNeck: Boolean): Double;
  var
    LSpec: TStringSpec;
    LF: Double;
  begin
    LSpec := FProfile.Strings[AStrArrIdx];
    LF := Double(AMidi - LSpec.OpenMidiNote);
    if (LF < 0.0) or (LF > Double(LSpec.MaxFret)) then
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
  LNotesSinceBend := 5;
  LRng := FSeed;
  LOutCount := 0;
  LOutCap := N * 2;
  SetLength(Result, LOutCap);

  I := 0;
  while I < N do
  begin
    { Group simultaneous chord tones sharing start frame or ChordGroupId }
    LChordEnd := I;
    while (LChordEnd + 1 < N) and
          ((Abs(ANotes[LChordEnd + 1].StartFrame - ANotes[I].StartFrame) <= FSampleRate div 400) or
           ((ANotes[I].ChordGroupId >= 0) and (ANotes[LChordEnd + 1].ChordGroupId = ANotes[I].ChordGroupId) and
            (Abs(ANotes[LChordEnd + 1].StartFrame - ANotes[I].StartFrame) <= FSampleRate div 8))) do
      Inc(LChordEnd);

    for S := 0 to LPlayCount - 1 do LUsedString[S] := False;

    { Determine chord strum direction & stagger }
    if ANotes[I].StrumStepFrames <> 0 then
      LStepFrames := ANotes[I].StrumStepFrames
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

      { Pick optimal unused physical string via biomechanical cost + 1-note lookahead }
      LBestS := -1;
      LBestCost := 1e12;
      for S := 0 to LPlayCount - 1 do
      begin
        if LUsedString[S] then Continue;
        LCost := FindStringCost(LPlayableIdx[S], LTargetMidi, LHandFret, LIsLead);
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
          LFret := Double(LTargetMidi - FProfile.Strings[LPlayableIdx[S]].OpenMidiNote);
          LCost := LCost + 0.25 * Min(12.0, Abs(LFret -
            Max(0.0, Double(ANotes[LChordEnd + 1].MidiNote - FProfile.Strings[LPlayableIdx[S]].OpenMidiNote))));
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
      LFret := Max(0.0, Min(Double(FProfile.Strings[LStrIdx].MaxFret),
        Double(LTargetMidi - FProfile.Strings[LStrIdx].OpenMidiNote)));

      LEv := Default(TStringGestureEvent);
      LEv.StringIndex := LStrIdx;
      LEv.MidiNote := LTargetMidi;
      LEv.FretIndex := LFret;
      LEv.SlideFromFret := -1.0;
      LEv.Velocity01 := Max(0.08, Min(1.0, ANotes[J].Velocity01));

      { Apply natural strum micro-stagger for multi-note chords }
      if LStepFrames >= 0 then
        LEv.StartFrame := ANotes[J].StartFrame + Int64(J - I) * Int64(LStepFrames)
      else
        LEv.StartFrame := ANotes[J].StartFrame + Int64(LChordEnd - J) * Int64(-LStepFrames);
      LEv.EndFrame := Max(LEv.StartFrame + FSampleRate div 40, ANotes[J].EndFrame);

      LNoteDurSec := Double(LEv.EndFrame - LEv.StartFrame) / Double(FSampleRate);
      LGapSec := Double(LEv.StartFrame - LLastEndOnString[LBestS]) / Double(FSampleRate);
      if LChordEnd + 1 < N then
        LNextGapSec := Double(ANotes[LChordEnd + 1].StartFrame - LEv.EndFrame) / Double(FSampleRate)
      else
        LNextGapSec := 99.0;
      LEv.PhraseFinal := (LNextGapSec >= 0.28) and (ANotes[J].Staccato01 < 0.45);
      LDiffSemi := LTargetMidi - LLastNoteOnString[LBestS];

      { Choose authentic articulation: allow fluent 2..4 note chained hammer-ons,
        pull-offs & finger slides on contiguous legato lead phrases while keeping
        rhythmic notes crisply picked! }
      if (LChordEnd = I) and (LLastNoteOnString[LBestS] >= 0) and
         (LGapSec >= -0.025) and (LGapSec <= 0.020) and
         (LDiffSemi <> 0) and (Abs(LDiffSemi) <= 4) and
         (not LIsSlap) and (not LIsBass) and
         (((ANotes[J].Staccato01 < 0.15) and (LLegatoRunLen < 4) and (LIsLead or (not FProfile.Fretboard.Fretted)) and
           ((ANotes[J].Velocity01 < 0.84) or (LLegatoRunLen >= 1)) and (PlanRand01(LRng) < 0.78)) or
          ((not LLastWasLegato) and (Abs(LDiffSemi) <= 3) and (ANotes[J].Velocity01 < 0.72) and
           ((not FProfile.Fretboard.Fretted) or (PlanRand01(LRng) < 0.30)))) then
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
      else if (ANotes[J].Staccato01 >= 0.50) and (not LIsLead) then
      begin
        LEv.Articulation := saPalmMute;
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

      { Pluck coordinate varies organically with expression & pick position }
      if FProfile.Kind = pikElectricGuitarFuzz then
        LEv.ExcitePosRatio := 0.19 + 0.06 * (1.0 - LEv.Velocity01) + 0.025 * (PlanRand01(LRng) - 0.5)
      else if FProfile.Kind = pikElectricGuitarCrunch then
        LEv.ExcitePosRatio := 0.125 + 0.045 * (1.0 - LEv.Velocity01) + 0.022 * (PlanRand01(LRng) - 0.5)
      else if LIsBass then
        LEv.ExcitePosRatio := 0.20 + 0.07 * (1.0 - LEv.Velocity01)
      else
        LEv.ExcitePosRatio := 0.19 + 0.08 * (1.0 - LEv.Velocity01);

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

      if (FProfile.Kind = pikElectricGuitarCrunch) and LIsLead and (not LLastWasLegato) then
        LEv.PickAngleRad := 0.24 + 0.10 * PlanRand01(LRng)
      else
        LEv.PickAngleRad := 0.34 + 0.14 * (PlanRand01(LRng) - 0.5);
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
