(*
Copyright (c) 2026 mr-highball
SPDX-License-Identifier: LicenseRef-Pythian-NC-1.0
Pythian - noncommercial research and use with attribution.
Commercial use requires written permission. See LICENSE and NOTICE.md.
*)
unit pythian.studio.tonerig;

{$mode delphi}
{$H+}
{$modeswitch asyncprocedures}

interface

uses
  SysUtils, Math, Web, JS,
  pythian.tone.rig;

type
  TToneEventProc = reference to procedure(AE: TJSEvent);
  TToneApiFetch = function(const AUrl, AMethod, ABody: String): TJSPromise of object;
  TToneApplyCallback = procedure(const ARole: Integer; const ARig: TRoleToneRig) of object;

  { Physical hardware-styled Pedalboard, Amp & Electronic FX Rack modal controller:
    - Custom SVG knurled metallic rotary knobs with 270 deg glowing LED arcs
    - Pointer vertical drag (Shift = fine), mouse-wheel fine tune, dblclick reset & keyboard arrows
    - Chrome stompbox footswitches + glowing status jewel LEDs
    - Family-aware curated presets + live real-DSP audio audition via /api/studio/tone-preview. }
  TStudioToneRigModal = class
  private
    FApiFetch: TToneApiFetch;
    FOnApply: TToneApplyCallback;
    FRole: Integer;
    FJobId: String;
    FStartFrame: Double;
    FReturnFocus: TJSElement;
    FSongLabel: String;
    FInstrumentId: String;
    FInstrumentCaption: String;
    FPhysicalStrings: Boolean;
    FHarmonicGuard: Boolean;
    FFamily: TToneRigFamily;
    FPhysicalVoice: Boolean;
    FPickSeparationSupported: Boolean;
    FRig: TRoleToneRig;
    FSourceMode: String;  // 'song' | 'riff'
    FDryBypass: Boolean;
    FAutoAudition: Boolean;
    FAuditionSeq: Integer;
    FAudioUrl: String;
    FIsLoadingAudio: Boolean;

    // Active SVG rotary knob pointer drag state
    FDragKnobKey: String;
    FDragStartY: Double;
    FDragStartVal: Double;
    FDragDefaultVal: Double;

    function El(const AId: String): TJSElement;
    function InputEl(const AId: String): TJSHTMLInputElement;
    function SelectEl(const AId: String): TJSHTMLSelectElement;
    function AudioEl(const AId: String): TJSHTMLAudioElement;

    function KnobValue(const AKey: String): Double;
    function KnobDefault(const AKey: String): Double;
    function FormatKnobReadout(const AKey: String; const AVal: Double): String;
    procedure SetKnobValue(const AKey: String; const AVal: Double; const AMarkCustom: Boolean = True);
    procedure AutoEnablePedalForKnob(const AKey: String);
    function BuildKnobHtml(const AKey, ALabel, AColor: String; const AVal: Double): String;
    procedure SyncKnobVisual(const AKey: String);
    procedure SyncAllVisuals;
    procedure RenderPresets;
    procedure RenderPedalboard;
    procedure BindKnobEvents;
    procedure HandlePointerMove(const AE: TJSEvent);
    procedure HandlePointerUp(const AE: TJSEvent);
    procedure SetAuditionStatus(const AText: String; const ALoading: Boolean = False;
      const AIsError: Boolean = False);
    procedure StopAudition;
    procedure RunAuditionAsync; async;
    procedure SyncTransportUI;
  public
    constructor Create(const AApiFetch: TToneApiFetch; const AOnApply: TToneApplyCallback);
    procedure BindEvents;
    procedure OpenForRole(const ARole: Integer; const AJobId, AInstrumentId, AInstrumentCaption: String;
      const APhysicalStrings, AHarmonicGuard: Boolean; const ACurrentRig: TRoleToneRig;
      const AStartFrame: Double = -1; const ACueLabel: String = '');
    procedure Close;
    function IsOpen: Boolean;
    class procedure WriteRoleRigs(const ARequest, AParent: TJSObject; const ARigs: TRoleToneRigs);
    class function EncodeRigToJS(const ARig: TRoleToneRig): TJSObject;
    class function DecodeRigFromJS(const AObj: TJSObject): TRoleToneRig;
    class function SanitizePickSeparation(const AInstrumentId: String;
      const APhysicalStrings: Boolean; var ARig: TRoleToneRig): Boolean;
  end;

implementation

uses
  StrUtils, pythian.phys.types;

const
  CKnobArcRadius = 24.0;
  CKnobArcTotalLen = 113.097; // 270/360 * 2 * pi * 24

procedure ListenTone(const ATarget: TJSEventTarget; const AEvent: String;
  const AHandler: TToneEventProc);
begin
  if ATarget <> nil then
    ATarget.addEventListener(AEvent, TJSRawEventHandler(AHandler));
end;

function EvClientY(const AE: TJSEvent): Double;
var
  O: TJSObject;
begin
  O := TJSObject(AE);
  if isNumber(O['clientY']) then Result := Double(O['clientY'])
  else Result := 0.0;
end;

function EvShiftKey(const AE: TJSEvent): Boolean;
var
  O: TJSObject;
begin
  O := TJSObject(AE);
  Result := isBoolean(O['shiftKey']) and Boolean(O['shiftKey']);
end;

function EvDeltaY(const AE: TJSEvent): Double;
var
  O: TJSObject;
begin
  O := TJSObject(AE);
  if isNumber(O['deltaY']) then Result := Double(O['deltaY'])
  else Result := 0.0;
end;

function EvKey(const AE: TJSEvent): String;
var
  O: TJSObject;
begin
  O := TJSObject(AE);
  if isString(O['key']) then Result := String(O['key'])
  else Result := '';
end;

function EscapeHtml(const S: String): String;
begin
  Result := StringReplace(S, '&', '&amp;', [rfReplaceAll]);
  Result := StringReplace(Result, '<', '&lt;', [rfReplaceAll]);
  Result := StringReplace(Result, '>', '&gt;', [rfReplaceAll]);
  Result := StringReplace(Result, '"', '&quot;', [rfReplaceAll]);
end;

function Clamp01(const V: Double): Double;
begin
  if V < 0.0 then Result := 0.0
  else if V > 1.0 then Result := 1.0
  else Result := V;
end;

function JNum(const AObj: TJSObject; const AKey: String; const ADef: Double): Double;
begin
  if (AObj <> nil) and isNumber(AObj[AKey]) then Result := Double(AObj[AKey])
  else Result := ADef;
end;

function JBool(const AObj: TJSObject; const AKey: String; const ADef: Boolean): Boolean;
begin
  if (AObj <> nil) and isBoolean(AObj[AKey]) then Result := Boolean(AObj[AKey])
  else Result := ADef;
end;

function JStr(const AObj: TJSObject; const AKey: String; const ADef: String = ''): String;
begin
  if (AObj <> nil) and isString(AObj[AKey]) then Result := String(AObj[AKey])
  else Result := ADef;
end;

constructor TStudioToneRigModal.Create(const AApiFetch: TToneApiFetch;
  const AOnApply: TToneApplyCallback);
begin
  inherited Create;
  FApiFetch := AApiFetch;
  FOnApply := AOnApply;
  FRole := 1;
  FJobId := '';
  FInstrumentId := '';
  FInstrumentCaption := '';
  FPhysicalStrings := True;
  FHarmonicGuard := True;
  FFamily := trfElectricGuitar;
  FPickSeparationSupported := False;
  FRig := DefaultRoleToneRig;
  FSourceMode := 'song';
  FDryBypass := False;
  FAutoAudition := True;
  FAuditionSeq := 0;
  FAudioUrl := '';
  FIsLoadingAudio := False;
  FDragKnobKey := '';
end;

function TStudioToneRigModal.El(const AId: String): TJSElement;
begin
  Result := document.getElementById(AId);
end;

function TStudioToneRigModal.InputEl(const AId: String): TJSHTMLInputElement;
var
  E: TJSElement;
begin
  E := El(AId);
  if E <> nil then Result := TJSHTMLInputElement(E) else Result := nil;
end;

function TStudioToneRigModal.SelectEl(const AId: String): TJSHTMLSelectElement;
var
  E: TJSElement;
begin
  E := El(AId);
  if E <> nil then Result := TJSHTMLSelectElement(E) else Result := nil;
end;

function TStudioToneRigModal.AudioEl(const AId: String): TJSHTMLAudioElement;
var
  E: TJSElement;
begin
  E := El(AId);
  if E <> nil then Result := TJSHTMLAudioElement(E) else Result := nil;
end;

class procedure TStudioToneRigModal.WriteRoleRigs(const ARequest, AParent: TJSObject;
  const ARigs: TRoleToneRigs);
begin
  { Send an explicit stock array when resetting an inherited pedalboard.
    Omitting the field would bring back the parent rig. }
  if IsRoleToneRigActive(ARigs[0]) or IsRoleToneRigActive(ARigs[1]) or
     IsRoleToneRigActive(ARigs[2]) or ((AParent <> nil) and isArray(AParent['tone_rigs'])) then
    ARequest['tone_rigs'] := TJSArray.new(
      EncodeRigToJS(ARigs[0]), EncodeRigToJS(ARigs[1]), EncodeRigToJS(ARigs[2]));
