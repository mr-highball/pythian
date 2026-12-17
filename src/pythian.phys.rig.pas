(*
Copyright (c) 2026 mr-highball
SPDX-License-Identifier: LicenseRef-Pythian-NC-1.0
Pythian - noncommercial research and use with attribution.
Commercial use requires written permission. See LICENSE and NOTICE.md.
*)
unit pythian.phys.rig;

{$mode delphi}
{$H+}

interface

uses
  pythian.audio,
  pythian.phys.types,
  pythian.phys.strings.sav,
  pythian.phys.exciter.pluck,
  pythian.phys.exciter.bow,
  pythian.phys.exciter.hammer,
  pythian.phys.body.modal,
  pythian.phys.pickup,
  pythian.phys.amp.wdf,
  pythian.phys.speaker,
  pythian.phys.performer.fretted,
  pythian.phys.performer.bowed,
  pythian.phys.telemetry;

type
  TActiveStringGesture = record
    Active: Boolean;
    Event: TStringGestureEvent;
    StartSimFrame: Int64;
    EndSimFrame: Int64;
    TargetBowForceN: Double;
    TargetBowVelMs: Double;
    TargetBowBeta: Double;
    HammerPartnerIndex: Integer;
  end;

  { Unified Persistent Coupled Multi-String Physical Instrument Rig.
    Unifies ALL 5 physical-modeling phases in 100% pure headless Pascal:
      - Persistent bank of S coupled TSavPhysicalString PDEs at 48/96/192 kHz
      - Shared bidirectional TBodyModalBank (orthotropic plate + Helmholtz cavity
        or custom 3D mesh eigenmodes -> real sympathetic resonance & bridge coupling)
      - Flexible plectrum / fingertip / thumb-slap / thermal elasto-plastic bow /
        Hunt-Crossley felt hammer / quill / clavinet tangent exciters
      - Electric guitar & bass 2D nonlinear Faraday pickup -> WDF/Koren 12AX7 tube
        amp (cathode bias shift + B+ sag + Jiles-Atherton xfmr) -> nonlinear speaker
        cone breakup + closed-loop SPL-to-string acoustic feedback!
      - Clean polyphase/biquad anti-aliasing decimation back to output sample rate
      - Optional compact telemetry capture for offline inspection / CGE viewer }
  TPhysicalStringRig = class
  private
    FProfile: TPhysicalRigProfile;
    FOutputRate: Integer;
    FOversample: Integer;
    FSimRate: Integer;
    FSeed: Cardinal;
    FExpressionVersion: Integer;
    FSimFrame: Int64;
    FOutputFrame: Int64;

    FStrings: TSavStringArray;
    FPluckers: array of TPluckExciter;
    FBowers: array of TThermalElastoPlasticBow;
    FHammers: array of THuntCrossleyHammer;
    FActiveGestures: array of TActiveStringGesture;

    FBody: TBodyModalBank;
    FPickup: TMagneticPickup;
    FAmp: TWdfTubeAmp;
    FSpeaker: TPhysicalSpeakerCabinet;

    { Scheduled gesture queue sorted by StartFrame (supports both offline lookahead
      and incremental streaming admission!) }
    FGestures: TStringGestureEvents;
    FGestureCount: Integer;
    FNextGestureIdx: Integer;

    { Pooled voice ring cursor for hammered keyboard/harp chordophones }
    FPooledCourseCursor: Integer;

    { Bidirectional coupling state }
    FLastBridgeDispU, FLastBridgeDispV: Double;
    FLastFeedbackForceN: Double;
    FDirectMix, FDirectAlpha: Double;
    FFuzzTouch, FPickAlpha, FBodyAlpha: Double;
    FPickPower, FBodyPower: Double;
    FDirectLow: array[0..3] of Double;

    { Anti-aliasing decimation LPF state (when FOversample > 1) }
    FDecimL1, FDecimL2, FDecimR1, FDecimR2: Double;
    FDecimAlpha: Double;

    { Optional Phase 5 telemetry capture }
    FTelemetry: TPhysicalTelemetryWriter;
    FTelemetryStrideFrames: Integer;
    FNextTelemetryFrame: Int64;

    procedure ActivateGesture(const AEvent: TStringGestureEvent);
    procedure UpdateStringControls(const AStrIdx: Integer);
    function FuzzTouchGain(const APickupV: Double): Double; inline;
    procedure StepInternal(out ALeft, ARight: Double);
    procedure EmitTelemetrySnapshot;
  public
    constructor Create(const AProfile: TPhysicalRigProfile;
      const AOutputRate: Integer; const ASeed: Cardinal = 1;
      const AExpressionVersion: Integer = 1);
    destructor Destroy; override;

    procedure Reset;
    procedure ClearScheduledGestures;

    { Attach optional Phase 5 telemetry writer (caller owns writer lifetime) }
    procedure SetTelemetryWriter(const AWriter: TPhysicalTelemetryWriter;
      const ACaptureHz: Double = 60.0);

    { Load custom 3D mesh eigenmodes extracted by pythian.phys.body.mesh }
    procedure LoadCustomBodyModes(const AModes: TBodyEigenModes);

    { Schedule pre-planned physical gestures directly }
    procedure ScheduleGestures(const AGestures: TStringGestureEvents);
    function PlanFrettedGestures(const ANotes: TMusicalNoteRequests): TStringGestureEvents;

    { Run appropriate offline biomechanical performer planner (fretted / bowed /
      hammered) on musical note requests and schedule the resulting gestures! }
    procedure PlanAndScheduleNotes(const ANotes: TMusicalNoteRequests);

    { Advance one output-rate stereo frame (runs FOversample internal physics steps) }
    procedure ReadFrame(out ALeft, ARight: Double);

    { Convenience offline stereo block renderer }
    procedure RenderFrames(const AFrameCount: Integer;
      out ASamples: TAudioSamples);

    function TotalEnergyJ: Double;
    property Profile: TPhysicalRigProfile read FProfile;
    property OutputRate: Integer read FOutputRate;
    property SimRate: Integer read FSimRate;
    property OversampleFactor: Integer read FOversample;
    property Body: TBodyModalBank read FBody;
    property Pickup: TMagneticPickup read FPickup;
    property Amp: TWdfTubeAmp read FAmp;
    property Speaker: TPhysicalSpeakerCabinet read FSpeaker;
  end;

