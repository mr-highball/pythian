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
unit pythian.studio.learn;

{$mode delphi}
{$H+}
{$modeswitch externalclass}

interface

uses
  JS,
  Web,
  SysUtils;

type
  TLearnEventProc = reference to procedure(AE: TJSEvent);
  TLearnPatchProvider = function(const ARole: Integer): String of object;
  TLearnTabSwitcher = procedure(const ATab: String) of object;

  TQueueEntry = record
    Kind: String;          // 'library' or 'catalog'
    Id: String;            // entry_id or source_sha256
    SnapshotSha: String;
    DiscoveryRev: Integer;
    Title: String;
    SampleRate: Integer;
    FrameCount: Double;
    Influence: Integer;    // 1..16
    WholeTrack: Boolean;
    StartFrame: Double;
    EndFrame: Double;
    Categories: String;    // comma-separated labels e.g. 'stoner rock, riff'
  end;

  TStudioLearnWorkbench = class
  private
    FToken: String;
    FOnline: Boolean;
    FPatchProvider: TLearnPatchProvider;
    FTabSwitcher: TLearnTabSwitcher;
    FDiscoveryRev: Integer;
    FEntries: TJSArray;
    FSavedClips: TJSArray;
    FStyles: TJSArray;
    FJobs: TJSArray;
    FReviews: TJSArray;
    FQueue: array of TQueueEntry;

    // Active track in the inline clip slicer
    FSlicerEntry: TJSObject;
    FSlicerViewStart: Double;
    FSlicerViewEnd: Double;
    FSlicerSelStart: Double;
    FSlicerSelEnd: Double;
    FSlicerBins: TJSArray;

    // Active durable job polling, X-Ray inspection & Stage audition
    FActiveJobId: String;
    FPollTimer: NativeInt;
    FToastTimer: NativeInt;
    FSlicerBlobUrl: String;
    FResultBlobUrl: String;
    FResultJobId: String;
    FResultPart: Integer;   // 6=Full Mix, 0..5=Stems, 7=Original Reference
    FActiveCompare: String; // 'after' | 'before' | 'orig'
    FActiveXRay: TJSObject;
    FActiveScore: TJSObject;
    FFitRating: String;     // 'unreviewed' | 'fits' | 'close' | 'miss'
    FJobsStyleFilter: String;
    FJobsFitFilter: String;
    FJobsSearchFilter: String;

    function El(const AId: String): TJSElement;
    function InputEl(const AId: String): TJSHTMLInputElement;
    function SelectEl(const AId: String): TJSHTMLSelectElement;
    function AudioEl(const AId: String): TJSHTMLAudioElement;
    function CanvasEl(const AId: String): TJSHTMLCanvasElement;
    procedure Listen(const ATarget: TJSEventTarget; const AEvent: String; const AFn: TLearnEventProc);
    procedure ShowToast(const AText: String; const AIsError: Boolean = False);
    procedure ShowErrorBanner(const AHeading, AText: String);
    procedure ClearErrorBanner;
    procedure SetLearnStatus(const AText: String; const AIsError: Boolean = False;
      const AToast: Boolean = False);
    procedure SetSlicerNotice(const AText: String; const AShowRediscover: Boolean = False);
    procedure SwitchStageMode(const AMode: String);
    procedure SwitchGraphMode(const AMode: String);
    procedure SwitchSynthSub(const ASub: String);
    procedure GoMainTab(const ATab: String);
    function ApiFetch(const AUrl, AMethod, ABody: String): TJSPromise;
    procedure LoadAudioViaFetch(const AIsResult: Boolean; const AUrl, ALabel: String;
      const AAutoPlay: Boolean); async;

    procedure DrawLibraryList;
    procedure DrawSavedClipsList;
    procedure DrawQueueList;
    procedure DrawStylesList;
    procedure DrawJobsList;
    procedure DrawReviewsList;
    procedure DrawSlicerWaveform;
    procedure DrawXRayViews;
    procedure RenderProvenanceBar(const AProv: TJSObject);
    procedure SetFitDraft(const ARating: String);
    procedure SaveJobFitMeta; async;
    procedure UpdateSlicerReadouts;

    function MakeSlicerQueueEntry(const AWholeTrack: Boolean): TQueueEntry;
    procedure OpenTrackInSlicer(const AEntry: TJSObject);
    procedure LoadSlicerWaveform; async;
    procedure AuditionSlicerRange;
    procedure AddSlicerToQueue(const AWholeTrack: Boolean);
    procedure AddSavedClipToQueue(const AClip: TJSObject);
    procedure RemoveQueueItem(const AIdx: Integer);

    procedure TriggerLibraryDiscover; async;
    function BuildPlaylistFromEntries(const AItems: array of TQueueEntry;
      const AFilterLabel: String): TJSObject;
    procedure ResolveStartingPalette(const AItems: array of TQueueEntry;
      out ABass, AChords, ALead: String; out ALevels: TJSArray);
    procedure DispatchPlaylistLearn(const AItems: array of TQueueEntry;
      const AFilterLabel: String); async;
    procedure LearnCurrentSlicerSlice;
    procedure LearnSavedClipNow(const AClip: TJSObject);
    procedure SaveQueuedClips; async;
    procedure StartLearnAndSynthesize;
    procedure StartStyleGenerate(const AStyleId: String; const ABlendObj: TJSObject); async;
    procedure StartBlendGenerate;
    procedure StartReperform; async;
    procedure StartPassageRegenerate; async;
    procedure CancelActiveJob; async;
    procedure PollActiveJob; async;
    procedure LoadJobXRay(const AJobId: String); async;
    procedure ShowJobResult(const AJobId: String; const ASwitchToStage: Boolean = True);
    procedure PlayResultPart(const APart: Integer; const AAutoPlay: Boolean = False);
    procedure PlayCompareSlot(const ASlot: String);
    procedure SaveResultAsStyle; async;
  public
    constructor Create(const APatchProvider: TLearnPatchProvider;
      const ATabSwitcher: TLearnTabSwitcher = nil);
    procedure BindUI;
    procedure SetConnection(const AOnline: Boolean; const AToken: String);
    procedure RefreshAll; async;
    procedure TickPlayhead;
  end;

implementation

uses
  Math,
  StrUtils,
  pythian.studio.canvas,
  pythian.studio.progress;

type
  TLearnWindow = class external name 'Window' (TJSWindow)
    function fetch(const AUrl: String; const AInit: TJSObject): TJSPromise; overload;
  end;

  TLearnResponse = class external name 'Response' (TJSResponse)
    function blob: TJSPromise;
  end;

  TLearnURL = class external name 'URL'
    class function createObjectURL(ABlob: JSValue): String;
    class procedure revokeObjectURL(const AUrl: String);
  end;

  TLearnAudio = class external name 'HTMLAudioElement' (TJSHTMLAudioElement)
    function play: TJSPromise;
  end;

function JStr(const AObj: TJSObject; const AKey: String; const ADef: String = ''): String;
begin
  if (AObj <> nil) and isString(AObj[AKey]) then
    Result := String(AObj[AKey])
  else
    Result := ADef;
end;

function JNum(const AObj: TJSObject; const AKey: String; const ADef: Double = 0): Double;
begin
  if (AObj <> nil) and isNumber(AObj[AKey]) then
    Result := Double(AObj[AKey])
  else
    Result := ADef;
end;

function JBool(const AObj: TJSObject; const AKey: String; const ADef: Boolean = False): Boolean;
begin
  if (AObj <> nil) and isBoolean(AObj[AKey]) then
    Result := Boolean(AObj[AKey])
  else
    Result := ADef;
end;

function SvgIcon(const AId: String): String;
begin
  Result := '<svg class="ico ico-sm" aria-hidden="true"><use href="#ico-' + AId + '"></use></svg>';
end;

function SingleIntArray(const AValue: Integer): TJSArray;
begin
  Result := TJSArray.new;
  Result.push(AValue);
end;

function FormatClock(const ASeconds: Double): String;
var
  LTot, LH, LM, LS: Integer;
begin
  LTot := Max(0, Round(ASeconds));
  LH := LTot div 3600;
  LM := (LTot mod 3600) div 60;
  LS := LTot mod 60;
  if LH > 0 then
    Result := IntToStr(LH) + ':' + Format('%.2d:%.2d', [LM, LS])
  else
    Result := Format('%.2d:%.2d', [LM, LS]);
end;

function ParseClockSeconds(const AText: String; out ASeconds: Double): Boolean;
var
  LParts: array of String;
  S: String;
  P1, P2, P3: Double;
begin
  Result := False;
  ASeconds := 0;
  S := Trim(AText);
  if S = '' then Exit;
  LParts := SplitString(S, ':');
  if Length(LParts) = 1 then
  begin
    Result := TryStrToFloat(LParts[0], P1) and (P1 >= 0);
    if Result then ASeconds := P1;
  end
  else if Length(LParts) = 2 then
  begin
    Result := TryStrToFloat(LParts[0], P1) and TryStrToFloat(LParts[1], P2) and
      (P1 >= 0) and (P2 >= 0);
    if Result then ASeconds := P1 * 60 + P2;
  end
  else if Length(LParts) = 3 then
  begin
    Result := TryStrToFloat(LParts[0], P1) and TryStrToFloat(LParts[1], P2) and
      TryStrToFloat(LParts[2], P3) and (P1 >= 0) and (P2 >= 0) and (P3 >= 0);
    if Result then ASeconds := P1 * 3600 + P2 * 60 + P3;
  end;
end;

function SplitTagsToJson(const ACsv: String): TJSArray;
var
  LParts: array of String;
  I: Integer;
  S: String;
begin
  Result := TJSArray.new;
  if Trim(ACsv) = '' then Exit;
  LParts := SplitString(ACsv, ',');
  for I := 0 to High(LParts) do
  begin
    S := Trim(LParts[I]);
    if (S <> '') and (Result.length < 8) then
      Result.push(S);
  end;
end;

function JoinJsonStrings(const AArr: JSValue): String;
var
  LA: TJSArray;
  I: Integer;
begin
  Result := '';
  if not isArray(AArr) then Exit;
  LA := TJSArray(AArr);
  for I := 0 to LA.length - 1 do
    if isString(LA[I]) then
    begin
      if Result <> '' then Result := Result + ', ';
      Result := Result + String(LA[I]);
    end;
end;

function HealthDotClass(const AHealth: String): String;
begin
  if (AHealth = 'error') or (AHealth = 'err') then Result := 'health-dot dot-err'
  else if (AHealth = 'warn') or (AHealth = 'single') or (AHealth = 'sparse') then Result := 'health-dot dot-warn'
  else Result := 'health-dot dot-ok';
end;

function HealthDotText(const AHealth: String): String;
begin
  if (AHealth = 'error') or (AHealth = 'err') then Result := 'ERR'
  else if AHealth = 'single' then Result := '1 TOKEN'
  else if AHealth = 'sparse' then Result := 'SPARSE'
  else if AHealth = 'warn' then Result := 'CHECK'
  else if AHealth = 'rich' then Result := 'RICH'
  else Result := 'OK';
end;

function FitRatingLabel(const ARating: String): String;
begin
  if ARating = 'fits' then Result := 'Fits Style'
  else if ARating = 'close' then Result := 'Close'
  else if ARating = 'miss' then Result := 'Off-Style'
  else Result := 'Unreviewed';
end;

function FitPillClass(const ARating: String): String;
begin
  if ARating = 'fits' then Result := 'fit-pill fit-fits'
  else if ARating = 'close' then Result := 'fit-pill fit-close'
  else if ARating = 'miss' then Result := 'fit-pill fit-miss'
  else Result := 'fit-pill fit-unreviewed';
end;

function EscapeHtml(const AStr: String): String;
begin
  Result := StringReplace(AStr, '&', '&amp;', [rfReplaceAll]);
  Result := StringReplace(Result, '<', '&lt;', [rfReplaceAll]);
  Result := StringReplace(Result, '>', '&gt;', [rfReplaceAll]);
  Result := StringReplace(Result, '"', '&quot;', [rfReplaceAll]);
end;

constructor TStudioLearnWorkbench.Create(const APatchProvider: TLearnPatchProvider;
  const ATabSwitcher: TLearnTabSwitcher);
begin
  inherited Create;
  FPatchProvider := APatchProvider;
  FTabSwitcher := ATabSwitcher;
  FOnline := False;
  FToken := '';
  FDiscoveryRev := 0;
  FEntries := TJSArray.new;
  FSavedClips := TJSArray.new;
  FStyles := TJSArray.new;
  FJobs := TJSArray.new;
  FReviews := TJSArray.new;
  FSlicerBins := TJSArray.new;
  FQueue := nil;
  FSlicerEntry := nil;
  FActiveXRay := nil;
  FActiveScore := nil;
  FPollTimer := 0;
  FToastTimer := 0;
  FSlicerBlobUrl := '';
  FResultBlobUrl := '';
  FResultJobId := '';
  FResultPart := 6; // Full Mix
  FActiveCompare := 'after';
  FFitRating := 'unreviewed';
  FJobsStyleFilter := '';
  FJobsFitFilter := '';
  FJobsSearchFilter := '';
end;

function TStudioLearnWorkbench.El(const AId: String): TJSElement;
begin
  Result := document.getElementById(AId);
end;

function TStudioLearnWorkbench.InputEl(const AId: String): TJSHTMLInputElement;
begin
  Result := TJSHTMLInputElement(document.getElementById(AId));
end;

function TStudioLearnWorkbench.SelectEl(const AId: String): TJSHTMLSelectElement;
begin
  Result := TJSHTMLSelectElement(document.getElementById(AId));
end;

function TStudioLearnWorkbench.AudioEl(const AId: String): TJSHTMLAudioElement;
begin
  Result := TJSHTMLAudioElement(document.getElementById(AId));
end;

function TStudioLearnWorkbench.CanvasEl(const AId: String): TJSHTMLCanvasElement;
begin
  Result := TJSHTMLCanvasElement(document.getElementById(AId));
end;

procedure TStudioLearnWorkbench.Listen(const ATarget: TJSEventTarget;
  const AEvent: String; const AFn: TLearnEventProc);
begin
  if ATarget <> nil then
    ATarget.addEventListener(AEvent, JSValue(AFn));
end;

procedure TStudioLearnWorkbench.GoMainTab(const ATab: String);
begin
  if Assigned(FTabSwitcher) then
    FTabSwitcher(ATab);
end;

procedure TStudioLearnWorkbench.ShowToast(const AText: String; const AIsError: Boolean);
var
  LEl: TJSElement;
begin
  LEl := El('studio-toast');
  if LEl = nil then Exit;
  window.clearTimeout(FToastTimer);
  LEl.textContent := AText;
  if AIsError then
    LEl.classList.add('is-error')
  else
    LEl.classList.remove('is-error');
  LEl.removeAttribute('hidden');
  FToastTimer := window.setTimeout(procedure
  var
    LT: TJSElement;
  begin
    LT := El('studio-toast');
    if LT <> nil then
      LT.setAttribute('hidden', 'hidden');
  end, 4400);
end;

procedure TStudioLearnWorkbench.ShowErrorBanner(const AHeading, AText: String);
var
  LBar, LHead, LMsg: TJSElement;
begin
  LBar := El('global-error-bar');
  if LBar = nil then Exit;
  LHead := El('global-error-heading');
  LMsg := El('global-error-text');
  if LHead <> nil then
    LHead.textContent := IfThen(Trim(AHeading) <> '', AHeading, 'Studio Error');
  if LMsg <> nil then
    LMsg.textContent := AText;
  LBar.removeAttribute('hidden');
end;

procedure TStudioLearnWorkbench.ClearErrorBanner;
var
  LBar: TJSElement;
begin
  LBar := El('global-error-bar');
  if LBar <> nil then
    LBar.setAttribute('hidden', 'hidden');
end;

procedure TStudioLearnWorkbench.SetLearnStatus(const AText: String;
  const AIsError: Boolean; const AToast: Boolean);
