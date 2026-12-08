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
unit pythian.phys.performer.bowed;

{$mode delphi}
{$H+}

interface

uses
  pythian.phys.types, pythian.phys.performer.fretted;

type
  { Offline Lookahead Bowed-String Performer Planner (Violin / Viola / Cello / Contrabass).
    Uses full-phrase visibility to plan:
      - Fretless 4-string hand-position allocation minimizing awkward crossings
      - Alternating Down-Bow (+v) / Up-Bow (-v) stroke choreography + legato slurs
      - Continuous fretless portamento finger shifts between same-string notes
      - Expressive bow force, speed, and sul-tasto <-> sul-ponticello beta(t)
      - Organic delayed violin/cello left-hand vibrato on sustained tones }
  TBowedPerformerPlanner = class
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

function BowPlanRand01(var AState: Cardinal): Double; inline;
begin
  if AState = 0 then AState := $85EBCA6B;
  AState := AState xor (AState shl 13);
  AState := AState xor (AState shr 17);
  AState := AState xor (AState shl 5);
  Result := AState / 4294967295.0;
end;

constructor TBowedPerformerPlanner.Create(const AProfile: TPhysicalRigProfile;
  const ASampleRate: Integer; const ASeed: Cardinal);
begin
  inherited Create;
  FProfile := AProfile;
  FSampleRate := Max(8000, ASampleRate);
  FSeed := ASeed xor $1B873593;
end;

function TBowedPerformerPlanner.PlanGestures(
  const ANotes: TMusicalNoteRequests): TStringGestureEvents;
var
  N, SCount, I, S, LBestS, LTargetMidi, LLastStr, LLastMidi: Integer;
  LHandPos, LBestCost, LCost, LFret, LNoteDurSec, LGapSec: Double;
  LDownBow: Boolean;
  LLastEnd: Int64;
  LLastFret: Double;
  LEv: TStringGestureEvent;
  LRng: Cardinal;
  LOutCount: Integer;
begin
  Result := nil;
  N := Length(ANotes);
  SCount := Length(FProfile.Strings);
  if (N = 0) or (SCount = 0) then Exit;

  SetLength(Result, N);
  LOutCount := 0;
  LHandPos := 3.0; { First/third violin/cello position }
  LDownBow := True;
  LLastStr := -1;
  LLastMidi := -1;
  LLastEnd := -999999;
  LLastFret := 0.0;
  LRng := FSeed;

  for I := 0 to N - 1 do
  begin
    LTargetMidi := ANotes[I].MidiNote;
    while LTargetMidi < FProfile.Strings[0].OpenMidiNote do
      Inc(LTargetMidi, 12);
    while LTargetMidi > FProfile.Strings[SCount - 1].OpenMidiNote + FProfile.Strings[SCount - 1].MaxFret do
      Dec(LTargetMidi, 12);

    LBestS := 0;
    LBestCost := 1e12;
    for S := 0 to SCount - 1 do
    begin
      LFret := Double(LTargetMidi - FProfile.Strings[S].OpenMidiNote);
      if (LFret < 0.0) or (LFret > Double(FProfile.Strings[S].MaxFret)) then Continue;
      LCost := Abs(LFret - LHandPos) * 1.1;
      { Prefer slightly warmer stopped notes over brittle open strings in expressive melody }
      if (LFret < 0.5) and (S > 0) and (ANotes[I].Expressive01 > 0.35) then
        LCost := LCost + 1.8;
      if LFret > 12.0 then
        LCost := LCost + (LFret - 12.0) * 1.4;
      { Reward staying on the same string for singing legato }
      if S = LLastStr then
        LCost := LCost - 1.5;
      if LCost < LBestCost then
      begin
        LBestCost := LCost;
        LBestS := S;
      end;
    end;

    LFret := Max(0.0, Min(Double(FProfile.Strings[LBestS].MaxFret),
      Double(LTargetMidi - FProfile.Strings[LBestS].OpenMidiNote)));

    LEv := Default(TStringGestureEvent);
    LEv.StartFrame := ANotes[I].StartFrame;
    LEv.EndFrame := Max(ANotes[I].StartFrame + FSampleRate div 25, ANotes[I].EndFrame);
    LEv.StringIndex := LBestS;
    LEv.MidiNote := LTargetMidi;
    LEv.FretIndex := LFret;
    LEv.SlideFromFret := -1.0;
    LEv.Velocity01 := Max(0.12, Min(1.0, ANotes[I].Velocity01));

    LNoteDurSec := Double(LEv.EndFrame - LEv.StartFrame) / Double(FSampleRate);
    LGapSec := Double(LEv.StartFrame - LLastEnd) / Double(FSampleRate);

    { Decide bow direction & articulation: spiccato vs legato slur vs détaché alternation }
    if ANotes[I].Staccato01 >= 0.65 then
    begin
      LEv.Articulation := saSpiccato;
      LDownBow := not LDownBow;
    end
    else if (LBestS = LLastStr) and (LGapSec >= -0.02) and (LGapSec <= 0.04) and
            (Abs(LTargetMidi - LLastMidi) <= 7) and (LNoteDurSec < 0.65) then
    begin
      { Same-bow singing legato shift with subtle fretless portamento glide! }
      LEv.Articulation := saBowLegato;
      if Abs(LTargetMidi - LLastMidi) >= 2 then
      begin
        LEv.SlideFromFret := LLastFret;
        LEv.SlideDurationSec := Min(0.095, Max(0.030, LNoteDurSec * 0.22));
      end;
    end
    else
    begin
      if LDownBow then LEv.Articulation := saBowDown
      else LEv.Articulation := saBowUp;
      LDownBow := not LDownBow;
    end;

    { Physical bow force (N), bow speed (m/s), and bow-bridge beta (sul tasto <-> ponticello) }
    LEv.BowForceN := FProfile.Bow.DefaultForceN * (0.62 + 0.78 * LEv.Velocity01);
    LEv.BowVelocityMs := FProfile.Bow.DefaultVelocityMs * (0.65 + 0.70 * LEv.Velocity01);
    if LEv.Articulation = saBowUp then
      LEv.BowVelocityMs := -LEv.BowVelocityMs;

    { Louder/brighter strokes bow closer to the bridge (smaller beta = richer upper harmonics!) }
    LEv.ExcitePosRatio := Max(0.06, Min(0.22,
      FProfile.Bow.DefaultBeta * (1.22 - 0.42 * LEv.Velocity01)));

    { Organic fretless left-hand vibrato blooming smoothly on sustained notes }
    if (LFret >= 0.5) and (LNoteDurSec >= 0.24) then
    begin
      LEv.VibratoRateHz := 5.4 + 0.9 * BowPlanRand01(LRng);
      LEv.VibratoDepthCents := 12.0 + 10.0 * LEv.Velocity01;
      LEv.VibratoDelaySec := Min(0.22, LNoteDurSec * 0.28);
    end;

    Result[LOutCount] := LEv;
    Inc(LOutCount);

    LLastStr := LBestS;
    LLastMidi := LTargetMidi;
    LLastEnd := LEv.EndFrame;
    LLastFret := LFret;
    if LFret >= 0.5 then
      LHandPos := LHandPos * 0.5 + LFret * 0.5;
  end;

  SetLength(Result, LOutCount);
end;

end.
