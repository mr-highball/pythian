(*
Copyright (c) 2026 mr-highball
SPDX-License-Identifier: LicenseRef-Pythian-NC-1.0
Pythian - noncommercial research and use with attribution.
Commercial use requires written permission. See LICENSE and NOTICE.md.
*)
unit pythian.phys.drum.types;

{$mode delphi}
{$H+}

interface

uses
  pythian.audio,
  pythian.percussion,
  pythian.acoustic.profile,
  pythian.phys.types;

const
  { The crash is an edge strike on a free bronze plate. Keep the distinct
    score key through replay even though it shares the ride performer. }
  PhysicalCrashNote = 49;

type
  TDrumBeaterMaterial = (
    dbmFelt,
    dbmWoodTip,
    dbmNylonTip,
    dbmPlastic,
    dbmWireBrush,
    dbmHandPalm,
    dbmSoftMallet
  );

  { Biomechanical drummer kinematics controls: models limb recovery shadow after
    wide spaced impacts, velocity coupling on rapid consecutive runs, L/R hand
    asymmetry, deterministic force/radius wiggle, and subtle timing humanization. }
  TDrumPerformerSpec = record
    HumanFeel01: Double;          { 0..1 overall biomechanical realism scale }
    AccentRecoverySec: Double;    { 0.12..0.28 s post-impact rebound shadow window }
    RapidRunThresholdSec: Double; { 0.10..0.24 s inter-onset threshold for coupled rebound runs }
    RapidCoupling01: Double;      { 0..0.85 velocity equalization across rapid neighbors }
    WiggleAmount01: Double;       { 0..0.15 bounded deterministic force/radius wiggle }
    HandAsymmetry01: Double;      { 0..0.20 L/R hand force & strike-radius asymmetry }
    MicroTimingMs: Double;        { 0..6.0 ms deterministic pocket micro-shift }
  end;

  { Physical drum kit rig parameters: automatically populated from Pythian's
    universal TAcousticProfile + Graph 2 PercKit, and directly tunable via the
    tactile Studio SVG Drum Rig modal or MCP drum_rig payload. }
  TPhysicalDrumRig = record
    Enabled: Boolean;
    PresetId: String;
    KitOverride: Integer;         { -1 = auto from Graph 2 / kit; 0..6 = TPercussionCharacter }
    KickTuneSemi: Double;         { -6.0 .. +6.0 semitones }
    KickPunch01: Double;          { 0..1 beater attack & tension modulation punch }
    KickDamp01: Double;           { 0..1 internal pillow/muffling damping }
    KickBeater: TDrumBeaterMaterial;
    SnareTuneSemi: Double;        { -6.0 .. +6.0 semitones }
    SnareWireTension01: Double;   { 0..1 tight crisp vs loose rattle }
    SnareWireMix01: Double;       { 0..1 wire bed prominence }
    SnareDamp01: Double;          { 0..1 moon-gel / ring muffling }
    SnareBleed01: Double;         { 0..0.50 sympathetic kick->snare wire buzz }
    SnareStick: TDrumBeaterMaterial;
    HatBrightness01: Double;      { 0..1 bronze shimmer / high mode emphasis }
    HatWash01: Double;            { 0..1 sizzle & open-plate bloom }
    HatTightness01: Double;       { 0..1 closed chick tightness & choke speed }
    CymbalSize01: Double;         { 0..1 small splashy (0) -> large dark bronze (1) }
    OverheadMix01: Double;        { 0..1 stereo overhead mic blend }
    RoomSize01: Double;           { 0..1 dry booth (0) -> big live stone room (1) }
    BusGlue01: Double;            { 0..1 parallel drum-bus warmth/glue }
    Performer: TDrumPerformerSpec;
  end;

  TPhysicalDrumPresetInfo = record
    Id: String;
    LabelText: String;
    Category: String;
    Description: String;
    KitCharacter: TPercussionCharacter;
    Rig: TPhysicalDrumRig;
  end;
  TPhysicalDrumPresets = array of TPhysicalDrumPresetInfo;

  TPhysicalTom = (phtFloor, phtMid, phtHigh);

  { One planned physical strike emitted by TBiomechanicalDrumPerformer }
  TDrumStrikeEvent = record
    Frame: Int64;
    Piece: TPercussionKind;
    MidiNote: Integer;           { Original key, or zero for an unpitched hit }
    Kit: TPercussionCharacter;
    RawVelocity01: Double;
    EffectiveVelocity01: Double;
    StrikeRadius01: Double;       { 0.05 (dead center) .. 0.85 (edge/rim) }
    BeaterHardness01: Double;     { 0..1 physical tip stiffness scale }
    Rimshot01: Double;            { 0..1 hoop+head dual impact }
    HatOpenness01: Double;        { 0 (tight closed) .. 1 (wide open) }
    IsChoke: Boolean;             { Closed hat immediately clamps ringing open hat }
    HandIndex: Integer;           { 0=Right, 1=Left, 2=KickFoot, 3=HatFoot }
    Seed: Cardinal;
  end;
  TDrumStrikeEvents = array of TDrumStrikeEvent;

  { Raw input percussion event recorded in TPhysicalDrumLedger }
  TPhysicalDrumHitInput = record
    Frame: Int64;
    Piece: TPercussionKind;
    MidiNote: Integer;           { Original key, or zero for an unpitched hit }
    Velocity: Integer;            { 1..127 }
    Kit: TPercussionCharacter;
    BarIndex: Integer;
    StepInBar: Integer;           { 0..15 (16th-note grid position for metric accent awareness) }
    IsFillBar: Boolean;           { True on fill bars so crescendos punch through }
    IsPeakBar: Boolean;           { True on peak/lift bars for livelier cymbal/rim energy }
    Seed: Cardinal;
  end;
  TPhysicalDrumHitInputs = array of TPhysicalDrumHitInput;

