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
  SysUtils,
  pythian.tone.rig,
  pythian.phys.drum.types,
  pythian.studio.modals,
  pythian.studio.tonerig,
  pythian.studio.drumrig,
  pythian.studio.voxel3d,
  pythian.studio.xray,
  pythian.studio.inpaint,
  pythian.studio.collab,
  pythian.studio.openmic;

type
  TLearnEventProc = reference to procedure(AE: TJSEvent);
  TConfirmCallback = reference to procedure;
  TLearnPatchProvider = function(const ARole: Integer): String of object;
  TLearnTabSwitcher = procedure(const ATab: String) of object;
  TLearnNotify = procedure of object;
  TLearnInstPicked = reference to procedure(const AInstrumentId: String);
  TLearnInstPicker = procedure(const ATitle: String; const ADefaultRole: Integer;
    const ACurrentId: String; const AOnPick: TLearnInstPicked) of object;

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
    ClipId: String;        // optional saved clip id for deduplication in Bulk Styles
  end;

  TStudioLearnWorkbench = class
  private
    FToken: String;
    FOnline: Boolean;
    FPatchProvider: TLearnPatchProvider;
    FTabSwitcher: TLearnTabSwitcher;
    FOnReconnect: TLearnNotify;
    FOnPickInstrument: TLearnInstPicker;
    FDiscoveryRev: Integer;
    FEntries: TJSArray;
    FSavedClips: TJSArray;
    FStyles: TJSArray;
    FJobs: TJSArray;
    FReviews: TJSArray;
    FAlbums: TJSArray;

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
    FActiveToolTab: String;      // 'stems' | 'master' | 'xray' | 'organize' | 'remix'
    FModalAlbumId: String;
    FModalSeedJobId: String;
    FRenameStyleId: String;
    FRenameStyleOldName: String;
    FPickMode: String;           // 'track' | 'album'
    FPickTargetId: String;
    FPickSearch: String;
    FDeleteArmedId: String;
    FDeleteArmTimer: NativeInt;

    // Active track in the tactile touch-first clip slicer
    FSlicerEntry: TJSObject;
    FSlicerViewStart: Double;
    FSlicerViewEnd: Double;
    FSlicerSelStart: Double;
    FSlicerSelEnd: Double;
    FSlicerBins: TJSArray;
    FSlicerOverviewBins: TJSArray;
    FSlicerMarkers: array of Double;
    FSlicerDragMode: String;       // '' | 'left' | 'right' | 'body' | 'minimap'
    FSlicerDragPointerId: Integer;
    FSlicerDragStartX: Double;
    FSlicerDragOrigStart: Double;
    FSlicerDragOrigEnd: Double;
    FSlicerDragMoved: Boolean;
    FSlicerPinchDist: Double;
    FSlicerPinchViewSpan: Double;
    FSlicerZoomTimer: NativeInt;
    FSlicerCtxFrame: Double;
    FSlicerCtxMarkerIdx: Integer;
    FSlicerAuditionKey: String;    // '' | 'slicer' | 'source:<id>' | 'clip:<id>'
    FSlicerAuditionStartFrame: Double;
    FSlicerAuditionEndFrame: Double;
    FSlicerAuditionLabel: String;
    FSlicerAuditionEntryId: String;
    FSlicerSeeking: Boolean;
    FSlicerPlayheadFrame: Double;
    FSlicerStopped: Boolean;         // True after explicit Stop (position reset to 00:00)
    FSlicerLoadError: Boolean;       // Last audition stream failed to load
    FSlicerAuditionSelKey: String;   // Slicer selection key captured when the audition started
    FSlicerAuditionSec: Double;      // Expected audition length (seconds) before metadata arrives
    FActiveXRayJobId: String;        // Job id FActiveXRay was loaded for
    FXRayJobId: String;              // Currently inspected Song X-Ray track (decoupled from Now Playing)
    FXRayPendingId: String;          // Latest requested X-Ray job id (drops stale responses)
    FResultAudioJobId: String;       // Job id currently loaded into #learn-result-audio
    FResultAudioSlot: String;        // 'after' | 'before' | 'orig' currently loaded into #learn-result-audio
    FPendingSeekFrac: Double;        // Now Playing seek requested before audio metadata (-1 = none)
    FPendingSeekSec: Double;         // Exact-second seek preserved across stem switches (-1 = none)
    FModalReturnFocus: TJSElement;   // Element focused before opening a modal dialog

    // Samples parent->child collapsible tree, cleanup & device uploader
    FSamplesSearch: String;
    FSamplesCollection: String;
    FExpandedSources: TJSObject;
    FExpandedTrackParents: TJSObject;
    FCleanupMode: Boolean;
    FSelectedClipIds: TJSObject;
    FUploadFile: JSValue;
    FUploading: Boolean;

    // Unified safe confirmation modal
    FConfirmOnOk: TConfirmCallback;
    FConfirmOnAlt: TConfirmCallback;

    // Stage view mode ('learned' | 'xray' | 'sandbox')
    FStageMode: String;
    FGraphMode: String; // 'inpaint' | 'xray' | 'lattice'
    FVoxelStage: TStudioVoxelLattice3D;
    FInpaintStudio: TStudioInpaintWorkbench;
    FCollabPanel: TStudioCollabPanel;
    FOpenMicPanel: TStudioOpenMicPanel;
    FClipXRay: TStudioClipXRay;
    FModalMgr: TStudioModalManager;
    FToneRigModal: TStudioToneRigModal;
    FReperfToneRigs: TRoleToneRigs;
    FDrumRigModal: TStudioDrumRigModal;
    FReperfPhysDrumsMode: String;
    FReperfHasCustomDrumRig: Boolean;
    FReperfDrumRig: TPhysicalDrumRig;
    FVoxelLoadedJobId: String;
    FVoxelScrubbing: Boolean;
    FLastTickMs: Double;

    // Styles tab bulk multi-source learning & authoring
    FBulkPickerSearch: String;
    FBulkPickerCollection: String;
    FBulkExpandedSources: TJSObject;
    FBulkBasket: array of TQueueEntry;
    FBatchLearnQueue: array of TQueueEntry;
    FBatchLearnTotal: Integer;
    FBatchLearnDone: Integer;
    FLearnPopItems: array of TQueueEntry;
    FLearnPopBaseStyleId: String;
    FLearnPopBaseStyleName: String;
    FLearnPopBaseWeight: Integer;
    FLearnPopBaseSound: Boolean;

    // Active durable job polling, multi-job live queue, X-Ray inspection & Stage audition
    FActiveJobId: String;
    FWorkerSlots: Integer;
    FTrackedActiveIds: TJSObject;
    FCancellingIds: TJSObject;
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
    FJobsStatusFilter: String;
    FJobsFitFilter: String;
    FJobsSearchFilter: String;
    FMgTrackId: String;
    FMgBarArcPins: TJSObject;
    FMgBarTexPins: TJSObject;
    FMgBarFeelPins: TJSObject;
    FMgBarFxPins: TJSObject;
    FMgBarDrumPins: TJSObject;
    FMgBarGroovePins: TJSObject;
    FMgBarVoicPins: TJSObject;
    FMgBarOrchBassPins: TJSObject;
    FMgBarOrchHarmPins: TJSObject;
    FMgBarOrchLeadPins: TJSObject;
    FMgBarOrchPercPins: TJSObject;
    FMgPhrasePins: TJSObject;
    FMgBlendDonors: TJSArray;
    FMgAcDirty: Boolean;
    { Non-destructive final WAV Mastering Tool & Loudness-Matched A/B state }
    FTrackMasters: TJSObject;
    FTrackMastersJobId: String;
    FMasterPresets: TJSArray;
    FActiveMasterId: String;
    FSelectedMasterId: String;
    FMasterMatchLoudness: Boolean;
    FMasterCustomDirty: Boolean;
    FMasterAudioCtx: JSValue;
    FMasterMediaSrc: JSValue;
    FMasterGainNode: JSValue;
    FMasterTaskId: String;
    FMasterPollTimer: NativeInt;

    function El(const AId: String): TJSElement;
    function InputEl(const AId: String): TJSHTMLInputElement;
    function SelectEl(const AId: String): TJSHTMLSelectElement;
    function AudioEl(const AId: String): TJSHTMLAudioElement;
    function CanvasEl(const AId: String): TJSHTMLCanvasElement;
    procedure Listen(const ATarget: TJSEventTarget; const AEvent: String; const AFn: TLearnEventProc);
    procedure ShowErrorBanner(const AHeading, AText: String);
    procedure ClearErrorBanner;
    procedure SetLearnStatus(const AText: String; const AIsError: Boolean = False;
      const AToast: Boolean = False);
    procedure SetSlicerNotice(const AText: String; const AShowRediscover: Boolean = False);
    function ActiveXRayTargetId: String;
    procedure ResetXRayLoadingState(const AJobId: String);
    procedure OpenSongXRay(const AJobId: String);
    procedure OpenSongInpaint(const AJobId: String);
    procedure HandleInpaintJobSubmitted(const AJobId: String);
    procedure HandleInpaintSwitchJob(const AJobId: String);
    procedure HandleInpaintToast(const AMsg: String; const AIsError: Boolean);
    procedure HandleCollabOpenJob(const AJobId: String);
    procedure SyncXRaySongHeader;
    procedure ActivateModalFocus(const AModal, AFirstFocus: TJSElement);
    procedure RestoreModalFocus;
    procedure HandleSlicerHandleKey(const AWhich: String; const AE: TJSEvent);
    procedure SeekAudioToBar(const ABarIdx, ATotalBars: Integer);
    procedure RetryFailedJobApi(const AJobId: String); async;
    procedure LoadTrackMastersAsync(const AJobId: String); async;
    function FindMasterTake(const AMasterId: String): TJSObject;
    procedure SyncMasterPresetSliders(const APresetKey: String);
    procedure SyncMasterSliderLabels;
    procedure SyncMasterLoudnessGain;
    procedure PlayMasterVersion(const AMasterId: String; const AAutoPlay: Boolean = True);
    procedure StartTrackMasterAsync; async;
    procedure PollMasterTaskAsync; async;
    procedure SetDefaultMasterApi(const AMasterId: String); async;
    procedure DeleteMasterApi(const AMasterId: String); async;
    procedure RenderMasterPanel;
    procedure SwitchGraphMode(const AMode: String);
    procedure EnsureVoxelStage;
    procedure SyncVoxelStratumPills;
    procedure SyncVoxelStageData(const AForceReload: Boolean = False);
    procedure RenderVoxelPopover(const ASel: TVoxelSelection);
    procedure HandleVoxelHud(const AHud: TVoxelHudSnapshot);
    procedure HandleVoxelSeek(const ATimeSec: Double);
    procedure SwitchSynthSub(const ASub: String);
    procedure GoMainTab(const ATab: String);
    function ApiFetch(const AUrl, AMethod, ABody: String): TJSResponse; async;
    procedure LoadAudioViaFetch(const AIsResult: Boolean; const AUrl, ALabel: String;
      const AAutoPlay: Boolean); async;
    procedure PrimeNowPlayingMetadata(const AJobId: String);
    procedure StreamLiveRunningJob(const AJobId: String; const ARenderedSec: Double;
      const AChapter: Integer);
    function ReadDurationSeconds(const ASelectId, ACustomId: String;
      const ADefaultSec: Integer): Integer;
    procedure LoadLibraryMetaAsync; async;
    procedure LoadClipsMetaAsync; async;
    procedure LoadStylesMetaAsync; async;
    procedure LoadJobsMetaAsync; async;
    procedure LoadReviewsMetaAsync; async;

    // Confirmation modal & Device WAV/Audio Uploader
    procedure ShowConfirmModal(const ATitle, AMessage, AOkLabel: String;
      const AOnOk: TConfirmCallback; const AAltLabel: String = '';
      const AOnAlt: TConfirmCallback = nil);
    procedure CloseConfirmModal;
    procedure OpenUploadModal;
    procedure CloseUploadModal;
    procedure PopulateUploadCollections;
    procedure ValidateUploadForm;
    procedure SetUploadProgress(const APct: Integer; const AText: String);
    procedure UploadSelectedAudio; async;

    // Samples Parent -> Child Tree & Cleanup
    function AvailableEntries: TJSArray;
    function EntryDisplayTitle(const AEntry: TJSObject): String;
    function EntrySearchText(const AEntry: TJSObject): String;
    function FindEntryById(const AEntryId: String): TJSObject;
    procedure DrawSamplesTree;
    procedure UpdateCleanupBulkBar;
    procedure DeleteSavedClipsApi(const AClipIds: TJSArray); async;
    procedure DeleteLibraryEntryApi(const AEntryId: String); async;
    procedure OpenClipInSlicer(const AClip: TJSObject);

    // Tactile Touch-First Clip Slicer, Minimap, Markers, Context Popover & Unified Audition
    procedure LoadSlicerOverview; async;
    procedure DrawSlicerMinimap;
    procedure SyncSlicerHandlesOverlay;
    procedure DrawSlicerMarkers;
    procedure HideSlicerContextPopover;
    procedure ShowSlicerContextPopover(const AClientX, AClientY, AFrame: Double;
      const AMarkerIdx: Integer = -1);
    procedure AddSlicerMarkerAt(const AFrame: Double);
    procedure RemoveSlicerMarkerAt(const AIdx: Integer);
    procedure ZoomSlicerBy(const AFactor: Double; const AAnchorFrac: Double = 0.5);
    procedure ScheduleSlicerWaveformReload;
    procedure StopSlicerAudition;
    procedure ResetSlicerAudition;
    procedure CloseSlicer;
    procedure ScrollToSlicer;
    function SlicerSelectionKey: String;
    function SlicerSelectionLabel: String;
    function SlicerSelectionSeconds: Double;
    procedure ResetNowPlayingClock;
    procedure SyncToolsHealthDot;
    procedure SyncQuickLearnChip;
    procedure SyncLearnPopDurationUI;
    procedure PauseStagePlaybackIfPlaying;
    procedure PauseSlicerAuditionIfPlaying;
    procedure SyncSlicerAuditionUI;
    procedure ToggleAuditionSlicer(const AStartFrameOverride: Double = -1);
    procedure ToggleAuditionSource(const AEntry: TJSObject);
    procedure ToggleAuditionClip(const AClip: TJSObject);
    procedure SaveCurrentSlicerClip; async;

    // Stage Track/Album Deletion & Styles Bulk Multi-Source Authoring
    procedure DeleteJobsApi(const AJobIds: TJSArray; const ACloseAlbumAfter: Boolean = False); async;
    procedure ConfirmDeleteTrack(const AJobId: String);
    procedure ConfirmDeleteOpenAlbum;
    procedure DeleteStyleApi(const AStyleId: String); async;
    procedure OpenStyleRenameModal(const AStyleId, AStyleName: String; const ACreatedMs: Double);
    procedure CloseStyleRenameModal;
    procedure RenameStyleApi(const AStyleId, ANewName: String); async;
    function BulkEntryKey(const AEnt: TQueueEntry): String;
    function FindInBulkBasket(const AKey: String): Integer;
    procedure ToggleItemInBulkBasket(const AEnt: TQueueEntry);
    procedure AddItemToBulkBasket(const AEnt: TQueueEntry; const ASwitchToStyles: Boolean = False);
    procedure DrawBulkSourcePicker;
    procedure DrawBulkBasket;
    procedure StartBulkStyleLearn;
    procedure RunNextBatchLearnItem;

    procedure DrawLibraryList;
    procedure DrawSavedClipsList;
    procedure DrawStylesList;
    procedure DrawJobsList;
    procedure DrawReviewsList;
    procedure DrawMusicLibrary;
    function TrackRootParentId(const AJob: TJSObject): String;
    procedure RenderSingleTrackRow(const AHost: TJSElement; const AJob: TJSObject;
      const ATrackNum: String; const AQueueTracks: TJSArray;
      const ACustomAlbumId: String; const AIsChild: Boolean;
      const AChildCount: Integer; const AExpanded: Boolean;
      const AOrphanParentId: String);
    procedure RenderTrackList(const AHost: TJSElement; const ATracks: TJSArray;
      const ACustomAlbumId: String);
    procedure RenderActiveChildTakes;
    procedure ApplyReperfPartPreset(const AP0, AP1, AP2, AP3, AP4, AP5: Boolean);
    procedure SyncReperfToneButtons;
    procedure OpenReperfToneRig(const ARole: Integer);
    procedure HandleToneRigApplied(const ARole: Integer; const ARig: TRoleToneRig);
    procedure SyncReperfDrumButton;
    procedure OpenReperfDrumRig;
    procedure HandleDrumRigApplied(const APhysMode: String; const AHasCustomRig: Boolean;
      const ARig: TPhysicalDrumRig);
    procedure SyncPhysicalSimParent(const APrefix: String);
    procedure BindPhysicalSimGroup(const APrefix: String; const ASyncReperfDrums: Boolean = False);
    function ReadIsolationMultiGraph(const APartPrefix, ALayerPrefix: String;
      var AMultiGraph: TJSObject; out AHasAnyEnabled: Boolean): Boolean;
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
    procedure OpenCurrentSlicerXRay;
    procedure ApplyXRayBpm(const ABpm: Integer);
    function XRayApiFetch(const AUrl, AMethod, ABody: String): TJSPromise;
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

    procedure TriggerLibraryDiscover; async;
    function BuildPlaylistFromEntries(const AItems: array of TQueueEntry;
      const AFilterLabel: String): TJSObject;
    procedure ResolveStartingPalette(const AItems: array of TQueueEntry;
      out ABass, AChords, ALead: String; out ALevels: TJSArray);
    procedure DispatchPlaylistLearn(const AItems: array of TQueueEntry;
      const AFilterLabel: String; const ABaseStyleId: String = '';
      const ABaseStyleWeight: Integer = 50;
      const ABaseStyleSound: Boolean = True;
      const AAutoSaveStyleName: String = '';
      const AFromLearnPopover: Boolean = False); async;
    procedure OpenLearnStylePopover(const AAnchor: TJSElement;
      const AItems: array of TQueueEntry; const ATargetLabel: String);
    procedure HideLearnStylePopover;
    procedure RenderLearnStylePopoverStyles;
    procedure UpdateLearnPopControls;
    procedure FindSavedStyleAdaptiveTimbre(const AStyleId: String;
      out AEnabled: Boolean; out APct: Integer);
    procedure SyncParentAdaptiveTimbreUI;
    procedure LearnCurrentSlicerSlice(const AAnchor: TJSElement = nil);
    procedure LearnSavedClipNow(const AClip: TJSObject; const AAnchor: TJSElement = nil);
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
    procedure CycleBarFeelPin(const ABarIdx: Integer);
    procedure CycleBarFxPin(const ABarIdx: Integer);
    procedure CycleBarDrumPin(const ABarIdx: Integer);
    procedure CycleBarGroovePin(const ABarIdx: Integer);
    procedure CycleBarVoicPin(const ABarIdx: Integer);
    procedure PinBarOrchInstrument(const ABarIdx, ARoleIdx: Integer; const ACurrentId: String);
    procedure CycleBarOrchPercPin(const ABarIdx: Integer);
    procedure CyclePhraseRolePin(const APhraseIdx: Integer);
    procedure StartMultiGraphResolve; async;
    procedure CancelActiveJob; async;
    procedure CancelJobById(const AJobId: String); async;
    procedure RenderLiveQueueBar(const AQueueJobs: TJSArray);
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
    procedure SetReconnectHandler(const AHandler: TLearnNotify);
    procedure SetInstrumentPicker(const APicker: TLearnInstPicker);
    procedure ReportConnectionError(const AMessage: String);
    procedure SetConnection(const AOnline: Boolean; const AToken: String);
    procedure RefreshAll; async;
    procedure TickPlayhead;
    procedure ShowToast(const AText: String; const AIsError: Boolean = False);
    procedure SwitchStageMode(const AMode: String);
    procedure SetOpenMicTabVisible(const AVisible: Boolean);
  end;

implementation

uses
  Math,
  StrUtils,
  pythian.effects.catalog,
  pythian.wfc.album.art,
  pythian.studio.canvas,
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

  TUploadFile = class external name 'File'
    name: String;
    size: Double;
    &type: String;
    function arrayBuffer: TJSPromise;
  end;

  TUploadFileList = class external name 'FileList'
    length: Integer;
    function item(const AIndex: Integer): TUploadFile;
  end;

  TUploadFileInput = class external name 'HTMLInputElement' (TJSHTMLInputElement)
    files: TUploadFileList;
  end;

  TUploadAudioBuffer = class external name 'AudioBuffer'
    sampleRate: Double;
    length: Integer;
    duration: Double;
    numberOfChannels: Integer;
    function getChannelData(const AChannel: Integer): TJSFloat32Array;
  end;

  TMasterAudioParam = class external name 'AudioParam'
    value: Double;
  end;

  TMasterAudioNode = class external name 'AudioNode'
    procedure connect(const ADest: TMasterAudioNode);
  end;

  TMasterGainNode = class external name 'GainNode' (TMasterAudioNode)
    gain: TMasterAudioParam;
  end;

  TUploadAudioContext = class external name 'AudioContext'
    state: String;
    destination: TMasterAudioNode;
    constructor new;
    function createMediaElementSource(const AEl: TJSHTMLMediaElement): TMasterAudioNode;
    function createGain: TMasterGainNode;
    function resume: TJSPromise;
    function decodeAudioData(const ABuf: TJSArrayBuffer): TJSPromise;
    function close: TJSPromise;
  end;

  TUploadPointerEvent = class external name 'PointerEvent' (TJSMouseEvent)
    pointerId: Integer;
    pointerType: String;
  end;

  TUploadWheelEvent = class external name 'WheelEvent' (TJSMouseEvent)
    deltaY: Double;
  end;

  TUploadTouch = class external name 'Touch'
    clientX: Double;
    clientY: Double;
  end;

  TUploadTouchList = class external name 'TouchList'
    length: Integer;
    function item(const AIndex: Integer): TUploadTouch;
  end;

  TUploadTouchEvent = class external name 'TouchEvent' (TJSEvent)
    touches: TUploadTouchList;
  end;

  TUploadPointerTarget = class external name 'Element' (TJSElement)
    procedure setPointerCapture(const APointerId: Integer);
    procedure releasePointerCapture(const APointerId: Integer);
  end;

  TUploadWindow = class external name 'Window' (TJSWindow)
    function btoa(const AStr: String): String;
  end;

function EncodeUtf8Base64(const AStr: String): String;
var
  LEnc, LBin: String;
  I, LCode: Integer;
begin
  LEnc := encodeURIComponent(AStr);
  LBin := '';
  I := 1;
  while I <= Length(LEnc) do
  begin
    if (LEnc[I] = '%') and (I + 2 <= Length(LEnc)) then
    begin
      LCode := StrToIntDef('$' + Copy(LEnc, I + 1, 2), 32);
      LBin := LBin + Chr(LCode);
      Inc(I, 3);
    end
    else
    begin
      LBin := LBin + LEnc[I];
      Inc(I);
    end;
  end;
  Result := TUploadWindow(window).btoa(LBin);
end;

function IsWavHeaderBytes(const ABuf: TJSArrayBuffer): Boolean;
var
  LB: TJSUint8Array;
  LIsRiff, LIsRf64, LIsWave: Boolean;
begin
  Result := False;
  if (ABuf = nil) or (ABuf.byteLength < 44) then Exit;
  LB := TJSUint8Array.new(ABuf, 0, 12);
  LIsRiff := (LB[0] = 82) and (LB[1] = 73) and (LB[2] = 70) and (LB[3] = 70); // RIFF
  LIsRf64 := (LB[0] = 82) and (LB[1] = 70) and (LB[2] = 54) and (LB[3] = 52); // RF64
  LIsWave := (LB[8] = 87) and (LB[9] = 65) and (LB[10] = 86) and (LB[11] = 69); // WAVE
  Result := (LIsRiff or LIsRf64) and LIsWave;
end;

function EncodeAudioBufferToWavBytes(const AAudio: TUploadAudioBuffer): TJSUint8Array;
const
  CMaxWavBytes = 63 * 1024 * 1024;
var
  LCh, LOrigLen, LOutLen, LStep, LRate, LDataBytes, LPos, I, C, LSample: Integer;
  LCh0, LCh1: TJSFloat32Array;
  LV: Double;
  procedure PutU16(const AOff, AVal: Integer);
  begin
    Result[AOff] := AVal and $FF;
    Result[AOff + 1] := (AVal shr 8) and $FF;
  end;
  procedure PutU32(const AOff, AVal: Integer);
  begin
    Result[AOff] := AVal and $FF;
    Result[AOff + 1] := (AVal shr 8) and $FF;
    Result[AOff + 2] := (AVal shr 16) and $FF;
    Result[AOff + 3] := (AVal shr 24) and $FF;
  end;
begin
  LCh := Min(2, Max(1, AAudio.numberOfChannels));
  LOrigLen := Max(1, AAudio.length);
  LStep := 1;
  LRate := Max(8000, Round(AAudio.sampleRate));
  while ((LOrigLen div LStep) * LCh * 2 + 44 > CMaxWavBytes) and (LStep < 6) do
    Inc(LStep);
  if ((LOrigLen div LStep) * LCh * 2 + 44 > CMaxWavBytes) and (LCh = 2) then
    LCh := 1;
  LRate := Max(8000, Round(AAudio.sampleRate / LStep));
  LOutLen := Min(LOrigLen div LStep, (CMaxWavBytes - 44) div (LCh * 2));
  LDataBytes := LOutLen * LCh * 2;
  Result := TJSUint8Array.new(44 + LDataBytes);

  // RIFF header
  Result[0] := 82; Result[1] := 73; Result[2] := 70; Result[3] := 70; // RIFF
  PutU32(4, 36 + LDataBytes);
  Result[8] := 87; Result[9] := 65; Result[10] := 86; Result[11] := 69; // WAVE
  // fmt chunk
  Result[12] := 102; Result[13] := 109; Result[14] := 116; Result[15] := 32; // 'fmt '
  PutU32(16, 16);
  PutU16(20, 1); // PCM
  PutU16(22, LCh);
  PutU32(24, LRate);
  PutU32(28, LRate * LCh * 2);
  PutU16(32, LCh * 2);
  PutU16(34, 16);
  // data chunk
  Result[36] := 100; Result[37] := 97; Result[38] := 116; Result[39] := 97; // 'data'
  PutU32(40, LDataBytes);

  LCh0 := AAudio.getChannelData(0);
  if LCh > 1 then
    LCh1 := AAudio.getChannelData(1)
  else
    LCh1 := nil;

  LPos := 44;
  for I := 0 to LOutLen - 1 do
  begin
    for C := 0 to LCh - 1 do
    begin
      if (C = 0) or (LCh1 = nil) then
        LV := LCh0[I * LStep]
      else
        LV := LCh1[I * LStep];
      if LV > 1.0 then LV := 1.0
      else if LV < -1.0 then LV := -1.0;
      LSample := Round(LV * 32767.0);
      if LSample < -32768 then LSample := -32768
      else if LSample > 32767 then LSample := 32767;
      Result[LPos] := LSample and $FF;
      Result[LPos + 1] := (LSample shr 8) and $FF;
      Inc(LPos, 2);
    end;
  end;
end;

function HumanFileSize(const ABytes: Double): String;
begin
  if ABytes >= 1024.0 * 1024.0 then
    Result := FormatFloat('0.0', ABytes / (1024.0 * 1024.0)) + ' MiB'
  else if ABytes >= 1024.0 then
    Result := FormatFloat('0.0', ABytes / 1024.0) + ' KiB'
  else
    Result := IntToStr(Round(ABytes)) + ' B';
end;

function CleanTitleFromFileName(const AName: String): String;
var
  I, LDot: Integer;
begin
  Result := Trim(AName);
  LDot := 0;
  for I := Length(Result) downto 1 do
    if Result[I] = '.' then
    begin
      LDot := I;
      Break;
    end;
  if LDot > 1 then
    Result := Copy(Result, 1, LDot - 1);
  Result := StringReplace(Result, '_', ' ', [rfReplaceAll]);
  Result := StringReplace(Result, '-', ' ', [rfReplaceAll]);
  Result := Trim(Result);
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

function MediaDurationOk(const ADur: Double): Boolean;
begin
  { Live/streaming responses report NaN or +Infinity until the length is known. }
  Result := (not IsNaN(ADur)) and (ADur > 0) and (ADur < 1.0e7);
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

function NormalizeFxSendPct(const AVal: Double): Integer;
begin
  if AVal <= 0.0 then Exit(0);
  if AVal <= 1.0 then Result := Round(AVal * 100.0)
  else Result := Round(AVal);
  Result := Max(0, Min(100, Result));
end;

function FormatCatalogEffectLabel(const AKey: String): String;
var
  LKey: String;
  LDef: TEffectDefinition;
begin
  LKey := LowerCase(Trim(AKey));
  if LKey = '' then Exit('');
  if FindEffectDefinition(LKey, LDef) and (Trim(LDef.Caption) <> '') then
    Exit(LDef.Caption);
  Result := StringReplace(LKey, '_', ' ', [rfReplaceAll]);
  if Length(Result) > 0 then
    Result[1] := UpCase(Result[1]);
end;

function FormatCatalogEffectsList(const AArr: JSValue): String;
var
  LA: TJSArray;
  I: Integer;
  LKey, LLabel: String;
begin
  Result := '';
  if not isArray(AArr) then Exit;
  LA := TJSArray(AArr);
  for I := 0 to LA.length - 1 do
  begin
    LKey := '';
    if isString(LA[I]) then
      LKey := String(LA[I])
    else if isObject(LA[I]) then
    begin
      LKey := JStr(TJSObject(LA[I]), 'kind', '');
      if LKey = '' then LKey := JStr(TJSObject(LA[I]), 'key', '');
    end;
    LLabel := FormatCatalogEffectLabel(LKey);
    if LLabel <> '' then
    begin
      if Result <> '' then Result := Result + ', ';
      Result := Result + LLabel;
    end;
  end;
end;

function FormatBarFxTooltip(const ABarIdx: Integer; const ABarObj: TJSObject): String;
var
  LBloom, LEcho, LChorus, LHall: Integer;
  LSends: String;
begin
  Result := 'Tap to cycle fx_space pin for Bar ' + IntToStr(ABarIdx + 1);
  if ABarObj = nil then Exit;
  LBloom := NormalizeFxSendPct(JNum(ABarObj, 'bloom_send', 0));
  LEcho := NormalizeFxSendPct(JNum(ABarObj, 'echo_send', 0));
  LChorus := NormalizeFxSendPct(JNum(ABarObj, 'chorus_send', 0));
  LHall := NormalizeFxSendPct(JNum(ABarObj, 'drum_hall_send', 0));
  LSends := '';
  if LBloom > 0 then LSends := LSends + IfThen(LSends <> '', ' · ', '') + 'Bloom ' + IntToStr(LBloom) + '%';
  if LEcho > 0 then LSends := LSends + IfThen(LSends <> '', ' · ', '') + 'Echo ' + IntToStr(LEcho) + '%';
  if LChorus > 0 then LSends := LSends + IfThen(LSends <> '', ' · ', '') + 'Chorus ' + IntToStr(LChorus) + '%';
  if LHall > 0 then LSends := LSends + IfThen(LSends <> '', ' · ', '') + 'Hall ' + IntToStr(LHall) + '%';
  if LSends <> '' then
    Result := Result + ' (' + LSends + ')';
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

function FormatStyleDateTime(const AMs: Double; const ANowMs: Double): String;
const
  CMonths: array[0..11] of String = (
    'Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun', 'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec');
var
  LDt, LNowDt: TJSDate;
begin
  if AMs <= 0 then Exit('');
  LDt := TJSDate.new(Round(AMs));
  LNowDt := TJSDate.new(Round(ANowMs));
  if LocalDateIsoKey(AMs) = LocalDateIsoKey(ANowMs) then
    Exit('Today ' + FormatTime12h(LDt));
  Result := CMonths[Max(0, Min(11, LDt.Month))] + ' ' + IntToStr(LDt.Date);
  if LDt.FullYear <> LNowDt.FullYear then
    Result := Result + ', ' + IntToStr(LDt.FullYear);
  Result := Result + ' · ' + FormatTime12h(LDt);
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

function FormatTrackBpmLabel(const AProv, AXRay: TJSObject): String;
var
  LBpm, LMinBpm, LMaxBpm: Integer;
  LVar: Boolean;
  LProd: TJSObject;
begin
  LBpm := Trunc(JNum(AProv, 'tempo_bpm', 0));
  LMinBpm := Trunc(JNum(AProv, 'min_bpm', 0));
  LMaxBpm := Trunc(JNum(AProv, 'max_bpm', 0));
  LVar := JBool(AProv, 'has_tempo_variation', False);
  if (AXRay <> nil) and isObject(AXRay['production_graph']) then
  begin
    LProd := TJSObject(AXRay['production_graph']);
    if not LVar then LVar := JBool(LProd, 'has_tempo_variation', False);
    if LMinBpm <= 0 then LMinBpm := Trunc(JNum(LProd, 'min_bpm', 0));
    if LMaxBpm <= 0 then LMaxBpm := Trunc(JNum(LProd, 'max_bpm', 0));
    if LBpm <= 0 then LBpm := Trunc(JNum(LProd, 'base_bpm', 0));
  end;
  if (LBpm <= 0) and (AXRay <> nil) then
    LBpm := Trunc(JNum(AXRay, 'tempo_bpm', 0));
  if LVar and (LMinBpm > 0) and (LMaxBpm > LMinBpm) then
    Result := IntToStr(LMinBpm) + '–' + IntToStr(LMaxBpm) + ' BPM'
  else if LBpm > 0 then
    Result := IntToStr(LBpm) + ' BPM'
  else
    Result := '';
end;

procedure ApplyLearnerBadgeEl(const AEl: TJSElement; const AProv, AXRay: TJSObject);
var
  LCorp: Boolean;
  LBars, LMotifs: Integer;
  LProd, LPhr: TJSObject;
  LTxt: String;
begin
  if AEl = nil then Exit;
  LCorp := JBool(AProv, 'learned_from_corpus', False);
  LBars := Trunc(JNum(AProv, 'learned_bar_count', 0));
  LMotifs := Trunc(JNum(AProv, 'mined_motif_count', 0));
  if (AXRay <> nil) and isObject(AXRay['production_graph']) then
  begin
    LProd := TJSObject(AXRay['production_graph']);
    if JBool(LProd, 'learned_from_corpus', False) then LCorp := True;
    if LBars <= 0 then LBars := Trunc(JNum(LProd, 'learned_bar_count', 0));
  end;
  if (AXRay <> nil) and isObject(AXRay['phrase_graph']) then
  begin
    LPhr := TJSObject(AXRay['phrase_graph']);
    if JBool(LPhr, 'learned_from_corpus', False) then LCorp := True;
    if LMotifs <= 0 then LMotifs := Trunc(JNum(LPhr, 'mined_motif_count', 0));
  end;
  if (AProv = nil) and (AXRay = nil) then
  begin
    AEl.setAttribute('hidden', 'hidden');
    Exit;
  end;
  AEl.removeAttribute('hidden');
  if LCorp then
  begin
    LTxt := 'Universal Corpus-Learned';
    if (LBars > 0) or (LMotifs > 0) then
    begin
      LTxt := LTxt + ' (';
      if LBars > 0 then LTxt := LTxt + IntToStr(LBars) + ' bars';
      if (LBars > 0) and (LMotifs > 0) then LTxt := LTxt + ' · ';
      if LMotifs > 0 then LTxt := LTxt + IntToStr(LMotifs) + ' motifs';
      LTxt := LTxt + ')';
    end;
    AEl.className := 'badge learner-badge is-corpus';
    AEl.textContent := LTxt;
    AEl.setAttribute('title', 'Graph 2 & 3 WFC weights learned directly from source corpus bars & mined motifs.');
  end
  else
  begin
    AEl.className := 'badge learner-badge is-fallback';
    AEl.textContent := 'Acoustic Priors Fallback';
    AEl.setAttribute('title', 'Generated with acoustic-profile priors or starter graph (not corpus-mined).');
  end;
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
  FOnReconnect := nil;
  FOnline := False;
  FToken := '';
  FDiscoveryRev := 0;
  FEntries := TJSArray.new;
  FSavedClips := TJSArray.new;
  FStyles := TJSArray.new;
  FJobs := TJSArray.new;
  FWorkerSlots := 2;
  FTrackedActiveIds := TJSObject.new;
  FCancellingIds := TJSObject.new;
  FReviews := TJSArray.new;
  FAlbums := TJSArray.new;
  FSlicerBins := TJSArray.new;
  FSlicerOverviewBins := TJSArray.new;
  FSlicerMarkers := nil;
  FSlicerDragMode := '';
  FSlicerDragPointerId := -1;
  FSlicerDragMoved := False;
  FSlicerPinchDist := 0;
  FSlicerPinchViewSpan := 0;
  FSlicerZoomTimer := 0;
  FSlicerCtxFrame := -1;
  FSlicerCtxMarkerIdx := -1;
  FSlicerAuditionKey := '';
  FSlicerAuditionStartFrame := 0;
  FSlicerAuditionEndFrame := 0;
  FSlicerAuditionLabel := '';
  FSlicerAuditionEntryId := '';
  FSlicerSeeking := False;
  FSlicerPlayheadFrame := 0;
  FSlicerStopped := False;
  FSlicerLoadError := False;
  FSlicerAuditionSelKey := '';
  FSlicerAuditionSec := 0;
  FActiveXRayJobId := '';
  FXRayJobId := '';
  FXRayPendingId := '';
  FResultAudioJobId := '';
  FResultAudioSlot := 'after';
  FPendingSeekFrac := -1;
  FPendingSeekSec := -1;
  FModalReturnFocus := nil;
  FJobsStatusFilter := '';
  FTrackMasters := nil;
  FTrackMastersJobId := '';
  FMasterPresets := nil;
  FActiveMasterId := '';
  FSelectedMasterId := '';
  FMasterMatchLoudness := False;
  FMasterCustomDirty := False;
  FMasterAudioCtx := nil;
  FMasterMediaSrc := nil;
  FMasterGainNode := nil;
  FMasterTaskId := '';
  FMasterPollTimer := 0;
  FGraphMode := 'xray';
  FVoxelStage := nil;
  FInpaintStudio := nil;
  FCollabPanel := nil;
  FOpenMicPanel := nil;
  FVoxelLoadedJobId := '';
  FVoxelScrubbing := False;
  FLastTickMs := 0.0;

  FSamplesSearch := '';
  FSamplesCollection := '';
  FExpandedSources := TJSObject.new;
  FExpandedTrackParents := TJSObject.new;
  InitRoleToneRigs(FReperfToneRigs);
  FDrumRigModal := nil;
  FReperfPhysDrumsMode := 'auto';
  FReperfHasCustomDrumRig := False;
  FReperfDrumRig := DefaultPhysicalDrumRig;
  FCleanupMode := False;
  FSelectedClipIds := TJSObject.new;
  FUploadFile := nil;
  FUploading := False;
  FConfirmOnOk := nil;
  FConfirmOnAlt := nil;
  FStageMode := 'learned';

  FBulkPickerSearch := '';
  FBulkPickerCollection := '';
  FBulkExpandedSources := TJSObject.new;
  FBulkBasket := nil;
  FBatchLearnQueue := nil;
  FBatchLearnTotal := 0;
  FBatchLearnDone := 0;
  FLearnPopItems := nil;
  FLearnPopBaseStyleId := '';
  FLearnPopBaseStyleName := '';
  FLearnPopBaseWeight := 50;
  FLearnPopBaseSound := True;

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
  FMgTrackId := '';
  FMgBarArcPins := TJSObject.new;
  FMgBarTexPins := TJSObject.new;
  FMgBarFeelPins := TJSObject.new;
  FMgBarFxPins := TJSObject.new;
  FMgBarDrumPins := TJSObject.new;
  FMgBarGroovePins := TJSObject.new;
  FMgBarVoicPins := TJSObject.new;
  FMgPhrasePins := TJSObject.new;
  FMgBlendDonors := TJSArray.new;
  FMgAcDirty := False;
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
  FRenameStyleId := '';
  FRenameStyleOldName := '';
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
  // Don't let a Samples toast linger over another tab's content
  window.clearTimeout(FToastTimer);
  if El('studio-toast') <> nil then El('studio-toast').setAttribute('hidden', 'hidden');
  if (ATab <> 'compose') and (FInpaintStudio <> nil) then
    FInpaintStudio.SetVisible(False);
  if Assigned(FTabSwitcher) then
    FTabSwitcher(ATab);
end;

procedure TStudioLearnWorkbench.SetOpenMicTabVisible(const AVisible: Boolean);
begin
  if FOpenMicPanel <> nil then
    FOpenMicPanel.SetTabVisible(AVisible);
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
  LB, LP1, LP2, LP3: TJSElement;
  LTarget: String;
begin
  if (AMode = 'sandbox') or (AMode = 'xray') then
    LTarget := AMode
  else
    LTarget := 'learned';
  FStageMode := LTarget;
  LNodes := document.querySelectorAll('[data-stage-mode]');
  for I := 0 to LNodes.length - 1 do
  begin
    LB := TJSElement(LNodes.item(I));
    if LB.getAttribute('data-stage-mode') = LTarget then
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
  LP3 := El('stage-xray-panel');
  if LP1 <> nil then
    if LTarget = 'learned' then LP1.removeAttribute('hidden') else LP1.setAttribute('hidden', 'hidden');
  if LP2 <> nil then
    if LTarget = 'sandbox' then LP2.removeAttribute('hidden') else LP2.setAttribute('hidden', 'hidden');
  if LP3 <> nil then
    if LTarget = 'xray' then LP3.removeAttribute('hidden') else LP3.setAttribute('hidden', 'hidden');
  if LTarget = 'xray' then
  begin
    SyncXRaySongHeader;
    if FInpaintStudio <> nil then
      FInpaintStudio.SetVisible(FGraphMode = 'inpaint');
  end
  else if FInpaintStudio <> nil then
    FInpaintStudio.SetVisible(False);
end;

function TStudioLearnWorkbench.ActiveXRayTargetId: String;
begin
  if (FStageMode = 'xray') and (FXRayJobId <> '') then
    Result := FXRayJobId
  else if FResultJobId <> '' then
    Result := FResultJobId
  else
    Result := FXRayJobId;
end;

procedure TStudioLearnWorkbench.ActivateModalFocus(const AModal, AFirstFocus: TJSElement);
var
  LNodes: TJSNodeList;
  LTarget: TJSElement;
begin
  if (FModalReturnFocus = nil) and (document.activeElement <> nil) and
     (document.activeElement <> document.body) then
    FModalReturnFocus := document.activeElement;
  LTarget := AFirstFocus;
  if (LTarget = nil) and (AModal <> nil) then
  begin
    LNodes := AModal.querySelectorAll(
      'button:not([disabled]), [href], input:not([disabled]):not([type="hidden"]):not([type="file"]), ' +
      'select:not([disabled]), textarea:not([disabled]), [tabindex]:not([tabindex="-1"])');
    if LNodes.length > 0 then
      LTarget := TJSElement(LNodes.item(0));
  end;
  if LTarget <> nil then
  begin
    try
      TJSHTMLElement(LTarget).focus;
    except
    end;
  end;
end;

procedure TStudioLearnWorkbench.RestoreModalFocus;
var
  LPrev: TJSElement;
begin
  LPrev := FModalReturnFocus;
  FModalReturnFocus := nil;
  if (LPrev <> nil) and document.contains(LPrev) then
  begin
    try
      TJSHTMLElement(LPrev).focus;
    except
    end;
  end;
end;

procedure TStudioLearnWorkbench.SyncXRaySongHeader;
var
  LJob, LProv, LXRayMatch: TJSObject;
  LTarget, LTitle, LStyle, LSlice, LSub, LArt, LSum: String;
  LAudio: TJSHTMLAudioElement;
  LPlaying: Boolean;
begin
  LTarget := ActiveXRayTargetId;
  LJob := FindJobById(LTarget);
  LProv := TrackProv(LJob);
  LXRayMatch := nil;
  if (FActiveXRay <> nil) and (FActiveXRayJobId = LTarget) then
    LXRayMatch := FActiveXRay;
  if (LProv = nil) and (LXRayMatch <> nil) and isObject(LXRayMatch['provenance']) then
    LProv := TJSObject(LXRayMatch['provenance']);
  if LJob <> nil then
    LTitle := TrackShortTitle(LJob)
  else if LProv <> nil then
    LTitle := JStr(LProv, 'short_title', JStr(LProv, 'display_title', LTarget))
  else
    LTitle := IfThen(LTarget <> '', LTarget, 'No track selected');

  LStyle := JStr(LProv, 'style_name', '');
  if LStyle = '' then LStyle := 'Unlabeled';
  LSlice := JStr(LProv, 'slice_label', '');
  LSub := LStyle;
  if LSlice <> '' then LSub := LSub + ' · ' + LSlice;
  if FormatTrackBpmLabel(LProv, LXRayMatch) <> '' then
    LSub := LSub + ' · ' + FormatTrackBpmLabel(LProv, LXRayMatch);

  LArt := RenderWfcArt(LStyle + '|tag', LStyle, 'genre', LSum);
  if El('xray-song-art') <> nil then El('xray-song-art').innerHTML := LArt;
  if El('xray-song-title') <> nil then El('xray-song-title').textContent := LTitle;
  if El('xray-song-sub') <> nil then El('xray-song-sub').textContent := LSub;
  ApplyLearnerBadgeEl(El('xray-song-learner-badge'), LProv, LXRayMatch);

  LAudio := AudioEl('learn-result-audio');
  LPlaying := (LAudio <> nil) and (not LAudio.paused) and (not LAudio.ended) and
    (LAudio.src <> '') and (FResultJobId = LTarget);
  if El('btn-xray-play') <> nil then
    El('btn-xray-play').innerHTML := IfThen(LPlaying, SvgIcon('pause') + ' Pause', SvgIcon('play') + ' Play');
  if El('btn-vox-play') <> nil then
    El('btn-vox-play').innerHTML := IfThen(LPlaying, SvgIcon('pause'), SvgIcon('play'));
end;

procedure TStudioLearnWorkbench.OpenSongXRay(const AJobId: String);
var
  LTarget: String;
begin
  LTarget := AJobId;
  if LTarget = '' then LTarget := ActiveXRayTargetId;
  if LTarget = '' then
  begin
    ShowToast('Select a generated track on Stage first.', True);
    Exit;
  end;
  SetToolsOpen(False);
  GoMainTab('compose');
  FXRayJobId := LTarget;
  SwitchStageMode('xray');
  SwitchGraphMode('xray');
  SyncXRaySongHeader;
  if (FActiveXRay = nil) or (FActiveXRayJobId <> LTarget) then
    LoadJobXRay(LTarget)
  else
    DrawXRayViews;
  window.scrollTo(0, 0);
end;

procedure TStudioLearnWorkbench.OpenSongInpaint(const AJobId: String);
var
  LTarget: String;
  LTracks: TJSArray;
begin
  LTarget := AJobId;
  if LTarget = '' then LTarget := ActiveXRayTargetId;
  if LTarget = '' then
  begin
    LTracks := GetCompletedTracks;
    if LTracks.length > 0 then
      LTarget := JStr(TJSObject(LTracks[0]), 'job_id');
  end;
  if LTarget = '' then
  begin
    ShowToast('Generate or select a track on Stage first to open Guided Inpaint.', True);
    Exit;
  end;
  SetToolsOpen(False);
  GoMainTab('compose');
  FXRayJobId := LTarget;
  SwitchStageMode('xray');
  SwitchGraphMode('inpaint');
  SyncXRaySongHeader;
  if (FActiveXRay = nil) or (FActiveXRayJobId <> LTarget) then
    LoadJobXRay(LTarget);
  window.scrollTo(0, 0);
end;

procedure TStudioLearnWorkbench.HandleInpaintJobSubmitted(const AJobId: String);
begin
  if AJobId = '' then Exit;
  FActiveJobId := AJobId;
  FTrackedActiveIds[AJobId] := True;
  PollActiveJob;
end;

procedure TStudioLearnWorkbench.HandleInpaintSwitchJob(const AJobId: String);
begin
  if AJobId = '' then Exit;
  FXRayJobId := AJobId;
  SyncXRaySongHeader;
  LoadJobXRay(AJobId);
  if FInpaintStudio <> nil then
    FInpaintStudio.OpenJob(AJobId, True);
end;

procedure TStudioLearnWorkbench.HandleInpaintToast(const AMsg: String; const AIsError: Boolean);
begin
  ShowToast(AMsg, AIsError);
end;

procedure TStudioLearnWorkbench.HandleCollabOpenJob(const AJobId: String);
begin
  if Trim(AJobId) = '' then Exit;
  if Assigned(FTabSwitcher) then FTabSwitcher('compose');
  ShowJobResult(AJobId, False);
end;

procedure TStudioLearnWorkbench.SwitchGraphMode(const AMode: String);
var
  LNodes: TJSNodeList;
  I: Integer;
  LB, LP0, LP1, LP2: TJSElement;
  LAudio: TJSHTMLAudioElement;
begin
  FGraphMode := AMode;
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
  LP0 := El('graph-inpaint-panel');
  LP1 := El('graph-xray-panel');
  LP2 := El('graph-lattice-panel');
  if AMode = 'inpaint' then
  begin
    if LP1 <> nil then LP1.setAttribute('hidden', 'hidden');
    if LP2 <> nil then LP2.setAttribute('hidden', 'hidden');
    if LP0 <> nil then LP0.removeAttribute('hidden');
    LAudio := AudioEl('learn-result-audio');
    if (LAudio <> nil) and (not LAudio.paused) then
      LAudio.pause;
    if FInpaintStudio <> nil then
    begin
      FInpaintStudio.SetVisible(True);
      if (ActiveXRayTargetId <> '') and (FInpaintStudio.ActiveJobId <> ActiveXRayTargetId) then
        FInpaintStudio.OpenJob(ActiveXRayTargetId, False);
    end;
  end
  else if AMode = 'lattice' then
  begin
    if LP0 <> nil then LP0.setAttribute('hidden', 'hidden');
    if LP1 <> nil then LP1.setAttribute('hidden', 'hidden');
    if LP2 <> nil then LP2.removeAttribute('hidden');
    if FInpaintStudio <> nil then FInpaintStudio.SetVisible(False);
    SyncVoxelStageData(False);
    if FVoxelStage <> nil then
      FVoxelStage.Render;
  end
  else
  begin
    if LP0 <> nil then LP0.setAttribute('hidden', 'hidden');
    if LP2 <> nil then LP2.setAttribute('hidden', 'hidden');
    if LP1 <> nil then LP1.removeAttribute('hidden');
    if FInpaintStudio <> nil then FInpaintStudio.SetVisible(False);
  end;
end;

procedure TStudioLearnWorkbench.EnsureVoxelStage;
var
  LCanvas: TJSHTMLCanvasElement;
begin
  if FVoxelStage <> nil then Exit;
  LCanvas := CanvasEl('voxel-lattice-canvas');
  if LCanvas = nil then Exit;
  FVoxelStage := TStudioVoxelLattice3D.Create(LCanvas);
  FVoxelStage.OnSelect := @RenderVoxelPopover;
  FVoxelStage.OnHud := @HandleVoxelHud;
  FVoxelStage.OnSeek := @HandleVoxelSeek;
end;

procedure TStudioLearnWorkbench.SyncVoxelStratumPills;
var
  LG2Btn, LG3Btn, LG4Btn: TJSElement;
  LHasG2, LHasG3, LHasL1: Boolean;
begin
  LHasG2 := (FVoxelStage <> nil) and FVoxelStage.HasGraph2;
  LHasG3 := (FVoxelStage <> nil) and FVoxelStage.HasGraph3;
  LHasL1 := (FVoxelStage <> nil) and FVoxelStage.HasLayer1;

  LG2Btn := El('btn-vox-g2');
  if LG2Btn <> nil then
  begin
    if LHasG2 then
    begin
      LG2Btn.classList.remove('is-unavailable');
      LG2Btn.setAttribute('aria-disabled', 'false');
      LG2Btn.setAttribute('title', 'Toggle Graph 2 Arc, Texture, Feel & FX Floor');
      if FVoxelStage.Camera.ShowGraph2 then LG2Btn.classList.add('active')
      else LG2Btn.classList.remove('active');
    end
    else
    begin
      LG2Btn.classList.remove('active');
      LG2Btn.classList.add('is-unavailable');
      LG2Btn.setAttribute('aria-disabled', 'true');
      LG2Btn.setAttribute('title', 'Graph 2 (Arc, Texture, Tempo Feel & FX Space) is unavailable on this track');
    end;
  end;

  LG3Btn := El('btn-vox-g3');
  if LG3Btn <> nil then
  begin
    if LHasG3 then
    begin
      LG3Btn.classList.remove('is-unavailable');
      LG3Btn.setAttribute('aria-disabled', 'false');
      LG3Btn.setAttribute('title', 'Toggle Graph 3 Phrase Canopy');
      if FVoxelStage.Camera.ShowGraph3 then LG3Btn.classList.add('active')
      else LG3Btn.classList.remove('active');
    end
    else
    begin
      LG3Btn.classList.remove('active');
      LG3Btn.classList.add('is-unavailable');
      LG3Btn.setAttribute('aria-disabled', 'true');
      LG3Btn.setAttribute('title', 'Graph 3 (Phrase & Motif Canopy) is unavailable on this track');
    end;
  end;

  LG4Btn := El('btn-vox-g4');
  if LG4Btn <> nil then
  begin
    if LHasL1 then
    begin
      LG4Btn.classList.remove('is-unavailable');
      LG4Btn.setAttribute('aria-disabled', 'false');
      LG4Btn.setAttribute('title', 'Toggle Layer 0 Archetype & Layer 1 Macro Section Form');
      if FVoxelStage.ShowLayer1 then LG4Btn.classList.add('active')
      else LG4Btn.classList.remove('active');
    end
    else
    begin
      LG4Btn.classList.remove('active');
      LG4Btn.classList.add('is-unavailable');
      LG4Btn.setAttribute('aria-disabled', 'true');
      LG4Btn.setAttribute('title', 'Layer 0/1 Macro Form is unavailable on this track');
    end;
  end;
end;

procedure TStudioLearnWorkbench.SyncVoxelStageData(const AForceReload: Boolean);
var
  LJobId: String;
  LAudio: TJSHTMLAudioElement;
begin
  EnsureVoxelStage;
  if FVoxelStage = nil then Exit;
  LJobId := JStr(FActiveXRay, 'job_id', '');
  if AForceReload or (LJobId <> FVoxelLoadedJobId) then
  begin
    FVoxelLoadedJobId := LJobId;
    FVoxelStage.LoadFromXRay(FActiveXRay, FActiveScore,
      FMgBarArcPins, FMgBarTexPins, FMgBarFeelPins, FMgBarFxPins, FMgPhrasePins,
      FMgBarDrumPins, FMgBarGroovePins, FMgBarVoicPins);
    if El('voxel-popover') <> nil then El('voxel-popover').setAttribute('hidden', 'hidden');
    LAudio := AudioEl('learn-result-audio');
    if (LAudio <> nil) and (LAudio.currentTime > 0) then
      FVoxelStage.UpdatePlayback(LAudio.currentTime, (not LAudio.paused) and (not LAudio.ended));
  end
  else
    FVoxelStage.SyncPins(FActiveXRay, FMgBarArcPins, FMgBarTexPins, FMgBarFeelPins,
      FMgBarFxPins, FMgPhrasePins, FMgBarDrumPins, FMgBarGroovePins, FMgBarVoicPins);
  SyncVoxelStratumPills;
  if FVoxelStage.Selected.Kind <> vkNone then
    RenderVoxelPopover(FVoxelStage.Selected);
end;

procedure TStudioLearnWorkbench.RenderVoxelPopover(const ASel: TVoxelSelection);
var
  LPop, LWrap, LActs: TJSElement;
  LBtn: TJSHTMLButtonElement;
  LWRect: TJSDOMRect;
  LLeft, LTop, LPopW, LPopH: Double;
  LIdxCap, LPartCap: Integer;
  LSeekSec: Double;
  LKey, LArcPin, LTexPin, LFeelPin, LFxPin, LDrumPin, LGroovePin, LVoicPin, LPhrPin: String;

  function AddActionBtn(const ALabel, AClass: String; const AOnClick: TLearnEventProc): TJSHTMLButtonElement;
  begin
    Result := TJSHTMLButtonElement(document.createElement('button'));
    Result.setAttribute('type', 'button');
    Result.className := 'voxel-pop-btn' + IfThen(AClass <> '', ' ' + AClass, '');
    Result.textContent := ALabel;
    Listen(Result, 'click', AOnClick);
    LActs.appendChild(Result);
  end;

begin
  LPop := El('voxel-popover');
  LActs := El('voxel-pop-actions');
  if (LPop = nil) or (LActs = nil) then Exit;
  if ASel.Kind = vkNone then
  begin
    LPop.setAttribute('hidden', 'hidden');
    Exit;
  end;

  if El('voxel-pop-title') <> nil then El('voxel-pop-title').textContent := ASel.Title;
  if El('voxel-pop-sub') <> nil then El('voxel-pop-sub').textContent := ASel.Subtitle;
  if El('voxel-pop-detail') <> nil then El('voxel-pop-detail').textContent := ASel.Detail;
  LActs.innerHTML := '';

  LIdxCap := ASel.Index;
  LPartCap := ASel.PartIndex;
  LSeekSec := ASel.TimeSec;
  LKey := IntToStr(ASel.Index);

  case ASel.Kind of
    vkNone: ;
    vkProdBar:
    begin
      LArcPin := JStr(FMgBarArcPins, LKey, '');
      LTexPin := JStr(FMgBarTexPins, LKey, '');
      LFeelPin := JStr(FMgBarFeelPins, LKey, '');
      LFxPin := JStr(FMgBarFxPins, LKey, '');
      LDrumPin := JStr(FMgBarDrumPins, LKey, '');
      LGroovePin := JStr(FMgBarGroovePins, LKey, '');
      LVoicPin := JStr(FMgBarVoicPins, LKey, '');
      AddActionBtn(
        IfThen(LArcPin <> '', 'Arc: ' + StringReplace(LArcPin, 'arc_', '', []), 'Pin Arc'),
        IfThen(LArcPin <> '', 'is-pinned', ''),
        procedure(AE: TJSEvent) begin CycleBarArcPin(LIdxCap); end);
      AddActionBtn(
        IfThen(LTexPin <> '', 'Tex: ' + StringReplace(LTexPin, 'tex_', '', []), 'Pin Texture'),
        IfThen(LTexPin <> '', 'is-pinned', ''),
        procedure(AE: TJSEvent) begin CycleBarTexPin(LIdxCap); end);
      AddActionBtn(
        IfThen(LFeelPin <> '', 'Feel: ' + StringReplace(LFeelPin, 'feel_', '', []), 'Pin Feel'),
        IfThen(LFeelPin <> '', 'is-pinned', ''),
        procedure(AE: TJSEvent) begin CycleBarFeelPin(LIdxCap); end);
      AddActionBtn(
        IfThen(LFxPin <> '', 'FX: ' + StringReplace(LFxPin, 'fx_', '', []), 'Pin FX'),
        IfThen(LFxPin <> '', 'is-pinned', ''),
        procedure(AE: TJSEvent) begin CycleBarFxPin(LIdxCap); end);
      AddActionBtn(
        IfThen(LDrumPin <> '', 'Drum: ' + StringReplace(LDrumPin, 'drum_', '', []), 'Pin Drum'),
        IfThen(LDrumPin <> '', 'is-pinned', ''),
        procedure(AE: TJSEvent) begin CycleBarDrumPin(LIdxCap); end);
      AddActionBtn(
        IfThen(LGroovePin <> '', 'Pat: ' + StringReplace(LGroovePin, 'gp_', '', []), 'Pin Pattern'),
        IfThen(LGroovePin <> '', 'is-pinned', ''),
        procedure(AE: TJSEvent) begin CycleBarGroovePin(LIdxCap); end);
      AddActionBtn(
        IfThen(LVoicPin <> '', 'Voic: ' + StringReplace(LVoicPin, 'voic_', '', []), 'Pin Voicing'),
        IfThen(LVoicPin <> '', 'is-pinned', ''),
        procedure(AE: TJSEvent) begin CycleBarVoicPin(LIdxCap); end);
      AddActionBtn('Seek Bar', 'is-accent',
        procedure(AE: TJSEvent) begin HandleVoxelSeek(LSeekSec); end);
    end;
    vkPhrase:
    begin
      LPhrPin := JStr(FMgPhrasePins, LKey, '');
      AddActionBtn(
        IfThen(LPhrPin <> '', 'Role: ' + StringReplace(LPhrPin, 'phr_', '', []), 'Pin Phrase Role'),
        IfThen(LPhrPin <> '', 'is-pinned', ''),
        procedure(AE: TJSEvent) begin CyclePhraseRolePin(LIdxCap); end);
      AddActionBtn('Seek Phrase', 'is-accent',
        procedure(AE: TJSEvent) begin HandleVoxelSeek(LSeekSec); end);
    end;
    vkSection, vkArchetype:
    begin
      AddActionBtn('Seek Section', 'is-accent',
        procedure(AE: TJSEvent) begin HandleVoxelSeek(LSeekSec); end);
    end;
    vkNote, vkDrum:
    begin
      AddActionBtn('Seek Step', 'is-accent',
        procedure(AE: TJSEvent) begin HandleVoxelSeek(LSeekSec); end);
      if (LPartCap >= 0) and (LPartCap <= 5) then
        AddActionBtn(IfThen(FResultPart = LPartCap, 'Full Mix', 'Solo Stem'),
          IfThen(FResultPart = LPartCap, 'is-pinned', ''),
          procedure(AE: TJSEvent)
          begin
            if FResultPart = LPartCap then PlayResultPart(6, True)
            else PlayResultPart(LPartCap, True);
            RenderVoxelPopover(ASel);
          end);
    end;
  end;

  LPop.removeAttribute('hidden');
  LWrap := El('voxel-stage-wrap');
  if LWrap <> nil then
  begin
    LWRect := LWrap.getBoundingClientRect;
    LPopW := Min(272.0, Max(180.0, LWRect.width - 24.0));
    LPopH := 174.0;
    LLeft := ASel.ScreenX - LPopW * 0.5;
    LTop := ASel.ScreenY - LPopH - 14.0;
    if LTop < 56.0 then LTop := ASel.ScreenY + 18.0;
    if LLeft < 10.0 then LLeft := 10.0;
    if LLeft + LPopW > LWRect.width - 10.0 then LLeft := Max(10.0, LWRect.width - LPopW - 10.0);
    if LTop + LPopH > LWRect.height - 76.0 then LTop := Max(56.0, LWRect.height - LPopH - 76.0);
    TJSHTMLElement(LPop).style.setProperty('left', IntToStr(Round(LLeft)) + 'px');
    TJSHTMLElement(LPop).style.setProperty('top', IntToStr(Round(LTop)) + 'px');
  end;
end;

procedure TStudioLearnWorkbench.HandleVoxelHud(const AHud: TVoxelHudSnapshot);
var
  LModeBtn, LFollowBtn, LLiveBadge: TJSElement;
  LScrub: TJSHTMLInputElement;
  LFrac: Double;
  LDelta: Integer;
  LDeltaTxt, LLiveTxt, LFeelColor: String;
begin
  SyncVoxelStratumPills;
  LLiveBadge := El('voxel-live-badge');
  if LLiveBadge <> nil then
  begin
    LDelta := AHud.BarBpm - AHud.BaseBpm;
    if AHud.HasGraph2 and (LDelta > 0) then
      LDeltaTxt := ' (+' + IntToStr(LDelta) + ')'
    else if AHud.HasGraph2 and (LDelta < 0) then
      LDeltaTxt := ' (' + IntToStr(LDelta) + ')'
    else
      LDeltaTxt := '';
    LLiveTxt := 'Bar ' + IntToStr(AHud.BarIndex + 1) + '/' + IntToStr(Max(1, AHud.BarCount)) +
      IfThen(AHud.HasLayer1 and (AHud.SectionLabel <> ''), ' · ' + AHud.SectionLabel, '') +
      ' · ' + IntToStr(AHud.BarBpm) + ' BPM' + LDeltaTxt + ' · ' + AHud.FeelLabel +
      IfThen(AHud.HasGraph2 and (AHud.FxLabel <> ''), ' · ' + AHud.FxLabel, '');
    LFeelColor := IfThen(AHud.FeelColor <> '', AHud.FeelColor, '#64748b');
    LLiveBadge.innerHTML :=
      '<span class="voxel-feel-dot" style="background:' + EscapeHtml(LFeelColor) +
      ';box-shadow:0 0 6px ' + EscapeHtml(LFeelColor) + '"></span>' +
      '<span>' + EscapeHtml(LLiveTxt) + '</span>';
    TJSHTMLElement(LLiveBadge).style.setProperty('border-color', LFeelColor);
    if AHud.HasGraph2 then
    begin
      LLiveBadge.classList.remove('is-fixed');
      TJSHTMLElement(LLiveBadge).style.setProperty('color', '#f1f5f9');
    end
    else
    begin
      LLiveBadge.classList.add('is-fixed');
      TJSHTMLElement(LLiveBadge).style.setProperty('color', '#94a3b8');
    end;
  end;
  if El('voxel-step-readout') <> nil then
    El('voxel-step-readout').textContent :=
      'Step ' + IntToStr(AHud.CellIndex + 1) + '/' + IntToStr(Max(1, AHud.TotalCells)) +
      ' · ' + FormatClock(AHud.TimeSec);
  LScrub := InputEl('voxel-scrub');
  if (LScrub <> nil) and (not FVoxelScrubbing) then
  begin
    if AHud.TotalCells > 1 then
      LFrac := Max(0.0, Min(1.0, AHud.CellIndex / Double(AHud.TotalCells - 1)))
    else
      LFrac := 0.0;
    LScrub.value := IntToStr(Round(LFrac * 1000.0));
  end;
  LModeBtn := El('btn-vox-mode');
  if LModeBtn <> nil then
  begin
    if AHud.DragMode = vdmOrbit then
    begin
      LModeBtn.textContent := 'Orbit';
      LModeBtn.classList.add('active');
    end
    else
    begin
      LModeBtn.textContent := 'Drag';
      LModeBtn.classList.add('active');
    end;
  end;
  LFollowBtn := El('btn-vox-follow');
  if LFollowBtn <> nil then
  begin
    if AHud.FollowPlayhead then LFollowBtn.classList.add('active')
    else LFollowBtn.classList.remove('active');
  end;
end;

procedure TStudioLearnWorkbench.HandleVoxelSeek(const ATimeSec: Double);
var
  LAudio: TJSHTMLAudioElement;
  LTarget: String;
begin
  LAudio := AudioEl('learn-result-audio');
  if LAudio = nil then Exit;
  LTarget := ActiveXRayTargetId;
  if (LTarget <> '') and (LTarget <> FResultJobId) then
  begin
    FPendingSeekSec := Max(0.0, ATimeSec);
    ShowJobResult(LTarget, False, False);
    if FVoxelStage <> nil then
      FVoxelStage.UpdatePlayback(ATimeSec, False);
    Exit;
  end;
  if (FResultJobId <> '') and (LAudio.src = '') then
  begin
    FPendingSeekSec := Max(0.0, ATimeSec);
    PlayResultPart(FResultPart, False);
    Exit;
  end;
  if MediaDurationOk(LAudio.duration) then
  begin
    try
      LAudio.currentTime := Max(0.0, Min(LAudio.duration, ATimeSec));
    except
    end;
    if El('np-time-cur') <> nil then El('np-time-cur').textContent := FormatClock(LAudio.currentTime);
    if InputEl('np-seek') <> nil then
      InputEl('np-seek').value := IntToStr(Round(Max(0.0, Min(1.0, LAudio.currentTime / LAudio.duration)) * 1000.0));
  end;
  if FVoxelStage <> nil then
    FVoxelStage.UpdatePlayback(ATimeSec, (not LAudio.paused) and (not LAudio.ended));
end;

procedure TStudioLearnWorkbench.SeekAudioToBar(const ABarIdx, ATotalBars: Integer);
var
  LTarget: String;
  LJob: TJSObject;
  LDurSec, LTargetSec: Double;
  LAudio: TJSHTMLAudioElement;
begin
  if ATotalBars <= 0 then Exit;
  LTarget := ActiveXRayTargetId;
  if LTarget = '' then Exit;
  LJob := FindJobById(LTarget);
  LDurSec := TrackDurationSeconds(LJob);
  LAudio := AudioEl('learn-result-audio');
  if (LTarget = FResultJobId) and (LAudio <> nil) and MediaDurationOk(LAudio.duration) then
    LDurSec := LAudio.duration;
  if LDurSec <= 0.1 then LDurSec := 32.0;
  LTargetSec := Max(0.0, Min(LDurSec - 0.1, (Double(ABarIdx) / Double(ATotalBars)) * LDurSec));
  if LTarget <> FResultJobId then
  begin
    FPendingSeekSec := LTargetSec;
    ShowJobResult(LTarget, False, True);
  end
  else
  begin
    if (LAudio <> nil) and (LAudio.src = '') then
    begin
      FPendingSeekSec := LTargetSec;
      PlayResultPart(FResultPart, True);
    end
    else
      HandleVoxelSeek(LTargetSec);
  end;
  ShowToast('Jumped audio to Bar ' + IntToStr(ABarIdx + 1) + ' (' + FormatClock(LTargetSec) + ').');
end;

procedure TStudioLearnWorkbench.SwitchSynthSub(const ASub: String);
const
  CSubs: array[0..3] of String = ('bulk', 'styles', 'rack', 'reviews');
var
  LNodes: TJSNodeList;
  I: Integer;
  LB, LP: TJSElement;
  LTarget: String;
begin
  if (ASub = 'styles') or (ASub = 'rack') or (ASub = 'reviews') then
    LTarget := ASub
  else
    LTarget := 'bulk';
  LNodes := document.querySelectorAll('[data-synth-sub]');
  for I := 0 to LNodes.length - 1 do
  begin
    LB := TJSElement(LNodes.item(I));
    if LB.getAttribute('data-synth-sub') = LTarget then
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
    if CSubs[I] = LTarget then
      LP.removeAttribute('hidden')
    else
      LP.setAttribute('hidden', 'hidden');
  end;
  if LTarget = 'bulk' then
  begin
    DrawBulkSourcePicker;
    DrawBulkBasket;
  end;
end;

function TStudioLearnWorkbench.ApiFetch(const AUrl, AMethod, ABody: String): TJSResponse; async;
var
  LInit, LHdr, LSessInit, LSessData: TJSObject;
  LSessResp: TJSResponse;
begin
  LHdr := TJSObject.new;
  LHdr['X-Pythian-Token'] := FToken;
  if AMethod = 'POST' then
    LHdr['Content-Type'] := 'application/json; charset=utf-8';
  LInit := TJSObject.new;
  LInit['method'] := AMethod;
  LInit['headers'] := LHdr;
  LInit['credentials'] := 'same-origin';
  LInit['cache'] := 'no-store';
  if ABody <> '' then
    LInit['body'] := ABody;
  Result := await(TJSResponse, TLearnWindow(window).fetch(AUrl, LInit));
  { Auto-recover once from a rotated server session token (HTTP 403) so open
    mobile tabs survive service restarts without requiring a manual reload. }
  if (Result <> nil) and (Result.status = 403) and (AUrl <> '/api/session') then
  begin
    try
      LSessInit := TJSObject.new;
      LSessInit['credentials'] := 'same-origin';
      LSessInit['cache'] := 'no-store';
      LSessResp := await(TJSResponse, TLearnWindow(window).fetch('/api/session', LSessInit));
      if (LSessResp <> nil) and LSessResp.ok then
      begin
        LSessData := TJSObject(await(JSValue, LSessResp.json));
        if isString(LSessData['token']) and (String(LSessData['token']) <> '') then
        begin
          FToken := String(LSessData['token']);
          LHdr['X-Pythian-Token'] := FToken;
          Result := await(TJSResponse, TLearnWindow(window).fetch(AUrl, LInit));
        end;
      end;
    except
    end;
  end;
end;

procedure TStudioLearnWorkbench.LoadAudioViaFetch(const AIsResult: Boolean;
  const AUrl, ALabel: String; const AAutoPlay: Boolean);
var
  LAudio: TJSHTMLAudioElement;
  LSeq: Integer;
  LPlayPromise: TJSPromise;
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

  { Stream directly via <audio src> using the server's HttpOnly media session
    cookie + HTTP 206 Partial Content Range requests. Eliminates full-file Blob
    downloads so 20-minute selections and 2-hour tracks start instantaneously
    and scrub with O(1) browser memory! }
  if AIsResult then
  begin
    if FResultBlobUrl <> '' then
    begin
      TLearnURL.revokeObjectURL(FResultBlobUrl);
      FResultBlobUrl := '';
    end;
    ClearErrorBanner;
  end
  else
  begin
    if FSlicerBlobUrl <> '' then
    begin
      TLearnURL.revokeObjectURL(FSlicerBlobUrl);
      FSlicerBlobUrl := '';
    end;
    SetSlicerNotice('', False);
    FSlicerAuditionLabel := ALabel;
    FSlicerAuditionSelKey := SlicerSelectionKey;
    FSlicerStopped := False;
    FSlicerLoadError := False;
    if El('slicer-playhead') <> nil then
      El('slicer-playhead').setAttribute('hidden', 'hidden');
  end;

  LAudio.preload := 'metadata';
  LAudio.src := AUrl;
  LAudio.load;
  { Never leak Samples audition text into Stage Tools' #learn-status,
    nor overwrite the live job progress strip while a job is running. }
  if AIsResult and (FActiveJobId = '') then
    SetLearnStatus(ALabel, False, False);
  if AAutoPlay then
  begin
    if AIsResult then PauseSlicerAuditionIfPlaying
    else PauseStagePlaybackIfPlaying;
    LPlayPromise := TLearnAudio(LAudio).play;
    // Reflect the connecting/buffering state immediately while the stream opens
    if AIsResult then SyncPlayingUI
    else SyncSlicerAuditionUI;
    try
      await(JSValue, LPlayPromise);
    except
    end;
  end
  else if not AIsResult then
    SyncSlicerAuditionUI;
  if (AIsResult and (LSeq <> FResultAudioSeq)) or ((not AIsResult) and (LSeq <> FSlicerAudioSeq)) then Exit;
  if AIsResult then SyncPlayingUI
  else SyncSlicerAuditionUI;
end;

procedure TStudioLearnWorkbench.PrimeNowPlayingMetadata(const AJobId: String);
var
  LSel: TJSHTMLSelectElement;
  LDock: TJSElement;
begin
  if AJobId = '' then Exit;
  FResultJobId := AJobId;
  if FStageMode <> 'xray' then
    FXRayJobId := AJobId;
  FActiveCompare := 'after';
  FActiveXRay := nil;
  FActiveXRayJobId := '';
  FActiveScore := nil;
  FResultAudioJobId := '';
  FResultAudioSlot := '';
  FTrackMasters := nil;
  FTrackMastersJobId := '';
  FActiveMasterId := JStr(TrackProv(FindJobById(AJobId)), 'default_master_id', '');
  FSelectedMasterId := FActiveMasterId;
  SyncMasterLoudnessGain;
  if El('stage-learned-empty') <> nil then El('stage-learned-empty').setAttribute('hidden', 'hidden');
  if El('learn-result-box') <> nil then El('learn-result-box').removeAttribute('hidden');
  if El('learn-result-id') <> nil then El('learn-result-id').textContent := AJobId;
  LDock := El('now-playing-dock');
  if LDock <> nil then LDock.removeAttribute('hidden');
  if document.body <> nil then document.body.classList.add('has-now-playing');
  LSel := SelectEl('stage-job-select');
  if LSel <> nil then LSel.value := AJobId;
  ResetNowPlayingClock;
  SyncNowPlayingHeader;
  DrawToolAlbumChecks;
  SyncPlayingUI;
end;

procedure TStudioLearnWorkbench.ResetNowPlayingClock;
var
  LDur: Double;
begin
  { Show the known track length from job metadata before any audio is fetched,
    so the dock reads e.g. 00:00 / 00:33 instead of a meaningless 00:00 / 00:00. }
  LDur := TrackDurationSeconds(FindJobById(FResultJobId));
  FPendingSeekFrac := -1;
  FPendingSeekSec := -1;
  if El('np-time-cur') <> nil then El('np-time-cur').textContent := '00:00';
  if El('np-time-dur') <> nil then
    El('np-time-dur').textContent := IfThen(LDur > 0, FormatClock(LDur), '--:--');
  if InputEl('np-seek') <> nil then InputEl('np-seek').value := '0';
  SyncToolsHealthDot;
end;

procedure TStudioLearnWorkbench.SyncToolsHealthDot;
var
  LDot: TJSElement;
  LH, LV: String;
  LExt, LGraph: TJSObject;
begin
  LDot := El('np-tools-dot');
  if LDot = nil then Exit;
  { Neutral until this exact track's X-Ray has actually been inspected/loaded:
    never flag an uninspected track, nor carry another job's health over. }
  if (FActiveXRay = nil) or (FResultJobId = '') or (FActiveXRayJobId <> FResultJobId) then
  begin
    LDot.setAttribute('hidden', 'hidden');
    LDot.classList.remove('is-err');
    Exit;
  end;
  LH := 'ok';
  if isObject(FActiveXRay['extraction']) then
  begin
    LExt := TJSObject(FActiveXRay['extraction']);
    LV := JStr(LExt, 'health', 'ok');
    if (LV = 'error') or (LV = 'err') then LH := 'err'
    else if (LV = 'warn') or (LV = 'sparse') then LH := 'warn';
  end;
  if isObject(FActiveXRay['wfc_graph']) then
  begin
    LGraph := TJSObject(FActiveXRay['wfc_graph']);
    LV := JStr(LGraph, 'health', 'ok');
    if (LV = 'error') or (LV = 'err') then LH := 'err'
    else if (LH = 'ok') and ((LV = 'warn') or (LV = 'single') or (LV = 'sparse')) then LH := 'warn';
  end;
  if LH = 'ok' then
  begin
    LDot.setAttribute('hidden', 'hidden');
    LDot.classList.remove('is-err');
  end
  else
  begin
    LDot.removeAttribute('hidden');
    if LH = 'err' then
    begin
      LDot.classList.add('is-err');
      LDot.setAttribute('title', 'X-Ray found a graph error on this track — open Tools › X-Ray to inspect');
    end
    else
    begin
      LDot.classList.remove('is-err');
      LDot.setAttribute('title', 'X-Ray notice: sparse or single-token graph — open Tools › X-Ray for details');
    end;
  end;
end;

procedure TStudioLearnWorkbench.StreamLiveRunningJob(const AJobId: String;
  const ARenderedSec: Double; const AChapter: Integer);
var
  LDock: TJSElement;
  LUrl, LLabel: String;
begin
  if (not FOnline) or (AJobId = '') then Exit;
  FResultJobId := AJobId;
  FResultPart := 6;
  FActiveCompare := 'after';
  LDock := El('now-playing-dock');
  if LDock <> nil then LDock.removeAttribute('hidden');
  if document.body <> nil then document.body.classList.add('has-now-playing');
  ResetNowPlayingClock;
  SyncNowPlayingHeader;
  LUrl := '/api/studio/instrumental-audio?job=' + encodeURIComponent(AJobId) +
    '&part=6&live=' + IntToStr(Round(TJSDate.now));
  LLabel := 'Streaming Live (Ch ' + IntToStr(AChapter + 1) + ' · ' + FormatClock(ARenderedSec) + ' buffered) · ' + AJobId;
  LoadAudioViaFetch(True, LUrl, LLabel, True);
  ShowToast('Streaming live generation (' + FormatClock(ARenderedSec) + ' buffered, Ch ' + IntToStr(AChapter + 1) + ')');
end;

function TStudioLearnWorkbench.ReadDurationSeconds(const ASelectId, ACustomId: String;
  const ADefaultSec: Integer): Integer;
var
  LSel: TJSHTMLSelectElement;
  LIn: TJSHTMLInputElement;
  LRaw, S: String;
  LParts: TJSStringDynArray;
  LVal: Double;
begin
  Result := ADefaultSec;
  LSel := SelectEl(ASelectId);
  if LSel = nil then Exit;
  LRaw := LowerCase(Trim(LSel.value));
  if LRaw <> 'custom' then
  begin
    Result := Max(2, Min(86400, StrToIntDef(LRaw, ADefaultSec)));
    Exit;
  end;
  LIn := InputEl(ACustomId);
  if LIn = nil then Exit;
  S := LowerCase(Trim(LIn.value));
  if S = '' then Exit;
  if Pos(':', S) > 0 then
  begin
    LParts := TJSString(S).split(':');
    if Length(LParts) = 3 then
      Result := StrToIntDef(Trim(LParts[0]), 0) * 3600 +
        StrToIntDef(Trim(LParts[1]), 0) * 60 +
        StrToIntDef(Trim(LParts[2]), 0)
    else if Length(LParts) = 2 then
      Result := StrToIntDef(Trim(LParts[0]), 0) * 60 +
        StrToIntDef(Trim(LParts[1]), 0);
  end
  else if Copy(S, Length(S), 1) = 'h' then
  begin
    LVal := StrToFloatDef(Trim(Copy(S, 1, Length(S) - 1)), 0);
    Result := Round(LVal * 3600.0);
  end
  else if Copy(S, Length(S), 1) = 'm' then
  begin
    LVal := StrToFloatDef(Trim(Copy(S, 1, Length(S) - 1)), 0);
    Result := Round(LVal * 60.0);
  end
  else if Copy(S, Length(S), 1) = 's' then
    Result := StrToIntDef(Trim(Copy(S, 1, Length(S) - 1)), ADefaultSec)
  else
    Result := StrToIntDef(S, ADefaultSec);
  Result := Max(2, Min(86400, Result));
end;

procedure TStudioLearnWorkbench.SetReconnectHandler(const AHandler: TLearnNotify);
begin
  FOnReconnect := AHandler;
end;

procedure TStudioLearnWorkbench.SetInstrumentPicker(const APicker: TLearnInstPicker);
begin
  FOnPickInstrument := APicker;
end;

procedure TStudioLearnWorkbench.ReportConnectionError(const AMessage: String);
var
  LHost, LWrap, LMsg: TJSElement;
  LBtn: TJSHTMLButtonElement;
begin
  LHost := El('samples-tree-list');
  if LHost = nil then Exit;
  LHost.innerHTML := '';
  LWrap := document.createElement('div');
  LWrap.className := 'empty-card';
  LMsg := document.createElement('p');
  LMsg.className := 'muted';
  LMsg.textContent := AMessage;
  LWrap.appendChild(LMsg);
  LBtn := TJSHTMLButtonElement(document.createElement('button'));
  LBtn.setAttribute('type', 'button');
  LBtn.className := 'btn btn-accent';
  LBtn.textContent := 'Retry Connection';
  Listen(LBtn, 'click', procedure(AE: TJSEvent)
  begin
    LHost.innerHTML := '<p class="muted">Connecting to Pythian server…</p>';
    if Assigned(FOnReconnect) then
      FOnReconnect()
    else if FOnline then
      RefreshAll
    else
      window.location.reload(False);
  end);
  LWrap.appendChild(LBtn);
  LHost.appendChild(LWrap);
end;

procedure TStudioLearnWorkbench.SetConnection(const AOnline: Boolean; const AToken: String);
var
  LHost: TJSElement;
begin
  FOnline := AOnline;
  FToken := AToken;
  if FOnline then
    RefreshAll
  else
  begin
    LHost := El('samples-tree-list');
    if (LHost <> nil) and (Pos('Loading discovered recordings', LHost.textContent) > 0) then
      ReportConnectionError('Could not connect to the Pythian Studio server on ' + window.location.host + '.');
    SwitchStageMode('sandbox');
  end;
end;

procedure TStudioLearnWorkbench.LoadLibraryMetaAsync;
var
  LResp: TJSResponse;
  LData, LCand: TJSObject;
  LAvail: TJSArray;
  LOldId: String;
  I: Integer;
  LMatched: Boolean;
begin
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
      LAvail := AvailableEntries;
      { Keep initial Studio load metadata-only & instant: never scan multi-hour
        WAV waveforms until the user opens a track in the Clip Slicer! If a track
        is already open during a refresh, keep it bound smoothly. }
      if FSlicerEntry <> nil then
      begin
        LOldId := JStr(FSlicerEntry, 'entry_id');
        LMatched := False;
        for I := 0 to LAvail.length - 1 do
        begin
          LCand := TJSObject(LAvail[I]);
          if JStr(LCand, 'entry_id') = LOldId then
          begin
            FSlicerEntry := LCand;
            LMatched := True;
            Break;
          end;
        end;
        if not LMatched then
          CloseSlicer;
      end;
      TJSObject(window)['__pythianLibraryReady'] := True;
      DrawSamplesTree;
      DrawBulkSourcePicker;
      DrawBulkBasket;
    end
    else
      ReportConnectionError('Could not load source library (HTTP ' + IntToStr(LResp.status) + '). Tap Retry to reconnect.');
  except
    on E: Exception do
      ReportConnectionError('Could not load source library (' + E.Message + '). Check Wi-Fi and tap Retry.');
  end;
end;

procedure TStudioLearnWorkbench.LoadClipsMetaAsync;
var
  LResp: TJSResponse;
  LData: TJSObject;
begin
  try
    LResp := await(TJSResponse, ApiFetch('/api/studio/saved-clips', 'GET', ''));
    if LResp.ok then
    begin
      LData := TJSObject(await(JSValue, LResp.json));
      if isArray(LData['clips']) then
        FSavedClips := TJSArray(LData['clips'])
      else
        FSavedClips := TJSArray.new;
      DrawSamplesTree;
      DrawBulkSourcePicker;
      DrawBulkBasket;
    end;
  except
  end;
end;

procedure TStudioLearnWorkbench.LoadStylesMetaAsync;
var
  LResp: TJSResponse;
  LData: TJSObject;
begin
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
end;

procedure TStudioLearnWorkbench.LoadJobsMetaAsync;
var
  LResp: TJSResponse;
  LData, LRow: TJSObject;
  LLatestId, LRowStatus: String;
  I: Integer;
begin
  try
    LResp := await(TJSResponse, ApiFetch('/api/studio/jobs', 'GET', ''));
    if LResp.ok then
    begin
      LData := TJSObject(await(JSValue, LResp.json));
      if isArray(LData['jobs']) then
        FJobs := TJSArray(LData['jobs'])
      else
        FJobs := TJSArray.new;
      if Trunc(JNum(LData, 'worker_slots', 0)) > 0 then
        FWorkerSlots := Trunc(JNum(LData, 'worker_slots', 2));
      { Keep jobs chronological (oldest -> newest) so every newest-first view
        (Worker Job History, Stage) shows recent music-* and failed jobs on top,
        regardless of server listing order. }
      FJobs.sort(function(a, b: JSValue): NativeInt
        var
          LMa, LMb: Double;
        begin
          LMa := TrackCreatedMs(TJSObject(a));
          LMb := TrackCreatedMs(TJSObject(b));
          if LMa < LMb then Result := -1
          else if LMa > LMb then Result := 1
          else Result := CompareText(JStr(TJSObject(a), 'job_id'), JStr(TJSObject(b), 'job_id'));
        end);
      if (FResultJobId <> '') and (FindJobById(FResultJobId) = nil) then
      begin
        FResultJobId := '';
        FActiveXRay := nil;
        FActiveScore := nil;
      end;
      DrawJobsList;

      { Re-attach cleanly to ALL in-flight native worker jobs (running + queued)
        after page refresh, reopened mobile browser, or another device joining
        the same LAN Studio. }
      for I := 0 to FJobs.length - 1 do
      begin
        LRow := TJSObject(FJobs[I]);
        LRowStatus := JStr(LRow, 'status');
        if (LRowStatus = 'running') or (LRowStatus = 'queued') then
        begin
          if JStr(LRow, 'job_id') <> '' then
          begin
            FTrackedActiveIds[JStr(LRow, 'job_id')] := True;
            if FActiveJobId = '' then
              FActiveJobId := JStr(LRow, 'job_id');
          end;
        end;
      end;
      if (FActiveJobId <> '') or (Length(TJSObject.keys(FTrackedActiveIds)) > 0) then
      begin
        if El('global-job-bar') <> nil then
          El('global-job-bar').removeAttribute('hidden');
        PollActiveJob;
      end;

      { Metadata-only boot: prime Now Playing dock title/art from listing metadata
        without downloading audio WAV blobs or X-Ray graphs until clicked! }
      if FResultJobId = '' then
      begin
        LLatestId := '';
        if GetCompletedTracks.length > 0 then
          LLatestId := JStr(TJSObject(GetCompletedTracks[0]), 'job_id');
        if LLatestId <> '' then
          PrimeNowPlayingMetadata(LLatestId);
      end
      else
        SyncXRaySongHeader;
      if (FReviews <> nil) and (FReviews.length > 0) then
        DrawReviewsList;
    end;
  except
  end;
end;

procedure TStudioLearnWorkbench.LoadReviewsMetaAsync;
var
  LResp: TJSResponse;
  LData: TJSObject;
begin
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

procedure TStudioLearnWorkbench.RefreshAll;
begin
  if not FOnline then Exit;
  { Fire all lightweight metadata listings in parallel for instant startup! }
  LoadLibraryMetaAsync;
  LoadClipsMetaAsync;
  LoadStylesMetaAsync;
  LoadAlbums;
  LoadJobsMetaAsync;
  LoadReviewsMetaAsync;
  if FCollabPanel <> nil then
    FCollabPanel.RefreshStatusBadge;
end;

{ ===== UNIFIED SAFE CONFIRMATION MODAL ===== }

procedure TStudioLearnWorkbench.ShowConfirmModal(const ATitle, AMessage, AOkLabel: String;
  const AOnOk: TConfirmCallback; const AAltLabel: String; const AOnAlt: TConfirmCallback);
var
  LModal, LAltBtn: TJSElement;
begin
  LModal := El('confirm-modal');
  if LModal = nil then Exit;
  FConfirmOnOk := AOnOk;
  FConfirmOnAlt := AOnAlt;
  if El('confirm-modal-title') <> nil then El('confirm-modal-title').textContent := ATitle;
  if El('confirm-modal-message') <> nil then El('confirm-modal-message').textContent := AMessage;
  if El('confirm-ok-text') <> nil then El('confirm-ok-text').textContent := AOkLabel;
  LAltBtn := El('btn-confirm-alt');
  if LAltBtn <> nil then
  begin
    if (Trim(AAltLabel) <> '') and Assigned(AOnAlt) then
    begin
      LAltBtn.textContent := AAltLabel;
      LAltBtn.removeAttribute('hidden');
    end
    else
      LAltBtn.setAttribute('hidden', 'hidden');
  end;
  LModal.removeAttribute('hidden');
  ActivateModalFocus(LModal, El('btn-confirm-cancel'));
end;

procedure TStudioLearnWorkbench.CloseConfirmModal;
begin
  FConfirmOnOk := nil;
  FConfirmOnAlt := nil;
  if El('confirm-modal') <> nil then
    El('confirm-modal').setAttribute('hidden', 'hidden');
  RestoreModalFocus;
end;

{ ===== DEVICE AUDIO UPLOADER WITH METADATA ===== }

procedure TStudioLearnWorkbench.PopulateUploadCollections;
var
  LSel: TJSHTMLSelectElement;
  LOpt: TJSHTMLOptionElement;
  LSeen: TJSObject;
  LAvail: TJSArray;
  I: Integer;
  LCol: String;
begin
  LSel := SelectEl('upload-collection-select');
  if LSel = nil then Exit;
  LSel.innerHTML := '';
  LSeen := TJSObject.new;
  LAvail := AvailableEntries;
  for I := 0 to LAvail.length - 1 do
  begin
    LCol := Trim(JStr(TJSObject(LAvail[I]), 'collection_name', ''));
    if (LCol = '') or isBoolean(LSeen[LowerCase(LCol)]) then Continue;
    LSeen[LowerCase(LCol)] := True;
    LOpt := TJSHTMLOptionElement(document.createElement('option'));
    LOpt.value := LCol;
    LOpt.textContent := LCol;
    LSel.appendChild(LOpt);
  end;
  LOpt := TJSHTMLOptionElement(document.createElement('option'));
  LOpt.value := '__new__';
  LOpt.textContent := '+ Create new collection…';
  LSel.appendChild(LOpt);
  if LSel.options.length > 1 then
    LSel.selectedIndex := 0
  else
    LSel.value := '__new__';
  if El('upload-collection-new-wrap') <> nil then
  begin
    if LSel.value = '__new__' then
      El('upload-collection-new-wrap').removeAttribute('hidden')
    else
      El('upload-collection-new-wrap').setAttribute('hidden', 'hidden');
  end;
end;

procedure TStudioLearnWorkbench.OpenUploadModal;
var
  LModal: TJSElement;
  LFileInp: TUploadFileInput;
begin
  LModal := El('upload-modal');
  if LModal = nil then Exit;
  FUploadFile := nil;
  FUploading := False;
  LFileInp := TUploadFileInput(document.getElementById('upload-file-input'));
  if LFileInp <> nil then LFileInp.value := '';
  if El('upload-file-name') <> nil then
    El('upload-file-name').textContent := 'Tap to choose an audio file from your device';
  if El('upload-file-meta') <> nil then
    El('upload-file-meta').textContent := 'WAV uploaded directly; MP3 / M4A / OGG / FLAC auto-converted to 16-bit WAV in-browser (up to 64 MiB)';
  if InputEl('upload-title') <> nil then InputEl('upload-title').value := '';
  if InputEl('upload-artist') <> nil then InputEl('upload-artist').value := '';
  if InputEl('upload-collection-new') <> nil then InputEl('upload-collection-new').value := '';
  if InputEl('upload-tags') <> nil then InputEl('upload-tags').value := '';
  if InputEl('upload-license-custom') <> nil then InputEl('upload-license-custom').value := '';
  if InputEl('upload-notes') <> nil then InputEl('upload-notes').value := '';
  if SelectEl('upload-license-preset') <> nil then SelectEl('upload-license-preset').selectedIndex := 0;
  if El('upload-license-custom-wrap') <> nil then El('upload-license-custom-wrap').setAttribute('hidden', 'hidden');
  if El('upload-status-box') <> nil then El('upload-status-box').setAttribute('hidden', 'hidden');
  PopulateUploadCollections;
  ValidateUploadForm;
  LModal.removeAttribute('hidden');
  ActivateModalFocus(LModal, El('upload-dropzone'));
end;

procedure TStudioLearnWorkbench.CloseUploadModal;
begin
  if FUploading then Exit;
  if El('upload-modal') <> nil then
    El('upload-modal').setAttribute('hidden', 'hidden');
  RestoreModalFocus;
end;

procedure TStudioLearnWorkbench.ValidateUploadForm;
var
  LTitle, LCol, LLic: String;
  LOk: Boolean;
  LBtn: TJSHTMLButtonElement;
begin
  LTitle := '';
  if InputEl('upload-title') <> nil then LTitle := Trim(InputEl('upload-title').value);
  LCol := '';
  if SelectEl('upload-collection-select') <> nil then
  begin
    LCol := Trim(SelectEl('upload-collection-select').value);
    if LCol = '__new__' then
    begin
      if El('upload-collection-new-wrap') <> nil then El('upload-collection-new-wrap').removeAttribute('hidden');
      if InputEl('upload-collection-new') <> nil then LCol := Trim(InputEl('upload-collection-new').value);
    end
    else if El('upload-collection-new-wrap') <> nil then
      El('upload-collection-new-wrap').setAttribute('hidden', 'hidden');
  end;
  LLic := '';
  if SelectEl('upload-license-preset') <> nil then
  begin
    LLic := Trim(SelectEl('upload-license-preset').value);
    if LLic = '__custom__' then
    begin
      if El('upload-license-custom-wrap') <> nil then El('upload-license-custom-wrap').removeAttribute('hidden');
      if InputEl('upload-license-custom') <> nil then LLic := Trim(InputEl('upload-license-custom').value);
    end
    else if El('upload-license-custom-wrap') <> nil then
      El('upload-license-custom-wrap').setAttribute('hidden', 'hidden');
  end;
  LOk := (not FUploading) and (FUploadFile <> nil) and (not isNull(FUploadFile)) and
    (not isUndefined(FUploadFile)) and (LTitle <> '') and (LCol <> '') and (LLic <> '');
  LBtn := TJSHTMLButtonElement(El('btn-upload-submit'));
  if LBtn <> nil then LBtn.disabled := not LOk;
end;

procedure TStudioLearnWorkbench.SetUploadProgress(const APct: Integer; const AText: String);
var
  LBox, LFill, LTxt: TJSElement;
begin
  LBox := El('upload-status-box');
  LFill := El('upload-progress-fill');
  LTxt := El('upload-status-text');
  if LBox <> nil then LBox.removeAttribute('hidden');
  if LFill <> nil then
    TJSHTMLElement(LFill).style.setProperty('width', IntToStr(Max(0, Min(100, APct))) + '%');
  if LTxt <> nil then LTxt.textContent := AText;
end;

procedure TStudioLearnWorkbench.UploadSelectedAudio;
const
  CMaxUploadBytes = 67108864;
var
  LFile: TUploadFile;
  LRawBuf: TJSArrayBuffer;
  LWavBytes: TJSUint8Array;
  LBodyPayload: JSValue;
  LCtx: TUploadAudioContext;
  LDecoded: TUploadAudioBuffer;
  LMeta, LHdr, LInit, LRespObj: TJSObject;
  LResp: TJSResponse;
  LTitle, LArtist, LCol, LTags, LLic, LNotes, LNewEntryId, LErr: String;
  LFound: TJSObject;
begin
  if (not FOnline) or FUploading then Exit;
  if (FUploadFile = nil) or isNull(FUploadFile) or isUndefined(FUploadFile) then
  begin
    ShowToast('Choose an audio file from your device first.', True);
    Exit;
  end;

  LTitle := Trim(InputEl('upload-title').value);
  LArtist := Trim(InputEl('upload-artist').value);
  LCol := Trim(SelectEl('upload-collection-select').value);
  if LCol = '__new__' then LCol := Trim(InputEl('upload-collection-new').value);
  LTags := Trim(InputEl('upload-tags').value);
  LLic := Trim(SelectEl('upload-license-preset').value);
  if LLic = '__custom__' then LLic := Trim(InputEl('upload-license-custom').value);
  LNotes := Trim(InputEl('upload-notes').value);

  if (LTitle = '') or (LCol = '') or (LLic = '') then
  begin
    ShowToast('Fill in Title, Collection, and Origin/License before uploading.', True);
    Exit;
  end;

  FUploading := True;
  ValidateUploadForm;
  LFile := TUploadFile(FUploadFile);

  try
    SetUploadProgress(15, 'Reading "' + LFile.name + '" (' + HumanFileSize(LFile.size) + ')…');
    LRawBuf := TJSArrayBuffer(await(JSValue, LFile.arrayBuffer));

    if IsWavHeaderBytes(LRawBuf) and (LRawBuf.byteLength <= CMaxUploadBytes) then
    begin
      SetUploadProgress(48, 'Verified WAV header — uploading directly to server…');
      LBodyPayload := LRawBuf;
    end
    else
    begin
      SetUploadProgress(32, 'Decoding audio in browser to 16-bit PCM WAV…');
      LCtx := TUploadAudioContext.new;
      try
        LDecoded := TUploadAudioBuffer(await(JSValue, LCtx.decodeAudioData(LRawBuf)));
        SetUploadProgress(58, 'Encoding ' + FormatClock(LDecoded.duration) + ' WAV (' +
          IntToStr(Min(2, Max(1, LDecoded.numberOfChannels))) + 'ch)…');
        LWavBytes := EncodeAudioBufferToWavBytes(LDecoded);
        LBodyPayload := LWavBytes;
      finally
        try
          LCtx.close;
        except
        end;
      end;
    end;

    LMeta := TJSObject.new;
    LMeta['title'] := LTitle;
    LMeta['collection'] := LCol;
    LMeta['filename'] := LFile.name;
    LMeta['artist'] := LArtist;
    LMeta['tags'] := LTags;
    LMeta['license'] := LLic;
    LMeta['notes'] := LNotes;

    SetUploadProgress(76, 'Storing recording & indexing into Samples library…');
    LHdr := TJSObject.new;
    LHdr['X-Pythian-Token'] := FToken;
    LHdr['Content-Type'] := 'audio/wav';
    LHdr['X-Pythian-Upload-Meta'] := EncodeUtf8Base64(TJSJSON.stringify(LMeta));

    LInit := TJSObject.new;
    LInit['method'] := 'POST';
    LInit['headers'] := LHdr;
    LInit['body'] := LBodyPayload;

    LResp := await(TJSResponse, TLearnWindow(window).fetch('/api/studio/library-upload', LInit));
    if not LResp.ok then
    begin
      LErr := Trim(String(await(JSValue, LResp.text)));
      if LErr = '' then LErr := 'HTTP ' + IntToStr(LResp.status);
      SetUploadProgress(0, 'Upload failed: ' + LErr);
      ShowToast('Upload failed: ' + LErr, True);
      FUploading := False;
      ValidateUploadForm;
      Exit;
    end;

    LRespObj := TJSObject(await(JSValue, LResp.json));
    LNewEntryId := JStr(LRespObj, 'entry_id', '');
    SetUploadProgress(100, 'Uploaded & indexed!');
    FUploading := False;
    CloseUploadModal;

    await(JSValue, TJSPromise.new(procedure(AResolve, AReject: TJSPromiseResolver)
    begin
      RefreshAll;
      window.setTimeout(procedure begin AResolve(0); end, 350);
    end));

    if LNewEntryId <> '' then
    begin
      FExpandedSources[LNewEntryId] := True;
      LFound := FindEntryById(LNewEntryId);
      if LFound <> nil then
        OpenTrackInSlicer(LFound);
    end;
    ShowToast('Added "' + LTitle + '" to ' + JStr(LRespObj, 'collection_name', LCol) + '!');
  except
    on E: Exception do
    begin
      FUploading := False;
      SetUploadProgress(0, 'Upload error: ' + E.Message);
      ShowToast('Upload error: ' + E.Message, True);
      ValidateUploadForm;
    end;
  end;
end;

{ ===== SAMPLES COLLAPSIBLE PARENT -> CHILD TREE & CLEANUP ===== }

function TStudioLearnWorkbench.AvailableEntries: TJSArray;
var
  I: Integer;
  LItem: TJSObject;
begin
  Result := TJSArray.new;
  for I := 0 to FEntries.length - 1 do
  begin
    LItem := TJSObject(FEntries[I]);
    if JStr(LItem, 'status', 'available') = 'available' then
      Result.push(LItem);
  end;
end;

function TStudioLearnWorkbench.EntryDisplayTitle(const AEntry: TJSObject): String;
var
  LMeta: TJSObject;
begin
  Result := 'Untitled Recording';
  if AEntry = nil then Exit;
  if isObject(AEntry['meta']) then
  begin
    LMeta := TJSObject(AEntry['meta']);
    Result := Trim(JStr(LMeta, 'title', ''));
    if Result <> '' then Exit;
  end;
  Result := JStr(AEntry, 'original_name', 'track.wav');
end;

function TStudioLearnWorkbench.EntrySearchText(const AEntry: TJSObject): String;
var
  LMeta: TJSObject;
begin
  Result := '';
  if AEntry = nil then Exit;
  Result := LowerCase(
    JStr(AEntry, 'collection_name', '') + ' ' +
    JStr(AEntry, 'original_name', '') + ' ' +
    EntryDisplayTitle(AEntry));
  if isObject(AEntry['meta']) then
  begin
    LMeta := TJSObject(AEntry['meta']);
    Result := Result + ' ' + LowerCase(
      JStr(LMeta, 'artist', '') + ' ' +
      JStr(LMeta, 'tags', '') + ' ' +
      JStr(LMeta, 'notes', '') + ' ' +
      JStr(LMeta, 'license', ''));
  end;
end;

function TStudioLearnWorkbench.FindEntryById(const AEntryId: String): TJSObject;
var
  I: Integer;
  LItem: TJSObject;
begin
  Result := nil;
  if AEntryId = '' then Exit;
  for I := 0 to FEntries.length - 1 do
  begin
    LItem := TJSObject(FEntries[I]);
    if (JStr(LItem, 'entry_id') = AEntryId) and (JStr(LItem, 'status', 'available') = 'available') then
      Exit(LItem);
  end;
end;

procedure TStudioLearnWorkbench.DrawLibraryList;
begin
  DrawSamplesTree;
  DrawBulkSourcePicker;
end;

procedure TStudioLearnWorkbench.DrawSavedClipsList;
begin
  DrawSamplesTree;
  DrawBulkSourcePicker;
end;

procedure TStudioLearnWorkbench.UpdateCleanupBulkBar;
var
  LKeys: TJSStringDynArray;
  LCount, I: Integer;
  LBar, LBtnMode: TJSElement;
  LBtnDel, LBtnSty: TJSHTMLButtonElement;
begin
  LCount := 0;
  if FSelectedClipIds <> nil then
  begin
    LKeys := TJSObject.keys(FSelectedClipIds);
    for I := 0 to High(LKeys) do
      if JBool(FSelectedClipIds, LKeys[I], False) then Inc(LCount);
  end;
  LBtnMode := El('btn-clips-cleanup-mode');
  if LBtnMode <> nil then
  begin
    if FCleanupMode then LBtnMode.classList.add('active')
    else LBtnMode.classList.remove('active');
  end;
  LBar := El('clips-bulk-bar');
  if LBar <> nil then
  begin
    if FCleanupMode then LBar.removeAttribute('hidden')
    else LBar.setAttribute('hidden', 'hidden');
  end;
  if El('clips-bulk-count') <> nil then
    El('clips-bulk-count').textContent := IntToStr(LCount) + ' selected';
  LBtnDel := TJSHTMLButtonElement(El('btn-clips-bulk-delete'));
  if LBtnDel <> nil then LBtnDel.disabled := (LCount = 0);
  LBtnSty := TJSHTMLButtonElement(El('btn-clips-bulk-styles'));
  if LBtnSty <> nil then LBtnSty.disabled := (LCount = 0);
end;

procedure TStudioLearnWorkbench.DeleteSavedClipsApi(const AClipIds: TJSArray);
var
  LBody, LData: TJSObject;
  LResp: TJSResponse;
  I: Integer;
  LId, LErr: String;
begin
  if (not FOnline) or (AClipIds = nil) or (AClipIds.length = 0) then Exit;
  LBody := TJSObject.new;
  if AClipIds.length = 1 then
    LBody['clip_id'] := String(AClipIds[0])
  else
    LBody['clip_ids'] := AClipIds;
  try
    LResp := await(TJSResponse, ApiFetch('/api/studio/clip-delete', 'POST', TJSJSON.stringify(LBody)));
    if not LResp.ok then
    begin
      LErr := Trim(String(await(JSValue, LResp.text)));
      ShowToast('Delete clip failed: ' + IfThen(LErr <> '', LErr, 'HTTP ' + IntToStr(LResp.status)), True);
      Exit;
    end;
    LData := TJSObject(await(JSValue, LResp.json));
    for I := 0 to AClipIds.length - 1 do
    begin
      LId := String(AClipIds[I]);
      if FSlicerAuditionKey = 'clip:' + LId then ResetSlicerAudition;
      FSelectedClipIds[LId] := False;
    end;
    ShowToast('Removed ' + IntToStr(Trunc(JNum(LData, 'deleted_count', AClipIds.length))) + ' saved clip(s).');
    RefreshAll;
  except
    on E: Exception do ShowToast('Delete clip error: ' + E.Message, True);
  end;
end;

procedure TStudioLearnWorkbench.DeleteLibraryEntryApi(const AEntryId: String);
var
  LBody: TJSObject;
  LResp: TJSResponse;
  LErr: String;
begin
  if (not FOnline) or (AEntryId = '') then Exit;
  LBody := TJSObject.new;
  LBody['entry_id'] := AEntryId;
  try
    LResp := await(TJSResponse, ApiFetch('/api/studio/library-delete', 'POST', TJSJSON.stringify(LBody)));
    if not LResp.ok then
    begin
      LErr := Trim(String(await(JSValue, LResp.text)));
      ShowToast('Remove source failed: ' + IfThen(LErr <> '', LErr, 'HTTP ' + IntToStr(LResp.status)), True);
      Exit;
    end;
    if FSlicerAuditionEntryId = AEntryId then
      ResetSlicerAudition;
    if (FSlicerEntry <> nil) and (JStr(FSlicerEntry, 'entry_id') = AEntryId) then
      CloseSlicer;
    ShowToast('Removed source recording from Samples.');
    RefreshAll;
  except
    on E: Exception do ShowToast('Remove source error: ' + E.Message, True);
  end;
end;

procedure TStudioLearnWorkbench.OpenClipInSlicer(const AClip: TJSObject);
var
  LRec: TJSObject;
  LPId: String;
  LEntry: TJSObject;
  LRate, LFrames, LS, LE, LPad: Double;
  LBox: TJSElement;
begin
  if AClip = nil then Exit;
  LRec := TJSObject(AClip['recipe']);
  LPId := JStr(LRec, 'parent_id', '');
  LEntry := FindEntryById(LPId);
  if LEntry = nil then
  begin
    ShowToast('Parent recording is no longer in the library — you can still play or learn this clip.', False);
    Exit;
  end;
  OpenTrackInSlicer(LEntry);
  LFrames := Max(1.0, JNum(LEntry, 'frame_count', 48000));
  LRate := Max(1.0, JNum(LEntry, 'sample_rate', 48000));
  LS := Max(0.0, Min(LFrames - LRate * 0.5, JNum(LRec, 'start_frame', 0)));
  LE := Max(LS + LRate * 0.5, Min(LFrames, JNum(LRec, 'end_frame', LS + LRate * 30.0)));
  FSlicerSelStart := LS;
  FSlicerSelEnd := LE;
  LPad := Max(LRate * 5.0, (LE - LS) * 0.6);
  FSlicerViewStart := Max(0.0, LS - LPad);
  FSlicerViewEnd := Min(LFrames, LE + LPad);
  if InputEl('slicer-clip-label') <> nil then
    InputEl('slicer-clip-label').value := JStr(AClip, 'label', '');
  if InputEl('slicer-tags') <> nil then
    InputEl('slicer-tags').value := JoinJsonStrings(AClip['classifications']);
  UpdateSlicerReadouts;
  LoadSlicerWaveform;
  ScrollToSlicer;
  ShowToast('Loaded clip range into Clip Slicer.');
end;

procedure TStudioLearnWorkbench.DrawSamplesTree;
var
  LHost, LChipsHost, LGroup, LHead, LChevron, LHeadInfo, LHeadActs, LChildList, LChildRow, LChildInfo, LChildActs: TJSElement;
  LChip, LBtn: TJSHTMLButtonElement;
  LChk: TJSHTMLInputElement;
  LAvail, LChildClips, LOrphans, LColList: TJSArray;
  LClipsByParent, LColCounts, LEntry, LMeta, LClip, LRec, LParentMeta: TJSObject;
  I, J, LShownParents: Integer;
  LEntryId, LCol, LTitle, LArtist, LTags, LQ, LClipId, LClipLabel, LClipTags, LParentId: String;
  LDurSec, LRate, LS, LE: Double;
  LIsExpanded, LIsActiveSlicer, LParentMatch, LAnyChildMatch, LIsPlaying: Boolean;
  LAudio: TJSHTMLAudioElement;
  function ClipMatchesQuery(const AC: TJSObject; const AQuery: String): Boolean;
  var
    LR, LM: TJSObject;
    LHay: String;
  begin
    if AQuery = '' then Exit(True);
    LR := TJSObject(AC['recipe']);
    LM := TJSObject(AC['parent_metadata']);
    LHay := LowerCase(
      JStr(AC, 'label', '') + ' ' +
      JoinJsonStrings(AC['classifications']) + ' ' +
      JStr(LM, 'title', '') + ' ' +
      JStr(AC, 'clip_id', '') + ' ' +
      FormatClock(JNum(LR, 'start_frame', 0) / Max(1.0, JNum(LR, 'sample_rate', 48000))));
    Result := Pos(AQuery, LHay) > 0;
  end;
  function MakeClipRow(const AC: TJSObject; const ACanEditParent: Boolean): TJSElement;
  var
    LCRow, LCInfo, LCActs: TJSElement;
    LCBtn: TJSHTMLButtonElement;
    LCChk: TJSHTMLInputElement;
    LCRec, LCMeta: TJSObject;
    LCId, LCLab, LCTags, LCTitle, LCRange, LCDur: String;
    LCRate, LCS, LCE: Double;
    LCPlaying: Boolean;
  begin
    LCRec := TJSObject(AC['recipe']);
    LCMeta := TJSObject(AC['parent_metadata']);
    LCId := JStr(AC, 'clip_id');
    LCRate := Max(1.0, JNum(LCRec, 'sample_rate', 48000));
    LCS := JNum(LCRec, 'start_frame', 0) / LCRate;
    LCE := JNum(LCRec, 'end_frame', LCRate) / LCRate;
    LCLab := Trim(JStr(AC, 'label', ''));
    LCTags := JoinJsonStrings(AC['classifications']);
    LCRange := FormatClock(LCS) + ' → ' + FormatClock(LCE);
    LCDur := FormatClock(Max(0, LCE - LCS));
    if LCLab <> '' then
      LCTitle := EscapeHtml(LCLab)
    else if not ACanEditParent then
      LCTitle := EscapeHtml(JStr(LCMeta, 'title', 'Saved clip'))
    else
      LCTitle := EscapeHtml(LCRange);

    LCPlaying := (LAudio <> nil) and (not LAudio.paused) and (not LAudio.ended) and
      (FSlicerAuditionKey = 'clip:' + LCId);

    LCRow := document.createElement('div');
    LCRow.className := 'clip-child-row' + IfThen(LCPlaying, ' is-audition-playing', '');
    LCRow.setAttribute('data-clip-id', LCId);

    if FCleanupMode then
    begin
      LCChk := TJSHTMLInputElement(document.createElement('input'));
      LCChk.setAttribute('type', 'checkbox');
      LCChk.className := 'clip-select-chk';
      LCChk.checked := JBool(FSelectedClipIds, LCId, False);
      LCChk.setAttribute('data-clip-id', LCId);
      Listen(LCChk, 'change', procedure(AE: TJSEvent)
      var
        LInp: TJSHTMLInputElement;
      begin
        LInp := TJSHTMLInputElement(AE.currentTarget);
        FSelectedClipIds[LInp.getAttribute('data-clip-id')] := LInp.checked;
        UpdateCleanupBulkBar;
      end);
      LCRow.appendChild(LCChk);
    end;

    LCBtn := TJSHTMLButtonElement(document.createElement('button'));
    LCBtn.setAttribute('type', 'button');
    LCBtn.className := 'clip-play-btn' + IfThen(LCPlaying, ' is-playing', '');
    LCBtn.setAttribute('data-audition-key', 'clip:' + LCId);
    LCBtn.setAttribute('title', IfThen(LCPlaying, 'Pause clip', 'Play clip'));
    LCBtn.setAttribute('aria-label', IfThen(LCPlaying, 'Pause clip', 'Play clip'));
    LCBtn.innerHTML := IfThen(LCPlaying, SvgIcon('pause'), SvgIcon('play'));
    Listen(LCBtn, 'click', procedure(AE: TJSEvent)
    begin
      AE.stopPropagation;
      ToggleAuditionClip(AC);
    end);
    LCRow.appendChild(LCBtn);

    LCInfo := document.createElement('div');
    LCInfo.className := 'clip-child-info';
    LCInfo.innerHTML :=
      '<div class="clip-child-title">' + LCTitle +
      IfThen(LCLab <> '', ' <span class="clip-time-pill">' + EscapeHtml(LCRange) + '</span>', '') +
      ' <span class="clip-dur-pill">' + EscapeHtml(LCDur) + '</span></div>' +
      IfThen(LCTags <> '', '<div class="clip-child-tags"><span class="cat-badge">' + EscapeHtml(LCTags) + '</span></div>', '');
    LCRow.appendChild(LCInfo);

    LCActs := document.createElement('div');
    LCActs.className := 'clip-child-actions';

    if ACanEditParent then
    begin
      LCBtn := TJSHTMLButtonElement(document.createElement('button'));
      LCBtn.setAttribute('type', 'button');
      LCBtn.className := 'mini-btn';
      LCBtn.title := 'Open in Clip Slicer';
      LCBtn.innerHTML := SvgIcon('scissors') + '<span>Edit</span>';
      Listen(LCBtn, 'click', procedure(AE: TJSEvent)
      begin
        AE.stopPropagation;
        OpenClipInSlicer(AC);
      end);
      LCActs.appendChild(LCBtn);
    end;

    LCBtn := TJSHTMLButtonElement(document.createElement('button'));
    LCBtn.setAttribute('type', 'button');
    LCBtn.className := 'mini-btn mini-btn-accent';
    LCBtn.title := 'Learn from this clip (fresh or with a saved style prior)';
    LCBtn.innerHTML := SvgIcon('spark') + '<span>Learn</span>';
    Listen(LCBtn, 'click', procedure(AE: TJSEvent)
    begin
      AE.stopPropagation;
      LearnSavedClipNow(AC, TJSElement(AE.currentTarget));
    end);
    LCActs.appendChild(LCBtn);

    LCBtn := TJSHTMLButtonElement(document.createElement('button'));
    LCBtn.setAttribute('type', 'button');
    LCBtn.className := 'mini-btn';
    LCBtn.title := 'Inspect what Pythian''s DSP learner hears in this clip';
    LCBtn.innerHTML := SvgIcon('scan') + '<span>X-Ray</span>';
    Listen(LCBtn, 'click', procedure(AE: TJSEvent)
    begin
      AE.stopPropagation;
      if FClipXRay <> nil then
        FClipXRay.OpenForSavedClip(LCId,
          '/api/studio/clip-audio?id=' + encodeURIComponent(LCId),
          IfThen(LCLab <> '', LCLab, JStr(LCMeta, 'title', 'Saved clip')));
    end);
    LCActs.appendChild(LCBtn);

    LCBtn := TJSHTMLButtonElement(document.createElement('button'));
    LCBtn.setAttribute('type', 'button');
    LCBtn.className := 'mini-btn';
    LCBtn.title := 'Send clip to Bulk Learn Styles';
    LCBtn.innerHTML := SvgIcon('blend') + '<span>+ Style</span>';
    Listen(LCBtn, 'click', procedure(AE: TJSEvent)
    var
      LEnt: TQueueEntry;
    begin
      AE.stopPropagation;
      LEnt := Default(TQueueEntry);
      LEnt.Kind := JStr(LCRec, 'parent_kind', 'library');
      LEnt.Id := JStr(LCRec, 'parent_id');
      LEnt.SnapshotSha := JStr(LCRec, 'parent_snapshot_sha256');
      LEnt.DiscoveryRev := Trunc(JNum(LCRec, 'discovery_revision', 0));
      LEnt.Title := IfThen(LCLab <> '', LCLab + ' · ', '') + JStr(LCMeta, 'title', 'Saved clip');
      LEnt.SampleRate := Trunc(LCRate);
      LEnt.FrameCount := JNum(LCRec, 'parent_frame_count', LCRate);
      LEnt.Influence := 4;
      LEnt.WholeTrack := False;
      LEnt.StartFrame := JNum(LCRec, 'start_frame', 0);
      LEnt.EndFrame := JNum(LCRec, 'end_frame', LCRate);
      LEnt.Categories := IfThen(LCTags <> '', LCTags, 'Saved clip');
      LEnt.ClipId := LCId;
      AddItemToBulkBasket(LEnt, False);
    end);
    LCActs.appendChild(LCBtn);

    LCBtn := TJSHTMLButtonElement(document.createElement('button'));
    LCBtn.setAttribute('type', 'button');
    LCBtn.className := 'mini-btn mini-btn-danger';
    LCBtn.title := 'Delete saved clip';
    LCBtn.setAttribute('aria-label', 'Delete clip');
    LCBtn.innerHTML := SvgIcon('trash');
    Listen(LCBtn, 'click', procedure(AE: TJSEvent)
    begin
      AE.stopPropagation;
      ShowConfirmModal(
        'Delete Saved Clip?',
        'Remove clip "' + IfThen(LCLab <> '', LCLab, LCRange) + '" (' + LCDur + ')? The parent source recording is untouched.',
        'Delete Clip',
        procedure
        var
          LArr: TJSArray;
        begin
          LArr := TJSArray.new;
          LArr.push(LCId);
          DeleteSavedClipsApi(LArr);
        end);
    end);
    LCActs.appendChild(LCBtn);

    LCRow.appendChild(LCActs);
    Result := LCRow;
  end;
  procedure RenderSourceGroup(const AEntry: TJSObject; const AChildClips: TJSArray;
    const AParentMatch, AAnyChildMatch: Boolean);
  var
    LGrp, LHd, LChv, LHInfo, LHActs, LCList: TJSElement;
    LPBtn: TJSHTMLButtonElement;
    LId, LColName, LDispTitle, LArt, LTg: String;
    LMt: TJSObject;
    LDur: Double;
    LExp, LActSl, LPlay: Boolean;
    K: Integer;
    LCl: TJSObject;
  begin
    LId := JStr(AEntry, 'entry_id');
    LColName := JStr(AEntry, 'collection_name', 'collection');
    LDispTitle := EntryDisplayTitle(AEntry);
    LArt := '';
    LTg := '';
    if isObject(AEntry['meta']) then
    begin
      LMt := TJSObject(AEntry['meta']);
      LArt := Trim(JStr(LMt, 'artist', ''));
      LTg := Trim(JStr(LMt, 'tags', ''));
    end;
    LDur := JNum(AEntry, 'duration_ms', 0) / 1000.0;
    LActSl := (FSlicerEntry <> nil) and (JStr(FSlicerEntry, 'entry_id') = LId);
    LPlay := (LAudio <> nil) and (not LAudio.paused) and (not LAudio.ended) and
      (FSlicerAuditionKey = 'source:' + LId);

    if isBoolean(FExpandedSources[LId]) then
      LExp := Boolean(FExpandedSources[LId])
    else
      // Compact first paint: auto-expand only small clip groups, search hits, or the open slicer track
      LExp := ((AChildClips.length > 0) and (AChildClips.length <= 2)) or AAnyChildMatch or LActSl;

    LGrp := document.createElement('div');
    LGrp.className := 'source-group' +
      IfThen(LExp, ' is-expanded', '') +
      IfThen(LActSl, ' is-slicer-active', '');

    LHd := document.createElement('div');
    LHd.className := 'source-parent-row' + IfThen(LPlay, ' is-audition-playing', '');

    LChv := document.createElement('button');
    LChv.setAttribute('type', 'button');
    LChv.className := 'source-chevron-btn';
    LChv.setAttribute('aria-expanded', IfThen(LExp, 'true', 'false'));
    LChv.setAttribute('aria-label', IfThen(LExp, 'Collapse clips', 'Expand clips'));
    LChv.innerHTML := IfThen(LExp, SvgIcon('chevron-down'), SvgIcon('chevron-right'));
    Listen(LChv, 'click', procedure(AE: TJSEvent)
    begin
      AE.stopPropagation;
      FExpandedSources[LId] := not LExp;
      DrawSamplesTree;
    end);
    LHd.appendChild(LChv);

    LPBtn := TJSHTMLButtonElement(document.createElement('button'));
    LPBtn.setAttribute('type', 'button');
    LPBtn.className := 'clip-play-btn source-play-btn' + IfThen(LPlay, ' is-playing', '');
    LPBtn.setAttribute('data-audition-key', 'source:' + LId);
    LPBtn.title := IfThen(LPlay, 'Pause preview', 'Play preview of source recording');
    LPBtn.setAttribute('aria-label', IfThen(LPlay, 'Pause preview', 'Play preview'));
    LPBtn.innerHTML := IfThen(LPlay, SvgIcon('pause'), SvgIcon('play'));
    Listen(LPBtn, 'click', procedure(AE: TJSEvent)
    begin
      AE.stopPropagation;
      ToggleAuditionSource(AEntry);
    end);
    LHd.appendChild(LPBtn);

    LHInfo := document.createElement('div');
    LHInfo.className := 'source-parent-info';
    LHInfo.innerHTML :=
      '<div class="source-parent-title">' +
      '<span class="cat-badge">' + EscapeHtml(LColName) + '</span> ' +
      '<span class="source-title-text">' + EscapeHtml(LDispTitle) + '</span>' +
      IfThen(AChildClips.length > 0,
        ' <span class="clip-count-pill">' + IntToStr(AChildClips.length) +
        IfThen(AChildClips.length = 1, ' clip', ' clips') + '</span>', '') +
      '</div>' +
      '<div class="source-parent-meta">' +
      IfThen(LArt <> '', EscapeHtml(LArt) + ' · ', '') +
      FormatClock(LDur) + ' · ' +
      IntToStr(Trunc(JNum(AEntry, 'sample_rate', 48000)) div 1000) + ' kHz · ' +
      HumanFileSize(JNum(AEntry, 'source_bytes', 0)) +
      IfThen(LTg <> '', ' · ' + EscapeHtml(LTg), '') +
      '</div>';
    LHInfo.setAttribute('title', IfThen(LActSl, 'Open in Clip Slicer (already open)', 'Tap to open in Clip Slicer'));
    LHInfo.setAttribute('role', 'button');
    LHInfo.setAttribute('tabindex', '0');
    Listen(LHInfo, 'click', procedure(AE: TJSEvent)
    begin
      // The "N clips" pill behaves like the chevron (expand / collapse)
      if (AE.target <> nil) and (TJSElement(AE.target).closest('.clip-count-pill') <> nil) then
      begin
        FExpandedSources[LId] := not LExp;
        DrawSamplesTree;
        Exit;
      end;
      { One tap: open this recording in the Clip Slicer (keeping its clips
        expanded) and glide the slicer into view. Chevron still collapses. }
      FExpandedSources[LId] := True;
      if not LActSl then
      begin
        OpenTrackInSlicer(AEntry);
        ShowToast('Opened "' + LDispTitle + '" in Clip Slicer.');
      end
      else if not LExp then
        DrawSamplesTree;
      ScrollToSlicer;
    end);
    Listen(LHInfo, 'keydown', procedure(AE: TJSEvent)
    begin
      if (TJSKeyboardEvent(AE).key = 'Enter') or (TJSKeyboardEvent(AE).key = ' ') then
      begin
        AE.preventDefault;
        TJSHTMLElement(AE.currentTarget).click;
      end;
    end);
    LHd.appendChild(LHInfo);

    LHActs := document.createElement('div');
    LHActs.className := 'source-parent-actions';

    LPBtn := TJSHTMLButtonElement(document.createElement('button'));
    LPBtn.setAttribute('type', 'button');
    LPBtn.className := 'btn btn-sm btn-accent';
    LPBtn.innerHTML := SvgIcon('scissors') + '<span>Slice</span>';
    Listen(LPBtn, 'click', procedure(AE: TJSEvent)
    begin
      AE.stopPropagation;
      if not LActSl then
      begin
        OpenTrackInSlicer(AEntry);
        ShowToast('Opened "' + LDispTitle + '" in Clip Slicer.');
      end;
      ScrollToSlicer;
    end);
    LHActs.appendChild(LPBtn);

    LPBtn := TJSHTMLButtonElement(document.createElement('button'));
    LPBtn.setAttribute('type', 'button');
    LPBtn.className := 'btn btn-sm';
    LPBtn.title := 'Add full source song to Bulk Learn Styles';
    LPBtn.innerHTML := SvgIcon('blend') + '<span>+ Style</span>';
    Listen(LPBtn, 'click', procedure(AE: TJSEvent)
    var
      LEnt: TQueueEntry;
    begin
      AE.stopPropagation;
      LEnt := Default(TQueueEntry);
      LEnt.Kind := 'library';
      LEnt.Id := LId;
      LEnt.SnapshotSha := JStr(AEntry, 'entry_snapshot_sha256');
      LEnt.DiscoveryRev := FDiscoveryRev;
      LEnt.Title := LColName + ' / ' + LDispTitle;
      LEnt.SampleRate := Trunc(JNum(AEntry, 'sample_rate', 48000));
      LEnt.FrameCount := JNum(AEntry, 'frame_count', 48000);
      LEnt.Influence := 4;
      LEnt.WholeTrack := True;
      LEnt.StartFrame := 0;
      LEnt.EndFrame := LEnt.FrameCount;
      LEnt.Categories := IfThen(LTg <> '', LTg, StringReplace(LColName, '-', ' ', [rfReplaceAll]));
      AddItemToBulkBasket(LEnt, False);
    end);
    LHActs.appendChild(LPBtn);

    LPBtn := TJSHTMLButtonElement(document.createElement('button'));
    LPBtn.setAttribute('type', 'button');
    LPBtn.className := 'mini-btn mini-btn-danger';
    LPBtn.title := 'Remove source recording from server';
    LPBtn.setAttribute('aria-label', 'Remove source recording');
    LPBtn.innerHTML := SvgIcon('trash');
    Listen(LPBtn, 'click', procedure(AE: TJSEvent)
    begin
      AE.stopPropagation;
      ShowConfirmModal(
        'Remove Source Recording?',
        'Delete "' + LDispTitle + '" (' + LColName + ') from the server audio library? Existing saved clips keep their lossless copies.',
        'Remove Source',
        procedure
        begin
          DeleteLibraryEntryApi(LId);
        end);
    end);
    LHActs.appendChild(LPBtn);

    LHd.appendChild(LHActs);
    LGrp.appendChild(LHd);

    if LExp then
    begin
      LCList := document.createElement('div');
      LCList.className := 'source-children';
      if AChildClips.length = 0 then
        LCList.innerHTML := '<div class="source-children-empty muted">No saved clips from this recording yet — tap <strong>Slice</strong> to mark &amp; save passages.</div>'
      else
        for K := 0 to AChildClips.length - 1 do
        begin
          LCl := TJSObject(AChildClips[K]);
          if (LQ <> '') and (not AParentMatch) and (not ClipMatchesQuery(LCl, LQ)) then Continue;
          LCList.appendChild(MakeClipRow(LCl, True));
        end;
      LGrp.appendChild(LCList);
    end;

    LHost.appendChild(LGrp);
  end;
begin
  LHost := El('samples-tree-list');
  if LHost = nil then Exit;
  LHost.innerHTML := '';
  LAudio := AudioEl('slicer-audio');

  LAvail := AvailableEntries;
  // Slim one-line hint replaces the empty Clip Slicer until a recording is chosen
  if El('slicer-empty-tip') <> nil then
  begin
    if (FSlicerEntry = nil) and (LAvail.length > 0) then
      El('slicer-empty-tip').removeAttribute('hidden')
    else
      El('slicer-empty-tip').setAttribute('hidden', 'hidden');
  end;
  if El('library-count') <> nil then
    El('library-count').textContent := IntToStr(LAvail.length) + IfThen(LAvail.length = 1, ' source', ' sources');
  if El('saved-clips-count') <> nil then
    El('saved-clips-count').textContent := IntToStr(FSavedClips.length) + IfThen(FSavedClips.length = 1, ' clip', ' clips');
  UpdateCleanupBulkBar;

  // Group saved clips by parent entry_id
  LClipsByParent := TJSObject.new;
  LOrphans := TJSArray.new;
  for I := 0 to FSavedClips.length - 1 do
  begin
    LClip := TJSObject(FSavedClips[I]);
    LRec := TJSObject(LClip['recipe']);
    LParentId := JStr(LRec, 'parent_id', '');
    if (LParentId <> '') and (FindEntryById(LParentId) <> nil) then
    begin
      if not isArray(LClipsByParent[LParentId]) then
        LClipsByParent[LParentId] := TJSArray.new;
      TJSArray(LClipsByParent[LParentId]).push(LClip);
    end
    else
      LOrphans.push(LClip);
  end;

  // Build collection filter chips
  LChipsHost := El('samples-collection-chips');
  if LChipsHost <> nil then
  begin
    LChipsHost.innerHTML := '';
    LColCounts := TJSObject.new;
    LColList := TJSArray.new;
    for I := 0 to LAvail.length - 1 do
    begin
      LCol := JStr(TJSObject(LAvail[I]), 'collection_name', 'general');
      if not isNumber(LColCounts[LCol]) then
      begin
        LColCounts[LCol] := 1;
        LColList.push(LCol);
      end
      else
        LColCounts[LCol] := Trunc(Double(LColCounts[LCol])) + 1;
    end;

    LChip := TJSHTMLButtonElement(document.createElement('button'));
    LChip.setAttribute('type', 'button');
    LChip.className := 'filter-chip' + IfThen(FSamplesCollection = '', ' active', '');
    LChip.textContent := 'All (' + IntToStr(LAvail.length) + ')';
    Listen(LChip, 'click', procedure(AE: TJSEvent)
    begin
      FSamplesCollection := '';
      DrawSamplesTree;
    end);
    LChipsHost.appendChild(LChip);

    for I := 0 to LColList.length - 1 do
    begin
      LCol := String(LColList[I]);
      LChip := TJSHTMLButtonElement(document.createElement('button'));
      LChip.setAttribute('type', 'button');
      LChip.className := 'filter-chip' + IfThen(FSamplesCollection = LCol, ' active', '');
      LChip.textContent := LCol + ' (' + IntToStr(Trunc(Double(LColCounts[LCol]))) + ')';
      LChip.setAttribute('data-col', LCol);
      Listen(LChip, 'click', procedure(AE: TJSEvent)
      begin
        FSamplesCollection := TJSElement(AE.currentTarget).getAttribute('data-col');
        DrawSamplesTree;
      end);
      LChipsHost.appendChild(LChip);
    end;
  end;

  if (LAvail.length = 0) and (LOrphans.length = 0) then
  begin
    LHost.innerHTML := '<div class="empty-tree-note"><p class="muted">No recordings in Samples yet. Tap <strong>Add Music</strong> to upload a track from your device or tap <strong>Scan Folder</strong>.</p></div>';
    Exit;
  end;

  LQ := LowerCase(Trim(FSamplesSearch));
  LShownParents := 0;

  for I := 0 to LAvail.length - 1 do
  begin
    LEntry := TJSObject(LAvail[I]);
    LEntryId := JStr(LEntry, 'entry_id');
    LCol := JStr(LEntry, 'collection_name', 'collection');
    if (FSamplesCollection <> '') and (LCol <> FSamplesCollection) then Continue;

    if isArray(LClipsByParent[LEntryId]) then
      LChildClips := TJSArray(LClipsByParent[LEntryId])
    else
      LChildClips := TJSArray.new;

    LParentMatch := (LQ = '') or (Pos(LQ, EntrySearchText(LEntry)) > 0);
    LAnyChildMatch := False;
    if LQ <> '' then
      for J := 0 to LChildClips.length - 1 do
        if ClipMatchesQuery(TJSObject(LChildClips[J]), LQ) then
        begin
          LAnyChildMatch := True;
          Break;
        end;
    if (not LParentMatch) and (not LAnyChildMatch) then Continue;
    Inc(LShownParents);
    RenderSourceGroup(LEntry, LChildClips, LParentMatch, LAnyChildMatch);
  end;

  // Orphans / Standalone Clips group (if any parent was removed or legacy)
  if (LOrphans.length > 0) and (FSamplesCollection = '') then
  begin
    LChildList := document.createElement('div');
    LChildList.className := 'source-children';
    for J := 0 to LOrphans.length - 1 do
    begin
      LClip := TJSObject(LOrphans[J]);
      if (LQ <> '') and (not ClipMatchesQuery(LClip, LQ)) then Continue;
      LChildList.appendChild(MakeClipRow(LClip, False));
    end;
    if LChildList.childNodes.length > 0 then
    begin
      Inc(LShownParents);
      LGroup := document.createElement('div');
      LGroup.className := 'source-group is-expanded';
      LHead := document.createElement('div');
      LHead.className := 'source-parent-row';
      LHead.innerHTML := '<div class="source-parent-info"><div class="source-parent-title"><span class="cat-badge">Clips</span> Other Saved Clips <span class="clip-count-pill">' +
        IntToStr(LChildList.childNodes.length) + '</span></div></div>';
      LGroup.appendChild(LHead);
      LGroup.appendChild(LChildList);
      LHost.appendChild(LGroup);
    end;
  end;

  if LShownParents = 0 then
    LHost.innerHTML := '<p class="muted">No sources or clips match your filter.</p>';
end;

{ ===== TACTILE TOUCH-FIRST CLIP SLICER, MINIMAP, MARKERS & UNIFIED AUDITION ===== }

procedure TStudioLearnWorkbench.OpenTrackInSlicer(const AEntry: TJSObject);
var
  LFrames, LRate, LClipFrames: Double;
  LCol, LTags: String;
  LMeta: TJSObject;
begin
  if AEntry = nil then Exit;
  { Keep a preview of THIS recording playing (e.g. started from its source row);
    only stop audio that belongs to some other recording. }
  if (FSlicerAuditionKey <> '') and (FSlicerAuditionEntryId <> JStr(AEntry, 'entry_id')) then
    ResetSlicerAudition;
  FSlicerEntry := AEntry;
  FSlicerMarkers := nil;
  HideSlicerContextPopover;
  LFrames := Max(1.0, JNum(AEntry, 'frame_count', 48000));
  LRate := Max(1.0, JNum(AEntry, 'sample_rate', 48000));
  LClipFrames := Min(LFrames, LRate * 45.0);
  FSlicerSelStart := 0;
  FSlicerSelEnd := LClipFrames;
  { For multi-hour recordings (>4 min), start zoomed to a comfortable 3-minute window
    so left/right touch handles start cleanly separated while the full-track minimap
    gives instant one-tap scrubbing across the entire recording! }
  FSlicerViewStart := 0;
  if LFrames > LRate * 240.0 then
    FSlicerViewEnd := Min(LFrames, LRate * 180.0)
  else
    FSlicerViewEnd := LFrames;
  FSlicerPlayheadFrame := 0;
  LCol := JStr(AEntry, 'collection_name', '');
  LTags := '';
  if isObject(AEntry['meta']) then
  begin
    LMeta := TJSObject(AEntry['meta']);
    LTags := Trim(JStr(LMeta, 'tags', ''));
  end;
  if LTags = '' then
    LTags := StringReplace(LCol, '-', ' ', [rfReplaceAll]);
  if InputEl('slicer-tags') <> nil then InputEl('slicer-tags').value := LTags;
  if InputEl('slicer-clip-label') <> nil then InputEl('slicer-clip-label').value := '';
  if El('slicer-title') <> nil then
    El('slicer-title').textContent := LCol + ' / ' + EntryDisplayTitle(AEntry);
  if El('slicer-box') <> nil then El('slicer-box').removeAttribute('hidden');
  if El('slicer-empty-tip') <> nil then El('slicer-empty-tip').setAttribute('hidden', 'hidden');
  UpdateSlicerReadouts;
  LoadSlicerOverview;
  LoadSlicerWaveform;
  DrawSamplesTree;
  SyncSlicerAuditionUI;
  SyncQuickLearnChip;
end;

procedure TStudioLearnWorkbench.UpdateSlicerReadouts;
var
  LRate, LFrames, LSelSec, LStartSec, LEndSec: Double;
  LRangeTxt: String;
begin
  if FSlicerEntry = nil then Exit;
  LRate := Max(1.0, JNum(FSlicerEntry, 'sample_rate', 48000));
  LFrames := Max(1.0, JNum(FSlicerEntry, 'frame_count', 48000));
  LStartSec := FSlicerSelStart / LRate;
  LEndSec := FSlicerSelEnd / LRate;
  LSelSec := Max(0.0, LEndSec - LStartSec);
  if InputEl('slicer-start') <> nil then InputEl('slicer-start').value := FormatClock(LStartSec);
  if InputEl('slicer-end') <> nil then InputEl('slicer-end').value := FormatClock(LEndSec);
  if InputEl('slicer-pos-slider') <> nil then
    InputEl('slicer-pos-slider').value := IntToStr(Round((FSlicerSelStart / LFrames) * 1000.0));
  LRangeTxt := FormatClock(LStartSec) + ' → ' + FormatClock(LEndSec) + ' (' + FormatClock(LSelSec) + ')';
  if El('slicer-range-pill-text') <> nil then
    El('slicer-range-pill-text').textContent := LRangeTxt;
  if El('slicer-meta') <> nil then
    El('slicer-meta').textContent :=
      'Selection ' + LRangeTxt + ' of ' + FormatClock(LFrames / LRate) +
      IfThen(Length(FSlicerMarkers) > 0, ' · ' + IntToStr(Length(FSlicerMarkers)) + ' markers', '') +
      ' · Drag handles or tap waveform for context menu';
  DrawSlicerWaveform;
  SyncSlicerHandlesOverlay;
  DrawSlicerMinimap;
  DrawSlicerMarkers;
  // Paused/stopped transport immediately previews the NEW selection range
  SyncSlicerAuditionUI;
end;

procedure TStudioLearnWorkbench.LoadSlicerOverview;
var
  LUrl: String;
  LResp: TJSResponse;
  LData: TJSObject;
  LFrames: Double;
begin
  if (FSlicerEntry = nil) or not FOnline then Exit;
  LFrames := Max(1.0, JNum(FSlicerEntry, 'frame_count', 48000));
  LUrl := '/api/studio/library-waveform?revision=' + IntToStr(FDiscoveryRev) +
    '&entry=' + encodeURIComponent(JStr(FSlicerEntry, 'entry_id')) +
    '&snapshot=' + encodeURIComponent(JStr(FSlicerEntry, 'entry_snapshot_sha256')) +
    '&start=0&end=' + IntToStr(Trunc(LFrames)) + '&bins=160';
  try
    LResp := await(TJSResponse, ApiFetch(LUrl, 'GET', ''));
    if LResp.ok then
    begin
      LData := TJSObject(await(JSValue, LResp.json));
      if isArray(LData['bins']) then
        FSlicerOverviewBins := TJSArray(LData['bins'])
      else
        FSlicerOverviewBins := TJSArray.new;
      DrawSlicerMinimap;
    end;
  except
  end;
end;

procedure TStudioLearnWorkbench.DrawSlicerMinimap;
var
  LCanvas: TJSHTMLCanvasElement;
  Ctx: TJSCanvasRenderingContext2D;
  W, H, I, N: Integer;
  LMid, LX, LBarW, LMin, LMax, LFrames, LVS, LVE, LSS, LSE: Double;
  LBin: TJSObject;
  LSelEl, LViewEl, LLblEl: TJSElement;
begin
  if FSlicerEntry = nil then Exit;
  LFrames := Max(1.0, JNum(FSlicerEntry, 'frame_count', 48000));
  LCanvas := CanvasEl('slicer-minimap');
  if LCanvas <> nil then
  begin
    Ctx := TJSCanvasRenderingContext2D(LCanvas.getContext('2d'));
    W := LCanvas.width;
    H := LCanvas.height;
    LMid := H * 0.5;
    Ctx.fillStyle := '#070b13';
    Ctx.fillRect(0, 0, W, H);
    N := FSlicerOverviewBins.length;
    if N > 0 then
    begin
      LBarW := Max(1.5, W / N);
      Ctx.fillStyle := 'rgba(148, 163, 184, 0.55)';
      for I := 0 to N - 1 do
      begin
        LBin := TJSObject(FSlicerOverviewBins[I]);
        LMin := Max(-1.0, Min(1.0, JNum(LBin, 'min', 0)));
        LMax := Max(-1.0, Min(1.0, JNum(LBin, 'max', 0)));
        LX := (I / N) * W;
        Ctx.fillRect(LX, LMid - LMax * (H * 0.42), LBarW, Max(1.5, (LMax - LMin) * (H * 0.42)));
      end;
    end;
  end;

  LSS := Max(0.0, Min(100.0, (FSlicerSelStart / LFrames) * 100.0));
  LSE := Max(LSS + 0.5, Min(100.0, (FSlicerSelEnd / LFrames) * 100.0));
  LSelEl := El('slicer-minimap-sel');
  if LSelEl <> nil then
  begin
    TJSHTMLElement(LSelEl).style.setProperty('left', FormatFloat('0.00', LSS) + '%');
    TJSHTMLElement(LSelEl).style.setProperty('width', FormatFloat('0.00', Max(0.6, LSE - LSS)) + '%');
  end;

  LVS := Max(0.0, Min(100.0, (FSlicerViewStart / LFrames) * 100.0));
  LVE := Max(LVS + 1.0, Min(100.0, (FSlicerViewEnd / LFrames) * 100.0));
  LViewEl := El('slicer-minimap-view');
  if LViewEl <> nil then
  begin
    TJSHTMLElement(LViewEl).style.setProperty('left', FormatFloat('0.00', LVS) + '%');
    TJSHTMLElement(LViewEl).style.setProperty('width', FormatFloat('0.00', Max(1.5, LVE - LVS)) + '%');
  end;

  LLblEl := El('slicer-minimap-label');
  if LLblEl <> nil then
  begin
    if (LVE - LVS) >= 99.0 then
      LLblEl.textContent := 'Full Track · ' + FormatClock(LFrames / Max(1.0, JNum(FSlicerEntry, 'sample_rate', 48000)))
    else
      LLblEl.textContent := 'View ' + FormatClock(FSlicerViewStart / Max(1.0, JNum(FSlicerEntry, 'sample_rate', 48000))) +
        ' – ' + FormatClock(FSlicerViewEnd / Max(1.0, JNum(FSlicerEntry, 'sample_rate', 48000)));
  end;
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
    '&bins=200';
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
      SyncSlicerHandlesOverlay;
      DrawSlicerMinimap;
      DrawSlicerMarkers;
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

  N := FSlicerBins.length;
  if N > 0 then
  begin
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
end;

procedure TStudioLearnWorkbench.SyncSlicerHandlesOverlay;
var
  LStage, LOverlay, LBody, LLH, LRH, LTipL, LTipR: TJSElement;
  LSpan, LRate, LLPct, LRPct, LVisL, LVisR, LStageW, LLPx, LRPx: Double;
begin
  if FSlicerEntry = nil then Exit;
  LSpan := Max(1.0, FSlicerViewEnd - FSlicerViewStart);
  LRate := Max(1.0, JNum(FSlicerEntry, 'sample_rate', 48000));
  LLPct := ((FSlicerSelStart - FSlicerViewStart) / LSpan) * 100.0;
  LRPct := ((FSlicerSelEnd - FSlicerViewStart) / LSpan) * 100.0;
  LVisL := Max(0.0, Min(100.0, LLPct));
  LVisR := Max(LVisL, Min(100.0, LRPct));

  LStage := El('slicer-stage');
  if (LStage <> nil) and (LStage.getBoundingClientRect.width > 0) then
    LStageW := LStage.getBoundingClientRect.width
  else
    LStageW := 340.0;
  LLPx := (LVisL / 100.0) * LStageW;
  LRPx := (LVisR / 100.0) * LStageW;

  LOverlay := El('slicer-sel-overlay');
  if LOverlay <> nil then
  begin
    if (LRPx - LLPx) < 84.0 then LOverlay.classList.add('is-tight')
    else LOverlay.classList.remove('is-tight');
  end;

  LBody := El('slicer-sel-body');
  if LBody <> nil then
  begin
    if (LRPct <= 0.0) or (LLPct >= 100.0) then
      LBody.setAttribute('hidden', 'hidden')
    else
    begin
      LBody.removeAttribute('hidden');
      TJSHTMLElement(LBody).style.setProperty('left', FormatFloat('0.00', LVisL) + '%');
      TJSHTMLElement(LBody).style.setProperty('width', FormatFloat('0.00', Max(0.8, LVisR - LVisL)) + '%');
    end;
  end;

  LLH := El('slicer-handle-left');
  if LLH <> nil then
  begin
    if (LLPct < -3.0) or (LLPct > 103.0) then
      LLH.setAttribute('hidden', 'hidden')
    else
    begin
      LLH.removeAttribute('hidden');
      TJSHTMLElement(LLH).style.setProperty('left', FormatFloat('0.00', Max(0.0, Min(100.0, LLPct))) + '%');
      if LLPct < 14.0 then LLH.classList.add('tip-align-left') else LLH.classList.remove('tip-align-left');
      if LLPct > 86.0 then LLH.classList.add('tip-align-right') else LLH.classList.remove('tip-align-right');
    end;
  end;

  LRH := El('slicer-handle-right');
  if LRH <> nil then
  begin
    if (LRPct < -3.0) or (LRPct > 103.0) then
      LRH.setAttribute('hidden', 'hidden')
    else
    begin
      LRH.removeAttribute('hidden');
      TJSHTMLElement(LRH).style.setProperty('left', FormatFloat('0.00', Max(0.0, Min(100.0, LRPct))) + '%');
      if LRPct < 14.0 then LRH.classList.add('tip-align-left') else LRH.classList.remove('tip-align-left');
      if LRPct > 86.0 then LRH.classList.add('tip-align-right') else LRH.classList.remove('tip-align-right');
    end;
  end;

  LTipL := El('slicer-tip-left');
  if LTipL <> nil then LTipL.textContent := FormatClock(FSlicerSelStart / LRate);
  LTipR := El('slicer-tip-right');
  if LTipR <> nil then LTipR.textContent := FormatClock(FSlicerSelEnd / LRate);

  { B05: Keep ARIA slider value, bounds and human-readable time synchronized }
  if LLH <> nil then
  begin
    LLH.setAttribute('aria-valuemin', '0');
    LLH.setAttribute('aria-valuemax', FormatFloat('0.#', Max(0.0, (FSlicerSelEnd - LRate * 0.5) / LRate)));
    LLH.setAttribute('aria-valuenow', FormatFloat('0.#', FSlicerSelStart / LRate));
    LLH.setAttribute('aria-valuetext', FormatClock(FSlicerSelStart / LRate) + ' of ' +
      FormatClock(JNum(FSlicerEntry, 'frame_count', 48000) / LRate));
  end;
  if LRH <> nil then
  begin
    LRH.setAttribute('aria-valuemin', FormatFloat('0.#', (FSlicerSelStart + LRate * 0.5) / LRate));
    LRH.setAttribute('aria-valuemax', FormatFloat('0.#', JNum(FSlicerEntry, 'frame_count', 48000) / LRate));
    LRH.setAttribute('aria-valuenow', FormatFloat('0.#', FSlicerSelEnd / LRate));
    LRH.setAttribute('aria-valuetext', FormatClock(FSlicerSelEnd / LRate) + ' of ' +
      FormatClock(JNum(FSlicerEntry, 'frame_count', 48000) / LRate));
  end;
end;

procedure TStudioLearnWorkbench.HandleSlicerHandleKey(const AWhich: String; const AE: TJSEvent);
var
  LKe: TJSKeyboardEvent;
  LKey: String;
  LRate, LTotal, LStep, LMinSpan: Double;
  LChanged: Boolean;
begin
  if FSlicerEntry = nil then Exit;
  LKe := TJSKeyboardEvent(AE);
  LKey := LKe.key;
  LRate := Max(1.0, JNum(FSlicerEntry, 'sample_rate', 48000));
  LTotal := Max(LRate, JNum(FSlicerEntry, 'frame_count', 48000));
  LMinSpan := LRate * 0.5;
  if LKe.shiftKey then LStep := LRate * 10.0 else LStep := LRate * 1.0;
  LChanged := False;

  if (LKey = 'ArrowLeft') or (LKey = 'ArrowDown') then
  begin
    if AWhich = 'left' then
      FSlicerSelStart := Max(0.0, FSlicerSelStart - LStep)
    else
      FSlicerSelEnd := Max(FSlicerSelStart + LMinSpan, FSlicerSelEnd - LStep);
    LChanged := True;
  end
  else if (LKey = 'ArrowRight') or (LKey = 'ArrowUp') then
  begin
    if AWhich = 'left' then
      FSlicerSelStart := Min(FSlicerSelEnd - LMinSpan, FSlicerSelStart + LStep)
    else
      FSlicerSelEnd := Min(LTotal, FSlicerSelEnd + LStep);
    LChanged := True;
  end
  else if LKey = 'PageDown' then
  begin
    if AWhich = 'left' then
      FSlicerSelStart := Max(0.0, FSlicerSelStart - LRate * 10.0)
    else
      FSlicerSelEnd := Max(FSlicerSelStart + LMinSpan, FSlicerSelEnd - LRate * 10.0);
    LChanged := True;
  end
  else if LKey = 'PageUp' then
  begin
    if AWhich = 'left' then
      FSlicerSelStart := Min(FSlicerSelEnd - LMinSpan, FSlicerSelStart + LRate * 10.0)
    else
      FSlicerSelEnd := Min(LTotal, FSlicerSelEnd + LRate * 10.0);
    LChanged := True;
  end
  else if LKey = 'Home' then
  begin
    if AWhich = 'left' then FSlicerSelStart := 0.0
    else FSlicerSelEnd := Min(LTotal, FSlicerSelStart + LMinSpan);
    LChanged := True;
  end
  else if LKey = 'End' then
  begin
    if AWhich = 'left' then FSlicerSelStart := Max(0.0, FSlicerSelEnd - LMinSpan)
    else FSlicerSelEnd := LTotal;
    LChanged := True;
  end;

  if LChanged then
  begin
    AE.preventDefault;
    AE.stopPropagation;
    UpdateSlicerReadouts;
  end;
end;

procedure TStudioLearnWorkbench.DrawSlicerMarkers;
var
  LLayer: TJSElement;
  LPin: TJSHTMLButtonElement;
  LSpan, LRate, LPct, LF: Double;
  I: Integer;
  procedure BindMarkerPin(const ABtn: TJSElement; const AIdx: Integer; const AFrame: Double);
  begin
    Listen(ABtn, 'click', procedure(AE: TJSEvent)
    var
      LMe: TJSMouseEvent;
    begin
      AE.stopPropagation;
      LMe := TJSMouseEvent(AE);
      ShowSlicerContextPopover(LMe.clientX, LMe.clientY, AFrame, AIdx);
    end);
  end;
begin
  LLayer := El('slicer-markers-layer');
  if LLayer = nil then Exit;
  LLayer.innerHTML := '';
  if (FSlicerEntry = nil) or (Length(FSlicerMarkers) = 0) then Exit;
  LSpan := Max(1.0, FSlicerViewEnd - FSlicerViewStart);
  LRate := Max(1.0, JNum(FSlicerEntry, 'sample_rate', 48000));
  for I := 0 to High(FSlicerMarkers) do
  begin
    LF := FSlicerMarkers[I];
    LPct := ((LF - FSlicerViewStart) / LSpan) * 100.0;
    if (LPct < -1.0) or (LPct > 101.0) then Continue;
    LPin := TJSHTMLButtonElement(document.createElement('button'));
    LPin.setAttribute('type', 'button');
    LPin.className := 'slicer-marker-pin';
    LPin.style.setProperty('left', FormatFloat('0.00', Max(0.0, Min(100.0, LPct))) + '%');
    LPin.setAttribute('title', 'Marker ' + IntToStr(I + 1) + ' @ ' + FormatClock(LF / LRate) + ' — tap for actions');
    LPin.innerHTML := '<span class="slicer-marker-flag">M' + IntToStr(I + 1) + '</span><span class="slicer-marker-line"></span>';
    BindMarkerPin(LPin, I, LF);
    LLayer.appendChild(LPin);
  end;
end;

procedure TStudioLearnWorkbench.HideSlicerContextPopover;
begin
  FSlicerCtxFrame := -1;
  FSlicerCtxMarkerIdx := -1;
  if El('slicer-ctx-popover') <> nil then
    El('slicer-ctx-popover').setAttribute('hidden', 'hidden');
  if El('slicer-tap-cursor') <> nil then
    El('slicer-tap-cursor').setAttribute('hidden', 'hidden');
end;

procedure TStudioLearnWorkbench.ShowSlicerContextPopover(const AClientX, AClientY, AFrame: Double;
  const AMarkerIdx: Integer);
var
  LPop, LBtns, LStage, LCursor: TJSElement;
  LRect, LPopRect: TJSDOMRect;
  LRate, LFrames, LX, LPct, LClampedPx, LSpan: Double;
  procedure AddCtxAction(const ALabel, ACls: String; const AFn: TConfirmCallback);
  var
    LB: TJSHTMLButtonElement;
  begin
    LB := TJSHTMLButtonElement(document.createElement('button'));
    LB.setAttribute('type', 'button');
    LB.className := 'ctx-act-btn ' + ACls;
    LB.textContent := ALabel;
    Listen(LB, 'click', procedure(AE: TJSEvent)
    begin
      AE.stopPropagation;
      if Assigned(AFn) then AFn();
      HideSlicerContextPopover;
    end);
    LBtns.appendChild(LB);
  end;
begin
  if FSlicerEntry = nil then Exit;
  LPop := El('slicer-ctx-popover');
  LBtns := El('slicer-ctx-btns');
  LStage := El('slicer-stage');
  if (LPop = nil) or (LBtns = nil) or (LStage = nil) then Exit;

  LRate := Max(1.0, JNum(FSlicerEntry, 'sample_rate', 48000));
  LFrames := Max(1.0, JNum(FSlicerEntry, 'frame_count', 48000));
  FSlicerCtxFrame := Max(0.0, Min(LFrames, AFrame));
  FSlicerCtxMarkerIdx := AMarkerIdx;

  // Show crisp tap cursor needle at exact tapped frame on the waveform
  LCursor := El('slicer-tap-cursor');
  if LCursor <> nil then
  begin
    LSpan := Max(1.0, FSlicerViewEnd - FSlicerViewStart);
    LPct := Max(0.0, Min(100.0, ((FSlicerCtxFrame - FSlicerViewStart) / LSpan) * 100.0));
    TJSHTMLElement(LCursor).style.setProperty('left', FormatFloat('0.00', LPct) + '%');
    LCursor.removeAttribute('hidden');
  end;

  if El('slicer-ctx-time') <> nil then
    El('slicer-ctx-time').textContent :=
      IfThen(AMarkerIdx >= 0, 'Marker M' + IntToStr(AMarkerIdx + 1) + ' · ', 'At ') +
      FormatClock(FSlicerCtxFrame / LRate);

  LBtns.innerHTML := '';
  if AMarkerIdx >= 0 then
  begin
    AddCtxAction('Select → Next', 'is-primary', procedure
    var
      LNextF: Double;
    begin
      FSlicerSelStart := FSlicerCtxFrame;
      if (AMarkerIdx + 1 <= High(FSlicerMarkers)) and (FSlicerMarkers[AMarkerIdx + 1] > FSlicerCtxFrame) then
        LNextF := FSlicerMarkers[AMarkerIdx + 1]
      else
        LNextF := Min(LFrames, FSlicerCtxFrame + LRate * 30.0);
      FSlicerSelEnd := Max(FSlicerSelStart + LRate * 0.5, LNextF);
      UpdateSlicerReadouts;
    end);
    AddCtxAction('Set Start', '', procedure
    begin
      FSlicerSelStart := Min(FSlicerCtxFrame, Max(0.0, LFrames - LRate * 0.5));
      if FSlicerSelEnd <= FSlicerSelStart + LRate * 0.5 then
        FSlicerSelEnd := Min(LFrames, FSlicerSelStart + LRate * 30.0);
      UpdateSlicerReadouts;
    end);
    AddCtxAction('Set End', '', procedure
    begin
      FSlicerSelEnd := Max(FSlicerCtxFrame, LRate * 0.5);
      if FSlicerSelStart >= FSlicerSelEnd - LRate * 0.5 then
        FSlicerSelStart := Max(0.0, FSlicerSelEnd - LRate * 30.0);
      UpdateSlicerReadouts;
    end);
    AddCtxAction('▶ Play Here', '', procedure
    begin
      ToggleAuditionSlicer(FSlicerCtxFrame);
    end);
    AddCtxAction('Delete Mark', 'is-danger', procedure
    begin
      RemoveSlicerMarkerAt(AMarkerIdx);
    end);
  end
  else
  begin
    AddCtxAction('Set Start', 'is-primary', procedure
    begin
      FSlicerSelStart := Min(FSlicerCtxFrame, Max(0.0, LFrames - LRate * 0.5));
      if FSlicerSelEnd <= FSlicerSelStart + LRate * 0.5 then
        FSlicerSelEnd := Min(LFrames, FSlicerSelStart + LRate * 30.0);
      UpdateSlicerReadouts;
    end);
    AddCtxAction('Set End', 'is-primary', procedure
    begin
      FSlicerSelEnd := Max(FSlicerCtxFrame, LRate * 0.5);
      if FSlicerSelStart >= FSlicerSelEnd - LRate * 0.5 then
        FSlicerSelStart := Max(0.0, FSlicerSelEnd - LRate * 30.0);
      UpdateSlicerReadouts;
    end);
    AddCtxAction('+ Marker', '', procedure
    begin
      AddSlicerMarkerAt(FSlicerCtxFrame);
    end);
    AddCtxAction('▶ Play Here', '', procedure
    begin
      ToggleAuditionSlicer(FSlicerCtxFrame);
    end);
  end;

  LPop.removeAttribute('hidden');
  { Clamp floating placement strictly inside #slicer-stage-wrap width on desktop;
    on mobile (<=640px) CSS docks it full-width cleanly below the waveform! }
  LRect := LStage.getBoundingClientRect;
  if LRect.width <= 640.0 then
    TJSHTMLElement(LPop).style.removeProperty('left')
  else
  begin
    LPopRect := LPop.getBoundingClientRect;
    LX := AClientX - LRect.left;
    LClampedPx := Max(0.0, Min(Max(0.0, LRect.width - LPopRect.width), LX - LPopRect.width * 0.5));
    TJSHTMLElement(LPop).style.setProperty('left', FormatFloat('0', LClampedPx) + 'px');
  end;
end;

procedure TStudioLearnWorkbench.AddSlicerMarkerAt(const AFrame: Double);
var
  I, J: Integer;
  LTmp, LRate: Double;
begin
  if FSlicerEntry = nil then Exit;
  LRate := Max(1.0, JNum(FSlicerEntry, 'sample_rate', 48000));
  for I := 0 to High(FSlicerMarkers) do
    if Abs(FSlicerMarkers[I] - AFrame) < LRate * 0.25 then
    begin
      ShowToast('Marker already exists at ' + FormatClock(AFrame / LRate));
      Exit;
    end;
  I := Length(FSlicerMarkers);
  SetLength(FSlicerMarkers, I + 1);
  FSlicerMarkers[I] := AFrame;
  for I := 0 to High(FSlicerMarkers) - 1 do
    for J := I + 1 to High(FSlicerMarkers) do
      if FSlicerMarkers[J] < FSlicerMarkers[I] then
      begin
        LTmp := FSlicerMarkers[I];
        FSlicerMarkers[I] := FSlicerMarkers[J];
        FSlicerMarkers[J] := LTmp;
      end;
  UpdateSlicerReadouts;
  ShowToast('Dropped marker at ' + FormatClock(AFrame / LRate));
end;

procedure TStudioLearnWorkbench.RemoveSlicerMarkerAt(const AIdx: Integer);
var
  I: Integer;
begin
  if (AIdx < 0) or (AIdx > High(FSlicerMarkers)) then Exit;
  for I := AIdx to High(FSlicerMarkers) - 1 do
    FSlicerMarkers[I] := FSlicerMarkers[I + 1];
  SetLength(FSlicerMarkers, Length(FSlicerMarkers) - 1);
  UpdateSlicerReadouts;
end;

procedure TStudioLearnWorkbench.ZoomSlicerBy(const AFactor: Double; const AAnchorFrac: Double);
var
  LFrames, LRate, LCurSpan, LNewSpan, LAnchorFrame, LMinSpan: Double;
begin
  if FSlicerEntry = nil then Exit;
  LFrames := Max(1.0, JNum(FSlicerEntry, 'frame_count', 48000));
  LRate := Max(1.0, JNum(FSlicerEntry, 'sample_rate', 48000));
  LMinSpan := Min(LFrames, LRate * 2.0);
  LCurSpan := Max(LMinSpan, FSlicerViewEnd - FSlicerViewStart);
  LNewSpan := Max(LMinSpan, Min(LFrames, LCurSpan * AFactor));
  LAnchorFrame := FSlicerViewStart + AAnchorFrac * LCurSpan;
  FSlicerViewStart := Max(0.0, Min(LFrames - LNewSpan, LAnchorFrame - AAnchorFrac * LNewSpan));
  FSlicerViewEnd := Min(LFrames, FSlicerViewStart + LNewSpan);
  UpdateSlicerReadouts;
  ScheduleSlicerWaveformReload;
end;

procedure TStudioLearnWorkbench.ScheduleSlicerWaveformReload;
begin
  window.clearTimeout(FSlicerZoomTimer);
  FSlicerZoomTimer := window.setTimeout(procedure
  begin
    LoadSlicerWaveform;
  end, 140);
end;

procedure TStudioLearnWorkbench.PauseStagePlaybackIfPlaying;
var
  LAudio: TJSHTMLAudioElement;
begin
  LAudio := AudioEl('learn-result-audio');
  if (LAudio <> nil) and (not LAudio.paused) then
    LAudio.pause;
end;

procedure TStudioLearnWorkbench.PauseSlicerAuditionIfPlaying;
var
  LAudio: TJSHTMLAudioElement;
begin
  LAudio := AudioEl('slicer-audio');
  if (LAudio <> nil) and (not LAudio.paused) then
    LAudio.pause;
end;

procedure TStudioLearnWorkbench.StopSlicerAudition;
var
  LAudio: TJSHTMLAudioElement;
begin
  LAudio := AudioEl('slicer-audio');
  if LAudio <> nil then
  begin
    LAudio.pause;
    { Still connecting? Abort the stream entirely instead of leaving a dangling
      half-open request that could start playing later. }
    if (LAudio.src <> '') and (LAudio.readyState < 1) then
    begin
      ResetSlicerAudition;
      Exit;
    end;
    try
      LAudio.currentTime := 0;
    except
    end;
  end;
  FSlicerStopped := (LAudio <> nil) and (LAudio.src <> '');
  if El('slicer-playhead') <> nil then
    El('slicer-playhead').setAttribute('hidden', 'hidden');
  if InputEl('slicer-audition-seek') <> nil then
    InputEl('slicer-audition-seek').value := '0';
  SyncSlicerAuditionUI;
end;

procedure TStudioLearnWorkbench.ResetSlicerAudition;
var
  LAudio: TJSHTMLAudioElement;
begin
  Inc(FSlicerAudioSeq);
  LAudio := AudioEl('slicer-audio');
  if LAudio <> nil then
  begin
    LAudio.pause;
    if LAudio.src <> '' then
    begin
      LAudio.removeAttribute('src');
      try
        LAudio.load;
      except
      end;
    end;
  end;
  FSlicerAuditionKey := '';
  FSlicerAuditionSelKey := '';
  FSlicerAuditionLabel := '';
  FSlicerAuditionEntryId := '';
  FSlicerAuditionStartFrame := 0;
  FSlicerAuditionEndFrame := 0;
  FSlicerAuditionSec := 0;
  FSlicerStopped := False;
  FSlicerLoadError := False;
  if El('slicer-playhead') <> nil then
    El('slicer-playhead').setAttribute('hidden', 'hidden');
  if InputEl('slicer-audition-seek') <> nil then
    InputEl('slicer-audition-seek').value := '0';
  SyncSlicerAuditionUI;
end;

procedure TStudioLearnWorkbench.CloseSlicer;
begin
  ResetSlicerAudition;
  HideSlicerContextPopover;
  FSlicerEntry := nil;
  FSlicerMarkers := nil;
  if El('slicer-box') <> nil then El('slicer-box').setAttribute('hidden', 'hidden');
  DrawSamplesTree;
end;

procedure TStudioLearnWorkbench.ScrollToSlicer;
var
  LBox: TJSElement;
  LOpts: TJSObject;
begin
  LBox := El('slicer-box');
  if (LBox = nil) or LBox.hasAttribute('hidden') then Exit;
  LOpts := TJSObject.new;
  LOpts['behavior'] := 'smooth';
  LOpts['block'] := 'start';
  try
    TJSHTMLElement(LBox).scrollIntoView(LOpts);
  except
    TJSHTMLElement(LBox).scrollIntoView(True);
  end;
end;

function TStudioLearnWorkbench.SlicerSelectionKey: String;
var
  LRate, LFrames, LStart, LEnd: Double;
begin
  Result := '';
  if FSlicerEntry = nil then Exit;
  LRate := Max(1.0, JNum(FSlicerEntry, 'sample_rate', 48000));
  LFrames := Max(1.0, JNum(FSlicerEntry, 'frame_count', 48000));
  LStart := FSlicerSelStart;
  LEnd := Min(LFrames, FSlicerSelEnd);
  if LEnd <= LStart then
    LEnd := Min(LFrames, LStart + LRate * 10.0);
  Result := 'slicer:' + JStr(FSlicerEntry, 'entry_id') + ':' +
    IntToStr(Trunc(LStart)) + ':' + IntToStr(Trunc(LEnd));
end;

function TStudioLearnWorkbench.SlicerSelectionSeconds: Double;
var
  LRate, LFrames, LEnd: Double;
begin
  Result := 0;
  if FSlicerEntry = nil then Exit;
  LRate := Max(1.0, JNum(FSlicerEntry, 'sample_rate', 48000));
  LFrames := Max(1.0, JNum(FSlicerEntry, 'frame_count', 48000));
  LEnd := Min(LFrames, FSlicerSelEnd);
  if LEnd <= FSlicerSelStart then
    LEnd := Min(LFrames, FSlicerSelStart + LRate * 10.0);
  Result := Max(0.0, (LEnd - FSlicerSelStart) / LRate);
end;

function TStudioLearnWorkbench.SlicerSelectionLabel: String;
var
  LRate: Double;
begin
  Result := '';
  if FSlicerEntry = nil then Exit;
  LRate := Max(1.0, JNum(FSlicerEntry, 'sample_rate', 48000));
  Result := FormatClock(FSlicerSelStart / LRate) + ' → ' +
    FormatClock(FSlicerSelStart / LRate + SlicerSelectionSeconds) + ' · ' +
    EntryDisplayTitle(FSlicerEntry);
end;

procedure TStudioLearnWorkbench.SyncSlicerAuditionUI;
var
  LAudio: TJSHTMLAudioElement;
  LPlaying, LLoaded, LLoading, LEnded, LStale, LDurOk, LIsCur: Boolean;
  LBtn, LRow, LLabelEl, LClockEl: TJSElement;
  LSeek: TJSHTMLInputElement;
  LNodes: TJSNodeList;
  I: Integer;
  LKey, LSelKey, LState, LText: String;
begin
  LAudio := AudioEl('slicer-audio');
  LLoaded := (LAudio <> nil) and (LAudio.src <> '');
  LPlaying := LLoaded and (not LAudio.paused) and (not LAudio.ended) and (not FSlicerLoadError);
  LLoading := LPlaying and (LAudio.readyState < 3);
  LEnded := LLoaded and LAudio.ended;
  LDurOk := LLoaded and (not FSlicerLoadError) and MediaDurationOk(LAudio.duration);
  LSelKey := SlicerSelectionKey;
  { When nothing is playing and the selection changed since the last audition
    (or nothing was auditioned yet), the transport previews the NEW range so
    Play always plays exactly what the handles show. }
  LStale := (not LPlaying) and (LSelKey <> '') and
    ((not LLoaded) or (FSlicerAuditionKey = '') or (FSlicerAuditionSelKey <> LSelKey));
  if (LEnded or FSlicerStopped or FSlicerLoadError) and (El('slicer-playhead') <> nil) then
    El('slicer-playhead').setAttribute('hidden', 'hidden');

  LBtn := El('btn-slicer-audition');
  if LBtn <> nil then
  begin
    if LPlaying then LBtn.classList.add('playing')
    else LBtn.classList.remove('playing');
    if LLoading then LBtn.classList.add('is-loading')
    else LBtn.classList.remove('is-loading');
    if El('slicer-play-btn-text') <> nil then
      El('slicer-play-btn-text').textContent :=
        IfThen(LLoading, 'Loading…', IfThen(LPlaying, 'Pause', IfThen(LEnded, 'Replay', 'Play')));
  end;
  if El('btn-slicer-stop') <> nil then
    TJSHTMLButtonElement(El('btn-slicer-stop')).disabled :=
      LStale or (not LLoaded) or (FSlicerStopped and not LPlaying);

  LLabelEl := El('slicer-audition-label');
  LClockEl := El('slicer-audition-clock');
  LSeek := InputEl('slicer-audition-seek');
  if LStale then
  begin
    if LLabelEl <> nil then LLabelEl.textContent := 'Ready · ' + SlicerSelectionLabel;
    if LClockEl <> nil then LClockEl.textContent := '00:00 / ' + FormatClock(SlicerSelectionSeconds);
    if LSeek <> nil then
    begin
      LSeek.value := '0';
      LSeek.disabled := True;
    end;
    if El('slicer-playhead') <> nil then El('slicer-playhead').setAttribute('hidden', 'hidden');
  end
  else
  begin
    if FSlicerLoadError then LState := 'Couldn''t load audio'
    else if LLoading then LState := IfThen(LAudio.currentTime > 0, 'Buffering', 'Loading')
    else if LPlaying then LState := 'Playing'
    else if LEnded then LState := 'Finished'
    else if FSlicerStopped then LState := 'Stopped'
    else if LLoaded and (LAudio.currentTime > 0) then LState := 'Paused'
    else LState := 'Ready';
    if (LLabelEl <> nil) and (FSlicerAuditionLabel <> '') then
    begin
      LText := LState + ' · ' + FSlicerAuditionLabel;
      if FSlicerLoadError then LText := LText + ' — press Play to retry';
      LLabelEl.textContent := LText;
    end
    else if LLabelEl <> nil then
      LLabelEl.textContent := 'Ready to audition selection';
    if LClockEl <> nil then
    begin
      if LDurOk then
        LClockEl.textContent := FormatClock(LAudio.currentTime) + ' / ' + FormatClock(LAudio.duration)
      else if LLoaded and (not FSlicerLoadError) then
        LClockEl.textContent := FormatClock(LAudio.currentTime) + ' / ' + FormatClock(FSlicerAuditionSec)
      else
        LClockEl.textContent := '00:00 / ' + FormatClock(FSlicerAuditionSec);
    end;
    if LSeek <> nil then
    begin
      LSeek.disabled := not LDurOk;
      if LDurOk and (not FSlicerSeeking) then
        LSeek.value := IntToStr(Round(Max(0.0, Min(1.0, LAudio.currentTime / LAudio.duration)) * 1000.0))
      else if not LDurOk then
        LSeek.value := '0';
    end;
  end;

  // Sync Play/Pause icons across every Source & Child Clip row in Samples tree
  LNodes := document.querySelectorAll('[data-audition-key]');
  for I := 0 to LNodes.length - 1 do
  begin
    LBtn := TJSElement(LNodes.item(I));
    LKey := LBtn.getAttribute('data-audition-key');
    LRow := LBtn.parentElement;
    LIsCur := LLoaded and (LKey <> '') and (LKey = FSlicerAuditionKey);
    if LIsCur and LPlaying then
    begin
      LBtn.classList.add('is-playing');
      if LLoading then LBtn.classList.add('is-loading') else LBtn.classList.remove('is-loading');
      LBtn.innerHTML := SvgIcon('pause');
      LBtn.setAttribute('title', IfThen(LLoading, 'Loading… (tap to cancel)', 'Pause'));
      LBtn.setAttribute('aria-label', 'Pause');
      if LRow <> nil then
      begin
        LRow.classList.add('is-audition-playing');
        LRow.classList.remove('is-audition-paused');
      end;
    end
    else
    begin
      LBtn.classList.remove('is-playing');
      LBtn.classList.remove('is-loading');
      LBtn.innerHTML := SvgIcon('play');
      LBtn.setAttribute('title', IfThen(LIsCur and (not FSlicerStopped) and (not LEnded) and
        (LAudio.currentTime > 0), 'Resume', 'Play'));
      LBtn.setAttribute('aria-label', 'Play');
      if LRow <> nil then
      begin
        LRow.classList.remove('is-audition-playing');
        // Subtle marker for the paused (resumable) row; Stop clears it entirely
        if LIsCur and (not FSlicerStopped) and (not LEnded) and (not FSlicerLoadError) and
           (LAudio.currentTime > 0) then
          LRow.classList.add('is-audition-paused')
        else
          LRow.classList.remove('is-audition-paused');
      end;
    end;
  end;
end;

procedure TStudioLearnWorkbench.ToggleAuditionSlicer(const AStartFrameOverride: Double);
var
  LAudio: TJSHTMLAudioElement;
  LRate, LFrames, LStart, LEnd: Double;
  LUrl, LLabel, LKey, LEntryId, LSelKey: String;
  LLoaded: Boolean;
begin
  if (FSlicerEntry = nil) or not FOnline then Exit;
  LAudio := AudioEl('slicer-audio');
  LEntryId := JStr(FSlicerEntry, 'entry_id');
  LRate := Max(1.0, JNum(FSlicerEntry, 'sample_rate', 48000));
  LFrames := Max(1.0, JNum(FSlicerEntry, 'frame_count', 48000));
  LSelKey := SlicerSelectionKey;
  LLoaded := (LAudio <> nil) and (LAudio.src <> '') and (not FSlicerLoadError);

  if AStartFrameOverride < 0 then
  begin
    // 1. Anything audible (or connecting) in Samples -> the main button pauses it
    if LLoaded and (not LAudio.paused) and (not LAudio.ended) then
    begin
      LAudio.pause;
      SyncSlicerAuditionUI;
      Exit;
    end;
    { 2. Same audition and selection unchanged since it started -> resume from the
         exact paused position, or restart cleanly from 00:00 after Stop/end. }
    if LLoaded and (FSlicerAuditionKey <> '') and (FSlicerAuditionSelKey = LSelKey) then
    begin
      if LAudio.ended or FSlicerStopped then
      begin
        try LAudio.currentTime := 0; except end;
      end;
      FSlicerStopped := False;
      PauseStagePlaybackIfPlaying;
      try
        TLearnAudio(LAudio).play;
      except
      end;
      SyncSlicerAuditionUI;
      Exit;
    end;
    // 3. Otherwise stream the current selection fresh
  end;

  if AStartFrameOverride >= 0 then
    LStart := Max(0.0, Min(LFrames - LRate * 0.5, AStartFrameOverride))
  else
    LStart := FSlicerSelStart;
  { Stream the EXACT full selection via zero-copy HTTP 206 Range streaming —
    no arbitrary 28-second cap even for 20-minute or 2-hour selections! }
  if (AStartFrameOverride >= 0) and (AStartFrameOverride >= FSlicerSelEnd) then
    LEnd := LFrames
  else
    LEnd := Min(LFrames, FSlicerSelEnd);
  if LEnd <= LStart then
    LEnd := Min(LFrames, LStart + LRate * 10.0);

  if AStartFrameOverride >= 0 then
    LKey := 'slicerat:' + LEntryId + ':' + IntToStr(Trunc(LStart)) + ':' + IntToStr(Trunc(LEnd))
  else
    LKey := LSelKey;

  FSlicerAuditionKey := LKey;
  FSlicerAuditionEntryId := LEntryId;
  FSlicerAuditionStartFrame := LStart;
  FSlicerAuditionEndFrame := LEnd;
  FSlicerAuditionSec := (LEnd - LStart) / LRate;
  LUrl := '/api/studio/library-audio?revision=' + IntToStr(FDiscoveryRev) +
    '&entry=' + encodeURIComponent(LEntryId) +
    '&snapshot=' + encodeURIComponent(JStr(FSlicerEntry, 'entry_snapshot_sha256')) +
    '&start=' + IntToStr(Trunc(LStart)) +
    '&end=' + IntToStr(Trunc(LEnd));
  LLabel := FormatClock(LStart / LRate) + ' → ' + FormatClock(LEnd / LRate) +
    ' · ' + EntryDisplayTitle(FSlicerEntry);
  LoadAudioViaFetch(False, LUrl, LLabel, True);
end;

procedure TStudioLearnWorkbench.AuditionSlicerRange;
begin
  ToggleAuditionSlicer(-1);
end;

procedure TStudioLearnWorkbench.ToggleAuditionSource(const AEntry: TJSObject);
var
  LAudio: TJSHTMLAudioElement;
  LId, LKey, LUrl, LLabel, LSel: String;
  LRate, LFrames, LEnd, LBeforeTop: Double;
  LAnchor: TJSElement;
begin
  if (AEntry = nil) or not FOnline then Exit;
  LId := JStr(AEntry, 'entry_id');
  LKey := 'source:' + LId;
  LAudio := AudioEl('slicer-audio');

  if (LAudio <> nil) and (LAudio.src <> '') and (not FSlicerLoadError) and (FSlicerAuditionKey = LKey) then
  begin
    if LAudio.paused or LAudio.ended then
    begin
      if LAudio.ended or FSlicerStopped then
      begin
        try LAudio.currentTime := 0; except end;
      end;
      FSlicerStopped := False;
      FSlicerAuditionSelKey := SlicerSelectionKey;
      PauseStagePlaybackIfPlaying;
      try
        TLearnAudio(LAudio).play;
      except
      end;
    end
    else
      LAudio.pause;
    SyncSlicerAuditionUI;
    Exit;
  end;

  { First preview with the slicer closed: open this recording in the slicer so the
    shared Stop / Seek transport is available, while keeping the tapped row
    pinned under the finger (no layout jump on mobile). }
  if FSlicerEntry = nil then
  begin
    LSel := '[data-audition-key="' + LKey + '"]';
    LBeforeTop := -1.0e9;
    if Pos('"', LId) = 0 then
    begin
      LAnchor := document.querySelector(LSel);
      if LAnchor <> nil then LBeforeTop := LAnchor.getBoundingClientRect.top;
    end;
    OpenTrackInSlicer(AEntry);
    if LBeforeTop > -1.0e8 then
    begin
      LAnchor := document.querySelector(LSel);
      if LAnchor <> nil then
        window.scrollBy(0, Round(LAnchor.getBoundingClientRect.top - LBeforeTop));
    end;
  end;

  LRate := Max(1.0, JNum(AEntry, 'sample_rate', 48000));
  LFrames := Max(1.0, JNum(AEntry, 'frame_count', 48000));
  LEnd := LFrames;
  FSlicerAuditionKey := LKey;
  FSlicerAuditionEntryId := LId;
  FSlicerAuditionStartFrame := 0;
  FSlicerAuditionEndFrame := LEnd;
  FSlicerAuditionSec := LEnd / LRate;
  LUrl := '/api/studio/library-audio?revision=' + IntToStr(FDiscoveryRev) +
    '&entry=' + encodeURIComponent(LId) +
    '&snapshot=' + encodeURIComponent(JStr(AEntry, 'entry_snapshot_sha256')) +
    '&start=0&end=' + IntToStr(Trunc(LEnd));
  LLabel := 'Full source · ' + EntryDisplayTitle(AEntry);
  LoadAudioViaFetch(False, LUrl, LLabel, True);
end;

procedure TStudioLearnWorkbench.ToggleAuditionClip(const AClip: TJSObject);
var
  LAudio: TJSHTMLAudioElement;
  LRec, LMeta, LParent: TJSObject;
  LId, LKey, LLabel, LDisp, LSel: String;
  LRate, LBeforeTop: Double;
  LAnchor: TJSElement;
begin
  if (AClip = nil) or not FOnline then Exit;
  LId := JStr(AClip, 'clip_id');
  LKey := 'clip:' + LId;
  LAudio := AudioEl('slicer-audio');

  if (LAudio <> nil) and (LAudio.src <> '') and (not FSlicerLoadError) and (FSlicerAuditionKey = LKey) then
  begin
    if LAudio.paused or LAudio.ended then
    begin
      if LAudio.ended or FSlicerStopped then
      begin
        try LAudio.currentTime := 0; except end;
      end;
      FSlicerStopped := False;
      FSlicerAuditionSelKey := SlicerSelectionKey;
      PauseStagePlaybackIfPlaying;
      try
        TLearnAudio(LAudio).play;
      except
      end;
    end
    else
      LAudio.pause;
    SyncSlicerAuditionUI;
    Exit;
  end;

  LRec := TJSObject(AClip['recipe']);
  LMeta := TJSObject(AClip['parent_metadata']);
  // Slicer closed: open the clip's parent recording (row stays pinned in place)
  if FSlicerEntry = nil then
  begin
    LParent := FindEntryById(JStr(LRec, 'parent_id', ''));
    if LParent <> nil then
    begin
      LSel := '[data-audition-key="' + LKey + '"]';
      LBeforeTop := -1.0e9;
      if Pos('"', LId) = 0 then
      begin
        LAnchor := document.querySelector(LSel);
        if LAnchor <> nil then LBeforeTop := LAnchor.getBoundingClientRect.top;
      end;
      OpenTrackInSlicer(LParent);
      if LBeforeTop > -1.0e8 then
      begin
        LAnchor := document.querySelector(LSel);
        if LAnchor <> nil then
          window.scrollBy(0, Round(LAnchor.getBoundingClientRect.top - LBeforeTop));
      end;
    end;
  end;

  LRate := Max(1.0, JNum(LRec, 'sample_rate', 48000));
  FSlicerAuditionKey := LKey;
  FSlicerAuditionEntryId := JStr(LRec, 'parent_id', '');
  FSlicerAuditionStartFrame := JNum(LRec, 'start_frame', 0);
  FSlicerAuditionEndFrame := JNum(LRec, 'end_frame', 48000);
  FSlicerAuditionSec := Max(0.0, (FSlicerAuditionEndFrame - FSlicerAuditionStartFrame) / LRate);
  LDisp := Trim(JStr(AClip, 'label', ''));
  if LDisp = '' then LDisp := JStr(LMeta, 'title', 'Saved clip');
  LLabel := 'Clip · ' + LDisp;
  LoadAudioViaFetch(False, '/api/studio/clip-audio?id=' + encodeURIComponent(LId), LLabel, True);
end;

procedure TStudioLearnWorkbench.SaveCurrentSlicerClip;
var
  LBody, LData: TJSObject;
  LResp: TJSResponse;
  LRate, LFrames: Double;
  LEntryId, LLabel, LTags, LErr: String;
  LBtn: TJSHTMLButtonElement;
begin
  if (FSlicerEntry = nil) or not FOnline then
  begin
    ShowToast('Open a recording in the Clip Slicer first.', True);
    Exit;
  end;
  LRate := Max(1.0, JNum(FSlicerEntry, 'sample_rate', 48000));
  LFrames := Max(1.0, JNum(FSlicerEntry, 'frame_count', 48000));
  if (FSlicerSelEnd - FSlicerSelStart) > LRate * 300.0 then
  begin
    ShowToast('Direct clip save supports up to 5 minutes — shorten selection or send to Styles directly.', True);
    Exit;
  end;
  LEntryId := JStr(FSlicerEntry, 'entry_id');
  LLabel := '';
  if InputEl('slicer-clip-label') <> nil then LLabel := Trim(InputEl('slicer-clip-label').value);
  LTags := '';
  if InputEl('slicer-tags') <> nil then LTags := Trim(InputEl('slicer-tags').value);

  LBody := TJSObject.new;
  LBody['kind'] := 'library';
  LBody['id'] := LEntryId;
  LBody['snapshot_sha256'] := JStr(FSlicerEntry, 'entry_snapshot_sha256');
  LBody['discovery_revision'] := FDiscoveryRev;
  LBody['title'] := JStr(FSlicerEntry, 'collection_name', 'track') + ' / ' + EntryDisplayTitle(FSlicerEntry);
  LBody['sample_rate'] := Trunc(LRate);
  LBody['frame_count'] := Trunc(LFrames);
  LBody['start_frame'] := Trunc(FSlicerSelStart);
  LBody['end_frame'] := Trunc(FSlicerSelEnd);
  LBody['label'] := LLabel;
  LBody['classifications'] := SplitTagsToJson(LTags);

  LBtn := TJSHTMLButtonElement(El('btn-slicer-save-clip'));
  if LBtn <> nil then LBtn.disabled := True;
  SetSlicerNotice('Saving lossless clip…', False);
  try
    LResp := await(TJSResponse, ApiFetch('/api/studio/clip-save', 'POST', TJSJSON.stringify(LBody)));
    if not LResp.ok then
    begin
      LErr := Trim(String(await(JSValue, LResp.text)));
      SetSlicerNotice('Save clip failed: ' + IfThen(LErr <> '', LErr, 'HTTP ' + IntToStr(LResp.status)), False);
      ShowToast('Save clip failed: ' + IfThen(LErr <> '', LErr, 'HTTP ' + IntToStr(LResp.status)), True);
      Exit;
    end;
    LData := TJSObject(await(JSValue, LResp.json));
    SetSlicerNotice('', False);
    FExpandedSources[LEntryId] := True;
    if InputEl('slicer-clip-label') <> nil then InputEl('slicer-clip-label').value := '';
    ShowToast('Saved clip ' + IfThen(LLabel <> '', '"' + LLabel + '" ', '') +
      '(' + FormatClock((FSlicerSelEnd - FSlicerSelStart) / LRate) + ')!');
    RefreshAll;
  except
    on E: Exception do
    begin
      SetSlicerNotice('Save clip error: ' + E.Message, False);
      ShowToast('Save clip error: ' + E.Message, True);
    end;
  end;
  if LBtn <> nil then LBtn.disabled := False;
end;

procedure TStudioLearnWorkbench.OpenCurrentSlicerXRay;
var
  LEntryId, LSnap, LUrl, LTitle: String;
  LRate: Double;
begin
  if (FSlicerEntry = nil) or (FClipXRay = nil) then
  begin
    ShowToast('Open a recording in the Clip Slicer first.', True);
    Exit;
  end;
  LEntryId := JStr(FSlicerEntry, 'entry_id');
  LSnap := JStr(FSlicerEntry, 'entry_snapshot_sha256');
  LRate := Max(1.0, JNum(FSlicerEntry, 'sample_rate', 48000));
  if (FSlicerSelEnd - FSlicerSelStart) > LRate * 120.0 then
  begin
    ShowToast('Clip X-Ray supports selections up to 2 minutes (120s). Trim the handles and retry.', True);
    Exit;
  end;
  LUrl := '/api/studio/library-audio?revision=' + IntToStr(FDiscoveryRev) +
    '&entry=' + encodeURIComponent(LEntryId) +
    '&snapshot=' + encodeURIComponent(LSnap) +
    '&start=' + IntToStr(Trunc(FSlicerSelStart)) +
    '&end=' + IntToStr(Trunc(FSlicerSelEnd));
  LTitle := EntryDisplayTitle(FSlicerEntry) + ' (' +
    FormatClock(FSlicerSelStart / LRate) + '–' + FormatClock(FSlicerSelEnd / LRate) + ')';
  FClipXRay.OpenForSlice(FDiscoveryRev, LEntryId, LSnap,
    FSlicerSelStart, FSlicerSelEnd, LUrl, LTitle);
end;

procedure TStudioLearnWorkbench.ApplyXRayBpm(const ABpm: Integer);
var
  LInp: TJSHTMLInputElement;
begin
  LInp := InputEl('bulk-tempo-bpm');
  if LInp = nil then LInp := InputEl('learn-tempo');
  if LInp <> nil then LInp.value := IntToStr(ABpm);
  ShowToast('Verified ' + IntToStr(ABpm) + ' BPM ready for Learn.');
end;

function TStudioLearnWorkbench.XRayApiFetch(const AUrl, AMethod, ABody: String): TJSPromise;
begin
  Result := TJSPromise(ApiFetch(AUrl, AMethod, ABody));
end;

function TStudioLearnWorkbench.MakeSlicerQueueEntry(const AWholeTrack: Boolean): TQueueEntry;
var
  LLab: String;
begin
  Result := Default(TQueueEntry);
  if FSlicerEntry = nil then Exit;
  Result.Kind := 'library';
  Result.Id := JStr(FSlicerEntry, 'entry_id');
  Result.SnapshotSha := JStr(FSlicerEntry, 'entry_snapshot_sha256');
  Result.DiscoveryRev := FDiscoveryRev;
  LLab := '';
  if (not AWholeTrack) and (InputEl('slicer-clip-label') <> nil) then
    LLab := Trim(InputEl('slicer-clip-label').value);
  Result.Title := IfThen(LLab <> '', LLab + ' · ', '') +
    JStr(FSlicerEntry, 'collection_name', 'track') + ' / ' + EntryDisplayTitle(FSlicerEntry);
  Result.SampleRate := Trunc(JNum(FSlicerEntry, 'sample_rate', 48000));
  Result.FrameCount := JNum(FSlicerEntry, 'frame_count', 48000);
  Result.Influence := 4;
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
  if InputEl('slicer-tags') <> nil then
    Result.Categories := Trim(InputEl('slicer-tags').value)
  else
    Result.Categories := '';
  if Result.Categories = '' then
    Result.Categories := StringReplace(JStr(FSlicerEntry, 'collection_name', 'style'), '-', ' ', [rfReplaceAll]);
end;

procedure TStudioLearnWorkbench.AddSlicerToQueue(const AWholeTrack: Boolean);
var
  LEnt: TQueueEntry;
begin
  if FSlicerEntry = nil then Exit;
  LEnt := MakeSlicerQueueEntry(AWholeTrack);
  AddItemToBulkBasket(LEnt, False);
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
    ABass := 'cello-bass'; AChords := 'bowed-strings'; ALead := 'solo-violin';
    ALevels := TJSArray.new(80, 82, 84, 0, 0, 0);
  end
  else if LPal = 'orchestral_winds' then
  begin
    ABass := 'bassoon'; AChords := 'french-horn'; ALead := 'concert-flute';
    ALevels := TJSArray.new(80, 80, 84, 62, 54, 46);
  end
  else if LPal = 'baroque_harpsichord' then
  begin
    ABass := 'cello-bass'; AChords := 'harpsichord'; ALead := 'oboe';
    ALevels := TJSArray.new(80, 78, 84, 0, 0, 0);
  end
  else if LPal = 'jazz_quartet' then
  begin
    ABass := 'upright-bass'; AChords := 'jazz-guitar'; ALead := 'tenor-sax';
    ALevels := TJSArray.new(84, 78, 84, 72, 68, 62);
  end
  else if LPal = 'jazz_organ_trio' then
  begin
    ABass := 'upright-bass'; AChords := 'hammond-organ'; ALead := 'muted-trumpet';
    ALevels := TJSArray.new(82, 80, 82, 72, 68, 58);
  end
  else if LPal = 'funk_clav' then
  begin
    ABass := 'slap-bass'; AChords := 'clavinet'; ALead := 'alto-sax';
    ALevels := TJSArray.new(88, 82, 82, 84, 80, 56);
  end
  else if LPal = 'stoner' then
  begin
    ABass := 'picked-rock-bass'; AChords := 'crunch-guitar'; ALead := 'fuzz-guitar';
    ALevels := TJSArray.new(88, 84, 78, 88, 84, 62);
  end
  else if LPal = 'clean_guitar' then
  begin
    ABass := 'fingered-ebass'; AChords := 'clean-guitar'; ALead := 'plucked-string';
    ALevels := TJSArray.new(84, 84, 74, 82, 76, 52);
  end
  else if LPal = 'folk_bluegrass' then
  begin
    ABass := 'upright-bass'; AChords := 'acoustic-guitar'; ALead := 'folk-fiddle';
    ALevels := TJSArray.new(84, 82, 84, 66, 62, 48);
  end
  else if LPal = 'classical_nylon' then
  begin
    ABass := 'upright-bass'; AChords := 'nylon-guitar'; ALead := 'concert-harp';
    ALevels := TJSArray.new(80, 84, 82, 44, 40, 34);
  end
  else if LPal = 'japan_gagaku' then
  begin
    ABass := 'taiko-pitched'; AChords := 'sho'; ALead := 'hichiriki';
    ALevels := TJSArray.new(80, 84, 80, 74, 64, 48);
  end
  else if LPal = 'japan_koto_flute' then
  begin
    ABass := 'biwa'; AChords := 'koto'; ALead := 'shakuhachi';
    ALevels := TJSArray.new(80, 84, 84, 66, 60, 48);
  end
  else if LPal = 'native_americas' then
  begin
    ABass := 'powwow-drum'; AChords := 'appalachian-dulcimer'; ALead := 'cedar-flute';
    ALevels := TJSArray.new(82, 78, 86, 76, 64, 52);
  end
  else if LPal = 'andean_folk' then
  begin
    ABass := 'guitarron'; AChords := 'charango'; ALead := 'quena';
    ALevels := TJSArray.new(84, 80, 84, 72, 66, 52);
  end
  else if LPal = 'americas_quirky' then
  begin
    ABass := 'jaw-harp'; AChords := 'banjo'; ALead := 'kazoo';
    ALevels := TJSArray.new(84, 82, 82, 74, 68, 52);
  end
  else if LPal = 'didgeridoo_drone' then
  begin
    ABass := 'didgeridoo'; AChords := 'handpan'; ALead := 'bansuri';
    ALevels := TJSArray.new(86, 82, 80, 74, 66, 52);
  end
  else if LPal = 'south_asian' then
  begin
    ABass := 'tabla-pitched'; AChords := 'sitar'; ALead := 'bansuri';
    ALevels := TJSArray.new(82, 84, 82, 74, 70, 50);
  end
  else if LPal = 'middle_east' then
  begin
    ABass := 'oud'; AChords := 'oud'; ALead := 'duduk';
    ALevels := TJSArray.new(78, 82, 86, 72, 66, 50);
  end
  else if LPal = 'west_african' then
  begin
    ABass := 'balafon'; AChords := 'kora'; ALead := 'kalimba';
    ALevels := TJSArray.new(82, 84, 82, 78, 74, 58);
  end
  else if LPal = 'gamelan_ensemble' then
  begin
    ABass := 'gamelan-metallophone'; AChords := 'handpan'; ALead := 'shinobue';
    ALevels := TJSArray.new(80, 82, 84, 72, 66, 54);
  end
  else if LPal = 'choir_ethereal' then
  begin
    ABass := 'overtone-chant'; AChords := 'choir-aah'; ALead := 'choir-ooh';
    ALevels := TJSArray.new(78, 86, 82, 34, 24, 24);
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
    ABass := 'sub-bass'; AChords := 'glass-pad'; ALead := 'electric-piano';
    ALevels := TJSArray.new(76, 88, 54, 34, 26, 18);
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
  const AFilterLabel: String; const ABaseStyleId: String;
  const ABaseStyleWeight: Integer; const ABaseStyleSound: Boolean;
  const AAutoSaveStyleName: String; const AFromLearnPopover: Boolean);
var
  LProjWrite, LSavedProj, LJobWrite, LInst, LRespObj, LEvoMg: TJSObject;
  LLevels: TJSArray;
  LResp: TJSResponse;
  LProjId, LJobId, LP0, LP1, LP2, LTrimBase, LTrimAutoSave, LPercKit, LOrchMode, LAuxPerc, LPhysQual, LVocalMode, LVocalGuide: String;
  LDurSec, LSeed, LBpm, LTonic, LBaseWeight, LEvoSteps, LAdaptPct: Integer;
  LAdaptEnabled, LIsoAnyEnabled, LPhysStrOn, LPhysDrumOn, LVocalMuted: Boolean;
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
  { Snapshot ALL job settings and auto-save style name synchronously before the
    first await so concurrent poll ticks or rapid second submissions can never
    cross wires between parallel jobs. }
  LTrimBase := Trim(ABaseStyleId);
  LTrimAutoSave := Trim(AAutoSaveStyleName);
  LBaseWeight := Max(10, Min(90, ABaseStyleWeight));
  LDurSec := ReadDurationSeconds('learn-duration', 'learn-duration-custom', 32);
  if (InputEl('bulk-seed') <> nil) and (StrToIntDef(InputEl('bulk-seed').value, 0) > 0) then
    LSeed := StrToIntDef(InputEl('bulk-seed').value, 2026)
  else
    LSeed := StrToIntDef(InputEl('ctrl-seed').value, 2026);
  LBpm := Max(60, Min(200, StrToIntDef(InputEl('ctrl-bpm').value, 116)));
  LTonic := Max(0, Min(11, StrToIntDef(SelectEl('ctrl-tonic').value, 0)));
  LEvoSteps := 0;
  if InputEl('bulk-evolution') <> nil then
    LEvoSteps := Max(0, Min(10, StrToIntDef(InputEl('bulk-evolution').value, 0)));
  LPercKit := 'auto';
  if SelectEl('learn-drum-kit') <> nil then
    LPercKit := LowerCase(Trim(SelectEl('learn-drum-kit').value));
  LOrchMode := 'auto';
  if SelectEl('learn-orch-mode') <> nil then
    LOrchMode := LowerCase(Trim(SelectEl('learn-orch-mode').value));
  LAuxPerc := 'auto';
  if SelectEl('learn-aux-perc') <> nil then
    LAuxPerc := LowerCase(Trim(SelectEl('learn-aux-perc').value));
  LPhysQual := 'studio';
  LPhysStrOn := True;
  LPhysDrumOn := True;
  LVocalMode := 'include';
  LVocalGuide := 'vocal-guide-ooh';
  LVocalMuted := False;
  if AFromLearnPopover then
  begin
    if SelectEl('learn-pop-phys-quality') <> nil then
      LPhysQual := LowerCase(Trim(SelectEl('learn-pop-phys-quality').value));
    if InputEl('learn-pop-phys-strings') <> nil then
      LPhysStrOn := InputEl('learn-pop-phys-strings').checked;
    if InputEl('learn-pop-phys-drums') <> nil then
      LPhysDrumOn := InputEl('learn-pop-phys-drums').checked;
    if SelectEl('learn-pop-vocal-mode') <> nil then
      LVocalMode := LowerCase(Trim(SelectEl('learn-pop-vocal-mode').value));
    if SelectEl('learn-pop-vocal-guide') <> nil then
      LVocalGuide := LowerCase(Trim(SelectEl('learn-pop-vocal-guide').value));
    if InputEl('learn-pop-vocal-muted') <> nil then
      LVocalMuted := InputEl('learn-pop-vocal-muted').checked;
  end
  else
  begin
    if SelectEl('bulk-vocal-mode') <> nil then
      LVocalMode := LowerCase(Trim(SelectEl('bulk-vocal-mode').value));
    if SelectEl('bulk-vocal-guide') <> nil then
      LVocalGuide := LowerCase(Trim(SelectEl('bulk-vocal-guide').value));
  end;
  if AFromLearnPopover then
  begin
    LAdaptEnabled := (InputEl('learn-pop-adapt-enabled') <> nil) and InputEl('learn-pop-adapt-enabled').checked;
    LAdaptPct := 0;
    if LAdaptEnabled and (InputEl('learn-pop-adapt-pct') <> nil) then
      LAdaptPct := Max(0, Min(100, StrToIntDef(InputEl('learn-pop-adapt-pct').value, 55)));
  end
  else
  begin
    LAdaptEnabled := (InputEl('bulk-adapt-enabled') <> nil) and InputEl('bulk-adapt-enabled').checked;
    LAdaptPct := 0;
    if LAdaptEnabled and (InputEl('bulk-adapt-pct') <> nil) then
      LAdaptPct := Max(0, Min(100, StrToIntDef(InputEl('bulk-adapt-pct').value, 55)));
  end;
  LEvoMg := nil;
  { Only read Learn Options modal Part & Learned-Layer Isolation checkboxes when
    launched from that modal; Bulk Learn Styles trains full-band styles cleanly
    without leaking hidden modal debug toggles! }
  if AFromLearnPopover then
  begin
    LIsoAnyEnabled := False;
    if not ReadIsolationMultiGraph('learn-part-', 'learn-layer-', LEvoMg, LIsoAnyEnabled) then
    begin
      SetLearnStatus('Enable at least one part in Part & Learned-Layer Isolation.', True);
      Exit;
    end;
  end;
  ResolveStartingPalette(AItems, LP0, LP1, LP2, LLevels);

  ClearErrorBanner;
  if El('global-job-bar') <> nil then El('global-job-bar').removeAttribute('hidden');
  if LTrimBase <> '' then
    SetLearnStatus('Applying saved style prior (' + IntToStr(LBaseWeight) + '%) & learning clip…', False, True)
  else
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

    LJobId := 'music-' + IntToStr(Round(TJSDate.now)) + '-' + IntToStr(Random(999999));
    LJobWrite := TJSObject.new;
    LJobWrite['format'] := 'pythian.studio.job.write.v1';
    LJobWrite['job_id'] := LJobId;
    LJobWrite['kind'] := 'instrumental_generate';
    LJobWrite['project_id'] := JStr(LSavedProj, 'project_id');
    LJobWrite['project_revision'] := Trunc(JNum(LSavedProj, 'revision', 1));
    LJobWrite['project_snapshot_sha256'] := JStr(LSavedProj, 'snapshot_sha256');
    LJobWrite['duration_ms'] := Double(LDurSec) * 1000.0;
    LJobWrite['seeds'] := SingleIntArray(LSeed);

    LInst := TJSObject.new;
    LInst['tempo_bpm'] := LBpm;
    LInst['tonic'] := LTonic;
    LInst['cells'] := 16;
    LInst['instruments'] := TJSArray.new(LP0, LP1, LP2);
    LInst['levels'] := LLevels;
    if (LEvoMg <> nil) or (LEvoSteps > 0) or ((LPercKit <> '') and (LPercKit <> 'auto')) or
       ((LOrchMode <> '') and (LOrchMode <> 'auto')) or
       ((LAuxPerc <> '') and (LAuxPerc <> 'auto')) or
       (LAdaptEnabled and (LAdaptPct > 0)) or
       (not LPhysStrOn) or (not LPhysDrumOn) or
       ((LVocalMode <> '') and (LVocalMode <> 'include')) or
       ((LPhysQual <> '') and (LPhysQual <> 'studio')) then
    begin
      if LEvoMg = nil then
        LEvoMg := TJSObject.new;
      if LEvoSteps > 0 then
        LEvoMg['evolution_steps'] := LEvoSteps;
      if (LPercKit <> '') and (LPercKit <> 'auto') then
        LEvoMg['percussion_kit'] := LPercKit;
      if (LOrchMode <> '') and (LOrchMode <> 'auto') then
        LEvoMg['orchestration_mode'] := LOrchMode;
      if (LAuxPerc <> '') and (LAuxPerc <> 'auto') then
        LEvoMg['aux_percussion'] := LAuxPerc;
      if LAdaptEnabled and (LAdaptPct > 0) then
      begin
        LEvoMg['adaptive_timbre_enabled'] := True;
        LEvoMg['adaptive_timbre_pct'] := LAdaptPct;
      end;
      LEvoMg['physical_strings'] := LPhysStrOn;
      LEvoMg['physical_drums'] := IfThen(LPhysDrumOn, 'on', 'off');
      if (LPhysStrOn or LPhysDrumOn) and ((LPhysQual = 'draft') or (LPhysQual = 'studio') or (LPhysQual = 'luthiery')) then
        LEvoMg['physical_quality'] := LPhysQual;
      if (LVocalMode = 'remove') or (LVocalMode = 'split') then
      begin
        LEvoMg['vocal_mode'] := LVocalMode;
        if LVocalMode = 'split' then
        begin
          if LVocalGuide <> '' then LEvoMg['vocal_guide_instrument'] := LVocalGuide;
          if LVocalMuted then LEvoMg['vocal_muted'] := True;
        end;
      end;
      LInst['multi_graph'] := LEvoMg;
    end;
    LJobWrite['instrumental'] := LInst;
    if LTrimAutoSave <> '' then
      LJobWrite['auto_save_style_name'] := LTrimAutoSave;
    if LTrimBase <> '' then
    begin
      LJobWrite['base_style_id'] := LTrimBase;
      LJobWrite['base_style_weight'] := LBaseWeight;
      LJobWrite['base_style_sound'] := ABaseStyleSound;
    end;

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
    if FActiveJobId <> '' then
      FTrackedActiveIds[FActiveJobId] := True;
    PollActiveJob;
  except
    on E: Exception do
    begin
      if El('global-job-bar') <> nil then El('global-job-bar').setAttribute('hidden', 'hidden');
      SetLearnStatus('Learn/Generate error: ' + E.Message, True);
    end;
  end;
end;

procedure TStudioLearnWorkbench.HideLearnStylePopover;
begin
  if El('learn-style-popover') <> nil then
    El('learn-style-popover').setAttribute('hidden', 'hidden');
  if El('learn-menu-backdrop') <> nil then
    El('learn-menu-backdrop').setAttribute('hidden', 'hidden');
  RestoreModalFocus;
end;

procedure TStudioLearnWorkbench.UpdateLearnPopControls;
var
  LNodes: TJSNodeList;
  LBtn: TJSElement;
  I, LPreset: Integer;
  LLabel, LApply: String;
begin
  FLearnPopBaseWeight := Max(10, Min(90, FLearnPopBaseWeight));
  if InputEl('learn-pop-weight') <> nil then
    InputEl('learn-pop-weight').value := IntToStr(FLearnPopBaseWeight);
  if El('learn-pop-weight-label') <> nil then
    El('learn-pop-weight-label').textContent :=
      IntToStr(FLearnPopBaseWeight) + '% Style · ' +
      IntToStr(100 - FLearnPopBaseWeight) + '% Clip';
  LNodes := document.querySelectorAll('#learn-style-popover .learn-pop-preset');
  for I := 0 to LNodes.length - 1 do
  begin
    LBtn := TJSElement(LNodes[I]);
    LPreset := StrToIntDef(LBtn.getAttribute('data-weight'), -1);
    if LPreset = FLearnPopBaseWeight then LBtn.classList.add('is-active')
    else LBtn.classList.remove('is-active');
  end;
  if El('btn-learn-pop-sound-style') <> nil then
  begin
    if FLearnPopBaseSound then El('btn-learn-pop-sound-style').classList.add('is-active')
    else El('btn-learn-pop-sound-style').classList.remove('is-active');
  end;
  if El('btn-learn-pop-sound-clip') <> nil then
  begin
    if not FLearnPopBaseSound then El('btn-learn-pop-sound-clip').classList.add('is-active')
    else El('btn-learn-pop-sound-clip').classList.remove('is-active');
  end;
  if El('btn-learn-pop-with-style') <> nil then
    TJSHTMLButtonElement(El('btn-learn-pop-with-style')).disabled := (Trim(FLearnPopBaseStyleId) = '');
  if El('learn-pop-apply-text') <> nil then
  begin
    LLabel := Trim(FLearnPopBaseStyleName);
    if Length(LLabel) > 26 then LLabel := Copy(LLabel, 1, 25) + '…';
    if LLabel <> '' then
      LApply := 'Apply "' + LLabel + '" & Learn'
    else
      LApply := 'Apply Style & Learn Clip';
    El('learn-pop-apply-text').textContent := LApply;
  end;
  SyncParentAdaptiveTimbreUI;
end;

procedure ClampLearnStylePopoverPosition; forward;

procedure TStudioLearnWorkbench.FindSavedStyleAdaptiveTimbre(const AStyleId: String;
  out AEnabled: Boolean; out APct: Integer);
var
  I: Integer;
  LItem: TJSObject;
begin
  AEnabled := False;
  APct := 0;
  if (Trim(AStyleId) = '') or (FStyles = nil) then Exit;
  for I := 0 to FStyles.length - 1 do
  begin
    LItem := TJSObject(FStyles[I]);
    if JStr(LItem, 'id') = AStyleId then
    begin
      AEnabled := JBool(LItem, 'adaptive_timbre_enabled', False);
      APct := Max(0, Min(100, Trunc(JNum(LItem, 'adaptive_timbre_pct', 0))));
      if APct <= 0 then AEnabled := False;
      Exit;
    end;
  end;
end;

procedure TStudioLearnWorkbench.SyncParentAdaptiveTimbreUI;
var
  LPOn, LClipOn, LBulkOn: Boolean;
  LPPct, LClipPct, LBulkPct: Integer;
  LChk: TJSHTMLInputElement;
  LBadge, LHint, LRow: TJSElement;
  LBulkBaseId: String;
begin
  { 1. Learn Options popover parent style indicator }
  FindSavedStyleAdaptiveTimbre(FLearnPopBaseStyleId, LPOn, LPPct);
  LClipOn := (InputEl('learn-pop-adapt-enabled') <> nil) and InputEl('learn-pop-adapt-enabled').checked;
  LClipPct := 55;
  if InputEl('learn-pop-adapt-pct') <> nil then
    LClipPct := Max(0, Min(100, StrToIntDef(InputEl('learn-pop-adapt-pct').value, 55)));
  LChk := InputEl('learn-pop-parent-adapt-chk');
  if LChk <> nil then LChk.checked := LPOn;
  LBadge := El('learn-pop-parent-adapt-badge');
  LHint := El('learn-pop-parent-adapt-hint');
  if LBadge <> nil then
  begin
    LBadge.classList.remove('is-stacked');
    LBadge.classList.add('is-muted');
    if not LPOn then
      LBadge.textContent := 'Off'
    else if not FLearnPopBaseSound then
      LBadge.textContent := IntToStr(LPPct) + '% · Bypassed'
    else if LClipOn and (LClipPct > 0) then
    begin
      LBadge.textContent := IntToStr(LPPct) + '% · Stacked';
      LBadge.classList.remove('is-muted');
      LBadge.classList.add('is-stacked');
    end
    else
      LBadge.textContent := IntToStr(LPPct) + '% · Active';
  end;
  if LHint <> nil then
  begin
    if not LPOn then
    begin
      LHint.textContent := 'Parent style was learned without Adaptive Timbre.';
      LHint.removeAttribute('hidden');
    end
    else if not FLearnPopBaseSound then
    begin
      LHint.textContent := 'Parent learned at ' + IntToStr(LPPct) + '% — bypassed while Clip Auto builds a fresh mix chain.';
      LHint.removeAttribute('hidden');
    end
    else if LClipOn and (LClipPct > 0) then
    begin
      LHint.textContent := 'Parent''s baked ' + IntToStr(LPPct) + '% stage stays active under Style Sound and stacks with your ' +
        IntToStr(LClipPct) + '% clip Adaptive Timbre.';
      LHint.removeAttribute('hidden');
    end
    else
    begin
      LHint.textContent := 'Parent''s baked ' + IntToStr(LPPct) + '% stage is inherited under Style Sound.';
      LHint.removeAttribute('hidden');
    end;
  end;

  { 2. Styles -> Author & Learn parent style indicator }
  LRow := El('bulk-parent-adapt-row');
  if (LRow <> nil) and (SelectEl('bulk-base-style') <> nil) then
  begin
    LBulkBaseId := Trim(SelectEl('bulk-base-style').value);
    if LBulkBaseId = '' then
      LRow.setAttribute('hidden', 'hidden')
    else
    begin
      LRow.removeAttribute('hidden');
      FindSavedStyleAdaptiveTimbre(LBulkBaseId, LPOn, LPPct);
      LBulkOn := (InputEl('bulk-adapt-enabled') <> nil) and InputEl('bulk-adapt-enabled').checked;
      LBulkPct := 55;
      if InputEl('bulk-adapt-pct') <> nil then
        LBulkPct := Max(0, Min(100, StrToIntDef(InputEl('bulk-adapt-pct').value, 55)));
      LChk := InputEl('bulk-parent-adapt-chk');
      if LChk <> nil then LChk.checked := LPOn;
      LBadge := El('bulk-parent-adapt-badge');
      LHint := El('bulk-parent-adapt-hint');
      if LBadge <> nil then
      begin
        LBadge.classList.remove('is-stacked');
        LBadge.classList.add('is-muted');
        if not LPOn then
          LBadge.textContent := 'Off'
        else if LBulkOn and (LBulkPct > 0) then
        begin
          LBadge.textContent := IntToStr(LPPct) + '% · Stacked';
          LBadge.classList.remove('is-muted');
          LBadge.classList.add('is-stacked');
        end
        else
          LBadge.textContent := IntToStr(LPPct) + '% · Active';
      end;
      if LHint <> nil then
      begin
        if not LPOn then
          LHint.textContent := 'Parent style was learned without Adaptive Timbre.'
        else if LBulkOn and (LBulkPct > 0) then
          LHint.textContent := 'Parent''s baked ' + IntToStr(LPPct) + '% stage stays active and stacks with your ' +
            IntToStr(LBulkPct) + '% Adaptive Timbre.'
        else
          LHint.textContent := 'Parent''s baked ' + IntToStr(LPPct) + '% stage is inherited from the starting style.';
        LHint.removeAttribute('hidden');
      end;
    end;
  end;
  ClampLearnStylePopoverPosition;
end;

procedure TStudioLearnWorkbench.RenderLearnStylePopoverStyles;
var
  LHost, LOpts: TJSElement;
  LBtn: TJSHTMLButtonElement;
  LItem: TJSObject;
  I, LBars: Integer;
  LId, LName, LMeta: String;
  LFound: Boolean;
  procedure BindStylePick(const AEl: TJSElement; const AId, AName: String);
  begin
    Listen(AEl, 'click', procedure(AE: TJSEvent)
    begin
      AE.stopPropagation;
      FLearnPopBaseStyleId := AId;
      FLearnPopBaseStyleName := AName;
      RenderLearnStylePopoverStyles;
    end);
  end;
begin
  LHost := El('learn-pop-styles');
  LOpts := El('learn-pop-prior-opts');
  if LHost = nil then Exit;
  LHost.innerHTML := '';
  if (FStyles = nil) or (FStyles.length = 0) then
  begin
    FLearnPopBaseStyleId := '';
    FLearnPopBaseStyleName := '';
    LHost.innerHTML :=
      '<div class="learn-pop-empty">No saved styles yet. Learn a track and tap ' +
      '<strong>Save as Style</strong> on Stage to reuse it as a starting prior here.</div>';
    if LOpts <> nil then LOpts.setAttribute('hidden', 'hidden');
    Exit;
  end;

  LFound := False;
  for I := 0 to FStyles.length - 1 do
  begin
    LItem := TJSObject(FStyles[I]);
    if JStr(LItem, 'id') = FLearnPopBaseStyleId then
    begin
      FLearnPopBaseStyleName := JStr(LItem, 'name', 'Saved style');
      LFound := True;
      Break;
    end;
  end;
  if not LFound then
  begin
    LItem := TJSObject(FStyles[0]);
    FLearnPopBaseStyleId := JStr(LItem, 'id');
    FLearnPopBaseStyleName := JStr(LItem, 'name', 'Saved style');
  end;

  for I := 0 to FStyles.length - 1 do
  begin
    LItem := TJSObject(FStyles[I]);
    LId := JStr(LItem, 'id');
    LName := JStr(LItem, 'name', 'Saved style');
    LBars := Trunc(JNum(LItem, 'learned_bar_count', 0));
    LMeta := '';
    if JNum(LItem, 'created_at_ms', 0) > 0 then
      LMeta := FormatStyleDateTime(JNum(LItem, 'created_at_ms', 0), TJSDate.now) + ' · ';
    if LBars > 0 then
      LMeta := LMeta + IntToStr(LBars) + ' bars'
    else
      LMeta := LMeta + IntToStr(Trunc(JNum(LItem, 'provider_count', 9))) + ' providers';
    if JBool(LItem, 'has_form', False) then
      LMeta := LMeta + ' · form';
    if JBool(LItem, 'adaptive_timbre_enabled', False) and (Trunc(JNum(LItem, 'adaptive_timbre_pct', 0)) > 0) then
      LMeta := LMeta + ' · Adaptive ' + IntToStr(Trunc(JNum(LItem, 'adaptive_timbre_pct', 0))) + '%';

    LBtn := TJSHTMLButtonElement(document.createElement('button'));
    LBtn.setAttribute('type', 'button');
    LBtn.setAttribute('role', 'radio');
    LBtn.setAttribute('aria-checked', IfThen(LId = FLearnPopBaseStyleId, 'true', 'false'));
    LBtn.className := 'learn-pop-style-item' + IfThen(LId = FLearnPopBaseStyleId, ' is-selected', '');
    LBtn.innerHTML :=
      '<span class="learn-pop-radio" aria-hidden="true"></span>' +
      '<span class="learn-pop-style-copy">' +
      '<div class="learn-pop-style-name">' + EscapeHtml(LName) + '</div>' +
      '<div class="learn-pop-style-meta">' + EscapeHtml(LMeta) + '</div>' +
      '</span>';
    BindStylePick(LBtn, LId, LName);
    LHost.appendChild(LBtn);
  end;

  if LOpts <> nil then LOpts.removeAttribute('hidden');
  UpdateLearnPopControls;
end;

procedure SyncEvolutionLabel(const AInputId, ALabelId: String); forward;
procedure SyncAdaptiveTimbreUI; forward;
procedure RenderAdaptiveTimbreXRayCard(const AXRay: TJSObject); forward;
procedure RenderPhysicalModelingXRayCard(const AXRay: TJSObject); forward;

function SuggestAutoSaveStyleName(const AItems: array of TQueueEntry): String;
var
  LBase, LFirstCat, LTitle, LClock, LLower: String;
  LPos: Integer;
  LStartSec: Double;
begin
  Result := 'learned style';
  if Length(AItems) = 0 then Exit;
  LFirstCat := Trim(AItems[0].Categories);
  LPos := Pos(',', LFirstCat);
  if LPos > 0 then LFirstCat := Trim(Copy(LFirstCat, 1, LPos - 1));
  if LFirstCat <> '' then
    LBase := LFirstCat
  else
  begin
    LTitle := Trim(AItems[0].Title);
    LPos := Pos('/', LTitle);
    while LPos > 0 do
    begin
      LTitle := Trim(Copy(LTitle, LPos + 1, Length(LTitle)));
      LPos := Pos('/', LTitle);
    end;
    if (Length(LTitle) > 4) and (LowerCase(Copy(LTitle, Length(LTitle) - 3, 4)) = '.wav') then
      LTitle := Trim(Copy(LTitle, 1, Length(LTitle) - 4));
    LBase := LTitle;
  end;
  if LBase = '' then LBase := 'learned';
  if (not AItems[0].WholeTrack) and (AItems[0].SampleRate > 0) then
  begin
    LStartSec := Max(0.0, AItems[0].StartFrame / Double(AItems[0].SampleRate));
    LClock := FormatClock(LStartSec);
    Result := LBase + ' (' + LClock + ') style';
  end
  else
  begin
    LLower := LowerCase(LBase);
    if (Length(LLower) >= 5) and (Copy(LLower, Length(LLower) - 4, 5) = 'style') then
      Result := LBase
    else
      Result := LBase + ' style';
  end;
  if Length(Result) > 64 then
    Result := Trim(Copy(Result, 1, 64));
end;

procedure SyncLearnPopAutoSaveUI;
var
  LChk: TJSHTMLInputElement;
  LWrap, LBadge: TJSElement;
  LOn: Boolean;
begin
  LChk := TJSHTMLInputElement(document.getElementById('learn-pop-auto-save'));
  LOn := (LChk = nil) or LChk.checked;
  LWrap := document.getElementById('learn-pop-save-name-wrap');
  if LWrap <> nil then
  begin
    if LOn then LWrap.removeAttribute('hidden')
    else LWrap.setAttribute('hidden', 'hidden');
  end;
  LBadge := document.getElementById('learn-pop-save-badge');
  if LBadge <> nil then
    LBadge.textContent := IfThen(LOn, 'On', 'Off');
  ClampLearnStylePopoverPosition;
end;

function ResolveLearnPopSaveName(const AItems: array of TQueueEntry): String;
var
  LChk, LInp: TJSHTMLInputElement;
begin
  Result := '';
  LChk := TJSHTMLInputElement(document.getElementById('learn-pop-auto-save'));
  if (LChk <> nil) and (not LChk.checked) then Exit;
  LInp := TJSHTMLInputElement(document.getElementById('learn-pop-save-name'));
  if LInp <> nil then
    Result := Trim(LInp.value);
  if Result = '' then
    Result := SuggestAutoSaveStyleName(AItems);
  if Length(Result) > 80 then
    Result := Trim(Copy(Result, 1, 80));
end;

procedure TStudioLearnWorkbench.OpenLearnStylePopover(const AAnchor: TJSElement;
  const AItems: array of TQueueEntry; const ATargetLabel: String);
var
  LPop, LBack: TJSElement;
  LRect, LPopRect: TJSDOMRect;
  I: Integer;
  LVw, LVh, LPopW, LPopH, LLeft, LTop, LMaxBottom: Double;
begin
  if Length(AItems) = 0 then Exit;
  SetLength(FLearnPopItems, Length(AItems));
  for I := 0 to High(AItems) do
    FLearnPopItems[I] := AItems[I];

  LPop := document.getElementById('learn-style-popover');
  LBack := El('learn-menu-backdrop');
  if LPop = nil then
  begin
    DispatchPlaylistLearn(FLearnPopItems, '');
    Exit;
  end;

  if El('learn-pop-target') <> nil then
    El('learn-pop-target').textContent := IfThen(Trim(ATargetLabel) <> '', Trim(ATargetLabel), AItems[0].Title);
  if (SelectEl('learn-pop-duration') <> nil) and (SelectEl('learn-duration') <> nil) then
    SelectEl('learn-pop-duration').value := SelectEl('learn-duration').value;
  if (InputEl('learn-pop-duration-custom') <> nil) and (InputEl('learn-duration-custom') <> nil) then
    InputEl('learn-pop-duration-custom').value := InputEl('learn-duration-custom').value;
  SyncLearnPopDurationUI;
  if (InputEl('learn-pop-evolution') <> nil) and (InputEl('bulk-evolution') <> nil) then
  begin
    InputEl('learn-pop-evolution').value := InputEl('bulk-evolution').value;
    SyncEvolutionLabel('learn-pop-evolution', 'learn-pop-evolution-label');
  end;
  SyncAdaptiveTimbreUI;
  if InputEl('learn-pop-auto-save') <> nil then
    InputEl('learn-pop-auto-save').checked := False;
  if InputEl('learn-pop-save-name') <> nil then
    InputEl('learn-pop-save-name').value := SuggestAutoSaveStyleName(AItems);
  SyncLearnPopAutoSaveUI;

  { Self-heal stale browser form restoration if all 6 isolation part boxes were unchecked }
  if ((InputEl('learn-part-0') <> nil) and (not InputEl('learn-part-0').checked)) and
     ((InputEl('learn-part-1') <> nil) and (not InputEl('learn-part-1').checked)) and
     ((InputEl('learn-part-2') <> nil) and (not InputEl('learn-part-2').checked)) and
     ((InputEl('learn-part-3') <> nil) and (not InputEl('learn-part-3').checked)) and
     ((InputEl('learn-part-4') <> nil) and (not InputEl('learn-part-4').checked)) and
     ((InputEl('learn-part-5') <> nil) and (not InputEl('learn-part-5').checked)) then
    for I := 0 to 5 do
      if InputEl('learn-part-' + IntToStr(I)) <> nil then
        InputEl('learn-part-' + IntToStr(I)).checked := True;

  RenderLearnStylePopoverStyles;
  if LBack <> nil then LBack.removeAttribute('hidden');
  LPop.removeAttribute('hidden');

  // Desktop modal manager handles dynamic sizing, smart centered positioning, drag, resize & in-memory session recall
  if LPop.querySelector('.learn-pop-body') <> nil then
    LPop.querySelector('.learn-pop-body').scrollTop := 0;
  if FModalMgr <> nil then
    FModalMgr.ApplyLayout('learn-style-popover', False);
  if (AAnchor <> nil) then
    { Anchor acknowledged; desktop layout stays comfortably proportioned in viewport };
  ActivateModalFocus(LPop, El('btn-learn-pop-fresh'));

  if FOnline and ((FStyles = nil) or (FStyles.length = 0)) then
    LoadStylesMetaAsync;
end;

procedure TStudioLearnWorkbench.LearnCurrentSlicerSlice(const AAnchor: TJSElement);
var
  LOne: array of TQueueEntry;
  LRate: Double;
  LLabel: String;
begin
  if FSlicerEntry = nil then
  begin
    SetLearnStatus('Open a recording in the Clip Slicer first (tap any source in Samples).', True);
    Exit;
  end;
  SetLength(LOne, 1);
  LOne[0] := MakeSlicerQueueEntry(False);
  LRate := Max(1.0, LOne[0].SampleRate);
  LLabel := FormatClock(LOne[0].StartFrame / LRate) + ' → ' + FormatClock(LOne[0].EndFrame / LRate) +
    ' · ' + FormatClock((LOne[0].EndFrame - LOne[0].StartFrame) / LRate);
  if Trim(LOne[0].Title) <> '' then
    LLabel := LLabel + ' · ' + Trim(LOne[0].Title);
  OpenLearnStylePopover(AAnchor, LOne, LLabel);
end;

function FormatEvolutionHint(const ASteps: Integer): String;
var
  S: Integer;
begin
  S := Max(0, Min(10, ASteps));
  case S of
    0: Result := '0 · Off (1-pass)';
    1: Result := '1 · 3 slices (~20%)';
    2: Result := '2 · 3→6 (~10%)';
    3: Result := '3 · 3→6→12 (~5%)';
    4: Result := '4 · up to 24 (~2.5%)';
    5: Result := '5 · up to 48 (~1.25%)';
  else
    Result := IntToStr(S) + ' · ' + IntToStr(S) + '-round multi-scale';
  end;
end;

procedure SyncAdaptiveTimbreGroup(const AChkId, APctId, AWrapId, ALblId: String);
var
  LChk, LPct: TJSHTMLInputElement;
  LWrap, LLbl: TJSElement;
  LV: Integer;
begin
  LChk := TJSHTMLInputElement(document.getElementById(AChkId));
  LPct := TJSHTMLInputElement(document.getElementById(APctId));
  LWrap := document.getElementById(AWrapId);
  LLbl := document.getElementById(ALblId);
  if (LChk = nil) or (LLbl = nil) then Exit;
  if LChk.checked then
  begin
    LV := 55;
    if LPct <> nil then LV := Max(0, Min(100, StrToIntDef(LPct.value, 55)));
    if LWrap <> nil then LWrap.removeAttribute('hidden');
    if LV <= 0 then LLbl.textContent := '0% · Bypass'
    else LLbl.textContent := IntToStr(LV) + '% · A·X + β';
  end
  else
  begin
    if LWrap <> nil then LWrap.setAttribute('hidden', 'hidden');
    LLbl.textContent := 'Off';
  end;
end;

var
  GStudioModalMgr: TStudioModalManager = nil;

procedure ClampLearnStylePopoverPosition;
begin
  if GStudioModalMgr <> nil then
    GStudioModalMgr.ClampVisible('learn-style-popover');
end;

procedure SyncAdaptiveTimbreUI;
begin
  SyncAdaptiveTimbreGroup('learn-pop-adapt-enabled', 'learn-pop-adapt-pct',
    'learn-pop-adapt-slider-wrap', 'learn-pop-adapt-label');
  SyncAdaptiveTimbreGroup('bulk-adapt-enabled', 'bulk-adapt-pct',
    'bulk-adapt-slider-wrap', 'bulk-adapt-label');
  SyncAdaptiveTimbreGroup('style-gen-adapt-enabled', 'style-gen-adapt-pct',
    'style-gen-adapt-slider-wrap', 'style-gen-adapt-label');
  ClampLearnStylePopoverPosition;
end;

procedure RenderPhysicalModelingXRayCard(const AXRay: TJSObject);
var
  LCard, LBadge, LSum, LRows, LRow, LLeft, LRight: TJSElement;
  LPhys, LRole: TJSObject;
  LRoles: TJSArray;
  I, LRate: Integer;
  LQual: String;
begin
  LCard := document.getElementById('xray-phys-card');
  if LCard = nil then Exit;
  if (AXRay = nil) or (not isObject(AXRay['physical_modeling'])) or
     (not JBool(TJSObject(AXRay['physical_modeling']), 'active', False)) then
  begin
    LCard.setAttribute('hidden', 'hidden');
    Exit;
  end;
  LPhys := TJSObject(AXRay['physical_modeling']);
  LQual := JStr(LPhys, 'quality', 'studio');
  LRate := Trunc(JNum(LPhys, 'sim_rate_hz', 96000));
  LCard.removeAttribute('hidden');
  LBadge := document.getElementById('xray-phys-badge');
  if LBadge <> nil then
    LBadge.textContent := UpperCase(Copy(LQual, 1, 1)) + Copy(LQual, 2, Length(LQual)) +
      ' · ' + IntToStr(LRate div 1000) + ' kHz';
  LSum := document.getElementById('xray-phys-summary');
  if LSum <> nil then
    LSum.textContent := 'Rendered with headless pure-Pascal SAV stiff strings, unilateral frets, magnetic pickups, WDF tube amps, modal soundboards, thermal bow & felt hammer.';
  LRows := document.getElementById('xray-phys-rows');
  if LRows = nil then Exit;
  LRows.innerHTML := '';
  if isArray(LPhys['roles']) then
  begin
    LRoles := TJSArray(LPhys['roles']);
    for I := 0 to LRoles.Length - 1 do
    begin
      if not isObject(LRoles[I]) then Continue;
      LRole := TJSObject(LRoles[I]);
      LRow := document.createElement('div');
      LRow.className := 'xray-adapt-row';
      LLeft := document.createElement('span');
      LLeft.className := 'xray-adapt-role';
      LLeft.textContent := JStr(LRole, 'role') + ' · ' + JStr(LRole, 'instruments');
      LRight := document.createElement('span');
      LRight.className := 'xray-adapt-params';
      LRight.textContent :=
        IntToStr(Trunc(JNum(LRole, 'notes', 0))) + ' notes · ' +
        IntToStr(Trunc(JNum(LRole, 'rigs', 1))) + ' rig · ' +
        'RMS ' + FloatToStr(Round(JNum(LRole, 'rms', 0) * 1000) / 1000) + ' · ' +
        'Peak ' + FloatToStr(Round(JNum(LRole, 'peak', 0) * 1000) / 1000);
      LRow.appendChild(LLeft);
      LRow.appendChild(LRight);
      LRows.appendChild(LRow);
    end;
  end;
end;

procedure RenderAdaptiveTimbreXRayCard(const AXRay: TJSObject);
var
  LCard, LBadge, LSum, LRows, LRow, LLeft, LRight: TJSElement;
  LAdapt, LPart: TJSObject;
  LParts: TJSArray;
  LPct, I: Integer;
  LScope, LScopeTag, LModeTag: String;
begin
  LCard := document.getElementById('xray-adapt-card');
  if LCard = nil then Exit;
  if (AXRay = nil) or (not isObject(AXRay['adaptive_timbre'])) or
     (not JBool(TJSObject(AXRay['adaptive_timbre']), 'enabled', False)) then
  begin
    LCard.setAttribute('hidden', 'hidden');
    Exit;
  end;
  LAdapt := TJSObject(AXRay['adaptive_timbre']);
  LPct := Trunc(JNum(LAdapt, 'alignment_pct', 0));
  LScope := JStr(LAdapt, 'scope', '');
  if LScope = 'per_instrument_class' then LScopeTag := 'Per-Voice Stage 0'
  else LScopeTag := 'Stage 0 Pre-FX';
  LCard.removeAttribute('hidden');
  LBadge := document.getElementById('xray-adapt-badge');
  if LBadge <> nil then
    LBadge.textContent := IntToStr(LPct) + '% · ' + LScopeTag;
  LSum := document.getElementById('xray-adapt-summary');
  if LSum <> nil then
    LSum.textContent := 'Applied at stage 0 (before all part effects): ' + JStr(LAdapt, 'model');
  LRows := document.getElementById('xray-adapt-rows');
  if LRows = nil then Exit;
  LRows.innerHTML := '';
  LParts := nil;
  if isArray(LAdapt['voice_transfers']) and (TJSArray(LAdapt['voice_transfers']).Length > 0) then
    LParts := TJSArray(LAdapt['voice_transfers'])
  else if isArray(LAdapt['parts']) then
    LParts := TJSArray(LAdapt['parts']);
  if LParts <> nil then
  begin
    for I := 0 to LParts.Length - 1 do
    begin
      if not isObject(LParts[I]) then Continue;
      LPart := TJSObject(LParts[I]);
      LRow := document.createElement('div');
      LRow.className := 'xray-adapt-row';
      LLeft := document.createElement('span');
      LLeft.className := 'xray-adapt-role';
      if JStr(LPart, 'mode', '') = 'class_conditional' then LModeTag := ' · class'
      else if JStr(LPart, 'mode', '') = 'band_fallback' then LModeTag := ' · band'
      else LModeTag := '';
      LLeft.textContent := JStr(LPart, 'role') + ' (' + JStr(LPart, 'instrument_id') + ' ← ' + JStr(LPart, 'source_band') + LModeTag + ')';
      LRight := document.createElement('span');
      LRight.className := 'xray-adapt-params';
      LRight.textContent :=
        'Low ' + FloatToStr(JNum(LPart, 'low_tilt_db', 0)) + ' dB · ' +
        'F1 ' + IntToStr(Trunc(JNum(LPart, 'formant1_hz', 0))) + 'Hz (' + FloatToStr(JNum(LPart, 'formant1_db', 0)) + 'dB) · ' +
        'F2 ' + IntToStr(Trunc(JNum(LPart, 'formant2_hz', 0))) + 'Hz (' + FloatToStr(JNum(LPart, 'formant2_db', 0)) + 'dB) · ' +
        'Odd ' + IntToStr(Round(JNum(LPart, 'odd_drive', 0) * 100)) + '% · ' +
        'Even ' + IntToStr(Round(JNum(LPart, 'even_drive', 0) * 100)) + '% · ' +
        'Fuzzβ ' + IntToStr(Round(JNum(LPart, 'noise_fuzz', 0) * 100)) + '%';
      LRow.appendChild(LLeft);
      LRow.appendChild(LRight);
      LRows.appendChild(LRow);
    end;
  end;
end;

procedure SyncEvolutionLabel(const AInputId, ALabelId: String);
var
  LIn: TJSHTMLInputElement;
  LLbl: TJSElement;
  LV: Integer;
begin
  LIn := TJSHTMLInputElement(document.getElementById(AInputId));
  LLbl := document.getElementById(ALabelId);
  if (LIn = nil) or (LLbl = nil) then Exit;
  LV := Max(0, Min(10, StrToIntDef(LIn.value, 0)));
  LLbl.textContent := FormatEvolutionHint(LV);
end;

procedure RenderEvolutionXRayCard(const AXRay: TJSObject);
var
  LCard, LRibbons, LSum, LBadge: TJSElement;
  LEvo, LRndObj: TJSObject;
  LRounds, LSlices, LPair: TJSArray;
  I, J, LSteps, LTotCells, LMut, LSolved, LPres, LG2, LG3, LG4, LMs: Integer;
  LS, LE, LCnt, LChg: Integer;
  LPctL, LPctW: Double;
  LH, LCls: String;
begin
  LCard := document.getElementById('xray-evolution-card');
  if LCard = nil then Exit;
  if (AXRay = nil) or (not isObject(AXRay['evolution'])) or
     (not JBool(TJSObject(AXRay['evolution']), 'enabled', False)) then
  begin
    LCard.setAttribute('hidden', 'hidden');
    Exit;
  end;
  LEvo := TJSObject(AXRay['evolution']);
  LCard.removeAttribute('hidden');
  LSteps := Trunc(JNum(LEvo, 'steps_completed', JNum(LEvo, 'steps_requested', 0)));
  LTotCells := Max(1, Trunc(JNum(LEvo, 'total_cells', 128)));
  LMut := Trunc(JNum(LEvo, 'total_cells_mutated', 0));
  LSolved := Trunc(JNum(LEvo, 'total_holes_solved', 0));
  LPres := Trunc(JNum(LEvo, 'total_holes_preserved', 0));
  LG2 := Trunc(JNum(LEvo, 'graph2_bars_mutated', 0));
  LG3 := Trunc(JNum(LEvo, 'graph3_phrases_mutated', 0));
  LG4 := Trunc(JNum(LEvo, 'graph4_bars_mutated', 0));
  LMs := Trunc(JNum(LEvo, 'elapsed_ms', 0));

  LBadge := document.getElementById('xray-evo-badge');
  if LBadge <> nil then
    LBadge.textContent := IntToStr(LSteps) + ' Evo ' + IfThen(LSteps = 1, 'round', 'rounds') +
      ' · ' + IntToStr(LMs) + ' ms';

  LSum := document.getElementById('xray-evo-summary');
  if LSum <> nil then
    LSum.textContent := IntToStr(LSolved) + ' WFC holes solved' +
      IfThen(LPres > 0, ' (' + IntToStr(LPres) + ' preserved)', '') +
      ' · ' + IntToStr(LMut) + ' cell mutations · Graph 2: ' + IntToStr(LG2) +
      ' bars · Graph 3: ' + IntToStr(LG3) + ' phrases · Graph 4: ' + IntToStr(LG4) + ' bars';

  LRibbons := document.getElementById('xray-evo-ribbons');
  if LRibbons = nil then Exit;
  LH := '';
  if isArray(LEvo['rounds']) then
  begin
    LRounds := TJSArray(LEvo['rounds']);
    for I := 0 to LRounds.length - 1 do
    begin
      LRndObj := TJSObject(LRounds[I]);
      LCnt := Trunc(JNum(LRndObj, 'slice_count', 0));
      LChg := Trunc(JNum(LRndObj, 'changed_cells', 0));
      if ((I + 1) and 1) = 1 then LCls := 'is-odd' else LCls := 'is-even';
      LH := LH + '<div class="xray-evo-row"><span class="xray-evo-lbl">R' + IntToStr(I + 1) +
        '</span><div class="xray-evo-track">';
      if isArray(LRndObj['slices']) then
      begin
        LSlices := TJSArray(LRndObj['slices']);
        for J := 0 to LSlices.length - 1 do
        begin
          if not isArray(LSlices[J]) then Continue;
          LPair := TJSArray(LSlices[J]);
          if LPair.length < 2 then Continue;
          LS := Trunc(Double(LPair[0]));
          LE := Trunc(Double(LPair[1]));
          LPctL := (Double(LS) / Double(LTotCells)) * 100.0;
          LPctW := (Double(LE - LS + 1) / Double(LTotCells)) * 100.0;
          LH := LH + '<span class="xray-evo-band ' + LCls + '" style="left:' +
            Format('%.2f', [LPctL]) + '%;width:' + Format('%.2f', [LPctW]) +
            '%" title="Round ' + IntToStr(I + 1) + ': cells ' + IntToStr(LS) + '-' + IntToStr(LE) + '"></span>';
        end;
      end;
      LH := LH + '</div><span class="xray-evo-stats">' + IntToStr(LCnt) + '× · Δ' +
        IntToStr(LChg) + ' cells</span></div>';
    end;
  end;
  LRibbons.innerHTML := LH;
end;

procedure TStudioLearnWorkbench.SyncLearnPopDurationUI;
var
  LPopSel: TJSHTMLSelectElement;
  LDurSec: Integer;
  LTag: String;
begin
  LPopSel := SelectEl('learn-pop-duration');
  if (LPopSel <> nil) and (El('learn-pop-duration-custom-wrap') <> nil) then
  begin
    if LPopSel.value = 'custom' then
      El('learn-pop-duration-custom-wrap').removeAttribute('hidden')
    else
      El('learn-pop-duration-custom-wrap').setAttribute('hidden', 'hidden');
  end;
  if El('learn-pop-duration-badge') <> nil then
  begin
    LDurSec := ReadDurationSeconds('learn-pop-duration', 'learn-pop-duration-custom', 32);
    if LDurSec > 600 then
      LTag := 'Stream Master'
    else if LDurSec <= 60 then
      LTag := 'Preview'
    else
      LTag := 'Mix + Stems';
    El('learn-pop-duration-badge').textContent := FormatClock(LDurSec) + ' · ' + LTag;
  end;
  ClampLearnStylePopoverPosition;
end;

procedure TStudioLearnWorkbench.SyncQuickLearnChip;
var
  LChip: TJSElement;
  LSeed, LPal, LEvoTxt: String;
  LPalSel: TJSHTMLSelectElement;
  LP, LEvoSteps: Integer;
begin
  { Quick Learn reuses the Styles › Bulk Learn output settings: show them right
    beside the button so nothing is applied silently. }
  LChip := El('slicer-learn-settings-text');
  if LChip = nil then Exit;
  if (InputEl('bulk-seed') <> nil) and (StrToIntDef(InputEl('bulk-seed').value, 0) > 0) then
    LSeed := InputEl('bulk-seed').value
  else if InputEl('ctrl-seed') <> nil then
    LSeed := InputEl('ctrl-seed').value
  else
    LSeed := '2026';
  LPal := 'Auto palette';
  LPalSel := SelectEl('learn-sound-palette');
  if (LPalSel <> nil) and (LPalSel.value <> 'auto') and
     (LPalSel.querySelector('option[value="' + LPalSel.value + '"]') <> nil) then
  begin
    LPal := LPalSel.querySelector('option[value="' + LPalSel.value + '"]').textContent;
    LP := Pos(' (', LPal);
    if LP > 1 then LPal := Copy(LPal, 1, LP - 1);
    LP := Pos(' /', LPal);
    if LP > 1 then LPal := Copy(LPal, 1, LP - 1);
  end;
  LEvoSteps := 0;
  if InputEl('bulk-evolution') <> nil then
    LEvoSteps := Max(0, Min(10, StrToIntDef(InputEl('bulk-evolution').value, 0)));
  if LEvoSteps > 0 then LEvoTxt := ' · Evo ' + IntToStr(LEvoSteps) else LEvoTxt := '';
  LChip.textContent := FormatClock(ReadDurationSeconds('learn-duration', 'learn-duration-custom', 32)) +
    ' · seed ' + LSeed + LEvoTxt + ' · ' + LPal;
end;

procedure TStudioLearnWorkbench.LearnSavedClipNow(const AClip: TJSObject;
  const AAnchor: TJSElement);
var
  LRec, LMeta: TJSObject;
  LOne: array of TQueueEntry;
  LRate: Double;
  LLab, LTarget: String;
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
  LRate := Max(1.0, LOne[0].SampleRate);
  LLab := Trim(JStr(AClip, 'label', ''));
  LTarget := FormatClock(LOne[0].StartFrame / LRate) + ' → ' + FormatClock(LOne[0].EndFrame / LRate) +
    ' (' + FormatClock((LOne[0].EndFrame - LOne[0].StartFrame) / LRate) + ')';
  if LLab <> '' then LTarget := LLab + ' · ' + LTarget
  else if LOne[0].Categories <> '' then LTarget := LTarget + ' · ' + LOne[0].Categories;
  OpenLearnStylePopover(AAnchor, LOne, LTarget);
end;

procedure TStudioLearnWorkbench.StartStyleGenerate(const AStyleId: String;
  const ABlendObj: TJSObject);
var
  LProjWrite, LSavedProj, LJobWrite, LRespObj, LSt, LEvoMg: TJSObject;
  LResp: TJSResponse;
  LProjId, LJobId, LOrchMode, LAuxPerc, LPhysQual: String;
  LDurMs, LSeed, I, LEvoSteps, LAdaptPct: Integer;
  LFormLocked, LAdaptEnabled, LPhysStrOn, LPhysDrumOn: Boolean;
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

    LDurMs := ReadDurationSeconds('style-gen-duration', 'style-gen-duration-custom', 60) * 1000;
    LFormLocked := False;
    for I := 0 to FStyles.length - 1 do
    begin
      LSt := TJSObject(FStyles[I]);
      if (JStr(LSt, 'id') = AStyleId) and JBool(LSt, 'has_form', False) then
      begin
        if JNum(LSt, 'preferred_duration_ms', 0) >= 2000 then
        begin
          LDurMs := Trunc(JNum(LSt, 'preferred_duration_ms', LDurMs));
          LFormLocked := True;
        end;
        Break;
      end;
    end;
    { Every Generate press is a new variation: draw a fresh seed (recorded in the
      job request, so any result can be replayed exactly) instead of silently
      reusing the hidden Sandbox seed and producing identical output. }
    LSeed := 1 + Random(9999998);
    SetLearnStatus('Synthesizing from saved style · seed ' + IntToStr(LSeed) + ' · ' +
      FormatClock(LDurMs / 1000.0) +
      IfThen(LFormLocked, ' (length set by the style''s learned song form)', ''), False, True);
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
    LEvoSteps := 0;
    if InputEl('style-gen-evolution') <> nil then
      LEvoSteps := Max(0, Min(10, StrToIntDef(InputEl('style-gen-evolution').value, 0)));
    LOrchMode := 'auto';
    if SelectEl('style-gen-orch-mode') <> nil then
      LOrchMode := LowerCase(Trim(SelectEl('style-gen-orch-mode').value));
    LAuxPerc := 'auto';
    if SelectEl('style-gen-aux-perc') <> nil then
      LAuxPerc := LowerCase(Trim(SelectEl('style-gen-aux-perc').value));
    LAdaptEnabled := (InputEl('style-gen-adapt-enabled') <> nil) and
      InputEl('style-gen-adapt-enabled').checked;
    LAdaptPct := 0;
    if LAdaptEnabled and (InputEl('style-gen-adapt-pct') <> nil) then
      LAdaptPct := Max(0, Min(100, StrToIntDef(InputEl('style-gen-adapt-pct').value, 55)));
    LPhysQual := 'studio';
    LPhysStrOn := True;
    LPhysDrumOn := True;
    if SelectEl('style-gen-phys-quality') <> nil then
      LPhysQual := LowerCase(Trim(SelectEl('style-gen-phys-quality').value));
    if InputEl('style-gen-phys-strings') <> nil then
      LPhysStrOn := InputEl('style-gen-phys-strings').checked;
    if InputEl('style-gen-phys-drums') <> nil then
      LPhysDrumOn := InputEl('style-gen-phys-drums').checked;
    LEvoMg := nil;
    if not ReadIsolationMultiGraph('style-part-', 'style-layer-', LEvoMg, LFormLocked) then
    begin
      if El('global-job-bar') <> nil then El('global-job-bar').setAttribute('hidden', 'hidden');
      SetLearnStatus('Enable at least one part in Part & Learned-Layer Isolation.', True);
      Exit;
    end;
    if (LEvoMg <> nil) or (LEvoSteps > 0) or ((LOrchMode <> '') and (LOrchMode <> 'auto')) or
       ((LAuxPerc <> '') and (LAuxPerc <> 'auto')) or
       (LAdaptEnabled and (LAdaptPct > 0)) or
       (not LPhysStrOn) or (not LPhysDrumOn) or
       ((LPhysQual <> '') and (LPhysQual <> 'studio')) then
    begin
      if LEvoMg = nil then
        LEvoMg := TJSObject.new;
      if LEvoSteps > 0 then
        LEvoMg['evolution_steps'] := LEvoSteps;
      if (LOrchMode <> '') and (LOrchMode <> 'auto') then
        LEvoMg['orchestration_mode'] := LOrchMode;
      if (LAuxPerc <> '') and (LAuxPerc <> 'auto') then
        LEvoMg['aux_percussion'] := LAuxPerc;
      if LAdaptEnabled and (LAdaptPct > 0) then
      begin
        LEvoMg['adaptive_timbre_enabled'] := True;
        LEvoMg['adaptive_timbre_pct'] := LAdaptPct;
      end;
      LEvoMg['physical_strings'] := LPhysStrOn;
      LEvoMg['physical_drums'] := IfThen(LPhysDrumOn, 'on', 'off');
      if (LPhysStrOn or LPhysDrumOn) and ((LPhysQual = 'draft') or (LPhysQual = 'studio') or (LPhysQual = 'luthiery')) then
        LEvoMg['physical_quality'] := LPhysQual;
      LJobWrite['multi_graph'] := LEvoMg;
    end;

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
  LP0, LP1, LP2, LJobId, LPercKit, LOrchMode, LAuxPerc: String;
  LPhysQual, LVarLabel, LRootParentId, LParentId: String;
  LWrite, LRespObj: TJSObject;
  LEnabledParts, LOrigInsts: TJSArray;
  LResp: TJSResponse;
  LHarmGuard, LInstsChanged, LAnyPart, LPhysStrOn, LPhysDrumOn: Boolean;
  LAdaptPct, I: Integer;
  LChk: TJSHTMLInputElement;
begin
  if (not FOnline) or (FActiveXRay = nil) or not JBool(FActiveXRay, 'can_reperform', False) then
  begin
    SetLearnStatus('Open a completed track on Stage before re-rendering a child WAV.', True);
    Exit;
  end;
  LP0 := SelectEl('reperf-bass').value;
  LP1 := SelectEl('reperf-harmony').value;
  LP2 := SelectEl('reperf-lead').value;
  LPercKit := 'auto';
  if SelectEl('reperf-drum-kit') <> nil then
    LPercKit := LowerCase(Trim(SelectEl('reperf-drum-kit').value));
  LOrchMode := 'auto';
  if SelectEl('reperf-orch-mode') <> nil then
    LOrchMode := LowerCase(Trim(SelectEl('reperf-orch-mode').value));
  LAuxPerc := 'auto';
  if SelectEl('reperf-aux-perc') <> nil then
    LAuxPerc := LowerCase(Trim(SelectEl('reperf-aux-perc').value));
  LPhysQual := 'studio';
  LPhysStrOn := True;
  LPhysDrumOn := True;
  if SelectEl('reperf-phys-quality') <> nil then
    LPhysQual := LowerCase(Trim(SelectEl('reperf-phys-quality').value));
  if InputEl('reperf-phys-strings') <> nil then
    LPhysStrOn := InputEl('reperf-phys-strings').checked;
  if InputEl('reperf-phys-drums') <> nil then
    LPhysDrumOn := InputEl('reperf-phys-drums').checked;
  LHarmGuard := True;
  if SelectEl('reperf-harm-guard') <> nil then
    LHarmGuard := LowerCase(Trim(SelectEl('reperf-harm-guard').value)) <> 'off';
  LAdaptPct := 0;
  if SelectEl('reperf-adapt-pct') <> nil then
    LAdaptPct := Max(0, Min(100, StrToIntDef(SelectEl('reperf-adapt-pct').value, 0)));
  LVarLabel := '';
  if InputEl('reperf-variant-label') <> nil then
    LVarLabel := Trim(InputEl('reperf-variant-label').value);

  LEnabledParts := TJSArray.new;
  LAnyPart := False;
  for I := 0 to 5 do
  begin
    LChk := InputEl('reperf-part-' + IntToStr(I));
    if (LChk = nil) or LChk.checked then
    begin
      LEnabledParts.push(True);
      LAnyPart := True;
    end
    else
      LEnabledParts.push(False);
  end;
  if not LAnyPart then
  begin
    SetLearnStatus('Keep at least one part enabled before re-rendering.', True);
    Exit;
  end;

  LInstsChanged := True;
  if isArray(FActiveXRay['instruments']) then
  begin
    LOrigInsts := TJSArray(FActiveXRay['instruments']);
    if (LOrigInsts.length >= 3) and
       (LowerCase(Trim(String(LOrigInsts[0]))) = LowerCase(Trim(LP0))) and
       (LowerCase(Trim(String(LOrigInsts[1]))) = LowerCase(Trim(LP1))) and
       (LowerCase(Trim(String(LOrigInsts[2]))) = LowerCase(Trim(LP2))) then
      LInstsChanged := False;
  end;

  LParentId := JStr(FActiveXRay, 'job_id');
  LRootParentId := Trim(JStr(FActiveXRay, 'replay_source_job_id', ''));
  if LRootParentId = '' then
    LRootParentId := LParentId;
  if LRootParentId <> '' then
    FExpandedTrackParents[LRootParentId] := True;

  ClearErrorBanner;
  if El('global-job-bar') <> nil then El('global-job-bar').removeAttribute('hidden');
  SetLearnStatus('Re-rendering child WAV from exact score (' +
    IfThen((not LPhysStrOn) and (not LPhysDrumOn), 'Legacy Synth', 'Physical ' + LPhysQual) +
    IfThen(LHarmGuard, ' · Guard On', ' · Raw Score') + ')…', False, True);

  LJobId := 'reperf-' + IntToStr(Round(TJSDate.now)) + '-' + IntToStr(Random(999999));
  LWrite := TJSObject.new;
  LWrite['format'] := 'pythian.studio.job.write.v1';
  LWrite['job_id'] := LJobId;
  LWrite['kind'] := 'instrumental_reperform';
  LWrite['project_id'] := JStr(FActiveXRay, 'project_id');
  LWrite['project_revision'] := Trunc(JNum(FActiveXRay, 'project_revision', 1));
  LWrite['project_snapshot_sha256'] := JStr(FActiveXRay, 'project_snapshot_sha256');
  LWrite['parent_job_id'] := LParentId;
  LWrite['parent_plan_sha256'] := JStr(FActiveXRay, 'plan_sha256');
  if LInstsChanged then
    LWrite['instruments'] := TJSArray.new(LP0, LP1, LP2);
  if (LPercKit <> '') and (LPercKit <> 'auto') then
    LWrite['percussion_kit'] := LPercKit;
  if (LOrchMode <> '') and (LOrchMode <> 'auto') then
    LWrite['orchestration_mode'] := LOrchMode;
  if (LAuxPerc <> '') and (LAuxPerc <> 'auto') then
    LWrite['aux_percussion'] := LAuxPerc;
  LWrite['physical_strings'] := LPhysStrOn;
  LWrite['physical_drums'] := IfThen(LPhysDrumOn, 'on', 'off');
  if LPhysStrOn or LPhysDrumOn then
    LWrite['physical_quality'] := LPhysQual;
  LWrite['harmonic_clash_guard'] := LHarmGuard;
  LWrite['adaptive_timbre_enabled'] := LAdaptPct > 0;
  LWrite['adaptive_timbre_pct'] := LAdaptPct;
  LWrite['enabled_parts'] := LEnabledParts;
  if IsRoleToneRigActive(FReperfToneRigs[0]) or
     IsRoleToneRigActive(FReperfToneRigs[1]) or
     IsRoleToneRigActive(FReperfToneRigs[2]) then
    LWrite['tone_rigs'] := TJSArray.new(
      TStudioToneRigModal.EncodeRigToJS(FReperfToneRigs[0]),
      TStudioToneRigModal.EncodeRigToJS(FReperfToneRigs[1]),
      TStudioToneRigModal.EncodeRigToJS(FReperfToneRigs[2]));
  if FReperfHasCustomDrumRig then
    LWrite['drum_rig'] := TStudioDrumRigModal.EncodeRigToJS(FReperfDrumRig);
  if LVarLabel <> '' then
    LWrite['variant_label'] := LVarLabel;

  try
    LResp := await(TJSResponse, ApiFetch('/api/studio/job', 'POST', TJSJSON.stringify(LWrite)));
    if not LResp.ok then
    begin
      if El('global-job-bar') <> nil then El('global-job-bar').setAttribute('hidden', 'hidden');
      SetLearnStatus('Re-Render rejected (HTTP ' + IntToStr(LResp.status) + '): ' +
        Trim(String(await(JSValue, LResp.text))), True);
      Exit;
    end;
    LRespObj := TJSObject(await(JSValue, LResp.json));
    FActiveJobId := JStr(LRespObj, 'job_id');
    if FActiveJobId <> '' then
      FTrackedActiveIds[FActiveJobId] := True;
    PollActiveJob;
  except
    on E: Exception do
    begin
      if El('global-job-bar') <> nil then El('global-job-bar').setAttribute('hidden', 'hidden');
      SetLearnStatus('Re-Render error: ' + E.Message, True);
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
  FMgBarFeelPins := TJSObject.new;
  FMgBarFxPins := TJSObject.new;
  FMgBarDrumPins := TJSObject.new;
  FMgBarGroovePins := TJSObject.new;
  FMgBarVoicPins := TJSObject.new;
  FMgBarOrchBassPins := TJSObject.new;
  FMgBarOrchHarmPins := TJSObject.new;
  FMgBarOrchLeadPins := TJSObject.new;
  FMgBarOrchPercPins := TJSObject.new;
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
  I, LBpm, LCorpBars, LMotifs, LAdded: Integer;
  LId, LTitle, LStyle, LSlice, LLabel, LCurVal: String;
  LHasCorpus, LFoundCur: Boolean;
begin
  LSel := SelectEl('mg-blend-donor-select');
  if LSel = nil then Exit;
  LCurVal := LSel.value;
  LSel.innerHTML := '<option value="">Choose a corpus-learned track as Style Donor…</option>';
  LTracks := GetCompletedTracks;
  if LTracks = nil then Exit;
  LAdded := 0;
  LFoundCur := False;
  for I := 0 to LTracks.length - 1 do
  begin
    LJob := TJSObject(LTracks[I]);
    LId := JStr(LJob, 'job_id', '');
    if LId = '' then Continue;
    LProv := nil;
    if isObject(LJob['provenance']) then
      LProv := TJSObject(LJob['provenance']);
    LCorpBars := Trunc(JNum(LProv, 'learned_bar_count', 0));
    LMotifs := Trunc(JNum(LProv, 'mined_motif_count', 0));
    LHasCorpus := JBool(LProv, 'learned_from_corpus', False) or (LCorpBars > 0);
    if not LHasCorpus then Continue;

    LStyle := Trim(JStr(LProv, 'style_name', ''));
    LTitle := Trim(JStr(LProv, 'short_title', LId));
    LSlice := Trim(JStr(LProv, 'slice_label', ''));
    LBpm := Trunc(JNum(LProv, 'tempo_bpm', 0));
    LLabel := '';
    if LStyle <> '' then LLabel := '[' + LStyle + '] ';
    LLabel := LLabel + LTitle;
    if LSlice <> '' then LLabel := LLabel + ' (' + LSlice + ')';
    if LBpm > 0 then LLabel := LLabel + ' - ' + IntToStr(LBpm) + ' BPM';
    if LCorpBars > 0 then
      LLabel := LLabel + ' · ' + IntToStr(LCorpBars) + ' bars';
    if LMotifs > 0 then
      LLabel := LLabel + ', ' + IntToStr(LMotifs) + ' motifs';
    LLabel := LLabel + ' · Corpus';
    if TrackCreatedMs(LJob) > 0 then
      LLabel := LLabel + ' · ' + FormatStyleDateTime(TrackCreatedMs(LJob), TJSDate.now);
    if Length(LId) > 6 then
    begin
      LSlice := Copy(LId, Length(LId) - 5, 6);
      while (Length(LSlice) > 1) and (LSlice[1] = '-') do Delete(LSlice, 1, 1);
      LLabel := LLabel + ' · #' + LSlice;
    end;
    LOpt := document.createElement('option');
    LOpt.setAttribute('value', LId);
    LOpt.textContent := LLabel;
    LSel.appendChild(LOpt);
    Inc(LAdded);
    if (LCurVal <> '') and (LId = LCurVal) then
      LFoundCur := True;
  end;
  if LAdded = 0 then
    LSel.innerHTML := '<option value="">No corpus-learned tracks available yet as Style Donors</option>'
  else if LFoundCur then
    LSel.value := LCurVal;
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
  LArcKeys, LTexKeys, LFeelKeys, LFxKeys, LDrumKeys, LGrooveKeys, LVoicKeys, LPhrKeys: TJSStringDynArray;
  LBarPins, LPhrPins, LDonorCnt: Integer;
  LTxt: String;
begin
  if FMgBarArcPins = nil then FMgBarArcPins := TJSObject.new;
  if FMgBarTexPins = nil then FMgBarTexPins := TJSObject.new;
  if FMgBarFeelPins = nil then FMgBarFeelPins := TJSObject.new;
  if FMgBarFxPins = nil then FMgBarFxPins := TJSObject.new;
  if FMgBarDrumPins = nil then FMgBarDrumPins := TJSObject.new;
  if FMgBarGroovePins = nil then FMgBarGroovePins := TJSObject.new;
  if FMgBarVoicPins = nil then FMgBarVoicPins := TJSObject.new;
  if FMgBarOrchBassPins = nil then FMgBarOrchBassPins := TJSObject.new;
  if FMgBarOrchHarmPins = nil then FMgBarOrchHarmPins := TJSObject.new;
  if FMgBarOrchLeadPins = nil then FMgBarOrchLeadPins := TJSObject.new;
  if FMgBarOrchPercPins = nil then FMgBarOrchPercPins := TJSObject.new;
  if FMgPhrasePins = nil then FMgPhrasePins := TJSObject.new;
  if FMgBlendDonors = nil then FMgBlendDonors := TJSArray.new;
  LArcKeys := TJSObject.keys(FMgBarArcPins);
  LTexKeys := TJSObject.keys(FMgBarTexPins);
  LFeelKeys := TJSObject.keys(FMgBarFeelPins);
  LFxKeys := TJSObject.keys(FMgBarFxPins);
  LDrumKeys := TJSObject.keys(FMgBarDrumPins);
  LGrooveKeys := TJSObject.keys(FMgBarGroovePins);
  LVoicKeys := TJSObject.keys(FMgBarVoicPins);
  LPhrKeys := TJSObject.keys(FMgPhrasePins);
  LBarPins := Length(LArcKeys) + Length(LTexKeys) + Length(LFeelKeys) + Length(LFxKeys) +
    Length(LDrumKeys) + Length(LGrooveKeys) + Length(LVoicKeys) +
    Length(TJSObject.keys(FMgBarOrchBassPins)) +
    Length(TJSObject.keys(FMgBarOrchHarmPins)) +
    Length(TJSObject.keys(FMgBarOrchLeadPins)) +
    Length(TJSObject.keys(FMgBarOrchPercPins));
  LPhrPins := Length(LPhrKeys);
  LDonorCnt := FMgBlendDonors.length;
  LTxt := IntToStr(LBarPins + LPhrPins) + ' pin' + IfThen(LBarPins + LPhrPins = 1, '', 's');
  if LDonorCnt > 0 then LTxt := LTxt + ' · ' + IntToStr(LDonorCnt) + ' style donor' + IfThen(LDonorCnt = 1, '', 's');
  if FMgAcDirty then LTxt := LTxt + ' · custom DSP';
  if El('mg-pins-badge') <> nil then
    El('mg-pins-badge').textContent := LTxt;
  if El('voxel-pins-count') <> nil then
    El('voxel-pins-count').textContent := LTxt;
  if El('voxel-resolve-bar') <> nil then
  begin
    if (LBarPins > 0) or (LPhrPins > 0) or (LDonorCnt > 0) or FMgAcDirty then
      El('voxel-resolve-bar').removeAttribute('hidden')
    else
      El('voxel-resolve-bar').setAttribute('hidden', 'hidden');
  end;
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
  CTexs: array[0..19] of String = ('', 'tex_chamber_poly', 'tex_arpeggio_flow',
    'tex_blues_pocket', 'tex_power_riff', 'tex_palm_chug', 'tex_halftime_heavy',
    'tex_strum_groove', 'tex_arp16_up', 'tex_arp16_updown', 'tex_octave_pump',
    'tex_eighth_drive', 'tex_gated_pulse', 'tex_warm_pocket', 'tex_open_wash', 'tex_chime_eighth',
    'tex_triplet_groove', 'tex_syncopated_chop', 'tex_gallop_drive', 'tex_waltz_sway');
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

procedure TStudioLearnWorkbench.CycleBarFeelPin(const ABarIdx: Integer);
const
  CFeels: array[0..7] of String = ('', 'feel_halftime', 'feel_steady',
    'feel_doubletime', 'feel_pullback', 'feel_push', 'feel_ritard', 'feel_breakdown');
var
  LKey, LCur, LNext: String;
  I: Integer;
begin
  if FMgBarFeelPins = nil then FMgBarFeelPins := TJSObject.new;
  LKey := IntToStr(ABarIdx);
  LCur := JStr(FMgBarFeelPins, LKey, '');
  LNext := CFeels[1];
  for I := 0 to High(CFeels) do
    if CFeels[I] = LCur then
    begin
      LNext := CFeels[(I + 1) mod Length(CFeels)];
      Break;
    end;
  if LNext = '' then
    jsDelete(FMgBarFeelPins, LKey)
  else
    FMgBarFeelPins[LKey] := LNext;
  DrawXRayViews;
end;

procedure TStudioLearnWorkbench.CycleBarFxPin(const ABarIdx: Integer);
const
  CFxSpaces: array[0..7] of String = ('', 'fx_dry_intimate', 'fx_warm_room',
    'fx_key_bloom', 'fx_dub_echo', 'fx_wide_chorus', 'fx_cavern_wash', 'fx_gated_hall');
var
  LKey, LCur, LNext: String;
  I: Integer;
begin
  if FMgBarFxPins = nil then FMgBarFxPins := TJSObject.new;
  LKey := IntToStr(ABarIdx);
  LCur := JStr(FMgBarFxPins, LKey, '');
  LNext := CFxSpaces[1];
  for I := 0 to High(CFxSpaces) do
    if CFxSpaces[I] = LCur then
    begin
      LNext := CFxSpaces[(I + 1) mod Length(CFxSpaces)];
      Break;
    end;
  if LNext = '' then
    jsDelete(FMgBarFxPins, LKey)
  else
    FMgBarFxPins[LKey] := LNext;
  DrawXRayViews;
end;

procedure TStudioLearnWorkbench.CycleBarDrumPin(const ABarIdx: Integer);
const
  CDrums: array[0..6] of String = ('', 'drum_sparse', 'drum_pocket_a', 'drum_pocket_b',
    'drum_drive', 'drum_fill_light', 'drum_fill_big');
var
  LKey, LCur, LNext: String;
  I: Integer;
begin
  if FMgBarDrumPins = nil then FMgBarDrumPins := TJSObject.new;
  LKey := IntToStr(ABarIdx);
  LCur := JStr(FMgBarDrumPins, LKey, '');
  LNext := CDrums[1];
  for I := 0 to High(CDrums) do
    if CDrums[I] = LCur then
    begin
      LNext := CDrums[(I + 1) mod Length(CDrums)];
      Break;
    end;
  if LNext = '' then
    jsDelete(FMgBarDrumPins, LKey)
  else
    FMgBarDrumPins[LKey] := LNext;
  DrawXRayViews;
end;

procedure TStudioLearnWorkbench.CycleBarGroovePin(const ABarIdx: Integer);
const
  CGrooves: array[0..10] of String = ('', 'gp_auto', 'gp_sparse',
    'gp_core_0', 'gp_core_1', 'gp_core_2', 'gp_core_3', 'gp_core_4', 'gp_core_5',
    'gp_fill_0', 'gp_fill_1');
var
  LKey, LCur, LNext: String;
  I: Integer;
begin
  if FMgBarGroovePins = nil then FMgBarGroovePins := TJSObject.new;
  LKey := IntToStr(ABarIdx);
  LCur := JStr(FMgBarGroovePins, LKey, '');
  LNext := CGrooves[1];
  for I := 0 to High(CGrooves) do
    if CGrooves[I] = LCur then
    begin
      LNext := CGrooves[(I + 1) mod Length(CGrooves)];
      Break;
    end;
  if LNext = '' then
    jsDelete(FMgBarGroovePins, LKey)
  else
    FMgBarGroovePins[LKey] := LNext;
  DrawXRayViews;
end;

procedure TStudioLearnWorkbench.CycleBarVoicPin(const ABarIdx: Integer);
const
  CVoics: array[0..7] of String = ('', 'voic_open_triad', 'voic_power_stack',
    'voic_palm_dyad', 'voic_shell_7th', 'voic_arp_ripple', 'voic_pedal_drone', 'voic_offbeat_stab');
var
  LKey, LCur, LNext: String;
  I: Integer;
begin
  if FMgBarVoicPins = nil then FMgBarVoicPins := TJSObject.new;
  LKey := IntToStr(ABarIdx);
  LCur := JStr(FMgBarVoicPins, LKey, '');
  LNext := CVoics[1];
  for I := 0 to High(CVoics) do
    if CVoics[I] = LCur then
    begin
      LNext := CVoics[(I + 1) mod Length(CVoics)];
      Break;
    end;
  if LNext = '' then
    jsDelete(FMgBarVoicPins, LKey)
  else
    FMgBarVoicPins[LKey] := LNext;
  DrawXRayViews;
end;

procedure TStudioLearnWorkbench.PinBarOrchInstrument(const ABarIdx, ARoleIdx: Integer;
  const ACurrentId: String);
var
  LKey, LTitle, LExisting: String;
  LTargetObj: TJSObject;
begin
  LKey := IntToStr(ABarIdx);
  if FMgBarOrchBassPins = nil then FMgBarOrchBassPins := TJSObject.new;
  if FMgBarOrchHarmPins = nil then FMgBarOrchHarmPins := TJSObject.new;
  if FMgBarOrchLeadPins = nil then FMgBarOrchLeadPins := TJSObject.new;
  case ARoleIdx of
    0: begin LTargetObj := FMgBarOrchBassPins; LTitle := 'Pin Bar ' + IntToStr(ABarIdx + 1) + ' Bass Instrument'; end;
    1: begin LTargetObj := FMgBarOrchHarmPins; LTitle := 'Pin Bar ' + IntToStr(ABarIdx + 1) + ' Harmony Instrument'; end;
  else
    begin LTargetObj := FMgBarOrchLeadPins; LTitle := 'Pin Bar ' + IntToStr(ABarIdx + 1) + ' Lead Instrument'; end;
  end;
  LExisting := JStr(LTargetObj, LKey, '');
  if LExisting <> '' then
  begin
    jsDelete(LTargetObj, LKey);
    ShowToast('Cleared bar ' + IntToStr(ABarIdx + 1) + ' instrument pin');
    DrawXRayViews;
    Exit;
  end;
  if Assigned(FOnPickInstrument) then
    FOnPickInstrument(LTitle, ARoleIdx, ACurrentId,
      procedure(const AInstrumentId: String)
      begin
        if AInstrumentId <> '' then
        begin
          LTargetObj[LKey] := AInstrumentId;
          ShowToast('Pinned Bar ' + IntToStr(ABarIdx + 1) + ' -> ' + AInstrumentId);
          DrawXRayViews;
        end;
      end);
end;

procedure TStudioLearnWorkbench.CycleBarOrchPercPin(const ABarIdx: Integer);
const
  CPercs: array[0..8] of String = ('',
    'kit_live_rock+cowbell',
    'kit_brushed_jazz+none',
    'kit_world_hand+clave',
    'kit_world_hand+shaker',
    'kit_rich_studio+tambourine',
    'kit_orchestral+hand_bell',
    'kit_analog_808+cowbell',
    'kit_standard+woodblock');
var
  LKey, LCur, LNext: String;
  I: Integer;
begin
  if FMgBarOrchPercPins = nil then FMgBarOrchPercPins := TJSObject.new;
  LKey := IntToStr(ABarIdx);
  LCur := JStr(FMgBarOrchPercPins, LKey, '');
  LNext := CPercs[1];
  for I := 0 to High(CPercs) do
    if CPercs[I] = LCur then
    begin
      LNext := CPercs[(I + 1) mod Length(CPercs)];
      Break;
    end;
  if LNext = '' then
    jsDelete(FMgBarOrchPercPins, LKey)
  else
    FMgBarOrchPercPins[LKey] := LNext;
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
  LProjId, LSnapHash, LJobId, LKey, LArc, LTex, LFeel, LFx, LDrum, LGroove, LVoic, LRole, LStyleId: String;
  LOrchBass, LOrchHarm, LOrchLead, LOrchPerc, LOrchMode, LAuxPerc: String;
  LProjRev, LSeed, LTempo, I, LBarIdx, LPhrIdx: Integer;
  LDurMs: Double;
  LWrite, LInst, LMg, LAcOv, LPinRow, LBlendObj, LDonorItem: TJSObject;
  LStyleSrc, LStyleBlend, LProjWrite, LSavedProj: TJSObject;
  LProdArr, LPhrArr, LInsts, LLevels, LSeeds, LParts, LDonorsArr: TJSArray;
  LKeys: TJSStringDynArray;
  LSeenBars: TJSObject;
  LResp: TJSResponse;
  LRespObj: TJSObject;
  LHasPlaylist, LIsSavedStyle: Boolean;
begin
  if (not FOnline) or (FActiveXRay = nil) then
  begin
    ShowToast('Open a completed track first to re-solve with multi-graph pins.', True);
    Exit;
  end;

  // Detect Saved-Style tracks (top-level or extraction.style_source with no project playlist)
  LStyleSrc := nil;
  if isObject(FActiveXRay['style_source']) then
    LStyleSrc := TJSObject(FActiveXRay['style_source'])
  else if isObject(FActiveXRay['extraction']) and
          isObject(TJSObject(FActiveXRay['extraction'])['style_source']) then
    LStyleSrc := TJSObject(TJSObject(FActiveXRay['extraction'])['style_source']);

  LStyleId := '';
  LStyleBlend := nil;
  if LStyleSrc <> nil then
  begin
    LStyleId := Trim(JStr(LStyleSrc, 'id', ''));
    if (LStyleId = '') and (Trim(JStr(LStyleSrc, 'left_style_id', '')) <> '') and
       isObject(LStyleSrc['blend']) then
    begin
      LStyleId := Trim(JStr(LStyleSrc, 'left_style_id', ''));
      LStyleBlend := TJSObject(LStyleSrc['blend']);
    end;
  end;
  LHasPlaylist := isObject(FActiveXRay['extraction']) and
    isArray(TJSObject(FActiveXRay['extraction'])['sources']) and
    (TJSArray(TJSObject(FActiveXRay['extraction'])['sources']).length > 0);
  LIsSavedStyle := (LStyleId <> '') and (not LHasPlaylist);

  LProjId := JStr(FActiveXRay, 'project_id', '');
  LProjRev := Trunc(JNum(FActiveXRay, 'project_revision', 0));
  LSnapHash := JStr(FActiveXRay, 'project_snapshot_sha256', '');
  if (not LIsSavedStyle) and ((LProjId = '') or (LProjRev < 1) or (LSnapHash = '')) then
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
  if FMgBarFeelPins <> nil then
  begin
    LKeys := TJSObject.keys(FMgBarFeelPins);
    for I := 0 to High(LKeys) do LSeenBars[LKeys[I]] := True;
  end;
  if FMgBarFxPins <> nil then
  begin
    LKeys := TJSObject.keys(FMgBarFxPins);
    for I := 0 to High(LKeys) do LSeenBars[LKeys[I]] := True;
  end;
  if FMgBarDrumPins <> nil then
  begin
    LKeys := TJSObject.keys(FMgBarDrumPins);
    for I := 0 to High(LKeys) do LSeenBars[LKeys[I]] := True;
  end;
  if FMgBarGroovePins <> nil then
  begin
    LKeys := TJSObject.keys(FMgBarGroovePins);
    for I := 0 to High(LKeys) do LSeenBars[LKeys[I]] := True;
  end;
  if FMgBarVoicPins <> nil then
  begin
    LKeys := TJSObject.keys(FMgBarVoicPins);
    for I := 0 to High(LKeys) do LSeenBars[LKeys[I]] := True;
  end;
  if FMgBarOrchBassPins <> nil then
  begin
    LKeys := TJSObject.keys(FMgBarOrchBassPins);
    for I := 0 to High(LKeys) do LSeenBars[LKeys[I]] := True;
  end;
  if FMgBarOrchHarmPins <> nil then
  begin
    LKeys := TJSObject.keys(FMgBarOrchHarmPins);
    for I := 0 to High(LKeys) do LSeenBars[LKeys[I]] := True;
  end;
  if FMgBarOrchLeadPins <> nil then
  begin
    LKeys := TJSObject.keys(FMgBarOrchLeadPins);
    for I := 0 to High(LKeys) do LSeenBars[LKeys[I]] := True;
  end;
  if FMgBarOrchPercPins <> nil then
  begin
    LKeys := TJSObject.keys(FMgBarOrchPercPins);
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
    LFeel := JStr(FMgBarFeelPins, LKey, '');
    LFx := JStr(FMgBarFxPins, LKey, '');
    LDrum := JStr(FMgBarDrumPins, LKey, '');
    LGroove := JStr(FMgBarGroovePins, LKey, '');
    LVoic := JStr(FMgBarVoicPins, LKey, '');
    LOrchBass := JStr(FMgBarOrchBassPins, LKey, '');
    LOrchHarm := JStr(FMgBarOrchHarmPins, LKey, '');
    LOrchLead := JStr(FMgBarOrchLeadPins, LKey, '');
    LOrchPerc := JStr(FMgBarOrchPercPins, LKey, '');
    if (LArc = '') and (LTex = '') and (LFeel = '') and (LFx = '') and
       (LDrum = '') and (LGroove = '') and (LVoic = '') and
       (LOrchBass = '') and (LOrchHarm = '') and (LOrchLead = '') and (LOrchPerc = '') then Continue;
    LPinRow := TJSObject.new;
    LPinRow['bar'] := LBarIdx;
    if LArc <> '' then LPinRow['arc'] := LArc;
    if LTex <> '' then LPinRow['texture'] := LTex;
    if LFeel <> '' then LPinRow['feel'] := LFeel;
    if LFx <> '' then LPinRow['fx'] := LFx;
    if LDrum <> '' then LPinRow['drum_phrase'] := LDrum;
    if LGroove <> '' then LPinRow['groove_pattern'] := LGroove;
    if LVoic <> '' then LPinRow['voicing_role'] := LVoic;
    if LOrchBass <> '' then LPinRow['orch_bass'] := LOrchBass;
    if LOrchHarm <> '' then LPinRow['orch_harmony'] := LOrchHarm;
    if LOrchLead <> '' then LPinRow['orch_lead'] := LOrchLead;
    if LOrchPerc <> '' then LPinRow['orch_perc'] := LOrchPerc;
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
  if (InputEl('mg-evolution') <> nil) and
     (StrToIntDef(InputEl('mg-evolution').value, 0) > 0) then
    LMg['evolution_steps'] := Max(0, Min(10, StrToIntDef(InputEl('mg-evolution').value, 0)));
  if SelectEl('mg-orch-mode') <> nil then
  begin
    LOrchMode := LowerCase(Trim(SelectEl('mg-orch-mode').value));
    if (LOrchMode <> '') and (LOrchMode <> 'auto') then
      LMg['orchestration_mode'] := LOrchMode;
  end;
  if SelectEl('mg-aux-perc') <> nil then
  begin
    LAuxPerc := LowerCase(Trim(SelectEl('mg-aux-perc').value));
    if (LAuxPerc <> '') and (LAuxPerc <> 'auto') then
      LMg['aux_percussion'] := LAuxPerc;
  end;

  LSeeds := TJSArray.new;
  LSeeds.push(LSeed);
  LJobId := 'mg-' + IntToStr(Round(TJSDate.now)) + '-' + IntToStr(Random(999999));

  ClearErrorBanner;
  if El('global-job-bar') <> nil then El('global-job-bar').removeAttribute('hidden');
  if LIsSavedStyle then
    SetLearnStatus('Re-solving saved style with your Graph 2 / Graph 3 constraints…', False, True)
  else
    SetLearnStatus('Re-solving linked Graph 1 <-> Graph 2 -> Graph 3 with your constraints…', False, True);

  try
    if LIsSavedStyle then
    begin
      if (LProjId = '') or (LProjRev < 1) or (LSnapHash = '') then
      begin
        LProjId := 'style-run-' + IntToStr(Round(TJSDate.now));
        LProjWrite := TJSObject.new;
        LProjWrite['format'] := 'pythian.studio.project.write.v1';
        LProjWrite['project_id'] := LProjId;
        LProjWrite['expected_revision'] := 0;
        LProjWrite['name'] := 'Saved style re-solve';
        LProjWrite['style_intent'] := '';
        LProjWrite['learning_mode'] := 'instrumental';
        LProjWrite['sources'] := TJSArray.new;
        LResp := await(TJSResponse, ApiFetch('/api/studio/project', 'POST', TJSJSON.stringify(LProjWrite)));
        if not LResp.ok then
        begin
          if El('global-job-bar') <> nil then El('global-job-bar').setAttribute('hidden', 'hidden');
          SetLearnStatus('Saved-style session creation failed (HTTP ' + IntToStr(LResp.status) + '): ' +
            Trim(String(await(JSValue, LResp.text))), True);
          Exit;
        end;
        LSavedProj := TJSObject(await(JSValue, LResp.json));
        LProjId := JStr(LSavedProj, 'project_id');
        LProjRev := Trunc(JNum(LSavedProj, 'revision', 1));
        LSnapHash := JStr(LSavedProj, 'snapshot_sha256');
      end;

      if JBool(LStyleSrc, 'has_form', False) and (JNum(LStyleSrc, 'preferred_duration_ms', 0) >= 2000) then
        LDurMs := Trunc(JNum(LStyleSrc, 'preferred_duration_ms', LDurMs))
      else if JNum(FActiveXRay, 'duration_ms', 0) >= 2000 then
        LDurMs := Max(2000.0, Min(86400000.0, Trunc(JNum(FActiveXRay, 'duration_ms', LDurMs))));

      LWrite := TJSObject.new;
      LWrite['format'] := 'pythian.studio.job.write.v1';
      LWrite['job_id'] := LJobId;
      LWrite['kind'] := 'instrumental_style';
      LWrite['project_id'] := LProjId;
      LWrite['project_revision'] := LProjRev;
      LWrite['project_snapshot_sha256'] := LSnapHash;
      LWrite['style_id'] := LStyleId;
      if LStyleBlend <> nil then
        LWrite['style_blend'] := LStyleBlend;
      LWrite['duration_ms'] := Trunc(LDurMs);
      LWrite['seeds'] := LSeeds;
      if Length(TJSObject.keys(LMg)) > 0 then
        LWrite['multi_graph'] := LMg;
    end
    else
    begin
      LInst := TJSObject.new;
      LInst['tempo_bpm'] := LTempo;
      LInst['tonic'] := Trunc(JNum(FActiveXRay, 'tonic', 0));
      LInst['cells'] := 16;
      LInst['instruments'] := LInsts;
      LInst['levels'] := LLevels;
      LInst['multi_graph'] := LMg;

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
    end;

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

procedure TStudioLearnWorkbench.CancelJobById(const AJobId: String);
var
  LBody: TJSObject;
begin
  if (not FOnline) or (Trim(AJobId) = '') then Exit;
  if AJobId = FActiveJobId then
  begin
    FBatchLearnQueue := nil;
    FBatchLearnTotal := 0;
    FBatchLearnDone := 0;
  end;
  FCancellingIds[AJobId] := True;
  LBody := TJSObject.new;
  LBody['job_id'] := AJobId;
  try
    await(TJSResponse, ApiFetch('/api/studio/cancel', 'POST', TJSJSON.stringify(LBody)));
    ShowToast('Cancellation requested for ' + AJobId);
    PollActiveJob;
  except
  end;
end;

procedure TStudioLearnWorkbench.CancelActiveJob;
var
  LKeys: TJSStringDynArray;
begin
  if FActiveJobId <> '' then
  begin
    CancelJobById(FActiveJobId);
    Exit;
  end;
  LKeys := TJSObject.keys(FTrackedActiveIds);
  if Length(LKeys) > 0 then
    CancelJobById(LKeys[0]);
end;

procedure TStudioLearnWorkbench.RenderLiveQueueBar(const AQueueJobs: TJSArray);
var
  LBar, LQueueEl, LPill, LCard, LTop, LCopy, LProgHost, LWait: TJSElement;
  LBtn: TJSHTMLButtonElement;
  LRow, LProv: TJSObject;
  I, LRunCount, LQueuedCount, LRunIdx, LQueuePos: Integer;
  LId, LKind, LStatus, LTitle, LSub, LStageTxt, LDetail, LBadgeTxt, LBadgeCls: String;
  LCancelling: Boolean;
  procedure BindCancelBtn(const ABtn: TJSElement; const ATargetId: String);
  begin
    Listen(ABtn, 'click', procedure(AE: TJSEvent)
    begin
      AE.stopPropagation;
      CancelJobById(ATargetId);
    end);
  end;
begin
  LBar := El('global-job-bar');
  LQueueEl := El('global-job-queue');
  LPill := El('global-job-slots-pill');
  if (LBar = nil) or (LQueueEl = nil) then Exit;

  if (AQueueJobs = nil) or (AQueueJobs.length = 0) then
  begin
    LQueueEl.innerHTML := '';
    LBar.setAttribute('hidden', 'hidden');
    Exit;
  end;

  LRunCount := 0;
  LQueuedCount := 0;
  for I := 0 to AQueueJobs.length - 1 do
  begin
    LRow := TJSObject(AQueueJobs[I]);
    if JStr(LRow, 'status') = 'running' then Inc(LRunCount)
    else Inc(LQueuedCount);
  end;

  LBar.removeAttribute('hidden');
  if El('learn-progress-box') <> nil then
    El('learn-progress-box').setAttribute('hidden', 'hidden');
  if El('btn-cancel-learn') <> nil then
    El('btn-cancel-learn').setAttribute('hidden', 'hidden');

  if LPill <> nil then
  begin
    LPill.removeAttribute('hidden');
    if FWorkerSlots > 1 then
      LPill.textContent := IntToStr(LRunCount) + '/' + IntToStr(FWorkerSlots) + ' parallel workers'
    else
      LPill.textContent := '1 worker · FIFO';
  end;

  if (LRunCount > 0) and (LQueuedCount > 0) then
    LSub := IntToStr(LRunCount) + ' running · ' + IntToStr(LQueuedCount) + ' queued'
  else if LRunCount > 1 then
    LSub := IntToStr(LRunCount) + ' jobs running in parallel'
  else if LRunCount = 1 then
  begin
    LRow := TJSObject(AQueueJobs[0]);
    LStageTxt := StudioStageText(JStr(LRow, 'stage'));
    LDetail := StudioOperationDetail(LRow);
    LSub := JStr(LRow, 'kind', 'job') + ' [running]: ' + LStageTxt +
      IfThen(LDetail <> '', ' · ' + LDetail, '');
  end
  else
    LSub := IntToStr(LQueuedCount) + ' job(s) queued · starting worker…';

  SetLearnStatus(
    IfThen(FBatchLearnTotal > 1, '[Batch ' + IntToStr(FBatchLearnDone + 1) + '/' + IntToStr(FBatchLearnTotal) + '] ', '') +
    LSub, False, False);

  LQueueEl.innerHTML := '';
  if AQueueJobs.length > 1 then LQueueEl.classList.add('is-multi')
  else LQueueEl.classList.remove('is-multi');
  LRunIdx := 0;
  LQueuePos := 0;
  for I := 0 to AQueueJobs.length - 1 do
  begin
    LRow := TJSObject(AQueueJobs[I]);
    LId := JStr(LRow, 'job_id');
    LKind := JStr(LRow, 'kind', 'job');
    LStatus := JStr(LRow, 'status', 'queued');
    LCancelling := JBool(LRow, 'cancel_requested', False) or
      (isBoolean(FCancellingIds[LId]) and Boolean(FCancellingIds[LId]));

    LTitle := '';
    if isObject(LRow['provenance']) then
    begin
      LProv := TJSObject(LRow['provenance']);
      LTitle := Trim(JStr(LProv, 'display_title', ''));
      if (LTitle <> '') and (Trim(JStr(LProv, 'style_name', '')) <> '') and
         (Pos(LowerCase(Trim(JStr(LProv, 'style_name', ''))), LowerCase(LTitle)) = 0) then
        LTitle := LTitle + ' · ' + Trim(JStr(LProv, 'style_name', ''));
    end;
    if LTitle = '' then LTitle := LId;

    if LStatus = 'running' then
    begin
      Inc(LRunIdx);
      if LCancelling then
      begin
        LBadgeTxt := 'Cancelling…';
        LBadgeCls := 'is-cancelling';
      end
      else if FWorkerSlots > 1 then
      begin
        LBadgeTxt := 'Running · Slot #' + IntToStr(LRunIdx);
        LBadgeCls := 'is-running';
      end
      else
      begin
        LBadgeTxt := 'Running';
        LBadgeCls := 'is-running';
      end;
    end
    else
    begin
      Inc(LQueuePos);
      if LCancelling then
      begin
        LBadgeTxt := 'Cancelling…';
        LBadgeCls := 'is-cancelling';
      end
      else
      begin
        LBadgeTxt := 'Queued #' + IntToStr(LQueuePos);
        LBadgeCls := 'is-queued';
      end;
    end;

    LCard := document.createElement('div');
    LCard.className := 'queue-job-card' +
      IfThen(LCancelling, ' is-cancelling', IfThen(LStatus = 'queued', ' is-queued', ''));
    LCard.setAttribute('data-queue-job-id', LId);

    LTop := document.createElement('div');
    LTop.className := 'queue-job-top';
    LCopy := document.createElement('div');
    LCopy.className := 'queue-job-copy';
    LCopy.innerHTML :=
      '<div class="queue-job-badges">' +
      '<span class="queue-job-badge ' + LBadgeCls + '">' + EscapeHtml(LBadgeTxt) + '</span>' +
      '<span class="queue-job-kind">' + EscapeHtml(LKind) + '</span>' +
      '</div>' +
      '<div class="queue-job-name" title="' + EscapeHtml(LTitle + ' (' + LId + ')') + '">' +
      EscapeHtml(LTitle) + '</div>';
    LTop.appendChild(LCopy);

    LBtn := TJSHTMLButtonElement(document.createElement('button'));
    LBtn.setAttribute('type', 'button');
    LBtn.className := 'btn btn-danger queue-job-cancel-btn';
    LBtn.innerHTML := SvgIcon('stop') + IfThen(LCancelling, ' Stopping…', ' Cancel');
    LBtn.disabled := LCancelling;
    BindCancelBtn(LBtn, LId);
    LTop.appendChild(LBtn);
    LCard.appendChild(LTop);

    if LStatus = 'running' then
    begin
      LProgHost := document.createElement('div');
      LProgHost.className := 'queue-job-progress';
      DrawStudioProgress(LProgHost, LRow, True);
      LCard.appendChild(LProgHost);
    end
    else
    begin
      LWait := document.createElement('div');
      LWait.className := 'queue-job-waiting';
      LWait.textContent := IfThen(LCancelling,
        'Removing from queue…',
        IfThen(LRunCount > 0,
          'Waiting in line (# ' + IntToStr(LQueuePos) + ' next) for an open worker slot…',
          'Starting native worker…'));
      LCard.appendChild(LWait);
    end;

    LQueueEl.appendChild(LCard);
  end;
end;

procedure TStudioLearnWorkbench.PollActiveJob;
var
  LResp: TJSResponse;
  LData, LRow, LTermJob: TJSObject;
  LQueueJobs, LRunJobs, LWaitJobs: TJSArray;
  LTrackedKeys: TJSStringDynArray;
  I: Integer;
  LId, LStatus, LStage, LKind, LFocusDoneId: String;
  LHasMoreBatch, LAnyFinished, LStillActive: Boolean;
begin
  if not FOnline then Exit;
  window.clearTimeout(FPollTimer);

  { Register any newly submitted FActiveJobId }
  if FActiveJobId <> '' then
    FTrackedActiveIds[FActiveJobId] := True;

  try
    LResp := await(TJSResponse, ApiFetch('/api/studio/jobs', 'GET', ''));
    if not LResp.ok then
    begin
      if (LResp.status <> 404) and ((FActiveJobId <> '') or (Length(TJSObject.keys(FTrackedActiveIds)) > 0)) then
        FPollTimer := window.setTimeout(procedure begin PollActiveJob; end, 2500);
      Exit;
    end;

    LData := TJSObject(await(JSValue, LResp.json));
    if Trunc(JNum(LData, 'worker_slots', 0)) > 0 then
      FWorkerSlots := Trunc(JNum(LData, 'worker_slots', 2));
    if isArray(LData['jobs']) then
      FJobs := TJSArray(LData['jobs'])
    else
      FJobs := TJSArray.new;

    FJobs.sort(function(a, b: JSValue): NativeInt
      var
        LMa, LMb: Double;
      begin
        LMa := TrackCreatedMs(TJSObject(a));
        LMb := TrackCreatedMs(TJSObject(b));
        if LMa < LMb then Result := -1
        else if LMa > LMb then Result := 1
        else Result := CompareText(JStr(TJSObject(a), 'job_id'), JStr(TJSObject(b), 'job_id'));
      end);

    { Partition all live running + queued jobs: running first, then queued in FIFO order }
    LRunJobs := TJSArray.new;
    LWaitJobs := TJSArray.new;
    for I := 0 to FJobs.length - 1 do
    begin
      LRow := TJSObject(FJobs[I]);
      LId := JStr(LRow, 'job_id');
      LStatus := JStr(LRow, 'status');
      if LId = '' then Continue;
      if LStatus = 'running' then
      begin
        LRunJobs.push(LRow);
        FTrackedActiveIds[LId] := True;
      end
      else if LStatus = 'queued' then
      begin
        LWaitJobs.push(LRow);
        FTrackedActiveIds[LId] := True;
      end;
    end;

    LQueueJobs := TJSArray.new;
    for I := 0 to LRunJobs.length - 1 do LQueueJobs.push(LRunJobs[I]);
    for I := 0 to LWaitJobs.length - 1 do LQueueJobs.push(LWaitJobs[I]);

    { Detect any tracked job(s) that reached a terminal state }
    LAnyFinished := False;
    LFocusDoneId := '';
    LTrackedKeys := TJSObject.keys(FTrackedActiveIds);
    for I := 0 to High(LTrackedKeys) do
    begin
      LId := LTrackedKeys[I];
      LTermJob := FindJobById(LId);
      if LTermJob = nil then
      begin
        JSDelete(FTrackedActiveIds, LId);
        JSDelete(FCancellingIds, LId);
        if FActiveJobId = LId then FActiveJobId := '';
        Continue;
      end;
      LStatus := JStr(LTermJob, 'status');
      if (LStatus = 'running') or (LStatus = 'queued') then Continue;

      { Terminal transition for LId! }
      LAnyFinished := True;
      JSDelete(FTrackedActiveIds, LId);
      JSDelete(FCancellingIds, LId);

      LKind := JStr(LTermJob, 'kind', 'job');
      LStage := StudioStageText(JStr(LTermJob, 'stage'));
      if FActiveJobId = LId then FActiveJobId := '';

      if LStatus = 'completed' then
      begin
        if FBatchLearnTotal > 0 then Inc(FBatchLearnDone);
        ShowToast('Completed ' + LKind + ' (' + LId + ')');
        if Pos('instrumental_', LKind) = 1 then
          LFocusDoneId := LId;
      end
      else
      begin
        if LStatus <> 'cancelled' then
        begin
          ShowErrorBanner(
            IfThen(Pos('instrumental_', LKind) = 1, 'Generation failed', 'Job failed') + ' · ' + LId,
            JStr(LTermJob, 'error_message', JStr(LTermJob, 'error', LStage)) +
            ' — Try a shorter output length or a different slice, then run it again. Full details stay in Styles › Activity (Worker Job History).');
          if Pos('instrumental_', LKind) = 1 then
            LoadJobXRay(LId);
        end
        else
          ShowToast('Cancelled ' + LId);
      end;
    end;

    DrawJobsList;
    RenderLiveQueueBar(LQueueJobs);

    LStillActive := LQueueJobs.length > 0;
    LHasMoreBatch := Length(FBatchLearnQueue) > 0;

    if LAnyFinished then
    begin
      if (LFocusDoneId <> '') and (FInpaintStudio <> nil) and
         (FInpaintStudio.PendingJobId = LFocusDoneId) then
      begin
        DrawMusicLibrary;
        ShowJobResult(LFocusDoneId, False, False);
        FXRayJobId := LFocusDoneId;
        SyncXRaySongHeader;
        FInpaintStudio.NotifyExternalJobCompleted(LFocusDoneId);
      end
      else if (LFocusDoneId <> '') and (not LHasMoreBatch) and (not LStillActive) then
        ShowJobResult(LFocusDoneId, True)
      else if (LFocusDoneId <> '') and (not LHasMoreBatch) then
        DrawMusicLibrary;
      LoadStylesMetaAsync;
      LoadReviewsMetaAsync;
      if LHasMoreBatch and (LRunJobs.length < FWorkerSlots) then
        RunNextBatchLearnItem
      else if (not LHasMoreBatch) and (not LStillActive) then
      begin
        FBatchLearnTotal := 0;
        FBatchLearnDone := 0;
      end;
    end;

    if LStillActive then
    begin
      if (FActiveJobId = '') and (LQueueJobs.length > 0) then
        FActiveJobId := JStr(TJSObject(LQueueJobs[0]), 'job_id');
      FPollTimer := window.setTimeout(procedure begin PollActiveJob; end, 1200);
    end
    else
    begin
      FActiveJobId := '';
    end;
  except
    on E: Exception do
    begin
      SetLearnStatus('Job poll retrying (' + E.Message + ')…', False, False);
      if (FActiveJobId <> '') or (Length(TJSObject.keys(FTrackedActiveIds)) > 0) then
        FPollTimer := window.setTimeout(procedure begin PollActiveJob; end, 2500);
    end;
  end;
end;

procedure TStudioLearnWorkbench.ResetXRayLoadingState(const AJobId: String);
var
  LJob: TJSObject;
  LTitle: String;
  LEl: TJSElement;
begin
  FActiveXRay := nil;
  FActiveXRayJobId := '';
  FActiveScore := nil;
  LJob := FindJobById(AJobId);
  if LJob <> nil then LTitle := TrackShortTitle(LJob)
  else LTitle := AJobId;
  if El('xray-graph-badge') <> nil then
    El('xray-graph-badge').textContent := 'Loading…';
  if El('xray-graph-summary') <> nil then
    El('xray-graph-summary').textContent := 'Loading WFC graph diagnostics for ' + LTitle + '…';
  if El('xray-providers-grid') <> nil then
    El('xray-providers-grid').innerHTML :=
      '<p class="muted">Loading learned providers and graph diagnostics for <strong>' +
      EscapeHtml(LTitle) + '</strong>…</p>';
  LEl := El('xray-lineage-bar');
  if LEl <> nil then LEl.setAttribute('hidden', 'hidden');
  LEl := El('xray-acoustic-card');
  if LEl <> nil then LEl.setAttribute('hidden', 'hidden');
  LEl := El('xray-evolution-card');
  if LEl <> nil then LEl.setAttribute('hidden', 'hidden');
  LEl := El('xray-prod-card');
  if LEl <> nil then LEl.setAttribute('hidden', 'hidden');
  LEl := El('xray-orch-panel');
  if LEl <> nil then LEl.setAttribute('hidden', 'hidden');
  LEl := El('xray-phrase-card');
  if LEl <> nil then LEl.setAttribute('hidden', 'hidden');
  if (AJobId = FResultJobId) or (FStageMode <> 'xray') then
  begin
    if El('xray-ext-text') <> nil then El('xray-ext-text').textContent := 'Loading extraction diagnostics for ' + LTitle + '…';
    if El('xray-wfc-text') <> nil then El('xray-wfc-text').textContent := 'Loading WFC graph for ' + LTitle + '…';
    if El('xray-perf-text') <> nil then El('xray-perf-text').textContent := 'Loading performance diagnostics…';
  end;
  SyncXRaySongHeader;
end;

procedure TStudioLearnWorkbench.LoadJobXRay(const AJobId: String);
var
  LResp: TJSResponse;
  LData: TJSObject;
begin
  if (not FOnline) or (AJobId = '') then Exit;
  FXRayPendingId := AJobId;
  if FActiveXRayJobId <> AJobId then
    ResetXRayLoadingState(AJobId);
  try
    LResp := await(TJSResponse, ApiFetch('/api/studio/job-xray?id=' + encodeURIComponent(AJobId), 'GET', ''));
    if not LResp.ok then Exit;
    LData := TJSObject(await(JSValue, LResp.json));
    // Drop out-of-order responses when the user switched tracks mid-request
    if FXRayPendingId <> AJobId then Exit;
    FActiveXRay := LData;
    FActiveXRayJobId := AJobId;
    if isObject(LData['score']) then
      FActiveScore := TJSObject(LData['score'])
    else
      FActiveScore := nil;
    if El('btn-play-vocal-stem') <> nil then
    begin
      if isObject(LData['vocal_track']) and JBool(TJSObject(LData['vocal_track']), 'has_vocal_track', False) then
      begin
        El('btn-play-vocal-stem').removeAttribute('hidden');
        if El('stage-vocal-badge') <> nil then
          El('stage-vocal-badge').textContent := 'Split · ' +
            IntToStr(Trunc(JNum(TJSObject(LData['vocal_track']), 'syllable_count', 0))) + ' syl';
      end
      else
      begin
        El('btn-play-vocal-stem').setAttribute('hidden', 'hidden');
        if El('stage-vocal-badge') <> nil then
          El('stage-vocal-badge').textContent := 'Lead fallback';
      end;
    end;
    DrawXRayViews;
    SyncXRaySongHeader;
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
  LStyle, LSrc, LSlice, LFit, LNote, LDateTxt, LBpmTxt: String;
  LCreatedMs: Double;
begin
  if AProv = nil then Exit;
  LStyle := Trim(JStr(AProv, 'style_name', ''));
  LSrc := Trim(JStr(AProv, 'source_title', ''));
  LSlice := Trim(JStr(AProv, 'slice_label', ''));
  LFit := JStr(AProv, 'fit_rating', 'unreviewed');
  LNote := JStr(AProv, 'fit_note', '');
  LBpmTxt := FormatTrackBpmLabel(AProv, FActiveXRay);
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
    El('prov-bpm-badge').textContent := IfThen(LBpmTxt <> '', LBpmTxt, '— BPM');
  ApplyLearnerBadgeEl(El('prov-learner-badge'), AProv, FActiveXRay);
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
  LExt, LGraph, LProv, LAcProf, LProd, LBarObj, LPhrase, LPhrObj, LRhythmObj, LOrchObj, LOrchRow: TJSObject;
  LProvs, LInsts, LSamps, LBars, LPhrases, LPasses, LOrchArr: TJSArray;
  LHost, LCard, LAcCard, LProdCard, LOrchCard, LPhraseCard, LMgCard, LBarEl, LChipRow, LOrchRowEl: TJSElement;
  LTexBtn, LFeelBtn, LFxBtn, LDrumBtn, LGrooveBtn, LVoicBtn, LOrchBtn: TJSElement;
  I, J, LPct, LSubdiv, LBarIdxCap, LPhrIdxCap, LBarBpm, LMinBpm, LMaxBpm, LBaseBpm: Integer;
  LH, LChips, LPerfTxt, LArcName, LTexName, LFeelName, LFeelShort, LFxName, LFxShort, LBarFx: String;
  LPinArc, LPinTex, LPinFeel, LPinFx, LPinDrum, LPinGroove, LPinVoic, LTotMeta, LFxClass, LFxTelHtml, LEffTxt: String;
  LPinOrchBass, LPinOrchHarm, LPinOrchLead, LPinOrchPerc: String;
  LOrchBassName, LOrchHarmName, LOrchLeadName, LOrchPercName, LOrchHtml: String;
  LDrumName, LGrooveName, LVoicName, LRhythmFlow: String;
  LRoleName, LPinRole, LDensName, LTrackKey, LFeelFlow, LFxFlow, LBpmRangeTxt: String;
  LHasOrig, LHasAnyMg, LHasTempoVar, LHasFxPass, LHasUserPin: Boolean;
  LBeforeId, LParentTitle, LVariantKind, LNoteTxt: String;
  LParentJob: TJSObject;
  LLineageEl, LSeekBtn, LParentOpenBtn, LCmpBeforeBtn: TJSElement;
  LRatio: Double;
  procedure BindBarClick(const AEl: TJSElement; const AIdx: Integer);
  begin
    Listen(AEl, 'click', procedure(AE: TJSEvent) begin CycleBarArcPin(AIdx); end);
    Listen(AEl, 'keydown', procedure(AE: TJSEvent)
    var
      LKe: TJSKeyboardEvent;
      LNextEl: TJSElement;
    begin
      LKe := TJSKeyboardEvent(AE);
      if (LKe.key = 'Enter') or (LKe.key = ' ') then
      begin
        if AE.target = AEl then
        begin
          AE.preventDefault;
          CycleBarArcPin(AIdx);
        end;
      end
      else if (LKe.key = 'ArrowRight') and (AEl.nextElementSibling <> nil) then
      begin
        AE.preventDefault;
        LNextEl := AEl.nextElementSibling;
        TJSHTMLElement(LNextEl).focus;
      end
      else if (LKe.key = 'ArrowLeft') and (AEl.previousElementSibling <> nil) then
      begin
        AE.preventDefault;
        LNextEl := AEl.previousElementSibling;
        TJSHTMLElement(LNextEl).focus;
      end;
    end);
  end;
  procedure BindBarSeekClick(const AEl: TJSElement; const AIdx, ATotal: Integer);
  begin
    Listen(AEl, 'click', procedure(AE: TJSEvent)
    begin
      AE.stopPropagation;
      SeekAudioToBar(AIdx, ATotal);
    end);
  end;
  procedure BindTexClick(const AEl: TJSElement; const AIdx: Integer);
  begin
    Listen(AEl, 'click', procedure(AE: TJSEvent)
    begin
      AE.stopPropagation;
      CycleBarTexPin(AIdx);
    end);
  end;
  procedure BindFeelClick(const AEl: TJSElement; const AIdx: Integer);
  begin
    Listen(AEl, 'click', procedure(AE: TJSEvent)
    begin
      AE.stopPropagation;
      CycleBarFeelPin(AIdx);
    end);
  end;
  procedure BindFxClick(const AEl: TJSElement; const AIdx: Integer);
  begin
    Listen(AEl, 'click', procedure(AE: TJSEvent)
    begin
      AE.stopPropagation;
      CycleBarFxPin(AIdx);
    end);
  end;
  procedure BindDrumClick(const AEl: TJSElement; const AIdx: Integer);
  begin
    Listen(AEl, 'click', procedure(AE: TJSEvent)
    begin
      AE.stopPropagation;
      CycleBarDrumPin(AIdx);
    end);
  end;
  procedure BindGrooveClick(const AEl: TJSElement; const AIdx: Integer);
  begin
    Listen(AEl, 'click', procedure(AE: TJSEvent)
    begin
      AE.stopPropagation;
      CycleBarGroovePin(AIdx);
    end);
  end;
  procedure BindVoicClick(const AEl: TJSElement; const AIdx: Integer);
  begin
    Listen(AEl, 'click', procedure(AE: TJSEvent)
    begin
      AE.stopPropagation;
      CycleBarVoicPin(AIdx);
    end);
  end;
  procedure BindOrchInstClick(const AEl: TJSElement; const ABarIdx, ARoleIdx: Integer;
    const ACurrId: String);
  begin
    Listen(AEl, 'click', procedure(AE: TJSEvent)
    begin
      AE.stopPropagation;
      PinBarOrchInstrument(ABarIdx, ARoleIdx, ACurrId);
    end);
  end;
  procedure BindOrchPercClick(const AEl: TJSElement; const ABarIdx: Integer);
  begin
    Listen(AEl, 'click', procedure(AE: TJSEvent)
    begin
      AE.stopPropagation;
      CycleBarOrchPercPin(ABarIdx);
    end);
  end;
  procedure BindPhraseClick(const AEl: TJSElement; const AIdx: Integer);
  begin
    Listen(AEl, 'click', procedure(AE: TJSEvent) begin CyclePhraseRolePin(AIdx); end);
  end;
  procedure AddFxTelPill(const AClass, AText: String);
  begin
    LFxTelHtml := LFxTelHtml + '<span class="xray-fx-tel-pill' +
      IfThen(AClass <> '', ' ' + AClass, '') + '">' + EscapeHtml(AText) + '</span>';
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

  // 1. Update Original / Before / After compare buttons + availability guidance (U02)
  LHasOrig := JBool(FActiveXRay, 'has_original_reference', False);
  LBeforeId := JStr(FActiveXRay, 'before_job_id', '');
  if El('btn-cmp-orig') <> nil then
  begin
    TJSHTMLButtonElement(El('btn-cmp-orig')).disabled := not LHasOrig;
    El('btn-cmp-orig').setAttribute('title',
      IfThen(LHasOrig, 'Hear original source recording slice (separate timeline starting at 00:00)',
        'Original source slice is unavailable for saved-style or authored-only runs'));
  end;
  if El('btn-cmp-before') <> nil then
  begin
    TJSHTMLButtonElement(El('btn-cmp-before')).disabled := (LBeforeId = '');
    El('btn-cmp-before').setAttribute('title',
      IfThen(LBeforeId <> '', 'Hear parent track before this change (' + LBeforeId + ')',
        'Unavailable on fresh runs — Before activates on Re-Perform, Re-Solve, or Style Blend variants'));
  end;
  if El('cmp-availability-note') <> nil then
  begin
    LNoteTxt := 'Stems from this render keep your listening position.';
    if LBeforeId = '' then
      LNoteTxt := 'Before activates on Re-Perform, Re-Solve, or Style Blend variants. ' + LNoteTxt;
    if not LHasOrig then
      LNoteTxt := 'Original slice unavailable (direct/saved-style run). ' + LNoteTxt;
    El('cmp-availability-note').textContent := LNoteTxt;
  end;

  // 1b. E01 lightweight Variant Lineage strip when this run derives from a parent track
  LLineageEl := El('xray-lineage-bar');
  if LLineageEl <> nil then
  begin
    if LBeforeId <> '' then
    begin
      LParentJob := FindJobById(LBeforeId);
      if LParentJob <> nil then LParentTitle := TrackShortTitle(LParentJob)
      else LParentTitle := LBeforeId;
      LVariantKind := JStr(FindJobById(FActiveXRayJobId), 'kind', 'variant');
      if LVariantKind = 'instrumental_reperform' then LVariantKind := 'Re-Perform Variant'
      else if LVariantKind = 'instrumental_regenerate' then LVariantKind := 'WFC Re-Solve Variant'
      else if LVariantKind = 'instrumental_style' then LVariantKind := 'Style Blend Variant'
      else LVariantKind := 'Derived Variant';
      LLineageEl.innerHTML :=
        '<div class="xray-lineage-copy">' +
        '<span class="cat-badge">' + EscapeHtml(LVariantKind) + '</span>' +
        '<span>Derived from <strong>' + EscapeHtml(LParentTitle) + '</strong> (' + EscapeHtml(LBeforeId) + ')</span>' +
        '</div>' +
        '<div class="row-actions">' +
        '<button type="button" class="btn btn-sm" id="btn-lineage-open-parent">Inspect Parent X-Ray</button>' +
        '<button type="button" class="btn btn-sm btn-accent" id="btn-lineage-compare">Compare Before ↔ After</button>' +
        '</div>';
      LParentOpenBtn := El('btn-lineage-open-parent');
      if LParentOpenBtn <> nil then
        Listen(LParentOpenBtn, 'click', procedure(AE: TJSEvent) begin OpenSongXRay(LBeforeId); end);
      LCmpBeforeBtn := El('btn-lineage-compare');
      if LCmpBeforeBtn <> nil then
        Listen(LCmpBeforeBtn, 'click', procedure(AE: TJSEvent)
        begin
          if FResultJobId <> FActiveXRayJobId then
            ShowJobResult(FActiveXRayJobId, False, False);
          SetToolsOpen(True, 'stems');
          PlayCompareSlot('before', True);
        end);
      LLineageEl.removeAttribute('hidden');
    end
    else
      LLineageEl.setAttribute('hidden', 'hidden');
  end;

  // 2. Sync Quick Re-Render patch, engine & isolation controls to this track's settings
  if isArray(FActiveXRay['instruments']) then
  begin
    LInsts := TJSArray(FActiveXRay['instruments']);
    if (LInsts.length >= 3) then
    begin
      if SelectEl('reperf-bass') <> nil then SelectEl('reperf-bass').value := String(LInsts[0]);
      if SelectEl('reperf-harmony') <> nil then SelectEl('reperf-harmony').value := String(LInsts[1]);
      if SelectEl('reperf-lead') <> nil then SelectEl('reperf-lead').value := String(LInsts[2]);
      window.dispatchEvent(TJSEvent.new('pythian-picker-sync'));
    end;
  end;
  if isObject(FActiveXRay['physical_modeling']) then
  begin
    if InputEl('reperf-phys-strings') <> nil then
      InputEl('reperf-phys-strings').checked :=
        JBool(TJSObject(FActiveXRay['physical_modeling']), 'enabled', True);
    if InputEl('reperf-phys-drums') <> nil then
    begin
      if isObject(TJSObject(FActiveXRay['physical_modeling'])['drums']) then
        InputEl('reperf-phys-drums').checked :=
          JBool(TJSObject(TJSObject(FActiveXRay['physical_modeling'])['drums']), 'enabled', True)
      else
        InputEl('reperf-phys-drums').checked :=
          JBool(TJSObject(FActiveXRay['physical_modeling']), 'enabled', True);
    end;
    if SelectEl('reperf-phys-quality') <> nil then
      SelectEl('reperf-phys-quality').value :=
        LowerCase(Trim(JStr(TJSObject(FActiveXRay['physical_modeling']), 'quality', 'studio')));
  end
  else
  begin
    if InputEl('reperf-phys-strings') <> nil then InputEl('reperf-phys-strings').checked := True;
    if InputEl('reperf-phys-drums') <> nil then InputEl('reperf-phys-drums').checked := True;
    if SelectEl('reperf-phys-quality') <> nil then SelectEl('reperf-phys-quality').value := 'studio';
  end;
  SyncPhysicalSimParent('reperf-phys-');
  if SelectEl('reperf-harm-guard') <> nil then
  begin
    if JBool(FActiveXRay, 'harmonic_clash_guard', True) then
      SelectEl('reperf-harm-guard').value := 'on'
    else
      SelectEl('reperf-harm-guard').value := 'off';
  end;
  if SelectEl('reperf-adapt-pct') <> nil then
  begin
    if isObject(FActiveXRay['adaptive_timbre']) and
       JBool(TJSObject(FActiveXRay['adaptive_timbre']), 'enabled', False) then
    begin
      I := Trunc(JNum(TJSObject(FActiveXRay['adaptive_timbre']), 'pct', 0));
      if I <= 0 then SelectEl('reperf-adapt-pct').value := '0'
      else if I <= 32 then SelectEl('reperf-adapt-pct').value := '25'
      else if I <= 47 then SelectEl('reperf-adapt-pct').value := '40'
      else if I <= 65 then SelectEl('reperf-adapt-pct').value := '55'
      else if I <= 87 then SelectEl('reperf-adapt-pct').value := '75'
      else SelectEl('reperf-adapt-pct').value := '100';
    end
    else
      SelectEl('reperf-adapt-pct').value := '0';
  end;
  for I := 0 to 5 do
    if InputEl('reperf-part-' + IntToStr(I)) <> nil then
    begin
      if isArray(FActiveXRay['enabled_parts']) and
         (TJSArray(FActiveXRay['enabled_parts']).length > I) and
         isBoolean(TJSArray(FActiveXRay['enabled_parts'])[I]) then
        InputEl('reperf-part-' + IntToStr(I)).checked := Boolean(TJSArray(FActiveXRay['enabled_parts'])[I])
      else
        InputEl('reperf-part-' + IntToStr(I)).checked := True;
    end;
  if InputEl('reperf-variant-label') <> nil then
    InputEl('reperf-variant-label').value := '';
  InitRoleToneRigs(FReperfToneRigs);
  if isArray(FActiveXRay['tone_rigs']) then
  begin
    for I := 0 to Min(2, TJSArray(FActiveXRay['tone_rigs']).length - 1) do
      if isObject(TJSArray(FActiveXRay['tone_rigs'])[I]) then
        FReperfToneRigs[I] := TStudioToneRigModal.DecodeRigFromJS(
          TJSObject(TJSArray(FActiveXRay['tone_rigs'])[I]));
  end;
  SyncReperfToneButtons;
  FReperfPhysDrumsMode := IfThen((InputEl('reperf-phys-drums') = nil) or InputEl('reperf-phys-drums').checked, 'auto', 'off');
  FReperfHasCustomDrumRig := False;
  FReperfDrumRig := DefaultPhysicalDrumRig;
  if isObject(FActiveXRay['drum_rig']) then
  begin
    FReperfDrumRig := TStudioDrumRigModal.DecodeRigFromJS(TJSObject(FActiveXRay['drum_rig']));
    FReperfHasCustomDrumRig := True;
  end;
  SyncReperfDrumButton;
  RenderActiveChildTakes;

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
        IntToStr(Trunc(JNum(LGraph, 'provider_count', 0))) + IfThen(Trunc(JNum(LGraph, 'provider_count', 0)) = 1, ' provider · ', ' providers · ') +
        IntToStr(Trunc(JNum(LGraph, 'total_tokens', 0))) + IfThen(Trunc(JNum(LGraph, 'total_tokens', 0)) = 1, ' token', ' tokens');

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
          LEffTxt := FormatCatalogEffectsList(LProv['effects']);
          if (LEffTxt = '') and isArray(FActiveXRay['effects']) then
            LEffTxt := FormatCatalogEffectsList(FActiveXRay['effects']);
          LCard.innerHTML :=
            '<span class="xray-inst-badge">' +
            IfThen(LH = 'audio_proposed', 'Audio-Proposed (Experimental)', 'Operator-Selected') +
            '</span>' +
            '<strong>' + EscapeHtml(JoinJsonStrings(LProv['instruments'])) + '</strong>' +
            IfThen(LEffTxt <> '', '<span class="xray-inst-reason">FX: ' + EscapeHtml(LEffTxt) + '</span>', '') +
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
      LCard := El('xray-fx-telemetry');
      if LCard <> nil then
      begin
        LFxTelHtml := '';
        if isNumber(LAcProf['key_down_bloom']) then
          AddFxTelPill('is-bloom', 'Key Bloom ' + IntToStr(Max(0, Min(100, Round(JNum(LAcProf, 'key_down_bloom', 0) * 100.0)))) + '%');
        if isNumber(LAcProf['echo_strength']) then
        begin
          LPct := Max(0, Min(100, Round(JNum(LAcProf, 'echo_strength', 0) * 100.0)));
          LRatio := JNum(LAcProf, 'echo_delay_beat_ratio', 0);
          if isNumber(LAcProf['echo_delay_beat_ratio']) and (LRatio > 0.05) then
            AddFxTelPill('is-echo', 'Echo ' + IntToStr(LPct) + '% @ ' + FormatFloat('0.00', LRatio) + '×')
          else
            AddFxTelPill('is-echo', 'Echo ' + IntToStr(LPct) + '%');
        end;
        if isNumber(LAcProf['mid_stereo_width']) then
          AddFxTelPill('is-width', 'Mid Width ' + IntToStr(Max(0, Min(100, Round(JNum(LAcProf, 'mid_stereo_width', 0) * 100.0)))) + '%');
        if isNumber(LAcProf['modulation_depth']) then
          AddFxTelPill('is-mod', 'Mod ' + IntToStr(Max(0, Min(100, Round(JNum(LAcProf, 'modulation_depth', 0) * 100.0)))) + '%');
        if isNumber(LAcProf['low_width']) then
          AddFxTelPill('', 'Low Width ' + IntToStr(Max(0, Min(100, Round(JNum(LAcProf, 'low_width', 0) * 100.0)))) + '%');
        if isNumber(LAcProf['high_air_width']) then
          AddFxTelPill('', 'Air Width ' + IntToStr(Max(0, Min(100, Round(JNum(LAcProf, 'high_air_width', 0) * 100.0)))) + '%');
        if isNumber(LAcProf['mid_space_tail']) then
          AddFxTelPill('', 'Mid Tail ' + IntToStr(Max(0, Min(100, Round(JNum(LAcProf, 'mid_space_tail', 0) * 100.0)))) + '%');
        if isNumber(LAcProf['drum_micro_jitter']) then
          AddFxTelPill('', 'Drum Jitter ' + IntToStr(Max(0, Min(100, Round(JNum(LAcProf, 'drum_micro_jitter', 0) * 100.0)))) + '%');
        if isNumber(LAcProf['snare_layback']) then
          AddFxTelPill('', 'Snare Layback ' + IntToStr(Max(0, Min(100, Round(JNum(LAcProf, 'snare_layback', 0) * 100.0)))) + '%');
        if isNumber(LAcProf['hat_subdiv_16th']) then
          AddFxTelPill('', '16th Hat ' + IntToStr(Max(0, Min(100, Round(JNum(LAcProf, 'hat_subdiv_16th', 0) * 100.0)))) + '%');
        if isNumber(LAcProf['drum_dyn_contrast']) then
          AddFxTelPill('', 'Drum Dyn ' + IntToStr(Max(0, Min(100, Round(JNum(LAcProf, 'drum_dyn_contrast', 0) * 100.0)))) + '%');
        if isNumber(LAcProf['meter_numerator']) then
          AddFxTelPill('is-bloom', 'Meter ' + IntToStr(Max(2, Min(7, Trunc(JNum(LAcProf, 'meter_numerator', 4))))) +
            IfThen(Trunc(JNum(LAcProf, 'meter_numerator', 4)) = 6, '/8', '/4'));
        if isNumber(LAcProf['triplet_feel']) then
          AddFxTelPill('is-echo', 'Triplet ' + IntToStr(Max(0, Min(100, Round(JNum(LAcProf, 'triplet_feel', 0) * 100.0)))) + '%');
        if isNumber(LAcProf['syncopation']) then
          AddFxTelPill('is-width', 'Sync ' + IntToStr(Max(0, Min(100, Round(JNum(LAcProf, 'syncopation', 0) * 100.0)))) + '%');
        if isNumber(LAcProf['gallop_feel']) and (JNum(LAcProf, 'gallop_feel', 0) >= 0.05) then
          AddFxTelPill('is-mod', 'Gallop ' + IntToStr(Max(0, Min(100, Round(JNum(LAcProf, 'gallop_feel', 0) * 100.0)))) + '%');
        if isNumber(LAcProf['rhythmic_rest']) then
          AddFxTelPill('', 'Rest Pocket ' + IntToStr(Max(0, Min(100, Round(JNum(LAcProf, 'rhythmic_rest', 0) * 100.0)))) + '%');
        if LFxTelHtml <> '' then
        begin
          LCard.innerHTML := '<span class="xray-fx-tel-label">FX & Pocket</span>' + LFxTelHtml;
          LCard.removeAttribute('hidden');
        end
        else
          LCard.setAttribute('hidden', 'hidden');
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
    if InputEl('mg-evolution') <> nil then
    begin
      if isObject(FActiveXRay['evolution']) then
        InputEl('mg-evolution').value := IntToStr(Max(0, Min(10,
          Trunc(JNum(TJSObject(FActiveXRay['evolution']), 'steps_requested', 0)))))
      else
        InputEl('mg-evolution').value := '0';
      SyncEvolutionLabel('mg-evolution', 'mg-evolution-label');
  Listen(El('learn-pop-adapt-enabled'), 'change', procedure(AE: TJSEvent) begin SyncAdaptiveTimbreUI; end);
  Listen(El('learn-pop-adapt-pct'), 'input', procedure(AE: TJSEvent) begin SyncAdaptiveTimbreUI; end);
  SyncAdaptiveTimbreUI;
    end;
  end;
  RenderEvolutionXRayCard(FActiveXRay);
  RenderPhysicalModelingXRayCard(FActiveXRay);
  RenderAdaptiveTimbreXRayCard(FActiveXRay);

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
      LBaseBpm := Trunc(JNum(LProd, 'base_bpm', JNum(FActiveXRay, 'tempo_bpm', 0)));
      LMinBpm := Trunc(JNum(LProd, 'min_bpm', LBaseBpm));
      LMaxBpm := Trunc(JNum(LProd, 'max_bpm', LBaseBpm));
      LHasTempoVar := JBool(LProd, 'has_tempo_variation', False);
      if LHasTempoVar and (LMinBpm > 0) and (LMaxBpm > LMinBpm) then
        LBpmRangeTxt := IntToStr(LMinBpm) + '–' + IntToStr(LMaxBpm) + ' BPM (variable)'
      else if LBaseBpm > 0 then
        LBpmRangeTxt := IntToStr(LBaseBpm) + ' BPM (steady)'
      else
        LBpmRangeTxt := '';
      if El('xray-prod-badge') <> nil then
        El('xray-prod-badge').textContent := JStr(LProd, 'shape', '3-Pass WFC') +
          IfThen(JBool(LProd, 'learned_from_corpus', False),
            ' · Corpus-Learned (' + IntToStr(Trunc(JNum(LProd, 'learned_bar_count', 0))) + ' bars)',
            ' · Acoustic Priors Fallback');
      if El('xray-prod-summary') <> nil then
        El('xray-prod-summary').textContent :=
          IfThen(JStr(LProd, 'learned_summary', '') <> '', JStr(LProd, 'learned_summary', '') + ' · ', '') +
          'Textures: ' + JStr(LProd, 'texture_summary', 'warm_pocket') +
          IfThen(LBpmRangeTxt <> '', ' · ' + LBpmRangeTxt, '') +
          ' · Seed ' + IntToStr(Trunc(JNum(LProd, 'seed', 0)));
      if El('xray-prod-arc-flow') <> nil then
        El('xray-prod-arc-flow').textContent := 'Pass 0 (macro_arc): ' + JStr(LProd, 'arc_summary', '');
      if El('xray-prod-feel-flow') <> nil then
      begin
        LFeelFlow := Trim(JStr(LProd, 'feel_summary', ''));
        if LFeelFlow <> '' then
        begin
          El('xray-prod-feel-flow').textContent := 'Pass 2 (tempo_feel): ' + LFeelFlow +
            IfThen(LBpmRangeTxt <> '', ' · ' + LBpmRangeTxt, '');
          El('xray-prod-feel-flow').removeAttribute('hidden');
        end
        else
          El('xray-prod-feel-flow').setAttribute('hidden', 'hidden');
      end;
      LFxFlow := Trim(JStr(LProd, 'fx_summary', ''));
      if El('xray-prod-fx-flow') <> nil then
      begin
        if LFxFlow <> '' then
        begin
          El('xray-prod-fx-flow').textContent := 'Pass 3 (fx_space): ' + LFxFlow;
          El('xray-prod-fx-flow').removeAttribute('hidden');
        end
        else
          El('xray-prod-fx-flow').setAttribute('hidden', 'hidden');
      end;
      if El('xray-prod-rhythm-flow') <> nil then
      begin
        LRhythmFlow := '';
        if Trim(JStr(LProd, 'drum_phrase_summary', '')) <> '' then
          LRhythmFlow := LRhythmFlow + 'Pass 4 (drum): ' + Trim(JStr(LProd, 'drum_phrase_summary', ''));
        if Trim(JStr(LProd, 'groove_pattern_summary', '')) <> '' then
          LRhythmFlow := LRhythmFlow + IfThen(LRhythmFlow <> '', '  |  ', '') +
            'Pass 5 (pat): ' + Trim(JStr(LProd, 'groove_pattern_summary', ''));
        if Trim(JStr(LProd, 'voicing_summary', '')) <> '' then
          LRhythmFlow := LRhythmFlow + IfThen(LRhythmFlow <> '', '  |  ', '') +
            'Pass 6 (voic): ' + Trim(JStr(LProd, 'voicing_summary', ''));
        if isObject(FActiveXRay['rhythm_lattice']) then
        begin
          LRhythmObj := TJSObject(FActiveXRay['rhythm_lattice']);
          if JBool(LRhythmObj, 'enabled', False) then
            LRhythmFlow := LRhythmFlow + IfThen(LRhythmFlow <> '', '  |  ', '') +
              'Graph 4 (' + JStr(LRhythmObj, 'shape', '8x4 2D WFC') + '): ' +
              IntToStr(Trunc(JNum(LRhythmObj, 'bars_solved', 0))) + ' bars · ' +
              IfThen(Trim(JStr(LRhythmObj, 'sub_mode_summary', '')) <> '',
                'Subdiv: ' + Trim(JStr(LRhythmObj, 'sub_mode_summary', '')) + ' · ', '') +
              IfThen(isNumber(LRhythmObj['meter_numerator']),
                'Meter ' + IntToStr(Max(2, Min(7, Trunc(JNum(LRhythmObj, 'meter_numerator', 4))))) +
                IfThen(Trunc(JNum(LRhythmObj, 'meter_numerator', 4)) = 6, '/8', '/4') + ' · ', '') +
              IntToStr(Trunc(JNum(LRhythmObj, 'limb_collisions', 0))) + ' limb collisions · ' +
              IntToStr(Trunc(JNum(LRhythmObj, 'bass_kick_locked_hits', 0))) + ' bass-kick locks';
        end;
        if LRhythmFlow <> '' then
        begin
          El('xray-prod-rhythm-flow').textContent := LRhythmFlow;
          El('xray-prod-rhythm-flow').removeAttribute('hidden');
        end
        else
          El('xray-prod-rhythm-flow').setAttribute('hidden', 'hidden');
      end;
      LHasFxPass := LFxFlow <> '';
      if (not LHasFxPass) and isArray(LProd['passes']) then
      begin
        LPasses := TJSArray(LProd['passes']);
        for I := 0 to LPasses.length - 1 do
          if isString(LPasses[I]) and (String(LPasses[I]) = 'fx_space') then
          begin
            LHasFxPass := True;
            Break;
          end;
      end;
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
          LPinFeel := JStr(FMgBarFeelPins, IntToStr(I), '');
          LPinFx := JStr(FMgBarFxPins, IntToStr(I), '');
          LPinDrum := JStr(FMgBarDrumPins, IntToStr(I), '');
          LPinGroove := JStr(FMgBarGroovePins, IntToStr(I), '');
          LPinVoic := JStr(FMgBarVoicPins, IntToStr(I), '');
          LPinOrchBass := JStr(FMgBarOrchBassPins, IntToStr(I), '');
          LPinOrchHarm := JStr(FMgBarOrchHarmPins, IntToStr(I), '');
          LPinOrchLead := JStr(FMgBarOrchLeadPins, IntToStr(I), '');
          LPinOrchPerc := JStr(FMgBarOrchPercPins, IntToStr(I), '');
          LArcName := IfThen(LPinArc <> '', LPinArc, JStr(LBarObj, 'arc', 'arc_pulse'));
          LTexName := IfThen(LPinTex <> '', LPinTex, JStr(LBarObj, 'texture', 'tex_warm_pocket'));
          LFeelName := IfThen(LPinFeel <> '', LPinFeel, JStr(LBarObj, 'feel', 'feel_steady'));
          LFeelShort := StringReplace(LFeelName, 'feel_', '', []);
          LBarFx := Trim(JStr(LBarObj, 'fx', ''));
          LFxName := IfThen(LPinFx <> '', LPinFx, LBarFx);
          LFxShort := StringReplace(LFxName, 'fx_', '', []);
          LDrumName := IfThen(LPinDrum <> '', LPinDrum, Trim(JStr(LBarObj, 'drum_phrase', '')));
          LGrooveName := IfThen(LPinGroove <> '', LPinGroove, Trim(JStr(LBarObj, 'groove_pattern', '')));
          LVoicName := IfThen(LPinVoic <> '', LPinVoic, Trim(JStr(LBarObj, 'voicing_role', '')));
          LOrchBassName := IfThen(LPinOrchBass <> '', LPinOrchBass, Trim(JStr(LBarObj, 'orch_bass', '')));
          LOrchHarmName := IfThen(LPinOrchHarm <> '', LPinOrchHarm, Trim(JStr(LBarObj, 'orch_harmony', '')));
          LOrchLeadName := IfThen(LPinOrchLead <> '', LPinOrchLead, Trim(JStr(LBarObj, 'orch_lead', '')));
          LOrchPercName := IfThen(LPinOrchPerc <> '', LPinOrchPerc, Trim(JStr(LBarObj, 'orch_perc', '')));
          LHasUserPin := (LPinArc <> '') or (LPinTex <> '') or (LPinFeel <> '') or (LPinFx <> '') or
            (LPinDrum <> '') or (LPinGroove <> '') or (LPinVoic <> '') or
            (LPinOrchBass <> '') or (LPinOrchHarm <> '') or (LPinOrchLead <> '') or (LPinOrchPerc <> '');
          LPct := Trunc(JNum(LBarObj, 'dyn_pct', 100));
          LBarBpm := Trunc(JNum(LBarObj, 'bar_bpm', LBaseBpm));
          LTotMeta := 'bass:' + JStr(LBarObj, 'bass', 'sustain');
          if JStr(LBarObj, 'guitar', 'none') <> 'none' then
            LTotMeta := LTotMeta + ' · gtr:' + JStr(LBarObj, 'guitar', 'none')
          else
            LTotMeta := LTotMeta + ' · arp:' + JStr(LBarObj, 'arp', 'off');
          LBarEl := document.createElement('div');
          LBarEl.className := 'xray-prod-bar ' + StringReplace(LArcName, '_', '-', [rfReplaceAll]) +
            IfThen(LHasUserPin or JBool(LBarObj, 'pinned', False), ' is-pinned', '');
          LBarEl.setAttribute('role', 'button');
          LBarEl.setAttribute('tabindex', '0');
          LBarEl.setAttribute('aria-label', 'Bar ' + IntToStr(I + 1) + ': ' +
            StringReplace(LArcName, 'arc_', '', []) + ', ' + LFeelShort + ', ' +
            IntToStr(IfThen(LBarBpm > 0, LBarBpm, LBaseBpm)) + ' BPM. Press Enter to cycle arc pin.');
          LBarEl.setAttribute('title', 'Tap or press Enter to cycle macro_arc pin for Bar ' + IntToStr(I + 1));
          LBarEl.innerHTML :=
            '<div class="xray-prod-bar-top"><span>Bar ' + IntToStr(I + 1) +
            IfThen(LHasUserPin, ' <span class="xray-pin-tag">PIN</span>', '') +
            '</span><span>' + IfThen(LBarBpm > 0, IntToStr(LBarBpm) + ' BPM', IntToStr(LPct) + '%') +
            '<button type="button" class="xray-bar-seek-btn" title="Jump audio playback to Bar ' + IntToStr(I + 1) +
            '" aria-label="Jump audio to Bar ' + IntToStr(I + 1) + '">▶</button></span></div>' +
            '<div class="xray-prod-bar-meta">' + StringReplace(LArcName, 'arc_', '', []) + ' · ' + IntToStr(LPct) + '%</div>' +
            '<div class="xray-prod-bar-meta">' + LTotMeta + '</div>';
          LSeekBtn := LBarEl.querySelector('.xray-bar-seek-btn');
          if LSeekBtn <> nil then
            BindBarSeekClick(LSeekBtn, LBarIdxCap, LBars.length);
          LChipRow := document.createElement('div');
          LChipRow.className := 'xray-pin-chips-row';
          LTexBtn := document.createElement('button');
          LTexBtn.setAttribute('type', 'button');
          LTexBtn.className := 'xray-pin-chip' + IfThen(LPinTex <> '', ' is-pinned', '');
          LTexBtn.textContent := IfThen(LPinTex <> '', 'pin:', '') + StringReplace(LTexName, 'tex_', '', []);
          LTexBtn.setAttribute('title', 'Tap to cycle texture pin for Bar ' + IntToStr(I + 1));
          BindTexClick(LTexBtn, LBarIdxCap);
          LChipRow.appendChild(LTexBtn);
          LFeelBtn := document.createElement('button');
          LFeelBtn.setAttribute('type', 'button');
          LFeelBtn.className := 'xray-pin-chip xray-feel-chip feel-' + LFeelShort + IfThen(LPinFeel <> '', ' is-pinned', '');
          LFeelBtn.textContent := IfThen(LPinFeel <> '', 'pin:', '') + LFeelShort;
          LFeelBtn.setAttribute('title', 'Tap to cycle tempo/metric feel pin for Bar ' + IntToStr(I + 1));
          BindFeelClick(LFeelBtn, LBarIdxCap);
          LChipRow.appendChild(LFeelBtn);
          if (LBarFx <> '') or (LFxFlow <> '') or (LPinFx <> '') or LHasFxPass then
          begin
            LFxBtn := document.createElement('button');
            LFxBtn.setAttribute('type', 'button');
            LFxClass := 'xray-pin-chip xray-fx-chip';
            if LFxShort <> '' then
              LFxClass := LFxClass + ' fx-' + StringReplace(LFxShort, '_', '-', [rfReplaceAll]);
            if LPinFx <> '' then
              LFxClass := LFxClass + ' is-pinned';
            LFxBtn.className := LFxClass;
            if LFxShort <> '' then
              LFxBtn.textContent := IfThen(LPinFx <> '', 'pin:', '') + LFxShort
            else
              LFxBtn.textContent := 'fx:auto';
            LFxBtn.setAttribute('title', FormatBarFxTooltip(I, LBarObj));
            BindFxClick(LFxBtn, LBarIdxCap);
            LChipRow.appendChild(LFxBtn);
          end;
          if (LDrumName <> '') or (LPinDrum <> '') then
          begin
            LDrumBtn := document.createElement('button');
            LDrumBtn.setAttribute('type', 'button');
            LDrumBtn.className := 'xray-pin-chip' + IfThen(LPinDrum <> '', ' is-pinned', '');
            LDrumBtn.textContent := IfThen(LPinDrum <> '', 'pin:', 'dr:') + StringReplace(LDrumName, 'drum_', '', []);
            LDrumBtn.setAttribute('title', 'Tap to cycle drum_phrase (Pass 4) pin for Bar ' + IntToStr(I + 1));
            BindDrumClick(LDrumBtn, LBarIdxCap);
            LChipRow.appendChild(LDrumBtn);
          end;
          if (LGrooveName <> '') or (LPinGroove <> '') then
          begin
            LGrooveBtn := document.createElement('button');
            LGrooveBtn.setAttribute('type', 'button');
            LGrooveBtn.className := 'xray-pin-chip' + IfThen(LPinGroove <> '', ' is-pinned', '');
            LGrooveBtn.textContent := IfThen(LPinGroove <> '', 'pin:', 'pat:') + StringReplace(LGrooveName, 'gp_', '', []);
            LGrooveBtn.setAttribute('title', 'Tap to cycle groove_pattern (Pass 5) pin for Bar ' + IntToStr(I + 1));
            BindGrooveClick(LGrooveBtn, LBarIdxCap);
            LChipRow.appendChild(LGrooveBtn);
          end;
          if (LVoicName <> '') or (LPinVoic <> '') then
          begin
            LVoicBtn := document.createElement('button');
            LVoicBtn.setAttribute('type', 'button');
            LVoicBtn.className := 'xray-pin-chip' + IfThen(LPinVoic <> '', ' is-pinned', '');
            LVoicBtn.textContent := IfThen(LPinVoic <> '', 'pin:', 'voic:') + StringReplace(LVoicName, 'voic_', '', []);
            LVoicBtn.setAttribute('title', 'Tap to cycle voicing_role (Pass 6) pin for Bar ' + IntToStr(I + 1));
            BindVoicClick(LVoicBtn, LBarIdxCap);
            LChipRow.appendChild(LVoicBtn);
          end;
          LBarEl.appendChild(LChipRow);
          if (LOrchBassName <> '') or (LOrchHarmName <> '') or
             (LOrchLeadName <> '') or (LOrchPercName <> '') then
          begin
            LOrchRowEl := document.createElement('div');
            LOrchRowEl.className := 'xray-orch-row';
            if LOrchBassName <> '' then
            begin
              LOrchBtn := document.createElement('button');
              LOrchBtn.setAttribute('type', 'button');
              LOrchBtn.className := 'xray-orch-chip orch-role-bass' + IfThen(LPinOrchBass <> '', ' is-pinned', '');
              LOrchBtn.textContent := IfThen(LPinOrchBass <> '', 'pin:', 'B:') + LOrchBassName;
              LOrchBtn.setAttribute('title', 'Pass 7 (orch_bass) · Tap to pick/clear bar Bass instrument from 104 catalog');
              BindOrchInstClick(LOrchBtn, LBarIdxCap, 0, LOrchBassName);
              LOrchRowEl.appendChild(LOrchBtn);
            end;
            if LOrchHarmName <> '' then
            begin
              LOrchBtn := document.createElement('button');
              LOrchBtn.setAttribute('type', 'button');
              LOrchBtn.className := 'xray-orch-chip orch-role-harm' + IfThen(LPinOrchHarm <> '', ' is-pinned', '');
              LOrchBtn.textContent := IfThen(LPinOrchHarm <> '', 'pin:', 'H:') + LOrchHarmName;
              LOrchBtn.setAttribute('title', 'Pass 8 (orch_harmony) · Tap to pick/clear bar Harmony instrument from 104 catalog');
              BindOrchInstClick(LOrchBtn, LBarIdxCap, 1, LOrchHarmName);
              LOrchRowEl.appendChild(LOrchBtn);
            end;
            if LOrchLeadName <> '' then
            begin
              LOrchBtn := document.createElement('button');
              LOrchBtn.setAttribute('type', 'button');
              LOrchBtn.className := 'xray-orch-chip orch-role-lead' + IfThen(LPinOrchLead <> '', ' is-pinned', '');
              LOrchBtn.textContent := IfThen(LPinOrchLead <> '', 'pin:', 'L:') + LOrchLeadName;
              LOrchBtn.setAttribute('title', 'Pass 9 (orch_lead) · Tap to pick/clear bar Lead instrument from 104 catalog');
              BindOrchInstClick(LOrchBtn, LBarIdxCap, 2, LOrchLeadName);
              LOrchRowEl.appendChild(LOrchBtn);
            end;
            if LOrchPercName <> '' then
            begin
              LOrchBtn := document.createElement('button');
              LOrchBtn.setAttribute('type', 'button');
              LOrchBtn.className := 'xray-orch-chip orch-role-perc' + IfThen(LPinOrchPerc <> '', ' is-pinned', '');
              LOrchBtn.textContent := IfThen(LPinOrchPerc <> '', 'pin:', 'P:') +
                StringReplace(StringReplace(LOrchPercName, 'kit_', '', []), '+none', '', []);
              LOrchBtn.setAttribute('title', 'Pass 10 (orch_perc) · Tap to cycle percussion kit + aux percussion pin');
              BindOrchPercClick(LOrchBtn, LBarIdxCap);
              LOrchRowEl.appendChild(LOrchBtn);
            end;
            LBarEl.appendChild(LOrchRowEl);
          end;
          BindBarClick(LBarEl, LBarIdxCap);
          LHost.appendChild(LBarEl);
        end;
      end;
    end
    else
      LProdCard.setAttribute('hidden', 'hidden');
  end;

  // 4c-ii. WFC Orchestration Neighbor Graph & Multi-Percussion Panel (Passes 7-10)
  LOrchCard := El('xray-orch-panel');
  if LOrchCard <> nil then
  begin
    if isObject(FActiveXRay['orchestration_summary']) and
       JBool(TJSObject(FActiveXRay['orchestration_summary']), 'enabled', False) then
    begin
      LOrchObj := TJSObject(FActiveXRay['orchestration_summary']);
      LOrchCard.removeAttribute('hidden');
      if El('xray-orch-badge') <> nil then
      begin
        if JBool(LOrchObj, 'dynamic_mode', False) then
          El('xray-orch-badge').textContent := 'Dynamic 11-Pass WFC'
        else
          El('xray-orch-badge').textContent := 'Locked Trio';
      end;
      if El('xray-orch-summary') <> nil then
        El('xray-orch-summary').textContent :=
          IfThen(Trim(JStr(LOrchObj, 'voices_summary', '')) <> '',
            'Active voices: ' + JStr(LOrchObj, 'voices_summary', '') + ' · ', '') +
          IfThen(Trunc(JNum(LOrchObj, 'source_windows', 0)) > 0,
            IntToStr(Trunc(JNum(LOrchObj, 'source_windows', 0))) + ' learned windows · ', '') +
          'Default kit: ' + JStr(LOrchObj, 'default_kit', 'standard') +
          IfThen((JStr(LOrchObj, 'default_aux', 'none') <> '') and (JStr(LOrchObj, 'default_aux', 'none') <> 'none'),
            ' + ' + JStr(LOrchObj, 'default_aux', ''), '');

      if El('xray-orch-voices') <> nil then
      begin
        LOrchHtml := '';
        if isArray(LOrchObj['voices']) and (TJSArray(LOrchObj['voices']).length > 0) then
        begin
          LOrchArr := TJSArray(LOrchObj['voices']);
          LOrchHtml := '<div class="xray-orch-label">Learned / Blended Instrument Pool (' +
            IntToStr(LOrchArr.length) + ' voices)</div><div class="xray-orch-pills">';
          for I := 0 to Min(15, LOrchArr.length - 1) do
          begin
            LOrchRow := TJSObject(LOrchArr[I]);
            LOrchHtml := LOrchHtml + '<span class="xray-orch-pill">' +
              EscapeHtml(JStr(LOrchRow, 'id', '')) +
              '<span class="orch-wt">' + IntToStr(Round(JNum(LOrchRow, 'weight', 0) * 100)) + '%</span></span>';
          end;
          LOrchHtml := LOrchHtml + '</div>';
        end;
        El('xray-orch-voices').innerHTML := LOrchHtml;
      end;

      if El('xray-orch-pairs') <> nil then
      begin
        LOrchHtml := '';
        if isArray(LOrchObj['top_harm_lead_pairs']) and (TJSArray(LOrchObj['top_harm_lead_pairs']).length > 0) then
        begin
          LOrchArr := TJSArray(LOrchObj['top_harm_lead_pairs']);
          LOrchHtml := LOrchHtml + '<div class="xray-orch-pair-card"><div class="xray-orch-label">Top Harmony ↔ Lead Neighbor Pairs</div>';
          for I := 0 to Min(5, LOrchArr.length - 1) do
          begin
            LOrchRow := TJSObject(LOrchArr[I]);
            LOrchHtml := LOrchHtml + '<div class="xray-orch-pair-row"><span class="xray-orch-pair-names">' +
              EscapeHtml(JStr(LOrchRow, 'harmony', '')) +
              '<span class="xray-orch-pair-arrow">↔</span>' +
              EscapeHtml(JStr(LOrchRow, 'lead', '')) + '</span><span class="xray-orch-pair-pct">' +
              IntToStr(Round(JNum(LOrchRow, 'weight', 0) * 100)) + '%</span></div>';
          end;
          LOrchHtml := LOrchHtml + '</div>';
        end;
        if isArray(LOrchObj['top_harm_kit_pairs']) and (TJSArray(LOrchObj['top_harm_kit_pairs']).length > 0) then
        begin
          LOrchArr := TJSArray(LOrchObj['top_harm_kit_pairs']);
          LOrchHtml := LOrchHtml + '<div class="xray-orch-pair-card"><div class="xray-orch-label">Top Harmony ↔ Percussion Kit Pairs</div>';
          for I := 0 to Min(5, LOrchArr.length - 1) do
          begin
            LOrchRow := TJSObject(LOrchArr[I]);
            LOrchHtml := LOrchHtml + '<div class="xray-orch-pair-row"><span class="xray-orch-pair-names">' +
              EscapeHtml(JStr(LOrchRow, 'harmony', '')) +
              '<span class="xray-orch-pair-arrow">↔</span>' +
              EscapeHtml(JStr(LOrchRow, 'kit', '')) + '</span><span class="xray-orch-pair-pct">' +
              IntToStr(Round(JNum(LOrchRow, 'weight', 0) * 100)) + '%</span></div>';
          end;
          LOrchHtml := LOrchHtml + '</div>';
        end;
        El('xray-orch-pairs').innerHTML := LOrchHtml;
      end;

      if El('xray-orch-perc') <> nil then
      begin
        LOrchHtml := '';
        if isArray(LOrchObj['kit_weights']) and (TJSArray(LOrchObj['kit_weights']).length > 0) then
        begin
          LOrchArr := TJSArray(LOrchObj['kit_weights']);
          LOrchHtml := LOrchHtml + '<div class="xray-orch-label">Learned Percussion Kits &amp; Aux Percussion</div><div class="xray-orch-pills">';
          for I := 0 to LOrchArr.length - 1 do
          begin
            LOrchRow := TJSObject(LOrchArr[I]);
            LOrchHtml := LOrchHtml + '<span class="xray-orch-pill">' +
              EscapeHtml(JStr(LOrchRow, 'label', JStr(LOrchRow, 'key', ''))) +
              '<span class="orch-wt">' + IntToStr(Round(JNum(LOrchRow, 'weight', 0) * 100)) + '%</span></span>';
          end;
          if isArray(LOrchObj['aux_weights']) then
          begin
            LOrchArr := TJSArray(LOrchObj['aux_weights']);
            for I := 0 to LOrchArr.length - 1 do
            begin
              LOrchRow := TJSObject(LOrchArr[I]);
              if JStr(LOrchRow, 'key', '') = 'none' then Continue;
              LOrchHtml := LOrchHtml + '<span class="xray-orch-pill">Aux: ' +
                EscapeHtml(JStr(LOrchRow, 'label', JStr(LOrchRow, 'key', ''))) +
                '<span class="orch-wt">' + IntToStr(Round(JNum(LOrchRow, 'weight', 0) * 100)) + '%</span></span>';
            end;
          end;
          LOrchHtml := LOrchHtml + '</div>';
        end;
        El('xray-orch-perc').innerHTML := LOrchHtml;
      end;
    end
    else
      LOrchCard.setAttribute('hidden', 'hidden');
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
  SyncToolsHealthDot;
  SyncNowPlayingHeader;

  // 7. Draw Unified Stage Piano Roll from real decoded decision journal!
  if El('learned-score-meta') <> nil then
    El('learned-score-meta').textContent :=
      'Showing ' + IntToStr(Trunc(JNum(FActiveScore, 'preview_cells', 0))) + ' of ' +
      IntToStr(Trunc(JNum(FActiveXRay, 'total_cells', 0))) + ' WFC cells · ' +
      IfThen(FormatTrackBpmLabel(nil, FActiveXRay) <> '', FormatTrackBpmLabel(nil, FActiveXRay),
        IntToStr(Trunc(JNum(FActiveXRay, 'tempo_bpm', 116))) + ' BPM') + ' · Seed ' +
      IntToStr(Trunc(JNum(FActiveXRay, 'seed', 0)));
  DrawJobPianoRoll(CanvasEl('learned-piano-canvas'), FActiveScore, 0, FResultPart);
  SyncVoxelStageData(False);
end;

procedure TStudioLearnWorkbench.ShowJobResult(const AJobId: String;
  const ASwitchToStage: Boolean; const AAutoPlay: Boolean);
var
  LSel: TJSHTMLSelectElement;
  LDock: TJSElement;
  LPendingSec: Double;
begin
  if AJobId = '' then Exit;
  LPendingSec := FPendingSeekSec;
  FResultJobId := AJobId;
  if FStageMode <> 'xray' then
    FXRayJobId := AJobId;
  FActiveCompare := 'after';
  if FTrackMastersJobId <> AJobId then
  begin
    FTrackMasters := nil;
    FTrackMastersJobId := '';
    FActiveMasterId := JStr(TrackProv(FindJobById(AJobId)), 'default_master_id', '');
    FSelectedMasterId := FActiveMasterId;
  end;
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
  ResetNowPlayingClock;
  FPendingSeekSec := LPendingSec;
  SyncNowPlayingHeader;
  DrawToolAlbumChecks;
  RenderActiveChildTakes;
  SyncPlayingUI;
  PlayCompareSlot('after', AAutoPlay);
  if (FStageMode <> 'xray') or (FXRayJobId = AJobId) then
    LoadJobXRay(AJobId);
  LoadTrackMastersAsync(AJobId);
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
    LLabel := 'Auditioning Original source recording slice (separate timeline starting at 00:00 · ' + FResultJobId + ').';
    FResultPart := 7;
    FResultAudioJobId := LTargetJob;
    FResultAudioSlot := 'orig';
    FPendingSeekSec := -1;
    SyncMasterLoudnessGain;
    LoadAudioViaFetch(True, '/api/studio/instrumental-audio?job=' + encodeURIComponent(LTargetJob) +
      '&part=' + IntToStr(LTargetPart), LLabel, True);
  end
  else if ASlot = 'before' then
  begin
    LBeforeId := JStr(FActiveXRay, 'before_job_id', '');
    if LBeforeId = '' then Exit;
    FResultPart := 6;
    FResultAudioJobId := LBeforeId;
    FResultAudioSlot := 'before';
    FPendingSeekSec := -1;
    SyncMasterLoudnessGain;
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
  LUrl, LPartLabel, LStatusTxt: String;
  LAudio: TJSHTMLAudioElement;
  LSameRender, LWasPlaying, LShouldPlay: Boolean;
  LPrevSec: Double;
begin
  if FResultJobId = '' then Exit;
  LAudio := AudioEl('learn-result-audio');
  LSameRender := (FResultAudioJobId = FResultJobId) and (FResultAudioSlot = 'after') and
    (LAudio <> nil) and (LAudio.src <> '');
  LPrevSec := 0.0;
  LWasPlaying := False;
  if LSameRender then
  begin
    if (not IsNaN(LAudio.currentTime)) and (LAudio.currentTime > 0.0) then
      LPrevSec := LAudio.currentTime;
    LWasPlaying := (not LAudio.paused) and (not LAudio.ended);
  end;

  FResultPart := APart;
  FActiveCompare := 'after';
  FResultAudioJobId := FResultJobId;
  FResultAudioSlot := 'after';
  if El('btn-cmp-orig') <> nil then El('btn-cmp-orig').classList.remove('active');
  if El('btn-cmp-before') <> nil then El('btn-cmp-before').classList.remove('active');
  if El('btn-cmp-after') <> nil then El('btn-cmp-after').classList.add('active');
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
  if (APart = 6) and (FActiveMasterId <> '') then
  begin
    LUrl := LUrl + '&master=' + encodeURIComponent(FActiveMasterId);
    LPartLabel := 'Mastered Mix';
  end;

  { U02: Preserve exact playback position (and paused state if paused mid-track)
    when soloing stems or flipping Original <-> Mastered from the same render. }
  LShouldPlay := AAutoPlay;
  if LSameRender and (LPrevSec > 0.05) then
  begin
    FPendingSeekSec := LPrevSec;
    LShouldPlay := LWasPlaying;
    LStatusTxt := 'Switched to ' + LPartLabel + ' at ' + FormatClock(LPrevSec) +
      IfThen(LWasPlaying, '', ' (paused)') + ' · ' + FResultJobId;
  end
  else
    LStatusTxt := 'Loaded ' + LPartLabel + ' (' + FResultJobId + ').';

  SyncMasterLoudnessGain;
  SyncNowPlayingHeader;
  RenderMasterPanel;
  if FActiveScore <> nil then
    DrawJobPianoRoll(CanvasEl('learned-piano-canvas'), FActiveScore, 0, FResultPart);
  LoadAudioViaFetch(True, LUrl, LStatusTxt, LShouldPlay);
end;

procedure TStudioLearnWorkbench.TickPlayhead;
var
  LAudio, LSlAudio: TJSHTMLAudioElement;
  LFrac, LFrame, LPct, LSpan, LNowMs, LDtSec: Double;
  LHead: TJSElement;
  LIsPlaying: Boolean;
begin
  LNowMs := TJSDate.now;
  if FLastTickMs <= 0.0 then LDtSec := 0.016
  else LDtSec := Max(0.004, Min(0.08, (LNowMs - FLastTickMs) / 1000.0));
  FLastTickMs := LNowMs;

  // 1. Stage Tools Piano Roll playhead
  if FToolsOpen and (FActiveToolTab = 'xray') and (FActiveScore <> nil) then
  begin
    LAudio := AudioEl('learn-result-audio');
    if (LAudio <> nil) and (not LAudio.paused) and (LAudio.duration > 0) and (not IsNaN(LAudio.duration)) then
    begin
      LFrac := LAudio.currentTime / LAudio.duration;
      DrawJobPianoRoll(CanvasEl('learned-piano-canvas'), FActiveScore, LFrac, FResultPart);
    end;
  end;

  // 1b. Interactive 3D Multi-Graph Voxel Stage 60 FPS animation & variable-tempo playhead
  if (FStageMode = 'xray') and (FGraphMode = 'lattice') and (FVoxelStage <> nil) then
  begin
    LAudio := AudioEl('learn-result-audio');
    LIsPlaying := (LAudio <> nil) and (not LAudio.paused) and (not LAudio.ended) and
      (LAudio.src <> '') and (FResultJobId = ActiveXRayTargetId);
    if (LAudio <> nil) and (LAudio.src <> '') and (not FVoxelScrubbing) and (FResultJobId = ActiveXRayTargetId) then
      FVoxelStage.UpdatePlayback(LAudio.currentTime, LIsPlaying);
    FVoxelStage.Tick(LDtSec);
  end;

  // 2. Tactile Clip Slicer live playhead cursor
  LHead := El('slicer-playhead');
  if (LHead <> nil) and (FSlicerEntry <> nil) then
  begin
    LSlAudio := AudioEl('slicer-audio');
    if (LSlAudio <> nil) and (not LSlAudio.paused) and (LSlAudio.duration > 0) and
       (not IsNaN(LSlAudio.duration)) and
       (FSlicerAuditionEntryId = JStr(FSlicerEntry, 'entry_id')) and
       (FSlicerAuditionEndFrame > FSlicerAuditionStartFrame) then
    begin
      LFrac := Max(0.0, Min(1.0, LSlAudio.currentTime / LSlAudio.duration));
      LFrame := FSlicerAuditionStartFrame + LFrac * (FSlicerAuditionEndFrame - FSlicerAuditionStartFrame);
      FSlicerPlayheadFrame := LFrame;
      LSpan := Max(1.0, FSlicerViewEnd - FSlicerViewStart);
      LPct := ((LFrame - FSlicerViewStart) / LSpan) * 100.0;
      if (LPct >= 0.0) and (LPct <= 100.0) then
      begin
        LHead.removeAttribute('hidden');
        TJSHTMLElement(LHead).style.setProperty('left', FormatFloat('0.00', LPct) + '%');
      end
      else
        LHead.setAttribute('hidden', 'hidden');
    end;
  end;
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
  LHost, LRow, LInfo, LActions: TJSElement;
  LBtn: TJSHTMLButtonElement;
  LSelA, LSelB, LBulkBase: TJSHTMLSelectElement;
  LOpt: TJSHTMLOptionElement;
  LItem: TJSObject;
  I: Integer;
  LId, LName, LPrevBulkBase, LPrevSelA, LPrevSelB, LOptLabel, LDateShort, LDateFull: String;
  LCreatedMs, LNowMs: Double;
begin
  LHost := El('styles-list');
  if LHost = nil then Exit;
  LHost.innerHTML := '';
  LNowMs := TJSDate.now;
  LSelA := SelectEl('blend-style-a');
  LSelB := SelectEl('blend-style-b');
  LBulkBase := SelectEl('bulk-base-style');
  LPrevBulkBase := '';
  LPrevSelA := '';
  LPrevSelB := '';
  if LBulkBase <> nil then
  begin
    LPrevBulkBase := LBulkBase.value;
    LBulkBase.innerHTML := '<option value="">None · Learn fresh from selected audio only</option>';
  end;
  if LSelA <> nil then
  begin
    LPrevSelA := LSelA.value;
    LSelA.innerHTML := '';
  end;
  if LSelB <> nil then
  begin
    LPrevSelB := LSelB.value;
    LSelB.innerHTML := '';
  end;

  El('styles-count').textContent := IntToStr(FStyles.length) + ' styles';
  if El('subtab-styles-badge') <> nil then
    El('subtab-styles-badge').textContent := IntToStr(FStyles.length);
  if FStyles.length = 0 then
  begin
    LHost.innerHTML := '<p class="muted">No saved learned styles yet. Learn from a recording in Samples and save it from Stage.</p>';
    if (El('learn-style-popover') <> nil) and (not El('learn-style-popover').hasAttribute('hidden')) then
      RenderLearnStylePopoverStyles;
    Exit;
  end;

  for I := 0 to FStyles.length - 1 do
  begin
    LItem := TJSObject(FStyles[I]);
    LId := JStr(LItem, 'id');
    LName := JStr(LItem, 'name', 'Saved style');
    LCreatedMs := JNum(LItem, 'created_at_ms', 0);
    LDateShort := FormatStyleDateTime(LCreatedMs, LNowMs);
    LDateFull := FormatTrackDateFull(LCreatedMs);
    if LDateShort <> '' then
      LOptLabel := LName + ' · ' + LDateShort
    else
      LOptLabel := LName;

    if LBulkBase <> nil then
    begin
      LOpt := TJSHTMLOptionElement(document.createElement('option'));
      LOpt.value := LId; LOpt.textContent := LOptLabel;
      LBulkBase.appendChild(LOpt);
    end;
    if LSelA <> nil then
    begin
      LOpt := TJSHTMLOptionElement(document.createElement('option'));
      LOpt.value := LId; LOpt.textContent := LOptLabel;
      LSelA.appendChild(LOpt);
    end;
    if LSelB <> nil then
    begin
      LOpt := TJSHTMLOptionElement(document.createElement('option'));
      LOpt.value := LId; LOpt.textContent := LOptLabel;
      LSelB.appendChild(LOpt);
    end;

    LRow := document.createElement('div');
    LRow.className := 'list-row';
    LInfo := document.createElement('div');
    LInfo.innerHTML :=
      '<div class="list-row-title">' + EscapeHtml(LName) + '</div>' +
      '<div class="list-row-meta">' +
      IfThen(LDateShort <> '',
        '<span title="Created ' + EscapeHtml(LDateFull) + '">Created ' + EscapeHtml(LDateShort) + '</span> · ', '') +
      IntToStr(Trunc(JNum(LItem, 'provider_count', 9))) +
      ' WFC providers · ' + IntToStr(Trunc(JNum(LItem, 'source_count', 1))) + ' source(s) · ' +
      FormatFloat('0.0', JNum(LItem, 'bytes', 0) / 1024.0) + ' KiB' +
      IfThen(JBool(LItem, 'has_form', False) and (JNum(LItem, 'preferred_duration_ms', 0) >= 2000),
        ' <span class="badge form-lock-badge" title="This style learned a song form, so Generate uses its own length instead of the Generate Length picker">Form length ' +
        FormatClock(JNum(LItem, 'preferred_duration_ms', 0) / 1000.0) + '</span>', '') +
      IfThen(JBool(LItem, 'adaptive_timbre_enabled', False) and (Trunc(JNum(LItem, 'adaptive_timbre_pct', 0)) > 0),
        ' <span class="badge adapt-saved-badge" title="This saved style was learned with Adaptive Timbre baked into its Style Sound mix">Adaptive ' +
        IntToStr(Trunc(JNum(LItem, 'adaptive_timbre_pct', 0))) + '%</span>', '') +
      '</div>';
    LRow.appendChild(LInfo);

    LActions := document.createElement('div');
    LActions.className := 'row-actions';

    LBtn := TJSHTMLButtonElement(document.createElement('button'));
    LBtn.setAttribute('type', 'button');
    LBtn.className := 'btn btn-sm btn-accent';
    LBtn.innerHTML := SvgIcon('spark') + ' Generate';
    LBtn.setAttribute('data-style-id', LId);
    Listen(LBtn, 'click', procedure(AE: TJSEvent)
    begin
      StartStyleGenerate(TJSElement(AE.currentTarget).getAttribute('data-style-id'), nil);
    end);
    LActions.appendChild(LBtn);

    LBtn := TJSHTMLButtonElement(document.createElement('button'));
    LBtn.setAttribute('type', 'button');
    LBtn.className := 'mini-btn';
    LBtn.title := 'Rename saved style';
    LBtn.setAttribute('aria-label', 'Rename style ' + LName);
    LBtn.setAttribute('data-style-id', LId);
    LBtn.setAttribute('data-style-name', LName);
    LBtn.setAttribute('data-style-created-ms', FloatToStr(LCreatedMs));
    LBtn.innerHTML := SvgIcon('edit');
    Listen(LBtn, 'click', procedure(AE: TJSEvent)
    var
      LTargetEl: TJSElement;
      LTargetMs: Double;
    begin
      LTargetEl := TJSElement(AE.currentTarget);
      LTargetMs := StrToFloatDef(LTargetEl.getAttribute('data-style-created-ms'), 0);
      OpenStyleRenameModal(
        LTargetEl.getAttribute('data-style-id'),
        LTargetEl.getAttribute('data-style-name'),
        LTargetMs);
    end);
    LActions.appendChild(LBtn);

    LBtn := TJSHTMLButtonElement(document.createElement('button'));
    LBtn.setAttribute('type', 'button');
    LBtn.className := 'mini-btn mini-btn-danger';
    LBtn.title := 'Delete saved style';
    LBtn.setAttribute('aria-label', 'Delete style ' + LName);
    LBtn.setAttribute('data-style-id', LId);
    LBtn.setAttribute('data-style-name', LName);
    LBtn.innerHTML := SvgIcon('trash');
    Listen(LBtn, 'click', procedure(AE: TJSEvent)
    var
      LTargetId, LTargetName: String;
    begin
      LTargetId := TJSElement(AE.currentTarget).getAttribute('data-style-id');
      LTargetName := TJSElement(AE.currentTarget).getAttribute('data-style-name');
      ShowConfirmModal(
        'Delete Saved Style?',
        'Permanently delete reusable style "' + LTargetName + '"? Existing tracks generated from it remain on Stage.',
        'Delete Style',
        procedure
        begin
          DeleteStyleApi(LTargetId);
        end);
    end);
    LActions.appendChild(LBtn);

    LRow.appendChild(LActions);
    LHost.appendChild(LRow);
  end;
  if (LSelA <> nil) and (LPrevSelA <> '') then
    LSelA.value := LPrevSelA;
  if (LSelB <> nil) then
  begin
    if LPrevSelB <> '' then
      LSelB.value := LPrevSelB;
    if (LSelB.selectedIndex < 0) and (FStyles.length > 1) then
      LSelB.selectedIndex := 1
    else if (LPrevSelB = '') and (FStyles.length > 1) then
      LSelB.selectedIndex := 1;
  end;
  if (LBulkBase <> nil) and (LPrevBulkBase <> '') then
    LBulkBase.value := LPrevBulkBase;
  if (El('learn-style-popover') <> nil) and (not El('learn-style-popover').hasAttribute('hidden')) then
    RenderLearnStylePopoverStyles;
  SyncParentAdaptiveTimbreUI;
end;

procedure TStudioLearnWorkbench.RetryFailedJobApi(const AJobId: String);
var
  LResp, LPostResp: TJSResponse;
  LJob, LWrite: TJSObject;
  LNewId, LErr: String;
begin
  if (not FOnline) or (AJobId = '') then Exit;
  try
    LResp := await(TJSResponse, ApiFetch('/api/studio/job?id=' + encodeURIComponent(AJobId), 'GET', ''));
    if not LResp.ok then
    begin
      ShowToast('Could not read failed job "' + AJobId + '" (HTTP ' + IntToStr(LResp.status) + ').', True);
      Exit;
    end;
    LJob := TJSObject(await(JSValue, LResp.json));
    LNewId := 'music-' + IntToStr(Round(TJSDate.now)) + '-' + IntToStr(Random(999999));
    try
      LWrite := StudioRetryWrite(LJob, LNewId);
    except
      on E: Exception do
      begin
        ShowToast(E.Message, True);
        Exit;
      end;
    end;
    LPostResp := await(TJSResponse, ApiFetch('/api/studio/job', 'POST', TJSJSON.stringify(LWrite)));
    if not LPostResp.ok then
    begin
      LErr := Trim(String(await(JSValue, LPostResp.text)));
      ShowToast('Retry failed: ' + IfThen(LErr <> '', LErr, 'HTTP ' + IntToStr(LPostResp.status)), True);
      Exit;
    end;
    LJob := TJSObject(await(JSValue, LPostResp.json));
    FActiveJobId := JStr(LJob, 'job_id', LNewId);
    ShowToast('Retrying frozen run as ' + FActiveJobId + ' (original failed run kept).');
    LoadJobsMetaAsync;
    PollActiveJob;
  except
    on E: Exception do ShowToast('Retry error: ' + E.Message, True);
  end;
end;

procedure TStudioLearnWorkbench.DrawJobsList;
var
  LHost, LRow, LInfo, LActions: TJSElement;
  LBtn: TJSHTMLButtonElement;
  LRevLink: TJSHTMLAnchorElement;
  LSel, LStyleSel: TJSHTMLSelectElement;
  LOpt: TJSHTMLOptionElement;
  LItem, LProv, LSeenStyles: TJSObject;
  LTags: TJSArray;
  I, J, LShown: Integer;
  LKind, LStatus, LStage, LStageTxt, LDetail, LId, LDisp, LSrc, LSlice, LStyle, LFit, LNote, LInstStr, LErrMsg, LHay, LQ, LRevId: String;
  LIsInst, LStyleMatch, LHasFilter, LCanRetry: Boolean;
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
  function PendingReviewIdForJob(const AJobId: String): String;
  var
    K: Integer;
    LR: TJSObject;
    LRId, LPrefix: String;
  begin
    Result := '';
    if (AJobId = '') or (FReviews = nil) then Exit;
    LPrefix := 'studio_' + AJobId + '_';
    for K := 0 to FReviews.length - 1 do
    begin
      LR := TJSObject(FReviews[K]);
      if JStr(LR, 'status', 'pending') = 'answered' then Continue;
      LRId := JStr(LR, 'id', '');
      if Pos(LPrefix, LRId) = 1 then Exit(LRId);
    end;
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

  LHasFilter := (FJobsStatusFilter <> '') or (FJobsStyleFilter <> '') or (FJobsFitFilter <> '') or (FJobsSearchFilter <> '');
  LQ := LowerCase(FJobsSearchFilter);
  LShown := 0;

  for I := FJobs.length - 1 downto Max(0, FJobs.length - 50) do
  begin
    LItem := TJSObject(FJobs[I]);
    LId := JStr(LItem, 'job_id');
    LKind := JStr(LItem, 'kind', 'job');
    LStatus := JStr(LItem, 'status', '');
    LStage := JStr(LItem, 'stage', '');
    LStageTxt := StudioStageText(LStage);
    LDetail := StudioOperationDetail(LItem);
    LIsInst := Pos('instrumental_', LKind) = 1;
    LCanRetry := LIsInst and ((LStatus = 'failed') or (LStatus = 'cancelled'));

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

    // Apply Activity status / style / fit / search filters
    if FJobsStatusFilter <> '' then
    begin
      if FJobsStatusFilter = 'active' then
      begin
        if (LStatus <> 'running') and (LStatus <> 'queued') then Continue;
      end
      else if LStatus <> FJobsStatusFilter then Continue;
    end;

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
        LNote + ' ' + LInstStr + ' ' + LId + ' ' + LKind + ' ' + LStatus + ' ' + LStageTxt + ' ' + LErrMsg);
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
          IfThen(LCanRetry and (LStageTxt <> ''), ' <span class="job-stage-pill">Stopped at: ' + EscapeHtml(LStageTxt) + '</span>', '') +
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
          '<div class="list-row-title">' + EscapeHtml(LKind) + ' · <span class="cat-badge">' + EscapeHtml(LStatus) + '</span>' +
          IfThen(LCanRetry and (LStageTxt <> ''), ' <span class="job-stage-pill">Stopped at: ' + EscapeHtml(LStageTxt) + '</span>', '') +
          '</div>' +
          '<div class="list-row-meta">' +
          IfThen(TrackCreatedMs(LItem) > 0, EscapeHtml(FormatTrackDateShort(TrackCreatedMs(LItem), TJSDate.now)) + ' · ', '') +
          EscapeHtml(LId) + ' · ' + EscapeHtml(LStageTxt) +
          IfThen(LDetail <> '', ' · ' + EscapeHtml(LDetail), '') + '</div>' +
          IfThen(LErrMsg <> '', '<div class="job-error-line">' + EscapeHtml(LErrMsg) + '</div>', '');
      end;
      LRow.appendChild(LInfo);

      LActions := document.createElement('div');
      LActions.className := 'row-actions';
      if (LStatus = 'running') or (LStatus = 'queued') then
      begin
        LBtn := TJSHTMLButtonElement(document.createElement('button'));
        LBtn.setAttribute('type', 'button');
        LBtn.className := 'btn btn-danger';
        LBtn.innerHTML := SvgIcon('stop') + ' Cancel';
        LBtn.setAttribute('data-cancel-job-id', LId);
        LBtn.disabled := JBool(LItem, 'cancel_requested', False) or
          (isBoolean(FCancellingIds[LId]) and Boolean(FCancellingIds[LId]));
        Listen(LBtn, 'click', procedure(AE: TJSEvent)
        var
          LTg: TJSElement;
        begin
          LTg := TJSElement(AE.currentTarget);
          CancelJobById(LTg.getAttribute('data-cancel-job-id'));
        end);
        LActions.appendChild(LBtn);
      end;
      if (LStatus = 'running') and LIsInst and isObject(LItem['stream_checkpoint']) and
         JBool(TJSObject(LItem['stream_checkpoint']), 'streaming_ready', False) then
      begin
        LBtn := TJSHTMLButtonElement(document.createElement('button'));
        LBtn.setAttribute('type', 'button');
        LBtn.className := 'btn btn-live-stream';
        LBtn.innerHTML := SvgIcon('play') + ' Stream Live (Ch ' +
          IntToStr(Trunc(JNum(TJSObject(LItem['stream_checkpoint']), 'chapter_index', 0)) + 1) + ' · ' +
          FormatClock(JNum(TJSObject(LItem['stream_checkpoint']), 'rendered_frames', 0) /
            Max(1.0, JNum(TJSObject(LItem['stream_checkpoint']), 'sample_rate', 24000))) + ')';
        LBtn.setAttribute('data-job-id', LId);
        LBtn.setAttribute('data-stream-sec', FloatToStr(
          JNum(TJSObject(LItem['stream_checkpoint']), 'rendered_frames', 0) /
          Max(1.0, JNum(TJSObject(LItem['stream_checkpoint']), 'sample_rate', 24000))));
        LBtn.setAttribute('data-stream-ch', IntToStr(
          Trunc(JNum(TJSObject(LItem['stream_checkpoint']), 'chapter_index', 0))));
        Listen(LBtn, 'click', procedure(AE: TJSEvent)
        var
          LTg: TJSElement;
        begin
          LTg := TJSElement(AE.currentTarget);
          StreamLiveRunningJob(
            LTg.getAttribute('data-job-id'),
            StrToFloatDef(LTg.getAttribute('data-stream-sec'), 0),
            StrToIntDef(LTg.getAttribute('data-stream-ch'), 0));
        end);
        LActions.appendChild(LBtn);
      end
      else if (LStatus = 'completed') and LIsInst then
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

        LBtn := TJSHTMLButtonElement(document.createElement('button'));
        LBtn.setAttribute('type', 'button');
        LBtn.className := 'btn btn-sm';
        LBtn.innerHTML := SvgIcon('brush') + ' Inpaint';
        LBtn.setAttribute('data-job-id', LId);
        Listen(LBtn, 'click', procedure(AE: TJSEvent)
        begin
          OpenSongInpaint(TJSElement(AE.currentTarget).getAttribute('data-job-id'));
        end);
        LActions.appendChild(LBtn);

        LBtn := TJSHTMLButtonElement(document.createElement('button'));
        LBtn.setAttribute('type', 'button');
        LBtn.className := 'btn btn-sm';
        LBtn.innerHTML := SvgIcon('layers') + ' X-Ray';
        LBtn.setAttribute('data-job-id', LId);
        Listen(LBtn, 'click', procedure(AE: TJSEvent)
        begin
          OpenSongXRay(TJSElement(AE.currentTarget).getAttribute('data-job-id'));
        end);
        LActions.appendChild(LBtn);

        LRevId := PendingReviewIdForJob(LId);
        if LRevId <> '' then
        begin
          LRevLink := TJSHTMLAnchorElement(document.createElement('a'));
          LRevLink.className := 'btn btn-sm';
          LRevLink.href := 'listen.html?request=' + encodeURIComponent(LRevId);
          LRevLink.innerHTML := SvgIcon('headphones') + ' Review';
          LActions.appendChild(LRevLink);
        end;
      end
      else if LCanRetry then
      begin
        LBtn := TJSHTMLButtonElement(document.createElement('button'));
        LBtn.setAttribute('type', 'button');
        LBtn.className := 'btn btn-sm';
        LBtn.innerHTML := SvgIcon('refresh') + ' Retry Run';
        LBtn.setAttribute('title', 'Submit a new job with these exact frozen request settings (keeps the failed run in history)');
        LBtn.setAttribute('data-job-id', LId);
        Listen(LBtn, 'click', procedure(AE: TJSEvent)
        begin
          RetryFailedJobApi(TJSElement(AE.currentTarget).getAttribute('data-job-id'));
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
    LHost.innerHTML := '<p class="muted">No jobs match the active status/style/fit filters.</p>';
  if (LSel <> nil) and (FResultJobId <> '') then
    LSel.value := FResultJobId;
  DrawMusicLibrary;
end;

procedure TStudioLearnWorkbench.DrawReviewsList;
var
  LHost, LRow, LInfo, LActions, LNavBadge, LSubBadge: TJSElement;
  LRevLink: TJSHTMLAnchorElement;
  LBtn: TJSHTMLButtonElement;
  LItem, LJob, LProv: TJSObject;
  I, LPending: Integer;
  LStatus, LQ, LId, LJobId, LTitle, LMeta, LSlice, LDateStr, LBpm: String;
  function ParseReviewJobId(const ARevId: String): String;
  var
    LBody: String;
    K: Integer;
  begin
    Result := '';
    if Pos('studio_', ARevId) <> 1 then Exit;
    LBody := Copy(ARevId, 8, Length(ARevId));
    K := Length(LBody);
    while (K > 0) and (LBody[K] >= '0') and (LBody[K] <= '9') do Dec(K);
    if (K > 1) and (LBody[K] = '_') then
      Result := Copy(LBody, 1, K - 1);
  end;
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
    LJobId := ParseReviewJobId(LId);
    LJob := FindJobById(LJobId);
    LProv := TrackProv(LJob);

    LRow := document.createElement('div');
    LRow.className := 'list-row';
    LInfo := document.createElement('div');
    if LJob <> nil then
    begin
      LTitle := TrackShortTitle(LJob);
      LSlice := JStr(LProv, 'slice_label', '');
      LBpm := FormatTrackBpmLabel(LProv, nil);
      LDateStr := FormatTrackDateShort(TrackCreatedMs(LJob), TJSDate.now);
      LMeta := LTitle;
      if LSlice <> '' then LMeta := LMeta + ' · Slice ' + LSlice;
      if LBpm <> '' then LMeta := LMeta + ' · ' + LBpm;
      if LDateStr <> '' then LMeta := LMeta + ' · ' + LDateStr;
      LInfo.innerHTML :=
        '<div class="list-row-title">' + EscapeHtml(LQ) + '</div>' +
        '<div class="review-linked-meta">' + EscapeHtml(LMeta) + '</div>' +
        '<div class="list-row-meta">' + EscapeHtml(LId) + ' · ' + EscapeHtml(JStr(LItem, 'kind', 'single')) + '</div>';
    end
    else
    begin
      LInfo.innerHTML :=
        '<div class="list-row-title">' + EscapeHtml(LQ) + '</div>' +
        '<div class="list-row-meta">' + EscapeHtml(LId) + ' · ' + EscapeHtml(JStr(LItem, 'kind', 'single')) + '</div>';
    end;
    LRow.appendChild(LInfo);

    LActions := document.createElement('div');
    LActions.className := 'row-actions';
    LRevLink := TJSHTMLAnchorElement(document.createElement('a'));
    LRevLink.className := 'btn btn-accent';
    LRevLink.href := 'listen.html?request=' + encodeURIComponent(LId);
    LRevLink.innerHTML := SvgIcon('headphones') + ' Review';
    LActions.appendChild(LRevLink);
    if (LJob <> nil) and (JStr(LJob, 'status', '') = 'completed') then
    begin
      LBtn := TJSHTMLButtonElement(document.createElement('button'));
      LBtn.setAttribute('type', 'button');
      LBtn.className := 'btn btn-sm';
      LBtn.innerHTML := SvgIcon('waveform') + ' Open on Stage';
      LBtn.setAttribute('data-job-id', LJobId);
      Listen(LBtn, 'click', procedure(AE: TJSEvent)
      begin
        ShowJobResult(TJSElement(AE.currentTarget).getAttribute('data-job-id'), True);
      end);
      LActions.appendChild(LBtn);

      LBtn := TJSHTMLButtonElement(document.createElement('button'));
      LBtn.setAttribute('type', 'button');
      LBtn.className := 'btn btn-sm';
      LBtn.innerHTML := SvgIcon('layers') + ' X-Ray';
      LBtn.setAttribute('data-job-id', LJobId);
      Listen(LBtn, 'click', procedure(AE: TJSEvent)
      begin
        OpenSongXRay(TJSElement(AE.currentTarget).getAttribute('data-job-id'));
      end);
      LActions.appendChild(LBtn);
    end;
    LRow.appendChild(LActions);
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
  ActivateModalFocus(LModal, El('album-name-input'));
end;

procedure TStudioLearnWorkbench.CloseAlbumModal;
begin
  FModalAlbumId := '';
  FModalSeedJobId := '';
  if El('album-modal') <> nil then
    El('album-modal').setAttribute('hidden', 'hidden');
  RestoreModalFocus;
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
  if AMode = 'album' then
    ActivateModalFocus(LModal, El('album-pick-search'))
  else
    ActivateModalFocus(LModal, nil);
end;

procedure TStudioLearnWorkbench.CloseAlbumPickModal;
begin
  FPickMode := '';
  FPickTargetId := '';
  FPickSearch := '';
  if El('album-pick-modal') <> nil then
    El('album-pick-modal').setAttribute('hidden', 'hidden');
  RestoreModalFocus;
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
      DrawToolAlbumChecks
    else if FActiveToolTab = 'remix' then
      RenderActiveChildTakes
    else if FActiveToolTab = 'master' then
      RenderMasterPanel;
  end;
  if AOpen and (FResultJobId <> '') and ((FActiveXRay = nil) or (FActiveXRayJobId <> FResultJobId)) then
    LoadJobXRay(FResultJobId);
  if AOpen and (FResultJobId <> '') and ((FTrackMasters = nil) or (FTrackMastersJobId <> FResultJobId)) then
    LoadTrackMastersAsync(FResultJobId);
end;

procedure TStudioLearnWorkbench.SwitchToolTab(const ATab: String);
const
  CTabs: array[0..4] of String = ('stems', 'master', 'xray', 'organize', 'remix');
var
  LNodes: TJSNodeList;
  I: Integer;
  LB, LP: TJSElement;
begin
  if (ATab <> 'stems') and (ATab <> 'master') and (ATab <> 'xray') and (ATab <> 'organize') and (ATab <> 'remix') then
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

  if FActiveToolTab = 'xray' then
  begin
    if FActiveScore <> nil then
      DrawJobPianoRoll(CanvasEl('learned-piano-canvas'), FActiveScore, 0, FResultPart);
  end
  else if FActiveToolTab = 'organize' then
    DrawToolAlbumChecks
  else if FActiveToolTab = 'remix' then
    RenderActiveChildTakes
  else if FActiveToolTab = 'master' then
  begin
    RenderMasterPanel;
    if (FResultJobId <> '') and ((FTrackMasters = nil) or (FTrackMastersJobId <> FResultJobId)) then
      LoadTrackMastersAsync(FResultJobId);
  end;
end;

procedure TStudioLearnWorkbench.SyncNowPlayingHeader;
var
  LJob, LProv, LXRayMatch: TJSObject;
  LTitle, LStyle, LSlice, LSub, LDateStr, LArt1, LArt2, LSum: String;
  LBpm: Integer;
  LCreatedMs: Double;
begin
  LJob := FindJobById(FResultJobId);
  LProv := TrackProv(LJob);
  LXRayMatch := nil;
  if (FActiveXRay <> nil) and (FActiveXRayJobId = FResultJobId) then
    LXRayMatch := FActiveXRay;
  if (LProv = nil) and (LXRayMatch <> nil) and isObject(LXRayMatch['provenance']) then
    LProv := TJSObject(LXRayMatch['provenance']);
  if LJob <> nil then
    LTitle := TrackShortTitle(LJob)
  else if LProv <> nil then
    LTitle := JStr(LProv, 'short_title', JStr(LProv, 'display_title', FResultJobId))
  else
    LTitle := IfThen(FResultJobId <> '', FResultJobId, 'No track selected');

  LStyle := JStr(LProv, 'style_name', '');
  if LStyle = '' then LStyle := 'Unlabeled';
  LSlice := JStr(LProv, 'slice_label', '');
  LCreatedMs := TrackCreatedMs(LJob);
  LDateStr := FormatTrackDateShort(LCreatedMs, TJSDate.now);

  LSub := LStyle;
  if LSlice <> '' then LSub := LSub + ' · ' + LSlice;
  if FormatTrackBpmLabel(LProv, LXRayMatch) <> '' then
    LSub := LSub + ' · ' + FormatTrackBpmLabel(LProv, LXRayMatch);
  if LDateStr <> '' then LSub := LSub + ' · ' + LDateStr;
  if (FResultPart = 6) and (FActiveMasterId <> '') then
    LSub := LSub + ' · Mastered';

  LArt1 := RenderWfcArt(LStyle + '|tag', LStyle, 'genre', LSum);
  LArt2 := RenderWfcArt(LStyle + '|tag', LStyle, 'genre', LSum);
  if El('np-art') <> nil then El('np-art').innerHTML := LArt1;
  if El('np-title') <> nil then El('np-title').textContent := LTitle;
  if El('np-sub') <> nil then El('np-sub').textContent := LSub;
  if El('tools-track-art') <> nil then El('tools-track-art').innerHTML := LArt2;
  if El('tools-track-title') <> nil then El('tools-track-title').textContent := LTitle;
  if El('tools-track-sub') <> nil then El('tools-track-sub').textContent := LSub;
  SyncXRaySongHeader;
end;

procedure TStudioLearnWorkbench.SyncPlayingUI;
var
  LAudio: TJSHTMLAudioElement;
  LPlaying, LLoading: Boolean;
  LPlayBtn, LRow, LCell: TJSElement;
  LNodes: TJSNodeList;
  I: Integer;
  LRowJobId: String;
begin
  LAudio := AudioEl('learn-result-audio');
  LPlaying := (LAudio <> nil) and (not LAudio.paused) and (not LAudio.ended) and (LAudio.src <> '');
  LLoading := LPlaying and (LAudio.readyState < 3);

  LPlayBtn := El('btn-np-play');
  if LPlayBtn <> nil then
  begin
    if LPlaying then LPlayBtn.classList.add('playing')
    else LPlayBtn.classList.remove('playing');
    if LLoading then LPlayBtn.classList.add('is-loading')
    else LPlayBtn.classList.remove('is-loading');
    LPlayBtn.setAttribute('aria-label', IfThen(LLoading, 'Loading… (tap to cancel)', IfThen(LPlaying, 'Pause', 'Play')));
    LPlayBtn.setAttribute('title', IfThen(LLoading, 'Loading… (tap to cancel)', IfThen(LPlaying, 'Pause', 'Play')));
  end;
  // Seeking works once a track is selected (pre-load seeks apply on metadata)
  if InputEl('np-seek') <> nil then
    InputEl('np-seek').disabled := (LAudio = nil) or (FResultJobId = '');
  if El('btn-xray-play') <> nil then
    El('btn-xray-play').innerHTML := IfThen(LPlaying and (FResultJobId = ActiveXRayTargetId),
      SvgIcon('pause') + ' Pause', SvgIcon('play') + ' Play');
  if El('btn-vox-play') <> nil then
    El('btn-vox-play').innerHTML := IfThen(LPlaying and (FResultJobId = ActiveXRayTargetId),
      SvgIcon('pause'), SvgIcon('play'));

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
  if (FResultJobId <> '') and (LAudio.src = '') then
  begin
    PlayResultPart(6, True);
    Exit;
  end;
  // Last load failed (network / missing render) -> retry the same slot cleanly
  if (FResultJobId <> '') and (LAudio.error <> nil) then
  begin
    if FActiveCompare = 'after' then
      PlayResultPart(FResultPart, True)
    else
      PlayCompareSlot(FActiveCompare, True);
    Exit;
  end;
  if (FResultJobId = '') or (LAudio.src = '') then
  begin
    LTracks := GetCompletedTracks;
    if LTracks.length > 0 then
      PlayTrackWithQueue(JStr(TJSObject(LTracks[0]), 'job_id'), LTracks, False, True);
    Exit;
  end;
  if LAudio.paused or LAudio.ended then
  begin
    if LAudio.ended then
    begin
      try LAudio.currentTime := 0; except end;
    end;
    PauseSlicerAuditionIfPlaying;
    if FInpaintStudio <> nil then FInpaintStudio.PauseAudio;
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
      try
        LAudio.currentTime := 0;
      except
      end;
      PauseSlicerAuditionIfPlaying;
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

function TStudioLearnWorkbench.ReadIsolationMultiGraph(const APartPrefix, ALayerPrefix: String;
  var AMultiGraph: TJSObject; out AHasAnyEnabled: Boolean): Boolean;
var
  I: Integer;
  LChk: TJSHTMLInputElement;
  LParts: TJSArray;
  LAnyDisabled, LHarmOff, LGrooveOff, LMotifsOff, LDynOff: Boolean;
begin
  Result := True;
  AHasAnyEnabled := False;
  LAnyDisabled := False;
  LParts := TJSArray.new;
  for I := 0 to 5 do
  begin
    LChk := InputEl(APartPrefix + IntToStr(I));
    if (LChk = nil) or LChk.checked then
    begin
      LParts.push(True);
      AHasAnyEnabled := True;
    end
    else
    begin
      LParts.push(False);
      LAnyDisabled := True;
    end;
  end;
  if not AHasAnyEnabled then
  begin
    Result := False;
    Exit;
  end;
  LHarmOff := (InputEl(ALayerPrefix + 'harm-guard') <> nil) and (not InputEl(ALayerPrefix + 'harm-guard').checked);
  LGrooveOff := (InputEl(ALayerPrefix + 'groove') <> nil) and (not InputEl(ALayerPrefix + 'groove').checked);
  LMotifsOff := (InputEl(ALayerPrefix + 'motifs') <> nil) and (not InputEl(ALayerPrefix + 'motifs').checked);
  LDynOff := (InputEl(ALayerPrefix + 'dyn-voices') <> nil) and (not InputEl(ALayerPrefix + 'dyn-voices').checked);
  if LAnyDisabled or LHarmOff or LGrooveOff or LMotifsOff or LDynOff then
  begin
    if AMultiGraph = nil then
      AMultiGraph := TJSObject.new;
    if LAnyDisabled then
      AMultiGraph['enabled_parts'] := LParts;
    if LHarmOff then
      AMultiGraph['harmonic_clash_guard'] := False;
    if LGrooveOff then
      AMultiGraph['disable_learned_groove'] := True;
    if LMotifsOff then
      AMultiGraph['disable_learned_motifs'] := True;
    if LDynOff then
      AMultiGraph['disable_dynamic_voices'] := True;
  end;
end;

procedure TStudioLearnWorkbench.ApplyReperfPartPreset(const AP0, AP1, AP2, AP3, AP4, AP5: Boolean);
var
  LFlags: array[0..5] of Boolean;
  I: Integer;
begin
  LFlags[0] := AP0;
  LFlags[1] := AP1;
  LFlags[2] := AP2;
  LFlags[3] := AP3;
  LFlags[4] := AP4;
  LFlags[5] := AP5;
  for I := 0 to 5 do
    if InputEl('reperf-part-' + IntToStr(I)) <> nil then
      InputEl('reperf-part-' + IntToStr(I)).checked := LFlags[I];
end;

procedure TStudioLearnWorkbench.SyncReperfToneButtons;
const
  CSelIds: array[0..2] of String = ('reperf-bass', 'reperf-harmony', 'reperf-lead');
var
  I: Integer;
  LSel: TJSHTMLSelectElement;
  LInstId, LBadge: String;
  LFam: TToneRigFamily;
  LBtn, LLblEl, LBadgeEl: TJSElement;
  LActive: Boolean;
begin
  for I := 0 to 2 do
  begin
    LSel := SelectEl(CSelIds[I]);
    LInstId := '';
    if LSel <> nil then LInstId := Trim(LSel.value);
    LFam := ClassifyInstrumentToneFamily(LInstId);
    LBtn := El('btn-tone-rig-' + IntToStr(I));
    LLblEl := El('tone-rig-btn-lbl-' + IntToStr(I));
    LBadgeEl := El('tone-rig-btn-badge-' + IntToStr(I));
    LActive := IsRoleToneRigActive(FReperfToneRigs[I]);
    if LLblEl <> nil then
      LLblEl.textContent := ToneRigButtonLabel(LFam);
    if LBadgeEl <> nil then
    begin
      if LActive then
      begin
        LBadge := Trim(FReperfToneRigs[I].PresetLabel);
        if (LBadge = '') or (LowerCase(LBadge) = 'stock') then LBadge := 'Custom';
        LBadgeEl.textContent := LBadge;
      end
      else
        LBadgeEl.textContent := 'Stock';
    end;
    if LBtn <> nil then
    begin
      if LActive then LBtn.classList.add('has-active-rig')
      else LBtn.classList.remove('has-active-rig');
    end;
  end;
end;

procedure TStudioLearnWorkbench.OpenReperfToneRig(const ARole: Integer);
const
  CSelIds: array[0..2] of String = ('reperf-bass', 'reperf-harmony', 'reperf-lead');
var
  LSel: TJSHTMLSelectElement;
  LInstId, LInstCaption, LJobId: String;
  LPhysOn, LHarmOn: Boolean;
begin
  if (FToneRigModal = nil) or (ARole < 0) or (ARole > 2) then Exit;
  LSel := SelectEl(CSelIds[ARole]);
  LInstId := '';
  LInstCaption := '';
  if LSel <> nil then
  begin
    LInstId := Trim(LSel.value);
    if (LSel.selectedIndex >= 0) and (LSel.selectedIndex < LSel.options.length) then
      LInstCaption := Trim(TJSHTMLOptionElement(LSel.options[LSel.selectedIndex]).textContent);
  end;
  if LInstId = '' then Exit;
  LJobId := FActiveXRayJobId;
  if LJobId = '' then LJobId := FResultJobId;
  LPhysOn := (InputEl('reperf-phys-strings') = nil) or InputEl('reperf-phys-strings').checked;
  LHarmOn := (SelectEl('reperf-harm-guard') = nil) or
    (LowerCase(Trim(SelectEl('reperf-harm-guard').value)) <> 'off');
  PauseStagePlaybackIfPlaying;
  FToneRigModal.OpenForRole(ARole, LJobId, LInstId, LInstCaption, LPhysOn, LHarmOn, FReperfToneRigs[ARole]);
end;

procedure TStudioLearnWorkbench.HandleToneRigApplied(const ARole: Integer; const ARig: TRoleToneRig);
begin
  if (ARole < 0) or (ARole > 2) then Exit;
  FReperfToneRigs[ARole] := ARig;
  NormalizeRoleToneRig(FReperfToneRigs[ARole]);
  SyncReperfToneButtons;
  if IsRoleToneRigActive(FReperfToneRigs[ARole]) then
    ShowToast('Applied "' + FReperfToneRigs[ARole].PresetLabel + '" — click Re-Render Child WAV to render!')
  else
    ShowToast('Reset role tone rig to Stock.');
end;

procedure TStudioLearnWorkbench.SyncReperfDrumButton;
var
  LBtn, LBadgeEl: TJSElement;
  LActive: Boolean;
begin
  LBtn := El('btn-drum-rig');
  LBadgeEl := El('drum-rig-btn-badge');
  LActive := FReperfHasCustomDrumRig or (FReperfPhysDrumsMode = 'on') or (FReperfPhysDrumsMode = 'off');
  if LBadgeEl <> nil then
    LBadgeEl.textContent := TStudioDrumRigModal.RigBadgeLabel(
      FReperfPhysDrumsMode, FReperfHasCustomDrumRig, FReperfDrumRig);
  if LBtn <> nil then
  begin
    if LActive then LBtn.classList.add('has-active-rig')
    else LBtn.classList.remove('has-active-rig');
  end;
end;

procedure TStudioLearnWorkbench.OpenReperfDrumRig;
var
  LJobId, LKitKey: String;
  LSel: TJSHTMLSelectElement;
begin
  if FDrumRigModal = nil then Exit;
  LJobId := FActiveXRayJobId;
  if LJobId = '' then LJobId := FResultJobId;
  LKitKey := 'auto';
  LSel := SelectEl('reperf-drum-kit');
  if LSel <> nil then LKitKey := Trim(LSel.value);
  PauseStagePlaybackIfPlaying;
  FDrumRigModal.OpenForJob(LJobId, LKitKey, FReperfPhysDrumsMode,
    FReperfHasCustomDrumRig, FReperfDrumRig);
end;

procedure TStudioLearnWorkbench.HandleDrumRigApplied(const APhysMode: String;
  const AHasCustomRig: Boolean; const ARig: TPhysicalDrumRig);
begin
  FReperfPhysDrumsMode := LowerCase(Trim(APhysMode));
  if (FReperfPhysDrumsMode <> 'on') and (FReperfPhysDrumsMode <> 'off') then
    FReperfPhysDrumsMode := 'auto';
  FReperfHasCustomDrumRig := AHasCustomRig;
  FReperfDrumRig := ARig;
  SanitizePhysicalDrumRig(FReperfDrumRig);
  if InputEl('reperf-phys-drums') <> nil then
  begin
    InputEl('reperf-phys-drums').checked := (FReperfPhysDrumsMode <> 'off');
    SyncPhysicalSimParent('reperf-phys-');
  end;
  SyncReperfDrumButton;
  ShowToast('Applied drum kit "' +
    TStudioDrumRigModal.RigBadgeLabel(FReperfPhysDrumsMode, FReperfHasCustomDrumRig, FReperfDrumRig) +
    '" — click Re-Render Child WAV to render!');
end;

procedure TStudioLearnWorkbench.SyncPhysicalSimParent(const APrefix: String);
var
  LParent, LStr, LDrum: TJSHTMLInputElement;
  LQual: TJSHTMLSelectElement;
  LStrOn, LDrumOn, LAny: Boolean;
begin
  LParent := InputEl(APrefix + 'enabled');
  LStr := InputEl(APrefix + 'strings');
  LDrum := InputEl(APrefix + 'drums');
  LQual := SelectEl(APrefix + 'quality');
  LStrOn := (LStr = nil) or LStr.checked;
  LDrumOn := (LDrum = nil) or LDrum.checked;
  LAny := LStrOn or LDrumOn;
  if LParent <> nil then
  begin
    LParent.checked := LAny;
    TJSObject(LParent)['indeterminate'] := LAny and (LStrOn <> LDrumOn);
  end;
  if LQual <> nil then
    LQual.disabled := not LAny;
end;

procedure TStudioLearnWorkbench.BindPhysicalSimGroup(const APrefix: String;
  const ASyncReperfDrums: Boolean);
var
  LParent, LStr, LDrum: TJSHTMLInputElement;
begin
  LParent := InputEl(APrefix + 'enabled');
  LStr := InputEl(APrefix + 'strings');
  LDrum := InputEl(APrefix + 'drums');
  if LParent <> nil then
    Listen(LParent, 'change', procedure(AE: TJSEvent)
    var
      LOn: Boolean;
    begin
      LOn := LParent.checked;
      TJSObject(LParent)['indeterminate'] := False;
      if LStr <> nil then LStr.checked := LOn;
      if LDrum <> nil then LDrum.checked := LOn;
      SyncPhysicalSimParent(APrefix);
      if ASyncReperfDrums then
      begin
        FReperfPhysDrumsMode := IfThen(LOn, 'on', 'off');
        SyncReperfDrumButton;
      end;
    end);
  if LStr <> nil then
    Listen(LStr, 'change', procedure(AE: TJSEvent)
    begin
      SyncPhysicalSimParent(APrefix);
    end);
  if LDrum <> nil then
    Listen(LDrum, 'change', procedure(AE: TJSEvent)
    begin
      SyncPhysicalSimParent(APrefix);
      if ASyncReperfDrums then
      begin
        FReperfPhysDrumsMode := IfThen(LDrum.checked, 'on', 'off');
        SyncReperfDrumButton;
      end;
    end);
  SyncPhysicalSimParent(APrefix);
end;

function TStudioLearnWorkbench.TrackRootParentId(const AJob: TJSObject): String;
var
  LProv: TJSObject;
  LId: String;
begin
  Result := '';
  if AJob = nil then Exit;
  LProv := TrackProv(AJob);
  if (LProv = nil) or (not JBool(LProv, 'is_child_render', False)) then Exit;
  Result := Trim(JStr(LProv, 'replay_source_job_id', ''));
  if Result = '' then
    Result := Trim(JStr(LProv, 'parent_job_id', ''));
  LId := JStr(AJob, 'job_id');
  if (Result <> '') and (Result = LId) then
    Result := '';
end;

procedure TStudioLearnWorkbench.RenderActiveChildTakes;
var
  LBox, LHost, LRow, LInfo, LActs: TJSElement;
  LPlayBtn, LInspBtn: TJSHTMLButtonElement;
  LRootId, LTargetId, LVarSum, LDateTxt: String;
  LRootJob, LJob, LProv: TJSObject;
  LTakes: TJSArray;
  I: Integer;
  LNowMs: Double;
begin
  LBox := El('reperf-children-box');
  LHost := El('reperf-children-list');
  if (LBox = nil) or (LHost = nil) then Exit;

  LTargetId := FActiveXRayJobId;
  if LTargetId = '' then LTargetId := FResultJobId;
  if LTargetId = '' then
  begin
    LBox.setAttribute('hidden', 'hidden');
    Exit;
  end;

  LRootId := '';
  if (FActiveXRay <> nil) and JBool(FActiveXRay, 'is_child_render', False) then
  begin
    LRootId := Trim(JStr(FActiveXRay, 'replay_source_job_id', ''));
    if LRootId = '' then
      LRootId := Trim(JStr(FActiveXRay, 'parent_job_id', ''));
  end;
  if LRootId = '' then
  begin
    LJob := FindJobById(LTargetId);
    LRootId := TrackRootParentId(LJob);
  end;
  if LRootId = '' then
    LRootId := LTargetId;

  LTakes := TJSArray.new;
  for I := 0 to FJobs.length - 1 do
  begin
    LJob := TJSObject(FJobs[I]);
    if (JStr(LJob, 'status') = 'completed') and (TrackRootParentId(LJob) = LRootId) then
      LTakes.push(LJob);
  end;
  if LTakes.length = 0 then
  begin
    LBox.setAttribute('hidden', 'hidden');
    Exit;
  end;

  LBox.removeAttribute('hidden');
  if El('reperf-children-count') <> nil then
    El('reperf-children-count').textContent :=
      IntToStr(LTakes.length) + IfThen(LTakes.length = 1, ' child take', ' child takes');

  LHost.innerHTML := '';
  LNowMs := TJSDate.now;

  // Put Root Parent first, then all Child Takes (newest first)
  LRootJob := FindJobById(LRootId);
  if (LRootJob <> nil) and (JStr(LRootJob, 'status') = 'completed') then
    LTakes.unshift(LRootJob);

  for I := 0 to LTakes.length - 1 do
  begin
    LJob := TJSObject(LTakes[I]);
    LProv := TrackProv(LJob);
    LTargetId := JStr(LJob, 'job_id');
    LVarSum := Trim(JStr(LProv, 'variant_summary', ''));
    LDateTxt := FormatTrackDateShort(TrackCreatedMs(LJob), LNowMs);

    LRow := document.createElement('div');
    LRow.className := 'reperf-take-row' + IfThen(LTargetId = FResultJobId, ' is-active', '');

    LInfo := document.createElement('div');
    LInfo.className := 'reperf-take-info';
    if LTargetId = LRootId then
      LInfo.innerHTML :=
        '<div class="reperf-take-title"><span class="badge">Original</span><span>' +
        EscapeHtml(TrackShortTitle(LJob)) + '</span></div>' +
        '<div class="reperf-take-meta">' + EscapeHtml(LTargetId) +
        IfThen(LDateTxt <> '', ' · ' + EscapeHtml(LDateTxt), '') + '</div>'
    else
      LInfo.innerHTML :=
        '<div class="reperf-take-title"><span class="track-child-pill">↳ Child</span>' +
        '<span class="track-variant-chip">' + EscapeHtml(IfThen(LVarSum <> '', LVarSum, 'Re-Rendered WAV')) + '</span></div>' +
        '<div class="reperf-take-meta">' + EscapeHtml(LTargetId) +
        IfThen(LDateTxt <> '', ' · ' + EscapeHtml(LDateTxt), '') + '</div>';
    LRow.appendChild(LInfo);

    LActs := document.createElement('div');
    LActs.className := 'reperf-take-actions';

    LPlayBtn := TJSHTMLButtonElement(document.createElement('button'));
    LPlayBtn.setAttribute('type', 'button');
    LPlayBtn.className := 'mini-btn mini-btn-accent';
    LPlayBtn.setAttribute('data-job-id', LTargetId);
    LPlayBtn.innerHTML := SvgIcon('play') + ' Play';
    Listen(LPlayBtn, 'click', procedure(AE: TJSEvent)
    begin
      AE.stopPropagation;
      ShowJobResult(TJSElement(AE.currentTarget).getAttribute('data-job-id'), False, True);
    end);
    LActs.appendChild(LPlayBtn);

    LInspBtn := TJSHTMLButtonElement(document.createElement('button'));
    LInspBtn.setAttribute('type', 'button');
    LInspBtn.className := 'mini-btn';
    LInspBtn.setAttribute('data-job-id', LTargetId);
    LInspBtn.textContent := 'Inpaint';
    Listen(LInspBtn, 'click', procedure(AE: TJSEvent)
    begin
      AE.stopPropagation;
      OpenSongInpaint(TJSElement(AE.currentTarget).getAttribute('data-job-id'));
    end);
    LActs.appendChild(LInspBtn);

    LInspBtn := TJSHTMLButtonElement(document.createElement('button'));
    LInspBtn.setAttribute('type', 'button');
    LInspBtn.className := 'mini-btn';
    LInspBtn.setAttribute('data-job-id', LTargetId);
    LInspBtn.textContent := 'X-Ray';
    Listen(LInspBtn, 'click', procedure(AE: TJSEvent)
    begin
      AE.stopPropagation;
      OpenSongXRay(TJSElement(AE.currentTarget).getAttribute('data-job-id'));
    end);
    LActs.appendChild(LInspBtn);

    LRow.appendChild(LActs);
    LHost.appendChild(LRow);
  end;
end;

procedure TStudioLearnWorkbench.RenderSingleTrackRow(const AHost: TJSElement;
  const AJob: TJSObject; const ATrackNum: String; const AQueueTracks: TJSArray;
  const ACustomAlbumId: String; const AIsChild: Boolean;
  const AChildCount: Integer; const AExpanded: Boolean;
  const AOrphanParentId: String);
var
  LLrnBars, LMinMotifs, LPipePos, LPartIdx: Integer;
  LProv: TJSObject;
  LRow, LMain, LActions, LSubEl: TJSElement;
  LPlayBtn, LActBtn, LTogBtn, LJumpBtn: TJSHTMLButtonElement;
  LId, LTitle, LStyle, LSlice, LFit, LNote, LInsts, LDateTxt, LDateFull, LSubHtml, LBpmTxt, LFeelSum, LVarSum, LChildTitle, LVarRest, LChipSeg: String;
  LDurSec, LCreatedMs, LNowMs: Double;
  LIsCorp, LHasTempoVar: Boolean;
begin
  LNowMs := TJSDate.now;
  LProv := TrackProv(AJob);
  LId := JStr(AJob, 'job_id');
  LTitle := TrackShortTitle(AJob);
  LStyle := TrackPrimaryStyle(AJob);
  LSlice := JStr(LProv, 'slice_label', '');
  LFit := JStr(LProv, 'fit_rating', 'unreviewed');
  LNote := Trim(JStr(LProv, 'fit_note', ''));
  LVarSum := Trim(JStr(LProv, 'variant_summary', ''));
  LChildTitle := LTitle;
  LVarRest := '';
  if AIsChild and (LVarSum <> '') then
  begin
    LPipePos := Pos(' | ', LVarSum);
    if LPipePos > 0 then
    begin
      LChildTitle := Trim(Copy(LVarSum, 1, LPipePos - 1));
      LVarRest := Trim(Copy(LVarSum, LPipePos + 3, Length(LVarSum)));
    end
    else
      LChildTitle := LVarSum;
  end;
  LBpmTxt := FormatTrackBpmLabel(LProv, nil);
  LHasTempoVar := JBool(LProv, 'has_tempo_variation', False);
  LFeelSum := Trim(JStr(LProv, 'feel_summary', ''));
  LIsCorp := JBool(LProv, 'learned_from_corpus', False);
  LLrnBars := Trunc(JNum(LProv, 'learned_bar_count', 0));
  LMinMotifs := Trunc(JNum(LProv, 'mined_motif_count', 0));
  LDurSec := TrackDurationSeconds(AJob);
  LCreatedMs := TrackCreatedMs(AJob);
  LDateTxt := FormatTrackDateShort(LCreatedMs, LNowMs);
  LDateFull := FormatTrackDateFull(LCreatedMs);
  LInsts := '';
  if (LProv <> nil) and isArray(LProv['instruments']) then
    LInsts := JoinJsonStrings(LProv['instruments']);

  LRow := document.createElement('div');
  LRow.className := 'track-row' + IfThen(AIsChild, ' is-child-take', '');
  LRow.setAttribute('data-job-id', LId);
  LRow.setAttribute('data-track-num', ATrackNum);

  LPlayBtn := TJSHTMLButtonElement(document.createElement('button'));
  LPlayBtn.setAttribute('type', 'button');
  LPlayBtn.className := 'track-play-btn';
  LPlayBtn.setAttribute('aria-label', 'Play ' + LTitle);
  LPlayBtn.textContent := ATrackNum;
  LRow.appendChild(LPlayBtn);

  LSubHtml := '';
  if not AIsChild then
  begin
    LSubHtml := '<span class="track-style-tag">' + EscapeHtml(LStyle) + '</span>';
    if LVarSum <> '' then
      LSubHtml := LSubHtml + '<span class="track-variant-chip" title="Re-rendered WAV variant settings">' +
        EscapeHtml(LVarSum) + '</span>';
  end
  else if LVarRest <> '' then
  begin
    LPartIdx := 0;
    while (LVarRest <> '') and (LPartIdx < 6) do
    begin
      Inc(LPartIdx);
      LPipePos := Pos(' | ', LVarRest);
      if LPipePos > 0 then
      begin
        LChipSeg := Trim(Copy(LVarRest, 1, LPipePos - 1));
        LVarRest := Trim(Copy(LVarRest, LPipePos + 3, Length(LVarRest)));
      end
      else
      begin
        LChipSeg := Trim(LVarRest);
        LVarRest := '';
      end;
      if LChipSeg <> '' then
        LSubHtml := LSubHtml + '<span class="track-variant-chip">' + EscapeHtml(LChipSeg) + '</span>';
    end;
  end;
  if (not AIsChild) and (LProv <> nil) then
  begin
    if LIsCorp then
      LSubHtml := LSubHtml + '<span class="track-learner-badge is-corpus" title="Universal Corpus-Learned (' +
        IntToStr(LLrnBars) + ' bars · ' + IntToStr(LMinMotifs) + ' motifs)">Corpus</span>'
    else
      LSubHtml := LSubHtml + '<span class="track-learner-badge is-fallback" title="Acoustic Priors Fallback (not corpus-mined)">Priors</span>';
  end;
  if LDateTxt <> '' then
    LSubHtml := LSubHtml + '<span class="track-date-chip" title="Created ' +
      EscapeHtml(LDateFull) + '">' + EscapeHtml(LDateTxt) + '</span>';
  if (not AIsChild) and (LBpmTxt <> '') then
    LSubHtml := LSubHtml + '<span' +
      IfThen(LHasTempoVar, ' class="track-bpm-var" title="Variable tempo · feels: ' + EscapeHtml(LFeelSum) + '"', '') +
      '>' + EscapeHtml(LBpmTxt) + '</span>';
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
    IfThen(AIsChild or (AOrphanParentId <> ''), '<span class="track-child-pill">↳ Child WAV</span>', '') +
    '<span class="track-title">' + EscapeHtml(IfThen(AIsChild, LChildTitle, LTitle)) + '</span>' +
    IfThen(JStr(LProv, 'default_master_id', '') <> '', '<span class="master-pill" title="Promoted mastered WAV plays by default">Mastered</span>', '') +
    IfThen((not AIsChild) and (LSlice <> ''), '<span class="track-slice-chip">' + EscapeHtml(LSlice) + '</span>', '') +
    '</div>' +
    '<div class="track-sub">' + LSubHtml + '</div>';

  LSubEl := LMain.querySelector('.track-sub');
  if (LSubEl <> nil) and (AChildCount > 0) then
  begin
    LTogBtn := TJSHTMLButtonElement(document.createElement('button'));
    LTogBtn.setAttribute('type', 'button');
    LTogBtn.className := 'track-children-toggle';
    LTogBtn.setAttribute('data-parent-id', LId);
    LTogBtn.setAttribute('aria-expanded', IfThen(AExpanded, 'true', 'false'));
    LTogBtn.textContent := IfThen(AExpanded, '▾ ', '▸ ') +
      IntToStr(AChildCount) + IfThen(AChildCount = 1, ' WAV take', ' WAV takes');
    Listen(LTogBtn, 'click', procedure(AE: TJSEvent)
    var
      LPid: String;
      LCur: Boolean;
    begin
      AE.stopPropagation;
      LPid := TJSElement(AE.currentTarget).getAttribute('data-parent-id');
      LCur := TJSElement(AE.currentTarget).getAttribute('aria-expanded') = 'true';
      FExpandedTrackParents[LPid] := not LCur;
      DrawMusicLibrary;
    end);
    LSubEl.appendChild(LTogBtn);
  end;
  if (LSubEl <> nil) and (AOrphanParentId <> '') and (FindJobById(AOrphanParentId) <> nil) then
  begin
    LJumpBtn := TJSHTMLButtonElement(document.createElement('button'));
    LJumpBtn.setAttribute('type', 'button');
    LJumpBtn.className := 'track-parent-jump';
    LJumpBtn.setAttribute('data-parent-id', AOrphanParentId);
    LJumpBtn.title := 'Play original parent WAV (' + AOrphanParentId + ')';
    LJumpBtn.textContent := 'Play Parent';
    Listen(LJumpBtn, 'click', procedure(AE: TJSEvent)
    begin
      AE.stopPropagation;
      ShowJobResult(TJSElement(AE.currentTarget).getAttribute('data-parent-id'), False, True);
    end);
    LSubEl.appendChild(LJumpBtn);
  end;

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
  LActBtn.className := 'track-act-btn is-inpaint';
  LActBtn.title := 'Open Multi-Track Guided Inpaint Studio & Git-Blame History';
  LActBtn.setAttribute('data-job-id', LId);
  LActBtn.innerHTML := SvgIcon('brush') + '<span class="track-act-label">Inpaint</span>';
  Listen(LActBtn, 'click', procedure(AE: TJSEvent)
  begin
    AE.stopPropagation;
    OpenSongInpaint(TJSElement(AE.currentTarget).getAttribute('data-job-id'));
  end);
  LActions.appendChild(LActBtn);

  LActBtn := TJSHTMLButtonElement(document.createElement('button'));
  LActBtn.setAttribute('type', 'button');
  LActBtn.className := 'track-act-btn is-xray';
  LActBtn.title := 'Open Song Graph X-Ray & Style Graph Blender';
  LActBtn.setAttribute('data-job-id', LId);
  LActBtn.innerHTML := SvgIcon('layers') + '<span class="track-act-label">X-Ray</span>';
  Listen(LActBtn, 'click', procedure(AE: TJSEvent)
  begin
    AE.stopPropagation;
    OpenSongXRay(TJSElement(AE.currentTarget).getAttribute('data-job-id'));
  end);
  LActions.appendChild(LActBtn);

  LActBtn := TJSHTMLButtonElement(document.createElement('button'));
  LActBtn.setAttribute('type', 'button');
  LActBtn.className := 'track-act-btn';
  LActBtn.title := 'Inspect stems, re-render child WAV, and remix tools';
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

  LActBtn := TJSHTMLButtonElement(document.createElement('button'));
  LActBtn.setAttribute('type', 'button');
  LActBtn.className := 'track-act-btn is-danger';
  LActBtn.title := 'Remove track from Stage catalog';
  LActBtn.setAttribute('aria-label', 'Remove track ' + LTitle);
  LActBtn.setAttribute('data-job-id', LId);
  LActBtn.innerHTML := SvgIcon('trash');
  Listen(LActBtn, 'click', procedure(AE: TJSEvent)
  begin
    AE.stopPropagation;
    ConfirmDeleteTrack(TJSElement(AE.currentTarget).getAttribute('data-job-id'));
  end);
  LActions.appendChild(LActBtn);

  LRow.appendChild(LActions);

  Listen(LRow, 'click', procedure(AE: TJSEvent)
  begin
    PlayTrackWithQueue(TJSElement(AE.currentTarget).getAttribute('data-job-id'), AQueueTracks, False, True);
  end);
  AHost.appendChild(LRow);
end;

procedure TStudioLearnWorkbench.RenderTrackList(const AHost: TJSElement;
  const ATracks: TJSArray; const ACustomAlbumId: String);
var
  I, J: Integer;
  LJob, LKid, LPresent, LChildMap: TJSObject;
  LTopLevel, LPlayOrder, LKids: TJSArray;
  LGroup, LChildHost: TJSElement;
  LId, LRootId: String;
  LExp, LHasActiveKid: Boolean;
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

  LPresent := TJSObject.new;
  for I := 0 to ATracks.length - 1 do
  begin
    LId := JStr(TJSObject(ATracks[I]), 'job_id');
    if LId <> '' then
      LPresent[LId] := True;
  end;

  LChildMap := TJSObject.new;
  LTopLevel := TJSArray.new;
  for I := 0 to ATracks.length - 1 do
  begin
    LJob := TJSObject(ATracks[I]);
    LRootId := TrackRootParentId(LJob);
    if (LRootId <> '') and isBoolean(LPresent[LRootId]) then
    begin
      if not isArray(LChildMap[LRootId]) then
        LChildMap[LRootId] := TJSArray.new;
      TJSArray(LChildMap[LRootId]).push(LJob);
    end
    else
      LTopLevel.push(LJob);
  end;

  // Build ordered playback queue matching the visual Parent -> Children tree
  LPlayOrder := TJSArray.new;
  for I := 0 to LTopLevel.length - 1 do
  begin
    LJob := TJSObject(LTopLevel[I]);
    LPlayOrder.push(LJob);
    LId := JStr(LJob, 'job_id');
    if isArray(LChildMap[LId]) then
    begin
      LKids := TJSArray(LChildMap[LId]);
      for J := 0 to LKids.length - 1 do
        LPlayOrder.push(LKids[J]);
    end;
  end;

  for I := 0 to LTopLevel.length - 1 do
  begin
    LJob := TJSObject(LTopLevel[I]);
    LId := JStr(LJob, 'job_id');
    LRootId := TrackRootParentId(LJob);
    if isArray(LChildMap[LId]) then
      LKids := TJSArray(LChildMap[LId])
    else
      LKids := nil;

    if (LKids = nil) or (LKids.length = 0) then
    begin
      RenderSingleTrackRow(AHost, LJob, IntToStr(I + 1), LPlayOrder,
        ACustomAlbumId, False, 0, False, LRootId);
    end
    else
    begin
      LHasActiveKid := (FResultJobId = LId);
      for J := 0 to LKids.length - 1 do
        if JStr(TJSObject(LKids[J]), 'job_id') = FResultJobId then
        begin
          LHasActiveKid := True;
          Break;
        end;
      if isBoolean(FExpandedTrackParents[LId]) then
        LExp := Boolean(FExpandedTrackParents[LId])
      else
        LExp := (LKids.length <= 3) or LHasActiveKid;

      LGroup := document.createElement('div');
      LGroup.className := 'track-group';
      RenderSingleTrackRow(LGroup, LJob, IntToStr(I + 1), LPlayOrder,
        ACustomAlbumId, False, LKids.length, LExp, '');

      if LExp then
      begin
        LChildHost := document.createElement('div');
        LChildHost.className := 'track-children-list';
        for J := 0 to LKids.length - 1 do
        begin
          LKid := TJSObject(LKids[J]);
          RenderSingleTrackRow(LChildHost, LKid, '↳', LPlayOrder,
            ACustomAlbumId, True, 0, False, '');
        end;
        LGroup.appendChild(LChildHost);
      end;
      AHost.appendChild(LGroup);
    end;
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
      // Album detail: library filters don't apply here, reclaim their vertical space
      if El('player-filter-bar') <> nil then El('player-filter-bar').setAttribute('hidden', 'hidden');
      if El('btn-player-filters-toggle') <> nil then El('btn-player-filters-toggle').setAttribute('hidden', 'hidden');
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
      if El('btn-album-remove-all') <> nil then
      begin
        if (FOpenAlbumKind <> 'custom') and (LAlbumTracks.length > 0) then
          El('btn-album-remove-all').removeAttribute('hidden')
        else
          El('btn-album-remove-all').setAttribute('hidden', 'hidden');
      end;
      if El('btn-album-delete') <> nil then
        El('btn-album-delete').innerHTML := SvgIcon('trash') + '<span>Remove Album</span>';

      FOpenAlbumTracks := LAlbumTracks;
      RenderTrackList(El('album-tracks-list'), LAlbumTracks,
        IfThen(FOpenAlbumKind = 'custom', FOpenAlbumKey, ''));
      Exit;
    end;
  end;

  // VIEW 3: Flat All Tracks Shelf
  if El('player-filter-bar') <> nil then El('player-filter-bar').removeAttribute('hidden');
  if El('btn-player-filters-toggle') <> nil then
  begin
    El('btn-player-filters-toggle').removeAttribute('hidden');
    // Dot on the mobile Filters pill whenever a fit/date filter is active
    if (FPlayerFitFilter <> '') or (FPlayerDateFilter <> '') then
      El('btn-player-filters-toggle').classList.add('has-active')
    else
      El('btn-player-filters-toggle').classList.remove('has-active');
  end;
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

{ ===== STAGE TRACK / ALBUM REMOVAL & SAVED STYLE DELETION ===== }

procedure TStudioLearnWorkbench.DeleteJobsApi(const AJobIds: TJSArray;
  const ACloseAlbumAfter: Boolean);
var
  LBody, LData: TJSObject;
  LResp: TJSResponse;
  I: Integer;
  LId, LErr: String;
  LRemovedCurrent: Boolean;
begin
  if (not FOnline) or (AJobIds = nil) or (AJobIds.length = 0) then Exit;
  LBody := TJSObject.new;
  if AJobIds.length = 1 then
    LBody['job_id'] := String(AJobIds[0])
  else
    LBody['job_ids'] := AJobIds;
  try
    LResp := await(TJSResponse, ApiFetch('/api/studio/job-delete', 'POST', TJSJSON.stringify(LBody)));
    if not LResp.ok then
    begin
      LErr := Trim(String(await(JSValue, LResp.text)));
      ShowToast('Remove track failed: ' + IfThen(LErr <> '', LErr, 'HTTP ' + IntToStr(LResp.status)), True);
      Exit;
    end;
    LData := TJSObject(await(JSValue, LResp.json));
    LRemovedCurrent := False;
    for I := 0 to AJobIds.length - 1 do
    begin
      LId := String(AJobIds[I]);
      if LId = FResultJobId then LRemovedCurrent := True;
    end;
    if LRemovedCurrent then
    begin
      PauseStagePlaybackIfPlaying;
      FResultJobId := '';
      FActiveXRay := nil;
      FActiveScore := nil;
      SetToolsOpen(False);
      if FStageMode = 'xray' then
        SwitchStageMode('learned');
    end;
    if ACloseAlbumAfter then
    begin
      FOpenAlbumKind := '';
      FOpenAlbumKey := '';
      FOpenAlbumTracks := TJSArray.new;
    end;
    ShowToast('Removed ' + IntToStr(Trunc(JNum(LData, 'removed_count', AJobIds.length))) + ' track(s) from Stage.');
    RefreshAll;
  except
    on E: Exception do ShowToast('Remove track error: ' + E.Message, True);
  end;
end;

procedure TStudioLearnWorkbench.ConfirmDeleteTrack(const AJobId: String);
var
  LJob: TJSObject;
  LTitle: String;
begin
  if AJobId = '' then Exit;
  LJob := FindJobById(AJobId);
  LTitle := IfThen(LJob <> nil, TrackShortTitle(LJob), AJobId);
  ShowConfirmModal(
    'Remove Track from Stage?',
    'Remove "' + LTitle + '" from your Stage catalog and custom albums? Saved reusable styles are not affected.',
    'Remove Track',
    procedure
    var
      LArr: TJSArray;
    begin
      LArr := TJSArray.new;
      LArr.push(AJobId);
      DeleteJobsApi(LArr, False);
    end);
end;

procedure TStudioLearnWorkbench.ConfirmDeleteOpenAlbum;
var
  LAlb: TJSObject;
  LTitle, LAlbId: String;
  LCount, I: Integer;
  LIds: TJSArray;
begin
  if FOpenAlbumKind = '' then Exit;
  LIds := TJSArray.new;
  if FOpenAlbumTracks <> nil then
    for I := 0 to FOpenAlbumTracks.length - 1 do
      LIds.push(JStr(TJSObject(FOpenAlbumTracks[I]), 'job_id'));
  LCount := LIds.length;

  if FOpenAlbumKind = 'custom' then
  begin
    LAlbId := FOpenAlbumKey;
    LAlb := FindCustomAlbumById(LAlbId);
    LTitle := JStr(LAlb, 'name', 'Custom Album');
    if LCount > 0 then
    begin
      ShowConfirmModal(
        'Remove Custom Album "' + LTitle + '"?',
        'You can remove just the album container (keeping its ' + IntToStr(LCount) + ' tracks on Stage), OR delete the album AND remove all ' + IntToStr(LCount) + ' tracks from Stage.',
        'Delete Album & ' + IntToStr(LCount) + ' Tracks',
        procedure
        begin
          DeleteCustomAlbum(LAlbId);
          DeleteJobsApi(LIds, True);
        end,
        'Remove Album Only',
        procedure
        begin
          DeleteCustomAlbum(LAlbId);
        end);
    end
    else
    begin
      ShowConfirmModal(
        'Remove Custom Album "' + LTitle + '"?',
        'Remove this empty custom album from Stage?',
        'Remove Album',
        procedure
        begin
          DeleteCustomAlbum(LAlbId);
        end);
    end;
  end
  else
  begin
    if LCount = 0 then Exit;
    LTitle := IfThen(El('album-hero-title') <> nil, El('album-hero-title').textContent, FOpenAlbumKey);
    ShowConfirmModal(
      'Remove "' + LTitle + '" Album?',
      'Remove all ' + IntToStr(LCount) + IfThen(LCount = 1, ' track', ' tracks') +
      ' in "' + LTitle + '" from your Stage catalog?',
      'Remove ' + IntToStr(LCount) + IfThen(LCount = 1, ' Track', ' Tracks'),
      procedure
      begin
        DeleteJobsApi(LIds, True);
      end);
  end;
end;

procedure TStudioLearnWorkbench.OpenStyleRenameModal(const AStyleId, AStyleName: String;
  const ACreatedMs: Double);
var
  LModal: TJSElement;
  LInp: TJSHTMLInputElement;
  LDateFull: String;
begin
  if AStyleId = '' then Exit;
  FRenameStyleId := AStyleId;
  FRenameStyleOldName := AStyleName;
  LModal := El('style-rename-modal');
  if LModal = nil then Exit;
  LDateFull := FormatTrackDateFull(ACreatedMs);
  if El('style-rename-modal-sub') <> nil then
  begin
    if LDateFull <> '' then
      El('style-rename-modal-sub').textContent := 'Created ' + LDateFull
    else
      El('style-rename-modal-sub').textContent := 'Update the display name for this reusable style';
  end;
  LInp := InputEl('style-rename-input');
  if LInp <> nil then
    LInp.value := AStyleName;
  LModal.removeAttribute('hidden');
  ActivateModalFocus(LModal, El('style-rename-input'));
  if LInp <> nil then
    LInp.select;
end;

procedure TStudioLearnWorkbench.CloseStyleRenameModal;
begin
  FRenameStyleId := '';
  FRenameStyleOldName := '';
  if El('style-rename-modal') <> nil then
    El('style-rename-modal').setAttribute('hidden', 'hidden');
  RestoreModalFocus;
end;

procedure TStudioLearnWorkbench.RenameStyleApi(const AStyleId, ANewName: String);
var
  LBody, LData: TJSObject;
  LResp: TJSResponse;
  LTrimmed, LErr, LNewId: String;
  LSel: TJSHTMLSelectElement;
begin
  if (not FOnline) or (AStyleId = '') then Exit;
  LTrimmed := Trim(ANewName);
  if LTrimmed = '' then
  begin
    ShowToast('Enter a style name first.', True);
    Exit;
  end;
  if LTrimmed = Trim(FRenameStyleOldName) then
  begin
    CloseStyleRenameModal;
    Exit;
  end;
  LBody := TJSObject.new;
  LBody['style_id'] := AStyleId;
  LBody['name'] := LTrimmed;
  try
    LResp := await(TJSResponse, ApiFetch('/api/studio/style-rename', 'POST', TJSJSON.stringify(LBody)));
    if not LResp.ok then
    begin
      LErr := Trim(String(await(JSValue, LResp.text)));
      ShowToast('Rename style failed: ' + IfThen(LErr <> '', LErr, 'HTTP ' + IntToStr(LResp.status)), True);
      Exit;
    end;
    LData := TJSObject(await(JSValue, LResp.json));
    LNewId := JStr(LData, 'id', AStyleId);
    if FLearnPopBaseStyleId = AStyleId then
    begin
      FLearnPopBaseStyleId := LNewId;
      FLearnPopBaseStyleName := LTrimmed;
    end;
    LSel := SelectEl('bulk-base-style');
    if (LSel <> nil) and (LSel.value = AStyleId) then
      LSel.value := '';
    LSel := SelectEl('blend-style-a');
    if (LSel <> nil) and (LSel.value = AStyleId) then
      LSel.value := '';
    LSel := SelectEl('blend-style-b');
    if (LSel <> nil) and (LSel.value = AStyleId) then
      LSel.value := '';
    CloseStyleRenameModal;
    ShowToast('Renamed style to "' + LTrimmed + '".');
    LoadStylesMetaAsync;
  except
    on E: Exception do ShowToast('Rename style error: ' + E.Message, True);
  end;
end;

procedure TStudioLearnWorkbench.DeleteStyleApi(const AStyleId: String);
var
  LBody: TJSObject;
  LResp: TJSResponse;
  LErr: String;
begin
  if (not FOnline) or (AStyleId = '') then Exit;
  LBody := TJSObject.new;
  LBody['style_id'] := AStyleId;
  try
    LResp := await(TJSResponse, ApiFetch('/api/studio/style-delete', 'POST', TJSJSON.stringify(LBody)));
    if not LResp.ok then
    begin
      LErr := Trim(String(await(JSValue, LResp.text)));
      ShowToast('Delete style failed: ' + IfThen(LErr <> '', LErr, 'HTTP ' + IntToStr(LResp.status)), True);
      Exit;
    end;
    ShowToast('Deleted saved style.');
    RefreshAll;
  except
    on E: Exception do ShowToast('Delete style error: ' + E.Message, True);
  end;
end;

{ ===== STYLES TAB: BULK MULTI-SOURCE LEARNING & AUTHORING ===== }

function TStudioLearnWorkbench.BulkEntryKey(const AEnt: TQueueEntry): String;
begin
  if AEnt.ClipId <> '' then
    Result := 'clip:' + AEnt.ClipId
  else if AEnt.WholeTrack then
    Result := 'whole:' + AEnt.Id
  else
    Result := 'slice:' + AEnt.Id + ':' + IntToStr(Trunc(AEnt.StartFrame)) + ':' + IntToStr(Trunc(AEnt.EndFrame));
end;

function TStudioLearnWorkbench.FindInBulkBasket(const AKey: String): Integer;
var
  I: Integer;
begin
  Result := -1;
  for I := 0 to High(FBulkBasket) do
    if BulkEntryKey(FBulkBasket[I]) = AKey then
      Exit(I);
end;

procedure TStudioLearnWorkbench.ToggleItemInBulkBasket(const AEnt: TQueueEntry);
var
  LKey: String;
  LIdx, I: Integer;
begin
  LKey := BulkEntryKey(AEnt);
  LIdx := FindInBulkBasket(LKey);
  if LIdx >= 0 then
  begin
    for I := LIdx to High(FBulkBasket) - 1 do
      FBulkBasket[I] := FBulkBasket[I + 1];
    SetLength(FBulkBasket, Length(FBulkBasket) - 1);
  end
  else
  begin
    LIdx := Length(FBulkBasket);
    SetLength(FBulkBasket, LIdx + 1);
    FBulkBasket[LIdx] := AEnt;
  end;
  DrawBulkSourcePicker;
  DrawBulkBasket;
end;

procedure TStudioLearnWorkbench.AddItemToBulkBasket(const AEnt: TQueueEntry;
  const ASwitchToStyles: Boolean);
var
  LKey: String;
  LIdx: Integer;
begin
  LKey := BulkEntryKey(AEnt);
  LIdx := FindInBulkBasket(LKey);
  if LIdx < 0 then
  begin
    LIdx := Length(FBulkBasket);
    SetLength(FBulkBasket, LIdx + 1);
    FBulkBasket[LIdx] := AEnt;
  end;
  DrawBulkSourcePicker;
  DrawBulkBasket;
  if ASwitchToStyles then
  begin
    GoMainTab('synth');
    SwitchSynthSub('bulk');
  end;
  ShowToast('Added to Styles (' + IntToStr(Length(FBulkBasket)) + ' selected).');
end;

procedure TStudioLearnWorkbench.DrawBulkSourcePicker;
var
  LHost, LChipsHost: TJSElement;
  LChip: TJSHTMLButtonElement;
  LAvail, LColList, LChildClips, LVisibleClips, LOrphans: TJSArray;
  LClipsByParent, LColCounts, LEntry, LClip, LRec: TJSObject;
  I, J, LShown, LVisibleClipCount: Integer;
  LCol, LQ, LParentId, LEntryId: String;
  LParentMatch, LAnyChildMatch: Boolean;
  LSelectAllBtn: TJSHTMLButtonElement;
  function BuildWholeEntry(const AEnt: TJSObject): TQueueEntry;
  var
    LC, LT: String;
    LM: TJSObject;
  begin
    Result := Default(TQueueEntry);
    LC := JStr(AEnt, 'collection_name', 'general');
    LT := '';
    if isObject(AEnt['meta']) then
    begin
      LM := TJSObject(AEnt['meta']);
      LT := Trim(JStr(LM, 'tags', ''));
    end;
    Result.Kind := 'library';
    Result.Id := JStr(AEnt, 'entry_id');
    Result.SnapshotSha := JStr(AEnt, 'entry_snapshot_sha256');
    Result.DiscoveryRev := FDiscoveryRev;
    Result.Title := LC + ' / ' + EntryDisplayTitle(AEnt);
    Result.SampleRate := Trunc(JNum(AEnt, 'sample_rate', 48000));
    Result.FrameCount := JNum(AEnt, 'frame_count', 48000);
    Result.Influence := 4;
    Result.WholeTrack := True;
    Result.StartFrame := 0;
    Result.EndFrame := Result.FrameCount;
    Result.Categories := IfThen(LT <> '', LT, StringReplace(LC, '-', ' ', [rfReplaceAll]));
  end;
  function BuildClipEntry(const ACl: TJSObject): TQueueEntry;
  var
    LR, LM: TJSObject;
    LLab, LTg: String;
  begin
    Result := Default(TQueueEntry);
    LR := TJSObject(ACl['recipe']);
    LM := TJSObject(ACl['parent_metadata']);
    LLab := Trim(JStr(ACl, 'label', ''));
    LTg := JoinJsonStrings(ACl['classifications']);
    Result.Kind := JStr(LR, 'parent_kind', 'library');
    Result.Id := JStr(LR, 'parent_id');
    Result.SnapshotSha := JStr(LR, 'parent_snapshot_sha256');
    Result.DiscoveryRev := Trunc(JNum(LR, 'discovery_revision', 0));
    Result.Title := IfThen(LLab <> '', LLab + ' · ', '') + JStr(LM, 'title', 'Saved clip');
    Result.SampleRate := Trunc(JNum(LR, 'sample_rate', 48000));
    Result.FrameCount := JNum(LR, 'parent_frame_count', 48000);
    Result.Influence := 4;
    Result.WholeTrack := False;
    Result.StartFrame := JNum(LR, 'start_frame', 0);
    Result.EndFrame := JNum(LR, 'end_frame', Result.SampleRate);
    Result.Categories := IfThen(LTg <> '', LTg, 'Saved clip');
    Result.ClipId := JStr(ACl, 'clip_id');
  end;
  procedure AppendBulkClipRow(const AParent: TJSElement; const ACl: TJSObject);
  var
    LRow, LInfo: TJSElement;
    LChk: TJSHTMLInputElement;
    LPlay: TJSHTMLButtonElement;
    LEnt: TQueueEntry;
    LKey, LLab, LRng, LDur, LTg: String;
    LR: TJSObject;
    LRate, LS, LE: Double;
    LSel: Boolean;
  begin
    LEnt := BuildClipEntry(ACl);
    LKey := BulkEntryKey(LEnt);
    LSel := FindInBulkBasket(LKey) >= 0;
    LR := TJSObject(ACl['recipe']);
    LRate := Max(1.0, JNum(LR, 'sample_rate', 48000));
    LS := JNum(LR, 'start_frame', 0) / LRate;
    LE := JNum(LR, 'end_frame', LRate) / LRate;
    LLab := Trim(JStr(ACl, 'label', ''));
    LRng := FormatClock(LS) + ' → ' + FormatClock(LE);
    LDur := FormatClock(Max(0, LE - LS));
    LTg := JoinJsonStrings(ACl['classifications']);

    LRow := document.createElement('label');
    LRow.className := 'bulk-pick-clip' + IfThen(LSel, ' is-selected', '');
    LChk := TJSHTMLInputElement(document.createElement('input'));
    LChk.setAttribute('type', 'checkbox');
    LChk.checked := LSel;
    Listen(LChk, 'change', procedure(AE: TJSEvent)
    begin
      ToggleItemInBulkBasket(LEnt);
    end);
    LRow.appendChild(LChk);
    // Inline audition: hear a clip before adding it to the training set
    LPlay := TJSHTMLButtonElement(document.createElement('button'));
    LPlay.setAttribute('type', 'button');
    LPlay.className := 'clip-play-btn bulk-play-btn';
    LPlay.setAttribute('data-audition-key', 'clip:' + JStr(ACl, 'clip_id'));
    LPlay.setAttribute('title', 'Play clip');
    LPlay.setAttribute('aria-label', 'Play clip');
    LPlay.innerHTML := SvgIcon('play');
    Listen(LPlay, 'click', procedure(AE: TJSEvent)
    begin
      AE.preventDefault;
      AE.stopPropagation;
      ToggleAuditionClip(ACl);
    end);
    LRow.appendChild(LPlay);
    LInfo := document.createElement('div');
    LInfo.className := 'bulk-pick-copy';
    LInfo.innerHTML :=
      '<strong>' + EscapeHtml(IfThen(LLab <> '', LLab, LRng)) + '</strong>' +
      '<span>' + IfThen(LLab <> '', EscapeHtml(LRng) + ' · ', '') + EscapeHtml(LDur) +
      IfThen(LTg <> '', ' · ' + EscapeHtml(LTg), '') + '</span>';
    LRow.appendChild(LInfo);
    AParent.appendChild(LRow);
  end;
  procedure RenderBulkSourceGroup(const AEntry: TJSObject; const AChildClips: TJSArray;
    const ATotalClipCount: Integer);
  var
    LGrp, LHd, LChv, LInfo, LWholeLbl, LCList: TJSElement;
    LWholeChk: TJSHTMLInputElement;
    LSrcPlay: TJSHTMLButtonElement;
    LEnt: TQueueEntry;
    LId, LColName, LDisp, LClipPill: String;
    LExp, LWholeSel: Boolean;
    K: Integer;
  begin
    LId := JStr(AEntry, 'entry_id');
    LColName := JStr(AEntry, 'collection_name', 'general');
    LDisp := EntryDisplayTitle(AEntry);
    LEnt := BuildWholeEntry(AEntry);
    LWholeSel := FindInBulkBasket(BulkEntryKey(LEnt)) >= 0;
    if isBoolean(FBulkExpandedSources[LId]) then
      LExp := Boolean(FBulkExpandedSources[LId])
    else
      LExp := (AChildClips.length > 0);
    if AChildClips.length < ATotalClipCount then
      LClipPill := IntToStr(AChildClips.length) + ' / ' + IntToStr(ATotalClipCount) + ' matching'
    else if AChildClips.length > 0 then
      LClipPill := IntToStr(AChildClips.length) + IfThen(AChildClips.length = 1, ' clip', ' clips')
    else
      LClipPill := '';

    LGrp := document.createElement('div');
    LGrp.className := 'source-group bulk-source-group' + IfThen(LExp, ' is-expanded', '');

    LHd := document.createElement('div');
    LHd.className := 'bulk-parent-row' + IfThen(LWholeSel, ' is-selected', '');

    LChv := document.createElement('button');
    LChv.setAttribute('type', 'button');
    LChv.className := 'source-chevron-btn';
    LChv.innerHTML := IfThen(LExp, SvgIcon('chevron-down'), SvgIcon('chevron-right'));
    Listen(LChv, 'click', procedure(AE: TJSEvent)
    begin
      AE.stopPropagation;
      FBulkExpandedSources[LId] := not LExp;
      DrawBulkSourcePicker;
    end);
    LHd.appendChild(LChv);

    LSrcPlay := TJSHTMLButtonElement(document.createElement('button'));
    LSrcPlay.setAttribute('type', 'button');
    LSrcPlay.className := 'clip-play-btn source-play-btn bulk-play-btn';
    LSrcPlay.setAttribute('data-audition-key', 'source:' + LId);
    LSrcPlay.setAttribute('title', 'Play preview of source recording');
    LSrcPlay.setAttribute('aria-label', 'Play preview');
    LSrcPlay.innerHTML := SvgIcon('play');
    Listen(LSrcPlay, 'click', procedure(AE: TJSEvent)
    begin
      AE.preventDefault;
      AE.stopPropagation;
      ToggleAuditionSource(AEntry);
    end);
    LHd.appendChild(LSrcPlay);

    LWholeLbl := document.createElement('label');
    LWholeLbl.className := 'bulk-whole-pill' + IfThen(LWholeSel, ' is-selected', '');
    LWholeChk := TJSHTMLInputElement(document.createElement('input'));
    LWholeChk.setAttribute('type', 'checkbox');
    LWholeChk.checked := LWholeSel;
    Listen(LWholeChk, 'change', procedure(AE: TJSEvent)
    begin
      ToggleItemInBulkBasket(LEnt);
    end);
    LWholeLbl.appendChild(LWholeChk);
    LWholeLbl.appendChild(document.createTextNode(' Full'));
    LHd.appendChild(LWholeLbl);

    LInfo := document.createElement('div');
    LInfo.className := 'bulk-parent-info';
    LInfo.innerHTML :=
      '<div class="source-parent-title"><span class="cat-badge">' + EscapeHtml(LColName) + '</span> ' +
      '<span class="source-title-text">' + EscapeHtml(LDisp) + '</span>' +
      IfThen(LClipPill <> '', ' <span class="clip-count-pill">' + EscapeHtml(LClipPill) + '</span>', '') +
      '</div>' +
      '<div class="source-parent-meta">' + FormatClock(JNum(AEntry, 'duration_ms', 0) / 1000.0) + '</div>';
    Listen(LInfo, 'click', procedure(AE: TJSEvent)
    begin
      FBulkExpandedSources[LId] := not LExp;
      DrawBulkSourcePicker;
    end);
    LHd.appendChild(LInfo);
    LGrp.appendChild(LHd);

    if LExp and (AChildClips.length > 0) then
    begin
      LCList := document.createElement('div');
      LCList.className := 'source-children';
      for K := 0 to AChildClips.length - 1 do
        AppendBulkClipRow(LCList, TJSObject(AChildClips[K]));
      LGrp.appendChild(LCList);
    end;

    LHost.appendChild(LGrp);
  end;
begin
  LHost := El('bulk-source-picker');
  if LHost = nil then Exit;
  LHost.innerHTML := '';

  LAvail := AvailableEntries;
  LClipsByParent := TJSObject.new;
  LOrphans := TJSArray.new;
  for I := 0 to FSavedClips.length - 1 do
  begin
    LClip := TJSObject(FSavedClips[I]);
    LRec := TJSObject(LClip['recipe']);
    LParentId := JStr(LRec, 'parent_id', '');
    if (LParentId <> '') and (FindEntryById(LParentId) <> nil) then
    begin
      if not isArray(LClipsByParent[LParentId]) then
        LClipsByParent[LParentId] := TJSArray.new;
      TJSArray(LClipsByParent[LParentId]).push(LClip);
    end
    else
      LOrphans.push(LClip);
  end;

  LChipsHost := El('bulk-picker-collections');
  if LChipsHost <> nil then
  begin
    LChipsHost.innerHTML := '';
    LColCounts := TJSObject.new;
    LColList := TJSArray.new;
    for I := 0 to LAvail.length - 1 do
    begin
      LCol := JStr(TJSObject(LAvail[I]), 'collection_name', 'general');
      if not isNumber(LColCounts[LCol]) then
      begin
        LColCounts[LCol] := 1;
        LColList.push(LCol);
      end
      else
        LColCounts[LCol] := Trunc(Double(LColCounts[LCol])) + 1;
    end;
    LChip := TJSHTMLButtonElement(document.createElement('button'));
    LChip.setAttribute('type', 'button');
    LChip.className := 'filter-chip' + IfThen(FBulkPickerCollection = '', ' active', '');
    LChip.textContent := 'All';
    Listen(LChip, 'click', procedure(AE: TJSEvent)
    begin
      FBulkPickerCollection := '';
      DrawBulkSourcePicker;
    end);
    LChipsHost.appendChild(LChip);
    for I := 0 to LColList.length - 1 do
    begin
      LCol := String(LColList[I]);
      LChip := TJSHTMLButtonElement(document.createElement('button'));
      LChip.setAttribute('type', 'button');
      LChip.className := 'filter-chip' + IfThen(FBulkPickerCollection = LCol, ' active', '');
      LChip.textContent := LCol;
      LChip.setAttribute('data-col', LCol);
      Listen(LChip, 'click', procedure(AE: TJSEvent)
      begin
        FBulkPickerCollection := TJSElement(AE.currentTarget).getAttribute('data-col');
        DrawBulkSourcePicker;
      end);
      LChipsHost.appendChild(LChip);
    end;
  end;

  LQ := LowerCase(Trim(FBulkPickerSearch));
  LShown := 0;
  LVisibleClipCount := 0;
  for I := 0 to LAvail.length - 1 do
  begin
    LEntry := TJSObject(LAvail[I]);
    LEntryId := JStr(LEntry, 'entry_id');
    LCol := JStr(LEntry, 'collection_name', 'general');
    if (FBulkPickerCollection <> '') and (LCol <> FBulkPickerCollection) then Continue;
    if isArray(LClipsByParent[LEntryId]) then
      LChildClips := TJSArray(LClipsByParent[LEntryId])
    else
      LChildClips := TJSArray.new;
    LParentMatch := (LQ = '') or (Pos(LQ, EntrySearchText(LEntry)) > 0);
    LVisibleClips := TJSArray.new;
    LAnyChildMatch := False;
    if (LQ <> '') and (not LParentMatch) then
    begin
      for J := 0 to LChildClips.length - 1 do
        if Pos(LQ, LowerCase(JStr(TJSObject(LChildClips[J]), 'label', '') + ' ' +
           JoinJsonStrings(TJSObject(LChildClips[J])['classifications']))) > 0 then
        begin
          LVisibleClips.push(LChildClips[J]);
          LAnyChildMatch := True;
        end;
    end
    else
      LVisibleClips := LChildClips;
    if (not LParentMatch) and (not LAnyChildMatch) then Continue;
    Inc(LShown);
    Inc(LVisibleClipCount, LVisibleClips.length);
    RenderBulkSourceGroup(LEntry, LVisibleClips, LChildClips.length);
  end;

  if (LOrphans.length > 0) and (FBulkPickerCollection = '') then
  begin
    for I := 0 to LOrphans.length - 1 do
      if (LQ = '') or (Pos(LQ, LowerCase(JStr(TJSObject(LOrphans[I]), 'label', '') + ' ' +
         JoinJsonStrings(TJSObject(LOrphans[I])['classifications']))) > 0) then
      begin
        Inc(LShown);
        Inc(LVisibleClipCount);
        AppendBulkClipRow(LHost, TJSObject(LOrphans[I]));
      end;
  end;
  LSelectAllBtn := TJSHTMLButtonElement(El('btn-bulk-select-all'));
  if LSelectAllBtn <> nil then
  begin
    LSelectAllBtn.textContent := 'Select Visible Clips (' + IntToStr(LVisibleClipCount) + ')';
    LSelectAllBtn.disabled := (LVisibleClipCount = 0);
  end;
  // Reflect any active audition on freshly rendered play buttons
  SyncSlicerAuditionUI;

  if LShown = 0 then
    LHost.innerHTML := '<p class="muted">No sources or clips match your filter. Add music or slice clips in Samples first.</p>';
end;

procedure TStudioLearnWorkbench.DrawBulkBasket;
var
  LHost: TJSElement;
  I, LTotWeight: Integer;
  LIsBatch: Boolean;
  LCta: String;
  procedure RenderBasketRow(const AIdx: Integer);
  var
    LRow, LTop, LMeta, LWeightRow: TJSElement;
    LSlider: TJSHTMLInputElement;
    LRmBtn: TJSHTMLButtonElement;
    LEnt: TQueueEntry;
    LRng: String;
    LPct: Integer;
  begin
    LEnt := FBulkBasket[AIdx];
    if LEnt.WholeTrack then LRng := 'Full song'
    else LRng := FormatClock(LEnt.StartFrame / Max(1, LEnt.SampleRate)) + ' → ' +
      FormatClock(LEnt.EndFrame / Max(1, LEnt.SampleRate));
    LPct := Round((LEnt.Influence / Max(1, LTotWeight)) * 100.0);

    LRow := document.createElement('div');
    LRow.className := 'bulk-basket-row';

    LTop := document.createElement('div');
    LTop.className := 'bulk-basket-top';
    LMeta := document.createElement('div');
    LMeta.className := 'bulk-basket-info';
    LMeta.innerHTML :=
      '<div class="bulk-basket-title"><span class="cat-badge">' +
      IfThen(LEnt.WholeTrack, 'Full', 'Clip') + '</span> ' + EscapeHtml(LEnt.Title) + '</div>' +
      '<div class="bulk-basket-meta">' + EscapeHtml(LRng) + ' · ' + EscapeHtml(LEnt.Categories) + '</div>';
    LTop.appendChild(LMeta);

    LRmBtn := TJSHTMLButtonElement(document.createElement('button'));
    LRmBtn.setAttribute('type', 'button');
    LRmBtn.className := 'mini-btn';
    LRmBtn.setAttribute('aria-label', 'Remove from style set');
    LRmBtn.innerHTML := SvgIcon('close');
    Listen(LRmBtn, 'click', procedure(AE: TJSEvent)
    var
      K: Integer;
    begin
      for K := AIdx to High(FBulkBasket) - 1 do
        FBulkBasket[K] := FBulkBasket[K + 1];
      SetLength(FBulkBasket, Length(FBulkBasket) - 1);
      DrawBulkSourcePicker;
      DrawBulkBasket;
    end);
    LTop.appendChild(LRmBtn);
    LRow.appendChild(LTop);

    if not LIsBatch then
    begin
      LWeightRow := document.createElement('div');
      LWeightRow.className := 'bulk-weight-row';
      LWeightRow.innerHTML := '<span class="muted">Weight</span>';
      LSlider := TJSHTMLInputElement(document.createElement('input'));
      LSlider.setAttribute('type', 'range');
      LSlider.setAttribute('min', '1');
      LSlider.setAttribute('max', '16');
      LSlider.value := IntToStr(Max(1, Min(16, LEnt.Influence)));
      Listen(LSlider, 'input', procedure(AE: TJSEvent)
      begin
        FBulkBasket[AIdx].Influence := Max(1, Min(16, StrToIntDef(TJSHTMLInputElement(AE.currentTarget).value, 4)));
        DrawBulkBasket;
      end);
      LWeightRow.appendChild(LSlider);
      LMeta := document.createElement('strong');
      LMeta.className := 'bulk-weight-pct';
      LMeta.textContent := IntToStr(LPct) + '%';
      LWeightRow.appendChild(LMeta);
      LRow.appendChild(LWeightRow);
    end;

    LHost.appendChild(LRow);
  end;
begin
  if El('bulk-selected-count') <> nil then
    El('bulk-selected-count').textContent := IntToStr(Length(FBulkBasket)) + ' selected';
  if El('subtab-bulk-badge') <> nil then
    El('subtab-bulk-badge').textContent := IntToStr(Length(FBulkBasket));

  LIsBatch := (InputEl('bulk-mode-batch') <> nil) and InputEl('bulk-mode-batch').checked;
  if El('bulk-learn-cta-text') <> nil then
  begin
    if Length(FBulkBasket) = 0 then
      LCta := 'Select Songs or Clips to Learn'
    else if LIsBatch then
      LCta := 'Batch Learn ' + IntToStr(Length(FBulkBasket)) + IfThen(Length(FBulkBasket) = 1, ' Style', ' Styles')
    else
      LCta := 'Learn Unified Style (' + IntToStr(Length(FBulkBasket)) +
        IfThen(Length(FBulkBasket) = 1, ' source)', ' sources)');
    El('bulk-learn-cta-text').textContent := LCta;
  end;
  if El('btn-bulk-learn-start') <> nil then
    TJSHTMLButtonElement(El('btn-bulk-learn-start')).disabled := (Length(FBulkBasket) = 0);
  if InputEl('bulk-style-name') <> nil then
  begin
    if Length(FBulkBasket) > 0 then
      InputEl('bulk-style-name').placeholder := 'Auto-saves as: ' + SuggestAutoSaveStyleName(FBulkBasket)
    else
      InputEl('bulk-style-name').placeholder := 'e.g. Desert Stoner Doom, Solo Romantic Piano, Lo-Fi Rain';
  end;

  LHost := El('bulk-basket-list');
  if LHost = nil then Exit;
  LHost.innerHTML := '';
  if Length(FBulkBasket) = 0 then
  begin
    LHost.innerHTML := '<p class="muted">Check full songs or sliced clips on the left to build your style training set.</p>';
    Exit;
  end;

  LTotWeight := 0;
  for I := 0 to High(FBulkBasket) do
    Inc(LTotWeight, Max(1, FBulkBasket[I].Influence));

  for I := 0 to High(FBulkBasket) do
    RenderBasketRow(I);
end;

procedure TStudioLearnWorkbench.RunNextBatchLearnItem;
var
  LOne: array of TQueueEntry;
  I: Integer;
  LAutoSave: Boolean;
  LBaseName, LItemName: String;
begin
  if Length(FBatchLearnQueue) = 0 then Exit;
  SetLength(LOne, 1);
  LOne[0] := FBatchLearnQueue[0];
  for I := 0 to High(FBatchLearnQueue) - 1 do
    FBatchLearnQueue[I] := FBatchLearnQueue[I + 1];
  SetLength(FBatchLearnQueue, Length(FBatchLearnQueue) - 1);

  LAutoSave := (InputEl('bulk-auto-save-style') <> nil) and InputEl('bulk-auto-save-style').checked;
  LBaseName := '';
  if InputEl('bulk-style-name') <> nil then LBaseName := Trim(InputEl('bulk-style-name').value);
  LItemName := '';
  if LAutoSave then
  begin
    if LBaseName <> '' then
      LItemName := LBaseName + ' #' + IntToStr(FBatchLearnDone + 1)
    else
      LItemName := SuggestAutoSaveStyleName(LOne);
    if Length(LItemName) > 64 then LItemName := Copy(LItemName, 1, 64);
  end;

  DispatchPlaylistLearn(LOne, IfThen(LBaseName <> '', LBaseName, LOne[0].Categories),
    IfThen(SelectEl('bulk-base-style') <> nil, Trim(SelectEl('bulk-base-style').value), ''),
    IfThen(InputEl('bulk-base-weight') <> nil, StrToIntDef(InputEl('bulk-base-weight').value, 50), 50),
    True, LItemName);
end;

procedure TStudioLearnWorkbench.StartBulkStyleLearn;
var
  LStyleName, LBulkBaseId, LAutoName: String;
  LBulkBaseW: Integer;
  LIsBatch, LAutoSave: Boolean;
  LItems: array of TQueueEntry;
  I: Integer;
begin
  if Length(FBulkBasket) = 0 then
  begin
    ShowToast('Choose at least one full song or clip on the left first.', True);
    Exit;
  end;
  LStyleName := '';
  if InputEl('bulk-style-name') <> nil then LStyleName := Trim(InputEl('bulk-style-name').value);
  LBulkBaseId := '';
  if SelectEl('bulk-base-style') <> nil then LBulkBaseId := Trim(SelectEl('bulk-base-style').value);
  LBulkBaseW := 50;
  if InputEl('bulk-base-weight') <> nil then LBulkBaseW := StrToIntDef(InputEl('bulk-base-weight').value, 50);
  LIsBatch := (InputEl('bulk-mode-batch') <> nil) and InputEl('bulk-mode-batch').checked;
  LAutoSave := (InputEl('bulk-auto-save-style') <> nil) and InputEl('bulk-auto-save-style').checked;

  SetLength(LItems, Length(FBulkBasket));
  for I := 0 to High(FBulkBasket) do
  begin
    LItems[I] := FBulkBasket[I];
    if LStyleName <> '' then
      LItems[I].Categories := LStyleName;
  end;

  if LIsBatch and (Length(LItems) > 1) then
  begin
    FBatchLearnQueue := LItems;
    FBatchLearnTotal := Length(LItems);
    FBatchLearnDone := 0;
    ShowToast('Starting batch learning of ' + IntToStr(FBatchLearnTotal) + ' styles…');
    RunNextBatchLearnItem;
  end
  else
  begin
    FBatchLearnQueue := nil;
    FBatchLearnTotal := 0;
    FBatchLearnDone := 0;
    LAutoName := '';
    if LAutoSave then
    begin
      if LStyleName <> '' then
        LAutoName := LStyleName
      else
        LAutoName := SuggestAutoSaveStyleName(LItems);
    end;
    DispatchPlaylistLearn(LItems, LStyleName, LBulkBaseId, LBulkBaseW, True, LAutoName);
  end;
end;

{ ===== NON-DESTRUCTIVE FINAL WAV MASTERING & LOUDNESS-MATCHED A/B ===== }

function FormatSignedDb(const AVal: Double): String;
begin
  if AVal >= 0.05 then
    Result := '+' + FormatFloat('0.0', AVal) + ' dB'
  else if AVal <= -0.05 then
    Result := FormatFloat('0.0', AVal) + ' dB'
  else
    Result := '0.0 dB';
end;

function FormatLufsVal(const AVal: Double): String;
begin
  Result := FormatFloat('0.0', AVal) + ' LUFS';
end;

function FormatDbTpVal(const AVal: Double): String;
begin
  Result := FormatFloat('0.0', AVal) + ' dBTP';
end;

function TStudioLearnWorkbench.FindMasterTake(const AMasterId: String): TJSObject;
var
  LArr: TJSArray;
  I: Integer;
  LObj: TJSObject;
begin
  Result := nil;
  if (AMasterId = '') or (FTrackMasters = nil) or not isArray(FTrackMasters['masters']) then Exit;
  LArr := TJSArray(FTrackMasters['masters']);
  for I := 0 to LArr.length - 1 do
  begin
    LObj := TJSObject(LArr[I]);
    if JStr(LObj, 'master_id', '') = AMasterId then
      Exit(LObj);
  end;
end;

procedure TStudioLearnWorkbench.LoadTrackMastersAsync(const AJobId: String);
var
  LResp: TJSResponse;
  LData: TJSObject;
  LArr: TJSArray;
  LDefId: String;
begin
  if (not FOnline) or (AJobId = '') then Exit;
  try
    LResp := await(TJSResponse, ApiFetch('/api/studio/masters?job=' + encodeURIComponent(AJobId), 'GET', ''));
    if not LResp.ok then Exit;
    LData := TJSObject(await(JSValue, LResp.json));
    if FResultJobId <> AJobId then Exit;
    FTrackMasters := LData;
    FTrackMastersJobId := AJobId;
    if isArray(LData['presets']) then
      FMasterPresets := TJSArray(LData['presets']);
    LDefId := JStr(LData, 'default_master_id', '');
    if (FSelectedMasterId = '') or (FindMasterTake(FSelectedMasterId) = nil) then
    begin
      if (LDefId <> '') and (FindMasterTake(LDefId) <> nil) then
        FSelectedMasterId := LDefId
      else if isArray(LData['masters']) and (TJSArray(LData['masters']).length > 0) then
      begin
        LArr := TJSArray(LData['masters']);
        FSelectedMasterId := JStr(TJSObject(LArr[LArr.length - 1]), 'master_id', '');
      end
      else
        FSelectedMasterId := '';
    end;
    if (FActiveMasterId <> '') and (FindMasterTake(FActiveMasterId) = nil) then
      FActiveMasterId := '';
    if SelectEl('master-preset-select') <> nil then
      SyncMasterPresetSliders(SelectEl('master-preset-select').value);
    SyncMasterLoudnessGain;
    RenderMasterPanel;
  except
  end;
end;

procedure TStudioLearnWorkbench.SyncMasterSliderLabels;
  procedure SetTxt(const AId, AVal: String);
  begin
    if El(AId) <> nil then El(AId).textContent := AVal;
  end;
var
  LMono, LHpf: Integer;
begin
  if InputEl('master-target-lufs') <> nil then
    SetTxt('master-val-lufs', FormatFloat('0.0', StrToFloatDef(InputEl('master-target-lufs').value, -13.5)) + ' LUFS');
  if InputEl('master-ceiling') <> nil then
    SetTxt('master-val-ceil', FormatFloat('0.0', StrToFloatDef(InputEl('master-ceiling').value, -1.0)) + ' dBTP');
  if InputEl('master-low') <> nil then
    SetTxt('master-val-low', FormatSignedDb(StrToFloatDef(InputEl('master-low').value, 0.0)));
  if InputEl('master-lowmid') <> nil then
    SetTxt('master-val-lowmid', FormatSignedDb(StrToFloatDef(InputEl('master-lowmid').value, 0.0)));
  if InputEl('master-pres') <> nil then
    SetTxt('master-val-pres', FormatSignedDb(StrToFloatDef(InputEl('master-pres').value, 0.0)));
  if InputEl('master-air') <> nil then
    SetTxt('master-val-air', FormatSignedDb(StrToFloatDef(InputEl('master-air').value, 0.0)));
  if InputEl('master-glue') <> nil then
    SetTxt('master-val-glue', IntToStr(Round(StrToFloatDef(InputEl('master-glue').value, 35))) + '%');
  if InputEl('master-warmth') <> nil then
    SetTxt('master-val-warmth', IntToStr(Round(StrToFloatDef(InputEl('master-warmth').value, 10))) + '%');
  if InputEl('master-width') <> nil then
    SetTxt('master-val-width', IntToStr(Round(StrToFloatDef(InputEl('master-width').value, 103))) + '%');
  if InputEl('master-mono-hz') <> nil then
  begin
    LMono := Round(StrToFloatDef(InputEl('master-mono-hz').value, 125));
    SetTxt('master-val-mono', IfThen(LMono > 0, IntToStr(LMono) + ' Hz', 'Off'));
  end;
  if InputEl('master-hpf') <> nil then
  begin
    LHpf := Round(StrToFloatDef(InputEl('master-hpf').value, 24));
    SetTxt('master-val-hpf', IfThen(LHpf > 0, IntToStr(LHpf) + ' Hz', 'Off'));
  end;
end;

procedure TStudioLearnWorkbench.SyncMasterPresetSliders(const APresetKey: String);
var
  I: Integer;
  LP, LDef: TJSObject;
  LDesc: String;
begin
  LDef := nil;
  LDesc := 'Custom mastering target with your manual fine-tune overrides.';
  if FMasterPresets <> nil then
  begin
    for I := 0 to FMasterPresets.length - 1 do
    begin
      LP := TJSObject(FMasterPresets[I]);
      if JStr(LP, 'id', '') = APresetKey then
      begin
        LDesc := JStr(LP, 'description', LDesc);
        if isObject(LP['defaults']) then
          LDef := TJSObject(LP['defaults']);
        Break;
      end;
    end;
  end;
  if El('master-preset-desc') <> nil then
    El('master-preset-desc').textContent := LDesc;
  if LDef <> nil then
  begin
    if InputEl('master-target-lufs') <> nil then InputEl('master-target-lufs').value := FloatToStr(JNum(LDef, 'target_lufs', -13.5));
    if InputEl('master-ceiling') <> nil then InputEl('master-ceiling').value := FloatToStr(JNum(LDef, 'ceiling_dbtp', -1.0));
    if InputEl('master-hpf') <> nil then InputEl('master-hpf').value := IntToStr(Round(JNum(LDef, 'high_pass_hz', 24)));
    if InputEl('master-low') <> nil then InputEl('master-low').value := FloatToStr(JNum(LDef, 'low_shelf_db', 0.0));
    if InputEl('master-lowmid') <> nil then InputEl('master-lowmid').value := FloatToStr(JNum(LDef, 'low_mid_db', 0.0));
    if InputEl('master-pres') <> nil then InputEl('master-pres').value := FloatToStr(JNum(LDef, 'presence_db', 0.0));
    if InputEl('master-air') <> nil then InputEl('master-air').value := FloatToStr(JNum(LDef, 'high_air_db', 0.0));
    if InputEl('master-glue') <> nil then InputEl('master-glue').value := IntToStr(Round(JNum(LDef, 'glue_amount', 0.35) * 100.0));
    if InputEl('master-warmth') <> nil then InputEl('master-warmth').value := IntToStr(Round(JNum(LDef, 'warmth', 0.10) * 100.0));
    if InputEl('master-width') <> nil then InputEl('master-width').value := IntToStr(Round(JNum(LDef, 'stereo_width', 1.03) * 100.0));
    if InputEl('master-mono-hz') <> nil then InputEl('master-mono-hz').value := IntToStr(Round(JNum(LDef, 'mono_below_hz', 125)));
    if InputEl('master-dither') <> nil then InputEl('master-dither').checked := JBool(LDef, 'dither', True);
    FMasterCustomDirty := False;
  end;
  SyncMasterSliderLabels;
end;

procedure TStudioLearnWorkbench.SyncMasterLoudnessGain;
var
  LAudio: TJSHTMLAudioElement;
  LTake, LMet: TJSObject;
  LInLufs, LOutLufs, LDeltaDb, LGain: Double;
  LNote: TJSElement;
  LCtx: TUploadAudioContext;
  LSrc: TMasterAudioNode;
  LGNode: TMasterGainNode;
begin
  LNote := El('master-match-note');
  LGain := 1.0;

  if FMasterMatchLoudness and (FResultPart = 6) and (FActiveCompare = 'after') then
  begin
    LTake := FindMasterTake(IfThen(FActiveMasterId <> '', FActiveMasterId, FSelectedMasterId));
    if (LTake <> nil) and isObject(LTake['metrics']) then
    begin
      LMet := TJSObject(LTake['metrics']);
      LInLufs := JNum(LMet, 'input_lufs', -14.0);
      LOutLufs := JNum(LMet, 'output_lufs', -14.0);
      LDeltaDb := LOutLufs - LInLufs;
      if (FActiveMasterId <> '') and (LDeltaDb > 0.1) then
      begin
        LGain := Power(10.0, -LDeltaDb / 20.0);
        if LNote <> nil then
        begin
          LNote.textContent := 'Fair A/B: trimming Master -' + FormatFloat('0.0', LDeltaDb) + ' dB';
          LNote.removeAttribute('hidden');
        end;
      end
      else if (FActiveMasterId = '') and (LDeltaDb < -0.1) then
      begin
        LGain := Power(10.0, LDeltaDb / 20.0);
        if LNote <> nil then
        begin
          LNote.textContent := 'Fair A/B: trimming Original -' + FormatFloat('0.0', Abs(LDeltaDb)) + ' dB';
          LNote.removeAttribute('hidden');
        end;
      end
      else if LNote <> nil then
      begin
        LNote.textContent := 'Fair A/B: matched (0.0 dB trim)';
        LNote.removeAttribute('hidden');
      end;
    end
    else if LNote <> nil then
      LNote.setAttribute('hidden', 'hidden');

    { Lazily bind WebAudio GainNode only when Match A/B Volume is turned ON }
    if (FMasterGainNode = nil) and (LGain < 0.999) then
    begin
      LAudio := AudioEl('learn-result-audio');
      if LAudio <> nil then
      begin
        try
          LCtx := TUploadAudioContext.new;
          LSrc := LCtx.createMediaElementSource(LAudio);
          LGNode := LCtx.createGain;
          LSrc.connect(LGNode);
          LGNode.connect(LCtx.destination);
          FMasterAudioCtx := JSValue(LCtx);
          FMasterMediaSrc := JSValue(LSrc);
          FMasterGainNode := JSValue(LGNode);
        except
          FMasterAudioCtx := nil;
          FMasterGainNode := nil;
        end;
      end;
    end;
  end
  else if LNote <> nil then
    LNote.setAttribute('hidden', 'hidden');

  if FMasterGainNode <> nil then
  begin
    try
      TMasterGainNode(FMasterGainNode).gain.value := LGain;
      if (FMasterAudioCtx <> nil) and (TUploadAudioContext(FMasterAudioCtx).state = 'suspended') then
        TUploadAudioContext(FMasterAudioCtx).resume;
    except
    end;
  end;
end;

procedure TStudioLearnWorkbench.PlayMasterVersion(const AMasterId: String;
  const AAutoPlay: Boolean);
begin
  if FResultJobId = '' then Exit;
  FActiveMasterId := AMasterId;
  if AMasterId <> '' then
    FSelectedMasterId := AMasterId;
  PlayResultPart(6, AAutoPlay);
end;

procedure TStudioLearnWorkbench.StartTrackMasterAsync;
var
  LBody, LData, LNewMaster: TJSObject;
  LResp: TJSResponse;
  LPreset, LStatus, LErr, LNewId: String;
  LBtn: TJSHTMLButtonElement;
  LProg: TJSElement;
begin
  if (not FOnline) or (FResultJobId = '') then
  begin
    ShowToast('Select a completed track on Stage first.', True);
    Exit;
  end;
  LPreset := 'auto';
  if SelectEl('master-preset-select') <> nil then
    LPreset := SelectEl('master-preset-select').value;

  LBody := TJSObject.new;
  LBody['job_id'] := FResultJobId;
  LBody['preset'] := LPreset;
  if (InputEl('master-label-input') <> nil) and (Trim(InputEl('master-label-input').value) <> '') then
    LBody['label'] := Trim(InputEl('master-label-input').value);
  if InputEl('master-dither') <> nil then
    LBody['dither'] := InputEl('master-dither').checked;

  if (LPreset = 'custom') or FMasterCustomDirty then
  begin
    LBody['use_custom'] := True;
    if InputEl('master-target-lufs') <> nil then LBody['target_lufs'] := StrToFloatDef(InputEl('master-target-lufs').value, -13.5);
    if InputEl('master-ceiling') <> nil then LBody['ceiling_dbtp'] := StrToFloatDef(InputEl('master-ceiling').value, -1.0);
    if InputEl('master-hpf') <> nil then LBody['high_pass_hz'] := StrToFloatDef(InputEl('master-hpf').value, 24.0);
    if InputEl('master-low') <> nil then LBody['low_shelf_db'] := StrToFloatDef(InputEl('master-low').value, 0.0);
    if InputEl('master-lowmid') <> nil then LBody['low_mid_db'] := StrToFloatDef(InputEl('master-lowmid').value, 0.0);
    if InputEl('master-pres') <> nil then LBody['presence_db'] := StrToFloatDef(InputEl('master-pres').value, 0.0);
    if InputEl('master-air') <> nil then LBody['high_air_db'] := StrToFloatDef(InputEl('master-air').value, 0.0);
    if InputEl('master-glue') <> nil then LBody['glue_amount'] := StrToFloatDef(InputEl('master-glue').value, 35.0) / 100.0;
    if InputEl('master-warmth') <> nil then LBody['warmth'] := StrToFloatDef(InputEl('master-warmth').value, 10.0) / 100.0;
    if InputEl('master-width') <> nil then LBody['stereo_width'] := StrToFloatDef(InputEl('master-width').value, 103.0) / 100.0;
    if InputEl('master-mono-hz') <> nil then LBody['mono_below_hz'] := StrToFloatDef(InputEl('master-mono-hz').value, 125.0);
  end;

  LBtn := TJSHTMLButtonElement(El('btn-master-run'));
  if LBtn <> nil then LBtn.disabled := True;
  LProg := El('master-progress-wrap');
  if LProg <> nil then LProg.removeAttribute('hidden');
  if El('master-progress-text') <> nil then
    El('master-progress-text').textContent := 'Pass 1/2: Measuring LUFS & 4-band spectrum…';
  if El('master-progress-pct') <> nil then El('master-progress-pct').textContent := '5%';
  if El('master-progress-fill') <> nil then
    TJSHTMLElement(El('master-progress-fill')).style.setProperty('width', '5%');

  try
    LResp := await(TJSResponse, ApiFetch('/api/studio/master', 'POST', TJSJSON.stringify(LBody)));
    if not LResp.ok then
    begin
      LErr := Trim(String(await(JSValue, LResp.text)));
      ShowToast('Mastering failed: ' + IfThen(LErr <> '', LErr, 'HTTP ' + IntToStr(LResp.status)), True);
      if LProg <> nil then LProg.setAttribute('hidden', 'hidden');
      if LBtn <> nil then LBtn.disabled := False;
      Exit;
    end;
    LData := TJSObject(await(JSValue, LResp.json));
    LStatus := JStr(LData, 'status', '');
    if LStatus = 'completed' then
    begin
      if LProg <> nil then LProg.setAttribute('hidden', 'hidden');
      if LBtn <> nil then LBtn.disabled := False;
      if InputEl('master-label-input') <> nil then InputEl('master-label-input').value := '';
      if isObject(LData['manifest']) then
      begin
        if (FTrackMasters <> nil) and (not isBoolean(TJSObject(LData['manifest'])['has_source_profile'])) then
          TJSObject(LData['manifest'])['has_source_profile'] := JBool(FTrackMasters, 'has_source_profile', False);
        FTrackMasters := TJSObject(LData['manifest']);
        FTrackMastersJobId := FResultJobId;
      end;
      LNewId := JStr(LData, 'master_id', '');
      if (LNewId = '') and isObject(LData['master']) then
      begin
        LNewMaster := TJSObject(LData['master']);
        LNewId := JStr(LNewMaster, 'master_id', '');
      end;
      if LNewId <> '' then
      begin
        FSelectedMasterId := LNewId;
        { Audition the new master immediately in the Master tool while keeping
          Original Mix as Stage default until the operator promotes it! }
        PlayMasterVersion(LNewId, True);
      end
      else
        RenderMasterPanel;
      ShowToast('Mastered WAV created (Original Mix preserved untouched).');
      LoadJobsMetaAsync;
    end
    else if LStatus = 'running' then
    begin
      FMasterTaskId := JStr(LData, 'task_id', '');
      if FMasterPollTimer <> 0 then window.clearTimeout(FMasterPollTimer);
      FMasterPollTimer := window.setTimeout(procedure begin PollMasterTaskAsync; end, 400);
    end
    else
    begin
      ShowToast('Mastering failed: ' + JStr(LData, 'error_message', 'Unknown error'), True);
      if LProg <> nil then LProg.setAttribute('hidden', 'hidden');
      if LBtn <> nil then LBtn.disabled := False;
    end;
  except
    on E: Exception do
    begin
      ShowToast('Mastering error: ' + E.Message, True);
      if LProg <> nil then LProg.setAttribute('hidden', 'hidden');
      if LBtn <> nil then LBtn.disabled := False;
    end;
  end;
end;

procedure TStudioLearnWorkbench.PollMasterTaskAsync;
var
  LResp: TJSResponse;
  LData: TJSObject;
  LStatus, LStage, LStageTxt, LNewId: String;
  LPct: Integer;
  LBtn: TJSHTMLButtonElement;
  LProg: TJSElement;
begin
  FMasterPollTimer := 0;
  if (not FOnline) or (FMasterTaskId = '') then Exit;
  LBtn := TJSHTMLButtonElement(El('btn-master-run'));
  LProg := El('master-progress-wrap');
  try
    LResp := await(TJSResponse, ApiFetch('/api/studio/master-status?task=' + encodeURIComponent(FMasterTaskId), 'GET', ''));
    if not LResp.ok then
    begin
      FMasterTaskId := '';
      if LProg <> nil then LProg.setAttribute('hidden', 'hidden');
      if LBtn <> nil then LBtn.disabled := False;
      Exit;
    end;
    LData := TJSObject(await(JSValue, LResp.json));
    LStatus := JStr(LData, 'status', '');
    LStage := JStr(LData, 'stage', '');
    LPct := Max(0, Min(100, Trunc(JNum(LData, 'progress_pct', 0))));
    if LStage = 'master_analyze' then LStageTxt := 'Pass 1/2: Measuring LUFS & 4-band spectrum…'
    else if LStage = 'master_render' then LStageTxt := 'Pass 2/2: Mastering EQ, glue & 4× true-peak limiting…'
    else if LStage = 'publish' then LStageTxt := 'Verifying SHA-256 & saving mastered WAV…'
    else LStageTxt := 'Mastering track…';

    if El('master-progress-text') <> nil then El('master-progress-text').textContent := LStageTxt;
    if El('master-progress-pct') <> nil then El('master-progress-pct').textContent := IntToStr(LPct) + '%';
    if El('master-progress-fill') <> nil then
      TJSHTMLElement(El('master-progress-fill')).style.setProperty('width', IntToStr(LPct) + '%');

    if LStatus = 'running' then
    begin
      FMasterPollTimer := window.setTimeout(procedure begin PollMasterTaskAsync; end, 450);
      Exit;
    end;

    FMasterTaskId := '';
    if LProg <> nil then LProg.setAttribute('hidden', 'hidden');
    if LBtn <> nil then LBtn.disabled := False;

    if LStatus = 'completed' then
    begin
      if InputEl('master-label-input') <> nil then InputEl('master-label-input').value := '';
      if (JStr(LData, 'job_id', '') = FResultJobId) and isObject(LData['manifest']) then
      begin
        if (FTrackMasters <> nil) and (not isBoolean(TJSObject(LData['manifest'])['has_source_profile'])) then
          TJSObject(LData['manifest'])['has_source_profile'] := JBool(FTrackMasters, 'has_source_profile', False);
        FTrackMasters := TJSObject(LData['manifest']);
        FTrackMastersJobId := FResultJobId;
        LNewId := JStr(LData, 'master_id', '');
        if LNewId <> '' then
        begin
          FSelectedMasterId := LNewId;
          PlayMasterVersion(LNewId, True);
        end
        else
          RenderMasterPanel;
      end;
      ShowToast('Mastered WAV created (Original Mix preserved untouched).');
      LoadJobsMetaAsync;
    end
    else
      ShowToast('Mastering failed: ' + JStr(LData, 'error_message', 'Unknown error'), True);
  except
    FMasterTaskId := '';
    if LProg <> nil then LProg.setAttribute('hidden', 'hidden');
    if LBtn <> nil then LBtn.disabled := False;
  end;
end;

procedure TStudioLearnWorkbench.SetDefaultMasterApi(const AMasterId: String);
var
  LBody, LData: TJSObject;
  LResp: TJSResponse;
  LErr: String;
begin
  if (not FOnline) or (FResultJobId = '') then Exit;
  LBody := TJSObject.new;
  LBody['job_id'] := FResultJobId;
  LBody['master_id'] := AMasterId;
  try
    LResp := await(TJSResponse, ApiFetch('/api/studio/master-default', 'POST', TJSJSON.stringify(LBody)));
    if not LResp.ok then
    begin
      LErr := Trim(String(await(JSValue, LResp.text)));
      ShowToast('Update default failed: ' + IfThen(LErr <> '', LErr, 'HTTP ' + IntToStr(LResp.status)), True);
      Exit;
    end;
    LData := TJSObject(await(JSValue, LResp.json));
    if (FTrackMasters <> nil) and (not isBoolean(LData['has_source_profile'])) then
      LData['has_source_profile'] := JBool(FTrackMasters, 'has_source_profile', False);
    FTrackMasters := LData;
    FTrackMastersJobId := FResultJobId;
    RenderMasterPanel;
    LoadJobsMetaAsync;
    if AMasterId = '' then
      ShowToast('Original Mix is now the default Stage playback version.')
    else
      ShowToast('Promoted mastered take as this track''s default Stage version.');
  except
    on E: Exception do ShowToast('Set default error: ' + E.Message, True);
  end;
end;

procedure TStudioLearnWorkbench.DeleteMasterApi(const AMasterId: String);
var
  LBody, LData: TJSObject;
  LResp: TJSResponse;
  LErr: String;
begin
  if (not FOnline) or (FResultJobId = '') or (AMasterId = '') then Exit;
  LBody := TJSObject.new;
  LBody['job_id'] := FResultJobId;
  LBody['master_id'] := AMasterId;
  try
    LResp := await(TJSResponse, ApiFetch('/api/studio/master-delete', 'POST', TJSJSON.stringify(LBody)));
    if not LResp.ok then
    begin
      LErr := Trim(String(await(JSValue, LResp.text)));
      ShowToast('Delete master failed: ' + IfThen(LErr <> '', LErr, 'HTTP ' + IntToStr(LResp.status)), True);
      Exit;
    end;
    LData := TJSObject(await(JSValue, LResp.json));
    if (FTrackMasters <> nil) and (not isBoolean(LData['has_source_profile'])) then
      LData['has_source_profile'] := JBool(FTrackMasters, 'has_source_profile', False);
    FTrackMasters := LData;
    FTrackMastersJobId := FResultJobId;
    if FActiveMasterId = AMasterId then
      PlayMasterVersion('', False);
    if FSelectedMasterId = AMasterId then
      FSelectedMasterId := '';
    if (FSelectedMasterId = '') and isArray(FTrackMasters['masters']) and
       (TJSArray(FTrackMasters['masters']).length > 0) then
      FSelectedMasterId := JStr(TJSObject(TJSArray(FTrackMasters['masters'])[TJSArray(FTrackMasters['masters']).length - 1]), 'master_id', '');
    RenderMasterPanel;
    LoadJobsMetaAsync;
    ShowToast('Deleted mastered take (Original Mix untouched).');
  except
    on E: Exception do ShowToast('Delete master error: ' + E.Message, True);
  end;
end;

procedure TStudioLearnWorkbench.RenderMasterPanel;
var
  LArr: TJSArray;
  LTake, LMet, LSet, LOrigMet, LActiveTake: TJSObject;
  LHost, LMeters, LBadge, LStemsGrp, LRow, LInfo, LActs: TJSElement;
  LBtn: TJSHTMLButtonElement;
  LDl: TJSHTMLAnchorElement;
  LCount, I: Integer;
  LDefId, LMId, LLabel, LOrigin, LMetaTxt, LUrl, LOrigUrl, LActiveLabel: String;
  LHasSource, LIsMasterPlaying: Boolean;
  procedure BindTakeListen(const AEl: TJSElement; const AId: String);
  begin
    Listen(AEl, 'click', procedure(AE: TJSEvent) begin PlayMasterVersion(AId, True); end);
  end;
  procedure BindTakeDefault(const AEl: TJSElement; const AId: String);
  begin
    Listen(AEl, 'click', procedure(AE: TJSEvent) begin SetDefaultMasterApi(AId); end);
  end;
  procedure BindTakeDelete(const AEl: TJSElement; const AId, AName: String);
  begin
    Listen(AEl, 'click', procedure(AE: TJSEvent)
    begin
      ShowConfirmModal(
        'Delete Mastered Take?',
        'Delete mastered take "' + AName + '"? Your Original Mix WAV and other takes stay untouched.',
        'Delete Take',
        procedure begin DeleteMasterApi(AId); end);
    end);
  end;
begin
  LArr := nil;
  LDefId := '';
  LHasSource := False;
  if (FTrackMasters <> nil) and (FTrackMastersJobId = FResultJobId) then
  begin
    if isArray(FTrackMasters['masters']) then
      LArr := TJSArray(FTrackMasters['masters']);
    LDefId := JStr(FTrackMasters, 'default_master_id', '');
    LHasSource := JBool(FTrackMasters, 'has_source_profile', False);
  end;
  if LArr <> nil then LCount := LArr.length else LCount := 0;

  if (FSelectedMasterId = '') and (LCount > 0) then
  begin
    if (LDefId <> '') and (FindMasterTake(LDefId) <> nil) then
      FSelectedMasterId := LDefId
    else
      FSelectedMasterId := JStr(TJSObject(LArr[LCount - 1]), 'master_id', '');
  end;

  LActiveTake := FindMasterTake(IfThen(FActiveMasterId <> '', FActiveMasterId, FSelectedMasterId));
  if LActiveTake <> nil then LActiveLabel := JStr(LActiveTake, 'label', 'Mastered')
  else LActiveLabel := 'Mastered';
  LIsMasterPlaying := (FResultPart = 6) and (FActiveCompare = 'after') and (FActiveMasterId <> '');

  { Tab badge & Stems Mix Version strip }
  LBadge := El('tool-master-badge');
  if LBadge <> nil then
  begin
    LBadge.textContent := IntToStr(LCount);
    if LCount > 0 then LBadge.removeAttribute('hidden')
    else LBadge.setAttribute('hidden', 'hidden');
  end;
  LStemsGrp := El('stems-master-version-group');
  if LStemsGrp <> nil then
  begin
    if LCount > 0 then LStemsGrp.removeAttribute('hidden')
    else LStemsGrp.setAttribute('hidden', 'hidden');
  end;
  if El('btn-stems-ver-orig') <> nil then
  begin
    if not LIsMasterPlaying then El('btn-stems-ver-orig').classList.add('active')
    else El('btn-stems-ver-orig').classList.remove('active');
  end;
  if El('btn-stems-ver-master') <> nil then
  begin
    El('btn-stems-ver-master').textContent := IfThen(Length(LActiveLabel) > 20, Copy(LActiveLabel, 1, 19) + '…', LActiveLabel);
    if LIsMasterPlaying then El('btn-stems-ver-master').classList.add('active')
    else El('btn-stems-ver-master').classList.remove('active');
  end;

  { Top A/B Bar inside Master panel }
  if El('btn-master-ab-orig') <> nil then
  begin
    if not LIsMasterPlaying then El('btn-master-ab-orig').classList.add('active')
    else El('btn-master-ab-orig').classList.remove('active');
  end;
  if El('btn-master-ab-master') <> nil then
  begin
    TJSHTMLButtonElement(El('btn-master-ab-master')).disabled := (LCount = 0);
    El('btn-master-ab-master').textContent := IfThen(LCount > 0, LActiveLabel, 'Mastered (none yet)');
    if LIsMasterPlaying then El('btn-master-ab-master').classList.add('active')
    else El('btn-master-ab-master').classList.remove('active');
  end;
  if El('master-source-badge') <> nil then
  begin
    if LHasSource then
    begin
      El('master-source-badge').textContent := 'Source Profile Linked';
      El('master-source-badge').className := 'badge learner-badge is-corpus';
    end
    else
    begin
      El('master-source-badge').textContent := 'Self-Balanced Auto';
      El('master-source-badge').className := 'badge';
    end;
  end;
  if El('master-takes-count') <> nil then
  begin
    if LCount = 0 then El('master-takes-count').textContent := 'Original only'
    else El('master-takes-count').textContent := 'Original + ' + IntToStr(LCount) + IfThen(LCount = 1, ' master', ' masters');
  end;

  { Download button points to whichever version is currently active }
  LOrigUrl := '/api/studio/instrumental-audio?job=' + encodeURIComponent(FResultJobId) + '&part=6&download=1';
  if El('btn-master-download') <> nil then
  begin
    LDl := TJSHTMLAnchorElement(El('btn-master-download'));
    if LIsMasterPlaying then
    begin
      LDl.href := LOrigUrl + '&master=' + encodeURIComponent(FActiveMasterId);
      if El('master-download-label') <> nil then El('master-download-label').textContent := 'Download Mastered WAV';
    end
    else
    begin
      LDl.href := LOrigUrl;
      if El('master-download-label') <> nil then El('master-download-label').textContent := 'Download Original WAV';
    end;
  end;

  { Before / After Metering Grid }
  LMeters := El('master-meters-grid');
  if LMeters <> nil then
  begin
    if (LActiveTake <> nil) and isObject(LActiveTake['metrics']) then
    begin
      LMet := TJSObject(LActiveTake['metrics']);
      LMeters.removeAttribute('hidden');
      LMeters.innerHTML :=
        '<div class="master-meter-box"><span class="master-meter-k">Integrated</span>' +
        '<span class="master-meter-v">' + FormatLufsVal(JNum(LMet, 'output_lufs', -14)) + '</span>' +
        '<span class="master-meter-sub">Orig ' + FormatLufsVal(JNum(LMet, 'input_lufs', -14)) + '</span></div>' +
        '<div class="master-meter-box"><span class="master-meter-k">True Peak</span>' +
        '<span class="master-meter-v">' + FormatDbTpVal(JNum(LMet, 'output_true_peak_dbtp', -1)) + '</span>' +
        '<span class="master-meter-sub">Orig ' + FormatDbTpVal(JNum(LMet, 'input_true_peak_dbtp', -1)) + '</span></div>' +
        '<div class="master-meter-box"><span class="master-meter-k">Dynamics (LRA)</span>' +
        '<span class="master-meter-v">' + FormatFloat('0.0', JNum(LMet, 'output_lra_lu', 0)) + ' LU</span>' +
        '<span class="master-meter-sub">Orig ' + FormatFloat('0.0', JNum(LMet, 'input_lra_lu', 0)) + ' LU</span></div>' +
        '<div class="master-meter-box"><span class="master-meter-k">Limiter / Gain</span>' +
        '<span class="master-meter-v">-' + FormatFloat('0.0', JNum(LMet, 'max_limiter_gr_db', 0)) + ' dB GR</span>' +
        '<span class="master-meter-sub">Trim ' + FormatSignedDb(JNum(LMet, 'gain_applied_db', 0)) + '</span></div>';
    end
    else
    begin
      LMeters.innerHTML := '';
      LMeters.setAttribute('hidden', 'hidden');
    end;
  end;

  { Saved Versions List: Original Mix always pinned at top + every saved master take }
  LHost := El('master-takes-list');
  if LHost = nil then Exit;
  LHost.innerHTML := '';
  if FResultJobId = '' then
  begin
    LHost.innerHTML := '<p class="muted">Select a completed track on Stage first.</p>';
    Exit;
  end;

  { 1. Pinned Original Mix row (immutable) }
  LRow := document.createElement('div');
  LRow.className := 'master-take-row' + IfThen(not LIsMasterPlaying, ' is-active', '');
  LInfo := document.createElement('div');
  LInfo.className := 'master-take-info';
  LMetaTxt := 'Immutable Pass 1 mix WAV · always preserved';
  if (FTrackMasters <> nil) and isObject(FTrackMasters['original_metrics']) then
  begin
    LOrigMet := TJSObject(FTrackMasters['original_metrics']);
    LMetaTxt := FormatLufsVal(JNum(LOrigMet, 'integrated_lufs', -14)) + ' · ' +
      FormatDbTpVal(JNum(LOrigMet, 'true_peak_dbtp', -1)) + ' · Crest ' +
      FormatFloat('0.0', JNum(LOrigMet, 'crest_db', 0)) + ' dB';
  end;
  LInfo.innerHTML :=
    '<div class="master-take-title"><span>Original Mix (Unmastered)</span>' +
    IfThen(LDefId = '', '<span class="master-default-pill">Track Default</span>', '') +
    '</div><div class="master-take-meta">' + EscapeHtml(LMetaTxt) + '</div>';
  LRow.appendChild(LInfo);

  LActs := document.createElement('div');
  LActs.className := 'master-take-actions';
  LBtn := TJSHTMLButtonElement(document.createElement('button'));
  LBtn.setAttribute('type', 'button');
  LBtn.className := 'btn btn-sm' + IfThen(not LIsMasterPlaying, ' btn-accent', '');
  LBtn.innerHTML := SvgIcon('play') + IfThen(not LIsMasterPlaying, ' Playing', ' Listen');
  BindTakeListen(LBtn, '');
  LActs.appendChild(LBtn);
  if LDefId <> '' then
  begin
    LBtn := TJSHTMLButtonElement(document.createElement('button'));
    LBtn.setAttribute('type', 'button');
    LBtn.className := 'btn btn-sm';
    LBtn.textContent := 'Set Default';
    BindTakeDefault(LBtn, '');
    LActs.appendChild(LBtn);
  end;
  LDl := TJSHTMLAnchorElement(document.createElement('a'));
  LDl.className := 'btn btn-sm';
  LDl.href := LOrigUrl;
  LDl.setAttribute('download', '');
  LDl.setAttribute('title', 'Download Original Mix WAV');
  LDl.innerHTML := SvgIcon('download');
  LActs.appendChild(LDl);
  LRow.appendChild(LActs);
  LHost.appendChild(LRow);

  { 2. Saved Mastered Takes (newest first) }
  for I := LCount - 1 downto 0 do
  begin
    LTake := TJSObject(LArr[I]);
    LMId := JStr(LTake, 'master_id', '');
    LLabel := JStr(LTake, 'label', 'Mastered');
    LOrigin := JStr(LTake, 'origin', 'preset');
    LMet := nil;
    if isObject(LTake['metrics']) then LMet := TJSObject(LTake['metrics']);
    LSet := nil;
    if isObject(LTake['settings']) then LSet := TJSObject(LTake['settings']);

    LMetaTxt := '';
    if JNum(LTake, 'created_at_ms', 0) > 0 then
      LMetaTxt := FormatStyleDateTime(JNum(LTake, 'created_at_ms', 0), TJSDate.now) + ' · ';
    if LMet <> nil then
      LMetaTxt := LMetaTxt + FormatLufsVal(JNum(LMet, 'output_lufs', -14)) + ' · ' +
        FormatDbTpVal(JNum(LMet, 'output_true_peak_dbtp', -1));
    if LSet <> nil then
    begin
      if Abs(JNum(LSet, 'low_shelf_db', 0)) >= 0.1 then
        LMetaTxt := LMetaTxt + ' · Low ' + FormatSignedDb(JNum(LSet, 'low_shelf_db', 0));
      if Abs(JNum(LSet, 'high_air_db', 0)) >= 0.1 then
        LMetaTxt := LMetaTxt + ' · Air ' + FormatSignedDb(JNum(LSet, 'high_air_db', 0));
    end;

    LRow := document.createElement('div');
    LRow.className := 'master-take-row' + IfThen(LIsMasterPlaying and (FActiveMasterId = LMId), ' is-active', '');
    LInfo := document.createElement('div');
    LInfo.className := 'master-take-info';
    LInfo.innerHTML :=
      '<div class="master-take-title"><span>' + EscapeHtml(LLabel) + '</span>' +
      '<span class="cat-badge">' + EscapeHtml(LOrigin) + '</span>' +
      IfThen(LDefId = LMId, '<span class="master-default-pill">Track Default</span>', '') +
      '</div><div class="master-take-meta">' + EscapeHtml(LMetaTxt) + '</div>';
    LRow.appendChild(LInfo);

    LActs := document.createElement('div');
    LActs.className := 'master-take-actions';
    LBtn := TJSHTMLButtonElement(document.createElement('button'));
    LBtn.setAttribute('type', 'button');
    LBtn.className := 'btn btn-sm' + IfThen(LIsMasterPlaying and (FActiveMasterId = LMId), ' btn-accent', '');
    LBtn.innerHTML := SvgIcon('play') + IfThen(LIsMasterPlaying and (FActiveMasterId = LMId), ' Playing', ' Listen');
    BindTakeListen(LBtn, LMId);
    LActs.appendChild(LBtn);

    if LDefId <> LMId then
    begin
      LBtn := TJSHTMLButtonElement(document.createElement('button'));
      LBtn.setAttribute('type', 'button');
      LBtn.className := 'btn btn-sm';
      LBtn.textContent := 'Set Default';
      LBtn.setAttribute('title', 'Promote this mastered take as the track''s default playback version on Stage');
      BindTakeDefault(LBtn, LMId);
      LActs.appendChild(LBtn);
    end;

    LUrl := LOrigUrl + '&master=' + encodeURIComponent(LMId);
    LDl := TJSHTMLAnchorElement(document.createElement('a'));
    LDl.className := 'btn btn-sm';
    LDl.href := LUrl;
    LDl.setAttribute('download', '');
    LDl.setAttribute('title', 'Download this mastered WAV');
    LDl.innerHTML := SvgIcon('download');
    LActs.appendChild(LDl);

    LBtn := TJSHTMLButtonElement(document.createElement('button'));
    LBtn.setAttribute('type', 'button');
    LBtn.className := 'btn btn-sm btn-danger';
    LBtn.setAttribute('title', 'Delete this mastered take');
    LBtn.innerHTML := SvgIcon('trash');
    BindTakeDelete(LBtn, LMId, LLabel);
    LActs.appendChild(LBtn);

    LRow.appendChild(LActs);
    LHost.appendChild(LRow);
  end;
end;

procedure TStudioLearnWorkbench.BindUI;
var
  LNodes: TJSNodeList;
  I: Integer;
  LPlayGuard: TLearnEventProc;
  procedure StartHandleDrag(const AMode: String; const AE: TJSEvent);
  var
    LPe: TUploadPointerEvent;
  begin
    if FSlicerEntry = nil then Exit;
    AE.preventDefault;
    AE.stopPropagation;
    HideSlicerContextPopover;
    LPe := TUploadPointerEvent(AE);
    FSlicerDragMode := AMode;
    FSlicerDragPointerId := LPe.pointerId;
    FSlicerDragStartX := LPe.clientX;
    FSlicerDragOrigStart := FSlicerSelStart;
    FSlicerDragOrigEnd := FSlicerSelEnd;
    FSlicerDragMoved := False;
    try
      TUploadPointerTarget(AE.currentTarget).setPointerCapture(LPe.pointerId);
    except
    end;
  end;
  procedure HandleStagePointerMove(const AE: TJSEvent);
  var
    LPe: TUploadPointerEvent;
    LRect: TJSDOMRect;
    LDx, LDFrac, LViewSpan, LFrames, LRate, LMinSpan, LDeltaFrames, LSpan, LNewStart: Double;
  begin
    if (FSlicerDragMode = '') or (FSlicerEntry = nil) then Exit;
    LPe := TUploadPointerEvent(AE);
    if (FSlicerDragPointerId >= 0) and (LPe.pointerId <> FSlicerDragPointerId) then Exit;
    LDx := LPe.clientX - FSlicerDragStartX;
    if Abs(LDx) > 4.0 then FSlicerDragMoved := True;

    LFrames := Max(1.0, JNum(FSlicerEntry, 'frame_count', 48000));
    LRate := Max(1.0, JNum(FSlicerEntry, 'sample_rate', 48000));
    LMinSpan := Min(LFrames, LRate * 0.5);

    if FSlicerDragMode = 'minimap' then
    begin
      LRect := El('slicer-minimap-wrap').getBoundingClientRect;
      if LRect.width <= 0 then Exit;
      LDFrac := Max(0.0, Min(1.0, (LPe.clientX - LRect.left) / LRect.width));
      LViewSpan := Max(LMinSpan, FSlicerViewEnd - FSlicerViewStart);
      if LViewSpan < LFrames * 0.99 then
      begin
        FSlicerViewStart := Max(0.0, Min(LFrames - LViewSpan, LDFrac * LFrames - LViewSpan * 0.5));
        FSlicerViewEnd := Min(LFrames, FSlicerViewStart + LViewSpan);
      end
      else
      begin
        LSpan := Max(LMinSpan, FSlicerSelEnd - FSlicerSelStart);
        FSlicerSelStart := Max(0.0, Min(LFrames - LSpan, LDFrac * LFrames - LSpan * 0.5));
        FSlicerSelEnd := Min(LFrames, FSlicerSelStart + LSpan);
      end;
      UpdateSlicerReadouts;
      Exit;
    end;

    LRect := El('slicer-stage').getBoundingClientRect;
    if LRect.width <= 0 then Exit;
    LViewSpan := Max(1.0, FSlicerViewEnd - FSlicerViewStart);
    LDeltaFrames := (LDx / LRect.width) * LViewSpan;

    if FSlicerDragMode = 'left' then
    begin
      FSlicerSelStart := Max(0.0, Min(FSlicerSelEnd - LMinSpan, FSlicerDragOrigStart + LDeltaFrames));
    end
    else if FSlicerDragMode = 'right' then
    begin
      FSlicerSelEnd := Min(LFrames, Max(FSlicerSelStart + LMinSpan, FSlicerDragOrigEnd + LDeltaFrames));
    end
    else if FSlicerDragMode = 'body' then
    begin
      LSpan := Max(LMinSpan, FSlicerDragOrigEnd - FSlicerDragOrigStart);
      LNewStart := Max(0.0, Min(LFrames - LSpan, FSlicerDragOrigStart + LDeltaFrames));
      FSlicerSelStart := LNewStart;
      FSlicerSelEnd := Min(LFrames, LNewStart + LSpan);
    end;
    UpdateSlicerReadouts;
  end;
  procedure EndHandleDrag(const AE: TJSEvent);
  var
    LWasMode: String;
    LWasMoved: Boolean;
    LPe: TUploadPointerEvent;
    LRect: TJSDOMRect;
    LFrac, LFrame: Double;
  begin
    if FSlicerDragMode = '' then Exit;
    LWasMode := FSlicerDragMode;
    LWasMoved := FSlicerDragMoved;
    FSlicerDragMode := '';
    FSlicerDragPointerId := -1;
    if LWasMode = 'minimap' then
      ScheduleSlicerWaveformReload
    else if (LWasMode = 'body') and (not LWasMoved) and (FSlicerEntry <> nil) then
    begin
      LPe := TUploadPointerEvent(AE);
      LRect := El('slicer-stage').getBoundingClientRect;
      if LRect.width > 0 then
      begin
        LFrac := Max(0.0, Min(1.0, (LPe.clientX - LRect.left) / LRect.width));
        LFrame := FSlicerViewStart + LFrac * (FSlicerViewEnd - FSlicerViewStart);
        ShowSlicerContextPopover(LPe.clientX, LPe.clientY, LFrame, -1);
      end;
    end;
  end;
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

  // Stage quick cross-navigation, Song X-Ray Tool & empty hero actions
  Listen(El('btn-empty-go-samples'), 'click', procedure(AE: TJSEvent) begin GoMainTab('library'); end);
  Listen(El('btn-empty-go-styles'), 'click', procedure(AE: TJSEvent) begin GoMainTab('synth'); SwitchSynthSub('bulk'); end);
  Listen(El('btn-empty-go-sandbox'), 'click', procedure(AE: TJSEvent) begin SwitchStageMode('sandbox'); end);
  Listen(El('btn-stage-to-samples'), 'click', procedure(AE: TJSEvent) begin SetToolsOpen(False); GoMainTab('library'); end);
  Listen(El('btn-stage-to-blend'), 'click', procedure(AE: TJSEvent) begin SetToolsOpen(False); GoMainTab('synth'); SwitchSynthSub('styles'); end);
  Listen(El('btn-stage-to-resolve'), 'click', procedure(AE: TJSEvent) begin OpenSongXRay(FResultJobId); end);
  Listen(El('xray-wfc-card'), 'click', procedure(AE: TJSEvent) begin OpenSongXRay(FResultJobId); end);
  Listen(El('btn-stage-open-inpaint'), 'click', procedure(AE: TJSEvent) begin OpenSongInpaint(FResultJobId); end);
  Listen(El('btn-np-inpaint'), 'click', procedure(AE: TJSEvent) begin OpenSongInpaint(FResultJobId); end);
  Listen(El('btn-tools-open-inpaint'), 'click', procedure(AE: TJSEvent) begin OpenSongInpaint(FResultJobId); end);
  Listen(El('btn-np-xray'), 'click', procedure(AE: TJSEvent) begin OpenSongXRay(FResultJobId); end);
  Listen(El('btn-tools-open-xray'), 'click', procedure(AE: TJSEvent) begin OpenSongXRay(FResultJobId); end);
  Listen(El('btn-xray-back'), 'click', procedure(AE: TJSEvent) begin SwitchStageMode('learned'); end);
  Listen(El('btn-xray-play'), 'click', procedure(AE: TJSEvent)
  var
    LTarget: String;
  begin
    LTarget := ActiveXRayTargetId;
    if (LTarget <> '') and (LTarget <> FResultJobId) then
      ShowJobResult(LTarget, False, True)
    else
      ToggleNowPlayingPlay;
  end);
  Listen(El('btn-xray-stems'), 'click', procedure(AE: TJSEvent)
  var
    LTarget: String;
  begin
    LTarget := ActiveXRayTargetId;
    if (LTarget <> '') and (LTarget <> FResultJobId) then
      ShowJobResult(LTarget, False, False);
    SetToolsOpen(True, 'stems');
  end);
  Listen(El('btn-xray-delete-track'), 'click', procedure(AE: TJSEvent) begin ConfirmDeleteTrack(ActiveXRayTargetId); end);
  Listen(El('btn-tool-delete-track'), 'click', procedure(AE: TJSEvent) begin ConfirmDeleteTrack(FResultJobId); end);

  // Unified Confirmation Modal
  Listen(El('btn-confirm-cancel'), 'click', procedure(AE: TJSEvent) begin CloseConfirmModal; end);
  Listen(El('btn-confirm-close'), 'click', procedure(AE: TJSEvent) begin CloseConfirmModal; end);
  Listen(El('confirm-modal'), 'click', procedure(AE: TJSEvent)
  begin
    if AE.target = El('confirm-modal') then CloseConfirmModal;
  end);
  Listen(El('btn-confirm-ok'), 'click', procedure(AE: TJSEvent)
  var
    LFn: TConfirmCallback;
  begin
    LFn := FConfirmOnOk;
    CloseConfirmModal;
    if Assigned(LFn) then LFn();
  end);
  Listen(El('btn-confirm-alt'), 'click', procedure(AE: TJSEvent)
  var
    LFn: TConfirmCallback;
  begin
    LFn := FConfirmOnAlt;
    CloseConfirmModal;
    if Assigned(LFn) then LFn();
  end);

  // Device Music Upload Modal (Metadata Required Prior to Upload)
  Listen(El('btn-open-upload-modal'), 'click', procedure(AE: TJSEvent) begin OpenUploadModal; end);
  Listen(El('btn-upload-modal-close'), 'click', procedure(AE: TJSEvent) begin CloseUploadModal; end);
  Listen(El('btn-upload-cancel'), 'click', procedure(AE: TJSEvent) begin CloseUploadModal; end);
  Listen(El('upload-modal'), 'click', procedure(AE: TJSEvent)
  begin
    if AE.target = El('upload-modal') then CloseUploadModal;
  end);
  Listen(El('upload-dropzone'), 'keydown', procedure(AE: TJSEvent)
  var
    LKe: TJSKeyboardEvent;
    LInp: TJSElement;
  begin
    LKe := TJSKeyboardEvent(AE);
    if (LKe.key = 'Enter') or (LKe.key = ' ') then
    begin
      AE.preventDefault;
      LInp := El('upload-file-input');
      if LInp <> nil then TJSHTMLElement(LInp).click;
    end;
  end);
  Listen(El('upload-file-input'), 'change', procedure(AE: TJSEvent)
  var
    LInp: TUploadFileInput;
    LF: TUploadFile;
  begin
    LInp := TUploadFileInput(AE.currentTarget);
    if (LInp.files <> nil) and (LInp.files.length > 0) then
    begin
      LF := LInp.files.item(0);
      FUploadFile := LF;
      if El('upload-file-name') <> nil then El('upload-file-name').textContent := LF.name;
      if El('upload-file-meta') <> nil then
        El('upload-file-meta').textContent := HumanFileSize(LF.size) +
          IfThen(LF.&type <> '', ' · ' + LF.&type, '') + ' · Ready to store on server';
      if (InputEl('upload-title') <> nil) and (Trim(InputEl('upload-title').value) = '') then
        InputEl('upload-title').value := CleanTitleFromFileName(LF.name);
    end
    else
      FUploadFile := nil;
    ValidateUploadForm;
  end);
  Listen(El('upload-title'), 'input', procedure(AE: TJSEvent) begin ValidateUploadForm; end);
  Listen(El('upload-collection-select'), 'change', procedure(AE: TJSEvent) begin ValidateUploadForm; end);
  Listen(El('upload-collection-new'), 'input', procedure(AE: TJSEvent) begin ValidateUploadForm; end);
  Listen(El('upload-license-preset'), 'change', procedure(AE: TJSEvent) begin ValidateUploadForm; end);
  Listen(El('upload-license-custom'), 'input', procedure(AE: TJSEvent) begin ValidateUploadForm; end);
  Listen(El('btn-upload-submit'), 'click', procedure(AE: TJSEvent) begin UploadSelectedAudio; end);

  // Samples Tree Filter & Bulk Clip Cleanup
  Listen(El('samples-search-input'), 'input', procedure(AE: TJSEvent)
  begin
    FSamplesSearch := InputEl('samples-search-input').value;
    DrawSamplesTree;
  end);
  Listen(El('btn-clips-cleanup-mode'), 'click', procedure(AE: TJSEvent)
  begin
    FCleanupMode := not FCleanupMode;
    if not FCleanupMode then FSelectedClipIds := TJSObject.new;
    DrawSamplesTree;
  end);
  Listen(El('btn-clips-bulk-clear'), 'click', procedure(AE: TJSEvent)
  begin
    FCleanupMode := False;
    FSelectedClipIds := TJSObject.new;
    DrawSamplesTree;
  end);
  Listen(El('btn-clips-bulk-delete'), 'click', procedure(AE: TJSEvent)
  var
    LKeys: TJSStringDynArray;
    LArr: TJSArray;
    K: Integer;
  begin
    LArr := TJSArray.new;
    LKeys := TJSObject.keys(FSelectedClipIds);
    for K := 0 to High(LKeys) do
      if JBool(FSelectedClipIds, LKeys[K], False) then
        LArr.push(LKeys[K]);
    if LArr.length = 0 then Exit;
    ShowConfirmModal(
      'Delete ' + IntToStr(LArr.length) + ' Selected Clips?',
      'Permanently delete ' + IntToStr(LArr.length) + ' selected saved clips? Parent source recordings are untouched.',
      'Delete ' + IntToStr(LArr.length) + ' Clips',
      procedure
      begin
        FCleanupMode := False;
        DeleteSavedClipsApi(LArr);
      end);
  end);
  Listen(El('btn-clips-bulk-styles'), 'click', procedure(AE: TJSEvent)
  var
    K, LAdded: Integer;
    LCl, LR, LM: TJSObject;
    LCId, LLab, LTg: String;
    LEnt: TQueueEntry;
  begin
    LAdded := 0;
    for K := 0 to FSavedClips.length - 1 do
    begin
      LCl := TJSObject(FSavedClips[K]);
      LCId := JStr(LCl, 'clip_id');
      if not JBool(FSelectedClipIds, LCId, False) then Continue;
      LR := TJSObject(LCl['recipe']);
      LM := TJSObject(LCl['parent_metadata']);
      LLab := Trim(JStr(LCl, 'label', ''));
      LTg := JoinJsonStrings(LCl['classifications']);
      LEnt := Default(TQueueEntry);
      LEnt.Kind := JStr(LR, 'parent_kind', 'library');
      LEnt.Id := JStr(LR, 'parent_id');
      LEnt.SnapshotSha := JStr(LR, 'parent_snapshot_sha256');
      LEnt.DiscoveryRev := Trunc(JNum(LR, 'discovery_revision', 0));
      LEnt.Title := IfThen(LLab <> '', LLab + ' · ', '') + JStr(LM, 'title', 'Saved clip');
      LEnt.SampleRate := Trunc(JNum(LR, 'sample_rate', 48000));
      LEnt.FrameCount := JNum(LR, 'parent_frame_count', 48000);
      LEnt.Influence := 4;
      LEnt.WholeTrack := False;
      LEnt.StartFrame := JNum(LR, 'start_frame', 0);
      LEnt.EndFrame := JNum(LR, 'end_frame', LEnt.SampleRate);
      LEnt.Categories := IfThen(LTg <> '', LTg, 'Saved clip');
      LEnt.ClipId := LCId;
      if FindInBulkBasket(BulkEntryKey(LEnt)) < 0 then
      begin
        SetLength(FBulkBasket, Length(FBulkBasket) + 1);
        FBulkBasket[High(FBulkBasket)] := LEnt;
      end;
      Inc(LAdded);
    end;
    if LAdded > 0 then
    begin
      FCleanupMode := False;
      FSelectedClipIds := TJSObject.new;
      DrawSamplesTree;
      DrawBulkSourcePicker;
      DrawBulkBasket;
      GoMainTab('synth');
      SwitchSynthSub('bulk');
      ShowToast('Sent ' + IntToStr(LAdded) + ' clip(s) to Bulk Learn Styles!');
    end;
  end);

  // Styles Tab Bulk Multi-Source Authoring Controls
  Listen(El('bulk-picker-search'), 'input', procedure(AE: TJSEvent)
  begin
    FBulkPickerSearch := InputEl('bulk-picker-search').value;
    DrawBulkSourcePicker;
  end);
  Listen(El('btn-bulk-clear-all'), 'click', procedure(AE: TJSEvent)
  begin
    FBulkBasket := nil;
    DrawBulkSourcePicker;
    DrawBulkBasket;
  end);
  Listen(El('btn-bulk-select-all'), 'click', procedure(AE: TJSEvent)
  var
    K, LAdded: Integer;
    LCl, LR, LM, LParent: TJSObject;
    LLab, LTg, LQ, LPid: String;
    LEnt: TQueueEntry;
    LHit, LParentHit: Boolean;
  begin
    { Mirror the picker 1:1: select ONLY clips currently visible under the
      active collection chip and search query — never unrelated siblings. }
    LQ := LowerCase(Trim(FBulkPickerSearch));
    LAdded := 0;
    for K := 0 to FSavedClips.length - 1 do
    begin
      LCl := TJSObject(FSavedClips[K]);
      LR := TJSObject(LCl['recipe']);
      LM := TJSObject(LCl['parent_metadata']);
      LPid := JStr(LR, 'parent_id', '');
      LHit := (LQ = '') or (Pos(LQ, LowerCase(JStr(LCl, 'label', '') + ' ' +
        JoinJsonStrings(LCl['classifications']))) > 0);
      LParent := nil;
      if LPid <> '' then LParent := FindEntryById(LPid);
      if LParent = nil then
      begin
        if (FBulkPickerCollection <> '') or not LHit then Continue;
      end
      else
      begin
        if (FBulkPickerCollection <> '') and
           (JStr(LParent, 'collection_name', 'general') <> FBulkPickerCollection) then Continue;
        LParentHit := (LQ = '') or (Pos(LQ, EntrySearchText(LParent)) > 0);
        if (not LParentHit) and (not LHit) then Continue;
      end;
      LLab := Trim(JStr(LCl, 'label', ''));
      LTg := JoinJsonStrings(LCl['classifications']);
      LEnt := Default(TQueueEntry);
      LEnt.Kind := JStr(LR, 'parent_kind', 'library');
      LEnt.Id := JStr(LR, 'parent_id');
      LEnt.SnapshotSha := JStr(LR, 'parent_snapshot_sha256');
      LEnt.DiscoveryRev := Trunc(JNum(LR, 'discovery_revision', 0));
      LEnt.Title := IfThen(LLab <> '', LLab + ' · ', '') + JStr(LM, 'title', 'Saved clip');
      LEnt.SampleRate := Trunc(JNum(LR, 'sample_rate', 48000));
      LEnt.FrameCount := JNum(LR, 'parent_frame_count', 48000);
      LEnt.Influence := 4;
      LEnt.WholeTrack := False;
      LEnt.StartFrame := JNum(LR, 'start_frame', 0);
      LEnt.EndFrame := JNum(LR, 'end_frame', LEnt.SampleRate);
      LEnt.Categories := IfThen(LTg <> '', LTg, 'Saved clip');
      LEnt.ClipId := JStr(LCl, 'clip_id');
      if FindInBulkBasket(BulkEntryKey(LEnt)) < 0 then
      begin
        SetLength(FBulkBasket, Length(FBulkBasket) + 1);
        FBulkBasket[High(FBulkBasket)] := LEnt;
        Inc(LAdded);
      end;
    end;
    DrawBulkSourcePicker;
    DrawBulkBasket;
    if LAdded = 0 then
      ShowToast('No additional visible clips match the current filter.')
    else
      ShowToast('Added ' + IntToStr(LAdded) + ' visible clip(s) · ' + IntToStr(Length(FBulkBasket)) + ' selected for Bulk Styles.');
  end);
  Listen(El('bulk-mode-unified'), 'change', procedure(AE: TJSEvent) begin DrawBulkBasket; end);
  Listen(El('bulk-mode-batch'), 'change', procedure(AE: TJSEvent) begin DrawBulkBasket; end);
  Listen(El('btn-bulk-learn-start'), 'click', procedure(AE: TJSEvent) begin StartBulkStyleLearn; end);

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

  // Album Detail Navigation & Actions (with Safe Removal for Both Custom & Tag/Genre Albums!)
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
  Listen(El('btn-album-delete'), 'click', procedure(AE: TJSEvent) begin ConfirmDeleteOpenAlbum; end);
  Listen(El('btn-album-remove-all'), 'click', procedure(AE: TJSEvent) begin ConfirmDeleteOpenAlbum; end);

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

  // Saved Style Rename Modal
  Listen(El('btn-style-rename-cancel'), 'click', procedure(AE: TJSEvent) begin CloseStyleRenameModal; end);
  Listen(El('btn-style-rename-close'), 'click', procedure(AE: TJSEvent) begin CloseStyleRenameModal; end);
  Listen(El('btn-style-rename-save'), 'click', procedure(AE: TJSEvent)
  begin
    if (FRenameStyleId <> '') and (InputEl('style-rename-input') <> nil) then
      RenameStyleApi(FRenameStyleId, InputEl('style-rename-input').value);
  end);
  Listen(El('style-rename-input'), 'keydown', procedure(AE: TJSEvent)
  begin
    if TJSKeyboardEvent(AE).key = 'Enter' then
    begin
      AE.preventDefault;
      if (FRenameStyleId <> '') and (InputEl('style-rename-input') <> nil) then
        RenameStyleApi(FRenameStyleId, InputEl('style-rename-input').value);
    end;
  end);
  Listen(El('style-rename-modal'), 'click', procedure(AE: TJSEvent)
  begin
    if AE.target = El('style-rename-modal') then CloseStyleRenameModal;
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
    if (LAudio <> nil) and MediaDurationOk(LAudio.duration) then
    begin
      LPos := (StrToFloatDef(InputEl('np-seek').value, 0) / 1000.0) * LAudio.duration;
      if El('np-time-cur') <> nil then El('np-time-cur').textContent := FormatClock(LPos);
    end
    else if TrackDurationSeconds(FindJobById(FResultJobId)) > 0 then
    begin
      // Not loaded yet: preview the target time against the known track length
      LPos := (StrToFloatDef(InputEl('np-seek').value, 0) / 1000.0) * TrackDurationSeconds(FindJobById(FResultJobId));
      if El('np-time-cur') <> nil then El('np-time-cur').textContent := FormatClock(LPos);
    end;
  end);
  Listen(El('np-seek'), 'change', procedure(AE: TJSEvent)
  var
    LAudio: TJSHTMLAudioElement;
    LFrac: Double;
  begin
    LAudio := AudioEl('learn-result-audio');
    LFrac := Max(0.0, Min(1.0, StrToFloatDef(InputEl('np-seek').value, 0) / 1000.0));
    if (LAudio <> nil) and (LAudio.src <> '') and MediaDurationOk(LAudio.duration) then
    begin
      try
        LAudio.currentTime := LFrac * LAudio.duration;
      except
      end;
    end
    else if (LAudio <> nil) and (FResultJobId <> '') then
    begin
      { Seek before Play (or while the stream connects): remember the target,
        start loading, and jump there as soon as metadata arrives. }
      FPendingSeekFrac := LFrac;
      if (LAudio.src = '') or (LAudio.error <> nil) then
        ToggleNowPlayingPlay;
    end;
    FIsSeeking := False;
  end);

  Listen(El('learn-result-audio'), 'play', procedure(AE: TJSEvent)
  begin
    PauseSlicerAuditionIfPlaying;
    if FInpaintStudio <> nil then FInpaintStudio.PauseAudio;
    SyncPlayingUI;
  end);
  Listen(El('learn-result-audio'), 'pause', procedure(AE: TJSEvent) begin SyncPlayingUI; end);
  Listen(El('learn-result-audio'), 'waiting', procedure(AE: TJSEvent) begin SyncPlayingUI; end);
  Listen(El('learn-result-audio'), 'playing', procedure(AE: TJSEvent) begin SyncPlayingUI; end);
  Listen(El('learn-result-audio'), 'canplay', procedure(AE: TJSEvent) begin SyncPlayingUI; end);
  Listen(El('learn-result-audio'), 'error', procedure(AE: TJSEvent)
  var
    LAudio: TJSHTMLAudioElement;
  begin
    LAudio := AudioEl('learn-result-audio');
    if (LAudio = nil) or (LAudio.src = '') then Exit;
    LAudio.pause;
    SyncPlayingUI;
    ShowToast('Couldn''t load this track''s audio (the render may be missing or the server busy). Press Play to retry.', True);
  end);
  Listen(El('learn-result-audio'), 'loadedmetadata', procedure(AE: TJSEvent)
  var
    LAudio: TJSHTMLAudioElement;
    LTargetSec: Double;
  begin
    LAudio := AudioEl('learn-result-audio');
    if (LAudio <> nil) and MediaDurationOk(LAudio.duration) then
    begin
      if FPendingSeekSec >= 0 then
      begin
        LTargetSec := Max(0.0, Min(Max(0.0, LAudio.duration - 0.05), FPendingSeekSec));
        FPendingSeekSec := -1;
        FPendingSeekFrac := -1;
        try
          LAudio.currentTime := LTargetSec;
        except
        end;
      end
      else if FPendingSeekFrac >= 0 then
      begin
        try
          LAudio.currentTime := FPendingSeekFrac * LAudio.duration;
        except
        end;
        FPendingSeekFrac := -1;
      end;
      if El('np-time-dur') <> nil then El('np-time-dur').textContent := FormatClock(LAudio.duration);
      if El('np-time-cur') <> nil then El('np-time-cur').textContent := FormatClock(LAudio.currentTime);
      if InputEl('np-seek') <> nil then InputEl('np-seek').value := IntToStr(Round((LAudio.currentTime / LAudio.duration) * 1000.0));
      if (FActiveScore <> nil) and (FActiveXRayJobId = FResultJobId) then
        DrawJobPianoRoll(CanvasEl('learned-piano-canvas'), FActiveScore,
          Max(0.0, Min(1.0, LAudio.currentTime / LAudio.duration)), FResultPart);
    end;
    SyncPlayingUI;
  end);
  Listen(El('learned-piano-canvas'), 'click', procedure(AE: TJSEvent)
  var
    LMe: TJSMouseEvent;
    LCanvas: TJSHTMLCanvasElement;
    LRect: TJSDOMRect;
    LAudio: TJSHTMLAudioElement;
    LCanvasX, LGridW, LFrac: Double;
  begin
    if (FResultJobId = '') or (FActiveScore = nil) then Exit;
    LCanvas := CanvasEl('learned-piano-canvas');
    if LCanvas = nil then Exit;
    LMe := TJSMouseEvent(AE);
    LRect := LCanvas.getBoundingClientRect;
    if LRect.width <= 0 then Exit;
    LCanvasX := (LMe.clientX - LRect.left) * (LCanvas.width / LRect.width);
    LGridW := Max(1.0, LCanvas.width - PianoRollLeftMargin - 8);
    LFrac := Max(0.0, Min(1.0, (LCanvasX - PianoRollLeftMargin) / LGridW));
    LAudio := AudioEl('learn-result-audio');
    if (LAudio <> nil) and (LAudio.src <> '') and MediaDurationOk(LAudio.duration) then
    begin
      try
        LAudio.currentTime := LFrac * LAudio.duration;
      except
      end;
      if El('np-time-cur') <> nil then El('np-time-cur').textContent := FormatClock(LAudio.currentTime);
      if InputEl('np-seek') <> nil then InputEl('np-seek').value := IntToStr(Round(LFrac * 1000.0));
      DrawJobPianoRoll(LCanvas, FActiveScore, LFrac, FResultPart);
    end
    else
    begin
      FPendingSeekFrac := LFrac;
      ToggleNowPlayingPlay;
    end;
  end);
  Listen(El('learn-result-audio'), 'timeupdate', procedure(AE: TJSEvent)
  var
    LAudio: TJSHTMLAudioElement;
  begin
    LAudio := AudioEl('learn-result-audio');
    if (LAudio = nil) or FIsSeeking then Exit;
    if El('np-time-cur') <> nil then El('np-time-cur').textContent := FormatClock(LAudio.currentTime);
    if MediaDurationOk(LAudio.duration) then
    begin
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

  // Unified Audition Play/Pause/Stop/Seek Transport for Samples & Clip Slicer
  Listen(El('btn-slicer-audition'), 'click', procedure(AE: TJSEvent) begin ToggleAuditionSlicer(-1); end);
  Listen(El('btn-slicer-stop'), 'click', procedure(AE: TJSEvent) begin StopSlicerAudition; end);
  Listen(El('slicer-audition-seek'), 'pointerdown', procedure(AE: TJSEvent) begin FSlicerSeeking := True; end);
  Listen(El('slicer-audition-seek'), 'mousedown', procedure(AE: TJSEvent) begin FSlicerSeeking := True; end);
  Listen(El('slicer-audition-seek'), 'touchstart', procedure(AE: TJSEvent) begin FSlicerSeeking := True; end);
  Listen(El('slicer-audition-seek'), 'input', procedure(AE: TJSEvent)
  var
    LAudio: TJSHTMLAudioElement;
    LPos: Double;
  begin
    FSlicerSeeking := True;
    LAudio := AudioEl('slicer-audio');
    if (LAudio <> nil) and MediaDurationOk(LAudio.duration) then
    begin
      LPos := (StrToFloatDef(InputEl('slicer-audition-seek').value, 0) / 1000.0) * LAudio.duration;
      if El('slicer-audition-clock') <> nil then
        El('slicer-audition-clock').textContent := FormatClock(LPos) + ' / ' + FormatClock(LAudio.duration);
    end;
  end);
  Listen(El('slicer-audition-seek'), 'change', procedure(AE: TJSEvent)
  var
    LAudio: TJSHTMLAudioElement;
  begin
    LAudio := AudioEl('slicer-audio');
    if (LAudio <> nil) and MediaDurationOk(LAudio.duration) then
    begin
      try
        LAudio.currentTime := (StrToFloatDef(InputEl('slicer-audition-seek').value, 0) / 1000.0) * LAudio.duration;
      except
      end;
      // Seeking after Stop turns it into a resumable pause at the new position
      FSlicerStopped := False;
    end;
    FSlicerSeeking := False;
    SyncSlicerAuditionUI;
  end);
  Listen(El('slicer-audio'), 'play', procedure(AE: TJSEvent)
  begin
    FSlicerStopped := False;
    PauseStagePlaybackIfPlaying;
    SyncSlicerAuditionUI;
  end);
  Listen(El('slicer-audio'), 'pause', procedure(AE: TJSEvent) begin SyncSlicerAuditionUI; end);
  Listen(El('slicer-audio'), 'ended', procedure(AE: TJSEvent) begin SyncSlicerAuditionUI; end);
  Listen(El('slicer-audio'), 'loadedmetadata', procedure(AE: TJSEvent) begin SyncSlicerAuditionUI; end);
  Listen(El('slicer-audio'), 'timeupdate', procedure(AE: TJSEvent) begin SyncSlicerAuditionUI; end);
  Listen(El('slicer-audio'), 'waiting', procedure(AE: TJSEvent) begin SyncSlicerAuditionUI; end);
  Listen(El('slicer-audio'), 'playing', procedure(AE: TJSEvent) begin SyncSlicerAuditionUI; end);
  Listen(El('slicer-audio'), 'canplay', procedure(AE: TJSEvent) begin SyncSlicerAuditionUI; end);
  Listen(El('slicer-audio'), 'error', procedure(AE: TJSEvent)
  var
    LAudio: TJSHTMLAudioElement;
  begin
    LAudio := AudioEl('slicer-audio');
    if (LAudio = nil) or (LAudio.src = '') then Exit;
    FSlicerLoadError := True;
    LAudio.pause;
    SyncSlicerAuditionUI;
    ShowToast('Couldn''t stream this audio (source file moved or server busy). Press Play to retry, or Refresh the library.', True);
  end);

  { Global mutual exclusion: whichever <audio>/<video> starts playing, every other
    media element pauses, so two tracks can never talk over each other. }
  LPlayGuard := procedure(AE: TJSEvent)
  var
    LMedia: TJSNodeList;
    K: Integer;
    LM: TJSHTMLMediaElement;
  begin
    LMedia := document.querySelectorAll('audio, video');
    for K := 0 to LMedia.length - 1 do
    begin
      LM := TJSHTMLMediaElement(LMedia.item(K));
      if (TJSElement(LM) <> TJSElement(AE.target)) and (not LM.paused) then
        LM.pause;
    end;
  end;
  document.addEventListener('play', JSValue(LPlayGuard), True);

  // Resume active background job polling immediately when mobile tab returns to foreground
  LPlayGuard := procedure(AE: TJSEvent)
  begin
    if (not document.hidden) and FOnline then
    begin
      if FActiveJobId <> '' then PollActiveJob
      else LoadJobsMetaAsync;
    end;
  end;
  document.addEventListener('visibilitychange', JSValue(LPlayGuard), False);

  // Close the Clip Slicer (stops its audition) to return focus to Source Media
  Listen(El('btn-slicer-close'), 'click', procedure(AE: TJSEvent) begin CloseSlicer; end);

  // Mobile Stage: collapse Fit / Date filter rows behind one "Filters" pill
  Listen(El('btn-player-filters-toggle'), 'click', procedure(AE: TJSEvent)
  var
    LBar: TJSElement;
  begin
    LBar := El('player-filter-bar');
    if LBar = nil then Exit;
    if LBar.classList.contains('filters-open') then
    begin
      LBar.classList.remove('filters-open');
      El('btn-player-filters-toggle').setAttribute('aria-expanded', 'false');
    end
    else
    begin
      LBar.classList.add('filters-open');
      El('btn-player-filters-toggle').setAttribute('aria-expanded', 'true');
    end;
  end);

  // Quick Learn settings chip: always shows the length/seed/palette it will use
  Listen(El('btn-slicer-learn-settings'), 'click', procedure(AE: TJSEvent)
  begin
    GoMainTab('synth');
    SwitchSynthSub('bulk');
    if El('learn-duration') <> nil then TJSHTMLElement(El('learn-duration')).focus;
  end);
  Listen(El('learn-duration'), 'change', procedure(AE: TJSEvent)
  begin
    if (SelectEl('learn-pop-duration') <> nil) and (SelectEl('learn-duration') <> nil) then
      SelectEl('learn-pop-duration').value := SelectEl('learn-duration').value;
    SyncLearnPopDurationUI;
    SyncQuickLearnChip;
  end);
  Listen(El('learn-duration-custom'), 'input', procedure(AE: TJSEvent)
  begin
    if (InputEl('learn-pop-duration-custom') <> nil) and (InputEl('learn-duration-custom') <> nil) then
      InputEl('learn-pop-duration-custom').value := InputEl('learn-duration-custom').value;
    SyncLearnPopDurationUI;
    SyncQuickLearnChip;
  end);
  Listen(El('learn-pop-duration'), 'change', procedure(AE: TJSEvent)
  begin
    if (SelectEl('learn-duration') <> nil) and (SelectEl('learn-pop-duration') <> nil) then
      SelectEl('learn-duration').value := SelectEl('learn-pop-duration').value;
    if El('learn-duration-custom-wrap') <> nil then
    begin
      if (SelectEl('learn-pop-duration') <> nil) and (SelectEl('learn-pop-duration').value = 'custom') then
        El('learn-duration-custom-wrap').removeAttribute('hidden')
      else
        El('learn-duration-custom-wrap').setAttribute('hidden', 'hidden');
    end;
    SyncLearnPopDurationUI;
    SyncQuickLearnChip;
    if (SelectEl('learn-pop-duration') <> nil) and (SelectEl('learn-pop-duration').value = 'custom') and
       (InputEl('learn-pop-duration-custom') <> nil) then
    begin
      InputEl('learn-pop-duration-custom').focus;
      InputEl('learn-pop-duration-custom').select;
    end;
  end);
  Listen(El('learn-pop-duration-custom'), 'input', procedure(AE: TJSEvent)
  begin
    if (InputEl('learn-duration-custom') <> nil) and (InputEl('learn-pop-duration-custom') <> nil) then
      InputEl('learn-duration-custom').value := InputEl('learn-pop-duration-custom').value;
    SyncLearnPopDurationUI;
    SyncQuickLearnChip;
  end);
  SyncLearnPopDurationUI;
  Listen(El('bulk-seed'), 'input', procedure(AE: TJSEvent) begin SyncQuickLearnChip; end);
  Listen(El('bulk-evolution'), 'input', procedure(AE: TJSEvent)
  begin
    SyncEvolutionLabel('bulk-evolution', 'bulk-evolution-label');
    if InputEl('learn-pop-evolution') <> nil then
    begin
      InputEl('learn-pop-evolution').value := InputEl('bulk-evolution').value;
      SyncEvolutionLabel('learn-pop-evolution', 'learn-pop-evolution-label');
    end;
    SyncQuickLearnChip;
  end);
  Listen(El('learn-pop-evolution'), 'input', procedure(AE: TJSEvent)
  begin
    SyncEvolutionLabel('learn-pop-evolution', 'learn-pop-evolution-label');
    if InputEl('bulk-evolution') <> nil then
    begin
      InputEl('bulk-evolution').value := InputEl('learn-pop-evolution').value;
      SyncEvolutionLabel('bulk-evolution', 'bulk-evolution-label');
    end;
    SyncQuickLearnChip;
  end);
  Listen(El('style-gen-evolution'), 'input', procedure(AE: TJSEvent)
  begin
    SyncEvolutionLabel('style-gen-evolution', 'style-gen-evolution-label');
  end);
  Listen(El('mg-evolution'), 'input', procedure(AE: TJSEvent)
  begin
    SyncEvolutionLabel('mg-evolution', 'mg-evolution-label');
  end);
  SyncEvolutionLabel('bulk-evolution', 'bulk-evolution-label');
  SyncEvolutionLabel('learn-pop-evolution', 'learn-pop-evolution-label');
  SyncEvolutionLabel('style-gen-evolution', 'style-gen-evolution-label');
  SyncEvolutionLabel('mg-evolution', 'mg-evolution-label');
  Listen(El('learn-pop-adapt-enabled'), 'change', procedure(AE: TJSEvent)
  begin
    if InputEl('bulk-adapt-enabled') <> nil then
      InputEl('bulk-adapt-enabled').checked := InputEl('learn-pop-adapt-enabled').checked;
    SyncAdaptiveTimbreUI;
    SyncParentAdaptiveTimbreUI;
  end);
  Listen(El('learn-pop-vocal-mode'), 'change', procedure(AE: TJSEvent)
  var
    LWrap: TJSElement;
  begin
    LWrap := El('learn-pop-vocal-split-wrap');
    if (LWrap <> nil) and (SelectEl('learn-pop-vocal-mode') <> nil) then
    begin
      if SelectEl('learn-pop-vocal-mode').value = 'split' then
        LWrap.removeAttribute('hidden')
      else
        LWrap.setAttribute('hidden', 'hidden');
    end;
  end);
  Listen(El('btn-export-vocal-blueprint'), 'click', procedure(AE: TJSEvent)
  var
    LJobId: String;
  begin
    LJobId := FResultJobId;
    if LJobId = '' then LJobId := FActiveXRayJobId;
    if LJobId = '' then
    begin
      SetLearnStatus('Select a completed track first to export its Vocal Blueprint.', True);
      Exit;
    end;
    ApiFetch('/api/studio/vocal-blueprint?job=' + encodeURIComponent(LJobId) + '&format=both', 'GET', '')._then(
      function(AResp: JSValue): JSValue
      begin
        Result := TJSResponse(AResp).json;
      end)._then(
      function(AData: JSValue): JSValue
      var
        LO: TJSObject;
        LBlobOpts: TJSBlobInit;
        LBlob: TJSBlob;
        LUrl: String;
        LA: TJSHTMLAnchorElement;
      begin
        Result := nil;
        if not isObject(AData) then Exit;
        LO := TJSObject(AData);
        if JStr(LO, 'error', '') <> '' then
        begin
          SetLearnStatus('Vocal export error: ' + JStr(LO, 'error'), True);
          Exit;
        end;
        LBlobOpts := TJSBlobInit(TJSObject.new);
        TJSObject(LBlobOpts)['type'] := 'application/json';
        LBlob := TJSBlob.new(TJSArray.new(TJSJSON.stringify(LO['blueprint'], nil, 2)),
          LBlobOpts);
        LUrl := TJSURL.createObjectURL(LBlob);
        LA := TJSHTMLAnchorElement(document.createElement('a'));
        LA.href := LUrl;
        LA.setAttribute('download', LJobId + '-vocal-blueprint.json');
        document.body.appendChild(LA);
        LA.click;
        document.body.removeChild(LA);
        TJSURL.revokeObjectURL(LUrl);
        SetLearnStatus('Exported Vocal Blueprint (' + IntToStr(Trunc(JNum(LO, 'total_phrases', 0))) +
          ' phrases, ' + IntToStr(Trunc(JNum(LO, 'total_syllables', 0))) + ' syllables) + MIDI saved on server.', False);
      end);
  end);
  Listen(El('btn-play-vocal-stem'), 'click', procedure(AE: TJSEvent)
  var
    LJobId: String;
    LAudio: TJSHTMLAudioElement;
  begin
    LJobId := FResultJobId;
    if LJobId = '' then LJobId := FActiveXRayJobId;
    if LJobId = '' then Exit;
    LAudio := TJSHTMLAudioElement(El('stage-audio'));
    if LAudio <> nil then
    begin
      LAudio.src := '/api/studio/instrumental-audio?job=' + encodeURIComponent(LJobId) + '&part=8';
      LAudio.play;
      SetLearnStatus('Playing isolated Vocal Track stem (part 8).', False);
    end;
  end);
  Listen(El('learn-pop-adapt-pct'), 'input', procedure(AE: TJSEvent)
  begin
    if InputEl('bulk-adapt-pct') <> nil then
      InputEl('bulk-adapt-pct').value := InputEl('learn-pop-adapt-pct').value;
    SyncAdaptiveTimbreUI;
    SyncParentAdaptiveTimbreUI;
  end);
  Listen(El('bulk-adapt-enabled'), 'change', procedure(AE: TJSEvent)
  begin
    if InputEl('learn-pop-adapt-enabled') <> nil then
      InputEl('learn-pop-adapt-enabled').checked := InputEl('bulk-adapt-enabled').checked;
    SyncAdaptiveTimbreUI;
    SyncParentAdaptiveTimbreUI;
  end);
  Listen(El('bulk-adapt-pct'), 'input', procedure(AE: TJSEvent)
  begin
    if InputEl('learn-pop-adapt-pct') <> nil then
      InputEl('learn-pop-adapt-pct').value := InputEl('bulk-adapt-pct').value;
    SyncAdaptiveTimbreUI;
    SyncParentAdaptiveTimbreUI;
  end);
  Listen(El('style-gen-adapt-enabled'), 'change', procedure(AE: TJSEvent) begin SyncAdaptiveTimbreUI; end);
  Listen(El('style-gen-adapt-pct'), 'input', procedure(AE: TJSEvent) begin SyncAdaptiveTimbreUI; end);
  SyncAdaptiveTimbreUI;
  Listen(El('learn-sound-palette'), 'change', procedure(AE: TJSEvent) begin SyncQuickLearnChip; end);
  SyncQuickLearnChip;

  { Spacebar = Play/Pause for whatever is audible (or the visible tab's player)
    whenever focus isn't in a text field, select or button. }
  Listen(document, 'keydown', procedure(AE: TJSEvent)
  var
    LTag: String;
    LTarget: TJSElement;
    LSl, LRes: TJSHTMLAudioElement;
  begin
    if TJSKeyboardEvent(AE).key <> ' ' then Exit;
    LTarget := TJSElement(AE.target);
    if LTarget <> nil then
    begin
      LTag := UpperCase(LTarget.tagName);
      if (LTag = 'INPUT') or (LTag = 'TEXTAREA') or (LTag = 'SELECT') or (LTag = 'BUTTON') or
         (LTag = 'A') or (LTarget.getAttribute('contenteditable') = 'true') or
         (LTarget.getAttribute('role') = 'button') or (LTarget.getAttribute('role') = 'slider') then Exit;
    end;
    if (El('confirm-modal') <> nil) and not El('confirm-modal').hasAttribute('hidden') then Exit;
    if (El('upload-modal') <> nil) and not El('upload-modal').hasAttribute('hidden') then Exit;
    if (El('album-modal') <> nil) and not El('album-modal').hasAttribute('hidden') then Exit;
    if (El('album-pick-modal') <> nil) and not El('album-pick-modal').hasAttribute('hidden') then Exit;
    if (El('style-rename-modal') <> nil) and not El('style-rename-modal').hasAttribute('hidden') then Exit;
    if (El('learn-style-popover') <> nil) and not El('learn-style-popover').hasAttribute('hidden') then Exit;
    AE.preventDefault;
    LSl := AudioEl('slicer-audio');
    LRes := AudioEl('learn-result-audio');
    if (LSl <> nil) and (not LSl.paused) and (not LSl.ended) then
      LSl.pause
    else if (LRes <> nil) and (not LRes.paused) and (not LRes.ended) then
      LRes.pause
    else if (El('tab-library') <> nil) and (not El('tab-library').hasAttribute('hidden')) and
            (FSlicerEntry <> nil) then
      ToggleAuditionSlicer(-1)
    else if FResultJobId <> '' then
      ToggleNowPlayingPlay;
  end);

  // Escape closes modals/drawers; Tab stays trapped inside any active dialog (B04)
  Listen(document, 'keydown', procedure(AE: TJSEvent)
  const
    CDialogIds: array[0..8] of String = (
      'confirm-modal', 'upload-modal', 'style-rename-modal', 'album-modal',
      'album-pick-modal', 'learn-style-popover', 'clip-xray-backdrop',
      'inst-picker-modal', 'palette-picker-modal');
  var
    LKe: TJSKeyboardEvent;
    LModal, LNode, LFirst, LLast: TJSElement;
    LNodes: TJSNodeList;
    LRect: TJSDOMRect;
    K: Integer;
  begin
    LKe := TJSKeyboardEvent(AE);
    if LKe.key = 'Tab' then
    begin
      LModal := nil;
      for K := 0 to High(CDialogIds) do
      begin
        LNode := El(CDialogIds[K]);
        if (LNode <> nil) and (not LNode.hasAttribute('hidden')) then
        begin
          LModal := LNode;
          Break;
        end;
      end;
      if LModal = nil then Exit;
      LNodes := LModal.querySelectorAll(
        'button:not([disabled]), [href], input:not([disabled]):not([type="hidden"]):not([type="file"]), ' +
        'select:not([disabled]), textarea:not([disabled]), [tabindex]:not([tabindex="-1"])');
      LFirst := nil;
      LLast := nil;
      for K := 0 to LNodes.length - 1 do
      begin
        LNode := TJSElement(LNodes.item(K));
        LRect := LNode.getBoundingClientRect;
        if (LRect.width <= 0) and (LRect.height <= 0) then Continue;
        if LFirst = nil then LFirst := LNode;
        LLast := LNode;
      end;
      if LFirst = nil then Exit;
      if (document.activeElement = nil) or (not LModal.contains(document.activeElement)) then
      begin
        AE.preventDefault;
        if LKe.shiftKey then TJSHTMLElement(LLast).focus
        else TJSHTMLElement(LFirst).focus;
      end
      else if LKe.shiftKey and (document.activeElement = LFirst) then
      begin
        AE.preventDefault;
        TJSHTMLElement(LLast).focus;
      end
      else if (not LKe.shiftKey) and (document.activeElement = LLast) then
      begin
        AE.preventDefault;
        TJSHTMLElement(LFirst).focus;
      end;
      Exit;
    end;
    if LKe.key = 'Escape' then
    begin
      if (FToneRigModal <> nil) and FToneRigModal.IsOpen then
        FToneRigModal.Close
      else if (FDrumRigModal <> nil) and FDrumRigModal.IsOpen then
        FDrumRigModal.Close
      else if (El('confirm-modal') <> nil) and (not El('confirm-modal').hasAttribute('hidden')) then
        CloseConfirmModal
      else if (El('upload-modal') <> nil) and (not El('upload-modal').hasAttribute('hidden')) then
        CloseUploadModal
      else if (El('album-modal') <> nil) and (not El('album-modal').hasAttribute('hidden')) then
        CloseAlbumModal
      else if (El('style-rename-modal') <> nil) and (not El('style-rename-modal').hasAttribute('hidden')) then
        CloseStyleRenameModal
      else if (El('album-pick-modal') <> nil) and (not El('album-pick-modal').hasAttribute('hidden')) then
        CloseAlbumPickModal
      else if (El('learn-style-popover') <> nil) and (not El('learn-style-popover').hasAttribute('hidden')) then
        HideLearnStylePopover
      else if (El('slicer-ctx-popover') <> nil) and (not El('slicer-ctx-popover').hasAttribute('hidden')) then
        HideSlicerContextPopover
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

  // Re-Perform, Pedalboard Tone Rig Modal & Passage Re-Solve
  Listen(El('btn-reperform'), 'click', procedure(AE: TJSEvent) begin StartReperform; end);
  FToneRigModal := TStudioToneRigModal.Create(@XRayApiFetch, @HandleToneRigApplied);
  FToneRigModal.BindEvents;
  FDrumRigModal := TStudioDrumRigModal.Create(@XRayApiFetch, @HandleDrumRigApplied);
  FDrumRigModal.BindEvents;
  Listen(El('btn-drum-rig'), 'click', procedure(AE: TJSEvent) begin OpenReperfDrumRig; end);
  BindPhysicalSimGroup('learn-pop-phys-', False);
  BindPhysicalSimGroup('style-gen-phys-', False);
  BindPhysicalSimGroup('reperf-phys-', True);
  SyncReperfDrumButton;
  FInpaintStudio := TStudioInpaintWorkbench.Create(@XRayApiFetch,
    @HandleInpaintJobSubmitted, @HandleInpaintSwitchJob, @HandleInpaintToast);
  FCollabPanel := TStudioCollabPanel.Create(@XRayApiFetch,
    @HandleCollabOpenJob, @HandleInpaintToast);
  FCollabPanel.BindEvents;
  FOpenMicPanel := TStudioOpenMicPanel.Create(@XRayApiFetch,
    @HandleCollabOpenJob, @HandleInpaintToast);
  FOpenMicPanel.BindEvents;
  Listen(El('btn-tone-rig-0'), 'click', procedure(AE: TJSEvent) begin OpenReperfToneRig(0); end);
  Listen(El('btn-tone-rig-1'), 'click', procedure(AE: TJSEvent) begin OpenReperfToneRig(1); end);
  Listen(El('btn-tone-rig-2'), 'click', procedure(AE: TJSEvent) begin OpenReperfToneRig(2); end);
  Listen(El('reperf-bass'), 'change', procedure(AE: TJSEvent) begin SyncReperfToneButtons; end);
  Listen(El('reperf-harmony'), 'change', procedure(AE: TJSEvent) begin SyncReperfToneButtons; end);
  Listen(El('reperf-lead'), 'change', procedure(AE: TJSEvent) begin SyncReperfToneButtons; end);
  SyncReperfToneButtons;

  // Unified Desktop Floating Modal Manager (dynamic viewport sizing, drag, resize & in-memory session memory)
  FModalMgr := TStudioModalManager.Create;
  GStudioModalMgr := FModalMgr;
  FModalMgr.RegisterModal('learn-style-popover', 'learn-style-popover', '', '.learn-pop-head',
    420, 360, 820, 0.52, 0.0, 580);
  FModalMgr.RegisterModal('tone-rig-modal', 'tone-rig-modal', '.tone-rig-surface', '.tone-rig-head',
    640, 480, 1120, 0.78, 0.86, 0);
  FModalMgr.RegisterModal('drum-rig-modal', 'drum-rig-modal', '.drum-rig-surface', '.drum-rig-head',
    640, 480, 1140, 0.80, 0.88, 0);
  FModalMgr.RegisterModal('studio-tools-drawer', 'studio-tools-drawer', '.tools-drawer-inner', '.tools-drawer-head',
    560, 360, 1240, 0.82, 0.72, 0);
  FModalMgr.RegisterModal('upload-modal', 'upload-modal', '.studio-modal', '.modal-head',
    440, 320, 760, 0.46, 0.0, 0);
  FModalMgr.RegisterModal('confirm-modal', 'confirm-modal', '.studio-modal', '.modal-head',
    360, 200, 620, 0.36, 0.0, 0);
  FModalMgr.RegisterModal('album-modal', 'album-modal', '.studio-modal', '.modal-head',
    400, 260, 660, 0.38, 0.0, 0);
  FModalMgr.RegisterModal('style-rename-modal', 'style-rename-modal', '.studio-modal', '.modal-head',
    380, 220, 620, 0.36, 0.0, 0);
  FModalMgr.RegisterModal('album-pick-modal', 'album-pick-modal', '.studio-modal', '.modal-head',
    420, 320, 700, 0.42, 0.0, 0);
  FModalMgr.RegisterModal('clip-xray-backdrop', 'clip-xray-backdrop', '.clip-xray-dialog', '.clip-xray-head',
    600, 420, 1220, 0.82, 0.86, 0);
  FModalMgr.RegisterModal('inst-picker-modal', 'inst-picker-modal', '', '.inst-modal-head',
    520, 400, 960, 0.62, 0.78, 0);
  FModalMgr.RegisterModal('palette-picker-modal', 'palette-picker-modal', '', '.inst-modal-head',
    460, 340, 820, 0.50, 0.70, 0);
  FModalMgr.RegisterModal('collab-modal', 'collab-modal', '.studio-modal', '.modal-head',
    560, 420, 980, 0.64, 0.80, 0);
  Listen(El('btn-reperf-preset-all'), 'click', procedure(AE: TJSEvent)
  begin
    ApplyReperfPartPreset(True, True, True, True, True, True);
  end);
  Listen(El('btn-reperf-preset-chords-bass'), 'click', procedure(AE: TJSEvent)
  begin
    ApplyReperfPartPreset(True, True, False, False, False, False);
  end);
  Listen(El('btn-reperf-preset-harmony'), 'click', procedure(AE: TJSEvent)
  begin
    ApplyReperfPartPreset(False, True, False, False, False, False);
  end);
  Listen(El('btn-reperf-preset-nodrums'), 'click', procedure(AE: TJSEvent)
  begin
    ApplyReperfPartPreset(True, True, True, False, False, False);
  end);
  Listen(El('btn-regen-passage'), 'click', procedure(AE: TJSEvent) begin StartPassageRegenerate; end);

  // Tactile Clip Slicer Handles, Minimap, Context Popover, Zoom, Markers & Actions
  Listen(El('btn-discover-lib'), 'click', procedure(AE: TJSEvent) begin TriggerLibraryDiscover; end);
  Listen(El('btn-slicer-rediscover'), 'click', procedure(AE: TJSEvent) begin TriggerLibraryDiscover; end);
  Listen(El('btn-slicer-save-clip'), 'click', procedure(AE: TJSEvent) begin SaveCurrentSlicerClip; end);
  Listen(El('btn-slicer-learn-now'), 'click', procedure(AE: TJSEvent)
  begin
    LearnCurrentSlicerSlice(TJSElement(AE.currentTarget));
  end);
  FClipXRay := TStudioClipXRay.Create(@XRayApiFetch, @ApplyXRayBpm);
  Listen(El('btn-slicer-xray'), 'click', procedure(AE: TJSEvent)
  begin
    OpenCurrentSlicerXRay;
  end);

  // Floating Learn Options Popup Menu (Fresh vs Apply Saved Style First)
  Listen(El('learn-menu-backdrop'), 'click', procedure(AE: TJSEvent) begin HideLearnStylePopover; end);
  Listen(El('btn-learn-pop-close'), 'click', procedure(AE: TJSEvent) begin HideLearnStylePopover; end);
  Listen(InputEl('learn-pop-auto-save'), 'change', procedure(AE: TJSEvent) begin SyncLearnPopAutoSaveUI; end);
  Listen(El('btn-learn-pop-fresh'), 'click', procedure(AE: TJSEvent)
  var
    LSaveName: String;
  begin
    LSaveName := ResolveLearnPopSaveName(FLearnPopItems);
    HideLearnStylePopover;
    if Length(FLearnPopItems) > 0 then
      DispatchPlaylistLearn(FLearnPopItems, '', '', 50, True, LSaveName, True);
  end);
  Listen(El('learn-pop-weight'), 'input', procedure(AE: TJSEvent)
  begin
    FLearnPopBaseWeight := StrToIntDef(InputEl('learn-pop-weight').value, 50);
    UpdateLearnPopControls;
  end);
  LNodes := document.querySelectorAll('#learn-style-popover .learn-pop-preset');
  for I := 0 to LNodes.length - 1 do
    Listen(TJSElement(LNodes[I]), 'click', procedure(AE: TJSEvent)
    begin
      FLearnPopBaseWeight := StrToIntDef(TJSElement(AE.currentTarget).getAttribute('data-weight'), 50);
      UpdateLearnPopControls;
    end);
  Listen(El('btn-learn-pop-sound-style'), 'click', procedure(AE: TJSEvent)
  begin
    FLearnPopBaseSound := True;
    UpdateLearnPopControls;
  end);
  Listen(El('btn-learn-pop-sound-clip'), 'click', procedure(AE: TJSEvent)
  begin
    FLearnPopBaseSound := False;
    UpdateLearnPopControls;
  end);
  Listen(El('btn-learn-pop-with-style'), 'click', procedure(AE: TJSEvent)
  var
    LSaveName: String;
  begin
    if Trim(FLearnPopBaseStyleId) = '' then Exit;
    LSaveName := ResolveLearnPopSaveName(FLearnPopItems);
    HideLearnStylePopover;
    if Length(FLearnPopItems) > 0 then
      DispatchPlaylistLearn(FLearnPopItems, '', FLearnPopBaseStyleId,
        FLearnPopBaseWeight, FLearnPopBaseSound, LSaveName, True);
  end);
  Listen(SelectEl('bulk-base-style'), 'change', procedure(AE: TJSEvent)
  var
    LWrap: TJSElement;
  begin
    LWrap := El('bulk-base-weight-wrap');
    if LWrap = nil then Exit;
    if Trim(SelectEl('bulk-base-style').value) <> '' then
      LWrap.removeAttribute('hidden')
    else
      LWrap.setAttribute('hidden', 'hidden');
    SyncParentAdaptiveTimbreUI;
  end);
  Listen(InputEl('bulk-base-weight'), 'input', procedure(AE: TJSEvent)
  var
    LW: Integer;
  begin
    LW := Max(10, Min(90, StrToIntDef(InputEl('bulk-base-weight').value, 50)));
    if El('bulk-base-weight-label') <> nil then
      El('bulk-base-weight-label').textContent := IntToStr(LW) + '% Style · ' + IntToStr(100 - LW) + '% Audio';
  end);
  Listen(document, 'keydown', procedure(AE: TJSEvent)
  begin
    if (TJSKeyboardEvent(AE).key = 'Escape') and
       (El('learn-style-popover') <> nil) and
       (not El('learn-style-popover').hasAttribute('hidden')) then
      HideLearnStylePopover;
  end);
  Listen(El('btn-slicer-add-clip'), 'click', procedure(AE: TJSEvent) begin AddSlicerToQueue(False); end);
  Listen(El('btn-slicer-add-whole'), 'click', procedure(AE: TJSEvent) begin AddSlicerToQueue(True); end);
  Listen(El('btn-slicer-ctx-close'), 'click', procedure(AE: TJSEvent) begin HideSlicerContextPopover; end);
  Listen(El('btn-slicer-toggle-fine'), 'click', procedure(AE: TJSEvent)
  var
    LRow: TJSElement;
  begin
    LRow := El('slicer-fine-row');
    if LRow = nil then Exit;
    if LRow.hasAttribute('hidden') then LRow.removeAttribute('hidden')
    else LRow.setAttribute('hidden', 'hidden');
  end);

  Listen(El('slicer-handle-left'), 'pointerdown', procedure(AE: TJSEvent) begin StartHandleDrag('left', AE); end);
  Listen(El('slicer-handle-right'), 'pointerdown', procedure(AE: TJSEvent) begin StartHandleDrag('right', AE); end);
  Listen(El('slicer-handle-left'), 'keydown', procedure(AE: TJSEvent) begin HandleSlicerHandleKey('left', AE); end);
  Listen(El('slicer-handle-right'), 'keydown', procedure(AE: TJSEvent) begin HandleSlicerHandleKey('right', AE); end);
  Listen(El('slicer-sel-body'), 'pointerdown', procedure(AE: TJSEvent) begin StartHandleDrag('body', AE); end);
  Listen(El('slicer-minimap-wrap'), 'pointerdown', procedure(AE: TJSEvent)
  begin
    StartHandleDrag('minimap', AE);
    HandleStagePointerMove(AE);
  end);
  Listen(window, 'pointermove', procedure(AE: TJSEvent) begin HandleStagePointerMove(AE); end);
  Listen(window, 'pointerup', procedure(AE: TJSEvent) begin EndHandleDrag(AE); end);
  Listen(window, 'pointercancel', procedure(AE: TJSEvent) begin EndHandleDrag(AE); end);

  // Waveform tap opens context-aware floating action popover (Set Start / Set End / + Marker / Play Here)
  Listen(El('slicer-waveform'), 'click', procedure(AE: TJSEvent)
  var
    LMe: TJSMouseEvent;
    LRect: TJSDOMRect;
    LFrac, LFrame: Double;
  begin
    if (FSlicerEntry = nil) or (FSlicerDragMode <> '') then Exit;
    LMe := TJSMouseEvent(AE);
    LRect := CanvasEl('slicer-waveform').getBoundingClientRect;
    if LRect.width <= 0 then Exit;
    LFrac := Max(0.0, Min(1.0, (LMe.clientX - LRect.left) / LRect.width));
    LFrame := FSlicerViewStart + LFrac * (FSlicerViewEnd - FSlicerViewStart);
    ShowSlicerContextPopover(LMe.clientX, LMe.clientY, LFrame, -1);
  end);

  // Mouse-wheel zoom on waveform stage
  Listen(El('slicer-stage'), 'wheel', procedure(AE: TJSEvent)
  var
    LWe: TUploadWheelEvent;
    LRect: TJSDOMRect;
    LFrac: Double;
  begin
    if FSlicerEntry = nil then Exit;
    LWe := TUploadWheelEvent(AE);
    if Abs(LWe.deltaY) < 1.0 then Exit;
    AE.preventDefault;
    LRect := El('slicer-stage').getBoundingClientRect;
    LFrac := Max(0.0, Min(1.0, (LWe.clientX - LRect.left) / Max(1.0, LRect.width)));
    if LWe.deltaY < 0 then ZoomSlicerBy(0.7, LFrac)
    else ZoomSlicerBy(1.42, LFrac);
  end);

  // Two-finger pinch-to-zoom on touch screens
  Listen(El('slicer-stage'), 'touchstart', procedure(AE: TJSEvent)
  var
    LTe: TUploadTouchEvent;
    LT0, LT1: TUploadTouch;
  begin
    LTe := TUploadTouchEvent(AE);
    if (LTe.touches <> nil) and (LTe.touches.length = 2) then
    begin
      LT0 := LTe.touches.item(0);
      LT1 := LTe.touches.item(1);
      FSlicerPinchDist := Max(10.0, Abs(LT1.clientX - LT0.clientX));
      FSlicerPinchViewSpan := Max(1.0, FSlicerViewEnd - FSlicerViewStart);
    end;
  end);
  Listen(El('slicer-stage'), 'touchmove', procedure(AE: TJSEvent)
  var
    LTe: TUploadTouchEvent;
    LT0, LT1: TUploadTouch;
    LNewDist, LScale, LFrames, LRate, LMid, LNewSpan, LMinSpan: Double;
  begin
    LTe := TUploadTouchEvent(AE);
    if (FSlicerEntry <> nil) and (FSlicerPinchDist > 0) and (LTe.touches <> nil) and (LTe.touches.length = 2) then
    begin
      AE.preventDefault;
      LT0 := LTe.touches.item(0);
      LT1 := LTe.touches.item(1);
      LNewDist := Max(10.0, Abs(LT1.clientX - LT0.clientX));
      LScale := FSlicerPinchDist / LNewDist;
      LFrames := Max(1.0, JNum(FSlicerEntry, 'frame_count', 48000));
      LRate := Max(1.0, JNum(FSlicerEntry, 'sample_rate', 48000));
      LMinSpan := Min(LFrames, LRate * 2.0);
      LMid := (FSlicerViewStart + FSlicerViewEnd) * 0.5;
      LNewSpan := Max(LMinSpan, Min(LFrames, FSlicerPinchViewSpan * LScale));
      FSlicerViewStart := Max(0.0, Min(LFrames - LNewSpan, LMid - LNewSpan * 0.5));
      FSlicerViewEnd := Min(LFrames, FSlicerViewStart + LNewSpan);
      UpdateSlicerReadouts;
      ScheduleSlicerWaveformReload;
    end;
  end);
  Listen(El('slicer-stage'), 'touchend', procedure(AE: TJSEvent)
  begin
    FSlicerPinchDist := 0;
  end);

  Listen(El('btn-slicer-zoom-in'), 'click', procedure(AE: TJSEvent) begin ZoomSlicerBy(0.5, 0.5); end);
  Listen(El('btn-slicer-zoom-out'), 'click', procedure(AE: TJSEvent) begin ZoomSlicerBy(2.0, 0.5); end);
  Listen(El('btn-slicer-zoom'), 'click', procedure(AE: TJSEvent)
  var
    LPad, LFrames: Double;
  begin
    if FSlicerEntry = nil then Exit;
    LFrames := Max(1.0, JNum(FSlicerEntry, 'frame_count', 48000));
    LPad := Max(48000.0, (FSlicerSelEnd - FSlicerSelStart) * 0.45);
    FSlicerViewStart := Max(0, FSlicerSelStart - LPad);
    FSlicerViewEnd := Min(LFrames, FSlicerSelEnd + LPad);
    UpdateSlicerReadouts;
    LoadSlicerWaveform;
  end);
  Listen(El('btn-slicer-full'), 'click', procedure(AE: TJSEvent)
  begin
    if FSlicerEntry = nil then Exit;
    FSlicerViewStart := 0;
    FSlicerViewEnd := Max(1.0, JNum(FSlicerEntry, 'frame_count', 48000));
    UpdateSlicerReadouts;
    LoadSlicerWaveform;
  end);
  Listen(El('btn-slicer-add-marker'), 'click', procedure(AE: TJSEvent)
  var
    LTargetFrame: Double;
    LAudio: TJSHTMLAudioElement;
  begin
    if FSlicerEntry = nil then Exit;
    LAudio := AudioEl('slicer-audio');
    if (LAudio <> nil) and (not LAudio.paused) and (FSlicerPlayheadFrame > 0) then
      LTargetFrame := FSlicerPlayheadFrame
    else if FSlicerCtxFrame >= 0 then
      LTargetFrame := FSlicerCtxFrame
    else
      LTargetFrame := FSlicerSelStart;
    AddSlicerMarkerAt(LTargetFrame);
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
    FSlicerSelStart := Max(0, Min(LFrames - LRate * 0.5, LSec * LRate));
    if FSlicerSelEnd <= FSlicerSelStart + LRate * 0.5 then
      FSlicerSelEnd := Min(LFrames, FSlicerSelStart + LRate * 30.0);
    UpdateSlicerReadouts;
  end);

  Listen(El('slicer-end'), 'change', procedure(AE: TJSEvent)
  var
    LSec, LRate, LFrames: Double;
  begin
    if (FSlicerEntry = nil) or not ParseClockSeconds(InputEl('slicer-end').value, LSec) then Exit;
    LRate := Max(1.0, JNum(FSlicerEntry, 'sample_rate', 48000));
    LFrames := Max(1.0, JNum(FSlicerEntry, 'frame_count', 48000));
    FSlicerSelEnd := Max(FSlicerSelStart + LRate * 0.5, Min(LFrames, LSec * LRate));
    UpdateSlicerReadouts;
  end);

  LNodes := document.querySelectorAll('[data-slice-sec]');
  for I := 0 to LNodes.length - 1 do
    Listen(TJSElement(LNodes.item(I)), 'click', procedure(AE: TJSEvent)
    var
      LSec, LRate, LFrames: Double;
    begin
      if FSlicerEntry = nil then Exit;
      LSec := StrToFloatDef(TJSElement(AE.currentTarget).getAttribute('data-slice-sec'), 30);
      LRate := Max(1.0, JNum(FSlicerEntry, 'sample_rate', 48000));
      LFrames := Max(1.0, JNum(FSlicerEntry, 'frame_count', 48000));
      FSlicerSelEnd := Min(LFrames, FSlicerSelStart + LSec * LRate);
      UpdateSlicerReadouts;
    end);

  Listen(El('btn-cancel-learn'), 'click', procedure(AE: TJSEvent) begin CancelActiveJob; end);
  Listen(El('btn-global-open-activity'), 'click', procedure(AE: TJSEvent)
  var
    LTabBtn, LSubBtn: TJSElement;
  begin
    LTabBtn := document.querySelector('[data-tab="synth"]');
    if LTabBtn <> nil then TJSHTMLElement(LTabBtn).click;
    LSubBtn := document.querySelector('[data-synth-sub="reviews"]');
    if LSubBtn <> nil then TJSHTMLElement(LSubBtn).click;
  end);
  Listen(El('btn-dismiss-error'), 'click', procedure(AE: TJSEvent) begin ClearErrorBanner; end);
  Listen(El('btn-save-style'), 'click', procedure(AE: TJSEvent) begin SaveResultAsStyle; end);
  Listen(El('btn-blend-generate'), 'click', procedure(AE: TJSEvent) begin StartBlendGenerate; end);

  Listen(El('learn-duration'), 'change', procedure(AE: TJSEvent)
  begin
    if El('learn-duration-custom-wrap') <> nil then
    begin
      if SelectEl('learn-duration').value = 'custom' then
        El('learn-duration-custom-wrap').removeAttribute('hidden')
      else
        El('learn-duration-custom-wrap').setAttribute('hidden', 'hidden');
    end;
  end);

  Listen(El('style-gen-duration'), 'change', procedure(AE: TJSEvent)
  begin
    if El('style-gen-duration-custom-wrap') <> nil then
    begin
      if SelectEl('style-gen-duration').value = 'custom' then
        El('style-gen-duration-custom-wrap').removeAttribute('hidden')
      else
        El('style-gen-duration-custom-wrap').setAttribute('hidden', 'hidden');
    end;
  end);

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
      // One tap rates the track: save immediately (style tag / note still editable)
      if FResultJobId <> '' then
        SaveJobFitMeta;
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

  Listen(El('jobs-filter-status'), 'change', procedure(AE: TJSEvent)
  begin
    FJobsStatusFilter := SelectEl('jobs-filter-status').value;
    DrawJobsList;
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

  // Interactive 3D Multi-Graph Voxel Stage floating HUD controls
  Listen(El('btn-vox-g1'), 'click', procedure(AE: TJSEvent)
  begin
    EnsureVoxelStage;
    if FVoxelStage = nil then Exit;
    FVoxelStage.ToggleStratum(1);
    if FVoxelStage.Camera.ShowGraph1 then El('btn-vox-g1').classList.add('active')
    else El('btn-vox-g1').classList.remove('active');
  end);
  Listen(El('btn-vox-g2'), 'click', procedure(AE: TJSEvent)
  begin
    EnsureVoxelStage;
    if FVoxelStage = nil then Exit;
    if not FVoxelStage.HasGraph2 then
    begin
      SyncVoxelStratumPills;
      ShowToast('Graph 2 (Arc / Texture / Tempo Feel / FX Space) is unavailable on this track.');
      Exit;
    end;
    FVoxelStage.ToggleStratum(2);
    SyncVoxelStratumPills;
  end);
  Listen(El('btn-vox-g3'), 'click', procedure(AE: TJSEvent)
  begin
    EnsureVoxelStage;
    if FVoxelStage = nil then Exit;
    if not FVoxelStage.HasGraph3 then
    begin
      SyncVoxelStratumPills;
      ShowToast('Graph 3 (Phrase & Motif Canopy) is unavailable on this track.');
      Exit;
    end;
    FVoxelStage.ToggleStratum(3);
    SyncVoxelStratumPills;
  end);
  Listen(El('btn-vox-g4'), 'click', procedure(AE: TJSEvent)
  begin
    EnsureVoxelStage;
    if FVoxelStage = nil then Exit;
    if not FVoxelStage.HasLayer1 then
    begin
      SyncVoxelStratumPills;
      ShowToast('Layer 0/1 Macro Section Form is unavailable on this track.');
      Exit;
    end;
    FVoxelStage.ToggleStratum(4);
    SyncVoxelStratumPills;
  end);
  Listen(El('btn-vox-explode'), 'click', procedure(AE: TJSEvent)
  begin
    EnsureVoxelStage;
    if FVoxelStage = nil then Exit;
    FVoxelStage.ToggleExplode;
    if FVoxelStage.Camera.TargetExplode01 > 0.5 then El('btn-vox-explode').classList.add('active')
    else El('btn-vox-explode').classList.remove('active');
  end);
  Listen(El('btn-vox-mode'), 'click', procedure(AE: TJSEvent)
  begin
    EnsureVoxelStage;
    if FVoxelStage <> nil then FVoxelStage.ToggleDragMode;
  end);
  Listen(El('btn-vox-follow'), 'click', procedure(AE: TJSEvent)
  begin
    EnsureVoxelStage;
    if FVoxelStage <> nil then FVoxelStage.ToggleFollowPlayhead;
  end);
  Listen(El('btn-vox-reset'), 'click', procedure(AE: TJSEvent)
  begin
    EnsureVoxelStage;
    if FVoxelStage <> nil then FVoxelStage.ResetCamera;
  end);
  Listen(El('btn-vox-pop-close'), 'click', procedure(AE: TJSEvent)
  begin
    if FVoxelStage <> nil then FVoxelStage.ClearSelection
    else if El('voxel-popover') <> nil then El('voxel-popover').setAttribute('hidden', 'hidden');
  end);
  Listen(El('btn-vox-resolve'), 'click', procedure(AE: TJSEvent)
  begin
    StartMultiGraphResolve;
  end);
  Listen(El('btn-vox-clear-pins'), 'click', procedure(AE: TJSEvent)
  begin
    ResetMultiGraphPins(True);
    DrawXRayViews;
    ShowToast('Cleared all multi-graph pins & style donors.');
  end);
  Listen(El('btn-vox-prev-bar'), 'click', procedure(AE: TJSEvent)
  begin
    EnsureVoxelStage;
    if FVoxelStage <> nil then FVoxelStage.StepByCells(-8);
  end);
  Listen(El('btn-vox-prev-step'), 'click', procedure(AE: TJSEvent)
  begin
    EnsureVoxelStage;
    if FVoxelStage <> nil then FVoxelStage.StepByCells(-1);
  end);
  Listen(El('btn-vox-play'), 'click', procedure(AE: TJSEvent)
  var
    LTarget: String;
  begin
    LTarget := ActiveXRayTargetId;
    if (LTarget <> '') and (LTarget <> FResultJobId) then
      ShowJobResult(LTarget, False, True)
    else
      ToggleNowPlayingPlay;
  end);
  Listen(El('btn-vox-next-step'), 'click', procedure(AE: TJSEvent)
  begin
    EnsureVoxelStage;
    if FVoxelStage <> nil then FVoxelStage.StepByCells(1);
  end);
  Listen(El('btn-vox-next-bar'), 'click', procedure(AE: TJSEvent)
  begin
    EnsureVoxelStage;
    if FVoxelStage <> nil then FVoxelStage.StepByCells(8);
  end);
  Listen(El('voxel-scrub'), 'pointerdown', procedure(AE: TJSEvent) begin FVoxelScrubbing := True; end);
  Listen(El('voxel-scrub'), 'mousedown', procedure(AE: TJSEvent) begin FVoxelScrubbing := True; end);
  Listen(El('voxel-scrub'), 'touchstart', procedure(AE: TJSEvent) begin FVoxelScrubbing := True; end);
  Listen(El('voxel-scrub'), 'input', procedure(AE: TJSEvent)
  begin
    EnsureVoxelStage;
    if FVoxelStage <> nil then
      FVoxelStage.SeekToFraction(StrToFloatDef(InputEl('voxel-scrub').value, 0) / 1000.0);
  end);
  Listen(El('voxel-scrub'), 'change', procedure(AE: TJSEvent)
  begin
    EnsureVoxelStage;
    if FVoxelStage <> nil then
      FVoxelStage.SeekToFraction(StrToFloatDef(InputEl('voxel-scrub').value, 0) / 1000.0);
    FVoxelScrubbing := False;
  end);

  // Non-Destructive Mastering Tool & Loudness-Matched A/B Controls (v33)
  Listen(El('btn-master-ab-orig'), 'click', procedure(AE: TJSEvent) begin PlayMasterVersion('', True); end);
  Listen(El('btn-stems-ver-orig'), 'click', procedure(AE: TJSEvent) begin PlayMasterVersion('', True); end);
  Listen(El('btn-master-ab-master'), 'click', procedure(AE: TJSEvent)
  begin
    if FSelectedMasterId <> '' then PlayMasterVersion(FSelectedMasterId, True);
  end);
  Listen(El('btn-stems-ver-master'), 'click', procedure(AE: TJSEvent)
  begin
    if FSelectedMasterId <> '' then PlayMasterVersion(FSelectedMasterId, True);
  end);
  Listen(El('master-match-lufs'), 'change', procedure(AE: TJSEvent)
  begin
    FMasterMatchLoudness := InputEl('master-match-lufs').checked;
    SyncMasterLoudnessGain;
  end);
  Listen(El('master-preset-select'), 'change', procedure(AE: TJSEvent)
  begin
    SyncMasterPresetSliders(SelectEl('master-preset-select').value);
  end);
  Listen(El('btn-master-run'), 'click', procedure(AE: TJSEvent) begin StartTrackMasterAsync; end);
  for I := 0 to 10 do
  begin
    case I of
      0: Listen(El('master-target-lufs'), 'input', procedure(AE: TJSEvent) begin FMasterCustomDirty := True; if SelectEl('master-preset-select') <> nil then SelectEl('master-preset-select').value := 'custom'; SyncMasterSliderLabels; end);
      1: Listen(El('master-ceiling'), 'input', procedure(AE: TJSEvent) begin FMasterCustomDirty := True; if SelectEl('master-preset-select') <> nil then SelectEl('master-preset-select').value := 'custom'; SyncMasterSliderLabels; end);
      2: Listen(El('master-low'), 'input', procedure(AE: TJSEvent) begin FMasterCustomDirty := True; if SelectEl('master-preset-select') <> nil then SelectEl('master-preset-select').value := 'custom'; SyncMasterSliderLabels; end);
      3: Listen(El('master-lowmid'), 'input', procedure(AE: TJSEvent) begin FMasterCustomDirty := True; if SelectEl('master-preset-select') <> nil then SelectEl('master-preset-select').value := 'custom'; SyncMasterSliderLabels; end);
      4: Listen(El('master-pres'), 'input', procedure(AE: TJSEvent) begin FMasterCustomDirty := True; if SelectEl('master-preset-select') <> nil then SelectEl('master-preset-select').value := 'custom'; SyncMasterSliderLabels; end);
      5: Listen(El('master-air'), 'input', procedure(AE: TJSEvent) begin FMasterCustomDirty := True; if SelectEl('master-preset-select') <> nil then SelectEl('master-preset-select').value := 'custom'; SyncMasterSliderLabels; end);
      6: Listen(El('master-glue'), 'input', procedure(AE: TJSEvent) begin FMasterCustomDirty := True; if SelectEl('master-preset-select') <> nil then SelectEl('master-preset-select').value := 'custom'; SyncMasterSliderLabels; end);
      7: Listen(El('master-warmth'), 'input', procedure(AE: TJSEvent) begin FMasterCustomDirty := True; if SelectEl('master-preset-select') <> nil then SelectEl('master-preset-select').value := 'custom'; SyncMasterSliderLabels; end);
      8: Listen(El('master-width'), 'input', procedure(AE: TJSEvent) begin FMasterCustomDirty := True; if SelectEl('master-preset-select') <> nil then SelectEl('master-preset-select').value := 'custom'; SyncMasterSliderLabels; end);
      9: Listen(El('master-mono-hz'), 'input', procedure(AE: TJSEvent) begin FMasterCustomDirty := True; if SelectEl('master-preset-select') <> nil then SelectEl('master-preset-select').value := 'custom'; SyncMasterSliderLabels; end);
      10: Listen(El('master-hpf'), 'input', procedure(AE: TJSEvent) begin FMasterCustomDirty := True; if SelectEl('master-preset-select') <> nil then SelectEl('master-preset-select').value := 'custom'; SyncMasterSliderLabels; end);
    end;
  end;
  SyncMasterSliderLabels;
end;

end.
