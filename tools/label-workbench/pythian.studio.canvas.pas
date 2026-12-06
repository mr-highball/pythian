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

function MidiNoteName(const AMidi: Integer): String;

procedure DrawPianoRoll(const ACanvas: TJSHTMLCanvasElement;
  const ASolved: TLatticeSolveResult;
  const AMuted: TRoleBoolArray; const ASoloRole: Integer;
  const APlayheadFrac: Double; const APlaying: Boolean;
  const ASelectedEventIdx: Integer);

procedure DrawJobPianoRoll(const ACanvas: TJSHTMLCanvasElement;
  const AScoreObj: TJSObject; const APlayheadFrac: Double;
  const AActivePart: Integer);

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
  const AActivePart: Integer);
const
  CDrumTags: array[0..2] of String = ('KCK', 'SNR', 'HAT');
var
  Ctx: TJSCanvasRenderingContext2D;
  W, H, LGridW, LPitchH, LCount, I, J, LMidi, LRole, LDrum, LVel, LRow: Integer;
  LStepW, LX, LY, LNoteH: Double;
  LCells, LNotes, LDrums: TJSArray;
  LCell, LN, LD: TJSObject;
  LAttack, LHighlight: Boolean;
begin
  if ACanvas = nil then Exit;
  Ctx := TJSCanvasRenderingContext2D(ACanvas.getContext('2d'));
  W := ACanvas.width;
  H := ACanvas.height;
  LGridW := W - PianoRollLeftMargin - 8;
  LPitchH := H - 20 - PianoRollDrumHeight - 4;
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
  LCells := TJSArray(AScoreObj['cells']);
  LCount := LCells.length;
  if LCount <= 0 then
  begin
    Ctx.fillStyle := '#64748b';
    Ctx.font := '12px ui-monospace, Consolas, monospace';
    Ctx.fillText('No decoded score cells available for this job.', PianoRollLeftMargin + 16, H * 0.5);
    Exit;
  end;

  LStepW := LGridW / LCount;
  for I := 0 to LCount - 1 do
  begin
    LX := PianoRollLeftMargin + I * LStepW;
    if (I mod 8) = 0 then
    begin
      Ctx.strokeStyle := 'rgba(148,163,184,0.28)';
      Ctx.beginPath; Ctx.moveTo(LX, 20); Ctx.lineTo(LX, H); Ctx.stroke;
      Ctx.fillStyle := '#94a3b8';
      Ctx.font := 'bold 10px ui-monospace, Consolas, monospace';
      Ctx.fillText('B' + IntToStr((I div 8) + 1), LX + 3, 14);
    end
    else if (I mod 4) = 0 then
    begin
      Ctx.strokeStyle := 'rgba(148,163,184,0.12)';
      Ctx.beginPath; Ctx.moveTo(LX, 20); Ctx.lineTo(LX, H); Ctx.stroke;
    end;

    LCell := TJSObject(LCells[I]);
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
        Ctx.fillRect(LX + 0.5, LY, Max(2.5, LStepW - 1), Max(4.5, LNoteH * 1.15));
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
        Ctx.fillStyle := '#fbbf24';
        Ctx.fillRect(LX + 0.5, LY, Max(4.0, Min(LStepW - 1, 22)), 12);
        if LStepW >= 22 then
        begin
          Ctx.fillStyle := '#111622';
          Ctx.font := 'bold 8px ui-monospace, Consolas, monospace';
          Ctx.fillText(CDrumTags[LDrum], LX + 2, LY + 9);
        end;
      end;
    end;
  end;
  Ctx.globalAlpha := 1.0;

  if APlayheadFrac > 0 then
  begin
    LX := PianoRollLeftMargin + Max(0.0, Min(1.0, APlayheadFrac)) * LGridW;
    Ctx.strokeStyle := '#22d3ee';
    Ctx.lineWidth := 2;
    Ctx.beginPath; Ctx.moveTo(LX, 0); Ctx.lineTo(LX, H); Ctx.stroke;
    Ctx.fillStyle := 'rgba(34,211,238,0.14)';
    Ctx.fillRect(LX - 4, 0, 8, H);
    Ctx.lineWidth := 1;
  end;
end;

end.