var
  LEl: TJSElement;
begin
  LEl := El('learn-status');
  if LEl <> nil then
  begin
    LEl.textContent := AText;
    if AIsError then
      LEl.classList.add('is-error')
    else
      LEl.classList.remove('is-error');
  end;
  if El('global-job-label') <> nil then
    El('global-job-label').textContent := AText;
  if AIsError then
    ShowErrorBanner('Studio Error', AText)
  else if AToast then
    ShowToast(AText, False);
end;

procedure TStudioLearnWorkbench.SetSlicerNotice(const AText: String; const AShowRediscover: Boolean);
var
  LRow, LMsg, LBtn: TJSElement;
begin
  LRow := El('slicer-status-row');
  LMsg := El('slicer-status');
  LBtn := El('btn-slicer-rediscover');
  if LRow = nil then Exit;
  if Trim(AText) = '' then
  begin
    LRow.setAttribute('hidden', 'hidden');
    if LMsg <> nil then LMsg.textContent := '';
    if LBtn <> nil then LBtn.setAttribute('hidden', 'hidden');
    Exit;
  end;
  if LMsg <> nil then LMsg.textContent := AText;
  LRow.removeAttribute('hidden');
  if LBtn <> nil then
  begin
    if AShowRediscover then
      LBtn.removeAttribute('hidden')
    else
      LBtn.setAttribute('hidden', 'hidden');
  end;
end;

procedure TStudioLearnWorkbench.SwitchStageMode(const AMode: String);
var
  LNodes: TJSNodeList;
  I: Integer;
  LB, LP1, LP2: TJSElement;
begin
  LNodes := document.querySelectorAll('[data-stage-mode]');
  for I := 0 to LNodes.length - 1 do
  begin
    LB := TJSElement(LNodes.item(I));
    if LB.getAttribute('data-stage-mode') = AMode then
    begin
      LB.classList.add('active');
      LB.setAttribute('aria-selected', 'true');
    end
    else
    begin
      LB.classList.remove('active');
      LB.setAttribute('aria-selected', 'false');
    end;
  end;
  LP1 := El('stage-learned-panel');
  LP2 := El('stage-sandbox-panel');
  if AMode = 'sandbox' then
  begin
    if LP1 <> nil then LP1.setAttribute('hidden', 'hidden');
    if LP2 <> nil then LP2.removeAttribute('hidden');
  end
  else
  begin
    if LP2 <> nil then LP2.setAttribute('hidden', 'hidden');
    if LP1 <> nil then LP1.removeAttribute('hidden');
  end;
end;

procedure TStudioLearnWorkbench.SwitchGraphMode(const AMode: String);
var
  LNodes: TJSNodeList;
  I: Integer;
  LB, LP1, LP2: TJSElement;
begin
  LNodes := document.querySelectorAll('[data-graph-mode]');
  for I := 0 to LNodes.length - 1 do
  begin
    LB := TJSElement(LNodes.item(I));
    if LB.getAttribute('data-graph-mode') = AMode then
    begin
      LB.classList.add('active');
      LB.setAttribute('aria-selected', 'true');
    end
    else
    begin
      LB.classList.remove('active');
      LB.setAttribute('aria-selected', 'false');
    end;
  end;
  LP1 := El('graph-xray-panel');
  LP2 := El('graph-lattice-panel');
  if AMode = 'lattice' then
  begin
    if LP1 <> nil then LP1.setAttribute('hidden', 'hidden');
    if LP2 <> nil then LP2.removeAttribute('hidden');
  end
  else
  begin
    if LP2 <> nil then LP2.setAttribute('hidden', 'hidden');
    if LP1 <> nil then LP1.removeAttribute('hidden');
  end;
end;

procedure TStudioLearnWorkbench.SwitchSynthSub(const ASub: String);
const
  CSubs: array[0..2] of String = ('styles', 'rack', 'reviews');
var
  LNodes: TJSNodeList;
  I: Integer;
  LB, LP: TJSElement;
begin
  LNodes := document.querySelectorAll('[data-synth-sub]');
  for I := 0 to LNodes.length - 1 do
  begin
    LB := TJSElement(LNodes.item(I));
    if LB.getAttribute('data-synth-sub') = ASub then
    begin
      LB.classList.add('active');
      LB.setAttribute('aria-selected', 'true');
    end
    else
    begin
      LB.classList.remove('active');
      LB.setAttribute('aria-selected', 'false');
    end;
  end;
  for I := 0 to High(CSubs) do
  begin
    LP := El('synth-sub-' + CSubs[I]);
    if LP = nil then Continue;
    if CSubs[I] = ASub then
      LP.removeAttribute('hidden')
    else
      LP.setAttribute('hidden', 'hidden');
  end;
end;

function TStudioLearnWorkbench.ApiFetch(const AUrl, AMethod, ABody: String): TJSPromise;
var
  LInit, LHdr: TJSObject;
begin
  LHdr := TJSObject.new;
  LHdr['X-Pythian-Token'] := FToken;
  if AMethod = 'POST' then
    LHdr['Content-Type'] := 'application/json; charset=utf-8';
  LInit := TJSObject.new;
  LInit['method'] := AMethod;
  LInit['headers'] := LHdr;
  if ABody <> '' then
    LInit['body'] := ABody;
  Result := TLearnWindow(window).fetch(AUrl, LInit);
end;

procedure TStudioLearnWorkbench.LoadAudioViaFetch(const AIsResult: Boolean;
  const AUrl, ALabel: String; const AAutoPlay: Boolean);
var
  LResp: TJSResponse;
  LBlob: JSValue;
  LObjUrl, LErr: String;
  LAudio: TJSHTMLAudioElement;
begin
  if not FOnline then
  begin
    SetLearnStatus('Native server not connected — unlock LAN session or start local Studio server.', True);
    Exit;
  end;
  if AIsResult then
    LAudio := AudioEl('learn-result-audio')
  else
    LAudio := AudioEl('slicer-audio');
  if LAudio = nil then Exit;

  if not AIsResult then
    SetSlicerNotice('Loading audio preview…', False);
  try
    LResp := await(TJSResponse, ApiFetch(AUrl, 'GET', ''));
    if not LResp.ok then
    begin
      LErr := Trim(String(await(JSValue, LResp.text)));
      if LErr = '' then LErr := 'HTTP ' + IntToStr(LResp.status);
      if not AIsResult then
        SetSlicerNotice('Audio preview failed (HTTP ' + IntToStr(LResp.status) + '): ' + LErr,
          LResp.status = 422);
      SetLearnStatus('Audio load failed (HTTP ' + IntToStr(LResp.status) + '): ' + LErr, True);
      Exit;
    end;
    LBlob := await(JSValue, TLearnResponse(LResp).blob);
    LObjUrl := TLearnURL.createObjectURL(LBlob);
    if AIsResult then
    begin
      if FResultBlobUrl <> '' then TLearnURL.revokeObjectURL(FResultBlobUrl);
      FResultBlobUrl := LObjUrl;
    end
    else
    begin
      if FSlicerBlobUrl <> '' then TLearnURL.revokeObjectURL(FSlicerBlobUrl);
      FSlicerBlobUrl := LObjUrl;
      SetSlicerNotice('', False);
    end;
    LAudio.src := LObjUrl;
    LAudio.load;
    SetLearnStatus(ALabel, False, False);
    if AAutoPlay then
    begin
      try
        await(JSValue, TLearnAudio(LAudio).play);
      except
      end;
    end;
  except
    on E: Exception do
    begin
      if not AIsResult then
        SetSlicerNotice('Audio load error: ' + E.Message, False);
      SetLearnStatus('Audio load error: ' + E.Message, True);
    end;
  end;
end;

procedure TStudioLearnWorkbench.SetConnection(const AOnline: Boolean; const AToken: String);
begin
  FOnline := AOnline;
  FToken := AToken;
  if FOnline then
    RefreshAll
  else
    SwitchStageMode('sandbox');
end;

procedure TStudioLearnWorkbench.RefreshAll;
var
  LResp: TJSResponse;
  LData, LCand: TJSObject;
  LOldId, LLatestId: String;
  I: Integer;
  LMatched: Boolean;
begin
  if not FOnline then Exit;

  // 1. Local Music Library discovery
  try
    LResp := await(TJSResponse, ApiFetch('/api/studio/library-discovery', 'GET', ''));
    if LResp.ok then
    begin
      LData := TJSObject(await(JSValue, LResp.json));
      FDiscoveryRev := Trunc(JNum(LData, 'revision', 0));
      if isArray(LData['entries']) then
        FEntries := TJSArray(LData['entries'])
      else
        FEntries := TJSArray.new;
      DrawLibraryList;
      if FEntries.length > 0 then
      begin
        if FSlicerEntry = nil then
          OpenTrackInSlicer(TJSObject(FEntries[0]))
        else
        begin
          LOldId := JStr(FSlicerEntry, 'entry_id');
          LMatched := False;
          for I := 0 to FEntries.length - 1 do
          begin
            LCand := TJSObject(FEntries[I]);
            if JStr(LCand, 'entry_id') = LOldId then
            begin
              FSlicerEntry := LCand;
              LMatched := True;
              Break;
            end;
          end;
          if LMatched then
            LoadSlicerWaveform
          else
            OpenTrackInSlicer(TJSObject(FEntries[0]));
        end;
      end;
    end;
  except
  end;

  // 2. Saved Lossless Clips
  try
    LResp := await(TJSResponse, ApiFetch('/api/studio/saved-clips', 'GET', ''));
    if LResp.ok then
    begin
      LData := TJSObject(await(JSValue, LResp.json));
      if isArray(LData['clips']) then
        FSavedClips := TJSArray(LData['clips'])
      else
        FSavedClips := TJSArray.new;
      DrawSavedClipsList;
    end;
  except
  end;

  // 3. Saved Reusable Styles
  try
    LResp := await(TJSResponse, ApiFetch('/api/studio/styles', 'GET', ''));
    if LResp.ok then
    begin
      LData := TJSObject(await(JSValue, LResp.json));
      if isArray(LData['styles']) then
        FStyles := TJSArray(LData['styles'])
      else
        FStyles := TJSArray.new;
      DrawStylesList;
    end;
  except
  end;

  // 4. Durable Worker Jobs + Auto-open latest completed track on Stage
  try
    LResp := await(TJSResponse, ApiFetch('/api/studio/jobs', 'GET', ''));
    if LResp.ok then
    begin
      LData := TJSObject(await(JSValue, LResp.json));
      if isArray(LData['jobs']) then
        FJobs := TJSArray(LData['jobs'])
      else
        FJobs := TJSArray.new;
      DrawJobsList;

      if FResultJobId = '' then
      begin
        LLatestId := '';
        for I := FJobs.length - 1 downto 0 do
        begin
          LCand := TJSObject(FJobs[I]);
          if (JStr(LCand, 'status') = 'completed') and
            (Pos('instrumental_', JStr(LCand, 'kind')) = 1) then
          begin
            LLatestId := JStr(LCand, 'job_id');
            Break;
          end;
        end;
        if LLatestId <> '' then
          ShowJobResult(LLatestId, False);
      end;
    end;
  except
  end;

  // 5. Pending Listening Reviews (integrated cleanly inside Synth & Styles -> Reviews)
  try
    LResp := await(TJSResponse, ApiFetch('/api/listen-queue', 'GET', ''));
    if LResp.ok then
    begin
      LData := TJSObject(await(JSValue, LResp.json));
      if isArray(LData['items']) then
        FReviews := TJSArray(LData['items'])
      else
        FReviews := TJSArray.new;
      DrawReviewsList;
    end;
  except
  end;
end;

procedure TStudioLearnWorkbench.DrawLibraryList;
var
  LHost, LRow, LInfo, LActions: TJSElement;
  LBtn: TJSHTMLButtonElement;
  LItem: TJSObject;
  I: Integer;
  LDurSec: Double;
  LCol, LName: String;
begin
  LHost := El('library-list');
  if LHost = nil then Exit;
  LHost.innerHTML := '';
  El('library-count').textContent := IntToStr(FEntries.length) + ' tracks';
  if FEntries.length = 0 then
  begin
    LHost.innerHTML := '<p class="muted">No discovered tracks yet. Place WAV files in <code>local-audio/collections/&lt;category&gt;/</code> and click Discover Library.</p>';
    Exit;
  end;
  for I := 0 to FEntries.length - 1 do
  begin
    LItem := TJSObject(FEntries[I]);
    LCol := JStr(LItem, 'collection_name', 'collection');
    LName := JStr(LItem, 'original_name', 'track.wav');
    LDurSec := JNum(LItem, 'duration_ms', 0) / 1000.0;

    LRow := document.createElement('div');
    LRow.className := 'list-row';
    LInfo := document.createElement('div');
    LInfo.innerHTML :=
      '<div class="list-row-title"><span class="cat-badge">' + LCol + '</span> ' + LName + '</div>' +
      '<div class="list-row-meta">' + FormatClock(LDurSec) + ' · ' +
      IntToStr(Trunc(JNum(LItem, 'sample_rate', 48000)) div 1000) + ' kHz · ' +
      FormatFloat('0.0', JNum(LItem, 'source_bytes', 0) / (1024.0 * 1024.0)) + ' MiB</div>';
    LRow.appendChild(LInfo);

    LActions := document.createElement('div');
    LActions.className := 'row-actions';

    LBtn := TJSHTMLButtonElement(document.createElement('button'));
    LBtn.setAttribute('type', 'button');
    LBtn.className := 'btn btn-accent';
    LBtn.innerHTML := SvgIcon('scissors') + ' Slice';
    LBtn.setAttribute('data-idx', IntToStr(I));
    Listen(LBtn, 'click', procedure(AE: TJSEvent)
    var
      K: Integer;
      LBox: TJSElement;
    begin
      K := StrToIntDef(TJSElement(AE.currentTarget).getAttribute('data-idx'), -1);
      if (K >= 0) and (K < FEntries.length) then
      begin
        OpenTrackInSlicer(TJSObject(FEntries[K]));
        LBox := El('slicer-box');
        if LBox <> nil then TJSHTMLElement(LBox).scrollIntoView(True);
        ShowToast('Opened ' + JStr(TJSObject(FEntries[K]), 'original_name', 'track') + ' in Clip Slicer.');
      end;
    end);
    LActions.appendChild(LBtn);

    LRow.appendChild(LActions);
    LHost.appendChild(LRow);
  end;
end;

procedure TStudioLearnWorkbench.OpenTrackInSlicer(const AEntry: TJSObject);
var
  LFrames, LRate, LClipFrames: Double;
  LCol: String;
begin
  if AEntry = nil then Exit;
  FSlicerEntry := AEntry;
  LFrames := Max(1.0, JNum(AEntry, 'frame_count', 48000));
  LRate := Max(1.0, JNum(AEntry, 'sample_rate', 48000));
  FSlicerViewStart := 0;
  FSlicerViewEnd := LFrames;
  LClipFrames := Min(LFrames, LRate * 60.0);
  FSlicerSelStart := 0;
  FSlicerSelEnd := LClipFrames;
  LCol := JStr(AEntry, 'collection_name', '');
  InputEl('slicer-tags').value := StringReplace(LCol, '-', ' ', [rfReplaceAll]);
  El('slicer-title').textContent := LCol + ' / ' + JStr(AEntry, 'original_name', '');
  El('slicer-box').removeAttribute('hidden');
  UpdateSlicerReadouts;
  LoadSlicerWaveform;
end;

procedure TStudioLearnWorkbench.UpdateSlicerReadouts;
var
  LRate, LFrames, LSelSec: Double;
