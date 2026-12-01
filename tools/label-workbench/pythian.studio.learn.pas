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
    FAlbums: TJSArray;
    FQueue: array of TQueueEntry;

    // Spotify-style Stage library, search, play queue & progressive Studio Tools drawer
    FPlayerShelf: String;        // 'all' | 'tags' | 'custom' | 'tracks'
    FPlayerFitFilter: String;    // '' | 'fits' | 'close' | 'unreviewed'
    FPlayerDateFilter: String;   // '' | '30m' | 'today' | '7d' | 'day:YYYY-MM-DD'
    FPlayerSearch: String;
    FOpenAlbumKind: String;      // '' | 'new' | 'tag' | 'custom'
    FOpenAlbumKey: String;       // 'recent-30m' | lowercase tag | custom album id
    FOpenAlbumTracks: TJSArray;
    FArtCache: TJSObject;        // Cached 3-pass WFC SVG & pass summary per seed/variant
    FArtVariants: TJSObject;     // User reroll variants per album key (localStorage synced)
    FPlayQueue: array of String;
    FPlayQueueIdx: Integer;
    FIsSeeking: Boolean;
    FToolsOpen: Boolean;
    FActiveToolTab: String;      // 'stems' | 'xray' | 'organize' | 'remix'
    FModalAlbumId: String;
    FModalSeedJobId: String;
    FPickMode: String;           // 'track' | 'album'
    FPickTargetId: String;
    FPickSearch: String;
    FDeleteArmedId: String;
    FDeleteArmTimer: NativeInt;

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
    FResultAudioSeq: Integer;
    FSlicerAudioSeq: Integer;
    FResultJobId: String;
    FResultPart: Integer;   // 6=Full Mix, 0..5=Stems, 7=Original Reference
    FActiveCompare: String; // 'after' | 'before' | 'orig'
    FActiveXRay: TJSObject;
    FActiveScore: TJSObject;
    FFitRating: String;     // 'unreviewed' | 'fits' | 'close' | 'miss'
    FJobsStyleFilter: String;
    FJobsFitFilter: String;
    FJobsSearchFilter: String;
    FMgTrackId: String;
    FMgBarArcPins: TJSObject;
    FMgBarTexPins: TJSObject;
    FMgPhrasePins: TJSObject;
    FMgBlendDonors: TJSArray;
    FMgAcDirty: Boolean;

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
    procedure DrawMusicLibrary;
    procedure RenderTrackList(const AHost: TJSElement; const ATracks: TJSArray;
      const ACustomAlbumId: String);
    procedure RenderAlbumTile(const AGrid: TJSElement; const AKind, AKey, ATitle,
      AMeta: String; const ATracks: TJSArray);
    procedure OpenAlbumDetail(const AKind, AKey: String);
    procedure CloseAlbumDetail;
    procedure SetPlayerShelf(const AShelf: String);
    procedure SetPlayerFitFilter(const AFit: String);
    procedure SetPlayerDateFilter(const ADateFilter: String);
    function RenderWfcArt(const ASeedKey, AGenreHint, AKindTag: String;
      out ASummary: String): String;
    procedure RerollOpenAlbumArt;
    procedure SetToolsOpen(const AOpen: Boolean; const ATab: String = '');
    procedure SwitchToolTab(const ATab: String);
    procedure SyncNowPlayingHeader;
    procedure SyncPlayingUI;
    procedure ToggleNowPlayingPlay;
    procedure PlayTrackWithQueue(const AJobId: String; const AQueueTracks: TJSArray;
      const AShuffle: Boolean = False; const AAutoPlay: Boolean = True);
    procedure PlayRelativeQueue(const ADelta: Integer);
    procedure LoadAlbums; async;
    procedure SaveAlbums; async;
    function FindJobById(const AJobId: String): TJSObject;
    function FindCustomAlbumById(const AAlbumId: String): TJSObject;
    function GetCompletedTracks: TJSArray;
    function AlbumHasJob(const AAlbum: TJSObject; const AJobId: String): Boolean;
    procedure ToggleJobInCustomAlbum(const AAlbumId, AJobId: String);
    procedure CreateOrUpdateCustomAlbum(const AName, ADesc: String);
    procedure DeleteCustomAlbum(const AAlbumId: String);
    procedure OpenAlbumModal(const AEditAlbumId: String; const ASeedJobId: String = '');
    procedure CloseAlbumModal;
    procedure OpenAlbumPickModal(const AMode, ATargetId: String);
    procedure CloseAlbumPickModal;
    procedure DrawAlbumPickList;
    procedure DrawToolAlbumChecks;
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
    procedure ResetMultiGraphPins(const AResyncSliders: Boolean = True);
    procedure SyncAcousticSlidersFromXRay;
    procedure PopulateStyleDonorPicker;
    procedure RenderStyleBlendDonors;
    procedure AddStyleBlendDonor(const AJobId, ALabel: String);
    procedure RemoveStyleBlendDonor(const AIdx: Integer);
    procedure UpdateMultiGraphSummary;
    procedure CycleBarArcPin(const ABarIdx: Integer);
    procedure CycleBarTexPin(const ABarIdx: Integer);
    procedure CyclePhraseRolePin(const APhraseIdx: Integer);
    procedure StartMultiGraphResolve; async;
    procedure CancelActiveJob; async;
    procedure PollActiveJob; async;
    procedure LoadJobXRay(const AJobId: String); async;
    procedure ShowJobResult(const AJobId: String; const ASwitchToStage: Boolean = True;
      const AAutoPlay: Boolean = False);
    procedure PlayResultPart(const APart: Integer; const AAutoPlay: Boolean = False);
    procedure PlayCompareSlot(const ASlot: String; const AAutoPlay: Boolean = False);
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
  pythian.wfc.album.art,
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

var
  GSvgUid: Integer = 0;

function MakeSafeAlbumId(const AName: String): String;
var
  I: Integer;
  C: Char;
  S: String;
begin
  S := LowerCase(Trim(AName));
  Result := '';
  for I := 1 to Length(S) do
  begin
    C := S[I];
    if ((C >= 'a') and (C <= 'z')) or ((C >= '0') and (C <= '9')) then
      Result := Result + C
    else if (C = ' ') or (C = '-') or (C = '_') then
    begin
      if (Result <> '') and (Result[Length(Result)] <> '-') then
        Result := Result + '-';
    end;
    if Length(Result) >= 24 then Break;
  end;
  while (Result <> '') and (Result[Length(Result)] = '-') do
    Delete(Result, Length(Result), 1);
  if Result = '' then Result := 'album';
  Result := 'alb-' + Result + '-' + IntToStr(Round(TJSDate.now) mod 1000000);
end;

function TrackProv(const AJob: TJSObject): TJSObject;
begin
  if (AJob <> nil) and isObject(AJob['provenance']) then
    Result := TJSObject(AJob['provenance'])
  else
    Result := nil;
end;

function TrackShortTitle(const AJob: TJSObject): String;
var
  LProv: TJSObject;
  LDisp: String;
  LP: Integer;
begin
  if AJob = nil then Exit('Untitled Track');
  LProv := TrackProv(AJob);
  Result := Trim(JStr(LProv, 'short_title', ''));
  if Result <> '' then Exit;
  Result := Trim(JStr(LProv, 'source_title', ''));
  if Result <> '' then
  begin
    LP := Pos(' / ', Result);
    if LP > 0 then Result := Trim(Copy(Result, LP + 3, Length(Result)));
    if Result <> '' then Exit;
  end;
  LDisp := Trim(JStr(LProv, 'display_title', ''));
  if LDisp <> '' then
  begin
    if (Length(LDisp) > 2) and (LDisp[1] = '[') then
    begin
      LP := Pos(']', LDisp);
      if LP > 0 then LDisp := Trim(Copy(LDisp, LP + 1, Length(LDisp)));
    end;
    if LDisp <> '' then Exit(LDisp);
  end;
  Result := JStr(AJob, 'job_id', 'Generated Track');
end;

function TrackPrimaryStyle(const AJob: TJSObject): String;
var
  LProv: TJSObject;
  LTags: TJSArray;
begin
  LProv := TrackProv(AJob);
  Result := Trim(JStr(LProv, 'style_name', ''));
  if Result <> '' then Exit;
  if (LProv <> nil) and isArray(LProv['style_tags']) then
  begin
    LTags := TJSArray(LProv['style_tags']);
    if (LTags.length > 0) and isString(LTags[0]) then
      Result := Trim(String(LTags[0]));
  end;
  if Result = '' then Result := 'Unlabeled';
end;

function TrackTagsArray(const AJob: TJSObject): TJSArray;
var
  LProv, LSeen: TJSObject;
  LTags: TJSArray;
  I: Integer;
  S, LK: String;
  procedure AddTag(const ATag: String);
  begin
    S := Trim(ATag);
    if S = '' then Exit;
    LK := LowerCase(S);
    if isBoolean(LSeen[LK]) then Exit;
    LSeen[LK] := True;
    Result.push(S);
  end;
begin
  Result := TJSArray.new;
  LSeen := TJSObject.new;
  LProv := TrackProv(AJob);
  if LProv <> nil then
  begin
    AddTag(JStr(LProv, 'style_name', ''));
    if isArray(LProv['style_tags']) then
    begin
      LTags := TJSArray(LProv['style_tags']);
      for I := 0 to LTags.length - 1 do
        if isString(LTags[I]) then AddTag(String(LTags[I]));
    end;
  end;
  if Result.length = 0 then
    Result.push('Unlabeled');
end;

function TrackDurationSeconds(const AJob: TJSObject): Double;
var
  LProv: TJSObject;
begin
  Result := JNum(AJob, 'duration_ms', 0) / 1000.0;
  if Result <= 0 then
  begin
    LProv := TrackProv(AJob);
    Result := JNum(LProv, 'duration_ms', 0) / 1000.0;
    if Result <= 0 then
      Result := JNum(LProv, 'duration_sec', 0);
  end;
end;

function TrackCreatedMs(const AJob: TJSObject): Double;
var
  LProv: TJSObject;
  LId, LRun: String;
  I: Integer;
  LParsed: Double;
begin
  Result := 0;
  if AJob = nil then Exit;
  LProv := TrackProv(AJob);
  Result := JNum(LProv, 'created_at_ms', 0);
  if Result > 1000000000000.0 then Exit;
  // Fallback: extract 13-digit epoch ms embedded in generated job IDs (e.g. music-1796001156269-...)
  LId := JStr(AJob, 'job_id', '');
  LRun := '';
  for I := 1 to Length(LId) do
  begin
    if (LId[I] >= '0') and (LId[I] <= '9') then
      LRun := LRun + LId[I]
    else
    begin
      if Length(LRun) = 13 then Break;
      LRun := '';
    end;
  end;
  if (Length(LRun) = 13) and TryStrToFloat(LRun, LParsed) and (LParsed > 1500000000000.0) then
    Result := LParsed;
end;

function LocalDateIsoKey(const AMs: Double): String;
var
  LDt: TJSDate;
begin
  if AMs <= 0 then Exit('');
  LDt := TJSDate.new(Round(AMs));
  Result := Format('%.4d-%.2d-%.2d', [LDt.FullYear, LDt.Month + 1, LDt.Date]);
end;

function FormatTime12h(const ADt: TJSDate): String;
var
  LH, LM: Integer;
  LSuf: String;
begin
  LH := ADt.Hours;
  LM := ADt.Minutes;
  if LH >= 12 then LSuf := 'PM' else LSuf := 'AM';
  LH := LH mod 12;
  if LH = 0 then LH := 12;
  Result := IntToStr(LH) + ':' + Format('%.2d', [LM]) + ' ' + LSuf;
end;

function FormatTrackDateShort(const AMs: Double; const ANowMs: Double): String;
const
  CMonths: array[0..11] of String = (
    'Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun', 'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec');
var
  LDiffMs: Double;
  LMins: Integer;
  LDt, LNowDt: TJSDate;
begin
  if AMs <= 0 then Exit('');
  LDiffMs := ANowMs - AMs;
  if (LDiffMs >= -60000.0) and (LDiffMs < 60000.0) then
    Exit('Just now');
  if (LDiffMs >= 60000.0) and (LDiffMs < 3600000.0) then
  begin
    LMins := Max(1, Trunc(LDiffMs / 60000.0));
    Exit(IntToStr(LMins) + 'm ago');
  end;
  LDt := TJSDate.new(Round(AMs));
  LNowDt := TJSDate.new(Round(ANowMs));
  if LocalDateIsoKey(AMs) = LocalDateIsoKey(ANowMs) then
    Exit('Today ' + FormatTime12h(LDt));
  Result := CMonths[Max(0, Min(11, LDt.Month))] + ' ' + IntToStr(LDt.Date);
  if LDt.FullYear <> LNowDt.FullYear then
    Result := Result + ', ' + IntToStr(LDt.FullYear);
  Result := Result + ' · ' + FormatTime12h(LDt);
end;

function FormatTrackDateFull(const AMs: Double): String;
var
  LDt: TJSDate;
begin
  if AMs <= 0 then Exit('');
  LDt := TJSDate.new(Round(AMs));
  Result := LocalDateIsoKey(AMs) + ' · ' + FormatTime12h(LDt);
end;

function IsTrackNew30m(const AJob: TJSObject; const ANowMs: Double): Boolean;
var
  LMs: Double;
begin
  LMs := TrackCreatedMs(AJob);
  Result := (LMs > 0) and ((ANowMs - LMs) <= 30.0 * 60.0 * 1000.0);
end;

function TrackMatchesDateFilter(const AJob: TJSObject; const ADateFilter: String;
  const ANowMs: Double): Boolean;
var
  LMs: Double;
begin
  if ADateFilter = '' then Exit(True);
  LMs := TrackCreatedMs(AJob);
  if LMs <= 0 then Exit(False);
  if ADateFilter = '30m' then
    Result := (ANowMs - LMs) <= 30.0 * 60.0 * 1000.0
  else if ADateFilter = 'today' then
    Result := LocalDateIsoKey(LMs) = LocalDateIsoKey(ANowMs)
  else if ADateFilter = '7d' then
    Result := (ANowMs - LMs) <= 7.0 * 24.0 * 60.0 * 60.0 * 1000.0
  else if Pos('day:', ADateFilter) = 1 then
    Result := LocalDateIsoKey(LMs) = Copy(ADateFilter, 5, 10)
  else
    Result := True;
end;

function TrackMatchesSearch(const AJob: TJSObject; const AQuery, AFitFilter: String;
  const ADateFilter: String = ''; const ANowMs: Double = 0): Boolean;
var
  LProv: TJSObject;
  LFit, LQ, LHay: String;
  LBpm: Integer;
  LMs, LNow: Double;
begin
  Result := False;
  if AJob = nil then Exit;
  LNow := ANowMs;
  if LNow <= 0 then LNow := TJSDate.now;
  if (ADateFilter <> '') and not TrackMatchesDateFilter(AJob, ADateFilter, LNow) then Exit;
  LProv := TrackProv(AJob);
  LFit := JStr(LProv, 'fit_rating', 'unreviewed');
  if (AFitFilter <> '') and (LFit <> AFitFilter) then Exit;
  LQ := LowerCase(Trim(AQuery));
  if LQ = '' then Exit(True);
  LBpm := Trunc(JNum(LProv, 'tempo_bpm', 0));
  LMs := TrackCreatedMs(AJob);
  LHay := LowerCase(
    TrackShortTitle(AJob) + ' ' +
    JStr(LProv, 'display_title', '') + ' ' +
    JStr(LProv, 'source_title', '') + ' ' +
    JStr(LProv, 'slice_label', '') + ' ' +
    JStr(LProv, 'style_name', '') + ' ' +
    JStr(LProv, 'fit_note', '') + ' ' +
    FitRatingLabel(LFit) + ' ' +
    IfThen(LBpm > 0, IntToStr(LBpm) + ' bpm', '') + ' ' +
    LocalDateIsoKey(LMs) + ' ' +
    FormatTrackDateShort(LMs, LNow) + ' ' +
    JStr(AJob, 'job_id', '') + ' ' +
    JStr(AJob, 'kind', '')
  );
  if (LProv <> nil) and isArray(LProv['style_tags']) then
    LHay := LHay + ' ' + LowerCase(JoinJsonStrings(LProv['style_tags']));
  if (LProv <> nil) and isArray(LProv['instruments']) then
    LHay := LHay + ' ' + LowerCase(JoinJsonStrings(LProv['instruments']));
  Result := Pos(LQ, LHay) > 0;
end;

function AlbumTracksSummary(const ATracks: TJSArray): String;
var
  I, LBpm, LMinBpm, LMaxBpm, LFits: Integer;
  LTotSec: Double;
  LJob, LProv: TJSObject;
begin
  LMinBpm := 9999;
  LMaxBpm := 0;
  LTotSec := 0;
  LFits := 0;
  for I := 0 to ATracks.length - 1 do
  begin
    LJob := TJSObject(ATracks[I]);
    LProv := TrackProv(LJob);
    LBpm := Trunc(JNum(LProv, 'tempo_bpm', 0));
    if LBpm > 0 then
    begin
      if LBpm < LMinBpm then LMinBpm := LBpm;
      if LBpm > LMaxBpm then LMaxBpm := LBpm;
    end;
    LTotSec := LTotSec + TrackDurationSeconds(LJob);
    if JStr(LProv, 'fit_rating', '') = 'fits' then Inc(LFits);
  end;
  Result := IntToStr(ATracks.length) + IfThen(ATracks.length = 1, ' track', ' tracks');
  if LMaxBpm > 0 then
  begin
    if LMinBpm = LMaxBpm then
      Result := Result + ' · ' + IntToStr(LMinBpm) + ' BPM'
    else
      Result := Result + ' · ' + IntToStr(LMinBpm) + '–' + IntToStr(LMaxBpm) + ' BPM';
  end;
  if LTotSec > 0 then
    Result := Result + ' · ' + FormatClock(LTotSec);
  if LFits > 0 then
    Result := Result + ' · ' + IntToStr(LFits) + ' Fits';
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
  FAlbums := TJSArray.new;
  FSlicerBins := TJSArray.new;
  FQueue := nil;
  FSlicerEntry := nil;
  FActiveXRay := nil;
  FActiveScore := nil;
  FPollTimer := 0;
  FToastTimer := 0;
  FDeleteArmTimer := 0;
  FSlicerBlobUrl := '';
  FResultBlobUrl := '';
  FResultAudioSeq := 0;
  FSlicerAudioSeq := 0;
  FResultJobId := '';
  FResultPart := 6; // Full Mix
  FActiveCompare := 'after';
  FFitRating := 'unreviewed';
  FJobsStyleFilter := '';
  FJobsFitFilter := '';
  FJobsSearchFilter := '';
  FPlayerShelf := 'all';
  FPlayerFitFilter := '';
  FPlayerDateFilter := '';
  FPlayerSearch := '';
  FOpenAlbumKind := '';
  FOpenAlbumKey := '';
  FOpenAlbumTracks := TJSArray.new;
  FArtCache := TJSObject.new;
  FArtVariants := TJSObject.new;
  try
    if window.localStorage <> nil then
      if isString(window.localStorage.getItem('pythian_studio_art_variants_v1')) then
        if isObject(TJSJSON.parse(String(window.localStorage.getItem('pythian_studio_art_variants_v1')))) then
          FArtVariants := TJSObject(TJSJSON.parse(String(window.localStorage.getItem('pythian_studio_art_variants_v1'))));
  except
  end;
  FPlayQueue := nil;
  FPlayQueueIdx := -1;
  FIsSeeking := False;
  FToolsOpen := False;
  FActiveToolTab := 'stems';
  FModalAlbumId := '';
  FModalSeedJobId := '';
  FPickMode := '';
  FPickTargetId := '';
  FPickSearch := '';
  FDeleteArmedId := '';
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
  LSeq, LAttempt: Integer;
  function IsStale: Boolean;
  begin
    if AIsResult then Result := LSeq <> FResultAudioSeq
    else Result := LSeq <> FSlicerAudioSeq;
  end;
