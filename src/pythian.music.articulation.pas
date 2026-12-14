(*
Copyright (c) 2026 mr-highball
SPDX-License-Identifier: LicenseRef-Pythian-NC-1.0
Pythian - noncommercial research and use with attribution.
Commercial use requires written permission. See LICENSE and NOTICE.md.
*)
unit pythian.music.articulation;

{$mode delphi}
{$H+}

interface

uses pythian.chord;

type
  { Power-weighted center of matched harmonics in each third of an attack or hold.
    Zero means no measurement. The physical player fades to neutral there. }
  TMusicToneCurve = array[0..2] of Word;
  { Relative cents at the center of each fifth of the note. }
  TMusicPitchCurve = array[0..4] of SmallInt;
  TMusicGateMode = (mgUnspecified, mgSustained, mgOneShot);
  { timing is relative to an actual attack. A sustained span ends at
    its next logical attack/rest or true music end. A one-shot span is its known
    default gate, independent of later logical rest/attack. GateFrames is the
    exact performed release offset; expression percentage must agree with it.
    Unspecified is the existing open100% contract, never a guessed cell length. }
  TMusicMicroTiming = record
    DelayFrames: Integer;
    StrumStepFrames: Integer;
  end;
  TMusicMicroTimings = array of TMusicMicroTiming;
  TMusicAttackGate = record
    Mode: TMusicGateMode;
    SpanFrames: Int64;
    GateFrames: Int64;
    JoinPrevious: Boolean;  { Prefer a connected attack when the previous note is reachable. }
    ToneHz: TMusicToneCurve;
    PitchCents: TMusicPitchCurve;
    Timing: TMusicMicroTiming;
  end;
  TMusicAttackGates = array of TMusicAttackGate;
  TMusicGateEnds = array of Int64;

function HasMusicTone(const ACurve: TMusicToneCurve): Boolean;
procedure ValidateMusicTone(const ACurve: TMusicToneCurve);
{ Harmonic centers are measured at the middle of each third. Zero
  marks a missing third and is never used as an interpolation target. }
function MusicToneCenter(const ACurve: TMusicToneCurve; const AFraction: Double): Double;
function HasMusicPitchMotion(const ACurve: TMusicPitchCurve): Boolean;
procedure ValidateMusicPitchMotion(const ACurve: TMusicPitchCurve);
{ Continuous offset in semitones for the string tension model. }
function MusicPitchOffset(const ACurve: TMusicPitchCurve; const AFraction: Double): Double;

function MakeMusicAttackGate(const ASpanFrames: Int64; const APercent: Integer;
  const AMode: TMusicGateMode = mgSustained): TMusicAttackGate;
{ Project a performed pitched attack onto a sustained synth binding.
  A physical cell release has no authority over later scheduled holds.
  Apply only to copies after routing physical notes and percussion. }
procedure ProjectPitchedSynthAttack(var AGate: TMusicAttackGate; var AGatePercent: Integer);
procedure ValidateMusicAttackGate(const AGate: TMusicAttackGate;
  const AAction: TChordAction; const APercent: Integer);
function MusicAttackOffset(const ADelay, AStep: Int64;
  const AIndex, ACount: Integer): Int64;
{ Keep the last string inside the available attack window after a
  subdivision, a sample-rate change or a splice. }
function FitAttackTiming(const ATiming: TMusicMicroTiming; const ATones: Integer;
  const AFrames, AGateFrames: Int64): TMusicMicroTiming;
{ Detached prospective logical ends after ValidateMusicAttackGate has checked
  each supplied timing. Holds cannot overrun a declared span and a new attack/rest
  must meet its exact end. Does not mutate its input state. }
function NextMusicGateEnds(const AFrame: TChordFrame; const AStartFrame,
  AFrameCount: Int64; const AGates: TMusicAttackGates;
  const APreviousEnds: TMusicGateEnds): TMusicGateEnds;

implementation

uses Math, pythian.audio, pythian.time, pythian.music.controls;

function MusicAttackOffset(const ADelay, AStep: Int64;
  const AIndex, ACount: Integer): Int64;
begin
  if AStep >= 0 then Result := ADelay + Int64(AIndex) * AStep
  else Result := ADelay + Int64(ACount - 1 - AIndex) * (-AStep);
