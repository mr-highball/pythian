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

unit pythian.vocal.blueprint;

{$mode delphi}
{$H+}

interface

uses
  fpjson,
  pythian.audio,
  pythian.chord,
  pythian.midi.smf,
  pythian.music.observations;

const
  VocalBlueprintFormat = 'pythian.vocal.blueprint.v1';
  VocalScoreFormat = 'pythian.vocal.score.v1';

type
  TVocalScoreEvent = record
    StartFrame: Int64;
    DurationFrames: Int64;
    BarIndex: Integer;
    BeatInBar: Double;
    MidiPitch: Integer;
    Velocity: Integer;
    Stress: Byte;          { 0=weak, 1=secondary, 2=strong }
    PhraseId: Integer;
    SectionRole: String;   { e.g. 'verse', 'chorus', 'bridge', 'outro' }
    ChordLabel: String;
    IsLegato: Boolean;
    IsBend: Boolean;
  end;
  TVocalScoreEvents = array of TVocalScoreEvent;

  TVocalScoreMetadata = record
    SampleRate: Integer;
    TempoBpm: Double;
    KeyRootPc: Integer;
    KeyMode: String;
    TimeSignature: String;
    TotalBars: Integer;
    DurationMs: Int64;
    VocalMode: TVocalSeparationMode;
    MonoFallback: Boolean;
    VocalPresence01: Double;
    GuideInstrument: String;
    DonorSummary: String;
  end;

function DefaultVocalScoreMetadata: TVocalScoreMetadata;
function MidiPitchToNoteName(const APitch: Integer): String;
function PitchClassToName(const APc: Integer): String;
function DescribeChordLabel(const ATones: TChordTones): String;
function VocalStressToString(const AStress: Byte): String;

{ Serializes canonical solved Vocal Track events + metadata into compact
  vocal-score.json for Stage, Guided Inpaint, 3D Voxel Graph, and MCP export. }
function EncodeVocalScoreJSON(const AEvents: TVocalScoreEvents;
  const AMeta: TVocalScoreMetadata): TJSONObject;
function DecodeVocalScoreJSON(const AObj: TJSONObject;
  out AEvents: TVocalScoreEvents; out AMeta: TVocalScoreMetadata): Boolean;

{ Builds the token-efficient LLM Syllable-Slot Blueprint (pythian.vocal.blueprint.v1)
  grouped into lyric-ready phrases with exact syllable counts, stress patterns,
  pitch/timing slots, harmonic context, and breath gaps. }
function BuildVocalBlueprintJSON(const AEvents: TVocalScoreEvents;
  const AMeta: TVocalScoreMetadata;
  const AIncludeChords: Boolean = True): TJSONObject;

{ Exports a valid Standard MIDI File (.mid, Format 0, 480 PPQ, Channel 0)
  containing the exact tempo map and monophonic Vocal melody notes. }
function ExportVocalBlueprintMidiBytes(const AEvents: TVocalScoreEvents;
  const AMeta: TVocalScoreMetadata): TMidiBytes;

implementation

uses
  SysUtils,
  Math,
  pythian.time,
  pythian.music,
  pythian.midi.export;

const
  CNoteNames: array[0..11] of String = (
    'C', 'C#', 'D', 'Eb', 'E', 'F', 'F#', 'G', 'Ab', 'A', 'Bb', 'B'
  );

function DefaultVocalScoreMetadata: TVocalScoreMetadata;
begin
  Result := Default(TVocalScoreMetadata);
  Result.SampleRate := 48000;
  Result.TempoBpm := 120.0;
  Result.KeyRootPc := 0;
  Result.KeyMode := 'major';
  Result.TimeSignature := '4/4';
  Result.TotalBars := 0;
  Result.DurationMs := 0;
  Result.VocalMode := vmSplit;
  Result.MonoFallback := False;
  Result.VocalPresence01 := 0.0;
  Result.GuideInstrument := 'vocal-guide-ooh';
  Result.DonorSummary := '';
end;

function PitchClassToName(const APc: Integer): String;
var
  LPc: Integer;
begin
  LPc := ((APc mod 12) + 12) mod 12;
  Result := CNoteNames[LPc];
end;

function MidiPitchToNoteName(const APitch: Integer): String;
var
  LP, LOct, LPc: Integer;
