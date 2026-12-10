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
unit pythian.studio.drumrig;

{$mode delphi}
{$H+}
{$modeswitch asyncprocedures}

interface

uses
  SysUtils, Math, Web, JS,
  pythian.percussion,
  pythian.phys.drum.types;

type
  TDrumEventProc = reference to procedure(AE: TJSEvent);
  TDrumApiFetch = function(const AUrl, AMethod, ABody: String): TJSPromise of object;
  TDrumApplyCallback = procedure(const APhysMode: String; const AHasCustomRig: Boolean;
    const ARig: TPhysicalDrumRig) of object;

  { Physical Percussion & Biomechanical Drummer Console modal controller:
    - Custom SVG knurled metallic rotary knobs with 270 deg glowing LED arcs
    - Pointer vertical drag (Shift = fine), mouse-wheel fine tune, dblclick reset & keyboard arrows
    - Curated Studio / Heavy Stone / Vintage / Dry / Brushed / WDF 808 presets + Auto acoustic profile
    - Live real-DSP audition via POST /api/studio/drum-preview (Song Drums vs Dynamic Fill Groove,
      Physical Kit vs Legacy Synth A/B bypass). }
  TStudioDrumRigModal = class
  private
    FApiFetch: TDrumApiFetch;
    FOnApply: TDrumApplyCallback;
    FJobId: String;
    FKitKey: String;
    FPhysMode: String;     // 'auto' | 'on' | 'off'
    FHasCustomRig: Boolean;
    FRig: TPhysicalDrumRig;
    FSourceMode: String;   // 'song' | 'groove'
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
    function BuildKnobHtml(const AKey, ALabel, AColor: String; const AVal: Double): String;
    procedure SyncKnobVisual(const AKey: String);
    procedure SyncAllVisuals;
    procedure RenderPresets;
    procedure RenderConsole;
    procedure BindKnobEvents;
    procedure HandlePointerMove(const AE: TJSEvent);
    procedure HandlePointerUp(const AE: TJSEvent);
    procedure SetAuditionStatus(const AText: String; const ALoading: Boolean = False;
      const AIsError: Boolean = False);
    procedure StopAudition;
    procedure RunAuditionAsync; async;
    procedure SyncTransportUI;
  public
    constructor Create(const AApiFetch: TDrumApiFetch; const AOnApply: TDrumApplyCallback);
    procedure BindEvents;
    procedure OpenForJob(const AJobId, AKitKey, APhysMode: String;
      const AHasCustomRig: Boolean; const ACurrentRig: TPhysicalDrumRig);
    procedure Close;
    function IsOpen: Boolean;
    class function EncodeRigToJS(const ARig: TPhysicalDrumRig): TJSObject;
    class function DecodeRigFromJS(const AObj: TJSObject): TPhysicalDrumRig;
    class function PresetCaptionForId(const APresetId: String): String;
    class function RigBadgeLabel(const APhysMode: String; const AHasCustomRig: Boolean;
      const ARig: TPhysicalDrumRig): String;
  end;

implementation

uses
  StrUtils;

const
  CDrumKnobArcLen = 113.097; // 270/360 * 2 * pi * 24

procedure ListenDrum(const ATarget: TJSEventTarget; const AEvent: String;
  const AHandler: TDrumEventProc);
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

function ScrewSvg: String;
begin
  Result := '<span class="hw-screw" aria-hidden="true"></span>';
end;

constructor TStudioDrumRigModal.Create(const AApiFetch: TDrumApiFetch;
  const AOnApply: TDrumApplyCallback);
begin
  inherited Create;
  FApiFetch := AApiFetch;
  FOnApply := AOnApply;
  FJobId := '';
  FKitKey := 'auto';
  FPhysMode := 'auto';
  FHasCustomRig := False;
  FRig := DefaultPhysicalDrumRig;
  FSourceMode := 'song';
  FDryBypass := False;
  FAutoAudition := True;
  FAuditionSeq := 0;
  FAudioUrl := '';
  FIsLoadingAudio := False;
  FDragKnobKey := '';
end;

function TStudioDrumRigModal.El(const AId: String): TJSElement;
begin
  Result := document.getElementById(AId);
end;

function TStudioDrumRigModal.InputEl(const AId: String): TJSHTMLInputElement;
var
  E: TJSElement;
begin
  E := El(AId);
  if E <> nil then Result := TJSHTMLInputElement(E) else Result := nil;
end;

function TStudioDrumRigModal.SelectEl(const AId: String): TJSHTMLSelectElement;
var
  E: TJSElement;
begin
  E := El(AId);
  if E <> nil then Result := TJSHTMLSelectElement(E) else Result := nil;
end;

function TStudioDrumRigModal.AudioEl(const AId: String): TJSHTMLAudioElement;
var
  E: TJSElement;
begin
  E := El(AId);
  if E <> nil then Result := TJSHTMLAudioElement(E) else Result := nil;
end;

class function TStudioDrumRigModal.EncodeRigToJS(const ARig: TPhysicalDrumRig): TJSObject;
var
  R: TPhysicalDrumRig;
