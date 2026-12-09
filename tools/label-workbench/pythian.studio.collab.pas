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
unit pythian.studio.collab;

{$mode delphi}
{$H+}

interface

uses
  JS,
  Web,
  SysUtils;

type
  TCollabEventProc = reference to procedure(AE: TJSEvent);
  TCollabApiFetch = function(const AUrl, AMethod, ABody: String): TJSPromise of object;
  TCollabOpenJobProc = procedure(const AJobId: String) of object;
  TCollabToastProc = procedure(const AMsg: String; const AIsErr: Boolean) of object;

  { Studio Web UI Operator Control & Live Multi-Collaborator Review Center.
    Lets the human operator toggle Multi-Collaborator Mode ON/OFF, set any
    arbitrary lock-release timeout in minutes, choose gated operations, inspect
    live Producer <-> Collaborator locks & comments, post operator notes,
    approve/request changes, jump to Stage tracks, or force-release any lock. }
  TStudioCollabPanel = class
  private
    FFetch: TCollabApiFetch;
    FOnOpenJob: TCollabOpenJobProc;
    FOnToast: TCollabToastProc;
    FIsOpen: Boolean;
    FEnabled: Boolean;
    FTimeoutMin: Double;
    FPendingCount: Integer;
    FInReviewCount: Integer;
    FFilterState: String;
    FReviews: TJSArray;
    FPollTimer: NativeInt;
    FBusy: Boolean;

    function El(const AId: String): TJSElement;
    function InpEl(const AId: String): TJSHTMLInputElement;
    procedure Listen(const AEl: TJSElement; const AEvent: String; const AFn: TCollabEventProc);
    function JStr(const AObj: TJSObject; const AKey: String; const ADef: String = ''): String;
    function JNum(const AObj: TJSObject; const AKey: String; const ADef: Double = 0.0): Double;
    function JBool(const AObj: TJSObject; const AKey: String; const ADef: Boolean = False): Boolean;
    function JArr(const AObj: TJSObject; const AKey: String): TJSArray;
    function JObj(const AObj: TJSObject; const AKey: String): TJSObject;

    procedure SetStatusNote(const AText: String; const AIsErr: Boolean = False);
    procedure UpdateHeaderPill;
    procedure SyncPolicyControls(const AStatus: TJSObject);
    function FormatCountdown(const ARemainingMs: Double): String;
    function FormatTimeoutLabel(const AMin: Double): String;
    procedure RenderFilterTabs;
    procedure RenderReviewsList;

    procedure SubmitComment(const AReviewId, ABody: String); async;
    procedure SubmitCloseReview(const AReviewId, AVerdict, ASummary: String); async;
    procedure SubmitForceRelease(const AReviewId: String); async;
    procedure SavePolicy; async;
    procedure LoadFullState(const ASyncControls: Boolean); async;
    procedure StopPollTimer;
    procedure StartPollTimer;
  public
    constructor Create(const AFetch: TCollabApiFetch;
      const AOnOpenJob: TCollabOpenJobProc;
      const AOnToast: TCollabToastProc);
    procedure BindEvents;
    procedure OpenModal;
    procedure CloseModal;
    procedure RefreshStatusBadge; async;
    property IsOpen: Boolean read FIsOpen;
  end;

implementation

uses
  Math,
  StrUtils;

constructor TStudioCollabPanel.Create(const AFetch: TCollabApiFetch;
  const AOnOpenJob: TCollabOpenJobProc;
  const AOnToast: TCollabToastProc);
begin
  inherited Create;
  FFetch := AFetch;
  FOnOpenJob := AOnOpenJob;
  FOnToast := AOnToast;
  FIsOpen := False;
  FEnabled := False;
  FTimeoutMin := 15.0;
  FPendingCount := 0;
  FInReviewCount := 0;
  FFilterState := 'all';
  FReviews := TJSArray.new;
  FPollTimer := 0;
  FBusy := False;
end;

function TStudioCollabPanel.El(const AId: String): TJSElement;
begin
  Result := document.getElementById(AId);
end;

function TStudioCollabPanel.InpEl(const AId: String): TJSHTMLInputElement;
var
  LE: TJSElement;
begin
  LE := El(AId);
  if LE <> nil then Result := TJSHTMLInputElement(LE) else Result := nil;
end;

procedure TStudioCollabPanel.Listen(const AEl: TJSElement; const AEvent: String; const AFn: TCollabEventProc);
begin
  if AEl <> nil then
    AEl.addEventListener(AEvent, AFn);