begin
  if FSlicerEntry = nil then Exit;
  LRate := Max(1.0, JNum(FSlicerEntry, 'sample_rate', 48000));
  LFrames := Max(1.0, JNum(FSlicerEntry, 'frame_count', 48000));
  InputEl('slicer-start').value := FormatClock(FSlicerSelStart / LRate);
  InputEl('slicer-end').value := FormatClock(FSlicerSelEnd / LRate);
  InputEl('slicer-pos-slider').value := IntToStr(Round((FSlicerSelStart / LFrames) * 1000.0));
  LSelSec := Max(0, (FSlicerSelEnd - FSlicerSelStart) / LRate);
  El('slicer-meta').textContent :=
    'Selected: ' + FormatClock(FSlicerSelStart / LRate) + ' → ' + FormatClock(FSlicerSelEnd / LRate) +
    ' (' + FormatClock(LSelSec) + ' of ' + FormatClock(LFrames / LRate) + ' total)';
  DrawSlicerWaveform;
end;

procedure TStudioLearnWorkbench.LoadSlicerWaveform;
var
  LUrl, LErr: String;
  LResp: TJSResponse;
  LData: TJSObject;
begin
  if (FSlicerEntry = nil) or not FOnline then Exit;
  LUrl := '/api/studio/library-waveform?revision=' + IntToStr(FDiscoveryRev) +
    '&entry=' + encodeURIComponent(JStr(FSlicerEntry, 'entry_id')) +
    '&snapshot=' + encodeURIComponent(JStr(FSlicerEntry, 'entry_snapshot_sha256')) +
    '&start=' + IntToStr(Trunc(FSlicerViewStart)) +
    '&end=' + IntToStr(Trunc(FSlicerViewEnd)) +
    '&bins=180';
  try
    LResp := await(TJSResponse, ApiFetch(LUrl, 'GET', ''));
    if LResp.ok then
    begin
      LData := TJSObject(await(JSValue, LResp.json));
      if isArray(LData['bins']) then
        FSlicerBins := TJSArray(LData['bins'])
      else
        FSlicerBins := TJSArray.new;
      SetSlicerNotice('', False);
      DrawSlicerWaveform;
    end
    else
    begin
      FSlicerBins := TJSArray.new;
      DrawSlicerWaveform;
      LErr := Trim(String(await(JSValue, LResp.text)));
      if LErr = '' then LErr := 'HTTP ' + IntToStr(LResp.status);
      SetSlicerNotice('Waveform unavailable (HTTP ' + IntToStr(LResp.status) + '): ' + LErr,
        LResp.status = 422);
    end;
  except
    on E: Exception do
      SetSlicerNotice('Waveform request failed: ' + E.Message, False);
  end;
end;

procedure TStudioLearnWorkbench.DrawSlicerWaveform;
var
  LCanvas: TJSHTMLCanvasElement;
  Ctx: TJSCanvasRenderingContext2D;
  W, H, I, N: Integer;
  LMid, LX, LBarW, LMin, LMax, LSpan, LSX, LEX: Double;
  LBin: TJSObject;
begin
  LCanvas := CanvasEl('slicer-waveform');
  if LCanvas = nil then Exit;
  Ctx := TJSCanvasRenderingContext2D(LCanvas.getContext('2d'));
  W := LCanvas.width;
  H := LCanvas.height;
  LMid := H * 0.5;

  Ctx.fillStyle := '#070a10';
  Ctx.fillRect(0, 0, W, H);
  Ctx.strokeStyle := 'rgba(56,74,107,0.35)';
  Ctx.beginPath;
  Ctx.moveTo(0, LMid);
  Ctx.lineTo(W, LMid);
  Ctx.stroke;

  LSpan := Max(1.0, FSlicerViewEnd - FSlicerViewStart);
  LSX := ((FSlicerSelStart - FSlicerViewStart) / LSpan) * W;
  LEX := ((FSlicerSelEnd - FSlicerViewStart) / LSpan) * W;
  Ctx.fillStyle := 'rgba(34, 211, 238, 0.16)';
  Ctx.fillRect(Max(0, LSX), 0, Max(2, Min(W, LEX) - Max(0, LSX)), H);
  Ctx.strokeStyle := '#22d3ee';
  Ctx.lineWidth := 2;
  Ctx.beginPath;
  Ctx.moveTo(Max(1, LSX), 0); Ctx.lineTo(Max(1, LSX), H);
  Ctx.moveTo(Min(W - 1, LEX), 0); Ctx.lineTo(Min(W - 1, LEX), H);
  Ctx.stroke;
  Ctx.lineWidth := 1;

  N := FSlicerBins.length;
  if N <= 0 then Exit;
  LBarW := Max(1.5, W / N);
  for I := 0 to N - 1 do
  begin
    LBin := TJSObject(FSlicerBins[I]);
    LMin := Max(-1.0, Min(1.0, JNum(LBin, 'min', 0)));
    LMax := Max(-1.0, Min(1.0, JNum(LBin, 'max', 0)));
    LX := (I / N) * W;
    if (LX >= LSX) and (LX <= LEX) then
      Ctx.fillStyle := '#38bdf8'
    else
      Ctx.fillStyle := '#475569';
    Ctx.fillRect(LX, LMid - LMax * (H * 0.44), LBarW, Max(2.0, (LMax - LMin) * (H * 0.44)));
  end;
end;

procedure TStudioLearnWorkbench.AuditionSlicerRange;
var
  LRate, LEnd, LMaxEnd: Double;
  LUrl, LLabel: String;
begin
  if (FSlicerEntry = nil) or not FOnline then Exit;
  LRate := Max(1.0, JNum(FSlicerEntry, 'sample_rate', 48000));
  LMaxEnd := FSlicerSelStart + Min(LRate * 28.0, 1900000.0);
  LEnd := Min(FSlicerSelEnd, LMaxEnd);
  if LEnd <= FSlicerSelStart then LEnd := FSlicerSelStart + LRate * 5.0;
  LUrl := '/api/studio/library-audio?revision=' + IntToStr(FDiscoveryRev) +
    '&entry=' + encodeURIComponent(JStr(FSlicerEntry, 'entry_id')) +
    '&snapshot=' + encodeURIComponent(JStr(FSlicerEntry, 'entry_snapshot_sha256')) +
    '&start=' + IntToStr(Trunc(FSlicerSelStart)) +
    '&end=' + IntToStr(Trunc(LEnd));
  LLabel := 'Auditioning ' + FormatClock(FSlicerSelStart / LRate) + ' → ' +
    FormatClock(LEnd / LRate) + ' from original recording.';
  LoadAudioViaFetch(False, LUrl, LLabel, True);
end;

function TStudioLearnWorkbench.MakeSlicerQueueEntry(const AWholeTrack: Boolean): TQueueEntry;
begin
  Result := Default(TQueueEntry);
  if FSlicerEntry = nil then Exit;
  Result.Kind := 'library';
  Result.Id := JStr(FSlicerEntry, 'entry_id');
  Result.SnapshotSha := JStr(FSlicerEntry, 'entry_snapshot_sha256');
  Result.DiscoveryRev := FDiscoveryRev;
  Result.Title := JStr(FSlicerEntry, 'collection_name', 'track') + ' / ' +
    JStr(FSlicerEntry, 'original_name', 'audio.wav');
  Result.SampleRate := Trunc(JNum(FSlicerEntry, 'sample_rate', 48000));
  Result.FrameCount := JNum(FSlicerEntry, 'frame_count', 48000);
  Result.Influence := Max(1, Min(16, StrToIntDef(InputEl('slicer-influence').value, 4)));
  Result.WholeTrack := AWholeTrack;
  if AWholeTrack then
  begin
    Result.StartFrame := 0;
    Result.EndFrame := Result.FrameCount;
  end
  else
  begin
    Result.StartFrame := FSlicerSelStart;
    Result.EndFrame := FSlicerSelEnd;
  end;
  Result.Categories := Trim(InputEl('slicer-tags').value);
  if Result.Categories = '' then
    Result.Categories := StringReplace(JStr(FSlicerEntry, 'collection_name', 'style'), '-', ' ', [rfReplaceAll]);
end;

procedure TStudioLearnWorkbench.AddSlicerToQueue(const AWholeTrack: Boolean);
var
  LEnt: TQueueEntry;
  LIdx: Integer;
  LRange: String;
begin
  if FSlicerEntry = nil then Exit;
  LEnt := MakeSlicerQueueEntry(AWholeTrack);
  if AWholeTrack then LRange := 'Whole track'
  else LRange := FormatClock(LEnt.StartFrame / Max(1, LEnt.SampleRate)) + '→' +
    FormatClock(LEnt.EndFrame / Max(1, LEnt.SampleRate));

  LIdx := Length(FQueue);
  SetLength(FQueue, LIdx + 1);
  FQueue[LIdx] := LEnt;
  DrawQueueList;
  if El('learning-queue-card') <> nil then
    El('learning-queue-card').removeAttribute('hidden');
  ShowToast('Added ' + LRange + ' [' + LEnt.Categories + '] · Queue: ' + IntToStr(Length(FQueue)));
end;

procedure TStudioLearnWorkbench.DrawSavedClipsList;
var
  LHost, LRow, LInfo, LActions: TJSElement;
  LBtn: TJSHTMLButtonElement;
  LClip, LRec, LMeta: TJSObject;
  I: Integer;
  LRate, LS, LE: Double;
  LTags: String;
begin
  LHost := El('saved-clips-list');
  if LHost = nil then Exit;
  LHost.innerHTML := '';
  El('saved-clips-count').textContent := IntToStr(FSavedClips.length) + ' clips';
  if FSavedClips.length = 0 then
  begin
    LHost.innerHTML := '<p class="muted">No saved lossless clips yet. Queue a clip slice and click Save Lossless Clips.</p>';
    Exit;
  end;
  for I := 0 to FSavedClips.length - 1 do
  begin
    LClip := TJSObject(FSavedClips[I]);
    LRec := TJSObject(LClip['recipe']);
    LMeta := TJSObject(LClip['parent_metadata']);
    LRate := Max(1.0, JNum(LRec, 'sample_rate', 48000));
    LS := JNum(LRec, 'start_frame', 0) / LRate;
    LE := JNum(LRec, 'end_frame', LRate) / LRate;
    LTags := JoinJsonStrings(LClip['classifications']);
    if LTags = '' then LTags := 'Saved clip';

    LRow := document.createElement('div');
    LRow.className := 'list-row';
    LInfo := document.createElement('div');
    LInfo.innerHTML :=
      '<div class="list-row-title"><span class="cat-badge">' + LTags + '</span> ' +
      JStr(LMeta, 'title', 'Saved passage') + '</div>' +
      '<div class="list-row-meta">' + FormatClock(LS) + ' → ' + FormatClock(LE) +
      ' (' + FormatClock(LE - LS) + ')</div>';
    LRow.appendChild(LInfo);

    LActions := document.createElement('div');
    LActions.className := 'row-actions';

    LBtn := TJSHTMLButtonElement(document.createElement('button'));
    LBtn.setAttribute('type', 'button');
    LBtn.className := 'btn';
    LBtn.innerHTML := SvgIcon('play') + ' Play';
    LBtn.setAttribute('data-clip-id', JStr(LClip, 'clip_id'));
    Listen(LBtn, 'click', procedure(AE: TJSEvent)
    var
      LId: String;
      LBox: TJSElement;
    begin
      LId := TJSElement(AE.currentTarget).getAttribute('data-clip-id');
      LBox := El('slicer-box');
      if LBox <> nil then
      begin
        LBox.removeAttribute('hidden');
        TJSHTMLElement(LBox).scrollIntoView(True);
      end;
      LoadAudioViaFetch(False, '/api/studio/clip-audio?id=' + encodeURIComponent(LId),
        'Playing saved lossless clip…', True);
    end);
    LActions.appendChild(LBtn);

    LBtn := TJSHTMLButtonElement(document.createElement('button'));
    LBtn.setAttribute('type', 'button');
    LBtn.className := 'btn btn-primary';
    LBtn.innerHTML := SvgIcon('spark') + ' Learn';
    LBtn.setAttribute('data-idx', IntToStr(I));
    Listen(LBtn, 'click', procedure(AE: TJSEvent)
    var
      K: Integer;
    begin
      K := StrToIntDef(TJSElement(AE.currentTarget).getAttribute('data-idx'), -1);
      if (K >= 0) and (K < FSavedClips.length) then
        LearnSavedClipNow(TJSObject(FSavedClips[K]));
    end);
    LActions.appendChild(LBtn);

    LBtn := TJSHTMLButtonElement(document.createElement('button'));
    LBtn.setAttribute('type', 'button');
    LBtn.className := 'btn';
    LBtn.innerHTML := SvgIcon('plus') + ' Mix';
    LBtn.setAttribute('data-idx', IntToStr(I));
    Listen(LBtn, 'click', procedure(AE: TJSEvent)
    var
      K: Integer;
    begin
      K := StrToIntDef(TJSElement(AE.currentTarget).getAttribute('data-idx'), -1);
      if (K >= 0) and (K < FSavedClips.length) then
        AddSavedClipToQueue(TJSObject(FSavedClips[K]));
    end);
    LActions.appendChild(LBtn);

    LRow.appendChild(LActions);
    LHost.appendChild(LRow);
  end;
end;

procedure TStudioLearnWorkbench.AddSavedClipToQueue(const AClip: TJSObject);
var
  LRec, LMeta: TJSObject;
  LEnt: TQueueEntry;
  LIdx: Integer;
begin
  if AClip = nil then Exit;
  LRec := TJSObject(AClip['recipe']);
  LMeta := TJSObject(AClip['parent_metadata']);
  LEnt.Kind := JStr(LRec, 'parent_kind', 'library');
  LEnt.Id := JStr(LRec, 'parent_id');
  LEnt.SnapshotSha := JStr(LRec, 'parent_snapshot_sha256');
  LEnt.DiscoveryRev := Trunc(JNum(LRec, 'discovery_revision', 0));
  LEnt.Title := JStr(LMeta, 'title', 'Saved clip');
  LEnt.SampleRate := Trunc(JNum(LRec, 'sample_rate', 48000));
  LEnt.FrameCount := JNum(LRec, 'parent_frame_count', 48000);
  LEnt.Influence := 4;
  LEnt.WholeTrack := False;
  LEnt.StartFrame := JNum(LRec, 'start_frame', 0);
  LEnt.EndFrame := JNum(LRec, 'end_frame', LEnt.SampleRate);
  LEnt.Categories := JoinJsonStrings(AClip['classifications']);
  if LEnt.Categories = '' then LEnt.Categories := 'Saved clip';

  LIdx := Length(FQueue);
  SetLength(FQueue, LIdx + 1);
  FQueue[LIdx] := LEnt;
  DrawQueueList;
  if El('learning-queue-card') <> nil then
    El('learning-queue-card').removeAttribute('hidden');
  ShowToast('Queued saved clip: ' + LEnt.Title + ' [' + LEnt.Categories + ']');
end;

procedure TStudioLearnWorkbench.RemoveQueueItem(const AIdx: Integer);
var
  I: Integer;
begin
  if (AIdx < 0) or (AIdx > High(FQueue)) then Exit;
  for I := AIdx to High(FQueue) - 1 do
    FQueue[I] := FQueue[I + 1];
  SetLength(FQueue, Length(FQueue) - 1);
  DrawQueueList;
end;

procedure TStudioLearnWorkbench.DrawQueueList;
var
  LHost, LRow, LInfo, LBadge: TJSElement;
  LBtn: TJSHTMLButtonElement;
  I: Integer;
  LRange: String;