begin
  R := ARig;
  SanitizePhysicalDrumRig(R);
  Result := TJSObject.new;
  Result['enabled'] := R.Enabled;
  Result['preset_id'] := R.PresetId;
  Result['kit_override'] := R.KitOverride;
  Result['kick_tune'] := Round(R.KickTuneSemi * 100.0) / 100.0;
  Result['kick_punch'] := Round(R.KickPunch01 * 1000.0) / 1000.0;
  Result['kick_damp'] := Round(R.KickDamp01 * 1000.0) / 1000.0;
  Result['kick_beater'] := DrumBeaterKey(R.KickBeater);
  Result['snare_tune'] := Round(R.SnareTuneSemi * 100.0) / 100.0;
  Result['snare_wire_tension'] := Round(R.SnareWireTension01 * 1000.0) / 1000.0;
  Result['snare_wire_mix'] := Round(R.SnareWireMix01 * 1000.0) / 1000.0;
  Result['snare_damp'] := Round(R.SnareDamp01 * 1000.0) / 1000.0;
  Result['snare_bleed'] := Round(R.SnareBleed01 * 1000.0) / 1000.0;
  Result['snare_stick'] := DrumBeaterKey(R.SnareStick);
  Result['hat_brightness'] := Round(R.HatBrightness01 * 1000.0) / 1000.0;
  Result['hat_wash'] := Round(R.HatWash01 * 1000.0) / 1000.0;
  Result['hat_tightness'] := Round(R.HatTightness01 * 1000.0) / 1000.0;
  Result['cymbal_size'] := Round(R.CymbalSize01 * 1000.0) / 1000.0;
  Result['overhead_mix'] := Round(R.OverheadMix01 * 1000.0) / 1000.0;
  Result['room_size'] := Round(R.RoomSize01 * 1000.0) / 1000.0;
  Result['bus_glue'] := Round(R.BusGlue01 * 1000.0) / 1000.0;
  Result['human_feel'] := Round(R.Performer.HumanFeel01 * 1000.0) / 1000.0;
  Result['rapid_coupling'] := Round(R.Performer.RapidCoupling01 * 1000.0) / 1000.0;
  Result['wiggle_amount'] := Round(R.Performer.WiggleAmount01 * 1000.0) / 1000.0;
  Result['hand_asymmetry'] := Round(R.Performer.HandAsymmetry01 * 1000.0) / 1000.0;
  Result['micro_timing_ms'] := Round(R.Performer.MicroTimingMs * 100.0) / 100.0;
end;

class function TStudioDrumRigModal.DecodeRigFromJS(const AObj: TJSObject): TPhysicalDrumRig;
var
  LPid: String;
  LBeater: TDrumBeaterMaterial;
begin
  Result := DefaultPhysicalDrumRig;
  if AObj = nil then Exit;
  LPid := Trim(JStr(AObj, 'preset_id', JStr(AObj, 'preset', '')));
  if (LPid <> '') and (LowerCase(LPid) <> 'auto') then
    FindPhysicalDrumPreset(LPid, Result);
  if LPid <> '' then Result.PresetId := LPid;
  Result.Enabled := JBool(AObj, 'enabled', Result.Enabled);
  if isNumber(AObj['kit_override']) then
    Result.KitOverride := Trunc(Double(AObj['kit_override']));
  Result.KickTuneSemi := JNum(AObj, 'kick_tune', Result.KickTuneSemi);
  Result.KickPunch01 := JNum(AObj, 'kick_punch', Result.KickPunch01);
  Result.KickDamp01 := JNum(AObj, 'kick_damp', Result.KickDamp01);
  if TryParseDrumBeater(JStr(AObj, 'kick_beater', ''), LBeater) then Result.KickBeater := LBeater;
  Result.SnareTuneSemi := JNum(AObj, 'snare_tune', Result.SnareTuneSemi);
  Result.SnareWireTension01 := JNum(AObj, 'snare_wire_tension', Result.SnareWireTension01);
  Result.SnareWireMix01 := JNum(AObj, 'snare_wire_mix', Result.SnareWireMix01);
  Result.SnareDamp01 := JNum(AObj, 'snare_damp', Result.SnareDamp01);
  Result.SnareBleed01 := JNum(AObj, 'snare_bleed', Result.SnareBleed01);
  if TryParseDrumBeater(JStr(AObj, 'snare_stick', ''), LBeater) then Result.SnareStick := LBeater;
  Result.HatBrightness01 := JNum(AObj, 'hat_brightness', Result.HatBrightness01);
  Result.HatWash01 := JNum(AObj, 'hat_wash', Result.HatWash01);
  Result.HatTightness01 := JNum(AObj, 'hat_tightness', Result.HatTightness01);
  Result.CymbalSize01 := JNum(AObj, 'cymbal_size', Result.CymbalSize01);
  Result.OverheadMix01 := JNum(AObj, 'overhead_mix', Result.OverheadMix01);
  Result.RoomSize01 := JNum(AObj, 'room_size', Result.RoomSize01);
  Result.BusGlue01 := JNum(AObj, 'bus_glue', Result.BusGlue01);
  Result.Performer.HumanFeel01 := JNum(AObj, 'human_feel', Result.Performer.HumanFeel01);
  Result.Performer.RapidCoupling01 := JNum(AObj, 'rapid_coupling', Result.Performer.RapidCoupling01);
  Result.Performer.WiggleAmount01 := JNum(AObj, 'wiggle_amount', Result.Performer.WiggleAmount01);
  Result.Performer.HandAsymmetry01 := JNum(AObj, 'hand_asymmetry', Result.Performer.HandAsymmetry01);
  Result.Performer.MicroTimingMs := JNum(AObj, 'micro_timing_ms', Result.Performer.MicroTimingMs);
  SanitizePhysicalDrumRig(Result);
end;

class function TStudioDrumRigModal.PresetCaptionForId(const APresetId: String): String;
var
  LAll: TPhysicalDrumPresets;
  I: Integer;
  LKey: String;
begin
  LKey := LowerCase(Trim(APresetId));
  Result := '';
  if (LKey = '') or (LKey = 'auto') or (LKey = 'custom') then Exit;
  LAll := BuiltInPhysicalDrumPresets;
  for I := 0 to High(LAll) do
    if LowerCase(LAll[I].Id) = LKey then
    begin
      Result := LAll[I].LabelText;
      Exit;
    end;