end;

function TStudioCollabPanel.JStr(const AObj: TJSObject; const AKey, ADef: String): String;
var
  V: JSValue;
begin
  if AObj = nil then Exit(ADef);
  V := AObj[AKey];
  if isString(V) then Exit(String(V));
  if isNumber(V) then Exit(FloatToStr(Double(V)));
  Result := ADef;
end;

function TStudioCollabPanel.JNum(const AObj: TJSObject; const AKey: String; const ADef: Double): Double;
var
  V: JSValue;
begin
  if AObj = nil then Exit(ADef);
  V := AObj[AKey];
  if isNumber(V) then Exit(Double(V));
  Result := ADef;
end;

function TStudioCollabPanel.JBool(const AObj: TJSObject; const AKey: String; const ADef: Boolean): Boolean;
var
  V: JSValue;
begin
  if AObj = nil then Exit(ADef);
  V := AObj[AKey];
  if isBoolean(V) then Exit(Boolean(V));
  Result := ADef;
end;

function TStudioCollabPanel.JArr(const AObj: TJSObject; const AKey: String): TJSArray;
var
  V: JSValue;
begin
  if AObj = nil then Exit(nil);
  V := AObj[AKey];
  if isArray(V) then Exit(TJSArray(V));
  Result := nil;
end;

function TStudioCollabPanel.JObj(const AObj: TJSObject; const AKey: String): TJSObject;
var
  V: JSValue;
begin
  if AObj = nil then Exit(nil);
  V := AObj[AKey];
  if isObject(V) and (not isArray(V)) then Exit(TJSObject(V));
  Result := nil;
end;

procedure TStudioCollabPanel.SetStatusNote(const AText: String; const AIsErr: Boolean);
var
  LE: TJSElement;
begin
  LE := El('collab-status-note');
  if LE = nil then Exit;
  LE.textContent := AText;
  if AIsErr then LE.classList.add('is-error') else LE.classList.remove('is-error');
end;

function TStudioCollabPanel.FormatTimeoutLabel(const AMin: Double): String;
begin
  if AMin < 1.0 then
    Result := IntToStr(Max(1, Round(AMin * 60.0))) + 's'
  else if Abs(AMin - Round(AMin)) < 0.01 then
    Result := IntToStr(Round(AMin)) + 'm'
  else
    Result := FormatFloat('0.##', AMin) + 'm';
end;

function TStudioCollabPanel.FormatCountdown(const ARemainingMs: Double): String;
var
  LSec, LM, LS: Integer;
begin
  LSec := Max(0, Trunc(ARemainingMs / 1000.0));
  LM := LSec div 60;
  LS := LSec mod 60;
  if LM >= 60 then
    Result := IntToStr(LM div 60) + 'h ' + IntToStr(LM mod 60) + 'm left'
  else if LM > 0 then
    Result := IntToStr(LM) + 'm ' + Format('%.2d', [LS]) + 's left'
  else
    Result := IntToStr(LS) + 's left';
end;

procedure TStudioCollabPanel.UpdateHeaderPill;
var
  LBtn, LLabel, LBadge: TJSElement;
  LActive: Integer;
begin
  LBtn := El('btn-open-collab-modal');
  LLabel := El('collab-pill-label');
  LBadge := El('collab-pill-badge');
  LActive := FPendingCount + FInReviewCount;
  if LBtn <> nil then
  begin
    if FEnabled then LBtn.classList.add('collab-on') else LBtn.classList.remove('collab-on');
    LBtn.setAttribute('aria-pressed', IfThen(FEnabled, 'true', 'false'));
  end;
  if LLabel <> nil then
  begin
    if FEnabled then
      LLabel.textContent := 'Collab ON · ' + FormatTimeoutLabel(FTimeoutMin)
    else
      LLabel.textContent := 'Collab';
  end;
  if LBadge <> nil then
  begin
    if LActive > 0 then
    begin
      LBadge.textContent := IntToStr(LActive);
      LBadge.removeAttribute('hidden');
    end
    else
      LBadge.setAttribute('hidden', 'hidden');
  end;
end;

procedure TStudioCollabPanel.SyncPolicyControls(const AStatus: TJSObject);
var
  LChk: TJSHTMLInputElement;
  LGated: TJSArray;
  LBoxes: TJSNodeList;
  I, J: Integer;
  LOp: String;
  LChecked, LStar: Boolean;
