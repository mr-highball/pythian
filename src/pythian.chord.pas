(*
Copyright (c) 2026 mr-highball
SPDX-License-Identifier: LicenseRef-Pythian-NC-1.0 AND MIT
Pythian - noncommercial research and use with attribution.
Commercial use requires written permission. See LICENSE and NOTICE.md.
The MIT notice below applies only to inherited portions.
*)
(*
MIT License

Copyright (c) 2021 mr-highball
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
unit pythian.chord;

{$mode delphi}
{$H+}

interface

const
  MaximumChordVoices = 4096;
  MaximumChordTones = 4096;

type
  { A complete voice frame in pitch/velocity space. Time belongs to the consumer.
    Attack starts/restarts all tones; hold retains an identical active voice;
    rest contains no tones. Consumers validate their own capacity and pitch
    contracts before admission. These records contain no renderer or clock. }
  TChordAction = (caRest, caAttack, caHold);
  TChordTone = record
    Pitch: Integer;
    Velocity: Integer;
  end;
  TChordTones = array of TChordTone;
  TChordVoice = record
    Action: TChordAction;
    Tones: TChordTones;
  end;
  TChordFrame = array of TChordVoice;
  TChordCapacities = array of Integer;

{ Shared musical admission contract for previews and full instruments. Previous
  is the last admitted frame, initially one empty rest per declared voice.
  A hold must retain its sounding predecessor's pitches and velocities exactly.
  Validation is read-only; callers publish detached state only after admission. }
procedure ValidateChordTransition(const AFrame, APrevious: TChordFrame;
  const ACapacities: TChordCapacities);
function CopyChordFrame(const AFrame: TChordFrame): TChordFrame;

{ Restore ascending order after octave folding or inserting a chord colour.
  Coincident pitches retain their strongest velocity. }
procedure SortChordTonesAscending(var ATones: TChordTones);

{ A new lead over an already performed backing can only change the lead. }
procedure ApplyLeadHarmonicGuard(var AFrame: TChordFrame);

{ Universal harmonic consonance & driven-amp voicing guard (portable, zero genre
  branches). Eliminates accidental bass/lead semitone clashes against active chords
  (e.g. noisy audio-chroma minor-9th/major-7th rubs) and prevents close-voiced
  high triads/clusters from generating harsh intermodulation in high-gain fuzz/crunch amps. }
procedure ApplyUniversalHarmonicGuard(var AFrame: TChordFrame;
  const AStepInBar: Integer; const AHarmonyInstrumentId: String;
  const AGrit01: Double);

{ Apply a proposed bass sustain after resolving the attack pitch. If the
  sounding note cannot continue, leave the attack and its velocity intact. }
procedure TrySustainBass(var AFrame: TChordFrame; const APrevious: TChordFrame;
  const ARequireChordTone: Boolean);

{ Ensures caHold frames match APrevious pitch/velocity exactly (promoting changed
  pitches to caAttack and empty attacks to caRest) and updates APrevious. }
procedure SanitizeChordFrameTransition(var AFrame, APrevious: TChordFrame);

implementation

uses pythian.audio;

procedure ValidateChordTransition(const AFrame, APrevious: TChordFrame;
  const ACapacities: TChordCapacities);
var
  LVoice: Integer;
  LTone: Integer;
  LCapacity: Integer;
begin
  if (Length(ACapacities) < 1) or (Length(ACapacities) > MaximumChordVoices) or
    (Length(AFrame) <> Length(ACapacities)) or
    (Length(APrevious) <> Length(ACapacities)) then
  begin
    raise EAudio.Create('Chord frame voice count does not match capacities');
  end;
  LCapacity := 0;
  for LVoice := 0 to High(AFrame) do
  begin
    if (ACapacities[LVoice] < 0) or
      (ACapacities[LVoice] > MaximumChordTones - LCapacity) then
    begin
      raise EAudio.Create('Chord capacities exceed the stream tone budget');
    end;
    Inc(LCapacity, ACapacities[LVoice]);
    if not (AFrame[LVoice].Action in [caRest, caAttack, caHold]) then
    begin
      raise EAudio.Create('Unknown chord action');
    end;
    if Length(AFrame[LVoice].Tones) > ACapacities[LVoice] then
    begin
      raise EAudio.Create('Chord exceeds its declared tone capacity');
    end;
    if AFrame[LVoice].Action = caRest then
    begin
      if Length(AFrame[LVoice].Tones) <> 0 then
      begin
        raise EAudio.Create('Chord rest contains tones');
      end;
      Continue;
    end;
    if Length(AFrame[LVoice].Tones) = 0 then
    begin
      raise EAudio.Create('Sounding chord has no tones');
    end;
    if (AFrame[LVoice].Action = caHold) and
      ((APrevious[LVoice].Action = caRest) or
       (Length(AFrame[LVoice].Tones) <> Length(APrevious[LVoice].Tones))) then
    begin
      raise EAudio.Create('Chord hold has no identical active predecessor');
    end;
    for LTone := 0 to High(AFrame[LVoice].Tones) do
    begin
      if (AFrame[LVoice].Tones[LTone].Pitch < 0) or
        (AFrame[LVoice].Tones[LTone].Pitch > 127) or
        (AFrame[LVoice].Tones[LTone].Velocity < 1) or
        (AFrame[LVoice].Tones[LTone].Velocity > 127) then
      begin
        raise EAudio.Create('Chord pitch must be 0..127 and velocity 1..127');
      end;
      if (LTone > 0) and
        (AFrame[LVoice].Tones[LTone - 1].Pitch >= AFrame[LVoice].Tones[LTone].Pitch) then
      begin
        raise EAudio.Create('Chord pitches must be strictly increasing');
      end;
      if (AFrame[LVoice].Action = caHold) and
        ((AFrame[LVoice].Tones[LTone].Pitch <> APrevious[LVoice].Tones[LTone].Pitch) or
         (AFrame[LVoice].Tones[LTone].Velocity <> APrevious[LVoice].Tones[LTone].Velocity)) then
      begin
        raise EAudio.Create('Chord hold changes an active pitch or velocity');
      end;
    end;
  end;
end;

function CopyChordFrame(const AFrame: TChordFrame): TChordFrame;
var
  LVoice: Integer;
begin
  Result := Copy(AFrame);
  for LVoice := 0 to High(Result) do
  begin
    Result[LVoice].Tones := Copy(AFrame[LVoice].Tones);
  end;
end;

function InferHarmonyRootPc(const ATones: TChordTones): Integer;
var
  I, J, LPcI, LPcJ, LDiff: Integer;
begin
  if Length(ATones) = 0 then Exit(0);
  { First look for the tone whose perfect 5th (+7 semitones) is present in the chord }
  for I := 0 to High(ATones) do
  begin
    LPcI := ((ATones[I].Pitch mod 12) + 12) mod 12;
    for J := 0 to High(ATones) do
    begin
      if J = I then Continue;
      LPcJ := ((ATones[J].Pitch mod 12) + 12) mod 12;
      LDiff := (LPcJ - LPcI + 12) mod 12;
      if LDiff = 7 then
        Exit(LPcI);
    end;
  end;
  Result := ((ATones[0].Pitch mod 12) + 12) mod 12;
end;

procedure SortChordTonesAscending(var ATones: TChordTones);
var
  I, J, LWrite: Integer;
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
  { Deduplicate identical pitches so ValidateChordTransition strict order holds }
  if Length(ATones) > 1 then
  begin
    LWrite := 1;
    for I := 1 to High(ATones) do
      if ATones[I].Pitch > ATones[LWrite - 1].Pitch then
      begin
        ATones[LWrite] := ATones[I];
        Inc(LWrite);
      end
      else if ATones[I].Velocity > ATones[LWrite - 1].Velocity then
        ATones[LWrite - 1].Velocity := ATones[I].Velocity;
    if LWrite < Length(ATones) then
      SetLength(ATones, LWrite);
  end;
end;

procedure ApplyUniversalHarmonicGuard(var AFrame: TChordFrame;
  const AStepInBar: Integer; const AHarmonyInstrumentId: String;
  const AGrit01: Double);
var
  I, J, K, LRootPc, LRootPitch, LBaseVel, LBPitch, LBPc, LCPc, LDiff: Integer;
  LBestPitch, LBestDist, LCandDist, LCandPitch: Integer;
  LIsHighGainGtr, LAlreadyPower, LHasCloseCluster, LInChord, LSemiClash, LTritoneClash: Boolean;
  LFiltered: TChordTones;
  LKeep: Boolean;
begin
  if Length(AFrame) < 2 then Exit;
  if (AFrame[1].Action = caRest) or (Length(AFrame[1].Tones) = 0) then Exit;

  { 1. Driven-amp physical voicing discipline & internal chord clash cleanup }
  LIsHighGainGtr := (AHarmonyInstrumentId = 'fuzz-guitar') or
    ((AHarmonyInstrumentId = 'crunch-guitar') and (AGrit01 >= 0.38));

  LRootPc := InferHarmonyRootPc(AFrame[1].Tones);

  if LIsHighGainGtr and (Length(AFrame[1].Tones) >= 2) then
  begin
    LAlreadyPower := (AFrame[1].Tones[0].Pitch <= 53) and
      (((Length(AFrame[1].Tones) = 2) and ((AFrame[1].Tones[1].Pitch - AFrame[1].Tones[0].Pitch) = 7)) or
       ((Length(AFrame[1].Tones) = 3) and
        ((AFrame[1].Tones[1].Pitch - AFrame[1].Tones[0].Pitch) = 7) and
        ((AFrame[1].Tones[2].Pitch - AFrame[1].Tones[0].Pitch) = 12)));
    LHasCloseCluster := False;
    for I := 0 to High(AFrame[1].Tones) - 1 do
      for J := I + 1 to High(AFrame[1].Tones) do
      begin
        LDiff := Abs(AFrame[1].Tones[J].Pitch - AFrame[1].Tones[I].Pitch) mod 12;
        if (LDiff = 1) or (LDiff = 2) or (LDiff = 10) or (LDiff = 11) then
          LHasCloseCluster := True;
      end;
    { High-register triads or close clusters into fuzz/high-gain tube amps create
      harsh intermodulation mud: re-voice cleanly as a warm guitar power stack! }
    if (not LAlreadyPower) and (LHasCloseCluster or (AFrame[1].Tones[0].Pitch >= 54) or (AHarmonyInstrumentId = 'fuzz-guitar')) then
    begin
      LRootPitch := 40 + ((LRootPc - 4 + 12) mod 12); // E2(40)..Eb3(51)
      LBaseVel := AFrame[1].Tones[0].Velocity;
      if LBaseVel < 36 then LBaseVel := 36;
      if LBaseVel > 116 then LBaseVel := 116;
      SetLength(AFrame[1].Tones, 3);
      AFrame[1].Tones[0].Pitch := LRootPitch;
      AFrame[1].Tones[0].Velocity := LBaseVel;
      AFrame[1].Tones[1].Pitch := LRootPitch + 7;
      AFrame[1].Tones[1].Velocity := LBaseVel - 4;
      AFrame[1].Tones[2].Pitch := LRootPitch + 12;
      AFrame[1].Tones[2].Velocity := LBaseVel - 10;
    end;
  end
  else if Length(AFrame[1].Tones) >= 3 then
  begin
    { Strip accidental internal semitone clashes (diff 1/11) inside non-fuzz chords }
    LFiltered := nil;
    for I := 0 to High(AFrame[1].Tones) do
    begin
      LCPc := ((AFrame[1].Tones[I].Pitch mod 12) + 12) mod 12;
      LKeep := True;
      for J := 0 to High(LFiltered) do
      begin
        LDiff := (LCPc - (((LFiltered[J].Pitch mod 12) + 12) mod 12) + 12) mod 12;
        if (LDiff = 1) or (LDiff = 11) then
        begin
          LKeep := False;
          Break;
        end;
      end;
      if LKeep then
      begin
        K := Length(LFiltered);
        SetLength(LFiltered, K + 1);
        LFiltered[K] := AFrame[1].Tones[I];
      end;
    end;
    if Length(LFiltered) > 0 then
      AFrame[1].Tones := LFiltered;

    { Open-voice tight sus2 whole-step clusters (e.g. C#4+Eb4+Ab4 -> C#4+Ab4+Eb5)
      so pads/keys breathe cleanly instead of rubbing a major 2nd at the bottom. }
    if (Length(AFrame[1].Tones) = 3) and
       ((AFrame[1].Tones[1].Pitch - AFrame[1].Tones[0].Pitch) = 2) and
       ((AFrame[1].Tones[2].Pitch - AFrame[1].Tones[0].Pitch) = 7) and
       (AFrame[1].Tones[1].Pitch + 12 <= 78) then
    begin
      AFrame[1].Tones[1].Pitch := AFrame[1].Tones[1].Pitch + 12;
      SortChordTonesAscending(AFrame[1].Tones);
    end;
  end;

  LRootPc := InferHarmonyRootPc(AFrame[1].Tones);

  { 2. Universal Bass-vs-Chord consonance lock (eliminates m9/M7 bass clashes) }
  if (AFrame[0].Action <> caRest) and (Length(AFrame[0].Tones) > 0) then
  begin
    LBPitch := AFrame[0].Tones[0].Pitch;
    LBPc := ((LBPitch mod 12) + 12) mod 12;
    LInChord := False;
    LSemiClash := False;
    for I := 0 to High(AFrame[1].Tones) do
    begin
      LCPc := ((AFrame[1].Tones[I].Pitch mod 12) + 12) mod 12;
      LDiff := (LCPc - LBPc + 12) mod 12;
      if LDiff = 0 then LInChord := True
      else if (LDiff = 1) or (LDiff = 11) then LSemiClash := True;
    end;
    LTritoneClash := ((LRootPc - LBPc + 12) mod 12) = 6;

    if LSemiClash or LTritoneClash or
       ((not LInChord) and ((AStepInBar = 0) or (AStepInBar = 4) or
                            (AFrame[0].Action = caHold) or (AFrame[1].Action = caHold))) then
    begin
      LBestPitch := LBPitch;
      LBestDist := 999;
      for I := 0 to High(AFrame[1].Tones) do
      begin
        LCPc := ((AFrame[1].Tones[I].Pitch mod 12) + 12) mod 12;
        LDiff := (LCPc - LBPc + 12) mod 12;
        if LDiff > 6 then LDiff := LDiff - 12;
        LCandPitch := LBPitch + LDiff;
        while LCandPitch < 28 do Inc(LCandPitch, 12);
        while LCandPitch > 52 do Dec(LCandPitch, 12);
        LCandDist := Abs(LCandPitch - LBPitch);
        if (LCPc = LRootPc) and (LCandDist > 0) then
          Dec(LCandDist, 2);
        if LCandDist < LBestDist then
        begin
          LBestDist := LCandDist;
          LBestPitch := LCandPitch;
        end;
      end;
      AFrame[0].Tones[0].Pitch := LBestPitch;
    end;
  end;

  ApplyLeadHarmonicGuard(AFrame);
end;

procedure ApplyLeadHarmonicGuard(var AFrame: TChordFrame);
var
  I, K, LCPc, LDiff, LBestPitch, LBestDist, LCandPitch, LLPitch, LLPc: Integer;
  LInChord, LSemiClash: Boolean;
begin
  if (Length(AFrame) < 3) or (AFrame[1].Action = caRest) or
     (Length(AFrame[1].Tones) = 0) then Exit;
  if (AFrame[2].Action <> caRest) and (Length(AFrame[2].Tones) > 0) then
  begin
    for K := 0 to High(AFrame[2].Tones) do
    begin
      LLPitch := AFrame[2].Tones[K].Pitch;
      LLPc := ((LLPitch mod 12) + 12) mod 12;
      LInChord := False;
      LSemiClash := False;
      for I := 0 to High(AFrame[1].Tones) do
      begin
        LCPc := ((AFrame[1].Tones[I].Pitch mod 12) + 12) mod 12;
        LDiff := (LCPc - LLPc + 12) mod 12;
        if LDiff = 0 then LInChord := True
        else if (LDiff = 1) or (LDiff = 11) then LSemiClash := True;
      end;
      if (not LInChord) and LSemiClash then
      begin
        LBestPitch := LLPitch;
        LBestDist := 999;
        for I := 0 to High(AFrame[1].Tones) do
        begin
          LCPc := ((AFrame[1].Tones[I].Pitch mod 12) + 12) mod 12;
          LDiff := (LCPc - LLPc + 12) mod 12;
          if LDiff > 6 then LDiff := LDiff - 12;
          LCandPitch := LLPitch + LDiff;
          if (LCandPitch >= 36) and (LCandPitch <= 96) and (Abs(LDiff) < LBestDist) then
          begin
            LBestDist := Abs(LDiff);
            LBestPitch := LCandPitch;
          end;
        end;
        AFrame[2].Tones[K].Pitch := LBestPitch;
      end;
    end;
    if Length(AFrame[2].Tones) > 1 then
      SortChordTonesAscending(AFrame[2].Tones);
  end;
end;

procedure TrySustainBass(var AFrame: TChordFrame; const APrevious: TChordFrame;
  const ARequireChordTone: Boolean);
var
  I, LPitch: Integer;
begin
  if (Length(AFrame) = 0) or (Length(APrevious) = 0) or
     (AFrame[0].Action <> caAttack) or (APrevious[0].Action = caRest) or
     (Length(AFrame[0].Tones) <> 1) or (Length(APrevious[0].Tones) <> 1) then Exit;
  LPitch := AFrame[0].Tones[0].Pitch;
  if APrevious[0].Tones[0].Pitch <> LPitch then Exit;
  if ARequireChordTone and (Length(AFrame) > 1) and (AFrame[1].Action <> caRest) then
  begin
    I := High(AFrame[1].Tones);
    while (I >= 0) and (AFrame[1].Tones[I].Pitch mod 12 <> LPitch mod 12) do Dec(I);
    if I < 0 then Exit;
  end;
  AFrame[0].Action := caHold;
  AFrame[0].Tones := Copy(APrevious[0].Tones);
end;

procedure SanitizeChordFrameTransition(var AFrame, APrevious: TChordFrame);
var
  V, T: Integer;
  LSamePitches, LSameExact: Boolean;
begin
  for V := 0 to High(AFrame) do
  begin
    if AFrame[V].Action = caHold then
    begin
      if Length(AFrame[V].Tones) = 0 then
        AFrame[V].Action := caRest
      else if (V >= Length(APrevious)) or (APrevious[V].Action = caRest) then
        AFrame[V].Action := caAttack
      else
      begin
        LSamePitches := Length(AFrame[V].Tones) = Length(APrevious[V].Tones);
        LSameExact := LSamePitches;
        if LSamePitches then
          for T := 0 to High(AFrame[V].Tones) do
          begin
            if AFrame[V].Tones[T].Pitch <> APrevious[V].Tones[T].Pitch then
            begin
              LSamePitches := False;
              LSameExact := False;
              Break;
            end;
            if AFrame[V].Tones[T].Velocity <> APrevious[V].Tones[T].Velocity then
              LSameExact := False;
          end;
        if LSamePitches and (not LSameExact) then
          AFrame[V].Tones := Copy(APrevious[V].Tones)
        else if not LSamePitches then
          AFrame[V].Action := caAttack;
      end;
    end
    else if (AFrame[V].Action = caAttack) and (Length(AFrame[V].Tones) = 0) then
      AFrame[V].Action := caRest;
  end;
  APrevious := CopyChordFrame(AFrame);
end;

end.