begin
  LHost := El('learning-queue-list');
  if LHost = nil then Exit;
  LHost.innerHTML := '';
  if El('queue-count') <> nil then
    El('queue-count').textContent := IntToStr(Length(FQueue)) + ' selected';
  LBadge := El('subtab-queue-badge');
  if LBadge <> nil then LBadge.textContent := IntToStr(Length(FQueue));
  if Length(FQueue) = 0 then
  begin
    LHost.innerHTML := '<p class="muted">Mix Queue is empty. Use "Learn This Slice" for 1-tap learning, or "+ Add to Mix Queue" to combine multiple clips.</p>';
    Exit;
  end;
  for I := 0 to High(FQueue) do
  begin
    if FQueue[I].WholeTrack then
      LRange := 'Whole recording'
    else
      LRange := FormatClock(FQueue[I].StartFrame / Max(1, FQueue[I].SampleRate)) + ' → ' +
        FormatClock(FQueue[I].EndFrame / Max(1, FQueue[I].SampleRate));

    LRow := document.createElement('div');
    LRow.className := 'list-row';
    LInfo := document.createElement('div');
    LInfo.innerHTML :=
      '<div class="list-row-title"><span class="cat-badge">' + FQueue[I].Categories + '</span> ' +
      FQueue[I].Title + '</div>' +
      '<div class="list-row-meta">' + LRange + ' · Influence ' + IntToStr(FQueue[I].Influence) + '/16</div>';
    LRow.appendChild(LInfo);

    LBtn := TJSHTMLButtonElement(document.createElement('button'));
    LBtn.setAttribute('type', 'button');
    LBtn.className := 'mini-btn';
    LBtn.setAttribute('aria-label', 'Remove from queue');
    LBtn.innerHTML := SvgIcon('close');
    LBtn.setAttribute('data-idx', IntToStr(I));
    Listen(LBtn, 'click', procedure(AE: TJSEvent)
    begin
      RemoveQueueItem(StrToIntDef(TJSElement(AE.currentTarget).getAttribute('data-idx'), -1));
    end);
    LRow.appendChild(LBtn);
    LHost.appendChild(LRow);
  end;
end;

function TStudioLearnWorkbench.BuildPlaylistFromEntries(const AItems: array of TQueueEntry;
  const AFilterLabel: String): TJSObject;
var
  LItems, LClips, LClasses: TJSArray;
  LItem, LClip: TJSObject;
  LKeyToIdx: TJSObject;
  I, LPos: Integer;
  LKey, LFilter: String;
  LFound: JSValue;
begin
  Result := TJSObject.new;
  Result['format'] := 'pythian.studio.playlist.v1';
  LFilter := Trim(AFilterLabel);
  if LFilter <> '' then
    Result['learning_label'] := LFilter;
  LItems := TJSArray.new;
  Result['items'] := LItems;
  LKeyToIdx := TJSObject.new;

  for I := 0 to High(AItems) do
  begin
    LKey := AItems[I].Kind + ':' + AItems[I].Id;
    LFound := LKeyToIdx[LKey];
    if isNumber(LFound) then
    begin
      LPos := Trunc(Double(LFound));
      LItem := TJSObject(LItems[LPos]);
      if AItems[I].WholeTrack then
        LItem['extent'] := 'whole';
      LClips := TJSArray(LItem['clips']);
    end
    else
    begin
      LItem := TJSObject.new;
      LItem['kind'] := AItems[I].Kind;
      LItem['id'] := AItems[I].Id;
      LItem['snapshot_sha256'] := AItems[I].SnapshotSha;
      LItem['discovery_revision'] := AItems[I].DiscoveryRev;
      LItem['title'] := AItems[I].Title;
      LItem['sample_rate'] := AItems[I].SampleRate;
      LItem['frame_count'] := Trunc(AItems[I].FrameCount);
      LItem['influence'] := AItems[I].Influence;
      if AItems[I].WholeTrack then LItem['extent'] := 'whole'
      else LItem['extent'] := 'clips';
      LClasses := SplitTagsToJson(AItems[I].Categories);
      if LClasses.length > 0 then
        LItem['classifications'] := LClasses;
      LClips := TJSArray.new;
      LItem['clips'] := LClips;
      LKeyToIdx[LKey] := LItems.length;
      LItems.push(LItem);
    end;

    if not AItems[I].WholeTrack then
    begin
      LClip := TJSObject.new;
      LClip['start_frame'] := Trunc(AItems[I].StartFrame);
      LClip['end_frame'] := Trunc(AItems[I].EndFrame);
      LClip['included'] := True;
      LClip['classifications'] := SplitTagsToJson(AItems[I].Categories);
      LClips.push(LClip);
    end;
  end;
end;

procedure TStudioLearnWorkbench.TriggerLibraryDiscover;
var
  LWrite: TJSObject;
  LResp: TJSResponse;
  LJob: TJSObject;
  LErr: String;
begin
  if not FOnline then
  begin
    SetLearnStatus('Native server not connected — unlock LAN session first.', True);
    Exit;
  end;
  SetSlicerNotice('Refreshing local-audio/collections/ metadata…', False);
  SetLearnStatus('Scanning local-audio/collections/ for recordings…', False, True);
  LWrite := TJSObject.new;
  LWrite['format'] := 'pythian.studio.job.write.v1';
  LWrite['job_id'] := 'discover-' + IntToStr(Round(TJSDate.now));
  LWrite['kind'] := 'library_discover';
  try
    LResp := await(TJSResponse, ApiFetch('/api/studio/job', 'POST', TJSJSON.stringify(LWrite)));
    if not LResp.ok then
    begin
      LErr := Trim(String(await(JSValue, LResp.text)));
      SetLearnStatus('Library discovery failed (HTTP ' + IntToStr(LResp.status) + '): ' + LErr, True);
      Exit;
    end;
    LJob := TJSObject(await(JSValue, LResp.json));
    FActiveJobId := JStr(LJob, 'job_id');
    if El('global-job-bar') <> nil then El('global-job-bar').removeAttribute('hidden');
    PollActiveJob;
  except
    on E: Exception do SetLearnStatus('Discovery error: ' + E.Message, True);
  end;
end;

procedure TStudioLearnWorkbench.ResolveStartingPalette(const AItems: array of TQueueEntry;
  out ABass, AChords, ALead: String; out ALevels: TJSArray);
var
  LPal, LHint: String;
  LSel: TJSHTMLSelectElement;
begin
  LPal := 'auto';
  LSel := SelectEl('learn-sound-palette');
  if (LSel <> nil) and (Trim(LSel.value) <> '') then
    LPal := LowerCase(Trim(LSel.value));

  if LPal = 'auto' then
  begin
    LHint := '';
    if Length(AItems) > 0 then
      LHint := LowerCase(AItems[0].Categories + ' ' + AItems[0].Title);
    if (Pos('chill', LHint) > 0) or (Pos('synthwave', LHint) > 0) or
       (Pos('dream', LHint) > 0) or (Pos('vapor', LHint) > 0) then
      LPal := 'chillwave'
    else if (Pos('lofi', LHint) > 0) or (Pos('lo-fi', LHint) > 0) or
            (Pos('chillhop', LHint) > 0) or (Pos('jazz', LHint) > 0) then
      LPal := 'lofi'
    else if (Pos('stoner', LHint) > 0) or (Pos('rock', LHint) > 0) or
            (Pos('metal', LHint) > 0) or (Pos('fuzz', LHint) > 0) or
            (Pos('doom', LHint) > 0) then
      LPal := 'stoner'
    else if (Pos('ambient', LHint) > 0) or (Pos('drone', LHint) > 0) or
            (Pos('pad', LHint) > 0) or (Pos('space', LHint) > 0) then
      LPal := 'ambient'
    else
      LPal := 'mixer';
  end;

  if LPal = 'chillwave' then
  begin
    ABass := 'analog-bass'; AChords := 'unison-pad'; ALead := 'soft-lead';
    ALevels := TJSArray.new(84, 84, 62, 86, 78, 38);
  end
  else if LPal = 'lofi' then
  begin
    ABass := 'sub-bass'; AChords := 'lofi-keys'; ALead := 'electric-piano';
    ALevels := TJSArray.new(82, 86, 60, 70, 64, 34);
  end
  else if LPal = 'stoner' then
  begin
    ABass := 'analog-bass'; AChords := 'unison-pad'; ALead := 'acid-lead';
    ALevels := TJSArray.new(88, 76, 66, 82, 72, 46);
  end
  else if LPal = 'ambient' then
  begin
    ABass := 'sub-bass'; AChords := 'moving-pad'; ALead := 'electric-piano';
    ALevels := TJSArray.new(76, 88, 48, 34, 26, 18);
  end
  else
  begin
    ABass := 'analog-bass'; AChords := 'unison-pad'; ALead := 'soft-lead';
    if Assigned(FPatchProvider) then
    begin
      ABass := FPatchProvider(0);
      AChords := FPatchProvider(1);
      ALead := FPatchProvider(2);
    end;
    ALevels := TJSArray.new(76, 74, 58, 64, 54, 42);
  end;
end;

procedure TStudioLearnWorkbench.DispatchPlaylistLearn(const AItems: array of TQueueEntry;
  const AFilterLabel: String);
var
  LProjWrite, LSavedProj, LJobWrite, LInst, LRespObj: TJSObject;
  LLevels: TJSArray;
  LResp: TJSResponse;
  LProjId, LJobId, LP0, LP1, LP2: String;
  LDurSec, LSeed: Integer;
begin
  if not FOnline then
  begin
    SetLearnStatus('Native server not connected — unlock LAN session first.', True);
    Exit;
  end;
  if Length(AItems) = 0 then
  begin
    SetLearnStatus('Select a recording slice or saved clip first.', True);
    Exit;
  end;
  ClearErrorBanner;
  if El('global-job-bar') <> nil then El('global-job-bar').removeAttribute('hidden');
  SetLearnStatus('Analyzing slice & building 9-provider WFC model…', False, True);

  LProjId := 'learn-' + IntToStr(Round(TJSDate.now));
  LProjWrite := TJSObject.new;
  LProjWrite['format'] := 'pythian.studio.project.write.v1';
  LProjWrite['project_id'] := LProjId;
  LProjWrite['expected_revision'] := 0;
  LProjWrite['name'] := Trim(AItems[0].Categories + ' study');
  LProjWrite['style_intent'] := Trim(AItems[0].Categories);
  LProjWrite['learning_mode'] := 'instrumental';
  LProjWrite['sources'] := TJSArray.new;
  LProjWrite['playlist'] := BuildPlaylistFromEntries(AItems, AFilterLabel);

  try
    LResp := await(TJSResponse, ApiFetch('/api/studio/project', 'POST', TJSJSON.stringify(LProjWrite)));
    if not LResp.ok then
    begin
      if El('global-job-bar') <> nil then El('global-job-bar').setAttribute('hidden', 'hidden');
      SetLearnStatus('Project save failed (HTTP ' + IntToStr(LResp.status) + '): ' +
        Trim(String(await(JSValue, LResp.text))), True);
      Exit;
    end;
    LSavedProj := TJSObject(await(JSValue, LResp.json));

    LDurSec := Max(8, Min(300, StrToIntDef(SelectEl('learn-duration').value, 32)));
    LSeed := StrToIntDef(InputEl('ctrl-seed').value, 2026);
    ResolveStartingPalette(AItems, LP0, LP1, LP2, LLevels);

    LJobId := 'music-' + IntToStr(Round(TJSDate.now)) + '-' + IntToStr(Random(999999));
    LJobWrite := TJSObject.new;
    LJobWrite['format'] := 'pythian.studio.job.write.v1';
    LJobWrite['job_id'] := LJobId;
    LJobWrite['kind'] := 'instrumental_generate';
    LJobWrite['project_id'] := JStr(LSavedProj, 'project_id');
    LJobWrite['project_revision'] := Trunc(JNum(LSavedProj, 'revision', 1));
    LJobWrite['project_snapshot_sha256'] := JStr(LSavedProj, 'snapshot_sha256');
    LJobWrite['duration_ms'] := LDurSec * 1000;
    LJobWrite['seeds'] := SingleIntArray(LSeed);

    LInst := TJSObject.new;
    LInst['tempo_bpm'] := Max(60, Min(200, StrToIntDef(InputEl('ctrl-bpm').value, 116)));
    LInst['tonic'] := Max(0, Min(11, StrToIntDef(SelectEl('ctrl-tonic').value, 0)));
    LInst['cells'] := 16;
    LInst['instruments'] := TJSArray.new(LP0, LP1, LP2);
    LInst['levels'] := LLevels;
    LJobWrite['instrumental'] := LInst;

    LResp := await(TJSResponse, ApiFetch('/api/studio/job', 'POST', TJSJSON.stringify(LJobWrite)));
    if not LResp.ok then
    begin
      if El('global-job-bar') <> nil then El('global-job-bar').setAttribute('hidden', 'hidden');
      SetLearnStatus('Worker rejected job (HTTP ' + IntToStr(LResp.status) + '): ' +
        Trim(String(await(JSValue, LResp.text))), True);
      Exit;
    end;
    LRespObj := TJSObject(await(JSValue, LResp.json));
    FActiveJobId := JStr(LRespObj, 'job_id');
    PollActiveJob;
  except
    on E: Exception do
    begin
      if El('global-job-bar') <> nil then El('global-job-bar').setAttribute('hidden', 'hidden');
      SetLearnStatus('Learn/Generate error: ' + E.Message, True);
    end;
  end;
end;

procedure TStudioLearnWorkbench.LearnCurrentSlicerSlice;
var
  LOne: array of TQueueEntry;
begin
  if FSlicerEntry = nil then
  begin
    SetLearnStatus('Choose a recording in Local Music Library first.', True);
    Exit;
  end;
  SetLength(LOne, 1);
  LOne[0] := MakeSlicerQueueEntry(False);
  DispatchPlaylistLearn(LOne, '');
end;

procedure TStudioLearnWorkbench.LearnSavedClipNow(const AClip: TJSObject);
var
  LRec, LMeta: TJSObject;
  LOne: array of TQueueEntry;
begin
  if AClip = nil then Exit;
  LRec := TJSObject(AClip['recipe']);
  LMeta := TJSObject(AClip['parent_metadata']);
  SetLength(LOne, 1);
  LOne[0].Kind := JStr(LRec, 'parent_kind', 'library');
  LOne[0].Id := JStr(LRec, 'parent_id');
  LOne[0].SnapshotSha := JStr(LRec, 'parent_snapshot_sha256');
  LOne[0].DiscoveryRev := Trunc(JNum(LRec, 'discovery_revision', 0));
  LOne[0].Title := JStr(LMeta, 'title', 'Saved clip');
  LOne[0].SampleRate := Trunc(JNum(LRec, 'sample_rate', 48000));
  LOne[0].FrameCount := JNum(LRec, 'parent_frame_count', 48000);
  LOne[0].Influence := 4;
  LOne[0].WholeTrack := False;
  LOne[0].StartFrame := JNum(LRec, 'start_frame', 0);
  LOne[0].EndFrame := JNum(LRec, 'end_frame', LOne[0].SampleRate);
  LOne[0].Categories := JoinJsonStrings(AClip['classifications']);
  if LOne[0].Categories = '' then LOne[0].Categories := 'Saved clip';
  DispatchPlaylistLearn(LOne, '');
end;

procedure TStudioLearnWorkbench.StartLearnAndSynthesize;
begin
  if Length(FQueue) = 0 then
  begin
    SetLearnStatus('Mix Queue is empty — add clips or tap Learn This Slice.', True);
    Exit;
  end;
  DispatchPlaylistLearn(FQueue, InputEl('learn-category-filter').value);
end;

procedure TStudioLearnWorkbench.SaveQueuedClips;
var
  LProjWrite, LSavedProj, LJobWrite, LRespObj: TJSObject;
  LResp: TJSResponse;
  LProjId, LJobId: String;
  I: Integer;
  LHasClip: Boolean;