begin
  if AStatus = nil then Exit;
  FEnabled := JBool(AStatus, 'enabled', False);
  FTimeoutMin := JNum(AStatus, 'timeout_minutes', 15.0);
  FPendingCount := Trunc(JNum(AStatus, 'pending_review_count', 0));
  FInReviewCount := Trunc(JNum(AStatus, 'in_review_count', 0));
  UpdateHeaderPill;

  LChk := InpEl('collab-enabled-toggle');
  if LChk <> nil then LChk.checked := FEnabled;
  LChk := InpEl('collab-timeout-input');
  if LChk <> nil then LChk.value := FormatFloat('0.##', FTimeoutMin);
  LChk := InpEl('collab-self-review-toggle');
  if LChk <> nil then LChk.checked := JBool(AStatus, 'allow_self_review', False);

  LGated := JArr(AStatus, 'gated_operations');
  if (LGated = nil) and (JObj(AStatus, 'config') <> nil) then
    LGated := JArr(JObj(AStatus, 'config'), 'gated_operations');
  LStar := False;
  if LGated <> nil then
    for I := 0 to LGated.Length - 1 do
      if String(LGated[I]) = '*' then LStar := True;

  LBoxes := document.querySelectorAll('#collab-modal input[data-collab-op]');
  for I := 0 to LBoxes.Length - 1 do
  begin
    LChk := TJSHTMLInputElement(LBoxes[I]);
    LOp := LowerCase(Trim(LChk.getAttribute('data-collab-op')));
    LChecked := LStar;
    if (not LChecked) and (LGated <> nil) then
      for J := 0 to LGated.Length - 1 do
        if LowerCase(Trim(String(LGated[J]))) = LOp then
        begin
          LChecked := True;
          Break;
        end;
    LChk.checked := LChecked;
  end;

  if El('collab-summary-pill') <> nil then
  begin
    if FEnabled then
      El('collab-summary-pill').textContent := 'ACTIVE · Lock timeout ' + FormatTimeoutLabel(FTimeoutMin) +
        ' · ' + IntToStr(FPendingCount) + ' pending, ' + IntToStr(FInReviewCount) + ' in review'
    else
      El('collab-summary-pill').textContent := 'OFF · Agents run autonomously without review locks';
    if FEnabled then El('collab-summary-pill').classList.add('is-active')
    else El('collab-summary-pill').classList.remove('is-active');
  end;
end;

procedure TStudioCollabPanel.RenderFilterTabs;
var
  LBtns: TJSNodeList;
  LB: TJSElement;
  I: Integer;
begin
  LBtns := document.querySelectorAll('#collab-modal button[data-collab-filter]');
  for I := 0 to LBtns.Length - 1 do
  begin
    LB := TJSElement(LBtns[I]);
    if LB.getAttribute('data-collab-filter') = FFilterState then
      LB.classList.add('active')
    else
      LB.classList.remove('active');
  end;
end;

procedure TStudioCollabPanel.RenderReviewsList;
var
  LHost, LCard, LHead, LTitleWrap, LTitleEl, LStateEl, LMeta, LSumRow, LThread, LNoteRow, LActRow: TJSElement;
  LBtn, LChip, LCmtEl, LCmtHead, LCmtBody: TJSElement;
  LInp: TJSHTMLInputElement;
  I, C, K, LShown, LBatchCap: Integer;
  LR, LSum, LCmt: TJSObject;
  LCmts, LJobIds: TJSArray;
  LRevId, LState, LOp, LTitle, LProd, LRevAgent, LVerdict, LCloseSum, LJobId, LBatchJob, LAnchor, LPart: String;
  LRemMs: Double;
  LIsActive: Boolean;
  procedure BindOpenJob(const AButton: TJSElement; const AJob: String);
  begin
    Listen(AButton, 'click', procedure(AE: TJSEvent)
    begin
      CloseModal;
      if Assigned(FOnOpenJob) then FOnOpenJob(AJob);
    end);
  end;
  procedure BindPostComment(const AButton: TJSElement; const AInput: TJSHTMLInputElement; const ARid: String);
  begin
    Listen(AButton, 'click', procedure(AE: TJSEvent)
    var LMsg: String;
    begin
      LMsg := Trim(AInput.value);
      if LMsg = '' then Exit;
      AInput.value := '';
      SubmitComment(ARid, LMsg);
    end);
  end;
  procedure BindClose(const AButton: TJSElement; const AInput: TJSHTMLInputElement;
    const ARid, AVerdict, ADefSum: String);
  begin
    Listen(AButton, 'click', procedure(AE: TJSEvent)
    var LS: String;
    begin
      LS := Trim(AInput.value);
      if LS = '' then LS := ADefSum;
      SubmitCloseReview(ARid, AVerdict, LS);
    end);
  end;
  procedure BindRelease(const AButton: TJSElement; const ARid: String);
  begin
    Listen(AButton, 'click', procedure(AE: TJSEvent)
    begin
      SubmitForceRelease(ARid);
    end);
  end;