end;

class function TStudioDrumRigModal.RigBadgeLabel(const APhysMode: String;
  const AHasCustomRig: Boolean; const ARig: TPhysicalDrumRig): String;
var
  LM, LCap: String;
begin
  LM := LowerCase(Trim(APhysMode));
  if LM = 'off' then
    Result := 'Synth Off'
  else if AHasCustomRig then
  begin
    LCap := PresetCaptionForId(ARig.PresetId);
    if LCap <> '' then Result := LCap
    else Result := 'Custom Kit';
  end
  else if LM = 'on' then
    Result := 'Physical On'
  else
    Result := 'Auto Phys';
end;

function TStudioDrumRigModal.KnobValue(const AKey: String): Double;
begin
  if AKey = 'kick_tune' then Result := (FRig.KickTuneSemi + 6.0) / 12.0
  else if AKey = 'kick_punch' then Result := FRig.KickPunch01
  else if AKey = 'kick_damp' then Result := FRig.KickDamp01
  else if AKey = 'snare_tune' then Result := (FRig.SnareTuneSemi + 6.0) / 12.0
  else if AKey = 'snare_wire_mix' then Result := FRig.SnareWireMix01
  else if AKey = 'snare_wire_tension' then Result := FRig.SnareWireTension01
  else if AKey = 'snare_damp' then Result := FRig.SnareDamp01
  else if AKey = 'hat_brightness' then Result := FRig.HatBrightness01
  else if AKey = 'hat_wash' then Result := FRig.HatWash01
  else if AKey = 'hat_tightness' then Result := FRig.HatTightness01
  else if AKey = 'cymbal_size' then Result := FRig.CymbalSize01
  else if AKey = 'overhead_mix' then Result := FRig.OverheadMix01
  else if AKey = 'room_size' then Result := FRig.RoomSize01
  else if AKey = 'bus_glue' then Result := FRig.BusGlue01
  else if AKey = 'snare_bleed' then Result := FRig.SnareBleed01 / 0.50
  else if AKey = 'human_feel' then Result := FRig.Performer.HumanFeel01
  else if AKey = 'hand_asymmetry' then Result := FRig.Performer.HandAsymmetry01 / 0.20
  else if AKey = 'rapid_coupling' then Result := FRig.Performer.RapidCoupling01 / 0.85
  else if AKey = 'wiggle_amount' then Result := FRig.Performer.WiggleAmount01 / 0.15
  else if AKey = 'micro_timing_ms' then Result := FRig.Performer.MicroTimingMs / 6.0
  else Result := 0.5;
  Result := Clamp01(Result);
end;

function TStudioDrumRigModal.KnobDefault(const AKey: String): Double;
var
  D: TPhysicalDrumRig;
begin
  D := DefaultPhysicalDrumRig;
  if AKey = 'kick_tune' then Result := 0.5
  else if AKey = 'kick_punch' then Result := D.KickPunch01
  else if AKey = 'kick_damp' then Result := D.KickDamp01
  else if AKey = 'snare_tune' then Result := 0.5
  else if AKey = 'snare_wire_mix' then Result := D.SnareWireMix01
  else if AKey = 'snare_wire_tension' then Result := D.SnareWireTension01
  else if AKey = 'snare_damp' then Result := D.SnareDamp01
  else if AKey = 'hat_brightness' then Result := D.HatBrightness01
  else if AKey = 'hat_wash' then Result := D.HatWash01
  else if AKey = 'hat_tightness' then Result := D.HatTightness01
  else if AKey = 'cymbal_size' then Result := D.CymbalSize01
  else if AKey = 'overhead_mix' then Result := D.OverheadMix01
  else if AKey = 'room_size' then Result := D.RoomSize01
  else if AKey = 'bus_glue' then Result := D.BusGlue01
  else if AKey = 'snare_bleed' then Result := D.SnareBleed01 / 0.50
  else if AKey = 'human_feel' then Result := D.Performer.HumanFeel01
  else if AKey = 'hand_asymmetry' then Result := D.Performer.HandAsymmetry01 / 0.20
  else if AKey = 'rapid_coupling' then Result := D.Performer.RapidCoupling01 / 0.85
  else if AKey = 'wiggle_amount' then Result := D.Performer.WiggleAmount01 / 0.15
  else if AKey = 'micro_timing_ms' then Result := D.Performer.MicroTimingMs / 6.0
  else Result := 0.5;
  Result := Clamp01(Result);
end;

function TStudioDrumRigModal.FormatKnobReadout(const AKey: String; const AVal: Double): String;
var
  V, LSt: Double;
begin
  V := Clamp01(AVal);
  if (AKey = 'kick_tune') or (AKey = 'snare_tune') then
  begin
    LSt := (V * 12.0) - 6.0;
    if Abs(LSt) < 0.08 then Result := '0.0 st'
    else if LSt > 0.0 then Result := '+' + FormatFloat('0.0', LSt) + ' st'
    else Result := FormatFloat('0.0', LSt) + ' st';
  end
  else if AKey = 'snare_bleed' then
    Result := IntToStr(Round(V * 50.0)) + '%'
  else if AKey = 'wiggle_amount' then
    Result := '±' + IntToStr(Round(V * 15.0)) + '%'
  else if AKey = 'hand_asymmetry' then
    Result := IntToStr(Round(V * 20.0)) + '%'
  else if AKey = 'micro_timing_ms' then
    Result := FormatFloat('0.0', V * 6.0) + ' ms'
  else
    Result := IntToStr(Round(V * 100.0)) + '%';
end;

procedure TStudioDrumRigModal.SetKnobValue(const AKey: String; const AVal: Double;
  const AMarkCustom: Boolean);
var
  V: Double;