begin
  if not FOnline then
  begin
    SetLearnStatus('Native server not connected — unlock LAN session or start local Studio server.', True);
    Exit;
  end;
  if AIsResult then
  begin
    Inc(FResultAudioSeq);
    LSeq := FResultAudioSeq;
    LAudio := AudioEl('learn-result-audio');
  end
  else
  begin
    Inc(FSlicerAudioSeq);
    LSeq := FSlicerAudioSeq;
    LAudio := AudioEl('slicer-audio');
  end;
  if LAudio = nil then Exit;

  if not AIsResult then
    SetSlicerNotice('Loading audio preview…', False);
  try
    LResp := nil;
    for LAttempt := 0 to 1 do
    begin
      LResp := await(TJSResponse, ApiFetch(AUrl, 'GET', ''));
      if IsStale then Exit;
      if (LResp.status = 503) and (LAttempt = 0) then
      begin
        await(JSValue, TJSPromise.new(procedure(AResolve, AReject: TJSPromiseResolver)
        begin
          window.setTimeout(procedure begin AResolve(0); end, 400);
        end));
        if IsStale then Exit;
        Continue;
      end;
      Break;
    end;
    if IsStale or (LResp = nil) then Exit;
    if not LResp.ok then
    begin
      LErr := Trim(String(await(JSValue, LResp.text)));
      if IsStale then Exit;
      if LErr = '' then LErr := 'HTTP ' + IntToStr(LResp.status);
      if not AIsResult then
        SetSlicerNotice('Audio preview failed (HTTP ' + IntToStr(LResp.status) + '): ' + LErr,
          LResp.status = 422);
      SetLearnStatus('Audio load failed (HTTP ' + IntToStr(LResp.status) + '): ' + LErr, True);
      Exit;
    end;
    LBlob := await(JSValue, TLearnResponse(LResp).blob);
    if IsStale then Exit;
    LObjUrl := TLearnURL.createObjectURL(LBlob);
    if AIsResult then
    begin
      if FResultBlobUrl <> '' then TLearnURL.revokeObjectURL(FResultBlobUrl);
      FResultBlobUrl := LObjUrl;
      ClearErrorBanner;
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
      if IsStale then Exit;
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

  // 3b. Custom Studio Albums (synced across LAN/desktop/phone)
  LoadAlbums;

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
        if GetCompletedTracks.length > 0 then
          LLatestId := JStr(TJSObject(GetCompletedTracks[0]), 'job_id');
        if LLatestId <> '' then
          ShowJobResult(LLatestId, False, False);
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
  LPal: String;
  LSel: TJSHTMLSelectElement;
begin
  LPal := 'auto';
  LSel := SelectEl('learn-sound-palette');
  if (LSel <> nil) and (Trim(LSel.value) <> '') then
    LPal := LowerCase(Trim(LSel.value));

  if LPal = 'auto' then
  begin
    { Pure-DSP Audio-Driven Instrument Proposal (Experimental):
      Native worker measures the actual audio slice (Pluckiness, Guitar/Amp Wall,
      Cymbal Wash, Sub-Weight, Grit, Sub-Beat Drive) and selects matching
      instruments, drum kit, and amp/cab vs synth FX racks — zero tag guessing! }
    ABass := 'auto'; AChords := 'auto'; ALead := 'auto';
    ALevels := TJSArray.new(86, 82, 74, 86, 80, 56);
  end
  else if LPal = 'classical_piano' then
  begin
    ABass := 'grand-piano'; AChords := 'grand-piano'; ALead := 'grand-piano';
    ALevels := TJSArray.new(82, 78, 86, 0, 0, 0);
  end
  else if LPal = 'chamber_strings' then
  begin
    ABass := 'cello-bass'; AChords := 'bowed-strings'; ALead := 'bowed-strings';
    ALevels := TJSArray.new(80, 82, 82, 0, 0, 0);
  end
  else if LPal = 'stoner' then
  begin
    ABass := 'picked-rock-bass'; AChords := 'crunch-guitar'; ALead := 'fuzz-guitar';
    ALevels := TJSArray.new(88, 84, 78, 88, 84, 62);
  end
  else if LPal = 'clean_guitar' then
  begin
    ABass := 'picked-rock-bass'; AChords := 'clean-guitar'; ALead := 'plucked-string';
    ALevels := TJSArray.new(84, 84, 72, 82, 76, 52);
  end
  else if LPal = 'chillwave' then
  begin
    ABass := 'analog-bass'; AChords := 'unison-pad'; ALead := 'soft-lead';
    ALevels := TJSArray.new(84, 84, 62, 86, 78, 38);
  end
  else if LPal = 'lofi' then
  begin
    ABass := 'sub-bass'; AChords := 'lofi-keys'; ALead := 'clean-guitar';
    ALevels := TJSArray.new(82, 86, 66, 70, 64, 38);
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

procedure TStudioLearnWorkbench.ResetMultiGraphPins(const AResyncSliders: Boolean);
begin
  FMgBarArcPins := TJSObject.new;
  FMgBarTexPins := TJSObject.new;
  FMgPhrasePins := TJSObject.new;
  FMgBlendDonors := TJSArray.new;
  if AResyncSliders then
  begin
    FMgAcDirty := False;
    SyncAcousticSlidersFromXRay;
  end;
  RenderStyleBlendDonors;
  UpdateMultiGraphSummary;
end;

procedure TStudioLearnWorkbench.PopulateStyleDonorPicker;
var
  LSel: TJSHTMLSelectElement;
  LTracks: TJSArray;
  LJob, LProv: TJSObject;
  LOpt: TJSElement;
  I: Integer;
  LId, LTitle, LStyle, LSlice, LLabel, LCurVal: String;
  LBpm: Integer;
begin
  LSel := SelectEl('mg-blend-donor-select');
  if LSel = nil then Exit;
  LCurVal := LSel.value;
  LSel.innerHTML := '<option value="">Choose a completed track as Style Donor...</option>';
  LTracks := GetCompletedTracks;
  if LTracks = nil then Exit;
  for I := 0 to LTracks.length - 1 do
  begin
    LJob := TJSObject(LTracks[I]);
    LId := JStr(LJob, 'job_id', '');
    if LId = '' then Continue;
    LStyle := '';
    LTitle := LId;
    LSlice := '';
    LBpm := 0;
    if isObject(LJob['provenance']) then
    begin
      LProv := TJSObject(LJob['provenance']);
      LStyle := Trim(JStr(LProv, 'style_name', ''));
      LTitle := Trim(JStr(LProv, 'short_title', LId));
      LSlice := Trim(JStr(LProv, 'slice_label', ''));
      LBpm := Trunc(JNum(LProv, 'tempo_bpm', 0));
    end;
    LLabel := '';
    if LStyle <> '' then LLabel := '[' + LStyle + '] ';
    LLabel := LLabel + LTitle;
    if LSlice <> '' then LLabel := LLabel + ' (' + LSlice + ')';
    if LBpm > 0 then LLabel := LLabel + ' - ' + IntToStr(LBpm) + ' BPM';
    LOpt := document.createElement('option');
    LOpt.setAttribute('value', LId);
    LOpt.textContent := LLabel;
    LSel.appendChild(LOpt);
  end;
  if LCurVal <> '' then LSel.value := LCurVal;
end;

procedure TStudioLearnWorkbench.RenderStyleBlendDonors;
var
  LHost, LRow, LRange, LBtn: TJSElement;
  LObj: TJSObject;
  I, LTotalW, LW, LPct, LIdxCap: Integer;
  procedure BindDonorWeight(const AEl: TJSElement; const AIdx: Integer);
  begin
    Listen(AEl, 'input', procedure(AE: TJSEvent)
    var
      LItem: TJSObject;
    begin
      if (FMgBlendDonors = nil) or (AIdx < 0) or (AIdx >= FMgBlendDonors.length) then Exit;
      LItem := TJSObject(FMgBlendDonors[AIdx]);
      LItem['weight'] := Max(1, Min(100, StrToIntDef(TJSHTMLInputElement(AEl).value, 50)));
      RenderStyleBlendDonors;
      UpdateMultiGraphSummary;
    end);
  end;
  procedure BindDonorRemove(const AEl: TJSElement; const AIdx: Integer);
  begin
    Listen(AEl, 'click', procedure(AE: TJSEvent)
    begin
      RemoveStyleBlendDonor(AIdx);
    end);
  end;
begin
  LHost := El('mg-blend-donors-list');
  if LHost = nil then Exit;
  LHost.innerHTML := '';
  if (FMgBlendDonors = nil) or (FMgBlendDonors.length = 0) then Exit;

  LTotalW := 0;
  for I := 0 to FMgBlendDonors.length - 1 do
    Inc(LTotalW, Max(1, Trunc(JNum(TJSObject(FMgBlendDonors[I]), 'weight', 50))));
  if LTotalW < 1 then LTotalW := 1;

  for I := 0 to FMgBlendDonors.length - 1 do
  begin
    LIdxCap := I;
    LObj := TJSObject(FMgBlendDonors[I]);
    LW := Max(1, Min(100, Trunc(JNum(LObj, 'weight', 50))));
    LPct := Round((LW * 100.0) / LTotalW);
    LRow := document.createElement('div');
    LRow.className := 'mg-blend-donor-row';
    LRow.innerHTML :=
      '<span class="mg-blend-donor-label" title="' + EscapeHtml(JStr(LObj, 'label', '')) + '">' +
      EscapeHtml(JStr(LObj, 'label', '')) + '</span>' +
      '<div class="mg-blend-donor-weight">' +
      '<input type="range" min="1" max="100" value="' + IntToStr(LW) + '" aria-label="Style donor weight">' +
      '<span class="mg-blend-donor-pct">' + IntToStr(LPct) + '%</span></div>' +
      '<button type="button" class="btn" title="Remove donor">Remove</button>';
    LRange := LRow.querySelector('input[type="range"]');
    if LRange <> nil then BindDonorWeight(LRange, LIdxCap);
    LBtn := LRow.querySelector('button');
    if LBtn <> nil then BindDonorRemove(LBtn, LIdxCap);
    LHost.appendChild(LRow);
  end;
end;

procedure TStudioLearnWorkbench.AddStyleBlendDonor(const AJobId, ALabel: String);
var
  I: Integer;
  LRow: TJSObject;
begin
  if Trim(AJobId) = '' then Exit;
  if FMgBlendDonors = nil then FMgBlendDonors := TJSArray.new;
  if FMgBlendDonors.length >= 6 then
  begin
    ShowToast('Maximum 6 style donors per blend.', True);
    Exit;
  end;
  for I := 0 to FMgBlendDonors.length - 1 do
    if JStr(TJSObject(FMgBlendDonors[I]), 'job_id', '') = AJobId then
    begin
      ShowToast('That track is already in the style blend.', False);
      Exit;
    end;
  LRow := TJSObject.new;
  LRow['job_id'] := AJobId;
  LRow['label'] := ALabel;
  LRow['weight'] := 50;
  FMgBlendDonors.push(LRow);
  RenderStyleBlendDonors;
  UpdateMultiGraphSummary;
end;

procedure TStudioLearnWorkbench.RemoveStyleBlendDonor(const AIdx: Integer);
begin
  if (FMgBlendDonors = nil) or (AIdx < 0) or (AIdx >= FMgBlendDonors.length) then Exit;
  FMgBlendDonors.splice(AIdx, 1);
  RenderStyleBlendDonors;
  UpdateMultiGraphSummary;
end;

procedure TStudioLearnWorkbench.SyncAcousticSlidersFromXRay;
var
  LAc: TJSObject;
  procedure SetSlider(const AId: String; const AVal01: Double);
  var
    LP: Integer;
  begin
    LP := Max(0, Min(100, Round(AVal01 * 100.0)));
    if InputEl(AId) <> nil then InputEl(AId).value := IntToStr(LP);
    if El(AId + '-val') <> nil then El(AId + '-val').textContent := IntToStr(LP) + '%';
  end;
begin
  if (FActiveXRay = nil) or (not isObject(FActiveXRay['acoustic_profile'])) then Exit;
  LAc := TJSObject(FActiveXRay['acoustic_profile']);
  SetSlider('mg-ac-brightness', JNum(LAc, 'brightness', 0.45));
  SetSlider('mg-ac-space', JNum(LAc, 'space_tail', 0.50));
  SetSlider('mg-ac-grit', JNum(LAc, 'grit', 0.25));
  SetSlider('mg-ac-drive', JNum(LAc, 'sub_beat_drive', 0.30));
  SetSlider('mg-ac-bassp', JNum(LAc, 'bass_pulse', 0.35));
  SetSlider('mg-ac-pluck', JNum(LAc, 'pluckiness', 0.20));
  SetSlider('mg-ac-gtrfuzz', JNum(LAc, 'guitar_fuzz', 0.20));
  SetSlider('mg-ac-cymbal', JNum(LAc, 'cymbal_wash', 0.15));
  SetSlider('mg-ac-purity', JNum(LAc, 'harmonic_purity', 0.55));
  SetSlider('mg-ac-soft', JNum(LAc, 'attack_softness', 0.45));
  SetSlider('mg-ac-drums', JNum(LAc, 'drum_presence', 0.40));
  SetSlider('mg-ac-dyn', JNum(LAc, 'dynamic_range', 0.35));
  if SelectEl('mg-ac-family') <> nil then SelectEl('mg-ac-family').value := '';
  if El('mg-ac-family-val') <> nil then
    El('mg-ac-family-val').textContent := JStr(LAc, 'timbre_family_label', 'Auto');
end;

procedure TStudioLearnWorkbench.UpdateMultiGraphSummary;
var
  LArcKeys, LTexKeys, LPhrKeys: TJSStringDynArray;
  LBarPins, LPhrPins, LDonorCnt: Integer;
  LTxt: String;
begin
  if FMgBarArcPins = nil then FMgBarArcPins := TJSObject.new;
  if FMgBarTexPins = nil then FMgBarTexPins := TJSObject.new;
  if FMgPhrasePins = nil then FMgPhrasePins := TJSObject.new;
  if FMgBlendDonors = nil then FMgBlendDonors := TJSArray.new;
  LArcKeys := TJSObject.keys(FMgBarArcPins);
  LTexKeys := TJSObject.keys(FMgBarTexPins);
  LPhrKeys := TJSObject.keys(FMgPhrasePins);
  LBarPins := Length(LArcKeys) + Length(LTexKeys);
  LPhrPins := Length(LPhrKeys);
  LDonorCnt := FMgBlendDonors.length;
  LTxt := IntToStr(LBarPins + LPhrPins) + ' pin' + IfThen(LBarPins + LPhrPins = 1, '', 's');
  if LDonorCnt > 0 then LTxt := LTxt + ' · ' + IntToStr(LDonorCnt) + ' style donor' + IfThen(LDonorCnt = 1, '', 's');
  if FMgAcDirty then LTxt := LTxt + ' · custom DSP';
  if El('mg-pins-badge') <> nil then
    El('mg-pins-badge').textContent := LTxt;
  if El('mg-pins-summary') <> nil then
  begin
    if (LBarPins = 0) and (LPhrPins = 0) and (LDonorCnt = 0) and (not FMgAcDirty) then
      El('mg-pins-summary').textContent := 'Tap any Graph 2 bar or Graph 3 phrase to pin constraints, tune DSP overrides, or add Style Donors below to transfer blended style graphs onto this song''s Graph 1 harmony.'
    else
      El('mg-pins-summary').textContent := 'Active constraints: ' + IntToStr(LBarPins) + ' Graph 2 bar pin(s), ' +
        IntToStr(LPhrPins) + ' Graph 3 phrase pin(s)' +
        IfThen(LDonorCnt > 0, ', ' + IntToStr(LDonorCnt) + ' cross-song Style Donor(s)', '') +
        IfThen(FMgAcDirty, ', plus custom Experimental DSP overrides', '') + '.';
  end;
end;

procedure TStudioLearnWorkbench.CycleBarArcPin(const ABarIdx: Integer);
const
  CArcs: array[0..6] of String = ('', 'arc_drop', 'arc_peak', 'arc_lift', 'arc_pulse', 'arc_intro', 'arc_resolve');
var
  LKey, LCur, LNext: String;
  I: Integer;
begin
  if FMgBarArcPins = nil then FMgBarArcPins := TJSObject.new;
  LKey := IntToStr(ABarIdx);
  LCur := JStr(FMgBarArcPins, LKey, '');
  LNext := CArcs[1];
  for I := 0 to High(CArcs) do
    if CArcs[I] = LCur then
    begin
      LNext := CArcs[(I + 1) mod Length(CArcs)];
      Break;
    end;
  if LNext = '' then
    jsDelete(FMgBarArcPins, LKey)
  else
    FMgBarArcPins[LKey] := LNext;
  DrawXRayViews;
end;

procedure TStudioLearnWorkbench.CycleBarTexPin(const ABarIdx: Integer);
const
  CTexs: array[0..15] of String = ('', 'tex_chamber_poly', 'tex_arpeggio_flow',
    'tex_blues_pocket', 'tex_power_riff', 'tex_palm_chug', 'tex_halftime_heavy',
    'tex_strum_groove', 'tex_arp16_up', 'tex_arp16_updown', 'tex_octave_pump',
    'tex_eighth_drive', 'tex_gated_pulse', 'tex_warm_pocket', 'tex_open_wash', 'tex_chime_eighth');
var
  LKey, LCur, LNext: String;
  I: Integer;
begin
  if FMgBarTexPins = nil then FMgBarTexPins := TJSObject.new;
  LKey := IntToStr(ABarIdx);
  LCur := JStr(FMgBarTexPins, LKey, '');
  LNext := CTexs[1];
  for I := 0 to High(CTexs) do
    if CTexs[I] = LCur then
    begin
      LNext := CTexs[(I + 1) mod Length(CTexs)];
      Break;
    end;
  if LNext = '' then
    jsDelete(FMgBarTexPins, LKey)
  else
    FMgBarTexPins[LKey] := LNext;
  DrawXRayViews;
end;

procedure TStudioLearnWorkbench.CyclePhraseRolePin(const APhraseIdx: Integer);
const
  CRoles: array[0..12] of String = ('', 'phr_learned_motif', 'phr_learned_var', 'phr_native_follow',
    'phr_blues_vocal', 'phr_solo_flurry', 'phr_riff_unison',
    'phr_motif_a', 'phr_motif_a_var', 'phr_motif_b',
    'phr_call_resp', 'phr_arp_counter', 'phr_breath');
var
  LKey, LCur, LNext: String;
  I: Integer;
begin
  if FMgPhrasePins = nil then FMgPhrasePins := TJSObject.new;
  LKey := IntToStr(APhraseIdx);
  LCur := JStr(FMgPhrasePins, LKey, '');
  LNext := CRoles[1];
  for I := 0 to High(CRoles) do
    if CRoles[I] = LCur then
    begin
      LNext := CRoles[(I + 1) mod Length(CRoles)];
      Break;
    end;
  if LNext = '' then
    jsDelete(FMgPhrasePins, LKey)
  else
    FMgPhrasePins[LKey] := LNext;
  DrawXRayViews;
end;

procedure TStudioLearnWorkbench.StartMultiGraphResolve;
var
  LProjId, LSnapHash, LJobId, LKey, LArc, LTex, LRole: String;
  LProjRev, LSeed, LTempo, I, LBarIdx, LPhrIdx: Integer;
  LDurMs: Double;
  LWrite, LInst, LMg, LAcOv, LPinRow, LBlendObj, LDonorItem: TJSObject;
  LProdArr, LPhrArr, LInsts, LLevels, LSeeds, LParts, LDonorsArr: TJSArray;
  LKeys: TJSStringDynArray;
  LSeenBars: TJSObject;
  LResp: TJSResponse;
  LRespObj: TJSObject;