begin
  if not FOnline then
  begin
    SetLearnStatus('Native server not connected.', True);
    Exit;
  end;
  LHasClip := False;
  for I := 0 to High(FQueue) do
    if not FQueue[I].WholeTrack then
      LHasClip := True;
  if not LHasClip then
  begin
    SetLearnStatus('Add at least one clip slice to the Mix Queue before saving lossless clips.', True);
    Exit;
  end;
  ClearErrorBanner;
  if El('global-job-bar') <> nil then El('global-job-bar').removeAttribute('hidden');
  SetLearnStatus('Extracting standalone lossless clips…', False, True);
  LProjId := 'clips-' + IntToStr(Round(TJSDate.now));
  LProjWrite := TJSObject.new;
  LProjWrite['format'] := 'pythian.studio.project.write.v1';
  LProjWrite['project_id'] := LProjId;
  LProjWrite['expected_revision'] := 0;
  LProjWrite['name'] := Trim(FQueue[0].Categories + ' clips');
  LProjWrite['style_intent'] := '';
  LProjWrite['learning_mode'] := 'instrumental';
  LProjWrite['sources'] := TJSArray.new;
  LProjWrite['playlist'] := BuildPlaylistFromEntries(FQueue, '');

  try
    LResp := await(TJSResponse, ApiFetch('/api/studio/project', 'POST', TJSJSON.stringify(LProjWrite)));
    if not LResp.ok then
    begin
      if El('global-job-bar') <> nil then El('global-job-bar').setAttribute('hidden', 'hidden');
      SetLearnStatus('Clip project save failed (HTTP ' + IntToStr(LResp.status) + '): ' +
        Trim(String(await(JSValue, LResp.text))), True);
      Exit;
    end;
    LSavedProj := TJSObject(await(JSValue, LResp.json));

    LJobId := 'clip-' + IntToStr(Round(TJSDate.now)) + '-' + IntToStr(Random(999999));
    LJobWrite := TJSObject.new;
    LJobWrite['format'] := 'pythian.studio.job.write.v1';
    LJobWrite['job_id'] := LJobId;
    LJobWrite['kind'] := 'clip_save';
    LJobWrite['project_id'] := JStr(LSavedProj, 'project_id');
    LJobWrite['project_revision'] := Trunc(JNum(LSavedProj, 'revision', 1));
    LJobWrite['project_snapshot_sha256'] := JStr(LSavedProj, 'snapshot_sha256');

    LResp := await(TJSResponse, ApiFetch('/api/studio/job', 'POST', TJSJSON.stringify(LJobWrite)));
    if not LResp.ok then
    begin
      if El('global-job-bar') <> nil then El('global-job-bar').setAttribute('hidden', 'hidden');
      SetLearnStatus('Clip extraction rejected (HTTP ' + IntToStr(LResp.status) + '): ' +
        Trim(String(await(JSValue, LResp.text))), True);
      Exit;
    end;
    LRespObj := TJSObject(await(JSValue, LResp.json));
    FActiveJobId := JStr(LRespObj, 'job_id');
    PollActiveJob;
  except
    on E: Exception do
    begin
      if El('global-job-bar') <> nil then El('global-job-bar').setAttribute('hidden', 'hidden');
      SetLearnStatus('Save clips error: ' + E.Message, True);
    end;
  end;
end;

procedure TStudioLearnWorkbench.StartStyleGenerate(const AStyleId: String;
  const ABlendObj: TJSObject);
var
  LProjWrite, LSavedProj, LJobWrite, LRespObj, LSt: TJSObject;
  LResp: TJSResponse;
  LProjId, LJobId: String;
  LDurMs, LSeed, I: Integer;
begin
  if (not FOnline) or (AStyleId = '') then
  begin
    SetLearnStatus('Choose a saved style while connected to the native server.', True);
    Exit;
  end;
  ClearErrorBanner;
  if El('global-job-bar') <> nil then El('global-job-bar').removeAttribute('hidden');
  SetLearnStatus('Synthesizing from saved WFC style…', False, True);

  LProjId := 'style-run-' + IntToStr(Round(TJSDate.now));
  LProjWrite := TJSObject.new;
  LProjWrite['format'] := 'pythian.studio.project.write.v1';
  LProjWrite['project_id'] := LProjId;
  LProjWrite['expected_revision'] := 0;
  LProjWrite['name'] := 'Saved style generation';
  LProjWrite['style_intent'] := '';
  LProjWrite['learning_mode'] := 'instrumental';
  LProjWrite['sources'] := TJSArray.new;

  try
    LResp := await(TJSResponse, ApiFetch('/api/studio/project', 'POST', TJSJSON.stringify(LProjWrite)));
    if not LResp.ok then
    begin
      if El('global-job-bar') <> nil then El('global-job-bar').setAttribute('hidden', 'hidden');
      SetLearnStatus('Style session save failed (HTTP ' + IntToStr(LResp.status) + '): ' +
        Trim(String(await(JSValue, LResp.text))), True);
      Exit;
    end;
    LSavedProj := TJSObject(await(JSValue, LResp.json));

    LDurMs := Max(8, Min(300, StrToIntDef(SelectEl('learn-duration').value, 32))) * 1000;
    for I := 0 to FStyles.length - 1 do
    begin
      LSt := TJSObject(FStyles[I]);
      if (JStr(LSt, 'id') = AStyleId) and JBool(LSt, 'has_form', False) then
      begin
        if JNum(LSt, 'preferred_duration_ms', 0) >= 2000 then
          LDurMs := Trunc(JNum(LSt, 'preferred_duration_ms', LDurMs));
        Break;
      end;
    end;
    LSeed := StrToIntDef(InputEl('ctrl-seed').value, 2026);
    LJobId := 'music-' + IntToStr(Round(TJSDate.now)) + '-' + IntToStr(Random(999999));

    LJobWrite := TJSObject.new;
    LJobWrite['format'] := 'pythian.studio.job.write.v1';
    LJobWrite['job_id'] := LJobId;
    LJobWrite['kind'] := 'instrumental_style';
    LJobWrite['project_id'] := JStr(LSavedProj, 'project_id');
    LJobWrite['project_revision'] := Trunc(JNum(LSavedProj, 'revision', 1));
    LJobWrite['project_snapshot_sha256'] := JStr(LSavedProj, 'snapshot_sha256');
    LJobWrite['style_id'] := AStyleId;
    if ABlendObj <> nil then
      LJobWrite['style_blend'] := ABlendObj;
    LJobWrite['duration_ms'] := LDurMs;
    LJobWrite['seeds'] := SingleIntArray(LSeed);

    LResp := await(TJSResponse, ApiFetch('/api/studio/job', 'POST', TJSJSON.stringify(LJobWrite)));
    if not LResp.ok then
    begin
      if El('global-job-bar') <> nil then El('global-job-bar').setAttribute('hidden', 'hidden');
      SetLearnStatus('Style job failed (HTTP ' + IntToStr(LResp.status) + '): ' +
        Trim(String(await(JSValue, LResp.text))), True);
      Exit;
    end;
    LRespObj := TJSObject(await(JSValue, LResp.json));
    FActiveJobId := JStr(LRespObj, 'job_id');
    PollActiveJob;
  except
    on E: Exception do
    begin
      if El('global-job-bar') <> nil then El('global-job-bar').setAttribute('hidden', 'hidden');
      SetLearnStatus('Style generation error: ' + E.Message, True);
    end;
  end;
end;

procedure TStudioLearnWorkbench.StartBlendGenerate;
var
  LIdA, LIdB: String;
  LMix, LWLeft, LWRight, LSoundParent, I: Integer;
  LBlend, LRow: TJSObject;
  LProvs, LParts: TJSArray;
begin
  LIdA := SelectEl('blend-style-a').value;
  LIdB := SelectEl('blend-style-b').value;
  if (LIdA = '') or (LIdB = '') then
  begin
    SetLearnStatus('Save at least two styles before blending.', True);
    Exit;
  end;
  LMix := StrToIntDef(InputEl('blend-mix').value, 50);
  LWLeft := Max(1, Round((100 - LMix) / 10.0));
  LWRight := Max(1, Round(LMix / 10.0));
  LSoundParent := StrToIntDef(SelectEl('blend-sound-parent').value, 0);

  LBlend := TJSObject.new;
  LBlend['format'] := 'pythian.studio.blend.v1';
  LBlend['right_style_id'] := LIdB;
  LBlend['base_parent'] := 0;
  LBlend['master_parent'] := LSoundParent;
  LBlend['form_parent'] := 0;
  LBlend['context'] := 0;
  LBlend['union_pitch_ranges'] := True;

  LProvs := TJSArray.new;
  for I := 0 to 8 do
  begin
    LRow := TJSObject.new;
    LRow['left_weight'] := LWLeft;
    LRow['right_weight'] := LWRight;
    LRow['control_parent'] := IfThen(LMix > 50, 1, 0);
    LProvs.push(LRow);
  end;
  LBlend['providers'] := LProvs;

  LParts := TJSArray.new;
  for I := 0 to 5 do
  begin
    LRow := TJSObject.new;
    LRow['instrument_parent'] := LSoundParent;
    LRow['effects_parent'] := LSoundParent;
    LRow['expression_parent'] := IfThen(LMix > 50, 1, 0);
    LParts.push(LRow);
  end;
  LBlend['parts'] := LParts;

  StartStyleGenerate(LIdA, LBlend);
end;

procedure TStudioLearnWorkbench.StartReperform;
var
  LP0, LP1, LP2, LJobId: String;
  LWrite, LRespObj: TJSObject;
  LResp: TJSResponse;
begin
  if (not FOnline) or (FActiveXRay = nil) or not JBool(FActiveXRay, 'can_reperform', False) then
  begin
    SetLearnStatus('Open a completed track on Stage before re-performing.', True);
    Exit;
  end;
  LP0 := SelectEl('reperf-bass').value;
  LP1 := SelectEl('reperf-harmony').value;
  LP2 := SelectEl('reperf-lead').value;

  ClearErrorBanner;
  if El('global-job-bar') <> nil then El('global-job-bar').removeAttribute('hidden');
  SetLearnStatus('Re-performing exact notes through ' + LP0 + ' / ' + LP1 + ' / ' + LP2 + '…', False, True);

  LJobId := 'reperf-' + IntToStr(Round(TJSDate.now)) + '-' + IntToStr(Random(999999));
  LWrite := TJSObject.new;
  LWrite['format'] := 'pythian.studio.job.write.v1';
  LWrite['job_id'] := LJobId;
  LWrite['kind'] := 'instrumental_reperform';
  LWrite['project_id'] := JStr(FActiveXRay, 'project_id');
  LWrite['project_revision'] := Trunc(JNum(FActiveXRay, 'project_revision', 1));
  LWrite['project_snapshot_sha256'] := JStr(FActiveXRay, 'project_snapshot_sha256');
  LWrite['parent_job_id'] := JStr(FActiveXRay, 'job_id');
  LWrite['parent_plan_sha256'] := JStr(FActiveXRay, 'plan_sha256');
  LWrite['instruments'] := TJSArray.new(LP0, LP1, LP2);

  try
    LResp := await(TJSResponse, ApiFetch('/api/studio/job', 'POST', TJSJSON.stringify(LWrite)));
    if not LResp.ok then
    begin
      if El('global-job-bar') <> nil then El('global-job-bar').setAttribute('hidden', 'hidden');
      SetLearnStatus('Re-Perform rejected (HTTP ' + IntToStr(LResp.status) + '): ' +
        Trim(String(await(JSValue, LResp.text))), True);
      Exit;
    end;
    LRespObj := TJSObject(await(JSValue, LResp.json));
    FActiveJobId := JStr(LRespObj, 'job_id');
    PollActiveJob;
  except
    on E: Exception do
    begin
      if El('global-job-bar') <> nil then El('global-job-bar').setAttribute('hidden', 'hidden');
      SetLearnStatus('Re-Perform error: ' + E.Message, True);
    end;
  end;
end;

procedure TStudioLearnWorkbench.StartPassageRegenerate;
var
  LWrite, LEdit, LCtrl, LPartRow, LRespObj: TJSObject;
  LParts, LCtrlParts: TJSArray;
  LResp: TJSResponse;
  LP0, LP1, LP2, LHarm, LRhy: Boolean;
  LMinP, LMaxP, LSeed, I: Integer;
  LFrames: Double;
  LJobId: String;
begin
  if (not FOnline) or (FActiveXRay = nil) or not JBool(FActiveXRay, 'can_regenerate', False) then
  begin
    SetLearnStatus('Open a completed track on Stage before re-solving notes.', True);
    Exit;
  end;
  LP0 := InputEl('regen-p0').checked;
  LP1 := InputEl('regen-p1').checked;
  LP2 := InputEl('regen-p2').checked;
  LHarm := InputEl('regen-harmony').checked;
  LRhy := InputEl('regen-rhythm').checked;
  if not (LP0 or LP1 or LP2 or LHarm or LRhy) then
  begin
    SetLearnStatus('Select at least one part, harmony, or rhythm to re-solve.', True);
    Exit;
  end;
  LMinP := Max(0, Min(127, StrToIntDef(InputEl('regen-min-pitch').value, 0)));
  LMaxP := Max(LMinP, Min(127, StrToIntDef(InputEl('regen-max-pitch').value, 127)));
  LSeed := Max(1, StrToIntDef(InputEl('regen-seed').value, 2027));
  LFrames := Max(1.0, JNum(FActiveXRay, 'music_frames', 48000));

  ClearErrorBanner;
  if El('global-job-bar') <> nil then El('global-job-bar').removeAttribute('hidden');
  SetLearnStatus('Re-solving selected parts through learned WFC graph…', False, True);

  LParts := TJSArray.new(LP0, LP1, LP2, False, False, False);
  LCtrlParts := TJSArray.new;
  for I := 0 to 2 do
  begin
    LPartRow := TJSObject.new;
    if (I = 2) and LP2 then
    begin
      LPartRow['minimum_pitch'] := LMinP;
      LPartRow['maximum_pitch'] := LMaxP;
    end
    else
    begin
      LPartRow['minimum_pitch'] := 0;
      LPartRow['maximum_pitch'] := 127;
    end;
    LPartRow['activity_bias'] := 0;
    LPartRow['velocity_percent'] := 100;
    LPartRow['gate_percent'] := 100;
    LCtrlParts.push(LPartRow);
  end;

  LCtrl := TJSObject.new;
  LCtrl['guide'] := False;
  LCtrl['tonic_bias'] := 0;
  LCtrl['parts'] := LCtrlParts;

  LEdit := TJSObject.new;
  LEdit['start_frame'] := 0;
  LEdit['end_frame'] := Trunc(LFrames);
  LEdit['parts'] := LParts;
  LEdit['harmony'] := LHarm;
  LEdit['rhythm'] := LRhy;
  LEdit['tonic'] := Trunc(JNum(FActiveXRay, 'tonic', 0));
  LEdit['seed'] := LSeed;
  LEdit['controls'] := LCtrl;

  LJobId := 'regen-' + IntToStr(Round(TJSDate.now)) + '-' + IntToStr(Random(999999));
  LWrite := TJSObject.new;
  LWrite['format'] := 'pythian.studio.job.write.v1';
  LWrite['job_id'] := LJobId;
  LWrite['kind'] := 'instrumental_regenerate';
  LWrite['project_id'] := JStr(FActiveXRay, 'project_id');
  LWrite['project_revision'] := Trunc(JNum(FActiveXRay, 'project_revision', 1));
  LWrite['project_snapshot_sha256'] := JStr(FActiveXRay, 'project_snapshot_sha256');
  LWrite['parent_job_id'] := JStr(FActiveXRay, 'job_id');
  LWrite['parent_plan_sha256'] := JStr(FActiveXRay, 'plan_sha256');
  LWrite['note_edit'] := LEdit;

  try
    LResp := await(TJSResponse, ApiFetch('/api/studio/job', 'POST', TJSJSON.stringify(LWrite)));
    if not LResp.ok then
    begin
      if El('global-job-bar') <> nil then El('global-job-bar').setAttribute('hidden', 'hidden');
      SetLearnStatus('Passage Re-Solve rejected (HTTP ' + IntToStr(LResp.status) + '): ' +
        Trim(String(await(JSValue, LResp.text))), True);
      Exit;
    end;
    LRespObj := TJSObject(await(JSValue, LResp.json));
    FActiveJobId := JStr(LRespObj, 'job_id');
    PollActiveJob;
  except
    on E: Exception do
    begin
      if El('global-job-bar') <> nil then El('global-job-bar').setAttribute('hidden', 'hidden');
      SetLearnStatus('Passage Re-Solve error: ' + E.Message, True);
    end;
  end;