end;

function FitAttackTiming(const ATiming: TMusicMicroTiming; const ATones: Integer;
  const AFrames, AGateFrames: Int64): TMusicMicroTiming;
var
  Last, Limit: Int64;
begin
  Result := Default(TMusicMicroTiming);
  if (ATones <= 0) or (AFrames <= 0) then Exit;
  Last := AFrames - 1;
  if AGateFrames > 0 then Last := Min(Last, AGateFrames - 1);
  Result.DelayFrames := Min(Last, Max(0, ATiming.DelayFrames));
  if ATones < 2 then Exit;
  Limit := Min(Int64(High(Integer)), (Last - Result.DelayFrames) div (ATones - 1));
  Result.StrumStepFrames := Max(-Limit, Min(Limit, Int64(ATiming.StrumStepFrames)));
end;

procedure Need(const AValue: Boolean; const AMessage: String);
begin
  if not AValue then
  begin
    raise EAudio.Create(AMessage);
  end;
end;

function HasMusicPitchMotion(const ACurve: TMusicPitchCurve): Boolean;
var
  I: Integer;
begin
  for I := 0 to High(ACurve) do
    if ACurve[I] <> 0 then Exit(True);
  Result := False;
end;

procedure ValidateMusicPitchMotion(const ACurve: TMusicPitchCurve);
var
  I, LSum: Integer;
begin
  LSum := 0;
  for I := 0 to High(ACurve) do
  begin
    Need((ACurve[I] >= -100) and (ACurve[I] <= 100), 'Pitch motion exceeds a semitone');
    Inc(LSum, ACurve[I]);
  end;
  Need(Abs(LSum) <= Length(ACurve) div 2, 'Pitch motion must preserve the note center');
end;

function MusicPitchOffset(const ACurve: TMusicPitchCurve; const AFraction: Double): Double;
var
  I: Integer;
  U: Double;
begin
  U := AFraction * Length(ACurve) - 0.5;
  if U <= 0 then Exit(ACurve[0] * 0.01);
  if U >= High(ACurve) then Exit(ACurve[High(ACurve)] * 0.01);
  I := Trunc(U);
  U := U - I;
  Result := (ACurve[I] + (ACurve[I+1] - ACurve[I]) * U) * 0.01;
end;

function MusicToneCenter(const ACurve: TMusicToneCurve; const AFraction: Double): Double;
var
  I: Integer;
  U: Double;
begin
  U := AFraction * Length(ACurve) - 0.5;
  if U <= 0 then Exit(ACurve[0]);
  if U >= High(ACurve) then Exit(ACurve[High(ACurve)]);
  I := Trunc(U);
  U := U - I;
  if (ACurve[I] = 0) or (ACurve[I+1] = 0) then
  begin
    if U < 0.5 then Exit(ACurve[I]);
    Exit(ACurve[I+1]);
  end;
  Result := ACurve[I] + (Integer(ACurve[I+1]) - ACurve[I]) * U;
end;

function HasMusicTone(const ACurve: TMusicToneCurve): Boolean;
begin
  Result := (ACurve[0] <> 0) or (ACurve[1] <> 0) or (ACurve[2] <> 0);
end;

procedure ValidateMusicTone(const ACurve: TMusicToneCurve);
var
  I: Integer;
begin
  for I := 0 to High(ACurve) do
    Need((ACurve[I] = 0) or ((ACurve[I] >= 70) and (ACurve[I] <= 3100)),
      'Invalid harmonic center');
end;

procedure ProjectPitchedSynthAttack(var AGate: TMusicAttackGate; var AGatePercent: Integer);
begin
  if AGate.Mode <> mgOneShot then Exit;
  ValidateMusicAttackGate(AGate, caAttack, AGatePercent);
  AGate.Mode := mgUnspecified;
  AGate.SpanFrames := 0;
  AGate.GateFrames := 0;
  AGatePercent := 100;
end;

function MakeMusicAttackGate(const ASpanFrames: Int64; const APercent: Integer;
  const AMode: TMusicGateMode): TMusicAttackGate;