begin
  LP := Max(0, Min(127, APitch));
  LPc := LP mod 12;
  LOct := (LP div 12) - 1;
  Result := CNoteNames[LPc] + IntToStr(LOct);
end;

function DescribeChordLabel(const ATones: TChordTones): String;
var
  I, LRootPc, LPc, LDiff: Integer;
  LHasMin3, LHasMaj3, LHasP5, LHasMin7, LHasMaj7, LHasSus2, LHasSus4: Boolean;
begin
  if Length(ATones) = 0 then Exit('N.C.');
  LRootPc := ((ATones[0].Pitch mod 12) + 12) mod 12;
  LHasMin3 := False;
  LHasMaj3 := False;
  LHasP5 := False;
  LHasMin7 := False;
  LHasMaj7 := False;
  LHasSus2 := False;
  LHasSus4 := False;
  for I := 0 to High(ATones) do
  begin
    LPc := ((ATones[I].Pitch mod 12) + 12) mod 12;
    LDiff := (LPc - LRootPc + 12) mod 12;
    case LDiff of
      2: LHasSus2 := True;
      3: LHasMin3 := True;
      4: LHasMaj3 := True;
      5: LHasSus4 := True;
      7: LHasP5 := True;
      10: LHasMin7 := True;
      11: LHasMaj7 := True;
    end;
  end;
  Result := PitchClassToName(LRootPc);
  if LHasMin3 then
  begin
    Result := Result + 'm';
    if LHasMin7 then Result := Result + '7';
  end
  else if LHasMaj3 then
  begin
    if LHasMaj7 then Result := Result + 'maj7'
    else if LHasMin7 then Result := Result + '7';
  end
  else if LHasP5 then
  begin
    if LHasSus4 then Result := Result + 'sus4'
    else if LHasSus2 then Result := Result + 'sus2'
    else Result := Result + '5';
  end;
end;

function VocalStressToString(const AStress: Byte): String;
begin
  case AStress of
    2: Result := 'strong';
    1: Result := 'secondary';
  else
    Result := 'weak';
  end;
end;

function EncodeVocalScoreJSON(const AEvents: TVocalScoreEvents;
  const AMeta: TVocalScoreMetadata): TJSONObject;
var
  LArr: TJSONArray;
  LRow: TJSONObject;
  I: Integer;
begin
  Result := TJSONObject.Create;
  Result.Add('format', VocalScoreFormat);
  Result.Add('sample_rate', Max(8000, AMeta.SampleRate));
  Result.Add('tempo_bpm', Round(Max(40.0, Min(240.0, AMeta.TempoBpm)) * 100.0) / 100.0);
  Result.Add('key_root_pc', ((AMeta.KeyRootPc mod 12) + 12) mod 12);
  Result.Add('key_mode', AMeta.KeyMode);
  if AMeta.TimeSignature <> '' then
    Result.Add('time_signature', AMeta.TimeSignature)
  else
    Result.Add('time_signature', '4/4');
  Result.Add('total_bars', Max(0, AMeta.TotalBars));
  Result.Add('duration_ms', Max(Int64(0), AMeta.DurationMs));
  Result.Add('vocal_mode', VocalModeToString(AMeta.VocalMode));
  Result.Add('mono_fallback', AMeta.MonoFallback);
  Result.Add('vocal_presence', Round(Max(0.0, Min(1.0, AMeta.VocalPresence01)) * 10000.0) / 10000.0);
  Result.Add('guide_instrument', AMeta.GuideInstrument);
  if AMeta.DonorSummary <> '' then
    Result.Add('donor_summary', AMeta.DonorSummary);
  LArr := TJSONArray.Create;
  for I := 0 to High(AEvents) do
  begin
    LRow := TJSONObject.Create;
    LRow.Add('start_frame', AEvents[I].StartFrame);
    LRow.Add('duration_frames', AEvents[I].DurationFrames);
    LRow.Add('bar', AEvents[I].BarIndex);
    LRow.Add('beat', Round(AEvents[I].BeatInBar * 1000.0) / 1000.0);
    LRow.Add('midi', AEvents[I].MidiPitch);
    LRow.Add('velocity', AEvents[I].Velocity);
    LRow.Add('stress', AEvents[I].Stress);
    LRow.Add('phrase_id', AEvents[I].PhraseId);
    if AEvents[I].SectionRole <> '' then
      LRow.Add('section_role', AEvents[I].SectionRole);
    if AEvents[I].ChordLabel <> '' then
      LRow.Add('chord', AEvents[I].ChordLabel);
    if AEvents[I].IsLegato then LRow.Add('legato', True);
    if AEvents[I].IsBend then LRow.Add('bend', True);
    LArr.Add(LRow);
  end;
  Result.Add('events', LArr);