begin
  V := Clamp01(AVal);
  if AKey = 'kick_tune' then FRig.KickTuneSemi := (V * 12.0) - 6.0
  else if AKey = 'kick_punch' then FRig.KickPunch01 := V
  else if AKey = 'kick_damp' then FRig.KickDamp01 := V
  else if AKey = 'snare_tune' then FRig.SnareTuneSemi := (V * 12.0) - 6.0
  else if AKey = 'snare_wire_mix' then FRig.SnareWireMix01 := V
  else if AKey = 'snare_wire_tension' then FRig.SnareWireTension01 := V
  else if AKey = 'snare_damp' then FRig.SnareDamp01 := V
  else if AKey = 'hat_brightness' then FRig.HatBrightness01 := V
  else if AKey = 'hat_wash' then FRig.HatWash01 := V
  else if AKey = 'hat_tightness' then FRig.HatTightness01 := V
  else if AKey = 'cymbal_size' then FRig.CymbalSize01 := V
  else if AKey = 'overhead_mix' then FRig.OverheadMix01 := V
  else if AKey = 'room_size' then FRig.RoomSize01 := V
  else if AKey = 'bus_glue' then FRig.BusGlue01 := V
  else if AKey = 'snare_bleed' then FRig.SnareBleed01 := V * 0.50
  else if AKey = 'human_feel' then FRig.Performer.HumanFeel01 := V
  else if AKey = 'hand_asymmetry' then FRig.Performer.HandAsymmetry01 := V * 0.20
  else if AKey = 'rapid_coupling' then FRig.Performer.RapidCoupling01 := V * 0.85
  else if AKey = 'wiggle_amount' then FRig.Performer.WiggleAmount01 := V * 0.15
  else if AKey = 'micro_timing_ms' then FRig.Performer.MicroTimingMs := V * 6.0;

  SanitizePhysicalDrumRig(FRig);
  if AMarkCustom then
  begin
    FHasCustomRig := True;
    FRig.Enabled := True;
    if FPhysMode = 'off' then FPhysMode := 'on';
    FRig.PresetId := 'custom';
    FDryBypass := False;
  end;
end;

function TStudioDrumRigModal.BuildKnobHtml(const AKey, ALabel, AColor: String;
  const AVal: Double): String;
var
  I: Integer;
  LAng, X1, Y1, X2, Y2, LDeg, LOffset: Double;
  LTicks: String;
begin
  LDeg := -135.0 + Clamp01(AVal) * 270.0;
  LOffset := CDrumKnobArcLen * (1.0 - Clamp01(AVal));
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
        '<radialGradient id="dkcap-' + AKey + '" cx="36%" cy="28%" r="68%">' +
          '<stop offset="0%" stop-color="#475569"/>' +
          '<stop offset="48%" stop-color="#1e293b"/>' +
          '<stop offset="100%" stop-color="#0b101b"/>' +
        '</radialGradient>' +
        '<linearGradient id="dkring-' + AKey + '" x1="0%" y1="0%" x2="100%" y2="100%">' +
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
      '<circle cx="32" cy="32" r="18.2" fill="url(#dkring-' + AKey + ')"/>' +
      '<circle cx="32" cy="32" r="16.4" fill="url(#dkcap-' + AKey + ')" stroke="rgba(255,255,255,0.12)" stroke-width="0.9"/>' +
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

procedure TStudioDrumRigModal.SyncKnobVisual(const AKey: String);
var
  LWrap, LArc, LRotor, LValEl: TJSElement;
  LV, LDeg, LOffset: Double;
begin
  LWrap := document.querySelector('#drum-rig-board .hw-knob-wrap[data-knob-key="' + AKey + '"]');
  if LWrap = nil then Exit;
  LV := Clamp01(KnobValue(AKey));
  LDeg := -135.0 + LV * 270.0;
  LOffset := CDrumKnobArcLen * (1.0 - LV);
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

procedure TStudioDrumRigModal.SyncAllVisuals;
const
  CKeys: array[0..19] of String = (
    'kick_tune', 'kick_punch', 'kick_damp',
    'snare_tune', 'snare_wire_mix', 'snare_wire_tension', 'snare_damp',
    'hat_brightness', 'hat_wash', 'hat_tightness', 'cymbal_size',
    'overhead_mix', 'room_size', 'bus_glue', 'snare_bleed',
    'human_feel', 'hand_asymmetry',
    'rapid_coupling', 'wiggle_amount', 'micro_timing_ms'
  );
var
  I: Integer;
  LNodes: TJSNodeList;
  LBtn, LCard: TJSElement;
  LPhysOn: Boolean;
begin
  for I := 0 to High(CKeys) do
    SyncKnobVisual(CKeys[I]);

  LPhysOn := LowerCase(Trim(FPhysMode)) <> 'off';
  LNodes := document.querySelectorAll('#drum-rig-board .hw-pedal');
  for I := 0 to LNodes.length - 1 do
  begin
    LCard := TJSElement(LNodes[I]);
    if LPhysOn then LCard.classList.add('is-on')
    else LCard.classList.remove('is-on');
  end;

  if SelectEl('drum-rig-kick-beater') <> nil then
    SelectEl('drum-rig-kick-beater').value := DrumBeaterKey(FRig.KickBeater);
  if SelectEl('drum-rig-snare-stick') <> nil then
    SelectEl('drum-rig-snare-stick').value := DrumBeaterKey(FRig.SnareStick);

  LNodes := document.querySelectorAll('#drum-rig-presets .hw-preset-btn');
  for I := 0 to LNodes.length - 1 do
  begin
    LBtn := TJSElement(LNodes[I]);
    if (not FHasCustomRig) and (LBtn.getAttribute('data-preset-id') = 'auto') then
      LBtn.classList.add('is-active')
    else if FHasCustomRig and (LBtn.getAttribute('data-preset-id') = FRig.PresetId) then
      LBtn.classList.add('is-active')
    else
      LBtn.classList.remove('is-active');
  end;

  if El('drum-rig-active-badge') <> nil then
    El('drum-rig-active-badge').textContent := RigBadgeLabel(FPhysMode, FHasCustomRig, FRig);

  SyncTransportUI;