end;

procedure TStudioLearnWorkbench.CancelActiveJob;
var
  LBody: TJSObject;
begin
  if (not FOnline) or (FActiveJobId = '') then Exit;
  LBody := TJSObject.new;
  LBody['job_id'] := FActiveJobId;
  try
    await(TJSResponse, ApiFetch('/api/studio/cancel', 'POST', TJSJSON.stringify(LBody)));
    ShowToast('Cancellation requested for ' + FActiveJobId);
  except
  end;
end;

procedure TStudioLearnWorkbench.PollActiveJob;
var
  LResp: TJSResponse;
  LJob: TJSObject;
  LStatus, LStage, LDetail, LKind, LDoneId: String;
begin
  if (not FOnline) or (FActiveJobId = '') then Exit;
  window.clearTimeout(FPollTimer);
  try
    LResp := await(TJSResponse, ApiFetch('/api/studio/job?id=' + encodeURIComponent(FActiveJobId), 'GET', ''));
    if not LResp.ok then Exit;
    LJob := TJSObject(await(JSValue, LResp.json));
    LStatus := JStr(LJob, 'status');
    LStage := StudioStageText(JStr(LJob, 'stage'));
    LDetail := StudioOperationDetail(LJob);
    LKind := JStr(LJob, 'kind');

    if El('global-job-bar') <> nil then El('global-job-bar').removeAttribute('hidden');
    if El('learn-progress-box') <> nil then
    begin
      El('learn-progress-box').innerHTML := '';
      DrawStudioProgress(El('learn-progress-box'), LJob, True);
    end;

    if (LStatus = 'queued') or (LStatus = 'running') then
    begin
      SetLearnStatus(LKind + ' [' + LStatus + ']: ' + LStage +
        IfThen(LDetail <> '', ' · ' + LDetail, ''), False, False);
      FPollTimer := window.setTimeout(procedure begin PollActiveJob; end, 1200);
      Exit;
    end;

    if El('global-job-bar') <> nil then El('global-job-bar').setAttribute('hidden', 'hidden');
    LDoneId := FActiveJobId;
    FActiveJobId := '';
    if LStatus = 'completed' then
    begin
      SetLearnStatus('Completed ' + LKind + ' (' + LDoneId + ')!', False, True);
      if Pos('instrumental_', LKind) = 1 then
        ShowJobResult(LDoneId, True);
      RefreshAll;
    end
    else
    begin
      SetLearnStatus('Job ' + LDoneId + ' ' + LStatus + ': ' +
        JStr(LJob, 'error_message', JStr(LJob, 'error', LStage)), True);
      ShowErrorBanner('Job ' + LStatus + ' · ' + LDoneId,
        JStr(LJob, 'error_message', JStr(LJob, 'error', LStage)));
      if Pos('instrumental_', LKind) = 1 then
        LoadJobXRay(LDoneId);
      RefreshAll;
    end;
  except
    on E: Exception do SetLearnStatus('Job poll error: ' + E.Message, True);
  end;
end;

procedure TStudioLearnWorkbench.LoadJobXRay(const AJobId: String);
var
  LResp: TJSResponse;
  LData: TJSObject;
begin
  if (not FOnline) or (AJobId = '') then Exit;
  try
    LResp := await(TJSResponse, ApiFetch('/api/studio/job-xray?id=' + encodeURIComponent(AJobId), 'GET', ''));
    if not LResp.ok then Exit;
    LData := TJSObject(await(JSValue, LResp.json));
    FActiveXRay := LData;
    if isObject(LData['score']) then
      FActiveScore := TJSObject(LData['score'])
    else
      FActiveScore := nil;
    DrawXRayViews;
  except
  end;
end;

procedure TStudioLearnWorkbench.SetFitDraft(const ARating: String);
var
  LNodes: TJSNodeList;
  I: Integer;
  LB: TJSElement;
begin
  FFitRating := LowerCase(Trim(ARating));
  if (FFitRating <> 'fits') and (FFitRating <> 'close') and (FFitRating <> 'miss') then
    FFitRating := 'unreviewed';
  LNodes := document.querySelectorAll('.fit-btn');
  for I := 0 to LNodes.length - 1 do
  begin
    LB := TJSElement(LNodes.item(I));
    if LB.getAttribute('data-fit') = FFitRating then
      LB.classList.add('active')
    else
      LB.classList.remove('active');
  end;
end;

procedure TStudioLearnWorkbench.RenderProvenanceBar(const AProv: TJSObject);
var
  LStyle, LSrc, LSlice, LFit, LNote: String;
  LBpm: Integer;
begin
  if AProv = nil then Exit;
  LStyle := Trim(JStr(AProv, 'style_name', ''));
  LSrc := Trim(JStr(AProv, 'source_title', ''));
  LSlice := Trim(JStr(AProv, 'slice_label', ''));
  LFit := JStr(AProv, 'fit_rating', 'unreviewed');
  LNote := JStr(AProv, 'fit_note', '');
  LBpm := Trunc(JNum(AProv, 'tempo_bpm', 0));
  if (LBpm <= 0) and (FActiveXRay <> nil) then
    LBpm := Trunc(JNum(FActiveXRay, 'tempo_bpm', 0));

  if El('prov-style-badge') <> nil then
    El('prov-style-badge').textContent := IfThen(LStyle <> '', LStyle, 'Unlabeled');
  if El('prov-source-text') <> nil then
    El('prov-source-text').textContent := IfThen(LSrc <> '', 'Source: ' + LSrc, 'Source: Saved style / direct synthesis');
  if El('prov-slice-badge') <> nil then
  begin
    if LSlice <> '' then
    begin
      El('prov-slice-badge').textContent := 'Slice ' + LSlice;
      El('prov-slice-badge').removeAttribute('hidden');
    end
    else
      El('prov-slice-badge').setAttribute('hidden', 'hidden');
  end;
  if El('prov-bpm-badge') <> nil then
    El('prov-bpm-badge').textContent := IfThen(LBpm > 0, IntToStr(LBpm) + ' BPM', '— BPM');
  if El('prov-fit-pill') <> nil then
  begin
    El('prov-fit-pill').className := FitPillClass(LFit);
    El('prov-fit-pill').textContent := FitRatingLabel(LFit);
  end;
  SetFitDraft(LFit);
  if InputEl('fit-style-input') <> nil then
    InputEl('fit-style-input').value := LStyle;
  if InputEl('fit-note-input') <> nil then
    InputEl('fit-note-input').value := LNote;
end;

procedure TStudioLearnWorkbench.SaveJobFitMeta;
var
  LBody, LProv, LRow: TJSObject;
  LResp: TJSResponse;
  LStyle, LNote: String;
  I: Integer;
begin
  if (not FOnline) or (FResultJobId = '') then
  begin
    SetLearnStatus('Open a completed track on Stage before saving a style-fit review.', True);
    Exit;
  end;
  LStyle := '';
  if InputEl('fit-style-input') <> nil then
    LStyle := Trim(InputEl('fit-style-input').value);
  LNote := '';
  if InputEl('fit-note-input') <> nil then
    LNote := Trim(InputEl('fit-note-input').value);

  LBody := TJSObject.new;
  LBody['job_id'] := FResultJobId;
  LBody['fit_rating'] := FFitRating;
  LBody['style_label'] := LStyle;
  LBody['fit_note'] := LNote;

  try
    LResp := await(TJSResponse, ApiFetch('/api/studio/job-meta', 'POST', TJSJSON.stringify(LBody)));
    if not LResp.ok then
    begin
      SetLearnStatus('Save fit review failed (HTTP ' + IntToStr(LResp.status) + '): ' +
        Trim(String(await(JSValue, LResp.text))), True);
      Exit;
    end;
    LProv := TJSObject(await(JSValue, LResp.json));
    if FActiveXRay <> nil then
      FActiveXRay['provenance'] := LProv;
    for I := 0 to FJobs.length - 1 do
    begin
      LRow := TJSObject(FJobs[I]);
      if JStr(LRow, 'job_id') = FResultJobId then
      begin
        LRow['provenance'] := LProv;
        Break;
      end;
    end;
    RenderProvenanceBar(LProv);
    DrawJobsList;
    ShowToast('Saved fit review (' + FitRatingLabel(JStr(LProv, 'fit_rating', 'unreviewed')) +
      ') for ' + JStr(LProv, 'display_title', FResultJobId));
  except
    on E: Exception do
      SetLearnStatus('Save fit review error: ' + E.Message, True);
  end;
end;

procedure TStudioLearnWorkbench.DrawXRayViews;
var
  LExt, LGraph, LProv: TJSObject;
  LProvs, LInsts, LSamps: TJSArray;
  LHost, LCard: TJSElement;
  I, J: Integer;
  LH, LChips, LPerfTxt: String;
  LHasOrig: Boolean;
  LBeforeId: String;
begin
  if FActiveXRay = nil then Exit;

  // 0. Source Clip, Slice, Style & Fit Provenance Bar
  if isObject(FActiveXRay['provenance']) then
    RenderProvenanceBar(TJSObject(FActiveXRay['provenance']));

  // 1. Update Original / Before / After compare buttons
  LHasOrig := JBool(FActiveXRay, 'has_original_reference', False);
  LBeforeId := JStr(FActiveXRay, 'before_job_id', '');
  if El('btn-cmp-orig') <> nil then
    TJSHTMLButtonElement(El('btn-cmp-orig')).disabled := not LHasOrig;
  if El('btn-cmp-before') <> nil then
    TJSHTMLButtonElement(El('btn-cmp-before')).disabled := (LBeforeId = '');

  // 2. Sync Quick Re-Perform patch selects to this track's actual instruments
  if isArray(FActiveXRay['instruments']) then
  begin
    LInsts := TJSArray(FActiveXRay['instruments']);
    if (LInsts.length >= 3) then
    begin
      if SelectEl('reperf-bass') <> nil then SelectEl('reperf-bass').value := String(LInsts[0]);
      if SelectEl('reperf-harmony') <> nil then SelectEl('reperf-harmony').value := String(LInsts[1]);
      if SelectEl('reperf-lead') <> nil then SelectEl('reperf-lead').value := String(LInsts[2]);
    end;
  end;

  // 3. Stage 3-Pill X-Ray Health Strip
  if isObject(FActiveXRay['extraction']) then
  begin
    LExt := TJSObject(FActiveXRay['extraction']);
    LH := JStr(LExt, 'health', 'ok');
    if El('xray-ext-badge') <> nil then
    begin
      El('xray-ext-badge').className := HealthDotClass(LH);
      El('xray-ext-badge').textContent := HealthDotText(LH);
    end;
    if El('xray-ext-text') <> nil then
      El('xray-ext-text').textContent := JStr(LExt, 'diagnosis', 'No extraction data.');
  end;

  if isObject(FActiveXRay['wfc_graph']) then
  begin
    LGraph := TJSObject(FActiveXRay['wfc_graph']);
    LH := JStr(LGraph, 'health', 'ok');
    if El('xray-wfc-badge') <> nil then
    begin
      El('xray-wfc-badge').className := HealthDotClass(LH);
      El('xray-wfc-badge').textContent := HealthDotText(LH);
    end;
    if El('xray-wfc-text') <> nil then
      El('xray-wfc-text').textContent := JStr(LGraph, 'diagnosis', 'Inspect learned graph.');
    if El('xray-graph-summary') <> nil then
      El('xray-graph-summary').textContent := JStr(LGraph, 'diagnosis', '');
    if El('xray-graph-badge') <> nil then
      El('xray-graph-badge').textContent :=
        IntToStr(Trunc(JNum(LGraph, 'provider_count', 0))) + ' providers · ' +
        IntToStr(Trunc(JNum(LGraph, 'total_tokens', 0))) + ' tokens';

    // 4. Render 9-Provider WFC X-Ray Grid
    LHost := El('xray-providers-grid');
    if (LHost <> nil) and isArray(LGraph['providers']) then
    begin
      LHost.innerHTML := '';
      LProvs := TJSArray(LGraph['providers']);
      if LProvs.length = 0 then
        LHost.innerHTML := '<p class="muted">This track was generated from a saved style archive (see Styles &amp; Blend for parent lineage).</p>'
      else
        for I := 0 to LProvs.length - 1 do
        begin
          LProv := TJSObject(LProvs[I]);
          LH := JStr(LProv, 'health', 'ok');
          LChips := '';
          if isArray(LProv['samples']) then
          begin
            LSamps := TJSArray(LProv['samples']);
            for J := 0 to LSamps.length - 1 do
              LChips := LChips + '<span class="xray-chip">' + String(LSamps[J]) + '</span>';
          end;
          LCard := document.createElement('div');
          LCard.className := 'xray-prov-card' + IfThen(LH = 'single', ' is-single', '');
          LCard.innerHTML :=
            '<div class="xray-prov-head">' +
            '<span class="xray-prov-title">' + JStr(LProv, 'key') + '</span>' +
            '<span class="' + HealthDotClass(LH) + '">' + HealthDotText(LH) + '</span>' +
            '</div>' +
            '<div class="xray-prov-stats">' +
            IntToStr(Trunc(JNum(LProv, 'tokens', 0))) + ' tokens · ' +
            IntToStr(Trunc(JNum(LProv, 'states', 0))) + ' states · ' +
            IntToStr(Trunc(JNum(LProv, 'start_states', 0))) + ' start / ' +
            IntToStr(Trunc(JNum(LProv, 'end_states', 0))) + ' end</div>' +
            '<div class="xray-token-chips">' + LChips + '</div>';
          LHost.appendChild(LCard);
        end;
    end;
  end;

  // 5. Performance summary pill
  LPerfTxt := '';
  if isArray(FActiveXRay['instruments']) and (TJSArray(FActiveXRay['instruments']).length >= 3) then
    LPerfTxt := String(TJSArray(FActiveXRay['instruments'])[0]) + ' · ' +
      String(TJSArray(FActiveXRay['instruments'])[1]) + ' · ' +
      String(TJSArray(FActiveXRay['instruments'])[2]) + ' + 3 drums';
  if JNum(FActiveXRay, 'music_frames', 0) > 0 then
    LPerfTxt := LPerfTxt + ' (' +
      FormatClock(JNum(FActiveXRay, 'music_frames', 0) / Max(1.0, JNum(FActiveXRay, 'sample_rate', 24000))) +
      ' @ ' + IntToStr(Trunc(JNum(FActiveXRay, 'sample_rate', 24000)) div 1000) + ' kHz)';
  if El('xray-perf-text') <> nil then
    El('xray-perf-text').textContent := LPerfTxt;
  if El('xray-perf-badge') <> nil then
  begin
    El('xray-perf-badge').className := HealthDotClass(IfThen(JStr(FActiveXRay, 'status') = 'completed', 'ok', 'err'));
    El('xray-perf-badge').textContent := IfThen(JStr(FActiveXRay, 'status') = 'completed', '6 STEMS', 'ERR');
  end;

  // 6. Draw Unified Stage Piano Roll from real decoded decision journal!
  if El('learned-score-meta') <> nil then
    El('learned-score-meta').textContent :=
      'Showing ' + IntToStr(Trunc(JNum(FActiveScore, 'preview_cells', 0))) + ' of ' +
      IntToStr(Trunc(JNum(FActiveXRay, 'total_cells', 0))) + ' WFC cells · ' +
      IntToStr(Trunc(JNum(FActiveXRay, 'tempo_bpm', 116))) + ' BPM · Seed ' +
      IntToStr(Trunc(JNum(FActiveXRay, 'seed', 0)));
  DrawJobPianoRoll(CanvasEl('learned-piano-canvas'), FActiveScore, 0, FResultPart);
end;

procedure TStudioLearnWorkbench.ShowJobResult(const AJobId: String; const ASwitchToStage: Boolean);
var
  LSel: TJSHTMLSelectElement;