end;

function DecodeVocalScoreJSON(const AObj: TJSONObject;
  out AEvents: TVocalScoreEvents; out AMeta: TVocalScoreMetadata): Boolean;
var
  LArr: TJSONArray;
  LRow: TJSONObject;
  I: Integer;
begin
  Result := False;
  AEvents := nil;
  AMeta := DefaultVocalScoreMetadata;
  if AObj = nil then Exit;
  AMeta.SampleRate := Max(8000, AObj.Get('sample_rate', 48000));
  AMeta.TempoBpm := Max(40.0, Min(240.0, AObj.Get('tempo_bpm', 120.0)));
  AMeta.KeyRootPc := ((AObj.Get('key_root_pc', 0) mod 12) + 12) mod 12;
  AMeta.KeyMode := AObj.Get('key_mode', 'major');
  AMeta.TimeSignature := AObj.Get('time_signature', '4/4');
  AMeta.TotalBars := Max(0, AObj.Get('total_bars', 0));
  AMeta.DurationMs := Max(Int64(0), AObj.Get('duration_ms', Int64(0)));
  AMeta.VocalMode := StringToVocalMode(AObj.Get('vocal_mode', 'split'));
  AMeta.MonoFallback := AObj.Get('mono_fallback', False);
  AMeta.VocalPresence01 := Max(0.0, Min(1.0, AObj.Get('vocal_presence', 0.0)));
  AMeta.GuideInstrument := AObj.Get('guide_instrument', 'vocal-guide-ooh');
  AMeta.DonorSummary := AObj.Get('donor_summary', '');
  if (AObj.Find('events') <> nil) and (AObj.Find('events').JSONType = jtArray) then
  begin
    LArr := AObj.Arrays['events'];
    SetLength(AEvents, LArr.Count);
    for I := 0 to LArr.Count - 1 do
    begin
      AEvents[I] := Default(TVocalScoreEvent);
      if LArr[I].JSONType <> jtObject then Continue;
      LRow := LArr.Objects[I];
      AEvents[I].StartFrame := Max(Int64(0), LRow.Get('start_frame', Int64(0)));
      AEvents[I].DurationFrames := Max(Int64(1), LRow.Get('duration_frames', Int64(1)));
      AEvents[I].BarIndex := Max(0, LRow.Get('bar', 0));
      AEvents[I].BeatInBar := Max(0.0, LRow.Get('beat', 0.0));
      AEvents[I].MidiPitch := Max(0, Min(127, LRow.Get('midi', 60)));
      AEvents[I].Velocity := Max(1, Min(127, LRow.Get('velocity', 84)));
      AEvents[I].Stress := Byte(Max(0, Min(2, LRow.Get('stress', 0))));
      AEvents[I].PhraseId := Max(0, LRow.Get('phrase_id', 0));
      AEvents[I].SectionRole := LRow.Get('section_role', 'verse');
      AEvents[I].ChordLabel := LRow.Get('chord', '');
      AEvents[I].IsLegato := LRow.Get('legato', False);
      AEvents[I].IsBend := LRow.Get('bend', False);
    end;
  end;
  Result := True;
end;

function BuildVocalBlueprintJSON(const AEvents: TVocalScoreEvents;
  const AMeta: TVocalScoreMetadata;
  const AIncludeChords: Boolean): TJSONObject;
var
  LPhrasesArr, LSlotsArr, LChordsArr: TJSONArray;
  LPhrObj, LSlotObj: TJSONObject;
  I, LStartIdx, LEndIdx, LCurPhraseId, J, LPhrCount: Integer;
  LSr: Double;
  LStartMs, LEndMs, LNextStartMs, LBreathMs, LOnsetMs, LDurMs: Int64;
  LStressPat, LLastChord, LSecRole: String;
  LMinPitch, LMaxPitch: Integer;