end;

class function TStudioToneRigModal.EncodeRigToJS(const ARig: TRoleToneRig): TJSObject;
var
  R: TRoleToneRig;
begin
  R := ARig;
  NormalizeRoleToneRig(R);
  Result := TJSObject.new;
  Result['enabled'] := R.Enabled;
  Result['preset_id'] := R.PresetId;
  Result['preset_label'] := R.PresetLabel;
  Result['drive_enabled'] := R.DriveEnabled;
  Result['drive_amount'] := R.DriveAmount;
  Result['fuzz_amount'] := R.FuzzAmount;
  Result['drive_tone'] := R.DriveTone;
  Result['tone_enabled'] := R.ToneEnabled;
  Result['bass'] := R.Bass;
  Result['mid'] := R.Mid;
  Result['treble'] := R.Treble;
  Result['presence'] := R.Presence;
  Result['tone_motion'] := R.ToneMotion;
  Result['pitch_motion'] := R.PitchMotion;
  Result['pick_dynamics'] := R.PickDynamics;
  Result['attack_dynamics'] := R.AttackDynamics;
  if R.PickSeparation > 0 then
    Result['pick_separation'] := R.PickSeparation;
  Result['double_track'] := R.DoubleTrack;
  Result['cabinet_index'] := R.CabinetIndex;
  Result['pickup_index'] := R.PickupIndex;
  Result['mod_enabled'] := R.ModEnabled;
  Result['mod_kind'] := ToneModKindToKey(R.ModKind);
  Result['mod_rate'] := R.ModRate;
  Result['mod_depth'] := R.ModDepth;
  Result['mod_mix'] := R.ModMix;
  Result['delay_enabled'] := R.DelayEnabled;
  Result['delay_time'] := R.DelayTime;
  Result['delay_feedback'] := R.DelayFeedback;
  Result['delay_mix'] := R.DelayMix;
  Result['reverb_enabled'] := R.ReverbEnabled;
  Result['reverb_decay'] := R.ReverbDecay;
  Result['reverb_shimmer'] := R.ReverbShimmer;
  Result['reverb_mix'] := R.ReverbMix;
  Result['warmth_enabled'] := R.WarmthEnabled;
  Result['comp_punch'] := R.CompPunch;
  Result['tape_warmth'] := R.TapeWarmth;
  Result['stereo_width'] := R.StereoWidth;
end;

class function TStudioToneRigModal.DecodeRigFromJS(const AObj: TJSObject): TRoleToneRig;
var
  LMk: TToneModKind;
begin
  Result := DefaultRoleToneRig;
  if AObj = nil then Exit;
  Result.PresetId := JStr(AObj, 'preset_id', 'stock');
  Result.PresetLabel := JStr(AObj, 'preset_label', '');
  Result.DriveEnabled := JBool(AObj, 'drive_enabled', False);
  Result.DriveAmount := JNum(AObj, 'drive_amount', Result.DriveAmount);
  Result.FuzzAmount := JNum(AObj, 'fuzz_amount', Result.FuzzAmount);
  Result.DriveTone := JNum(AObj, 'drive_tone', Result.DriveTone);
  Result.ToneEnabled := JBool(AObj, 'tone_enabled', False);
  Result.Bass := JNum(AObj, 'bass', Result.Bass);
  Result.Mid := JNum(AObj, 'mid', Result.Mid);
  Result.Treble := JNum(AObj, 'treble', Result.Treble);
  Result.Presence := JNum(AObj, 'presence', Result.Presence);
  Result.ToneMotion := JNum(AObj, 'tone_motion', Result.ToneMotion);
  Result.PitchMotion := JNum(AObj, 'pitch_motion', Result.PitchMotion);
  Result.PickDynamics := JNum(AObj, 'pick_dynamics', Result.PickDynamics);
  Result.AttackDynamics := JNum(AObj, 'attack_dynamics', Result.AttackDynamics);
  Result.PickSeparation := JNum(AObj, 'pick_separation', Result.PickSeparation);
  Result.Enabled := JBool(AObj, 'enabled', Result.PickSeparation > 0);
  Result.DoubleTrack := JNum(AObj, 'double_track', Result.DoubleTrack);
  Result.CabinetIndex := Trunc(JNum(AObj, 'cabinet_index', -1));
  Result.PickupIndex := Trunc(JNum(AObj, 'pickup_index', -1));
  Result.ModEnabled := JBool(AObj, 'mod_enabled', False);
  if TryParseToneModKind(JStr(AObj, 'mod_kind', 'chorus'), LMk) then
    Result.ModKind := LMk;
  Result.ModRate := JNum(AObj, 'mod_rate', Result.ModRate);
  Result.ModDepth := JNum(AObj, 'mod_depth', Result.ModDepth);
  Result.ModMix := JNum(AObj, 'mod_mix', Result.ModMix);
  Result.DelayEnabled := JBool(AObj, 'delay_enabled', False);
  Result.DelayTime := JNum(AObj, 'delay_time', Result.DelayTime);
  Result.DelayFeedback := JNum(AObj, 'delay_feedback', Result.DelayFeedback);
  Result.DelayMix := JNum(AObj, 'delay_mix', Result.DelayMix);
  Result.ReverbEnabled := JBool(AObj, 'reverb_enabled', False);
  Result.ReverbDecay := JNum(AObj, 'reverb_decay', Result.ReverbDecay);
  Result.ReverbShimmer := JNum(AObj, 'reverb_shimmer', Result.ReverbShimmer);
  Result.ReverbMix := JNum(AObj, 'reverb_mix', Result.ReverbMix);
  Result.WarmthEnabled := JBool(AObj, 'warmth_enabled', False);
  Result.CompPunch := JNum(AObj, 'comp_punch', Result.CompPunch);
  Result.TapeWarmth := JNum(AObj, 'tape_warmth', Result.TapeWarmth);
  Result.StereoWidth := JNum(AObj, 'stereo_width', Result.StereoWidth);
  NormalizeRoleToneRig(Result);
end;

class function TStudioToneRigModal.SanitizePickSeparation(
  const AInstrumentId: String; const APhysicalStrings: Boolean;
  var ARig: TRoleToneRig): Boolean;
var
  LKind: TPhysicalInstrumentKind;
begin
  Result := APhysicalStrings and
    TryMapRecipeIdToPhysicalKind(AInstrumentId, LKind) and
    IsPhysicalPickSeparationKind(LKind);
  if not Result and (ARig.PickSeparation <> 0) then
  begin
    ARig.PickSeparation := 0;
    NormalizeRoleToneRig(ARig);
  end;
end;

function TStudioToneRigModal.KnobValue(const AKey: String): Double;
begin
  if AKey = 'drive_amount' then Result := FRig.DriveAmount
  else if AKey = 'fuzz_amount' then Result := FRig.FuzzAmount
  else if AKey = 'drive_tone' then Result := FRig.DriveTone
  else if AKey = 'bass' then Result := FRig.Bass
  else if AKey = 'mid' then Result := FRig.Mid
  else if AKey = 'treble' then Result := FRig.Treble
  else if AKey = 'presence' then Result := FRig.Presence
  else if AKey = 'mod_rate' then Result := FRig.ModRate
  else if AKey = 'mod_depth' then Result := FRig.ModDepth
  else if AKey = 'mod_mix' then Result := FRig.ModMix
  else if AKey = 'delay_time' then Result := FRig.DelayTime
  else if AKey = 'delay_feedback' then Result := FRig.DelayFeedback
  else if AKey = 'delay_mix' then Result := FRig.DelayMix
  else if AKey = 'reverb_decay' then Result := FRig.ReverbDecay
  else if AKey = 'reverb_shimmer' then Result := FRig.ReverbShimmer
  else if AKey = 'reverb_mix' then Result := FRig.ReverbMix
  else if AKey = 'comp_punch' then Result := FRig.CompPunch
  else if AKey = 'tape_warmth' then Result := FRig.TapeWarmth
  else if AKey = 'stereo_width' then Result := FRig.StereoWidth
  else Result := 0.5;
end;

function TStudioToneRigModal.KnobDefault(const AKey: String): Double;
var
  D: TRoleToneRig;
