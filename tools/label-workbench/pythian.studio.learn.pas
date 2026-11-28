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
    FDiscoveryRev: Integer;
    FEntries: TJSArray;
    FSavedClips: TJSArray;
    FStyles: TJSArray;
    FJobs: TJSArray;
    FQueue: array of TQueueEntry;

    // Active track in the inline clip slicer
    FSlicerEntry: TJSObject;
    FSlicerViewStart: Double;
    FSlicerViewEnd: Double;
    FSlicerSelStart: Double;
    FSlicerSelEnd: Double;
    FSlicerBins: TJSArray;

    // Active durable job polling & result audition
    FActiveJobId: String;
    FPollTimer: NativeInt;
    FToastTimer: NativeInt;
    FSlicerBlobUrl: String;
    FResultBlobUrl: String;
    FResultJobId: String;
    FResultPart: Integer;

    function El(const AId: String): TJSElement;
    function InputEl(const AId: String): TJSHTMLInputElement;
    function SelectEl(const AId: String): TJSHTMLSelectElement;
    function AudioEl(const AId: String): TJSHTMLAudioElement;
    function CanvasEl(const AId: String): TJSHTMLCanvasElement;
    procedure Listen(const ATarget: TJSEventTarget; const AEvent: String; const AFn: TLearnEventProc);
    procedure ShowToast(const AText: String; const AIsError: Boolean = False);
    procedure SetLearnStatus(const AText: String; const AIsError: Boolean = False;
      const AToast: Boolean = False);
    procedure SetSlicerNotice(const AText: String; const AShowRediscover: Boolean = False);
    procedure SwitchSubTab(const ASubTab: String);
    function ApiFetch(const AUrl, AMethod, ABody: String): TJSPromise;
    procedure LoadAudioViaFetch(const AIsResult: Boolean; const AUrl, ALabel: String;
      const AAutoPlay: Boolean); async;

    procedure DrawLibraryList;
    procedure DrawSavedClipsList;
    procedure DrawQueueList;
    procedure DrawStylesList;
    procedure DrawJobsList;
    procedure DrawSlicerWaveform;
    procedure UpdateSlicerReadouts;

    procedure OpenTrackInSlicer(const AEntry: TJSObject);
    procedure LoadSlicerWaveform; async;
    procedure AuditionSlicerRange; async;
    procedure AddSlicerToQueue(const AWholeTrack: Boolean);
    procedure AddSavedClipToQueue(const AClip: TJSObject);
    procedure RemoveQueueItem(const AIdx: Integer);

    procedure TriggerLibraryDiscover; async;
    function BuildPlaylistPayload: TJSObject;
    procedure SaveQueuedClips; async;
    procedure StartLearnAndSynthesize; async;
    procedure StartStyleGenerate(const AStyleId: String; const ABlendObj: TJSObject); async;
    procedure StartBlendGenerate; async;
    procedure CancelActiveJob; async;
    procedure PollActiveJob; async;
    procedure ShowJobResult(const AJobId: String);
    procedure PlayResultPart(const APart: Integer; const AAutoPlay: Boolean = False);
    procedure SaveResultAsStyle; async;
  public
    constructor Create(const APatchProvider: TLearnPatchProvider);
    procedure BindUI;
    procedure SetConnection(const AOnline: Boolean; const AToken: String);
    procedure RefreshAll; async;
  end;

implementation

uses
  Math,
  StrUtils,
  pythian.music.blend,
  pythian.studio.progress,
  pythian.studio.requests;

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

function SvgIcon(const AId: String): String;
begin
  Result := '<svg class="ico ico-sm" aria-hidden="true"><use href="#ico-' + AId + '"></use></svg>';
end;

function SingleIntArray(const AValue: Integer): TJSArray;
begin
  Result := TJSArray.new;
  Result.push(AValue);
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

