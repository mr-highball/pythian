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
unit pythian.studio.openmic;

{$mode delphi}
{$H+}

interface

uses
  JS,
  Web,
  SysUtils;

type
  TOpenMicEventProc = reference to procedure(AE: TJSEvent);
  TOpenMicApiFetch = function(const AUrl, AMethod, ABody: String): TJSPromise of object;
  TOpenMicOpenJobProc = procedure(const AJobId: String) of object;
  TOpenMicToastProc = procedure(const AMsg: String; const AIsErr: Boolean) of object;

  { Pythian Studio Open Mic — Polished Multi-Agent Authoring Bench & Stage Console.
    Zero raw hashes in pickers; structured Key/Mode/TimeSig/BPM/Bars pickers,
    interactive agent lineup dropdowns + quick presets, searchable 1:N Styles /
    Recordings / Clips cards with selected chip summary, live Gain/Pan stem
    faders, WAV/Pocket audit, and Operator-only Final Render & Publish. }
  TStudioOpenMicPanel = class
  private
    FFetch: TOpenMicApiFetch;
    FOnOpenJob: TOpenMicOpenJobProc;
    FOnToast: TOpenMicToastProc;
    FVisible: Boolean;
    FBusy: Boolean;
    FSessions: TJSArray;
    FActiveSessionId: String;
    FActiveSession: TJSObject;
    FLibRecordings: TJSArray;  // normalized id, title, collection, meta
    FSavedClips: TJSArray;     // normalized id, title, meta, tag
    FSavedStyles: TJSArray;    // normalized id, title, meta, tag
    FSelAudio: TJSArray;
    FSelClips: TJSArray;
    FSelStyles: TJSArray;
    FRefTab: String;           // 'styles' | 'audio' | 'clips'
    FRefSearch: String;
    FKnownAgents: TJSArray;    // 'sol', 'antigravity', custom/live
    FPollTimer: NativeInt;
    FLastAudit: TJSObject;
    FLastMixCacheBust: Integer;
    FDirtyBrief: Boolean;
    FWatchedPublishRunning: Boolean;
    FLastPollIntervalMs: Integer;

    function El(const AId: String): TJSElement;
    function InpEl(const AId: String): TJSHTMLInputElement;
    function SelEl(const AId: String): TJSHTMLSelectElement;
    function TxtEl(const AId: String): TJSHTMLTextAreaElement;
    procedure Listen(const AEl: TJSElement; const AEvent: String; const AFn: TOpenMicEventProc);
    function JStr(const AObj: TJSObject; const AKey: String; const ADef: String = ''): String;
    function JNum(const AObj: TJSObject; const AKey: String; const ADef: Double = 0.0): Double;
    function JBool(const AObj: TJSObject; const AKey: String; const ADef: Boolean = False): Boolean;
    function JArr(const AObj: TJSObject; const AKey: String): TJSArray;
    function JObj(const AObj: TJSObject; const AKey: String): TJSObject;
    function EscHtml(const S: String): String;
    function FormatSecMMSS(const ASec: Double): String;
    function FormatBytesHuman(const ABytes: Double): String;
    function CleanTrackTitle(const ARaw: String): String;
    function FetchJson(const AUrl, AMethod, ABody: String): TJSObject; async;

    function ArrHasStr(const AArr: TJSArray; const AVal: String): Boolean;
    procedure ArrToggleStr(const AArr: TJSArray; const AVal: String; const AAdd: Boolean);
    procedure RegisterAgentName(const AName: String);
    procedure RebuildAgentSelects(const APreserveValues: Boolean);
    procedure ApplyLineupPreset(const APreset: String);
    procedure SyncTempoAndDurationLabels;
    procedure ParseKeyIntoPickers(const AKeyStr: String);
    function ComposeKeyFromPickers: String;

    procedure StopPoll;
    procedure StartPoll(const AIntervalMs: Integer = 4000);
    procedure SetDirtyBrief(const ADirty: Boolean);
    procedure LoadReferenceCatalogs; async;
    procedure LoadSessionsList(const AAutoSelect: Boolean); async;
    procedure LoadSessionDetail(const ASessId: String; const ASyncForm: Boolean); async;

    procedure RenderSessionSelector;
    procedure RenderReferencePicker;
    procedure RenderSelectedRefsBar;
    procedure PopulateFormFromSession(const ASess: TJSObject);
    procedure ResetFormForNewSession;
    procedure RenderStageControlBar;
    procedure RenderGreenRoomAndMixer;
    procedure RenderAuditCard;
    procedure RenderJamFeed;
    procedure RenderPublishPanel;

    function CollectFormPayload: TJSObject;
    procedure SubmitCreateOrSave; async;
    procedure ToggleMicSwitch; async;
    procedure PostOperatorNote; async;
    procedure RunAudioAudit; async;
    procedure SendMixUpdate(const ARoleId: String; const AGainDb, APan: Double;
      const AMuted, ASolo: Boolean; const ARevertTake: Integer); async;
    procedure PlayAudioUrl(const ARoleId: String; const ATake: Integer; const ALabel: String);
    procedure SubmitFinalPublish; async;
  public
    constructor Create(const AFetch: TOpenMicApiFetch;
      const AOnOpenJob: TOpenMicOpenJobProc;
      const AOnToast: TOpenMicToastProc);
    procedure BindEvents;
    procedure SetTabVisible(const AVisible: Boolean);
    procedure RefreshNow;
  end;

implementation

uses
  Math,
  StrUtils;

const
  COpenMicRoles: array[0..7] of String = (
    'bass', 'harmony', 'lead', 'drums', 'vocal', 'aux1', 'aux2', 'producer'
  );

constructor TStudioOpenMicPanel.Create(const AFetch: TOpenMicApiFetch;
  const AOnOpenJob: TOpenMicOpenJobProc;
  const AOnToast: TOpenMicToastProc);
begin
  inherited Create;
  FFetch := AFetch;
  FOnOpenJob := AOnOpenJob;
  FOnToast := AOnToast;
  FVisible := False;
  FBusy := False;
  FSessions := TJSArray.new;
  FActiveSessionId := '';
  FActiveSession := nil;
  FLibRecordings := TJSArray.new;
  FSavedClips := TJSArray.new;
  FSavedStyles := TJSArray.new;
  FSelAudio := TJSArray.new;
  FSelClips := TJSArray.new;
  FSelStyles := TJSArray.new;
  FRefTab := 'styles';
  FRefSearch := '';
  FKnownAgents := TJSArray.new;
  FKnownAgents.push('sol');
  FKnownAgents.push('antigravity');
  FPollTimer := 0;
  FLastAudit := nil;
  FLastMixCacheBust := 1;
  FDirtyBrief := False;
  FWatchedPublishRunning := False;
  FLastPollIntervalMs := 0;
end;

function TStudioOpenMicPanel.El(const AId: String): TJSElement;
begin
  Result := document.getElementById(AId);
end;

function TStudioOpenMicPanel.InpEl(const AId: String): TJSHTMLInputElement;
var E: TJSElement;
begin
  E := El(AId);
  if E <> nil then Result := TJSHTMLInputElement(E) else Result := nil;
end;

function TStudioOpenMicPanel.SelEl(const AId: String): TJSHTMLSelectElement;
var E: TJSElement;
begin
  E := El(AId);
  if E <> nil then Result := TJSHTMLSelectElement(E) else Result := nil;
end;

function TStudioOpenMicPanel.TxtEl(const AId: String): TJSHTMLTextAreaElement;
var E: TJSElement;
begin
  E := El(AId);
  if E <> nil then Result := TJSHTMLTextAreaElement(E) else Result := nil;
end;

procedure TStudioOpenMicPanel.Listen(const AEl: TJSElement; const AEvent: String;
  const AFn: TOpenMicEventProc);
begin
  if AEl <> nil then
    AEl.addEventListener(AEvent, JSValue(AFn));
end;

function TStudioOpenMicPanel.JStr(const AObj: TJSObject; const AKey: String;
  const ADef: String): String;
var V: JSValue;
begin
  Result := ADef;
  if AObj = nil then Exit;
  V := AObj[AKey];
  if isString(V) then Result := String(V)
  else if isNumber(V) then Result := FloatToStr(Double(V));
end;

function TStudioOpenMicPanel.JNum(const AObj: TJSObject; const AKey: String;
  const ADef: Double): Double;
var V: JSValue;
begin
  Result := ADef;
  if AObj = nil then Exit;
  V := AObj[AKey];
  if isNumber(V) then Result := Double(V);
end;

function TStudioOpenMicPanel.JBool(const AObj: TJSObject; const AKey: String;
  const ADef: Boolean): Boolean;
var V: JSValue;
begin
  Result := ADef;
  if AObj = nil then Exit;
  V := AObj[AKey];
  if isBoolean(V) then Result := Boolean(V);
end;

function TStudioOpenMicPanel.JArr(const AObj: TJSObject; const AKey: String): TJSArray;
var V: JSValue;
begin
  Result := nil;
  if AObj = nil then Exit;
  V := AObj[AKey];
  if isArray(V) then Result := TJSArray(V);
end;

function TStudioOpenMicPanel.JObj(const AObj: TJSObject; const AKey: String): TJSObject;
var V: JSValue;
begin
  Result := nil;
  if AObj = nil then Exit;
  V := AObj[AKey];
  if isObject(V) and (not isArray(V)) and (V <> nil) then Result := TJSObject(V);
end;

function TStudioOpenMicPanel.EscHtml(const S: String): String;
begin
  Result := StringReplace(S, '&', '&amp;', [rfReplaceAll]);
  Result := StringReplace(Result, '<', '&lt;', [rfReplaceAll]);
  Result := StringReplace(Result, '>', '&gt;', [rfReplaceAll]);
  Result := StringReplace(Result, '"', '&quot;', [rfReplaceAll]);
end;

function TStudioOpenMicPanel.FormatSecMMSS(const ASec: Double): String;
var
  LTotal, LMins, LSecs, LHrs: Integer;
begin
  LTotal := Max(0, Round(ASec));
  LHrs := LTotal div 3600;
  LMins := (LTotal mod 3600) div 60;
  LSecs := LTotal mod 60;
  if LHrs > 0 then
    Result := IntToStr(LHrs) + ':' + Format('%.2d:%.2d', [LMins, LSecs])
  else
    Result := Format('%.2d:%.2d', [LMins, LSecs]);
end;

function TStudioOpenMicPanel.FormatBytesHuman(const ABytes: Double): String;
begin
  if ABytes >= 1073741824.0 then
    Result := FloatToStr(Round((ABytes / 1073741824.0) * 100.0) / 100.0) + ' GB'
  else if ABytes >= 1048576.0 then
    Result := FloatToStr(Round((ABytes / 1048576.0) * 10.0) / 10.0) + ' MB'
  else if ABytes >= 1024.0 then
    Result := IntToStr(Round(ABytes / 1024.0)) + ' KB'
  else
    Result := IntToStr(Round(ABytes)) + ' B';
end;