begin
  if (not FOnline) or (FActiveXRay = nil) then
  begin
    ShowToast('Open a completed track first to re-solve with multi-graph pins.', True);
    Exit;
  end;
  LProjId := JStr(FActiveXRay, 'project_id', '');
  LProjRev := Trunc(JNum(FActiveXRay, 'project_revision', 0));
  LSnapHash := JStr(FActiveXRay, 'project_snapshot_sha256', '');
  if (LProjId = '') or (LProjRev < 1) or (LSnapHash = '') then
  begin
    ShowToast('This track does not carry a saved project binding for multi-graph re-solve.', True);
    Exit;
  end;

  LSeed := StrToIntDef(InputEl('mg-seed').value, 2027);
  if LSeed < 1 then LSeed := 2027;
  LTempo := Max(40, Min(240, Trunc(JNum(FActiveXRay, 'tempo_bpm', 100))));
  LDurMs := Round((Max(48000.0, JNum(FActiveXRay, 'music_frames', 720000)) /
    Max(8000.0, JNum(FActiveXRay, 'sample_rate', 24000))) * 1000.0);
  LDurMs := Max(4000.0, Min(600000.0, LDurMs));

  LInsts := TJSArray.new('analog-bass', 'unison-pad', 'soft-lead');
  if isArray(FActiveXRay['instruments']) and (TJSArray(FActiveXRay['instruments']).length = 3) then
    LInsts := TJSArray.new(
      String(TJSArray(FActiveXRay['instruments'])[0]),
      String(TJSArray(FActiveXRay['instruments'])[1]),
      String(TJSArray(FActiveXRay['instruments'])[2]));

  LLevels := TJSArray.new(82, 74, 72, 86, 82, 66);
  if isArray(FActiveXRay['parts']) then
  begin
    LParts := TJSArray(FActiveXRay['parts']);
    if LParts.length = 6 then
    begin
      LLevels := TJSArray.new;
      for I := 0 to 5 do
        LLevels.push(Max(0, Min(100, Trunc(JNum(TJSObject(LParts[I]), 'level', 75)))));
    end;
  end;

  // Build multi_graph override payload
  LMg := TJSObject.new;
  LProdArr := TJSArray.new;
  LSeenBars := TJSObject.new;
  if FMgBarArcPins <> nil then
  begin
    LKeys := TJSObject.keys(FMgBarArcPins);
    for I := 0 to High(LKeys) do LSeenBars[LKeys[I]] := True;
  end;
  if FMgBarTexPins <> nil then
  begin
    LKeys := TJSObject.keys(FMgBarTexPins);
    for I := 0 to High(LKeys) do LSeenBars[LKeys[I]] := True;
  end;
  LKeys := TJSObject.keys(LSeenBars);
  for I := 0 to High(LKeys) do
  begin
    LKey := LKeys[I];
    LBarIdx := StrToIntDef(LKey, -1);
    if LBarIdx < 0 then Continue;
    LArc := JStr(FMgBarArcPins, LKey, '');
    LTex := JStr(FMgBarTexPins, LKey, '');
    if (LArc = '') and (LTex = '') then Continue;
    LPinRow := TJSObject.new;
    LPinRow['bar'] := LBarIdx;
    if LArc <> '' then LPinRow['arc'] := LArc;
    if LTex <> '' then LPinRow['texture'] := LTex;
    LProdArr.push(LPinRow);
  end;
  if LProdArr.length > 0 then LMg['production_pins'] := LProdArr;

  LPhrArr := TJSArray.new;
  if FMgPhrasePins <> nil then
  begin
    LKeys := TJSObject.keys(FMgPhrasePins);
    for I := 0 to High(LKeys) do
    begin
      LKey := LKeys[I];
      LPhrIdx := StrToIntDef(LKey, -1);
      LRole := JStr(FMgPhrasePins, LKey, '');
      if (LPhrIdx < 0) or (LRole = '') then Continue;
      LPinRow := TJSObject.new;
      LPinRow['phrase'] := LPhrIdx;
      LPinRow['role'] := LRole;
      LPhrArr.push(LPinRow);
    end;
  end;
  if LPhrArr.length > 0 then LMg['phrase_pins'] := LPhrArr;

  if (FMgBlendDonors <> nil) and (FMgBlendDonors.length > 0) then
  begin
    LBlendObj := TJSObject.new;
    LBlendObj['apply_timbre'] := (InputEl('mg-blend-apply-timbre') = nil) or InputEl('mg-blend-apply-timbre').checked;
    LDonorsArr := TJSArray.new;
    for I := 0 to FMgBlendDonors.length - 1 do
    begin
      LDonorItem := TJSObject.new;
      LDonorItem['job_id'] := JStr(TJSObject(FMgBlendDonors[I]), 'job_id', '');
      LDonorItem['weight'] := Max(1, Min(100, Trunc(JNum(TJSObject(FMgBlendDonors[I]), 'weight', 50))));
      LDonorsArr.push(LDonorItem);
    end;
    LBlendObj['donors'] := LDonorsArr;
    LMg['style_blend'] := LBlendObj;
    if Boolean(LBlendObj['apply_timbre']) then
      LInsts := TJSArray.new('auto', 'auto', 'auto');
  end;

  if FMgAcDirty then
  begin
    LAcOv := TJSObject.new;
    if InputEl('mg-ac-brightness') <> nil then LAcOv['brightness'] := StrToIntDef(InputEl('mg-ac-brightness').value, 50);
    if InputEl('mg-ac-space') <> nil then LAcOv['space_tail'] := StrToIntDef(InputEl('mg-ac-space').value, 50);
    if InputEl('mg-ac-grit') <> nil then LAcOv['grit'] := StrToIntDef(InputEl('mg-ac-grit').value, 30);
    if InputEl('mg-ac-drive') <> nil then LAcOv['sub_beat_drive'] := StrToIntDef(InputEl('mg-ac-drive').value, 35);
    if InputEl('mg-ac-bassp') <> nil then LAcOv['bass_pulse'] := StrToIntDef(InputEl('mg-ac-bassp').value, 40);
    if InputEl('mg-ac-pluck') <> nil then LAcOv['pluckiness'] := StrToIntDef(InputEl('mg-ac-pluck').value, 20);
    if InputEl('mg-ac-gtrfuzz') <> nil then LAcOv['guitar_fuzz'] := StrToIntDef(InputEl('mg-ac-gtrfuzz').value, 20);
    if InputEl('mg-ac-cymbal') <> nil then LAcOv['cymbal_wash'] := StrToIntDef(InputEl('mg-ac-cymbal').value, 15);
    if InputEl('mg-ac-purity') <> nil then LAcOv['harmonic_purity'] := StrToIntDef(InputEl('mg-ac-purity').value, 55);
    if InputEl('mg-ac-soft') <> nil then LAcOv['attack_softness'] := StrToIntDef(InputEl('mg-ac-soft').value, 45);
    if InputEl('mg-ac-drums') <> nil then LAcOv['drum_presence'] := StrToIntDef(InputEl('mg-ac-drums').value, 40);
    if InputEl('mg-ac-dyn') <> nil then LAcOv['dynamic_range'] := StrToIntDef(InputEl('mg-ac-dyn').value, 35);
    if (SelectEl('mg-ac-family') <> nil) and (Trim(SelectEl('mg-ac-family').value) <> '') then
    begin
      LAcOv['timbre_family'] := Trim(SelectEl('mg-ac-family').value);
      if (InputEl('mg-ac-auto-inst') <> nil) and InputEl('mg-ac-auto-inst').checked then
        LInsts := TJSArray.new('auto', 'auto', 'auto');
    end;
    LMg['acoustic_overrides'] := LAcOv;
  end;

  LInst := TJSObject.new;
  LInst['tempo_bpm'] := LTempo;
  LInst['tonic'] := Trunc(JNum(FActiveXRay, 'tonic', 0));
  LInst['cells'] := 16;
  LInst['instruments'] := LInsts;
  LInst['levels'] := LLevels;
  LInst['multi_graph'] := LMg;

  LSeeds := TJSArray.new;
  LSeeds.push(LSeed);
  LJobId := 'mg-' + IntToStr(Round(TJSDate.now)) + '-' + IntToStr(Random(999999));
  LWrite := TJSObject.new;
  LWrite['format'] := 'pythian.studio.job.write.v1';
  LWrite['job_id'] := LJobId;
  LWrite['kind'] := 'instrumental_generate';
  LWrite['project_id'] := LProjId;
  LWrite['project_revision'] := LProjRev;
  LWrite['project_snapshot_sha256'] := LSnapHash;
  LWrite['duration_ms'] := Trunc(LDurMs);
  LWrite['seeds'] := LSeeds;
  LWrite['instrumental'] := LInst;

  ClearErrorBanner;
  if El('global-job-bar') <> nil then El('global-job-bar').removeAttribute('hidden');
  SetLearnStatus('Re-solving linked Graph 1 <-> Graph 2 -> Graph 3 with your constraints…', False, True);

  try
    LResp := await(TJSResponse, ApiFetch('/api/studio/job', 'POST', TJSJSON.stringify(LWrite)));
    if not LResp.ok then
    begin
      if El('global-job-bar') <> nil then El('global-job-bar').setAttribute('hidden', 'hidden');
      SetLearnStatus('Multi-Graph Re-Solve rejected (HTTP ' + IntToStr(LResp.status) + '): ' +
        Trim(String(await(JSValue, LResp.text))), True);
      Exit;
    end;
    LRespObj := TJSObject(await(JSValue, LResp.json));
    FActiveJobId := JStr(LRespObj, 'job_id');
    if InputEl('mg-seed') <> nil then InputEl('mg-seed').value := IntToStr(LSeed + 1);
    PollActiveJob;
  except
    on E: Exception do
    begin
      if El('global-job-bar') <> nil then El('global-job-bar').setAttribute('hidden', 'hidden');
      SetLearnStatus('Multi-Graph Re-Solve error: ' + E.Message, True);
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
  LStyle, LSrc, LSlice, LFit, LNote, LDateTxt: String;
  LBpm: Integer;
  LCreatedMs: Double;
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
  LCreatedMs := JNum(AProv, 'created_at_ms', 0);
  if (LCreatedMs <= 0) and (FResultJobId <> '') then
    LCreatedMs := TrackCreatedMs(FindJobById(FResultJobId));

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
  if El('prov-date-badge') <> nil then
  begin
    LDateTxt := FormatTrackDateShort(LCreatedMs, TJSDate.now);
    if LDateTxt <> '' then
    begin
      El('prov-date-badge').textContent := LDateTxt;
      El('prov-date-badge').setAttribute('title', 'Created ' + FormatTrackDateFull(LCreatedMs));
      El('prov-date-badge').removeAttribute('hidden');
    end
    else
      El('prov-date-badge').setAttribute('hidden', 'hidden');
  end;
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
  LExt, LGraph, LProv, LAcProf, LProd, LBarObj, LPhrase, LPhrObj: TJSObject;
  LProvs, LInsts, LSamps, LBars, LPhrases: TJSArray;
  LHost, LCard, LAcCard, LProdCard, LPhraseCard, LMgCard, LBarEl, LTexBtn: TJSElement;
  I, J, LPct, LSubdiv, LBarIdxCap, LPhrIdxCap: Integer;
  LH, LChips, LPerfTxt, LArcName, LTexName, LPinArc, LPinTex, LTotMeta: String;
  LRoleName, LPinRole, LDensName, LTrackKey: String;
  LHasOrig, LHasAnyMg: Boolean;
  LBeforeId: String;
  procedure BindBarClick(const AEl: TJSElement; const AIdx: Integer);
  begin
    Listen(AEl, 'click', procedure(AE: TJSEvent) begin CycleBarArcPin(AIdx); end);
  end;
  procedure BindTexClick(const AEl: TJSElement; const AIdx: Integer);
  begin
    Listen(AEl, 'click', procedure(AE: TJSEvent)
    begin
      AE.stopPropagation;
      CycleBarTexPin(AIdx);
    end);
  end;
  procedure BindPhraseClick(const AEl: TJSElement; const AIdx: Integer);
  begin
    Listen(AEl, 'click', procedure(AE: TJSEvent) begin CyclePhraseRolePin(AIdx); end);
  end;
  procedure AddAcMetric(const AContainer: TJSElement; const ALabel: String; const AVal01: Double);
  var
    LItem, LTrack, LFill: TJSElement;
    LP: Integer;
  begin
    LP := Max(0, Min(100, Round(AVal01 * 100.0)));
    LItem := document.createElement('div');
    LItem.className := 'xray-ac-metric';
    LItem.innerHTML := '<div class="xray-ac-head"><span>' + ALabel + '</span><strong>' +
      IntToStr(LP) + '%</strong></div>';
    LTrack := document.createElement('div');
    LTrack.className := 'xray-ac-track';
    LFill := document.createElement('div');
    LFill.className := 'xray-ac-fill';
    TJSHTMLElement(LFill).style.setProperty('width', IntToStr(LP) + '%');
    LTrack.appendChild(LFill);
    LItem.appendChild(LTrack);
    AContainer.appendChild(LItem);
  end;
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

  // 4b. Source Pure-DSP Acoustic Fingerprint & Audio-Driven Instrument Selection (Experimental)
  LAcCard := El('xray-acoustic-card');
  if LAcCard <> nil then
  begin
    if isObject(FActiveXRay['acoustic_profile']) and
       JBool(TJSObject(FActiveXRay['acoustic_profile']), 'valid', False) then
    begin
      LAcProf := TJSObject(FActiveXRay['acoustic_profile']);
      LAcCard.removeAttribute('hidden');
      LSubdiv := Trunc(JNum(LAcProf, 'pulse_subdivision', 2));
      if El('xray-acoustic-badge') <> nil then
      begin
        LH := Trim(JStr(LAcProf, 'timbre_family_label', ''));
        if LH <> '' then
          El('xray-acoustic-badge').textContent := 'Experimental DSP · ' + LH
        else if LSubdiv = 4 then
          El('xray-acoustic-badge').textContent := 'Experimental DSP · 16th Drive'
        else if LSubdiv = 2 then
          El('xray-acoustic-badge').textContent := 'Experimental DSP · 8th Pulse'
        else
          El('xray-acoustic-badge').textContent := 'Experimental DSP · Open Sustain';
      end;
      if El('xray-acoustic-summary') <> nil then
        El('xray-acoustic-summary').textContent :=
          JStr(LAcProf, 'summary', '') + ' · Centroid ' +
          IntToStr(Trunc(JNum(LAcProf, 'spectral_centroid_hz', 0))) + ' Hz · Rolloff85 ' +
          IntToStr(Trunc(JNum(LAcProf, 'rolloff85_hz', 0))) + ' Hz (zero ML)';
      LCard := El('xray-inst-sel-bar');
      if LCard <> nil then
      begin
        if isObject(FActiveXRay['instrument_selection']) then
        begin
          LProv := TJSObject(FActiveXRay['instrument_selection']);
          LCard.removeAttribute('hidden');
          LH := JStr(LProv, 'mode', 'operator_selected');
          LCard.innerHTML :=
            '<span class="xray-inst-badge">' +
            IfThen(LH = 'audio_proposed', 'Audio-Proposed (Experimental)', 'Operator-Selected') +
            '</span>' +
            '<strong>' + EscapeHtml(JoinJsonStrings(LProv['instruments'])) + '</strong>' +
            '<span class="xray-inst-reason">' + EscapeHtml(JStr(LProv, 'reason', '')) + '</span>';
        end
        else
          LCard.setAttribute('hidden', 'hidden');
      end;
      LHost := El('xray-acoustic-bars');
      if LHost <> nil then
      begin
        LHost.innerHTML := '';
        AddAcMetric(LHost, 'Brightness', JNum(LAcProf, 'brightness', 0));
        AddAcMetric(LHost, 'Sub-Weight', JNum(LAcProf, 'sub_weight', 0));
        AddAcMetric(LHost, 'Space / Reverb', JNum(LAcProf, 'space_tail', 0));
        AddAcMetric(LHost, 'Stereo Width', JNum(LAcProf, 'stereo_width', 0));
        AddAcMetric(LHost, 'Grit / Drive', JNum(LAcProf, 'grit', 0));
        AddAcMetric(LHost, 'Punch', JNum(LAcProf, 'punch', 0));
        AddAcMetric(LHost, 'Sub-Beat Drive', JNum(LAcProf, 'sub_beat_drive', 0));
        AddAcMetric(LHost, 'Bass Pulse', JNum(LAcProf, 'bass_pulse', 0));
        AddAcMetric(LHost, 'Pluckiness', JNum(LAcProf, 'pluckiness', 0));
        AddAcMetric(LHost, 'Guitar / Amp Wall', JNum(LAcProf, 'guitar_fuzz', 0));
        AddAcMetric(LHost, 'Cymbal Wash', JNum(LAcProf, 'cymbal_wash', 0));
        AddAcMetric(LHost, 'Harmonic Purity', JNum(LAcProf, 'harmonic_purity', 0.55));
        AddAcMetric(LHost, 'Attack Softness', JNum(LAcProf, 'attack_softness', 0.45));
        AddAcMetric(LHost, 'Drum Presence', JNum(LAcProf, 'drum_presence', 0.40));
        AddAcMetric(LHost, 'Dynamic Range', JNum(LAcProf, 'dynamic_range', 0.35));
      end;
      LCard := El('xray-family-scores');
      if LCard <> nil then
      begin
        if isObject(LAcProf['family_scores']) then
        begin
          LProv := TJSObject(LAcProf['family_scores']);
          LCard.removeAttribute('hidden');
          LH := JStr(LAcProf, 'timbre_family', '');
          LCard.innerHTML :=
            '<span class="xray-fam-pill' + IfThen(LH = 'acoustic_piano', ' is-top', '') + '">Piano: ' + IntToStr(Round(JNum(LProv, 'acoustic_piano', 0))) + '</span>' +
            '<span class="xray-fam-pill' + IfThen(LH = 'chamber_strings', ' is-top', '') + '">Strings: ' + IntToStr(Round(JNum(LProv, 'chamber_strings', 0))) + '</span>' +
            '<span class="xray-fam-pill' + IfThen(LH = 'rock_guitar', ' is-top', '') + '">Rock Guitar: ' + IntToStr(Round(JNum(LProv, 'rock_guitar', 0))) + '</span>' +
            '<span class="xray-fam-pill' + IfThen(LH = 'clean_plucked', ' is-top', '') + '">Clean Plucked: ' + IntToStr(Round(JNum(LProv, 'clean_plucked', 0))) + '</span>' +
            '<span class="xray-fam-pill' + IfThen(LH = 'electronic_synth', ' is-top', '') + '">Synth: ' + IntToStr(Round(JNum(LProv, 'electronic_synth', 0))) + '</span>' +
            '<span class="xray-fam-pill' + IfThen(LH = 'ambient_wash', ' is-top', '') + '">Ambient: ' + IntToStr(Round(JNum(LProv, 'ambient_wash', 0))) + '</span>';
        end
        else
          LCard.setAttribute('hidden', 'hidden');
      end;
    end
    else
      LAcCard.setAttribute('hidden', 'hidden');
  end;

  // Reset multi-graph interactive pins whenever switching to a different track
  LTrackKey := JStr(FActiveXRay, 'job_id', '');
  if LTrackKey <> FMgTrackId then
  begin
    FMgTrackId := LTrackKey;
    ResetMultiGraphPins(True);
    if (InputEl('mg-seed') <> nil) and (JNum(FActiveXRay, 'seed', 0) > 0) then
      InputEl('mg-seed').value := IntToStr(Trunc(JNum(FActiveXRay, 'seed', 2026)) + 1);
  end;

  LHasAnyMg := False;

  // 4c. Linked Multi-Graph WFC Production & Sub-Beat Texture (Graph 2 — Interactive Pins!)
  LProdCard := El('xray-prod-card');
  if LProdCard <> nil then
  begin
    if isObject(FActiveXRay['production_graph']) and
       JBool(TJSObject(FActiveXRay['production_graph']), 'enabled', False) then
    begin
      LHasAnyMg := True;
      LProd := TJSObject(FActiveXRay['production_graph']);
      LProdCard.removeAttribute('hidden');
      if El('xray-prod-badge') <> nil then
        El('xray-prod-badge').textContent := JStr(LProd, 'shape', '2-Pass WFC') +
          IfThen(JBool(LProd, 'learned_from_corpus', False),
            ' · Corpus-Learned (' + IntToStr(Trunc(JNum(LProd, 'learned_bar_count', 0))) + ' bars)', '');
      if El('xray-prod-summary') <> nil then
        El('xray-prod-summary').textContent :=
          IfThen(JStr(LProd, 'learned_summary', '') <> '', JStr(LProd, 'learned_summary', '') + ' · ', '') +
          'Textures: ' + JStr(LProd, 'texture_summary', 'warm_pocket') +
          ' · Seed ' + IntToStr(Trunc(JNum(LProd, 'seed', 0)));
      if El('xray-prod-arc-flow') <> nil then
        El('xray-prod-arc-flow').textContent := 'Pass 0 (macro_arc): ' + JStr(LProd, 'arc_summary', '');
      LHost := El('xray-prod-bars');
      if (LHost <> nil) and isArray(LProd['bars']) then
      begin
        LHost.innerHTML := '';
        LBars := TJSArray(LProd['bars']);
        for I := 0 to LBars.length - 1 do
        begin
          LBarIdxCap := I;
          LBarObj := TJSObject(LBars[I]);
          LPinArc := JStr(FMgBarArcPins, IntToStr(I), '');
          LPinTex := JStr(FMgBarTexPins, IntToStr(I), '');
          LArcName := IfThen(LPinArc <> '', LPinArc, JStr(LBarObj, 'arc', 'arc_pulse'));
          LTexName := IfThen(LPinTex <> '', LPinTex, JStr(LBarObj, 'texture', 'tex_warm_pocket'));
          LPct := Trunc(JNum(LBarObj, 'dyn_pct', 100));
          LTotMeta := 'bass:' + JStr(LBarObj, 'bass', 'sustain');
          if JStr(LBarObj, 'guitar', 'none') <> 'none' then
            LTotMeta := LTotMeta + ' · gtr:' + JStr(LBarObj, 'guitar', 'none')
          else
            LTotMeta := LTotMeta + ' · arp:' + JStr(LBarObj, 'arp', 'off');
          LBarEl := document.createElement('div');
          LBarEl.className := 'xray-prod-bar ' + StringReplace(LArcName, '_', '-', [rfReplaceAll]) +
            IfThen((LPinArc <> '') or (LPinTex <> '') or JBool(LBarObj, 'pinned', False), ' is-pinned', '');
          LBarEl.setAttribute('role', 'button');
          LBarEl.setAttribute('title', 'Tap to cycle macro_arc pin for Bar ' + IntToStr(I + 1));
          LBarEl.innerHTML :=
            '<div class="xray-prod-bar-top"><span>Bar ' + IntToStr(I + 1) +
            IfThen((LPinArc <> '') or (LPinTex <> ''), ' <span class="xray-pin-tag">PIN</span>', '') +
            '</span><span>' + IntToStr(LPct) + '%</span></div>' +
            '<div class="xray-prod-bar-meta">' + StringReplace(LArcName, 'arc_', '', []) + '</div>' +
            '<div class="xray-prod-bar-meta">' + LTotMeta + '</div>';
          LTexBtn := document.createElement('button');
          LTexBtn.setAttribute('type', 'button');
          LTexBtn.className := 'xray-pin-chip' + IfThen(LPinTex <> '', ' is-pinned', '');
          LTexBtn.textContent := IfThen(LPinTex <> '', 'pin:', '') + StringReplace(LTexName, 'tex_', '', []);
          LTexBtn.setAttribute('title', 'Tap to cycle texture pin for Bar ' + IntToStr(I + 1));
          BindTexClick(LTexBtn, LBarIdxCap);
          LBarEl.appendChild(LTexBtn);
          BindBarClick(LBarEl, LBarIdxCap);
          LHost.appendChild(LBarEl);
        end;
      end;
    end
    else
      LProdCard.setAttribute('hidden', 'hidden');
  end;

  // 4d. Linked Melodic Motif & Phrase Graph (Graph 3 — Interactive Pins!)
  LPhraseCard := El('xray-phrase-card');
  if LPhraseCard <> nil then
  begin
    if isObject(FActiveXRay['phrase_graph']) and
       JBool(TJSObject(FActiveXRay['phrase_graph']), 'enabled', False) then
    begin
      LHasAnyMg := True;
      LPhrase := TJSObject(FActiveXRay['phrase_graph']);
      LPhraseCard.removeAttribute('hidden');
      if El('xray-phrase-badge') <> nil then
        El('xray-phrase-badge').textContent := JStr(LPhrase, 'shape', '2-Pass Phrase WFC') +
          IfThen(JBool(LPhrase, 'learned_from_corpus', False),
            ' · ' + IntToStr(Trunc(JNum(LPhrase, 'mined_motif_count', 0))) + ' Mined Motifs', '');
      if El('xray-phrase-summary') <> nil then
        El('xray-phrase-summary').textContent :=
          IfThen(JStr(LPhrase, 'learned_summary', '') <> '', JStr(LPhrase, 'learned_summary', '') + ' · ', '') +
          'Densities: ' + JStr(LPhrase, 'density_summary', 'lyrical_hook') +
          ' · Tap any 2-bar phrase to pin its motif role';
      if El('xray-phrase-flow') <> nil then
        El('xray-phrase-flow').textContent := 'Pass 0 (phrase_role): ' + JStr(LPhrase, 'role_summary', '');
      LCard := El('xray-mined-motifs');
      if LCard <> nil then
      begin
        if isArray(LPhrase['motifs_preview']) and (TJSArray(LPhrase['motifs_preview']).length > 0) then
        begin
          LCard.removeAttribute('hidden');
          LSamps := TJSArray(LPhrase['motifs_preview']);
          LChips := '<div class="xray-motif-line"><strong>Mined 2-Bar Chord-Relative Motifs (Graph 3 Bank):</strong></div>';
          for I := 0 to Min(5, LSamps.length - 1) do
            LChips := LChips + '<div class="xray-motif-line">' + EscapeHtml(String(LSamps[I])) + '</div>';
          LCard.innerHTML := LChips;
        end
        else
          LCard.setAttribute('hidden', 'hidden');
      end;
      LHost := El('xray-phrase-cells');
      if (LHost <> nil) and isArray(LPhrase['phrases']) then
      begin
        LHost.innerHTML := '';
        LPhrases := TJSArray(LPhrase['phrases']);
        for I := 0 to LPhrases.length - 1 do
        begin
          LPhrIdxCap := I;
          LPhrObj := TJSObject(LPhrases[I]);
          LPinRole := JStr(FMgPhrasePins, IntToStr(I), '');
          LRoleName := IfThen(LPinRole <> '', LPinRole, JStr(LPhrObj, 'role', 'phr_motif_a'));
          LDensName := JStr(LPhrObj, 'density', 'cd_lyrical_hook');
          LBarEl := document.createElement('div');
          LBarEl.className := 'xray-phrase-card role-' +
            StringReplace(StringReplace(LRoleName, 'phr_', '', []), '_', '-', [rfReplaceAll]) +
            IfThen((LPinRole <> '') or JBool(LPhrObj, 'pinned', False), ' is-pinned', '');
          LBarEl.setAttribute('role', 'button');
          LBarEl.setAttribute('title', 'Tap to cycle melodic motif role pin for Phrase ' + IntToStr(I + 1));
          LBarEl.innerHTML :=
            '<div class="xray-prod-bar-top"><span>Phrase ' + IntToStr(I + 1) +
            IfThen(LPinRole <> '', ' <span class="xray-pin-tag">PIN</span>', '') +
            '</span><span>Bars ' + IntToStr(Trunc(JNum(LPhrObj, 'start_bar', I * 2)) + 1) + '–' +
            IntToStr(Trunc(JNum(LPhrObj, 'end_bar', I * 2 + 1)) + 1) + '</span></div>' +
            '<div class="xray-prod-bar-meta">role: ' + StringReplace(LRoleName, 'phr_', '', []) + '</div>' +
            '<div class="xray-prod-bar-meta">contour: ' + StringReplace(LDensName, 'cd_', '', []) +
            ' · breath ' + IntToStr(Trunc(JNum(LPhrObj, 'breath_pct', 30))) + '%</div>';
          BindPhraseClick(LBarEl, LPhrIdxCap);
          LHost.appendChild(LBarEl);
        end;
      end;
    end
    else
      LPhraseCard.setAttribute('hidden', 'hidden');
  end;

  LMgCard := El('xray-mg-card');
  if LMgCard <> nil then
  begin
    if LHasAnyMg and (JStr(FActiveXRay, 'project_id', '') <> '') then
    begin
      LMgCard.removeAttribute('hidden');
      PopulateStyleDonorPicker;
      RenderStyleBlendDonors;
      LCard := El('xray-style-blend-banner');
      if LCard <> nil then
      begin
        if isObject(FActiveXRay['style_blend']) and JBool(TJSObject(FActiveXRay['style_blend']), 'applied', False) then
        begin
          LProv := TJSObject(FActiveXRay['style_blend']);
          LCard.removeAttribute('hidden');
          LCard.innerHTML :=
            '<span class="xray-inst-badge">Cross-Song Style Blend</span>' +
            '<strong>' + EscapeHtml(JStr(LProv, 'donor_summary', '')) + '</strong>' +
            '<span class="xray-inst-reason">Applied onto this song''s learned Graph 1 harmony (' +
            IntToStr(Trunc(JNum(LProv, 'blended_bars', 0))) + ' corpus bars, ' +
            IntToStr(Trunc(JNum(LProv, 'blended_motifs', 0))) + ' blended motifs' +
            IfThen(JBool(LProv, 'apply_timbre', True), ', timbre blended', ', kept target instruments') + ').</span>';
        end
        else
          LCard.setAttribute('hidden', 'hidden');
      end;
      UpdateMultiGraphSummary;
    end
    else
      LMgCard.setAttribute('hidden', 'hidden');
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

  // 6. Contextual X-Ray health dot on Now Playing -> Tools toggle button
  if El('np-tools-dot') <> nil then
  begin
    LH := 'ok';
    if isObject(FActiveXRay['extraction']) then
    begin
      LExt := TJSObject(FActiveXRay['extraction']);
      if (JStr(LExt, 'health', 'ok') = 'error') or (JStr(LExt, 'health', 'ok') = 'err') then
        LH := 'err'
      else if (JStr(LExt, 'health', 'ok') = 'warn') or (JStr(LExt, 'health', 'ok') = 'sparse') then
        LH := 'warn';
    end;
    if isObject(FActiveXRay['wfc_graph']) then
    begin
      LGraph := TJSObject(FActiveXRay['wfc_graph']);
      if (JStr(LGraph, 'health', 'ok') = 'error') or (JStr(LGraph, 'health', 'ok') = 'err') then
        LH := 'err'
      else if (LH = 'ok') and ((JStr(LGraph, 'health', 'ok') = 'warn') or
        (JStr(LGraph, 'health', 'ok') = 'single') or (JStr(LGraph, 'health', 'ok') = 'sparse')) then
        LH := 'warn';
    end;
    if LH = 'ok' then
      El('np-tools-dot').setAttribute('hidden', 'hidden')
    else
    begin
      El('np-tools-dot').removeAttribute('hidden');
      if LH = 'err' then
        El('np-tools-dot').classList.add('is-err')
      else
        El('np-tools-dot').classList.remove('is-err');
    end;
  end;
  SyncNowPlayingHeader;

  // 7. Draw Unified Stage Piano Roll from real decoded decision journal!
  if El('learned-score-meta') <> nil then
    El('learned-score-meta').textContent :=
      'Showing ' + IntToStr(Trunc(JNum(FActiveScore, 'preview_cells', 0))) + ' of ' +
      IntToStr(Trunc(JNum(FActiveXRay, 'total_cells', 0))) + ' WFC cells · ' +
      IntToStr(Trunc(JNum(FActiveXRay, 'tempo_bpm', 116))) + ' BPM · Seed ' +
      IntToStr(Trunc(JNum(FActiveXRay, 'seed', 0)));
  DrawJobPianoRoll(CanvasEl('learned-piano-canvas'), FActiveScore, 0, FResultPart);
