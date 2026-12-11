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

  { Pythian Studio Open Mic — Multi-Agent Authoring Bench & Operator Stage Console.
    Operators define style/rules, attach 1:N reference audio/clips/styles, assign
    band roles & optional vocalist/lyric theme, verify Green Room readiness in
    Collab Mode, flip the physical OPEN MIC switch, audition/mix live agent takes,
    run WAV/pocket audits, and choose final render quality to Publish to Stage. }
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
    FLibEntries: TJSArray;
    FSavedClips: TJSArray;
    FSavedStyles: TJSArray;
    FPollTimer: NativeInt;
    FLastAudit: TJSObject;
    FLastMixCacheBust: Integer;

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
    function FetchJson(const AUrl, AMethod, ABody: String): TJSObject; async;

    procedure StopPoll;
    procedure StartPoll;
    procedure LoadReferenceCatalogs; async;
    procedure LoadSessionsList(const AAutoSelect: Boolean); async;
    procedure LoadSessionDetail(const ASessId: String; const ASyncForm: Boolean); async;

    procedure RenderSessionSelector;
    procedure RenderReferencePickers;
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
  COpenMicRoleLabels: array[0..7] of String = (
    'Bass', 'Harmony / Rhythm', 'Lead', 'Drums', 'Vocal / Lyrics', 'Aux 1', 'Aux 2', 'Producer / Critic'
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
  FLibEntries := TJSArray.new;
  FSavedClips := TJSArray.new;
  FSavedStyles := TJSArray.new;
  FPollTimer := 0;
  FLastAudit := nil;
  FLastMixCacheBust := 1;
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

procedure TStudioOpenMicPanel.StopPoll;
begin
  if FPollTimer <> 0 then
  begin
    window.clearInterval(FPollTimer);
    FPollTimer := 0;
  end;
end;

procedure TStudioOpenMicPanel.StartPoll;
begin
  StopPoll;
  FPollTimer := window.setInterval(procedure
  begin
    if FVisible and (not FBusy) then
    begin
      if FActiveSessionId <> '' then
        LoadSessionDetail(FActiveSessionId, False)
      else
        LoadSessionsList(False);
    end;
  end, 4000);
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
begin
  Listen(El('openmic-session-select'), 'change', procedure(AE: TJSEvent)
  var LId: String;
  begin
    if SelEl('openmic-session-select') = nil then Exit;
    LId := Trim(SelEl('openmic-session-select').value);
    if LId = '__new__' then
      ResetFormForNewSession
    else if LId <> '' then
      LoadSessionDetail(LId, True);
  end);

  Listen(El('btn-openmic-new'), 'click', procedure(AE: TJSEvent)
  begin
    ResetFormForNewSession;
  end);

  Listen(El('btn-openmic-refresh'), 'click', procedure(AE: TJSEvent)
  begin
    RefreshNow;
  end);

  Listen(El('btn-openmic-save'), 'click', procedure(AE: TJSEvent)
  begin
    SubmitCreateOrSave;
  end);

  Listen(El('btn-openmic-mic-switch'), 'click', procedure(AE: TJSEvent)
  begin
    ToggleMicSwitch;
  end);

  Listen(El('btn-openmic-play-mix'), 'click', procedure(AE: TJSEvent)
  begin
    if FActiveSessionId <> '' then
      PlayAudioUrl('mix', 0, 'Live Rehearsal Mix');
  end);

  Listen(El('btn-openmic-audit'), 'click', procedure(AE: TJSEvent)
  begin
    RunAudioAudit;
  end);

  Listen(El('btn-openmic-post-note'), 'click', procedure(AE: TJSEvent)
  begin
    PostOperatorNote;
  end);

  Listen(El('openmic-note-input'), 'keydown', procedure(AE: TJSEvent)
  begin
    if TJSKeyboardEvent(AE).key = 'Enter' then
    begin
      AE.preventDefault;
      PostOperatorNote;
    end;
  end);

  Listen(El('btn-openmic-publish'), 'click', procedure(AE: TJSEvent)
  begin
    SubmitFinalPublish;
  end);

  Listen(El('btn-openmic-open-stage'), 'click', procedure(AE: TJSEvent)
  var LJobId: String;
  begin
    LJobId := JStr(FActiveSession, 'published_job_id', '');
    if (LJobId <> '') and Assigned(FOnOpenJob) then
      FOnOpenJob(LJobId);
  end);

  Listen(El('openmic-vocal-mode'), 'change', procedure(AE: TJSEvent)
  var LMode: String;
      LWrap: TJSElement;
  begin
    LMode := 'off';
    if SelEl('openmic-vocal-mode') <> nil then
      LMode := SelEl('openmic-vocal-mode').value;
    LWrap := El('openmic-vocal-details');
    if LWrap <> nil then
    begin
      if LMode = 'off' then LWrap.setAttribute('hidden', 'hidden')
      else LWrap.removeAttribute('hidden');
    end;
  end);
end;

procedure TStudioOpenMicPanel.LoadReferenceCatalogs;
var
  LResp: TJSObject;
  LArr: TJSArray;
begin
  if not Assigned(FFetch) then Exit;
  try
    LResp := await(TJSObject, FetchJson('/api/studio/library', 'GET', ''));
    LArr := JArr(LResp, 'entries');
    if LArr <> nil then FLibEntries := LArr;
  except
  end;
  try
    LResp := await(TJSObject, FetchJson('/api/studio/saved-clips', 'GET', ''));
    LArr := JArr(LResp, 'clips');
    if LArr <> nil then FSavedClips := LArr;
  except
  end;
  try
    LResp := await(TJSObject, FetchJson('/api/studio/styles', 'GET', ''));
    LArr := JArr(LResp, 'styles');
    if LArr <> nil then FSavedStyles := LArr;
  except
  end;
  RenderReferencePickers;
end;

procedure TStudioOpenMicPanel.LoadSessionsList(const AAutoSelect: Boolean);
var
  LResp: TJSObject;
  LArr: TJSArray;
  LFirst: TJSObject;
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
begin
  if (not Assigned(FFetch)) or (ASessId = '') then Exit;
  try
    LResp := await(TJSObject, FetchJson('/api/studio/openmic/session?id=' +
      encodeURIComponent(ASessId), 'GET', ''));
    FActiveSessionId := JStr(LResp, 'session_id', ASessId);
    FActiveSession := LResp;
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
  LHtml: String;
  I: Integer;
  LS: TJSObject;
  LId, LTitle, LState: String;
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

procedure TStudioOpenMicPanel.RenderReferencePickers;
var
  LHost: TJSElement;
  LHtml, LId, LName, LColl: String;
  I: Integer;
  LItem: TJSObject;
  LSelAudio, LSelClips, LSelStyles: TJSArray;
  LRefs: TJSObject;

  function HasId(const AArr: TJSArray; const AId: String): Boolean;
  var K: Integer;
  begin
    Result := False;
    if AArr = nil then Exit;
    for K := 0 to AArr.length - 1 do
      if String(AArr[K]) = AId then Exit(True);
  end;

begin
  LHost := El('openmic-refs-picker');
  if LHost = nil then Exit;
  LRefs := JObj(FActiveSession, 'references');
  LSelAudio := JArr(LRefs, 'audio_entries');
  LSelClips := JArr(LRefs, 'clips');
  LSelStyles := JArr(LRefs, 'style_ids');

  LHtml := '<div class="openmic-ref-col"><h4>Saved Learned Styles (' + IntToStr(FSavedStyles.length) + ')</h4><div class="openmic-ref-list">';
  if FSavedStyles.length = 0 then
    LHtml := LHtml + '<span class="muted">No saved styles yet</span>'
  else
    for I := 0 to FSavedStyles.length - 1 do
    begin
      LItem := TJSObject(FSavedStyles[I]);
      LId := JStr(LItem, 'style_id', JStr(LItem, 'id', ''));
      LName := JStr(LItem, 'name', LId);
      LHtml := LHtml + '<label class="openmic-ref-chip"><input type="checkbox" class="om-ref-style" value="' +
        EscHtml(LId) + '"' + IfThen(HasId(LSelStyles, LId), ' checked', '') + '> <span>' +
        EscHtml(LName) + '</span></label>';
    end;
  LHtml := LHtml + '</div></div>';

  LHtml := LHtml + '<div class="openmic-ref-col"><h4>Reference Recordings (' + IntToStr(FLibEntries.length) + ')</h4><div class="openmic-ref-list">';
  if FLibEntries.length = 0 then
    LHtml := LHtml + '<span class="muted">No library audio yet</span>'
  else
    for I := 0 to Min(24, FLibEntries.length - 1) do
    begin
      LItem := TJSObject(FLibEntries[I]);
      LId := JStr(LItem, 'entry_id', '');
      LName := JStr(LItem, 'name', LId);
      LColl := JStr(LItem, 'collection', '');
      LHtml := LHtml + '<label class="openmic-ref-chip"><input type="checkbox" class="om-ref-audio" value="' +
        EscHtml(LId) + '"' + IfThen(HasId(LSelAudio, LId), ' checked', '') + '> <span>' +
        EscHtml(LName) + IfThen(LColl <> '', ' · ' + EscHtml(LColl), '') + '</span></label>';
    end;
  LHtml := LHtml + '</div></div>';

  LHtml := LHtml + '<div class="openmic-ref-col"><h4>Saved Clips (' + IntToStr(FSavedClips.length) + ')</h4><div class="openmic-ref-list">';
  if FSavedClips.length = 0 then
    LHtml := LHtml + '<span class="muted">No sliced clips yet</span>'
  else
    for I := 0 to Min(24, FSavedClips.length - 1) do
    begin
      LItem := TJSObject(FSavedClips[I]);
      LId := JStr(LItem, 'clip_id', '');
      LName := JStr(LItem, 'label', JStr(LItem, 'source_name', LId));
      LHtml := LHtml + '<label class="openmic-ref-chip"><input type="checkbox" class="om-ref-clip" value="' +
        EscHtml(LId) + '"' + IfThen(HasId(LSelClips, LId), ' checked', '') + '> <span>' +
        EscHtml(LName) + '</span></label>';
    end;
  LHtml := LHtml + '</div></div>';

  LHost.innerHTML := LHtml;
end;

procedure TStudioOpenMicPanel.ResetFormForNewSession;
var
  I: Integer;
begin
  FActiveSessionId := '';
  FActiveSession := nil;
  FLastAudit := nil;
  if InpEl('openmic-title') <> nil then InpEl('openmic-title').value := 'Desert Fuzz Open Mic Jam';
  if InpEl('openmic-key') <> nil then InpEl('openmic-key').value := 'F minor';
  if InpEl('openmic-bpm') <> nil then InpEl('openmic-bpm').value := '84';
  if InpEl('openmic-bars') <> nil then InpEl('openmic-bars').value := '16';
  if SelEl('openmic-rehearsal-qual') <> nil then SelEl('openmic-rehearsal-qual').value := 'draft';
  if TxtEl('openmic-style-prompt') <> nil then TxtEl('openmic-style-prompt').value := '';
  if TxtEl('openmic-rules') <> nil then TxtEl('openmic-rules').value :=
    'Lock Bass and Rhythm Guitar on the main unison riff'#10'Keep dynamic arc: solo riff intro -> full band slam -> half-time bridge -> big finale';
  if SelEl('openmic-vocal-mode') <> nil then SelEl('openmic-vocal-mode').value := 'off';
  if InpEl('openmic-vocal-writer') <> nil then InpEl('openmic-vocal-writer').value := '';
  if TxtEl('openmic-vocal-theme') <> nil then TxtEl('openmic-vocal-theme').value := '';
  if El('openmic-vocal-details') <> nil then El('openmic-vocal-details').setAttribute('hidden', 'hidden');

  for I := 0 to High(COpenMicRoles) do
  begin
    if InpEl('om-role-agent-' + COpenMicRoles[I]) <> nil then
    begin
      if COpenMicRoles[I] = 'bass' then InpEl('om-role-agent-bass').value := 'sol'
      else if (COpenMicRoles[I] = 'harmony') or (COpenMicRoles[I] = 'lead') or (COpenMicRoles[I] = 'drums') then
        InpEl('om-role-agent-' + COpenMicRoles[I]).value := 'antigravity'
      else
        InpEl('om-role-agent-' + COpenMicRoles[I]).value := 'off';
    end;
    if InpEl('om-role-req-' + COpenMicRoles[I]) <> nil then
      InpEl('om-role-req-' + COpenMicRoles[I]).checked := (I <= 3);
  end;

  RenderSessionSelector;
  RenderReferencePickers;
  RenderStageControlBar;
  RenderGreenRoomAndMixer;
  RenderAuditCard;
  RenderJamFeed;
  RenderPublishPanel;
end;

procedure TStudioOpenMicPanel.PopulateFormFromSession(const ASess: TJSObject);
var
  LTb, LRole: TJSObject;
  LRules, LRoles: TJSArray;
  LRuleTxt, LVMode, LRoleId: String;
  I: Integer;
begin
  if ASess = nil then Exit;
  LTb := JObj(ASess, 'timebase');
  if InpEl('openmic-title') <> nil then InpEl('openmic-title').value := JStr(ASess, 'title', '');
  if InpEl('openmic-key') <> nil then InpEl('openmic-key').value := JStr(ASess, 'key', 'E minor');
  if InpEl('openmic-bpm') <> nil then InpEl('openmic-bpm').value := IntToStr(Round(JNum(LTb, 'tempo_bpm', 96)));
  if InpEl('openmic-bars') <> nil then InpEl('openmic-bars').value := IntToStr(Round(JNum(LTb, 'total_bars', 16)));
  if SelEl('openmic-rehearsal-qual') <> nil then
    SelEl('openmic-rehearsal-qual').value := JStr(ASess, 'rehearsal_quality', 'draft');
  if TxtEl('openmic-style-prompt') <> nil then
    TxtEl('openmic-style-prompt').value := JStr(ASess, 'style_prompt', '');

  LRuleTxt := '';
  LRules := JArr(ASess, 'rules');
  if LRules <> nil then
    for I := 0 to LRules.length - 1 do
    begin
      if I > 0 then LRuleTxt := LRuleTxt + #10;
      LRuleTxt := LRuleTxt + String(LRules[I]);
    end;
  if TxtEl('openmic-rules') <> nil then TxtEl('openmic-rules').value := LRuleTxt;

  LVMode := JStr(ASess, 'vocal_mode', 'off');
  if SelEl('openmic-vocal-mode') <> nil then SelEl('openmic-vocal-mode').value := LVMode;
  if InpEl('openmic-vocal-writer') <> nil then
    InpEl('openmic-vocal-writer').value := JStr(ASess, 'vocal_writer_agent_id', '');
  if TxtEl('openmic-vocal-theme') <> nil then
    TxtEl('openmic-vocal-theme').value := JStr(ASess, 'vocal_theme_prompt', '');
  if El('openmic-vocal-details') <> nil then
  begin
    if LVMode = 'off' then El('openmic-vocal-details').setAttribute('hidden', 'hidden')
    else El('openmic-vocal-details').removeAttribute('hidden');
  end;

  LRoles := JArr(ASess, 'roles');
  if LRoles <> nil then
    for I := 0 to LRoles.length - 1 do
    begin
      LRole := TJSObject(LRoles[I]);
      LRoleId := JStr(LRole, 'role_id', '');
      if InpEl('om-role-agent-' + LRoleId) <> nil then
        InpEl('om-role-agent-' + LRoleId).value := JStr(LRole, 'assigned_agent_id', 'off');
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

  RenderReferencePickers;
end;

procedure TStudioOpenMicPanel.RenderStageControlBar;
var
  LState, LBadgeText, LBtnText, LDetail: String;
  LReady: TJSObject;
  LReqCnt, LReadyCnt: Integer;
  LAllReady, LCollabOn, LCanOpen, LIsLive: Boolean;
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
      LMeta.textContent := 'Configure your style, 1:N references, vocal options & band roles below, then click Create Session.';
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
  LAllReady := JBool(LReady, 'all_ready', False);
  LCollabOn := JBool(LReady, 'collab_mode_enabled', False);
  LCanOpen := JBool(LReady, 'can_open_mic', False);
  LIsLive := (LState = 'live_jam');

  if LSessPill <> nil then
    LSessPill.textContent := 'Session: ' + FActiveSessionId;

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
  LHtml, LRoleId, LLabel, LAssign, LInst, LSumm, LTakeOpts: String;
  LMuted, LSolo, LReady: Boolean;
  LGain, LPan: Double;
  LPlayBtns, LMuteBtns, LSoloBtns, LTakesSel: TJSNodeList;
begin
  { 1. Green Room Participant Pills }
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

  { 2. Live Multi-Agent Stem Mixer Strips }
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
      '    <span class="openmic-strip-vals">Gain ' + FloatToStr(Round(LGain * 10) / 10) + ' dB · Pan ' + FloatToStr(Round(LPan * 100) / 100) + '</span>' +
      '  </div>' +
      IfThen(LSumm <> '', '  <div class="openmic-strip-summary">' + EscHtml(LSumm) + '</div>', '') +
      '</div>';
  end;
  if LHtml = '' then
    LHtml := '<p class="muted">Assign at least one active musical role above to see mixer strips.</p>';
  LHost.innerHTML := LHtml;

  { Wire dynamic strip controls cleanly }
  LPlayBtns := LHost.querySelectorAll('.om-btn-play');
  for I := 0 to LPlayBtns.length - 1 do
    Listen(TJSElement(LPlayBtns[I]), 'click', procedure(AE: TJSEvent)
    var LRId: String;
    begin
      LRId := TJSElement(AE.currentTarget).getAttribute('data-role');
      PlayAudioUrl(LRId, 0, UpperCase(LRId) + ' Isolated Stem');
    end);

  LMuteBtns := LHost.querySelectorAll('.om-btn-mute');
  for I := 0 to LMuteBtns.length - 1 do
    Listen(TJSElement(LMuteBtns[I]), 'click', procedure(AE: TJSEvent)
    var LRId: String;
        LRObj: TJSObject;
        K: Integer;
        LRs: TJSArray;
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

  LSoloBtns := LHost.querySelectorAll('.om-btn-solo');
  for I := 0 to LSoloBtns.length - 1 do
    Listen(TJSElement(LSoloBtns[I]), 'click', procedure(AE: TJSEvent)
    var LRId: String;
        LRObj: TJSObject;
        K: Integer;
        LRs: TJSArray;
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

  LTakesSel := LHost.querySelectorAll('.om-sel-take');
  for I := 0 to LTakesSel.length - 1 do
    Listen(TJSElement(LTakesSel[I]), 'change', procedure(AE: TJSEvent)
    var LEl: TJSHTMLSelectElement;
        LRId: String;
        LTake, K: Integer;
        LRs: TJSArray;
        LRObj: TJSObject;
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
  if LCross = nil then
    LCross := JObj(FActiveSession, 'last_cross_part_audit');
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
  LReqBanner, LPubLink: TJSElement;
  LBtnPub: TJSHTMLButtonElement;
  LReqBy, LReqNote, LPubJob: String;
begin
  LReqBanner := El('openmic-publish-request-banner');
  LPubLink := El('btn-openmic-open-stage');
  LBtnPub := TJSHTMLButtonElement(El('btn-openmic-publish'));

  if LBtnPub <> nil then
    LBtnPub.disabled := FBusy or (FActiveSession = nil) or
      (not JBool(FActiveSession, 'has_rehearsal_mix', False));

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
    if LPubJob <> '' then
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
  LRulesArr, LRolesArr, LAudioArr, LClipArr, LStyleArr, LLines: TJSArray;
  LRefsObj, LRoleObj: TJSObject;
  LNodes: TJSNodeList;
  I: Integer;
  LRule, LAgent: String;
begin
  Result := TJSObject.new;
  if FActiveSessionId <> '' then Result['session_id'] := FActiveSessionId;
  if InpEl('openmic-title') <> nil then Result['title'] := Trim(InpEl('openmic-title').value);
  if InpEl('openmic-key') <> nil then Result['key'] := Trim(InpEl('openmic-key').value);
  if InpEl('openmic-bpm') <> nil then Result['tempo_bpm'] := StrToFloatDef(InpEl('openmic-bpm').value, 96.0);
  if InpEl('openmic-bars') <> nil then Result['total_bars'] := StrToIntDef(InpEl('openmic-bars').value, 16);
  if SelEl('openmic-rehearsal-qual') <> nil then Result['rehearsal_quality'] := SelEl('openmic-rehearsal-qual').value;
  if SelEl('openmic-publish-qual') <> nil then Result['publish_quality'] := SelEl('openmic-publish-qual').value;
  if SelEl('openmic-master-preset') <> nil then Result['master_preset'] := SelEl('openmic-master-preset').value;
  if InpEl('openmic-phys-strings') <> nil then Result['physical_strings'] := InpEl('openmic-phys-strings').checked;
  if InpEl('openmic-phys-drums') <> nil then Result['physical_drums'] := InpEl('openmic-phys-drums').checked;
  if TxtEl('openmic-style-prompt') <> nil then Result['style_prompt'] := Trim(TxtEl('openmic-style-prompt').value);
  if SelEl('openmic-vocal-mode') <> nil then Result['vocal_mode'] := SelEl('openmic-vocal-mode').value;
  if InpEl('openmic-vocal-writer') <> nil then Result['vocal_writer_agent_id'] := Trim(InpEl('openmic-vocal-writer').value);
  if TxtEl('openmic-vocal-theme') <> nil then Result['vocal_theme_prompt'] := Trim(TxtEl('openmic-vocal-theme').value);

  LRulesArr := TJSArray.new;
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

  LAudioArr := TJSArray.new;
  LNodes := document.querySelectorAll('.om-ref-audio:checked');
  for I := 0 to LNodes.length - 1 do
    LAudioArr.push(TJSHTMLInputElement(LNodes[I]).value);

  LClipArr := TJSArray.new;
  LNodes := document.querySelectorAll('.om-ref-clip:checked');
  for I := 0 to LNodes.length - 1 do
    LClipArr.push(TJSHTMLInputElement(LNodes[I]).value);

  LStyleArr := TJSArray.new;
  LNodes := document.querySelectorAll('.om-ref-style:checked');
  for I := 0 to LNodes.length - 1 do
    LStyleArr.push(TJSHTMLInputElement(LNodes[I]).value);

  LRefsObj := TJSObject.new;
  LRefsObj['audio_entries'] := LAudioArr;
  LRefsObj['clips'] := LClipArr;
  LRefsObj['style_ids'] := LStyleArr;
  Result['references'] := LRefsObj;

  LRolesArr := TJSArray.new;
  for I := 0 to High(COpenMicRoles) do
  begin
    LRoleObj := TJSObject.new;
    LRoleObj['role_id'] := COpenMicRoles[I];
    LAgent := 'off';
    if InpEl('om-role-agent-' + COpenMicRoles[I]) <> nil then
      LAgent := Trim(InpEl('om-role-agent-' + COpenMicRoles[I]).value);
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
  LJobId: String;
begin
  if (not Assigned(FFetch)) or (FActiveSessionId = '') or FBusy then Exit;
  FBusy := True;
  RenderPublishPanel;
  try
    if Assigned(FOnToast) then
      FOnToast('Rendering final high-resolution stems & 2-pass master for Stage...', False);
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
    LJobId := JStr(LResp, 'job_id', '');
    if Assigned(FOnToast) then
      FOnToast('Published to Stage! (' + LJobId + ' · ' +
        FloatToStr(JNum(LResp, 'integrated_lufs', -14)) + ' LUFS)', False);
    LoadSessionDetail(FActiveSessionId, False);
  except
    on E: Exception do
      if Assigned(FOnToast) then FOnToast('Final Publish failed: ' + E.Message, True);
  end;
  FBusy := False;
  RenderPublishPanel;
end;

end.