function TStudioOpenMicPanel.CleanTrackTitle(const ARaw: String): String;
var
  S: String;
  LP: SizeInt;
begin
  S := Trim(ARaw);
  LP := Pos('/', S);
  if LP > 0 then S := Trim(Copy(S, LP + 1, Length(S)));
  if SameText(Copy(S, Length(S) - 3, 4), '.wav') or SameText(Copy(S, Length(S) - 3, 4), '.mp3') then
    S := Copy(S, 1, Length(S) - 4);
  S := StringReplace(S, '_', ' ', [rfReplaceAll]);
  Result := Trim(S);
end;

function TStudioOpenMicPanel.FetchJson(const AUrl, AMethod, ABody: String): TJSObject;
var
  LHttp: TJSResponse;
  LErrTxt: String;
begin
  if not Assigned(FFetch) then
    raise Exception.Create('Studio API transport is not connected');
  LHttp := await(TJSResponse, FFetch(AUrl, AMethod, ABody));
  if not LHttp.ok then
  begin
    LErrTxt := Trim(await(String, LHttp.text));
    if LErrTxt = '' then LErrTxt := 'HTTP ' + IntToStr(LHttp.status);
    raise Exception.Create(LErrTxt);
  end;
  Result := TJSObject(await(JSValue, LHttp.json));
end;

function TStudioOpenMicPanel.ArrHasStr(const AArr: TJSArray; const AVal: String): Boolean;
var I: Integer;
begin
  Result := False;
  if AArr = nil then Exit;
  for I := 0 to AArr.length - 1 do
    if SameText(String(AArr[I]), AVal) then Exit(True);
end;

procedure TStudioOpenMicPanel.ArrToggleStr(const AArr: TJSArray; const AVal: String; const AAdd: Boolean);
var I: Integer;
begin
  if AArr = nil then Exit;
  for I := AArr.length - 1 downto 0 do
    if String(AArr[I]) = AVal then
      AArr.splice(I, 1);
  if AAdd and (AVal <> '') then
    AArr.push(AVal);
end;

procedure TStudioOpenMicPanel.RegisterAgentName(const AName: String);
var S: String;
begin
  S := Trim(AName);
  if (S = '') or SameText(S, 'off') or SameText(S, 'open') then Exit;
  if not ArrHasStr(FKnownAgents, S) then
    FKnownAgents.push(S);
end;

procedure TStudioOpenMicPanel.RebuildAgentSelects(const APreserveValues: Boolean);
var
  LNodes: TJSNodeList;
  LSel: TJSHTMLSelectElement;
  LPrev, LHtml, LAg: String;
  I, J: Integer;
begin
  LNodes := document.querySelectorAll('.om-agent-select');
  for I := 0 to LNodes.length - 1 do
  begin
    LSel := TJSHTMLSelectElement(LNodes[I]);
    LPrev := '';
    if APreserveValues then LPrev := LSel.value;
    LHtml := '<option value="off">Off (Disabled)</option>' +
             '<option value="open">Open (Any Agent)</option>';
    for J := 0 to FKnownAgents.length - 1 do
    begin
      LAg := String(FKnownAgents[J]);
      LHtml := LHtml + '<option value="' + EscHtml(LAg) + '">' + EscHtml(LAg) + '</option>';
    end;
    LSel.innerHTML := LHtml;
    if APreserveValues and (LPrev <> '') then
      LSel.value := LPrev;
  end;
end;

procedure TStudioOpenMicPanel.ApplyLineupPreset(const APreset: String);
var I: Integer;
    LR: String;
begin
  for I := 0 to High(COpenMicRoles) do
  begin
    LR := COpenMicRoles[I];
    if SelEl('om-role-agent-' + LR) = nil then Continue;
    if APreset = 'sol_bass' then
    begin
      if LR = 'bass' then SelEl('om-role-agent-' + LR).value := 'sol'
      else if (LR = 'harmony') or (LR = 'lead') or (LR = 'drums') then SelEl('om-role-agent-' + LR).value := 'antigravity'
      else SelEl('om-role-agent-' + LR).value := 'off';
      if InpEl('om-role-req-' + LR) <> nil then InpEl('om-role-req-' + LR).checked := (I <= 3);
    end
    else if APreset = 'all_open' then
    begin
      if I <= 3 then SelEl('om-role-agent-' + LR).value := 'open'
      else SelEl('om-role-agent-' + LR).value := 'off';
      if InpEl('om-role-req-' + LR) <> nil then InpEl('om-role-req-' + LR).checked := (I <= 3);
    end
    else if APreset = 'ag_solo' then
    begin
      if I <= 3 then SelEl('om-role-agent-' + LR).value := 'antigravity'
      else SelEl('om-role-agent-' + LR).value := 'off';
      if InpEl('om-role-req-' + LR) <> nil then InpEl('om-role-req-' + LR).checked := (I <= 3);
    end;
  end;
end;

procedure TStudioOpenMicPanel.SyncTempoAndDurationLabels;
const
  CBarChoices: array[0..7] of Integer = (8, 16, 24, 32, 48, 64, 96, 128);
var
  LBpm, LBeats, LSec: Double;
  LSel: TJSHTMLSelectElement;
  LPrev, LSig, LHtml: String;
  I: Integer;
begin
  LBpm := 84.0;
  if InpEl('openmic-bpm') <> nil then
    LBpm := Max(35.0, Min(260.0, StrToFloatDef(InpEl('openmic-bpm').value, 84.0)));
  if El('openmic-bpm-readout') <> nil then
    El('openmic-bpm-readout').textContent := IntToStr(Round(LBpm)) + ' BPM';
  if InpEl('openmic-bpm-range') <> nil then
    InpEl('openmic-bpm-range').value := IntToStr(Max(40, Min(200, Round(LBpm))));

  LBeats := 4.0;
  if SelEl('openmic-timesig') <> nil then
  begin
    LSig := SelEl('openmic-timesig').value;
    if LSig = '3/4' then LBeats := 3.0
    else if LSig = '6/8' then LBeats := 3.0
    else if LSig = '5/4' then LBeats := 5.0
    else if LSig = '7/8' then LBeats := 3.5;
  end;

  LSel := SelEl('openmic-bars');
  if LSel <> nil then
  begin
    LPrev := LSel.value;
    if LPrev = '' then LPrev := '16';
    LHtml := '';
    for I := 0 to High(CBarChoices) do
    begin
      LSec := (60.0 / LBpm) * LBeats * CBarChoices[I];
      LHtml := LHtml + '<option value="' + IntToStr(CBarChoices[I]) + '"' +
        IfThen(IntToStr(CBarChoices[I]) = LPrev, ' selected', '') + '>' +
        IntToStr(CBarChoices[I]) + ' bars (~' + FormatSecMMSS(LSec) + ')</option>';
    end;
    LSel.innerHTML := LHtml;
    LSel.value := LPrev;
  end;
end;

procedure TStudioOpenMicPanel.ParseKeyIntoPickers(const AKeyStr: String);
var
  S, LRoot, LMode: String;
  LSp: SizeInt;
begin
  S := Trim(AKeyStr);
  LRoot := 'F';
  LMode := 'minor';
  if S <> '' then
  begin
    LSp := Pos(' ', S);
    if LSp > 1 then
    begin
      LRoot := Copy(S, 1, LSp - 1);
      LMode := LowerCase(Trim(Copy(S, LSp + 1, Length(S))));
    end
    else
      LRoot := S;
  end;
  if SelEl('openmic-key-root') <> nil then SelEl('openmic-key-root').value := LRoot;
  if SelEl('openmic-key-mode') <> nil then SelEl('openmic-key-mode').value := LMode;
end;

function TStudioOpenMicPanel.ComposeKeyFromPickers: String;
var LRoot, LMode: String;
begin
  LRoot := 'F';
  LMode := 'minor';
  if SelEl('openmic-key-root') <> nil then LRoot := SelEl('openmic-key-root').value;
  if SelEl('openmic-key-mode') <> nil then LMode := SelEl('openmic-key-mode').value;
  Result := Trim(LRoot + ' ' + LMode);
end;

procedure TStudioOpenMicPanel.StopPoll;
begin
  if FPollTimer <> 0 then
  begin
    window.clearInterval(FPollTimer);
    FPollTimer := 0;
    FLastPollIntervalMs := 0;
  end;
end;

procedure TStudioOpenMicPanel.StartPoll(const AIntervalMs: Integer);
begin
  if (FPollTimer <> 0) and (FLastPollIntervalMs = AIntervalMs) then Exit;
  StopPoll;
  FLastPollIntervalMs := AIntervalMs;
  FPollTimer := window.setInterval(procedure
  begin
    if FVisible and (not FBusy) then
    begin
      if FActiveSessionId <> '' then
        LoadSessionDetail(FActiveSessionId, False)
      else
        LoadSessionsList(False);
    end;
  end, AIntervalMs);
end;

procedure TStudioOpenMicPanel.SetDirtyBrief(const ADirty: Boolean);
var LB: TJSElement;
begin
  FDirtyBrief := ADirty and (FActiveSessionId <> '');
  LB := El('openmic-dirty-badge');
  if LB <> nil then
  begin
    if FDirtyBrief then LB.removeAttribute('hidden')
    else LB.setAttribute('hidden', 'hidden');
  end;
end;

procedure TStudioOpenMicPanel.SetTabVisible(const AVisible: Boolean);
begin
  FVisible := AVisible;
  if FVisible then
  begin
    RefreshNow;
    StartPoll;
  end
  else
    StopPoll;
end;

procedure TStudioOpenMicPanel.RefreshNow;
begin
  LoadReferenceCatalogs;
  LoadSessionsList(FActiveSessionId = '');
end;

procedure TStudioOpenMicPanel.BindEvents;
var
  LNodes: TJSNodeList;
  I: Integer;