constructor TStudioLearnWorkbench.Create(const APatchProvider: TLearnPatchProvider);
begin
  inherited Create;
  FPatchProvider := APatchProvider;
  FOnline := False;
  FToken := '';
  FDiscoveryRev := 0;
  FEntries := TJSArray.new;
  FSavedClips := TJSArray.new;
  FStyles := TJSArray.new;
  FJobs := TJSArray.new;
  FSlicerBins := TJSArray.new;
  FQueue := nil;
  FSlicerEntry := nil;
  FPollTimer := 0;
  FToastTimer := 0;
  FSlicerBlobUrl := '';
  FResultBlobUrl := '';
  FResultPart := 0;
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
  end, 5200);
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
  if AToast or AIsError then
    ShowToast(AText, AIsError);
end;

procedure TStudioLearnWorkbench.SwitchSubTab(const ASubTab: String);
const
  CTabs: array[0..3] of String = ('lib', 'gen', 'styles', 'jobs');
var
  LNodes: TJSNodeList;
  I: Integer;
  LB, LP: TJSElement;
begin
  LNodes := document.querySelectorAll('.subtab-btn');
  for I := 0 to LNodes.length - 1 do
  begin
    LB := TJSElement(LNodes.item(I));
    if LB.getAttribute('data-subtab') = ASubTab then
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
  for I := 0 to High(CTabs) do
  begin
    LP := El('subtab-' + CTabs[I]);
    if LP = nil then Continue;
    if CTabs[I] = ASubTab then
    begin
      LP.classList.add('active');
      LP.removeAttribute('hidden');
    end
    else
    begin
      LP.classList.remove('active');
      LP.setAttribute('hidden', 'hidden');
    end;
  end;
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
    SetLearnStatus(ALabel, False);
    if AAutoPlay then
    begin
      try
        await(JSValue, TLearnAudio(LAudio).play);
      except
        // Autoplay may require a direct tap on some mobile browsers; audio is loaded and ready.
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

procedure TStudioLearnWorkbench.SetConnection(const AOnline: Boolean; const AToken: String);
begin
  FOnline := AOnline;
  FToken := AToken;
  if FOnline then
    RefreshAll;
end;

procedure TStudioLearnWorkbench.RefreshAll;
var
  LResp: TJSResponse;
  LData, LCand: TJSObject;
  LOldId: String;
  I: Integer;
  LMatched: Boolean;
begin
  if not FOnline then Exit;

  // 1. Discovered local-audio library tracks (metadata-first, handles 3-5hr WAVs)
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

  // 2. Independent Saved Lossless Clips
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

  // 3. Saved Reusable Learned Styles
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

  // 4. Recent Worker Jobs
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
  // Default initial clip: 60 seconds (or full track if shorter) starting at 0:00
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
      SetLearnStatus('Waveform unavailable (HTTP ' + IntToStr(LResp.status) + '): ' + LErr, True);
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

  // Highlight selected clip range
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

  // Draw sampled peaks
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
  // Server preview endpoint streams bounded slices up to 30 seconds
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

procedure TStudioLearnWorkbench.AddSlicerToQueue(const AWholeTrack: Boolean);
var
  LEnt: TQueueEntry;
  LIdx: Integer;
  LRange: String;