end;

procedure TStudioDrumRigModal.RenderPresets;
var
  LHost: TJSElement;
  LAll: TPhysicalDrumPresets;
  I: Integer;
  LBtn: TJSHTMLButtonElement;
begin
  LHost := El('drum-rig-presets');
  if LHost = nil then Exit;
  LHost.innerHTML := '';

  LBtn := TJSHTMLButtonElement(document.createElement('button'));
  LBtn.setAttribute('type', 'button');
  LBtn.className := 'hw-preset-btn' + IfThen(not FHasCustomRig, ' is-active', '');
  LBtn.setAttribute('data-preset-id', 'auto');
  LBtn.title := 'Derive physical drum shell, cymbal & drummer kinematics automatically from learned audio profile';
  LBtn.innerHTML := '<strong>Auto (Acoustic)</strong><span>Universal profile match</span>';
  ListenDrum(LBtn, 'click', procedure(AE: TJSEvent)
  begin
    FHasCustomRig := False;
    FRig := DefaultPhysicalDrumRig;
    if FPhysMode = 'off' then FPhysMode := 'auto';
    FDryBypass := False;
    SyncAllVisuals;
    if FAutoAudition then RunAuditionAsync;
  end);
  LHost.appendChild(LBtn);

  LAll := BuiltInPhysicalDrumPresets;
  for I := 0 to High(LAll) do
  begin
    LBtn := TJSHTMLButtonElement(document.createElement('button'));
    LBtn.setAttribute('type', 'button');
    LBtn.className := 'hw-preset-btn' + IfThen(FHasCustomRig and (LAll[I].Id = FRig.PresetId), ' is-active', '');
    LBtn.setAttribute('data-preset-id', LAll[I].Id);
    LBtn.title := LAll[I].Description;
    LBtn.innerHTML :=
      '<strong>' + EscapeHtml(LAll[I].LabelText) + '</strong>' +
      '<span>' + EscapeHtml(LAll[I].Category) + '</span>';
    ListenDrum(LBtn, 'click', procedure(AE: TJSEvent)
    var
      LPid: String;
      LR: TPhysicalDrumRig;
    begin
      LPid := TJSElement(AE.currentTarget).getAttribute('data-preset-id');
      if FindPhysicalDrumPreset(LPid, LR) then
      begin
        FRig := LR;
        FHasCustomRig := True;
        if FPhysMode = 'off' then FPhysMode := 'on';
        FDryBypass := False;
        SyncAllVisuals;
        if FAutoAudition then RunAuditionAsync;
      end;
    end);
    LHost.appendChild(LBtn);
  end;
end;

procedure TStudioDrumRigModal.RenderConsole;
var
  LHost: TJSElement;
  LKickSel, LSnareSel, LHtml: String;