begin
  RebuildAgentSelects(False);
  ApplyLineupPreset('sol_bass');
  SyncTempoAndDurationLabels;

  Listen(El('openmic-session-select'), 'change', procedure(AE: TJSEvent)
  var LId: String;
  begin
    if SelEl('openmic-session-select') = nil then Exit;
    LId := Trim(SelEl('openmic-session-select').value);
    if LId = '__new__' then ResetFormForNewSession
    else if LId <> '' then LoadSessionDetail(LId, True);
  end);

  Listen(El('btn-openmic-new'), 'click', procedure(AE: TJSEvent) begin ResetFormForNewSession; end);
  Listen(El('btn-openmic-refresh'), 'click', procedure(AE: TJSEvent) begin RefreshNow; end);
  Listen(El('btn-openmic-save'), 'click', procedure(AE: TJSEvent) begin SubmitCreateOrSave; end);
  Listen(El('btn-openmic-mic-switch'), 'click', procedure(AE: TJSEvent) begin ToggleMicSwitch; end);
  Listen(El('btn-openmic-play-mix'), 'click', procedure(AE: TJSEvent)
  begin
    if FActiveSessionId <> '' then PlayAudioUrl('mix', 0, 'Live Rehearsal Mix');
  end);
  Listen(El('btn-openmic-audit'), 'click', procedure(AE: TJSEvent) begin RunAudioAudit; end);
  Listen(El('btn-openmic-post-note'), 'click', procedure(AE: TJSEvent) begin PostOperatorNote; end);
  Listen(El('openmic-note-input'), 'keydown', procedure(AE: TJSEvent)
  begin
    if TJSKeyboardEvent(AE).key = 'Enter' then
    begin
      AE.preventDefault;
      PostOperatorNote;
    end;
  end);
  Listen(El('btn-openmic-publish'), 'click', procedure(AE: TJSEvent) begin SubmitFinalPublish; end);
  Listen(El('btn-openmic-open-stage'), 'click', procedure(AE: TJSEvent)
  var LJobId: String;
  begin
    LJobId := JStr(FActiveSession, 'published_job_id', '');
    if (LJobId <> '') and Assigned(FOnOpenJob) then FOnOpenJob(LJobId);
  end);

  { Tempo slider + numeric + presets + time signature }
  Listen(El('openmic-bpm-range'), 'input', procedure(AE: TJSEvent)
  begin
    if (InpEl('openmic-bpm') <> nil) and (InpEl('openmic-bpm-range') <> nil) then
      InpEl('openmic-bpm').value := InpEl('openmic-bpm-range').value;
    SyncTempoAndDurationLabels;
  end);
  Listen(El('openmic-bpm'), 'change', procedure(AE: TJSEvent) begin SyncTempoAndDurationLabels; end);
  Listen(El('openmic-timesig'), 'change', procedure(AE: TJSEvent) begin SyncTempoAndDurationLabels; end);

  LNodes := document.querySelectorAll('#openmic-bpm-presets .openmic-chip');
  for I := 0 to LNodes.length - 1 do
    Listen(TJSElement(LNodes[I]), 'click', procedure(AE: TJSEvent)
    var LB: String;
    begin
      LB := TJSElement(AE.currentTarget).getAttribute('data-bpm');
      if InpEl('openmic-bpm') <> nil then InpEl('openmic-bpm').value := LB;
      SyncTempoAndDurationLabels;
    end);

  { Vibe quick chips }
  LNodes := document.querySelectorAll('#openmic-vibe-chips .openmic-chip');
  for I := 0 to LNodes.length - 1 do
    Listen(TJSElement(LNodes[I]), 'click', procedure(AE: TJSEvent)
    var LV: String;
    begin
      LV := TJSElement(AE.currentTarget).getAttribute('data-vibe');
      if TxtEl('openmic-style-prompt') <> nil then TxtEl('openmic-style-prompt').value := LV;
    end);

  { Rule toggle chips }
  LNodes := document.querySelectorAll('#openmic-rule-chips .openmic-chip');
  for I := 0 to LNodes.length - 1 do
    Listen(TJSElement(LNodes[I]), 'click', procedure(AE: TJSEvent)
    var LEl: TJSElement;
    begin
      LEl := TJSElement(AE.currentTarget);
      if LEl.classList.contains('is-selected') then LEl.classList.remove('is-selected')
      else LEl.classList.add('is-selected');
    end);

  { Vocal mode + theme chips + sync with Vocal role dropdown }
  Listen(El('openmic-vocal-mode'), 'change', procedure(AE: TJSEvent)
  var LMode: String;
      LWrap: TJSElement;
  begin
    LMode := 'off';
    if SelEl('openmic-vocal-mode') <> nil then LMode := SelEl('openmic-vocal-mode').value;
    LWrap := El('openmic-vocal-details');
    if LWrap <> nil then
    begin
      if LMode = 'off' then LWrap.setAttribute('hidden', 'hidden')
      else LWrap.removeAttribute('hidden');
    end;
    if (LMode <> 'off') and (SelEl('openmic-vocal-writer') <> nil) and
       (SelEl('openmic-vocal-writer').value = 'off') then
      SelEl('openmic-vocal-writer').value := 'sol';
    if (SelEl('om-role-agent-vocal') <> nil) and (SelEl('openmic-vocal-writer') <> nil) then
      SelEl('om-role-agent-vocal').value := IfThen(LMode = 'off', 'off', SelEl('openmic-vocal-writer').value);
  end);

  Listen(El('openmic-vocal-writer'), 'change', procedure(AE: TJSEvent)
  begin
    if (SelEl('om-role-agent-vocal') <> nil) and (SelEl('openmic-vocal-writer') <> nil) then
      SelEl('om-role-agent-vocal').value := SelEl('openmic-vocal-writer').value;
  end);

  LNodes := document.querySelectorAll('#openmic-vocal-theme-chips .openmic-chip');
  for I := 0 to LNodes.length - 1 do
    Listen(TJSElement(LNodes[I]), 'click', procedure(AE: TJSEvent)
    begin
      if TxtEl('openmic-vocal-theme') <> nil then
        TxtEl('openmic-vocal-theme').value := TJSElement(AE.currentTarget).getAttribute('data-vtheme');
    end);

  { Reference category tabs & live search }
  LNodes := document.querySelectorAll('.openmic-ref-tab');
  for I := 0 to LNodes.length - 1 do
    Listen(TJSElement(LNodes[I]), 'click', procedure(AE: TJSEvent)
    var LT: String;
        J: Integer;
        LAll: TJSNodeList;
    begin
      LT := TJSElement(AE.currentTarget).getAttribute('data-reftab');
      FRefTab := LT;
      LAll := document.querySelectorAll('.openmic-ref-tab');
      for J := 0 to LAll.length - 1 do
        if TJSElement(LAll[J]).getAttribute('data-reftab') = LT then
          TJSElement(LAll[J]).classList.add('active')
        else
          TJSElement(LAll[J]).classList.remove('active');
      RenderReferencePicker;
    end);

  Listen(El('openmic-refs-search'), 'input', procedure(AE: TJSEvent)
  begin
    if InpEl('openmic-refs-search') <> nil then
      FRefSearch := LowerCase(Trim(InpEl('openmic-refs-search').value));
    RenderReferencePicker;
  end);

  { Add custom agent ID to all role pickers }
  Listen(El('btn-openmic-add-agent'), 'click', procedure(AE: TJSEvent)
  var LNew: String;
  begin
    if InpEl('openmic-custom-agent-input') = nil then Exit;
    LNew := Trim(InpEl('openmic-custom-agent-input').value);
    if LNew = '' then Exit;
    RegisterAgentName(LNew);
    RebuildAgentSelects(True);
    InpEl('openmic-custom-agent-input').value := '';
    if Assigned(FOnToast) then FOnToast('Added agent "' + LNew + '" to role pickers.', False);
  end);

  { Quick lineup presets }
  LNodes := document.querySelectorAll('#openmic-lineup-presets .openmic-chip');
  for I := 0 to LNodes.length - 1 do
    Listen(TJSElement(LNodes[I]), 'click', procedure(AE: TJSEvent)
    begin
      ApplyLineupPreset(TJSElement(AE.currentTarget).getAttribute('data-lineup'));
      SetDirtyBrief(True);
    end);

  { Mark brief dirty on any form edit so operator knows to tap Save Brief }
  LNodes := document.querySelectorAll('#tab-openmic input, #tab-openmic select, #tab-openmic textarea');
  for I := 0 to LNodes.length - 1 do
    if (TJSElement(LNodes[I]).id <> 'openmic-session-select') and
       (TJSElement(LNodes[I]).id <> 'openmic-refs-search') and
       (TJSElement(LNodes[I]).id <> 'openmic-note-input') and
       (TJSElement(LNodes[I]).id <> 'openmic-custom-agent-input') and
       (TJSElement(LNodes[I]).id <> 'openmic-override-ready') and
       (TJSElement(LNodes[I]).id <> 'openmic-publish-qual') and
       (TJSElement(LNodes[I]).id <> 'openmic-master-preset') and
       (TJSElement(LNodes[I]).id <> 'openmic-phys-strings') and
       (TJSElement(LNodes[I]).id <> 'openmic-phys-drums') then
      Listen(TJSElement(LNodes[I]), 'change', procedure(AE: TJSEvent)
      begin
        SetDirtyBrief(True);
      end);
end;

procedure TStudioOpenMicPanel.LoadReferenceCatalogs;
var
  LResp, LColl, LMem, LClip, LMeta, LRec, LStyle, LNorm: TJSObject;
  LColls, LMems, LClips, LStyles, LCls: TJSArray;
  I, J: Integer;
  LCollName, LSha, LName, LTag, LRange: String;
  LSr, LStartF, LEndF: Double;
begin
  if not Assigned(FFetch) then Exit;

  { 1. Library recordings: collections[].memberships[] }
  try
    LResp := await(TJSObject, FetchJson('/api/studio/library', 'GET', ''));
    FLibRecordings := TJSArray.new;
    LColls := JArr(LResp, 'collections');
    if LColls <> nil then
      for I := 0 to LColls.length - 1 do
      begin
        LColl := TJSObject(LColls[I]);
        LCollName := JStr(LColl, 'name', 'Library');
        LMems := JArr(LColl, 'memberships');
        if LMems = nil then Continue;
        for J := 0 to LMems.length - 1 do
        begin
          LMem := TJSObject(LMems[J]);
          LSha := JStr(LMem, 'source_sha256', '');
          LName := JStr(LMem, 'original_name', '');
          if (LSha = '') or (LName = '') then Continue;
          LNorm := TJSObject.new;
          LNorm['id'] := LSha;
          LNorm['title'] := CleanTrackTitle(LName);
          LNorm['collection'] := LCollName;
          LNorm['meta'] := FormatBytesHuman(JNum(LMem, 'source_bytes', 0)) + ' · ' + LName;
          FLibRecordings.push(LNorm);
        end;
      end;
  except
  end;

  { 2. Saved Clips: parent_metadata.title + recipe start/end range + classifications }
  try
    LResp := await(TJSObject, FetchJson('/api/studio/saved-clips', 'GET', ''));
    FSavedClips := TJSArray.new;
    LClips := JArr(LResp, 'clips');
    if LClips <> nil then
      for I := 0 to LClips.length - 1 do
      begin
        LClip := TJSObject(LClips[I]);
        LSha := JStr(LClip, 'clip_id', '');
        if LSha = '' then Continue;
        LMeta := JObj(LClip, 'parent_metadata');
        LRec := JObj(LClip, 'recipe');
        LCls := JArr(LClip, 'classifications');
        LName := CleanTrackTitle(JStr(LMeta, 'title', 'Sliced Clip'));
        LSr := Max(8000.0, JNum(LRec, 'sample_rate', 48000.0));
        LStartF := JNum(LRec, 'start_frame', 0.0);
        LEndF := JNum(LRec, 'end_frame', 0.0);
        LRange := FormatSecMMSS(LStartF / LSr) + ' → ' + FormatSecMMSS(LEndF / LSr) +
          ' (' + FormatSecMMSS(Max(0.0, (LEndF - LStartF) / LSr)) + ')';
        LTag := '';
        if (LCls <> nil) and (LCls.length > 0) then LTag := String(LCls[0]);
        LNorm := TJSObject.new;
        LNorm['id'] := LSha;
        LNorm['title'] := LName;
        LNorm['meta'] := LRange;
        LNorm['tag'] := LTag;
        FSavedClips.push(LNorm);
      end;
  except
  end;

  { 3. Saved Learned Styles }
  try
    LResp := await(TJSObject, FetchJson('/api/studio/styles', 'GET', ''));
    FSavedStyles := TJSArray.new;
    LStyles := JArr(LResp, 'styles');
    if LStyles <> nil then
      for I := 0 to LStyles.length - 1 do
      begin
        LStyle := TJSObject(LStyles[I]);
        LSha := JStr(LStyle, 'id', JStr(LStyle, 'style_id', ''));
        if LSha = '' then Continue;
        LNorm := TJSObject.new;
        LNorm['id'] := LSha;
        LNorm['title'] := JStr(LStyle, 'name', 'Saved Style');
        LNorm['meta'] := IntToStr(Round(JNum(LStyle, 'learned_bar_count', 0))) + ' bars · ' +
          IntToStr(Round(JNum(LStyle, 'mined_motif_count', 0))) + ' motifs' +
          IfThen(JBool(LStyle, 'adaptive_timbre_enabled', False),
            ' · Adaptive ' + IntToStr(Round(JNum(LStyle, 'adaptive_timbre_pct', 0))) + '%', '');
        LNorm['tag'] := 'Style';
        FSavedStyles.push(LNorm);
      end;
  except
  end;

  if El('om-cnt-styles') <> nil then El('om-cnt-styles').textContent := IntToStr(FSavedStyles.length);
  if El('om-cnt-audio') <> nil then El('om-cnt-audio').textContent := IntToStr(FLibRecordings.length);
  if El('om-cnt-clips') <> nil then El('om-cnt-clips').textContent := IntToStr(FSavedClips.length);
  RenderSelectedRefsBar;
  RenderReferencePicker;