begin
  if FSlicerEntry = nil then Exit;
  LEnt.Kind := 'library';
  LEnt.Id := JStr(FSlicerEntry, 'entry_id');
  LEnt.SnapshotSha := JStr(FSlicerEntry, 'entry_snapshot_sha256');
  LEnt.DiscoveryRev := FDiscoveryRev;
  LEnt.Title := JStr(FSlicerEntry, 'collection_name', 'track') + ' / ' +
    JStr(FSlicerEntry, 'original_name', 'audio.wav');
  LEnt.SampleRate := Trunc(JNum(FSlicerEntry, 'sample_rate', 48000));
  LEnt.FrameCount := JNum(FSlicerEntry, 'frame_count', 48000);
  LEnt.Influence := Max(1, Min(16, StrToIntDef(InputEl('slicer-influence').value, 4)));
  LEnt.WholeTrack := AWholeTrack;
  if AWholeTrack then
  begin
    LEnt.StartFrame := 0;
    LEnt.EndFrame := LEnt.FrameCount;
    LRange := 'Whole track';
  end
  else
  begin
    LEnt.StartFrame := FSlicerSelStart;
    LEnt.EndFrame := FSlicerSelEnd;
    LRange := FormatClock(LEnt.StartFrame / Max(1, LEnt.SampleRate)) + '→' +
      FormatClock(LEnt.EndFrame / Max(1, LEnt.SampleRate));
  end;
  LEnt.Categories := Trim(InputEl('slicer-tags').value);
  if LEnt.Categories = '' then
    LEnt.Categories := StringReplace(JStr(FSlicerEntry, 'collection_name', 'style'), '-', ' ', [rfReplaceAll]);

  LIdx := Length(FQueue);
  SetLength(FQueue, LIdx + 1);
  FQueue[LIdx] := LEnt;
  DrawQueueList;
  SetLearnStatus('Added ' + LRange + ' [' + LEnt.Categories + '] · Queue: ' +
    IntToStr(Length(FQueue)) + ' selected.', False, True);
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
    LHost.innerHTML := '<p class="muted">No saved lossless clips yet. Slice a track above and click Learn &amp; Synthesize to save clips automatically.</p>';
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
    LBtn.className := 'btn btn-accent';
    LBtn.innerHTML := SvgIcon('plus') + ' Queue';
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
  SetLearnStatus('Queued saved clip: ' + LEnt.Title + ' [' + LEnt.Categories + '].', False, True);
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
  LHost, LRow, LInfo, LBadge, LGoBtn: TJSElement;
  LBtn: TJSHTMLButtonElement;
  I: Integer;
  LRange: String;
begin
  LHost := El('learning-queue-list');
  if LHost = nil then Exit;
  LHost.innerHTML := '';
  El('queue-count').textContent := IntToStr(Length(FQueue)) + ' selected';
  LBadge := El('subtab-queue-badge');
  if LBadge <> nil then LBadge.textContent := IntToStr(Length(FQueue));
  LGoBtn := El('btn-slicer-go-queue');
  if LGoBtn <> nil then
  begin
    if Length(FQueue) > 0 then
    begin
      LGoBtn.removeAttribute('hidden');
      LGoBtn.innerHTML := '<span>Queue &amp; Generate (' + IntToStr(Length(FQueue)) + ')</span>' +
        SvgIcon('arrow-right');
    end
    else
      LGoBtn.setAttribute('hidden', 'hidden');
  end;
  if Length(FQueue) = 0 then
  begin
    LHost.innerHTML := '<p class="muted">Queue is empty. Slice a recording in Library &amp; Slicer or queue a Saved Clip.</p>';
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

