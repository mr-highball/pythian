(*
Copyright (c) 2026 mr-highball
SPDX-License-Identifier: LicenseRef-Pythian-NC-1.0
Pythian - noncommercial research and use with attribution.
Commercial use requires written permission. See LICENSE and NOTICE.md.
*)
unit pythian.studio.canvas;

{$mode delphi}
{$H+}

interface

uses
  JS,
  Web,
  pythian.audio,
  pythian.wfc.lattice.music;

type
  TRoleBoolArray = array[0..3] of Boolean;

const
  PianoRollLeftMargin = 54;
  PianoRollChordHeight = 28;
  PianoRollDrumHeight = 56;
  PianoRollMinMidi = 36; // C2
  PianoRollMaxMidi = 84; // C6

function JobRollCells(const AScore: TJSObject): TJSArray;
function JobRollAttacks(const AScore: TJSObject; const APart: Integer): TJSArray;
function JobAttackMap(const AScore: TJSObject): String;
function JobRollTapRow(const AHeight: Integer; const AY: Double): Double;
function JobRollSeconds(const AScore: TJSObject): Double;
function JobBarSeconds(const AScore: TJSObject; const ABar: Integer): Double;
function JobPhraseEndSeconds(const AScore: TJSObject; const AFirst, ALast: Integer): Double;
function JobReplySeconds(const AScore: TJSObject; const AFirst, ALast, AStep: Integer): Double;
function JobCymbalCues(const AScore: TJSObject; const ANote: Integer): TJSArray;
function JobMotifCues(const AScore: TJSObject; const APhrases: TJSArray): TJSArray;
function MidiNoteName(const AMidi: Integer): String;

procedure DrawPianoRoll(const ACanvas: TJSHTMLCanvasElement;
  const ASolved: TLatticeSolveResult;
  const AMuted: TRoleBoolArray; const ASoloRole: Integer;
  const APlayheadFrac: Double; const APlaying: Boolean;
  const ASelectedEventIdx: Integer);

procedure DrawJobPianoRoll(const ACanvas: TJSHTMLCanvasElement;
  const AScoreObj: TJSObject; const APlayheadFrac: Double;
  const AActivePart: Integer; const ASelection: TJSObject);

function HitTestPianoRoll(const ACanvas: TJSHTMLCanvasElement;
  const ASolved: TLatticeSolveResult; const AClientX, AClientY: Double): Integer;

procedure DrawOscilloscope(const ACanvas: TJSHTMLCanvasElement;
  const ASamples: TAudioSamples; const AActive: Boolean);

procedure DrawAdsrCurve(const ACanvas: TJSHTMLCanvasElement;
  const AAttackMs, ADecayMs, ASustainPct, AReleaseMs: Double);

implementation

uses
  SysUtils,
  Math,
  pythian.percussion;

const
  CNoteNames: array[0..11] of String = (
    'C', 'C#', 'D', 'Eb', 'E', 'F', 'F#', 'G', 'Ab', 'A', 'Bb', 'B'
  );

function JobRollCells(const AScore: TJSObject): TJSArray;
begin
  Result := nil;
  if AScore = nil then Exit;
  if isArray(AScore['performed']) and (TJSArray(AScore['performed']).length > 0) then
    Result := TJSArray(AScore['performed'])
  else if isArray(AScore['cells']) then
    Result := TJSArray(AScore['cells']);
end;

function JobBarSeconds(const AScore: TJSObject; const ABar: Integer): Double;
var
  B: TJSArray;
begin
  Result := -1;
  if (AScore = nil) or not isArray(AScore['bar_frames']) or
     not isNumber(AScore['sample_rate']) or (Double(AScore['sample_rate']) <= 0) then Exit;
  B := TJSArray(AScore['bar_frames']);
  { The last boundary ends the music. It is not another bar. }
  if (ABar < 0) or (ABar + 1 >= B.length) or not isNumber(B[ABar]) or
     not isNumber(B[ABar + 1]) or (Double(B[ABar + 1]) <= Double(B[ABar])) then Exit;
  Result := Double(B[ABar]) / Double(AScore['sample_rate']);
end;

function JobPhraseEndSeconds(const AScore: TJSObject; const AFirst, ALast: Integer): Double;
var
  I: Integer;
begin
  Result := -1;
  if (ALast < AFirst) or (JobBarSeconds(AScore, ALast) < 0) then Exit;
  for I := AFirst to ALast - 1 do
    if JobBarSeconds(AScore, I) < 0 then Exit;
  { ALast is inclusive. Use its closing boundary even for the last bar
    of a take, where the audio file continues into the instrument tails. }
  Result := Double(TJSArray(AScore['bar_frames'])[ALast + 1]) / Double(AScore['sample_rate']);
end;

function JobReplySeconds(const AScore: TJSObject; const AFirst, ALast, AStep: Integer): Double;
var
  LBar, LBefore, LCount, LTotal: Integer;
  LStart, LStop: Double;