end;

procedure TStudioOpenMicPanel.LoadSessionsList(const AAutoSelect: Boolean);
var
  LResp, LFirst: TJSObject;
  LArr: TJSArray;
begin
  if not Assigned(FFetch) then Exit;
  try
    LResp := await(TJSObject, FetchJson('/api/studio/openmic/sessions', 'GET', ''));
    LArr := JArr(LResp, 'sessions');
    if LArr <> nil then FSessions := LArr else FSessions := TJSArray.new;
    RenderSessionSelector;
    if AAutoSelect and (FSessions.length > 0) then
    begin
      LFirst := TJSObject(FSessions[FSessions.length - 1]);
      LoadSessionDetail(JStr(LFirst, 'session_id', ''), True);
    end
    else if FActiveSessionId <> '' then
      LoadSessionDetail(FActiveSessionId, False)
    else
    begin
      RenderStageControlBar;
      RenderGreenRoomAndMixer;
      RenderPublishPanel;
    end;
  except
  end;
end;

procedure TStudioOpenMicPanel.LoadSessionDetail(const ASessId: String;
  const ASyncForm: Boolean);
var
  LResp: TJSObject;
  LParts, LRoles: TJSArray;
  I: Integer;
begin
  if (not Assigned(FFetch)) or (ASessId = '') then Exit;
  try
    LResp := await(TJSObject, FetchJson('/api/studio/openmic/session?id=' +
      encodeURIComponent(ASessId), 'GET', ''));
    FActiveSessionId := JStr(LResp, 'session_id', ASessId);
    FActiveSession := LResp;

    { Auto-register any live participants or role owners into dropdown pickers }
    LParts := JArr(LResp, 'participants');
    if LParts <> nil then
      for I := 0 to LParts.length - 1 do
        RegisterAgentName(JStr(TJSObject(LParts[I]), 'agent_id', ''));
    LRoles := JArr(LResp, 'roles');
    if LRoles <> nil then
      for I := 0 to LRoles.length - 1 do
        RegisterAgentName(JStr(TJSObject(LRoles[I]), 'assigned_agent_id', ''));
    RebuildAgentSelects(True);

    RenderSessionSelector;
    if ASyncForm then
      PopulateFormFromSession(LResp);
    RenderStageControlBar;
    RenderGreenRoomAndMixer;
    RenderAuditCard;
    RenderJamFeed;
    RenderPublishPanel;
  except
  end;
end;

procedure TStudioOpenMicPanel.RenderSessionSelector;
var
  LSel: TJSHTMLSelectElement;
  LHtml, LId, LTitle, LState: String;
  I: Integer;
  LS: TJSObject;
begin
  LSel := SelEl('openmic-session-select');
  if LSel = nil then Exit;
  LHtml := '<option value="__new__">+ New Open Mic Jam Session...</option>';
  for I := FSessions.length - 1 downto 0 do
  begin
    LS := TJSObject(FSessions[I]);
    LId := JStr(LS, 'session_id', '');
    LTitle := JStr(LS, 'title', 'Untitled Jam');
    LState := UpperCase(JStr(LS, 'stage_state', 'lobby'));
    LHtml := LHtml + '<option value="' + EscHtml(LId) + '"' +
      IfThen(LId = FActiveSessionId, ' selected', '') + '>' +
      EscHtml(LTitle) + ' [' + EscHtml(LState) + ']</option>';
  end;
  LSel.innerHTML := LHtml;
  if FActiveSessionId = '' then LSel.value := '__new__'
  else LSel.value := FActiveSessionId;
end;

procedure TStudioOpenMicPanel.RenderSelectedRefsBar;
var
  LHost, LBadge: TJSElement;
  LTotal, I: Integer;
  LHtml, LId, LLabel: String;
  LBtns: TJSNodeList;

  function LookupLabel(const ACat: TJSArray; const AId, AFallback: String): String;
  var K: Integer;
      LO: TJSObject;
  begin
    Result := AFallback;
    if ACat = nil then Exit;
    for K := 0 to ACat.length - 1 do
    begin
      LO := TJSObject(ACat[K]);
      if JStr(LO, 'id', '') = AId then Exit(JStr(LO, 'title', AFallback));
    end;
  end;

begin
  LTotal := FSelStyles.length + FSelAudio.length + FSelClips.length;
  LBadge := El('openmic-refs-count-badge');
  if LBadge <> nil then LBadge.textContent := IntToStr(LTotal) + ' selected';

  LHost := El('openmic-refs-selected-bar');
  if LHost = nil then Exit;
  if LTotal = 0 then
  begin
    LHost.setAttribute('hidden', 'hidden');
    LHost.innerHTML := '';
    Exit;
  end;

  LHtml := '';
  for I := 0 to FSelStyles.length - 1 do
  begin
    LId := String(FSelStyles[I]);
    LLabel := LookupLabel(FSavedStyles, LId, 'Saved Style');
    LHtml := LHtml + '<span class="openmic-sel-chip"><span class="openmic-sel-chip-txt">Style: ' +
      EscHtml(LLabel) + '</span><button type="button" class="openmic-sel-chip-rm" data-kind="styles" data-id="' +
      EscHtml(LId) + '">×</button></span>';
  end;
  for I := 0 to FSelAudio.length - 1 do
  begin
    LId := String(FSelAudio[I]);
    LLabel := LookupLabel(FLibRecordings, LId, 'Recording');
    LHtml := LHtml + '<span class="openmic-sel-chip"><span class="openmic-sel-chip-txt">Track: ' +
      EscHtml(LLabel) + '</span><button type="button" class="openmic-sel-chip-rm" data-kind="audio" data-id="' +
      EscHtml(LId) + '">×</button></span>';
  end;
  for I := 0 to FSelClips.length - 1 do
  begin
    LId := String(FSelClips[I]);
    LLabel := LookupLabel(FSavedClips, LId, 'Clip');
    LHtml := LHtml + '<span class="openmic-sel-chip"><span class="openmic-sel-chip-txt">Clip: ' +
      EscHtml(LLabel) + '</span><button type="button" class="openmic-sel-chip-rm" data-kind="clips" data-id="' +
      EscHtml(LId) + '">×</button></span>';
  end;

  LHost.innerHTML := LHtml;
  LHost.removeAttribute('hidden');

  LBtns := LHost.querySelectorAll('.openmic-sel-chip-rm');
  for I := 0 to LBtns.length - 1 do
    Listen(TJSElement(LBtns[I]), 'click', procedure(AE: TJSEvent)
    var LKind, LRmId: String;
    begin
      LKind := TJSElement(AE.currentTarget).getAttribute('data-kind');
      LRmId := TJSElement(AE.currentTarget).getAttribute('data-id');
      if LKind = 'styles' then ArrToggleStr(FSelStyles, LRmId, False)
      else if LKind = 'audio' then ArrToggleStr(FSelAudio, LRmId, False)
      else ArrToggleStr(FSelClips, LRmId, False);
      RenderSelectedRefsBar;
      RenderReferencePicker;
    end);
end;

procedure TStudioOpenMicPanel.RenderReferencePicker;
var
  LHost: TJSElement;
  LSrc, LSelArr: TJSArray;
  LItem: TJSObject;
  I, LShown: Integer;
  LHtml, LId, LTitle, LMeta, LTag, LHay: String;
  LChecked: Boolean;
  LChecks: TJSNodeList;
begin
  LHost := El('openmic-refs-picker');
  if LHost = nil then Exit;

  if FRefTab = 'audio' then
  begin
    LSrc := FLibRecordings;
    LSelArr := FSelAudio;
  end
  else if FRefTab = 'clips' then
  begin
    LSrc := FSavedClips;
    LSelArr := FSelClips;
  end
  else
  begin
    LSrc := FSavedStyles;
    LSelArr := FSelStyles;
  end;

  LHtml := '';
  LShown := 0;
  for I := 0 to LSrc.length - 1 do
  begin
    LItem := TJSObject(LSrc[I]);
    LId := JStr(LItem, 'id', '');
    LTitle := JStr(LItem, 'title', '');
    LMeta := JStr(LItem, 'meta', '');
    LTag := JStr(LItem, 'tag', JStr(LItem, 'collection', ''));
    if FRefSearch <> '' then
    begin
      LHay := LowerCase(LTitle + ' ' + LMeta + ' ' + LTag);
      if Pos(FRefSearch, LHay) = 0 then Continue;
    end;
    LChecked := ArrHasStr(LSelArr, LId);
    LHtml := LHtml +
      '<label class="openmic-ref-row' + IfThen(LChecked, ' is-checked', '') + '">' +
      '  <input type="checkbox" class="om-ref-chk" data-id="' + EscHtml(LId) + '"' +
         IfThen(LChecked, ' checked', '') + '>' +
      '  <span class="openmic-ref-copy">' +
      '    <span class="openmic-ref-title">' + EscHtml(LTitle) + '</span>' +
      '    <span class="openmic-ref-meta">' + EscHtml(LMeta) + '</span>' +
      '  </span>' +
      IfThen(LTag <> '', '  <span class="openmic-ref-tag">' + EscHtml(LTag) + '</span>', '') +
      '</label>';
    Inc(LShown);
  end;

  if LShown = 0 then
    LHtml := '<span class="muted">No matching items in this category.</span>';
  LHost.innerHTML := LHtml;

  LChecks := LHost.querySelectorAll('.om-ref-chk');
  for I := 0 to LChecks.length - 1 do
    Listen(TJSElement(LChecks[I]), 'change', procedure(AE: TJSEvent)
    var LInp: TJSHTMLInputElement;
        LCId: String;
    begin
      LInp := TJSHTMLInputElement(AE.currentTarget);
      LCId := LInp.getAttribute('data-id');
      if FRefTab = 'audio' then ArrToggleStr(FSelAudio, LCId, LInp.checked)
      else if FRefTab = 'clips' then ArrToggleStr(FSelClips, LCId, LInp.checked)
      else ArrToggleStr(FSelStyles, LCId, LInp.checked);
      if LInp.parentElement <> nil then
      begin
        if LInp.checked then LInp.parentElement.classList.add('is-checked')
        else LInp.parentElement.classList.remove('is-checked');
      end;
      RenderSelectedRefsBar;
    end);