begin
  Need(AMode in [mgSustained, mgOneShot], 'Known attack needs a supported timing mode');
  Result := Default(TMusicAttackGate);
  Result.Mode := AMode;
  Result.SpanFrames := ASpanFrames;
  Result.GateFrames := MusicalExpressionGateLength(ASpanFrames, APercent);
end;

procedure ValidateMusicAttackGate(const AGate: TMusicAttackGate;
  const AAction: TChordAction; const APercent: Integer);
begin
  Need(AGate.Mode in [mgUnspecified, mgSustained, mgOneShot], 'Unknown attack timing mode');
  Need(AAction in [caRest, caAttack, caHold], 'Unknown articulated chord action');
  Need((not AGate.JoinPrevious) or (AAction = caAttack), 'Only attacks can request a join');
  Need((AGate.Timing.DelayFrames >= 0) and ((AAction = caAttack) or
    ((AGate.Timing.DelayFrames = 0) and (AGate.Timing.StrumStepFrames = 0))),
    'Only attacks can carry nonnegative delay and signed strum timing');
  ValidateMusicTone(AGate.ToneHz);
  ValidateMusicPitchMotion(AGate.PitchCents);
  Need((AAction = caAttack) or not HasMusicPitchMotion(AGate.PitchCents),
    'Only attacks can carry pitch motion');
  Need((AAction <> caRest) or not HasMusicTone(AGate.ToneHz), 'A rest cannot carry tone');
  RequireExactTimingCounter(AGate.SpanFrames, 'Known attack span');
  RequireExactTimingCounter(AGate.GateFrames, 'Known attack gate');
  if (AGate.Mode = mgUnspecified) or (AAction <> caAttack) then
  begin
    Need((AGate.Mode = mgUnspecified) and (AGate.SpanFrames = 0) and
      (AGate.GateFrames = 0), 'Only attacks can carry known gate timing');
    if AAction = caAttack then
    begin
      Need(APercent = 100, 'Cannot shorten an unknown held-note span');
    end;
  end
  else
  begin
    Need(AGate.SpanFrames > 0, 'Known attack span must be positive');
    Need(AGate.GateFrames = MusicalExpressionGateLength(AGate.SpanFrames, APercent),
      'Retained gate differs from its complete span and articulation');
  end;
end;

function NextMusicGateEnds(const AFrame: TChordFrame; const AStartFrame,
  AFrameCount: Int64; const AGates: TMusicAttackGates;
  const APreviousEnds: TMusicGateEnds): TMusicGateEnds;
var
  LEnds: TMusicGateEnds;
  I: Integer;
begin
  RequireExactTimingCounter(AStartFrame, 'Articulation cell start');
  RequireExactTimingCounter(AFrameCount, 'Articulation cell length');
  Need((AFrameCount > 0) and (AStartFrame <= MaximumTimingInteger - AFrameCount),
    'Articulation interval exceeds its exact clock');
  Need((Length(AGates) = 0) or (Length(AGates) = Length(AFrame)),
    'Attack timings must match the performed parts');
  Need((Length(APreviousEnds) = 0) or (Length(APreviousEnds) = Length(AFrame)),
    'Known note ends must match the performed parts');
  LEnds := Copy(APreviousEnds);
  if Length(LEnds) = 0 then
  begin
    SetLength(LEnds, Length(AFrame));
  end;
  for I := 0 to High(AFrame) do
  begin
    if LEnds[I] > 0 then
    begin
      if AFrame[I].Action = caHold then
      begin
        Need((AStartFrame < LEnds[I]) and
          (AStartFrame + AFrameCount <= LEnds[I]), 'Hold exceeds its known logical note end');
      end
      else
      begin
        Need(AStartFrame = LEnds[I], 'Attack or rest differs from the known logical note end');
        LEnds[I] := 0;
      end;
    end;
    if (Length(AGates) > 0) and (AGates[I].Mode = mgSustained) then
    begin
      Need((AFrame[I].Action = caAttack) and (AGates[I].SpanFrames >= AFrameCount) and
        (AStartFrame <= MaximumTimingInteger - AGates[I].SpanFrames),
        'Known sustained span must contain its attack interval');
      LEnds[I] := AStartFrame + AGates[I].SpanFrames;
    end;
  end;
  Result := LEnds;
end;

end.