begin
  D := DefaultRoleToneRig;
  if AKey = 'drive_amount' then Result := D.DriveAmount
  else if AKey = 'fuzz_amount' then Result := D.FuzzAmount
  else if AKey = 'drive_tone' then Result := D.DriveTone
  else if AKey = 'bass' then Result := D.Bass
  else if AKey = 'mid' then Result := D.Mid
  else if AKey = 'treble' then Result := D.Treble
  else if AKey = 'presence' then Result := D.Presence
  else if AKey = 'mod_rate' then Result := D.ModRate
  else if AKey = 'mod_depth' then Result := D.ModDepth
  else if AKey = 'mod_mix' then Result := D.ModMix
  else if AKey = 'delay_time' then Result := D.DelayTime
  else if AKey = 'delay_feedback' then Result := D.DelayFeedback
  else if AKey = 'delay_mix' then Result := D.DelayMix
  else if AKey = 'reverb_decay' then Result := D.ReverbDecay
  else if AKey = 'reverb_shimmer' then Result := D.ReverbShimmer
  else if AKey = 'reverb_mix' then Result := D.ReverbMix
  else if AKey = 'comp_punch' then Result := D.CompPunch
  else if AKey = 'tape_warmth' then Result := D.TapeWarmth
  else if AKey = 'stereo_width' then Result := D.StereoWidth
  else Result := 0.5;
end;

function TStudioToneRigModal.FormatKnobReadout(const AKey: String; const AVal: Double): String;
begin
  if AKey = 'delay_time' then
    Result := IntToStr(Round(75.0 + AVal * 625.0)) + 'ms'
  else if AKey = 'reverb_decay' then
    Result := FormatFloat('0.0', 0.55 + AVal * 6.2) + 's'
  else if (AKey = 'bass') or (AKey = 'mid') or (AKey = 'treble') then
    Result := FormatFloat('0.0', AVal * 10.0)
  else if AKey = 'stereo_width' then
    Result := IntToStr(Round(30.0 + AVal * 145.0)) + '%'
  else
    Result := IntToStr(Round(AVal * 100.0));
end;

procedure TStudioToneRigModal.AutoEnablePedalForKnob(const AKey: String);
begin
  FRig.Enabled := True;
  if (AKey = 'drive_amount') or (AKey = 'fuzz_amount') or (AKey = 'drive_tone') then
    FRig.DriveEnabled := True
  else if (AKey = 'bass') or (AKey = 'mid') or (AKey = 'treble') or (AKey = 'presence') then
    FRig.ToneEnabled := True
  else if (AKey = 'mod_rate') or (AKey = 'mod_depth') or (AKey = 'mod_mix') then
  begin
    FRig.ModEnabled := True;
    if FRig.ModKind = tmkNone then FRig.ModKind := tmkChorus;
  end
  else if (AKey = 'delay_time') or (AKey = 'delay_feedback') or (AKey = 'delay_mix') then
    FRig.DelayEnabled := True
  else if (AKey = 'reverb_decay') or (AKey = 'reverb_shimmer') or (AKey = 'reverb_mix') then
    FRig.ReverbEnabled := True
  else if (AKey = 'comp_punch') or (AKey = 'tape_warmth') or (AKey = 'stereo_width') then
    FRig.WarmthEnabled := True;
end;

procedure TStudioToneRigModal.SetKnobValue(const AKey: String; const AVal: Double;
  const AMarkCustom: Boolean);
var
  V: Double;
begin
  V := Clamp01(AVal);
  if AKey = 'drive_amount' then FRig.DriveAmount := V
  else if AKey = 'fuzz_amount' then FRig.FuzzAmount := V
  else if AKey = 'drive_tone' then FRig.DriveTone := V
  else if AKey = 'bass' then FRig.Bass := V
  else if AKey = 'mid' then FRig.Mid := V
  else if AKey = 'treble' then FRig.Treble := V
  else if AKey = 'presence' then FRig.Presence := V
  else if AKey = 'mod_rate' then FRig.ModRate := V
  else if AKey = 'mod_depth' then FRig.ModDepth := V
  else if AKey = 'mod_mix' then FRig.ModMix := V
  else if AKey = 'delay_time' then FRig.DelayTime := V
  else if AKey = 'delay_feedback' then FRig.DelayFeedback := V
  else if AKey = 'delay_mix' then FRig.DelayMix := V
  else if AKey = 'reverb_decay' then FRig.ReverbDecay := V
  else if AKey = 'reverb_shimmer' then FRig.ReverbShimmer := V
  else if AKey = 'reverb_mix' then FRig.ReverbMix := V
  else if AKey = 'comp_punch' then FRig.CompPunch := V
  else if AKey = 'tape_warmth' then FRig.TapeWarmth := V
  else if AKey = 'stereo_width' then FRig.StereoWidth := V;

  if AMarkCustom then
  begin
    AutoEnablePedalForKnob(AKey);
    FRig.PresetId := 'custom';
    FRig.PresetLabel := 'Custom Rig';
    FDryBypass := False;
  end;
end;

function TStudioToneRigModal.BuildKnobHtml(const AKey, ALabel, AColor: String;
  const AVal: Double): String;
var
  LDeg, LOffset: Double;
  LTicks: String;
  I: Integer;
  LAng, X1, Y1, X2, Y2: Double;
begin
  LDeg := -135.0 + Clamp01(AVal) * 270.0;
  LOffset := CKnobArcTotalLen * (1.0 - Clamp01(AVal));

  { 11 etched aluminum radial calibration ticks around 270 degree sweep }
  LTicks := '';
  for I := 0 to 10 do
  begin
    LAng := (-225.0 + I * 27.0) * Pi / 180.0;
    X1 := 32.0 + Cos(LAng) * 28.0;
    Y1 := 32.0 + Sin(LAng) * 28.0;
    X2 := 32.0 + Cos(LAng) * 30.6;
    Y2 := 32.0 + Sin(LAng) * 30.6;
    LTicks := LTicks + '<line x1="' + FormatFloat('0.0', X1) + '" y1="' + FormatFloat('0.0', Y1) +
      '" x2="' + FormatFloat('0.0', X2) + '" y2="' + FormatFloat('0.0', Y2) +
      '" stroke="rgba(226,232,240,' + IfThen((I = 0) or (I = 5) or (I = 10), '0.58', '0.26') +
      ')" stroke-width="' + IfThen((I = 0) or (I = 5) or (I = 10), '1.4', '1.0') + '" stroke-linecap="round"/>';
  end;

  Result :=
    '<div class="hw-knob-wrap" data-knob-key="' + AKey + '" tabindex="0" role="slider" ' +
    'aria-label="' + EscapeHtml(ALabel) + '" aria-valuemin="0" aria-valuemax="100" ' +
    'aria-valuenow="' + IntToStr(Round(Clamp01(AVal) * 100.0)) + '" ' +
    'title="Drag vertically to turn (Shift = fine, wheel = nudge, double-click = reset)">' +
    '<svg class="hw-knob-svg" viewBox="0 0 64 64" width="60" height="60" aria-hidden="true">' +
      '<defs>' +
        '<radialGradient id="kcap-' + AKey + '" cx="36%" cy="28%" r="68%">' +
          '<stop offset="0%" stop-color="#475569"/>' +
          '<stop offset="48%" stop-color="#1e293b"/>' +
          '<stop offset="100%" stop-color="#0b101b"/>' +
        '</radialGradient>' +
        '<linearGradient id="kring-' + AKey + '" x1="0%" y1="0%" x2="100%" y2="100%">' +
          '<stop offset="0%" stop-color="#94a3b8" stop-opacity="0.65"/>' +
          '<stop offset="50%" stop-color="#1e293b" stop-opacity="0.8"/>' +
          '<stop offset="100%" stop-color="#475569" stop-opacity="0.55"/>' +
        '</linearGradient>' +
      '</defs>' +
      LTicks +
      '<circle cx="32" cy="32" r="24" fill="none" stroke="rgba(15,23,42,0.88)" stroke-width="4.2" ' +
        'stroke-dasharray="113.1 151" stroke-linecap="round" transform="rotate(135 32 32)"/>' +
      '<circle class="hw-knob-arc" cx="32" cy="32" r="24" fill="none" stroke="' + AColor + '" stroke-width="3.4" ' +
        'stroke-dasharray="113.1 151" stroke-dashoffset="' + FormatFloat('0.0', LOffset) + '" ' +
        'stroke-linecap="round" transform="rotate(135 32 32)"/>' +
      '<circle cx="32" cy="33.2" r="18.2" fill="rgba(0,0,0,0.62)"/>' +
      '<circle cx="32" cy="32" r="18.2" fill="url(#kring-' + AKey + ')"/>' +
      '<circle cx="32" cy="32" r="16.4" fill="url(#kcap-' + AKey + ')" stroke="rgba(255,255,255,0.12)" stroke-width="0.9"/>' +
      '<circle cx="32" cy="32" r="12.2" fill="none" stroke="rgba(255,255,255,0.06)" stroke-width="0.8" stroke-dasharray="2 2"/>' +
      '<g class="hw-knob-rotor" transform="rotate(' + FormatFloat('0.0', LDeg) + ' 32 32)">' +
        '<line x1="32" y1="32" x2="32" y2="17.2" stroke="' + AColor + '" stroke-width="2.6" stroke-linecap="round"/>' +
        '<circle cx="32" cy="18.5" r="1.4" fill="#ffffff"/>' +
      '</g>' +
    '</svg>' +
    '<span class="hw-knob-label">' + EscapeHtml(ALabel) + '</span>' +
    '<span class="hw-knob-val">' + EscapeHtml(FormatKnobReadout(AKey, AVal)) + '</span>' +
    '</div>';