end;

procedure TStudioOpenMicPanel.ResetFormForNewSession;
var
  LChips: TJSNodeList;
  I: Integer;
begin
  FActiveSessionId := '';
  FActiveSession := nil;
  FLastAudit := nil;
  FSelStyles := TJSArray.new;
  FSelAudio := TJSArray.new;
  FSelClips := TJSArray.new;

  if InpEl('openmic-title') <> nil then InpEl('openmic-title').value := 'Desert Fuzz Open Mic Jam';
  ParseKeyIntoPickers('F minor');
  if InpEl('openmic-bpm') <> nil then InpEl('openmic-bpm').value := '84';
  if SelEl('openmic-timesig') <> nil then SelEl('openmic-timesig').value := '4/4';
  if SelEl('openmic-bars') <> nil then SelEl('openmic-bars').value := '16';
  SyncTempoAndDurationLabels;
  if SelEl('openmic-rehearsal-qual') <> nil then SelEl('openmic-rehearsal-qual').value := 'draft';
  if TxtEl('openmic-style-prompt') <> nil then TxtEl('openmic-style-prompt').value := '';
  if TxtEl('openmic-rules') <> nil then TxtEl('openmic-rules').value := '';

  LChips := document.querySelectorAll('#openmic-rule-chips .openmic-chip');
  for I := 0 to LChips.length - 1 do
    if I <= 2 then TJSElement(LChips[I]).classList.add('is-selected')
    else TJSElement(LChips[I]).classList.remove('is-selected');

  if SelEl('openmic-vocal-mode') <> nil then SelEl('openmic-vocal-mode').value := 'off';
  if SelEl('openmic-vocal-writer') <> nil then SelEl('openmic-vocal-writer').value := 'off';
  if SelEl('openmic-vocal-profile') <> nil then SelEl('openmic-vocal-profile').value := 'auto';
  if InpEl('openmic-vocal-voice-notes') <> nil then InpEl('openmic-vocal-voice-notes').value := '';
  if TxtEl('openmic-vocal-theme') <> nil then TxtEl('openmic-vocal-theme').value := '';
  if El('openmic-vocal-details') <> nil then El('openmic-vocal-details').setAttribute('hidden', 'hidden');

  ApplyLineupPreset('sol_bass');
  if El('btn-openmic-save') <> nil then El('btn-openmic-save').textContent := 'Create Open Mic Session';

  RenderSessionSelector;
  RenderSelectedRefsBar;
  RenderReferencePicker;
  RenderStageControlBar;
  RenderGreenRoomAndMixer;
  RenderAuditCard;
  RenderJamFeed;
  RenderPublishPanel;
end;

procedure TStudioOpenMicPanel.PopulateFormFromSession(const ASess: TJSObject);
var
  LTb, LRole, LRefs: TJSObject;
  LRules, LRoles, LArr: TJSArray;
  LCustomRules, LVMode, LRoleId, LRStr: String;
  I, J: Integer;
  LChips: TJSNodeList;
  LMatchedChip: Boolean;
begin
  if ASess = nil then Exit;
  LTb := JObj(ASess, 'timebase');
  if InpEl('openmic-title') <> nil then InpEl('openmic-title').value := JStr(ASess, 'title', '');
  ParseKeyIntoPickers(JStr(ASess, 'key', 'F minor'));
  if InpEl('openmic-bpm') <> nil then InpEl('openmic-bpm').value := IntToStr(Round(JNum(LTb, 'tempo_bpm', 84)));
  if SelEl('openmic-timesig') <> nil then SelEl('openmic-timesig').value := JStr(LTb, 'time_signature', '4/4');
  SyncTempoAndDurationLabels;
  if SelEl('openmic-bars') <> nil then SelEl('openmic-bars').value := IntToStr(Round(JNum(LTb, 'total_bars', 16)));
  if SelEl('openmic-rehearsal-qual') <> nil then
    SelEl('openmic-rehearsal-qual').value := JStr(ASess, 'rehearsal_quality', 'draft');
  if TxtEl('openmic-style-prompt') <> nil then
    TxtEl('openmic-style-prompt').value := JStr(ASess, 'style_prompt', '');

  { Map saved rules back to toggle chips + custom rules box }
  LChips := document.querySelectorAll('#openmic-rule-chips .openmic-chip');
  for J := 0 to LChips.length - 1 do
    TJSElement(LChips[J]).classList.remove('is-selected');
  LCustomRules := '';
  LRules := JArr(ASess, 'rules');
  if LRules <> nil then
    for I := 0 to LRules.length - 1 do
    begin
      LRStr := Trim(String(LRules[I]));
      LMatchedChip := False;
      for J := 0 to LChips.length - 1 do
        if SameText(TJSElement(LChips[J]).getAttribute('data-rule'), LRStr) then
        begin
          TJSElement(LChips[J]).classList.add('is-selected');
          LMatchedChip := True;
          Break;
        end;
      if not LMatchedChip then
      begin
        if LCustomRules <> '' then LCustomRules := LCustomRules + #10;
        LCustomRules := LCustomRules + LRStr;
      end;
    end;
  if TxtEl('openmic-rules') <> nil then TxtEl('openmic-rules').value := LCustomRules;

  LVMode := JStr(ASess, 'vocal_mode', 'off');
  if SelEl('openmic-vocal-mode') <> nil then SelEl('openmic-vocal-mode').value := LVMode;
  RegisterAgentName(JStr(ASess, 'vocal_writer_agent_id', ''));
  RebuildAgentSelects(True);
  if SelEl('openmic-vocal-writer') <> nil then
    SelEl('openmic-vocal-writer').value := IfThen(JStr(ASess, 'vocal_writer_agent_id', '') = '', 'off', JStr(ASess, 'vocal_writer_agent_id', ''));
  if SelEl('openmic-vocal-profile') <> nil then
    SelEl('openmic-vocal-profile').value := JStr(ASess, 'vocal_voice_profile', 'auto');
  if InpEl('openmic-vocal-voice-notes') <> nil then
    InpEl('openmic-vocal-voice-notes').value := JStr(ASess, 'vocal_voice_notes', '');
  if TxtEl('openmic-vocal-theme') <> nil then
    TxtEl('openmic-vocal-theme').value := JStr(ASess, 'vocal_theme_prompt', '');
  if El('openmic-vocal-details') <> nil then
  begin
    if LVMode = 'off' then El('openmic-vocal-details').setAttribute('hidden', 'hidden')
    else El('openmic-vocal-details').removeAttribute('hidden');
  end;

  { Populate selected 1:N reference arrays }
  FSelStyles := TJSArray.new;
  FSelAudio := TJSArray.new;
  FSelClips := TJSArray.new;
  LRefs := JObj(ASess, 'references');
  LArr := JArr(LRefs, 'style_ids');
  if LArr <> nil then for I := 0 to LArr.length - 1 do FSelStyles.push(String(LArr[I]));
  LArr := JArr(LRefs, 'audio_entries');
  if LArr <> nil then for I := 0 to LArr.length - 1 do FSelAudio.push(String(LArr[I]));
  LArr := JArr(LRefs, 'clips');
  if LArr <> nil then for I := 0 to LArr.length - 1 do FSelClips.push(String(LArr[I]));

  LRoles := JArr(ASess, 'roles');
  if LRoles <> nil then
    for I := 0 to LRoles.length - 1 do
    begin
      LRole := TJSObject(LRoles[I]);
      LRoleId := JStr(LRole, 'role_id', '');
      if SelEl('om-role-agent-' + LRoleId) <> nil then
        SelEl('om-role-agent-' + LRoleId).value := JStr(LRole, 'assigned_agent_id', 'off');
      if InpEl('om-role-req-' + LRoleId) <> nil then
        InpEl('om-role-req-' + LRoleId).checked := JBool(LRole, 'required', False);
    end;

  if SelEl('openmic-publish-qual') <> nil then
    SelEl('openmic-publish-qual').value := JStr(ASess, 'publish_quality', 'studio');
  if SelEl('openmic-master-preset') <> nil then
    SelEl('openmic-master-preset').value := JStr(ASess, 'master_preset', 'warm_analog');
  if InpEl('openmic-phys-strings') <> nil then
    InpEl('openmic-phys-strings').checked := JBool(ASess, 'physical_strings', True);
  if InpEl('openmic-phys-drums') <> nil then
    InpEl('openmic-phys-drums').checked := JBool(ASess, 'physical_drums', True);

  RenderSelectedRefsBar;
  RenderReferencePicker;
end;

procedure TStudioOpenMicPanel.RenderStageControlBar;
var
  LState, LBadgeText, LBtnText, LDetail: String;
  LReady: TJSObject;
  LReqCnt, LReadyCnt: Integer;
  LCollabOn, LCanOpen, LIsLive: Boolean;
  LBtn: TJSHTMLButtonElement;
  LBadge, LMeta, LSessPill: TJSElement;