const
  { Same scored keys and resting shell frequencies as the Part 4 tom zones
    in pythian.percussion. The keys select drums, not equal-tempered tones. }
  PhysicalTomMidiNotes: array[TPhysicalTom] of Integer = (41, 45, 48);
  PhysicalTomBaseHz: array[TPhysicalTom] of Double = (68.0, 98.0, 130.0);

function IsPhysicalTomNote(const AMidi: Integer): Boolean;
function PhysicalTomForNote(const AMidi: Integer): TPhysicalTom;
function DefaultDrumPerformerSpec(const AIsAnalog: Boolean = False): TDrumPerformerSpec;
function DefaultPhysicalDrumRig: TPhysicalDrumRig;
procedure SanitizePhysicalDrumRig(var ARig: TPhysicalDrumRig);

function DrumBeaterKey(const ABeater: TDrumBeaterMaterial): String;
function DrumBeaterLabel(const ABeater: TDrumBeaterMaterial): String;
function TryParseDrumBeater(const AKey: String; out ABeater: TDrumBeaterMaterial): Boolean;

{ Universal DSP-to-Physics mapping: derives physically cohesive drum kit tuning,
  damping, snare wire tension, bronze brightness, overhead space, and drummer
  tightness purely from Pythian's continuous TAcousticProfile and PercKit. }
function DerivePhysicalDrumRigFromAcoustic(const AProfile: TAcousticProfile;
  const AKit: TPercussionCharacter): TPhysicalDrumRig;

{ Returns curated tactile hardware/studio Physical Drum Kit presets. }
function BuiltInPhysicalDrumPresets: TPhysicalDrumPresets;
function FindPhysicalDrumPreset(const AId: String; out ARig: TPhysicalDrumRig): Boolean;

function PhysicalDrumEngineModeForKit(const AKit: TPercussionCharacter): String;

implementation

uses
  SysUtils, Math;

function PhysicalTomForNote(const AMidi: Integer): TPhysicalTom;
var
  LTom: TPhysicalTom;
begin
  for LTom := Low(TPhysicalTom) to High(TPhysicalTom) do
    if PhysicalTomMidiNotes[LTom] = AMidi then
      Exit(LTom);
  { An explicit pkTom with no recognized key uses the kit's middle tom. }
  Result := phtMid;
end;

function IsPhysicalTomNote(const AMidi: Integer): Boolean;
begin
  Result := PhysicalTomMidiNotes[PhysicalTomForNote(AMidi)] = AMidi;
end;

function ClampD(const AValue, AMin, AMax: Double): Double; inline;
begin
  if IsNan(AValue) or IsInfinite(AValue) then Exit(AMin);
  if AValue < AMin then Result := AMin
  else if AValue > AMax then Result := AMax
  else Result := AValue;
end;

function DefaultDrumPerformerSpec(const AIsAnalog: Boolean): TDrumPerformerSpec;
begin
  Result := Default(TDrumPerformerSpec);
  if AIsAnalog then
  begin
    Result.HumanFeel01 := 0.15;
    Result.AccentRecoverySec := 0.12;
    Result.RapidRunThresholdSec := 0.14;
    Result.RapidCoupling01 := 0.25;
    Result.WiggleAmount01 := 0.02;
    Result.HandAsymmetry01 := 0.01;
    Result.MicroTimingMs := 0.4;
  end
  else
  begin
    Result.HumanFeel01 := 0.65;
    Result.AccentRecoverySec := 0.18;
    Result.RapidRunThresholdSec := 0.17;
    Result.RapidCoupling01 := 0.62;
    Result.WiggleAmount01 := 0.06;
    Result.HandAsymmetry01 := 0.08;
    Result.MicroTimingMs := 2.4;
  end;
end;

function DefaultPhysicalDrumRig: TPhysicalDrumRig;
begin
  Result := Default(TPhysicalDrumRig);
  Result.Enabled := True;
  Result.PresetId := 'auto';
  Result.KitOverride := -1;
  Result.KickTuneSemi := 0.0;
  Result.KickPunch01 := 0.56;
  Result.KickDamp01 := 0.44;
  Result.KickBeater := dbmFelt;
  Result.SnareTuneSemi := 0.0;
  Result.SnareWireTension01 := 0.62;
  Result.SnareWireMix01 := 0.58;
  Result.SnareDamp01 := 0.36;
  Result.SnareBleed01 := 0.12;
  Result.SnareStick := dbmWoodTip;
  Result.HatBrightness01 := 0.52;
  Result.HatWash01 := 0.38;
  Result.HatTightness01 := 0.66;
  Result.CymbalSize01 := 0.50;
  Result.OverheadMix01 := 0.36;
  Result.RoomSize01 := 0.34;
  Result.BusGlue01 := 0.30;
  Result.Performer := DefaultDrumPerformerSpec(False);
end;

procedure SanitizePhysicalDrumRig(var ARig: TPhysicalDrumRig);
begin
  if ARig.KitOverride < -1 then ARig.KitOverride := -1
  else if ARig.KitOverride > Ord(High(TPercussionCharacter)) then
    ARig.KitOverride := Ord(High(TPercussionCharacter));
  ARig.KickTuneSemi := ClampD(ARig.KickTuneSemi, -6.0, 6.0);
  ARig.KickPunch01 := ClampD(ARig.KickPunch01, 0.0, 1.0);
  ARig.KickDamp01 := ClampD(ARig.KickDamp01, 0.0, 1.0);
  if not (ARig.KickBeater in [Low(TDrumBeaterMaterial)..High(TDrumBeaterMaterial)]) then
    ARig.KickBeater := dbmFelt;
  ARig.SnareTuneSemi := ClampD(ARig.SnareTuneSemi, -6.0, 6.0);
  ARig.SnareWireTension01 := ClampD(ARig.SnareWireTension01, 0.0, 1.0);
  ARig.SnareWireMix01 := ClampD(ARig.SnareWireMix01, 0.0, 1.0);
  ARig.SnareDamp01 := ClampD(ARig.SnareDamp01, 0.0, 1.0);
  ARig.SnareBleed01 := ClampD(ARig.SnareBleed01, 0.0, 0.50);
  if not (ARig.SnareStick in [Low(TDrumBeaterMaterial)..High(TDrumBeaterMaterial)]) then
    ARig.SnareStick := dbmWoodTip;
  ARig.HatBrightness01 := ClampD(ARig.HatBrightness01, 0.0, 1.0);
  ARig.HatWash01 := ClampD(ARig.HatWash01, 0.0, 1.0);
  ARig.HatTightness01 := ClampD(ARig.HatTightness01, 0.0, 1.0);
  ARig.CymbalSize01 := ClampD(ARig.CymbalSize01, 0.0, 1.0);
  ARig.OverheadMix01 := ClampD(ARig.OverheadMix01, 0.0, 1.0);
  ARig.RoomSize01 := ClampD(ARig.RoomSize01, 0.0, 1.0);
  ARig.BusGlue01 := ClampD(ARig.BusGlue01, 0.0, 1.0);
  ARig.Performer.HumanFeel01 := ClampD(ARig.Performer.HumanFeel01, 0.0, 1.0);
  ARig.Performer.AccentRecoverySec := ClampD(ARig.Performer.AccentRecoverySec, 0.08, 0.35);
  ARig.Performer.RapidRunThresholdSec := ClampD(ARig.Performer.RapidRunThresholdSec, 0.08, 0.28);
  ARig.Performer.RapidCoupling01 := ClampD(ARig.Performer.RapidCoupling01, 0.0, 0.90);
  ARig.Performer.WiggleAmount01 := ClampD(ARig.Performer.WiggleAmount01, 0.0, 0.18);
  ARig.Performer.HandAsymmetry01 := ClampD(ARig.Performer.HandAsymmetry01, 0.0, 0.25);
  ARig.Performer.MicroTimingMs := ClampD(ARig.Performer.MicroTimingMs, 0.0, 8.0);
end;

function DrumBeaterKey(const ABeater: TDrumBeaterMaterial): String;
begin
  case ABeater of
    dbmFelt:       Result := 'felt';
    dbmWoodTip:    Result := 'wood';
    dbmNylonTip:   Result := 'nylon';
    dbmPlastic:    Result := 'plastic';
    dbmWireBrush:  Result := 'brush';
    dbmHandPalm:   Result := 'hand';
    dbmSoftMallet: Result := 'mallet';
  else
    Result := 'felt';
  end;
end;

function DrumBeaterLabel(const ABeater: TDrumBeaterMaterial): String;
begin
  case ABeater of
    dbmFelt:       Result := 'Felt Beater';
    dbmWoodTip:    Result := 'Hickory Wood Tip';
    dbmNylonTip:   Result := 'Nylon Tip';
    dbmPlastic:    Result := 'Hard Plastic';
    dbmWireBrush:  Result := 'Jazz Wire Brush';
    dbmHandPalm:   Result := 'Bare Hand / Palm';
    dbmSoftMallet: Result := 'Soft Yarn Mallet';
  else
    Result := 'Felt Beater';
  end;
end;

function TryParseDrumBeater(const AKey: String; out ABeater: TDrumBeaterMaterial): Boolean;
var
  K: String;
begin
  K := LowerCase(Trim(AKey));
  Result := True;
  if (K = 'felt') or (K = 'felt_beater') then ABeater := dbmFelt
  else if (K = 'wood') or (K = 'wood_tip') or (K = 'hickory') then ABeater := dbmWoodTip
  else if (K = 'nylon') or (K = 'nylon_tip') then ABeater := dbmNylonTip
  else if (K = 'plastic') or (K = 'hard_plastic') then ABeater := dbmPlastic
  else if (K = 'brush') or (K = 'wire_brush') then ABeater := dbmWireBrush
  else if (K = 'hand') or (K = 'palm') or (K = 'hand_palm') then ABeater := dbmHandPalm
  else if (K = 'mallet') or (K = 'soft_mallet') then ABeater := dbmSoftMallet
  else
  begin
    ABeater := dbmFelt;
    Result := False;
  end;
end;

function DerivePhysicalDrumRigFromAcoustic(const AProfile: TAcousticProfile;
  const AKit: TPercussionCharacter): TPhysicalDrumRig;
var
  LBright, LGrit, LSpace, LCym, LDyn, LSub: Double;
begin
  Result := DefaultPhysicalDrumRig;
  Result.PresetId := 'auto';
  Result.KitOverride := -1;

  case AKit of
    pcAnalog808:
    begin
      Result.KickTuneSemi := -1.2;
      Result.KickPunch01 := 0.58;
      Result.KickDamp01 := 0.28;
      Result.KickBeater := dbmPlastic;
      Result.SnareTuneSemi := -0.5;
      Result.SnareWireTension01 := 0.72;
      Result.SnareWireMix01 := 0.65;
      Result.SnareDamp01 := 0.55;
      Result.SnareBleed01 := 0.0;
      Result.SnareStick := dbmNylonTip;
      Result.HatBrightness01 := 0.54;
      Result.HatWash01 := 0.30;
      Result.HatTightness01 := 0.78;
      Result.CymbalSize01 := 0.35;
      Result.OverheadMix01 := 0.16;
      Result.RoomSize01 := 0.22;
      Result.BusGlue01 := 0.34;
      Result.Performer := DefaultDrumPerformerSpec(True);
    end;
    pcLiveRock:
    begin
      Result.KickTuneSemi := -1.0;
      Result.KickPunch01 := 0.74;
      Result.KickDamp01 := 0.32;
      Result.KickBeater := dbmPlastic;
      Result.SnareTuneSemi := -0.8;
      Result.SnareWireTension01 := 0.54;
      Result.SnareWireMix01 := 0.66;
      Result.SnareDamp01 := 0.22;
      Result.SnareBleed01 := 0.18;
      Result.SnareStick := dbmWoodTip;
      Result.HatBrightness01 := 0.64;
      Result.HatWash01 := 0.56;
      Result.HatTightness01 := 0.52;
      Result.CymbalSize01 := 0.72;
      Result.OverheadMix01 := 0.52;
      Result.RoomSize01 := 0.58;
      Result.BusGlue01 := 0.48;
      Result.Performer := DefaultDrumPerformerSpec(False);
      Result.Performer.HumanFeel01 := 0.72;
    end;
    pcBrushedJazz:
    begin
      Result.KickTuneSemi := 1.4;
      Result.KickPunch01 := 0.36;
      Result.KickDamp01 := 0.26;
      Result.KickBeater := dbmFelt;
      Result.SnareTuneSemi := 1.5;
      Result.SnareWireTension01 := 0.45;
      Result.SnareWireMix01 := 0.52;
      Result.SnareDamp01 := 0.18;
      Result.SnareBleed01 := 0.14;
      Result.SnareStick := dbmWireBrush;
      Result.HatBrightness01 := 0.48;
      Result.HatWash01 := 0.52;
      Result.HatTightness01 := 0.58;
      Result.CymbalSize01 := 0.68;
      Result.OverheadMix01 := 0.58;
      Result.RoomSize01 := 0.44;
      Result.BusGlue01 := 0.18;
      Result.Performer := DefaultDrumPerformerSpec(False);
      Result.Performer.HumanFeel01 := 0.78;
    end;
    pcWorldHand:
    begin
      Result.KickTuneSemi := 0.8;
      Result.KickPunch01 := 0.48;
      Result.KickDamp01 := 0.34;
      Result.KickBeater := dbmHandPalm;
      Result.SnareTuneSemi := 1.0;
      Result.SnareWireTension01 := 0.20;
      Result.SnareWireMix01 := 0.12;
      Result.SnareDamp01 := 0.26;
      Result.SnareBleed01 := 0.04;
      Result.SnareStick := dbmHandPalm;
      Result.HatBrightness01 := 0.44;
      Result.HatWash01 := 0.34;
      Result.HatTightness01 := 0.64;
      Result.CymbalSize01 := 0.32;
      Result.OverheadMix01 := 0.44;
      Result.RoomSize01 := 0.42;
      Result.BusGlue01 := 0.22;
      Result.Performer := DefaultDrumPerformerSpec(False);
      Result.Performer.HumanFeel01 := 0.75;
    end;
    pcOrchestral:
    begin
      Result.KickTuneSemi := -2.5;
      Result.KickPunch01 := 0.34;
      Result.KickDamp01 := 0.18;
      Result.KickBeater := dbmSoftMallet;
      Result.SnareTuneSemi := 1.2;
      Result.SnareWireTension01 := 0.78;
      Result.SnareWireMix01 := 0.54;
      Result.SnareDamp01 := 0.20;
      Result.SnareBleed01 := 0.10;
      Result.SnareStick := dbmWoodTip;
      Result.HatBrightness01 := 0.58;
      Result.HatWash01 := 0.64;
      Result.HatTightness01 := 0.42;
      Result.CymbalSize01 := 0.82;
      Result.OverheadMix01 := 0.64;
      Result.RoomSize01 := 0.72;
      Result.BusGlue01 := 0.14;
      Result.Performer := DefaultDrumPerformerSpec(False);
      Result.Performer.HumanFeel01 := 0.70;
    end;
  else
    { pcRichStudio / pcStandard: balanced warm modern studio kit }
    Result.Performer := DefaultDrumPerformerSpec(False);
  end;

  { Universal continuous acoustic-profile modulation (zero genre hardcoding) }
  if AProfile.Valid then
  begin
    LBright := ClampD(AProfile.Brightness01, 0.0, 1.0);
    LGrit := ClampD(AProfile.Grit01, 0.0, 1.0);
    LSpace := ClampD(AProfile.SpaceTail01, 0.0, 1.0);
    LCym := ClampD(AProfile.CymbalWash01, 0.0, 1.0);
    LDyn := ClampD(AProfile.DynamicRange01, 0.0, 1.0);
    LSub := ClampD(AProfile.SubWeight01, 0.0, 1.0);

    Result.KickTuneSemi := Result.KickTuneSemi - 1.6 * (LSub - 0.50);
    Result.KickPunch01 := ClampD(Result.KickPunch01 + 0.22 * (LGrit - 0.35), 0.18, 0.92);
    Result.KickDamp01 := ClampD(Result.KickDamp01 - 0.18 * (LSpace - 0.45), 0.14, 0.82);
    Result.SnareDamp01 := ClampD(Result.SnareDamp01 + 0.22 * (0.45 - LBright), 0.12, 0.78);
    Result.HatBrightness01 := ClampD(0.22 + 0.52 * LBright + 0.14 * LCym, 0.16, 0.85);
    Result.HatWash01 := ClampD(Result.HatWash01 + 0.30 * (LCym - 0.30), 0.12, 0.85);
    Result.OverheadMix01 := ClampD(Result.OverheadMix01 + 0.26 * (LSpace - 0.40), 0.10, 0.78);
    Result.RoomSize01 := ClampD(Result.RoomSize01 + 0.32 * (LSpace - 0.40), 0.12, 0.85);
    Result.BusGlue01 := ClampD(Result.BusGlue01 + 0.26 * (LGrit - 0.30), 0.10, 0.78);
    if AKit <> pcAnalog808 then
      Result.Performer.HumanFeel01 := ClampD(0.45 + 0.40 * LDyn + 0.15 * ClampD(AProfile.SwingRatio01, 0.0, 1.0), 0.35, 0.88)
    else
      Result.Performer.HumanFeel01 := ClampD(0.10 + 0.18 * ClampD(AProfile.SwingRatio01, 0.0, 1.0), 0.08, 0.32);
  end;

  SanitizePhysicalDrumRig(Result);
end;

function BuiltInPhysicalDrumPresets: TPhysicalDrumPresets;
  procedure AddPreset(const AId, ALabel, ACat, ADesc: String;
    const AKit: TPercussionCharacter; const ARig: TPhysicalDrumRig);
  var
    N: Integer;
  begin
    N := Length(Result);
    SetLength(Result, N + 1);
    Result[N].Id := AId;
    Result[N].LabelText := ALabel;
    Result[N].Category := ACat;
    Result[N].Description := ADesc;
    Result[N].KitCharacter := AKit;
    Result[N].Rig := ARig;
    Result[N].Rig.PresetId := AId;
    SanitizePhysicalDrumRig(Result[N].Rig);
  end;
var
  R: TPhysicalDrumRig;
begin
  Result := nil;

  R := DefaultPhysicalDrumRig;
  R.KickPunch01 := 0.62; R.KickDamp01 := 0.56; R.SnareDamp01 := 0.46; R.SnareWireTension01 := 0.68;
  R.OverheadMix01 := 0.32; R.RoomSize01 := 0.26; R.BusGlue01 := 0.32;
  AddPreset('studio_tight', 'Studio Tight', 'Acoustic', 'Controlled dampened maple kit with crisp snare wires and close punch.', pcRichStudio, R);

  R := DefaultPhysicalDrumRig;
  R.KitOverride := Ord(pcLiveRock); R.KickTuneSemi := -1.8; R.KickPunch01 := 0.78; R.KickDamp01 := 0.22;
  R.KickBeater := dbmFelt; R.SnareTuneSemi := -1.4; R.SnareDamp01 := 0.20; R.SnareBleed01 := 0.22;
  R.CymbalSize01 := 0.80; R.HatBrightness01 := 0.36; R.HatWash01 := 0.58; R.OverheadMix01 := 0.62; R.RoomSize01 := 0.72; R.BusGlue01 := 0.54;
  R.Performer.HumanFeel01 := 0.76;
  AddPreset('stoner_bonham_room', 'Heavy Stone Room', 'Acoustic', 'Big open 26-inch kick, fat low-tuned snare, lively bronze wash, and cavernous stereo room overheads.', pcLiveRock, R);

  R := DefaultPhysicalDrumRig;
  R.KickTuneSemi := -0.6; R.KickPunch01 := 0.48; R.KickDamp01 := 0.66; R.KickBeater := dbmFelt;
  R.SnareTuneSemi := -1.0; R.SnareDamp01 := 0.62; R.SnareWireTension01 := 0.46; R.HatBrightness01 := 0.38;
  R.OverheadMix01 := 0.28; R.RoomSize01 := 0.30; R.BusGlue01 := 0.44;
  AddPreset('vintage_warm', 'Vintage Tea-Towel Warm', 'Acoustic', 'Muffled 70s dead-head warmth with buttery felt kick and silky dark hats.', pcRichStudio, R);

  R := DefaultPhysicalDrumRig;
  R.KickTuneSemi := 0.6; R.KickPunch01 := 0.70; R.KickDamp01 := 0.72; R.SnareTuneSemi := 2.0;
  R.SnareWireTension01 := 0.80; R.SnareDamp01 := 0.50; R.HatTightness01 := 0.86; R.HatWash01 := 0.22;
  R.OverheadMix01 := 0.22; R.RoomSize01 := 0.16; R.Performer.HumanFeel01 := 0.70;
  AddPreset('dry_funk_pocket', 'Dry Pocket Crack', 'Acoustic', 'High-tuned snappy piccolo snare, razor-tight hi-hat choke, and dry close mics.', pcRichStudio, R);

  R := DefaultPhysicalDrumRig;
  R.KitOverride := Ord(pcBrushedJazz); R.KickTuneSemi := 1.8; R.KickPunch01 := 0.34; R.KickDamp01 := 0.22;
  R.SnareTuneSemi := 1.6; R.SnareStick := dbmWireBrush; R.SnareDamp01 := 0.16;
  R.CymbalSize01 := 0.74; R.HatWash01 := 0.56; R.OverheadMix01 := 0.62; R.RoomSize01 := 0.48; R.BusGlue01 := 0.14;
  R.Performer.HumanFeel01 := 0.82;
  AddPreset('jazz_brushed_club', 'Brushed Jazz Club', 'Acoustic', 'Open bop-tuned shells, wire-brush snare texture, and warm dark bronze ride/hat shimmer.', pcBrushedJazz, R);

  R := DerivePhysicalDrumRigFromAcoustic(DefaultAcousticProfile, pcAnalog808);
  R.KitOverride := Ord(pcAnalog808); R.KickTuneSemi := -1.0; R.KickPunch01 := 0.55; R.BusGlue01 := 0.28;
  AddPreset('analog_808_classic', 'WDF Analog 808 Classic', 'Electronic WDF', 'Pure Wave Digital Filter bridged-T sub kick, crisp twin-T snare, and 6-osc metallic Schmitt hats.', pcAnalog808, R);

  R := DerivePhysicalDrumRigFromAcoustic(DefaultAcousticProfile, pcAnalog808);
  R.KitOverride := Ord(pcAnalog808); R.KickTuneSemi := -1.8; R.KickPunch01 := 0.78; R.KickDamp01 := 0.20;
  R.SnareWireMix01 := 0.76; R.HatBrightness01 := 0.62; R.OverheadMix01 := 0.26; R.RoomSize01 := 0.36; R.BusGlue01 := 0.64;
  AddPreset('analog_808_tape', 'WDF Analog Tape Dream', 'Electronic WDF', 'Warm saturated WDF bridged-T analog drum machine with lush stereo air and tape bus glue.', pcAnalog808, R);
end;

function FindPhysicalDrumPreset(const AId: String; out ARig: TPhysicalDrumRig): Boolean;
var
  LP: TPhysicalDrumPresets;
  I: Integer;
  LKey: String;
begin
  Result := False;
  ARig := DefaultPhysicalDrumRig;
  LKey := LowerCase(Trim(AId));
  if (LKey = '') or (LKey = 'auto') then Exit;
  LP := BuiltInPhysicalDrumPresets;
  for I := 0 to High(LP) do
    if LowerCase(LP[I].Id) = LKey then
    begin
      ARig := LP[I].Rig;
      Exit(True);
    end;
end;

function PhysicalDrumEngineModeForKit(const AKit: TPercussionCharacter): String;
begin
  if AKit = pcAnalog808 then
    Result := 'wdf_analog_circuit'
  else
    Result := 'coupled_acoustic_membrane';
end;

end.