end;

procedure TStudioToneRigModal.SyncKnobVisual(const AKey: String);
var
  LWrap, LArc, LRotor, LValEl: TJSElement;
  LV, LDeg, LOffset: Double;
begin
  LWrap := document.querySelector('#tone-rig-board .hw-knob-wrap[data-knob-key="' + AKey + '"]');
  if LWrap = nil then Exit;
  LV := Clamp01(KnobValue(AKey));
  LDeg := -135.0 + LV * 270.0;
  LOffset := CKnobArcTotalLen * (1.0 - LV);
  LWrap.setAttribute('aria-valuenow', IntToStr(Round(LV * 100.0)));
  LArc := LWrap.querySelector('.hw-knob-arc');
  if LArc <> nil then
    LArc.setAttribute('stroke-dashoffset', FormatFloat('0.0', LOffset));
  LRotor := LWrap.querySelector('.hw-knob-rotor');
  if LRotor <> nil then
    LRotor.setAttribute('transform', 'rotate(' + FormatFloat('0.0', LDeg) + ' 32 32)');
  LValEl := LWrap.querySelector('.hw-knob-val');
  if LValEl <> nil then
    LValEl.textContent := FormatKnobReadout(AKey, LV);
end;

procedure TStudioToneRigModal.SyncAllVisuals;
const
  CKeys: array[0..18] of String = (
    'drive_amount', 'fuzz_amount', 'drive_tone',
    'bass', 'mid', 'treble', 'presence',
    'mod_rate', 'mod_depth', 'mod_mix',
    'delay_time', 'delay_feedback', 'delay_mix',
    'reverb_decay', 'reverb_shimmer', 'reverb_mix',
    'comp_punch', 'tape_warmth', 'stereo_width'
  );
var
  I: Integer;
  LCard: TJSElement;
  LNodes: TJSNodeList;
  LBtn: TJSElement;
  procedure SetPedalState(const APedalId: String; const AOn: Boolean);
  begin
    LCard := document.querySelector('#tone-rig-board .hw-pedal[data-pedal="' + APedalId + '"]');
    if LCard = nil then Exit;
    if AOn then LCard.classList.add('is-on')
    else LCard.classList.remove('is-on');
  end;
begin
  if El('double-track') <> nil then
  begin
    TJSHTMLElement(El('double-track')).hidden := not (FPhysicalStrings and CanDoubleTrackGuitar(FInstrumentId));
    InputEl('double-track-depth').value := IntToStr(Round(FRig.DoubleTrack * 100));
    El('double-track-value').textContent := InputEl('double-track-depth').value + '%';
  end;
  if El('pick-dynamics') <> nil then
  begin
    TJSHTMLElement(El('pick-dynamics')).hidden := not FPhysicalStrings or
      (LowerCase(FInstrumentId) <> 'fuzz-guitar');
    InputEl('pick-dynamics-depth').value := IntToStr(Round(FRig.PickDynamics * 100));
    El('pick-dynamics-value').textContent := InputEl('pick-dynamics-depth').value + '%';
  end;
  if El('attack-dynamics') <> nil then
  begin
    TJSHTMLElement(El('attack-dynamics')).hidden := FRole <> 2;
    InputEl('attack-dynamics-depth').value := IntToStr(Round(FRig.AttackDynamics * 100));
    InputEl('attack-dynamics-depth').setAttribute('aria-valuetext',
      InputEl('attack-dynamics-depth').value + '% performed accent dynamics');
    El('attack-dynamics-value').textContent := InputEl('attack-dynamics-depth').value + '%';
  end;
  if El('pick-separation') <> nil then
  begin
    TJSHTMLElement(El('pick-separation')).hidden := not FPickSeparationSupported;
    InputEl('pick-separation-depth').value := IntToStr(Round(FRig.PickSeparation * 100));
    InputEl('pick-separation-depth').setAttribute('aria-valuetext',
      InputEl('pick-separation-depth').value + '% repeated pick separation');
    El('pick-separation-value').textContent := InputEl('pick-separation-depth').value + '%';
  end;
  if El('tone-motion') <> nil then
  begin
    TJSHTMLElement(El('tone-motion')).hidden := (FRole <> 2) or
      (FPhysicalVoice and (FFamily <> trfElectricGuitar));
    InputEl('tone-motion-depth').value := IntToStr(Round(FRig.ToneMotion * 100));
    El('tone-motion-value').textContent := InputEl('tone-motion-depth').value + '%';
    InputEl('pitch-motion-depth').value := IntToStr(Round(FRig.PitchMotion * 100));
    El('pitch-motion-value').textContent := InputEl('pitch-motion-depth').value + '%';
  end;
  for I := 0 to High(CKeys) do
    SyncKnobVisual(CKeys[I]);

  SetPedalState('drive', FRig.DriveEnabled);
  SetPedalState('tone', FRig.ToneEnabled or (FRig.CabinetIndex >= 0) or (FRig.PickupIndex >= 0));
  SetPedalState('mod', FRig.ModEnabled and (FRig.ModKind <> tmkNone));
  SetPedalState('delay', FRig.DelayEnabled);
  SetPedalState('reverb', FRig.ReverbEnabled);
  SetPedalState('warmth', FRig.WarmthEnabled);

  if SelectEl('tone-rig-cab') <> nil then
    SelectEl('tone-rig-cab').value := IntToStr(FRig.CabinetIndex);
  if SelectEl('tone-rig-pickup') <> nil then
    SelectEl('tone-rig-pickup').value := IntToStr(FRig.PickupIndex);

  LNodes := document.querySelectorAll('#tone-rig-board .hw-mod-pill');
  for I := 0 to LNodes.length - 1 do
  begin
    LBtn := TJSElement(LNodes[I]);
    if LBtn.getAttribute('data-mod-kind') = ToneModKindToKey(FRig.ModKind) then
      LBtn.classList.add('is-active')
    else
      LBtn.classList.remove('is-active');
  end;

  LNodes := document.querySelectorAll('#tone-rig-presets .hw-preset-btn');
  for I := 0 to LNodes.length - 1 do
  begin
    LBtn := TJSElement(LNodes[I]);
    if LBtn.getAttribute('data-preset-id') = FRig.PresetId then
      LBtn.classList.add('is-active')
    else
      LBtn.classList.remove('is-active');
  end;

  if El('tone-rig-active-badge') <> nil then
  begin
    if IsRoleToneRigActive(FRig) then
    begin
      El('tone-rig-active-badge').textContent := IfThen(Trim(FRig.PresetLabel) <> '', FRig.PresetLabel, 'Custom Rig');
      if FPhysicalStrings and CanDoubleTrackGuitar(FInstrumentId) and (FRig.DoubleTrack > 0) then
        El('tone-rig-active-badge').textContent := El('tone-rig-active-badge').textContent +
          ' · 2nd' + #160 + IntToStr(Round(FRig.DoubleTrack * 100)) + '%';
      if FPhysicalStrings and (LowerCase(FInstrumentId) = 'fuzz-guitar') and (FRig.PickDynamics < 1) then
        El('tone-rig-active-badge').textContent := El('tone-rig-active-badge').textContent +
          ' · Pick' + #160 + IntToStr(Round(FRig.PickDynamics * 100)) + '%';
      if (FRole = 2) and (FRig.ToneMotion < 1) then
        El('tone-rig-active-badge').textContent := El('tone-rig-active-badge').textContent +
          ' · Tone' + #160 + IntToStr(Round(FRig.ToneMotion * 100)) + '%';
      if (FRole = 2) and (FRig.PitchMotion < 1) then
        El('tone-rig-active-badge').textContent := El('tone-rig-active-badge').textContent +
          ' · Pitch' + #160 + IntToStr(Round(FRig.PitchMotion * 100)) + '%';
    end
    else
      El('tone-rig-active-badge').textContent := 'Stock (Bypassed)';
  end;
  SyncTransportUI;
end;

procedure TStudioToneRigModal.RenderPresets;
var
  LHost: TJSElement;
  LAll: TToneRigPresets;
  I: Integer;
  LBtn: TJSHTMLButtonElement;
