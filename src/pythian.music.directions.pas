(*
Copyright (c) 2026 mr-highball
SPDX-License-Identifier: LicenseRef-Pythian-NC-1.0
Pythian - noncommercial research and use with attribution.
Commercial use requires written permission. See LICENSE and NOTICE.md.
*)

unit pythian.music.directions;

{$mode delphi}
{$H+}

interface

type
  { Half-open source time, independent of the generated eighth-note clock.
    Empty source id addresses the same passage of each contributing track. }
  TSourcePassage = record
    SourceId: String;
    StartMs, EndMs: Integer;
  end;

  { Backing policy for ordinary learned motifs outside the directed hook. }
  TReplyMode = (rmExplore, rmSingle, rmThrough);

  TCompositionDirections = record
    Replies: TReplyMode;
    Enabled: Boolean;
    GuitarFocus: TSourcePassage;
    PreferBassAccents: Boolean;
    FollowContour: Boolean;     // keep measured lead intervals inside each fragment
    FollowBreaks: Boolean;     // admit observed low-band breaks as a WFC choice
    FollowPairs: Boolean;      // allow measured double stops during those breaks
    RequireBreaks: Boolean;    // require at least one supported opening break
    RequireFigure: Boolean;    // keep a repeated rhythm from the focused passage
    DevelopAnswer: Boolean;   // prefer a new measured ending on a later return
    WaitForGuitar: Boolean;
    ReturnBar: Integer;         // 0 = learned preference, -1 = opening only, otherwise odd bar >=3
    PhraseEndStep: Integer;     // 0 = infer, otherwise exclusive
    LatestEligibleStep: Integer; // 0 = free, otherwise kit must be free by here
  end;

function DefaultCompositionDirections: TCompositionDirections;
function DirectionError(const AValue: TCompositionDirections): String;

implementation

function DefaultCompositionDirections: TCompositionDirections;
begin
  Result := Default(TCompositionDirections);
  Result.Enabled := True;
  Result.FollowContour := True;
  Result.FollowBreaks := True;
  Result.FollowPairs := True;
end;

function DirectionError(const AValue: TCompositionDirections): String;
begin
  Result := '';
  if AValue.DevelopAnswer then
  begin
    if not AValue.Enabled then Exit('Enable the opening before varying its answer');
    if not AValue.FollowContour then Exit('Follow the lead line to vary its answer');
    if AValue.ReturnBar = -1 then Exit('Allow a hook return to vary its answer');
  end;
  if AValue.RequireFigure then
  begin
    if not AValue.Enabled then
      Exit('Enable the opening before requiring a repeated rhythm');
    if AValue.GuitarFocus.EndMs = 0 then
      Exit('Choose a source passage with an end time to require a repeated rhythm');
  end;
  if not AValue.Enabled then Exit;
  if AValue.RequireBreaks and not AValue.FollowBreaks then
    Exit('Requiring a backing break conflicts with ignoring breaks');
  if (AValue.GuitarFocus.StartMs < 0) or
     (AValue.GuitarFocus.EndMs < 0) or
     ((AValue.GuitarFocus.EndMs = 0) and
      ((AValue.GuitarFocus.StartMs <> 0) or (AValue.GuitarFocus.SourceId <> ''))) or
     ((AValue.GuitarFocus.EndMs > 0) and
      (AValue.GuitarFocus.EndMs <= AValue.GuitarFocus.StartMs)) then
    Exit('Guitar focus needs a nonempty source passage');
  if (AValue.ReturnBar < -1) or ((AValue.ReturnBar > 0) and
     ((AValue.ReturnBar < 3) or (AValue.ReturnBar mod 2 = 0))) then
    Exit('Return bar must be -1, 0 or an odd bar starting at 3');
  if (AValue.PhraseEndStep < 0) or (AValue.PhraseEndStep > 16) or
     (AValue.PhraseEndStep = 1) then
    Exit('Guitar phrase end must be automatic or 2..16 eighth notes');
  if (AValue.LatestEligibleStep < 0) or (AValue.LatestEligibleStep > 16) then
    Exit('Latest drum eligibility must be automatic or 1..16 eighth notes');
end;

end.