end;

procedure TStudioLearnWorkbench.ShowJobResult(const AJobId: String;
  const ASwitchToStage: Boolean; const AAutoPlay: Boolean);
var
  LSel: TJSHTMLSelectElement;
  LDock: TJSElement;
begin
  if AJobId = '' then Exit;
  FResultJobId := AJobId;
  FActiveCompare := 'after';
  if El('stage-learned-empty') <> nil then El('stage-learned-empty').setAttribute('hidden', 'hidden');
  if El('learn-result-box') <> nil then El('learn-result-box').removeAttribute('hidden');
  if El('learn-result-id') <> nil then El('learn-result-id').textContent := AJobId;
  LDock := El('now-playing-dock');
  if LDock <> nil then LDock.removeAttribute('hidden');
  if document.body <> nil then document.body.classList.add('has-now-playing');
  LSel := SelectEl('stage-job-select');
  if LSel <> nil then LSel.value := AJobId;
  if ASwitchToStage then
  begin
    GoMainTab('compose');
    SwitchStageMode('learned');
  end;
  SyncNowPlayingHeader;
  DrawToolAlbumChecks;
  SyncPlayingUI;
  PlayCompareSlot('after', AAutoPlay);
  LoadJobXRay(AJobId);
end;

procedure TStudioLearnWorkbench.PlayCompareSlot(const ASlot: String; const AAutoPlay: Boolean);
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
    PlayResultPart(6, AAutoPlay);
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
  if (not FToolsOpen) or (FActiveToolTab <> 'xray') or (FActiveScore = nil) then Exit;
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
    DrawMusicLibrary;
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
          IfThen(TrackCreatedMs(LItem) > 0, EscapeHtml(FormatTrackDateShort(TrackCreatedMs(LItem), TJSDate.now)) + ' · ', '') +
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
  DrawMusicLibrary;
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

function TStudioLearnWorkbench.FindJobById(const AJobId: String): TJSObject;
var
  I: Integer;
  LRow: TJSObject;
begin
  Result := nil;
  if AJobId = '' then Exit;
  for I := 0 to FJobs.length - 1 do
  begin
    LRow := TJSObject(FJobs[I]);
    if JStr(LRow, 'job_id') = AJobId then
      Exit(LRow);
  end;
end;

function TStudioLearnWorkbench.FindCustomAlbumById(const AAlbumId: String): TJSObject;
var
  I: Integer;
  LAlb: TJSObject;
begin
  Result := nil;
  if AAlbumId = '' then Exit;
  for I := 0 to FAlbums.length - 1 do
  begin
    LAlb := TJSObject(FAlbums[I]);
    if JStr(LAlb, 'id') = AAlbumId then
      Exit(LAlb);
  end;
end;

function TStudioLearnWorkbench.GetCompletedTracks: TJSArray;
var
  I, J: Integer;
  LItem, LA, LB: TJSObject;
  LMsA, LMsB: Double;
begin
  Result := TJSArray.new;
  for I := FJobs.length - 1 downto 0 do
  begin
    LItem := TJSObject(FJobs[I]);
    if (JStr(LItem, 'status') = 'completed') and
       (Pos('instrumental_', JStr(LItem, 'kind')) = 1) then
      Result.push(LItem);
  end;
  // Sort newest first by UTC creation timestamp (falls back to job_id descending)
  for I := 0 to Result.length - 2 do
    for J := I + 1 to Result.length - 1 do
    begin
      LA := TJSObject(Result[I]);
      LB := TJSObject(Result[J]);
      LMsA := TrackCreatedMs(LA);
      LMsB := TrackCreatedMs(LB);
      if (LMsB > LMsA) or ((LMsB = LMsA) and (CompareText(JStr(LB, 'job_id'), JStr(LA, 'job_id')) > 0)) then
      begin
        Result[I] := LB;
        Result[J] := LA;
      end;
    end;
end;

function TStudioLearnWorkbench.AlbumHasJob(const AAlbum: TJSObject; const AJobId: String): Boolean;
var
  LArr: TJSArray;
  I: Integer;
begin
  Result := False;
  if (AAlbum = nil) or (AJobId = '') or (not isArray(AAlbum['job_ids'])) then Exit;
  LArr := TJSArray(AAlbum['job_ids']);
  for I := 0 to LArr.length - 1 do
    if isString(LArr[I]) and (String(LArr[I]) = AJobId) then
      Exit(True);
end;

procedure TStudioLearnWorkbench.LoadAlbums;
var
  LResp: TJSResponse;
  LData: TJSObject;
  LCached: String;
  LParsed: JSValue;
begin
  // Hydrate quickly from localStorage fallback first
  try
    if window.localStorage <> nil then
    begin
      LCached := String(window.localStorage.getItem('pythian_studio_albums_v1'));
      if (LCached <> '') and (LCached <> 'null') then
      begin
        LParsed := TJSJSON.parse(LCached);
        if isArray(LParsed) then
          FAlbums := TJSArray(LParsed);
      end;
    end;
  except
  end;

  if not FOnline then
  begin
    DrawMusicLibrary;
    DrawToolAlbumChecks;
    Exit;
  end;

  try
    LResp := await(TJSResponse, ApiFetch('/api/studio/albums', 'GET', ''));
    if LResp.ok then
    begin
      LData := TJSObject(await(JSValue, LResp.json));
      if isArray(LData['albums']) then
      begin
        FAlbums := TJSArray(LData['albums']);
        try
          if window.localStorage <> nil then
            window.localStorage.setItem('pythian_studio_albums_v1', TJSJSON.stringify(FAlbums));
        except
        end;
      end;
      DrawMusicLibrary;
      DrawToolAlbumChecks;
    end;
  except
  end;
end;

procedure TStudioLearnWorkbench.SaveAlbums;
var
  LBody, LData: TJSObject;
  LResp: TJSResponse;
begin
  try
    if window.localStorage <> nil then
      window.localStorage.setItem('pythian_studio_albums_v1', TJSJSON.stringify(FAlbums));
  except
  end;
  DrawMusicLibrary;
  DrawToolAlbumChecks;

  if not FOnline then Exit;
  LBody := TJSObject.new;
  LBody['format'] := 'pythian.studio.albums.v1';
  LBody['albums'] := FAlbums;
  try
    LResp := await(TJSResponse, ApiFetch('/api/studio/albums', 'POST', TJSJSON.stringify(LBody)));
    if not LResp.ok then
    begin
      SetLearnStatus('Save albums failed (HTTP ' + IntToStr(LResp.status) + '): ' +
        Trim(String(await(JSValue, LResp.text))), True);
      Exit;
    end;
    LData := TJSObject(await(JSValue, LResp.json));
    if isArray(LData['albums']) then
    begin
      FAlbums := TJSArray(LData['albums']);
      try
        if window.localStorage <> nil then
          window.localStorage.setItem('pythian_studio_albums_v1', TJSJSON.stringify(FAlbums));
      except
      end;
      DrawMusicLibrary;
      DrawToolAlbumChecks;
    end;
  except
    on E: Exception do
      SetLearnStatus('Save albums error: ' + E.Message, True);
  end;
end;

procedure TStudioLearnWorkbench.ToggleJobInCustomAlbum(const AAlbumId, AJobId: String);
var
  LAlb: TJSObject;
  LOld, LNew: TJSArray;
  I: Integer;
  LFound: Boolean;