begin
  LBadge := El('openmic-stage-badge');
  LMeta := El('openmic-stage-readiness');
  LSessPill := El('openmic-session-id-pill');
  LBtn := TJSHTMLButtonElement(El('btn-openmic-mic-switch'));

  if FActiveSession = nil then
  begin
    if LBadge <> nil then
    begin
      LBadge.textContent := 'SETUP';
      LBadge.className := 'openmic-stage-badge state-lobby';
    end;
    if LSessPill <> nil then LSessPill.textContent := 'Unsaved Draft';
    if LMeta <> nil then
      LMeta.textContent := 'Configure your brief, references & band lineup below, then click Create Open Mic Session.';
    if LBtn <> nil then
    begin
      LBtn.disabled := True;
      LBtn.textContent := 'OPEN MIC · CREATE SESSION FIRST';
      LBtn.className := 'openmic-mic-switch is-locked';
    end;
    Exit;
  end;

  LState := JStr(FActiveSession, 'stage_state', 'lobby');
  LReady := JObj(FActiveSession, 'readiness');
  LReqCnt := Round(JNum(LReady, 'required_agents', 1));
  LReadyCnt := Round(JNum(LReady, 'ready_agents', 0));
  LCollabOn := JBool(LReady, 'collab_mode_enabled', False);
  LCanOpen := JBool(LReady, 'can_open_mic', False);
  LIsLive := (LState = 'live_jam');

  if LSessPill <> nil then LSessPill.textContent := 'Session: ' + FActiveSessionId;

  if LState = 'live_jam' then LBadgeText := 'ON AIR · LIVE JAM'
  else if LState = 'armed' then LBadgeText := 'ARMED · ALL READY'
  else if LState = 'paused' then LBadgeText := 'MIC MUTED · PAUSED'
  else if LState = 'published' then LBadgeText := 'PUBLISHED TO STAGE'
  else LBadgeText := 'GREEN ROOM · LOBBY';

  if LBadge <> nil then
  begin
    LBadge.textContent := LBadgeText;
    LBadge.className := 'openmic-stage-badge state-' + LState;
  end;

  LDetail := IntToStr(LReadyCnt) + '/' + IntToStr(LReqCnt) + ' required agents Ready · ' +
    IfThen(LCollabOn, 'Collab Mode ON (' + IntToStr(Round(JNum(LReady, 'collab_timeout_minutes', 30))) + 'm)',
      'Collab Mode OFF (enable Collab or tick Override)');
  if LMeta <> nil then LMeta.textContent := LDetail;

  if LBtn <> nil then
  begin
    LBtn.disabled := FBusy;
    if LIsLive then
    begin
      LBtnText := 'ON AIR · CLOSE / MUTE MIC';
      LBtn.className := 'openmic-mic-switch is-live';
    end
    else if LCanOpen or ((InpEl('openmic-override-ready') <> nil) and InpEl('openmic-override-ready').checked) then
    begin
      LBtnText := 'OPEN MIC · GO LIVE';
      LBtn.className := 'openmic-mic-switch is-armed';
    end
    else
    begin
      LBtnText := 'MIC LOCKED · WAITING FOR BAND READY';
      LBtn.className := 'openmic-mic-switch is-locked';
    end;
    LBtn.textContent := LBtnText;
  end;

  if El('btn-openmic-save') <> nil then
    El('btn-openmic-save').textContent := 'Save Brief & Lineup';
end;

procedure TStudioOpenMicPanel.RenderGreenRoomAndMixer;
var
  LHost, LPartsHost: TJSElement;
  LParts, LRoles: TJSArray;
  LP, LR: TJSObject;
  I, T, LCurTake, LTakeCnt: Integer;
  LHtml, LRoleId, LLabel, LAssign, LInst, LSumm, LTakeOpts, LPanTxt: String;
  LMuted, LSolo, LReady: Boolean;
  LGain, LPan: Double;
  LNodes: TJSNodeList;
begin
  LPartsHost := El('openmic-participants-bar');
  if LPartsHost <> nil then
  begin
    LParts := JArr(FActiveSession, 'participants');
    if (LParts = nil) or (LParts.length = 0) then
      LPartsHost.innerHTML := '<span class="muted">No AI bandmates in Green Room yet. Share session ID <code>' +
        EscHtml(FActiveSessionId) + '</code> with agents via MCP (<code>openmic_join_session</code>).</span>'
    else
    begin
      LHtml := '';
      for I := 0 to LParts.length - 1 do
      begin
        LP := TJSObject(LParts[I]);
        LReady := JBool(LP, 'ready', False);
        LHtml := LHtml + '<span class="openmic-agent-pill ' +
          IfThen(LReady, 'is-ready', 'is-waiting') + '">' +
          EscHtml(JStr(LP, 'agent_id', 'agent')) + ' · ' +
          IfThen(LReady, 'READY ✓', 'In Green Room...') + '</span>';
      end;
      LPartsHost.innerHTML := LHtml;
    end;
  end;

  LHost := El('openmic-mixer-list');
  if LHost = nil then Exit;
  LRoles := JArr(FActiveSession, 'roles');
  if LRoles = nil then
  begin
    LHost.innerHTML := '<p class="muted">Create or select an Open Mic session to see live multi-agent stem strips.</p>';
    Exit;
  end;

  LHtml := '';
  for I := 0 to LRoles.length - 1 do
  begin
    LR := TJSObject(LRoles[I]);
    LRoleId := JStr(LR, 'role_id', '');
    if LRoleId = 'producer' then Continue;
    LAssign := JStr(LR, 'assigned_agent_id', 'off');
    if (LAssign = '') or (LAssign = 'off') then Continue;
    LLabel := JStr(LR, 'label', LRoleId);
    LCurTake := Round(JNum(LR, 'current_take', 0));
    LTakeCnt := Round(JNum(LR, 'take_count', 0));
    LInst := JStr(LR, 'instrument_id', '');
    LSumm := JStr(LR, 'summary', '');
    LMuted := JBool(LR, 'muted', False);
    LSolo := JBool(LR, 'solo', False);
    LGain := JNum(LR, 'gain_db', 0.0);
    LPan := JNum(LR, 'pan', 0.0);

    if Abs(LPan) < 0.03 then LPanTxt := 'C'
    else if LPan < 0 then LPanTxt := 'L' + IntToStr(Round(Abs(LPan) * 100))
    else LPanTxt := 'R' + IntToStr(Round(LPan * 100));

    LTakeOpts := '';
    if LTakeCnt > 0 then
      for T := LTakeCnt downto 1 do
        LTakeOpts := LTakeOpts + '<option value="' + IntToStr(T) + '"' +
          IfThen(T = LCurTake, ' selected', '') + '>Take #' + IntToStr(T) + '</option>'
    else
      LTakeOpts := '<option value="0">No take yet</option>';

    LHtml := LHtml +
      '<div class="openmic-strip' + IfThen(LCurTake > 0, ' has-audio', '') + '" data-role="' + EscHtml(LRoleId) + '">' +
      '  <div class="openmic-strip-head">' +
      '    <div><strong>' + EscHtml(LLabel) + '</strong> <span class="openmic-owner-tag">@' + EscHtml(LAssign) + '</span></div>' +
      '    <div class="openmic-strip-meta">' + IfThen(LInst <> '', EscHtml(LInst), 'Ready for track') + '</div>' +
      '  </div>' +
      '  <div class="openmic-strip-controls">' +
      '    <button type="button" class="btn btn-sm om-btn-play" data-role="' + EscHtml(LRoleId) + '"' +
            IfThen(LCurTake <= 0, ' disabled', '') + '>▶ Stem</button>' +
      '    <button type="button" class="btn btn-sm om-btn-mute' + IfThen(LMuted, ' is-on', '') + '" data-role="' + EscHtml(LRoleId) + '">M</button>' +
      '    <button type="button" class="btn btn-sm om-btn-solo' + IfThen(LSolo, ' is-on', '') + '" data-role="' + EscHtml(LRoleId) + '">S</button>' +
      '    <select class="om-sel-take" data-role="' + EscHtml(LRoleId) + '"' + IfThen(LTakeCnt <= 0, ' disabled', '') + '>' + LTakeOpts + '</select>' +
      '  </div>' +
      '  <div class="openmic-strip-faders">' +
      '    <label class="openmic-fader-cell"><span>Gain</span><input type="range" class="om-rng-gain" data-role="' + EscHtml(LRoleId) + '" min="-18" max="6" step="0.5" value="' + FloatToStr(LGain) + '"><span>' + FloatToStr(Round(LGain * 10) / 10) + ' dB</span></label>' +
      '    <label class="openmic-fader-cell"><span>Pan</span><input type="range" class="om-rng-pan" data-role="' + EscHtml(LRoleId) + '" min="-1" max="1" step="0.05" value="' + FloatToStr(LPan) + '"><span>' + LPanTxt + '</span></label>' +
      '  </div>' +
      IfThen(LSumm <> '', '  <div class="openmic-strip-summary">' + EscHtml(LSumm) + '</div>', '') +
      '</div>';
  end;
  if LHtml = '' then
    LHtml := '<p class="muted">Assign at least one active musical role above to see mixer strips.</p>';
  LHost.innerHTML := LHtml;

  LNodes := LHost.querySelectorAll('.om-btn-play');
  for I := 0 to LNodes.length - 1 do
    Listen(TJSElement(LNodes[I]), 'click', procedure(AE: TJSEvent)
    var LRId: String;
    begin
      LRId := TJSElement(AE.currentTarget).getAttribute('data-role');
      PlayAudioUrl(LRId, 0, UpperCase(LRId) + ' Isolated Stem');
    end);

  LNodes := LHost.querySelectorAll('.om-btn-mute');
  for I := 0 to LNodes.length - 1 do
    Listen(TJSElement(LNodes[I]), 'click', procedure(AE: TJSEvent)
    var LRId: String; LRObj: TJSObject; K: Integer; LRs: TJSArray;
    begin
      LRId := TJSElement(AE.currentTarget).getAttribute('data-role');
      LRs := JArr(FActiveSession, 'roles');
      if LRs = nil then Exit;
      for K := 0 to LRs.length - 1 do
      begin
        LRObj := TJSObject(LRs[K]);
        if JStr(LRObj, 'role_id', '') = LRId then
        begin
          SendMixUpdate(LRId, JNum(LRObj, 'gain_db', 0), JNum(LRObj, 'pan', 0),
            not JBool(LRObj, 'muted', False), JBool(LRObj, 'solo', False), 0);
          Break;
        end;
      end;
    end);

  LNodes := LHost.querySelectorAll('.om-btn-solo');
  for I := 0 to LNodes.length - 1 do
    Listen(TJSElement(LNodes[I]), 'click', procedure(AE: TJSEvent)
    var LRId: String; LRObj: TJSObject; K: Integer; LRs: TJSArray;
    begin
      LRId := TJSElement(AE.currentTarget).getAttribute('data-role');
      LRs := JArr(FActiveSession, 'roles');
      if LRs = nil then Exit;
      for K := 0 to LRs.length - 1 do
      begin
        LRObj := TJSObject(LRs[K]);
        if JStr(LRObj, 'role_id', '') = LRId then
        begin
          SendMixUpdate(LRId, JNum(LRObj, 'gain_db', 0), JNum(LRObj, 'pan', 0),
            JBool(LRObj, 'muted', False), not JBool(LRObj, 'solo', False), 0);
          Break;
        end;
      end;
    end);

  LNodes := LHost.querySelectorAll('.om-sel-take');
  for I := 0 to LNodes.length - 1 do
    Listen(TJSElement(LNodes[I]), 'change', procedure(AE: TJSEvent)
    var LEl: TJSHTMLSelectElement; LRId: String; LTake, K: Integer; LRs: TJSArray; LRObj: TJSObject;
    begin
      LEl := TJSHTMLSelectElement(AE.currentTarget);
      LRId := LEl.getAttribute('data-role');
      LTake := StrToIntDef(LEl.value, 0);
      if LTake <= 0 then Exit;
      LRs := JArr(FActiveSession, 'roles');
      if LRs = nil then Exit;
      for K := 0 to LRs.length - 1 do
      begin
        LRObj := TJSObject(LRs[K]);
        if JStr(LRObj, 'role_id', '') = LRId then
        begin
          SendMixUpdate(LRId, JNum(LRObj, 'gain_db', 0), JNum(LRObj, 'pan', 0),
            JBool(LRObj, 'muted', False), JBool(LRObj, 'solo', False), LTake);
          Break;
        end;
      end;
    end);

  LNodes := LHost.querySelectorAll('.om-rng-gain');
  for I := 0 to LNodes.length - 1 do
    Listen(TJSElement(LNodes[I]), 'change', procedure(AE: TJSEvent)
    var LEl: TJSHTMLInputElement; LRId: String; K: Integer; LRs: TJSArray; LRObj: TJSObject;
    begin
      LEl := TJSHTMLInputElement(AE.currentTarget);
      LRId := LEl.getAttribute('data-role');
      LRs := JArr(FActiveSession, 'roles');
      if LRs = nil then Exit;
      for K := 0 to LRs.length - 1 do
      begin
        LRObj := TJSObject(LRs[K]);
        if JStr(LRObj, 'role_id', '') = LRId then
        begin
          SendMixUpdate(LRId, StrToFloatDef(LEl.value, 0), JNum(LRObj, 'pan', 0),
            JBool(LRObj, 'muted', False), JBool(LRObj, 'solo', False), 0);
          Break;
        end;
      end;
    end);

  LNodes := LHost.querySelectorAll('.om-rng-pan');
  for I := 0 to LNodes.length - 1 do
    Listen(TJSElement(LNodes[I]), 'change', procedure(AE: TJSEvent)
    var LEl: TJSHTMLInputElement; LRId: String; K: Integer; LRs: TJSArray; LRObj: TJSObject;
    begin
      LEl := TJSHTMLInputElement(AE.currentTarget);
      LRId := LEl.getAttribute('data-role');
      LRs := JArr(FActiveSession, 'roles');
      if LRs = nil then Exit;
      for K := 0 to LRs.length - 1 do
      begin
        LRObj := TJSObject(LRs[K]);
        if JStr(LRObj, 'role_id', '') = LRId then
        begin
          SendMixUpdate(LRId, JNum(LRObj, 'gain_db', 0), StrToFloatDef(LEl.value, 0),
            JBool(LRObj, 'muted', False), JBool(LRObj, 'solo', False), 0);
          Break;
        end;
      end;
    end);

  if El('btn-openmic-play-mix') <> nil then
    TJSHTMLButtonElement(El('btn-openmic-play-mix')).disabled :=
      not JBool(FActiveSession, 'has_rehearsal_mix', False);