begin
  LHost := El('collab-reviews-list');
  if LHost = nil then Exit;
  LHost.textContent := '';
  LShown := 0;

  if FReviews <> nil then
    for I := 0 to FReviews.Length - 1 do
    begin
      if not isObject(FReviews[I]) then Continue;
      LR := TJSObject(FReviews[I]);
      LState := JStr(LR, 'state', '');
      if (FFilterState = 'active') and (LState <> 'pending_review') and (LState <> 'in_review') then Continue;
      if (FFilterState = 'closed') and (LState <> 'closed') then Continue;
      if (FFilterState = 'timed_out') and (LState <> 'timed_out') and
         (LState <> 'force_released') and (LState <> 'withdrawn') then Continue;

      Inc(LShown);
      LRevId := JStr(LR, 'review_id', '');
      LOp := JStr(LR, 'operation', 'generate');
      LTitle := JStr(LR, 'title', LRevId);
      LProd := JStr(LR, 'producer_agent_id', 'producer');
      LRevAgent := JStr(LR, 'reviewer_agent_id', JStr(LR, 'claimed_by', ''));
      LVerdict := JStr(LR, 'verdict', '');
      LCloseSum := JStr(LR, 'closing_summary', '');
      if (LCloseSum = '') and (JObj(LR, 'review') <> nil) then
      begin
        LCloseSum := JStr(JObj(LR, 'review'), 'closing_summary', '');
        if LVerdict = '' then LVerdict := JStr(JObj(LR, 'review'), 'verdict', '');
        if LRevAgent = '' then LRevAgent := JStr(JObj(LR, 'review'), 'reviewed_by', '');
      end;
      LRemMs := JNum(LR, 'remaining_ms', 0);
      LIsActive := (LState = 'pending_review') or (LState = 'in_review');

      LCard := document.createElement('div');
      LCard.className := 'collab-review-card state-' + LState;

      LHead := document.createElement('div');
      LHead.className := 'collab-review-head';
      LTitleWrap := document.createElement('div');
      LTitleWrap.className := 'collab-review-title-wrap';
      LTitleEl := document.createElement('strong');
      LTitleEl.textContent := LTitle;
      LTitleWrap.appendChild(LTitleEl);

      LChip := document.createElement('span');
      LChip.className := 'collab-op-chip';
      LChip.textContent := LOp;
      LTitleWrap.appendChild(LChip);
      LHead.appendChild(LTitleWrap);

      LStateEl := document.createElement('span');
      LStateEl.className := 'collab-state-pill state-' + LState;
      if LState = 'pending_review' then
        LStateEl.textContent := 'Pending · ' + FormatCountdown(LRemMs)
      else if LState = 'in_review' then
        LStateEl.textContent := 'In Review · ' + FormatCountdown(LRemMs)
      else if LState = 'closed' then
        LStateEl.textContent := 'Closed · ' + IfThen(LVerdict <> '', LVerdict, 'reviewed')
      else if LState = 'timed_out' then
        LStateEl.textContent := 'Timed Out (Auto-Released)'
      else if LState = 'withdrawn' then
        LStateEl.textContent := 'Withdrawn'
      else
        LStateEl.textContent := 'Force Released';
      LHead.appendChild(LStateEl);
      LCard.appendChild(LHead);

      LMeta := document.createElement('div');
      LMeta.className := 'collab-review-meta muted';
      LMeta.textContent := 'Producer: ' + LProd +
        IfThen(LRevAgent <> '', '  →  Reviewer: ' + LRevAgent, '  →  Awaiting collaborator pull') +
        '  ·  ID: ' + LRevId;
      LCard.appendChild(LMeta);

      LSum := JObj(LR, 'artifact_summary');
      LJobId := '';
      LJobIds := nil;
      if LSum <> nil then
      begin
        LJobId := JStr(LSum, 'job_id', '');
        LJobIds := JArr(LSum, 'job_ids');
      end;
      if (LJobIds <> nil) and (LJobIds.Length > 1) then
      begin
        LSumRow := document.createElement('div');
        LSumRow.className := 'collab-summary-row';
        LChip := document.createElement('span');
        LChip.className := 'collab-meta-chip';
        LChip.textContent := 'Batch: ' + IntToStr(LJobIds.Length) + ' tracks';
        LSumRow.appendChild(LChip);
        LBatchCap := Min(6, LJobIds.Length);
        for K := 0 to LBatchCap - 1 do
        begin
          if not isString(LJobIds[K]) then Continue;
          LBatchJob := Trim(String(LJobIds[K]));
          if LBatchJob = '' then Continue;
          LBtn := document.createElement('button');
          LBtn.setAttribute('type', 'button');
          LBtn.setAttribute('title', LBatchJob);
          LBtn.className := 'mini-btn';
          if K = 0 then
            LBtn.textContent := 'Open in Stage (#1)'
          else
            LBtn.textContent := 'Open #' + IntToStr(K + 1);
          BindOpenJob(LBtn, LBatchJob);
          LSumRow.appendChild(LBtn);
        end;
        if LJobIds.Length > LBatchCap then
        begin
          LChip := document.createElement('span');
          LChip.className := 'collab-meta-chip';
          LChip.textContent := '+' + IntToStr(LJobIds.Length - LBatchCap) + ' more';
          LSumRow.appendChild(LChip);
        end;
        LCard.appendChild(LSumRow);
      end
      else
      begin
        if (LJobId = '') and (LJobIds <> nil) and (LJobIds.Length = 1) and isString(LJobIds[0]) then
          LJobId := Trim(String(LJobIds[0]));
        if LJobId <> '' then
        begin
          LSumRow := document.createElement('div');
          LSumRow.className := 'collab-summary-row';
          LChip := document.createElement('span');
          LChip.className := 'collab-meta-chip';
          LChip.textContent := 'Track: ' + LJobId;
          LSumRow.appendChild(LChip);
          LBtn := document.createElement('button');
          LBtn.setAttribute('type', 'button');
          LBtn.className := 'mini-btn';
          LBtn.textContent := 'Open in Stage';
          BindOpenJob(LBtn, LJobId);
          LSumRow.appendChild(LBtn);
          LCard.appendChild(LSumRow);
        end;
      end;

      if LCloseSum <> '' then
      begin
        LCmtEl := document.createElement('div');
        LCmtEl.className := 'collab-close-summary';
        LCmtEl.textContent := 'Closing summary: ' + LCloseSum;
        LCard.appendChild(LCmtEl);
      end;

      LCmts := JArr(LR, 'comments');
      if (LCmts = nil) and (JObj(LR, 'review') <> nil) then
        LCmts := JArr(JObj(LR, 'review'), 'comments');
      if (LCmts <> nil) and (LCmts.Length > 0) then
      begin
        LThread := document.createElement('div');
        LThread.className := 'collab-comments-thread';
        for C := 0 to LCmts.Length - 1 do
        begin
          if not isObject(LCmts[C]) then Continue;
          LCmt := TJSObject(LCmts[C]);
          LCmtEl := document.createElement('div');
          LCmtEl.className := 'collab-comment-item sev-' + JStr(LCmt, 'severity', 'info');
          LCmtHead := document.createElement('div');
          LCmtHead.className := 'collab-comment-head';
          LPart := JStr(LCmt, 'part', '');
          LAnchor := '';
          if LPart <> '' then LAnchor := ' [' + LPart + ']';
          if JNum(LCmt, 'bar_start', -1) >= 0 then
            LAnchor := LAnchor + ' Bars ' + IntToStr(Trunc(JNum(LCmt, 'bar_start', 0)) + 1) +
              '–' + IntToStr(Trunc(JNum(LCmt, 'bar_end', JNum(LCmt, 'bar_start', 0))) + 1);
          LCmtHead.textContent := JStr(LCmt, 'author_agent_id', JStr(LCmt, 'agent_id', 'agent')) + ' (' + JStr(LCmt, 'role', 'collaborator') +
            ' · ' + JStr(LCmt, 'severity', 'info') + ')' + LAnchor;
          LCmtBody := document.createElement('div');
          LCmtBody.className := 'collab-comment-body';
          LCmtBody.textContent := JStr(LCmt, 'body', '');
          LCmtEl.appendChild(LCmtHead);
          LCmtEl.appendChild(LCmtBody);
          LThread.appendChild(LCmtEl);
        end;
        LCard.appendChild(LThread);
      end;

      if LIsActive then
      begin
        LNoteRow := document.createElement('div');
        LNoteRow.className := 'collab-operator-row';
        LInp := TJSHTMLInputElement(document.createElement('input'));
        LInp.setAttribute('type', 'text');
        LInp.className := 'collab-note-input';
        LInp.placeholder := 'Add operator note or closing feedback…';
        LNoteRow.appendChild(LInp);

        LBtn := document.createElement('button');
        LBtn.setAttribute('type', 'button');
        LBtn.className := 'mini-btn';
        LBtn.textContent := 'Post Note';
        BindPostComment(LBtn, LInp, LRevId);
        LNoteRow.appendChild(LBtn);
        LCard.appendChild(LNoteRow);

        LActRow := document.createElement('div');
        LActRow.className := 'collab-actions-row';

        LBtn := document.createElement('button');
        LBtn.setAttribute('type', 'button');
        LBtn.className := 'btn btn-sm btn-primary';
        LBtn.textContent := 'Approve & Unlock';
        BindClose(LBtn, LInp, LRevId, 'approved', 'Approved by operator via Studio UI');
        LActRow.appendChild(LBtn);

        LBtn := document.createElement('button');
        LBtn.setAttribute('type', 'button');
        LBtn.className := 'btn btn-sm';
        LBtn.textContent := 'Request Changes';
        BindClose(LBtn, LInp, LRevId, 'changes_requested', 'Operator requested changes via Studio UI');
        LActRow.appendChild(LBtn);

        LBtn := document.createElement('button');
        LBtn.setAttribute('type', 'button');
        LBtn.className := 'btn btn-sm btn-danger';
        LBtn.textContent := 'Force-Release Lock';
        BindRelease(LBtn, LRevId);
        LActRow.appendChild(LBtn);

        LCard.appendChild(LActRow);
      end;

      LHost.appendChild(LCard);
    end;

  if LShown = 0 then
  begin
    LCard := document.createElement('div');
    LCard.className := 'collab-empty-state muted';
    if FEnabled then
      LCard.textContent := 'No collaboration reviews in this view yet. When a Producer MCP agent creates a gated output, its locked review gate will appear here live.'
    else
      LCard.textContent := 'Multi-Collaborator Mode is currently OFF. Enable it above and set a timeout in minutes when you want Producer & Collaborator MCP agents to review and unlock each other''s work.';
    LHost.appendChild(LCard);
  end;