begin
  LHost := El('tone-rig-presets');
  if LHost = nil then Exit;
  LHost.innerHTML := '';
  LAll := ToneRigPresetsForFamily(FFamily);
  for I := 0 to High(LAll) do
  begin
    LBtn := TJSHTMLButtonElement(document.createElement('button'));
    LBtn.setAttribute('type', 'button');
    LBtn.className := 'hw-preset-btn' + IfThen(LAll[I].Id = FRig.PresetId, ' is-active', '');
    LBtn.setAttribute('data-preset-id', LAll[I].Id);
    LBtn.title := LAll[I].Tagline;
    LBtn.innerHTML :=
      '<strong>' + EscapeHtml(LAll[I].Caption) + '</strong>' +
      '<span>' + EscapeHtml(LAll[I].Tagline) + '</span>';
    ListenTone(LBtn, 'click', procedure(AE: TJSEvent)
    var
      LPid: String;
      LP: TToneRigPreset;
    begin
      LPid := TJSElement(AE.currentTarget).getAttribute('data-preset-id');
      if FindToneRigPreset(FFamily, LPid, LP) then
      begin
        { A different amp should keep the independent performance setting.
          Reset to Stock still resets the entire rig. }
        if (FRole = 2) and ((not FPhysicalVoice) or (FFamily = trfElectricGuitar)) and
           ((FRig.ToneMotion < 1.0) or (FRig.PitchMotion < 1.0)) then
        begin
          LP.Rig.ToneMotion := FRig.ToneMotion;
          LP.Rig.PitchMotion := FRig.PitchMotion;
          LP.Rig.Enabled := True;
        end;
        if (FRole = 2) and (FRig.AttackDynamics < 1.0) then
        begin
          LP.Rig.AttackDynamics := FRig.AttackDynamics;
          LP.Rig.Enabled := True;
        end;
        if FPickSeparationSupported and (FRig.PickSeparation > 0) then
        begin
          LP.Rig.PickSeparation := FRig.PickSeparation;
          LP.Rig.Enabled := True;
        end;
        if FPhysicalStrings and CanDoubleTrackGuitar(FInstrumentId) and (FRig.DoubleTrack > 0) then
        begin
          LP.Rig.DoubleTrack := FRig.DoubleTrack;
          LP.Rig.Enabled := True;
        end;
        if FPhysicalStrings and (LowerCase(FInstrumentId) = 'fuzz-guitar') and (FRig.PickDynamics < 1.0) then
        begin
          LP.Rig.PickDynamics := FRig.PickDynamics;
          LP.Rig.Enabled := True;
        end;
        FRig := LP.Rig;
        FDryBypass := False;
        SyncAllVisuals;
        if FAutoAudition then
          RunAuditionAsync;
      end;
    end);
    LHost.appendChild(LBtn);
  end;
end;

procedure TStudioToneRigModal.RenderPedalboard;
var
  LHost: TJSElement;
  LShowElectricHw: Boolean;
  LToneTitle, LPresLabel, LLowLabel, LHighLabel, LDriveTitle: String;
  LHtml, LSelectsHtml, LModBtnsHtml: String;

  function ScrewSvg: String;
  begin
    Result := '<span class="hw-screw" aria-hidden="true"></span>';
  end;

  function FootswitchHtml(const APedalId: String): String;
  begin
    Result :=
      '<div class="hw-foot-zone">' +
        '<button type="button" class="hw-stomp-btn" data-toggle-pedal="' + APedalId + '" ' +
        'title="Click chrome footswitch to engage or bypass this pedal">' +
          '<svg viewBox="0 0 44 44" width="36" height="36" aria-hidden="true">' +
            '<defs>' +
              '<linearGradient id="hex-' + APedalId + '" x1="0%" y1="0%" x2="100%" y2="100%">' +
                '<stop offset="0%" stop-color="#e2e8f0"/><stop offset="50%" stop-color="#64748b"/><stop offset="100%" stop-color="#cbd5e1"/>' +
              '</linearGradient>' +
              '<radialGradient id="plg-' + APedalId + '" cx="35%" cy="30%" r="65%">' +
                '<stop offset="0%" stop-color="#f8fafc"/><stop offset="65%" stop-color="#94a3b8"/><stop offset="100%" stop-color="#334155"/>' +
              '</radialGradient>' +
            '</defs>' +
            '<polygon points="22,3 38,12.5 38,31.5 22,41 6,31.5 6,12.5" fill="url(#hex-' + APedalId + ')" stroke="#0f172a" stroke-width="1.5"/>' +
            '<circle cx="22" cy="22" r="13.5" fill="#1e293b" stroke="rgba(255,255,255,0.22)" stroke-width="1"/>' +
            '<circle cx="22" cy="22" r="10.2" fill="url(#plg-' + APedalId + ')"/>' +
          '</svg>' +
        '</button>' +
      '</div>';
  end;

begin
  LHost := El('tone-rig-board');
  if LHost = nil then Exit;
  LShowElectricHw := (FFamily = trfElectricGuitar) or (FFamily = trfBass);

  if FFamily = trfSynthElectronic then
  begin
    LDriveTitle := 'ANALOG SATURATION';
    LToneTitle := 'FILTER & EQ';
    LLowLabel := 'Low';
    LHighLabel := 'High';
    LPresLabel := 'Filter';
  end
  else if FFamily = trfAcousticStrings then
  begin
    LDriveTitle := 'PREAMP WARMTH';
    LToneTitle := 'MIC & BODY EQ';
    LLowLabel := 'Body';
    LHighLabel := 'Air';
    LPresLabel := 'Presence';
  end
  else
  begin
    LDriveTitle := 'OVERDRIVE / FUZZ';
    LToneTitle := 'AMP & TONE STACK';
    LLowLabel := 'Bass';
    LHighLabel := 'Treble';
    LPresLabel := 'Presence';
  end;

  LSelectsHtml := '';
  if LShowElectricHw then
  begin
    LSelectsHtml :=
      '<div class="hw-amp-switches">' +
        '<label class="hw-mini-field"><span>Pickup</span>' +
          '<select id="tone-rig-pickup">' +
            '<option value="-1">Stock Pickup</option>' +
            '<option value="0">Single-Coil</option>' +
            '<option value="1">Humbucker PAF</option>' +
            '<option value="2">P-90 Soapbar</option>' +
            '<option value="3">Split P-Bass</option>' +
            '<option value="4">Dual J-Bass</option>' +
            '<option value="6">Piezo Bridge</option>' +
          '</select></label>' +
        '<label class="hw-mini-field"><span>Cabinet</span>' +
          '<select id="tone-rig-cab">' +
            '<option value="-1">Stock Cab</option>' +
            '<option value="0">4×12 Greenback</option>' +
            '<option value="1">4×12 Vintage 30</option>' +
            '<option value="2">1×12 Open Jensen</option>' +
            '<option value="3">8×10 Bass Ampeg</option>' +
            '<option value="4">1×12 Jazz Clean</option>' +
          '</select></label>' +
      '</div>';
  end;

  LModBtnsHtml :=
    '<div class="hw-mod-strip" role="group" aria-label="Modulation pedal mode">' +
      '<button type="button" class="hw-mod-pill" data-mod-kind="chorus">Chorus</button>' +
      '<button type="button" class="hw-mod-pill" data-mod-kind="phaser">Phaser</button>' +
      '<button type="button" class="hw-mod-pill" data-mod-kind="flanger">Flanger</button>' +
      '<button type="button" class="hw-mod-pill" data-mod-kind="tremolo">Tremolo</button>' +
      '<button type="button" class="hw-mod-pill" data-mod-kind="auto_filter">Auto-Wah</button>' +
    '</div>';

  LHtml :=
    // PEDAL 1: OVERDRIVE / FUZZ
    '<div class="hw-pedal pedal-drive" data-pedal="drive">' +
      ScrewSvg + ScrewSvg +
      '<div class="hw-pedal-head"><span class="hw-led led-orange"></span><span class="hw-pedal-title">' + LDriveTitle + '</span></div>' +
      '<div class="hw-knobs-row">' +
        BuildKnobHtml('drive_amount', 'Drive', '#fb923c', FRig.DriveAmount) +
        BuildKnobHtml('fuzz_amount', 'Fuzz', '#f97316', FRig.FuzzAmount) +
        BuildKnobHtml('drive_tone', 'Tone', '#fdba74', FRig.DriveTone) +
      '</div>' +
      FootswitchHtml('drive') +
    '</div>' +

    // PEDAL 2: AMP / FILTER TONE STACK
    '<div class="hw-pedal pedal-amp" data-pedal="tone">' +
      ScrewSvg + ScrewSvg +
      '<div class="hw-pedal-head"><span class="hw-led led-gold"></span><span class="hw-pedal-title">' + LToneTitle + '</span></div>' +
      LSelectsHtml +
      '<div class="hw-knobs-row hw-knobs-4">' +
        BuildKnobHtml('bass', LLowLabel, '#facc15', FRig.Bass) +
        BuildKnobHtml('mid', 'Mid', '#facc15', FRig.Mid) +
        BuildKnobHtml('treble', LHighLabel, '#facc15', FRig.Treble) +
        BuildKnobHtml('presence', LPresLabel, '#fde047', FRig.Presence) +
      '</div>' +
      FootswitchHtml('tone') +
    '</div>' +

    // PEDAL 3: MODULATION
    '<div class="hw-pedal pedal-mod" data-pedal="mod">' +
      ScrewSvg + ScrewSvg +
      '<div class="hw-pedal-head"><span class="hw-led led-cyan"></span><span class="hw-pedal-title">MODULATION</span></div>' +
      LModBtnsHtml +
      '<div class="hw-knobs-row">' +
        BuildKnobHtml('mod_rate', 'Rate', '#22d3ee', FRig.ModRate) +
        BuildKnobHtml('mod_depth', 'Depth', '#06b6d4', FRig.ModDepth) +
        BuildKnobHtml('mod_mix', 'Mix', '#67e8f9', FRig.ModMix) +
      '</div>' +
      FootswitchHtml('mod') +
    '</div>' +

    // PEDAL 4: TAPE ECHO
    '<div class="hw-pedal pedal-delay" data-pedal="delay">' +
      ScrewSvg + ScrewSvg +
      '<div class="hw-pedal-head"><span class="hw-led led-amber"></span><span class="hw-pedal-title">TAPE ECHO</span></div>' +
      '<div class="hw-knobs-row">' +
        BuildKnobHtml('delay_time', 'Time', '#f59e0b', FRig.DelayTime) +
        BuildKnobHtml('delay_feedback', 'Repeats', '#fbbf24', FRig.DelayFeedback) +
        BuildKnobHtml('delay_mix', 'Mix', '#fcd34d', FRig.DelayMix) +
      '</div>' +
      FootswitchHtml('delay') +
    '</div>' +

    // PEDAL 5: BLOOM SHIMMER REVERB
    '<div class="hw-pedal pedal-reverb" data-pedal="reverb">' +
      ScrewSvg + ScrewSvg +
      '<div class="hw-pedal-head"><span class="hw-led led-indigo"></span><span class="hw-pedal-title">BLOOM REVERB</span></div>' +
      '<div class="hw-knobs-row">' +
        BuildKnobHtml('reverb_decay', 'Decay', '#818cf8', FRig.ReverbDecay) +
        BuildKnobHtml('reverb_shimmer', 'Shimmer', '#a78bfa', FRig.ReverbShimmer) +
        BuildKnobHtml('reverb_mix', 'Mix', '#c4b5fd', FRig.ReverbMix) +
      '</div>' +
      FootswitchHtml('reverb') +
    '</div>' +

    // PEDAL 6: TAPE WARMTH & COMP
    '<div class="hw-pedal pedal-warmth" data-pedal="warmth">' +
      ScrewSvg + ScrewSvg +
      '<div class="hw-pedal-head"><span class="hw-led led-emerald"></span><span class="hw-pedal-title">TAPE &amp; COMP</span></div>' +
      '<div class="hw-knobs-row">' +
        BuildKnobHtml('comp_punch', 'Punch', '#34d399', FRig.CompPunch) +
        BuildKnobHtml('tape_warmth', 'Tape', '#10b981', FRig.TapeWarmth) +
        BuildKnobHtml('stereo_width', 'Width', '#6ee7b7', FRig.StereoWidth) +
      '</div>' +
      FootswitchHtml('warmth') +
    '</div>';

  LHost.innerHTML := LHtml;
  BindKnobEvents;
  SyncAllVisuals;