begin
  if AJobId = '' then Exit;
  FResultJobId := AJobId;
  FActiveCompare := 'after';
  if El('stage-learned-empty') <> nil then El('stage-learned-empty').setAttribute('hidden', 'hidden');
  if El('learn-result-box') <> nil then El('learn-result-box').removeAttribute('hidden');
  if El('learn-result-id') <> nil then El('learn-result-id').textContent := AJobId;
  LSel := SelectEl('stage-job-select');
  if LSel <> nil then LSel.value := AJobId;
  if ASwitchToStage then
  begin
    GoMainTab('compose');
    SwitchStageMode('learned');
  end;
  PlayCompareSlot('after');
  LoadJobXRay(AJobId);
end;

procedure TStudioLearnWorkbench.PlayCompareSlot(const ASlot: String);
var
  LBeforeId, LTargetJob, LLabel: String;
  LTargetPart: Integer;
begin
  if FResultJobId = '' then Exit;
  FActiveCompare := ASlot;
  if El('btn-cmp-orig') <> nil then
    if ASlot = 'orig' then El('btn-cmp-orig').classList.add('active') else El('btn-cmp-orig').classList.remove('active');
  if El('btn-cmp-before') <> nil then
    if ASlot = 'before' then El('btn-cmp-before').classList.add('active') else El('btn-cmp-before').classList.remove('active');
  if El('btn-cmp-after') <> nil then
    if ASlot = 'after' then El('btn-cmp-after').classList.add('active') else El('btn-cmp-after').classList.remove('active');

  if ASlot = 'orig' then
  begin
    LTargetJob := FResultJobId;
    LTargetPart := 7;
    LLabel := 'Auditioning Original source recording slice (' + FResultJobId + ').';
    FResultPart := 7;
    LoadAudioViaFetch(True, '/api/studio/instrumental-audio?job=' + encodeURIComponent(LTargetJob) +
      '&part=' + IntToStr(LTargetPart), LLabel, True);
  end
  else if ASlot = 'before' then
  begin
    LBeforeId := JStr(FActiveXRay, 'before_job_id', '');
    if LBeforeId = '' then Exit;
    FResultPart := 6;
    LoadAudioViaFetch(True, '/api/studio/instrumental-audio?job=' + encodeURIComponent(LBeforeId) + '&part=6',
      'Auditioning Before parent track (' + LBeforeId + ').', True);
  end
  else
    PlayResultPart(6, False);
end;

procedure TStudioLearnWorkbench.PlayResultPart(const APart: Integer; const AAutoPlay: Boolean);
const
  CPartNames: array[0..7] of String = (
    'Bass', 'Chords', 'Lead', 'Kick', 'Snare', 'Hat', 'Full Mix', 'Original Reference');
var
  LNodes: TJSNodeList;
  I: Integer;
  LUrl, LPartLabel: String;
begin
  if FResultJobId = '' then Exit;
  FResultPart := APart;
  LNodes := document.querySelectorAll('.part-play-btn');
  for I := 0 to LNodes.length - 1 do
    if StrToIntDef(TJSElement(LNodes.item(I)).getAttribute('data-part'), -1) = APart then
      TJSElement(LNodes.item(I)).classList.add('active')
    else
      TJSElement(LNodes.item(I)).classList.remove('active');
  if (APart >= 0) and (APart <= 7) then
    LPartLabel := CPartNames[APart]
  else
    LPartLabel := 'Part ' + IntToStr(APart);
  LUrl := '/api/studio/instrumental-audio?job=' + encodeURIComponent(FResultJobId) +
    '&part=' + IntToStr(APart);
  if FActiveScore <> nil then
    DrawJobPianoRoll(CanvasEl('learned-piano-canvas'), FActiveScore, 0, FResultPart);
  LoadAudioViaFetch(True, LUrl, 'Loaded ' + LPartLabel + ' (' + FResultJobId + ').', AAutoPlay);
end;

procedure TStudioLearnWorkbench.TickPlayhead;
var
  LAudio: TJSHTMLAudioElement;
  LFrac: Double;
begin
  if FActiveScore = nil then Exit;
  LAudio := AudioEl('learn-result-audio');
  if (LAudio = nil) or LAudio.paused or (LAudio.duration <= 0) or IsNaN(LAudio.duration) then Exit;
  LFrac := LAudio.currentTime / LAudio.duration;
  DrawJobPianoRoll(CanvasEl('learned-piano-canvas'), FActiveScore, LFrac, FResultPart);
end;

procedure TStudioLearnWorkbench.SaveResultAsStyle;
var
  LName: String;
  LWrite: TJSObject;
  LResp: TJSResponse;
begin
  if (not FOnline) or (FResultJobId = '') then
  begin
    SetLearnStatus('Open a finished synthesized track before saving its style.', True);
    Exit;
  end;
  LName := Trim(InputEl('save-style-name').value);
  if LName = '' then
  begin
    SetLearnStatus('Enter a style name (e.g. "Stoner Rock v1").', True);
    Exit;
  end;
  LWrite := TJSObject.new;
  LWrite['format'] := 'pythian.studio.style.write.v1';
  LWrite['name'] := LName;
  LWrite['job_id'] := FResultJobId;
  try
    LResp := await(TJSResponse, ApiFetch('/api/studio/style', 'POST', TJSJSON.stringify(LWrite)));
    if not LResp.ok then
    begin
      SetLearnStatus('Save style failed (HTTP ' + IntToStr(LResp.status) + '): ' +
        Trim(String(await(JSValue, LResp.text))), True);
      Exit;
    end;
    InputEl('save-style-name').value := '';
    SetLearnStatus('Saved reusable learned style "' + LName + '"!', False, True);
    RefreshAll;
  except
    on E: Exception do SetLearnStatus('Save style error: ' + E.Message, True);
  end;
end;

procedure TStudioLearnWorkbench.DrawStylesList;
var
  LHost, LRow, LInfo: TJSElement;
  LBtn: TJSHTMLButtonElement;
  LSelA, LSelB: TJSHTMLSelectElement;
  LOpt: TJSHTMLOptionElement;
  LItem: TJSObject;
  I: Integer;
  LId, LName: String;
begin
  LHost := El('styles-list');
  if LHost = nil then Exit;
  LHost.innerHTML := '';
  LSelA := SelectEl('blend-style-a');
  LSelB := SelectEl('blend-style-b');
  if LSelA <> nil then LSelA.innerHTML := '';
  if LSelB <> nil then LSelB.innerHTML := '';

  El('styles-count').textContent := IntToStr(FStyles.length) + ' styles';
  if El('subtab-styles-badge') <> nil then
    El('subtab-styles-badge').textContent := IntToStr(FStyles.length);
  if FStyles.length = 0 then
  begin
    LHost.innerHTML := '<p class="muted">No saved learned styles yet. Learn from a recording in Samples and save it from Stage.</p>';
    Exit;
  end;

  for I := 0 to FStyles.length - 1 do
  begin
    LItem := TJSObject(FStyles[I]);
    LId := JStr(LItem, 'id');
    LName := JStr(LItem, 'name', 'Saved style');

    if LSelA <> nil then
    begin
      LOpt := TJSHTMLOptionElement(document.createElement('option'));
      LOpt.value := LId; LOpt.textContent := LName;
      LSelA.appendChild(LOpt);
    end;
    if LSelB <> nil then
    begin
      LOpt := TJSHTMLOptionElement(document.createElement('option'));
      LOpt.value := LId; LOpt.textContent := LName;
      LSelB.appendChild(LOpt);
    end;

    LRow := document.createElement('div');
    LRow.className := 'list-row';
    LInfo := document.createElement('div');
    LInfo.innerHTML :=
      '<div class="list-row-title">' + LName + '</div>' +
      '<div class="list-row-meta">' + IntToStr(Trunc(JNum(LItem, 'provider_count', 9))) +
      ' WFC providers · ' + IntToStr(Trunc(JNum(LItem, 'source_count', 1))) + ' source(s) · ' +
      FormatFloat('0.0', JNum(LItem, 'bytes', 0) / 1024.0) + ' KiB</div>';
    LRow.appendChild(LInfo);

    LBtn := TJSHTMLButtonElement(document.createElement('button'));
    LBtn.setAttribute('type', 'button');
    LBtn.className := 'btn btn-accent';
    LBtn.innerHTML := SvgIcon('spark') + ' Generate';
    LBtn.setAttribute('data-style-id', LId);
    Listen(LBtn, 'click', procedure(AE: TJSEvent)
    begin
      StartStyleGenerate(TJSElement(AE.currentTarget).getAttribute('data-style-id'), nil);
    end);
    LRow.appendChild(LBtn);
    LHost.appendChild(LRow);
  end;
  if (LSelB <> nil) and (FStyles.length > 1) then
    LSelB.selectedIndex := 1;
end;

procedure TStudioLearnWorkbench.DrawJobsList;
var
  LHost, LRow, LInfo, LActions: TJSElement;
  LBtn: TJSHTMLButtonElement;
  LSel, LStyleSel: TJSHTMLSelectElement;
  LOpt: TJSHTMLOptionElement;
  LItem, LProv, LSeenStyles: TJSObject;
  LTags: TJSArray;
  I, J, LShown: Integer;
  LKind, LStatus, LDetail, LId, LDisp, LSrc, LSlice, LStyle, LFit, LNote, LInstStr, LErrMsg, LHay, LQ: String;
  LIsInst, LStyleMatch, LHasFilter: Boolean;
  procedure CollectStyle(const AStr: String);
  var
    S, LK: String;
    LO: TJSHTMLOptionElement;
  begin
    S := Trim(AStr);
    if (S = '') or (LStyleSel = nil) then Exit;
    LK := LowerCase(S);
    if isBoolean(LSeenStyles[LK]) then Exit;
    LSeenStyles[LK] := True;
    LO := TJSHTMLOptionElement(document.createElement('option'));
    LO.value := LK;
    LO.textContent := S;
    LStyleSel.appendChild(LO);
  end;
begin
  LHost := El('jobs-list');
  LSel := SelectEl('stage-job-select');
  LStyleSel := SelectEl('jobs-filter-style');
  if LSel <> nil then LSel.innerHTML := '';
  if LHost <> nil then LHost.innerHTML := '';

  // Populate Style filter dropdown from all discovered job styles
  if LStyleSel <> nil then
  begin
    LStyleSel.innerHTML := '<option value="">All Styles</option>';
    LSeenStyles := TJSObject.new;
    for I := FJobs.length - 1 downto 0 do
    begin
      LItem := TJSObject(FJobs[I]);
      if isObject(LItem['provenance']) then
      begin
        LProv := TJSObject(LItem['provenance']);
        CollectStyle(JStr(LProv, 'style_name', ''));
        if isArray(LProv['style_tags']) then
        begin
          LTags := TJSArray(LProv['style_tags']);
          for J := 0 to LTags.length - 1 do
            if isString(LTags[J]) then CollectStyle(String(LTags[J]));
        end;
      end;
    end;
    LStyleSel.value := FJobsStyleFilter;
  end;

  if FJobs.length = 0 then
  begin
    if El('jobs-count') <> nil then El('jobs-count').textContent := '0 jobs';
    if LHost <> nil then LHost.innerHTML := '<p class="muted">No worker jobs recorded yet.</p>';
    Exit;
  end;

  LHasFilter := (FJobsStyleFilter <> '') or (FJobsFitFilter <> '') or (FJobsSearchFilter <> '');
  LQ := LowerCase(FJobsSearchFilter);
  LShown := 0;

  for I := FJobs.length - 1 downto Max(0, FJobs.length - 50) do
  begin
    LItem := TJSObject(FJobs[I]);
    LId := JStr(LItem, 'job_id');
    LKind := JStr(LItem, 'kind', 'job');
    LStatus := JStr(LItem, 'status', '');
    LDetail := StudioOperationDetail(LItem);
    LIsInst := Pos('instrumental_', LKind) = 1;

    LProv := nil;
    if isObject(LItem['provenance']) then
      LProv := TJSObject(LItem['provenance']);

    LDisp := JStr(LProv, 'display_title', LKind + ' · ' + LId);
    LSrc := JStr(LProv, 'source_title', '');
    LSlice := JStr(LProv, 'slice_label', '');
    LStyle := JStr(LProv, 'style_name', '');
    LFit := JStr(LProv, 'fit_rating', 'unreviewed');
    LNote := JStr(LProv, 'fit_note', '');
    LErrMsg := Trim(JStr(LItem, 'error_message', JStr(LItem, 'error', '')));
    LInstStr := '';
    if (LProv <> nil) and isArray(LProv['instruments']) then
      LInstStr := JoinJsonStrings(LProv['instruments']);

    // Stage track picker always shows every completed instrumental track with human-readable title
    if (LSel <> nil) and (LStatus = 'completed') and LIsInst then
    begin
      LOpt := TJSHTMLOptionElement(document.createElement('option'));
      LOpt.value := LId;
      if LFit <> 'unreviewed' then
        LOpt.textContent := LDisp + ' · ' + FitRatingLabel(LFit)
      else
        LOpt.textContent := LDisp;
      LSel.appendChild(LOpt);
    end;

    // Apply Reviews & Jobs organization filters
    if FJobsStyleFilter <> '' then
    begin
      if not LIsInst then Continue;
      LStyleMatch := SameText(LStyle, FJobsStyleFilter);
      if (not LStyleMatch) and (LProv <> nil) and isArray(LProv['style_tags']) then
      begin
        LTags := TJSArray(LProv['style_tags']);
        for J := 0 to LTags.length - 1 do
          if isString(LTags[J]) and SameText(String(LTags[J]), FJobsStyleFilter) then
          begin
            LStyleMatch := True;
            Break;
          end;
      end;
      if not LStyleMatch then Continue;
    end;

    if FJobsFitFilter <> '' then
    begin
      if (not LIsInst) or (LFit <> FJobsFitFilter) then Continue;
    end;

    if LQ <> '' then
    begin
      LHay := LowerCase(LDisp + ' ' + LSrc + ' ' + LSlice + ' ' + LStyle + ' ' +
        LNote + ' ' + LInstStr + ' ' + LId + ' ' + LKind);
      if (LProv <> nil) and isArray(LProv['style_tags']) then
        LHay := LHay + ' ' + LowerCase(JoinJsonStrings(LProv['style_tags']));
      if Pos(LQ, LHay) = 0 then Continue;
    end;

    Inc(LShown);
    if LHost <> nil then
    begin
      LRow := document.createElement('div');
      LRow.className := 'list-row';
      LInfo := document.createElement('div');
      if LIsInst and (LProv <> nil) then
      begin
        LInfo.innerHTML :=
          '<div class="list-row-title">' + EscapeHtml(LDisp) + ' ' +
          '<span class="' + FitPillClass(LFit) + '">' + FitRatingLabel(LFit) + '</span>' +
          IfThen(LStatus <> 'completed', ' <span class="cat-badge">' + EscapeHtml(LStatus) + '</span>', '') +
          '</div>' +
          '<div class="list-row-meta">' +
          IfThen(LSrc <> '', EscapeHtml(LSrc) + ' · ', '') +
          IfThen(LSlice <> '', 'Slice ' + EscapeHtml(LSlice) + ' · ', '') +
          IfThen(LInstStr <> '', EscapeHtml(LInstStr) + ' · ', '') +
          EscapeHtml(LId) + '</div>' +
          IfThen(LNote <> '', '<div class="job-note-line">“' + EscapeHtml(LNote) + '”</div>', '') +
          IfThen(LErrMsg <> '', '<div class="job-error-line">' + EscapeHtml(LErrMsg) + '</div>', '');
      end
      else
      begin
        LInfo.innerHTML :=
          '<div class="list-row-title">' + EscapeHtml(LKind) + ' · <span class="cat-badge">' + EscapeHtml(LStatus) + '</span></div>' +
          '<div class="list-row-meta">' + EscapeHtml(LId) + ' · ' + EscapeHtml(StudioStageText(JStr(LItem, 'stage'))) +
          IfThen(LDetail <> '', ' · ' + EscapeHtml(LDetail), '') + '</div>' +
          IfThen(LErrMsg <> '', '<div class="job-error-line">' + EscapeHtml(LErrMsg) + '</div>', '');
      end;
      LRow.appendChild(LInfo);

      LActions := document.createElement('div');
      LActions.className := 'row-actions';
      if (LStatus = 'completed') and LIsInst then
      begin
        LBtn := TJSHTMLButtonElement(document.createElement('button'));
        LBtn.setAttribute('type', 'button');
        LBtn.className := 'btn btn-accent';
        LBtn.innerHTML := SvgIcon('waveform') + ' Open on Stage';
        LBtn.setAttribute('data-job-id', LId);
        Listen(LBtn, 'click', procedure(AE: TJSEvent)
        begin
          ShowJobResult(TJSElement(AE.currentTarget).getAttribute('data-job-id'), True);
        end);
        LActions.appendChild(LBtn);
      end;
      LRow.appendChild(LActions);
      LHost.appendChild(LRow);
    end;
  end;

  if El('jobs-count') <> nil then
  begin
    if LHasFilter then
      El('jobs-count').textContent := IntToStr(LShown) + ' / ' + IntToStr(FJobs.length) + ' shown'
    else
      El('jobs-count').textContent := IntToStr(FJobs.length) + ' jobs';
  end;
  if (LHost <> nil) and (LShown = 0) then
    LHost.innerHTML := '<p class="muted">No generations match the active style/fit filters.</p>';
  if (LSel <> nil) and (FResultJobId <> '') then
    LSel.value := FResultJobId;