implementation

uses
  Math, pythian.music.articulation;

function RigSoftClip(const X: Double): Double; inline;
var
  LE: Double;
begin
  if X >= 6.0 then Exit(1.0);
  if X <= -6.0 then Exit(-1.0);
  LE := Exp(2.0 * X);
  Result := (LE - 1.0) / (LE + 1.0);
end;

constructor TPhysicalStringRig.Create(const AProfile: TPhysicalRigProfile;
  const AOutputRate: Integer; const ASeed: Cardinal;
  const AExpressionVersion: Integer);
var
  I, LCount, LGridN: Integer;
  LIsBass: Boolean;
begin
  inherited Create;
  FProfile := AProfile;
  FOutputRate := Max(24000, AOutputRate);
  FOversample := PhysicalOversampleFactor(FProfile.Quality);
  FSimRate := FOutputRate * FOversample;
  FSeed := ASeed xor $9E3779B9;
  FExpressionVersion := AExpressionVersion;

  LIsBass := FProfile.Kind in [pikElectricBassPicked, pikElectricBassFingered,
    pikElectricBassSlap, pikUprightBass, pikGuitarron, pikSoloCello, pikBowedContrabass];
  LGridN := PhysicalGridPoints(FProfile.Quality, LIsBass);

  LCount := Length(FProfile.Strings);
  SetLength(FStrings, LCount);
  SetLength(FPluckers, LCount);
  SetLength(FBowers, LCount);
  SetLength(FHammers, LCount);
  SetLength(FActiveGestures, LCount);

  for I := 0 to LCount - 1 do
  begin
    FStrings[I] := TSavPhysicalString.Create(
      FProfile.Strings[I], FProfile.Fretboard, FSimRate, LGridN, FSeed + Cardinal(I * 7919));
    FPluckers[I] := TPluckExciter.Create(FSimRate, FSeed + Cardinal(I * 1301 + 17));
    if FProfile.Bow.Enabled then
      FBowers[I] := TThermalElastoPlasticBow.Create(FProfile.Bow, FSimRate, FSeed + Cardinal(I * 2081 + 31))
    else
      FBowers[I] := nil;
    if FProfile.Hammer.Enabled then
      FHammers[I] := THuntCrossleyHammer.Create(FProfile.Hammer, FSimRate)
    else
      FHammers[I] := nil;
    FActiveGestures[I] := Default(TActiveStringGesture);
    FActiveGestures[I].HammerPartnerIndex := -1;
  end;

  FBody := TBodyModalBank.Create(FProfile.Body, FSimRate, FSeed + 101);
  if FProfile.Pickup.Enabled then
    FPickup := TMagneticPickup.Create(FProfile.Pickup, FSimRate, LCount,
      PhysicalPedalLoadOhm(FProfile.Amp))
  else
    FPickup := nil;
  if FProfile.Amp.Enabled then
    FAmp := TWdfTubeAmp.Create(FProfile.Amp, FSimRate)
  else
    FAmp := nil;
  if FProfile.Speaker.Enabled then
    FSpeaker := TPhysicalSpeakerCabinet.Create(FProfile.Speaker, FSimRate)
  else
    FSpeaker := nil;

  { Pick up the bass below the cabinet's useful range in parallel.
    Only a connected, audible amplifier and mic pair can open this path. }
  FDirectMix := PhysicalDirectLowMix(FProfile);
  FDirectAlpha := 1.0 - Exp(-2.0 * Pi * 150.0 / FSimRate);

  { In the high-gain lead rig even a fading string can saturate the
    three preamp stages. Compare the pickup's last few cycles to its
    recent sustain. Both time constants run at the simulation rate. }
  FFuzzTouch := 0;
  if (FProfile.Kind = pikElectricGuitarFuzz) and (FAmp <> nil) and
     (FSpeaker <> nil) and (FProfile.Amp.PreampStages >= 3) and
     (FProfile.Amp.FuzzPedalAmount > 0.002) then
  begin
    FFuzzTouch := Min(0.60, 2.0 * FProfile.Amp.FuzzPedalAmount) *
      Max(0.0, Min(1.0, FProfile.Amp.PickDynamics));
    FPickAlpha := 1.0 - Exp(-1.0 / (0.005 * FSimRate));
    FBodyAlpha := 1.0 - Exp(-1.0 / (0.115 * FSimRate));
  end;

  { Anti-aliasing decimation cutoff at 0.43 * OutputRate }
  FDecimAlpha := 1.0 - Exp(-2.0 * Pi * (FOutputRate * 0.43) / ToFloat64(FSimRate));
  FTelemetry := nil;
  FTelemetryStrideFrames := FSimRate div 60;
  Reset;