end;

procedure TStudioCollabPanel.RefreshStatusBadge;
var
  LResp: TJSResponse;
  LObj: TJSObject;
begin
  if not Assigned(FFetch) then Exit;
  try
    LResp := await(TJSResponse, FFetch('/api/studio/collab/status', 'GET', ''));
    if not LResp.ok then Exit;
    LObj := TJSObject(await(JSValue, LResp.json));
    FEnabled := JBool(LObj, 'enabled', False);
    FTimeoutMin := JNum(LObj, 'timeout_minutes', 15.0);
    FPendingCount := Trunc(JNum(LObj, 'pending_review_count', 0));
    FInReviewCount := Trunc(JNum(LObj, 'in_review_count', 0));
    UpdateHeaderPill;
  except
  end;
end;

procedure TStudioCollabPanel.LoadFullState(const ASyncControls: Boolean);
var
  LResp1, LResp2: TJSResponse;
  LStatus, LList: TJSObject;
begin
  if not Assigned(FFetch) then Exit;
  try
    LResp1 := await(TJSResponse, FFetch('/api/studio/collab/status', 'GET', ''));
    if LResp1.ok then
    begin
      LStatus := TJSObject(await(JSValue, LResp1.json));
      if ASyncControls then
        SyncPolicyControls(LStatus)
      else
      begin
        FEnabled := JBool(LStatus, 'enabled', False);
        FTimeoutMin := JNum(LStatus, 'timeout_minutes', 15.0);
        FPendingCount := Trunc(JNum(LStatus, 'pending_review_count', 0));
        FInReviewCount := Trunc(JNum(LStatus, 'in_review_count', 0));
        UpdateHeaderPill;
      end;
    end;
    LResp2 := await(TJSResponse, FFetch('/api/studio/collab/reviews?state=all&limit=40', 'GET', ''));
    if LResp2.ok then
    begin
      LList := TJSObject(await(JSValue, LResp2.json));
      FReviews := JArr(LList, 'reviews');
      if FReviews = nil then FReviews := TJSArray.new;
      RenderReviewsList;
    end;
  except
    on E: Exception do
      SetStatusNote('Could not refresh collaborator state: ' + E.Message, True);
  end;