begin
  LSr := Max(8000, AMeta.SampleRate);
  Result := TJSONObject.Create;
  Result.Add('format', VocalBlueprintFormat);
  Result.Add('tempo_bpm', Round(Max(40.0, Min(240.0, AMeta.TempoBpm)) * 100.0) / 100.0);
  Result.Add('key', PitchClassToName(AMeta.KeyRootPc) + ' ' + AMeta.KeyMode);
  if AMeta.TimeSignature <> '' then
    Result.Add('time_signature', AMeta.TimeSignature)
  else
    Result.Add('time_signature', '4/4');
  Result.Add('total_bars', AMeta.TotalBars);
  Result.Add('duration_ms', AMeta.DurationMs);
  Result.Add('vocal_mode', VocalModeToString(AMeta.VocalMode));
  Result.Add('mono_fallback', AMeta.MonoFallback);
  Result.Add('vocal_presence', Round(Max(0.0, Min(1.0, AMeta.VocalPresence01)) * 1000.0) / 1000.0);
  Result.Add('guide_instrument', AMeta.GuideInstrument);
  Result.Add('total_syllables', Length(AEvents));

  LMinPitch := 127;
  LMaxPitch := 0;
  for I := 0 to High(AEvents) do
  begin
    if AEvents[I].MidiPitch < LMinPitch then LMinPitch := AEvents[I].MidiPitch;
    if AEvents[I].MidiPitch > LMaxPitch then LMaxPitch := AEvents[I].MidiPitch;
  end;
  if Length(AEvents) > 0 then
    Result.Add('vocal_range', MidiPitchToNoteName(LMinPitch) + '..' + MidiPitchToNoteName(LMaxPitch))
  else
    Result.Add('vocal_range', 'none');

  LPhrasesArr := TJSONArray.Create;
  LPhrCount := 0;
  I := 0;
  while I < Length(AEvents) do
  begin
    LCurPhraseId := AEvents[I].PhraseId;
    LStartIdx := I;
    LEndIdx := I;
    while (LEndIdx + 1 < Length(AEvents)) and (AEvents[LEndIdx + 1].PhraseId = LCurPhraseId) do
      Inc(LEndIdx);

    LStartMs := Round((AEvents[LStartIdx].StartFrame * 1000.0) / LSr);
    LEndMs := Round(((AEvents[LEndIdx].StartFrame + AEvents[LEndIdx].DurationFrames) * 1000.0) / LSr);
    if LEndIdx + 1 < Length(AEvents) then
    begin
      LNextStartMs := Round((AEvents[LEndIdx + 1].StartFrame * 1000.0) / LSr);
      LBreathMs := Max(Int64(0), LNextStartMs - LEndMs);
    end
    else
      LBreathMs := Max(Int64(0), AMeta.DurationMs - LEndMs);

    LSecRole := AEvents[LStartIdx].SectionRole;
    if LSecRole = '' then LSecRole := 'verse';

    LPhrObj := TJSONObject.Create;
    LPhrObj.Add('phrase_id', LPhrCount);
    LPhrObj.Add('section_role', LSecRole);
    LPhrObj.Add('start_bar', AEvents[LStartIdx].BarIndex + 1);
    LPhrObj.Add('end_bar', AEvents[LEndIdx].BarIndex + 1);
    LPhrObj.Add('start_ms', LStartMs);
    LPhrObj.Add('end_ms', LEndMs);
    LPhrObj.Add('breath_gap_after_ms', LBreathMs);
    LPhrObj.Add('syllable_count', LEndIdx - LStartIdx + 1);

    LStressPat := '';
    LLastChord := '';
    if AIncludeChords then
      LChordsArr := TJSONArray.Create
    else
      LChordsArr := nil;
    LSlotsArr := TJSONArray.Create;

    for J := LStartIdx to LEndIdx do
    begin
      if LStressPat <> '' then LStressPat := LStressPat + '-';
      case AEvents[J].Stress of
        2: LStressPat := LStressPat + 'S';
        1: LStressPat := LStressPat + 's';
      else
        LStressPat := LStressPat + 'w';
      end;
      if AIncludeChords and (AEvents[J].ChordLabel <> '') and (AEvents[J].ChordLabel <> LLastChord) then
      begin
        LChordsArr.Add(AEvents[J].ChordLabel);
        LLastChord := AEvents[J].ChordLabel;
      end;
      LOnsetMs := Round((AEvents[J].StartFrame * 1000.0) / LSr);
      LDurMs := Max(Int64(25), Round((AEvents[J].DurationFrames * 1000.0) / LSr));
      LSlotObj := TJSONObject.Create;
      LSlotObj.Add('bar', AEvents[J].BarIndex + 1);
      LSlotObj.Add('beat', Round((AEvents[J].BeatInBar + 1.0) * 100.0) / 100.0);
      LSlotObj.Add('onset_ms', LOnsetMs);
      LSlotObj.Add('duration_ms', LDurMs);
      LSlotObj.Add('midi', AEvents[J].MidiPitch);
      LSlotObj.Add('note', MidiPitchToNoteName(AEvents[J].MidiPitch));
      LSlotObj.Add('vel', AEvents[J].Velocity);
      LSlotObj.Add('stress', VocalStressToString(AEvents[J].Stress));
      if AEvents[J].IsLegato then LSlotObj.Add('legato', True);
      if AEvents[J].IsBend then LSlotObj.Add('bend', True);
      LSlotsArr.Add(LSlotObj);
    end;

    LPhrObj.Add('stress_pattern', LStressPat);
    if AIncludeChords then
      LPhrObj.Add('chord_context', LChordsArr);
    LPhrObj.Add('slots', LSlotsArr);
    LPhrasesArr.Add(LPhrObj);
    Inc(LPhrCount);
    I := LEndIdx + 1;
  end;
  Result.Add('total_phrases', LPhrCount);
  Result.Add('phrases', LPhrasesArr);