end;

destructor TPhysicalStringRig.Destroy;
var
  I: Integer;
begin
  FSpeaker.Free;
  FAmp.Free;
  FPickup.Free;
  FBody.Free;
  for I := 0 to High(FHammers) do FHammers[I].Free;
  for I := 0 to High(FBowers) do FBowers[I].Free;
  for I := 0 to High(FPluckers) do FPluckers[I].Free;
  for I := 0 to High(FStrings) do FStrings[I].Free;
  inherited Destroy;
end;

procedure TPhysicalStringRig.Reset;
var
  I: Integer;
begin
  FSimFrame := 0;
  FOutputFrame := 0;
  FNextGestureIdx := 0;
  FPooledCourseCursor := 0;
  FLastBridgeDispU := 0.0;
  FLastBridgeDispV := 0.0;
  FLastFeedbackForceN := 0.0;
  FPickPower := 0.0;
  FBodyPower := 0.0;
  for I := Low(FDirectLow) to High(FDirectLow) do
    FDirectLow[I] := 0.0;
  FDecimL1 := 0.0; FDecimL2 := 0.0;
  FDecimR1 := 0.0; FDecimR2 := 0.0;
  FNextTelemetryFrame := 0;

  for I := 0 to High(FStrings) do
  begin
    FStrings[I].Reset;
    FPluckers[I].Reset;
    if FBowers[I] <> nil then FBowers[I].Reset;
    if FHammers[I] <> nil then FHammers[I].Reset;
    FActiveGestures[I] := Default(TActiveStringGesture);
    FActiveGestures[I].HammerPartnerIndex := -1;
  end;
  if FBody <> nil then FBody.Reset;
  if FPickup <> nil then FPickup.Reset;
  if FAmp <> nil then FAmp.Reset;
  if FSpeaker <> nil then FSpeaker.Reset;
end;

procedure TPhysicalStringRig.ClearScheduledGestures;
begin
  FGestures := nil;
  FGestureCount := 0;
  FNextGestureIdx := 0;
end;

procedure TPhysicalStringRig.SetTelemetryWriter(const AWriter: TPhysicalTelemetryWriter;
  const ACaptureHz: Double);
begin
  FTelemetry := AWriter;
  FTelemetryStrideFrames := Max(1, Round(ToFloat64(FSimRate) / Max(1.0, ACaptureHz)));
  FNextTelemetryFrame := FSimFrame;
  if FTelemetry <> nil then
    FTelemetry.WriteHeader(FProfile, FSimRate);
end;

procedure TPhysicalStringRig.LoadCustomBodyModes(const AModes: TBodyEigenModes);
begin
  if FBody <> nil then
    FBody.LoadCustomModes(AModes);
end;

procedure TPhysicalStringRig.ScheduleGestures(const AGestures: TStringGestureEvents);
var
  I, J, LTotal: Integer;
  LTmp: TStringGestureEvent;
begin
  if Length(AGestures) = 0 then Exit;
  LTotal := FGestureCount + Length(AGestures);
  SetLength(FGestures, LTotal);
  for I := 0 to High(AGestures) do
    FGestures[FGestureCount + I] := AGestures[I];
  FGestureCount := LTotal;

  { Stable insertion sort by StartFrame (fast for near-sorted musical streams) }
  for I := 1 to FGestureCount - 1 do
  begin
    LTmp := FGestures[I];
    J := I - 1;
    while (J >= 0) and (FGestures[J].StartFrame > LTmp.StartFrame) do
    begin
      FGestures[J + 1] := FGestures[J];
      Dec(J);
    end;
    FGestures[J + 1] := LTmp;
  end;
end;

function TPhysicalStringRig.PlanFrettedGestures(const ANotes: TMusicalNoteRequests): TStringGestureEvents;
var
  LPlan: TFrettedPerformerPlanner;
begin
  LPlan := TFrettedPerformerPlanner.Create(FProfile, FOutputRate, FSeed, FExpressionVersion);
  try
    Result := LPlan.PlanGestures(ANotes);
  finally
    LPlan.Free;
  end;
end;

procedure TPhysicalStringRig.PlanAndScheduleNotes(const ANotes: TMusicalNoteRequests);
var
  LBowPlan: TBowedPerformerPlanner;
  LGest: TStringGestureEvents;
  I, LCourseCount, LCIdx: Integer;