begin
  LHost := El('drum-rig-board');
  if LHost = nil then Exit;

  LKickSel :=
    '<div class="hw-select-row">' +
      '<label class="hw-mini-select"><span>Beater</span>' +
        '<select id="drum-rig-kick-beater">' +
          '<option value="felt">Felt (Warm Thump)</option>' +
          '<option value="plastic">Hard Plastic (Click)</option>' +
          '<option value="wood_tip">Wood Beater (Punch)</option>' +
          '<option value="soft_mallet">Soft Mallet (Sub)</option>' +
        '</select>' +
      '</label>' +
    '</div>';

  LSnareSel :=
    '<div class="hw-select-row">' +
      '<label class="hw-mini-select"><span>Stick</span>' +
        '<select id="drum-rig-snare-stick">' +
          '<option value="wood_tip">Wood Tip</option>' +
          '<option value="nylon_tip">Nylon Tip (Bright)</option>' +
          '<option value="wire_brush">Wire Brush</option>' +
          '<option value="hand_palm">Hand / Palm</option>' +
        '</select>' +
      '</label>' +
    '</div>';

  LHtml :=
    // MODULE 1: COUPLED KICK DRUM
    '<div class="hw-pedal pedal-drive is-on" data-pedal="kick">' +
      ScrewSvg + ScrewSvg +
      '<div class="hw-pedal-head"><span class="hw-led led-orange"></span><span class="hw-pedal-title">KICK SHELL &amp; BEATER</span></div>' +
      LKickSel +
      '<div class="hw-knobs-row">' +
        BuildKnobHtml('kick_tune', 'Pitch', '#fb923c', KnobValue('kick_tune')) +
        BuildKnobHtml('kick_punch', 'Punch', '#f97316', KnobValue('kick_punch')) +
        BuildKnobHtml('kick_damp', 'Muffling', '#fdba74', KnobValue('kick_damp')) +
      '</div>' +
    '</div>' +

    // MODULE 2: SNARE & WIRES
    '<div class="hw-pedal pedal-amp is-on" data-pedal="snare">' +
      ScrewSvg + ScrewSvg +
      '<div class="hw-pedal-head"><span class="hw-led led-gold"></span><span class="hw-pedal-title">SNARE &amp; WIRES</span></div>' +
      LSnareSel +
      '<div class="hw-knobs-row hw-knobs-4">' +
        BuildKnobHtml('snare_tune', 'Tune', '#facc15', KnobValue('snare_tune')) +
        BuildKnobHtml('snare_wire_mix', 'Wires', '#facc15', KnobValue('snare_wire_mix')) +
        BuildKnobHtml('snare_wire_tension', 'Tension', '#fde047', KnobValue('snare_wire_tension')) +
        BuildKnobHtml('snare_damp', 'Muffling', '#fef08a', KnobValue('snare_damp')) +
      '</div>' +
    '</div>' +

    // MODULE 3: NONLINEAR BRONZE CYMBALS & HI-HAT
    '<div class="hw-pedal pedal-mod is-on" data-pedal="cymbals">' +
      ScrewSvg + ScrewSvg +
      '<div class="hw-pedal-head"><span class="hw-led led-cyan"></span><span class="hw-pedal-title">BRONZE CYMBALS &amp; HAT</span></div>' +
      '<div class="hw-knobs-row hw-knobs-4">' +
        BuildKnobHtml('hat_brightness', 'Shimmer', '#22d3ee', KnobValue('hat_brightness')) +
        BuildKnobHtml('hat_wash', 'Wash', '#06b6d4', KnobValue('hat_wash')) +
        BuildKnobHtml('hat_tightness', 'Choke', '#67e8f9', KnobValue('hat_tightness')) +
        BuildKnobHtml('cymbal_size', 'Size', '#a5f3fc', KnobValue('cymbal_size')) +
      '</div>' +
    '</div>' +

    // MODULE 4: 3D OVERHEADS, ROOM & SYMPATHETIC BLEED
    '<div class="hw-pedal pedal-reverb is-on" data-pedal="room">' +
      ScrewSvg + ScrewSvg +
      '<div class="hw-pedal-head"><span class="hw-led led-indigo"></span><span class="hw-pedal-title">OVERHEADS &amp; ROOM</span></div>' +
      '<div class="hw-knobs-row hw-knobs-4">' +
        BuildKnobHtml('overhead_mix', 'Overheads', '#818cf8', KnobValue('overhead_mix')) +
        BuildKnobHtml('room_size', 'Room', '#a78bfa', KnobValue('room_size')) +
        BuildKnobHtml('bus_glue', 'Bus Glue', '#c4b5fd', KnobValue('bus_glue')) +
        BuildKnobHtml('snare_bleed', 'Snare Bleed', '#6366f1', KnobValue('snare_bleed')) +
      '</div>' +
    '</div>' +

    // MODULE 5: BIOMECHANICAL FORCE & LIMB ASYMMETRY
    '<div class="hw-pedal pedal-warmth is-on" data-pedal="kinematics">' +
      ScrewSvg + ScrewSvg +
      '<div class="hw-pedal-head"><span class="hw-led led-emerald"></span><span class="hw-pedal-title">DRUMMER FORCE FEEL</span></div>' +
      '<div class="hw-knobs-row">' +
        BuildKnobHtml('human_feel', 'Human Feel', '#34d399', KnobValue('human_feel')) +
        BuildKnobHtml('hand_asymmetry', 'L/R Hand', '#10b981', KnobValue('hand_asymmetry')) +
      '</div>' +
    '</div>' +

    // MODULE 6: RAPID-RUN COUPLING, WIGGLE & MICRO-TIMING
    '<div class="hw-pedal pedal-delay is-on" data-pedal="rolls">' +
      ScrewSvg + ScrewSvg +
      '<div class="hw-pedal-head"><span class="hw-led led-amber"></span><span class="hw-pedal-title">RAPID ROLL &amp; WIGGLE</span></div>' +
      '<div class="hw-knobs-row">' +
        BuildKnobHtml('rapid_coupling', 'Rapid Even', '#f59e0b', KnobValue('rapid_coupling')) +
        BuildKnobHtml('wiggle_amount', 'Wiggle ±', '#fbbf24', KnobValue('wiggle_amount')) +
        BuildKnobHtml('micro_timing_ms', 'Micro-Time', '#fcd34d', KnobValue('micro_timing_ms')) +
      '</div>' +
    '</div>';

  LHost.innerHTML := LHtml;
  BindKnobEvents;
  SyncAllVisuals;
end;

procedure TStudioDrumRigModal.BindKnobEvents;
var
  LNodes: TJSNodeList;
  I: Integer;
  LEl: TJSElement;