end;

procedure TStudioCollabPanel.SavePolicy;
var
  LBody: TJSObject;
  LOps: TJSArray;
  LBoxes: TJSNodeList;
  LChk: TJSHTMLInputElement;
  LTimeout: Double;
  LEnabled, LSelf: Boolean;
  I: Integer;
  LResp: TJSResponse;
  LOut: TJSObject;
begin
  if FBusy or (not Assigned(FFetch)) then Exit;
  LEnabled := (InpEl('collab-enabled-toggle') <> nil) and InpEl('collab-enabled-toggle').checked;
  LSelf := (InpEl('collab-self-review-toggle') <> nil) and InpEl('collab-self-review-toggle').checked;
  LTimeout := 15.0;
  if InpEl('collab-timeout-input') <> nil then
    LTimeout := StrToFloatDef(Trim(InpEl('collab-timeout-input').value), 15.0);
  if (LTimeout < 0.01) or (LTimeout > 10080.0) then
  begin
    SetStatusNote('Timeout must be between 0.01 and 10080 minutes.', True);
    Exit;
  end;

  LOps := TJSArray.new;
  LBoxes := document.querySelectorAll('#collab-modal input[data-collab-op]');
  for I := 0 to LBoxes.Length - 1 do
  begin
    LChk := TJSHTMLInputElement(LBoxes[I]);
    if LChk.checked then LOps.push(LChk.getAttribute('data-collab-op'));
  end;

  LBody := TJSObject.new;
  LBody['enabled'] := LEnabled;
  LBody['timeout_minutes'] := LTimeout;
  LBody['allow_self_review'] := LSelf;
  LBody['gated_operations'] := LOps;
  LBody['updated_by'] := 'operator-ui';

  FBusy := True;
  SetStatusNote('Saving Multi-Collaborator policy…');
  try
    LResp := await(TJSResponse, FFetch('/api/studio/collab/config', 'POST', TJSJSON.stringify(LBody)));
    if not LResp.ok then
    begin
      SetStatusNote('Save rejected (HTTP ' + IntToStr(LResp.status) + ').', True);
      FBusy := False;
      Exit;
    end;
    LOut := TJSObject(await(JSValue, LResp.json));
    SyncPolicyControls(LOut);
    SetStatusNote(IfThen(FEnabled,
      'Collaborator Mode enabled — locks auto-release after ' + FormatTimeoutLabel(FTimeoutMin) + '.',
      'Collaborator Mode disabled — MCP agents run freely without review locks.'));
    if Assigned(FOnToast) then
      FOnToast(IfThen(FEnabled, 'Collaborator Mode ON (' + FormatTimeoutLabel(FTimeoutMin) + ' timeout)', 'Collaborator Mode OFF'), False);
  except
    on E: Exception do
      SetStatusNote('Save error: ' + E.Message, True);
  end;
  FBusy := False;
  LoadFullState(False);