begin
  if Length(ANotes) = 0 then Exit;

  if FProfile.ExciterFamily = pefBowed then
  begin
    LBowPlan := TBowedPerformerPlanner.Create(FProfile, FOutputRate, FSeed);
    try
      LGest := LBowPlan.PlanGestures(ANotes);
    finally
      LBowPlan.Free;
    end;
    ScheduleGestures(LGest);
  end
  else if FProfile.ExciterFamily = pefHammered then
  begin
    { Hammered keyboards (piano / harpsichord / clavinet): pool bi-cord string pairs }
    LCourseCount := Max(1, Length(FStrings) div 2);
    SetLength(LGest, Length(ANotes));
    for I := 0 to High(ANotes) do
    begin
      LCIdx := (FPooledCourseCursor mod LCourseCount) * 2;
      Inc(FPooledCourseCursor);
      LGest[I] := Default(TStringGestureEvent);
      LGest[I].StartFrame := ANotes[I].StartFrame;
      LGest[I].EndFrame := Max(ANotes[I].StartFrame + FOutputRate div 30, ANotes[I].EndFrame);
      LGest[I].StringIndex := LCIdx;
      LGest[I].MidiNote := ANotes[I].MidiNote;
      LGest[I].FretIndex := 0.0;
      LGest[I].SlideFromFret := -1.0;
      LGest[I].Velocity01 := Max(0.08, Min(1.0, ANotes[I].Velocity01));
      if FProfile.Hammer.IsQuill then LGest[I].Articulation := saQuillPluck
      else if FProfile.Hammer.IsTangent then LGest[I].Articulation := saTangentStrike
      else LGest[I].Articulation := saHammerStrike;
      LGest[I].ExcitePosRatio := FProfile.Hammer.StrikeRatio;
    end;
    ScheduleGestures(LGest);
  end
  else
  begin
    LGest := PlanFrettedGestures(ANotes);
    ScheduleGestures(LGest);
  end;
end;

procedure TPhysicalStringRig.ActivateGesture(const AEvent: TStringGestureEvent);
var
  LS, LPartner: Integer;
  LPos, LReleasePos: Double;
  LStrokeSeed: Cardinal;
  LCarrySlide: Boolean;
begin
  LS := AEvent.StringIndex;
  if (LS < 0) or (LS >= Length(FStrings)) then Exit;

  { Read the departing hand before replacing the gesture. A decaying tail
    may still be active long after the player has lifted the finger. }
  LReleasePos := 0.0;
  LCarrySlide := False;
  if (AEvent.Articulation in [saPullOff, saSlideLegato]) and
     FActiveGestures[LS].Active and (FStrings[LS].StopRatio > 0.0) and
     (FActiveGestures[LS].Event.Articulation <> saDampRest) and
     FrettedLegatoGap(ToFloat64(AEvent.StartFrame - FActiveGestures[LS].Event.EndFrame) /
       ToFloat64(FOutputRate)) then
  begin
    if (AEvent.Articulation = saPullOff) and
       (FActiveGestures[LS].Event.FretIndex > AEvent.FretIndex) then
      LReleasePos := FStrings[LS].StopRatio;
    LCarrySlide := (AEvent.Articulation = saSlideLegato) and
      (AEvent.SlideDurationSec > 0.005) and
      (Abs(AEvent.SlideFromFret - FActiveGestures[LS].Event.FretIndex) < 0.01);
  end;

  FActiveGestures[LS].Active := True;
  FActiveGestures[LS].Event := AEvent;
  FActiveGestures[LS].StartSimFrame := AEvent.StartFrame * Int64(FOversample);
  FActiveGestures[LS].EndSimFrame := AEvent.EndFrame * Int64(FOversample);
  FActiveGestures[LS].HammerPartnerIndex := -1;

  if AEvent.Articulation = saDampRest then
  begin
    FActiveGestures[LS].TargetBowForceN := 0.0;
    FActiveGestures[LS].TargetBowVelMs := 0.0;
    Exit;
  end;

  { Hammered keyboards dynamically retune their allocated bi-cord unison choir }
  if FProfile.ExciterFamily = pefHammered then
  begin
    FStrings[LS].Reset;
    FStrings[LS].RetuneOpenMidi(AEvent.MidiNote);
    LPartner := -1;
    if (LS + 1 < Length(FStrings)) and
       (FProfile.Strings[LS + 1].CoupledCourseGroup = FProfile.Strings[LS].CoupledCourseGroup) and
       (FProfile.Strings[LS].CoupledCourseGroup >= 0) then
    begin
      LPartner := LS + 1;
      FStrings[LPartner].Reset;
      FStrings[LPartner].RetuneOpenMidi(AEvent.MidiNote);
      FActiveGestures[LPartner].Active := True;
      FActiveGestures[LPartner].Event := AEvent;
      FActiveGestures[LPartner].StartSimFrame := FActiveGestures[LS].StartSimFrame;
      FActiveGestures[LPartner].EndSimFrame := FActiveGestures[LS].EndSimFrame;
      FActiveGestures[LS].HammerPartnerIndex := LPartner;
    end;
    if FHammers[LS] <> nil then
      FHammers[LS].TriggerStrike(AEvent.Velocity01, AEvent.ExcitePosRatio);
    Exit;
  end;

  if AEvent.Articulation in [saBowDown, saBowUp, saBowLegato, saSpiccato] then
  begin
    FActiveGestures[LS].TargetBowForceN := AEvent.BowForceN;
    FActiveGestures[LS].TargetBowVelMs := AEvent.BowVelocityMs;
    FActiveGestures[LS].TargetBowBeta := AEvent.ExcitePosRatio;
    Exit;
  end;

  { A connected slide moves the stop on a ringing string. Standalone
    slides still need the initial stroke below. }
  if LCarrySlide then Exit;

  { Plucked / fretted / slapped / hammered-on string excitation }
  LPos := Max(0.06, Min(0.92, 1.0 - AEvent.ExcitePosRatio));
  { Ensure pluck coordinate lies cleanly inside speaking segment ahead of stopped fret! }
  if AEvent.FretIndex > 0.5 then
  begin
    LPos := Max(1.0 - Power(2.0, -AEvent.FretIndex / 12.0) + 0.05, LPos);
    if LPos > 0.94 then LPos := 0.94;
  end;
  if AEvent.Articulation = saHammerOn then
    LPos := Max(0.05, Min(0.84, 1.0 - Power(2.0, -AEvent.FretIndex / 12.0) + 0.025));

  { The departing fingertip flicks the newly exposed string at its old stop. }
  if LReleasePos > 0.0 then
    LPos := LReleasePos;

  LStrokeSeed := 0;
  if FProfile.PickClock.ByFrame and (AEvent.Articulation in [saPickDown, saPickUp]) then
  begin
    if (FProfile.PickClock.Origin < 0) or (AEvent.StartFrame < 0) or
       (AEvent.StartFrame > High(Int64) - FProfile.PickClock.Origin) then
      raise EAudio.Create('Invalid physical pick frame');
    LStrokeSeed := PhysicalPickSeed(FSeed, FProfile.PickClock.Origin + AEvent.StartFrame,
      AEvent.MidiNote, LS, AEvent.Articulation);
  end;
  if AEvent.Articulation = saSlideLegato then
    FPluckers[LS].Trigger(saPickDown, LPos, Max(0.35, AEvent.Velocity01 * 0.65),
      AEvent.PickAngleRad, FStrings[LS].Spec.TensionN)
  else
    FPluckers[LS].Trigger(AEvent.Articulation, LPos, AEvent.Velocity01,
      AEvent.PickAngleRad, FStrings[LS].Spec.TensionN, LStrokeSeed);