begin
  LNodes := document.querySelectorAll('#drum-rig-board .hw-knob-wrap');
  for I := 0 to LNodes.length - 1 do
  begin
    LEl := TJSElement(LNodes[I]);
    ListenDrum(LEl, 'pointerdown', procedure(AE: TJSEvent)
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

    ListenDrum(LEl, 'wheel', procedure(AE: TJSEvent)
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

    ListenDrum(LEl, 'dblclick', procedure(AE: TJSEvent)
    var
      LKey: String;
    begin
      LKey := TJSElement(AE.currentTarget).getAttribute('data-knob-key');
      SetKnobValue(LKey, KnobDefault(LKey), True);
      SyncAllVisuals;
    end);

    ListenDrum(LEl, 'keydown', procedure(AE: TJSEvent)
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

  if SelectEl('drum-rig-kick-beater') <> nil then
    ListenDrum(SelectEl('drum-rig-kick-beater'), 'change', procedure(AE: TJSEvent)
    var
      LB: TDrumBeaterMaterial;
    begin
      if TryParseDrumBeater(SelectEl('drum-rig-kick-beater').value, LB) then
      begin
        FRig.KickBeater := LB;
        FHasCustomRig := True;
        FRig.Enabled := True;
        FRig.PresetId := 'custom';
        SyncAllVisuals;
      end;
    end);

  if SelectEl('drum-rig-snare-stick') <> nil then
    ListenDrum(SelectEl('drum-rig-snare-stick'), 'change', procedure(AE: TJSEvent)
    var
      LB: TDrumBeaterMaterial;
    begin
      if TryParseDrumBeater(SelectEl('drum-rig-snare-stick').value, LB) then
      begin
        FRig.SnareStick := LB;
        FHasCustomRig := True;
        FRig.Enabled := True;
        FRig.PresetId := 'custom';
        SyncAllVisuals;
      end;
    end);
end;

procedure TStudioDrumRigModal.HandlePointerMove(const AE: TJSEvent);
var
  LDy, LSens: Double;
begin
  if FDragKnobKey = '' then Exit;
  LDy := FDragStartY - EvClientY(AE);
  LSens := IfThen(EvShiftKey(AE), 0.0018, 0.0055);
  SetKnobValue(FDragKnobKey, FDragStartVal + LDy * LSens, True);
  SyncAllVisuals;
end;

procedure TStudioDrumRigModal.HandlePointerUp(const AE: TJSEvent);
var
  LWrap: TJSElement;
begin
  if FDragKnobKey = '' then Exit;
  LWrap := document.querySelector('#drum-rig-board .hw-knob-wrap[data-knob-key="' + FDragKnobKey + '"]');
  if LWrap <> nil then LWrap.classList.remove('is-turning');
  FDragKnobKey := '';
end;

procedure TStudioDrumRigModal.SetAuditionStatus(const AText: String;
  const ALoading: Boolean; const AIsError: Boolean);
var
  LEl: TJSElement;
begin
  FIsLoadingAudio := ALoading;
  LEl := El('drum-rig-audition-status');
  if LEl <> nil then
  begin
    LEl.textContent := AText;
    if AIsError then LEl.classList.add('is-error')
    else LEl.classList.remove('is-error');
  end;
  SyncTransportUI;
end;

procedure TStudioDrumRigModal.StopAudition;
var
  LA: TJSHTMLAudioElement;
begin
  Inc(FAuditionSeq);
  FIsLoadingAudio := False;
  LA := AudioEl('drum-rig-audio');
  if LA <> nil then
  begin
    LA.pause;
    LA.currentTime := 0;
  end;
  SetAuditionStatus('Ready', False, False);
end;

procedure TStudioDrumRigModal.SyncTransportUI;
var
  LA: TJSHTMLAudioElement;
  LPlaying: Boolean;
  LBtn: TJSElement;
  procedure Mark(const AId: String; const AOn: Boolean);
  var E: TJSElement;
  begin
    E := El(AId);
    if E = nil then Exit;
    if AOn then E.classList.add('is-active') else E.classList.remove('is-active');
  end;
begin
  LA := AudioEl('drum-rig-audio');
  LPlaying := (LA <> nil) and (not LA.paused) and (not LA.ended) and (LA.src <> '');
  LBtn := El('btn-drum-rig-play');
  if LBtn <> nil then
  begin
    if FIsLoadingAudio then LBtn.textContent := 'Rendering…'
    else if LPlaying then LBtn.textContent := '■ Stop Audition'
    else LBtn.textContent := '▶ Audition Kit';
  end;
  Mark('btn-drum-src-song', FSourceMode = 'song');
  Mark('btn-drum-src-groove', FSourceMode = 'groove');
  Mark('btn-drum-ab-phys', not FDryBypass);
  Mark('btn-drum-ab-synth', FDryBypass);
  Mark('btn-drum-mode-auto', LowerCase(Trim(FPhysMode)) = 'auto');
  Mark('btn-drum-mode-on', LowerCase(Trim(FPhysMode)) = 'on');
  Mark('btn-drum-mode-off', LowerCase(Trim(FPhysMode)) = 'off');
end;

procedure TStudioDrumRigModal.RunAuditionAsync;
var
  LSeq: Integer;
  LBody: TJSObject;
  LResp: TJSResponse;
  LBlob: TJSBlob;
  LOldUrl, LNewUrl, LKitSend: String;
  LAud: TJSHTMLAudioElement;
  LStartMs: Double;
  LEffDry: Boolean;
begin
  if not Assigned(FApiFetch) then Exit;
  Inc(FAuditionSeq);
  LSeq := FAuditionSeq;
  LStartMs := TJSDate.now;
  LAud := AudioEl('drum-rig-audio');
  if LAud <> nil then LAud.pause;
  SetAuditionStatus('Simulating physical drum preview…', True, False);

  LEffDry := FDryBypass or (LowerCase(Trim(FPhysMode)) = 'off');
  LKitSend := Trim(FKitKey);
  if (LKitSend = '') or (LKitSend = 'auto') then
    LKitSend := 'rich_studio';

  LBody := TJSObject.new;
  if FJobId <> '' then LBody['job_id'] := FJobId;
  LBody['source_mode'] := FSourceMode;
  LBody['percussion_kit'] := LKitSend;
  LBody['dry_bypass'] := LEffDry;
  LBody['physical_quality'] := 'draft';
  if FHasCustomRig then
    LBody['drum_rig'] := EncodeRigToJS(FRig);

  try
    LResp := await(TJSResponse, FApiFetch('/api/studio/drum-preview', 'POST', TJSJSON.stringify(LBody)));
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
      IfThen(LEffDry, 'Legacy Synth', RigBadgeLabel(FPhysMode, FHasCustomRig, FRig)) +
      ' · ' + IfThen(FSourceMode = 'song', 'Song Drums', 'Fill Groove') +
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

procedure TStudioDrumRigModal.BindEvents;
var
  LAud: TJSHTMLAudioElement;
begin
  ListenDrum(window, 'pointermove', procedure(AE: TJSEvent) begin HandlePointerMove(AE); end);
  ListenDrum(window, 'pointerup', procedure(AE: TJSEvent) begin HandlePointerUp(AE); end);
  ListenDrum(window, 'pointercancel', procedure(AE: TJSEvent) begin HandlePointerUp(AE); end);

  ListenDrum(El('btn-drum-rig-close'), 'click', procedure(AE: TJSEvent) begin Close; end);
  ListenDrum(El('btn-drum-rig-cancel'), 'click', procedure(AE: TJSEvent) begin Close; end);
  ListenDrum(El('drum-rig-modal'), 'click', procedure(AE: TJSEvent)
  begin
    if AE.target = El('drum-rig-modal') then Close;
  end);

  ListenDrum(El('btn-drum-rig-reset'), 'click', procedure(AE: TJSEvent)
  begin
    FPhysMode := 'auto';
    FHasCustomRig := False;
    FRig := DefaultPhysicalDrumRig;
    FDryBypass := False;
    SyncAllVisuals;
    if FAutoAudition then RunAuditionAsync;
  end);

  ListenDrum(El('btn-drum-rig-apply'), 'click', procedure(AE: TJSEvent)
  begin
    StopAudition;
    SanitizePhysicalDrumRig(FRig);
    if Assigned(FOnApply) then
      FOnApply(FPhysMode, FHasCustomRig, FRig);
    Close;
  end);

  ListenDrum(El('btn-drum-rig-play'), 'click', procedure(AE: TJSEvent)
  var
    LA: TJSHTMLAudioElement;
    LPlaying: Boolean;
  begin
    LA := AudioEl('drum-rig-audio');
    LPlaying := (LA <> nil) and (not LA.paused) and (not LA.ended) and (LA.src <> '');
    if FIsLoadingAudio or LPlaying then StopAudition
    else RunAuditionAsync;
  end);

  ListenDrum(El('btn-drum-src-song'), 'click', procedure(AE: TJSEvent)
  begin
    FSourceMode := 'song';
    SyncTransportUI;
    RunAuditionAsync;
  end);
  ListenDrum(El('btn-drum-src-groove'), 'click', procedure(AE: TJSEvent)
  begin
    FSourceMode := 'groove';
    SyncTransportUI;
    RunAuditionAsync;
  end);
  ListenDrum(El('btn-drum-ab-phys'), 'click', procedure(AE: TJSEvent)
  begin
    FDryBypass := False;
    if FPhysMode = 'off' then FPhysMode := 'on';
    SyncAllVisuals;
    RunAuditionAsync;
  end);
  ListenDrum(El('btn-drum-ab-synth'), 'click', procedure(AE: TJSEvent)
  begin
    FDryBypass := True;
    SyncTransportUI;
    RunAuditionAsync;
  end);
  ListenDrum(El('btn-drum-mode-auto'), 'click', procedure(AE: TJSEvent)
  begin
    FPhysMode := 'auto';
    FDryBypass := False;
    SyncAllVisuals;
  end);
  ListenDrum(El('btn-drum-mode-on'), 'click', procedure(AE: TJSEvent)
  begin
    FPhysMode := 'on';
    FDryBypass := False;
    SyncAllVisuals;
  end);
  ListenDrum(El('btn-drum-mode-off'), 'click', procedure(AE: TJSEvent)
  begin
    FPhysMode := 'off';
    FDryBypass := True;
    SyncAllVisuals;
  end);

  if InputEl('drum-rig-auto-audition') <> nil then
    ListenDrum(InputEl('drum-rig-auto-audition'), 'change', procedure(AE: TJSEvent)
    begin
      FAutoAudition := InputEl('drum-rig-auto-audition').checked;
    end);

  LAud := AudioEl('drum-rig-audio');
  if LAud <> nil then
  begin
    ListenDrum(LAud, 'ended', procedure(AE: TJSEvent) begin SyncTransportUI; end);
    ListenDrum(LAud, 'pause', procedure(AE: TJSEvent) begin SyncTransportUI; end);
    ListenDrum(LAud, 'play', procedure(AE: TJSEvent) begin SyncTransportUI; end);
  end;
end;

procedure TStudioDrumRigModal.OpenForJob(const AJobId, AKitKey, APhysMode: String;
  const AHasCustomRig: Boolean; const ACurrentRig: TPhysicalDrumRig);
var
  LModal: TJSElement;
begin
  FJobId := Trim(AJobId);
  FKitKey := Trim(AKitKey);
  if FKitKey = '' then FKitKey := 'auto';
  FPhysMode := LowerCase(Trim(APhysMode));
  if (FPhysMode <> 'on') and (FPhysMode <> 'off') then FPhysMode := 'auto';
  FHasCustomRig := AHasCustomRig;
  FRig := ACurrentRig;
  SanitizePhysicalDrumRig(FRig);
  FDryBypass := (FPhysMode = 'off');
  FSourceMode := IfThen(FJobId <> '', 'song', 'groove');

  if El('drum-rig-sub') <> nil then
    El('drum-rig-sub').textContent :=
      'Sculpt physical shell tuning, snare wires, bronze cymbals, 3D overheads & biomechanical drummer feel — audition live before rendering.';

  RenderPresets;
  RenderConsole;
  SetAuditionStatus('Ready — click Audition Kit or pick a preset', False, False);

  LModal := El('drum-rig-modal');
  if LModal <> nil then
    LModal.removeAttribute('hidden');
end;

procedure TStudioDrumRigModal.Close;
var
  LModal: TJSElement;
begin
  StopAudition;
  LModal := El('drum-rig-modal');
  if LModal <> nil then
    LModal.setAttribute('hidden', 'hidden');
end;

function TStudioDrumRigModal.IsOpen: Boolean;
var
  LModal: TJSElement;
begin
  LModal := El('drum-rig-modal');
  Result := (LModal <> nil) and (not LModal.hasAttribute('hidden'));
end;

end.
