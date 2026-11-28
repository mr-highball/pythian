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
unit pythian.music.articulation;

{$mode delphi}
{$H+}

interface

uses pythian.chord;

type
  TMusicGateMode = (mgUnspecified, mgSustained, mgOneShot);
  { Big Boss: timing is relative to an actual attack. A sustained span ends at
    its next logical attack/rest or true music end. A one-shot span is its known
    default gate, independent of later logical rest/attack. GateFrames is the
    exact performed release offset; expression percentage must agree with it.
    Unspecified is the existing open100% contract, never a guessed cell length. }
  TMusicAttackGate = record
    Mode: TMusicGateMode;
    SpanFrames: Int64;
    GateFrames: Int64;
  end;
  TMusicAttackGates = array of TMusicAttackGate;
  TMusicGateEnds = array of Int64;

function MakeMusicAttackGate(const ASpanFrames: Int64; const APercent: Integer;
  const AMode: TMusicGateMode = mgSustained): TMusicAttackGate;
procedure ValidateMusicAttackGate(const AGate: TMusicAttackGate;
  const AAction: TChordAction; const APercent: Integer);
{ Detached prospective logical ends after ValidateMusicAttackGate has checked
  each supplied timing. Holds cannot overrun a declared span and a new attack/rest
  must meet its exact end. Does not mutate its input state. }
function NextMusicGateEnds(const AFrame: TChordFrame; const AStartFrame,
  AFrameCount: Int64; const AGates: TMusicAttackGates;
  const APreviousEnds: TMusicGateEnds): TMusicGateEnds;

implementation

uses pythian.audio, pythian.time, pythian.music.controls;

procedure Need(const AValue: Boolean; const AMessage: String);
begin
  if not AValue then
  begin
    raise EAudio.Create(AMessage);
  end;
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