begin
  if (AAlbumId = '') or (AJobId = '') then Exit;
  LAlb := FindCustomAlbumById(AAlbumId);
  if LAlb = nil then Exit;
  LNew := TJSArray.new;
  LFound := False;
  if isArray(LAlb['job_ids']) then
  begin
    LOld := TJSArray(LAlb['job_ids']);
    for I := 0 to LOld.length - 1 do
      if isString(LOld[I]) then
      begin
        if String(LOld[I]) = AJobId then
          LFound := True
        else
          LNew.push(String(LOld[I]));
      end;
  end;
  if not LFound then
    LNew.push(AJobId);
  LAlb['job_ids'] := LNew;
  SaveAlbums;
  if LFound then
    ShowToast('Removed track from "' + JStr(LAlb, 'name', 'Album') + '"')
  else
    ShowToast('Added track to "' + JStr(LAlb, 'name', 'Album') + '"');
end;

procedure TStudioLearnWorkbench.CreateOrUpdateCustomAlbum(const AName, ADesc: String);
var
  LName, LDesc, LId: String;
  LAlb: TJSObject;
  LJobsArr: TJSArray;
begin
  LName := Trim(AName);
  LDesc := Trim(ADesc);
  if LName = '' then
  begin
    ShowToast('Enter an album name first.', True);
    Exit;
  end;

  if FModalAlbumId <> '' then
  begin
    LAlb := FindCustomAlbumById(FModalAlbumId);
    if LAlb <> nil then
    begin
      LAlb['name'] := LName;
      LAlb['description'] := LDesc;
      SaveAlbums;
      ShowToast('Updated custom album "' + LName + '"');
    end;
  end
  else
  begin
    LId := MakeSafeAlbumId(LName);
    LAlb := TJSObject.new;
    LAlb['id'] := LId;
    LAlb['name'] := LName;
    LAlb['description'] := LDesc;
    LAlb['accent'] := '';
    LJobsArr := TJSArray.new;
    if FModalSeedJobId <> '' then
      LJobsArr.push(FModalSeedJobId);
    LAlb['job_ids'] := LJobsArr;
    FAlbums.push(LAlb);
    SaveAlbums;
    if FModalSeedJobId <> '' then
      ShowToast('Created "' + LName + '" with track added!')
    else
      ShowToast('Created custom album "' + LName + '"');
  end;
  CloseAlbumModal;
end;

procedure TStudioLearnWorkbench.DeleteCustomAlbum(const AAlbumId: String);
var
  LNew: TJSArray;
  LAlb: TJSObject;
  LName: String;
  I: Integer;
begin
  if AAlbumId = '' then Exit;
  LName := 'Album';
  LNew := TJSArray.new;
  for I := 0 to FAlbums.length - 1 do
  begin
    LAlb := TJSObject(FAlbums[I]);
    if JStr(LAlb, 'id') = AAlbumId then
      LName := JStr(LAlb, 'name', 'Album')
    else
      LNew.push(LAlb);
  end;
  FAlbums := LNew;
  if (FOpenAlbumKind = 'custom') and (FOpenAlbumKey = AAlbumId) then
  begin
    FOpenAlbumKind := '';
    FOpenAlbumKey := '';
  end;
  FDeleteArmedId := '';
  SaveAlbums;
  ShowToast('Deleted custom album "' + LName + '"');
end;

procedure TStudioLearnWorkbench.OpenAlbumModal(const AEditAlbumId: String; const ASeedJobId: String);
var
  LModal: TJSElement;
  LAlb: TJSObject;
begin
  FModalAlbumId := AEditAlbumId;
  FModalSeedJobId := ASeedJobId;
  LModal := El('album-modal');
  if LModal = nil then Exit;
  if AEditAlbumId <> '' then
  begin
    LAlb := FindCustomAlbumById(AEditAlbumId);
    if El('album-modal-title') <> nil then El('album-modal-title').textContent := 'Edit Custom Album';
    if InputEl('album-name-input') <> nil then InputEl('album-name-input').value := JStr(LAlb, 'name', '');
    if InputEl('album-desc-input') <> nil then InputEl('album-desc-input').value := JStr(LAlb, 'description', '');
  end
  else
  begin
    if El('album-modal-title') <> nil then El('album-modal-title').textContent := 'Create Custom Album';
    if InputEl('album-name-input') <> nil then InputEl('album-name-input').value := '';
    if InputEl('album-desc-input') <> nil then InputEl('album-desc-input').value := '';
  end;
  LModal.removeAttribute('hidden');
  if InputEl('album-name-input') <> nil then
    InputEl('album-name-input').focus;
end;

procedure TStudioLearnWorkbench.CloseAlbumModal;
begin
  FModalAlbumId := '';
  FModalSeedJobId := '';
  if El('album-modal') <> nil then
    El('album-modal').setAttribute('hidden', 'hidden');
end;

procedure TStudioLearnWorkbench.OpenAlbumPickModal(const AMode, ATargetId: String);
var
  LModal, LSearch, LQuick: TJSElement;
  LJob, LAlb: TJSObject;
begin
  FPickMode := AMode;
  FPickTargetId := ATargetId;
  FPickSearch := '';
  LModal := El('album-pick-modal');
  if LModal = nil then Exit;
  LSearch := El('album-pick-search');
  LQuick := El('album-pick-quick-row');
  if InputEl('album-pick-search') <> nil then InputEl('album-pick-search').value := '';
  if InputEl('album-pick-new-name') <> nil then InputEl('album-pick-new-name').value := '';

  if AMode = 'album' then
  begin
    LAlb := FindCustomAlbumById(ATargetId);
    if El('album-pick-title') <> nil then
      El('album-pick-title').textContent := 'Add Tracks to "' + JStr(LAlb, 'name', 'Album') + '"';
    if El('album-pick-sub') <> nil then
      El('album-pick-sub').textContent := 'Check any generated tracks to include in this custom album';
    if LSearch <> nil then LSearch.removeAttribute('hidden');
    if LQuick <> nil then LQuick.setAttribute('hidden', 'hidden');
  end
  else
  begin
    LJob := FindJobById(ATargetId);
    if El('album-pick-title') <> nil then
      El('album-pick-title').textContent := 'Add to Custom Album';
    if El('album-pick-sub') <> nil then
      El('album-pick-sub').textContent := TrackShortTitle(LJob);
    if LSearch <> nil then LSearch.setAttribute('hidden', 'hidden');
    if LQuick <> nil then LQuick.removeAttribute('hidden');
  end;
  DrawAlbumPickList;
  LModal.removeAttribute('hidden');
end;

procedure TStudioLearnWorkbench.CloseAlbumPickModal;
begin
  FPickMode := '';
  FPickTargetId := '';
  FPickSearch := '';
  if El('album-pick-modal') <> nil then
    El('album-pick-modal').setAttribute('hidden', 'hidden');
end;

procedure TStudioLearnWorkbench.DrawAlbumPickList;
var
  LHost, LRow, LCopy: TJSElement;
  LChk: TJSHTMLInputElement;
  LTracks: TJSArray;
  LAlb, LJob, LProv: TJSObject;
  I, LCount: Integer;
  LId, LSub: String;
begin
  LHost := El('album-pick-list');
  if LHost = nil then Exit;
  LHost.innerHTML := '';

  if FPickMode = 'album' then
  begin
    LAlb := FindCustomAlbumById(FPickTargetId);
    if LAlb = nil then Exit;
    LTracks := GetCompletedTracks;
    for I := 0 to LTracks.length - 1 do
    begin
      LJob := TJSObject(LTracks[I]);
      if (FPickSearch <> '') and not TrackMatchesSearch(LJob, FPickSearch, '') then Continue;
      LId := JStr(LJob, 'job_id');
      LProv := TrackProv(LJob);
      LSub := TrackPrimaryStyle(LJob);
      if JStr(LProv, 'slice_label', '') <> '' then
        LSub := LSub + ' · ' + JStr(LProv, 'slice_label', '');
      if JNum(LProv, 'tempo_bpm', 0) > 0 then
        LSub := LSub + ' · ' + IntToStr(Trunc(JNum(LProv, 'tempo_bpm', 0))) + ' BPM';

      LRow := document.createElement('label');
      LRow.className := 'modal-pick-row';
      LChk := TJSHTMLInputElement(document.createElement('input'));
      LChk.setAttribute('type', 'checkbox');
      LChk.checked := AlbumHasJob(LAlb, LId);
      LChk.setAttribute('data-job-id', LId);
      Listen(LChk, 'change', procedure(AE: TJSEvent)
      begin
        ToggleJobInCustomAlbum(FPickTargetId, TJSElement(AE.currentTarget).getAttribute('data-job-id'));
      end);
      LRow.appendChild(LChk);
      LCopy := document.createElement('div');
      LCopy.className := 'modal-pick-copy';
      LCopy.innerHTML := '<strong>' + EscapeHtml(TrackShortTitle(LJob)) + '</strong><span>' + EscapeHtml(LSub) + '</span>';
      LRow.appendChild(LCopy);
      LHost.appendChild(LRow);
    end;
    if LHost.childNodes.length = 0 then
      LHost.innerHTML := '<p class="muted">No tracks match that filter.</p>';
  end
  else
  begin
    if FAlbums.length = 0 then
    begin
      LHost.innerHTML := '<p class="muted">No custom albums yet. Create one below to organize this track.</p>';
      Exit;
    end;
    for I := 0 to FAlbums.length - 1 do
    begin
      LAlb := TJSObject(FAlbums[I]);
      LId := JStr(LAlb, 'id');
      LCount := 0;
      if isArray(LAlb['job_ids']) then LCount := TJSArray(LAlb['job_ids']).length;
      LRow := document.createElement('label');
      LRow.className := 'modal-pick-row';
      LChk := TJSHTMLInputElement(document.createElement('input'));
      LChk.setAttribute('type', 'checkbox');
      LChk.checked := AlbumHasJob(LAlb, FPickTargetId);
      LChk.setAttribute('data-album-id', LId);
      Listen(LChk, 'change', procedure(AE: TJSEvent)
      begin
        ToggleJobInCustomAlbum(TJSElement(AE.currentTarget).getAttribute('data-album-id'), FPickTargetId);
        DrawAlbumPickList;
      end);
      LRow.appendChild(LChk);
      LCopy := document.createElement('div');
      LCopy.className := 'modal-pick-copy';
      LCopy.innerHTML := '<strong>' + EscapeHtml(JStr(LAlb, 'name', 'Album')) + '</strong><span>' +
        IntToStr(LCount) + IfThen(LCount = 1, ' track', ' tracks') + '</span>';
      LRow.appendChild(LCopy);
      LHost.appendChild(LRow);
    end;
  end;
end;

procedure TStudioLearnWorkbench.DrawToolAlbumChecks;
var
  LHost, LPill: TJSElement;
  LChk: TJSHTMLInputElement;
  LSpan: TJSElement;
  LAlb: TJSObject;
  I: Integer;
  LId: String;
begin
  LHost := El('tool-album-checks');
  if LHost = nil then Exit;
  LHost.innerHTML := '';
  if FResultJobId = '' then
  begin
    LHost.innerHTML := '<p class="muted">Select a track first.</p>';
    Exit;
  end;
  if FAlbums.length = 0 then
  begin
    LHost.innerHTML := '<p class="muted">No custom albums yet — click New Album to start curating.</p>';
    Exit;
  end;
  for I := 0 to FAlbums.length - 1 do
  begin
    LAlb := TJSObject(FAlbums[I]);
    LId := JStr(LAlb, 'id');
    LPill := document.createElement('label');
    LPill.className := 'album-check-pill';
    LChk := TJSHTMLInputElement(document.createElement('input'));
    LChk.setAttribute('type', 'checkbox');
    LChk.checked := AlbumHasJob(LAlb, FResultJobId);
    LChk.setAttribute('data-album-id', LId);
    Listen(LChk, 'change', procedure(AE: TJSEvent)
    begin
      ToggleJobInCustomAlbum(TJSElement(AE.currentTarget).getAttribute('data-album-id'), FResultJobId);
    end);
    LSpan := document.createElement('span');
    LSpan.textContent := JStr(LAlb, 'name', 'Album');
    LPill.appendChild(LChk);
    LPill.appendChild(LSpan);
    LHost.appendChild(LPill);
  end;
end;

procedure TStudioLearnWorkbench.SetToolsOpen(const AOpen: Boolean; const ATab: String);
var
  LDrawer, LBack, LBtn: TJSElement;
begin
  FToolsOpen := AOpen;
  LDrawer := El('studio-tools-drawer');
  LBack := El('studio-tools-backdrop');
  LBtn := El('btn-toggle-tools');
  if LDrawer <> nil then
  begin
    if AOpen then LDrawer.removeAttribute('hidden')
    else LDrawer.setAttribute('hidden', 'hidden');
  end;
  if LBack <> nil then
  begin
    if AOpen then LBack.removeAttribute('hidden')
    else LBack.setAttribute('hidden', 'hidden');
  end;
  if LBtn <> nil then
  begin
    if AOpen then LBtn.classList.add('is-open')
    else LBtn.classList.remove('is-open');
    LBtn.setAttribute('aria-expanded', IfThen(AOpen, 'true', 'false'));
  end;
  if ATab <> '' then
    SwitchToolTab(ATab)
  else if AOpen then
  begin
    if (FActiveToolTab = 'xray') and (FActiveScore <> nil) then
      DrawJobPianoRoll(CanvasEl('learned-piano-canvas'), FActiveScore, 0, FResultPart)
    else if FActiveToolTab = 'organize' then
      DrawToolAlbumChecks;
  end;
end;

procedure TStudioLearnWorkbench.SwitchToolTab(const ATab: String);
const
  CTabs: array[0..3] of String = ('stems', 'xray', 'organize', 'remix');
var
  LNodes: TJSNodeList;
  I: Integer;
  LB, LP: TJSElement;
begin
  if (ATab <> 'stems') and (ATab <> 'xray') and (ATab <> 'organize') and (ATab <> 'remix') then
    FActiveToolTab := 'stems'
  else
    FActiveToolTab := ATab;

  try
    if window.localStorage <> nil then
      window.localStorage.setItem('pythian_studio_tool_tab', FActiveToolTab);
  except
  end;

  LNodes := document.querySelectorAll('.tool-tab-btn');
  for I := 0 to LNodes.length - 1 do
  begin
    LB := TJSElement(LNodes.item(I));
    if LB.getAttribute('data-tool-tab') = FActiveToolTab then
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
    LP := El('tool-panel-' + CTabs[I]);
    if LP = nil then Continue;
    if CTabs[I] = FActiveToolTab then
      LP.removeAttribute('hidden')
    else
      LP.setAttribute('hidden', 'hidden');
  end;

  if (FActiveToolTab = 'xray') and (FActiveScore <> nil) then
    DrawJobPianoRoll(CanvasEl('learned-piano-canvas'), FActiveScore, 0, FResultPart)
  else if FActiveToolTab = 'organize' then
    DrawToolAlbumChecks;
end;

procedure TStudioLearnWorkbench.SyncNowPlayingHeader;
var
  LJob, LProv: TJSObject;
  LTitle, LStyle, LSlice, LSub, LDateStr, LArt1, LArt2, LSum: String;
  LBpm: Integer;
  LCreatedMs: Double;
begin
  LJob := FindJobById(FResultJobId);
  LProv := TrackProv(LJob);
  if (LProv = nil) and (FActiveXRay <> nil) and isObject(FActiveXRay['provenance']) then
    LProv := TJSObject(FActiveXRay['provenance']);
  if LJob <> nil then
    LTitle := TrackShortTitle(LJob)
  else if LProv <> nil then
    LTitle := JStr(LProv, 'short_title', JStr(LProv, 'display_title', FResultJobId))
  else
    LTitle := IfThen(FResultJobId <> '', FResultJobId, 'No track selected');

  LStyle := JStr(LProv, 'style_name', '');
  if LStyle = '' then LStyle := 'Unlabeled';
  LSlice := JStr(LProv, 'slice_label', '');
  LBpm := Trunc(JNum(LProv, 'tempo_bpm', 0));
  if (LBpm <= 0) and (FActiveXRay <> nil) then
    LBpm := Trunc(JNum(FActiveXRay, 'tempo_bpm', 0));
  LCreatedMs := TrackCreatedMs(LJob);
  LDateStr := FormatTrackDateShort(LCreatedMs, TJSDate.now);

  LSub := LStyle;
  if LSlice <> '' then LSub := LSub + ' · ' + LSlice;
  if LBpm > 0 then LSub := LSub + ' · ' + IntToStr(LBpm) + ' BPM';
  if LDateStr <> '' then LSub := LSub + ' · ' + LDateStr;

  LArt1 := RenderWfcArt(LStyle + '|tag', LStyle, 'genre', LSum);
  LArt2 := RenderWfcArt(LStyle + '|tag', LStyle, 'genre', LSum);
  if El('np-art') <> nil then El('np-art').innerHTML := LArt1;
  if El('np-title') <> nil then El('np-title').textContent := LTitle;
  if El('np-sub') <> nil then El('np-sub').textContent := LSub;
  if El('tools-track-art') <> nil then El('tools-track-art').innerHTML := LArt2;
  if El('tools-track-title') <> nil then El('tools-track-title').textContent := LTitle;
  if El('tools-track-sub') <> nil then El('tools-track-sub').textContent := LSub;
end;

procedure TStudioLearnWorkbench.SyncPlayingUI;
var
  LAudio: TJSHTMLAudioElement;
  LPlaying: Boolean;
  LPlayBtn, LRow, LCell: TJSElement;
  LNodes: TJSNodeList;
  I: Integer;
  LRowJobId: String;
begin
  LAudio := AudioEl('learn-result-audio');
  LPlaying := (LAudio <> nil) and (not LAudio.paused) and (not LAudio.ended) and (LAudio.src <> '');

  LPlayBtn := El('btn-np-play');
  if LPlayBtn <> nil then
  begin
    if LPlaying then LPlayBtn.classList.add('playing')
    else LPlayBtn.classList.remove('playing');
  end;

  // Update active highlight & animated equalizer bars on visible track rows
  LNodes := document.querySelectorAll('.track-row');
  for I := 0 to LNodes.length - 1 do
  begin
    LRow := TJSElement(LNodes.item(I));
    LRowJobId := LRow.getAttribute('data-job-id');
    LCell := LRow.querySelector('.track-play-btn');
    if (LRowJobId <> '') and (LRowJobId = FResultJobId) then
    begin
      LRow.classList.add('is-active');
      if LCell <> nil then
      begin
        if LPlaying then
          LCell.innerHTML := '<span class="eq-bars" aria-hidden="true"><i></i><i></i><i></i></span>'
        else
          LCell.innerHTML := SvgIcon('play');
      end;
    end
    else
    begin
      LRow.classList.remove('is-active');
      if LCell <> nil then
        LCell.textContent := LRow.getAttribute('data-track-num');
    end;
  end;
end;

procedure TStudioLearnWorkbench.ToggleNowPlayingPlay;
var
  LAudio: TJSHTMLAudioElement;
  LTracks: TJSArray;
begin
  LAudio := AudioEl('learn-result-audio');
  if LAudio = nil then Exit;
  if (FResultJobId = '') or (LAudio.src = '') then
  begin
    LTracks := GetCompletedTracks;
    if LTracks.length > 0 then
      PlayTrackWithQueue(JStr(TJSObject(LTracks[0]), 'job_id'), LTracks, False, True);
    Exit;
  end;
  if LAudio.paused then
  begin
    try
      TLearnAudio(LAudio).play;
    except
    end;
  end
  else
    LAudio.pause;
end;

procedure TStudioLearnWorkbench.PlayTrackWithQueue(const AJobId: String;
  const AQueueTracks: TJSArray; const AShuffle: Boolean; const AAutoPlay: Boolean);