end;

procedure TPhysicalStringRig.UpdateStringControls(const AStrIdx: Integer);
var
  LG: ^TActiveStringGesture;
  LElapsedSec, LDurSec, LFrac, LFret, LBend, LVib, LVibEnv, LStopF, LHarm, LPalm, LExtraDamp, LRelSec: Double;
  LBowEnv, LBowF, LBowV: Double;
begin
  LG := @FActiveGestures[AStrIdx];
  if not LG^.Active then
  begin
    if not FStrings[AStrIdx].Spec.IsSympathetic then
      FStrings[AStrIdx].SetLeftHandState(0.0, 0.0, 0.0, 0.0, 0.0, 0.0);
    Exit;
  end;

  LElapsedSec := ToFloat64(FSimFrame - LG^.StartSimFrame) / ToFloat64(FSimRate);
  LDurSec := Max(0.02, ToFloat64(LG^.EndSimFrame - LG^.StartSimFrame) / ToFloat64(FSimRate));
  LFrac := Max(0.0, Min(1.0, LElapsedSec / LDurSec));

  { Continuous slide interpolation on SAME string (excites wound-string slide squeaks!) }
  LFret := LG^.Event.FretIndex;
  if (LG^.Event.SlideFromFret >= 0.0) and (LG^.Event.SlideDurationSec > 0.005) and
     (LElapsedSec < LG^.Event.SlideDurationSec) then
  begin
    LFret := LG^.Event.SlideFromFret +
      (LG^.Event.FretIndex - LG^.Event.SlideFromFret) * (LElapsedSec / LG^.Event.SlideDurationSec);
  end;

  { Physical Kirchhoff tension bend trajectory }
  LBend := LG^.Event.BendSemitones;
  if LG^.Event.HasPitchMotion then
    LBend := MusicPitchOffset(LG^.Event.PitchCents, LFrac)
  else if Abs(LG^.Event.TargetBendSemitones - LG^.Event.BendSemitones) > 0.01 then
  begin
    if LFrac <= LG^.Event.BendStartFrac then
      LBend := LG^.Event.BendSemitones
    else if LFrac < LG^.Event.BendPeakFrac then
      LBend := LG^.Event.BendSemitones +
        (LG^.Event.TargetBendSemitones - LG^.Event.BendSemitones) *
        Sin(0.5 * Pi * (LFrac - LG^.Event.BendStartFrac) /
            Max(0.02, LG^.Event.BendPeakFrac - LG^.Event.BendStartFrac))
    else
      LBend := LG^.Event.TargetBendSemitones;
  end;

  { Expressive delayed left-hand vibrato (real fret/tension modulation) }
  LVib := 0.0;
  if (LG^.Event.VibratoDepthCents > 0.1) and (LElapsedSec > LG^.Event.VibratoDelaySec) then
  begin
    LVibEnv := Min(1.0, (LElapsedSec - LG^.Event.VibratoDelaySec) / 0.18);
    LVib := (LG^.Event.VibratoDepthCents / 100.0) * LVibEnv *
      Sin(2.0 * Pi * LG^.Event.VibratoRateHz * (LElapsedSec - LG^.Event.VibratoDelaySec));
  end;

  if FProfile.Fretboard.Fretted then
  begin
    { Finger vibrato can release back to the fret. A measured pitch
      curve has its own signed center and may also go below it. }
    if LG^.Event.HasPitchMotion then LBend := LBend + LVib
    else LBend := Max(0.0, LBend + LVib);
  end
  else if LFret >= 0.3 then
    LFret := Max(0.0, LFret + LVib); { On fretless violin/cello, vibrato rolls fingertip position! }

  LHarm := 0.0;
  if LG^.Event.Articulation = saNaturalHarmonic then
  begin
    if LElapsedSec < 0.045 then LHarm := 1.0
    else LHarm := 0.0;
    LStopF := 0.0;
  end
  else if LFret > 0.02 then
    LStopF := 1.0
  else
    LStopF := 0.0;

  LPalm := LG^.Event.PalmMuteAmount;
  LExtraDamp := 0.0;

  { Note-off damper behavior (releases cleanly while preserving natural acoustic tail) }
  if FSimFrame >= LG^.EndSimFrame then
  begin
    if FProfile.ExciterFamily = pefBowed then
    begin
      { Bow lifts off string cleanly after EndFrame -> string rings out naturally! }
      if FBowers[AStrIdx] <> nil then
        FBowers[AStrIdx].Step(FStrings[AStrIdx], 0.0, 0.0, LG^.TargetBowBeta);
      if (FSimFrame - LG^.EndSimFrame) > (FSimRate div 2) then
        LG^.Active := False;
    end
    else if FProfile.ExciterFamily = pefHammered then
    begin
      if not FProfile.Hammer.SustainPedal then
        LExtraDamp := 0.38;
    end
    else
    begin
      { Guitar/Bass note-off: crisp left-hand mute on damped rests & rapid riffs;
        [v54-SYN-01] smooth natural phrase-final ring-out when ending into open space! }
      if (LG^.Event.Articulation = saDampRest) or LG^.Event.MuteAtEnd then
      begin
        LExtraDamp := 0.88;
        if (FSimFrame - LG^.EndSimFrame) > (FSimRate div 4) then
          LG^.Active := False;
      end
      else if LG^.Event.PhraseFinal then
      begin
        LRelSec := ToFloat64(FSimFrame - LG^.EndSimFrame) / ToFloat64(FSimRate);
        if LRelSec > 0.16 then
        begin
          if (FPickup <> nil) and (FProfile.Body.CavityVolumeM3 <= 0.0) then
          begin
            { Gradual electric guitar finger/amp ring-out (no abrupt 62ms chop!) }
            LExtraDamp := Min(0.24, 0.08 + (LRelSec - 0.16) * 0.14);
            if LRelSec > 1.75 then
              LG^.Active := False;
          end
          else
          begin
            LExtraDamp := Min(0.18, 0.05 + (LRelSec - 0.16) * 0.10);
            if LRelSec > 2.2 then
              LG^.Active := False;
          end;
        end;
      end
      else if (FPickup <> nil) and (FProfile.Body.CavityVolumeM3 <= 0.0) then
      begin
        { Start releasing on the requested frame. Increase finger contact
          gradually so a short gap retains some resonance into the next pick. }
        LRelSec := ToFloat64(FSimFrame - LG^.EndSimFrame) / ToFloat64(FSimRate);
        LExtraDamp := 0.56 * Min(1.0, LRelSec / 0.080);
        if LRelSec > 0.75 then
          LG^.Active := False;
      end
      else if (FSimFrame - LG^.EndSimFrame) > (FSimRate div 16) then
      begin
        LExtraDamp := 0.22;
        if (FSimFrame - LG^.EndSimFrame) > (FSimRate * 2) then
          LG^.Active := False;
      end;
    end;
  end
  else if (FProfile.ExciterFamily = pefBowed) and (FBowers[AStrIdx] <> nil) then
  begin
    { Expressive bow stroke envelope: smooth 28 ms attack catch -> rich sustain -> gentle taper }
    if LElapsedSec < 0.028 then
      LBowEnv := 0.25 + 0.75 * (LElapsedSec / 0.028)
    else if LG^.Event.Articulation = saSpiccato then
      LBowEnv := Max(0.0, Sin(Pi * Min(1.0, LFrac * 1.4)))
    else if LFrac > 0.88 then
      LBowEnv := Max(0.20, 1.0 - (LFrac - 0.88) / 0.14)
    else
      LBowEnv := 1.0;

    LBowF := LG^.TargetBowForceN * LBowEnv;
    LBowV := LG^.TargetBowVelMs * (0.40 + 0.60 * LBowEnv);
    FBowers[AStrIdx].Step(FStrings[AStrIdx], LBowF, LBowV, LG^.TargetBowBeta);
  end;

  { Bring the pick into contact over the first fifth of its approach.
    Damping acts on the vibrating string before pickup and amplifier.
    The following gesture supplies its own fresh excitation. }
  if (FProfile.PickSeparation > 0.0) and (LG^.Event.PreparePickFrames > 0) and
     IsPhysicalPickSeparationKind(FProfile.Kind) and (FSimFrame < LG^.EndSimFrame) and
     (LG^.EndSimFrame - FSimFrame <= Int64(LG^.Event.PreparePickFrames) * FOversample) then
    LExtraDamp := Min(1.0, 5.0 * (1.0 - (LG^.EndSimFrame - FSimFrame) /
      (Int64(LG^.Event.PreparePickFrames) * FOversample)));

  FStrings[AStrIdx].SetLeftHandState(LFret, LStopF, LBend, LHarm, LPalm, LExtraDamp);