end;

procedure TStudioToneRigModal.BindKnobEvents;
var
  LNodes: TJSNodeList;
  I: Integer;
  LEl: TJSElement;
begin
  // Interactive SVG rotary knobs: drag vertically, scroll wheel, double-click reset, arrow keys
  LNodes := document.querySelectorAll('#tone-rig-board .hw-knob-wrap');
  for I := 0 to LNodes.length - 1 do
  begin
    LEl := TJSElement(LNodes[I]);
    ListenTone(LEl, 'pointerdown', procedure(AE: TJSEvent)
    var
      LKey: String;
    begin
      AE.preventDefault;
      LKey := TJSElement(AE.currentTarget).getAttribute('data-knob-key');
      FDragKnobKey := LKey;
      FDragStartY := EvClientY(AE);
      FDragStartVal := KnobValue(LKey);
      FDragDefaultVal := KnobDefault(LKey);
      TJSElement(AE.currentTarget).classList.add('is-turning');
    end);

    ListenTone(LEl, 'wheel', procedure(AE: TJSEvent)
    var
      LKey: String;
      LDelta: Double;
    begin
      AE.preventDefault;
      LKey := TJSElement(AE.currentTarget).getAttribute('data-knob-key');
      LDelta := IfThen(EvDeltaY(AE) < 0.0, 0.03, -0.03);
      SetKnobValue(LKey, KnobValue(LKey) + LDelta, True);
      SyncAllVisuals;
    end);

    ListenTone(LEl, 'dblclick', procedure(AE: TJSEvent)
    var
      LKey: String;
    begin
      LKey := TJSElement(AE.currentTarget).getAttribute('data-knob-key');
      SetKnobValue(LKey, KnobDefault(LKey), True);
      SyncAllVisuals;
    end);

    ListenTone(LEl, 'keydown', procedure(AE: TJSEvent)
    var
      LKey, LKbd: String;
    begin
      LKbd := EvKey(AE);
      LKey := TJSElement(AE.currentTarget).getAttribute('data-knob-key');
      if (LKbd = 'ArrowUp') or (LKbd = 'ArrowRight') then
      begin
        AE.preventDefault;
        SetKnobValue(LKey, KnobValue(LKey) + 0.04, True);
        SyncAllVisuals;
      end
      else if (LKbd = 'ArrowDown') or (LKbd = 'ArrowLeft') then
      begin
        AE.preventDefault;
        SetKnobValue(LKey, KnobValue(LKey) - 0.04, True);
        SyncAllVisuals;
      end
      else if LKbd = 'Home' then
      begin
        AE.preventDefault;
        SetKnobValue(LKey, 0.0, True);
        SyncAllVisuals;
      end
      else if LKbd = 'End' then
      begin
        AE.preventDefault;
        SetKnobValue(LKey, 1.0, True);
        SyncAllVisuals;
      end;
    end);
  end;

  // Physical chrome footswitch stomp toggles
  LNodes := document.querySelectorAll('#tone-rig-board .hw-stomp-btn');
  for I := 0 to LNodes.length - 1 do
  begin
    LEl := TJSElement(LNodes[I]);
    ListenTone(LEl, 'click', procedure(AE: TJSEvent)
    var
      LPedal: String;
    begin
      LPedal := TJSElement(AE.currentTarget).getAttribute('data-toggle-pedal');
      if LPedal = 'drive' then FRig.DriveEnabled := not FRig.DriveEnabled
      else if LPedal = 'tone' then FRig.ToneEnabled := not FRig.ToneEnabled
      else if LPedal = 'mod' then
      begin
        FRig.ModEnabled := not FRig.ModEnabled;
        if FRig.ModEnabled and (FRig.ModKind = tmkNone) then FRig.ModKind := tmkChorus;
      end
      else if LPedal = 'delay' then FRig.DelayEnabled := not FRig.DelayEnabled
      else if LPedal = 'reverb' then FRig.ReverbEnabled := not FRig.ReverbEnabled
      else if LPedal = 'warmth' then FRig.WarmthEnabled := not FRig.WarmthEnabled;

      FRig.Enabled := True;
      NormalizeRoleToneRig(FRig);
      if FRig.Enabled then
      begin
        FRig.PresetId := 'custom';
        FRig.PresetLabel := 'Custom Rig';
        FDryBypass := False;
      end
      else
      begin
        FRig.PresetId := 'stock';
        FRig.PresetLabel := 'Stock';
      end;
      SyncAllVisuals;
    end);
  end;

  // Modulation mode selector pills
  LNodes := document.querySelectorAll('#tone-rig-board .hw-mod-pill');
  for I := 0 to LNodes.length - 1 do
  begin
    LEl := TJSElement(LNodes[I]);
    ListenTone(LEl, 'click', procedure(AE: TJSEvent)
    var
      LMk: TToneModKind;
    begin
      if TryParseToneModKind(TJSElement(AE.currentTarget).getAttribute('data-mod-kind'), LMk) then
      begin
        FRig.ModKind := LMk;
        FRig.ModEnabled := True;
        FRig.Enabled := True;
        FRig.PresetId := 'custom';
        FRig.PresetLabel := 'Custom Rig';
        FDryBypass := False;
        SyncAllVisuals;
      end;
    end);
  end;

  // Pickup & Cabinet dropdowns (when present for guitars/basses)
  if SelectEl('tone-rig-pickup') <> nil then
    ListenTone(SelectEl('tone-rig-pickup'), 'change', procedure(AE: TJSEvent)
    begin
      FRig.PickupIndex := StrToIntDef(SelectEl('tone-rig-pickup').value, -1);
      if FRig.PickupIndex >= 0 then
      begin
        FRig.Enabled := True;
        FRig.PresetId := 'custom';
        FRig.PresetLabel := 'Custom Rig';
        FDryBypass := False;
      end;
      SyncAllVisuals;
    end);
  if SelectEl('tone-rig-cab') <> nil then
    ListenTone(SelectEl('tone-rig-cab'), 'change', procedure(AE: TJSEvent)
    begin
      FRig.CabinetIndex := StrToIntDef(SelectEl('tone-rig-cab').value, -1);
      if FRig.CabinetIndex >= 0 then
      begin
        FRig.Enabled := True;
        FRig.PresetId := 'custom';
        FRig.PresetLabel := 'Custom Rig';
        FDryBypass := False;
      end;
      SyncAllVisuals;
    end);