function TStudioLearnWorkbench.BuildPlaylistPayload: TJSObject;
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
  LFilter := Trim(InputEl('learn-category-filter').value);
  if LFilter <> '' then
    Result['learning_label'] := LFilter;
  LItems := TJSArray.new;
  Result['items'] := LItems;
  LKeyToIdx := TJSObject.new;

  for I := 0 to High(FQueue) do
  begin
    LKey := FQueue[I].Kind + ':' + FQueue[I].Id;
    LFound := LKeyToIdx[LKey];
    if isNumber(LFound) then
    begin
      LPos := Trunc(Double(LFound));
      LItem := TJSObject(LItems[LPos]);
      if FQueue[I].WholeTrack then
        LItem['extent'] := 'whole';
      LClips := TJSArray(LItem['clips']);
    end
    else
    begin
      LItem := TJSObject.new;
      LItem['kind'] := FQueue[I].Kind;
      LItem['id'] := FQueue[I].Id;
      LItem['snapshot_sha256'] := FQueue[I].SnapshotSha;
      LItem['discovery_revision'] := FQueue[I].DiscoveryRev;
      LItem['title'] := FQueue[I].Title;
      LItem['sample_rate'] := FQueue[I].SampleRate;
      LItem['frame_count'] := Trunc(FQueue[I].FrameCount);
      LItem['influence'] := FQueue[I].Influence;
      if FQueue[I].WholeTrack then LItem['extent'] := 'whole'
      else LItem['extent'] := 'clips';
      LClasses := SplitTagsToJson(FQueue[I].Categories);
      if LClasses.length > 0 then
        LItem['classifications'] := LClasses;
      LClips := TJSArray.new;
      LItem['clips'] := LClips;
      LKeyToIdx[LKey] := LItems.length;
      LItems.push(LItem);
    end;

    if not FQueue[I].WholeTrack then
    begin
      LClip := TJSObject.new;
      LClip['start_frame'] := Trunc(FQueue[I].StartFrame);
      LClip['end_frame'] := Trunc(FQueue[I].EndFrame);
      LClip['included'] := True;
      LClip['classifications'] := SplitTagsToJson(FQueue[I].Categories);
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
    El('btn-cancel-learn').removeAttribute('hidden');
    PollActiveJob;
  except
    on E: Exception do SetLearnStatus('Discovery error: ' + E.Message, True);
  end;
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
    SetLearnStatus('Queue at least one Clip Slice (not Whole Track) before saving lossless clips.', True);
    Exit;
  end;
  SetLearnStatus('Saving classified clip slices to lossless clip archive…');
  LProjId := 'clips-' + IntToStr(Round(TJSDate.now));
  LProjWrite := TJSObject.new;
  LProjWrite['format'] := 'pythian.studio.project.write.v1';
  LProjWrite['project_id'] := LProjId;
  LProjWrite['expected_revision'] := 0;
  LProjWrite['name'] := Trim(FQueue[0].Categories + ' clips');
  LProjWrite['style_intent'] := '';
  LProjWrite['learning_mode'] := 'instrumental';
  LProjWrite['sources'] := TJSArray.new;
  LProjWrite['playlist'] := BuildPlaylistPayload;

  try
    LResp := await(TJSResponse, ApiFetch('/api/studio/project', 'POST', TJSJSON.stringify(LProjWrite)));
    if not LResp.ok then
    begin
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
      SetLearnStatus('Clip extraction rejected (HTTP ' + IntToStr(LResp.status) + '): ' +
        Trim(String(await(JSValue, LResp.text))), True);
      Exit;
    end;
    LRespObj := TJSObject(await(JSValue, LResp.json));
    FActiveJobId := JStr(LRespObj, 'job_id');
    El('btn-cancel-learn').removeAttribute('hidden');
    SetLearnStatus('Extracting lossless clip files (' + FActiveJobId + ')…');
    PollActiveJob;
  except
    on E: Exception do SetLearnStatus('Save clips error: ' + E.Message, True);
  end;
end;

procedure TStudioLearnWorkbench.StartLearnAndSynthesize;
var
  LProjWrite, LSavedProj, LJobWrite, LInst, LRespObj: TJSObject;
  LResp: TJSResponse;
  LProjId, LJobId, LP0, LP1, LP2: String;
  LDurSec, LSeed: Integer;