end;

procedure TStudioCollabPanel.SubmitComment(const AReviewId, ABody: String);
var
  LReq: TJSObject;
  LResp: TJSResponse;
begin
  if not Assigned(FFetch) then Exit;
  LReq := TJSObject.new;
  LReq['review_id'] := AReviewId;
  LReq['agent_id'] := 'operator-ui';
  LReq['role'] := 'operator';
  LReq['severity'] := 'suggestion';
  LReq['body'] := ABody;
  try
    LResp := await(TJSResponse, FFetch('/api/studio/collab/comment', 'POST', TJSJSON.stringify(LReq)));
    if LResp.ok then
    begin
      if Assigned(FOnToast) then FOnToast('Operator comment added to review.', False);
      LoadFullState(False);
    end
    else
      SetStatusNote('Could not post comment (HTTP ' + IntToStr(LResp.status) + ').', True);
  except
    on E: Exception do SetStatusNote('Comment error: ' + E.Message, True);
  end;
end;

procedure TStudioCollabPanel.SubmitCloseReview(const AReviewId, AVerdict, ASummary: String);
var
  LReq: TJSObject;
  LResp: TJSResponse;
begin
  if not Assigned(FFetch) then Exit;
  LReq := TJSObject.new;
  LReq['review_id'] := AReviewId;
  LReq['agent_id'] := 'operator-ui';
  LReq['role'] := 'operator';
  LReq['verdict'] := AVerdict;
  LReq['summary'] := ASummary;
  try
    LResp := await(TJSResponse, FFetch('/api/studio/collab/close', 'POST', TJSJSON.stringify(LReq)));
    if LResp.ok then
    begin
      if Assigned(FOnToast) then FOnToast('Review closed (' + AVerdict + ') & lock released.', False);
      LoadFullState(False);
    end
    else
      SetStatusNote('Close failed (HTTP ' + IntToStr(LResp.status) + ').', True);
  except
    on E: Exception do SetStatusNote('Close error: ' + E.Message, True);
  end;