end;

procedure TStudioToneRigModal.HandlePointerMove(const AE: TJSEvent);
var
  LSens, LNewVal: Double;
begin
  if FDragKnobKey = '' then Exit;
  LSens := IfThen(EvShiftKey(AE), 320.0, 130.0);
  LNewVal := Clamp01(FDragStartVal + (FDragStartY - EvClientY(AE)) / LSens);
  SetKnobValue(FDragKnobKey, LNewVal, True);
  SyncAllVisuals;
end;

procedure TStudioToneRigModal.HandlePointerUp(const AE: TJSEvent);
var
  LWrap: TJSElement;
begin
  if FDragKnobKey = '' then Exit;
  LWrap := document.querySelector('#tone-rig-board .hw-knob-wrap[data-knob-key="' + FDragKnobKey + '"]');
  if LWrap <> nil then LWrap.classList.remove('is-turning');
  FDragKnobKey := '';
end;

procedure TStudioToneRigModal.SetAuditionStatus(const AText: String;
  const ALoading: Boolean; const AIsError: Boolean);
var
  LEl: TJSElement;
begin
  FIsLoadingAudio := ALoading;
  LEl := El('tone-rig-audition-status');
  if LEl <> nil then
  begin
    LEl.textContent := AText;
    if AIsError then LEl.classList.add('is-error')
    else LEl.classList.remove('is-error');
  end;
  SyncTransportUI;
end;

procedure TStudioToneRigModal.SyncTransportUI;
var
  LAud: TJSHTMLAudioElement;
  LPlaying: Boolean;
  LBtn: TJSElement;
begin
  LAud := AudioEl('tone-rig-audio');
  LPlaying := (LAud <> nil) and (not LAud.paused) and (not LAud.ended) and (LAud.src <> '');
  LBtn := El('btn-tone-rig-play');
  if LBtn <> nil then
  begin
    if FIsLoadingAudio then
    begin
      LBtn.textContent := 'Rendering Preview…';
      LBtn.classList.add('is-loading');
      LBtn.classList.remove('is-playing');
    end
    else if LPlaying then
    begin
      LBtn.textContent := '■ Stop Preview';
      LBtn.classList.remove('is-loading');
      LBtn.classList.add('is-playing');
    end
    else
    begin
      LBtn.textContent := '▶ Audition Rig';
      LBtn.classList.remove('is-loading');
      LBtn.classList.remove('is-playing');
    end;
  end;

  if El('tone-motion-hint') <> nil then
  begin
    if FSourceMode <> 'song' then
      El('tone-motion-hint').textContent := 'Test Riff has no recorded gestures. Choose a song excerpt to hear these controls.'
    else if FDryBypass then
      El('tone-motion-hint').textContent := 'Dry uses the original patch with full recorded motion. Switch back to compare your settings.'
    else if FPhysicalVoice then
      El('tone-motion-hint').textContent := 'Measured notes can change the guitar tone and pitch. At 0% the player uses its usual technique.'
    else
      El('tone-motion-hint').textContent := 'Tone moves low-pass filters on measured notes and holds. Pitch follows measured attacks. At 0% the patch keeps its own movement.';
  end;
  if El('btn-tone-src-song') <> nil then
  begin
    if FSourceMode = 'song' then El('btn-tone-src-song').classList.add('is-active')
    else El('btn-tone-src-song').classList.remove('is-active');
  end;
  if El('btn-tone-src-riff') <> nil then
  begin
    if FSourceMode = 'riff' then El('btn-tone-src-riff').classList.add('is-active')
    else El('btn-tone-src-riff').classList.remove('is-active');
  end;
  if El('btn-tone-ab-wet') <> nil then
  begin
    if not FDryBypass then El('btn-tone-ab-wet').classList.add('is-active')
    else El('btn-tone-ab-wet').classList.remove('is-active');
  end;
  if El('btn-tone-ab-dry') <> nil then
  begin
    if FDryBypass then El('btn-tone-ab-dry').classList.add('is-active')
    else El('btn-tone-ab-dry').classList.remove('is-active');
  end;
end;

procedure TStudioToneRigModal.StopAudition;
var
  LAud: TJSHTMLAudioElement;
begin
  Inc(FAuditionSeq);
  LAud := AudioEl('tone-rig-audio');
  if LAud <> nil then
  begin
    try
      LAud.pause;
      LAud.currentTime := 0;
    except
    end;
  end;
  FIsLoadingAudio := False;
  SyncTransportUI;
end;

procedure TStudioToneRigModal.RunAuditionAsync;
var
  LSeq: Integer;
  LBody: TJSObject;
  LResp: TJSResponse;
  LBlob: TJSBlob;
  LNewUrl, LOldUrl: String;
  LAud: TJSHTMLAudioElement;
  LStartMs: Double;
begin
  if not Assigned(FApiFetch) then Exit;
  Inc(FAuditionSeq);
  LSeq := FAuditionSeq;
  LStartMs := TJSDate.now;

  LAud := AudioEl('tone-rig-audio');
  if LAud <> nil then
  begin
    try LAud.pause; except end;
  end;

  SetAuditionStatus('Synthesizing live Pythian DSP preview…', True, False);

  LBody := TJSObject.new;
  LBody['job_id'] := FJobId;
  LBody['role'] := FRole;
  LBody['instrument_id'] := FInstrumentId;
  LBody['physical_strings'] := FPhysicalStrings;
  LBody['harmonic_clash_guard'] := FHarmonicGuard;
  LBody['source_mode'] := FSourceMode;
  if (FSourceMode = 'song') and (FStartFrame >= 0) then
    LBody['start_frame'] := FStartFrame;
  LBody['dry_bypass'] := FDryBypass;
  LBody['tone_rig'] := EncodeRigToJS(FRig);

  try
    LResp := await(TJSResponse, FApiFetch('/api/studio/tone-preview', 'POST', TJSJSON.stringify(LBody)));
    if LSeq <> FAuditionSeq then Exit;
    if not LResp.ok then
    begin
      SetAuditionStatus('Preview error (HTTP ' + IntToStr(LResp.status) + '): ' +
        Trim(String(await(JSValue, LResp.text))), False, True);
      Exit;
    end;
    LBlob := TJSBlob(await(JSValue, LResp.blob));
    if LSeq <> FAuditionSeq then Exit;

    LOldUrl := FAudioUrl;
    LNewUrl := '';
    asm
      LNewUrl = URL.createObjectURL(LBlob);
      if (LOldUrl) { try { URL.revokeObjectURL(LOldUrl); } catch (e) {} }
    end;
    FAudioUrl := LNewUrl;

    if LAud <> nil then
    begin
      LAud.src := FAudioUrl;
      LAud.currentTime := 0;
      asm
        try {
          var p = LAud.play();
          if (p && typeof p.catch === 'function') {
            p.catch(function() {});
          }
        } catch (e) {}
      end;
    end;
    SetAuditionStatus(
      IfThen(FDryBypass, 'Dry Stock', IfThen(IsRoleToneRigActive(FRig), FRig.PresetLabel, 'Stock')) +
      ' · ' + IfThen(FSourceMode = 'song', FSongLabel, 'Test Riff') +
      ' (' + IntToStr(Round(TJSDate.now - LStartMs)) + ' ms)',
      False, False);
  except
    on E: Exception do
    begin
      if LSeq <> FAuditionSeq then Exit;
      SetAuditionStatus('Preview failed: ' + E.Message, False, True);
    end;
  end;
end;

procedure TStudioToneRigModal.BindEvents;
var
  LAud: TJSHTMLAudioElement;