begin
  if not FOnline then
  begin
    SetLearnStatus('Native server not connected — unlock LAN session first.', True);
    Exit;
  end;
  if Length(FQueue) = 0 then
  begin
    SetLearnStatus('Add at least one clip slice or recording to the Learning Queue first.', True);
    Exit;
  end;
  SwitchSubTab('gen');
  SetLearnStatus('Saving classified clip selection & launching native WFC learner…');
  LProjId := 'learn-' + IntToStr(Round(TJSDate.now));
  LProjWrite := TJSObject.new;
  LProjWrite['format'] := 'pythian.studio.project.write.v1';
  LProjWrite['project_id'] := LProjId;
  LProjWrite['expected_revision'] := 0;
  LProjWrite['name'] := Trim(FQueue[0].Categories + ' study');
  LProjWrite['style_intent'] := '';
  LProjWrite['learning_mode'] := 'instrumental';
  LProjWrite['sources'] := TJSArray.new;
  LProjWrite['playlist'] := BuildPlaylistPayload;

  try
    LResp := await(TJSResponse, ApiFetch('/api/studio/project', 'POST', TJSJSON.stringify(LProjWrite)));
    if not LResp.ok then
    begin
      SetLearnStatus('Project save failed (HTTP ' + IntToStr(LResp.status) + '): ' +
        Trim(String(await(JSValue, LResp.text))), True);
      Exit;
    end;
    LSavedProj := TJSObject(await(JSValue, LResp.json));

    LDurSec := Max(8, Min(300, StrToIntDef(SelectEl('learn-duration').value, 32)));
    LSeed := StrToIntDef(InputEl('ctrl-seed').value, 2026);
    LP0 := 'analog-bass'; LP1 := 'unison-pad'; LP2 := 'acid-lead';
    if Assigned(FPatchProvider) then
    begin
      LP0 := FPatchProvider(0);
      LP1 := FPatchProvider(1);
      LP2 := FPatchProvider(2);
    end;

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
    LInst['levels'] := TJSArray.new(75, 65, 60, 80, 65, 50);
    LJobWrite['instrumental'] := LInst;

    LResp := await(TJSResponse, ApiFetch('/api/studio/job', 'POST', TJSJSON.stringify(LJobWrite)));
    if not LResp.ok then
    begin
      SetLearnStatus('Worker rejected job (HTTP ' + IntToStr(LResp.status) + '): ' +
        Trim(String(await(JSValue, LResp.text))), True);
      Exit;
    end;
    LRespObj := TJSObject(await(JSValue, LResp.json));
    FActiveJobId := JStr(LRespObj, 'job_id');
    El('btn-cancel-learn').removeAttribute('hidden');
    SetLearnStatus('Queued native learning & synthesis job ' + FActiveJobId + '…');
    PollActiveJob;
  except
    on E: Exception do SetLearnStatus('Learn/Generate error: ' + E.Message, True);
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
  SwitchSubTab('gen');
  SetLearnStatus('Launching WFC synthesis from saved learned style…');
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
      SetLearnStatus('Style session save failed (HTTP ' + IntToStr(LResp.status) + '): ' +
        Trim(String(await(JSValue, LResp.text))), True);
      Exit;
    end;
    LSavedProj := TJSObject(await(JSValue, LResp.json));

    LDurMs := Max(8, Min(300, StrToIntDef(SelectEl('learn-duration').value, 32))) * 1000;
    for I := 0 to FStyles.length - 1 do
    begin
      LSt := TJSObject(FStyles[I]);
      if (JStr(LSt, 'id') = AStyleId) and isBoolean(LSt['has_form']) and Boolean(LSt['has_form']) then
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
      SetLearnStatus('Style job failed (HTTP ' + IntToStr(LResp.status) + '): ' +
        Trim(String(await(JSValue, LResp.text))), True);
      Exit;
    end;
    LRespObj := TJSObject(await(JSValue, LResp.json));
    FActiveJobId := JStr(LRespObj, 'job_id');
    El('btn-cancel-learn').removeAttribute('hidden');
    SetLearnStatus('Synthesizing from saved style (' + FActiveJobId + ')…');
    PollActiveJob;
  except
    on E: Exception do SetLearnStatus('Style generation error: ' + E.Message, True);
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
    SetLearnStatus('Need at least two saved styles to blend.');
    Exit;
  end;
  LMix := StrToIntDef(InputEl('blend-mix').value, 50); // 0 = 100% A, 100 = 100% B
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