end;

procedure TStudioLearnWorkbench.DrawReviewsList;
var
  LHost, LRow, LInfo, LNavBadge, LSubBadge: TJSElement;
  LItem: TJSObject;
  I, LPending: Integer;
  LStatus, LQ, LId: String;
begin
  LHost := El('inline-reviews-list');
  LPending := 0;
  for I := 0 to FReviews.length - 1 do
  begin
    LItem := TJSObject(FReviews[I]);
    if JStr(LItem, 'status', 'pending') <> 'answered' then
      Inc(LPending);
  end;
  if El('reviews-count') <> nil then
    El('reviews-count').textContent := IntToStr(LPending) + ' pending';
  LSubBadge := El('subtab-reviews-badge');
  if LSubBadge <> nil then LSubBadge.textContent := IntToStr(LPending);
  LNavBadge := El('nav-review-badge');
  if LNavBadge <> nil then
  begin
    LNavBadge.textContent := IntToStr(LPending);
    if LPending > 0 then LNavBadge.removeAttribute('hidden')
    else LNavBadge.setAttribute('hidden', 'hidden');
  end;
  if LHost = nil then Exit;
  LHost.innerHTML := '';
  if LPending = 0 then
  begin
    LHost.innerHTML := '<p class="muted">All listening reviews are up to date.</p>';
    Exit;
  end;
  for I := 0 to FReviews.length - 1 do
  begin
    LItem := TJSObject(FReviews[I]);
    LStatus := JStr(LItem, 'status', 'pending');
    if LStatus = 'answered' then Continue;
    LId := JStr(LItem, 'id');
    LQ := JStr(LItem, 'question', 'Listening review');
    LRow := document.createElement('div');
    LRow.className := 'list-row';
    LInfo := document.createElement('div');
    LInfo.innerHTML :=
      '<div class="list-row-title">' + LQ + '</div>' +
      '<div class="list-row-meta">' + LId + ' · ' + JStr(LItem, 'kind', 'single') + '</div>';
    LRow.appendChild(LInfo);
    LRow.innerHTML := LRow.innerHTML +
      '<a class="btn btn-accent" href="listen.html?request=' + encodeURIComponent(LId) + '">' +
      SvgIcon('headphones') + ' Review</a>';
    LHost.appendChild(LRow);
  end;
end;

procedure TStudioLearnWorkbench.BindUI;
var
  LNodes: TJSNodeList;
  I: Integer;
begin
  // Mode & sub-panel segmented switchers
  LNodes := document.querySelectorAll('[data-stage-mode]');
  for I := 0 to LNodes.length - 1 do
    Listen(TJSElement(LNodes.item(I)), 'click', procedure(AE: TJSEvent)
    begin
      SwitchStageMode(TJSElement(AE.currentTarget).getAttribute('data-stage-mode'));
    end);

  LNodes := document.querySelectorAll('[data-graph-mode]');
  for I := 0 to LNodes.length - 1 do
    Listen(TJSElement(LNodes.item(I)), 'click', procedure(AE: TJSEvent)
    begin
      SwitchGraphMode(TJSElement(AE.currentTarget).getAttribute('data-graph-mode'));
    end);

  LNodes := document.querySelectorAll('[data-synth-sub]');
  for I := 0 to LNodes.length - 1 do
    Listen(TJSElement(LNodes.item(I)), 'click', procedure(AE: TJSEvent)
    begin
      SwitchSynthSub(TJSElement(AE.currentTarget).getAttribute('data-synth-sub'));
    end);

  // Stage quick cross-navigation & empty hero actions
  Listen(El('btn-empty-go-samples'), 'click', procedure(AE: TJSEvent) begin GoMainTab('library'); end);
  Listen(El('btn-empty-go-styles'), 'click', procedure(AE: TJSEvent) begin GoMainTab('synth'); SwitchSynthSub('styles'); end);
  Listen(El('btn-empty-go-sandbox'), 'click', procedure(AE: TJSEvent) begin SwitchStageMode('sandbox'); end);
  Listen(El('btn-stage-to-samples'), 'click', procedure(AE: TJSEvent) begin GoMainTab('library'); end);
  Listen(El('btn-stage-to-blend'), 'click', procedure(AE: TJSEvent) begin GoMainTab('synth'); SwitchSynthSub('styles'); end);
  Listen(El('btn-stage-to-resolve'), 'click', procedure(AE: TJSEvent) begin GoMainTab('graph'); SwitchGraphMode('xray'); end);
  Listen(El('xray-wfc-card'), 'click', procedure(AE: TJSEvent) begin GoMainTab('graph'); SwitchGraphMode('xray'); end);

  // Stage track switcher & Original/Before/After compare
  Listen(El('stage-job-select'), 'change', procedure(AE: TJSEvent)
  var
    LId: String;
  begin
    LId := SelectEl('stage-job-select').value;
    if LId <> '' then ShowJobResult(LId, False);
  end);
  Listen(El('btn-cmp-orig'), 'click', procedure(AE: TJSEvent) begin PlayCompareSlot('orig'); end);
  Listen(El('btn-cmp-before'), 'click', procedure(AE: TJSEvent) begin PlayCompareSlot('before'); end);
  Listen(El('btn-cmp-after'), 'click', procedure(AE: TJSEvent) begin PlayCompareSlot('after'); end);

  // Re-Perform (same notes, new patches) & Passage Re-Solve (WFC regenerate)
  Listen(El('btn-reperform'), 'click', procedure(AE: TJSEvent) begin StartReperform; end);
  Listen(El('btn-regen-passage'), 'click', procedure(AE: TJSEvent) begin StartPassageRegenerate; end);

  // Library, Slicer, 1-Tap Learn, and Multi-Clip Queue
  Listen(El('btn-discover-lib'), 'click', procedure(AE: TJSEvent) begin TriggerLibraryDiscover; end);
  Listen(El('btn-slicer-rediscover'), 'click', procedure(AE: TJSEvent) begin TriggerLibraryDiscover; end);
  Listen(El('btn-slicer-learn-now'), 'click', procedure(AE: TJSEvent) begin LearnCurrentSlicerSlice; end);
  Listen(El('btn-slicer-audition'), 'click', procedure(AE: TJSEvent) begin AuditionSlicerRange; end);
  Listen(El('btn-slicer-add-clip'), 'click', procedure(AE: TJSEvent) begin AddSlicerToQueue(False); end);
  Listen(El('btn-slicer-add-whole'), 'click', procedure(AE: TJSEvent) begin AddSlicerToQueue(True); end);
  Listen(El('btn-toggle-queue'), 'click', procedure(AE: TJSEvent)
  var
    LCard: TJSElement;
  begin
    LCard := El('learning-queue-card');
    if LCard = nil then Exit;
    if LCard.hasAttribute('hidden') then
    begin
      LCard.removeAttribute('hidden');
      TJSHTMLElement(LCard).scrollIntoView(True);
    end
    else
      LCard.setAttribute('hidden', 'hidden');
  end);

  Listen(El('slicer-pos-slider'), 'input', procedure(AE: TJSEvent)
  var
    LFrames, LSpan, LStart: Double;
  begin
    if FSlicerEntry = nil then Exit;
    LFrames := Max(1.0, JNum(FSlicerEntry, 'frame_count', 48000));
    LSpan := Max(1.0, FSlicerSelEnd - FSlicerSelStart);
    LStart := (StrToFloatDef(InputEl('slicer-pos-slider').value, 0) / 1000.0) * Max(0, LFrames - LSpan);
    FSlicerSelStart := LStart;
    FSlicerSelEnd := Min(LFrames, LStart + LSpan);
    UpdateSlicerReadouts;
  end);

  Listen(El('slicer-start'), 'change', procedure(AE: TJSEvent)
  var
    LSec, LRate, LFrames: Double;
  begin
    if (FSlicerEntry = nil) or not ParseClockSeconds(InputEl('slicer-start').value, LSec) then Exit;
    LRate := Max(1.0, JNum(FSlicerEntry, 'sample_rate', 48000));
    LFrames := Max(1.0, JNum(FSlicerEntry, 'frame_count', 48000));
    FSlicerSelStart := Max(0, Min(LFrames - LRate, LSec * LRate));
    if FSlicerSelEnd <= FSlicerSelStart then
      FSlicerSelEnd := Min(LFrames, FSlicerSelStart + LRate * 60.0);
    UpdateSlicerReadouts;
  end);

  Listen(El('slicer-end'), 'change', procedure(AE: TJSEvent)
  var
    LSec, LRate, LFrames: Double;
  begin
    if (FSlicerEntry = nil) or not ParseClockSeconds(InputEl('slicer-end').value, LSec) then Exit;
    LRate := Max(1.0, JNum(FSlicerEntry, 'sample_rate', 48000));
    LFrames := Max(1.0, JNum(FSlicerEntry, 'frame_count', 48000));
    FSlicerSelEnd := Max(FSlicerSelStart + LRate, Min(LFrames, LSec * LRate));
    UpdateSlicerReadouts;
  end);

  LNodes := document.querySelectorAll('[data-slice-sec]');
  for I := 0 to LNodes.length - 1 do
    Listen(TJSElement(LNodes.item(I)), 'click', procedure(AE: TJSEvent)
    var
      LSec, LRate, LFrames: Double;
    begin
      if FSlicerEntry = nil then Exit;
      LSec := StrToFloatDef(TJSElement(AE.currentTarget).getAttribute('data-slice-sec'), 60);
      LRate := Max(1.0, JNum(FSlicerEntry, 'sample_rate', 48000));
      LFrames := Max(1.0, JNum(FSlicerEntry, 'frame_count', 48000));
      FSlicerSelEnd := Min(LFrames, FSlicerSelStart + LSec * LRate);
      UpdateSlicerReadouts;
    end);

  Listen(El('slicer-waveform'), 'click', procedure(AE: TJSEvent)
  var
    LMe: TJSMouseEvent;
    LRect: TJSDOMRect;
    LFrac, LSpan, LFrames, LNewStart: Double;
  begin
    if FSlicerEntry = nil then Exit;
    LMe := TJSMouseEvent(AE);
    LRect := CanvasEl('slicer-waveform').getBoundingClientRect;
    if LRect.width <= 0 then Exit;
    LFrac := Max(0.0, Min(1.0, (LMe.clientX - LRect.left) / LRect.width));
    LFrames := Max(1.0, JNum(FSlicerEntry, 'frame_count', 48000));
    LSpan := Max(1.0, FSlicerSelEnd - FSlicerSelStart);
    LNewStart := FSlicerViewStart + LFrac * (FSlicerViewEnd - FSlicerViewStart);
    FSlicerSelStart := Max(0, Min(LFrames - LSpan, LNewStart));
    FSlicerSelEnd := Min(LFrames, FSlicerSelStart + LSpan);
    UpdateSlicerReadouts;
  end);

  Listen(El('btn-slicer-zoom'), 'click', procedure(AE: TJSEvent)
  var
    LPad, LFrames: Double;
  begin
    if FSlicerEntry = nil then Exit;
    LFrames := Max(1.0, JNum(FSlicerEntry, 'frame_count', 48000));
    LPad := Max(48000.0, (FSlicerSelEnd - FSlicerSelStart) * 0.5);
    FSlicerViewStart := Max(0, FSlicerSelStart - LPad);
    FSlicerViewEnd := Min(LFrames, FSlicerSelEnd + LPad);
    LoadSlicerWaveform;
  end);

  Listen(El('btn-slicer-full'), 'click', procedure(AE: TJSEvent)
  begin
    if FSlicerEntry = nil then Exit;
    FSlicerViewStart := 0;
    FSlicerViewEnd := Max(1.0, JNum(FSlicerEntry, 'frame_count', 48000));
    LoadSlicerWaveform;
  end);

  Listen(El('btn-save-clips'), 'click', procedure(AE: TJSEvent) begin SaveQueuedClips; end);
  Listen(El('btn-learn-generate'), 'click', procedure(AE: TJSEvent) begin StartLearnAndSynthesize; end);
  Listen(El('btn-cancel-learn'), 'click', procedure(AE: TJSEvent) begin CancelActiveJob; end);
  Listen(El('btn-dismiss-error'), 'click', procedure(AE: TJSEvent) begin ClearErrorBanner; end);
  Listen(El('btn-save-style'), 'click', procedure(AE: TJSEvent) begin SaveResultAsStyle; end);
  Listen(El('btn-blend-generate'), 'click', procedure(AE: TJSEvent) begin StartBlendGenerate; end);

  Listen(El('blend-mix'), 'input', procedure(AE: TJSEvent)
  var
    V: Integer;
  begin
    V := StrToIntDef(InputEl('blend-mix').value, 50);
    El('blend-mix-val').textContent := IntToStr(100 - V) + '% A / ' + IntToStr(V) + '% B';
  end);

  LNodes := document.querySelectorAll('.part-play-btn');
  for I := 0 to LNodes.length - 1 do
    Listen(TJSElement(LNodes.item(I)), 'click', procedure(AE: TJSEvent)
    begin
      PlayResultPart(StrToIntDef(TJSElement(AE.currentTarget).getAttribute('data-part'), 6), True);
    end);

  // Style-Fit Assessment & Reviews/Jobs Organization Filters
  LNodes := document.querySelectorAll('.fit-btn');
  for I := 0 to LNodes.length - 1 do
    Listen(TJSElement(LNodes.item(I)), 'click', procedure(AE: TJSEvent)
    begin
      SetFitDraft(TJSElement(AE.currentTarget).getAttribute('data-fit'));
    end);
  Listen(El('btn-save-fit-meta'), 'click', procedure(AE: TJSEvent) begin SaveJobFitMeta; end);

  Listen(El('jobs-filter-style'), 'change', procedure(AE: TJSEvent)
  begin
    FJobsStyleFilter := SelectEl('jobs-filter-style').value;
    DrawJobsList;
  end);
  Listen(El('jobs-filter-fit'), 'change', procedure(AE: TJSEvent)
  begin
    FJobsFitFilter := SelectEl('jobs-filter-fit').value;
    DrawJobsList;
  end);
  Listen(El('jobs-filter-search'), 'input', procedure(AE: TJSEvent)
  begin
    FJobsSearchFilter := Trim(InputEl('jobs-filter-search').value);
    DrawJobsList;
  end);
end;

end.
