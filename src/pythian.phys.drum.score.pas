(*
Copyright (c) 2026 mr-highball
SPDX-License-Identifier: LicenseRef-Pythian-NC-1.0
Pythian - noncommercial research and use with attribution.
Commercial use requires written permission. See LICENSE and NOTICE.md.
*)

unit pythian.phys.drum.score;

{$mode delphi}
{$H+}

interface

uses
  pythian.chord, pythian.percussion, pythian.phys.drum.types;

type
  { Production plans use eight logical cells per bar. A cell can be
    performed in several pieces without advancing that clock. }
  TDrumScorePosition = record
    LogicalCell: Int64;
    Subdivision, Fill, Peak: Boolean;
  end;

const
  DrumFrameSeedClock = 'score_frame_v1';

{ New scores use the attack's absolute score frame before performance
  delays. Older Studio journals supply their original performed index. }
function ScoredDrumHit(const APosition: TDrumScorePosition;
  const AFrame, ASeedIndex: Int64; const APart: Integer;
  const ATone: TChordTone; const AVelocityPercent: Integer;
  const AKit: TPercussionCharacter): TPhysicalDrumHitInput;

implementation

uses
  Math, pythian.audio;

function ScoredDrumHit(const APosition: TDrumScorePosition;
  const AFrame, ASeedIndex: Int64; const APart: Integer;
  const ATone: TChordTone; const AVelocityPercent: Integer;
  const AKit: TPercussionCharacter): TPhysicalDrumHitInput;
var
  LScale: Double;
  LIndex: Int64;
begin
  Result := Default(TPhysicalDrumHitInput);
  Result.Frame := AFrame;
  Result.MidiNote := ATone.Pitch;
  LScale := 1.0;
  if AVelocityPercent > 0 then LScale := AVelocityPercent / 100.0;
  Result.Velocity := Max(1, Min(127, Round(ATone.Velocity * LScale)));
  Result.Kit := AKit;
  Result.BarIndex := Integer(APosition.LogicalCell div 8);
  { A sixteenth slot conveys metric accent only. The original frame,
    including any triplet or swing offset, remains the strike time. }
  Result.StepInBar := Integer(APosition.LogicalCell mod 8) * 2 + Ord(APosition.Subdivision);
  Result.IsFillBar := APosition.Fill;
  Result.IsPeakBar := APosition.Peak;
  { Split the 32-bit product so pas2js retains every low bit even when
    frame * $9E3779B1 would exceed the exact integer range of a Double. }
  LIndex := (ASeedIndex and $FFFFFFFF) + 1;
  Result.Seed := Cardinal(((LIndex and $FFFF) * 2654435761 +
    ((LIndex shr 16) and $FFFF) * $79B1 * 65536 + APart * 7919) and $FFFFFFFF);
  case APart of
    3: Result.Piece := pkKick;
    4, 5:
      if IsPhysicalTomNote(ATone.Pitch) then Result.Piece := pkTom
      else if ATone.Pitch = PercussionKey(pkRim) then Result.Piece := pkRim
      else if ATone.Pitch = PercussionKey(pkClap) then Result.Piece := pkClap
      else if APart = 4 then Result.Piece := pkSnare
      else if ATone.Pitch = PercussionKey(pkCowbell) then Result.Piece := pkCowbell
      else if (ATone.Pitch = PercussionKey(pkRide)) or (ATone.Pitch = PhysicalCrashNote) then
        Result.Piece := pkRide
      else if ATone.Pitch = PercussionKey(pkOpenHat) then Result.Piece := pkOpenHat
      else Result.Piece := pkClosedHat;
  else
    raise EAudio.Create('Physical percussion needs a drum part');
  end;
end;

end.