end;

function ExportVocalBlueprintMidiBytes(const AEvents: TVocalScoreEvents;
  const AMeta: TVocalScoreMetadata): TMidiBytes;
const
  CPpq = 480;
var
  LTempoUs: Integer;
  LSr, LTicksPerFrame: Double;
  LGates: TNoteGates;
  LSeq: TNoteSequence;
  I, LStartTick, LEndTick, LMaxTick: Integer;
begin
  LSr := Max(8000, AMeta.SampleRate);
  LTempoUs := Round(60000000.0 / Max(40.0, Min(240.0, AMeta.TempoBpm)));
  LTicksPerFrame := (Double(CPpq) * 1000000.0) / (Double(LTempoUs) * LSr);
  LMaxTick := Max(CPpq * 4, Round(Double(Max(Int64(1), AMeta.DurationMs)) * Double(CPpq) * 1000.0 / Double(LTempoUs)));

  SetLength(LGates, Length(AEvents));
  for I := 0 to High(AEvents) do
  begin
    LStartTick := Max(0, Round(AEvents[I].StartFrame * LTicksPerFrame));
    LEndTick := Max(LStartTick + 30, Round((AEvents[I].StartFrame + AEvents[I].DurationFrames) * LTicksPerFrame));
    if (I > 0) and (LStartTick < LGates[I - 1].EndTick) then
    begin
      if LStartTick > LGates[I - 1].StartTick then
        LGates[I - 1].EndTick := LStartTick
      else
      begin
        LStartTick := LGates[I - 1].EndTick;
        if LEndTick <= LStartTick then LEndTick := LStartTick + 30;
      end;
    end;
    LGates[I].StartTick := LStartTick;
    LGates[I].EndTick := LEndTick;
    LGates[I].Pitch := Max(0, Min(127, AEvents[I].MidiPitch));
    LGates[I].Velocity := Max(1, Min(127, AEvents[I].Velocity));
    LGates[I].Track := 0;
    LGates[I].Voice := 0;
    LGates[I].Channel := 0;
    if LEndTick > LMaxTick then LMaxTick := LEndTick;
  end;

  LSeq := TNoteSequence.Create(CPpq, LMaxTick + CPpq,
    [MakeTempoChange(0, LTempoUs)], LGates);
  try
    Result := EncodeMidiNotes(LSeq, [0]);
  finally
    LSeq.Free;
  end;
end;

end.