end;

procedure TStudioOpenMicPanel.RenderAuditCard;
var
  LHost: TJSElement;
  LCross, LMet: TJSObject;
  LHtml: String;
begin
  LHost := El('openmic-audit-readout');
  if LHost = nil then Exit;
  LCross := JObj(FLastAudit, 'cross_part_audit');
  if LCross = nil then LCross := JObj(FActiveSession, 'last_cross_part_audit');
  if LCross = nil then
  begin
    LHost.innerHTML := '<span class="muted">Submit takes and click Run WAV &amp; Pocket Audit to measure Bass↔Kick lock, clashes, and WAV health.</span>';
    Exit;
  end;
  LHtml := '<div class="openmic-audit-summary">' + EscHtml(JStr(LCross, 'summary', '')) + '</div>';
  LMet := JObj(FLastAudit, 'audio_metrics');
  if LMet <> nil then
    LHtml := LHtml + '<div class="openmic-audit-dsp">WAV Metrics: Peak ' +
      FloatToStr(Round(JNum(LMet, 'peak_dbfs', -120) * 10) / 10) + ' dBFS · RMS ' +
      FloatToStr(Round(JNum(LMet, 'rms_dbfs', -120) * 10) / 10) + ' dBFS · Crest ' +
      FloatToStr(Round(JNum(LMet, 'crest_db', 0) * 10) / 10) + ' dB · Stereo Corr ' +
      FloatToStr(Round(JNum(LMet, 'stereo_correlation', 0) * 100) / 100) + '</div>';
  LHost.innerHTML := LHtml;
end;

procedure TStudioOpenMicPanel.RenderJamFeed;
var
  LHost: TJSElement;
  LFeed: TJSArray;
  I: Integer;
  LNote: TJSObject;
  LHtml, LAuth, LType, LRole: String;
begin
  LHost := El('openmic-feed-list');
  if LHost = nil then Exit;
  LFeed := JArr(FActiveSession, 'feed');
  if (LFeed = nil) or (LFeed.length = 0) then
  begin
    LHost.innerHTML := '<p class="muted">Jam feed is quiet. Operator directions and agent takes will stream here live.</p>';
    Exit;
  end;
  LHtml := '';
  for I := LFeed.length - 1 downto Max(0, LFeed.length - 40) do
  begin
    LNote := TJSObject(LFeed[I]);
    LAuth := JStr(LNote, 'author', 'system');
    LType := JStr(LNote, 'author_type', 'agent');
    LRole := JStr(LNote, 'role_id', '');
    LHtml := LHtml +
      '<div class="openmic-feed-row is-' + EscHtml(LType) + '">' +
      '  <span class="openmic-feed-author">' + EscHtml(LAuth) +
          IfThen(LRole <> '', ' [' + EscHtml(LRole) + ']', '') + '</span> ' +
      '  <span class="openmic-feed-msg">' + EscHtml(JStr(LNote, 'message', '')) + '</span>' +
      '</div>';
  end;
  LHost.innerHTML := LHtml;
end;

procedure TStudioOpenMicPanel.RenderPublishPanel;
var
  LReqBanner, LPubLink, LProgBox, LProgStage, LProgPct, LProgFill, LProgErr: TJSElement;
  LBtnPub: TJSHTMLButtonElement;
  LReqBy, LReqNote, LPubJob, LPubState, LStageTxt, LErrTxt: String;
  LProg: TJSObject;
  LPct: Integer;
  LIsRunning: Boolean;
begin
  LReqBanner := El('openmic-publish-request-banner');
  LPubLink := El('btn-openmic-open-stage');
  LBtnPub := TJSHTMLButtonElement(El('btn-openmic-publish'));
  LProgBox := El('openmic-publish-progress');
  LProgStage := El('openmic-pub-prog-stage');
  LProgPct := El('openmic-pub-prog-pct');
  LProgFill := El('openmic-pub-prog-fill');
  LProgErr := El('openmic-pub-prog-err');

  LProg := JObj(FActiveSession, 'publish_progress');
  LPubState := JStr(LProg, 'state', '');
  LPct := Round(JNum(LProg, 'pct', 0));
  LStageTxt := JStr(LProg, 'stage', '');
  LErrTxt := JStr(LProg, 'error', '');
  LIsRunning := (LPubState = 'running');

  if LIsRunning then
  begin
    FWatchedPublishRunning := True;
    if FVisible then StartPoll(1500);
  end
  else
  begin
    if FWatchedPublishRunning and (LPubState = 'completed') then
    begin
      FWatchedPublishRunning := False;
      if Assigned(FOnToast) then
        FOnToast('Final Render Published to Stage! (' + JStr(FActiveSession, 'published_job_id', '') + ')', False);
    end
    else if FWatchedPublishRunning and (LPubState = 'failed') then
    begin
      FWatchedPublishRunning := False;
      if Assigned(FOnToast) then
        FOnToast('Final Render failed: ' + LErrTxt, True);
    end;
    if FVisible then StartPoll(4000);
  end;

  if LProgBox <> nil then
  begin
    if (LPubState = 'running') or (LPubState = 'failed') or
       ((LPubState = 'completed') and (LStageTxt <> '')) then
    begin
      LProgBox.removeAttribute('hidden');
      LProgBox.className := 'openmic-pub-progress' +
        IfThen(LIsRunning, ' is-running', '') +
        IfThen(LPubState = 'failed', ' is-failed', '');
      if LProgStage <> nil then LProgStage.textContent := LStageTxt;
      if LProgPct <> nil then LProgPct.textContent := IntToStr(LPct) + '%';
      if LProgFill <> nil then TJSHTMLElement(LProgFill).style.setProperty('width', IntToStr(LPct) + '%');
      if LProgErr <> nil then
      begin
        if LErrTxt <> '' then
        begin
          LProgErr.textContent := LErrTxt;
          LProgErr.removeAttribute('hidden');
        end
        else
          LProgErr.setAttribute('hidden', 'hidden');
      end;
    end
    else
      LProgBox.setAttribute('hidden', 'hidden');
  end;

  if LBtnPub <> nil then
  begin
    LBtnPub.disabled := FBusy or LIsRunning or (FActiveSession = nil) or
      (not JBool(FActiveSession, 'has_rehearsal_mix', False));
    if LIsRunning then LBtnPub.textContent := 'Rendering Final Master (' + IntToStr(LPct) + '%)...'
    else LBtnPub.textContent := 'Final Render & Publish to Stage';
  end;

  LReqBy := JStr(FActiveSession, 'publish_requested_by', '');
  LReqNote := JStr(FActiveSession, 'publish_request_note', '');
  if LReqBanner <> nil then
  begin
    if LReqBy <> '' then
    begin
      LReqBanner.innerHTML := '<strong>Band Ready for Your Final Render Choice:</strong> ' +
        EscHtml(LReqBy) + ' says "' + EscHtml(LReqNote) + '"';
      LReqBanner.removeAttribute('hidden');
    end
    else
      LReqBanner.setAttribute('hidden', 'hidden');
  end;

  LPubJob := JStr(FActiveSession, 'published_job_id', '');
  if LPubLink <> nil then
  begin
    if (LPubJob <> '') and (not LIsRunning) then
    begin
      LPubLink.textContent := 'Open Published Track on Stage (' + LPubJob + ')';
      LPubLink.removeAttribute('hidden');
    end
    else
      LPubLink.setAttribute('hidden', 'hidden');
  end;
end;

function TStudioOpenMicPanel.CollectFormPayload: TJSObject;
var
  LRulesArr, LRolesArr, LLines: TJSArray;
  LRefsObj, LRoleObj: TJSObject;
  LNodes: TJSNodeList;
  I: Integer;
  LRule, LAgent: String;