var
  I, J, K: Integer;
  LTmp, LTarget: String;
  LAudio: TJSHTMLAudioElement;
begin
  if (AQueueTracks <> nil) and (AQueueTracks.length > 0) then
  begin
    SetLength(FPlayQueue, AQueueTracks.length);
    for I := 0 to AQueueTracks.length - 1 do
      FPlayQueue[I] := JStr(TJSObject(AQueueTracks[I]), 'job_id');
    if AShuffle and (Length(FPlayQueue) > 1) then
    begin
      for I := High(FPlayQueue) downto 1 do
      begin
        J := Random(I + 1);
        LTmp := FPlayQueue[I];
        FPlayQueue[I] := FPlayQueue[J];
        FPlayQueue[J] := LTmp;
      end;
    end;
  end;

  LTarget := AJobId;
  if (LTarget = '') and (Length(FPlayQueue) > 0) then
    LTarget := FPlayQueue[0];
  if LTarget = '' then Exit;

  FPlayQueueIdx := -1;
  for K := 0 to High(FPlayQueue) do
    if FPlayQueue[K] = LTarget then
    begin
      FPlayQueueIdx := K;
      Break;
    end;

  // Clicking the currently loaded track toggles Play/Pause seamlessly
  LAudio := AudioEl('learn-result-audio');
  if (not AShuffle) and (LTarget = FResultJobId) and (FActiveCompare = 'after') and
     (FResultPart = 6) and (LAudio <> nil) and (LAudio.src <> '') then
  begin
    ToggleNowPlayingPlay;
    Exit;
  end;

  ShowJobResult(LTarget, False, AAutoPlay);
end;

procedure TStudioLearnWorkbench.PlayRelativeQueue(const ADelta: Integer);
var
  LTracks: TJSArray;
  LAudio: TJSHTMLAudioElement;
  I, LNext: Integer;
begin
  // If queue is empty OR only holds a single-track album, expand seamlessly to the full library
  // so Prev/Next navigation always advances to another track instead of looping onto itself!
  if Length(FPlayQueue) <= 1 then
  begin
    LTracks := GetCompletedTracks;
    if LTracks.length = 0 then Exit;
    SetLength(FPlayQueue, LTracks.length);
    for I := 0 to LTracks.length - 1 do
      FPlayQueue[I] := JStr(TJSObject(LTracks[I]), 'job_id');
    FPlayQueueIdx := -1;
  end;
  if Length(FPlayQueue) = 0 then Exit;

  if Length(FPlayQueue) = 1 then
  begin
    LAudio := AudioEl('learn-result-audio');
    if LAudio <> nil then
    begin
      LAudio.currentTime := 0;
      try
        TLearnAudio(LAudio).play;
      except
      end;
    end;
    ShowToast('Only 1 completed track in library.');
    Exit;
  end;

  if (FPlayQueueIdx < 0) or (FPlayQueueIdx > High(FPlayQueue)) or
     ((FResultJobId <> '') and (FPlayQueue[FPlayQueueIdx] <> FResultJobId)) then
  begin
    FPlayQueueIdx := 0;
    for I := 0 to High(FPlayQueue) do
      if FPlayQueue[I] = FResultJobId then
      begin
        FPlayQueueIdx := I;
        Break;
      end;
  end;

  LNext := FPlayQueueIdx + ADelta;
  if LNext < 0 then LNext := High(FPlayQueue)
  else if LNext > High(FPlayQueue) then LNext := 0;
  FPlayQueueIdx := LNext;
  ClearErrorBanner;
  ShowJobResult(FPlayQueue[LNext], False, True);
end;

procedure TStudioLearnWorkbench.SetPlayerShelf(const AShelf: String);
var
  LNodes: TJSNodeList;
  I: Integer;
  LB: TJSElement;
begin
  FPlayerShelf := AShelf;
  FOpenAlbumKind := '';
  FOpenAlbumKey := '';
  FOpenAlbumTracks := TJSArray.new;
  LNodes := document.querySelectorAll('.shelf-pill');
  for I := 0 to LNodes.length - 1 do
  begin
    LB := TJSElement(LNodes.item(I));
    if LB.getAttribute('data-shelf') = AShelf then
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
  DrawMusicLibrary;
end;

procedure TStudioLearnWorkbench.SetPlayerFitFilter(const AFit: String);
var
  LNodes: TJSNodeList;
  I: Integer;
  LB: TJSElement;
begin
  FPlayerFitFilter := AFit;
  LNodes := document.querySelectorAll('.fit-filter-pill');
  for I := 0 to LNodes.length - 1 do
  begin
    LB := TJSElement(LNodes.item(I));
    if LB.getAttribute('data-player-fit') = AFit then
      LB.classList.add('active')
    else
      LB.classList.remove('active');
  end;
  DrawMusicLibrary;
end;

procedure TStudioLearnWorkbench.SetPlayerDateFilter(const ADateFilter: String);
var
  LNodes: TJSNodeList;
  I: Integer;
  LB: TJSElement;
  LInp: TJSHTMLInputElement;
  LBtnClr: TJSElement;
  LIsDay: Boolean;
begin
  FPlayerDateFilter := Trim(ADateFilter);
  LIsDay := Pos('day:', FPlayerDateFilter) = 1;
  LNodes := document.querySelectorAll('.date-filter-pill');
  for I := 0 to LNodes.length - 1 do
  begin
    LB := TJSElement(LNodes.item(I));
    if (not LIsDay) and (LB.getAttribute('data-player-date') = FPlayerDateFilter) then
      LB.classList.add('active')
    else
      LB.classList.remove('active');
  end;
  LInp := InputEl('player-date-input');
  if LInp <> nil then
  begin
    if LIsDay then LInp.value := Copy(FPlayerDateFilter, 5, 10)
    else LInp.value := '';
  end;
  LBtnClr := El('btn-player-date-clear');
  if LBtnClr <> nil then
  begin
    if LIsDay then LBtnClr.removeAttribute('hidden')
    else LBtnClr.setAttribute('hidden', 'hidden');
  end;
  DrawMusicLibrary;
end;

function TStudioLearnWorkbench.RenderWfcArt(const ASeedKey, AGenreHint, AKindTag: String;
  out ASummary: String): String;
var
  LVarKey, LCacheKey, LTemplate, LPrefix: String;
  LVariant: Integer;
  LEntry: TJSObject;
  LArt: TWfcAlbumArtResult;
begin
  LVarKey := LowerCase(Trim(ASeedKey));
  LVariant := 0;
  if isNumber(FArtVariants[LVarKey]) then
    LVariant := Trunc(Double(FArtVariants[LVarKey]));

  LCacheKey := LVarKey + '|' + LowerCase(Trim(AKindTag)) + '#' + IntToStr(LVariant);
  if isObject(FArtCache[LCacheKey]) then
  begin
    LEntry := TJSObject(FArtCache[LCacheKey]);
    LTemplate := JStr(LEntry, 'svg', '');
    ASummary := JStr(LEntry, 'summary', '');
  end
  else
  begin
    LArt := GenerateWfcAlbumArt(DefaultWfcAlbumArtConfig(
      ASeedKey, AGenreHint, AKindTag, LVariant, '__PYP__'));
    LTemplate := LArt.Svg;
    ASummary := LArt.Summary;
    LEntry := TJSObject.new;
    LEntry['svg'] := LTemplate;
    LEntry['summary'] := ASummary;
    FArtCache[LCacheKey] := LEntry;
  end;

  Inc(GSvgUid);
  LPrefix := 'pyw' + IntToStr(GSvgUid);
  Result := StringReplace(LTemplate, '__PYP__', LPrefix, [rfReplaceAll]);
end;

procedure TStudioLearnWorkbench.RerollOpenAlbumArt;
var
  LTitle, LSeedKey, LVarKey, LSum: String;
  LAlb: TJSObject;
  LNextVar: Integer;
begin
  if FOpenAlbumKind = '' then Exit;
  if FOpenAlbumKind = 'new' then
    LTitle := 'New'
  else if FOpenAlbumKind = 'custom' then
  begin
    LAlb := FindCustomAlbumById(FOpenAlbumKey);
    LTitle := JStr(LAlb, 'name', FOpenAlbumKey);
  end
  else
    LTitle := IfThen(El('album-hero-title') <> nil, El('album-hero-title').textContent, FOpenAlbumKey);

  LSeedKey := LTitle + '|' + FOpenAlbumKind;
  LVarKey := LowerCase(Trim(LSeedKey));
  LNextVar := 1;
  if isNumber(FArtVariants[LVarKey]) then
    LNextVar := Trunc(Double(FArtVariants[LVarKey])) + 1;
  FArtVariants[LVarKey] := LNextVar;
  try
    if window.localStorage <> nil then
      window.localStorage.setItem('pythian_studio_art_variants_v1', TJSJSON.stringify(FArtVariants));
  except
  end;
  RenderWfcArt(LSeedKey, LTitle, IfThen(FOpenAlbumKind = 'tag', 'genre', FOpenAlbumKind), LSum);
  DrawMusicLibrary;
  SyncNowPlayingHeader;
  ShowToast('WFC Art: ' + LSum);
end;

procedure TStudioLearnWorkbench.OpenAlbumDetail(const AKind, AKey: String);
begin
  FOpenAlbumKind := AKind;
  FOpenAlbumKey := AKey;
  FDeleteArmedId := '';
  DrawMusicLibrary;
end;

procedure TStudioLearnWorkbench.CloseAlbumDetail;
begin
  FOpenAlbumKind := '';
  FOpenAlbumKey := '';
  FOpenAlbumTracks := TJSArray.new;
  FDeleteArmedId := '';
  DrawMusicLibrary;
end;

procedure TStudioLearnWorkbench.RenderTrackList(const AHost: TJSElement;
  const ATracks: TJSArray; const ACustomAlbumId: String);
var
  I, LBpm: Integer;
  LJob, LProv: TJSObject;
  LRow, LMain, LActions: TJSElement;
  LPlayBtn, LActBtn: TJSHTMLButtonElement;
  LId, LTitle, LStyle, LSlice, LFit, LNote, LInsts, LDateTxt, LDateFull, LSubHtml: String;
  LDurSec, LCreatedMs, LNowMs: Double;
begin
  if AHost = nil then Exit;
  AHost.innerHTML := '';
  if (ATracks = nil) or (ATracks.length = 0) then
  begin
    if ACustomAlbumId <> '' then
      AHost.innerHTML := '<div class="card empty-filter-card"><p class="muted">This custom album is empty — click Add Tracks to curate tracks into it.</p></div>'
    else
      AHost.innerHTML := '<p class="muted">No tracks in this view.</p>';
    Exit;
  end;

  LNowMs := TJSDate.now;
  for I := 0 to ATracks.length - 1 do
  begin
    LJob := TJSObject(ATracks[I]);
    LProv := TrackProv(LJob);
    LId := JStr(LJob, 'job_id');
    LTitle := TrackShortTitle(LJob);
    LStyle := TrackPrimaryStyle(LJob);
    LSlice := JStr(LProv, 'slice_label', '');
    LFit := JStr(LProv, 'fit_rating', 'unreviewed');
    LNote := Trim(JStr(LProv, 'fit_note', ''));
    LBpm := Trunc(JNum(LProv, 'tempo_bpm', 0));
    LDurSec := TrackDurationSeconds(LJob);
    LCreatedMs := TrackCreatedMs(LJob);
    LDateTxt := FormatTrackDateShort(LCreatedMs, LNowMs);
    LDateFull := FormatTrackDateFull(LCreatedMs);
    LInsts := '';
    if (LProv <> nil) and isArray(LProv['instruments']) then
      LInsts := JoinJsonStrings(LProv['instruments']);

    LRow := document.createElement('div');
    LRow.className := 'track-row';
    LRow.setAttribute('data-job-id', LId);
    LRow.setAttribute('data-track-num', IntToStr(I + 1));

    LPlayBtn := TJSHTMLButtonElement(document.createElement('button'));
    LPlayBtn.setAttribute('type', 'button');
    LPlayBtn.className := 'track-play-btn';
    LPlayBtn.setAttribute('aria-label', 'Play ' + LTitle);
    LPlayBtn.textContent := IntToStr(I + 1);
    LRow.appendChild(LPlayBtn);

    LSubHtml := '<span class="track-style-tag">' + EscapeHtml(LStyle) + '</span>';
    if LDateTxt <> '' then
      LSubHtml := LSubHtml + '<span class="track-date-chip" title="Created ' +
        EscapeHtml(LDateFull) + '">' + EscapeHtml(LDateTxt) + '</span>';
    if LBpm > 0 then LSubHtml := LSubHtml + '<span>' + IntToStr(LBpm) + ' BPM</span>';
    if LDurSec > 0 then LSubHtml := LSubHtml + '<span>' + FormatClock(LDurSec) + '</span>';
    if LInsts <> '' then LSubHtml := LSubHtml + '<span>' + EscapeHtml(LInsts) + '</span>';
    if LFit <> 'unreviewed' then
      LSubHtml := LSubHtml + '<span class="track-fit-badge fit-' + EscapeHtml(LFit) + '">' +
        EscapeHtml(FitRatingLabel(LFit)) + '</span>';
    if LNote <> '' then
      LSubHtml := LSubHtml + '<span>“' + EscapeHtml(LNote) + '”</span>';

    LMain := document.createElement('div');
    LMain.className := 'track-main';
    LMain.innerHTML :=
      '<div class="track-title-line">' +
      '<span class="track-title">' + EscapeHtml(LTitle) + '</span>' +
      IfThen(LSlice <> '', '<span class="track-slice-chip">' + EscapeHtml(LSlice) + '</span>', '') +
      '</div>' +
      '<div class="track-sub">' + LSubHtml + '</div>';
    LRow.appendChild(LMain);

    LActions := document.createElement('div');
    LActions.className := 'track-row-actions';

    if ACustomAlbumId <> '' then
    begin
      LActBtn := TJSHTMLButtonElement(document.createElement('button'));
      LActBtn.setAttribute('type', 'button');
      LActBtn.className := 'track-act-btn is-danger';
      LActBtn.title := 'Remove from this custom album';
      LActBtn.setAttribute('data-job-id', LId);
      LActBtn.setAttribute('data-album-id', ACustomAlbumId);
      LActBtn.innerHTML := SvgIcon('close') + '<span class="track-act-label">Remove</span>';
      Listen(LActBtn, 'click', procedure(AE: TJSEvent)
      var
        LB: TJSElement;
      begin
        AE.stopPropagation;
        LB := TJSElement(AE.currentTarget);
        ToggleJobInCustomAlbum(LB.getAttribute('data-album-id'), LB.getAttribute('data-job-id'));
      end);
      LActions.appendChild(LActBtn);
    end
    else
    begin
      LActBtn := TJSHTMLButtonElement(document.createElement('button'));
      LActBtn.setAttribute('type', 'button');
      LActBtn.className := 'track-act-btn';
      LActBtn.title := 'Add to custom album';
      LActBtn.setAttribute('data-job-id', LId);
      LActBtn.innerHTML := SvgIcon('folder-plus') + '<span class="track-act-label">Album</span>';
      Listen(LActBtn, 'click', procedure(AE: TJSEvent)
      begin
        AE.stopPropagation;
        OpenAlbumPickModal('track', TJSElement(AE.currentTarget).getAttribute('data-job-id'));
      end);
      LActions.appendChild(LActBtn);
    end;

    LActBtn := TJSHTMLButtonElement(document.createElement('button'));
    LActBtn.setAttribute('type', 'button');
    LActBtn.className := 'track-act-btn';
    LActBtn.title := 'Inspect stems, score X-Ray, and remix tools';
    LActBtn.setAttribute('data-job-id', LId);
    LActBtn.innerHTML := SvgIcon('sliders') + '<span class="track-act-label">Tools</span>';
    Listen(LActBtn, 'click', procedure(AE: TJSEvent)
    var
      LTargetId: String;
    begin
      AE.stopPropagation;
      LTargetId := TJSElement(AE.currentTarget).getAttribute('data-job-id');
      if LTargetId <> FResultJobId then
        ShowJobResult(LTargetId, False, False);
      SetToolsOpen(True);
    end);
    LActions.appendChild(LActBtn);

    LRow.appendChild(LActions);

    Listen(LRow, 'click', procedure(AE: TJSEvent)
    begin
      PlayTrackWithQueue(TJSElement(AE.currentTarget).getAttribute('data-job-id'), ATracks, False, True);
    end);
    AHost.appendChild(LRow);
  end;
  SyncPlayingUI;
end;

procedure TStudioLearnWorkbench.RenderAlbumTile(const AGrid: TJSElement;
  const AKind, AKey, ATitle, AMeta: String; const ATracks: TJSArray);
var
  LTile, LArtWrap, LBody: TJSElement;
  LFab: TJSHTMLButtonElement;
  I: Integer;
  LIsPlayingHere: Boolean;
  LArtKind, LChipCls, LChipTxt, LWfcSvg, LWfcSum: String;
begin
  if AGrid = nil then Exit;
  LIsPlayingHere := False;
  if FResultJobId <> '' then
    for I := 0 to ATracks.length - 1 do
      if JStr(TJSObject(ATracks[I]), 'job_id') = FResultJobId then
      begin
        LIsPlayingHere := True;
        Break;
      end;

  if AKind = 'new' then
  begin
    LArtKind := 'new';
    LChipCls := 'album-kind-chip is-new';
    LChipTxt := 'New · 30m';
  end
  else if AKind = 'custom' then
  begin
    LArtKind := 'custom';
    LChipCls := 'album-kind-chip';
    LChipTxt := 'Custom';
  end
  else
  begin
    LArtKind := 'genre';
    LChipCls := 'album-kind-chip';
    LChipTxt := 'Genre';
  end;

  LWfcSvg := RenderWfcArt(ATitle + '|' + AKind, ATitle, LArtKind, LWfcSum);

  LTile := document.createElement('div');
  LTile.className := 'album-tile' + IfThen(LIsPlayingHere, ' is-playing-album', '');
  LTile.setAttribute('role', 'button');
  LTile.setAttribute('tabindex', '0');
  LTile.setAttribute('data-album-kind', AKind);
  LTile.setAttribute('data-album-key', AKey);
  LTile.setAttribute('title', ATitle + ' · ' + LWfcSum);

  LArtWrap := document.createElement('div');
  LArtWrap.className := 'album-art-wrap';
  LArtWrap.innerHTML :=
    LWfcSvg +
    '<span class="' + LChipCls + '">' + LChipTxt + '</span>';

  LFab := TJSHTMLButtonElement(document.createElement('button'));
  LFab.setAttribute('type', 'button');
  LFab.className := 'album-play-fab';
  LFab.title := 'Play ' + ATitle;
  LFab.setAttribute('aria-label', 'Play ' + ATitle);
  LFab.innerHTML := SvgIcon('play');
  Listen(LFab, 'click', procedure(AE: TJSEvent)
  begin
    AE.stopPropagation;
    if ATracks.length > 0 then
      PlayTrackWithQueue(JStr(TJSObject(ATracks[0]), 'job_id'), ATracks, False, True)
    else
    begin
      ShowToast('This album has no tracks yet — add tracks first.', False);
      OpenAlbumDetail(AKind, AKey);
    end;
  end);
  LArtWrap.appendChild(LFab);
  LTile.appendChild(LArtWrap);

  LBody := document.createElement('div');
  LBody.className := 'album-tile-body';
  LBody.innerHTML :=
    '<div class="album-tile-title">' + EscapeHtml(ATitle) + '</div>' +
    '<div class="album-tile-meta">' + EscapeHtml(AMeta) + '</div>';
  LTile.appendChild(LBody);

  Listen(LTile, 'click', procedure(AE: TJSEvent)
  begin
    OpenAlbumDetail(AKind, AKey);
  end);
  Listen(LTile, 'keydown', procedure(AE: TJSEvent)
  var
    LKe: TJSKeyboardEvent;
  begin
    LKe := TJSKeyboardEvent(AE);
    if (LKe.key = 'Enter') or (LKe.key = ' ') then
    begin
      AE.preventDefault;
      OpenAlbumDetail(AKind, AKey);
    end;
  end);

  AGrid.appendChild(LTile);