procedure TStudioLearnWorkbench.CancelActiveJob;
var
  LBody: TJSObject;
begin
  if (not FOnline) or (FActiveJobId = '') then Exit;
  LBody := TJSObject.new;
  LBody['job_id'] := FActiveJobId;
  try
    await(TJSResponse, ApiFetch('/api/studio/cancel', 'POST', TJSJSON.stringify(LBody)));
    SetLearnStatus('Cancellation requested for ' + FActiveJobId + '…');
  except
  end;
end;

procedure TStudioLearnWorkbench.PollActiveJob;
var
  LResp: TJSResponse;
  LJob: TJSObject;
  LStatus, LStage, LDetail, LKind: String;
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

    El('learn-progress-box').removeAttribute('hidden');
    El('learn-progress-box').innerHTML := '';
    DrawStudioProgress(El('learn-progress-box'), LJob, True);

    if (LStatus = 'queued') or (LStatus = 'running') then
    begin
      SetLearnStatus(LKind + ' [' + LStatus + ']: ' + LStage +
        IfThen(LDetail <> '', ' · ' + LDetail, ''));
      FPollTimer := window.setTimeout(procedure begin PollActiveJob; end, 1200);
      Exit;
    end;

    El('btn-cancel-learn').setAttribute('hidden', 'hidden');
    if LStatus = 'completed' then
    begin
      SetLearnStatus('Completed ' + LKind + ' (' + FActiveJobId + ')!', False, True);
      if Pos('instrumental_', LKind) = 1 then
        ShowJobResult(FActiveJobId);
      FActiveJobId := '';
      RefreshAll;
    end
    else
    begin
      SetLearnStatus('Job ' + FActiveJobId + ' ' + LStatus + ': ' +
        JStr(LJob, 'error_message', JStr(LJob, 'error', LStage)), True);
      FActiveJobId := '';
      RefreshAll;
    end;
  except
    on E: Exception do SetLearnStatus('Job poll error: ' + E.Message, True);
  end;
end;

procedure TStudioLearnWorkbench.ShowJobResult(const AJobId: String);
var
  LBox: TJSElement;
begin
  FResultJobId := AJobId;
  SwitchSubTab('gen');
  LBox := El('learn-result-box');
  if LBox <> nil then
  begin
    LBox.removeAttribute('hidden');
    TJSHTMLElement(LBox).scrollIntoView(True);
  end;
  El('learn-result-id').textContent := AJobId;
  PlayResultPart(0, False);
end;

procedure TStudioLearnWorkbench.PlayResultPart(const APart: Integer; const AAutoPlay: Boolean);
const
  CPartNames: array[0..6] of String = ('Full Mix', 'Bass', 'Chords', 'Lead', 'Kick', 'Snare', 'Hat');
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
  if (APart >= 0) and (APart <= 6) then
    LPartLabel := CPartNames[APart]
  else
    LPartLabel := 'Part ' + IntToStr(APart);
  LUrl := '/api/studio/instrumental-audio?job=' + encodeURIComponent(FResultJobId) +
    '&part=' + IntToStr(APart);
  LoadAudioViaFetch(True, LUrl, 'Loaded synthesized ' + LPartLabel + ' (' + FResultJobId + ').', AAutoPlay);
end;

procedure TStudioLearnWorkbench.SaveResultAsStyle;
var
  LName: String;
  LWrite: TJSObject;
  LResp: TJSResponse;
begin
  if (not FOnline) or (FResultJobId = '') then
  begin
    SetLearnStatus('Generate or open a finished synthesized track before saving its style.', True);
    Exit;
  end;
  LName := Trim(InputEl('save-style-name').value);
  if LName = '' then
  begin
    SetLearnStatus('Enter a name for this learned style (e.g. "Stoner Rock v1").', True);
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
    LHost.innerHTML := '<p class="muted">No saved learned styles yet. Learn from a recording above and click Save Style.</p>';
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
  LItem: TJSObject;
  I: Integer;
  LKind, LStatus, LDetail, LId: String;
