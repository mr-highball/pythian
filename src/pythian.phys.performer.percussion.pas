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
unit pythian.phys.performer.percussion;

{$mode delphi}
{$H+}

interface

uses
  pythian.percussion,
  pythian.phys.drum.types;

{ Offline biomechanical drummer kinematics planner:
  Transforms raw scored percussion hits into physically realized strikes by
  modeling per-limb state (RightHand, LeftHand, KickFoot, HatFoot):
    1. Wide inter-onset intervals -> full stick lift for decisive accent impact
    2. Close trailing non-accent hits after a heavy impact -> physical rebound
       shadow (naturally softer ghost/tap contrast)
    3. Rapid consecutive runs (fills, rolls, 16th hats/kicks) -> rebound-energy
       velocity coupling + speed ceiling + alternating L/R hand asymmetry +
       bounded deterministic wiggle, while preserving intentional Moeller
       downbeat accents and fill crescendos
    4. Physical hi-hat open/closed choke detection & strike-radius placement }
function PlanBiomechanicalPercussion(const AHits: TPhysicalDrumHitInputs;
  const ARig: TPhysicalDrumRig; const ASampleRate: Integer;
  const ATotalFrames: Int64; const ASeed: Cardinal): TDrumStrikeEvents;

implementation

uses
  Math;

type
  TDrumLimbState = record
    HasPrev: Boolean;
    LastSec: Double;
    LastVel01: Double;
    ReboundEnergy01: Double;
    RunCount: Integer;
  end;

function MixSeed(const ASeed, ASalt: Cardinal): Cardinal; inline;
var
  X: Cardinal;
begin
  X := ASeed xor ASalt;
  if X = 0 then X := $9E3779B9;
  X := X xor (X shl 13);
  X := X xor (X shr 17);
  X := X xor (X shl 5);
  Result := X;
end;

{ Deterministic zero-mean signed jitter in [-1.0 .. +1.0] }
function SignedJitter(const ASeed, ASalt: Cardinal): Double; inline;
begin
  Result := (Double(MixSeed(ASeed, ASalt) and $00FFFFFF) / Double($00800000)) - 1.0;
end;

function Clamp01(const V: Double): Double; inline;
begin
  if V < 0.0 then Result := 0.0
  else if V > 1.0 then Result := 1.0
  else Result := V;
end;

function BeaterBaseHardness(const AMat: TDrumBeaterMaterial): Double;
begin
  case AMat of
    dbmFelt:       Result := 0.42;
    dbmWoodTip:    Result := 0.72;
    dbmNylonTip:   Result := 0.82;
    dbmPlastic:    Result := 0.88;
    dbmWireBrush:  Result := 0.24;
    dbmHandPalm:   Result := 0.30;
    dbmSoftMallet: Result := 0.20;
  else
    Result := 0.55;
  end;
end;

function PlanBiomechanicalPercussion(const AHits: TPhysicalDrumHitInputs;
  const ARig: TPhysicalDrumRig; const ASampleRate: Integer;
  const ATotalFrames: Int64; const ASeed: Cardinal): TDrumStrikeEvents;
var
  N, I, J, LLimbIdx, LHand: Integer;
  LRate, LHitSec, LDeltaSec, LNextDeltaSec: Double;
  LScoreVel, LHuman, LWindup, LCouple, LTargetVel, LWiggle, LHandBias: Double;
  LRadius, LHardness, LRimshot, LHatOpen, LShiftMs: Double;
  LIsMetricAccent, LIsBackbeat, LIsChoke, LIsAnalog, LInReboundShadow: Boolean;
  { Per-limb tracking: 0=RightHand, 1=LeftHand, 2=KickFoot, 3=HatFoot }
  LLimbs: array[0..3] of TDrumLimbState;
  { Per-piece rapid-run tracking so snare rolls & hat runs equalize cleanly }
  LPiecePrevSec: array[TPercussionKind] of Double;
  LPiecePrevVel: array[TPercussionKind] of Double;
  LPieceRebound: array[TPercussionKind] of Double;
  LPieceHandParity: array[TPercussionKind] of Integer;
  LLastOpenHatSec: Double;
  LKind: TPercussionKind;
  LKit: TPercussionCharacter;
  LOutFrame: Int64;
  LTmp: TDrumStrikeEvent;