end;

procedure TStudioLearnWorkbench.DrawMusicLibrary;
var
  LAllTracks, LFilteredTracks, LNewTracks, LTagBuckets, LAlbumTracks, LScopedTracks, LTags, LJobIds: TJSArray;
  LTagMap, LJob, LBucket, LAlb: TJSObject;
  I, J, K, LNewShown, LCustomShown, LTagShown: Integer;
  LTagName, LTagKey, LAlbumTitle, LAlbumDesc, LQ, LWfcSvg, LWfcSum, LArtKind: String;
  LHasFilter, LMatchesAlbum: Boolean;
  LNowMs: Double;
  LBtnEmpty: TJSHTMLButtonElement;
  LCardEmpty: TJSElement;
begin
  LAllTracks := GetCompletedTracks;
  if LAllTracks.length = 0 then
  begin
    if El('stage-learned-empty') <> nil then El('stage-learned-empty').removeAttribute('hidden');
    if El('learn-result-box') <> nil then El('learn-result-box').setAttribute('hidden', 'hidden');
    if El('now-playing-dock') <> nil then El('now-playing-dock').setAttribute('hidden', 'hidden');
    if document.body <> nil then document.body.classList.remove('has-now-playing');
    SetToolsOpen(False);
    Exit;
  end;

  if El('stage-learned-empty') <> nil then El('stage-learned-empty').setAttribute('hidden', 'hidden');
  if El('learn-result-box') <> nil then El('learn-result-box').removeAttribute('hidden');

  if El('btn-player-search-clear') <> nil then
  begin
    if Trim(FPlayerSearch) <> '' then
      El('btn-player-search-clear').removeAttribute('hidden')
    else
      El('btn-player-search-clear').setAttribute('hidden', 'hidden');
  end;

  LNowMs := TJSDate.now;

  // Build Tag/Genre album buckets across all completed tracks (newest first)
  LTagBuckets := TJSArray.new;
  LTagMap := TJSObject.new;
  for I := 0 to LAllTracks.length - 1 do
  begin
    LJob := TJSObject(LAllTracks[I]);
    LTags := TrackTagsArray(LJob);
    for J := 0 to LTags.length - 1 do
    begin
      LTagName := String(LTags[J]);
      LTagKey := LowerCase(LTagName);
      if isObject(LTagMap[LTagKey]) then
        LBucket := TJSObject(LTagMap[LTagKey])
      else
      begin
        LBucket := TJSObject.new;
        LBucket['key'] := LTagKey;
        LBucket['title'] := LTagName;
        LBucket['tracks'] := TJSArray.new;
        LTagMap[LTagKey] := LBucket;
        LTagBuckets.push(LBucket);
      end;
      TJSArray(LBucket['tracks']).push(LJob);
    end;
  end;

  // Sort tag albums: Unlabeled last, otherwise largest track count first, then alphabetical
  for I := 0 to LTagBuckets.length - 2 do
    for J := I + 1 to LTagBuckets.length - 1 do
    begin
      LAlb := TJSObject(LTagBuckets[I]);
      LBucket := TJSObject(LTagBuckets[J]);
      if ((JStr(LAlb, 'key') = 'unlabeled') and (JStr(LBucket, 'key') <> 'unlabeled')) or
         ((JStr(LAlb, 'key') <> 'unlabeled') and (JStr(LBucket, 'key') <> 'unlabeled') and
          ((TJSArray(LBucket['tracks']).length > TJSArray(LAlb['tracks']).length) or
           ((TJSArray(LBucket['tracks']).length = TJSArray(LAlb['tracks']).length) and
            (CompareText(JStr(LBucket, 'title'), JStr(LAlb, 'title')) < 0)))) then
      begin
        LTagBuckets[I] := LBucket;
        LTagBuckets[J] := LAlb;
      end;
    end;

  // Collect tracks matching active search, fit & creation-date filters
  LFilteredTracks := TJSArray.new;
  LNewTracks := TJSArray.new;
  for I := 0 to LAllTracks.length - 1 do
  begin
    LJob := TJSObject(LAllTracks[I]);
    if TrackMatchesSearch(LJob, FPlayerSearch, FPlayerFitFilter, FPlayerDateFilter, LNowMs) then
    begin
      LFilteredTracks.push(LJob);
      if IsTrackNew30m(LJob, LNowMs) then
        LNewTracks.push(LJob);
    end;
  end;

  LHasFilter := (Trim(FPlayerSearch) <> '') or (FPlayerFitFilter <> '') or (FPlayerDateFilter <> '');
  LQ := LowerCase(Trim(FPlayerSearch));

  // VIEW 2: Open Album Detail
  if FOpenAlbumKind <> '' then
  begin
    LAlbumTracks := TJSArray.new;
    LAlbumTitle := '';
    LAlbumDesc := '';

    if FOpenAlbumKind = 'new' then
    begin
      LAlbumTitle := 'New';
      LAlbumDesc := 'Freshly generated tracks from the past 30 minutes (newest first)';
      for I := 0 to LAllTracks.length - 1 do
      begin
        LJob := TJSObject(LAllTracks[I]);
        if IsTrackNew30m(LJob, LNowMs) and
           TrackMatchesSearch(LJob, FPlayerSearch, FPlayerFitFilter, FPlayerDateFilter, LNowMs) then
          LAlbumTracks.push(LJob);
      end;
    end
    else if FOpenAlbumKind = 'custom' then
    begin
      LAlb := FindCustomAlbumById(FOpenAlbumKey);
      if LAlb = nil then
      begin
        FOpenAlbumKind := '';
        FOpenAlbumKey := '';
        FOpenAlbumTracks := TJSArray.new;
      end
      else
      begin
        LAlbumTitle := JStr(LAlb, 'name', 'Custom Album');
        LAlbumDesc := Trim(JStr(LAlb, 'description', ''));
        if isArray(LAlb['job_ids']) then
        begin
          LJobIds := TJSArray(LAlb['job_ids']);
          for I := 0 to LJobIds.length - 1 do
            if isString(LJobIds[I]) then
            begin
              LJob := FindJobById(String(LJobIds[I]));
              if (LJob <> nil) and (JStr(LJob, 'status') = 'completed') and
                 TrackMatchesSearch(LJob, FPlayerSearch, FPlayerFitFilter, FPlayerDateFilter, LNowMs) then
                LAlbumTracks.push(LJob);
            end;
        end;
      end;
    end
    else
    begin
      if isObject(LTagMap[FOpenAlbumKey]) then
      begin
        LBucket := TJSObject(LTagMap[FOpenAlbumKey]);
        LAlbumTitle := JStr(LBucket, 'title', FOpenAlbumKey);
        LJobIds := TJSArray(LBucket['tracks']);
        for I := 0 to LJobIds.length - 1 do
          if TrackMatchesSearch(TJSObject(LJobIds[I]), FPlayerSearch, FPlayerFitFilter, FPlayerDateFilter, LNowMs) then
            LAlbumTracks.push(LJobIds[I]);
      end
      else
      begin
        FOpenAlbumKind := '';
        FOpenAlbumKey := '';
        FOpenAlbumTracks := TJSArray.new;
      end;
    end;

    if FOpenAlbumKind <> '' then
    begin
      if El('player-albums-view') <> nil then El('player-albums-view').setAttribute('hidden', 'hidden');
      if El('player-tracks-view') <> nil then El('player-tracks-view').setAttribute('hidden', 'hidden');
      if El('player-album-detail') <> nil then El('player-album-detail').removeAttribute('hidden');

      LArtKind := IfThen(FOpenAlbumKind = 'tag', 'genre', FOpenAlbumKind);
      LWfcSvg := RenderWfcArt(LAlbumTitle + '|' + FOpenAlbumKind, LAlbumTitle, LArtKind, LWfcSum);
      if El('album-hero-art') <> nil then
        El('album-hero-art').innerHTML := LWfcSvg;
      if El('album-hero-wfc-meta') <> nil then
        El('album-hero-wfc-meta').textContent := LWfcSum;
      if El('album-hero-type') <> nil then
      begin
        if FOpenAlbumKind = 'new' then
          El('album-hero-type').textContent := 'NEW · LAST 30 MINUTES'
        else if FOpenAlbumKind = 'custom' then
          El('album-hero-type').textContent := 'CUSTOM ALBUM'
        else
          El('album-hero-type').textContent := 'TAG / GENRE ALBUM';
      end;
      if El('album-hero-title') <> nil then
        El('album-hero-title').textContent := LAlbumTitle;
      if El('album-hero-desc') <> nil then
      begin
        if LAlbumDesc <> '' then
        begin
          El('album-hero-desc').textContent := LAlbumDesc;
          El('album-hero-desc').removeAttribute('hidden');
        end
        else
          El('album-hero-desc').setAttribute('hidden', 'hidden');
      end;
      if El('album-hero-meta') <> nil then
        El('album-hero-meta').textContent := AlbumTracksSummary(LAlbumTracks);
      if El('album-custom-actions') <> nil then
      begin
        if FOpenAlbumKind = 'custom' then
          El('album-custom-actions').removeAttribute('hidden')
        else
          El('album-custom-actions').setAttribute('hidden', 'hidden');
      end;
      if El('btn-album-delete') <> nil then
        El('btn-album-delete').innerHTML := SvgIcon('trash') +
          IfThen((FDeleteArmedId <> '') and (FDeleteArmedId = FOpenAlbumKey), '<span>Confirm Delete?</span>', '<span>Delete</span>');

      FOpenAlbumTracks := LAlbumTracks;
      RenderTrackList(El('album-tracks-list'), LAlbumTracks,
        IfThen(FOpenAlbumKind = 'custom', FOpenAlbumKey, ''));
      Exit;
    end;
  end;

  // VIEW 3: Flat All Tracks Shelf
  if FPlayerShelf = 'tracks' then
  begin
    if El('player-albums-view') <> nil then El('player-albums-view').setAttribute('hidden', 'hidden');
    if El('player-album-detail') <> nil then El('player-album-detail').setAttribute('hidden', 'hidden');
    if El('player-tracks-view') <> nil then El('player-tracks-view').removeAttribute('hidden');
    if El('all-tracks-count') <> nil then
      El('all-tracks-count').textContent := IntToStr(LFilteredTracks.length) +
        IfThen(LHasFilter, ' / ' + IntToStr(LAllTracks.length), '');
    RenderTrackList(El('all-tracks-list'), LFilteredTracks, '');
    Exit;
  end;

  // VIEW 1: Spotify-Style Tiled Album Shelves
  if El('player-album-detail') <> nil then El('player-album-detail').setAttribute('hidden', 'hidden');
  if El('player-tracks-view') <> nil then El('player-tracks-view').setAttribute('hidden', 'hidden');
  if El('player-albums-view') <> nil then El('player-albums-view').removeAttribute('hidden');

  // 1.0 "New" Album (Past 30 Minutes — appears automatically at top while working!)
  LNewShown := 0;
  if El('new-albums-grid') <> nil then El('new-albums-grid').innerHTML := '';
  if ((FPlayerShelf = 'all') or (FPlayerShelf = 'tags')) and (LNewTracks.length > 0) then
  begin
    LNewShown := 1;
    RenderAlbumTile(El('new-albums-grid'), 'new', 'recent-30m',
      'New', 'Last 30m · ' + AlbumTracksSummary(LNewTracks), LNewTracks);
  end;
  if El('new-album-badge') <> nil then
    El('new-album-badge').textContent := IntToStr(LNewTracks.length) + ' · Last 30m';
  if El('new-album-section') <> nil then
  begin
    if LNewShown > 0 then
      El('new-album-section').removeAttribute('hidden')
    else
      El('new-album-section').setAttribute('hidden', 'hidden');
  end;

  // 1a. Custom Albums Grid
  LCustomShown := 0;
  if El('custom-albums-grid') <> nil then El('custom-albums-grid').innerHTML := '';
  if (FPlayerShelf = 'all') or (FPlayerShelf = 'custom') then
  begin
    for I := 0 to FAlbums.length - 1 do
    begin
      LAlb := TJSObject(FAlbums[I]);
      LAlbumTitle := JStr(LAlb, 'name', 'Custom Album');
      LAlbumDesc := JStr(LAlb, 'description', '');
      LAlbumTracks := TJSArray.new;
      LScopedTracks := TJSArray.new;
      if isArray(LAlb['job_ids']) then
      begin
        LJobIds := TJSArray(LAlb['job_ids']);
        for K := 0 to LJobIds.length - 1 do
          if isString(LJobIds[K]) then
          begin
            LJob := FindJobById(String(LJobIds[K]));
            if (LJob <> nil) and (JStr(LJob, 'status') = 'completed') then
            begin
              LAlbumTracks.push(LJob);
              if TrackMatchesSearch(LJob, '', FPlayerFitFilter, FPlayerDateFilter, LNowMs) then
                LScopedTracks.push(LJob);
            end;
          end;
      end;

      LMatchesAlbum := True;
      if (FPlayerFitFilter <> '') or (FPlayerDateFilter <> '') then
        LMatchesAlbum := (LScopedTracks.length > 0);
      if LMatchesAlbum and (LQ <> '') then
      begin
        LMatchesAlbum := (Pos(LQ, LowerCase(LAlbumTitle + ' ' + LAlbumDesc)) > 0);
        if not LMatchesAlbum then
          for K := 0 to LScopedTracks.length - 1 do
            if TrackMatchesSearch(TJSObject(LScopedTracks[K]), LQ, FPlayerFitFilter, FPlayerDateFilter, LNowMs) then
            begin
              LMatchesAlbum := True;
              Break;
            end;
      end;
      if not LMatchesAlbum then Continue;

      Inc(LCustomShown);
      if (FPlayerFitFilter <> '') or (FPlayerDateFilter <> '') then
        RenderAlbumTile(El('custom-albums-grid'), 'custom', JStr(LAlb, 'id'),
          LAlbumTitle, AlbumTracksSummary(LScopedTracks), LScopedTracks)
      else
        RenderAlbumTile(El('custom-albums-grid'), 'custom', JStr(LAlb, 'id'),
          LAlbumTitle, AlbumTracksSummary(LAlbumTracks), LAlbumTracks);
    end;
  end;

  if El('custom-albums-count') <> nil then
    El('custom-albums-count').textContent := IntToStr(LCustomShown);
  if El('custom-albums-section') <> nil then
  begin
    if (LCustomShown > 0) or ((FPlayerShelf = 'custom') and (not LHasFilter)) then
    begin
      El('custom-albums-section').removeAttribute('hidden');
      if (LCustomShown = 0) and (FPlayerShelf = 'custom') and (El('custom-albums-grid') <> nil) then
      begin
        LCardEmpty := document.createElement('div');
        LCardEmpty.className := 'card album-empty-card';
        LCardEmpty.innerHTML := '<span class="muted">Create your own custom albums to group favorite generations across genres.</span>';
        LBtnEmpty := TJSHTMLButtonElement(document.createElement('button'));
        LBtnEmpty.setAttribute('type', 'button');
        LBtnEmpty.className := 'btn btn-accent';
        LBtnEmpty.innerHTML := SvgIcon('folder-plus') + ' Create Custom Album';
        Listen(LBtnEmpty, 'click', procedure(AE: TJSEvent) begin OpenAlbumModal(''); end);
        LCardEmpty.appendChild(LBtnEmpty);
        El('custom-albums-grid').appendChild(LCardEmpty);
      end;
    end
    else
      El('custom-albums-section').setAttribute('hidden', 'hidden');
  end;

  // 1b. Tag & Genre Albums Grid
  LTagShown := 0;
  if El('tag-albums-grid') <> nil then El('tag-albums-grid').innerHTML := '';
  if (FPlayerShelf = 'all') or (FPlayerShelf = 'tags') then
  begin
    for I := 0 to LTagBuckets.length - 1 do
    begin
      LBucket := TJSObject(LTagBuckets[I]);
      LAlbumTitle := JStr(LBucket, 'title', 'Unlabeled');
      LTagKey := JStr(LBucket, 'key', 'unlabeled');
      LAlbumTracks := TJSArray(LBucket['tracks']);
      LScopedTracks := TJSArray.new;
      for K := 0 to LAlbumTracks.length - 1 do
        if TrackMatchesSearch(TJSObject(LAlbumTracks[K]), '', FPlayerFitFilter, FPlayerDateFilter, LNowMs) then
          LScopedTracks.push(LAlbumTracks[K]);

      LMatchesAlbum := True;
      if (FPlayerFitFilter <> '') or (FPlayerDateFilter <> '') then
        LMatchesAlbum := (LScopedTracks.length > 0);
      if LMatchesAlbum and (LQ <> '') then
      begin
        LMatchesAlbum := Pos(LQ, LowerCase(LAlbumTitle)) > 0;
        if not LMatchesAlbum then
          for K := 0 to LScopedTracks.length - 1 do
            if TrackMatchesSearch(TJSObject(LScopedTracks[K]), LQ, FPlayerFitFilter, FPlayerDateFilter, LNowMs) then
            begin
              LMatchesAlbum := True;
              Break;
            end;
      end;
      if not LMatchesAlbum then Continue;

      Inc(LTagShown);
      RenderAlbumTile(El('tag-albums-grid'), 'tag', LTagKey,
        LAlbumTitle, AlbumTracksSummary(LScopedTracks), LScopedTracks);
    end;
  end;

  if El('tag-albums-count') <> nil then
    El('tag-albums-count').textContent := IntToStr(LTagShown);
  if El('tag-albums-section') <> nil then
  begin
    if LTagShown > 0 then
      El('tag-albums-section').removeAttribute('hidden')
    else
      El('tag-albums-section').setAttribute('hidden', 'hidden');
  end;

  // 1c. Live Matching Tracks Shelf (automatically appears when searching or filtering by Fit / Date)
  if El('search-tracks-section') <> nil then
  begin
    if LHasFilter and (LFilteredTracks.length > 0) then
    begin
      El('search-tracks-section').removeAttribute('hidden');
      if El('search-tracks-count') <> nil then
        El('search-tracks-count').textContent := IntToStr(LFilteredTracks.length);
      RenderTrackList(El('search-tracks-list'), LFilteredTracks, '');
    end
    else
      El('search-tracks-section').setAttribute('hidden', 'hidden');
  end;

  // 1d. Empty Search / Filter Feedback
  if El('player-search-empty') <> nil then
  begin
    if LHasFilter and (LNewShown = 0) and (LCustomShown = 0) and (LTagShown = 0) and (LFilteredTracks.length = 0) then
      El('player-search-empty').removeAttribute('hidden')
    else
      El('player-search-empty').setAttribute('hidden', 'hidden');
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
  Listen(El('btn-stage-to-samples'), 'click', procedure(AE: TJSEvent) begin SetToolsOpen(False); GoMainTab('library'); end);
  Listen(El('btn-stage-to-blend'), 'click', procedure(AE: TJSEvent) begin SetToolsOpen(False); GoMainTab('synth'); SwitchSynthSub('styles'); end);
  Listen(El('btn-stage-to-resolve'), 'click', procedure(AE: TJSEvent) begin SetToolsOpen(False); GoMainTab('graph'); SwitchGraphMode('xray'); end);
  Listen(El('xray-wfc-card'), 'click', procedure(AE: TJSEvent) begin SetToolsOpen(False); GoMainTab('graph'); SwitchGraphMode('xray'); end);

  // Spotify-Style Library Search, Shelf Pills & Fit Filters
  Listen(El('player-search-input'), 'input', procedure(AE: TJSEvent)
  begin
    FPlayerSearch := InputEl('player-search-input').value;
    DrawMusicLibrary;
  end);
  Listen(El('btn-player-search-clear'), 'click', procedure(AE: TJSEvent)
  begin
    FPlayerSearch := '';
    if InputEl('player-search-input') <> nil then
    begin
      InputEl('player-search-input').value := '';
      InputEl('player-search-input').focus;
    end;
    DrawMusicLibrary;
  end);
  Listen(El('btn-player-reset-filters'), 'click', procedure(AE: TJSEvent)
  begin
    FPlayerSearch := '';
    if InputEl('player-search-input') <> nil then InputEl('player-search-input').value := '';
    FPlayerFitFilter := '';
    SetPlayerFitFilter('');
    SetPlayerDateFilter('');
  end);

  LNodes := document.querySelectorAll('.shelf-pill');
  for I := 0 to LNodes.length - 1 do
    Listen(TJSElement(LNodes.item(I)), 'click', procedure(AE: TJSEvent)
    begin
      SetPlayerShelf(TJSElement(AE.currentTarget).getAttribute('data-shelf'));
    end);

  LNodes := document.querySelectorAll('.fit-filter-pill');
  for I := 0 to LNodes.length - 1 do
    Listen(TJSElement(LNodes.item(I)), 'click', procedure(AE: TJSEvent)
    begin
      SetPlayerFitFilter(TJSElement(AE.currentTarget).getAttribute('data-player-fit'));
    end);

  LNodes := document.querySelectorAll('.date-filter-pill');
  for I := 0 to LNodes.length - 1 do
    Listen(TJSElement(LNodes.item(I)), 'click', procedure(AE: TJSEvent)
    begin
      SetPlayerDateFilter(TJSElement(AE.currentTarget).getAttribute('data-player-date'));
    end);

  Listen(El('player-date-input'), 'change', procedure(AE: TJSEvent)
  var
    LDay: String;
  begin
    LDay := Trim(InputEl('player-date-input').value);
    if LDay <> '' then
      SetPlayerDateFilter('day:' + LDay)
    else
      SetPlayerDateFilter('');
  end);
  Listen(El('btn-player-date-clear'), 'click', procedure(AE: TJSEvent)
  begin
    SetPlayerDateFilter('');
  end);

  // Album Detail Navigation & Actions
  Listen(El('btn-album-back'), 'click', procedure(AE: TJSEvent) begin CloseAlbumDetail; end);
  Listen(El('btn-album-reroll-art'), 'click', procedure(AE: TJSEvent) begin RerollOpenAlbumArt; end);
  Listen(El('btn-album-play'), 'click', procedure(AE: TJSEvent)
  begin
    if (FOpenAlbumTracks <> nil) and (FOpenAlbumTracks.length > 0) then
      PlayTrackWithQueue(JStr(TJSObject(FOpenAlbumTracks[0]), 'job_id'), FOpenAlbumTracks, False, True)
    else
      ShowToast('This album has no tracks yet.', False);
  end);
  Listen(El('btn-album-shuffle'), 'click', procedure(AE: TJSEvent)
  begin
    if (FOpenAlbumTracks <> nil) and (FOpenAlbumTracks.length > 0) then
      PlayTrackWithQueue('', FOpenAlbumTracks, True, True)
    else
      ShowToast('This album has no tracks yet.', False);
  end);
  Listen(El('btn-album-add-tracks'), 'click', procedure(AE: TJSEvent)
  begin
    if (FOpenAlbumKind = 'custom') and (FOpenAlbumKey <> '') then
      OpenAlbumPickModal('album', FOpenAlbumKey);
  end);
  Listen(El('btn-album-rename'), 'click', procedure(AE: TJSEvent)
  begin
    if (FOpenAlbumKind = 'custom') and (FOpenAlbumKey <> '') then
      OpenAlbumModal(FOpenAlbumKey);
  end);
  Listen(El('btn-album-delete'), 'click', procedure(AE: TJSEvent)
  begin
    if (FOpenAlbumKind <> 'custom') or (FOpenAlbumKey = '') then Exit;
    if FDeleteArmedId = FOpenAlbumKey then
    begin
      window.clearTimeout(FDeleteArmTimer);
      DeleteCustomAlbum(FOpenAlbumKey);
    end
    else
    begin
      FDeleteArmedId := FOpenAlbumKey;
      DrawMusicLibrary;
      ShowToast('Tap "Confirm Delete?" again to remove this custom album (tracks are never deleted).');
      window.clearTimeout(FDeleteArmTimer);
      FDeleteArmTimer := window.setTimeout(procedure
      begin
        FDeleteArmedId := '';
        DrawMusicLibrary;
      end, 4500);
    end;
  end);

  // Custom Album Create / Edit / Pick Modals
  Listen(El('btn-new-album'), 'click', procedure(AE: TJSEvent) begin OpenAlbumModal(''); end);
  Listen(El('btn-tool-new-album'), 'click', procedure(AE: TJSEvent) begin OpenAlbumModal('', FResultJobId); end);
  Listen(El('btn-album-modal-cancel'), 'click', procedure(AE: TJSEvent) begin CloseAlbumModal; end);
  Listen(El('btn-album-modal-close'), 'click', procedure(AE: TJSEvent) begin CloseAlbumModal; end);
  Listen(El('btn-album-modal-save'), 'click', procedure(AE: TJSEvent)
  begin
    CreateOrUpdateCustomAlbum(InputEl('album-name-input').value, InputEl('album-desc-input').value);
  end);
  Listen(El('album-name-input'), 'keydown', procedure(AE: TJSEvent)
  begin
    if TJSKeyboardEvent(AE).key = 'Enter' then
    begin
      AE.preventDefault;
      CreateOrUpdateCustomAlbum(InputEl('album-name-input').value, InputEl('album-desc-input').value);
    end;
  end);
  Listen(El('album-modal'), 'click', procedure(AE: TJSEvent)
  begin
    if AE.target = El('album-modal') then CloseAlbumModal;
  end);

  Listen(El('btn-album-pick-close'), 'click', procedure(AE: TJSEvent) begin CloseAlbumPickModal; end);
  Listen(El('btn-album-pick-done'), 'click', procedure(AE: TJSEvent) begin CloseAlbumPickModal; end);
  Listen(El('album-pick-modal'), 'click', procedure(AE: TJSEvent)
  begin
    if AE.target = El('album-pick-modal') then CloseAlbumPickModal;
  end);
  Listen(El('album-pick-search'), 'input', procedure(AE: TJSEvent)
  begin
    FPickSearch := InputEl('album-pick-search').value;
    DrawAlbumPickList;
  end);
  Listen(El('btn-album-pick-create'), 'click', procedure(AE: TJSEvent)
  var
    LName, LId: String;
    LAlb: TJSObject;
    LArr: TJSArray;
  begin
    LName := Trim(InputEl('album-pick-new-name').value);
    if LName = '' then
    begin
      ShowToast('Type a custom album name first.', True);
      Exit;
    end;
    LId := MakeSafeAlbumId(LName);
    LAlb := TJSObject.new;
    LAlb['id'] := LId;
    LAlb['name'] := LName;
    LAlb['description'] := '';
    LAlb['accent'] := '';
    LArr := TJSArray.new;
    if (FPickMode = 'track') and (FPickTargetId <> '') then
      LArr.push(FPickTargetId);
    LAlb['job_ids'] := LArr;
    FAlbums.push(LAlb);
    InputEl('album-pick-new-name').value := '';
    SaveAlbums;
    DrawAlbumPickList;
    ShowToast('Created "' + LName + '" and added track!');
  end);

  // Sticky Now Playing Dock & Collapsible Studio Tools Drawer
  Listen(El('btn-np-play'), 'click', procedure(AE: TJSEvent) begin ToggleNowPlayingPlay; end);
  Listen(El('btn-np-prev'), 'click', procedure(AE: TJSEvent) begin PlayRelativeQueue(-1); end);
  Listen(El('btn-np-next'), 'click', procedure(AE: TJSEvent) begin PlayRelativeQueue(1); end);
  Listen(El('btn-np-info'), 'click', procedure(AE: TJSEvent) begin SetToolsOpen(not FToolsOpen); end);
  Listen(El('btn-toggle-tools'), 'click', procedure(AE: TJSEvent) begin SetToolsOpen(not FToolsOpen); end);
  Listen(El('btn-close-tools'), 'click', procedure(AE: TJSEvent) begin SetToolsOpen(False); end);
  Listen(El('studio-tools-backdrop'), 'click', procedure(AE: TJSEvent) begin SetToolsOpen(False); end);

  LNodes := document.querySelectorAll('.tool-tab-btn');
  for I := 0 to LNodes.length - 1 do
    Listen(TJSElement(LNodes.item(I)), 'click', procedure(AE: TJSEvent)
    begin
      SwitchToolTab(TJSElement(AE.currentTarget).getAttribute('data-tool-tab'));
    end);

  // Restore preferred Tools sub-tab (but always keep Drawer cleanly hidden on initial load)
  try
    if (window.localStorage <> nil) and
       isString(window.localStorage.getItem('pythian_studio_tool_tab')) then
      SwitchToolTab(String(window.localStorage.getItem('pythian_studio_tool_tab')));
  except
  end;

  // Bind Seek Slider & Audio Element Events to Now Playing Dock
  Listen(El('np-seek'), 'pointerdown', procedure(AE: TJSEvent) begin FIsSeeking := True; end);
  Listen(El('np-seek'), 'mousedown', procedure(AE: TJSEvent) begin FIsSeeking := True; end);
  Listen(El('np-seek'), 'touchstart', procedure(AE: TJSEvent) begin FIsSeeking := True; end);
  Listen(El('np-seek'), 'input', procedure(AE: TJSEvent)
  var
    LAudio: TJSHTMLAudioElement;
    LPos: Double;
  begin
    FIsSeeking := True;
    LAudio := AudioEl('learn-result-audio');
    if (LAudio <> nil) and (LAudio.duration > 0) and (not IsNaN(LAudio.duration)) then
    begin
      LPos := (StrToFloatDef(InputEl('np-seek').value, 0) / 1000.0) * LAudio.duration;
      if El('np-time-cur') <> nil then El('np-time-cur').textContent := FormatClock(LPos);
    end;
  end);
  Listen(El('np-seek'), 'change', procedure(AE: TJSEvent)
  var
    LAudio: TJSHTMLAudioElement;
  begin
    LAudio := AudioEl('learn-result-audio');
    if (LAudio <> nil) and (LAudio.duration > 0) and (not IsNaN(LAudio.duration)) then
      LAudio.currentTime := (StrToFloatDef(InputEl('np-seek').value, 0) / 1000.0) * LAudio.duration;
    FIsSeeking := False;
  end);

  Listen(El('learn-result-audio'), 'play', procedure(AE: TJSEvent) begin SyncPlayingUI; end);
  Listen(El('learn-result-audio'), 'pause', procedure(AE: TJSEvent) begin SyncPlayingUI; end);
  Listen(El('learn-result-audio'), 'loadedmetadata', procedure(AE: TJSEvent)
  var
    LAudio: TJSHTMLAudioElement;
  begin
    LAudio := AudioEl('learn-result-audio');
    if (LAudio <> nil) and (LAudio.duration > 0) and (not IsNaN(LAudio.duration)) then
    begin
      if El('np-time-dur') <> nil then El('np-time-dur').textContent := FormatClock(LAudio.duration);
      if El('np-time-cur') <> nil then El('np-time-cur').textContent := FormatClock(LAudio.currentTime);
      if InputEl('np-seek') <> nil then InputEl('np-seek').value := IntToStr(Round((LAudio.currentTime / LAudio.duration) * 1000.0));
    end;
    SyncPlayingUI;
  end);
  Listen(El('learn-result-audio'), 'timeupdate', procedure(AE: TJSEvent)
  var
    LAudio: TJSHTMLAudioElement;
  begin
    LAudio := AudioEl('learn-result-audio');
    if (LAudio = nil) or FIsSeeking then Exit;
    if (LAudio.duration > 0) and (not IsNaN(LAudio.duration)) then
    begin
      if El('np-time-cur') <> nil then El('np-time-cur').textContent := FormatClock(LAudio.currentTime);
      if El('np-time-dur') <> nil then El('np-time-dur').textContent := FormatClock(LAudio.duration);
      if InputEl('np-seek') <> nil then
        InputEl('np-seek').value := IntToStr(Round(Max(0.0, Min(1.0, LAudio.currentTime / LAudio.duration)) * 1000.0));
    end;
  end);
  Listen(El('learn-result-audio'), 'ended', procedure(AE: TJSEvent)
  begin
    SyncPlayingUI;
    if (Length(FPlayQueue) > 1) and (FPlayQueueIdx >= 0) and (FPlayQueueIdx < High(FPlayQueue)) then
      PlayRelativeQueue(1);
  end);

  // Escape closes modals or hides the Studio Tools drawer cleanly
  Listen(document, 'keydown', procedure(AE: TJSEvent)
  begin
    if TJSKeyboardEvent(AE).key = 'Escape' then
    begin
      if (El('album-modal') <> nil) and (not El('album-modal').hasAttribute('hidden')) then
        CloseAlbumModal
      else if (El('album-pick-modal') <> nil) and (not El('album-pick-modal').hasAttribute('hidden')) then
        CloseAlbumPickModal
      else if FToolsOpen then
        SetToolsOpen(False);
    end;
  end);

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

  // Interactive Multi-Graph (Graph 2 / Graph 3) Pins & Experimental DSP Override Sliders
  Listen(El('btn-mg-clear-pins'), 'click', procedure(AE: TJSEvent)
  begin
    ResetMultiGraphPins(True);
    DrawXRayViews;
    ShowToast('Cleared all Graph 2/3 pins and DSP overrides.');
  end);
  Listen(El('btn-mg-reset-ac'), 'click', procedure(AE: TJSEvent)
  begin
    FMgAcDirty := False;
    SyncAcousticSlidersFromXRay;
    UpdateMultiGraphSummary;
    ShowToast('Reset DSP overrides to measured source values.');
  end);
  Listen(El('btn-mg-resolve'), 'click', procedure(AE: TJSEvent) begin StartMultiGraphResolve; end);

  Listen(El('btn-mg-add-donor'), 'click', procedure(AE: TJSEvent)
  var
    LSel: TJSHTMLSelectElement;
    LId, LLabel: String;
  begin
    LSel := SelectEl('mg-blend-donor-select');
    if LSel = nil then Exit;
    LId := Trim(LSel.value);
    if LId = '' then
    begin
      ShowToast('Choose a completed track from the Style Donor dropdown first.', True);
      Exit;
    end;
    if (LSel.selectedIndex >= 0) and (LSel.selectedIndex < LSel.options.length) then
      LLabel := Trim(TJSElement(LSel.options[LSel.selectedIndex]).textContent)
    else
      LLabel := LId;
    AddStyleBlendDonor(LId, LLabel);
  end);

  for I := 0 to 11 do
  begin
    case I of
      0: Listen(El('mg-ac-brightness'), 'input', procedure(AE: TJSEvent)
         begin
           if El('mg-ac-brightness-val') <> nil then El('mg-ac-brightness-val').textContent := InputEl('mg-ac-brightness').value + '%';
           FMgAcDirty := True; UpdateMultiGraphSummary;
         end);
      1: Listen(El('mg-ac-space'), 'input', procedure(AE: TJSEvent)
         begin
           if El('mg-ac-space-val') <> nil then El('mg-ac-space-val').textContent := InputEl('mg-ac-space').value + '%';
           FMgAcDirty := True; UpdateMultiGraphSummary;
         end);
      2: Listen(El('mg-ac-grit'), 'input', procedure(AE: TJSEvent)
         begin
           if El('mg-ac-grit-val') <> nil then El('mg-ac-grit-val').textContent := InputEl('mg-ac-grit').value + '%';
           FMgAcDirty := True; UpdateMultiGraphSummary;
         end);
      3: Listen(El('mg-ac-drive'), 'input', procedure(AE: TJSEvent)
         begin
           if El('mg-ac-drive-val') <> nil then El('mg-ac-drive-val').textContent := InputEl('mg-ac-drive').value + '%';
           FMgAcDirty := True; UpdateMultiGraphSummary;
         end);
      4: Listen(El('mg-ac-bassp'), 'input', procedure(AE: TJSEvent)
         begin
           if El('mg-ac-bassp-val') <> nil then El('mg-ac-bassp-val').textContent := InputEl('mg-ac-bassp').value + '%';
           FMgAcDirty := True; UpdateMultiGraphSummary;
         end);
      5: Listen(El('mg-ac-pluck'), 'input', procedure(AE: TJSEvent)
         begin
           if El('mg-ac-pluck-val') <> nil then El('mg-ac-pluck-val').textContent := InputEl('mg-ac-pluck').value + '%';
           FMgAcDirty := True; UpdateMultiGraphSummary;
         end);
      6: Listen(El('mg-ac-gtrfuzz'), 'input', procedure(AE: TJSEvent)
         begin
           if El('mg-ac-gtrfuzz-val') <> nil then El('mg-ac-gtrfuzz-val').textContent := InputEl('mg-ac-gtrfuzz').value + '%';
           FMgAcDirty := True; UpdateMultiGraphSummary;
         end);
      7: Listen(El('mg-ac-cymbal'), 'input', procedure(AE: TJSEvent)
         begin
           if El('mg-ac-cymbal-val') <> nil then El('mg-ac-cymbal-val').textContent := InputEl('mg-ac-cymbal').value + '%';
           FMgAcDirty := True; UpdateMultiGraphSummary;
         end);
      8: Listen(El('mg-ac-purity'), 'input', procedure(AE: TJSEvent)
         begin
           if El('mg-ac-purity-val') <> nil then El('mg-ac-purity-val').textContent := InputEl('mg-ac-purity').value + '%';
           FMgAcDirty := True; UpdateMultiGraphSummary;
         end);
      9: Listen(El('mg-ac-soft'), 'input', procedure(AE: TJSEvent)
         begin
           if El('mg-ac-soft-val') <> nil then El('mg-ac-soft-val').textContent := InputEl('mg-ac-soft').value + '%';
           FMgAcDirty := True; UpdateMultiGraphSummary;
         end);
      10: Listen(El('mg-ac-drums'), 'input', procedure(AE: TJSEvent)
          begin
            if El('mg-ac-drums-val') <> nil then El('mg-ac-drums-val').textContent := InputEl('mg-ac-drums').value + '%';
            FMgAcDirty := True; UpdateMultiGraphSummary;
          end);
      11: Listen(El('mg-ac-dyn'), 'input', procedure(AE: TJSEvent)
          begin
            if El('mg-ac-dyn-val') <> nil then El('mg-ac-dyn-val').textContent := InputEl('mg-ac-dyn').value + '%';
            FMgAcDirty := True; UpdateMultiGraphSummary;
          end);
    end;
  end;
  Listen(El('mg-ac-family'), 'change', procedure(AE: TJSEvent)
  var
    LV: String;
  begin
    LV := Trim(SelectEl('mg-ac-family').value);
    if El('mg-ac-family-val') <> nil then
    begin
      if LV = 'acoustic_piano' then El('mg-ac-family-val').textContent := 'Acoustic Piano'
      else if LV = 'chamber_strings' then El('mg-ac-family-val').textContent := 'Chamber Strings'
      else if LV = 'rock_guitar' then El('mg-ac-family-val').textContent := 'Rock / Fuzz Guitar'
      else if LV = 'clean_plucked' then El('mg-ac-family-val').textContent := 'Clean Plucked'
      else if LV = 'electronic_synth' then El('mg-ac-family-val').textContent := 'Electronic / Synth'
      else if LV = 'ambient_wash' then El('mg-ac-family-val').textContent := 'Ambient / Wash'
      else El('mg-ac-family-val').textContent := 'Auto';
    end;
    FMgAcDirty := True;
    UpdateMultiGraphSummary;
  end);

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