begin
  LHost := El('jobs-list');
  if LHost = nil then Exit;
  LHost.innerHTML := '';
  El('jobs-count').textContent := IntToStr(FJobs.length) + ' jobs';
  if El('subtab-jobs-badge') <> nil then
    El('subtab-jobs-badge').textContent := IntToStr(FJobs.length);
  if FJobs.length = 0 then
  begin
    LHost.innerHTML := '<p class="muted">No durable multi-pass worker jobs recorded yet.</p>';
    Exit;
  end;
  for I := FJobs.length - 1 downto Max(0, FJobs.length - 20) do
  begin
    LItem := TJSObject(FJobs[I]);
    LId := JStr(LItem, 'job_id');
    LKind := JStr(LItem, 'kind', 'job');
    LStatus := JStr(LItem, 'status', '');
    LDetail := StudioOperationDetail(LItem);

    LRow := document.createElement('div');
    LRow.className := 'list-row';
    LInfo := document.createElement('div');
    LInfo.innerHTML :=
      '<div class="list-row-title">' + LKind + ' · <span class="cat-badge">' + LStatus + '</span></div>' +
      '<div class="list-row-meta">' + LId + ' · ' + StudioStageText(JStr(LItem, 'stage')) +
      IfThen(LDetail <> '', ' · ' + LDetail, '') + '</div>';
    LRow.appendChild(LInfo);

    LActions := document.createElement('div');
    LActions.className := 'row-actions';
    if (LStatus = 'completed') and (Pos('instrumental_', LKind) = 1) then
    begin
      LBtn := TJSHTMLButtonElement(document.createElement('button'));
      LBtn.setAttribute('type', 'button');
      LBtn.className := 'btn';
      LBtn.innerHTML := SvgIcon('play') + ' Listen / Save';
      LBtn.setAttribute('data-job-id', LId);
      Listen(LBtn, 'click', procedure(AE: TJSEvent)
      begin
        ShowJobResult(TJSElement(AE.currentTarget).getAttribute('data-job-id'));
      end);
      LActions.appendChild(LBtn);
    end;
    LRow.appendChild(LActions);
    LHost.appendChild(LRow);
  end;
end;

procedure TStudioLearnWorkbench.BindUI;
var
  LNodes: TJSNodeList;
  I: Integer;
begin
  Listen(El('btn-discover-lib'), 'click', procedure(AE: TJSEvent) begin TriggerLibraryDiscover; end);
  Listen(El('btn-slicer-rediscover'), 'click', procedure(AE: TJSEvent) begin TriggerLibraryDiscover; end);
  Listen(El('btn-slicer-audition'), 'click', procedure(AE: TJSEvent) begin AuditionSlicerRange; end);
  Listen(El('btn-slicer-add-clip'), 'click', procedure(AE: TJSEvent) begin AddSlicerToQueue(False); end);
  Listen(El('btn-slicer-add-whole'), 'click', procedure(AE: TJSEvent) begin AddSlicerToQueue(True); end);
  Listen(El('btn-slicer-go-queue'), 'click', procedure(AE: TJSEvent) begin SwitchSubTab('gen'); end);

  LNodes := document.querySelectorAll('.subtab-btn');
  for I := 0 to LNodes.length - 1 do
    Listen(TJSElement(LNodes.item(I)), 'click', procedure(AE: TJSEvent)
    begin
      SwitchSubTab(TJSElement(AE.currentTarget).getAttribute('data-subtab'));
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

  // Quick slice duration pills (+15s, +30s, +60s, +120s)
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

  // Click waveform to jump start point directly in a 3-hour recording!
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
      PlayResultPart(StrToIntDef(TJSElement(AE.currentTarget).getAttribute('data-part'), 0), True);
    end);
end;

end.