begin
  ListenTone(window, 'pointermove', procedure(AE: TJSEvent) begin HandlePointerMove(AE); end);
  ListenTone(window, 'pointerup', procedure(AE: TJSEvent) begin HandlePointerUp(AE); end);
  ListenTone(window, 'pointercancel', procedure(AE: TJSEvent) begin HandlePointerUp(AE); end);

  ListenTone(El('btn-tone-rig-close'), 'click', procedure(AE: TJSEvent) begin Close; end);
  ListenTone(El('btn-tone-rig-cancel'), 'click', procedure(AE: TJSEvent) begin Close; end);
  ListenTone(El('tone-rig-modal'), 'click', procedure(AE: TJSEvent)
  begin
    if AE.target = El('tone-rig-modal') then Close;
  end);

  ListenTone(El('btn-tone-rig-reset'), 'click', procedure(AE: TJSEvent)
  begin
    FRig := DefaultRoleToneRig;
    FDryBypass := False;
    SyncAllVisuals;
    if FAutoAudition then RunAuditionAsync;
  end);

  ListenTone(El('btn-tone-rig-apply'), 'click', procedure(AE: TJSEvent)
  begin
    StopAudition;
    NormalizeRoleToneRig(FRig);
    if Assigned(FOnApply) then
      FOnApply(FRole, FRig);
    Close;
  end);

  ListenTone(El('btn-tone-rig-play'), 'click', procedure(AE: TJSEvent)
  var
    LA: TJSHTMLAudioElement;
    LPlaying: Boolean;
  begin
    LA := AudioEl('tone-rig-audio');
    LPlaying := (LA <> nil) and (not LA.paused) and (not LA.ended) and (LA.src <> '');
    if FIsLoadingAudio or LPlaying then
      StopAudition
    else
      RunAuditionAsync;
  end);

  ListenTone(El('btn-tone-src-song'), 'click', procedure(AE: TJSEvent)
  begin
    FSourceMode := 'song';
    SyncTransportUI;
    RunAuditionAsync;
  end);
  ListenTone(El('btn-tone-src-riff'), 'click', procedure(AE: TJSEvent)
  begin
    FSourceMode := 'riff';
    SyncTransportUI;
    RunAuditionAsync;
  end);
  ListenTone(El('btn-tone-ab-wet'), 'click', procedure(AE: TJSEvent)
  begin
    FDryBypass := False;
    SyncTransportUI;
    RunAuditionAsync;
  end);
  ListenTone(El('btn-tone-ab-dry'), 'click', procedure(AE: TJSEvent)
  begin
    FDryBypass := True;
    SyncTransportUI;
    RunAuditionAsync;
  end);
  ListenTone(InputEl('double-track-depth'), 'input', procedure(AE: TJSEvent)
  begin
    FRig.DoubleTrack := Clamp01(StrToIntDef(InputEl('double-track-depth').value, 0) / 100.0);
    FRig.Enabled := True;
    NormalizeRoleToneRig(FRig);
    FDryBypass := False;
    SyncAllVisuals;
  end);
  ListenTone(InputEl('double-track-depth'), 'change', procedure(AE: TJSEvent)
  begin
    if FAutoAudition then RunAuditionAsync;
  end);
  ListenTone(InputEl('pick-dynamics-depth'), 'input', procedure(AE: TJSEvent)
  begin
    FRig.PickDynamics := Clamp01(StrToIntDef(InputEl('pick-dynamics-depth').value, 100) / 100.0);
    FRig.Enabled := True;
    NormalizeRoleToneRig(FRig);
    FDryBypass := False;
    SyncAllVisuals;
  end);
  ListenTone(InputEl('pick-dynamics-depth'), 'change', procedure(AE: TJSEvent)
  begin
    if FAutoAudition then RunAuditionAsync;
  end);
  ListenTone(InputEl('attack-dynamics-depth'), 'input', procedure(AE: TJSEvent)
  begin
    FRig.AttackDynamics := Clamp01(
      StrToIntDef(InputEl('attack-dynamics-depth').value, 100) / 100.0);
    FRig.Enabled := True;
    FRig.PresetId := 'custom';
    FRig.PresetLabel := 'Custom Rig';
    NormalizeRoleToneRig(FRig);
    FDryBypass := False;
    SyncAllVisuals;
  end);
  ListenTone(InputEl('attack-dynamics-depth'), 'change', procedure(AE: TJSEvent)
  begin
    if FAutoAudition and (FSourceMode = 'song') then RunAuditionAsync;
  end);
  ListenTone(InputEl('pick-separation-depth'), 'input', procedure(AE: TJSEvent)
  begin
    FRig.PickSeparation := Clamp01(
      StrToIntDef(InputEl('pick-separation-depth').value, 0) / 100.0);
    FRig.Enabled := True;
    FRig.PresetId := 'custom';
    FRig.PresetLabel := 'Custom Rig';
    NormalizeRoleToneRig(FRig);
    FDryBypass := False;
    SyncAllVisuals;
  end);
  ListenTone(InputEl('pick-separation-depth'), 'change', procedure(AE: TJSEvent)
  begin
    if FAutoAudition and (FSourceMode = 'song') then RunAuditionAsync;
  end);
  ListenTone(InputEl('tone-motion-depth'), 'input', procedure(AE: TJSEvent)
  begin
    FRig.ToneMotion := Clamp01(StrToIntDef(InputEl('tone-motion-depth').value, 100) / 100.0);
    FRig.Enabled := True;
    NormalizeRoleToneRig(FRig);
    FDryBypass := False;
    SyncAllVisuals;
  end);
  ListenTone(InputEl('tone-motion-depth'), 'change', procedure(AE: TJSEvent)
  begin
    if FAutoAudition and (FSourceMode = 'song') then RunAuditionAsync;
  end);
  ListenTone(InputEl('pitch-motion-depth'), 'input', procedure(AE: TJSEvent)
  begin
    FRig.PitchMotion := Clamp01(StrToIntDef(InputEl('pitch-motion-depth').value, 100) / 100.0);
    FRig.Enabled := True;
    NormalizeRoleToneRig(FRig);
    FDryBypass := False;
    SyncAllVisuals;
  end);
  ListenTone(InputEl('pitch-motion-depth'), 'change', procedure(AE: TJSEvent)
  begin
    if FAutoAudition and (FSourceMode = 'song') then RunAuditionAsync;
  end);
  ListenTone(InputEl('tone-rig-auto-audition'), 'change', procedure(AE: TJSEvent)
  begin
    FAutoAudition := InputEl('tone-rig-auto-audition').checked;
  end);

  LAud := AudioEl('tone-rig-audio');
  if LAud <> nil then
  begin
    ListenTone(LAud, 'play', procedure(AE: TJSEvent) begin SyncTransportUI; end);
    ListenTone(LAud, 'pause', procedure(AE: TJSEvent) begin SyncTransportUI; end);
    ListenTone(LAud, 'ended', procedure(AE: TJSEvent) begin SyncTransportUI; end);
  end;
end;

procedure TStudioToneRigModal.OpenForRole(const ARole: Integer;
  const AJobId, AInstrumentId, AInstrumentCaption: String;
  const APhysicalStrings, AHarmonicGuard: Boolean; const ACurrentRig: TRoleToneRig;
  const AStartFrame: Double; const ACueLabel: String);
const
  CRoleNames: array[0..2] of String = ('Bass', 'Chords / Harmony', 'Lead');
var
  LModal: TJSElement;
  LKind: TPhysicalInstrumentKind;
begin
  if not IsOpen then FReturnFocus := document.activeElement;
  StopAudition;
  FRole := Max(0, Min(2, ARole));
  FJobId := Trim(AJobId);
  FStartFrame := AStartFrame;
  FSongLabel := 'Song Excerpt';
  if (FStartFrame >= 0) and (ACueLabel <> '') then FSongLabel := ACueLabel;
  if El('btn-tone-src-song') <> nil then El('btn-tone-src-song').textContent := FSongLabel;
  FInstrumentId := Trim(AInstrumentId);
  FInstrumentCaption := IfThen(Trim(AInstrumentCaption) <> '', Trim(AInstrumentCaption), FInstrumentId);
  FPhysicalStrings := APhysicalStrings;
  FHarmonicGuard := AHarmonicGuard;
  FFamily := ClassifyInstrumentToneFamily(FInstrumentId);
  FPhysicalVoice := FPhysicalStrings and TryMapRecipeIdToPhysicalKind(FInstrumentId, LKind);
  FRig := ACurrentRig;
  NormalizeRoleToneRig(FRig);
  FPickSeparationSupported := SanitizePickSeparation(FInstrumentId,
    FPhysicalStrings, FRig);
  FDryBypass := False;
  FSourceMode := IfThen(FJobId <> '', 'song', 'riff');

  if El('tone-rig-title') <> nil then
    El('tone-rig-title').textContent := ToneRigFamilyLabel(FFamily);
  if El('tone-rig-sub') <> nil then
    El('tone-rig-sub').textContent :=
      CRoleNames[FRole] + ' · ' + FInstrumentCaption +
      IfThen(FPhysicalVoice, ' · Physical Engine', ' · Studio Synth Engine');
  if InputEl('tone-rig-auto-audition') <> nil then
    InputEl('tone-rig-auto-audition').checked := FAutoAudition;

  RenderPresets;
  RenderPedalboard;
  if FStartFrame >= 0 then
    SetAuditionStatus('Audition Rig starts on your selected note. Change the sound and play again.')
  else
    SetAuditionStatus('Choose a sound, then use Audition Rig to hear it.');

  LModal := El('tone-rig-modal');
  if LModal <> nil then
  begin
    LModal.removeAttribute('hidden');
    if El('btn-tone-rig-play') <> nil then TJSHTMLElement(El('btn-tone-rig-play')).focus;
  end;
end;

procedure TStudioToneRigModal.Close;
var
  LModal: TJSElement;
begin
  StopAudition;
  LModal := El('tone-rig-modal');
  if LModal <> nil then
    LModal.setAttribute('hidden', 'hidden');
  if FReturnFocus <> nil then
  begin
    TJSHTMLElement(FReturnFocus).focus;
    FReturnFocus := nil;
  end;
end;

function TStudioToneRigModal.IsOpen: Boolean;
var
  LModal: TJSElement;
begin
  LModal := El('tone-rig-modal');
  Result := (LModal <> nil) and (not LModal.hasAttribute('hidden'));
end;

end.