end;

function TPhysicalStringRig.FuzzTouchGain(const APickupV: Double): Double;
const
  { Refer both readings to the same floor so the gain returns to unity
    in silence. Limit a fresh pick to at most 1.45 times the mic level. }
  FloorPower = 0.00001;
var
  LRatio: Double;
begin
  FPickPower := FPickPower + FPickAlpha * (Sqr(APickupV) - FPickPower);
  FBodyPower := FBodyPower + FBodyAlpha * (FPickPower - FBodyPower);
  LRatio := Sqrt((FPickPower + FloorPower) / (FBodyPower + FloorPower));
  Result := 1.0 + FFuzzTouch * (Min(1.75, LRatio) - 1.0);
end;

procedure TPhysicalStringRig.StepInternal(out ALeft, ARight: Double);
var
  I, LPartner: Integer;
  LSumBridgeFu, LSumBridgeFv, LStrFu, LStrFv: Double;
  LBodyDispU, LBodyDispV, LBodyMicL, LBodyMicR: Double;
  LPickupV, LAmpV, LSpkL, LSpkR, LFeedN, LDirect, LTouch: Double;
  LCurOutFrame: Int64;
begin
  LCurOutFrame := FSimFrame div Int64(FOversample);
  while (FNextGestureIdx < FGestureCount) and
        (FGestures[FNextGestureIdx].StartFrame <= LCurOutFrame) do
  begin
    ActivateGesture(FGestures[FNextGestureIdx]);
    Inc(FNextGestureIdx);
  end;

  LSumBridgeFu := 0.0;
  LSumBridgeFv := 0.0;

  { 1. Update controls, exciters, SPL feedback & advance ALL S coupled SAV strings }
  for I := 0 to High(FStrings) do
  begin
    UpdateStringControls(I);

    if FPluckers[I].Active then
      FPluckers[I].Step(FStrings[I]);

    if (FHammers[I] <> nil) and FHammers[I].Active then
    begin
      LPartner := FActiveGestures[I].HammerPartnerIndex;
      if (LPartner >= 0) and (LPartner < Length(FStrings)) then
        FHammers[I].Step(FStrings[I], FStrings[LPartner])
      else
        FHammers[I].Step(FStrings[I], nil);
    end;

    { Closed-loop acoustic speaker SPL-to-string feedback for electric guitars!
      Only blooms on actively held notes (after initial pick transient) and cuts off
      immediately on note-off/rest when the player's hand damps the string. }
    if (Abs(FLastFeedbackForceN) > 1e-9) and FActiveGestures[I].Active and
       (FSimFrame < FActiveGestures[I].EndSimFrame) and
       ((FSimFrame - FActiveGestures[I].StartSimFrame) > (FSimRate div 8)) and
       (not FStrings[I].Spec.IsSympathetic) then
      FStrings[I].AddForceAtRatio(0.62, FLastFeedbackForceN, FLastFeedbackForceN * 0.25, 0.0);

    { Bidirectional bridge exchange: pass live body bridge displacement IN, get string force OUT.
      Damped/unplayed strings on solid-body electrics and non-pedaled pianos stay O(1) quiescent
      while acoustic guitars, sitar sympathetic taraf strings, violins & pedaled pianos receive
      full live bridge coupling across every string! }
    if FStrings[I].IsQuiescent and (not FActiveGestures[I].Active) and
       (not FStrings[I].Spec.IsSympathetic) and
       (((FPickup <> nil) and (FProfile.Body.CavityVolumeM3 <= 0.0)) or
        ((FProfile.ExciterFamily = pefHammered) and (not FProfile.Hammer.SustainPedal))) then
    begin
      LStrFu := 0.0;
      LStrFv := 0.0;
    end
    else
      FStrings[I].Step(FLastBridgeDispU, FLastBridgeDispV, LStrFu, LStrFv);
    LSumBridgeFu := LSumBridgeFu + LStrFu;
    LSumBridgeFv := LSumBridgeFv + LStrFv;
  end;

  { 2. Step coupled 3D orthotropic body + Helmholtz air cavity modal bank }
  FBody.Step(LSumBridgeFu, LSumBridgeFv, LBodyDispU, LBodyDispV, LBodyMicL, LBodyMicR);
  FLastBridgeDispU := LBodyDispU;
  FLastBridgeDispV := LBodyDispV;

  { 3. Electric signal chain (2D nonlinear pickup -> WDF tube amp -> physical speaker + SPL feedback) }
  if FPickup <> nil then
  begin
    LPickupV := FPickup.ProcessStrings(FStrings);
    if FAmp <> nil then
      LAmpV := FAmp.ProcessSample(LPickupV)
    else
      LAmpV := LPickupV;

    if FSpeaker <> nil then
      FSpeaker.ProcessSample(LAmpV, LSpkL, LSpkR, LFeedN)
    else
    begin
      LSpkL := LAmpV;
      LSpkR := LAmpV;
      LFeedN := 0.0;
    end;
    FLastFeedbackForceN := LFeedN;
    if FFuzzTouch > 0 then
    begin
      { Link the two microphones. Leave the force back into the
        vibrating string, the dry body and the amp circuit alone. }
      LTouch := FuzzTouchGain(LPickupV);
      LSpkL := LSpkL * LTouch;
      LSpkR := LSpkR * LTouch;
    end;
    if FDirectMix > 0.0 then
    begin
      { Four RC sections keep pick noise and drive on the cabinet path.
        The direct feed never excites the acoustic feedback loop. }
      LDirect := LPickupV;
      for I := Low(FDirectLow) to High(FDirectLow) do
      begin
        FDirectLow[I] := FDirectLow[I] + FDirectAlpha * (LDirect - FDirectLow[I]);
        LDirect := FDirectLow[I];
      end;
      LDirect := RigSoftClip(5.0 * LDirect) * FProfile.Amp.MasterLevel;
      LSpkL := LSpkL + FDirectMix * (LDirect - LSpkL);
      LSpkR := LSpkR + FDirectMix * (LDirect - LSpkR);
    end;
    { Blend subtle acoustic body air (significant on hollowbody jazz guitar!) + amplified cabinet }
    ALeft := LSpkL + LBodyMicL;
    ARight := LSpkR + LBodyMicR;
  end
  else
  begin
    FLastFeedbackForceN := 0.0;
    ALeft := LBodyMicL;
    ARight := LBodyMicR;
  end;

  if (FTelemetry <> nil) and (FSimFrame >= FNextTelemetryFrame) then
  begin
    EmitTelemetrySnapshot;
    Inc(FNextTelemetryFrame, FTelemetryStrideFrames);
  end;

  Inc(FSimFrame);
end;

procedure TPhysicalStringRig.EmitTelemetrySnapshot;
var
  LFrame: TPhysicalTelemetryFrame;
  S, J, LN, LCount: Integer;
  LMaxFret, LEnergy: Double;
begin
  LCount := Length(FStrings);
  if LCount = 0 then Exit;
  LN := FStrings[0].GridCount;
  LFrame := Default(TPhysicalTelemetryFrame);
  LFrame.TimeSeconds := ToFloat64(FSimFrame) / ToFloat64(FSimRate);
  LFrame.StringCount := LCount;
  LFrame.GridPointsPerString := LN;
  SetLength(LFrame.StringDisplacementU, LCount * LN);
  SetLength(LFrame.StringDisplacementV, LCount * LN);

  LMaxFret := 0.0;
  LEnergy := 0.0;
  for S := 0 to LCount - 1 do
  begin
    if FStrings[S].LastMaxFretForce > LMaxFret then
      LMaxFret := FStrings[S].LastMaxFretForce;
    LEnergy := LEnergy + FStrings[S].ComputeEnergyJ;
    for J := 0 to LN - 1 do
    begin
      LFrame.StringDisplacementU[S * LN + J] := FStrings[S].GetDispU(J);
      LFrame.StringDisplacementV[S * LN + J] := FStrings[S].GetDispV(J);
    end;
  end;
  LFrame.FretContactForceMax := LMaxFret;
  LFrame.TotalEnergyJ := LEnergy;
  LFrame.BridgeVelocityU := FBody.BridgeVelU;
  LFrame.BridgeVelocityV := FBody.BridgeVelV;
  if FPickup <> nil then LFrame.PickupVoltage := FPickup.LastVoltage;
  if FAmp <> nil then LFrame.AmpRailVoltageFrac := FAmp.RailVoltageFrac else LFrame.AmpRailVoltageFrac := 1.0;
  if FSpeaker <> nil then LFrame.SpeakerExcursionM := FSpeaker.LastExcursionM;

  FTelemetry.WriteFrame(LFrame);
end;

procedure TPhysicalStringRig.ReadFrame(out ALeft, ARight: Double);
var
  K: Integer;
  LL, LR: Double;
begin
  if FOversample <= 1 then
  begin
    StepInternal(LL, LR);
    ALeft := RigSoftClip(LL * FProfile.OutputTrimGain) * 0.92;
    ARight := RigSoftClip(LR * FProfile.OutputTrimGain) * 0.92;
  end
  else
  begin
    for K := 0 to FOversample - 1 do
    begin
      StepInternal(LL, LR);
      FDecimL1 := FDecimL1 + FDecimAlpha * (LL - FDecimL1);
      FDecimL2 := FDecimL2 + FDecimAlpha * (FDecimL1 - FDecimL2);
      FDecimR1 := FDecimR1 + FDecimAlpha * (LR - FDecimR1);
      FDecimR2 := FDecimR2 + FDecimAlpha * (FDecimR1 - FDecimR2);
    end;
    ALeft := RigSoftClip(FDecimL2 * FProfile.OutputTrimGain) * 0.92;
    ARight := RigSoftClip(FDecimR2 * FProfile.OutputTrimGain) * 0.92;
  end;
  Inc(FOutputFrame);
end;

procedure TPhysicalStringRig.RenderFrames(const AFrameCount: Integer;
  out ASamples: TAudioSamples);
var
  I: Integer;
  LL, LR: Double;
begin
  SetLength(ASamples, Max(0, AFrameCount) * 2);
  for I := 0 to AFrameCount - 1 do
  begin
    ReadFrame(LL, LR);
    ASamples[I * 2] := LL;
    ASamples[I * 2 + 1] := LR;
  end;
end;

function TPhysicalStringRig.TotalEnergyJ: Double;
var
  I: Integer;
begin
  Result := 0.0;
  for I := 0 to High(FStrings) do
    Result := Result + FStrings[I].ComputeEnergyJ;
end;

end.