begin
  Result := TJSObject.new;
  if FActiveSessionId <> '' then Result['session_id'] := FActiveSessionId;
  if InpEl('openmic-title') <> nil then Result['title'] := Trim(InpEl('openmic-title').value);
  Result['key'] := ComposeKeyFromPickers;
  if InpEl('openmic-bpm') <> nil then Result['tempo_bpm'] := StrToFloatDef(InpEl('openmic-bpm').value, 84.0);
  if SelEl('openmic-timesig') <> nil then Result['time_signature'] := SelEl('openmic-timesig').value;
  if SelEl('openmic-bars') <> nil then Result['total_bars'] := StrToIntDef(SelEl('openmic-bars').value, 16);
  if SelEl('openmic-rehearsal-qual') <> nil then Result['rehearsal_quality'] := SelEl('openmic-rehearsal-qual').value;
  if SelEl('openmic-publish-qual') <> nil then Result['publish_quality'] := SelEl('openmic-publish-qual').value;
  if SelEl('openmic-master-preset') <> nil then Result['master_preset'] := SelEl('openmic-master-preset').value;
  if InpEl('openmic-phys-strings') <> nil then Result['physical_strings'] := InpEl('openmic-phys-strings').checked;
  if InpEl('openmic-phys-drums') <> nil then Result['physical_drums'] := InpEl('openmic-phys-drums').checked;
  if TxtEl('openmic-style-prompt') <> nil then Result['style_prompt'] := Trim(TxtEl('openmic-style-prompt').value);
  if SelEl('openmic-vocal-mode') <> nil then Result['vocal_mode'] := SelEl('openmic-vocal-mode').value;
  if SelEl('openmic-vocal-writer') <> nil then
  begin
    LAgent := Trim(SelEl('openmic-vocal-writer').value);
    if LAgent = 'off' then LAgent := '';
    Result['vocal_writer_agent_id'] := LAgent;
  end;
  if SelEl('openmic-vocal-profile') <> nil then Result['vocal_voice_profile'] := SelEl('openmic-vocal-profile').value;
  if InpEl('openmic-vocal-voice-notes') <> nil then Result['vocal_voice_notes'] := Trim(InpEl('openmic-vocal-voice-notes').value);
  if TxtEl('openmic-vocal-theme') <> nil then Result['vocal_theme_prompt'] := Trim(TxtEl('openmic-vocal-theme').value);

  { Collect selected rule chips + custom rules }
  LRulesArr := TJSArray.new;
  LNodes := document.querySelectorAll('#openmic-rule-chips .openmic-chip.is-selected');
  for I := 0 to LNodes.length - 1 do
    LRulesArr.push(TJSElement(LNodes[I]).getAttribute('data-rule'));
  if TxtEl('openmic-rules') <> nil then
  begin
    LLines := TJSArray(JSValue(TJSString(TxtEl('openmic-rules').value).split(#10)));
    for I := 0 to LLines.length - 1 do
    begin
      LRule := Trim(String(LLines[I]));
      if LRule <> '' then LRulesArr.push(LRule);
    end;
  end;
  Result['rules'] := LRulesArr;

  LRefsObj := TJSObject.new;
  LRefsObj['audio_entries'] := FSelAudio;
  LRefsObj['clips'] := FSelClips;
  LRefsObj['style_ids'] := FSelStyles;
  Result['references'] := LRefsObj;

  LRolesArr := TJSArray.new;
  for I := 0 to High(COpenMicRoles) do
  begin
    LRoleObj := TJSObject.new;
    LRoleObj['role_id'] := COpenMicRoles[I];
    LAgent := 'off';
    if SelEl('om-role-agent-' + COpenMicRoles[I]) <> nil then
      LAgent := Trim(SelEl('om-role-agent-' + COpenMicRoles[I]).value);
    if LAgent = '' then LAgent := 'off';
    LRoleObj['assigned_agent_id'] := LAgent;
    if InpEl('om-role-req-' + COpenMicRoles[I]) <> nil then
      LRoleObj['required'] := InpEl('om-role-req-' + COpenMicRoles[I]).checked
    else
      LRoleObj['required'] := False;
    LRolesArr.push(LRoleObj);
  end;
  Result['roles'] := LRolesArr;
end;

procedure TStudioOpenMicPanel.SubmitCreateOrSave;
var
  LPayload, LResp: TJSObject;
  LUrl: String;
begin
  if (not Assigned(FFetch)) or FBusy then Exit;
  FBusy := True;
  try
    LPayload := CollectFormPayload;
    if FActiveSessionId = '' then LUrl := '/api/studio/openmic/create'
    else LUrl := '/api/studio/openmic/update';
    LResp := await(TJSObject, FetchJson(LUrl, 'POST', TJSJSON.stringify(LPayload)));
    FActiveSessionId := JStr(LResp, 'session_id', FActiveSessionId);
    FActiveSession := LResp;
    SetDirtyBrief(False);
    if Assigned(FOnToast) then
      FOnToast('Open Mic session saved: ' + JStr(LResp, 'title', FActiveSessionId), False);
    LoadSessionsList(False);
    RenderStageControlBar;
    RenderGreenRoomAndMixer;
    RenderJamFeed;
    RenderPublishPanel;
  except
    on E: Exception do
      if Assigned(FOnToast) then FOnToast('Open Mic save failed: ' + E.Message, True);
  end;
  FBusy := False;
end;

procedure TStudioOpenMicPanel.ToggleMicSwitch;
var
  LBody, LResp: TJSObject;
  LWantOpen, LOverride: Boolean;
begin
  if (not Assigned(FFetch)) or (FActiveSessionId = '') or FBusy then Exit;
  FBusy := True;
  try
    LWantOpen := JStr(FActiveSession, 'stage_state', 'lobby') <> 'live_jam';
    LOverride := (InpEl('openmic-override-ready') <> nil) and InpEl('openmic-override-ready').checked;
    LBody := TJSObject.new;
    LBody['session_id'] := FActiveSessionId;
    LBody['open'] := LWantOpen;
    LBody['override_ready'] := LOverride;
    LResp := await(TJSObject, FetchJson('/api/studio/openmic/mic', 'POST', TJSJSON.stringify(LBody)));
    FActiveSession := LResp;
    RenderStageControlBar;
    RenderJamFeed;
    if Assigned(FOnToast) then
      FOnToast(IfThen(LWantOpen, 'OPEN MIC IS LIVE! Band may now jam.', 'Mic muted / stage paused.'), False);
  except
    on E: Exception do
      if Assigned(FOnToast) then FOnToast(E.Message, True);
  end;
  FBusy := False;
  RenderStageControlBar;
end;

procedure TStudioOpenMicPanel.PostOperatorNote;
var
  LInp: TJSHTMLInputElement;
  LMsg: String;
  LBody, LResp: TJSObject;
begin
  LInp := InpEl('openmic-note-input');
  if (LInp = nil) or (FActiveSessionId = '') or (not Assigned(FFetch)) then Exit;
  LMsg := Trim(LInp.value);
  if LMsg = '' then Exit;
  try
    LBody := TJSObject.new;
    LBody['session_id'] := FActiveSessionId;
    LBody['author'] := 'operator';
    LBody['author_type'] := 'operator';
    LBody['message'] := LMsg;
    LResp := await(TJSObject, FetchJson('/api/studio/openmic/note', 'POST', TJSJSON.stringify(LBody)));
    LInp.value := '';
    FActiveSession := LResp;
    RenderJamFeed;
  except
    on E: Exception do
      if Assigned(FOnToast) then FOnToast('Note failed: ' + E.Message, True);
  end;
end;

procedure TStudioOpenMicPanel.RunAudioAudit;
var
  LBody, LResp: TJSObject;
begin
  if (not Assigned(FFetch)) or (FActiveSessionId = '') or FBusy then Exit;
  FBusy := True;
  try
    LBody := TJSObject.new;
    LBody['session_id'] := FActiveSessionId;
    LBody['role_id'] := 'mix';
    LResp := await(TJSObject, FetchJson('/api/studio/openmic/audit', 'POST', TJSJSON.stringify(LBody)));
    FLastAudit := LResp;
    RenderAuditCard;
    if Assigned(FOnToast) then FOnToast('WAV & Cross-Part Audit complete.', False);
  except
    on E: Exception do
      if Assigned(FOnToast) then FOnToast('Audit failed: ' + E.Message, True);
  end;
  FBusy := False;
end;

procedure TStudioOpenMicPanel.SendMixUpdate(const ARoleId: String;
  const AGainDb, APan: Double; const AMuted, ASolo: Boolean;
  const ARevertTake: Integer);
var
  LBody, LResp: TJSObject;
begin
  if (not Assigned(FFetch)) or (FActiveSessionId = '') or FBusy then Exit;
  FBusy := True;
  try
    LBody := TJSObject.new;
    LBody['session_id'] := FActiveSessionId;
    LBody['role_id'] := ARoleId;
    LBody['gain_db'] := AGainDb;
    LBody['pan'] := APan;
    LBody['muted'] := AMuted;
    LBody['solo'] := ASolo;
    if ARevertTake > 0 then LBody['revert_to_take'] := ARevertTake;
    LResp := await(TJSObject, FetchJson('/api/studio/openmic/mix', 'POST', TJSJSON.stringify(LBody)));
    FActiveSession := LResp;
    Inc(FLastMixCacheBust);
    RenderGreenRoomAndMixer;
    RenderJamFeed;
  except
    on E: Exception do
      if Assigned(FOnToast) then FOnToast('Mix update failed: ' + E.Message, True);
  end;
  FBusy := False;
end;

procedure TStudioOpenMicPanel.PlayAudioUrl(const ARoleId: String;
  const ATake: Integer; const ALabel: String);
var
  LAud: TJSHTMLAudioElement;
  LUrl: String;
begin
  LAud := TJSHTMLAudioElement(El('openmic-audio-player'));
  if (LAud = nil) or (FActiveSessionId = '') then Exit;
  Inc(FLastMixCacheBust);
  LUrl := '/api/studio/openmic/audio?id=' + encodeURIComponent(FActiveSessionId) +
    '&role=' + encodeURIComponent(ARoleId) + '&take=' + IntToStr(ATake) +
    '&cb=' + IntToStr(FLastMixCacheBust);
  LAud.src := LUrl;
  LAud.play;
  if El('openmic-now-playing') <> nil then
    El('openmic-now-playing').textContent := 'Playing: ' + ALabel;
end;

procedure TStudioOpenMicPanel.SubmitFinalPublish;
var
  LBody, LResp: TJSObject;
begin
  if (not Assigned(FFetch)) or (FActiveSessionId = '') or FBusy then Exit;
  FBusy := True;
  RenderPublishPanel;
  try
    LBody := TJSObject.new;
    LBody['session_id'] := FActiveSessionId;
    if SelEl('openmic-publish-qual') <> nil then
      LBody['publish_quality'] := SelEl('openmic-publish-qual').value;
    if SelEl('openmic-master-preset') <> nil then
      LBody['master_preset'] := SelEl('openmic-master-preset').value;
    if InpEl('openmic-phys-strings') <> nil then
      LBody['physical_strings'] := InpEl('openmic-phys-strings').checked;
    if InpEl('openmic-phys-drums') <> nil then
      LBody['physical_drums'] := InpEl('openmic-phys-drums').checked;
    LResp := await(TJSObject, FetchJson('/api/studio/openmic/publish', 'POST', TJSJSON.stringify(LBody)));
    FActiveSession := LResp;
    FWatchedPublishRunning := True;
    if Assigned(FOnToast) then
      FOnToast('Final render started — tracking live per-stem progress below!', False);
    StartPoll(1500);
  except
    on E: Exception do
      if Assigned(FOnToast) then FOnToast('Final Publish failed: ' + E.Message, True);
  end;
  FBusy := False;
  RenderPublishPanel;
end;

end.