begin
  Result := -1;
  if (AStep < 0) or (AStep > 15) or (AFirst < 0) or (AFirst + AStep div 8 > ALast) or
     (JobPhraseEndSeconds(AScore, AFirst, ALast) < 0) then Exit;
  { Include one eighth of context without crossing the phrase boundary.
    Use the preceding bar's tempo for a reply on the second downbeat. }
  LBefore := Max(0, AStep - 1);
  LBar := AFirst + LBefore div 8;
  LCount := 8;
  if isNumber(AScore['total_cells']) then
  begin
    LTotal := Trunc(Double(AScore['total_cells']));
    if AFirst * 8 + AStep >= LTotal then Exit;
    LCount := Min(8, LTotal - LBar * 8);
  end;
  LStart := JobBarSeconds(AScore, LBar);
  LStop := JobPhraseEndSeconds(AScore, LBar, LBar);
  Result := LStart + (LStop - LStart) * (LBefore mod 8) / LCount;
end;

function AttackOffset(const AItem: TJSObject): Double;
begin
  Result := 0;
  if isNumber(AItem['attack_offset_frames']) then
    Result := Max(0.0, Double(AItem['attack_offset_frames']));
end;

function JobCymbalCues(const AScore: TJSObject; const ANote: Integer): TJSArray;
var
  Events, Hits: TJSArray;
  Cell, Hit: TJSObject;
  I, J: Integer;
  Frame, Rate: Double;
begin
  Result := TJSArray.new;
  if (AScore = nil) or not isArray(AScore['performed']) or
     not isNumber(AScore['sample_rate']) then Exit;
  Rate := Double(AScore['sample_rate']);
  if Rate <= 0 then Exit;
  Events := TJSArray(AScore['performed']);
  for I := 0 to Events.length - 1 do
  begin
    if not isObject(Events[I]) then Continue;
    Cell := TJSObject(Events[I]);
    if not isNumber(Cell['start_frame']) or not isArray(Cell['drums']) then Continue;
    Frame := Double(Cell['start_frame']);
    if Frame < 0 then Continue;
    Hits := TJSArray(Cell['drums']);
    for J := 0 to Hits.length - 1 do
    begin
      if not isObject(Hits[J]) then Continue;
      Hit := TJSObject(Hits[J]);
      if (Hit['drum'] = 2) and (Hit['midi'] = ANote) then
        Result.push(Max(0.0, (Frame + AttackOffset(Hit)) / Rate - 0.15));
    end;
  end;
end;

function JobMotifCues(const AScore: TJSObject; const APhrases: TJSArray): TJSArray;
var
  LCells, LBars, LNotes: TJSArray;
  LLastUse, LFirstBar, P, C, N: TJSObject;
  I, J, K, LFirst, LLast: Integer;
  LSlot: String;
  function HasLeadAttack: Boolean;
  var
    LFrame: Double;
  begin
    Result := False;
    while J < LCells.length do
    begin
      C := TJSObject(LCells[J]);
      if not isNumber(C['start_frame']) then Exit;
      LFrame := Double(C['start_frame']);
      if LFrame >= Double(LBars[LLast + 1]) then Exit;
      Inc(J);
      if (LFrame < Double(LBars[LFirst])) or not isArray(C['notes']) then Continue;
      LNotes := TJSArray(C['notes']);
      for K := 0 to LNotes.length - 1 do
      begin
        N := TJSObject(LNotes[K]);
        if (N['role'] = 2) and (N['attack'] = True) then Exit(True);
      end;
    end;
  end;
begin
  Result := TJSArray.new;
  for I := 0 to APhrases.length - 1 do Result.push(-1);
  if (AScore = nil) or not isArray(AScore['performed']) then Exit;
  LCells := TJSArray(AScore['performed']);
  LBars := TJSArray(AScore['bar_frames']);
  LFirstBar := TJSObject.new;
  LLastUse := TJSObject.new;
  J := 0;
  { Only learned roles play the assigned motif. Walk the performed preview
    once in score order. The last occurrence links back to the first. }
  for I := 0 to APhrases.length - 1 do
  begin
    P := TJSObject(APhrases[I]);
    if ((P['role'] <> 'phr_learned_motif') and (P['role'] <> 'phr_learned_var')) or
       (P['plays_hook'] = True) or not isNumber(P['motif_slot']) or
       (Double(P['motif_slot']) < 0) or not isNumber(P['start_bar']) or
       not isNumber(P['end_bar']) then Continue;
    LFirst := Integer(P['start_bar']);
    LLast := Integer(P['end_bar']);
    if (JobPhraseEndSeconds(AScore, LFirst, LLast) < 0) or not HasLeadAttack then Continue;
    LSlot := IntToStr(Integer(P['motif_slot']));
    if isNumber(LLastUse[LSlot]) then
    begin
      Result[Integer(LLastUse[LSlot])] := LFirst;
      Result[I] := LFirstBar[LSlot];
    end
    else LFirstBar[LSlot] := LFirst;
    LLastUse[LSlot] := I;
  end;
end;

function JobRollSeconds(const AScore: TJSObject): Double;
var
  C: TJSArray;
  Last: TJSObject;
begin
  Result := 0;
  if JobBarSeconds(AScore, 0) < 0 then Exit;
  C := JobRollCells(AScore);
  if (C = nil) or (C.length = 0) then Exit;
  Last := TJSObject(C[C.length - 1]);
  if isNumber(Last['start_frame']) and isNumber(Last['frame_count']) then
    Result := (Double(Last['start_frame']) + Double(Last['frame_count'])) /
      Double(AScore['sample_rate']);
end;

function JobRollAttacks(const AScore: TJSObject; const APart: Integer): TJSArray;
const
  Lanes: array[0..5] of String = ('Bass', 'Chords', 'Lead', 'Kick', 'Snare lane', 'Top lane');
var
  Cells: TJSArray;
  Cell: TJSObject;
  I: Integer;
  Rate, Start: Double;

  procedure Append(const Items: TJSArray; const Drums: Boolean);
  var
    J, K, Role, Pitch, Velocity, Percent: Integer;
    Item, Entry: TJSObject;
    At: Double;
    LabelText: String;
  begin
    for J := 0 to Items.length - 1 do
    begin
      if not isObject(Items[J]) then Continue;
      Item := TJSObject(Items[J]);
      if not isNumber(Item['velocity_percent']) or not isNumber(Item['vel']) or
         not isNumber(Item['midi']) then Continue;
      if Drums then
      begin
        if not isNumber(Item['drum']) then Continue;
        Role := 3 + Trunc(Double(Item['drum']));
      end
      else
      begin
        if not isBoolean(Item['attack']) or not Boolean(Item['attack']) or
           not isNumber(Item['role']) then Continue;
        Role := Trunc(Double(Item['role']));
      end;
      if (Role < 0) or (Role > 5) or ((APart < 6) and (APart <> Role)) then Continue;
      Pitch := Trunc(Double(Item['midi']));
      Velocity := Trunc(Double(Item['vel']));
      Percent := Trunc(Double(Item['velocity_percent']));
      if (Percent < 1) or (Percent > 200) or (Velocity < 1) or (Velocity > 127) then Continue;
      At := (Start + AttackOffset(Item)) / Rate;
      if Drums then LabelText := 'Key ' + IntToStr(Pitch)
      else LabelText := MidiNoteName(Pitch);
      Entry := TJSObject.new;
      Entry['sec'] := At;
      Entry['role'] := Role;
      Entry['level'] := Min(1.0, Velocity * Percent / 12700.0);
      if Drums then Entry['row'] := PianoRollMaxMidi - PianoRollMinMidi + 1 + 5 - Role
      else Entry['row'] := PianoRollMaxMidi - Max(PianoRollMinMidi, Min(PianoRollMaxMidi, Pitch));
      Entry['label'] := Lanes[Role] + ' · ' + LabelText + ' · ' +
        FormatFloat('0.000', At) + ' s';
      Entry['strength'] := 'Velocity ' + IntToStr(Velocity) + ' × ' + IntToStr(Percent) + '%';
      { A strum can run in either direction. Keep equal onsets stable. }
      K := Result.length;
      while (K > 0) and (Double(TJSObject(Result[K - 1])['sec']) > At) do
      begin
        Result[K] := Result[K - 1];
        Dec(K);
      end;
      Result[K] := Entry;
    end;
  end;

begin
  Result := TJSArray.new;
  if (AScore = nil) or not isArray(AScore['performed']) or (JobRollSeconds(AScore) <= 0) then Exit;
  Cells := TJSArray(AScore['performed']);
  Rate := Double(AScore['sample_rate']);
  for I := 0 to Cells.length - 1 do
  begin
    if not isObject(Cells[I]) then Continue;
    Cell := TJSObject(Cells[I]);
    if not isNumber(Cell['start_frame']) then Continue;
    Start := Double(Cell['start_frame']);
    if Start < 0 then Continue;
    if isArray(Cell['notes']) then Append(TJSArray(Cell['notes']), False);
    if isArray(Cell['drums']) then Append(TJSArray(Cell['drums']), True);
  end;
end;

function JobAttackMap(const AScore: TJSObject): String;
const
  Columns = 512;
  RowHeight = 40;
var
  Levels: array[0..5, 0..Columns-1] of Integer;
  Events: TJSArray;
  Entry: TJSObject;
  I, X, Y, Role, H: Integer;
  Span, At: Double;
  Path: String;
begin
  Result := '';
  Span := JobRollSeconds(AScore);
  if Span <= 0 then Exit;
  Events := JobRollAttacks(AScore, 6);
  if Events.length = 0 then Exit;
  { Keep the strongest onset in each display column. The plot is a velocity
    overview of the performed score, never a synthetic amplitude waveform. }
  for Role := 0 to 5 do
    for X := 0 to Columns - 1 do Levels[Role, X] := 0;
  for I := 0 to Events.length - 1 do
  begin
    Entry := TJSObject(Events[I]);
    At := Double(Entry['sec']);
    if (At < 0) or (At >= Span) then Continue;
    Role := Integer(Entry['role']);
    X := Trunc(At * Columns / Span);
    H := Max(2, Round(17 * Double(Entry['level'])));
    Levels[Role, X] := Max(H, Levels[Role, X]);
  end;
  for Role := 0 to 5 do
  begin
    Y := Role * RowHeight + RowHeight div 2;
    Path := '';
    for X := 0 to Columns - 1 do
    begin
      H := Levels[Role, X];
      if H > 0 then
        Path := Path + 'M' + IntToStr(2 * X + 1) + ' ' + IntToStr(Y - H) + 'v' + IntToStr(2 * H);
    end;
    Result := Result + '<g class="lane-' + IntToStr(Role) + '"><path opacity=".19" d="M0 ' +
      IntToStr(Y) + 'h1024"/><path stroke-width="1.7" d="' + Path + '"/></g>';
  end;
  Result := '<svg viewBox="0 0 1024 240" preserveAspectRatio="none" aria-hidden="true" ' +
    'fill="none" stroke="currentColor" stroke-linecap="round">' + Result + '</svg>';
end;

function JobPitchHeight(const AHeight: Integer): Integer;
begin
  Result := AHeight - 20 - PianoRollDrumHeight - 4;
end;

function JobRollTapRow(const AHeight: Integer; const AY: Double): Double;
const
  Rows = PianoRollMaxMidi - PianoRollMinMidi + 1;
var
  H: Double;
begin
  Result := -1;
  H := JobPitchHeight(AHeight);
  if (H <= 0) or (AY < 20) then Exit;
  if AY < 20 + H then Result := Max(0.0, (AY - 20) * Rows / H - 0.5)
  else Result := Rows + Max(0, Min(2, Floor((AY - 20 - H - 6) / 16)));
end;

function MidiNoteName(const AMidi: Integer): String;
var
  LOct, LPc: Integer;
begin
  if (AMidi < 0) or (AMidi > 127) then Exit('—');
  LPc := AMidi mod 12;
  LOct := (AMidi div 12) - 1;
  Result := CNoteNames[LPc] + IntToStr(LOct);
end;

function DrumShortLabel(const AKind: TPercussionKind): String;
begin
  case AKind of
    pkKick: Result := 'KCK';
    pkSnare: Result := 'SNR';
    pkClosedHat: Result := 'CHH';
    pkOpenHat: Result := 'OHH';
    pkClap: Result := 'CLP';
    pkTom: Result := 'TOM';
    pkRim: Result := 'RIM';
    pkRide: Result := 'RDE';
    pkCowbell: Result := 'CBL';
  else
    Result := 'DRM';
  end;
end;

function RoleIsAudible(const ARole: Integer; const AMuted: TRoleBoolArray;
  const ASoloRole: Integer): Boolean;
begin
  if (ARole < 0) or (ARole > 3) then Exit(False);
  if ASoloRole >= 0 then Exit(ARole = ASoloRole);
  Result := not AMuted[ARole];
end;

function RoleColor(const ARole: Integer): String;
begin
  case ARole of
    0: Result := '#fb7185';
    1: Result := '#a78bfa';
    2: Result := '#22d3ee';
    3: Result := '#fbbf24';
  else
    Result := '#94a3b8';
  end;
end;

procedure DrawPianoRoll(const ACanvas: TJSHTMLCanvasElement;
  const ASolved: TLatticeSolveResult;
  const AMuted: TRoleBoolArray; const ASoloRole: Integer;
  const APlayheadFrac: Double; const APlaying: Boolean;
  const ASelectedEventIdx: Integer);
var
  Ctx: TJSCanvasRenderingContext2D;
  W, H, LGridW, LPitchH, LSteps, I, LMidi, LRow: Integer;
  LStepW, LX, LY, LNoteH, LBarW: Double;
  LEv: TLatticeNoteEvent;
  LChordX, LChordW: Double;
  LAudible: Boolean;
begin
  if ACanvas = nil then Exit;
  Ctx := TJSCanvasRenderingContext2D(ACanvas.getContext('2d'));
  W := ACanvas.width;
  H := ACanvas.height;
  LSteps := Max(1, ASolved.Steps);
  LGridW := W - PianoRollLeftMargin - 8;
  LPitchH := H - PianoRollChordHeight - PianoRollDrumHeight - 4;
  LStepW := LGridW / LSteps;
  LNoteH := LPitchH / (PianoRollMaxMidi - PianoRollMinMidi + 1);

  // Background
  Ctx.fillStyle := '#070a10';
  Ctx.fillRect(0, 0, W, H);

  // Chord rail header background
  Ctx.fillStyle := '#0f1624';
  Ctx.fillRect(0, 0, W, PianoRollChordHeight);
  Ctx.strokeStyle := '#243049';
  Ctx.lineWidth := 1;
  Ctx.beginPath;
  Ctx.moveTo(0, PianoRollChordHeight);
  Ctx.lineTo(W, PianoRollChordHeight);
  Ctx.stroke;

  // Pitch lanes (subtle dark/black-key shading)
  for LMidi := PianoRollMinMidi to PianoRollMaxMidi do
  begin
    LY := PianoRollChordHeight + (PianoRollMaxMidi - LMidi) * LNoteH;
    if (LMidi mod 12) in [1, 3, 6, 8, 10] then
    begin
      Ctx.fillStyle := 'rgba(255,255,255,0.015)';
      Ctx.fillRect(PianoRollLeftMargin, LY, LGridW, LNoteH);
    end;
    if (LMidi mod 12) = 0 then
    begin
      Ctx.strokeStyle := 'rgba(148,163,184,0.16)';
      Ctx.beginPath;
      Ctx.moveTo(PianoRollLeftMargin, LY + LNoteH);
      Ctx.lineTo(W - 8, LY + LNoteH);
      Ctx.stroke;
      Ctx.fillStyle := '#64748b';
      Ctx.font := '10px ui-monospace, Consolas, monospace';
      Ctx.fillText(MidiNoteName(LMidi), 8, LY + LNoteH - 1);
    end;
  end;

  // Left gutter divider & drum lane divider
  Ctx.strokeStyle := '#253047';
  Ctx.beginPath;
  Ctx.moveTo(PianoRollLeftMargin, 0);
  Ctx.lineTo(PianoRollLeftMargin, H);
  Ctx.moveTo(0, PianoRollChordHeight + LPitchH + 2);
  Ctx.lineTo(W, PianoRollChordHeight + LPitchH + 2);
  Ctx.stroke;

  // Drum lane background & label
  Ctx.fillStyle := '#0b101b';
  Ctx.fillRect(PianoRollLeftMargin, PianoRollChordHeight + LPitchH + 2, LGridW, PianoRollDrumHeight);
  Ctx.fillStyle := '#fbbf24';
  Ctx.font := 'bold 10px ui-monospace, Consolas, monospace';
  Ctx.fillText('DRUMS', 8, PianoRollChordHeight + LPitchH + 34);
  Ctx.fillStyle := '#94a3b8';
  Ctx.fillText('CHORD', 8, 18);

  // Step vertical grid lines & chord pills
  for I := 0 to LSteps - 1 do
  begin
    LX := PianoRollLeftMargin + I * LStepW;
    if (I mod 4) = 0 then
      Ctx.strokeStyle := 'rgba(148,163,184,0.24)'
    else if (I mod 2) = 0 then
      Ctx.strokeStyle := 'rgba(148,163,184,0.12)'
    else
      Ctx.strokeStyle := 'rgba(148,163,184,0.05)';
    Ctx.beginPath;
    Ctx.moveTo(LX, PianoRollChordHeight);
    Ctx.lineTo(LX, H);
    Ctx.stroke;

    if (I < Length(ASolved.Chords)) and ((I mod 2) = 0) then
    begin
      LChordX := LX + 2;
      LChordW := LStepW * 2 - 4;
      Ctx.fillStyle := 'rgba(99,102,241,0.18)';
      Ctx.fillRect(LChordX, 4, Max(16, LChordW), PianoRollChordHeight - 8);
      Ctx.strokeStyle := 'rgba(129,140,248,0.45)';
      Ctx.strokeRect(LChordX, 4, Max(16, LChordW), PianoRollChordHeight - 8);
      Ctx.fillStyle := '#e0e7ff';
      Ctx.font := 'bold 11px ui-monospace, Consolas, monospace';
      Ctx.fillText(ASolved.Chords[I], LChordX + 6, 18);
    end;
  end;

  // Draw note & drum events
  for I := 0 to High(ASolved.Events) do
  begin
    LEv := ASolved.Events[I];
    LAudible := RoleIsAudible(LEv.Role, AMuted, ASoloRole);
    LX := PianoRollLeftMargin + LEv.Step * LStepW + 1;
    LBarW := Max(8, LEv.DurationSteps * LStepW - 3);
    if not LEv.IsDrum then
    begin
      LMidi := Max(PianoRollMinMidi, Min(PianoRollMaxMidi, LEv.MidiNote));
      LY := PianoRollChordHeight + (PianoRollMaxMidi - LMidi) * LNoteH;
      Ctx.globalAlpha := IfThen(LAudible, 0.55 + 0.45 * (LEv.Velocity / 127.0), 0.18);
      Ctx.fillStyle := RoleColor(LEv.Role);
      Ctx.fillRect(LX, LY, LBarW, Max(5.5, LNoteH * 1.15));
      if I = ASelectedEventIdx then
      begin
        Ctx.globalAlpha := 1.0;
        Ctx.strokeStyle := '#ffffff';
        Ctx.lineWidth := 2;
        Ctx.strokeRect(LX - 1, LY - 1, LBarW + 2, Max(5.5, LNoteH * 1.15) + 2);
        Ctx.lineWidth := 1;
      end;
      if LBarW >= 26 then
      begin
        Ctx.globalAlpha := IfThen(LAudible, 0.95, 0.35);
        Ctx.fillStyle := '#05080f';
        Ctx.font := 'bold 9px ui-monospace, Consolas, monospace';
        Ctx.fillText(MidiNoteName(LEv.MidiNote), LX + 3, LY + Max(5.5, LNoteH * 1.15) - 1);
      end;
    end
    else
    begin
      // Stack percussion hits into 3 clean sub-rows (kick/tom, snare/clap/rim, hats/ride)
      case LEv.DrumKind of
        pkKick, pkTom: LRow := 2;
        pkSnare, pkClap, pkRim: LRow := 1;
      else
        LRow := 0;
      end;
      LY := PianoRollChordHeight + LPitchH + 6 + LRow * 16;
      Ctx.globalAlpha := IfThen(LAudible, 0.65 + 0.35 * (LEv.Velocity / 127.0), 0.2);
      Ctx.fillStyle := '#fbbf24';
      Ctx.fillRect(LX, LY, Max(14, Min(LStepW - 3, 38)), 13);
      if I = ASelectedEventIdx then
      begin
        Ctx.globalAlpha := 1.0;
        Ctx.strokeStyle := '#ffffff';
        Ctx.lineWidth := 2;
        Ctx.strokeRect(LX - 1, LY - 1, Max(14, Min(LStepW - 3, 38)) + 2, 15);
        Ctx.lineWidth := 1;
      end;
      Ctx.globalAlpha := IfThen(LAudible, 0.98, 0.35);
      Ctx.fillStyle := '#111622';
      Ctx.font := 'bold 9px ui-monospace, Consolas, monospace';
      Ctx.fillText(DrumShortLabel(LEv.DrumKind), LX + 3, LY + 10);
    end;
  end;
  Ctx.globalAlpha := 1.0;

  // Playhead
  if APlaying or (APlayheadFrac > 0) then
  begin
    LX := PianoRollLeftMargin + Max(0.0, Min(1.0, APlayheadFrac)) * LGridW;
    Ctx.strokeStyle := '#22d3ee';
    Ctx.lineWidth := 2;
    Ctx.beginPath;
    Ctx.moveTo(LX, 0);
    Ctx.lineTo(LX, H);
    Ctx.stroke;
    Ctx.fillStyle := 'rgba(34,211,238,0.14)';
    Ctx.fillRect(LX - 4, 0, 8, H);
    Ctx.lineWidth := 1;
  end;
end;

function HitTestPianoRoll(const ACanvas: TJSHTMLCanvasElement;
  const ASolved: TLatticeSolveResult; const AClientX, AClientY: Double): Integer;
var
  LRect: TJSDOMRect;
  X, Y, LGridW, LPitchH, LStepW, LNoteH, LX, LY, LBarW, LBarH: Double;
  I, LSteps, LMidi, LRow: Integer;
  LEv: TLatticeNoteEvent;
begin
  Result := -1;
  if (ACanvas = nil) or (ASolved.Steps <= 0) then Exit;
  LRect := ACanvas.getBoundingClientRect;
  if (LRect.width <= 0) or (LRect.height <= 0) then Exit;
  X := (AClientX - LRect.left) * (ACanvas.width / LRect.width);
  Y := (AClientY - LRect.top) * (ACanvas.height / LRect.height);
  LSteps := ASolved.Steps;
  LGridW := ACanvas.width - PianoRollLeftMargin - 8;
  LPitchH := ACanvas.height - PianoRollChordHeight - PianoRollDrumHeight - 4;
  LStepW := LGridW / LSteps;
  LNoteH := LPitchH / (PianoRollMaxMidi - PianoRollMinMidi + 1);

  for I := High(ASolved.Events) downto 0 do
  begin
    LEv := ASolved.Events[I];
    LX := PianoRollLeftMargin + LEv.Step * LStepW;
    if not LEv.IsDrum then
    begin
      LMidi := Max(PianoRollMinMidi, Min(PianoRollMaxMidi, LEv.MidiNote));
      LY := PianoRollChordHeight + (PianoRollMaxMidi - LMidi) * LNoteH;
      LBarW := Max(10, LEv.DurationSteps * LStepW);
      LBarH := Max(8, LNoteH * 1.4);
      if (X >= LX - 2) and (X <= LX + LBarW + 2) and (Y >= LY - 3) and (Y <= LY + LBarH + 3) then
        Exit(I);
    end
    else
    begin
      case LEv.DrumKind of
        pkKick, pkTom: LRow := 2;
        pkSnare, pkClap, pkRim: LRow := 1;
      else
        LRow := 0;
      end;
      LY := PianoRollChordHeight + LPitchH + 6 + LRow * 16;
      LBarW := Max(18, Min(LStepW, 40));
      if (X >= LX - 2) and (X <= LX + LBarW + 2) and (Y >= LY - 2) and (Y <= LY + 16) then
        Exit(I);
    end;
  end;
end;

procedure DrawOscilloscope(const ACanvas: TJSHTMLCanvasElement;
  const ASamples: TAudioSamples; const AActive: Boolean);
var
  Ctx: TJSCanvasRenderingContext2D;
  W, H, I, N: Integer;
  LMid, LX, LY: Double;
begin
  if ACanvas = nil then Exit;
  Ctx := TJSCanvasRenderingContext2D(ACanvas.getContext('2d'));
  W := ACanvas.width;
  H := ACanvas.height;
  LMid := H * 0.5;

  Ctx.fillStyle := '#06090f';
  Ctx.fillRect(0, 0, W, H);

  // Subtle oscilloscope graticule
  Ctx.strokeStyle := 'rgba(56, 74, 107, 0.35)';
  Ctx.lineWidth := 1;
  Ctx.beginPath;
  Ctx.moveTo(0, LMid);
  Ctx.lineTo(W, LMid);
  Ctx.moveTo(W * 0.25, 0); Ctx.lineTo(W * 0.25, H);
  Ctx.moveTo(W * 0.50, 0); Ctx.lineTo(W * 0.50, H);
  Ctx.moveTo(W * 0.75, 0); Ctx.lineTo(W * 0.75, H);
  Ctx.stroke;

  N := Length(ASamples);
  if N < 2 then Exit;

  if AActive then
    Ctx.strokeStyle := '#22d3ee'
  else
    Ctx.strokeStyle := '#38bdf8';
  Ctx.lineWidth := 1.8;
  Ctx.beginPath;
  for I := 0 to N - 1 do
  begin
    LX := (I / (N - 1)) * W;
    LY := LMid - Max(-1.0, Min(1.0, ASamples[I])) * (H * 0.43);
    if I = 0 then
      Ctx.moveTo(LX, LY)
    else
      Ctx.lineTo(LX, LY);
  end;
  Ctx.stroke;
end;

procedure DrawAdsrCurve(const ACanvas: TJSHTMLCanvasElement;
  const AAttackMs, ADecayMs, ASustainPct, AReleaseMs: Double);
var
  Ctx: TJSCanvasRenderingContext2D;
  W, H: Integer;
  LPad, LPlotW, LPlotH, LA, LD, LS, LR, LTotal, X1, X2, X3, X4, YS: Double;
begin
  if ACanvas = nil then Exit;
  Ctx := TJSCanvasRenderingContext2D(ACanvas.getContext('2d'));
  W := ACanvas.width;
  H := ACanvas.height;
  LPad := 8;
  LPlotW := W - LPad * 2;
  LPlotH := H - LPad * 2;

  Ctx.fillStyle := '#070a10';
  Ctx.fillRect(0, 0, W, H);

  LA := Max(1.0, AAttackMs);
  LD := Max(10.0, ADecayMs);
  LR := Max(15.0, AReleaseMs);
  LS := Max(0.0, Min(1.0, ASustainPct / 100.0));
  LTotal := LA + LD + 320.0 + LR;

  X1 := LPad + (LA / LTotal) * LPlotW;
  X2 := X1 + (LD / LTotal) * LPlotW;
  X3 := X2 + (320.0 / LTotal) * LPlotW;
  X4 := W - LPad;
  YS := H - LPad - LS * LPlotH;

  Ctx.fillStyle := 'rgba(34, 211, 238, 0.14)';
  Ctx.beginPath;
  Ctx.moveTo(LPad, H - LPad);
  Ctx.lineTo(X1, LPad);
  Ctx.lineTo(X2, YS);
  Ctx.lineTo(X3, YS);
  Ctx.lineTo(X4, H - LPad);
  Ctx.closePath;
  Ctx.fill;

  Ctx.strokeStyle := '#22d3ee';
  Ctx.lineWidth := 2;
  Ctx.beginPath;
  Ctx.moveTo(LPad, H - LPad);
  Ctx.lineTo(X1, LPad);
  Ctx.lineTo(X2, YS);
  Ctx.lineTo(X3, YS);
  Ctx.lineTo(X4, H - LPad);
  Ctx.stroke;
end;

procedure DrawJobPianoRoll(const ACanvas: TJSHTMLCanvasElement;
  const AScoreObj: TJSObject; const APlayheadFrac: Double;
  const AActivePart: Integer; const ASelection: TJSObject);
const
  CDrumTags: array[0..2] of String = ('KCK', 'SNR', 'HAT');
var
  Ctx: TJSCanvasRenderingContext2D;
  W, H, LGridW, LPitchH, LCount, I, J, LMidi, LRole, LDrum, LVel, LRow: Integer;
  LStepW, LX, LY, LNoteH, LScale, LSpan, LInset, LNoteWidth: Double;
  LCells, LNotes, LDrums, LBars: TJSArray;
  LBar, LLabelEvery: Integer;
  LCell, LN, LD: TJSObject;
  LAttack, LHighlight, LHasCymbals: Boolean;
  LTag: String;
  LHeight: Integer;
begin
  if ACanvas = nil then Exit;
  LHasCymbals := (AScoreObj <> nil) and isArray(AScoreObj['performed']) and
    (TJSArray(AScoreObj['performed']).length > 0) and isObject(AScoreObj['cymbals']);
  Ctx := TJSCanvasRenderingContext2D(ACanvas.getContext('2d'));
  W := ACanvas.width;
  H := ACanvas.height;
  LGridW := W - PianoRollLeftMargin - 8;
  LPitchH := JobPitchHeight(H);
  LNoteH := LPitchH / (PianoRollMaxMidi - PianoRollMinMidi + 1);

  Ctx.fillStyle := '#070a10';
  Ctx.fillRect(0, 0, W, H);
  Ctx.fillStyle := '#0f1624';
  Ctx.fillRect(0, 0, W, 20);
  Ctx.strokeStyle := '#243049';
  Ctx.beginPath;
  Ctx.moveTo(0, 20); Ctx.lineTo(W, 20);
  Ctx.moveTo(PianoRollLeftMargin, 0); Ctx.lineTo(PianoRollLeftMargin, H);
  Ctx.moveTo(0, 20 + LPitchH + 2); Ctx.lineTo(W, 20 + LPitchH + 2);
  Ctx.stroke;

  for LMidi := PianoRollMinMidi to PianoRollMaxMidi do
  begin
    LY := 20 + (PianoRollMaxMidi - LMidi) * LNoteH;
    if (LMidi mod 12) in [1, 3, 6, 8, 10] then
    begin
      Ctx.fillStyle := 'rgba(255,255,255,0.015)';
      Ctx.fillRect(PianoRollLeftMargin, LY, LGridW, LNoteH);
    end;
    if (LMidi mod 12) = 0 then
    begin
      Ctx.strokeStyle := 'rgba(148,163,184,0.16)';
      Ctx.beginPath;
      Ctx.moveTo(PianoRollLeftMargin, LY + LNoteH);
      Ctx.lineTo(W - 8, LY + LNoteH);
      Ctx.stroke;
      Ctx.fillStyle := '#64748b';
      Ctx.font := '10px ui-monospace, Consolas, monospace';
      Ctx.fillText(MidiNoteName(LMidi), 8, LY + LNoteH - 1);
    end;
  end;

  Ctx.fillStyle := '#0b101b';
  Ctx.fillRect(PianoRollLeftMargin, 20 + LPitchH + 2, LGridW, PianoRollDrumHeight);
  Ctx.fillStyle := '#fbbf24';
  Ctx.font := 'bold 10px ui-monospace, Consolas, monospace';
  Ctx.fillText('DRUMS', 8, 20 + LPitchH + 34);
  Ctx.fillStyle := '#94a3b8';
  Ctx.fillText('BARS', 8, 14);

  if (AScoreObj = nil) or not isArray(AScoreObj['cells']) then Exit;
  LCells := JobRollCells(AScoreObj);
  LCount := LCells.length;
  if LCount <= 0 then
  begin
    Ctx.fillStyle := '#64748b';
    Ctx.font := '12px ui-monospace, Consolas, monospace';
    Ctx.fillText('No decoded score cells available for this job.', PianoRollLeftMargin + 16, H * 0.5);
    Exit;
  end;

  LStepW := LGridW / LCount;
  LSpan := JobRollSeconds(AScoreObj);
  LScale := 0;
  LBar := 0;
  LLabelEvery := 1;
  if LSpan > 0 then
  begin
    LBars := TJSArray(AScoreObj['bar_frames']);
    LScale := LGridW / (LSpan * Double(AScoreObj['sample_rate']));
    while (LBar + 1 < LBars.length) and (Double(LBars[LBar]) * LScale < LGridW - 0.001) do Inc(LBar);
    LLabelEvery := Max(1, Ceil(LBar * 34 / Max(1, LGridW)));
    LBar := 0;
  end;
  for I := 0 to LCount - 1 do
  begin
    LCell := TJSObject(LCells[I]);
    Ctx.globalAlpha := 1;
    if LSpan > 0 then
    begin
      LX := PianoRollLeftMargin + Double(LCell['start_frame']) * LScale;
      LStepW := Double(LCell['frame_count']) * LScale;
    end
    else LX := PianoRollLeftMargin + I * LStepW;
    if ((LSpan > 0) and (LBar + 1 < LBars.length) and
        (Double(LCell['start_frame']) >= Double(LBars[LBar]))) or
       ((LSpan <= 0) and (I mod 8 = 0)) then
    begin
      Ctx.strokeStyle := 'rgba(148,163,184,0.28)';
      Ctx.beginPath; Ctx.moveTo(LX, 20); Ctx.lineTo(LX, H); Ctx.stroke;
      Ctx.fillStyle := '#94a3b8';
      Ctx.font := 'bold 10px ui-monospace, Consolas, monospace';
      if LBar mod LLabelEvery = 0 then Ctx.fillText('B' + IntToStr(LBar + 1), LX + 3, 14);
      Inc(LBar);
    end
    else if (LSpan <= 0) and (I mod 4 = 0) then
    begin
      Ctx.strokeStyle := 'rgba(148,163,184,0.12)';
      Ctx.beginPath; Ctx.moveTo(LX, 20); Ctx.lineTo(LX, H); Ctx.stroke;
    end;

    if isArray(LCell['notes']) then
    begin
      LNotes := TJSArray(LCell['notes']);
      for J := 0 to LNotes.length - 1 do
      begin
        LN := TJSObject(LNotes[J]);
        LRole := Trunc(Double(LN['role']));
        LMidi := Max(PianoRollMinMidi, Min(PianoRollMaxMidi, Trunc(Double(LN['midi']))));
        LVel := Trunc(Double(LN['vel']));
        LAttack := isBoolean(LN['attack']) and Boolean(LN['attack']);
        LHighlight := (AActivePart = 6) or (AActivePart = 7) or (AActivePart = LRole);
        LY := 20 + (PianoRollMaxMidi - LMidi) * LNoteH;
        Ctx.globalAlpha := IfThen(LHighlight, IfThen(LAttack, 0.92, 0.58), 0.16);
        Ctx.fillStyle := RoleColor(LRole);
        LInset := Min(LStepW, AttackOffset(LN) * LScale);
        LNoteWidth := LStepW;
        if (LSpan > 0) and isNumber(LN['release_frame']) then
          LNoteWidth := Min(LStepW, (Double(LN['release_frame']) - Double(LCell['start_frame'])) * LScale);
        if LNoteWidth > LInset then
          Ctx.fillRect(LX + LInset + 0.5, LY, Max(1, LNoteWidth - LInset - 1), Max(4.5, LNoteH * 1.15));
      end;
    end;
    if isArray(LCell['drums']) then
    begin
      LDrums := TJSArray(LCell['drums']);
      for J := 0 to LDrums.length - 1 do
      begin
        LD := TJSObject(LDrums[J]);
        LDrum := Trunc(Double(LD['drum']));
        LVel := Trunc(Double(LD['vel']));
        if (LDrum < 0) or (LDrum > 2) then Continue;
        LHighlight := (AActivePart = 6) or (AActivePart = 7) or (AActivePart = LDrum + 3);
        LRow := 2 - LDrum; // Kick bottom, Snare middle, Hat top
        LY := 20 + LPitchH + 6 + LRow * 16;
        Ctx.globalAlpha := IfThen(LHighlight, 0.55 + 0.45 * (LVel / 127.0), 0.16);
        LTag := CDrumTags[LDrum];
        LHeight := 12;
        Ctx.fillStyle := '#fbbf24';
        { The top row still distinguishes short and ringing strokes
          when the cells are too narrow for the text. }
        if LHasCymbals and (LDrum = 2) and isNumber(LD['midi']) then
          case Trunc(Double(LD['midi'])) of
            42: begin LTag := 'CL'; LHeight := 7; end;
            46: begin LTag := 'OP'; LHeight := 10; Ctx.fillStyle := '#6ee7b7'; end;
            49: begin LTag := 'CR'; LHeight := 14; Ctx.fillStyle := '#fda4af'; end;
            51: begin LTag := 'RD'; Ctx.fillStyle := '#7dd3fc'; end;
          else LTag := 'AUX';
          end;
        { A small display may have only one pixel per step. A four-pixel
          minimum paints across real rests and obscures the next hit. }
        LInset := Min(LStepW, AttackOffset(LD) * LScale);
        if LStepW - LInset >= 18 then LHeight := 12;
        Ctx.fillRect(Round(LX + LInset), LY + 12 - LHeight,
          Max(1, Min(Round(LStepW - LInset) - 1, 22)), LHeight);
        if LStepW - LInset >= 18 then
        begin
          Ctx.fillStyle := '#111622';
          Ctx.font := 'bold 8px ui-monospace, Consolas, monospace';
          Ctx.fillText(LTag, LX + LInset + 2, LY + 9);
        end;
      end;
    end;
  end;
  Ctx.globalAlpha := 1.0;

  if (APlayheadFrac > 0) and (APlayheadFrac <= 1) then
  begin
    LX := PianoRollLeftMargin + Max(0.0, Min(1.0, APlayheadFrac)) * LGridW;
    Ctx.strokeStyle := '#22d3ee';
    Ctx.lineWidth := 2;
    Ctx.beginPath; Ctx.moveTo(LX, 0); Ctx.lineTo(LX, H); Ctx.stroke;
    Ctx.fillStyle := 'rgba(34,211,238,0.14)';
    Ctx.fillRect(LX - 4, 0, 8, H);
    Ctx.lineWidth := 1;
  end;
  { The inspected attack stays put while the playhead moves. }
  if (LSpan > 0) and (ASelection <> nil) then
  begin
    LX := PianoRollLeftMargin + Double(ASelection['sec']) * LGridW / LSpan;
    LRow := Trunc(Double(ASelection['row']));
    if LRow <= PianoRollMaxMidi - PianoRollMinMidi then
      LY := 20 + (LRow + 0.5) * LNoteH
    else LY := 20 + LPitchH + 12 + (LRow - (PianoRollMaxMidi - PianoRollMinMidi + 1)) * 16;
    Ctx.beginPath;
    Ctx.moveTo(LX - 8, LY);
    Ctx.lineTo(LX, LY - 5);
    Ctx.lineTo(LX + 8, LY);
    Ctx.lineTo(LX, LY + 5);
    Ctx.closePath;
    Ctx.fillStyle := '#ffffff';
    Ctx.strokeStyle := '#070a10';
    Ctx.lineWidth := 1.5;
    Ctx.fill;
    Ctx.stroke;
    Ctx.lineWidth := 1;
  end;
end;

end.