begin
  Result := nil;
  N := Length(AHits);
  if (N = 0) or (ASampleRate <= 0) then Exit;

  LRate := Double(ASampleRate);
  SetLength(Result, N);

  for I := 0 to 3 do LLimbs[I] := Default(TDrumLimbState);
  for LKind := Low(TPercussionKind) to High(TPercussionKind) do
  begin
    LPiecePrevSec[LKind] := -10.0;
    LPiecePrevVel[LKind] := 0.65;
    LPieceRebound[LKind] := 0.65;
    LPieceHandParity[LKind] := 0;
  end;
  LLastOpenHatSec := -10.0;

  for I := 0 to N - 1 do
  begin
    LKind := AHits[I].Piece;
    if ARig.KitOverride >= 0 then
      LKit := TPercussionCharacter(ARig.KitOverride)
    else
      LKit := AHits[I].Kit;
    LIsAnalog := (LKit = pcAnalog808);
    LHuman := Clamp01(ARig.Performer.HumanFeel01);
    if LIsAnalog then
      LHuman := Min(LHuman, 0.25);

    LHitSec := Double(AHits[I].Frame) / LRate;
    LScoreVel := Clamp01(Double(Max(1, Min(127, AHits[I].Velocity))) / 127.0);

    { Look ahead slightly to find the gap to the next hit on the same piece }
    LNextDeltaSec := 1.0;
    for J := I + 1 to Min(N - 1, I + 8) do
      if AHits[J].Piece = LKind then
      begin
        LNextDeltaSec := Max(0.0, (Double(AHits[J].Frame) / LRate) - LHitSec);
        Break;
      end;

    LDeltaSec := LHitSec - LPiecePrevSec[LKind];
    if LPiecePrevSec[LKind] < 0.0 then LDeltaSec := 1.0;

    { Determine limb & alternating hand assignment }
    if LKind = pkKick then
    begin
      LLimbIdx := 2;
      LHand := 2;
    end
    else if LKind in [pkClosedHat, pkOpenHat, pkRide] then
    begin
      if (LDeltaSec <= ARig.Performer.RapidRunThresholdSec) and (not LIsAnalog) then
      begin
        LPieceHandParity[LKind] := 1 - LPieceHandParity[LKind];
        LHand := LPieceHandParity[LKind];
      end
      else
      begin
        LPieceHandParity[LKind] := 0;
        LHand := 0; // Right hand leads steady hats/ride
      end;
      LLimbIdx := LHand;
    end
    else
    begin
      { Snare, tom, clap, rim, cowbell: alternate L/R hands during rapid runs! }
      if (LDeltaSec <= ARig.Performer.RapidRunThresholdSec * 1.25) and (not LIsAnalog) then
      begin
        LPieceHandParity[LKind] := 1 - LPieceHandParity[LKind];
        LHand := LPieceHandParity[LKind];
      end
      else
      begin
        { Backbeat snare lands naturally on left hand (1), fills/accents alternate }
        if LKind = pkSnare then LHand := 1 else LHand := 0;
        LPieceHandParity[LKind] := LHand;
      end;
      LLimbIdx := LHand;
    end;

    LIsMetricAccent := (AHits[I].StepInBar mod 4 = 0);
    LIsBackbeat := (LKind = pkSnare) and ((AHits[I].StepInBar = 4) or (AHits[I].StepInBar = 12) or
                                          (AHits[I].StepInBar = 2) or (AHits[I].StepInBar = 6));

    { 1) Spaced-out impact wind-up vs. Post-accent rebound shadow }
    LTargetVel := LScoreVel;
    LWindup := 1.0;
    LInReboundShadow := False;
    if LDeltaSec >= 0.34 then
    begin
      { Wide spacing: stick/beater has full height for decisive accent impact }
      LWindup := 1.0 + 0.09 * LHuman * Clamp01((LDeltaSec - 0.34) / 0.45);
      if LNextDeltaSec >= 0.30 then
        LWindup := LWindup + 0.04 * LHuman; // Isolated accent hits with extra authority
    end
    else if (LDeltaSec > 0.0) and (LDeltaSec < ARig.Performer.AccentRecoverySec) and
            (LPiecePrevVel[LKind] >= 0.74) and (not LIsMetricAccent) and (not LIsBackbeat) and
            (not AHits[I].IsFillBar) then
    begin
      { Closely-trailing hit right after a heavy strike lands in the rebound shadow
        -> naturally softer tap/ghost note contrast (never pulled back up by rapid-run coupling)! }
      LInReboundShadow := True;
      LWindup := 1.0 - 0.24 * LHuman * Clamp01((LPiecePrevVel[LKind] - 0.55) / 0.45) *
        (1.0 - LDeltaSec / Max(0.05, ARig.Performer.AccentRecoverySec));
    end;
    LTargetVel := LTargetVel * LWindup;

    { 2) Rapid consecutive runs: rebound energy velocity coupling + speed ceiling }
    if (not LInReboundShadow) and (LDeltaSec > 0.0) and (LDeltaSec <= ARig.Performer.RapidRunThresholdSec) then
    begin
      LCouple := ARig.Performer.RapidCoupling01 * LHuman *
        (1.0 - 0.45 * (LDeltaSec / Max(0.05, ARig.Performer.RapidRunThresholdSec)));
      { Preserve intentional Moeller downbeat accents, backbeats, and big fill crescendos }
      if LIsMetricAccent or LIsBackbeat or (LScoreVel - LPiecePrevVel[LKind] >= 0.26) then
        LCouple := LCouple * 0.32;
      if AHits[I].IsFillBar and (LScoreVel > LPieceRebound[LKind]) then
        LCouple := LCouple * 0.40;
      LTargetVel := (1.0 - LCouple) * LTargetVel + LCouple * LPieceRebound[LKind];

      { Physical repetition-rate ceiling at very rapid speeds (< 95 ms) }
      if (LDeltaSec < 0.095) and (not LIsAnalog) then
        LTargetVel := Min(LTargetVel, 0.82 + 0.18 * (LDeltaSec / 0.095));
    end;

    { 3) Alternating L/R hand micro-asymmetry + deterministic bounded wiggle }
    LWiggle := SignedJitter(ASeed xor AHits[I].Seed, Cardinal(I + 1) * 2654435761) *
      ARig.Performer.WiggleAmount01 * LHuman;
    if (LHand = 1) and (LKind <> pkSnare) then
      LHandBias := -0.55 * ARig.Performer.HandAsymmetry01 * LHuman
    else if (LHand = 0) and (LKind = pkSnare) and (LDeltaSec <= ARig.Performer.RapidRunThresholdSec) then
      LHandBias := +0.35 * ARig.Performer.HandAsymmetry01 * LHuman
    else if (LHand = 1) and (LKind = pkSnare) and (LDeltaSec <= ARig.Performer.RapidRunThresholdSec) then
      LHandBias := -0.45 * ARig.Performer.HandAsymmetry01 * LHuman
    else
      LHandBias := 0.0;

    LTargetVel := Clamp01(LTargetVel * (1.0 + LWiggle + LHandBias));
    if LTargetVel < 0.08 then LTargetVel := 0.08;

    { 4) Strike radius r/R (center=fat fundamental; off-center=woody overtones) }
    if LKind = pkKick then
      LRadius := Clamp01(0.08 + 0.06 * (1.0 - LTargetVel))
    else if LKind in [pkClosedHat, pkOpenHat, pkRide] then
    begin
      { Bow (0.42) on steady groove, edge/wash (0.72) on loud open/peak hits, bell (0.22) on loud ride }
      if LKind = pkRide then
        LRadius := IfThen(AHits[I].IsPeakBar and (LTargetVel > 0.78), 0.22, 0.48 + 0.14 * LTargetVel)
      else if LKind = pkOpenHat then
        LRadius := Clamp01(0.60 + 0.20 * LTargetVel + 0.06 * SignedJitter(ASeed, Cardinal(I) * 2246822519) * LHuman)
      else
        LRadius := Clamp01(0.38 + 0.16 * LTargetVel + 0.05 * IfThen(LHand = 1, 1.0, -0.5) * LHuman);
    end
    else
    begin
      { Snare / Tom / Hand: strong accents hit near center (0.10..0.18), soft ghosts hit off-center (0.28..0.46) }
      LRadius := Clamp01(0.10 + 0.34 * Power(1.0 - LTargetVel, 1.2) +
        0.06 * IfThen(LHand = 1, 0.7, -0.4) * LHuman +
        0.05 * SignedJitter(ASeed xor AHits[I].Seed, Cardinal(I + 7) * 3266489917) * LHuman);
    end;

    { 5) Beater hardness & rimshot blend }
    if LKind = pkKick then
      LHardness := Clamp01(BeaterBaseHardness(ARig.KickBeater) * (0.75 + 0.35 * LTargetVel))
    else
      LHardness := Clamp01(BeaterBaseHardness(ARig.SnareStick) * (0.72 + 0.38 * LTargetVel));

    LRimshot := 0.0;
    if (LKind = pkSnare) and (not LIsAnalog) and (ARig.SnareStick in [dbmWoodTip, dbmNylonTip]) and
       (LTargetVel >= 0.80) and (LDeltaSec >= 0.22) and (LIsBackbeat or AHits[I].IsPeakBar) then
      LRimshot := Clamp01((LTargetVel - 0.76) / 0.24) * IfThen(LKit = pcLiveRock, 0.72, 0.42);

    { 6) Hi-Hat openness & physical choke detection }
    LIsChoke := False;
    if LKind = pkOpenHat then
    begin
      LHatOpen := Clamp01(0.65 + 0.30 * ARig.HatWash01 + 0.15 * LTargetVel);
      LLastOpenHatSec := LHitSec;
    end
    else if LKind = pkClosedHat then
    begin
      LHatOpen := Clamp01(0.04 + 0.18 * (1.0 - ARig.HatTightness01) + 0.10 * IfThen(AHits[I].IsPeakBar, 1.0, 0.0));
      if (LLastOpenHatSec >= 0.0) and ((LHitSec - LLastOpenHatSec) > 0.005) and
         ((LHitSec - LLastOpenHatSec) <= 0.90) then
      begin
        LIsChoke := True;
        LLastOpenHatSec := -10.0;
      end;
    end
    else
      LHatOpen := 0.0;

    { 7) Subtle deterministic micro-timing humanization (never shifts downbeat kick past +/-1.5 ms) }
    LShiftMs := SignedJitter(ASeed xor AHits[I].Seed, Cardinal(I + 19) * 1597334677) *
      ARig.Performer.MicroTimingMs * LHuman;
    if (LKind = pkKick) and LIsMetricAccent then
      LShiftMs := LShiftMs * 0.35;
    LOutFrame := AHits[I].Frame + Round((LShiftMs * 0.001) * LRate);
    if LOutFrame < 0 then LOutFrame := 0;
    if (ATotalFrames > 0) and (LOutFrame >= ATotalFrames) then LOutFrame := ATotalFrames - 1;

    Result[I].Frame := LOutFrame;
    Result[I].Piece := LKind;
    Result[I].Kit := LKit;
    Result[I].RawVelocity01 := LScoreVel;
    Result[I].EffectiveVelocity01 := LTargetVel;
    Result[I].StrikeRadius01 := LRadius;
    Result[I].BeaterHardness01 := LHardness;
    Result[I].Rimshot01 := LRimshot;
    Result[I].HatOpenness01 := LHatOpen;
    Result[I].IsChoke := LIsChoke;
    Result[I].HandIndex := LHand;
    Result[I].Seed := MixSeed(ASeed, AHits[I].Seed xor Cardinal(I * 7919));

    { Update per-piece & per-limb state }
    LPiecePrevSec[LKind] := LHitSec;
    LPiecePrevVel[LKind] := LTargetVel;
    LPieceRebound[LKind] := 0.55 * LPieceRebound[LKind] + 0.45 * LTargetVel;
    LLimbs[LLimbIdx].HasPrev := True;
    LLimbs[LLimbIdx].LastSec := LHitSec;
    LLimbs[LLimbIdx].LastVel01 := LTargetVel;
    LLimbs[LLimbIdx].ReboundEnergy01 := 0.50 * LLimbs[LLimbIdx].ReboundEnergy01 + 0.50 * LTargetVel;
    if LDeltaSec <= ARig.Performer.RapidRunThresholdSec then
      Inc(LLimbs[LLimbIdx].RunCount)
    else
      LLimbs[LLimbIdx].RunCount := 0;
  end;

  { Insertion sort by Frame in case tiny micro-timing nudged two simultaneous hits }
  for I := 1 to N - 1 do
  begin
    LTmp := Result[I];
    J := I - 1;
    while (J >= 0) and (Result[J].Frame > LTmp.Frame) do
    begin
      Result[J + 1] := Result[J];
      Dec(J);
    end;
    Result[J + 1] := LTmp;
  end;
end;

end.