end;

procedure TStudioCollabPanel.SubmitForceRelease(const AReviewId: String);
var
  LReq: TJSObject;
  LResp: TJSResponse;
begin
  if not Assigned(FFetch) then Exit;
  LReq := TJSObject.new;
  LReq['review_id'] := AReviewId;
  LReq['action'] := 'force_release';
  LReq['agent_id'] := 'operator-ui';
  LReq['reason'] := 'Force-released by human operator in Studio UI';
  try
    LResp := await(TJSResponse, FFetch('/api/studio/collab/release', 'POST', TJSJSON.stringify(LReq)));
    if LResp.ok then
    begin
      if Assigned(FOnToast) then FOnToast('Lock force-released for Producer agent.', False);
      LoadFullState(False);
    end
    else
      SetStatusNote('Force-release failed (HTTP ' + IntToStr(LResp.status) + ').', True);
  except
    on E: Exception do SetStatusNote('Release error: ' + E.Message, True);
  end;
end;

procedure TStudioCollabPanel.StopPollTimer;
begin
  if FPollTimer <> 0 then
  begin
    window.clearInterval(FPollTimer);
    FPollTimer := 0;
  end;
end;

procedure TStudioCollabPanel.StartPollTimer;
begin
  StopPollTimer;
  FPollTimer := window.setInterval(procedure
  begin
    if FIsOpen then LoadFullState(False);
  end, 3500);
end;

procedure TStudioCollabPanel.OpenModal;
var
  LM: TJSElement;
begin
  LM := El('collab-modal');
  if LM = nil then Exit;
  FIsOpen := True;
  LM.removeAttribute('hidden');
  SetStatusNote('Loading Multi-Collaborator Mode policy and active locks…');
  LoadFullState(True);
  StartPollTimer;
end;

procedure TStudioCollabPanel.CloseModal;
var
  LM: TJSElement;
begin
  FIsOpen := False;
  StopPollTimer;
  LM := El('collab-modal');
  if LM <> nil then LM.setAttribute('hidden', 'hidden');
end;

procedure TStudioCollabPanel.BindEvents;
var
  LChips, LFilters: TJSNodeList;
  I: Integer;
  procedure BindChip(const AEl: TJSElement);
  begin
    Listen(AEl, 'click', procedure(AE: TJSEvent)
    var LVal: String;
    begin
      LVal := AEl.getAttribute('data-collab-timeout');
      if (InpEl('collab-timeout-input') <> nil) and (LVal <> '') then
        InpEl('collab-timeout-input').value := LVal;
    end);
  end;
  procedure BindFilter(const AEl: TJSElement);
  begin
    Listen(AEl, 'click', procedure(AE: TJSEvent)
    begin
      FFilterState := AEl.getAttribute('data-collab-filter');
      RenderFilterTabs;
      RenderReviewsList;
    end);
  end;
begin
  Listen(El('btn-open-collab-modal'), 'click', procedure(AE: TJSEvent)
  begin
    OpenModal;
  end);
  Listen(El('btn-collab-modal-close'), 'click', procedure(AE: TJSEvent)
  begin
    CloseModal;
  end);
  Listen(El('btn-collab-save-policy'), 'click', procedure(AE: TJSEvent)
  begin
    SavePolicy;
  end);
  Listen(El('btn-collab-refresh'), 'click', procedure(AE: TJSEvent)
  begin
    LoadFullState(True);
  end);
  Listen(El('collab-modal'), 'click', procedure(AE: TJSEvent)
  begin
    if AE.target = El('collab-modal') then CloseModal;
  end);

  LChips := document.querySelectorAll('#collab-modal button[data-collab-timeout]');
  for I := 0 to LChips.Length - 1 do
    BindChip(TJSElement(LChips[I]));

  LFilters := document.querySelectorAll('#collab-modal button[data-collab-filter]');
  for I := 0 to LFilters.Length - 1 do
    BindFilter(TJSElement(LFilters[I]));
end;

end.
