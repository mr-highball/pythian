(*
Copyright (c) 2026 mr-highball
SPDX-License-Identifier: LicenseRef-Pythian-NC-1.0
Pythian - noncommercial research and use with attribution.
Commercial use requires written permission. See LICENSE and NOTICE.md.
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
    FTakePosition, FSourcePosition, FParentPosition: Double;
    FLoopStart, FLoopEnd: Double;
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
    FInvalidLearnField: String;
    FLearnPopBaseSound: Boolean;

    // Active durable job polling, multi-job live queue, X-Ray inspection & Stage audition
    FActiveJobId, FBatchJobId, FLastRunsMarkup: String;
    FJobPollSeq: Integer;
    FCheckingSubmissions: Boolean;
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
    FHookEdit: TJSObject;
    FActiveScore: TJSObject;
    FStageMapScore: TJSObject;
    FStageMapVisible, FDraggingMap: Boolean;
    FScoreAttacks: TJSArray;
    FScoreAttack: Integer;
    FFitJobId, FResultMasterId: String;
    FFitSaving, FSharingAudition: Boolean;
    FAuditionOpenSeq: Integer;
    FLastAuditionHash: String;
    FListingReady, FSourceReady: Boolean;
    FConnectionLost: Boolean;
    FJobsLoadSeq: Integer;
    FInterruptedCue, FInterruptedReturn: TJSObject;
    FInterruptedOpenSeq, FInterruptedAudioSeq: Integer;
    FVisibleTab, FWorkspaceReference: String;
    FWorkspaceCue, FWorkspaceLoading: TJSObject;
    FWorkspaceSeq: Integer;
    FWorkspaceTick: Double;
    FSharedAudition: TJSObject;
    FPinReceipts: array[0..1] of TJSObject;
    FTabDrafts, FFitSaved: TJSObject;
    FFitEdited, FFitConflict: Boolean;
    FFitPlan: String;
    FComparePins: array[0..1] of TJSObject;
    FPinBusy: Boolean;
    FConfirmedPin: TJSObject;
    FLinkPins: Boolean;
    FPinSource, FPinParent: array[0..1] of Double;
    FReferenceInfo: String;
    FFitRating: String;     // 'unreviewed' | 'fits' | 'close' | 'miss'
    FJobsStyleFilter: String;
    FJobsStatusFilter: String;
    FJobsFitFilter: String;
    FJobsSearchFilter: String;
    FHistoryPage: Integer;
    FMgTrackId: String;
    FMgBarArcPins: TJSObject;
    FMgBarTexPins: TJSObject;
    FMgBarFeelPins: TJSObject;
    FMgBarFxPins: TJSObject;
    FMgBarDrumPins: TJSObject;
    FMgBarGroovePins: TJSObject;
    FBoardBar: Integer;
    FBoardJob: String;
    FMgBarVoicPins: TJSObject;
    FMgBarOrchBassPins: TJSObject;
    FMgBarOrchHarmPins: TJSObject;
    FMgBarOrchLeadPins: TJSObject;
    FMgBarOrchPercPins: TJSObject;
    FMgPhrasePins, FMgDensityPins: TJSObject;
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
    function ReadOpening(const APrefix: String; var AGraph: TJSObject): Boolean;
    function EntryMarkup(const AProduction, AScore: TJSObject): String;
    function SourceActivityMarkup(const AExtraction: TJSObject): String;
    procedure ShowSourceActivity(const AExtraction: TJSObject);
    function HookEditRange(const AIndex: Integer): TJSObject;
    function StageHookEdit(const AIndex: Integer; const AJob, APlan: String): Boolean;
    function CheckedHookEdit: Boolean;
    procedure ClearHookEdit;
    procedure ShowOpening(const APhrase: TJSObject);
    function StageOpeningReturn(const AValue: String; const ABacked: Boolean): Boolean;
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
    procedure OpenSongInpaint(const AJobId: String; const AMixer: Boolean = False);
    procedure HandleInpaintJobSubmitted(const AJobId, ARequest: String);
    procedure HandleInpaintSwitchJob(const AJobId: String);
    procedure HandleInpaintToast(const AMsg: String; const AIsError: Boolean);
    procedure HandleCollabOpenJob(const AJobId: String);
    procedure HandleCollabOpenAudition(const ASummary: TJSObject);
    procedure AuditionNotice(const AMessage: String);
    function StartWorkspace: Boolean;
    procedure CaptureWorkspace;
    procedure ConnectionLost;
    procedure ResumeConnection;
    procedure ConfirmConnection;
    function ApplyJobList(const AData: TJSObject): Boolean;
    procedure ConfirmWorkspaceAudio; async;
    procedure FinishWorkspace;
    procedure ResumeReference;
    procedure ReadAuditionLink;
    procedure ShowAuditionReceipt(const ACue: TJSObject);
    procedure OpenAudition(const ASummary: TJSObject; const ASeq: Integer; const AFromCollab: Boolean;
      const APin: Integer = -1; const AReturn: TJSObject = nil); async;
    procedure SyncComparePins(const ACanPin: Boolean);
    procedure BindComparePin(const AIndex: Integer);
    procedure CaptureComparePin(const AIndex: Integer); async;
    procedure StoreComparePin(const AIndex: Integer; const ACue: TJSObject);
    function CompareFrame(const ACue: TJSObject): Double;
    function ActiveComparePin(const ACue: TJSObject): Boolean;
    function LinkedFrame(const AFrom, ATo: TJSObject; const ASeconds: Double): Double;
    procedure RememberReferenceClocks;
    procedure BindPinLink;
    procedure ShareAudition(const ALinkOnly: Boolean); async;
    procedure PrepareReview;
    procedure SyncAuditionOffer;
    procedure SyncXRaySongHeader;
    procedure ActivateModalFocus(const AModal, AFirstFocus: TJSElement);
    procedure RestoreModalFocus;
    procedure HandleSlicerHandleKey(const AWhich: String; const AE: TJSEvent);
    procedure SeekAudioToBar(const ABarIdx: Integer);
    procedure RetryFailedJobApi(const AJobId: String; const ARequest: String = ''); async;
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
    procedure DrawActiveRoll(const APlayhead: Double);
    procedure BindRollAttacks;
    procedure LoadRollAttacks;
    procedure InspectRollAttack(const ATime: Double; const AStep: Integer; const ARow: Double = -1);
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
    function SelectedTakeAvailable: Boolean;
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
    procedure DrawJobsList(const AHistoryOnly: Boolean = False);
    procedure ShowHistoryPage(const APage: Integer);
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
    procedure OpenReperfToneRig(const ARole: Integer; const AStartFrame: Double = -1);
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
    procedure SetPlayerFilters(const AFit, ADateFilter: String);
    procedure SetPlayerFiltersOpen(const AOpen: Boolean);
    function RenderWfcArt(const ASeedKey, AGenreHint, AKindTag: String;
      out ASummary: String): String;
    procedure RerollOpenAlbumArt;
    procedure SetToolsOpen(const AOpen: Boolean; const ATab: String = '');
    procedure SwitchToolTab(const ATab: String);
    procedure SyncQueuePosition;
    procedure SyncStageScore;
    procedure SyncStageRange;
    procedure SyncStageCursor;
    procedure SyncNowPlayingHeader;
    procedure SyncPlayingUI;
    procedure SeekResult(const AFraction: Double);
    function PlayingTakeTime(const AJobId: String): Double;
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
    procedure MarkFitCue;
    procedure SyncFitEditor;
    procedure SyncListeningQuestion;
    procedure RememberPinReceipt(const AIndex: Integer);
    function TabDraft(const AKey: String): TJSObject;
    procedure StoreTabDraft(const AKey: String; const AValue: TJSObject);
    procedure UpdateQuestionDraft;
    function FitControls: TJSObject;
    procedure UpdateFitDraft;
    procedure RestoreFitDraft(const ADiscard: Boolean);
    procedure SaveJobFitMeta; async;
    procedure UpdateSlicerReadouts;

    function MakeSlicerQueueEntry(const AWholeTrack: Boolean): TQueueEntry;
    procedure RememberSlice;
    procedure RestoreSlice;
    procedure OpenTrackInSlicer(const AEntry: TJSObject; const ASlice: TJSObject = nil);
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
      const AFromLearnPopover: Boolean = False; const ABatch: Boolean = False); async;
    procedure OpenLearnStylePopover(const AAnchor: TJSElement;
      const AItems: array of TQueueEntry; const ATargetLabel: String);
    procedure HideLearnStylePopover;
    procedure LearnOptionError(const AFieldId, AMessage: String);
    procedure RenderLearnStylePopoverStyles;
    procedure UpdateLearnPopControls;
    procedure FindSavedStyleAdaptiveTimbre(const AStyleId: String;
      out AEnabled: Boolean; out APct: Integer);
    procedure SyncParentAdaptiveTimbreUI;
    procedure LearnCurrentSlicerSlice(const AAnchor: TJSElement = nil);
    procedure LearnSavedClipNow(const AClip: TJSObject; const AAnchor: TJSElement = nil);
    procedure StartStyleGenerate(const AStyleId: String; const ABlendObj: TJSObject); async;
    procedure UpdateBlendPreview;
    procedure StartBlendGenerate;
    procedure InspectStyleAncestry(const AStyleId: String); async;
    procedure StartReperform; async;
    procedure SyncReperformNoteLengths;
    procedure StartNoteLengthReperform; async;
    function PassageRequest(const AJobId: String): TJSObject;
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
    procedure DrawBarBoard(const APlan: TJSObject; const AHasFx: Boolean);
    procedure SetPhraseRolePin(const APhraseIdx: Integer; const AToken: String);
    procedure CyclePhraseRolePin(const APhraseIdx: Integer);
    procedure SyncSolveComparison;
    procedure StartMultiGraphResolve; async;
    procedure CancelActiveJob; async;
    procedure CancelJobById(const AJobId: String); async;
    procedure RenderLiveQueueBar(const AQueueJobs: TJSArray);
    procedure RecoverSubmissions; async;
    procedure WatchGeneration(const AJobId, ARequest: String);
    procedure DrawGenerations;
    procedure ChooseGeneration(const AButton: TJSElement);
    function FinishTrackedJobs(out ABatchReady: Boolean): Boolean;
    procedure PollActiveJob; async;
    procedure LoadJobXRay(const AJobId: String); async;
    procedure ShowJobResult(const AJobId: String; const ASwitchToStage: Boolean = True;
      const AAutoPlay: Boolean = False; const AAudition: TJSObject = nil);
    procedure PlayResultPart(const APart: Integer; const AAutoPlay: Boolean = False);
    procedure ToggleSoloPart(const APart: Integer);
    procedure ClearPlaybackJob;
    procedure SetPlaybackJob(const AJobId: String);
    function PrepareAudition(const ASlot: String; const AAutoPlay: Boolean): Boolean;
    procedure BindPartButton(const AButton: TJSElement);
    procedure SyncPartButtons;
    procedure SyncAuditionControls(const ASlot, ALabel: String);
    procedure RenderPhysicalModelingXRayCard(const AXRay: TJSObject);
    procedure SyncPhraseLoop;
    procedure ClearPhraseLoop;
    procedure ToggleScoreLoop(const AJobId: String; const AFirst, ALast: Integer);
    function ThemeSummary(const APhrase: TJSObject): String;
    procedure AddPhrasePlayback(const ACard: TJSElement; const AFirst, ALast, ARelated: Integer);
    procedure SyncScoreLoopButton(const AButton: TJSElement);
    procedure MarkPhraseLoop(const AEnd: Boolean);
    function RepeatPhrase(const AEnded: Boolean): Boolean;
    procedure PlayCompareSlot(const ASlot: String; const AAutoPlay: Boolean = False); async;
    procedure SaveResultAsStyle; async;
  public
    constructor Create(const APatchProvider: TLearnPatchProvider;
      const ATabSwitcher: TLearnTabSwitcher = nil);
    procedure BindMonitor;
    procedure BindPhraseMatch(const APrefix: String);
    procedure BindUI;
    procedure SetReconnectHandler(const AHandler: TLearnNotify);
    procedure SetInstrumentPicker(const APicker: TLearnInstPicker);
    procedure ReportConnectionError(const AMessage: String);
    procedure SetConnection(const AOnline: Boolean; const AToken: String);
    procedure RefreshAll; async;
    procedure TickPlayhead;
    procedure ShowToast(const AText: String; const AIsError: Boolean = False);
    procedure SwitchStageMode(const AMode: String);
    procedure SetVisibleTab(const ATab: String);
  end;

implementation

uses
  Math,
  pythian.music.articulation,
  pythian.music.blend,
  StrUtils,
  pythian.effects.catalog,
  pythian.wfc.album.art,
  pythian.studio.canvas,
  pythian.studio.progress,
  pythian.studio.audition,
  pythian.studio.workspace,
  pythian.studio.monitor,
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

  TMonitorMedia = class external name 'HTMLMediaElement' (TJSObject)
    muted: Boolean;
    volume: Double;
  end;

  TMonitorHost = class external name 'HTMLElement' (TJSHTMLElement)
    procedure moveBefore(const AChild, ABefore: TJSNode);
  end;

  TRunsDialog = class external name 'HTMLDialogElement' (TJSHTMLElement)
    open: Boolean;
    procedure showModal;
    procedure close;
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

procedure SafePlayAudio(const AAudio: TJSHTMLAudioElement); async;
var
  LP: TJSPromise;
begin
  if AAudio = nil then Exit;
  try
    LP := TLearnAudio(AAudio).play;
    if LP <> nil then await(JSValue, LP);
  except
  end;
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
begin
  Result := PlaybackClockText(ASeconds);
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
  FVisibleTab := 'library';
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
  FLoopStart := -1;
  FLoopEnd := -1;
  FResultPart := 6; // Full Mix
  FActiveCompare := 'after';
  FFitRating := 'unreviewed';
  FTabDrafts := TJSObject.new;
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
  FMgBarOrchBassPins := TJSObject.new;
  FMgBarOrchHarmPins := TJSObject.new;
  FMgBarOrchLeadPins := TJSObject.new;
  FMgBarOrchPercPins := TJSObject.new;
  FMgPhrasePins := TJSObject.new;
  FMgDensityPins := TJSObject.new;
  FMgBlendDonors := TJSArray.new;
  FMgAcDirty := False;
  FPlayerShelf := 'tracks';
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

function TStudioLearnWorkbench.ReadOpening(const APrefix: String; var AGraph: TJSObject): Boolean;
var
  D: TJSObject;
  LStart, LEnd, LReturn: Integer;
  LBreakMode, LReplies, LLayerPrefix: String;
  LRequireFigure, LGrooveEnabled, LMotifsEnabled: Boolean;
  LGroove, LMotifs: TJSHTMLInputElement;
begin
  Result := True;
  if InputEl(APrefix + '-hook') = nil then Exit;
  LReplies := SelectEl(APrefix + '-replies').value;
  LRequireFigure := (InputEl(APrefix + '-figure') <> nil) and
    InputEl(APrefix + '-figure').checked;
  LLayerPrefix := IfThen(APrefix = 'learn-pop', 'learn-layer-', 'style-layer-');
  LGroove := InputEl(LLayerPrefix + 'groove');
  LMotifs := InputEl(LLayerPrefix + 'motifs');
  LGrooveEnabled := (LGroove = nil) or LGroove.checked;
  LMotifsEnabled := (LMotifs = nil) or LMotifs.checked;
  if LRequireFigure and not InputEl(APrefix + '-hook').checked then
  begin
    if APrefix = 'learn-pop' then
      LearnOptionError(APrefix + '-hook',
        'Turn on Compose a new guitar hook and choose a focused passage.')
    else
      SetLearnStatus('Turn on Compose a new guitar hook and choose a focused passage.', True);
    Exit(False);
  end;
  if LRequireFigure and (not LGrooveEnabled or not LMotifsEnabled) then
  begin
    if APrefix = 'learn-pop' then
      LearnOptionError(IfThen(not LGrooveEnabled, 'learn-layer-groove', 'learn-layer-motifs'),
        'Enable Learned Groove and Learned Motifs, or turn off Require rhythm.')
    else
      SetLearnStatus('Enable Learned Groove and Learned Motifs, or turn off Require rhythm.', True);
    Exit(False);
  end;
  if not InputEl(APrefix + '-hook').checked then
  begin
    if LReplies = 'auto' then Exit;
    D := TJSObject.new;
    D['version'] := 1;
    D['opening'] := False;
    D['replies'] := LReplies;
    if AGraph = nil then AGraph := TJSObject.new;
    AGraph['directions'] := D;
    Exit;
  end;
  LStart := StrToIntDef(InputEl(APrefix + '-start').value, -1);
  LEnd := StrToIntDef(InputEl(APrefix + '-end').value, -1);
  if (LStart < 0) or (LEnd < 0) or (LEnd > 2147483) or
     ((LEnd <= LStart) and ((LStart <> 0) or (LEnd <> 0))) then
  begin
    if APrefix = 'learn-pop' then
      LearnOptionError(IfThen((LStart < 0) or (LStart > 2147483), 'learn-pop-start', 'learn-pop-end'),
        'Enter whole seconds with the end after the start. Set both to 0 for the full recording.')
    else
      SetLearnStatus('Use whole seconds and an end after the start, or two zeros for the whole recording.', True);
    Exit(False);
  end;
  if LRequireFigure and (LEnd <= LStart) then
  begin
    if APrefix = 'learn-pop' then
      LearnOptionError(APrefix + '-end',
        'Choose a focused passage with a nonzero end. 0–0 is only for a suggested opening.')
    else
      SetLearnStatus('Choose a focused passage with a nonzero end. 0–0 is only for a suggested opening.', True);
    Exit(False);
  end;
  if ((SelectEl(APrefix + '-returns').value = 'vary') or
      (SelectEl(APrefix + '-returns').value = 'vary-pin')) and
     (not LGrooveEnabled or not LMotifsEnabled) then
  begin
    if APrefix = 'learn-pop' then
      LearnOptionError(IfThen(not LGrooveEnabled, 'learn-layer-groove', 'learn-layer-motifs'),
        'Enable Learned Groove and Learned Motifs to vary a return.')
    else
      SetLearnStatus('Enable Learned Groove and Learned Motifs to vary a return.', True);
    Exit(False);
  end;
  if ((SelectEl(APrefix + '-returns').value = 'vary') or
      (SelectEl(APrefix + '-returns').value = 'vary-pin')) and
     (SelectEl(APrefix + '-contour').value = 'free') then
  begin
    if APrefix = 'learn-pop' then
      LearnOptionError(APrefix + '-contour',
        'Choose Follow the line to vary a return, or use an unchanged return option.')
    else
      SetLearnStatus('Choose Follow the line to vary a return, or use an unchanged return option.', True);
    Exit(False);
  end;
  D := TJSObject.new;
  D['version'] := 1;
  D['replies'] := LReplies;
  if LRequireFigure then D['require_figure'] := True;
  D['focus_start_ms'] := LStart * 1000;
  D['focus_end_ms'] := LEnd * 1000;
  D['prefer_bass_accents'] := InputEl(APrefix + '-follow').checked;
  D['follow_contour'] := SelectEl(APrefix + '-contour').value <> 'free';
  D['follow_pairs'] := SelectEl(APrefix + '-contour').value = 'pairs';
  LBreakMode := SelectEl(APrefix + '-breaks').value;
  D['follow_breaks'] := LBreakMode <> 'off';
  if LBreakMode = 'require' then
    D['require_breaks'] := True;
  D['wait_for_guitar'] := InputEl(APrefix + '-wait').checked;
  D['phrase_end_step'] := StrToIntDef(SelectEl(APrefix + '-boundary').value, 0);
  case SelectEl(APrefix + '-returns').value of
    'off': D['return_bar'] := -1;
    'vary': D['develop_answer'] := True;
    'pin', 'vary-pin':
      begin
        if SelectEl(APrefix + '-returns').value = 'vary-pin' then
          D['develop_answer'] := True;
        LReturn := StrToIntDef(InputEl(APrefix + '-bar').value, 0);
        if (LReturn < 3) or (LReturn mod 2 = 0) then
        begin
          if APrefix = 'learn-pop' then
            LearnOptionError('learn-pop-bar', 'Choose an odd bar from 3 onward for the hook to return.')
          else
            SetLearnStatus('Choose an odd bar from 3 onward so the hook starts on a phrase boundary.', True);
          Exit(False);
        end;
        D['return_bar'] := LReturn;
      end;
  end;
  if AGraph = nil then AGraph := TJSObject.new;
  AGraph['directions'] := D;
end;

function LeadEntryStrip(const AScore: TJSObject; const ABars: TJSArray;
  const AFirst, ALast, ACount: Integer): String;
var
  LFrames, LEntries, LPoint, LJoined: TJSArray;
  LBar: TJSObject;
  LRate, LStart, LEnd, LAt, LPrevious: Double;
  B, J, X, LVelocity, LHeight, LStepWidth, LMarkCount: Integer;
  LGrid, LMarks, LLabel, LText, LTrace, LTraces, LHint, LArcs: String;
  LPrevX, LJoinIndex, LLastPitch: Integer;

  function PlayedNotes(const ABar: TJSObject; const AIndex: Integer): String;
  var
    LRows, LNotes: TJSArray;
    K, P, LFrom, LDelta: Integer;
    LNames: String;
  begin
    Result := '';
    LFrom := LLastPitch;
    LLastPitch := -1;
    if not isArray(ABar['pitches']) then Exit;
    LRows := TJSArray(ABar['pitches']);
    if (LRows.length <> LEntries.length) or not isArray(LRows[AIndex]) then Exit;
    LNotes := TJSArray(LRows[AIndex]);
    if LNotes.length = 0 then Exit;
    LNames := '';
    for K := 0 to LNotes.length - 1 do
    begin
      if not isNumber(LNotes[K]) or (Double(LNotes[K]) < 0) or
         (Double(LNotes[K]) > 127) or (Frac(Double(LNotes[K])) <> 0) then Exit;
      P := Trunc(Double(LNotes[K]));
      if K > 0 then LNames := LNames + ' + ';
      LNames := LNames + MidiNoteName(P);
    end;
    Result := LNames + #10;
    if LNotes.length <> 1 then Exit;
    LLastPitch := P;
    if LFrom < 0 then Exit;
    LDelta := P - LFrom;
    Result := LNames + ' · ';
    case Abs(LDelta) of
      0: Result := Result + 'Same note';
      12: Result := Result + IfThen(LDelta > 0, 'Up an octave', 'Down an octave');
    else
      Result := Result + IfThen(LDelta > 0, 'Up ', 'Down ') + IntToStr(Abs(LDelta)) +
        IfThen(Abs(LDelta) = 1, ' semitone', ' semitones');
    end;
    Result := Result + #10;
  end;

  function JoinEntries(const ABar: TJSObject): TJSArray;
  var
    K, LLast: Integer;
    LRows: TJSArray;
  begin
    Result := nil;
    if not isArray(ABar['join_entries']) then Exit;
    LRows := TJSArray(ABar['join_entries']);
    if LRows.length <> JNum(ABar, 'join_requests', -1) then Exit;
    LLast := -1;
    for K := 0 to LRows.length - 1 do
    begin
      if not isNumber(LRows[K]) or (Double(LRows[K]) <= LLast) or
         (Double(LRows[K]) >= LEntries.length) or (Frac(Double(LRows[K])) <> 0) then Exit;
      LLast := Trunc(Double(LRows[K]));
    end;
    Result := LRows;
  end;

  function ToneSegment(const LCurve: TMusicToneCurve; const ACaption: String;
    const LMaxHz: Integer): String;
  var
    I, LX, LY, LLeft, LRight: Integer;
    LPath, LValues, LDots: String;

    function YAt(const AHz: Double): Integer;
    begin
      Result := 35 - Round(30 * AHz / LMaxHz);
    end;

  begin
    LPath := '';
    LDots := '';
    LValues := '';
    for I := 0 to High(LCurve) do
    begin
      if I > 0 then LValues := LValues + ' · ';
      if LCurve[I] = 0 then
      begin
        LValues := LValues + '—';
        Continue;
      end;
      LValues := LValues + IntToStr(LCurve[I]);
      LX := 18 + I * 36;
      LY := YAt(LCurve[I]);
      { Stop at a missing third. At a shared boundary, draw the same
        interpolated center that drives the physical player. }
      LLeft := LY;
      LRight := LY;
      if (I > 0) and (LCurve[I - 1] <> 0) then
        LLeft := YAt(MusicToneCenter(LCurve, I / 3));
      if (I < High(LCurve)) and (LCurve[I + 1] <> 0) then
        LRight := YAt(MusicToneCenter(LCurve, (I + 1) / 3));
      LPath := LPath + 'M' + IntToStr(LX - 18) + ' ' + IntToStr(LLeft) +
        'L' + IntToStr(LX) + ' ' + IntToStr(LY) + 'L' + IntToStr(LX + 18) + ' ' + IntToStr(LRight);
      LDots := LDots + '<circle cx="' + IntToStr(LX) + '" cy="' + IntToStr(LY) + '" r="2.5"/>';
    end;
    Result := '<span class="lead-tone-step"><svg viewBox="0 0 108 40" aria-hidden="true">' +
      '<path d="' + LPath + '"/>' + LDots + '</svg><span>' +
      ACaption + '<br>' + LValues + ' Hz</span></span>';
  end;

  function ToneTrace(const ABar: TJSObject; const AEntry, AIndex: Integer): String;
  var
    LSegments: array of record
      Curve: TMusicToneCurve;
      Caption: String;
    end;
    LRows, LRow: TJSArray;
    LKey: String;
    I, LMaxHz: Integer;
    LPreviousAt: Double;

    function Rows(const AName: String): TJSArray;
    begin
      Result := nil;
      if isObject(ABar[AName]) and isArray(TJSObject(ABar[AName])[LKey]) then
        Result := TJSArray(TJSObject(ABar[AName])[LKey]);
    end;

    procedure AddSegment(const ARow: TJSArray; const AOffset: Integer; const ACaption: String);
    var
      K, N: Integer;
      LCurve: TMusicToneCurve;
      V: Double;
    begin
      if (ARow = nil) or (ARow.length <> AOffset + Length(LCurve)) then Exit;
      for K := 0 to High(LCurve) do
      begin
        if not isNumber(ARow[K + AOffset]) then Exit;
        V := Double(ARow[K + AOffset]);
        if (Frac(V) <> 0) or ((V <> 0) and ((V < 70) or (V > 3100))) then Exit;
        LCurve[K] := Trunc(V);
      end;
      if not HasMusicTone(LCurve) then Exit;
      for K := 0 to High(LCurve) do LMaxHz := Max(LMaxHz, LCurve[K]);
      N := Length(LSegments);
      SetLength(LSegments, N + 1);
      LSegments[N].Curve := LCurve;
      LSegments[N].Caption := ACaption;
    end;
  begin
    Result := '';
    LKey := IntToStr(AEntry);
    LSegments := nil;
    LMaxHz := 0;
    AddSegment(Rows('tone_hz'), 0, 'Tone estimate');
    LRows := Rows('held_tone_hz');
    LPreviousAt := LAt;
    if LRows <> nil then
      for I := 0 to LRows.length - 1 do
      begin
        if not isArray(LRows[I]) then Continue;
        LRow := TJSArray(LRows[I]);
        if (LRow.length <> 4) or not isNumber(LRow[0]) or
           (Frac(Double(LRow[0])) <> 0) or (Double(LRow[0]) <= LPreviousAt) or
           (Double(LRow[0]) >= Double(LFrames[LFrames.length - 1])) then Continue;
        LPreviousAt := Double(LRow[0]);
        AddSegment(LRow, 1, 'Held +' + IntToStr(Round(1000 * (LPreviousAt - LAt) / LRate)) + #160'ms');
      end;
    if LMaxHz = 0 then Exit;
    { The plots for a single note share a frequency scale. Each row
      describes a new measurement, without adding a second pick. }
    Result := '<span class="lead-tone" data-at="' + IntToStr(AIndex) + '" hidden>';
    for I := 0 to High(LSegments) do
      Result := Result + ToneSegment(LSegments[I].Curve, LSegments[I].Caption, LMaxHz);
    Result := Result + '</span>';
  end;

  function PitchTrace(const ABar: TJSObject; const AEntry, AIndex: Integer): String;
  var
    LCurves: TJSObject;
    LCurve: TJSArray;
    I, C, LLow, LHigh, LScale: Integer;
    LPath, LValues: String;

    function Signed(const AValue: Integer): String;
    begin
      Result := IntToStr(AValue);
      if AValue > 0 then Result := '+' + Result;
    end;
  begin
    Result := '';
    if not isObject(ABar['pitch_cents']) then Exit;
    LCurves := TJSObject(ABar['pitch_cents']);
    if not isArray(LCurves[IntToStr(AEntry)]) then Exit;
    LCurve := TJSArray(LCurves[IntToStr(AEntry)]);
    if LCurve.length <> 5 then Exit;
    LLow := 0;
    LHigh := 0;
    LValues := '';
    for I := 0 to 4 do
    begin
      if not isNumber(LCurve[I]) or (Abs(Double(LCurve[I])) > 100) then Exit;
      C := Trunc(Double(LCurve[I]));
      LLow := Min(C, LLow);
      LHigh := Max(C, LHigh);
      if I > 0 then LValues := LValues + ', ';
      LValues := LValues + Signed(C);
    end;
    if LHigh = LLow then Exit;
    LScale := Max(20, Max(-LLow, LHigh));
    LPath := '';
    for I := 0 to 4 do
      LPath := LPath + IntToStr(6 + 24 * I) + ',' +
        IntToStr(20 - Round(16 * Double(LCurve[I]) / LScale)) + ' ';
    Result := '<span class="lead-bend" data-at="' + IntToStr(AIndex) +
      '" hidden><svg viewBox="0 0 108 40" role="img" aria-label="Estimated pitch in cents, ' +
      LValues + '"><title>' + LValues + ' cents</title><path d="M0 20H108"/>' +
      '<polyline points="' + LPath + '"/></svg><span>Pitch estimate<br>' +
      Signed(LLow) + ' to ' + Signed(LHigh) + ' cents</span></span>';
  end;
begin
  Result := '';
  if (ACount <= 0) or (ALast > AFirst + 1) or not isArray(AScore['bar_frames']) then Exit;
  LFrames := TJSArray(AScore['bar_frames']);
  LRate := JNum(AScore, 'sample_rate', 0);
  if (LRate <= 0) or (ALast + 1 >= LFrames.length) then Exit;
  LStepWidth := 48 div (ALast - AFirst + 1);
  LPrevious := -1;
  LGrid := '';
  LMarks := '';
  LTraces := '';
  LArcs := '';
  LPrevX := -1;
  LText := 'Lead timing. Taller marks show stronger attacks.';
  LMarkCount := 0;
  LLastPitch := -1;
  for B := AFirst to ALast do
  begin
    if not isNumber(LFrames[B]) or not isNumber(LFrames[B+1]) then Exit;
    LStart := Double(LFrames[B]);
    LEnd := Double(LFrames[B+1]);
    LBar := TJSObject(ABars[B]);
    if (LStart < 0) or (LEnd <= LStart) or not isArray(LBar['entries']) then Exit;
    LEntries := TJSArray(LBar['entries']);
    if LEntries.length <> JNum(LBar, 'attacks', -1) then Exit;
    LJoined := JoinEntries(LBar);
    LJoinIndex := 0;
    for J := 0 to 7 do
    begin
      X := ((B - AFirst) * 8 + J) * LStepWidth;
      LGrid := LGrid + 'M' + IntToStr(X) + ' 2v36';
    end;
    for J := 0 to LEntries.length - 1 do
    begin
      if not isArray(LEntries[J]) then Exit;
      LPoint := TJSArray(LEntries[J]);
      if (LPoint.length <> 2) or not isNumber(LPoint[0]) or not isNumber(LPoint[1]) then Exit;
      LAt := Double(LPoint[0]);
      LVelocity := Trunc(Double(LPoint[1]));
      if (LAt < LStart) or (LAt >= LEnd) or (LAt <= LPrevious) or
         (LVelocity < 1) or (LVelocity > 127) then Exit;
      LPrevious := LAt;
      X := Round(8 * LStepWidth * (B - AFirst + (LAt - LStart) / (LEnd - LStart)));
      LHeight := 5 + Round(30 * LVelocity / 127);
      LLabel := PlayedNotes(LBar, J) + 'Bar ' + IntToStr(B + 1) + ' + ' +
        IntToStr(Round(1000 * (LAt - LStart) / LRate)) + #160'ms, velocity'#160 + IntToStr(LVelocity);
      if (LJoined <> nil) and (LJoinIndex < LJoined.length) and
         (Integer(LJoined[LJoinIndex]) = J) then
      begin
        Inc(LJoinIndex);
        LLabel := LLabel + ' · Join requested';
        if LPrevX >= 0 then
          LArcs := LArcs + 'M' + IntToStr(LPrevX) + ' 40Q' +
            IntToStr((LPrevX + X) div 2) + ' 54 ' + IntToStr(X) + ' 40';
      end;
      LPrevX := X;
      LText := LText + ' ' + LLabel + '.';
      LTrace := PitchTrace(LBar, J, LMarkCount);
      if LTrace <> '' then
      begin
        LTraces := LTraces + LTrace;
        LMarks := LMarks + '<circle cx="' + IntToStr(X) + '" cy="4" r="2.2"/>';
      end;
      LTraces := LTraces + ToneTrace(LBar, J, LMarkCount);
      LMarks := LMarks + '<rect data-frame="' + IntToStr(Trunc(LAt)) + '" x="' + IntToStr(X - 2) + '" y="' + IntToStr(38 - LHeight) +
        '" width="4" height="' + IntToStr(LHeight) + '" rx="1"><title>' + LLabel + '</title></rect>';
      Inc(LMarkCount);
    end;
  end;
  if LMarkCount <> ACount then Exit;
  if ALast > AFirst then LGrid := LGrid + 'M190 0h4v40h-4z';
  LHint := 'Cue a mark or step with ← →';
  if Pos('class="lead-bend"', LTraces) > 0 then LHint := 'Cue a mark · violet dots show pitch motion'
  else if LTraces <> '' then LHint := 'Cue a mark to inspect tone estimates';
  if LArcs <> '' then
    LMarks := LMarks + '<path class="lead-joins" d="' + LArcs +
      '"><title>Arcs show requests to connect notes. The player checks reach and timing.</title></path>';
  Result := '<button type="button" class="lead-cue" aria-label="Cue the nearest lead attack. ' +
    'Use left or right to step through the notes. Taller marks mean stronger attacks.">' +
    '<svg class="lead-entries" viewBox="-3 0 390 ' + IfThen(LArcs <> '', '50', '40') +
    '" role="img" aria-label="' +
    LText + '"><path d="' + LGrid + '"/>' + LMarks + '</svg></button>' +
    '<span class="lead-stepper">' +
    '<button type="button" class="lead-prev" aria-label="Previous lead attack" hidden>←</button>' +
    '<span class="lead-position" aria-live="polite">' + LHint + '</span>' +
    '<button type="button" class="lead-next" aria-label="Next lead attack" hidden>→</button>' +
    '</span>' + LTraces +
    '<button type="button" class="lead-audition btn btn-sm" hidden>Try lead tone here</button>';
end;

function LeadPerformanceSummary(const APhrase, AXRay: TJSObject; out AHasStrip: Boolean): String;
var
  LStrip: String;
  LScore, LBar: TJSObject;
  LBars: TJSArray;
  I, LFirst, LLast, LAttacks, LJoins, LTones, A, J: Integer;
begin
  AHasStrip := False;
  Result := '';
  if (AXRay = nil) or not isObject(AXRay['score']) then Exit;
  LScore := TJSObject(AXRay['score']);
  if not isArray(LScore['lead_by_bar']) then Exit;
  LBars := TJSArray(LScore['lead_by_bar']);
  LFirst := Trunc(JNum(APhrase, 'start_bar', -1));
  LLast := Trunc(JNum(APhrase, 'end_bar', -1));
  if (LFirst < 0) or (LLast < LFirst) or (LLast >= LBars.length) then Exit;
  LAttacks := 0;
  LJoins := 0;
  LTones := 0;
  for I := LFirst to LLast do
  begin
    if not isObject(LBars[I]) then Exit;
    LBar := TJSObject(LBars[I]);
    A := Trunc(JNum(LBar, 'attacks', -1));
    J := Trunc(JNum(LBar, 'join_requests', -1));
    if (A < 0) or (J < 0) or (J > A) then Exit;
    Inc(LAttacks, A);
    Inc(LJoins, J);
    Inc(LTones, Trunc(JNum(LBar, 'tone_attacks', 0)));
  end;
  LStrip := LeadEntryStrip(LScore, LBars, LFirst, LLast, LAttacks);
  AHasStrip := LStrip <> '';
  Result := '<p class="lead-performance"><strong>Lead attacks · ' +
    IntToStr(LAttacks) + '</strong>' + LStrip;
  if LJoins > 0 then
  begin
    Result := Result + 'Requested joins · ' + IntToStr(LJoins);
    if Pos('class="lead-joins"', LStrip) > 0 then
      Result := Result + ' · Gold arcs';
  end;
  if (LTones > 0) and (LTones <= LAttacks) then
    Result := Result + IfThen(LJoins > 0, '<br>', '') + 'Measured tone · ' +
      IntToStr(LTones) + ' of ' + IntToStr(LAttacks);
  Result := Result + '</p>';
end;

function ThemePitchSummary(const APhrase, AXRay: TJSObject): String;
var
  LScore, LRow: TJSObject;
  LRows, LReference, LPlayed: TJSArray;
  LIndex, LAnchor, LCount, LMatches, LLow, LHigh, I, J, P: Integer;
  LPath, LMarks, LText, LStatus: String;

  function HeightOf(const ADistance: Integer): String;
  begin
    Result := IntToStr(10 + Round((LHigh - ADistance) * 76 / (LHigh - LLow)));
  end;

  procedure Plot(const ANotes: TJSArray; const AName, AClass, ARadius: String);
  var
    S, D: Integer;
    X, Y, LCommand, LDescription: String;
  begin
    LCommand := 'M';
    LPath := '';
    for S := 0 to 15 do
    begin
      if Integer(ANotes[S]) < 0 then
      begin
        LCommand := 'M';
        Continue;
      end;
      D := Integer(ANotes[S]) - Integer(ANotes[LAnchor]);
      X := IntToStr(12 + 24 * S);
      Y := HeightOf(D);
      LDescription := AName + ', step ' + IntToStr(S + 1) + ', ' + IntToStr(D) +
        ' semitones from the first shared note';
      LPath := LPath + LCommand + X + ' ' + Y;
      LCommand := 'L';
      LMarks := LMarks + '<circle class="' + AClass + '" cx="' + X +
        '" cy="' + Y + '" r="' + ARadius + '"><title>' + LDescription + '</title></circle>';
      LText := LText + '. ' + LDescription;
    end;
    LMarks := '<path class="' + AClass + '" d="' + LPath + '"/>' + LMarks;
  end;

begin
  Result := '';
  if (AXRay = nil) or not isObject(AXRay['score']) then Exit;
  LScore := TJSObject(AXRay['score']);
  if not isArray(LScore['theme_pitches']) then Exit;
  LRows := TJSArray(LScore['theme_pitches']);
  LIndex := Trunc(JNum(APhrase, 'phrase', -1));
  if (LIndex < 0) or (LIndex >= LRows.length) or not isObject(LRows[LIndex]) then Exit;
  LRow := TJSObject(LRows[LIndex]);
  if not isArray(LRow['reference']) or not isArray(LRow['performed']) then Exit;
  LReference := TJSArray(LRow['reference']);
  LPlayed := TJSArray(LRow['performed']);
  LAnchor := Trunc(JNum(LRow, 'anchor_step', -1));
  LCount := Trunc(JNum(LRow, 'shared_steps', 0)) - 1;
  LMatches := Trunc(JNum(LRow, 'matching_intervals', -1));
  if (LReference.length <> 16) or (LPlayed.length <> 16) or
     (LAnchor < 0) or (LAnchor > 15) or (LCount < 1) or (LCount > 15) or
     (LMatches < 0) or (LMatches > LCount) then Exit;

  LLow := -1;
  LHigh := 1;
  for J := 0 to 1 do
  begin
    if J = 0 then LRows := LReference else LRows := LPlayed;
    if not isNumber(LRows[LAnchor]) or (Integer(LRows[LAnchor]) < 0) then Exit;
    for I := 0 to 15 do
    begin
      if not isNumber(LRows[I]) then Exit;
      P := Integer(LRows[I]);
      if (P < -1) or (P > 127) then Exit;
      if P < 0 then Continue;
      Dec(P, Integer(LRows[LAnchor]));
      LLow := Min(LLow, P);
      LHigh := Max(LHigh, P);
    end;
  end;
  if LCount = 1 then
  begin
    if LMatches = 1 then LStatus := 'One matching interval'
    else LStatus := 'One differing interval';
  end
  else LStatus := IntToStr(LMatches) + ' of ' + IntToStr(LCount) + ' intervals match';
  LText := LStatus;
  LMarks := '';
  Plot(LReference, 'Recording estimate', 'pitch-source', '8');
  Plot(LPlayed, 'Played', 'pitch-played', '4');
  Result := '<div class="theme-pitches"><strong>Pitch contour · ' + LStatus +
    '</strong><svg viewBox="0 0 384 96" role="img" aria-label="' + LText +
    '"><path class="pitch-grid" d="M0 ' + HeightOf(0) + 'H384 M192 0V96"/>' +
    LMarks + '</svg><span class="pitch-source">○ Recording estimate</span> · ' +
    '<span class="pitch-played">● Played</span><br>First attack per step. ' +
    'Aligned at the first shared note. Octaves count.</div>';
end;

function PhraseDensityLabel(const AToken: String): String; forward;

function ThemeLineSummary(const APhrase, AMotif: TJSObject; const ASounding: Integer): String;
var
  LPlan, LTurn: TJSObject;
  LSteps, LAccents, LActions, LAnchors, LTurns, LOptions, LReturns: TJSArray;
  I, LLimit, LCount: Integer;
  LStrip, LKind, LLabel, LLinks, LReading, LChoice: String;
begin
  Result := '';
  if not isObject(APhrase['theme_line']) then Exit;
  LPlan := TJSObject(APhrase['theme_line']);
  if not isArray(LPlan['selected_steps']) or not isArray(LPlan['backing_accents']) then Exit;
  LSteps := TJSArray(LPlan['selected_steps']);
  LAccents := TJSArray(LPlan['backing_accents']);
  LAnchors := nil;
  LLinks := '';
  if isArray(LPlan['bass_anchors']) then LAnchors := TJSArray(LPlan['bass_anchors']);
  LReading := '';
  LTurns := nil;
  if (LAnchors <> nil) and isObject(LPlan['turn']) then
  begin
    LTurn := TJSObject(LPlan['turn']);
    if isArray(LTurn['steps']) and isArray(LTurn['octave_choices']) and
       isArray(LTurn['returns']) then
    begin
      LTurns := TJSArray(LTurn['steps']);
      LOptions := TJSArray(LTurn['octave_choices']);
      LReturns := TJSArray(LTurn['returns']);
    end;
  end;
  LLimit := Trunc(JNum(LPlan, 'step_budget', 0));
  if (LSteps.length = 0) or (LLimit < LSteps.length) or (LLimit > 16) then Exit;
  LActions := nil;
  if (ASounding > 0) and (AMotif <> nil) and isArray(AMotif['actions']) then
  begin
    LActions := TJSArray(AMotif['actions']);
    if LActions.length <> 16 then LActions := nil
    else
    begin
      LCount := 0;
      for I := 0 to 15 do
      begin
        if not isNumber(LActions[I]) or not (Integer(LActions[I]) in [0..2]) then
        begin
          LActions := nil;
          Break;
        end;
        if Integer(LActions[I]) <> 0 then Inc(LCount);
      end;
      if LCount <> ASounding then LActions := nil;
    end;
  end;
  LStrip := '';
  for I := 0 to 15 do
  begin
    LKind := '';
    LLabel := 'Step ' + IntToStr(I + 1);
    if LSteps.indexOf(I) >= 0 then
    begin
      LKind := 'single';
      LLabel := LLabel + ', lead';
    end
    else LLabel := LLabel + ', rest';
    if LActions <> nil then
      if Integer(LActions[I]) <> 0 then
      begin
        LKind := LKind + ' theme-source';
        LLabel := LLabel + ', recorded sound';
      end
      else LLabel := LLabel + ', recorded rest';
    if LAccents.indexOf(I) >= 0 then
    begin
      LKind := LKind + ' theme-accent';
      LLabel := LLabel + ', backing accent';
      if (LAnchors <> nil) and (LAnchors.indexOf(I) >= 0) and (LSteps.indexOf(I) >= 0) then
      begin
        LKind := LKind + ' theme-bass';
        LLabel := LLabel + ', lead follows the bass note, possibly in another octave';
        if LLinks <> '' then LLinks := LLinks + ', ';
        LLinks := LLinks + IntToStr(I + 1);
      end;
    end;
    if (LTurns <> nil) and (LTurns.indexOf(I) >= 0) and (LSteps.indexOf(I) >= 0) then
    begin
      LLabel := LLabel + ', lead turn over a held chord';
      if (I > 0) and (LOptions.indexOf(I) >= 0) and
         (LTurns.indexOf(I - 1) >= 0) and (LSteps.indexOf(I - 1) >= 0) then
      begin
        if LReturns.indexOf(I) >= 0 then LChoice := 'a return to the earlier pitch'
        else LChoice := 'the estimated octave leap';
        LLabel := LLabel + ', WFC chose ' + LChoice;
        LReading := LReading + ' On step ' + IntToStr(I + 1) + ', WFC chose ' + LChoice + '.';
      end;
    end;
    LStrip := LStrip + '<i class="' + LKind + '" role="img" aria-label="' + LLabel +
      '" title="' + LLabel + '"></i>';
  end;
  Result := '<strong>Lead plan · ' + IntToStr(LSteps.length) + ' of ' + IntToStr(LLimit) +
    ' steps used</strong><div class="reply-map theme-map">' + LStrip + '</div>' +
    '<span class="theme-legend"><span>Lead and holds</span>';
  if LActions <> nil then
    Result := Result + '<span class="recorded">Recording estimate · ' + IntToStr(ASounding) + ' steps</span>';
  if LAccents.length > 0 then
    Result := Result + '<span class="accent">Backing accents</span>';
  if LLinks <> '' then
    Result := Result + '<span class="bass">Bass link · steps ' + LLinks + '</span>';
  Result := Result + '</span>';
  if LLinks <> '' then
  begin
    Result := Result + 'The lead follows the bass note on these steps. Octaves can differ.';
    if LReading <> '' then Result := Result + ' The recording leaves the octave uncertain.' + LReading;
  end;
end;

function ThemeAnswerSummary(const APhrase, AXRay: TJSObject; const AMotifs: TJSArray): String;
var
  LPlan, LAnswer, LRow, LScore: TJSObject;
  LNotes, LSteps, LFigures, LBars: TJSArray;
  I, J, N, LJoin, LBar, LFirst, LSlot, LExample, LOffset, LChoices, LLo, LHi, X, Y: Integer;
  LLine, LTurn, LDots, LPoint, LDetail, LDetails: String;

  function Index(const AValue: JSValue; const AMin, AMax: Integer): Integer;
  begin
    Result := -1;
    if isNumber(AValue) and (Double(AValue) >= AMin) and (Double(AValue) <= AMax) and
       (Frac(Double(AValue)) = 0) then Result := Trunc(Double(AValue));
  end;
begin
  Result := '';
  if (AXRay = nil) or (AMotifs = nil) or not isObject(APhrase['theme_line']) or
     not isObject(AXRay['score']) then Exit;
  LPlan := TJSObject(APhrase['theme_line']);
  if not isObject(LPlan['answer']) then Exit;
  LAnswer := TJSObject(LPlan['answer']);
  LScore := TJSObject(AXRay['score']);
  if not isArray(LAnswer['pitches']) or not isArray(LAnswer['figures']) or
     not isArray(LAnswer['steps']) or not isArray(LScore['lead_by_bar']) then Exit;
  LNotes := TJSArray(LAnswer['pitches']);
  LSteps := TJSArray(LAnswer['steps']);
  LFigures := TJSArray(LAnswer['figures']);
  LBars := TJSArray(LScore['lead_by_bar']);
  N := LNotes.length;
  if (N < 4) or (N > 24) or (LSteps.length <> N) or (LFigures.length <> N - 2) then Exit;
  LJoin := Index(LAnswer['join_at'], 3, N - 1);
  LBar := Index(APhrase['end_bar'], 1, LBars.length - 1);
  if (LJoin < 0) or (LBar < 1) or (JNum(APhrase, 'start_bar', -2) <> LBar - 1) or
     not isObject(LBars[LBar]) or not isObject(LBars[LBar - 1]) then Exit;
  LFirst := Index(TJSObject(LBars[LBar - 1])['attacks'], 1, 24);
  if (LFirst < 0) or (JNum(TJSObject(LBars[LBar]), 'attacks', 0) <> N) then Exit;
  LLo := 127;
  LHi := 0;
  J := 8;
  for I := 0 to N - 1 do
  begin
    J := Index(LSteps[I], J, 15);
    if (J < 0) or (Index(LNotes[I], 1, 127) < 0) then Exit;
    LLo := Min(LLo, Integer(LNotes[I]));
    LHi := Max(LHi, Integer(LNotes[I]));
  end;
  if LHi = LLo then Exit;
  LLine := '';
  LTurn := '';
  LDots := '';
  LDetails := '';
  for I := 0 to N - 1 do
  begin
    X := 10 + Round(280 * I / (N - 1));
    Y := 8 + Round(44 * (LHi - Integer(LNotes[I])) / (LHi - LLo));
    LPoint := IntToStr(X) + ',' + IntToStr(Y) + ' ';
    LLine := LLine + LPoint;
    if (I >= LJoin - 3) and (I <= LJoin) then LTurn := LTurn + LPoint;
    LDots := LDots + '<circle cx="' + IntToStr(X) + '" cy="' + IntToStr(Y) +
      '" r="4" data-note="' + IntToStr(LFirst + I) + '"/>';
    { Show the origin of the three notes ending here, or the first
      figure when the listener selects its first or second note. }
    J := Max(0, I - 2);
    if not isObject(LFigures[J]) then Exit;
    LRow := TJSObject(LFigures[J]);
    LSlot := Index(LRow['slot'], 0, AMotifs.length - 1);
    LExample := Index(LRow['example'], 0, 7);
    LOffset := Index(LRow['attack'], 0, 45);
    LChoices := Index(LRow['choices'], 1, 9999);
    if (LSlot < 0) or (LExample < 0) or (LOffset < 0) or (LChoices < 0) then Exit;
    if not isObject(AMotifs[LSlot]) or not isArray(TJSObject(AMotifs[LSlot])['examples']) or
       (LExample >= TJSArray(TJSObject(AMotifs[LSlot])['examples']).length) then Exit;
    LDetail := 'Notes ' + IntToStr(J + 1) + '–' + IntToStr(J + 3) + ' · idea ' + IntToStr(LSlot + 1) +
      ', example ' + IntToStr(LExample + 1) + ', attack ' + IntToStr(LOffset + 1) +
      '<br>WFC states before collapse · ' + IntToStr(LChoices);
    LDetails := LDetails + '<span data-note="' + IntToStr(LFirst + I) + '"' +
      IfThen(I = LJoin, ' data-join="true"', ' hidden') + '>' + LDetail + '</span>';
  end;
  Result := '<span class="theme-answer"><strong>New answer · bar ' + IntToStr(LBar + 1) +
    '</strong><button type="button" class="answer-plot" aria-label="Planned pitches. ' +
    'Use left and right arrows to cue a note and inspect its source.">' +
    '<svg viewBox="0 0 300 60" aria-hidden="true"><polyline points="' + LLine +
    '"/><polyline class="turn" points="' + LTurn + '"/>' + LDots + '</svg></button>' +
    '<button type="button" class="answer-cue btn btn-sm" data-at="' + IntToStr(LFirst + LJoin - 3) +
    '">Cue new turn · notes ' + IntToStr(LJoin - 2) + '–' + IntToStr(LJoin + 1) + '</button>' +
    'Gold joins two familiar figures. Tap a dot to cue the note and see its source.' +
    '<span class="answer-source" aria-live="polite">' + LDetails + '</span></span>';
end;

function PhraseBackingSummary(const APhrase, AXRay: TJSObject): String;
var
  LRows, LBars, LExamples, LMotifs: TJSArray;
  LRow, LChosen, LBank, LExample: TJSObject;
  LSlot, LIndex, LStart, LA, LB, LFirst, LSecond, LBefore, LAfter, I: Integer;
  LRole, LChange: String;

  function Number(const V: JSValue; const AMax: Integer): Integer;
  begin
    Result := -1;
    if isNumber(V) and (Double(V) >= 0) and (Double(V) <= AMax) and
       (Frac(Double(V)) = 0) then Result := Trunc(Double(V));
  end;

  function Meter(const ABar, AMatches: Integer): String;
  begin
    Result := '<span>Bar ' + IntToStr(ABar) + '</span><meter min="0" max="8" value="' +
      IntToStr(AMatches) + '" aria-label="Matching steps in bar ' + IntToStr(ABar) +
      '"></meter><span>' + IntToStr(AMatches) + ' / 8</span>';
  end;

begin
  Result := '';
  if (AXRay = nil) or not isArray(APhrase['backing_preferences_v1']) or
     not isObject(AXRay['production_graph']) or not isObject(AXRay['learned_style']) then Exit;
  LRole := JStr(APhrase, 'role');
  if ((LRole <> 'phr_learned_motif') and (LRole <> 'phr_learned_var')) or
     (JStr(APhrase, 'density', 'cd_tacet') = 'cd_tacet') or JBool(APhrase, 'plays_hook') or
     JBool(APhrase, 'vocal_active') then Exit;
  LSlot := Number(APhrase['motif_slot'], 11);
  LStart := Number(APhrase['start_bar'], 1000000);
  if (LSlot < 0) or (LStart < 0) or (Number(APhrase['end_bar'], 1000000) <> LStart + 1) then Exit;
  LRows := TJSArray(APhrase['backing_preferences_v1']);
  if LRows.length > 12 then Exit;
  LChosen := nil;
  for I := 0 to LRows.length - 1 do
  begin
    if not isObject(LRows[I]) then Exit;
    LRow := TJSObject(LRows[I]);
    if Number(LRow['slot'], 11) <> LSlot then Continue;
    if LChosen <> nil then Exit;
    LChosen := LRow;
  end;
  if LChosen = nil then Exit;
  LFirst := Number(LChosen['first_matches'], 8);
  LSecond := Number(LChosen['second_matches'], 8);
  LBefore := Number(LChosen['before'], 12000);
  LAfter := Number(LChosen['weight'], 12000);
  LIndex := Number(LChosen['example'], 255);
  LA := Number(APhrase['input_groove_a'], 7);
  LB := Number(APhrase['input_groove_b'], 7);
  if (LFirst < 0) or (LSecond < 0) or (LBefore < 1) or (LAfter < 1) or
     (LIndex < 0) or (LA < 0) or (LB < 0) then Exit;
  LBank := TJSObject(AXRay['learned_style']);
  if not isObject(LBank['motif_bank']) then Exit;
  LBank := TJSObject(LBank['motif_bank']);
  if not isArray(LBank['motifs']) then Exit;
  LMotifs := TJSArray(LBank['motifs']);
  if (LSlot >= LMotifs.length) or not isObject(LMotifs[LSlot]) or
     not isArray(TJSObject(LMotifs[LSlot])['examples']) then Exit;
  LExamples := TJSArray(TJSObject(LMotifs[LSlot])['examples']);
  if (LIndex >= LExamples.length) or not isObject(LExamples[LIndex]) then Exit;
  LExample := TJSObject(LExamples[LIndex]);
  if not isObject(LExample['backing_v1']) then Exit;
  if not isArray(TJSObject(AXRay['production_graph'])['bars']) then Exit;
  LBars := TJSArray(TJSObject(AXRay['production_graph'])['bars']);
  if (LStart + 1 >= LBars.length) or not isObject(LBars[LStart]) or not isObject(LBars[LStart + 1]) then Exit;
  if (Number(TJSObject(LBars[LStart])['groove_pattern_index'], 7) <> LA) or
     (Number(TJSObject(LBars[LStart + 1])['groove_pattern_index'], 7) <> LB) then
    Exit('<span class="phrase-backing">The groove changed after WFC chose the melody.</span>');
  if LAfter > LBefore then LChange := 'rose'
  else if LAfter < LBefore then LChange := 'fell'
  else LChange := 'held steady';
  Result := '<span class="phrase-backing"><strong>Idea ' + IntToStr(LSlot + 1) +
    ' · bass and drums</strong><span class="backing-bars">' +
    Meter(LStart + 1, LFirst) + Meter(LStart + 2, LSecond) + '</span>' +
    'In example ' + IntToStr(LIndex + 1) + ' and the planned groove, a match shares a bass attack or hold and at least one drum hit. ' +
    'The relative WFC weight ' + LChange + ' (' + IntToStr(LBefore) +
    ' → ' + IntToStr(LAfter) + '). Experimental · Match phrasing.</span>';
end;

function TStudioLearnWorkbench.ThemeSummary(const APhrase: TJSObject): String;
var
  LRows, LMotifs, LExamples: TJSArray;
  LRow, LBank, LExample, LReturn, LSelected: TJSObject;
  I, LSlot, LBefore, LAfter, LSteps, LIndex, LChosen, LSounding: Integer;
  LRate, LStart, LNext: Double;
  LTitle, LBody, LRole, LPerformance, LAnswer, LBacking: String;
  LHasStrip, LSingle: Boolean;
begin
  Result := '';
  { Performed notes are available even when the solver considered no
    repeating theme here. Keep a single disclosure and cue target. }
  LPerformance := LeadPerformanceSummary(APhrase, FActiveXRay, LHasStrip);
  LBacking := PhraseBackingSummary(APhrase, FActiveXRay);
  if LHasStrip or (LBacking <> '') then
    Result := '<details class="xray-reply theme-choice"><summary>' +
      IfThen(LBacking <> '', 'Lead and groove', 'Lead notes') + '</summary><div>' +
      LPerformance + LBacking + '</div></details>';
  LSingle := isObject(APhrase['theme_line']) and JBool(TJSObject(APhrase['theme_line']), 'single_passage');
  if not LSingle and not isArray(APhrase['theme_preferences']) then Exit;
  if LSingle then LRows := TJSArray.new
  else LRows := TJSArray(APhrase['theme_preferences']);
  LTitle := 'Theme considered';
  LSelected := nil;
  LSounding := 0;
  LBody := '';
  LRole := JStr(APhrase, 'role', '');
  LChosen := -1;
  if ((LRole = 'phr_learned_motif') or (LRole = 'phr_learned_var')) and
     (JStr(APhrase, 'density', 'cd_tacet') <> 'cd_tacet') and not JBool(APhrase, 'plays_hook') then
    LChosen := Trunc(JNum(APhrase, 'motif_slot', -1));
  LMotifs := nil;
  if (FActiveXRay <> nil) and isObject(FActiveXRay['learned_style']) then
  begin
    LBank := TJSObject(FActiveXRay['learned_style']);
    if isObject(LBank['motif_bank']) then
    begin
      LBank := TJSObject(LBank['motif_bank']);
      if isArray(LBank['motifs']) then LMotifs := TJSArray(LBank['motifs']);
    end;
  end;
  for I := 0 to LRows.length - 1 do
  begin
    if not isObject(LRows[I]) then Continue;
    LRow := TJSObject(LRows[I]);
    LBefore := Trunc(JNum(LRow, 'before', 0));
    LAfter := Trunc(JNum(LRow, 'weight', 0));
    LSteps := Trunc(JNum(LRow, 'support_steps', 0));
    LSlot := Trunc(JNum(LRow, 'slot', -1));
    if (LSlot < 0) or (LBefore < 1) or (LAfter < 1) or (LSteps < 3) or (LSteps > 16) then Continue;
    { The selected line may be the only eligible choice from its donor.
      The step plan still matters when no weight can move. }
    if (LAfter <= LBefore) and not ((LSlot = LChosen) and isObject(APhrase['theme_line'])) then Continue;
    if LChosen = LSlot then LTitle := 'WFC chose idea ' + IntToStr(LSlot + 1);
    LBody := LBody + '<strong>Idea ' + IntToStr(LSlot + 1) + ' · ' + IntToStr(LSteps) +
      '/16 steps of support</strong><br>WFC weight ' + IntToStr(LBefore) + ' → ' + IntToStr(LAfter) + '<br>';
    if (LMotifs = nil) or (LSlot >= LMotifs.length) or not isObject(LMotifs[LSlot]) then Continue;
    LBank := TJSObject(LMotifs[LSlot]);
    if LChosen = LSlot then
    begin
      LSelected := LBank;
      LSounding := Trunc(JNum(LRow, 'sounding_steps', 0));
    end;
    if not isArray(LBank['examples']) then Continue;
    LExamples := TJSArray(LBank['examples']);
    LIndex := Trunc(JNum(LRow, 'example', -1));
    if (LIndex < 0) or (LIndex >= LExamples.length) or not isObject(LExamples[LIndex]) then Continue;
    LExample := TJSObject(LExamples[LIndex]);
    if not isObject(LExample['recurrence']) then Continue;
    LReturn := TJSObject(LExample['recurrence']);
    LRate := JNum(LExample, 'sample_rate', 0);
    LStart := JNum(LExample, 'first_frame', -1);
    LNext := JNum(LReturn, 'first_frame', -1);
    if (LRate > 0) and (LStart >= 0) and (LNext > LStart) and (JNum(LReturn, 'lead_matches', 0) >= LSteps) then
      LBody := LBody + 'Source estimates at ' + FloatToStrF(LStart / LRate, ffFixed, 8, 2) +
        ' and ' + FloatToStrF(LNext / LRate, ffFixed, 8, 2) + ' s<br>';
  end;
  if LSingle then
  begin
    if (LMotifs = nil) or (LChosen < 0) or (LChosen >= LMotifs.length) or
       not isObject(LMotifs[LChosen]) then Exit;
    LSelected := TJSObject(LMotifs[LChosen]);
    if not isArray(LSelected['examples']) then Exit;
    LExamples := TJSArray(LSelected['examples']);
    LIndex := Trunc(JNum(TJSObject(APhrase['theme_line']), 'example_index', -1));
    if (LIndex < 0) or (LIndex >= LExamples.length) or not isObject(LExamples[LIndex]) then Exit;
    LExample := TJSObject(LExamples[LIndex]);
    LTitle := 'Two-bar idea ' + IntToStr(LChosen + 1);
    LSounding := Trunc(JNum(LSelected, 'active_steps', 0));
    LRate := JNum(LExample, 'sample_rate', 0);
    LStart := JNum(LExample, 'first_frame', -1);
    LNext := JNum(LExample, 'end_frame', -1);
    if (LRate > 0) and (LStart >= 0) and (LNext > LStart) then
      LBody := 'Source estimate at ' + FloatToStrF(LStart / LRate, ffFixed, 8, 2) +
        '–' + FloatToStrF(LNext / LRate, ffFixed, 8, 2) + ' s<br>';
    LBody := LBody + 'WFC kept notes in both bars from one observed passage.';
  end;
  if LBody = '' then Exit;
  if isArray(APhrase['density_preferences']) then
  begin
    LRows := TJSArray(APhrase['density_preferences']);
    for I := 0 to LRows.length - 1 do
    begin
      if not isObject(LRows[I]) then Continue;
      LRow := TJSObject(LRows[I]);
      LSteps := Trunc(JNum(LRow, 'steps', 0));
      LBefore := Trunc(JNum(LRow, 'before', 0));
      LAfter := Trunc(JNum(LRow, 'weight', 0));
      if (LSteps < 1) or (LSteps > 16) or (LBefore <= 0) or (LAfter <= LBefore) then Continue;
      LBody := LBody + '<span class="theme-density">' +
        EscapeHtml(PhraseDensityLabel(JStr(LRow, 'density', ''))) + ' · ' +
        IntToStr(LSteps) + ' steps<br>Density weight ' + IntToStr(LBefore) + ' → ' +
        IntToStr(LAfter) + '</span>';
    end;
  end;
  if LHasStrip then LTitle := 'Lead notes · ' + LTitle;
  LAnswer := '';
  if not LSingle then
  begin
    LBody := LBody + 'A similar line returned in the recording. WFC can choose a shorter version.';
    if LHasStrip then LAnswer := ThemeAnswerSummary(APhrase, FActiveXRay, LMotifs);
  end;
  Result := '<details class="xray-reply theme-choice"><summary>' + LTitle + '</summary><div>' +
      '<div>' + ThemeLineSummary(APhrase, LSelected, LSounding) + LPerformance +
      '</div><p>' + LBody + LAnswer + '</p>' +
      ThemePitchSummary(APhrase, FActiveXRay) + LBacking + '</div></details>';
end;

function ReplySummary(const APhrase, AScore: TJSObject): String;
var
  LReply, LExample, LLink: TJSObject;
  LBreaks, LPairs, LResolved, LLabel, LChoice, LRests: String;
  LFirst, LSecond, LSpan, LVelocity, LStep: Integer;
  LRate: Double;
  LTitle, LStrip, LKind, LCues, LSelected, LRegister: String;
  LUnused, LHigher: TJSArray;
  function AtStep(const ASteps: JSValue): Boolean;
  var
    A: TJSArray;
    K: Integer;
  begin
    Result := False;
    if not isArray(ASteps) then Exit;
    A := TJSArray(ASteps);
    for K := 0 to A.length - 1 do
      if Double(A[K]) = LStep then Exit(True);
  end;
  function Positions(const ASteps: JSValue; const ACue: Boolean = False): String;
  var
    LItems: TJSArray;
    J, K, LAt: Integer;
    LRange: String;
  begin
    Result := '';
    if not isArray(ASteps) then Exit;
    LItems := TJSArray(ASteps);
    J := 0;
    while J < LItems.length do
    begin
      if J > 0 then Result := Result + ', ';
      K := J;
      while (K + 1 < LItems.length) and
        (Double(LItems[K + 1]) = Double(LItems[K]) + 1) do Inc(K);
      LAt := Trunc(Double(LItems[J]));
      LRange := IntToStr(1 + LAt);
      if K > J then LRange := LRange + '–' + IntToStr(1 + Trunc(Double(LItems[K])));
      Result := Result + LRange;
      if ACue and (JobReplySeconds(AScore, Trunc(JNum(APhrase, 'start_bar', -1)),
        Trunc(JNum(APhrase, 'end_bar', -1)), LAt) >= 0) then
        LCues := LCues + '<button type="button" class="phrase-cue reply-cue" data-step="' +
          IntToStr(LAt) + '" aria-label="Cue ' + IfThen(K > J, 'steps ', 'step ') +
          StringReplace(LRange, '–', ' to ', [rfReplaceAll]) +
          IfThen(LAt > 0, ' with one eighth note of lead-in', '') + '">Cue ' + LRange + '</button>';
      J := K + 1;
    end;
  end;
begin
  Result := '';
  if not isObject(APhrase['reply']) then Exit;
  LReply := TJSObject(APhrase['reply']);
  LVelocity := 0;
  LChoice := '';
  LCues := '';
  LUnused := TJSArray.new;
  LBreaks := Positions(LReply['break_steps'], True);
  LPairs := Positions(LReply['paired_steps']);
  LResolved := Positions(LReply['resolution_steps']);
  if LBreaks = '' then
    LLabel := 'Possible breaks on ' + Positions(LReply['eligible_steps'], True)
  else
  begin
    LLabel := 'Backing rests on ' + LBreaks;
    if LPairs <> '' then LLabel := LLabel + '<br>Paired lead on ' + LPairs;
    if LResolved <> '' then
      LLabel := LLabel + '<br>One pitch returns halfway through ' +
        IfThen(TJSArray(LReply['resolution_steps']).length = 1, 'step ', 'steps ') + LResolved;
    if isArray(LReply['octave_options']) then
    begin
      LHigher := TJSArray.new;
      for LStep := 0 to 15 do
        if AtStep(LReply['octave_options']) and not AtStep(LReply['lower_octaves']) then
          LHigher.push(LStep);
      LRegister := '';
      if LHigher.length > 0 then
        LRegister := '<br>WFC kept the higher source octave on ' + Positions(LHigher);
      LSelected := Positions(LReply['lower_octaves']);
      if LSelected <> '' then
        LRegister := LRegister + '<br>WFC chose the lower source octave on ' + LSelected;
      if LRegister <> '' then
      begin
        LLabel := LLabel + LRegister;
        if isObject(APhrase['theme_line']) then
          LLabel := LLabel + '<br><span class="reply-octave-note">' +
            'Pitch matches use the original estimate. The player can transpose the phrase.</span>';
      end;
    end;
    LRests := Positions(LReply['lead_rest_steps']);
    if LRests <> '' then LLabel := LLabel + '<br>Lead rests on ' + LRests;
    if isObject(LReply['example']) then
    begin
      LExample := TJSObject(LReply['example']);
      { Eligible steps can include other donors. Only show unused
        positions supported by the example on this card. }
      for LStep := 0 to 15 do
        if AtStep(LReply['eligible_steps']) and AtStep(LExample['backing_break_steps']) and
           not AtStep(LReply['break_steps']) then LUnused.push(LStep);
      if LUnused.length > 0 then
        LLabel := LLabel + '<br>Unused break option on ' + Positions(LUnused, True);
      LRate := JNum(LExample, 'sample_rate');
      if LRate > 0 then
      begin
        LChoice := JStr(LReply, 'link_choice', '');
        if (LChoice <> '') and isObject(LExample['reply_link']) then
        begin
          LLink := TJSObject(LExample['reply_link']);
          LFirst := 1 + Trunc(JNum(LLink, 'first_step'));
          LSecond := 1 + Trunc(JNum(LLink, 'second_step'));
          LSpan := Trunc(JNum(LLink, 'steps'));
          if LChoice = 'linked' then
            LLabel := LLabel + '<br><strong>WFC repeats ' + IntToStr(LFirst) + '–' +
              IntToStr(LFirst + LSpan - 1) + ' on ' + IntToStr(LSecond) + '–' +
              IntToStr(LSecond + LSpan - 1) + '</strong>'
          else if LChoice = 'local' then
            LLabel := LLabel + '<br>WFC kept the local phrasing';
          LLabel := LLabel + '<br>Source match after ' +
            FormatFloat('0.00', JNum(LLink, 'lag_frames') / LRate) + ' s';
          LVelocity := Trunc(JNum(LReply, 'kit_velocity_pct'));
          if (LChoice = 'linked') and (LVelocity > 0) and (LVelocity <= 100) then
          begin
            if LVelocity = 100 then LLabel := LLabel + '<br>WFC kept the drum accents'
            else LLabel := LLabel + '<br>WFC softened kick and snare to ' +
              IntToStr(LVelocity) + '% velocity';
            LLabel := LLabel + '<br>Source low band at ' +
              IntToStr(Trunc(JNum(LExample, 'reply_low_rms_pct'))) + '% of nearby hits';
          end;
        end;
        LLabel := LLabel + '<br>Source ' + FormatClock(JNum(LExample, 'first_frame') / LRate) +
          '–' + FormatClock(JNum(LExample, 'end_frame') / LRate);
      end;
    end;
  end;
  if LBreaks = '' then LTitle := 'Backing plays through'
  else
  begin
    if LChoice = 'linked' then LTitle := 'Repeated reply'
    else if LPairs <> '' then LTitle := 'Two-note reply'
    else LTitle := 'Lead reply';
    if (LVelocity > 0) and (LVelocity < 100) and (LChoice = 'linked') then
      LTitle := LTitle + ' · softer drums';
  end;
  LStrip := '<span class="reply-map" aria-hidden="true">';
  for LStep := 0 to 15 do
  begin
    if AtStep(LReply['paired_steps']) then LKind := 'pair'
    else if AtStep(LReply['break_steps']) then LKind := 'single'
    else if AtStep(LUnused) or ((LBreaks = '') and AtStep(LReply['eligible_steps'])) then
      LKind := 'possible'
    else LKind := 'other';
    LStrip := LStrip + '<i class="' + LKind + '"></i>';
  end;
  LStrip := LStrip + '</span>';
  if LCues <> '' then
    LCues := '<div class="phrase-playback reply-cues">' + LCues + '</div>';
  Result := '<details class="xray-reply"><summary>' + LTitle + LStrip + '</summary>' +
    '<div><strong>Eighth-note steps</strong><br>' + LLabel + '</div>' + LCues + '</details>';
end;

function TStudioLearnWorkbench.SourceActivityMarkup(const AExtraction: TJSObject): String;
var
  A: TJSObject;
  Cells, Missing, Silent, Periodic, Spectral, Windows, Eligible, Drums, Kept,
    Joint, Matched, Trio: Integer;
  Bar, Key: String;
  function Count(const Name: String): Integer;
  var V: Double;
  begin
    V := JNum(A, Name, -1);
    if (V >= 0) and (V <= 2147483647) and (V = Trunc(V)) then Result := Trunc(V)
    else Result := -1;
  end;
  procedure Segment(const Kind, Title: String; N: Integer);
  begin
    if N > 0 then
      Bar := Bar + '<i class="activity-' + Kind + '" style="flex-grow:' + IntToStr(N) + '"></i>';
    Key := Key + '<span class="activity-' + Kind + '">' + IntToStr(N) + ' ' + Title + '</span>';
  end;
begin
  Result := '';
  if (AExtraction = nil) or not isObject(AExtraction['source_activity']) then Exit;
  A := TJSObject(AExtraction['source_activity']);
  Cells := Count('cells');
  Missing := Count('unknown');
  Silent := Count('silence');
  Periodic := Count('periodic');
  Spectral := Count('spectral');
  Windows := Count('windows');
  Eligible := Count('kit_windows');
  Drums := Count('drum_candidates');
  Kept := Count('kit_eligible_candidates');
  Joint := Count('bass_with_chord');
  Matched := Count('bass_in_chord');
  Trio := Count('three_voices');
  if (Cells <= 0) or (Missing < 0) or (Silent < 0) or (Periodic < 0) or (Spectral < 0) or
     (Missing + Silent + Periodic + Spectral <> Cells) or (Windows <= 0) or
     (Eligible < 0) or (Eligible > Windows) or (Kept < 0) or (Kept > Drums) or
     (Joint > Periodic + Spectral) or (Matched < 0) or (Matched > Joint) or
     (Trio < 0) or (Trio > Joint) then Exit;
  Bar := '';
  Key := '';
  Segment('periodic', 'periodic pitch', Periodic);
  Segment('spectral', 'spectral pitch', Spectral);
  Segment('silent', 'measured silent', Silent);
  Segment('unknown', 'unreadable pitch', Missing);
  Result := '<details class="source-activity"><summary>Source activity <span> · ' +
    IntToStr(Cells) + ' steps · ' + IntToStr(Missing) + ' with unknown pitch</span></summary>' +
    '<div class="activity-bar" aria-hidden="true">' + Bar + '</div><div class="activity-key">' + Key + '</div>' +
    '<p>Proposals from the selected source windows, before weighting. Missing pitch leaves WFC a choice.</p>' +
    '<p>Bass and chord sound together on ' + IntToStr(Joint) + ' steps. The bass matches a chord tone on ' +
    IntToStr(Matched) + ' of those steps. All three pitched parts sound on ' + IntToStr(Trio) + '.</p>' +
    '<p>' + IntToStr(Kept) + ' of ' + IntToStr(Drums) + ' drum candidates fall in the ' +
    IntToStr(Eligible) + ' of ' + IntToStr(Windows) + ' windows eligible for drum learning.</p></details>';
end;

function TStudioLearnWorkbench.EntryMarkup(const AProduction, AScore: TJSObject): String;
const
  Names: array[0..2] of String = ('bass', 'lead', 'kit');
  Labels: array[0..2] of String = ('Bass', 'Lead', 'Drums');
var
  P: TJSObject;
  I, J, Bar, First: Integer;
  Starts: array[0..2] of Integer;
  V, AtTime: Double;
  Buttons, Caption: String;
begin
  Result := '';
  if (AProduction = nil) or (AScore = nil) or not isObject(AProduction['entry_plan']) or
     not isArray(AScore['bar_frames']) then Exit;
  P := TJSObject(AProduction['entry_plan']);
  if JStr(P, 'pass') <> 'entry' then Exit;
  for I := 0 to 2 do
  begin
    V := JNum(P, Names[I], -1);
    if not ((V >= 0) and (V < JNum(AProduction, 'total_bars')) and
       (V + 1 < TJSArray(AScore['bar_frames']).length) and (V = Trunc(V))) then Exit;
    Starts[I] := Trunc(V);
  end;
  Buttons := '';
  for Bar := 0 to Max(Starts[0], Max(Starts[1], Starts[2])) do
  begin
    Caption := '';
    for J := 0 to 2 do
      if Starts[J] = Bar then
      begin
        if Caption <> '' then Caption := Caption + ' + ';
        Caption := Caption + Labels[J];
      end;
    if Caption = '' then Continue;
    First := Max(0, Bar - 1);
    AtTime := JobBarSeconds(AScore, First);
    if (AtTime < 0) or (JobPhraseEndSeconds(AScore, First, Bar) <= AtTime) then Exit;
    Buttons := Buttons + '<button class="phrase-repeat" type="button" data-first="' + IntToStr(First) +
      '" data-last="' + IntToStr(Bar) + '" aria-label="Loop ' + Caption + ' entrance at bar ' +
      IntToStr(Bar + 1) + '">' + Caption + ' · bar ' + IntToStr(Bar + 1) + '</button>';
  end;
  Result := '<div class="source-activity"><strong>WFC entrances · Experimental</strong>' +
    '<p>Each part can play from the bar shown. Select an entrance to loop it with the preceding bar.</p>' +
    '<div class="phrase-playback">' + Buttons + '</div></div>';
end;

procedure TStudioLearnWorkbench.ShowSourceActivity(const AExtraction: TJSObject);
var
  Host: TJSElement;
  Markup, JobId: String;
  Buttons: TJSNodeList;
  I: Integer;
  procedure BindLoop(const Button: TJSElement);
  var First, Last: Integer;
  begin
    First := StrToIntDef(Button.getAttribute('data-first'), -1);
    Last := StrToIntDef(Button.getAttribute('data-last'), -1);
    SyncScoreLoopButton(Button);
    Listen(Button, 'click', procedure(Event: TJSEvent)
    begin
      Event.stopPropagation;
      ToggleScoreLoop(JobId, First, Last);
    end);
  end;
begin
  Host := El('xray-source-activity');
  if Host = nil then Exit;
  JobId := FActiveXRayJobId;
  Markup := SourceActivityMarkup(AExtraction);
  if (AExtraction <> nil) and (FActiveXRay <> nil) and isObject(FActiveXRay['production_graph']) then
    Markup := EntryMarkup(TJSObject(FActiveXRay['production_graph']), FActiveScore) + Markup;
  Host.innerHTML := Markup;
  if Markup = '' then Host.setAttribute('hidden', 'hidden')
  else
  begin
    Host.removeAttribute('hidden');
    Buttons := Host.querySelectorAll('.phrase-repeat');
    for I := 0 to Buttons.length - 1 do BindLoop(TJSElement(Buttons.item(I)));
  end;
end;

function TStudioLearnWorkbench.HookEditRange(const AIndex: Integer): TJSObject;
var
  G, Row, A, B: TJSObject;
  Rows, Bars: TJSArray;
  First, Last, Seed, Rate: Integer;
  FromFrame, ToFrame: Double;
  Title, Lead: String;
begin
  Result := nil;
  if not JBool(FActiveXRay, 'can_regenerate') or (AIndex < 0) or
    (FActiveXRayJobId = '') or (JStr(FActiveXRay, 'job_id') <> FActiveXRayJobId) or
    (Length(JStr(FActiveXRay, 'plan_sha256')) <> 64) or
    not isObject(FActiveXRay['phrase_graph']) or
    not isObject(FActiveXRay['production_graph']) then Exit;
  G := TJSObject(FActiveXRay['phrase_graph']);
  if not isArray(G['phrases']) then Exit;
  Rows := TJSArray(G['phrases']);
  if (AIndex >= Rows.length) or not isObject(Rows[AIndex]) then Exit;
  Row := TJSObject(Rows[AIndex]);
  if not JBool(Row, 'plays_hook') or (JNum(Row, 'phrase', -1) <> AIndex) or
    not isObject(Row['hook_comparison']) then Exit;
  G := TJSObject(FActiveXRay['production_graph']);
  if not isArray(G['bars']) then Exit;
  Bars := TJSArray(G['bars']);
  First := Trunc(JNum(Row, 'start_bar', -1));
  Last := Trunc(JNum(Row, 'end_bar', -1));
  if (First < 0) or (Last <> First + 1) or (Last >= Bars.length) or
    (First <> JNum(Row, 'start_bar')) or (Last <> JNum(Row, 'end_bar')) or
    not isObject(Bars[First]) or not isObject(Bars[Last]) then Exit;
  A := TJSObject(Bars[First]);
  B := TJSObject(Bars[Last]);
  FromFrame := JNum(A, 'start_frame', -1);
  ToFrame := JNum(B, 'end_frame', -1);
  Rate := Trunc(JNum(FActiveXRay, 'sample_rate'));
  if (Rate <= 0) or (JNum(A, 'bar', -1) <> First) or (JNum(B, 'bar', -1) <> Last) or
    (FromFrame < 0) or (FromFrame <> Trunc(FromFrame)) or (ToFrame <> Trunc(ToFrame)) or
    (JNum(A, 'end_frame', -1) <= FromFrame) or
    (JNum(A, 'end_frame') <> JNum(B, 'start_frame', -1)) or
    (JNum(B, 'start_frame') >= ToFrame) or (ToFrame > JNum(FActiveXRay, 'music_frames')) then Exit;
  Title := IfThen(AIndex = 0, 'Opening', 'Return') + ' · bars ' +
    IntToStr(First + 1) + '–' + IntToStr(Last + 1) + ' · ' +
    FloatToStrF(FromFrame / Rate, ffFixed, 8, 2) + '–' +
    FloatToStrF(ToFrame / Rate, ffFixed, 8, 2) + ' s';
  Lead := '';
  if isArray(FActiveXRay['recipe_instruments']) and
     (TJSArray(FActiveXRay['recipe_instruments']).length > 2) and
     isString(TJSArray(FActiveXRay['recipe_instruments'])[2]) then
    Lead := String(TJSArray(FActiveXRay['recipe_instruments'])[2]);
  if Lead <> '' then Title := Title + ' · ' + Lead;
  Seed := Trunc(JNum(FActiveXRay, 'take_seed'));
  if Seed > 0 then Title := Title + ' · take seed ' + IntToStr(Seed);
  Result := TJSObject.new;
  Result['job'] := FActiveXRayJobId;
  Result['plan'] := JStr(FActiveXRay, 'plan_sha256');
  Result['phrase'] := AIndex;
  Result['title'] := Title;
  Result['start_frame'] := FromFrame;
  Result['end_frame'] := ToFrame;
end;

function TStudioLearnWorkbench.StageHookEdit(const AIndex: Integer; const AJob, APlan: String): Boolean;
var
  Scope: TJSObject;
begin
  Result := False;
  Scope := HookEditRange(AIndex);
  if (Scope = nil) or (JStr(Scope, 'job') <> AJob) or (JStr(Scope, 'plan') <> APlan) then Exit;
  FHookEdit := Scope;
  El('regen-hook-title').textContent := JStr(Scope, 'title');
  El('regen-parts').setAttribute('hidden', 'hidden');
  El('regen-scope').removeAttribute('hidden');
  El('regen-label').textContent := 'Generate lead variation';
  InputEl('regen-seed').focus;
  Result := True;
end;

procedure TStudioLearnWorkbench.ClearHookEdit;
begin
  FHookEdit := nil;
  El('regen-parts').removeAttribute('hidden');
  El('regen-scope').setAttribute('hidden', 'hidden');
  El('regen-label').textContent := 'Regenerate selected parts';
end;

function TStudioLearnWorkbench.CheckedHookEdit: Boolean;
var
  Current: TJSObject;
begin
  Current := HookEditRange(Trunc(JNum(FHookEdit, 'phrase', -1)));
  Result := (Current <> nil) and (JStr(Current, 'job') = JStr(FHookEdit, 'job')) and
    (JStr(Current, 'plan') = JStr(FHookEdit, 'plan')) and
    (JNum(Current, 'start_frame') = JNum(FHookEdit, 'start_frame')) and
    (JNum(Current, 'end_frame') = JNum(FHookEdit, 'end_frame'));
end;

procedure TStudioLearnWorkbench.ShowOpening(const APhrase: TJSObject);
var
  LHost: TJSElement;
  D, LStep, LSource, LRepeat, LRow: TJSObject;
  LSteps, LRows: TJSArray;
  LReturns, LPart, LBar, LReason, LAnswerAttr, LComparisons: String;
  LContour, LSign, LTip: String;
  LBreaks, LBreakKey, LFigure: String;
  LHasBreaks, LHasPairs: Boolean;
  LPairs: String;
  LFirstInterval, LSecondInterval: Integer;
  LNotes: TJSArray;
  LPrevious, LPitch, LSplit, LIndex, LIntervals: Integer;
  I, LEnd, LKit, LAction, LRate, LSubCount, LMoving, LFactor, LHarmony: Integer;
  LGuitar, LBass, LDrums, LText, LWindows, LMark, LDetail: String;
  LChoices: TJSArray;
  LCount: Integer;

  function MidiName(const APitch: Integer): String;
  const
    Names: array[0..11] of String = ('C', 'C#', 'D', 'D#', 'E', 'F',
      'F#', 'G', 'G#', 'A', 'A#', 'B');
  begin
    if (APitch < 0) or (APitch > 127) then Exit('—');
    Result := Names[APitch mod 12] + IntToStr(APitch div 12 - 1);
  end;

  function StepList(const AValue: JSValue): String;
  var
    A: TJSArray;
    J: Integer;
  begin
    Result := '';
    if not isArray(AValue) then Exit;
    A := TJSArray(AValue);
    for J := 0 to A.length - 1 do
    begin
      if Result <> '' then Result := Result + ', ';
      Result := Result + IntToStr(Trunc(Double(A[J])) + 1);
    end;
    if Result = '' then Result := 'none';
  end;

  function ShortSourceId(const AId: String): String;
  begin
    if Length(AId) <= 16 then Exit(AId);
    Result := Copy(AId, 1, 8) + '…' + Copy(AId, Length(AId) - 3, 4);
  end;

  function SignedInterval(const AValue: Integer): String;
  begin
    if AValue < 0 then Result := '−' + IntToStr(-AValue)
    else if AValue > 0 then Result := '+' + IntToStr(AValue)
    else Result := '0';
  end;

  function StrikePitchPath(const AValue: JSValue): String;
  var
    A: TJSArray;
    J, Pitch, Previous: Integer;
  begin
    Result := '';
    if not isArray(AValue) then Exit;
    A := TJSArray(AValue);
    Previous := -1;
    for J := 0 to A.length - 1 do
    begin
      Pitch := Trunc(Double(A[J]));
      if Result <> '' then Result := Result + ' → ';
      Result := Result + MidiName(Pitch);
      if (Pitch >= 0) and (Pitch <= 127) and (Previous >= 0) then
        Result := Result + ' (' + SignedInterval(Pitch - Previous) + ')';
      if (Pitch >= 0) and (Pitch <= 127) then Previous := Pitch
      else Previous := -1;
    end;
  end;

  function StrikeGroups(const AFragment: TJSObject): String;
  var
    Groups, Reference, Performed: TJSArray;
    Group: TJSObject;
    J: Integer;
    SourcePath, PlayedPath: String;
  begin
    Result := '';
    if not isArray(AFragment['strike_groups']) then Exit;
    Groups := TJSArray(AFragment['strike_groups']);
    for J := 0 to Groups.length - 1 do
    begin
      if not isObject(Groups[J]) then Continue;
      Group := TJSObject(Groups[J]);
      if not isArray(Group['reference']) or not isArray(Group['performed']) then Continue;
      Reference := TJSArray(Group['reference']);
      Performed := TJSArray(Group['performed']);
      if (Reference.length < 2) and (Performed.length < 2) then Continue;
      SourcePath := StrikePitchPath(Reference);
      PlayedPath := StrikePitchPath(Performed);
      if Result <> '' then Result := Result + ' ';
      Result := Result + '<span><strong>Step ' +
        IntToStr(Trunc(JNum(Group, 'step', 0)) + 1) + ' strikes</strong> · source ' +
        SourcePath + ' · played ' + PlayedPath + '.</span>';
    end;
    if Result <> '' then Result := '<p>' + Result + '</p>';
  end;

  function FragmentComparison(const ALabel: String; const AFragment,
    APlannedSteps, APlayedSteps: JSValue): String;
  var
    F: TJSObject;
    Ref, Played: TJSArray;
    J, N, R, P, FirstRef, FirstPlayed, PrevRef, PrevPlayed, StartStep, Rate,
      Shared, Matching, Compared: Integer;
    Intervals, Source, SourceId: String;
    SharedRestGap: Boolean;

    function HasStep(const ASteps: JSValue; const AStep: Integer): Boolean;
    var
      A: TJSArray;
      K: Integer;
    begin
      Result := False;
      if not isArray(ASteps) then Exit;
      A := TJSArray(ASteps);
      for K := 0 to A.length - 1 do
        if Trunc(Double(A[K])) = AStep then Exit(True);
    end;
  begin
    Result := '';
    if not isObject(AFragment) then Exit;
    F := TJSObject(AFragment);
    if not isArray(F['reference']) or not isArray(F['performed']) then Exit;
    Ref := TJSArray(F['reference']);
    Played := TJSArray(F['performed']);
    N := Ref.length;
    if Played.length < N then N := Played.length;
    FirstRef := -1;
    FirstPlayed := -1;
    PrevRef := -1;
    PrevPlayed := -1;
    Intervals := '';
    SharedRestGap := False;
    StartStep := Trunc(JNum(F, 'start_step', 0));
    for J := 0 to N - 1 do
    begin
      R := Trunc(Double(Ref[J]));
      P := Trunc(Double(Played[J]));
      if (FirstRef < 0) and (R >= 0) and (R <= 127) then FirstRef := R;
      if (FirstPlayed < 0) and (P >= 0) and (P <= 127) then FirstPlayed := P;
      if (R >= 0) and (R <= 127) and (P >= 0) and (P <= 127) then
      begin
        if (PrevRef >= 0) and (PrevPlayed >= 0) then
        begin
          if Intervals <> '' then Intervals := Intervals + '; ';
          Intervals := Intervals + 'Step ' + IntToStr(StartStep + J + 1) +
            ' · source ' + SignedInterval(R - PrevRef) + ' · played ' +
            SignedInterval(P - PrevPlayed) + ' semitones';
          if SharedRestGap then Intervals := Intervals + ' across a shared rest';
        end;
        PrevRef := R;
        PrevPlayed := P;
        SharedRestGap := False;
      end
      else if (R = -1) and (P = -1) and isArray(APlannedSteps) and
              isArray(APlayedSteps) and
              not HasStep(APlannedSteps, StartStep + J) and
              not HasStep(APlayedSteps, StartStep + J) then
        SharedRestGap := (PrevRef >= 0) and (PrevPlayed >= 0)
      else
      begin
        PrevRef := -1;
        PrevPlayed := -1;
        SharedRestGap := False;
      end;
    end;
    SourceId := JStr(F, 'source_id', '');
    Rate := Trunc(JNum(F, 'sample_rate', 0));
    if SourceId <> '' then
      Source := ' · source <span title="' + EscapeHtml(SourceId) + '">' +
        EscapeHtml(ShortSourceId(SourceId)) + '</span>'
    else Source := '';
    if (SourceId <> '') and (Rate > 0) then
      Source := Source + ' at ' +
        FloatToStrF(JNum(F, 'first_frame', 0) / Rate, ffFixed, 8, 2) + '–' +
        FloatToStrF(JNum(F, 'end_frame', 0) / Rate, ffFixed, 8, 2) + ' s';
    Shared := Trunc(JNum(F, 'shared_steps', 0));
    Matching := Trunc(JNum(F, 'matching_intervals', 0));
    Result := '<p><strong>' + EscapeHtml(ALabel) + '</strong> · first observed ' +
      MidiName(FirstRef) + ' · first played ' + MidiName(FirstPlayed) + Source +
      ' · ' + IntToStr(Shared) + IfThen(Shared = 1, ' shared pitched step', ' shared pitched steps') +
      ' · ';
    if F.hasOwnProperty('compared_intervals') then
    begin
      Compared := Trunc(JNum(F, 'compared_intervals', 0));
      Result := Result + IntToStr(Matching) + ' of ' + IntToStr(Compared) +
        IfThen(Compared = 1, ' compared signed interval matched',
        ' compared signed intervals matched');
    end
    else
      Result := Result + IntToStr(Matching) + IfThen(Matching = 1,
        ' matching signed interval', ' matching signed intervals');
    if Intervals <> '' then Result := Result + ' · ' + Intervals;
    Result := Result + '.</p>' + StrikeGroups(F);
  end;

  function LeadEditDetail(const AScope: TJSObject): String;
  var
    Info, Edit, Report: TJSObject;
    Parts: TJSArray;
    First, Last: Double;
  begin
    Result := '';
    if not isObject(FActiveXRay['passage_edit']) then Exit;
    Info := TJSObject(FActiveXRay['passage_edit']);
    if not isObject(Info['note_edit']) or not isObject(Info['edit_report']) then Exit;
    Edit := TJSObject(Info['note_edit']);
    Report := TJSObject(Info['edit_report']);
    if not isArray(Edit['parts']) then Exit;
    Parts := TJSArray(Edit['parts']);
    if (Parts.length <> 6) or (Parts[2] <> True) then Exit;
    First := JNum(Report, 'actual_start_frame', JNum(Edit, 'start_frame', -1));
    Last := JNum(Report, 'actual_end_frame', JNum(Edit, 'end_frame', -1));
    if (First < 0) or (Last <= First) or (Last <= JNum(AScope, 'start_frame')) or
       (First >= JNum(AScope, 'end_frame')) then Exit;
    Result := '<p><strong>Lead edit · seed ' + IntToStr(Trunc(JNum(Edit, 'seed'))) +
      '</strong> · frames ' + IntToStr(Trunc(First)) + '–' + IntToStr(Trunc(Last) - 1) +
      ' · from ' + EscapeHtml(JStr(Info, 'parent_job_id')) +
      '. The original plan is compared with the latest performance.';
    case JStr(Report, 'lead_mapping') of
      'played_attacks':
        if JNum(Report, 'repitched_cells', 0) > 0 then
          Result := Result + ' Pitch changed. Played timing and dynamics were kept.'
        else Result := Result + ' The played notes stayed the same.';
      'score_overlay':
        Result := Result + ' Studio rebuilt this lead passage from the score. Timing and dynamics may differ.';
    end;
    Result := Result + '</p>';
  end;

  function PerformanceComparison(const ARow: TJSObject; const AIndex: Integer): String;
  var
    C, Scope: TJSObject;
    Title, Planned, Played: String;
    FirstBar, LastBar: Integer;
  begin
    Result := '';
    if not isObject(ARow['hook_comparison']) then Exit;
    C := TJSObject(ARow['hook_comparison']);
    if AIndex = 0 then Title := 'Opening performance'
    else
    begin
      FirstBar := Trunc(JNum(ARow, 'start_bar', 0)) + 1;
      LastBar := Trunc(JNum(ARow, 'end_bar', FirstBar - 1)) + 1;
      Title := 'Return performance · bar ' + IntToStr(FirstBar);
      if LastBar > FirstBar then Title := Title + '–' + IntToStr(LastBar);
    end;
    Planned := StepList(C['planned_steps']);
    Played := StepList(C['played_steps']);
    Result := '<details class="xray-reply"><summary>' + Title +
      '</summary><p>Planned lead steps ' + Planned + ' · performed attacks ' + Played +
      '.</p>' + FragmentComparison('Head', C['head'], C['planned_steps'], C['played_steps']) +
      FragmentComparison('Ending', C['ending'], C['planned_steps'], C['played_steps']);
    Scope := HookEditRange(AIndex);
    if Scope <> nil then
      Result := Result + LeadEditDetail(Scope) + '<button type="button" class="btn btn-sm" data-hook-edit="' +
        IntToStr(AIndex) + '" data-job="' + EscapeHtml(JStr(Scope, 'job')) +
        '" data-plan="' + EscapeHtml(JStr(Scope, 'plan')) +
        '">Edit this lead</button>';
    Result := Result + '</details>';
  end;
begin
  if El('save-entrance-wrap') <> nil then El('save-entrance-wrap').setAttribute('hidden', 'hidden');
  if SelectEl('save-entrance') <> nil then SelectEl('save-entrance').value := '';
  LHost := El('xray-opening');
  if LHost = nil then Exit;
  LHost.setAttribute('hidden', 'hidden');
  if not isObject(APhrase['opening']) then Exit;
  D := TJSObject(APhrase['opening']);
  if not isArray(D['steps']) then Exit;
  LSteps := TJSArray(D['steps']);
  LEnd := Trunc(JNum(D, 'phrase_end_step', 0));
  LKit := Trunc(JNum(D, 'kit_eligible_step', 0));
  if (LKit > 0) and (LEnd = LKit) and (El('save-entrance-wrap') <> nil) then
    El('save-entrance-wrap').removeAttribute('hidden');
  LMoving := 0;
  LPrevious := -1;
  LIntervals := 0;
  LSplit := Trunc(JNum(D, 'split_step', 0));
  LContour := '<div class="opening-track">Source';
  LGuitar := '<div class="opening-track">Guitar';
  LFigure := '';
  if JBool(D, 'figure_selected') then
    LFigure := '<div class="opening-track">Repeat';
  LBass := '<div class="opening-track">Linked';
  LBreaks := '<div class="opening-track">Breaks';
  LHasBreaks := False;
  LPairs := '<div class="opening-track opening-pairs">Pairs';
  LHasPairs := False;
  LDrums := '<div class="opening-track">Kit';
  for I := 0 to 15 do
  begin
    LAction := 0;
    LStep := nil;
    if I < LSteps.length then
    begin
      LStep := TJSObject(LSteps[I]);
      LAction := Trunc(JNum(LStep, 'action', 0));
    end;
    case LAction of
      1:
        begin
          LMark := '●';
          LDetail := 'Single pick';
          LSubCount := Trunc(JNum(LStep, 'sub_count', 0));
          if LSubCount in [2, 3] then
          begin
            LMark := IntToStr(LSubCount);
            LDetail := LMark + ' notes. Semitones from first note ' +
              IntToStr(Trunc(JNum(LStep, 'sub_delta_1', 0)));
            if LSubCount = 3 then
              LDetail := LDetail + ', ' + IntToStr(Trunc(JNum(LStep, 'sub_delta_2', 0)));
          end;
          if JBool(LStep, 'moving_series') then
          begin
            Inc(LMoving);
            LDetail := LDetail + ' · moving harmonic series (experimental)';
          end;
          if JBool(D, 'figure_selected') and JBool(LStep, 'figure_attack') then
          begin
            LDetail := LDetail + ' · Repeated opening rhythm';
            if JBool(LStep, 'source_band_accent') then
              LDetail := LDetail + ' · Bass and drums accent this step in both source bars';
          end;
          LGuitar := LGuitar + '<span class="attack" title="' + EscapeHtml(LDetail) +
            '" aria-label="' + EscapeHtml(LDetail) + '">' + LMark + '</span>';
        end;
      2: LGuitar := LGuitar + '<span>–</span>';
      else LGuitar := LGuitar + '<span>·</span>';
    end;
    if LFigure <> '' then
    begin
      if (LAction <> 1) or not JBool(LStep, 'figure_attack') then
        LFigure := LFigure + '<span aria-hidden="true">·</span>'
      else if JBool(LStep, 'source_band_accent') then
        LFigure := LFigure + '<span class="attack" role="img" aria-label="Repeated lead with source bass and drums">◆</span>'
      else
        LFigure := LFigure + '<span class="attack" role="img" aria-label="Repeated lead">●</span>';
    end;
    if I = LSplit then LPrevious := -1;
    LPitch := -1;
    if (LAction = 1) and JBool(LStep, 'contour_evidence') then
    begin
      LIndex := I;
      LPart := 'head';
      if I >= LSplit then
      begin
        LIndex := I - LSplit + Trunc(JNum(D, 'answer_start_step', 0));
        LPart := 'answer';
      end;
      if isObject(D[LPart]) then
      begin
        LSource := TJSObject(D[LPart]);
        if isArray(LSource['lead_attacks']) then
        begin
          LNotes := TJSArray(LSource['lead_attacks']);
          if (LIndex >= 0) and (LIndex < LNotes.length) then LPitch := Trunc(Double(LNotes[LIndex]));
        end;
      end;
    end;
    if LPitch < 0 then LContour := LContour + '<span>·</span>'
    else
    begin
      LTip := 'Estimated MIDI note ' + IntToStr(LPitch);
      if LPrevious < 0 then LSign := '●'
      else
      begin
        Inc(LIntervals);
        if LPitch > LPrevious then LSign := '↑'
        else if LPitch < LPrevious then LSign := '↓'
        else LSign := '=';
        LTip := LTip + ' · change in semitones ' + IntToStr(LPitch - LPrevious);
      end;
      LPrevious := LPitch;
      LContour := LContour + '<span class="attack" title="' + LTip + '" aria-label="' +
        LTip + '">' + LSign + '</span>';
    end;
    if (LAction = 1) and ((Trunc(JNum(LStep, 'shared_parts', 0)) and 2) <> 0) then
      LBass := LBass + '<span class="attack">●</span>'
    else LBass := LBass + '<span>·</span>';
    { A missing bass link says nothing about the backing in older reports. }
    if JBool(LStep, 'backing_break') or JBool(LStep, 'backing_break_evidence') then
    begin
      LHasBreaks := True;
      LTip := 'Step ' + IntToStr(I + 1) + ' · ';
      if JBool(LStep, 'backing_break') then
      begin
        LTip := LTip + 'WFC leaves room behind the lead';
        LMark := '◆';
        LBreaks := LBreaks + '<span class="attack"';
      end
      else
      begin
        LTip := LTip + 'Possible backing break in the source only';
        LMark := '◇';
        LBreaks := LBreaks + '<span';
      end;
      LBreaks := LBreaks + ' role="img" title="' + LTip + '" aria-label="' +
        LTip + '">' + LMark + '</span>';
    end
    else
      LBreaks := LBreaks + '<span aria-hidden="true">·</span>';
    if JBool(LStep, 'pair_eligible') then
    begin
      LHasPairs := True;
      LFirstInterval := Trunc(JNum(LStep, 'first_interval', 0));
      LSecondInterval := Trunc(JNum(LStep, 'second_interval', 0));
      LTip := 'Step ' + IntToStr(I + 1);
      if LFirstInterval > 0 then LTip := LTip + ' · First half +' + IntToStr(LFirstInterval);
      if LSecondInterval > 0 then LTip := LTip + ' · Second half +' + IntToStr(LSecondInterval);
      LTip := LTip + ' semitones';
      if JNum(LStep, 'resolve_pitch', 0) > 0 then
        LTip := LTip + ' · One pitch strengthens in the second half (experimental)';
      if JBool(LStep, 'paired') then
      begin
        LTip := LTip + ' · WFC paired the line';
        LPairs := LPairs + '<span class="attack"';
      end
      else
      begin
        LTip := LTip + ' · Solo line';
        LPairs := LPairs + '<span class="solo"';
      end;
      if LFirstInterval > 0 then LMark := IntToStr(LFirstInterval) else LMark := '·';
      if LSecondInterval > 0 then LMark := LMark + '<br>' + IntToStr(LSecondInterval)
      else if JNum(LStep, 'resolve_pitch', 0) > 0 then LMark := LMark + '<br>1'
      else LMark := LMark + '<br>·';
      LPairs := LPairs + ' role="img" title="' + LTip + '" aria-label="' +
        LTip + '">' + LMark + '</span>';
    end
    else LPairs := LPairs + '<span aria-hidden="true">·</span>';
    if I < LKit then LDrums := LDrums + '<span class="closed">×</span>'
    else LDrums := LDrums + '<span>○</span>';
  end;
  LBreakKey := '';
  if LHasBreaks then
  begin
    LBreaks := LBreaks + '</div>';
    LBreakKey := '<p>◆ WFC leaves room behind the lead · ◇ Possible break in the source only. ' +
      'Low frequencies dip in the mix. Individual parts may still be playing.</p>';
  end
  else
    LBreaks := '';
  if LFigure <> '' then LFigure := LFigure + '</div>';
  LCount := Trunc(JNum(D, 'figure_candidates', 0));
  if LCount > 0 then
  begin
    LBreakKey := LBreakKey + '<p><strong>' +
      IfThen(JBool(D, 'automatic_figure', False), 'WFC chose a repeating figure',
        IfThen(JBool(D, 'require_figure', False), 'Required repeated rhythm', 'Suggested repeated rhythm')) +
      '</strong> · ' +
      IntToStr(LCount) + ' possible openings keep the figure from the focused passage. ';
    if JBool(D, 'figure_selected') then
      LBreakKey := LBreakKey + 'The Repeat row shows the lead rhythm WFC kept in both bars. ' +
        '◆ marks a bass and drum accent in the source. The new backing can vary.</p>'
    else
      LBreakKey := LBreakKey + 'WFC left the rhythm free for this take.</p>';
  end;
  LCount := Trunc(JNum(D, 'exchange_candidates', 0));
  if LCount > 0 then
  begin
    LBreakKey := LBreakKey + '<p><strong>Guitar exchange</strong> · ' +
      IntToStr(LCount) + ' of ' + IntToStr(Trunc(JNum(D, 'candidate_count', 0))) +
      ' openings could keep the spacing between breaks. ';
    if JBool(D, 'exchange_selected') then
      LBreakKey := LBreakKey + 'WFC kept the starts of ' +
        IntToStr(Trunc(JNum(D, 'exchange_groups', 0))) + ' breaks from the focused passage.</p>'
    else
      LBreakKey := LBreakKey + 'WFC left the spacing free for this take.</p>';
  end;
  if JBool(D, 'develop_answer', False) or JBool(D, 'automatic_answers', False) then
  begin
    LCount := Trunc(JNum(D, 'backed_answers', 0));
    LBreakKey := LBreakKey + '<p><strong>' +
      IfThen(JBool(D, 'automatic_answers', False), 'WFC had measured return choices', 'Return variation') +
      '</strong> · ' +
      IntToStr(LCount) + IfThen(LCount = 1, ' compatible measured ending',
      ' compatible measured endings') + '. ';
    if JBool(D, 'automatic_answers', False) and (LCount > 0) then
      LBreakKey := LBreakKey + 'These were available choices, not a claim that a measured ending played. Check Hook returns below for this take.</p>'
    else if LCount > 0 then
      LBreakKey := LBreakKey + 'WFC can use a measured ending while preserving the hook timing, retain the original hook, or use its usual variation.</p>'
    else if JBool(D, 'exchange_selected', False) then
      LBreakKey := LBreakKey + 'This take prioritized the measured guitar exchange; no separate backed ending was available. Other returns can retain the hook or use WFC''s usual variation.</p>'
    else
      LBreakKey := LBreakKey + 'No separate backed ending was available. WFC can retain the hook or use its usual variation.</p>';
  end;
  if LHasPairs then
  begin
    LPairs := LPairs + '</div>';
    LBreakKey := LBreakKey + '<p>Pairs show the distance between notes in semitones. ' +
      'Read each step from top to bottom. A 1 below a pair means one pitch returns alone. ' +
      'Filled cells play the pair. Outlined cells keep a solo line.</p>';
  end
  else LPairs := '';
  LText := 'Guitar ends after ' + IntToStr(LEnd) + ' eighths · ' +
    IntToStr(Trunc(JNum(D, 'candidate_count', 0))) + ' legal choices · ' +
    IntToStr(Trunc(JNum(D, 'focus_matches', 0))) + ' matching source motifs';
  if LMoving > 0 then LText := LText + ' · ' + IntToStr(LMoving) +
    ' picks based on moving harmonics';
  LFactor := Trunc(JNum(D, 'focus_factor', 1));
  if LFactor > 1 then
    LText := LText + ' · ×' + IntToStr(LFactor) + ' weight per matching fragment';
  LHarmony := Trunc(JNum(D, 'harmony_velocity_pct', 100));
  if (LHarmony > 0) and (LHarmony < 100) then
    LText := LText + ' · harmony velocity scaled to ' + IntToStr(LHarmony) + '% until the kit is eligible';
  if isObject(D['head']) then
  begin
    LSource := TJSObject(D['head']);
    LRate := Trunc(JNum(LSource, 'sample_rate', 0));
    if LRate > 0 then LText := LText + ' · Head from ' +
      FloatToStrF(JNum(LSource, 'first_frame', 0) / LRate, ffFixed, 8, 2) + '–' +
      FloatToStrF(JNum(LSource, 'end_frame', 0) / LRate, ffFixed, 8, 2) + ' s';
    if isObject(LSource['recurrence']) then
    begin
      LRepeat := TJSObject(LSource['recurrence']);
      case Trunc(JNum(LRepeat, 'role', 2)) of
        0: LPart := 'bass';
        1: LPart := 'harmony';
        else LPart := 'lead';
      end;
      LText := LText + ' · Source repeats ' + IntToStr(2 * Trunc(JNum(LRepeat, 'lag_phrases', 0))) +
        ' bars later (' + LPart + ' matches on ' + IntToStr(Trunc(JNum(LRepeat, 'matches', 0))) +
        '/16 steps, lead on ' + IntToStr(Trunc(JNum(LRepeat, 'lead_matches', 0))) +
        '/16, shift +' + IntToStr(Trunc(JNum(LRepeat, 'shift', 0))) + ' mod 12)';
    end;
  end;
  if isObject(D['answer']) then
  begin
    LSource := TJSObject(D['answer']);
    LRate := Trunc(JNum(LSource, 'sample_rate', 0));
    if LRate > 0 then LText := LText + ' · Answer from ' +
      FloatToStrF(JNum(LSource, 'first_frame', 0) / LRate, ffFixed, 8, 2) + '–' +
      FloatToStrF(JNum(LSource, 'end_frame', 0) / LRate, ffFixed, 8, 2) + ' s';
  end;
  LReturns := '';
  LComparisons := '';
  if isArray(APhrase['phrases']) then
  begin
    LRows := TJSArray(APhrase['phrases']);
    for I := 0 to LRows.length - 1 do
    begin
      LRow := TJSObject(LRows[I]);
      LComparisons := LComparisons + PerformanceComparison(LRow, I);
      if I = 0 then Continue;
      if not (JBool(LRow, 'return_suggested') or JBool(LRow, 'plays_hook')) then Continue;
      LBar := IntToStr(Trunc(JNum(LRow, 'start_bar', 0)) + 1);
      if JBool(LRow, 'return_pinned') then LReason := 'required'
      else if JBool(LRow, 'plays_hook') then LReason := 'chosen'
      else LReason := 'passed over';
      LAnswerAttr := '';
      if isObject(LRow['hook_answer']) then
      begin
        if JStr(TJSObject(LRow['hook_answer']), 'kind', '') = 'backed' then
        begin
          if JBool(LRow, 'plays_hook', False) then
            LReason := LReason + ' · varied measured ending'
          else
            LReason := LReason + ' · backed ending considered';
          LAnswerAttr := ' data-answer="backed"';
        end
        else
          LReason := LReason + ' · new answer';
        if TJSObject(LRow['hook_answer']).hasOwnProperty('prior_weight') and
           TJSObject(LRow['hook_answer']).hasOwnProperty('weight') then
          LReason := LReason + ' · weight ' +
            IntToStr(Trunc(JNum(TJSObject(LRow['hook_answer']), 'prior_weight', 0))) + '→' +
            IntToStr(Trunc(JNum(TJSObject(LRow['hook_answer']), 'weight', 0)));
        if TJSObject(LRow['hook_answer']).hasOwnProperty('motion') then
          LReason := LReason + ' · motion ' +
            IntToStr(Trunc(JNum(TJSObject(LRow['hook_answer']), 'motion', 0)));
      end;
      LReturns := LReturns + '<button type="button" data-return="' + LBar + '"' +
        LAnswerAttr + ' class="' +
        IfThen(JBool(LRow, 'plays_hook'), 'supported', '') + '" title="Stage bar ' + LBar +
        ' for Styles · slot weight ' + IntToStr(Trunc(JNum(LRow, 'return_weight', 0))) +
        '">Bar ' + LBar + ' · ' + LReason + '</button>';
    end;
    if LReturns = '' then LReturns := 'No planned returns. ';
    LReturns := '<p>Hook returns · choose a bar to require it on the next Styles solve.</p>' +
      '<div class="opening-links">' + LReturns +
      '<button type="button" data-return="-1">Opening only</button>' +
      '<button type="button" data-return="0">Let WFC decide</button></div>';
  end;
  LWindows := '';
  if isArray(D['ending_counts']) then
  begin
    LChoices := TJSArray(D['ending_counts']);
    LWindows := '<p>Choose the drum window for your next style generation. Highlighted ends had support in this solve. Other ends can be tried.</p><div class="opening-links">';
    for I := 2 to 16 do
    begin
      LCount := 0;
      if I < LChoices.length then LCount := Trunc(Double(LChoices[I]));
      LWindows := LWindows + '<button type="button" data-end="' + IntToStr(I) + '" class="' +
        IfThen(LCount > 0, 'supported', '') + '" title="' + IntToStr(LCount) +
        ' combinations in this solve">' + IntToStr(I) + '</button>';
    end;
    LWindows := LWindows + '<button type="button" data-end="0">Auto</button></div>' +
      '<p id="opening-next" aria-live="polite"></p>';
  end;
  if LIntervals > 0 then
  begin
    LContour := LContour + '</div>';
    LText := LText + ' · Source arrows show ' + IntToStr(LIntervals) +
      ' estimated pitch changes. Each ● starts a fragment. The performed notes can differ.';
  end
  else
  begin
    LContour := '';
    if JBool(D, 'follow_contour') then LText := LText + ' · No usable lead intervals in these fragments';
  end;
  LHost.innerHTML := '<strong>Opening plan · Experimental</strong><p>' + EscapeHtml(LText) +
    '</p>' + LGuitar + '</div>' + LFigure + LContour + LBass + '</div>' + LBreaks + LPairs + LDrums + '</div>' +
    '<p>● pick or linked bass accent · 2 or 3 notes per step · – hold · × locked rest · ○ kit eligible</p>' +
    LBreakKey + LComparisons + LReturns + LWindows;
  LHost.removeAttribute('hidden');
end;

function TStudioLearnWorkbench.StageOpeningReturn(const AValue: String;
  const ABacked: Boolean): Boolean;
var
  LStep: Integer;
begin
  Result := False;
  LStep := StrToIntDef(AValue, -2);
  if (LStep < -1) or (LStep = 1) or ((LStep > 0) and (LStep mod 2 = 0)) then Exit;
  InputEl('style-gen-hook').checked := True;
  case LStep of
    -1: SelectEl('style-gen-returns').value := 'off';
    0: SelectEl('style-gen-returns').value := 'auto';
    else
      begin
        if ABacked then SelectEl('style-gen-returns').value := 'vary-pin'
        else SelectEl('style-gen-returns').value := 'pin';
        InputEl('style-gen-bar').value := AValue;
      end;
  end;
  InputEl('style-gen-bar').disabled := LStep <= 0;
  Result := True;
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
  if Assigned(FTabSwitcher) then
    FTabSwitcher(ATab);
end;

procedure TStudioLearnWorkbench.SetVisibleTab(const ATab: String);
begin
  if FVisibleTab <> ATab then window.scrollTo(0, 0);
  FVisibleTab := ATab;
  if ATab = 'library' then RestoreSlice;
  CaptureWorkspace;
  if FOpenMicPanel <> nil then
    FOpenMicPanel.SetTabVisible(ATab = 'openmic');
  if FInpaintStudio <> nil then
    FInpaintStudio.SetVisible((ATab = 'compose') and (FStageMode = 'xray') and
      (FGraphMode = 'inpaint'));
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
  SyncListeningQuestion;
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

procedure TStudioLearnWorkbench.OpenSongInpaint(const AJobId: String; const AMixer: Boolean);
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
  SwitchGraphMode(IfThen(AMixer, 'mixer', 'inpaint'));
  SyncXRaySongHeader;
  if (FActiveXRay = nil) or (FActiveXRayJobId <> LTarget) then
    LoadJobXRay(LTarget);
  window.scrollTo(0, 0);
end;

procedure TStudioLearnWorkbench.HandleInpaintJobSubmitted(const AJobId, ARequest: String);
begin
  if AJobId = '' then Exit;
  WatchGeneration(AJobId, ARequest);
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

procedure TStudioLearnWorkbench.PrepareReview;
begin
  { A newly selected Stage row has no player source until the first listen.
    Let Review prime that take without switching an existing stem or reference. }
  if FToolsOpen and (FResultJobId <> '') and (FResultAudioSlot = '') then
    ShowJobResult(FResultJobId, False, False);
  SyncAuditionOffer;
  DrawToolAlbumChecks;
end;

procedure TStudioLearnWorkbench.SyncAuditionOffer;
var
  Hint: String;
  Enabled: Boolean;
  Audio: TJSHTMLAudioElement;
begin
  if El('audition-submit') = nil then Exit;
  Audio := AudioEl('learn-result-audio');
  Enabled := False;
  if FSharingAudition then Hint := 'Verifying this take…'
  else if not FOnline then Hint := 'Reconnect to Studio to share this take.'
  else if (FResultJobId = '') or (FResultAudioSlot <> 'after') or
    (FResultPart < 0) or (FResultPart > 6) then Hint := 'Choose a generated mix or instrument.'
  else if (Audio = nil) or (Audio.src = '') or (Audio.error <> nil) then
    Hint := 'Audio unavailable. Try playing this take again.'
  else if Audio.readyState < 1 then Hint := 'Loading this take…'
  else if (FLoopStart >= 0) and (FLoopEnd <= FLoopStart) then
    Hint := 'Finish the loop or clear it first.'
  else
  begin
    Enabled := True;
    Hint := El('np-part').textContent + ' · ';
    if FLoopStart >= 0 then
      Hint := Hint + PlaybackClockText(FLoopStart, True) + ' – ' + PlaybackClockText(FLoopEnd, True)
    else Hint := Hint + 'whole take';
  end;
  TJSHTMLButtonElement(El('audition-submit')).disabled := not Enabled;
  if El('audition-link') <> nil then TJSHTMLButtonElement(El('audition-link')).disabled := not Enabled;
  if El('audition-scope') <> nil then El('audition-scope').textContent := Hint;
  SyncComparePins(Enabled);
  SyncListeningQuestion;
end;

procedure TStudioLearnWorkbench.ShareAudition(const ALinkOnly: Boolean);
var
  Job, Master, Question, Path: String;
  Part, Seq: Integer;
  First, Limit: Double;
  Audio: TJSHTMLAudioElement;
  Summary, Body, Reply: TJSObject;
  Response: TJSResponse;
  Field: TJSHTMLInputElement;
begin
  if FSharingAudition or (FCollabPanel = nil) then Exit;
  Field := InputEl('audition-question');
  if Field = nil then Exit;
  Question := Trim(Field.value);
  if Question = '' then
  begin
    Field.focus;
    ShowToast('What should the other listener pay attention to?');
    Exit;
  end;
  Job := FResultJobId;
  Part := FResultPart;
  Master := FResultMasterId;
  First := FLoopStart;
  Limit := FLoopEnd;
  Seq := FResultAudioSeq;
  Path := AuditionAudioPath(Job, Part, Master);
  Audio := AudioEl('learn-result-audio');
  if (Audio = nil) or (Audio.readyState < 1) or (Audio.error <> nil) or
     (Audio.getAttribute('src') <> Path) or (FResultAudioSlot <> 'after') or
     (Audio.currentSrc <> Audio.src) then
  begin
    ShowToast('Load the generated mix or part you want to share.', True);
    Exit;
  end;
  FSharingAudition := True;
  SyncAuditionOffer;
  try
    try
      Summary := await(TJSObject, FCollabPanel.ResolveAudition(Job, Master, Question, Part, First, Limit));
      if (FResultAudioSeq <> Seq) or (FResultJobId <> Job) or
         (FLoopStart <> First) or (FLoopEnd <> Limit) or (Trim(Field.value) <> Question) or
         (Audio.getAttribute('src') <> Path) or (Audio.error <> nil) then
        raise Exception.Create('The selection changed. Nothing was shared.');
      if ALinkOnly then
      begin
        InputEl('audition-url').value := window.location.origin + window.location.pathname +
          FCollabPanel.AuditionFragment(Summary);
        El('audition-link-box').removeAttribute('hidden');
        InputEl('audition-url').focus;
        InputEl('audition-url').select;
        Exit;
      end;
      Body := TJSObject.new;
      Body['producer_agent_id'] := 'operator-ui';
      Body['operation'] := 'audition';
      Body['title'] := 'Listen together · ' + JStr(Summary, 'part');
      Body['artifact_summary'] := Summary;
      Response := await(TJSResponse, ApiFetch('/api/studio/collab/submit', 'POST', TJSJSON.stringify(Body)));
      if not Response.ok then raise Exception.Create('Review could not be confirmed. Check Collaboration.');
      Reply := TJSObject(await(JSValue, Response.json));
      if JStr(Reply, 'review_id') = '' then raise Exception.Create('Check Collaboration for the saved review.');
      if Trim(JStr(TabDraft('question.' + Job), 'question')) = Question then
        StoreTabDraft('question.' + Job, nil);
      if (FResultJobId = Job) and (Trim(Field.value) = Question) then
      begin
        Field.value := '';
        El('audition-link-box').setAttribute('hidden', '');
      end;
      FCollabPanel.RefreshStatusBadge;
      ShowToast('Saved to Collaboration. Open the review there to hear it again.');
    except
      on E: Exception do ShowToast(E.Message, True);
    end;
  finally
    FSharingAudition := False;
    SyncAuditionOffer;
  end;
end;

procedure TStudioLearnWorkbench.HandleCollabOpenAudition(const ASummary: TJSObject);
begin
  Inc(FAuditionOpenSeq);
  OpenAudition(ASummary, FAuditionOpenSeq, True);
end;

procedure TStudioLearnWorkbench.AuditionNotice(const AMessage: String);
begin
  if El('audition-error') = nil then Exit;
  if AMessage = '' then El('audition-error').setAttribute('hidden', '')
  else
  begin
    El('audition-error-text').textContent := AMessage;
    El('audition-error').removeAttribute('hidden');
  end;
end;

function TStudioLearnWorkbench.StartWorkspace: Boolean;
var
  Saved, Cue, Row: TJSObject;
  Tab: String;
begin
  Result := False;
  if FResultJobId <> '' then Exit;
  if Copy(window.location.hash, 1, 8) = '#listen=' then Exit(True);
  Saved := TabDraft('workspace');
  if Saved = nil then Exit;
  Tab := JStr(Saved, 'tab');
  if (Tab = 'compose') or (Tab = 'synth') then GoMainTab(Tab);
  if JStr(Saved, 'cue') = '' then Exit;
  Result := True;
  Cue := FCollabPanel.ParseAuditionFragment(JStr(Saved, 'cue'));
  Row := FindJobById(JStr(Cue, 'job_id'));
  if not SameTake(Row, Cue) or (ResumeSeconds(Cue) < 0) then
  begin
    StoreTabDraft('workspace', nil);
    AuditionNotice('Your last take is unavailable or has changed. Select another take on Stage.');
    Exit;
  end;
  Inc(FAuditionOpenSeq);
  OpenAudition(Cue, FAuditionOpenSeq, False, -1, Saved);
end;

procedure TStudioLearnWorkbench.CaptureWorkspace;
var
  Saved, Cue: TJSObject;
  Player: TJSHTMLAudioElement;
  Position, Source, Parent, MixerAt: Double;
begin
  if FInpaintStudio <> nil then FInpaintStudio.PersistDrafts;
  if not FListingReady or (FWorkspaceLoading <> nil) then Exit;
  { Keep the last verified cue while its audio element changes source. A tab
    switch or reload during metadata loading must still recover both the safe
    workspace location and the last coordinates we successfully captured. }
  Saved := TabDraft('workspace');
  if Saved = nil then Saved := TJSObject.new;
  Saved['tab'] := FVisibleTab;
  if (FWorkspaceCue <> nil) and (JStr(FWorkspaceCue, 'job_id') = FResultJobId) then
  begin
    Player := AudioEl('learn-result-audio');
    if (Player = nil) or (Player.readyState < 1) or (Player.error <> nil) or
       (Player.src = '') or (Player.src <> Player.currentSrc) then
    begin
      StoreTabDraft('workspace', Saved);
      Exit;
    end;
    Position := FTakePosition;
    Source := FSourcePosition;
    Parent := FParentPosition;
    if FResultAudioSlot = 'orig' then Source := Player.currentTime
    else if FResultAudioSlot = 'before' then Parent := Player.currentTime
    else if FResultAudioSlot = 'after' then
    begin
      if (FResultPart <> JNum(FWorkspaceCue, 'part_index')) or
         (JStr(FWorkspaceCue, 'master_id') <> FResultMasterId) then Exit;
      Position := Player.currentTime;
      if Player.ended then Position := 0;
    end
    else Exit;
    MixerAt := -1;
    if (FInpaintStudio <> nil) and (FStageMode = 'xray') and (FVisibleTab = 'compose') then
      MixerAt := FInpaintStudio.MixerCue(FResultJobId);
    if MixerAt >= 0 then Position := MixerAt;
    Cue := CapturePosition(FWorkspaceCue, Position, FLoopStart, FLoopEnd);
    if Cue = nil then Exit;
    JSDelete(Saved, 'panel');
    JSDelete(Saved, 'mixer');
    if MixerAt >= 0 then Saved['mixer'] := True;
    Saved['cue'] := FCollabPanel.AuditionFragment(Cue);
    Saved['source'] := Source;
    Saved['parent'] := Parent;
    Saved['slot'] := FResultAudioSlot;
    JSDelete(Saved, 'active_pin');
    if (FConfirmedPin <> nil) and ActiveComparePin(FConfirmedPin) then
    begin
      if FConfirmedPin = FComparePins[0] then Saved['active_pin'] := 0
      else if FConfirmedPin = FComparePins[1] then Saved['active_pin'] := 1;
    end;
    if FToolsOpen then Saved['panel'] := FActiveToolTab;
  end
  else if (FResultAudioSlot <> '') and (FResultJobId <> '') then
  begin
    StoreTabDraft('workspace', Saved);
    Exit;
  end;
  StoreTabDraft('workspace', Saved);
end;

procedure TStudioLearnWorkbench.ConfirmWorkspaceAudio;
var
  Seq: Integer;
  Job, Master: String;
  Part: Integer;
  Cue: TJSObject;
  Player: TJSHTMLAudioElement;
begin
  if not FListingReady or not FOnline or (FResultAudioSlot <> 'after') then Exit;
  Player := AudioEl('learn-result-audio');
  Job := FResultJobId;
  Master := FResultMasterId;
  Part := FResultPart;
  Seq := FResultAudioSeq;
  if (Job = '') or (Part < 0) or (Part > 6) or (Player = nil) or
     (Player.getAttribute('src') <> AuditionAudioPath(Job, Part, Master)) then Exit;
  if (JStr(FWorkspaceCue, 'job_id') <> Job) or
     (JStr(FWorkspaceCue, 'master_id') <> Master) or (JNum(FWorkspaceCue, 'part_index', -1) <> Part) then
  begin
    FWorkspaceCue := nil;
    try
      Cue := await(TJSObject, FCollabPanel.ResolveAudition(Job, Master, 'Resume listening', Part, -1, -1));
      if (Seq <> FResultAudioSeq) or (Job <> FResultJobId) then Exit;
      FWorkspaceCue := Cue;
    except
      on E: Exception do
      begin
        if (Seq = FResultAudioSeq) and (Job = FResultJobId) then
        begin
          StoreTabDraft('workspace', nil);
          ShowToast('This take could not be verified for reopening.', True);
        end;
        Exit;
      end;
    end;
  end;
  CaptureWorkspace;
end;

procedure TStudioLearnWorkbench.FinishWorkspace;
var
  Saved: TJSObject;
  Panel, Slot: String;
begin
  Saved := FWorkspaceLoading;
  if Saved = nil then Exit;
  FWorkspaceLoading := nil;
  if (FWorkspaceSeq <> FResultAudioSeq) or (FResultAudioSlot <> 'after') then Exit;
  Panel := JStr(Saved, 'panel');
  Slot := JStr(Saved, 'slot');
  FSourcePosition := Max(0.0, JNum(Saved, 'source'));
  FParentPosition := Max(0.0, JNum(Saved, 'parent'));
  if JBool(Saved, 'mixer') and (FVisibleTab = 'compose') then
    OpenSongInpaint(FResultJobId, True)
  else
  begin
    if (Panel = 'stems') or (Panel = 'organize') or (Panel = 'master') or
       (Panel = 'remix') or (Panel = 'xray') then SetToolsOpen(True, Panel);
    if (Slot = 'orig') or (Slot = 'before') then
    begin
      FWorkspaceReference := Slot;
      ResumeReference;
    end;
  end;
end;

procedure TStudioLearnWorkbench.ResumeReference;
var
  Slot: String;
begin
  if (FWorkspaceReference = '') or (FActiveXRayJobId <> FResultJobId) then Exit;
  Slot := FWorkspaceReference;
  FWorkspaceReference := '';
  if (FWorkspaceSeq <> FResultAudioSeq) or (FResultAudioSlot <> 'after') then Exit;
  if ((Slot = 'orig') and JBool(FActiveXRay, 'has_original_reference')) or
     ((Slot = 'before') and (JStr(FActiveXRay, 'before_job_id') <> '')) then
    PlayCompareSlot(Slot, False)
  else AuditionNotice('Your previous reference is unavailable. The saved take is paused.');
end;

procedure TStudioLearnWorkbench.ReadAuditionLink;
var
  Fragment: String;
  Cue: TJSObject;
begin
  if not FListingReady or not FOnline or (FCollabPanel = nil) then Exit;
  Fragment := window.location.hash;
  if Fragment = FLastAuditionHash then Exit;
  FLastAuditionHash := Fragment;
  Inc(FAuditionOpenSeq);
  AuditionNotice('');
  if Copy(Fragment, 1, 8) <> '#listen=' then Exit;
  Cue := FCollabPanel.ParseAuditionFragment(Fragment);
  if Cue = nil then
  begin
    AuditionNotice('Incomplete listening link. Ask for a fresh link from Review.');
    Exit;
  end;
  OpenAudition(Cue, FAuditionOpenSeq, False);
end;

procedure TStudioLearnWorkbench.ShowAuditionReceipt(const ACue: TJSObject);
var
  Caption: String;
  Rate, First, Limit: Double;
begin
  if El('seat-audition') = nil then Exit;
  if (InputEl('audition-question') <> nil) and (TabDraft('question.' + FResultJobId) = nil) then
    InputEl('audition-question').value := JStr(ACue, 'question');
  FSharedAudition := ACue;
  SyncListeningQuestion;
  if ACue = nil then
  begin
    El('seat-audition').setAttribute('hidden', '');
    Exit;
  end;
  Rate := JNum(ACue, 'sample_rate');
  First := JNum(ACue, 'start_frame');
  Limit := JNum(ACue, 'end_frame');
  Caption := JStr(ACue, 'part') + ' · ';
  if (First = 0) and (Limit = JNum(ACue, 'frame_count')) then Caption := Caption + 'Whole take'
  else Caption := Caption + PlaybackClockText(First / Rate, True) + ' – ' + PlaybackClockText(Limit / Rate, True);
  El('seat-audition-part').textContent := Caption;
  El('seat-question').textContent := JStr(ACue, 'question');
  El('seat-receipt').textContent := JStr(ACue, 'job_id') + #10 +
    'Frames [' + IntToStr(Trunc(First)) + ', ' + IntToStr(Trunc(Limit)) +
    ') at ' + IntToStr(Trunc(Rate)) + ' Hz' + #10 + 'WAV SHA-256 ' + JStr(ACue, 'wav_sha256');
  El('seat-audition').removeAttribute('hidden');
  RememberPinReceipt(0);
  RememberPinReceipt(1);
end;

function CompareKey(const AIndex: Integer): String;
begin
  Result := 'pythian.compare.' + IntToStr(AIndex) + '.v1';
end;

function TStudioLearnWorkbench.CompareFrame(const ACue: TJSObject): Double;
var
  First, Limit: Double;
begin
  First := JNum(ACue, 'start_frame');
  Limit := JNum(ACue, 'end_frame');
  if not isUndefined(ACue['pin_frame']) and not isNumber(ACue['pin_frame']) then Exit(-1);
  Result := JNum(ACue, 'pin_frame', First);
  if (Result < First) or (Result >= Limit) or (Trunc(Result) <> Result) or
     (((First > 0) or (Limit < JNum(ACue, 'frame_count'))) and (Result <> First)) then
    Result := -1;
end;

function TStudioLearnWorkbench.ActiveComparePin(const ACue: TJSObject): Boolean;
var
  Rate: Double;
begin
  Result := (ACue <> nil) and (FConfirmedPin = ACue) and (FResultAudioSlot = 'after') and
    (JStr(ACue, 'job_id') = FResultJobId) and (FResultPart = JNum(ACue, 'part_index')) and
    (FResultMasterId = JStr(ACue, 'master_id'));
  if not Result then Exit;
  Rate := JNum(ACue, 'sample_rate');
  if (JNum(ACue, 'start_frame') > 0) or (JNum(ACue, 'end_frame') < JNum(ACue, 'frame_count')) then
    Result := (Round(FLoopStart * Rate) = JNum(ACue, 'start_frame')) and
      (Round(FLoopEnd * Rate) = JNum(ACue, 'end_frame'))
  else Result := FLoopStart < 0;
end;

function TStudioLearnWorkbench.LinkedFrame(const AFrom, ATo: TJSObject;
  const ASeconds: Double): Double;
var
  FromAnchor, ToAnchor, Cursor, FromRate, ToRate, Target: Double;
begin
  Result := -1;
  if (AFrom = nil) or (ATo = nil) or IsNaN(ASeconds) or IsInfinite(ASeconds) then Exit;
  FromRate := JNum(AFrom, 'sample_rate');
  ToRate := JNum(ATo, 'sample_rate');
  if (FromRate <= 0) or (ToRate <= 0) then Exit;
  FromAnchor := CompareFrame(AFrom);
  ToAnchor := CompareFrame(ATo);
  if (FromAnchor < 0) or (ToAnchor < 0) then Exit;
  Cursor := Round(ASeconds * FromRate);
  if (Cursor < JNum(AFrom, 'start_frame')) or (Cursor >= JNum(AFrom, 'end_frame')) then Exit;
  Target := ToAnchor + Round((Cursor - FromAnchor) / FromRate * ToRate);
  if (Target >= JNum(ATo, 'start_frame')) and (Target < JNum(ATo, 'end_frame')) then
    Result := Target;
end;

procedure TStudioLearnWorkbench.BindPinLink;
var
  Button: TJSElement;
begin
  Button := El('pin-link');
  if Button = nil then Exit;
  FLinkPins := JBool(TabDraft('compare'), 'linked', False);
  Listen(Button, 'click', procedure(AE: TJSEvent)
  var
    Pref: TJSObject;
  begin
    FLinkPins := not FLinkPins;
    Pref := TJSObject.new;
    Pref['linked'] := FLinkPins;
    StoreTabDraft('compare', Pref);
    SyncAuditionOffer;
  end);
end;

procedure TStudioLearnWorkbench.StoreComparePin(const AIndex: Integer; const ACue: TJSObject);
var
  Key: String;
begin
  if FComparePins[AIndex] = FConfirmedPin then FConfirmedPin := nil;
  FComparePins[AIndex] := ACue;
  FPinReceipts[AIndex] := nil;
  RememberPinReceipt(AIndex);
  FPinSource[AIndex] := FSourcePosition;
  FPinParent[AIndex] := FParentPosition;
  Key := CompareKey(AIndex);
  try
    if ACue = nil then window.sessionStorage.removeItem(Key)
    else
    begin
      ACue['source_pos'] := FPinSource[AIndex];
      ACue['parent_pos'] := FPinParent[AIndex];
      window.sessionStorage.setItem(Key, FCollabPanel.AuditionFragment(ACue));
    end;
  except
    ShowToast('Browser storage unavailable. This change will last until reload.', True);
  end;
  SyncAuditionOffer;
end;

procedure TStudioLearnWorkbench.BindComparePin(const AIndex: Integer);
var
  Id: String;
  Stored: JSValue;
  Cue: TJSObject;
begin
  Id := 'pin-' + IfThen(AIndex = 0, 'A', 'B');
  try
    Stored := window.sessionStorage.getItem(CompareKey(AIndex));
    if isString(Stored) then
    begin
      Cue := FCollabPanel.ParseAuditionFragment(String(Stored));
      if (Cue <> nil) and (CompareFrame(Cue) >= 0) then
      begin
        FComparePins[AIndex] := Cue;
        FPinSource[AIndex] := Max(0.0, JNum(Cue, 'source_pos', 0));
        FPinParent[AIndex] := Max(0.0, JNum(Cue, 'parent_pos', 0));
      end
      else window.sessionStorage.removeItem(CompareKey(AIndex));
    end;
  except
    { Keep the pair usable in memory when the browser denies storage. }
  end;
  Listen(El(Id), 'click', procedure(AE: TJSEvent)
  begin
    Inc(FAuditionOpenSeq);
    if FComparePins[AIndex] = nil then CaptureComparePin(AIndex)
    else OpenAudition(FComparePins[AIndex], FAuditionOpenSeq, False, AIndex);
  end);
  Listen(El(Id + '-clear'), 'click', procedure(AE: TJSEvent)
  begin
    Inc(FAuditionOpenSeq);
    StoreComparePin(AIndex, nil);
    TJSHTMLElement(El(Id)).focus;
  end);
  SyncAuditionOffer;
end;

procedure TStudioLearnWorkbench.SyncComparePins(const ACanPin: Boolean);
var
  I: Integer;
  Id, Job, Detail, Hint, Title: String;
  Cue: TJSObject;
  Pick, Clear: TJSElement;
  Rate, First, Limit: Double;
  Active: Boolean;
begin
  if El('pin-note') = nil then Exit;
  for I := 0 to 1 do
  begin
    Id := 'pin-' + IfThen(I = 0, 'A', 'B');
    Pick := El(Id);
    Clear := El(Id + '-clear');
    Cue := FComparePins[I];
    TJSHTMLButtonElement(Pick).disabled := FPinBusy or not FOnline or ((Cue = nil) and not ACanPin);
    if Cue = nil then
    begin
      Clear.setAttribute('hidden', '');
      Pick.removeAttribute('aria-pressed');
      Pick.removeAttribute('title');
      Title := 'Pin this take';
      Detail := 'Choose a mix or part';
      if ACanPin then
      begin
        Detail := El('np-part').textContent + ' · current position';
        if FLoopStart >= 0 then Detail := El('np-part').textContent + ' · loop';
      end;
    end
    else
    begin
      Clear.removeAttribute('hidden');
      Job := JStr(Cue, 'job_id');
      Rate := JNum(Cue, 'sample_rate');
      First := JNum(Cue, 'start_frame');
      Limit := JNum(Cue, 'end_frame');
      Title := TrackShortTitle(FindJobById(Job));
      Detail := JStr(Cue, 'part') + ' · ' + PlaybackClockText(CompareFrame(Cue) / Rate, True);
      Active := ActiveComparePin(Cue);
      if (First > 0) or (Limit < JNum(Cue, 'frame_count')) then
        Detail := Detail + '–' + PlaybackClockText(Limit / Rate, True);
      Pick.setAttribute('aria-pressed', IfThen(Active, 'true', 'false'));
      Pick.setAttribute('title', Job + #10 + Detail + #10 + 'WAV SHA-256 ' + JStr(Cue, 'wav_sha256'));
      Title := FormatTrackDateShort(TrackCreatedMs(FindJobById(Job)), TJSDate.now) + ' · ' + Title;
    end;
    El(Id + '-title').textContent := Title;
    El(Id + '-cue').textContent := Detail;
  end;
  if El('pin-link') <> nil then
  begin
    if (FComparePins[0] = nil) or (FComparePins[1] = nil) then
      El('pin-link').setAttribute('hidden', '')
    else El('pin-link').removeAttribute('hidden');
    El('pin-link').setAttribute('aria-pressed', IfThen(FLinkPins, 'true', 'false'));
  end;
  if FPinBusy then Hint := 'Checking the saved audio…'
  else if (FComparePins[0] = nil) and (FComparePins[1] = nil) then
    Hint := 'Pin a mix or solo, then choose another take. Pins stay in this tab.'
  else if FLinkPins and (FComparePins[0] <> nil) and (FComparePins[1] <> nil) then
    Hint := 'Switch A/B at the same offset from each cue. Outside the range, play from the cue.'
  else Hint := 'Select a pin to return to its cue. Both use the same monitor volume.';
  if ((FResultAudioSlot = 'orig') or (FResultAudioSlot = 'before')) and (FReferenceInfo <> '') then
    Hint := FReferenceInfo;
  El('pin-note').textContent := Hint;
end;

procedure TStudioLearnWorkbench.CaptureComparePin(const AIndex: Integer);
var
  Audio: TJSHTMLAudioElement;
  Cue: TJSObject;
  Seq, Request, Part: Integer;
  First, Limit, AtSec: Double;
  Job, Master, Path: String;
begin
  if FPinBusy or not FOnline or (FResultAudioSlot <> 'after') then Exit;
  Seq := FResultAudioSeq;
  Request := FAuditionOpenSeq;
  Job := FResultJobId;
  Part := FResultPart;
  Master := FResultMasterId;
  First := FLoopStart;
  Limit := FLoopEnd;
  Path := AuditionAudioPath(Job, Part, Master);
  Audio := AudioEl('learn-result-audio');
  if (Audio = nil) or (Audio.readyState < 1) or (Audio.error <> nil) or
     (Audio.getAttribute('src') <> Path) or (Audio.currentSrc <> Audio.src) then Exit;
  AtSec := Audio.currentTime;
  if Audio.ended then AtSec := 0;
  FPinBusy := True;
  SyncAuditionOffer;
  try
    try
      { This stays in this tab. Never save a review or copy a listener's question. }
      Cue := await(TJSObject, FCollabPanel.ResolveAudition(Job, Master, 'Compare this passage', Part, First, Limit));
      if Request <> FAuditionOpenSeq then Exit;
      if (Seq <> FResultAudioSeq) or (Job <> FResultJobId) or (Audio.error <> nil) or
         (Audio.getAttribute('src') <> Path) or (First <> FLoopStart) or (Limit <> FLoopEnd) then
        raise Exception.Create('The take or loop changed. Pin it again.');
      if First < 0 then Cue['pin_frame'] := Round(AtSec * JNum(Cue, 'sample_rate'));
      if CompareFrame(Cue) < 0 then raise Exception.Create('Choose a point inside the saved audio.');
      FConfirmedPin := Cue;
      StoreComparePin(AIndex, Cue);
    except
      on E: Exception do if Request = FAuditionOpenSeq then ShowToast(E.Message, True);
    end;
  finally
    FPinBusy := False;
    SyncAuditionOffer;
  end;
end;

procedure TStudioLearnWorkbench.RememberReferenceClocks;
var
  I: Integer;
  Cue: TJSObject;
begin
  for I := 0 to 1 do
  begin
    Cue := FComparePins[I];
    if (Cue = nil) or (JStr(Cue, 'job_id') <> FResultJobId) then Continue;
    if (FPinSource[I] = FSourcePosition) and (FPinParent[I] = FParentPosition) then Continue;
    FPinSource[I] := FSourcePosition;
    FPinParent[I] := FParentPosition;
    Cue['source_pos'] := FSourcePosition;
    Cue['parent_pos'] := FParentPosition;
    try
      window.sessionStorage.setItem(CompareKey(I), FCollabPanel.AuditionFragment(Cue));
    except
      { Keep the two comparison clocks available in this tab's memory. }
    end;
  end;
end;

procedure TStudioLearnWorkbench.OpenAudition(const ASummary: TJSObject; const ASeq: Integer; const AFromCollab: Boolean;
  const APin: Integer; const AReturn: TJSObject);
var
  Verified: TJSObject;
  Rate, First, Limit: Double;
  Part, AudioSeq, Other: Integer;
  TargetFrame: Double;
  Job: String;
  Audio: TJSHTMLAudioElement;
  WasPlaying: Boolean;
begin
  AudioSeq := FResultAudioSeq;
  try
    Rate := JNum(ASummary, 'sample_rate');
    First := JNum(ASummary, 'start_frame', -1);
    Limit := JNum(ASummary, 'end_frame', -1);
    Part := Trunc(JNum(ASummary, 'part_index', -1));
    Job := JStr(ASummary, 'job_id');
    if (Rate <= 0) or (First < 0) or (Limit <= First) or
       (JStr(ASummary, 'format') <> 'pythian.studio.audition.v1') then
      raise Exception.Create('This review has no usable audio coordinates.');
    Verified := await(TJSObject, FCollabPanel.ResolveAudition(Job, JStr(ASummary, 'master_id'),
      JStr(ASummary, 'question'), Part, First / Rate, Limit / Rate));
    if (ASeq <> FAuditionOpenSeq) or (AudioSeq <> FResultAudioSeq) or
       (AFromCollab and not FCollabPanel.IsOpen) then Exit;
    if not FCollabPanel.AuditionMatches(ASummary, Verified) then
      raise Exception.Create('The saved performance has changed. Playback was left alone.');
    AuditionNotice('');
    if AReturn <> nil then
    begin
      if (ResumeSeconds(ASummary) < 0) or (FResultJobId <> '') then Exit;
      Other := Trunc(JNum(AReturn, 'active_pin', -1));
      FConfirmedPin := nil;
      if (Other in [0, 1]) and (FComparePins[Other] <> nil) then
      begin
        { Reattach only when the pin still agrees with the verified
          identity. The tab's resume question differs from the pin label. }
        Verified['question'] := FComparePins[Other]['question'];
        if FCollabPanel.AuditionMatches(FComparePins[Other], Verified) then
          FConfirmedPin := FComparePins[Other];
        Verified['question'] := ASummary['question'];
      end;
      Verified['resume_frame'] := ASummary['resume_frame'];
      FWorkspaceLoading := AReturn;
      ShowJobResult(Job, False, False, Verified);
      FWorkspaceSeq := FResultAudioSeq;
      Exit;
    end;
    if APin >= 0 then
    begin
      { Verify before touching the current audio, including its play state. }
      if (FComparePins[APin] <> ASummary) or (CompareFrame(ASummary) < 0) then Exit;
      Audio := AudioEl('learn-result-audio');
      WasPlaying := (Audio <> nil) and not Audio.paused and not Audio.ended;
      Other := 1 - APin;
      if FLinkPins and ActiveComparePin(FComparePins[Other]) and (Audio <> nil) and
         (Audio.readyState >= 1) and not Audio.ended and (Audio.error = nil) and
         (Audio.currentSrc = Audio.src) and
         (Audio.getAttribute('src') = AuditionAudioPath(FResultJobId, FResultPart, FResultMasterId)) then
      begin
        TargetFrame := LinkedFrame(FComparePins[Other], ASummary, Audio.currentTime);
        if TargetFrame >= 0 then Verified['resume_frame'] := TargetFrame;
      end;
      PrepareAudition('after', False);
      RememberReferenceClocks;
      Verified['pin_frame'] := CompareFrame(ASummary);
      FPlayQueue := nil;
      FConfirmedPin := ASummary;
      ShowJobResult(Job, False, WasPlaying, Verified);
      FSourcePosition := FPinSource[APin];
      FParentPosition := FPinParent[APin];
      ShowAuditionReceipt(FPinReceipts[APin]);
      Exit;
    end;
    if FCollabPanel.IsOpen then FCollabPanel.CloseModal;
    SetToolsOpen(False);
    PauseSlicerAuditionIfPlaying;
    PauseStagePlaybackIfPlaying;
    FPlayQueue := nil;
    ShowJobResult(Job, True, False, Verified);
    ShowAuditionReceipt(Verified);
  except
    on E: Exception do
      if (ASeq = FAuditionOpenSeq) and (AudioSeq = FResultAudioSeq) then
      begin
        if (E is EAuditionInterrupted) and not AFromCollab and (APin < 0) then
        begin
          { Only the failed read is eligible for retry. Never replay a
            transport gesture, comparison switch, review or submission. }
          FInterruptedCue := ASummary;
          FInterruptedReturn := AReturn;
          FInterruptedOpenSeq := ASeq;
          FInterruptedAudioSeq := AudioSeq;
          ConnectionLost;
          Exit;
        end;
        if AFromCollab or (APin >= 0) then ShowToast(E.Message, True)
        else AuditionNotice(E.Message);
      end;
  end;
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
  LOffset: Double;
begin
  FGraphMode := IfThen(AMode = 'mixer', 'inpaint', AMode);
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
  if FInpaintStudio <> nil then
  begin
    LOffset := -1;
    LAudio := AudioEl('learn-result-audio');
    if (AMode = 'mixer') and (ActiveXRayTargetId = FResultJobId) and
       (FResultAudioSlot = 'after') and (LAudio <> nil) and
       MediaDurationOk(LAudio.duration) and not LAudio.ended then
      LOffset := LAudio.currentTime;
    FInpaintStudio.SetMixerLoop(FResultJobId, FLoopStart, FLoopEnd);
    if AMode = 'mixer' then PauseStagePlaybackIfPlaying;
    FInpaintStudio.SetMixerView(AMode = 'mixer', LOffset);
  end;
  if FGraphMode = 'inpaint' then
  begin
    if LP1 <> nil then LP1.setAttribute('hidden', 'hidden');
    if LP2 <> nil then LP2.setAttribute('hidden', 'hidden');
    if LP0 <> nil then LP0.removeAttribute('hidden');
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
            ToggleSoloPart(LPartCap);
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

procedure TStudioLearnWorkbench.DrawActiveRoll(const APlayhead: Double);
var
  Selected: TJSObject;
begin
  Selected := nil;
  if (FScoreAttacks <> nil) and (FScoreAttack < FScoreAttacks.length) and
     (FActiveXRayJobId = ActiveXRayTargetId) then
    Selected := TJSObject(FScoreAttacks[FScoreAttack]);
  DrawJobPianoRoll(CanvasEl('learned-piano-canvas'), FActiveScore, APlayhead, FResultPart, Selected);
end;

procedure TStudioLearnWorkbench.BindRollAttacks;
begin
  Listen(El('roll-attack-prev'), 'click', procedure(AE: TJSEvent) begin InspectRollAttack(0, -1); end);
  Listen(El('roll-attack-next'), 'click', procedure(AE: TJSEvent) begin InspectRollAttack(0, 1); end);
  Listen(El('learned-piano-canvas'), 'click', procedure(AE: TJSEvent)
  var
    LMe: TJSMouseEvent;
    LCanvas: TJSHTMLCanvasElement;
    LRect: TJSDOMRect;
    LCanvasX, LGridW, LFrac: Double;
  begin
    if FActiveScore = nil then Exit;
    LCanvas := CanvasEl('learned-piano-canvas');
    if LCanvas = nil then Exit;
    LMe := TJSMouseEvent(AE);
    LRect := LCanvas.getBoundingClientRect;
    if (LRect.width <= 0) or (LRect.height <= 0) then Exit;
    if (FActiveXRayJobId <> ActiveXRayTargetId) or (JobRollSeconds(FActiveScore) <= 0) then Exit;
    LCanvasX := (LMe.clientX - LRect.left) * (LCanvas.width / LRect.width);
    LGridW := Max(1.0, LCanvas.width - PianoRollLeftMargin - 8);
    LFrac := Max(0.0, Min(1.0, (LCanvasX - PianoRollLeftMargin) / LGridW));
    InspectRollAttack(LFrac * JobRollSeconds(FActiveScore), 0, JobRollTapRow(LCanvas.height,
      (LMe.clientY - LRect.top) * (LCanvas.height / LRect.height)));
    HandleVoxelSeek(LFrac * JobRollSeconds(FActiveScore));
    DrawActiveRoll(LFrac);
  end);
end;

procedure TStudioLearnWorkbench.LoadRollAttacks;
var
  Host: TJSElement;
  Part: Integer;
begin
  FScoreAttacks := nil;
  Host := El('roll-attacks');
  if Host = nil then Exit;
  Host.setAttribute('hidden', 'hidden');
  if (FActiveScore = nil) or (FActiveXRayJobId = '') or
     (FActiveXRayJobId <> ActiveXRayTargetId) then Exit;
  Part := 6;
  if FActiveXRayJobId = FResultJobId then
  begin
    if (FResultAudioSlot <> 'after') or (FResultPart > 6) then Exit;
    Part := FResultPart;
  end;
  FScoreAttacks := JobRollAttacks(FActiveScore, Part);
  if FScoreAttacks.length = 0 then Exit;
  Host.removeAttribute('hidden');
  if FActiveXRayJobId = FResultJobId then InspectRollAttack(FTakePosition, 0)
  else InspectRollAttack(0, 0);
end;

procedure TStudioLearnWorkbench.InspectRollAttack(const ATime: Double; const AStep: Integer; const ARow: Double);
var
  Entry, Best: TJSObject;
  J, Last: Integer;
  Sec: Double;
begin
  if (FScoreAttacks = nil) or (FScoreAttacks.length = 0) or
     (FActiveXRayJobId <> ActiveXRayTargetId) then Exit;
  Last := FScoreAttacks.length - 1;
  if AStep = 0 then
  begin
    FScoreAttack := 0;
    for J := 1 to Last do
    begin
      Entry := TJSObject(FScoreAttacks[J]);
      Best := TJSObject(FScoreAttacks[FScoreAttack]);
      if (Abs(Double(Entry['sec']) - ATime) < Abs(Double(Best['sec']) - ATime)) or
         ((ARow >= 0) and (Entry['sec'] = Best['sec']) and
          (Abs(Double(Entry['row']) - ARow) < Abs(Double(Best['row']) - ARow))) then
        FScoreAttack := J;
    end;
  end
  else FScoreAttack := Max(0, Min(Last, FScoreAttack + AStep));
  Entry := TJSObject(FScoreAttacks[FScoreAttack]);
  El('roll-attack-note').textContent := String(Entry['label']);
  El('roll-attack-level').textContent := String(Entry['strength']) + ' · ' +
    IntToStr(FScoreAttack + 1) + ' of ' + IntToStr(Last + 1);
  TJSHTMLButtonElement(El('roll-attack-prev')).disabled := FScoreAttack = 0;
  TJSHTMLButtonElement(El('roll-attack-next')).disabled := FScoreAttack = Last;
  if AStep = 0 then Exit;
  Sec := Double(Entry['sec']);
  HandleVoxelSeek(Sec);
  if (FScoreAttacks <> nil) and (JobRollSeconds(FActiveScore) > 0) then
    DrawActiveRoll(Sec / JobRollSeconds(FActiveScore));
end;

procedure TStudioLearnWorkbench.HandleVoxelSeek(const ATimeSec: Double);
var
  LAudio: TJSHTMLAudioElement;
  LTarget: String;
begin
  LAudio := AudioEl('learn-result-audio');
  if LAudio = nil then Exit;
  LTarget := ActiveXRayTargetId;
  if LTarget = '' then Exit;
  FPendingSeekFrac := -1;
  if LTarget <> FResultJobId then
  begin
    FPendingSeekSec := Max(0.0, ATimeSec);
    ShowJobResult(LTarget, False, False);
    if FVoxelStage <> nil then
      FVoxelStage.UpdatePlayback(ATimeSec, False);
    Exit;
  end;
  if (FLoopEnd > 0) and ((ATimeSec < FLoopStart) or (ATimeSec >= FLoopEnd)) then
  begin
    FLoopStart := -1;
    FLoopEnd := -1;
    SyncPhraseLoop;
  end;
  if (FResultAudioSlot <> 'after') or (LAudio.src = '') then
  begin
    FTakePosition := Max(0.0, ATimeSec);
    FPendingSeekSec := FTakePosition;
    if FResultAudioSlot <> 'after' then PlayResultPart(6, False)
    else PlayResultPart(FResultPart, False);
    Exit;
  end;
  if not MediaDurationOk(LAudio.duration) then
  begin
    FPendingSeekSec := Max(0.0, ATimeSec);
    Exit;
  end;
  FPendingSeekSec := -1;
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

procedure TStudioLearnWorkbench.SeekAudioToBar(const ABarIdx: Integer);
var
  LTargetSec: Double;
begin
  LTargetSec := JobBarSeconds(FActiveScore, ABarIdx);
  if (LTargetSec < 0) or (FActiveXRayJobId <> ActiveXRayTargetId) then Exit;
  HandleVoxelSeek(LTargetSec);
  ShowToast('Bar ' + IntToStr(ABarIdx + 1) + ' · ' + FormatClock(LTargetSec));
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
  LInit, LHdr, LSessInit, LSessData, Pending, Ticket: TJSObject;
  LSessResp: TJSResponse;
  Key: String;
begin
  Ticket := nil;
  if (AMethod = 'POST') and (AUrl = '/api/studio/job') and (ABody <> '') then
  begin
    Ticket := PendingSubmission(TJSObject(TJSJSON.parse(ABody)));
    if Ticket <> nil then
    begin
      Pending := TabDraft('pending-runs');
      if Pending = nil then Pending := TJSObject.new;
      Key := 'run.' + JStr(Ticket, 'job_id');
      Pending[Key] := Ticket;
      StoreTabDraft('pending-runs', Pending);
    end;
  end;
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
  try
    Result := await(TJSResponse, TLearnWindow(window).fetch(AUrl, LInit));
  except
    if Ticket <> nil then
      window.setTimeout(procedure begin if FOnline then LoadJobsMetaAsync; end, 1500);
    raise;
  end;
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
  if (Ticket <> nil) and (Result <> nil) and (Result.status >= 400) and (Result.status < 500) and
     (Pending[Key] = Ticket) then
  begin
    JSDelete(Pending, Key);
    StoreTabDraft('pending-runs', Pending);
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
  SetPlaybackJob(AJobId);
  if FStageMode <> 'xray' then
    FXRayJobId := AJobId;
  FActiveCompare := 'after';
  FActiveXRay := nil;
  FActiveXRayJobId := '';
  FActiveScore := nil;
  LoadRollAttacks;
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
      LDot.setAttribute('title', 'X-Ray found a graph error on this track — open Stems › Score to inspect');
    end
    else
    begin
      LDot.classList.remove('is-err');
      LDot.setAttribute('title', 'X-Ray notice: sparse or single-token graph — open Stems › Score for details');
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
  SetPlaybackJob(AJobId);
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

procedure TStudioLearnWorkbench.ConnectionLost;
begin
  FConnectionLost := True;
  if El('workspace-offline') <> nil then El('workspace-offline').removeAttribute('hidden');
end;

procedure TStudioLearnWorkbench.ResumeConnection;
begin
  if document.hidden then Exit;
  if not FOnline then
  begin
    if Assigned(FOnReconnect) then FOnReconnect();
    Exit;
  end;
  if FConnectionLost or (FActiveJobId = '') then LoadJobsMetaAsync
  else PollActiveJob;
end;

procedure TStudioLearnWorkbench.ConfirmConnection;
var
  Cue, Saved: TJSObject;
begin
  if not FConnectionLost then Exit;
  FConnectionLost := False;
  if El('workspace-offline') <> nil then El('workspace-offline').setAttribute('hidden', '');
  if not FSourceReady then LoadLibraryMetaAsync;
  Cue := FInterruptedCue;
  Saved := FInterruptedReturn;
  FInterruptedCue := nil;
  FInterruptedReturn := nil;
  if (Cue = nil) or (FInterruptedOpenSeq <> FAuditionOpenSeq) or
     (FInterruptedAudioSeq <> FResultAudioSeq) or
     (FLastAuditionHash <> window.location.hash) then Exit;
  Inc(FAuditionOpenSeq);
  OpenAudition(Cue, FAuditionOpenSeq, False, -1, Saved);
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
    ConnectionLost;
    LHost := El('samples-tree-list');
    if (LHost <> nil) and (Pos('Loading discovered recordings', LHost.textContent) > 0) then
      ReportConnectionError('Could not connect to the Pythian Studio server on ' + window.location.host + '.');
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
          if (JStr(LCand, 'entry_id') = LOldId) and SameSource(LCand, FSlicerEntry) then
          begin
            FSlicerEntry := LCand;
            LMatched := True;
            Break;
          end;
        end;
        if not LMatched then
        begin
          CloseSlicer;
          ShowErrorBanner('Clip unavailable', 'The selected recording changed or was removed. Select a current source.');
        end;
      end;
      FSourceReady := True;
      RestoreSlice;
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

function TStudioLearnWorkbench.ApplyJobList(const AData: TJSObject): Boolean;
var
  LSlots: Integer;
begin
  Result := CompleteJobList(AData);
  if not Result then
  begin
    ConnectionLost;
    Exit;
  end;
  FJobs := TJSArray(AData['jobs']);
  LSlots := Trunc(JNum(AData, 'worker_slots', 0));
  if LSlots > 0 then FWorkerSlots := LSlots;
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
  if not SelectedTakeAvailable then
  begin
    ClearPlaybackJob;
    AuditionNotice('The selected take is unavailable or has changed. Choose another take on Stage.');
  end;
end;

procedure TStudioLearnWorkbench.LoadJobsMetaAsync;
var
  LResp: TJSResponse;
  LData, LRow: TJSObject;
  LLatestId, LRowStatus: String;
  I, Seq: Integer;
begin
  Inc(FJobsLoadSeq);
  Seq := FJobsLoadSeq;
  try
    LResp := await(TJSResponse, ApiFetch('/api/studio/jobs', 'GET', ''));
    if (Seq <> FJobsLoadSeq) or not FOnline then Exit;
    if LResp.ok then
    begin
      LData := TJSObject(await(JSValue, LResp.json));
      if (Seq <> FJobsLoadSeq) or not FOnline or not ApplyJobList(LData) then Exit;
      DrawJobsList;
      DrawGenerations;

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
      if not FListingReady and (FResultJobId = '') and not StartWorkspace then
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
      FListingReady := True;
      ReadAuditionLink;
      RecoverSubmissions;
      ConfirmConnection;
    end
    else ConnectionLost;
  except
    if Seq = FJobsLoadSeq then ConnectionLost;
  end;
end;

function TStudioLearnWorkbench.SelectedTakeAvailable: Boolean;
var
  Row: TJSObject;
begin
  Result := True;
  if FResultJobId = '' then Exit;
  Row := FindJobById(FResultJobId);
  Result := (Row <> nil) and ((FWorkspaceCue = nil) or SameTake(Row, FWorkspaceCue));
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
    LCBtn.setAttribute('aria-haspopup', 'dialog');
    LCBtn.setAttribute('aria-controls', 'learn-style-popover');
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
    function WholeRecording: TQueueEntry;
    begin
      Result := Default(TQueueEntry);
      Result.Kind := 'library';
      Result.Id := LId;
      Result.SnapshotSha := JStr(AEntry, 'entry_snapshot_sha256');
      Result.DiscoveryRev := FDiscoveryRev;
      Result.Title := LColName + ' / ' + LDispTitle;
      Result.SampleRate := Trunc(JNum(AEntry, 'sample_rate', 48000));
      Result.FrameCount := JNum(AEntry, 'frame_count', 48000);
      Result.Influence := 4;
      Result.WholeTrack := True;
      Result.EndFrame := Result.FrameCount;
      Result.Categories := IfThen(LTg <> '', LTg, StringReplace(LColName, '-', ' ', [rfReplaceAll]));
    end;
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
    LPBtn.title := 'Add the full recording to a collection in Styles';
    LPBtn.innerHTML := SvgIcon('blend') + '<span>+ Style</span>';
    Listen(LPBtn, 'click', procedure(AE: TJSEvent)
    begin
      AE.stopPropagation;
      AddItemToBulkBasket(WholeRecording, False);
    end);
    LHActs.appendChild(LPBtn);

    LPBtn := TJSHTMLButtonElement(document.createElement('button'));
    LPBtn.setAttribute('type', 'button');
    LPBtn.className := 'btn btn-sm btn-primary';
    LPBtn.title := 'Learn from the full recording';
    LPBtn.setAttribute('aria-haspopup', 'dialog');
    LPBtn.setAttribute('aria-controls', 'learn-style-popover');
    LPBtn.setAttribute('aria-label', 'Learn from ' + LDispTitle);
    LPBtn.innerHTML := SvgIcon('waveform') + '<span>Learn</span>';
    Listen(LPBtn, 'click', procedure(AE: TJSEvent)
    begin
      AE.stopPropagation;
      OpenLearnStylePopover(TJSElement(AE.currentTarget), [WholeRecording], LDispTitle);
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

procedure TStudioLearnWorkbench.RememberSlice;
var
  Slice: TJSObject;
  Marks: TJSArray;
  I: Integer;
begin
  if FSlicerEntry = nil then Exit;
  Slice := TJSObject.new;
  Slice['entry_id'] := JStr(FSlicerEntry, 'entry_id');
  Slice['entry_snapshot_sha256'] := JStr(FSlicerEntry, 'entry_snapshot_sha256');
  Slice['sample_rate'] := JNum(FSlicerEntry, 'sample_rate');
  Slice['frame_count'] := JNum(FSlicerEntry, 'frame_count');
  Slice['start'] := Round(FSlicerSelStart);
  Slice['end'] := Round(FSlicerSelEnd);
  Slice['left'] := Round(FSlicerViewStart);
  Slice['right'] := Round(FSlicerViewEnd);
  Slice['cursor'] := Round(FSlicerPlayheadFrame);
  Marks := TJSArray.new;
  for I := 0 to High(FSlicerMarkers) do Marks.push(Round(FSlicerMarkers[I]));
  Slice['markers'] := Marks;
  Slice['label'] := InputEl('slicer-clip-label').value;
  Slice['tags'] := InputEl('slicer-tags').value;
  Slice['fine'] := not El('slicer-fine-row').hasAttribute('hidden');
  if ValidSlice(FSlicerEntry, Slice) then StoreTabDraft('slice', Slice);
end;

procedure TStudioLearnWorkbench.RestoreSlice;
var
  Slice, Entry: TJSObject;
begin
  if not FSourceReady or (FSlicerEntry <> nil) or (FVisibleTab <> 'library') then Exit;
  Slice := TabDraft('slice');
  if Slice = nil then Exit;
  Entry := FindEntryById(JStr(Slice, 'entry_id'));
  if not ValidSlice(Entry, Slice) then
  begin
    StoreTabDraft('slice', nil);
    ShowErrorBanner('Clip unavailable', 'The recording changed or was removed. Choose it again to start a new selection.');
    Exit;
  end;
  OpenTrackInSlicer(Entry, Slice);
end;

procedure TStudioLearnWorkbench.OpenTrackInSlicer(const AEntry: TJSObject; const ASlice: TJSObject);
var
  LFrames, LRate, LClipFrames: Double;
  Marks: TJSArray;
  I: Integer;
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
  El('slicer-fine-row').setAttribute('hidden', '');
  if ASlice <> nil then
  begin
    FSlicerSelStart := JNum(ASlice, 'start');
    FSlicerSelEnd := JNum(ASlice, 'end');
    FSlicerViewStart := JNum(ASlice, 'left');
    FSlicerViewEnd := JNum(ASlice, 'right');
    FSlicerPlayheadFrame := JNum(ASlice, 'cursor');
    Marks := TJSArray(ASlice['markers']);
    SetLength(FSlicerMarkers, Marks.length);
    for I := 0 to Marks.length - 1 do FSlicerMarkers[I] := Double(Marks[I]);
    InputEl('slicer-clip-label').value := Copy(JStr(ASlice, 'label'), 1, 100);
    InputEl('slicer-tags').value := JStr(ASlice, 'tags');
    if JBool(ASlice, 'fine') then El('slicer-fine-row').removeAttribute('hidden');
  end;
  if El('slicer-title') <> nil then El('slicer-title').textContent := EntryDisplayTitle(AEntry);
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
      FormatClock(LSelSec) + ' selected of ' + FormatClock(LFrames / LRate) +
      IfThen(Length(FSlicerMarkers) > 0, ' · ' + IntToStr(Length(FSlicerMarkers)) +
        IfThen(Length(FSlicerMarkers) = 1, ' marker', ' markers'), '');
  DrawSlicerWaveform;
  SyncSlicerHandlesOverlay;
  DrawSlicerMinimap;
  DrawSlicerMarkers;
  if FSlicerDragMode = '' then RememberSlice;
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
  StoreTabDraft('slice', nil);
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
      SafePlayAudio(LAudio);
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
      SafePlayAudio(LAudio);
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
      SafePlayAudio(LAudio);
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
  const AAutoSaveStyleName: String; const AFromLearnPopover, ABatch: Boolean);
var
  LProjWrite, LSavedProj, LJobWrite, LInst, LRespObj, LEvoMg: TJSObject;
  LLevels: TJSArray;
  LResp: TJSResponse;
  LProjId, LJobId, LP0, LP1, LP2, LTrimBase, LTrimAutoSave, LPercKit, LOrchMode, LAuxPerc, LPhysQual, LVocalMode, LVocalGuide: String;
  LDurSec, LSeed, LBpm, LTonic, LBaseWeight, LEnrichment, LEvoSteps, LAdaptPct: Integer;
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
  LBaseWeight := Max(0, Min(90, ABaseStyleWeight));
  LEnrichment := -1;
  if AFromLearnPopover and (LTrimBase <> '') and (SelectEl('learn-pop-enrichment') <> nil) then
    LEnrichment := StrToIntDef(SelectEl('learn-pop-enrichment').value, 0);
  if AFromLearnPopover and (SelectEl('learn-pop-duration') <> nil) then
    LDurSec := ReadDurationSeconds('learn-pop-duration', 'learn-pop-duration-custom', 32)
  else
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
      LearnOptionError('learn-part-0', 'Choose at least one instrument to play.');
      Exit;
    end;
    if not ReadOpening('learn-pop', LEvoMg) then Exit;
    HideLearnStylePopover;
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
      if LEnrichment >= 0 then LJobWrite['base_style_enrichment'] := LEnrichment;
      LJobWrite['base_style_sound'] := (LBaseWeight > 0) and ABaseStyleSound;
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
    WatchGeneration(JStr(LRespObj, 'job_id'), JStr(LRespObj, 'request_sha256'));
    if ABatch then FBatchJobId := FActiveJobId;
    PollActiveJob;
  except
    on E: Exception do
    begin
      if El('global-job-bar') <> nil then El('global-job-bar').setAttribute('hidden', 'hidden');
      SetLearnStatus('Learn/Generate error: ' + E.Message, True);
    end;
  end;
end;

procedure TStudioLearnWorkbench.LearnOptionError(const AFieldId, AMessage: String);
var
  Note, Field, Group: TJSElement;
begin
  Note := El('learn-pop-error');
  if Note = nil then Exit;
  if FInvalidLearnField <> '' then
  begin
    Field := El(FInvalidLearnField);
    if Field <> nil then
    begin
      Field.removeAttribute('aria-invalid');
      Field.removeAttribute('aria-errormessage');
    end;
  end;
  FInvalidLearnField := AFieldId;
  Note.textContent := AMessage;
  if AMessage = '' then
  begin
    Note.setAttribute('hidden', 'hidden');
    Exit;
  end;
  Note.removeAttribute('hidden');
  Field := El(AFieldId);
  if Field = nil then Exit;
  Group := Field.closest('details');
  if Group <> nil then Group.setAttribute('open', '');
  Field.setAttribute('aria-invalid', 'true');
  Field.setAttribute('aria-errormessage', 'learn-pop-error');
  TJSHTMLElement(Field).focus;
end;

procedure TStudioLearnWorkbench.HideLearnStylePopover;
var
  LPop: TJSElement;
begin
  LPop := El('learn-style-popover');
  if (LPop = nil) or LPop.hasAttribute('hidden') then Exit;
  LearnOptionError('', '');
  LPop.setAttribute('hidden', 'hidden');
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
  FLearnPopBaseWeight := Max(0, Min(90, FLearnPopBaseWeight));
  if FLearnPopBaseWeight = 0 then FLearnPopBaseSound := False;
  if El('btn-learn-pop-sound-style') <> nil then
    TJSHTMLButtonElement(El('btn-learn-pop-sound-style')).disabled := FLearnPopBaseWeight = 0;
  if InputEl('learn-pop-weight') <> nil then
    InputEl('learn-pop-weight').value := IntToStr(FLearnPopBaseWeight);
  if El('learn-pop-weight-label') <> nil then
    El('learn-pop-weight-label').textContent :=
      IntToStr(FLearnPopBaseWeight) + '% style · ' +
      IntToStr(100 - FLearnPopBaseWeight) + '% selection';
  LNodes := document.querySelectorAll('#learn-style-popover .learn-pop-preset');
  for I := 0 to LNodes.length - 1 do
  begin
    LBtn := TJSElement(LNodes[I]);
    LPreset := StrToIntDef(LBtn.getAttribute('data-weight'), -1);
    LBtn.setAttribute('aria-pressed', IfThen(LPreset = FLearnPopBaseWeight, 'true', 'false'));
    if LPreset = FLearnPopBaseWeight then LBtn.classList.add('is-active')
    else LBtn.classList.remove('is-active');
  end;
  if El('btn-learn-pop-sound-style') <> nil then
  begin
    El('btn-learn-pop-sound-style').setAttribute('aria-pressed', IfThen(FLearnPopBaseSound, 'true', 'false'));
    if FLearnPopBaseSound then El('btn-learn-pop-sound-style').classList.add('is-active')
    else El('btn-learn-pop-sound-style').classList.remove('is-active');
  end;
  if El('btn-learn-pop-sound-clip') <> nil then
  begin
    El('btn-learn-pop-sound-clip').setAttribute('aria-pressed', IfThen(FLearnPopBaseSound, 'false', 'true'));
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
      LApply := 'Generate with “' + LLabel + '”'
    else
      LApply := 'Generate with saved style';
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
      LHint.textContent := 'The saved style has no timbre adjustment.';
      LHint.removeAttribute('hidden');
    end
    else if not FLearnPopBaseSound then
    begin
      LHint.textContent := 'Using the selection’s sound bypasses the saved ' + IntToStr(LPPct) + '% adjustment.';
      LHint.removeAttribute('hidden');
    end
    else if LClipOn and (LClipPct > 0) then
    begin
      LHint.textContent := 'The saved ' + IntToStr(LPPct) + '% adjustment and your ' +
        IntToStr(LClipPct) + '% adjustment both apply.';
      LHint.removeAttribute('hidden');
    end
    else
    begin
      LHint.textContent := 'The saved style applies its ' + IntToStr(LPPct) + '% timbre adjustment.';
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
  LHost, LOpts, LFocus: TJSElement;
  LBtn: TJSHTMLButtonElement;
  LItem: TJSObject;
  I, LBars: Integer;
  LId, LName, LMeta: String;
  LFound, LHadFocus: Boolean;
  procedure SetPicked(const AEl: TJSElement; const APicked: Boolean);
  begin
    AEl.setAttribute('aria-checked', IfThen(APicked, 'true', 'false'));
    AEl.setAttribute('tabindex', IfThen(APicked, '0', '-1'));
    if APicked then AEl.classList.add('is-selected')
    else AEl.classList.remove('is-selected');
  end;
  procedure BindStylePick(const AEl: TJSElement; const AId, AName: String);
  begin
    Listen(AEl, 'click', procedure(AE: TJSEvent)
    var
      LPrev: TJSElement;
    begin
      AE.stopPropagation;
      { Keep the focused radio and the list scroll position on selection. }
      LPrev := AEl.parentElement.querySelector('[aria-checked="true"]');
      if LPrev <> nil then SetPicked(LPrev, False);
      SetPicked(AEl, True);
      FLearnPopBaseStyleId := AId;
      FLearnPopBaseStyleName := AName;
      UpdateLearnPopControls;
    end);
  end;
begin
  LHost := El('learn-pop-styles');
  LOpts := El('learn-pop-prior-opts');
  if LHost = nil then Exit;
  LHadFocus := LHost.contains(document.activeElement);
  LHost.innerHTML := '';
  if (FStyles = nil) or (FStyles.length = 0) then
  begin
    FLearnPopBaseStyleId := '';
    FLearnPopBaseStyleName := '';
    LHost.innerHTML :=
      '<div class="learn-pop-empty">No saved styles yet. Select ' +
      '<strong>Save as a new style</strong> to reuse what Studio learns.</div>';
    if LOpts <> nil then LOpts.setAttribute('hidden', 'hidden');
    if LHadFocus then
      TJSHTMLElement(document.querySelector('.learn-pop-saved summary')).focus;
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
    LBtn.className := 'learn-pop-style-item';
    SetPicked(LBtn, LId = FLearnPopBaseStyleId);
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
  if LHadFocus then
  begin
    LFocus := LHost.querySelector('[aria-checked="true"]');
    if LFocus <> nil then TJSHTMLElement(LFocus).focus;
  end;
end;

procedure SyncEvolutionLabel(const AInputId, ALabelId: String); forward;
procedure SyncAdaptiveTimbreUI; forward;
procedure RenderAdaptiveTimbreXRayCard(const AXRay: TJSObject); forward;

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
  I: Integer;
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
  begin
    El('learn-pop-target').textContent :=
      IfThen(AItems[0].WholeTrack, 'Full recording · ', 'Selected clip · ') +
      IfThen(Trim(ATargetLabel) <> '', Trim(ATargetLabel), AItems[0].Title);
    El('learn-pop-target').setAttribute('title', El('learn-pop-target').textContent);
  end;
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
  { A pointer activation need not focus its button. Prefer the actual trigger. }
  if (AAnchor <> nil) and document.contains(AAnchor) then
    FModalReturnFocus := AAnchor;
  ActivateModalFocus(LPop, El('learn-pop-duration'));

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

function CymbalPartName(const AScore: TJSObject): String;
var
  LCounts: TJSObject;
begin
  Result := 'Hat';
  if (AScore = nil) or not isObject(AScore['cymbals']) then Exit;
  LCounts := TJSObject(AScore['cymbals']);
  if (JNum(LCounts, 'ride', 0) > 0) or (JNum(LCounts, 'crash', 0) > 0) then
    Result := 'Cymbals';
end;

procedure TStudioLearnWorkbench.RenderPhysicalModelingXRayCard(const AXRay: TJSObject);
var
  LCard, LBadge, LRows, LRow, LDetails, LKitButtons, LStrokes: TJSElement;
  LPhys, LRole, LPlayer, LDrums, LCymbals: TJSObject;
  LRoles, LPlayers, LRecipe: TJSArray;
  I, J, LRate, LMix, LJoins, LPartIndex: Integer;
  LQual, LName, LLine, LInstrument, LExpected: String;
  LDiffers: Boolean;

  function LabelFor(const AKey: String): String;
  begin
    if AKey = 'harmony-voice' then Exit('Chords');
    Result := StringReplace(StringReplace(AKey, '_', ' ', [rfReplaceAll]),
      '-', ' ', [rfReplaceAll]);
    Result := UpperCase(Copy(Result, 1, 1)) + Copy(Result, 2, Length(Result));
  end;

  function CountText(const AObject: TJSObject; const AKey: String): String;
  var
    LCount: Integer;
  begin
    if not isNumber(AObject[AKey]) or (JNum(AObject, AKey, -1) < 0) then
      Exit(AKey + ' unknown');
    LCount := Trunc(JNum(AObject, AKey, 0));
    Result := IntToStr(LCount) + ' ' + AKey;
    if LCount = 1 then Result := Copy(Result, 1, Length(Result) - 1);
  end;

  procedure AddLine(const AParent: TJSElement; const ATag, AClass, AText: String);
  var
    LEl: TJSElement;
  begin
    LEl := document.createElement(ATag);
    LEl.className := AClass;
    LEl.textContent := AText;
    AParent.appendChild(LEl);
  end;

  procedure AddStrokes(const AKey, ALabel: String; const ANote: Integer);
  var
    N, Next: Integer;
    LTimes: TJSArray;
    LScore: TJSObject;
    LButton: TJSElement;
    LJobId, LCount: String;
  begin
    N := Trunc(JNum(LCymbals, AKey, 0));
    if N <= 0 then Exit;
    LCount := ALabel + ' · ' + IntToStr(N);
    LScore := TJSObject(AXRay['score']);
    LJobId := FActiveXRayJobId;
    LTimes := JobCymbalCues(LScore, ANote);
    { Totals can include strokes beyond a long take's event preview.
      Keep the count readable without promising cues we cannot reach. }
    if (LJobId = '') or (LTimes.length <> N) then
    begin
      AddLine(LStrokes, 'span', 'xray-adapt-params', LCount);
      Exit;
    end;
    Next := 0;
    LButton := document.createElement('button');
    LButton.className := 'mini-btn stroke-cue';
    LButton.setAttribute('type', 'button');
    LButton.setAttribute('data-stroke', AKey);
    LButton.setAttribute('title', 'Cue ' + LowerCase(ALabel) + ' with a short lead-in');
    LButton.textContent := LCount;
    Listen(LButton, 'click', procedure(AE: TJSEvent)
    begin
      AE.stopPropagation;
      if (LJobId <> FActiveXRayJobId) or (LJobId <> ActiveXRayTargetId) or
         (FActiveScore <> LScore) then Exit;
      HandleVoxelSeek(Double(LTimes[Next]));
      LButton.textContent := ALabel + ' · ' + IntToStr(Next + 1) + '/' + IntToStr(N);
      Next := (Next + 1) mod N;
    end);
    LStrokes.appendChild(LButton);
  end;

  function PartNumber(const AKey: String): Integer;
  begin
    if AKey = 'bass' then Exit(0);
    if AKey = 'harmony-voice' then Exit(1);
    if AKey = 'lead' then Exit(2);
    Result := -1;
  end;

  procedure AddPart(const AParent: TJSElement; const ATitle: String; const APart: Integer);
  var
    LButton: TJSElement;
  begin
    if (APart < 0) or (FActiveXRayJobId = '') then
    begin
      AddLine(AParent, 'span', 'xray-adapt-role', ATitle);
      Exit;
    end;
    LButton := document.createElement('button');
    LButton.className := 'mini-btn part-play-btn';
    LButton.setAttribute('type', 'button');
    LButton.setAttribute('aria-label', 'Solo ' + ATitle);
    LButton.setAttribute('data-part', IntToStr(APart));
    LButton.setAttribute('data-take', FActiveXRayJobId);
    LButton.textContent := ATitle;
    BindPartButton(LButton);
    AParent.appendChild(LButton);
  end;

  procedure BeginRole(const ATitle, ACount: String; const APart: Integer);
  begin
    LRow := document.createElement('div');
    LRow.className := 'xray-adapt-row';
    AddPart(LRow, ATitle, APart);
    AddLine(LRow, 'span', 'xray-adapt-params', ACount);
    LRows.appendChild(LRow);
  end;
begin
  LCard := document.getElementById('xray-phys-card');
  if LCard = nil then Exit;
  LPhys := nil;
  LDrums := nil;
  LRecipe := nil;
  if (AXRay <> nil) and isObject(AXRay['physical_modeling']) then
  begin
    LPhys := TJSObject(AXRay['physical_modeling']);
    if isObject(LPhys['drums']) then LDrums := TJSObject(LPhys['drums']);
    if isArray(AXRay['recipe_instruments']) then LRecipe := TJSArray(AXRay['recipe_instruments']);
  end;
  if (LPhys = nil) or (not JBool(LPhys, 'active', False) and
    ((LDrums = nil) or not JBool(LDrums, 'active', False))) then
  begin
    LCard.setAttribute('hidden', 'hidden');
    Exit;
  end;
  LQual := JStr(LPhys, 'quality');
  LRate := Trunc(JNum(LPhys, 'sim_rate_hz', 0));
  LCard.removeAttribute('hidden');
  LBadge := document.getElementById('xray-phys-badge');
  if LBadge <> nil then
  begin
    LBadge.textContent := LabelFor(LQual);
    if LRate > 0 then LBadge.textContent := Trim(LBadge.textContent + ' ' +
      FloatToStr(LRate / 1000) + ' kHz');
  end;
  LRows := document.getElementById('xray-phys-rows');
  if LRows = nil then Exit;
  LRows.innerHTML := '';
  LDetails := document.createElement('details');
  AddLine(LDetails, 'summary', '', 'Levels before mixing');
  if isArray(LPhys['roles']) then
  begin
    LRoles := TJSArray(LPhys['roles']);
    for I := 0 to LRoles.Length - 1 do
    begin
      if not isObject(LRoles[I]) then Continue;
      LRole := TJSObject(LRoles[I]);
      LName := LabelFor(JStr(LRole, 'role'));
      LPartIndex := PartNumber(JStr(LRole, 'role'));
      BeginRole(LName, CountText(LRole, 'notes') + ' · ' + CountText(LRole, 'rigs'), LPartIndex);
      LExpected := '';
      if (LRecipe <> nil) and (LPartIndex >= 0) and (LPartIndex < LRecipe.Length) and
         isString(LRecipe[LPartIndex]) then
        LExpected := Trim(String(LRecipe[LPartIndex]));
      LDiffers := False;
      LPlayers := nil;
      if isArray(LRole['players']) then LPlayers := TJSArray(LRole['players']);
      if (LPlayers = nil) or (LPlayers.Length = 0) then
      begin
        LLine := Trim(JStr(LRole, 'instruments'));
        if LLine = '' then LLine := 'Player details unavailable';
        AddLine(LRow, 'span', 'xray-phys-path', LLine);
      end
      else
        for J := 0 to LPlayers.Length - 1 do
        begin
          if not isObject(LPlayers[J]) then Continue;
          LPlayer := TJSObject(LPlayers[J]);
          LInstrument := Trim(JStr(LPlayer, 'instrument'));
          if (LExpected <> '') and (LInstrument <> '') and
             (LowerCase(LInstrument) <> LowerCase(LExpected)) then LDiffers := True;
          if LInstrument = '' then LLine := 'Player details unavailable'
          else LLine := 'Played · ' + LabelFor(LInstrument);
          if JBool(LPlayer, 'paired', False) then LLine := LLine + ' (second voice)';
          if LPlayers.Length > 1 then LLine := LLine + ' · ' + CountText(LPlayer, 'notes');
          if isNumber(LPlayer['amp_gain_db']) then
            LLine := LLine + ' · Amp gain ' + FloatToStr(JNum(LPlayer, 'amp_gain_db', 0)) + ' dB';
          AddLine(LRow, 'span', 'xray-phys-path', LLine);
          LMix := Round(JNum(LPlayer, 'direct_low_pct', 0));
          if (LMix > 0) and (LMix <= 100) then
            AddLine(LRow, 'span', 'xray-phys-path', IntToStr(LMix) + '% low pickup signal · ' +
              IntToStr(100 - LMix) + '% cabinet');
        end;
      if LDiffers then
        AddLine(LRow, 'span', 'xray-phys-path xray-adapt-params', 'Recipe · ' + LabelFor(LExpected));
      if (JStr(LRole, 'role') = 'lead') and (FActiveScore <> nil) then
      begin
        LJoins := Trunc(JNum(FActiveScore, 'lead_join_requests', 0));
        if LJoins > 0 then
          AddLine(LRow, 'span', 'xray-phys-path', 'Requested joins · ' +
            IntToStr(LJoins) + ' · Player may pick again');
      end;
      if isNumber(LRole['rms']) and isNumber(LRole['peak']) then
        AddLine(LDetails, 'div', 'xray-adapt-params', LName + ' · RMS ' +
          FloatToStr(JNum(LRole, 'rms', 0)) + ' · Peak ' + FloatToStr(JNum(LRole, 'peak', 0)));
    end;
  end;
  if isObject(LPhys['drums']) then
  begin
    LDrums := TJSObject(LPhys['drums']);
    if JBool(LDrums, 'active', False) then
    begin
      BeginRole('Drums', CountText(LDrums, 'hits'), -1);
      LKitButtons := document.createElement('div');
      LKitButtons.className := 'xray-kit-parts';
      AddPart(LKitButtons, 'Kick', 3);
      AddPart(LKitButtons, 'Snare', 4);
      AddPart(LKitButtons, CymbalPartName(FActiveScore), 5);
      LRow.appendChild(LKitButtons);
      LLine := LabelFor(JStr(LDrums, 'kit'));
      if LLine = '' then LLine := 'Kit details unavailable';
      if JStr(LDrums, 'engine_mode') <> '' then
        LLine := LLine + ' · ' + LabelFor(JStr(LDrums, 'engine_mode'));
      AddLine(LRow, 'span', 'xray-phys-path', LLine);
      if isObject(AXRay['score']) and isObject(TJSObject(AXRay['score'])['cymbals']) then
      begin
        LCymbals := TJSObject(TJSObject(AXRay['score'])['cymbals']);
        LStrokes := document.createElement('div');
        LStrokes.className := 'xray-kit-parts stroke-cues';
        AddStrokes('closed', 'Closed hat', 42);
        AddStrokes('open', 'Open hat', 46);
        AddStrokes('ride', 'Ride', 51);
        AddStrokes('crash', 'Crash', 49);
        if LStrokes.childElementCount > 0 then
        begin
          if LStrokes.querySelector('button') <> nil then
            AddLine(LRow, 'span', 'xray-phys-path', 'Cue a stroke · tap again for the next');
          LRow.appendChild(LStrokes);
        end;
      end;
    end;
  end;
  if LDetails.childElementCount > 1 then LRows.appendChild(LDetails);
  SyncPartButtons;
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
    if not ReadOpening('style-gen', LEvoMg) then
    begin
      if El('global-job-bar') <> nil then El('global-job-bar').setAttribute('hidden', 'hidden');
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
    WatchGeneration(JStr(LRespObj, 'job_id'), JStr(LRespObj, 'request_sha256'));
    PollActiveJob;
  except
    on E: Exception do
    begin
      if El('global-job-bar') <> nil then El('global-job-bar').setAttribute('hidden', 'hidden');
      SetLearnStatus('Style generation error: ' + E.Message, True);
    end;
  end;
end;

procedure TStudioLearnWorkbench.UpdateBlendPreview;
var
  I, Mix, LeftWeight, RightWeight, A, B, Period: Integer;
  Item: TJSObject;
  Mode, Hint: String;
  FixedForm: Boolean;
begin
  if (El('blend-preview') = nil) or (InputEl('blend-mix') = nil) then Exit;
  Mix := StrToIntDef(InputEl('blend-mix').value, 50);
  El('blend-mix-val').textContent := IntToStr(100 - Mix) + '% A / ' + IntToStr(Mix) + '% B';
  InputEl('blend-mix').setAttribute('aria-valuetext', El('blend-mix-val').textContent);
  A := 0;
  B := 0;
  FixedForm := False;
  for I := 0 to FStyles.length - 1 do
  begin
    Item := TJSObject(FStyles[I]);
    if JStr(Item, 'id') = SelectEl('blend-style-a').value then
    begin
      A := Trunc(JNum(Item, 'tempo_bpm'));
      FixedForm := JBool(Item, 'has_form', False);
    end;
    if JStr(Item, 'id') = SelectEl('blend-style-b').value then
      B := Trunc(JNum(Item, 'tempo_bpm'));
  end;
  SelectEl('blend-tempo').disabled := FixedForm;
  if FixedForm then
  begin
    El('blend-tempo-form').removeAttribute('hidden');
    El('blend-tempo').setAttribute('hidden', 'hidden');
  end
  else
  begin
    El('blend-tempo-form').setAttribute('hidden', 'hidden');
    El('blend-tempo').removeAttribute('hidden');
  end;
  Mode := SelectEl('blend-tempo').value;
  if FixedForm then Mode := 'a';
  Hint := '';
  if (A > 0) and (B > 0) then
  begin
    MusicBlendWeights(Mix, LeftWeight, RightWeight);
    if Mode = 'a' then Period := Round(60000000 / A)
    else if Mode = 'b' then Period := Round(60000000 / B)
    else Period := MusicBlendPeriod(Round(60000000 / A), Round(60000000 / B),
      LeftWeight, RightWeight);
    Hint := 'About ' + IntToStr(Round(60000000 / Period)) + ' BPM. ';
  end;
  if FixedForm then Hint := Hint + 'Style A keeps its section timing. '
  else if Mode = 'weighted' then Hint := Hint + 'Tempo follows the weighted beat lengths. ';
  if Mix > 50 then Hint := Hint + 'B supplies rules and expression.'
  else Hint := Hint + 'A supplies rules and expression.';
  El('blend-preview').textContent := Hint;

  { Update per-dimension identity vs enrichment readouts when present }
  if El('blend-dims-summary') <> nil then
  begin
    Hint := '';
    for I := 0 to 6 do
    begin
      case I of
        0: Mode := 'harmony';
        1: Mode := 'rhythm';
        2: Mode := 'melody';
        3: Mode := 'form';
        4: Mode := 'sound';
        5: Mode := 'instruments';
      else
        Mode := 'expression';
      end;
      if InputEl('blend-dim-' + Mode + '-id') <> nil then
      begin
        A := StrToIntDef(InputEl('blend-dim-' + Mode + '-id').value, 50);
        B := StrToIntDef(InputEl('blend-dim-' + Mode + '-enr').value, 50);
        if El('blend-dim-' + Mode + '-id-v') <> nil then
          El('blend-dim-' + Mode + '-id-v').textContent := IntToStr(A) + '%';
        if El('blend-dim-' + Mode + '-enr-v') <> nil then
          El('blend-dim-' + Mode + '-enr-v').textContent := IntToStr(B) + '%';
        if I > 0 then Hint := Hint + ' · ';
        Hint := Hint + Mode + ' ' + IntToStr(A) + '/' + IntToStr(B);
      end;
    end;
    El('blend-dims-summary').textContent := 'Per-dimension (Identity% / Enrichment%): ' + Hint;
  end;
end;

procedure TStudioLearnWorkbench.StartBlendGenerate;
var
  LIdA, LIdB, LDimKey, LLockMode: String;
  LMix, LWLeft, LWRight, LSoundParent, LIdPct, LEnrPct, I: Integer;
  LBlend, LRow, LDimsObj, LDimRow: TJSObject;
  LProvs, LParts: TJSArray;
  LUseDims: Boolean;
begin
  LIdA := SelectEl('blend-style-a').value;
  LIdB := SelectEl('blend-style-b').value;
  if (LIdA = '') or (LIdB = '') then
  begin
    SetLearnStatus('Save at least two styles before blending.', True);
    Exit;
  end;
  LMix := StrToIntDef(InputEl('blend-mix').value, 50);
  MusicBlendWeights(LMix, LWLeft, LWRight);
  LSoundParent := StrToIntDef(SelectEl('blend-sound-parent').value, 0);
  LUseDims := (InputEl('blend-dims-enable') <> nil) and InputEl('blend-dims-enable').checked;

  LBlend := TJSObject.new;
  LBlend['format'] := 'pythian.studio.blend.v1';
  LBlend['right_style_id'] := LIdB;
  if not SelectEl('blend-tempo').disabled then
    LBlend['tempo_mode'] := SelectEl('blend-tempo').value;
  LBlend['context'] := 0;

  if LUseDims then
  begin
    LDimsObj := TJSObject.new;
    for I := 0 to 6 do
    begin
      case I of
        0: LDimKey := 'harmony';
        1: LDimKey := 'rhythm';
        2: LDimKey := 'melody';
        3: LDimKey := 'form';
        4: LDimKey := 'sound';
        5: LDimKey := 'instruments';
      else
        LDimKey := 'expression';
      end;
      LIdPct := StrToIntDef(InputEl('blend-dim-' + LDimKey + '-id').value, 50);
      LEnrPct := StrToIntDef(InputEl('blend-dim-' + LDimKey + '-enr').value, 50);
      LLockMode := 'learned_preference';
      if SelectEl('blend-dim-' + LDimKey + '-mode') <> nil then
        LLockMode := SelectEl('blend-dim-' + LDimKey + '-mode').value;
      LDimRow := TJSObject.new;
      LDimRow['identity_percent'] := LIdPct;
      LDimRow['enrichment_percent'] := LEnrPct;
      LDimRow['lock_mode'] := LLockMode;
      LDimRow['locked_parent'] := -1;
      LDimsObj[LDimKey] := LDimRow;
    end;
    LBlend['dimensions'] := LDimsObj;
  end
  else
  begin
    LBlend['base_parent'] := 0;
    LBlend['master_parent'] := LSoundParent;
    LBlend['form_parent'] := 0;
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
  end;

  StartStyleGenerate(LIdA, LBlend);
end;

procedure TStudioLearnWorkbench.InspectStyleAncestry(const AStyleId: String);
var
  LCard, LBody, LTitle, LSub, LDepthEl, LDedupEl: TJSElement;
  LResp: TJSResponse;
  LObj, LAnc, LAnalysis, LNode, LRow: TJSObject;
  LNodes, LParents, LProv: TJSArray;
  LHtml, LSha: String;
  I, LDups, LDepth, LNodeCnt, LUniqSrc, LRuns: Integer;
begin
  if Trim(AStyleId) = '' then
  begin
    SetLearnStatus('Select a saved style to inspect its ancestry.', True);
    Exit;
  end;
  LCard := El('style-ancestry-card');
  LBody := El('style-ancestry-body');
  if (LCard = nil) or (LBody = nil) then Exit;
  LCard.removeAttribute('hidden');
  LBody.innerHTML := '<p class="muted">Inspecting immutable .pysg archive…</p>';
  try
    LResp := await(TJSResponse, ApiFetch('/api/studio/style-inspect?id=' + encodeURIComponent(AStyleId), 'GET', ''));
    if not LResp.ok then
    begin
      LBody.innerHTML := '<p class="muted">Could not inspect style (HTTP ' + IntToStr(LResp.status) + '): ' +
        EscapeHtml(Trim(String(await(JSValue, LResp.text)))) + '</p>';
      Exit;
    end;
    LObj := TJSObject(await(JSValue, LResp.json));
    LAnc := TJSObject(LObj['ancestry']);
    LTitle := El('style-ancestry-title');
    LSub := El('style-ancestry-sub');
    LDepthEl := El('style-ancestry-depth');
    LDedupEl := El('style-ancestry-dedup');

    LDepth := Trunc(JNum(LAnc, 'depth'));
    LNodeCnt := Trunc(JNum(LAnc, 'archive_node_count'));
    LUniqSrc := Trunc(JNum(LAnc, 'unique_source_count'));
    LDups := Trunc(JNum(LAnc, 'duplicate_source_count'));
    LRuns := Trunc(JNum(LAnc, 'run_count'));
    LSha := JStr(LObj, 'sha256');

    if LTitle <> nil then LTitle.textContent := 'Ancestry · ' + JStr(LObj, 'name');
    if LSub <> nil then LSub.textContent := 'Immutable SHA-256: ' + Copy(LSha, 1, 16) + '… · ' +
      IntToStr(Trunc(JNum(LObj, 'tempo_bpm'))) + ' BPM · ' + IntToStr(Trunc(JNum(LObj, 'sample_rate'))) + ' Hz';
    if LDepthEl <> nil then LDepthEl.textContent := 'Depth ' + IntToStr(LDepth);
    if LDedupEl <> nil then LDedupEl.textContent := IntToStr(LDups) + ' duplicate sources';

    LHtml := '<div class="m5-anc-grid">' +
      '<div class="m5-anc-box"><small>Ancestry Depth</small><strong>' + IntToStr(LDepth) + '</strong></div>' +
      '<div class="m5-anc-box"><small>Archive DAG Nodes</small><strong>' + IntToStr(LNodeCnt) + '</strong></div>' +
      '<div class="m5-anc-box"><small>Unique Sources</small><strong>' + IntToStr(LUniqSrc) + '</strong></div>' +
      '<div class="m5-anc-box"><small>Duplicate Sources</small><strong>' + IntToStr(LDups) + '</strong></div>' +
      '<div class="m5-anc-box"><small>Observed Runs</small><strong>' + IntToStr(LRuns) + '</strong></div>' +
      '</div>';

    if isArray(LObj['parent_styles']) then
    begin
      LParents := TJSArray(LObj['parent_styles']);
      if LParents.length > 0 then
      begin
        LHtml := LHtml + '<div class="m5-subhead">Direct Parent References</div>';
        for I := 0 to LParents.length - 1 do
        begin
          LRow := TJSObject(LParents[I]);
          LHtml := LHtml + '<div class="m5-anc-node">Parent ' + IfThen(I = 0, 'A', 'B') + ': ' +
            EscapeHtml(JStr(LRow, 'name')) + ' · sha=' + EscapeHtml(Copy(JStr(LRow, 'sha256'), 1, 16)) + '…</div>';
        end;
      end;
    end;

    if isObject(LObj['style_blend_analysis']) then
    begin
      LAnalysis := TJSObject(LObj['style_blend_analysis']);
      if isArray(LAnalysis['dimension_provenance']) then
      begin
        LProv := TJSArray(LAnalysis['dimension_provenance']);
        LHtml := LHtml + '<div class="m5-subhead">Dimensional Identity vs Enrichment Provenance (Widened Tokens: ' +
          IntToStr(Trunc(JNum(LAnalysis, 'total_widened_tokens'))) + ')</div>' +
          '<table class="m5-prov-table"><thead><tr><th>Dimension</th><th>Id% / Enr%</th><th>Weights (A:B)</th><th>Role</th><th>Widened</th></tr></thead><tbody>';
        for I := 0 to LProv.length - 1 do
        begin
          LRow := TJSObject(LProv[I]);
          LHtml := LHtml + '<tr><td><strong>' + EscapeHtml(JStr(LRow, 'dimension')) + '</strong></td>' +
            '<td>' + IntToStr(Trunc(JNum(LRow, 'identity_percent'))) + '% / ' + IntToStr(Trunc(JNum(LRow, 'enrichment_percent'))) + '%</td>' +
            '<td>' + IntToStr(Trunc(JNum(LRow, 'left_weight'))) + ':' + IntToStr(Trunc(JNum(LRow, 'right_weight'))) + '</td>' +
            '<td>' + EscapeHtml(JStr(LRow, 'contribution_role')) + '</td>' +
            '<td>+' + IntToStr(Trunc(JNum(LRow, 'widened_token_count'))) + '</td></tr>';
        end;
        LHtml := LHtml + '</tbody></table>';
      end;
    end;

    if isArray(LAnc['nodes']) then
    begin
      LNodes := TJSArray(LAnc['nodes']);
      LHtml := LHtml + '<div class="m5-subhead">Immutable Archive DAG (' + IntToStr(LNodes.length) + ' nodes)</div>';
      for I := 0 to LNodes.length - 1 do
      begin
        LNode := TJSObject(LNodes[I]);
        LHtml := LHtml + '<div class="m5-anc-node">[' + IntToStr(I) + '] ' +
          EscapeHtml(JStr(LNode, 'kind_name')) + ' · ' + EscapeHtml(Copy(JStr(LNode, 'identity'), 1, 16)) + '…' +
          IfThen(JStr(LNode, 'parent_left') <> '', ' ← A:' + EscapeHtml(Copy(JStr(LNode, 'parent_left'), 1, 10)), '') +
          IfThen(JStr(LNode, 'parent_right') <> '', ' + B:' + EscapeHtml(Copy(JStr(LNode, 'parent_right'), 1, 10)), '') +
          '</div>';
      end;
    end;

    LBody.innerHTML := LHtml;
  except
    on E: Exception do
      LBody.innerHTML := '<p class="muted">Ancestry inspect error: ' + EscapeHtml(E.Message) + '</p>';
  end;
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
  TStudioToneRigModal.WriteRoleRigs(LWrite, FActiveXRay, FReperfToneRigs);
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
    WatchGeneration(JStr(LRespObj, 'job_id'), JStr(LRespObj, 'request_sha256'));
    PollActiveJob;
  except
    on E: Exception do
    begin
      if El('global-job-bar') <> nil then El('global-job-bar').setAttribute('hidden', 'hidden');
      SetLearnStatus('Re-Render error: ' + E.Message, True);
    end;
  end;
end;

procedure TStudioLearnWorkbench.SyncReperformNoteLengths;
const
  CRoleIds: array[0..2] of String = ('bass', 'harmony', 'lead');
var
  I, LValue: Integer;
  LInput: TJSHTMLInputElement;
begin
  for I := 0 to 2 do
  begin
    LInput := InputEl('reperf-note-length-' + CRoleIds[I]);
    if LInput = nil then Continue;
    LValue := StrToIntDef(LInput.value, 100);
    if El('reperf-note-length-' + CRoleIds[I] + '-value') <> nil then
      El('reperf-note-length-' + CRoleIds[I] + '-value').textContent := IntToStr(LValue) + '%';
  end;
end;

procedure TStudioLearnWorkbench.StartNoteLengthReperform;
const
  CRoleIds: array[0..2] of String = ('bass', 'harmony', 'lead');
var
  LWrite, LRespObj: TJSObject;
  LValues: TJSArray;
  LResp: TJSResponse;
  LJobId, LParentId: String;
  LValue, I: Integer;
  LChanged: Boolean;
begin
  if (not FOnline) or (FActiveXRay = nil) or not JBool(FActiveXRay, 'can_reperform', False) then
  begin
    SetLearnStatus('Open a completed track on Stage before changing note lengths.', True);
    Exit;
  end;
  if not JBool(FActiveXRay, 'can_limit_note_length', False) then
  begin
    SetLearnStatus('This take has no editable performed score.', True);
    Exit;
  end;
  LValues := TJSArray.new;
  LChanged := False;
  for I := 0 to 2 do
  begin
    LValue := StrToIntDef(InputEl('reperf-note-length-' + CRoleIds[I]).value, -1);
    if (LValue < 25) or (LValue > 100) then
    begin
      SetLearnStatus('Note length must stay between 25% and 100% for every musical part.', True);
      InputEl('reperf-note-length-' + CRoleIds[I]).focus;
      Exit;
    end;
    LValues.push(LValue);
    if LValue < 100 then LChanged := True;
  end;
  if not LChanged then
  begin
    SetLearnStatus('Shorten at least one part below 100% to render a note-length take.', True);
    Exit;
  end;

  LParentId := JStr(FActiveXRay, 'job_id');
  LJobId := 'reperf-length-' + IntToStr(Round(TJSDate.now)) + '-' + IntToStr(Random(999999));
  LWrite := TJSObject.new;
  LWrite['format'] := 'pythian.studio.job.write.v1';
  LWrite['job_id'] := LJobId;
  LWrite['kind'] := 'instrumental_reperform';
  LWrite['project_id'] := JStr(FActiveXRay, 'project_id');
  LWrite['project_revision'] := Trunc(JNum(FActiveXRay, 'project_revision', 1));
  LWrite['project_snapshot_sha256'] := JStr(FActiveXRay, 'project_snapshot_sha256');
  LWrite['parent_job_id'] := LParentId;
  LWrite['parent_plan_sha256'] := JStr(FActiveXRay, 'plan_sha256');
  LWrite['note_length_pct'] := LValues;

  ClearErrorBanner;
  if El('global-job-bar') <> nil then El('global-job-bar').removeAttribute('hidden');
  SetLearnStatus('Re-rendering note lengths only from the exact performed score…', False, True);
  try
    LResp := await(TJSResponse, ApiFetch('/api/studio/job', 'POST', TJSJSON.stringify(LWrite)));
    if not LResp.ok then
    begin
      if El('global-job-bar') <> nil then El('global-job-bar').setAttribute('hidden', 'hidden');
      SetLearnStatus('Note-length re-render rejected (HTTP ' + IntToStr(LResp.status) + '): ' +
        Trim(String(await(JSValue, LResp.text))), True);
      Exit;
    end;
    LRespObj := TJSObject(await(JSValue, LResp.json));
    WatchGeneration(JStr(LRespObj, 'job_id'), JStr(LRespObj, 'request_sha256'));
    PollActiveJob;
  except
    on E: Exception do
    begin
      if El('global-job-bar') <> nil then El('global-job-bar').setAttribute('hidden', 'hidden');
      SetLearnStatus('Note-length re-render error: ' + E.Message, True);
    end;
  end;
end;

function TStudioLearnWorkbench.PassageRequest(const AJobId: String): TJSObject;
var
  LWrite, LEdit, LCtrl, LPartRow, LScope: TJSObject;
  LParts, LCtrlParts: TJSArray;
  LP0, LP1, LP2, LHarm, LRhy: Boolean;
  LMinP, LMaxP, LSeed, I: Integer;
  LFrames: Double;
begin
  Result := nil;
  if (not FOnline) or (FActiveXRay = nil) or not JBool(FActiveXRay, 'can_regenerate', False) then
  begin
    SetLearnStatus('Open a completed track on Stage before re-solving notes.', True);
    Exit;
  end;
  LScope := FHookEdit;
  if LScope <> nil then
  begin
    if not CheckedHookEdit then
    begin
      ShowToast('The selected hook belongs to a different take. Choose a passage again or clear the selection.', True);
      Exit;
    end;
    LP0 := False;
    LP1 := False;
    LP2 := True;
    LHarm := False;
    LRhy := False;
  end
  else
  begin
    LP0 := InputEl('regen-p0').checked;
    LP1 := InputEl('regen-p1').checked;
    LP2 := InputEl('regen-p2').checked;
    LHarm := InputEl('regen-harmony').checked;
    LRhy := InputEl('regen-rhythm').checked;
  end;
  if not (LP0 or LP1 or LP2 or LHarm or LRhy) then
  begin
    SetLearnStatus('Select at least one part, harmony, or rhythm to re-solve.', True);
    Exit;
  end;
  LMinP := Max(0, Min(127, StrToIntDef(InputEl('regen-min-pitch').value, 0)));
  LMaxP := Max(LMinP, Min(127, StrToIntDef(InputEl('regen-max-pitch').value, 127)));
  LSeed := Max(1, StrToIntDef(InputEl('regen-seed').value, 2027));
  LFrames := Max(1.0, JNum(FActiveXRay, 'music_frames', 48000));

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
  LEdit['start_frame'] := JNum(LScope, 'start_frame', 0);
  LEdit['end_frame'] := JNum(LScope, 'end_frame', Trunc(LFrames));
  LEdit['parts'] := LParts;
  LEdit['harmony'] := LHarm;
  LEdit['rhythm'] := LRhy;
  LEdit['seed'] := LSeed;
  if (LScope = nil) or (LMinP > 0) or (LMaxP < 127) then
  begin
    LEdit['tonic'] := Trunc(JNum(FActiveXRay, 'tonic', 0));
    LEdit['controls'] := LCtrl;
  end;

  LWrite := TJSObject.new;
  LWrite['format'] := 'pythian.studio.job.write.v1';
  LWrite['job_id'] := AJobId;
  LWrite['kind'] := 'instrumental_regenerate';
  LWrite['project_id'] := JStr(FActiveXRay, 'project_id');
  LWrite['project_revision'] := Trunc(JNum(FActiveXRay, 'project_revision', 1));
  LWrite['project_snapshot_sha256'] := JStr(FActiveXRay, 'project_snapshot_sha256');
  LWrite['parent_job_id'] := JStr(FActiveXRay, 'job_id');
  LWrite['parent_plan_sha256'] := JStr(FActiveXRay, 'plan_sha256');
  LWrite['note_edit'] := LEdit;
  Result := LWrite;
end;

procedure TStudioLearnWorkbench.StartPassageRegenerate;
var
  LWrite, LRespObj, LScope: TJSObject;
  LResp: TJSResponse;
begin
  LScope := FHookEdit;
  LWrite := PassageRequest('regen-' + IntToStr(Round(TJSDate.now)) + '-' + IntToStr(Random(999999)));
  if LWrite = nil then Exit;
  ClearErrorBanner;
  if El('global-job-bar') <> nil then El('global-job-bar').removeAttribute('hidden');
  SetLearnStatus('Re-solving selected parts through learned WFC graph…', False, True);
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
    if (LScope <> nil) and (FHookEdit = LScope) then ClearHookEdit;
    WatchGeneration(JStr(LRespObj, 'job_id'), JStr(LRespObj, 'request_sha256'));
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
  FMgDensityPins := TJSObject.new;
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
  LPhrPins := Length(LPhrKeys) + Length(TJSObject.keys(FMgDensityPins));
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
      El('mg-pins-summary').textContent := 'Choose a bar or phrase to edit the next solve. You can also adjust the sound or blend a saved style.'
    else
      El('mg-pins-summary').textContent := 'Active constraints: ' + IntToStr(LBarPins) + ' Graph 2 bar pin(s), ' +
        IntToStr(LPhrPins) + ' Graph 3 phrase pin(s)' +
        IfThen(LDonorCnt > 0, ', ' + IntToStr(LDonorCnt) + ' cross-song Style Donor(s)', '') +
        IfThen(FMgAcDirty, ', plus custom Experimental DSP overrides', '') + '.';
  end;
end;

type
  TBarChoices = array of String;

const
  CArcs: array[0..6] of String = ('', 'arc_drop', 'arc_peak', 'arc_lift', 'arc_pulse', 'arc_intro', 'arc_resolve');
  CTexs: array[0..19] of String = ('', 'tex_chamber_poly', 'tex_arpeggio_flow',
    'tex_blues_pocket', 'tex_power_riff', 'tex_palm_chug', 'tex_halftime_heavy',
    'tex_strum_groove', 'tex_arp16_up', 'tex_arp16_updown', 'tex_octave_pump',
    'tex_eighth_drive', 'tex_gated_pulse', 'tex_warm_pocket', 'tex_open_wash', 'tex_chime_eighth',
    'tex_triplet_groove', 'tex_syncopated_chop', 'tex_gallop_drive', 'tex_waltz_sway');
  CFeels: array[0..7] of String = ('', 'feel_halftime', 'feel_steady',
    'feel_doubletime', 'feel_pullback', 'feel_push', 'feel_ritard', 'feel_breakdown');
  CFxSpaces: array[0..7] of String = ('', 'fx_dry_intimate', 'fx_warm_room',
    'fx_key_bloom', 'fx_dub_echo', 'fx_wide_chorus', 'fx_cavern_wash', 'fx_gated_hall');
  CDrums: array[0..6] of String = ('', 'drum_sparse', 'drum_pocket_a', 'drum_pocket_b',
    'drum_drive', 'drum_fill_light', 'drum_fill_big');
  CVoics: array[0..7] of String = ('', 'voic_open_triad', 'voic_power_stack',
    'voic_palm_dyad', 'voic_shell_7th', 'voic_arp_ripple', 'voic_pedal_drone', 'voic_offbeat_stab');
  CPercs: array[0..8] of String = ('',
    'kit_live_rock+cowbell',
    'kit_brushed_jazz+none',
    'kit_world_hand+clave',
    'kit_world_hand+shaker',
    'kit_rich_studio+tambourine',
    'kit_orchestral+hand_bell',
    'kit_analog_808+cowbell',
    'kit_standard+woodblock');

function GrooveChoices(const AXRay: TJSObject): TBarChoices;
var
  Plan: TJSObject;
  Options: TJSArray;
  I: Integer;
begin
  Options := nil;
  if (AXRay <> nil) and isObject(AXRay['production_graph']) then
  begin
    Plan := TJSObject(AXRay['production_graph']);
    if isArray(Plan['groove_options']) then Options := TJSArray(Plan['groove_options']);
  end;
  { Older results did not include the solved pattern vocabulary. }
  if Options = nil then
    Options := TJSArray.new('gp_auto', 'gp_sparse', 'gp_core_0', 'gp_core_1',
      'gp_core_2', 'gp_core_3', 'gp_core_4', 'gp_core_5', 'gp_fill_0', 'gp_fill_1');
  SetLength(Result, Options.Length + 1);
  Result[0] := '';
  for I := 0 to Options.Length - 1 do Result[I + 1] := String(Options[I]);
end;

procedure AdvanceBarChoice(var APins: TJSObject; const ABar: Integer;
  const AChoices: array of String);
var
  I: Integer;
  Key, Current, Next: String;
begin
  if APins = nil then APins := TJSObject.new;
  Key := IntToStr(ABar);
  Current := JStr(APins, Key);
  Next := '';
  for I := 0 to High(AChoices) - 1 do
    if AChoices[I] = Current then
    begin
      Next := AChoices[I + 1];
      Break;
    end;
  if Next = '' then jsDelete(APins, Key)
  else APins[Key] := Next;
end;

procedure TStudioLearnWorkbench.CycleBarArcPin(const ABarIdx: Integer);
begin
  AdvanceBarChoice(FMgBarArcPins, ABarIdx, CArcs);
  DrawXRayViews;
end;

procedure TStudioLearnWorkbench.CycleBarTexPin(const ABarIdx: Integer);
begin
  AdvanceBarChoice(FMgBarTexPins, ABarIdx, CTexs);
  DrawXRayViews;
end;

procedure TStudioLearnWorkbench.CycleBarFeelPin(const ABarIdx: Integer);
begin
  AdvanceBarChoice(FMgBarFeelPins, ABarIdx, CFeels);
  DrawXRayViews;
end;

procedure TStudioLearnWorkbench.CycleBarFxPin(const ABarIdx: Integer);
begin
  AdvanceBarChoice(FMgBarFxPins, ABarIdx, CFxSpaces);
  DrawXRayViews;
end;

procedure TStudioLearnWorkbench.CycleBarDrumPin(const ABarIdx: Integer);
begin
  AdvanceBarChoice(FMgBarDrumPins, ABarIdx, CDrums);
  DrawXRayViews;
end;

procedure TStudioLearnWorkbench.CycleBarGroovePin(const ABarIdx: Integer);
begin
  AdvanceBarChoice(FMgBarGroovePins, ABarIdx, GrooveChoices(FActiveXRay));
  DrawXRayViews;
end;

procedure TStudioLearnWorkbench.CycleBarVoicPin(const ABarIdx: Integer);
begin
  AdvanceBarChoice(FMgBarVoicPins, ABarIdx, CVoics);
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

const
  CPhraseRoles: array[0..12] of String = ('', 'phr_learned_motif', 'phr_learned_var', 'phr_native_follow',
    'phr_blues_vocal', 'phr_solo_flurry', 'phr_riff_unison',
    'phr_motif_a', 'phr_motif_a_var', 'phr_motif_b',
    'phr_call_resp', 'phr_arp_counter', 'phr_breath');
  CPhraseDensity: array[0..4] of String = ('', 'cd_tacet', 'cd_sparse_sing',
    'cd_lyrical_hook', 'cd_driving_peak');
  CPhraseLabels: array[0..12] of String = ('Let WFC choose', 'Learned motif', 'Vary learned motif',
    'Follow melody', 'Vocal line', 'Fast solo', 'Unison riff', 'Motif A', 'Vary motif A',
    'Motif B', 'Call and response', 'Arpeggio', 'Breath');

function PhraseDensityLabel(const AToken: String): String;
begin
  if AToken = 'cd_tacet' then Exit('Silent');
  if AToken = 'cd_sparse_sing' then Exit('Sparse');
  if AToken = 'cd_lyrical_hook' then Exit('Lyrical');
  if AToken = 'cd_driving_peak' then Exit('Driving');
  Result := AToken;
end;

function PhraseRoleLabel(const AToken: String): String;
var
  I: Integer;
begin
  for I := 0 to High(CPhraseRoles) do
    if CPhraseRoles[I] = AToken then Exit(CPhraseLabels[I]);
  Result := AToken;
end;

procedure TStudioLearnWorkbench.SetPhraseRolePin(const APhraseIdx: Integer; const AToken: String);
begin
  if FMgPhrasePins = nil then FMgPhrasePins := TJSObject.new;
  if AToken = '' then jsDelete(FMgPhrasePins, IntToStr(APhraseIdx))
  else FMgPhrasePins[IntToStr(APhraseIdx)] := AToken;
  DrawXRayViews;
end;

procedure TStudioLearnWorkbench.CyclePhraseRolePin(const APhraseIdx: Integer);
var
  LCur: String;
  I: Integer;
begin
  LCur := JStr(FMgPhrasePins, IntToStr(APhraseIdx), '');
  for I := 0 to High(CPhraseRoles) do
    if CPhraseRoles[I] = LCur then
    begin
      SetPhraseRolePin(APhraseIdx, CPhraseRoles[(I + 1) mod Length(CPhraseRoles)]);
      Exit;
    end;
  SetPhraseRolePin(APhraseIdx, CPhraseRoles[1]);
end;

procedure TStudioLearnWorkbench.SyncSolveComparison;
var
  Source: TJSObject;
  Caption: String;
  Seed: Integer;
  HasSettings: Boolean;

  procedure AddValue(const AField, AName: String);
  var
    V: JSValue;
    S: String;
  begin
    V := Source[AField];
    if isBoolean(V) then S := IfThen(Boolean(V), 'on', 'off')
    else if isString(V) then S := String(V)
    else if isNumber(V) then S := IntToStr(Trunc(Double(V))) + '%'
    else if isObject(V) then S := 'custom'
    else Exit;
    if S <> '' then Caption := Caption + ' · ' + AName + ' ' + S;
  end;

begin
  if El('mg-compare') = nil then Exit;
  Seed := Trunc(JNum(FActiveXRay, 'take_seed', 0));
  HasSettings := isObject(FActiveXRay['player_settings']);
  if HasSettings or (Seed > 0) then El('mg-compare').removeAttribute('hidden')
  else El('mg-compare').setAttribute('hidden', '');
  if Seed > 0 then
  begin
    El('btn-mg-reuse').removeAttribute('hidden');
    El('btn-mg-reuse').textContent := 'Reuse seed ' + IntToStr(Seed);
  end
  else
    El('btn-mg-reuse').setAttribute('hidden', '');
  InputEl('mg-keep-players').checked := HasSettings;
  if HasSettings then
  begin
    Source := TJSObject(FActiveXRay['player_settings']);
    Caption := 'Keep saved synthesis settings';
    AddValue('physical_quality', 'Quality');
    AddValue('physical_strings', 'Physical strings');
    AddValue('physical_drums', 'Physical drums');
    AddValue('drum_rig', 'Kit model');
    AddValue('adaptive_timbre_enabled', 'Timbre matching');
    AddValue('adaptive_timbre_pct', 'Amount');
    El('mg-keep-caption').textContent := Caption;
    El('mg-keep-wrap').removeAttribute('hidden');
  end
  else
    El('mg-keep-wrap').setAttribute('hidden', '');
end;

procedure TStudioLearnWorkbench.StartMultiGraphResolve;
var
  LProjId, LSnapHash, LJobId, LKey, LArc, LTex, LFeel, LFx, LDrum, LGroove, LVoic, LRole, LDensity, LStyleId: String;
  LOrchBass, LOrchHarm, LOrchLead, LOrchPerc, LOrchMode, LAuxPerc: String;
  LProjRev, LSeed, LTempo, I, LBarIdx, LPhrIdx: Integer;
  LDurMs: Double;
  LWrite, LInst, LMg, LAcOv, LPinRow, LBlendObj, LDonorItem: TJSObject;
  LStyleSrc, LStyleBlend, LProjWrite, LSavedProj: TJSObject;
  LProdArr, LPhrArr, LInsts, LLevels, LSeeds, LParts, LDonorsArr: TJSArray;
  LKeys: TJSStringDynArray;
  LSeenBars, LSeenPhrases: TJSObject;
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
  if (InputEl('mg-keep-players') <> nil) and InputEl('mg-keep-players').checked and
     isObject(FActiveXRay['player_settings']) then
  begin
    LKeys := TJSObject.keys(TJSObject(FActiveXRay['player_settings']));
    for I := 0 to High(LKeys) do
      LMg[LKeys[I]] := TJSObject(FActiveXRay['player_settings'])[LKeys[I]];
  end;
  if isObject(FActiveXRay['directions']) then LMg['directions'] := FActiveXRay['directions'];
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
  LSeenPhrases := TJSObject.new;
  LKeys := TJSObject.keys(FMgPhrasePins);
  for I := 0 to High(LKeys) do LSeenPhrases[LKeys[I]] := True;
  LKeys := TJSObject.keys(FMgDensityPins);
  for I := 0 to High(LKeys) do LSeenPhrases[LKeys[I]] := True;
  LKeys := TJSObject.keys(LSeenPhrases);
  for I := 0 to High(LKeys) do
  begin
    LKey := LKeys[I];
    LPhrIdx := StrToIntDef(LKey, -1);
    LRole := JStr(FMgPhrasePins, LKey, '');
    LDensity := JStr(FMgDensityPins, LKey, '');
    if (LPhrIdx < 0) or ((LRole = '') and (LDensity = '')) then Continue;
    LPinRow := TJSObject.new;
    LPinRow['phrase'] := LPhrIdx;
    if LRole <> '' then LPinRow['role'] := LRole;
    if LDensity <> '' then LPinRow['density'] := LDensity;
    LPhrArr.push(LPinRow);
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
    WatchGeneration(JStr(LRespObj, 'job_id'), JStr(LRespObj, 'request_sha256'));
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
  if AJobId = FBatchJobId then
  begin
    FBatchJobId := '';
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

procedure TStudioLearnWorkbench.RecoverSubmissions;
var
  Pending, Ticket, Row, Job: TJSObject;
  Name, Id: String;
  Reply: TJSResponse;
begin
  if FCheckingSubmissions or not FOnline then Exit;
  Pending := TabDraft('pending-runs');
  if Pending = nil then Exit;
  FCheckingSubmissions := True;
  try
    for Name in TJSObject.keys(Pending) do
    begin
      if not isObject(Pending[Name]) or isNull(Pending[Name]) then Continue;
      Ticket := TJSObject(Pending[Name]);
      Id := JStr(Ticket, 'job_id');
      Row := FindJobById(Id);
      if (Name <> 'run.' + Id) or (Row = nil) or not IsAuditionHash(JStr(Ticket, 'digest')) then Continue;
      try
        Reply := await(TJSResponse, ApiFetch('/api/studio/job?id=' + encodeURIComponent(Id), 'GET', ''));
        if not Reply.ok then Continue;
        Job := TJSObject(await(JSValue, Reply.json));
        if not FOnline or (Pending[Name] <> Ticket) then Continue;
        if SubmittedHere(Ticket, FindJobById(Id), Job) then
        begin
          WatchGeneration(Id, JStr(Job, 'request_sha256'));
          DrawGenerations;
          PollActiveJob;
        end
        else
        begin
          JSDelete(Pending, Name);
          StoreTabDraft('pending-runs', Pending);
          ShowToast('Run details differ from your request. Check History before trying again.', True);
        end;
      except
        { A later refresh retries this read only. Never repeat the post. }
      end;
    end;
  finally
    FCheckingSubmissions := False;
  end;
end;

procedure TStudioLearnWorkbench.WatchGeneration(const AJobId, ARequest: String);
var
  Runs, Ticket, Pending: TJSObject;
begin
  if AJobId = '' then Exit;
  FActiveJobId := AJobId;
  FTrackedActiveIds[AJobId] := True;
  if not IsAuditionHash(ARequest) then
  begin
    if not FCheckingSubmissions then LoadJobsMetaAsync;
    Exit;
  end;
  Pending := TabDraft('pending-runs');
  if Pending <> nil then
  begin
    JSDelete(Pending, 'run.' + AJobId);
    StoreTabDraft('pending-runs', Pending);
  end;
  Runs := TabDraft('runs');
  if Runs = nil then Runs := TJSObject.new;
  Ticket := TJSObject.new;
  Ticket['request_sha256'] := ARequest;
  Runs['run.' + AJobId] := Ticket;
  StoreTabDraft('runs', Runs);
end;

procedure TStudioLearnWorkbench.DrawGenerations;
var
  Host, Count: TJSElement;
  Dialog: TRunsDialog;
  Job, Runs, Ticket: TJSObject;
  I, OtherCount, Unseen: Integer;
  Id, Key, Hash, Status, Local, Recent, Markup, StateText, Info, Action, Hint, Title, ActionText: String;
  Changed, Finished, Mine: Boolean;
  Scroll: NativeInt;
begin
  Host := El('runs-list');
  Count := El('runs-count');
  Dialog := TRunsDialog(El('studio-runs'));
  if (Host = nil) or (Count = nil) or (Dialog = nil) then Exit;
  Runs := TabDraft('runs');
  Local := '';
  Recent := '';
  OtherCount := 0;
  Unseen := 0;
  Changed := False;
  for I := FJobs.length - 1 downto 0 do
  begin
    Job := TJSObject(FJobs[I]);
    if Pos('instrumental_', JStr(Job, 'kind')) <> 1 then Continue;
    Id := JStr(Job, 'job_id');
    if Id = '' then Continue;
    Key := 'run.' + Id;
    Ticket := nil;
    if (Runs <> nil) and isObject(Runs[Key]) and not isNull(Runs[Key]) then
      Ticket := TJSObject(Runs[Key]);
    Hash := JStr(Job, 'request_sha256');
    Mine := (Ticket <> nil) and IsAuditionHash(Hash) and (JStr(Ticket, 'request_sha256') = Hash);
    if not Mine and (OtherCount >= 8) then Continue;
    Status := JStr(Job, 'status');
    Finished := (Status = 'completed') or (Status = 'failed') or (Status = 'cancelled');
    if Mine and Finished and not JBool(Ticket, 'seen') then
    begin
      if Dialog.open then
      begin
        Ticket['seen'] := True;
        Changed := True;
      end
      else Inc(Unseen);
    end;
    if not Dialog.open then Continue;
    Title := TrackShortTitle(Job);
    Info := FormatTrackDateShort(TrackCreatedMs(Job), TJSDate.now);
    if TrackDurationSeconds(Job) > 0 then Info := Info + ' · ' + FormatClock(TrackDurationSeconds(Job));
    Action := '';
    Hint := '';
    case Status of
      'completed':
        begin
          StateText := 'Ready';
          Action := 'open';
          ActionText := 'Open take';
        end;
      'cancelled', 'failed':
        begin
          StateText := IfThen(Status = 'cancelled', 'Stopped', 'Failed');
          Hint := JStr(Job, 'error_message', JStr(Job, 'error', ''));
          Action := 'retry';
          ActionText := 'Retry as new';
        end;
      'running': StateText := 'Rendering';
      'queued': StateText := 'Queued';
    else StateText := 'Checking';
    end;
    if not IsAuditionHash(Hash) then
    begin
      Action := '';
      Hint := 'Request unavailable. Check the full history.';
    end;
    Markup := '<article class="take-run"><div title="' + EscapeHtml(Id) + '"><strong>' +
      EscapeHtml(Title) + '</strong><small><span class="' +
      IfThen(Action = 'retry', 'run-warning', 'run-next') + '">' + StateText + '</span> · ' +
      EscapeHtml(Info) + '</small>';
    if Hint <> '' then Markup := Markup + '<small class="run-warning">' + EscapeHtml(Copy(Hint, 1, 180)) + '</small>';
    Markup := Markup + '</div>';
    if Action <> '' then
      Markup := Markup + '<button type="button" class="btn' + IfThen(Action = 'open', ' btn-primary', '') +
        '" data-run="' + EscapeHtml(Id) + '" data-hash="' + EscapeHtml(Hash) + '" data-action="' + Action +
        '" aria-label="' + ActionText + ' · ' + EscapeHtml(Title + ' · ' + Info) + '">' + ActionText + '</button>';
    Markup := Markup + '</article>';
    if Mine then Local := Local + Markup
    else
    begin
      Inc(OtherCount);
      Recent := Recent + Markup;
    end;
  end;
  if Changed then StoreTabDraft('runs', Runs);
  if Unseen > 0 then
  begin
    Count.textContent := IntToStr(Unseen);
    Count.removeAttribute('hidden');
  end
  else
  begin
    Count.textContent := '';
    Count.setAttribute('hidden', '');
  end;
  if not Dialog.open then Exit;
  Markup := '';
  if Local <> '' then Markup := '<h3>From this tab</h3>' + Local;
  if Recent <> '' then Markup := Markup + '<h3>Recent in Studio</h3>' + Recent;
  if Markup = '' then Markup := '<p>Learn from a recording in Samples to start a take.</p>';
  if Markup = FLastRunsMarkup then Exit;
  Scroll := Host.scrollTop;
  Host.innerHTML := Markup;
  FLastRunsMarkup := Markup;
  Host.scrollTop := Scroll;
end;

procedure TStudioLearnWorkbench.ChooseGeneration(const AButton: TJSElement);
var
  Id, Hash, Action, Status: String;
  Job: TJSObject;
begin
  if (AButton = nil) or not AButton.hasAttribute('data-run') then Exit;
  Id := AButton.getAttribute('data-run');
  Hash := AButton.getAttribute('data-hash');
  Action := AButton.getAttribute('data-action');
  Job := FindJobById(Id);
  Status := JStr(Job, 'status');
  TRunsDialog(El('studio-runs')).close;
  if not FOnline or not IsAuditionHash(Hash) or (JStr(Job, 'request_sha256') <> Hash) or
     (Pos('instrumental_', JStr(Job, 'kind')) <> 1) then
  begin
    ShowToast('Could not verify this run. Reconnect and check Runs again.', True);
    Exit;
  end;
  if (Action = 'retry') and ((Status = 'failed') or (Status = 'cancelled')) then
    RetryFailedJobApi(Id, Hash)
  else if (Action = 'open') and (Status = 'completed') then
  begin
    PauseSlicerAuditionIfPlaying;
    SetToolsOpen(False);
    FPlayQueue := nil;
    ShowJobResult(Id, True, False);
    window.scrollTo(0, 0);
  end
  else ShowToast('The status of this run changed. Check Runs again.', True);
end;

procedure TStudioLearnWorkbench.RenderLiveQueueBar(const AQueueJobs: TJSArray);
var
  LBar, LQueueEl, LPill, LCard, LTop, LCopy, LProgHost, LWait: TJSElement;
  LBtn: TJSHTMLButtonElement;
  LRow, LRuns, LTicket: TJSObject;
  I, LRunCount, LQueuedCount, LQueuePos: Integer;
  LId, LKind, LStatus, LTitle, LSub, LBadgeTxt, LBadgeCls: String;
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
  else if LRunCount > 0 then LSub := IntToStr(LRunCount) + ' running'
  else LSub := IntToStr(LQueuedCount) + ' queued';

  SetLearnStatus(
    IfThen(FBatchLearnTotal > 1, '[Batch ' + IntToStr(FBatchLearnDone + 1) + '/' + IntToStr(FBatchLearnTotal) + '] ', '') +
    LSub, False, False);

  LQueueEl.innerHTML := '';
  if AQueueJobs.length > 1 then LQueueEl.classList.add('is-multi')
  else LQueueEl.classList.remove('is-multi');
  LRuns := TabDraft('runs');
  LQueuePos := 0;
  for I := 0 to AQueueJobs.length - 1 do
  begin
    LRow := TJSObject(AQueueJobs[I]);
    LId := JStr(LRow, 'job_id');
    LKind := JStr(LRow, 'kind', 'job');
    LStatus := JStr(LRow, 'status', 'queued');
    LCancelling := JBool(LRow, 'cancel_requested', False) or
      (isBoolean(FCancellingIds[LId]) and Boolean(FCancellingIds[LId]));

    LTicket := nil;
    if (LRuns <> nil) and isObject(LRuns['run.' + LId]) then LTicket := TJSObject(LRuns['run.' + LId]);
    if Pos('instrumental_', LKind) = 1 then
    begin
      LTitle := TrackShortTitle(LRow);
      LSub := IfThen((LTicket <> nil) and (JStr(LTicket, 'request_sha256') = JStr(LRow, 'request_sha256')),
        'From this tab', 'Studio');
      if TrackDurationSeconds(LRow) > 0 then
        LSub := LSub + ' · ' + FormatClock(TrackDurationSeconds(LRow));
    end
    else
    begin
      LTitle := StudioStageText(JStr(LRow, 'stage'));
      LSub := 'Library';
    end;

    if LStatus = 'running' then
    begin
      if LCancelling then
      begin
        LBadgeTxt := 'Cancelling…';
        LBadgeCls := 'is-cancelling';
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
      '<span class="queue-job-kind">' + EscapeHtml(LSub) + '</span>' +
      '</div>' +
      '<div class="queue-job-name" title="' + EscapeHtml(LTitle + ' (' + LId + ')') + '">' +
      EscapeHtml(LTitle) + '</div><div class="queue-diagnostic">' +
      EscapeHtml(LKind + ' · ' + LId) + '</div>';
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

function TStudioLearnWorkbench.FinishTrackedJobs(out ABatchReady: Boolean): Boolean;
var
  Id, Status, Kind: String;
  Keys: TJSStringDynArray;
  I: Integer;
  Job, Runs, Ticket: TJSObject;
  Mine: Boolean;
begin
  Result := False;
  ABatchReady := False;
  Runs := TabDraft('runs');
  Keys := TJSObject.keys(FTrackedActiveIds);
  for I := 0 to High(Keys) do
  begin
    Id := Keys[I];
    Job := FindJobById(Id);
    Status := JStr(Job, 'status');
    if (Status = 'running') or (Status = 'queued') then Continue;
    JSDelete(FTrackedActiveIds, Id);
    JSDelete(FCancellingIds, Id);
    if FActiveJobId = Id then FActiveJobId := '';
    Ticket := nil;
    if (Runs <> nil) and isObject(Runs['run.' + Id]) then Ticket := TJSObject(Runs['run.' + Id]);
    Mine := (Ticket <> nil) and IsAuditionHash(JStr(Ticket, 'request_sha256')) and
      (JStr(Ticket, 'request_sha256') = JStr(Job, 'request_sha256'));
    if Id = FBatchJobId then
    begin
      FBatchJobId := '';
      ABatchReady := Mine and ((Status = 'completed') or (Status = 'failed'));
      if ABatchReady then Inc(FBatchLearnDone)
      else
      begin
        FBatchLearnQueue := nil;
        FBatchLearnTotal := 0;
        FBatchLearnDone := 0;
      end;
    end;
    if (FInpaintStudio <> nil) and (FInpaintStudio.PendingJobId = Id) then
      FInpaintStudio.NotifyRevisionFinished(Id, Mine and (Status = 'completed'));
    if Job = nil then
    begin
      if Ticket <> nil then ShowToast('This run is no longer available. Check the full history.', True);
      Continue;
    end;
    Result := True;
    Kind := JStr(Job, 'kind');
    if Pos('instrumental_', Kind) = 1 then
    begin
      { Polling observes the whole studio. Only an explicit choice opens a
        result, so a remote worker can never interrupt the current take. }
      if not Mine then Continue;
      if Status = 'completed' then ShowToast(TrackShortTitle(Job) + ' is ready in Runs.')
      else if Status = 'cancelled' then ShowToast('Generation stopped. Retry from Runs.')
      else ShowToast('Generation failed. See Runs for details and retry.', True);
    end
    else if Status = 'completed' then ShowToast('Completed ' + Kind)
    else if Status <> 'cancelled' then
      ShowErrorBanner('Job failed', JStr(Job, 'error_message', JStr(Job, 'error', Kind)));
  end;
end;

procedure TStudioLearnWorkbench.PollActiveJob;
var
  LResp: TJSResponse;
  LData, LRow: TJSObject;
  LQueueJobs, LRunJobs, LWaitJobs: TJSArray;
  I, Seq: Integer;
  LId, LStatus: String;
  LBatchReady, LAnyFinished, LStillActive: Boolean;
begin
  if not FOnline then Exit;
  Inc(FJobPollSeq);
  Seq := FJobPollSeq;
  window.clearTimeout(FPollTimer);

  { Register any newly submitted FActiveJobId }
  if FActiveJobId <> '' then
    FTrackedActiveIds[FActiveJobId] := True;

  try
    LResp := await(TJSResponse, ApiFetch('/api/studio/jobs', 'GET', ''));
    if Seq <> FJobPollSeq then Exit;
    if not LResp.ok then
    begin
      ConnectionLost;
      if (LResp.status <> 404) and ((FActiveJobId <> '') or (Length(TJSObject.keys(FTrackedActiveIds)) > 0)) then
        FPollTimer := window.setTimeout(procedure begin PollActiveJob; end, 2500);
      Exit;
    end;

    LData := TJSObject(await(JSValue, LResp.json));
    if (Seq <> FJobPollSeq) or not FOnline then Exit;
    if not ApplyJobList(LData) then
    begin
      FPollTimer := window.setTimeout(procedure begin PollActiveJob; end, 2500);
      Exit;
    end;
    ConfirmConnection;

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

    LAnyFinished := FinishTrackedJobs(LBatchReady);
    DrawJobsList;
    DrawGenerations;
    RenderLiveQueueBar(LQueueJobs);
    LStillActive := LQueueJobs.length > 0;
    if LAnyFinished then
    begin
      LoadStylesMetaAsync;
      LoadReviewsMetaAsync;
    end;
    if LBatchReady then
    begin
      if Length(FBatchLearnQueue) > 0 then RunNextBatchLearnItem
      else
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
      if Seq <> FJobPollSeq then Exit;
      ConnectionLost;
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
  LoadRollAttacks;
  SyncPartButtons;
  SyncStageScore;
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
    ShowSourceActivity(nil);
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
    ResumeReference;
  except
  end;
end;

function TStudioLearnWorkbench.TabDraft(const AKey: String): TJSObject;
var
  V: JSValue;
begin
  Result := nil;
  if FTabDrafts.hasOwnProperty(AKey) then Exit(TJSObject(FTabDrafts[AKey]));
  try
    V := window.sessionStorage.getItem('pythian.draft.v1.' + AKey);
    if not isString(V) then Exit;
    V := TJSJSON.parse(String(V));
    if isObject(V) and not isNull(V) and not isArray(V) then Result := TJSObject(V);
  except
    { Storage is optional. The live page still keeps each take separate. }
  end;
  FTabDrafts[AKey] := Result;
end;

procedure TStudioLearnWorkbench.StoreTabDraft(const AKey: String; const AValue: TJSObject);
var
  Key: String;
begin
  FTabDrafts[AKey] := AValue;
  Key := 'pythian.draft.v1.' + AKey;
  try
    if AValue = nil then window.sessionStorage.removeItem(Key)
    else window.sessionStorage.setItem(Key, TJSJSON.stringify(AValue));
  except
    { Private browsing or a full quota can disallow tab storage. }
  end;
end;

procedure TStudioLearnWorkbench.SyncListeningQuestion;
var
  Question: String;

  procedure Display(const Id: String; const Show: Boolean);
  var
    Prompt: TJSElement;
  begin
    Prompt := El(Id);
    if Prompt = nil then Exit;
    if Show and (Question <> '') then
    begin
      Prompt.textContent := Question;
      Prompt.removeAttribute('hidden');
    end
    else
    begin
      Prompt.textContent := '';
      Prompt.setAttribute('hidden', '');
    end;
  end;

begin
  if El('compare-question') = nil then Exit;
  Question := Trim(InputEl('audition-question').value);
  if (Question = '') and (JStr(FSharedAudition, 'job_id') = FResultJobId) then
    Question := JStr(FSharedAudition, 'question');
  Display('seat-draft-question', (FResultJobId <> '') and (FSharedAudition = nil));
  Display('compare-question', FResultJobId <> '');
  Display('mixer-question', (FResultJobId <> '') and (ActiveXRayTargetId = FResultJobId));
end;

procedure TStudioLearnWorkbench.UpdateQuestionDraft;
var
  Draft: TJSObject;
  Question: String;
begin
  if FResultJobId = '' then Exit;
  Question := InputEl('audition-question').value;
  Draft := nil;
  if Trim(Question) <> '' then
  begin
    Draft := TJSObject.new;
    Draft['question'] := Question;
  end;
  StoreTabDraft('question.' + FResultJobId, Draft);
  SyncListeningQuestion;
end;

procedure TStudioLearnWorkbench.RememberPinReceipt(const AIndex: Integer);
var
  Pin, Receipt: TJSObject;
begin
  Pin := FComparePins[AIndex];
  if (Pin = nil) or (FSharedAudition = nil) then Exit;
  { Preserve a shared question only in memory, and only on its exact pin.
    A local comparison label is never an operator-authored question. }
  Receipt := TJSObject(TJSJSON.parse(TJSJSON.stringify(FSharedAudition)));
  Receipt['question'] := JStr(Pin, 'question');
  if FCollabPanel.AuditionMatches(Pin, Receipt) then FPinReceipts[AIndex] := FSharedAudition;
end;

function TStudioLearnWorkbench.FitControls: TJSObject;
begin
  Result := TJSObject.new;
  Result['rating'] := FFitRating;
  Result['style'] := InputEl('fit-style-input').value;
  Result['note'] := InputEl('fit-note-input').value;
end;

procedure TStudioLearnWorkbench.UpdateFitDraft;
var
  Draft: TJSObject;
begin
  if (FFitSaved = nil) or (FResultJobId = '') or (FFitJobId <> FResultJobId) or FFitSaving then Exit;
  Draft := FitControls;
  FFitEdited := TJSJSON.stringify(Draft) <> TJSJSON.stringify(FFitSaved);
  if FFitEdited then
  begin
    if FFitConflict then Draft['base'] := JStr(TabDraft('fit.' + FFitJobId), 'base')
    else Draft['base'] := TJSJSON.stringify(FFitSaved);
    Draft['plan'] := FFitPlan;
  end
  else
  begin
    FFitConflict := False;
    Draft := nil;
  end;
  StoreTabDraft('fit.' + FFitJobId, Draft);
  SyncFitEditor;
end;

procedure TStudioLearnWorkbench.RestoreFitDraft(const ADiscard: Boolean);
var
  Key: String;
  Draft: TJSObject;
begin
  if (FFitSaved = nil) or (FFitJobId = '') or (FFitJobId <> FResultJobId) then Exit;
  Key := 'fit.' + FFitJobId;
  if ADiscard then StoreTabDraft(Key, nil);
  Draft := TabDraft(Key);
  FFitEdited := (Draft <> nil) and (JStr(Draft, 'plan') = FFitPlan) and
    isString(Draft['rating']) and isString(Draft['style']) and isString(Draft['note']);
  FFitConflict := FFitEdited and (JStr(Draft, 'base') <> TJSJSON.stringify(FFitSaved));
  if not FFitEdited then Draft := FFitSaved;
  SetFitDraft(JStr(Draft, 'rating'));
  InputEl('fit-style-input').value := JStr(Draft, 'style');
  InputEl('fit-note-input').value := JStr(Draft, 'note');
  SyncFitEditor;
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
    LB.setAttribute('aria-pressed', IfThen(LB.getAttribute('data-fit') = FFitRating, 'true', 'false'));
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
  { An X-Ray refresh or a different inspected song must not overwrite a draft. }
  if (FActiveXRayJobId <> FResultJobId) or (FFitJobId = FResultJobId) then Exit;
  FFitJobId := FResultJobId;
  FFitPlan := JStr(FActiveXRay, 'plan_sha256');
  FFitSaved := TJSObject.new;
  FFitSaved['rating'] := LFit;
  FFitSaved['style'] := LStyle;
  FFitSaved['note'] := LNote;
  RestoreFitDraft(False);
end;

procedure TStudioLearnWorkbench.SyncFitEditor;
var
  Fields: TJSNodeList;
  I: Integer;
  CanWrite: Boolean;
  Message: String;

  procedure DraftIndicator(const Id: String);
  var
    Button: TJSElement;
  begin
    Button := El(Id);
    if Button = nil then Exit;
    if FFitEdited then
    begin
      Button.setAttribute('data-draft', '');
      Button.setAttribute('aria-description', 'Unsaved review in this tab');
    end
    else
    begin
      Button.removeAttribute('data-draft');
      Button.removeAttribute('aria-description');
    end;
  end;

begin
  DraftIndicator('seat-review');
  DraftIndicator('tool-tab-organize');
  CanWrite := FOnline and (FResultJobId <> '') and (FFitJobId = FResultJobId) and not FFitSaving;
  Fields := document.querySelectorAll('#fit-review-bar button, #fit-review-bar input');
  for I := 0 to Fields.length - 1 do
    TJSHTMLInputElement(Fields.item(I)).disabled := not CanWrite;
  if FFitSaving then Message := 'Saving review…'
  else if not CanWrite then Message := 'Review unavailable until the current take loads.'
  else if FFitConflict then Message := 'A newer review exists. Saving replaces it. Discard edits to see that review.'
  else if FFitEdited then Message := 'Unsaved edits in this tab'
  else Message := 'Take ' + FFitJobId;
  if El('fit-context') <> nil then
  begin
    El('fit-context').textContent := Message;
    if FFitEdited then El('fit-context').setAttribute('data-draft', '')
    else El('fit-context').removeAttribute('data-draft');
  end;
  if El('fit-discard') <> nil then
    if FFitEdited then El('fit-discard').removeAttribute('hidden')
    else El('fit-discard').setAttribute('hidden', '');
  if El('btn-save-fit-meta') <> nil then
    TJSHTMLButtonElement(El('btn-save-fit-meta')).disabled := not CanWrite or not FFitEdited;
end;

procedure TStudioLearnWorkbench.MarkFitCue;
var
  Player: TJSHTMLAudioElement;
  Note: TJSHTMLInputElement;
  Cue: String;
begin
  if (FFitJobId <> FResultJobId) or FFitSaving then Exit;
  Player := AudioEl('learn-result-audio');
  Note := InputEl('fit-note-input');
  if (Player = nil) or (Player.error <> nil) or (Player.src = '') or
     (not MediaDurationOk(Player.duration)) or (Note = nil) or (El('np-part') = nil) then
  begin
    ShowToast('Load the audio before marking a moment.');
    Exit;
  end;
  Cue := El('np-part').textContent + ' ';
  if (FResultAudioSlot = 'after') and (FLoopStart >= 0) and (FLoopEnd > FLoopStart) then
    Cue := Cue + PlaybackClockText(FLoopStart, True) + '–' + PlaybackClockText(FLoopEnd, True)
  else Cue := Cue + PlaybackClockText(Player.currentTime, True);
  if (FResultAudioSlot = 'after') and (FResultPart = 6) and (FResultMasterId <> '') then
    Cue := Cue + ' · ' + FResultMasterId;
  Note.value := Trim(Trim(Note.value) + ' [' + Cue + ']') + ' ';
  UpdateFitDraft;
  Note.focus;
end;

procedure TStudioLearnWorkbench.SaveJobFitMeta;
var
  LBody, LProv, LRow: TJSObject;
  LResp: TJSResponse;
  LStyle, LNote, LJobId: String;
  I: Integer;
begin
  if FFitSaving or not FFitEdited then Exit;
  LJobId := FResultJobId;
  if (not FOnline) or (LJobId = '') or (FFitJobId <> LJobId) then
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
  LBody['job_id'] := LJobId;
  LBody['fit_rating'] := FFitRating;
  LBody['style_label'] := LStyle;
  LBody['fit_note'] := LNote;

  FFitSaving := True;
  SyncFitEditor;
  try
    try
      LResp := await(TJSResponse, ApiFetch('/api/studio/job-meta', 'POST', TJSJSON.stringify(LBody)));
      if not LResp.ok then
      begin
        SetLearnStatus('Save fit review failed (HTTP ' + IntToStr(LResp.status) + '): ' +
          Trim(String(await(JSValue, LResp.text))), True);
        Exit;
      end;
      LProv := TJSObject(await(JSValue, LResp.json));
      StoreTabDraft('fit.' + LJobId, nil);
      if (FActiveXRay <> nil) and (FActiveXRayJobId = LJobId) then
        FActiveXRay['provenance'] := LProv;
      for I := 0 to FJobs.length - 1 do
      begin
        LRow := TJSObject(FJobs[I]);
        if JStr(LRow, 'job_id') = LJobId then
        begin
          LRow['provenance'] := LProv;
          Break;
        end;
      end;
      if (FResultJobId = LJobId) and (FFitJobId = LJobId) then
      begin
        FFitJobId := '';
        RenderProvenanceBar(LProv);
        SyncNowPlayingHeader;
      end;
      DrawJobsList;
      ShowToast('Saved fit review (' + FitRatingLabel(JStr(LProv, 'fit_rating', 'unreviewed')) +
        ') for ' + JStr(LProv, 'display_title', LJobId));
    except
      on E: Exception do
        SetLearnStatus('Save fit review error: ' + E.Message, True);
    end;
  finally
    FFitSaving := False;
    SyncFitEditor;
  end;
end;
function BarLabel(const AToken: String): String;
var
  P: Integer;
begin
  if AToken = 'drum_pocket_a' then Exit('Pocket A');
  if AToken = 'drum_pocket_b' then Exit('Pocket B');
  if AToken = 'feel_halftime' then Exit('Half time');
  if AToken = 'feel_doubletime' then Exit('Double time');
  Result := AToken;
  P := Pos('_', Result);
  if P > 0 then Delete(Result, 1, P);
  Result := StringReplace(Result, '+none', '', []);
  Result := StringReplace(Result, '+', ' + ', []);
  Result := StringReplace(Result, '_', ' ', [rfReplaceAll]);
  if Result <> '' then Result := UpperCase(Result[1]) + Copy(Result, 2, Length(Result));
end;

function BoardItem(const AParent: TJSElement; const ATag, AClass, AText: String): TJSElement;
begin
  Result := document.createElement(ATag);
  Result.className := AClass;
  Result.textContent := AText;
  if ATag = 'button' then Result.setAttribute('type', 'button');
  AParent.appendChild(Result);
end;

procedure DrawGrooveComparison(const AHost: TJSElement; const AXRay, AScore, ABar: TJSObject;
  const AIndex: Integer);
const
  Lanes: array[0..4] of String = ('Kick', 'Snare', 'Top', 'Chords', 'Bass');
var
  Grid, Row, Cell: TJSElement;
  Corpus, Style, Pattern, Source: TJSObject;
  SourceRate, FirstFrame, EndFrame: Double;
  SourceId: String;
  Rows, Masks, Steps, Evidence, Chords, ChordMasks, Bass, BassMasks: TJSArray;
  SourceEnds, PlayedEnds, Attacks, Pair: TJSArray;
  D, S, N, Index, Mask, LastLane, SourceEnd, PlayedEnd: Integer;
  Caption, LabelText, Key, Rolls: String;
  Spread, HoldMask, CarryMask, OptionalMask: Integer;
  Played, Proposed, Silent, ProposedTie, PlayedTie: Boolean;

  function BackingMasks(const AKey: String): TJSArray;
  var
    Bars: TJSArray;
  begin
    Result := nil;
    if not isArray(AScore[AKey]) then Exit;
    Bars := TJSArray(AScore[AKey]);
    if (AIndex < Bars.Length) and isArray(Bars[AIndex]) and
       (TJSArray(Bars[AIndex]).Length = 2) then Result := TJSArray(Bars[AIndex]);
  end;

  function EndPercent(const ARow: TJSArray): Integer;
  begin
    Result := 0;
    if (ARow <> nil) and (ARow.Length = 8) and isNumber(ARow[S]) then
      Result := Max(0, Min(100, Trunc(Double(ARow[S]))));
  end;

begin
  if (AScore = nil) or not isArray(AScore['drum_step_masks']) then Exit;
  Rows := TJSArray(AScore['drum_step_masks']);
  if (AIndex >= Rows.Length) or not isArray(Rows[AIndex]) then Exit;
  Masks := TJSArray(Rows[AIndex]);
  if Masks.Length <> 3 then Exit;
  LastLane := 2;
  ChordMasks := BackingMasks('chord_step_masks');
  BassMasks := BackingMasks('bass_step_masks');
  if ChordMasks <> nil then LastLane := 3;
  if BassMasks <> nil then LastLane := 4;
  Chords := nil;
  Bass := nil;
  CarryMask := 0;
  OptionalMask := 0;
  SourceEnds := nil;
  PlayedEnds := nil;
  if isArray(AScore['played_chord_releases']) then
  begin
    Rows := TJSArray(AScore['played_chord_releases']);
    if (AIndex < Rows.Length) and isArray(Rows[AIndex]) then PlayedEnds := TJSArray(Rows[AIndex]);
  end;
  Evidence := nil;
  Pattern := nil;
  Index := Trunc(JNum(ABar, 'groove_pattern_index', -1));
  if (Index >= 0) and isObject(AXRay['learned_style']) then
  begin
    Style := TJSObject(AXRay['learned_style']);
    if isObject(Style['production_corpus']) then
    begin
      Corpus := TJSObject(Style['production_corpus']);
      if isArray(Corpus['drum_patterns']) then
      begin
        Rows := TJSArray(Corpus['drum_patterns']);
        if (Index < Rows.Length) and isObject(Rows[Index]) then
        begin
          Pattern := TJSObject(Rows[Index]);
          if isArray(Pattern['bass_steps']) and (TJSArray(Pattern['bass_steps']).Length = 8) then
          begin
            Bass := TJSArray(Pattern['bass_steps']);
            CarryMask := Trunc(JNum(Pattern, 'bass_carry_mask', 0));
            OptionalMask := Trunc(JNum(Pattern, 'bass_optional_mask', 0));
          end;
          if isArray(Pattern['chord_steps']) and (TJSArray(Pattern['chord_steps']).Length = 8) then
            Chords := TJSArray(Pattern['chord_steps']);
          if isArray(Pattern['chord_releases']) then SourceEnds := TJSArray(Pattern['chord_releases']);
          if not JBool(Pattern, 'kit_unknown') and isArray(Pattern['steps']) then
          begin
            Evidence := TJSArray(Pattern['steps']);
            if Evidence.Length <> 3 then Evidence := nil;
            for D := 0 to 2 do
              if (Evidence <> nil) and (not isArray(Evidence[D]) or
                (TJSArray(Evidence[D]).Length <> 8)) then Evidence := nil;
          end;
        end;
      end;
    end;
  end;
  N := Min(8, Trunc(JNum(AScore, 'total_cells', 0)) - AIndex * 8);
  if N < 1 then Exit;
  Grid := BoardItem(AHost, 'div', 'bar-kit', '');
  BoardItem(Grid, 'strong', '', IfThen(LastLane >= 3, 'Groove', 'Drum steps') + ' · saved take');
  if (Pattern <> nil) and isObject(Pattern['bar_source_v1']) then
  begin
    Source := TJSObject(Pattern['bar_source_v1']);
    SourceId := JStr(Source, 'source_id');
    SourceRate := JNum(Source, 'sample_rate');
    FirstFrame := JNum(Source, 'first_frame', -1);
    EndFrame := JNum(Source, 'end_frame', -1);
    if (Length(SourceId) = 64) and (SourceRate > 0) and (FirstFrame >= 0) and
       (EndFrame > FirstFrame) then
    begin
      Row := BoardItem(Grid, 'p', 'bar-guide', 'Source example · ' +
        PlaybackClockText(FirstFrame / SourceRate, True) + '–' +
        PlaybackClockText(EndFrame / SourceRate, True) + ' · ' + Copy(SourceId, 1, 8));
      Row.setAttribute('title', 'Recording ' + SourceId);
    end;
  end;
  Caption := 'Cyan blocks mark played attacks.';
  if (Evidence <> nil) or ((Chords <> nil) and (ChordMasks <> nil)) or
     ((Bass <> nil) and (BassMasks <> nil)) then
    Caption := Caption + ' Gold dots show experimental proposals from ' +
      BarLabel(JStr(ABar, 'groove_pattern')) + '.';
  if LastLane >= 3 then Caption := Caption + ' Dashes mark holds.';
  if (BassMasks <> nil) and (CarryMask <> 0) then
    Caption := Caption + ' A ring lets WFC choose a bass attack or hold.';
  if (BassMasks <> nil) and (OptionalMask <> 0) then
    Caption := Caption + ' A dotted edge marks weak low frequencies where WFC can leave space.';
  if (ChordMasks <> nil) and ((SourceEnds <> nil) or (PlayedEnds <> nil)) then
    Caption := Caption + ' Vertical marks show chord releases.';
  if (Evidence <> nil) and (JNum(Pattern, 'silent_steps', 0) <> 0) then
    Caption := Caption + ' A cross marks measured silence.';
  if (LastLane >= 3) and (JNum(Pattern, 'unknown_steps', 0) <> 0) then
    Caption := Caption + ' A question mark means unreadable pitch.';
  if (Pattern <> nil) and JBool(Pattern, 'kit_unknown') then
    Caption := Caption + ' No clear drum pattern here. WFC can draw on percussion from other bars.';
  if (Evidence <> nil) and JBool(ABar, 'measured_kit_only') then
    Caption := Caption + ' Quiet kit. Each gold drum step offers a soft hit or a rest.';
  Caption := Caption + ' Top includes cymbals and percussion.';
  BoardItem(Grid, 'p', 'bar-guide', Caption);
  if (ChordMasks <> nil) and (Chords <> nil) and isArray(Pattern['chord_attacks_v1']) then
  begin
    Attacks := TJSArray(Pattern['chord_attacks_v1']);
    Rolls := '';
    for S := 0 to Min(N, Attacks.Length) - 1 do
    begin
      if not isArray(Attacks[S]) or not (Integer(Chords[S]) in [1..127]) then Continue;
      Pair := TJSArray(Attacks[S]);
      if (Pair.Length <> 2) or not isNumber(Pair[1]) then Continue;
      Spread := Trunc(Double(Pair[1]));
      if (Spread = 0) or (Abs(Spread) > 40) then Continue;
      Rolls := Rolls + ' · Step ' + IntToStr(S + 1) +
        IfThen(Spread > 0, ' low first by ', ' high first by ') + IntToStr(Abs(Spread)) + ' ms';
    end;
    if Rolls <> '' then BoardItem(Grid, 'p', 'bar-guide', 'Estimated chord rolls' + Rolls);
  end;
  Row := BoardItem(Grid, 'div', 'bar-lane bar-count', '');
  Row.setAttribute('aria-hidden', 'true');
  BoardItem(Row, 'span', '', 'Step');
  for S := 0 to N - 1 do BoardItem(Row, 'span', '', IntToStr(S + 1));
  for D := 0 to LastLane do
  begin
    Steps := nil;
    HoldMask := 0;
    if D = 4 then
    begin
      Mask := Integer(BassMasks[0]);
      HoldMask := Integer(BassMasks[1]);
      Steps := Bass;
    end
    else if D = 3 then
    begin
      if ChordMasks = nil then Continue;
      Mask := Integer(ChordMasks[0]);
      HoldMask := Integer(ChordMasks[1]);
      Steps := Chords;
    end
    else
    begin
      Mask := Integer(Masks[D]);
      if Evidence <> nil then Steps := TJSArray(Evidence[D]);
    end;
    Row := BoardItem(Grid, 'div', 'bar-lane', '');
    if D = 3 then Row.classList.add('bar-chords');
    if D = 4 then Row.classList.add('bar-bass');
    BoardItem(Row, 'span', '', Lanes[D]);
    for S := 0 to N - 1 do
    begin
      Played := (Mask and (1 shl S)) <> 0;
      Proposed := (Steps <> nil) and (Integer(Steps[S]) in [1..127]);
      ProposedTie := (D >= 3) and (Steps <> nil) and (Integer(Steps[S]) >= 128);
      PlayedTie := (HoldMask and (1 shl S)) <> 0;
      Silent := (Evidence <> nil) and
        ((Trunc(JNum(Pattern, 'silent_steps', 0)) and (1 shl S)) <> 0);
      Key := 'bar-beat';
      LabelText := Lanes[D] + ' step ' + IntToStr(S + 1);
      if Proposed then
      begin
        Key := Key + ' proposed';
        LabelText := LabelText + ', proposed attack';
        if (D = 4) and ((CarryMask and (1 shl S)) <> 0) then
        begin
          Key := Key + ' carry-option';
          LabelText := LabelText + ' or hold';
        end;
      end
      else if ProposedTie then
      begin
        Key := Key + ' proposed-tie';
        LabelText := LabelText + ', proposed hold';
      end
      else if Silent then
      begin
        Key := Key + ' observed-rest';
        LabelText := LabelText + ', observed silence';
      end
      else if (D >= 3) and ((Trunc(JNum(Pattern, 'unknown_steps', 0)) and (1 shl S)) <> 0) then
      begin
        Key := Key + ' unknown-pitch';
        LabelText := LabelText + ', unreadable pitch';
      end
      else if (D < 3) and (Pattern <> nil) and JBool(Pattern, 'kit_unknown') then
        LabelText := LabelText + ', drum pattern unknown'
      else if (Steps <> nil) or (D >= 3) then
        LabelText := LabelText + ', no proposal';
      if (D = 4) and ((OptionalMask and (1 shl S)) <> 0) then
      begin
        Key := Key + ' rest-option';
        LabelText := LabelText + ', optional bass due to weak low frequencies';
      end;
      if Played then
      begin
        Key := Key + ' played';
        LabelText := LabelText + ', performed attack';
      end
      else if PlayedTie then
      begin
        Key := Key + ' played-tie';
        LabelText := LabelText + ', held';
      end
      else LabelText := LabelText + ', rest';
      Cell := BoardItem(Row, 'span', Key, '');
      if D = 3 then
      begin
        SourceEnd := EndPercent(SourceEnds);
        PlayedEnd := EndPercent(PlayedEnds);
        if SourceEnd > 0 then
        begin
          TJSHTMLElement(Cell).style.setProperty('--proposal-end', IntToStr(SourceEnd) + '%');
          BoardItem(Cell, 'span', 'bar-cut proposed-end', '');
          LabelText := LabelText + ', proposed release at ' + IntToStr(SourceEnd) + '% of step';
        end;
        if PlayedEnd > 0 then
        begin
          TJSHTMLElement(Cell).style.setProperty('--played-end', IntToStr(PlayedEnd) + '%');
          BoardItem(Cell, 'span', 'bar-cut played-end', '');
          LabelText := LabelText + ', played release at ' + IntToStr(PlayedEnd) + '% of step';
        end;
      end;
      Cell.setAttribute('role', 'img');
      Cell.setAttribute('aria-label', LabelText);
      Cell.setAttribute('title', LabelText);
    end;
  end;
end;

procedure TStudioLearnWorkbench.DrawBarBoard(const APlan: TJSObject; const AHasFx: Boolean);
var
  Host, Strip, Header, Button, Panel, Fields, Inst: TJSElement;
  Bars: TJSArray;
  Bar: TJSObject;
  Key, Track, Caption: String;
  I, Active: Integer;

  function HasPin(const AKey: String): Boolean;
  begin
    Result := (JStr(FMgBarArcPins, AKey) <> '') or (JStr(FMgBarTexPins, AKey) <> '') or
      (JStr(FMgBarFeelPins, AKey) <> '') or (JStr(FMgBarFxPins, AKey) <> '') or
      (JStr(FMgBarDrumPins, AKey) <> '') or (JStr(FMgBarGroovePins, AKey) <> '') or
      (JStr(FMgBarVoicPins, AKey) <> '') or (JStr(FMgBarOrchBassPins, AKey) <> '') or
      (JStr(FMgBarOrchHarmPins, AKey) <> '') or (JStr(FMgBarOrchLeadPins, AKey) <> '') or
      (JStr(FMgBarOrchPercPins, AKey) <> '');
  end;

  procedure SelectBar(const AIndex: Integer);
  var
    Target: TJSElement;
  begin
    if (Track <> FActiveXRayJobId) or (AIndex < 0) or (AIndex >= Bars.Length) then Exit;
    FBoardBar := AIndex;
    DrawBarBoard(APlan, AHasFx);
    Target := El('bar-tab-' + IntToStr(AIndex));
    if Target <> nil then TJSHTMLElement(Target).focus;
  end;

  procedure AddBar(const AIndex: Integer);
  var
    Tab: TJSElement;
    Data: TJSObject;
    Title: String;
  begin
    Data := TJSObject(Bars[AIndex]);
    Title := 'Bar ' + IntToStr(AIndex + 1) + ' · ' + BarLabel(JStr(Data, 'arc'));
    Tab := BoardItem(Strip, 'button', 'bar-tab', IntToStr(AIndex + 1));
    Tab.id := 'bar-tab-' + IntToStr(AIndex);
    if HasPin(IntToStr(AIndex)) then
    begin
      Tab.classList.add('changed');
      Title := Title + ', pending changes';
    end
    else if JBool(Data, 'pinned', False) then
    begin
      Tab.classList.add('saved-pin');
      Title := Title + ', saved pin';
    end;
    Tab.setAttribute('title', Title);
    Tab.setAttribute('aria-label', Title);
    Tab.setAttribute('aria-pressed', IfThen(Active = AIndex, 'true', 'false'));
    if Active <> AIndex then Tab.setAttribute('tabindex', '-1');
    Listen(Tab, 'click', procedure(E: TJSEvent) begin SelectBar(AIndex); end);
    Listen(Tab, 'keydown', procedure(E: TJSEvent)
    var
      Dest: Integer;
    begin
      case TJSKeyboardEvent(E).key of
        'ArrowRight': Dest := AIndex + 1;
        'ArrowLeft': Dest := AIndex - 1;
        'Home': Dest := 0;
        'End': Dest := Bars.Length - 1;
      else
        Exit;
      end;
      E.preventDefault;
      SelectBar(Dest);
    end);
  end;

  procedure Choice(const AName, AField: String; const APins: TJSObject;
    const AOptions: array of String);
  var
    Wrap, Item: TJSElement;
    Pick: TJSHTMLSelectElement;
    Saved, Current: String;
    K: Integer;
    HasSaved, HasCurrent: Boolean;
    procedure Option(const AValue, ACaption: String);
    begin
      Item := BoardItem(Pick, 'option', '', ACaption);
      Item.setAttribute('value', AValue);
    end;
  begin
    Saved := JStr(Bar, AField);
    Current := JStr(APins, Key);
    Wrap := BoardItem(Fields, 'label', 'bar-choice', AName);
    Pick := TJSHTMLSelectElement(BoardItem(Wrap, 'select', '', ''));
    Pick.id := 'bar-pick-' + AField;
    if AField = 'fx' then Pick.setAttribute('title', FormatBarFxTooltip(Active, Bar));
    Option('', 'Free' + IfThen(Saved = '', '', ' · ' + BarLabel(Saved)));
    HasSaved := Saved = '';
    HasCurrent := Current = '';
    for K := 0 to High(AOptions) do
      if AOptions[K] <> '' then
      begin
        Option(AOptions[K], BarLabel(AOptions[K]));
        if AOptions[K] = Saved then HasSaved := True;
        if AOptions[K] = Current then HasCurrent := True;
      end;
    if not HasSaved and (AField = 'orch_perc') and (Saved <> Current) then
      Option(Saved, BarLabel(Saved));
    if not HasCurrent then Option(Current, BarLabel(Current));
    Pick.value := Current;
    if Current <> '' then
    begin
      Wrap.classList.add('changed');
      BoardItem(Wrap, 'small', '', 'Pinned for next solve');
    end;
    Listen(Pick, 'change', procedure(E: TJSEvent)
    begin
      if (Track <> FActiveXRayJobId) or (FBoardBar <> Active) then Exit;
      if Pick.value = '' then jsDelete(APins, Key)
      else APins[Key] := Pick.value;
      DrawXRayViews;
      if El(Pick.id) <> nil then TJSHTMLElement(El(Pick.id)).focus;
    end);
  end;

  procedure Instrument(const AName, AField: String; const ARole: Integer; const APins: TJSObject);
  var
    Pick: TJSElement;
    Current, Saved: String;
  begin
    Current := JStr(APins, Key);
    Saved := JStr(Bar, AField);
    if (Saved = '') and (Current = '') then Exit;
    Pick := BoardItem(Inst, 'button', 'bar-instrument', AName);
    BoardItem(Pick, 'span', '', StringReplace(IfThen(Current = '', Saved, Current), '-', ' ', [rfReplaceAll]));
    if Current <> '' then
    begin
      Pick.classList.add('changed');
      BoardItem(Pick, 'small', '', 'Clear pin');
    end;
    Listen(Pick, 'click', procedure(E: TJSEvent)
    begin
      if (Track = FActiveXRayJobId) and (FBoardBar = Active) then
        PinBarOrchInstrument(Active, ARole, Saved);
    end);
  end;

begin
  Host := El('xray-prod-bars');
  if Host = nil then Exit;
  Host.innerHTML := '';
  if not isArray(APlan['bars']) then Exit;
  Bars := TJSArray(APlan['bars']);
  if Bars.Length < 1 then Exit;
  Track := FActiveXRayJobId;
  if (FBoardJob <> Track) or (FBoardBar >= Bars.Length) then FBoardBar := 0;
  FBoardJob := Track;
  Active := FBoardBar;
  Bar := TJSObject(Bars[Active]);
  Key := IntToStr(Active);
  Strip := BoardItem(Host, 'div', 'bar-strip', '');
  Strip.setAttribute('role', 'group');
  Strip.setAttribute('aria-label', 'Select a bar. Use left and right arrows to move.');
  for I := 0 to Bars.Length - 1 do AddBar(I);
  Button := El('bar-tab-' + Key);
  if Button <> nil then Strip.scrollLeft := Max(0, Round(TJSHTMLElement(Button).offsetLeft -
    (Strip.clientWidth - Button.clientWidth) / 2));
  Panel := BoardItem(Host, 'div', 'bar-panel', '');
  Header := BoardItem(Panel, 'div', 'bar-head', '');
  Caption := 'Bar ' + IntToStr(Active + 1) + ' of ' + IntToStr(Bars.Length) +
    ' · ' + BarLabel(JStr(Bar, 'arc'));
  if JNum(Bar, 'bar_bpm', 0) > 0 then
    Caption := Caption + ' · ' + IntToStr(Trunc(JNum(Bar, 'bar_bpm', 0))) + ' BPM';
  BoardItem(Header, 'strong', '', Caption);
  AddPhrasePlayback(Header, Active, Active, -1);
  Caption := 'Dynamics ' + IntToStr(Trunc(JNum(Bar, 'dyn_pct', 100))) + '%';
  if JStr(Bar, 'bass') <> '' then Caption := Caption + ' · Bass ' + JStr(Bar, 'bass');
  if JStr(Bar, 'guitar', 'none') <> 'none' then Caption := Caption + ' · Guitar ' + JStr(Bar, 'guitar')
  else if JStr(Bar, 'arp', 'off') <> 'off' then Caption := Caption + ' · Arpeggio ' + JStr(Bar, 'arp');
  BoardItem(Panel, 'p', 'bar-guide', Caption);
  if JBool(Bar, 'voicing_pin_conflict') then
    BoardItem(Panel, 'p', 'bar-guide voicing-change',
      'Pinned voicing · ' + BarLabel(JStr(Bar, 'voicing_role')) +
      ' falls outside the usual choices for this arc and texture. Choose Free to let WFC reconsider it.')
  else if JStr(Bar, 'replaced_voicing') <> '' then
    BoardItem(Panel, 'p', 'bar-guide voicing-change',
      'WFC changed ' + BarLabel(JStr(Bar, 'replaced_voicing')) + ' to ' +
      BarLabel(JStr(Bar, 'voicing_role')) + ' to fit the final arc and texture.');
  DrawGrooveComparison(Panel, FActiveXRay, FActiveScore, Bar, Active);
  BoardItem(Panel, 'strong', '', 'Next solve');
  BoardItem(Panel, 'p', 'bar-guide', 'Pick a value to pin it. Free shows the saved choice and lets WFC decide again.');
  Fields := BoardItem(Panel, 'div', 'bar-fields', '');
  if JStr(Bar, 'groove_pattern') <> '' then
    Choice('Groove', 'groove_pattern', FMgBarGroovePins, GrooveChoices(FActiveXRay));
  if JStr(Bar, 'drum_phrase') <> '' then
    Choice('Drum phrase', 'drum_phrase', FMgBarDrumPins, CDrums);
  Choice('Arc', 'arc', FMgBarArcPins, CArcs);
  Choice('Feel', 'feel', FMgBarFeelPins, CFeels);
  Choice('Texture', 'texture', FMgBarTexPins, CTexs);
  if JStr(Bar, 'voicing_role') <> '' then Choice('Voicing', 'voicing_role', FMgBarVoicPins, CVoics);
  if AHasFx or (JStr(Bar, 'fx') <> '') then Choice('Space', 'fx', FMgBarFxPins, CFxSpaces);
  if JStr(Bar, 'orch_perc') <> '' then Choice('Kit', 'orch_perc', FMgBarOrchPercPins, CPercs);
  Inst := BoardItem(Panel, 'div', 'bar-instruments', '');
  Instrument('Bass', 'orch_bass', 0, FMgBarOrchBassPins);
  Instrument('Chords', 'orch_harmony', 1, FMgBarOrchHarmPins);
  Instrument('Lead', 'orch_lead', 2, FMgBarOrchLeadPins);
end;

procedure TStudioLearnWorkbench.DrawXRayViews;
var
  LExt, LGraph, LProv, LAcProf, LProd, LPhrase, LPhrObj, LRhythmObj, LOrchObj, LOrchRow: TJSObject;
  LProvs, LInsts, LSamps, LPhrases, LMotifCues, LPasses, LOrchArr: TJSArray;
  LHost, LCard, LAcCard, LProdCard, LOrchCard, LPhraseCard, LMgCard, LBarEl: TJSElement;
  I, J, LPct, LSubdiv, LPhrIdxCap, LMinBpm, LMaxBpm, LBaseBpm: Integer;
  LH, LChips, LPerfTxt: String;
  LFxTelHtml, LEffTxt: String;
  LOrchHtml: String;
  LRhythmFlow: String;
  LDensName, LTrackKey, LFeelFlow, LFxFlow, LBpmRangeTxt: String;
  LHasOrig, LHasAnyMg, LHasTempoVar, LHasFxPass: Boolean;
  LBeforeId, LParentTitle, LVariantKind, LNoteTxt: String;
  LParentJob: TJSObject;
  LLineageEl, LParentOpenBtn, LCmpBeforeBtn: TJSElement;
  LRatio: Double;
  procedure AddPhraseActions(const ACard: TJSElement; const AItem: TJSObject;
    const AIdx, ABar, ALast: Integer);
  var
    LDetails: TJSNodeList;
    J: Integer;
    procedure SyncPhrasePin;
    var
      LRole, LKey: String;
      LEdited: Boolean;
      LTag: TJSElement;
    begin
      LKey := IntToStr(AIdx);
      LRole := JStr(FMgPhrasePins, LKey, '');
      LEdited := (LRole <> '') or (JStr(FMgDensityPins, LKey, '') <> '');
      if LRole = '' then LRole := JStr(AItem, 'role', 'phr_motif_a');
      ACard.className := 'xray-phrase-card role-' +
        StringReplace(StringReplace(LRole, 'phr_', '', []), '_', '-', [rfReplaceAll]) +
        IfThen(LEdited or JBool(AItem, 'pinned', False), ' is-pinned', '');
      LTag := ACard.querySelector('.xray-pin-tag');
      if LEdited and (LTag = nil) then
      begin
        LTag := document.createElement('span');
        LTag.className := 'xray-pin-tag';
        LTag.textContent := 'Pinned for next take';
        ACard.querySelector('.xray-prod-bar-top').appendChild(LTag);
      end
      else if not LEdited and (LTag <> nil) then LTag.remove;
    end;
    procedure AddChoice(const ADensity: Boolean);
    var
      LOption: TJSElement;
      LSelect: TJSHTMLSelectElement;
      LName, LToken, LText, LKey: String;
      LPins: TJSObject;
      K, LHigh: Integer;
    begin
      LKey := IntToStr(AIdx);
      if ADensity then
      begin
        LName := 'Density';
        LPins := FMgDensityPins;
        LHigh := High(CPhraseDensity);
      end
      else
      begin
        LName := 'Role';
        LPins := FMgPhrasePins;
        LHigh := High(CPhraseRoles);
      end;
      LSelect := TJSHTMLSelectElement(document.createElement('select'));
      LSelect.id := 'phrase-' + LowerCase(LName) + '-' + LKey;
      LSelect.setAttribute('aria-label', LName + ' for phrase ' + IntToStr(AIdx + 1) + ' in the next solve');
      for K := 0 to LHigh do
      begin
        if ADensity then
        begin
          LToken := CPhraseDensity[K];
          LText := PhraseDensityLabel(LToken);
        end
        else
        begin
          LToken := CPhraseRoles[K];
          LText := CPhraseLabels[K];
        end;
        if K = 0 then LText := 'Free';
        LOption := document.createElement('option');
        LOption.setAttribute('value', LToken);
        LOption.textContent := LName + ' · ' + LText;
        LSelect.appendChild(LOption);
      end;
      LSelect.value := JStr(LPins, LKey, '');
      if LSelect.value <> '' then LSelect.classList.add('changed');
      Listen(LSelect, 'change', procedure(AE: TJSEvent)
      begin
        if El(LSelect.id) <> LSelect then Exit;
        if LSelect.value = '' then
        begin
          jsDelete(LPins, LKey);
          LSelect.classList.remove('changed');
        end
        else
        begin
          LPins[LKey] := LSelect.value;
          LSelect.classList.add('changed');
        end;
        { The recorded take is unchanged. Keep the open graph, its
          selected note, loop and scroll position while staging a pin. }
        SyncPhrasePin;
        UpdateMultiGraphSummary;
        SyncVoxelStageData(False);
        LSelect.focus;
      end);
      ACard.appendChild(LSelect);
    end;
  begin
    SyncPhrasePin;
    AddPhrasePlayback(ACard, ABar, ALast, Integer(LMotifCues[AIdx]));
    AddChoice(False);
    AddChoice(True);
    { Keep the cue, loop and next-take edits above the comparison in
      both keyboard and reading order. The lead strip is already bound. }
    LDetails := ACard.querySelectorAll('.xray-reply');
    for J := 0 to LDetails.length - 1 do ACard.appendChild(LDetails.item(J));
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

  // Audition controls always describe the dock's current take.
  LHasOrig := JBool(FActiveXRay, 'has_original_reference', False);
  LBeforeId := JStr(FActiveXRay, 'before_job_id', '');
  if FActiveXRayJobId = FResultJobId then
  begin
    if El('btn-cmp-orig') <> nil then
    begin
      TJSHTMLButtonElement(El('btn-cmp-orig')).disabled := not LHasOrig;
      if LHasOrig then El('btn-cmp-orig').removeAttribute('hidden')
      else El('btn-cmp-orig').setAttribute('hidden', '');
    end;
    if El('btn-cmp-before') <> nil then
    begin
      TJSHTMLButtonElement(El('btn-cmp-before')).disabled := LBeforeId = '';
      if LBeforeId <> '' then El('btn-cmp-before').removeAttribute('hidden')
      else El('btn-cmp-before').setAttribute('hidden', '');
    end;
    LNoteTxt := 'Select a soloed part again to return to the mix at the same point.';
    if LHasOrig and (LBeforeId <> '') then LNoteTxt := LNoteTxt + ' Source and parent each remember their place.'
    else if LHasOrig then LNoteTxt := LNoteTxt + ' Source remembers its own place.'
    else if LBeforeId <> '' then LNoteTxt := LNoteTxt + ' Parent remembers its own place.';
    if El('cmp-availability-note') <> nil then El('cmp-availability-note').textContent := LNoteTxt;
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
  if El('reperf-note-length-box') <> nil then
  begin
    if JBool(FActiveXRay, 'can_limit_note_length', False) then
      El('reperf-note-length-box').removeAttribute('hidden')
    else
      El('reperf-note-length-box').setAttribute('hidden', '');
  end;
  if InputEl('reperf-note-length-bass') <> nil then InputEl('reperf-note-length-bass').value := '100';
  if InputEl('reperf-note-length-harmony') <> nil then InputEl('reperf-note-length-harmony').value := '100';
  if InputEl('reperf-note-length-lead') <> nil then InputEl('reperf-note-length-lead').value := '100';
  SyncReperformNoteLengths;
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
  if isObject(FActiveXRay['extraction']) then LExt := TJSObject(FActiveXRay['extraction'])
  else LExt := nil;
  ShowSourceActivity(LExt);
  if LExt <> nil then
  begin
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
    SyncSolveComparison;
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
        El('xray-prod-badge').textContent := IfThen(JBool(LProd, 'learned_from_corpus', False),
          IntToStr(Trunc(JNum(LProd, 'learned_bar_count', 0))) + ' learned bars', 'Acoustic priors');
      if El('xray-prod-shape') <> nil then
        El('xray-prod-shape').textContent := JStr(LProd, 'shape', '3-Pass WFC');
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
      DrawBarBoard(LProd, LHasFxPass);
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
      ShowOpening(LPhrase);
      LPhraseCard.removeAttribute('hidden');
      if El('xray-phrase-badge') <> nil then
        El('xray-phrase-badge').textContent := IntToStr(Trunc(JNum(LPhrase, 'phrase_count', 0))) +
          ' phrases' + IfThen(JBool(LPhrase, 'learned_from_corpus', False),
            ' · ' + IntToStr(Trunc(JNum(LPhrase, 'mined_motif_count', 0))) + ' motifs', '');
      if El('xray-phrase-summary') <> nil then
        El('xray-phrase-summary').textContent :=
          'Cue and loop the saved take. Set a role or density for the next solve. Free lets WFC choose.';
      if El('xray-phrase-flow') <> nil then
      begin
        LTrackKey := JStr(LPhrase, 'shape', 'Phrase WFC');
        if isArray(LPhrase['passes']) then
          LTrackKey := LTrackKey + ' · ' + TJSArray(LPhrase['passes']).join(' → ');
        El('xray-phrase-flow').textContent := LTrackKey + LineEnding +
          JStr(LPhrase, 'learned_summary', '') + LineEnding + JStr(LPhrase, 'role_summary', '') +
          LineEnding + JStr(LPhrase, 'density_summary', '');
      end;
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
        LMotifCues := JobMotifCues(FActiveScore, LPhrases);
        for I := 0 to LPhrases.length - 1 do
        begin
          LPhrIdxCap := I;
          LPhrObj := TJSObject(LPhrases[I]);
          LDensName := JStr(LPhrObj, 'density', 'cd_lyrical_hook');
          LBarEl := document.createElement('div');
          LBarEl.setAttribute('role', 'group');
          LBarEl.setAttribute('aria-label', 'Phrase ' + IntToStr(I + 1));
          LBarEl.innerHTML :=
            '<div class="xray-prod-bar-top"><span>Bars ' +
            IntToStr(Trunc(JNum(LPhrObj, 'start_bar', I * 2)) + 1) + '–' +
            IntToStr(Trunc(JNum(LPhrObj, 'end_bar', I * 2 + 1)) + 1) + '</span>' +
            IfThen(JBool(LPhrObj, 'plays_hook', False), '<span>Hook</span>', '') +
            '</div>' +
            '<div class="phrase-role-name">' + EscapeHtml(PhraseRoleLabel(JStr(LPhrObj, 'role', ''))) + '</div>' +
            '<div class="xray-prod-bar-meta" title="' + EscapeHtml(LDensName) + '">' +
            EscapeHtml(PhraseDensityLabel(LDensName)) +
            ' · ' + IntToStr(Trunc(JNum(LPhrObj, 'breath_pct', 30))) + '% rest target</div>' +
            ThemeSummary(LPhrObj) + ReplySummary(LPhrObj, FActiveScore);
          AddPhraseActions(LBarEl, LPhrObj, LPhrIdxCap, Trunc(JNum(LPhrObj, 'start_bar', -1)),
            Trunc(JNum(LPhrObj, 'end_bar', -1)));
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
  LoadRollAttacks;
  if El('learned-score-meta') <> nil then
  begin
    if (FActiveScore <> nil) and isArray(FActiveScore['performed']) then
      LTrackKey := 'Performed · ' + IntToStr(TJSArray(FActiveScore['performed']).length) + ' of ' +
        IntToStr(Trunc(JNum(FActiveScore, 'performed_count', 0))) + ' events'
    else
      LTrackKey := 'Plan · ' + IntToStr(Trunc(JNum(FActiveScore, 'preview_cells', 0))) + ' of ' +
        IntToStr(Trunc(JNum(FActiveXRay, 'total_cells', 0))) + ' WFC cells';
    El('learned-score-meta').textContent := LTrackKey + ' · ' +
      IfThen(FormatTrackBpmLabel(nil, FActiveXRay) <> '', FormatTrackBpmLabel(nil, FActiveXRay),
        IntToStr(Trunc(JNum(FActiveXRay, 'tempo_bpm', 116))) + ' BPM') + ' · Seed ' +
      IntToStr(Trunc(JNum(FActiveXRay, 'seed', 0)));
  end;
  DrawActiveRoll(0);
  SyncVoxelStageData(False);
end;

procedure TStudioLearnWorkbench.ShowJobResult(const AJobId: String;
  const ASwitchToStage: Boolean; const AAutoPlay: Boolean; const AAudition: TJSObject);
var
  LSel: TJSHTMLSelectElement;
  LDock: TJSElement;
  LPendingSec: Double;
begin
  if AJobId = '' then Exit;
  LPendingSec := FPendingSeekSec;
  SetPlaybackJob(AJobId);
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
  if AAudition <> nil then
  begin
    { Shared links open paused. A/B follows the current play state.
      Both select an exact master and cue before loading the audio. }
    FResultAudioSlot := '';
    FActiveMasterId := JStr(AAudition, 'master_id');
    FSelectedMasterId := FActiveMasterId;
    FWorkspaceCue := AAudition;
    FPendingSeekSec := ResumeSeconds(AAudition);
    if FPendingSeekSec < 0 then
      FPendingSeekSec := CompareFrame(AAudition) / JNum(AAudition, 'sample_rate');
    FTakePosition := FPendingSeekSec;
    FLoopStart := -1;
    FLoopEnd := -1;
    if (JNum(AAudition, 'start_frame') > 0) or (JNum(AAudition, 'end_frame') < JNum(AAudition, 'frame_count')) then
    begin
      FLoopStart := JNum(AAudition, 'start_frame') / JNum(AAudition, 'sample_rate');
      FLoopEnd := JNum(AAudition, 'end_frame') / JNum(AAudition, 'sample_rate');
    end;
  end;
  SyncNowPlayingHeader;
  DrawToolAlbumChecks;
  RenderActiveChildTakes;
  SyncPlayingUI;
  if AAudition <> nil then PlayResultPart(Trunc(JNum(AAudition, 'part_index')), AAutoPlay)
  else PlayCompareSlot('after', AAutoPlay);
  if (FStageMode <> 'xray') or (FXRayJobId = AJobId) then
    LoadJobXRay(AJobId);
  LoadTrackMastersAsync(AJobId);
end;

procedure TStudioLearnWorkbench.ClearPlaybackJob;
var
  Player: TJSHTMLAudioElement;
begin
  Inc(FAuditionOpenSeq);
  Inc(FResultAudioSeq);
  FPlayQueue := nil;
  Player := AudioEl('learn-result-audio');
  if Player <> nil then
  begin
    Player.pause;
    Player.removeAttribute('src');
    Player.load;
  end;
  SetPlaybackJob('');
  FActiveXRay := nil;
  FActiveXRayJobId := '';
  FXRayJobId := '';
  FActiveScore := nil;
  LoadRollAttacks;
  SetToolsOpen(False);
  if FStageMode = 'xray' then SwitchStageMode('learned');
  if El('now-playing-dock') <> nil then El('now-playing-dock').setAttribute('hidden', '');
  if document.body <> nil then document.body.classList.remove('has-now-playing');
  if El('learn-result-box') <> nil then El('learn-result-box').setAttribute('hidden', '');
  if El('stage-learned-empty') <> nil then El('stage-learned-empty').removeAttribute('hidden');
end;

procedure TStudioLearnWorkbench.SetPlaybackJob(const AJobId: String);
begin
  if FResultJobId = AJobId then Exit;
  if FResultJobId <> '' then
  begin
    FWorkspaceLoading := nil;
    StoreTabDraft('workspace', nil);
    { A deliberate change of take supersedes the old deep link. Keep
      incoming links intact and never change the operator's query string. }
    if (Copy(FLastAuditionHash, 1, 8) = '#listen=') and
       (window.location.hash = FLastAuditionHash) and
       (JStr(FCollabPanel.ParseAuditionFragment(FLastAuditionHash), 'job_id') <> AJobId) then
    begin
      try
        window.history.replaceState(window.history['state'], '', window.location.pathname + window.location.search);
        FLastAuditionHash := '';
      except
        ShowToast('The address still contains a listening link. Reloading will reopen that link.', True);
      end;
    end;
  end;
  RememberReferenceClocks;
  FWorkspaceCue := nil;
  FWorkspaceReference := '';
  FResultJobId := AJobId;
  FDraggingMap := False;
  FFitJobId := '';
  FFitPlan := '';
  FFitSaved := nil;
  FFitEdited := False;
  FFitConflict := False;
  FResultMasterId := '';
  if InputEl('audition-question') <> nil then
    InputEl('audition-question').value := Copy(JStr(TabDraft('question.' + AJobId), 'question'), 1, 240);
  ShowAuditionReceipt(nil);
  if InputEl('fit-style-input') <> nil then InputEl('fit-style-input').value := '';
  if InputEl('fit-note-input') <> nil then InputEl('fit-note-input').value := '';
  SetFitDraft('unreviewed');
  SyncFitEditor;
  FResultAudioSlot := '';
  FTakePosition := 0;
  FSourcePosition := 0;
  FParentPosition := 0;
  FLoopStart := -1;
  FLoopEnd := -1;
  FResultPart := 6;
  if El('btn-cmp-orig') <> nil then El('btn-cmp-orig').setAttribute('hidden', '');
  if El('btn-cmp-before') <> nil then El('btn-cmp-before').setAttribute('hidden', '');
  if El('cmp-availability-note') <> nil then
    El('cmp-availability-note').textContent := 'Select a soloed part again to return to the mix at the same point.';
  SyncAuditionControls('after', 'Full Mix');
end;

function TStudioLearnWorkbench.PrepareAudition(const ASlot: String;
  const AAutoPlay: Boolean): Boolean;
var
  LAudio: TJSHTMLAudioElement;
  LNow, LTarget: Double;
begin
  Result := AAutoPlay;
  LAudio := AudioEl('learn-result-audio');
  if (FResultAudioSlot = '') or (LAudio = nil) or (LAudio.src = '') then Exit;
  { Changing parts shares the take clock. The recording and parent may have
    different starts, tempos and lengths, so remember their clocks separately. }
  if LAudio.error = nil then Result := (not LAudio.paused) and (not LAudio.ended);
  if ASlot <> FResultAudioSlot then FPendingSeekFrac := -1;
  if MediaDurationOk(LAudio.duration) and (not IsNaN(LAudio.currentTime)) then
  begin
    LNow := LAudio.currentTime;
    if LAudio.ended then LNow := 0;
    if FResultAudioSlot = 'orig' then FSourcePosition := LNow
    else if FResultAudioSlot = 'before' then FParentPosition := LNow
    else FTakePosition := LNow;
  end;
  if ASlot = 'orig' then LTarget := FSourcePosition
  else if ASlot = 'before' then LTarget := FParentPosition
  else LTarget := FTakePosition;
  if (FPendingSeekFrac < 0) and
     ((FPendingSeekSec < 0) or (ASlot <> FResultAudioSlot)) then
    FPendingSeekSec := LTarget;
end;

procedure SelectAuditionButton(const AButton: TJSElement; const ASelected: Boolean);
begin
  if AButton = nil then Exit;
  if ASelected then AButton.classList.add('active')
  else AButton.classList.remove('active');
  AButton.setAttribute('aria-pressed', IfThen(ASelected, 'true', 'false'));
end;

procedure TStudioLearnWorkbench.BindPartButton(const AButton: TJSElement);
begin
  Listen(AButton, 'click', procedure(AE: TJSEvent)
  var
    LButton: TJSElement;
  begin
    LButton := TJSElement(AE.currentTarget);
    if LButton.hasAttribute('data-take') and
       ((FResultJobId = '') or (LButton.getAttribute('data-take') <> FResultJobId) or
        (FActiveXRayJobId <> FResultJobId)) then Exit;
    ToggleSoloPart(StrToIntDef(LButton.getAttribute('data-part'), -1));
  end);
end;

procedure TStudioLearnWorkbench.SyncPartButtons;
var
  LNodes: TJSNodeList;
  LPart, LSummary: TJSElement;
  I: Integer;
  LReady, LSelected: Boolean;
  LSolo: String;
begin
  LReady := (FResultJobId <> '') and (FActiveXRayJobId = FResultJobId);
  LSolo := '';
  LNodes := document.querySelectorAll('.part-play-btn');
  for I := 0 to LNodes.length - 1 do
  begin
    LPart := TJSElement(LNodes.item(I));
    if LPart.hasAttribute('data-take') then
      TJSHTMLButtonElement(LPart).disabled := (not LReady) or
        (LPart.getAttribute('data-take') <> FResultJobId)
    else if LPart.getAttribute('data-part') = '5' then
    begin
      if LReady then LPart.textContent := CymbalPartName(FActiveScore)
      else LPart.textContent := 'Hat';
    end;
    LSelected := (FResultAudioSlot = 'after') and (not TJSHTMLButtonElement(LPart).disabled) and
      (StrToIntDef(LPart.getAttribute('data-part'), -1) = FResultPart);
    SelectAuditionButton(LPart, LSelected);
    if LSelected and LPart.hasAttribute('data-take') then LSolo := LPart.textContent;
  end;
  LSummary := El('xray-phys-summary');
  if LSummary = nil then Exit;
  if not LReady then
    LSummary.textContent := 'Load this take in the player to solo its instruments.'
  else if LSolo <> '' then
    LSummary.textContent := LSolo + ' only. Select it again to return to the full mix.'
  else
    LSummary.textContent := 'Select an instrument to hear it alone at the current playback position.';
end;

procedure TStudioLearnWorkbench.SyncAuditionControls(const ASlot, ALabel: String);
begin
  SelectAuditionButton(El('btn-cmp-orig'), ASlot = 'orig');
  SelectAuditionButton(El('btn-cmp-before'), ASlot = 'before');
  SelectAuditionButton(El('btn-cmp-after'), (ASlot = 'after') and (FResultPart = 6));
  SyncPartButtons;
  LoadRollAttacks;
  if El('np-part') <> nil then El('np-part').textContent := ALabel;
  SyncStageScore;
  SyncPhraseLoop;
end;

procedure TStudioLearnWorkbench.PlayCompareSlot(const ASlot: String; const AAutoPlay: Boolean);
var
  LTargetJob, LLabel, LJob: String;
  LTargetPart, LRequest, LSeq: Integer;
  LReference: TJSObject;
  LRate: Double;
  LShouldPlay: Boolean;
begin
  if FResultJobId = '' then Exit;
  if ASlot = 'after' then
  begin
    PlayResultPart(6, AAutoPlay);
    Exit;
  end;
  if FActiveXRayJobId <> FResultJobId then Exit;
  if ASlot = 'orig' then
  begin
    if not JBool(FActiveXRay, 'has_original_reference', False) then Exit;
    LTargetJob := FResultJobId;
    LTargetPart := 7;
    LLabel := 'Source';
  end
  else if ASlot = 'before' then
  begin
    LTargetJob := JStr(FActiveXRay, 'before_job_id', '');
    if LTargetJob = '' then Exit;
    LTargetPart := 6;
    LLabel := 'Parent';
  end
  else Exit;
  Inc(FAuditionOpenSeq);
  LRequest := FAuditionOpenSeq;
  LSeq := FResultAudioSeq;
  LJob := FResultJobId;
  try
    LReference := await(TJSObject, FCollabPanel.ResolveReference(LJob, LTargetJob, LTargetPart));
  except
    on E: Exception do
    begin
      if (LRequest = FAuditionOpenSeq) and (LSeq = FResultAudioSeq) then ShowToast(E.Message, True);
      Exit;
    end;
  end;
  if (LRequest <> FAuditionOpenSeq) or (LSeq <> FResultAudioSeq) or
     (LJob <> FResultJobId) or not FOnline then Exit;
  if ASlot = 'orig' then
  begin
    FReferenceInfo := 'Source excerpt';
    LRate := JNum(LReference, 'sample_rate');
    if LRate > 0 then
      FReferenceInfo := FReferenceInfo + ' · ' + FormatClock(JNum(LReference, 'frame_count') / LRate);
  end
  else FReferenceInfo := 'Parent mix · ' + LTargetJob;
  LShouldPlay := PrepareAudition(ASlot, AAutoPlay);
  FActiveCompare := ASlot;
  FResultPart := LTargetPart;
  FResultAudioSlot := ASlot;
  SyncAuditionControls(ASlot, LLabel);
  SyncMasterLoudnessGain;
  SyncNowPlayingHeader;
  LoadAudioViaFetch(True, AuditionAudioPath(LTargetJob, LTargetPart, ''),
    LLabel + ' · ' + LTargetJob, LShouldPlay);
end;

procedure TStudioLearnWorkbench.ToggleSoloPart(const APart: Integer);
begin
  if (APart < 0) or (APart > 5) then Exit;
  if (FResultAudioSlot = 'after') and (FResultPart = APart) then
    PlayResultPart(6, True)
  else
    PlayResultPart(APart, True);
end;

procedure TStudioLearnWorkbench.PlayResultPart(const APart: Integer; const AAutoPlay: Boolean);
const
  CPartNames: array[0..8] of String = (
    'Bass', 'Chords', 'Lead', 'Kick', 'Snare', 'Hat', 'Full Mix', 'Original Reference', 'Vocal');
var
  LUrl, LPartLabel, LStatusTxt: String;
  LShouldPlay: Boolean;
begin
  if FResultJobId = '' then Exit;
  LShouldPlay := PrepareAudition('after', AAutoPlay);
  FResultPart := APart;
  FActiveCompare := 'after';
  FResultAudioSlot := 'after';
  if (APart = 5) and (FResultJobId = FActiveXRayJobId) then
    LPartLabel := CymbalPartName(FActiveScore)
  else if (APart >= 0) and (APart <= High(CPartNames)) then
    LPartLabel := CPartNames[APart]
  else
    LPartLabel := 'Part ' + IntToStr(APart);
  FResultMasterId := '';
  if (APart = 6) and (FActiveMasterId <> '') then
  begin
    FResultMasterId := FActiveMasterId;
    LPartLabel := 'Mastered Mix';
  end;
  LUrl := AuditionAudioPath(FResultJobId, APart, FResultMasterId);
  SyncAuditionControls('after', LPartLabel);
  LStatusTxt := LPartLabel + ' · ' + FResultJobId;
  if FPendingSeekSec > 0.05 then
    LStatusTxt := LStatusTxt + ' at ' + FormatClock(FPendingSeekSec) + IfThen(LShouldPlay, '', ' (paused)');
  SyncMasterLoudnessGain;
  SyncNowPlayingHeader;
  RenderMasterPanel;
  if FActiveScore <> nil then
    DrawActiveRoll(0);
  LoadAudioViaFetch(True, LUrl, LStatusTxt, LShouldPlay);
end;

procedure TStudioLearnWorkbench.ToggleScoreLoop(const AJobId: String; const AFirst, ALast: Integer);
var
  LStart, LStop: Double;
begin
  if (AJobId = '') or (AJobId <> FActiveXRayJobId) or (AJobId <> ActiveXRayTargetId) then Exit;
  LStart := JobBarSeconds(FActiveScore, AFirst);
  LStop := JobPhraseEndSeconds(FActiveScore, AFirst, ALast);
  if (LStart < 0) or (LStop <= LStart) then Exit;
  if (AJobId = FResultJobId) and (FResultAudioSlot = 'after') and
     (FLoopStart = LStart) and (FLoopEnd = LStop) then
  begin
    FLoopStart := -1;
    FLoopEnd := -1;
  end
  else
  begin
    { Cue first. A take switch clears the old range, and a stem switch
      keeps the take's position separate from the source recording. }
    HandleVoxelSeek(LStart);
    if FResultJobId <> AJobId then Exit;
    FLoopStart := LStart;
    FLoopEnd := LStop;
  end;
  SyncPhraseLoop;
end;

procedure TStudioLearnWorkbench.SyncScoreLoopButton(const AButton: TJSElement);
var
  LFirst, LLast: Integer;
  LOn: Boolean;
begin
  LFirst := StrToIntDef(AButton.getAttribute('data-first'), -1);
  LLast := StrToIntDef(AButton.getAttribute('data-last'), -1);
  LOn := (FLoopStart >= 0) and (FLoopEnd > FLoopStart) and
    (FActiveXRayJobId = FResultJobId) and (FResultAudioSlot = 'after') and
    (FLoopStart = JobBarSeconds(FActiveScore, LFirst)) and
    (FLoopEnd = JobPhraseEndSeconds(FActiveScore, LFirst, LLast));
  AButton.setAttribute('aria-pressed', IfThen(LOn, 'true', 'false'));
end;

procedure TStudioLearnWorkbench.AddPhrasePlayback(const ACard: TJSElement; const AFirst, ALast, ARelated: Integer);
var
  LRow, LButton: TJSElement;
  LAt: Double;
  LJobId: String;
  LStrip, LReadout, LVisibleTrace, LVisibleTone, LPrev, LNext, LAudition: TJSElement;
  LAnswerCue, LAnswer, LPlot, LDot, LSource: TJSElement;
  LMarks, LReplyCues: TJSNodeList;
  LChosen, LBase, LIndex: Integer;

  procedure BindReplyCue(const AButton: TJSElement);
  begin
    Listen(AButton, 'click', procedure(AE: TJSEvent)
    var
      LTime: Double;
    begin
      AE.stopPropagation;
      if (FActiveXRayJobId <> LJobId) or (LJobId <> ActiveXRayTargetId) then Exit;
      LTime := JobReplySeconds(FActiveScore, AFirst, ALast,
        StrToIntDef(AButton.getAttribute('data-step'), -1));
      if LTime >= 0 then HandleVoxelSeek(LTime);
    end);
  end;

  procedure CueEntry(const AIndex: Integer);
  var
    LEntry: TJSElement;
    LRate: Double;
  begin
    if (AIndex < 0) or (AIndex >= LMarks.length) or (FActiveXRayJobId <> LJobId) or
       (LJobId <> ActiveXRayTargetId) or (FActiveScore = nil) then Exit;
    LRate := JNum(FActiveScore, 'sample_rate', 0);
    if LRate <= 0 then Exit;
    if LChosen >= 0 then TJSElement(LMarks.item(LChosen)).classList.remove('selected');
    LChosen := AIndex;
    LEntry := TJSElement(LMarks.item(LChosen));
    LEntry.classList.add('selected');
    LReadout.textContent := LEntry.querySelector('title').textContent;
    if LMarks.length > 1 then
    begin
      LPrev.removeAttribute('hidden');
      LNext.removeAttribute('hidden');
      { Keep focus on the control when stepping onto the first or last attack.
        CueEntry rejects out-of-range requests before any playback change. }
      LPrev.setAttribute('aria-disabled', IfThen(LChosen = 0, 'true', 'false'));
      LNext.setAttribute('aria-disabled', IfThen(LChosen = LMarks.length - 1, 'true', 'false'));
    end;
    if LAnswer <> nil then
    begin
      if LDot <> nil then LDot.classList.remove('selected');
      if LSource <> nil then LSource.setAttribute('hidden', 'hidden');
      LDot := LAnswer.querySelector('circle[data-note="' + IntToStr(AIndex) + '"]');
      LSource := LAnswer.querySelector('span[data-note="' + IntToStr(AIndex) + '"]');
      if LDot <> nil then LDot.classList.add('selected');
      if LSource = nil then LSource := LAnswer.querySelector('[data-join]');
      if LSource <> nil then LSource.removeAttribute('hidden');
    end;
    if LVisibleTrace <> nil then LVisibleTrace.setAttribute('hidden', 'hidden');
    LVisibleTrace := ACard.querySelector('.lead-bend[data-at="' + IntToStr(AIndex) + '"]');
    if LVisibleTrace <> nil then LVisibleTrace.removeAttribute('hidden');
    if LVisibleTone <> nil then LVisibleTone.setAttribute('hidden', 'hidden');
    LVisibleTone := ACard.querySelector('.lead-tone[data-at="' + IntToStr(AIndex) + '"]');
    if LVisibleTone <> nil then LVisibleTone.removeAttribute('hidden');
    if (FToneRigModal <> nil) and (SelectEl('reperf-lead') <> nil) and
       (SelectEl('reperf-lead').value <> '') then LAudition.removeAttribute('hidden');
    HandleVoxelSeek(StrToFloatDef(LEntry.getAttribute('data-frame'), 0) / LRate);
  end;

  procedure BindCueKeys(const AControl: TJSElement; const ABase: Integer);
  begin
    Listen(AControl, 'keydown', procedure(AE: TJSEvent)
    begin
      case TJSKeyboardEvent(AE).key of
        'ArrowRight': CueEntry(Max(ABase, Min(LMarks.length - 1, LChosen + 1)));
        'ArrowLeft': CueEntry(Max(ABase, LChosen - 1));
        'Home': CueEntry(ABase);
        'End': CueEntry(LMarks.length - 1);
      else
        Exit;
      end;
      AE.preventDefault;
      AE.stopPropagation;
    end);
  end;
begin
  LAt := JobBarSeconds(FActiveScore, AFirst);
  if LAt < 0 then Exit;
  LJobId := FActiveXRayJobId;
  LReplyCues := ACard.querySelectorAll('.reply-cue');
  for LIndex := 0 to LReplyCues.length - 1 do
    BindReplyCue(TJSElement(LReplyCues.item(LIndex)));
  LStrip := ACard.querySelector('.lead-cue');
  LReadout := ACard.querySelector('.lead-position');
  if (LStrip <> nil) and (LReadout <> nil) then
  begin
    LChosen := -1;
    LVisibleTrace := nil;
    LVisibleTone := nil;
    LMarks := LStrip.querySelectorAll('rect');
    LPrev := ACard.querySelector('.lead-prev');
    LNext := ACard.querySelector('.lead-next');
    Listen(LPrev, 'click', procedure(AE: TJSEvent)
    begin
      AE.stopPropagation;
      CueEntry(LChosen - 1);
    end);
    Listen(LNext, 'click', procedure(AE: TJSEvent)
    begin
      AE.stopPropagation;
      CueEntry(LChosen + 1);
    end);
    LAnswer := ACard.querySelector('.theme-answer');
    if LAnswer <> nil then
    begin
      LDot := nil;
      LSource := LAnswer.querySelector('[data-join]');
      LPlot := LAnswer.querySelector('.answer-plot');
      LBase := LMarks.length - LPlot.querySelectorAll('circle').length;
      BindCueKeys(LPlot, LBase);
      Listen(LPlot, 'click', procedure(AE: TJSEvent)
      var
        LBox: TJSDOMRect;
        X: Double;
      begin
        AE.stopPropagation;
        if TJSMouseEvent(AE).detail = 0 then
        begin
          CueEntry(Max(LBase, LChosen));
          Exit;
        end;
        LBox := LPlot.querySelector('svg').getBoundingClientRect;
        if LBox.width <= 0 then Exit;
        { The answer uses equal attack spacing, the timing strip uses frames. }
        X := ((TJSMouseEvent(AE).clientX - LBox.left) * 300 / LBox.width - 10) / 280;
        CueEntry(LBase + Round(Max(0.0, Min(1.0, X)) * (LMarks.length - LBase - 1)));
      end);
      LAnswerCue := LAnswer.querySelector('.answer-cue');
      Listen(LAnswerCue, 'click', procedure(AE: TJSEvent)
      begin
        AE.stopPropagation;
        CueEntry(StrToIntDef(LAnswerCue.getAttribute('data-at'), -1));
      end);
    end;
    LAudition := ACard.querySelector('.lead-audition');
    Listen(LAudition, 'click', procedure(AE: TJSEvent)
    var
      LFrame: Double;
    begin
      AE.stopPropagation;
      if (LChosen < 0) or (LChosen >= LMarks.length) or (FActiveXRayJobId <> LJobId) or
         (LJobId <> ActiveXRayTargetId) or (FActiveScore = nil) then Exit;
      LFrame := StrToFloatDef(TJSElement(LMarks.item(LChosen)).getAttribute('data-frame'), -1);
      if LFrame >= 0 then OpenReperfToneRig(2, LFrame);
    end);
    Listen(LStrip, 'click', procedure(AE: TJSEvent)
    var
      K, LNearest: Integer;
      LDist, LBest, X: Double;
      LBox: TJSDOMRect;
    begin
      AE.stopPropagation;
      if TJSMouseEvent(AE).detail = 0 then
      begin
        CueEntry(Max(0, LChosen));
        Exit;
      end;
      LBox := LStrip.querySelector('svg').getBoundingClientRect;
      if LBox.width <= 0 then Exit;
      X := (TJSMouseEvent(AE).clientX - LBox.left) * 390 / LBox.width - 3;
      LBest := 1e6;
      LNearest := -1;
      for K := 0 to LMarks.length - 1 do
      begin
        LDist := Abs(X - StrToIntDef(TJSElement(LMarks.item(K)).getAttribute('x'), 0) - 2);
        if LDist >= LBest then Continue;
        LBest := LDist;
        LNearest := K;
      end;
      CueEntry(LNearest);
    end);
    BindCueKeys(LStrip, 0);
  end;
  LRow := document.createElement('div');
  LRow.className := 'phrase-playback';
  LButton := document.createElement('button');
  LButton.setAttribute('type', 'button');
  LButton.className := 'phrase-cue';
  LButton.textContent := 'Cue ' + FormatClock(LAt);
  LButton.setAttribute('aria-label', 'Cue bar ' + IntToStr(AFirst + 1) + ' at ' + FormatClock(LAt));
  Listen(LButton, 'click', procedure(AE: TJSEvent)
  begin
    AE.stopPropagation;
    if FActiveXRayJobId = LJobId then SeekAudioToBar(AFirst);
  end);
  LRow.appendChild(LButton);
  if JobPhraseEndSeconds(FActiveScore, AFirst, ALast) > LAt then
  begin
    LButton := document.createElement('button');
    LButton.setAttribute('type', 'button');
    LButton.className := 'phrase-repeat';
    LButton.textContent := 'Loop';
    LButton.setAttribute('data-first', IntToStr(AFirst));
    LButton.setAttribute('data-last', IntToStr(ALast));
    if AFirst = ALast then
      LButton.setAttribute('aria-label', 'Loop bar ' + IntToStr(AFirst + 1))
    else
      LButton.setAttribute('aria-label', 'Loop bars ' + IntToStr(AFirst + 1) + ' to ' + IntToStr(ALast + 1));
    SyncScoreLoopButton(LButton);
    Listen(LButton, 'click', procedure(AE: TJSEvent)
    begin
      AE.stopPropagation;
      ToggleScoreLoop(LJobId, AFirst, ALast);
    end);
    LRow.appendChild(LButton);
  end;
  if (ARelated >= 0) and (ARelated <> AFirst) then
  begin
    LButton := document.createElement('button');
    LButton.setAttribute('type', 'button');
    LButton.className := 'phrase-related';
    LButton.textContent := 'Same motif · bar ' + IntToStr(ARelated + 1);
    LButton.setAttribute('aria-label', 'Cue another use of this motif at bar ' + IntToStr(ARelated + 1));
    Listen(LButton, 'click', procedure(AE: TJSEvent)
    begin
      AE.stopPropagation;
      if FActiveXRayJobId = LJobId then SeekAudioToBar(ARelated);
    end);
    LRow.appendChild(LButton);
  end;
  ACard.appendChild(LRow);
end;

procedure TStudioLearnWorkbench.ClearPhraseLoop;
begin
  FLoopStart := -1;
  FLoopEnd := -1;
  SyncPhraseLoop;
end;

procedure TStudioLearnWorkbench.SyncPhraseLoop;
var
  LNodes: TJSNodeList;
  I: Integer;
  LActive, LMix: Boolean;
  LHint, LMark: String;
begin
  LMix := (FResultAudioSlot = '') or (FResultAudioSlot = 'after');
  LActive := (FLoopStart >= 0) and (FLoopEnd > FLoopStart);
  if FInpaintStudio <> nil then
    FInpaintStudio.SetMixerLoop(FResultJobId, FLoopStart, FLoopEnd);
  LMark := '';
  if not LMix then LHint := 'Switch to the mix or a stem to repeat a phrase.'
  else if FLoopStart < 0 then LHint := 'Set the start and end while listening or paused.'
  else if not LActive then LHint := 'Start at ' + PlaybackClockText(FLoopStart, True) + '. Choose the end point.'
  else
  begin
    LMark := ' · Loop';
    LHint := 'Repeating ' + PlaybackClockText(FLoopStart, True) + ' – ' + PlaybackClockText(FLoopEnd, True) +
      ' across the mix and its stems.';
  end;
  if El('audition-link-box') <> nil then El('audition-link-box').setAttribute('hidden', '');
  SyncStageRange;
  SyncAuditionOffer;
  if El('loop-hint') <> nil then El('loop-hint').textContent := LHint;
  if El('btn-loop-start') <> nil then TJSHTMLButtonElement(El('btn-loop-start')).disabled := not LMix;
  if El('btn-loop-end') <> nil then
    TJSHTMLButtonElement(El('btn-loop-end')).disabled := (not LMix) or (FLoopStart < 0);
  if El('btn-loop-clear') <> nil then
    TJSHTMLButtonElement(El('btn-loop-clear')).disabled := FLoopStart < 0;
  if El('np-loop-label') <> nil then El('np-loop-label').textContent := LMark;
  LNodes := document.querySelectorAll('.phrase-repeat');
  for I := 0 to LNodes.length - 1 do
    SyncScoreLoopButton(TJSElement(LNodes.item(I)));
end;

procedure TStudioLearnWorkbench.MarkPhraseLoop(const AEnd: Boolean);
var
  LAudio: TJSHTMLAudioElement;
begin
  if FResultJobId = '' then Exit;
  if (FResultAudioSlot = '') and not AEnd then
  begin
    FLoopStart := 0;
    FLoopEnd := -1;
    PlayResultPart(6, False);
    Exit;
  end;
  if FResultAudioSlot <> 'after' then Exit;
  LAudio := AudioEl('learn-result-audio');
  if (LAudio = nil) or not MediaDurationOk(LAudio.duration) then Exit;
  if not AEnd then
  begin
    FLoopStart := LAudio.currentTime;
    FLoopEnd := -1;
  end
  else
  begin
    if FLoopStart < 0 then Exit;
    if LAudio.currentTime < FLoopStart + 0.5 then
    begin
      ShowToast('Choose an end at least half a second after the start.');
      Exit;
    end;
    FLoopEnd := LAudio.currentTime;
    LAudio.currentTime := FLoopStart;
  end;
  SyncPhraseLoop;
end;

function TStudioLearnWorkbench.RepeatPhrase(const AEnded: Boolean): Boolean;
var
  LAudio: TJSHTMLAudioElement;
begin
  Result := False;
  if (FLoopStart < 0) or (FLoopEnd <= FLoopStart) or
     (FResultAudioSlot <> 'after') or FIsSeeking then Exit;
  LAudio := AudioEl('learn-result-audio');
  if (LAudio = nil) or (not MediaDurationOk(LAudio.duration)) or (FLoopStart >= LAudio.duration) then Exit;
  if not AEnded and (LAudio.paused or (LAudio.currentTime < FLoopEnd)) then Exit;
  LAudio.currentTime := FLoopStart;
  if AEnded then SafePlayAudio(LAudio);
  Result := True;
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

  if FLoopEnd > 0 then RepeatPhrase(False);
  // 1. Stage Tools Piano Roll playhead
  if FToolsOpen and (FActiveToolTab = 'xray') and (FActiveScore <> nil) and
     (FActiveXRayJobId = FResultJobId) and (FResultAudioSlot = 'after') then
  begin
    LAudio := AudioEl('learn-result-audio');
    if (LAudio <> nil) and (not LAudio.paused) and (LAudio.duration > 0) and (not IsNaN(LAudio.duration)) then
    begin
      LSpan := JobRollSeconds(FActiveScore);
      if LSpan > 0 then LFrac := LAudio.currentTime / LSpan else LFrac := 0;
      DrawActiveRoll(LFrac);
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
  if (SelectEl('save-entrance') <> nil) and (SelectEl('save-entrance').value <> '') and
     not El('save-entrance-wrap').hasAttribute('hidden') then
    LWrite['keep_entrance'] := SelectEl('save-entrance').value;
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
    UpdateBlendPreview;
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
    LBtn.title := 'Inspect style ancestry, deduplication & dimensional provenance';
    LBtn.setAttribute('data-style-id', LId);
    LBtn.textContent := 'Ancestry';
    Listen(LBtn, 'click', procedure(AE: TJSEvent)
    begin
      InspectStyleAncestry(TJSElement(AE.currentTarget).getAttribute('data-style-id'));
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
  UpdateBlendPreview;
  if (LBulkBase <> nil) and (LPrevBulkBase <> '') then
    LBulkBase.value := LPrevBulkBase;
  if (El('learn-style-popover') <> nil) and (not El('learn-style-popover').hasAttribute('hidden')) then
    RenderLearnStylePopoverStyles;
  SyncParentAdaptiveTimbreUI;
end;

procedure TStudioLearnWorkbench.RetryFailedJobApi(const AJobId: String; const ARequest: String);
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
    if (JStr(LJob, 'job_id') <> AJobId) or
       ((ARequest <> '') and (JStr(LJob, 'request_sha256') <> ARequest)) then
    begin
      ShowToast('The original request has changed. No retry was submitted.', True);
      Exit;
    end;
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
    WatchGeneration(JStr(LJob, 'job_id', LNewId), JStr(LJob, 'request_sha256'));
    ShowToast('Retry queued. The original is still in Runs.');
    LoadJobsMetaAsync;
    PollActiveJob;
  except
    on E: Exception do ShowToast('Retry error: ' + E.Message, True);
  end;
end;

procedure TStudioLearnWorkbench.ShowHistoryPage(const APage: Integer);
begin
  FHistoryPage := Max(0, APage);
  DrawJobsList(True);
  if El('jobs-list') <> nil then El('jobs-list').scrollTop := 0;
end;

procedure TStudioLearnWorkbench.DrawJobsList(const AHistoryOnly: Boolean);
const
  PageSize = 25;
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
  LIsInst, LStyleMatch, LCanRetry: Boolean;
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
  if AHistoryOnly then
  begin
    LStyleSel := nil;
    LSel := nil;
  end;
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

  LQ := LowerCase(FJobsSearchFilter);
  LShown := 0;

  for I := FJobs.length - 1 downto 0 do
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
    if (LShown <= FHistoryPage * PageSize) or (LShown > (FHistoryPage + 1) * PageSize) then Continue;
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

  if (FHistoryPage > 0) and (FHistoryPage * PageSize >= LShown) then
  begin
    ShowHistoryPage(Max(0, LShown - 1) div PageSize);
    if not AHistoryOnly then DrawMusicLibrary;
    Exit;
  end;
  if El('jobs-newer') <> nil then TJSHTMLButtonElement(El('jobs-newer')).disabled := FHistoryPage = 0;
  if El('jobs-older') <> nil then TJSHTMLButtonElement(El('jobs-older')).disabled := (FHistoryPage + 1) * PageSize >= LShown;
  if El('jobs-count') <> nil then
    El('jobs-count').textContent := IfThen(LShown = 0, '0 jobs',
      IntToStr(1 + FHistoryPage * PageSize) + '–' + IntToStr(Min((FHistoryPage + 1) * PageSize, LShown)) +
      ' of ' + IntToStr(LShown));
  if (LHost <> nil) and (LShown = 0) then
    LHost.innerHTML := '<p class="muted">' + IfThen(FJobs.length = 0, 'No jobs recorded yet.',
      'No matching runs. Try another search or change your filters.') + '</p>';
  if (LSel <> nil) and (FResultJobId <> '') then
    LSel.value := FResultJobId;
  if not AHistoryOnly then DrawMusicLibrary;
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
  if AOpen then SyncAuditionOffer;
  LDrawer := El('studio-tools-drawer');
  LBack := El('studio-tools-backdrop');
  LBtn := El('btn-np-stems');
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
      DrawActiveRoll(0)
    else if FActiveToolTab = 'organize' then
      PrepareReview
    else if FActiveToolTab = 'remix' then
      RenderActiveChildTakes
    else if FActiveToolTab = 'master' then
      RenderMasterPanel;
  end;
  CaptureWorkspace;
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
    LB.setAttribute('tabindex', IfThen(LB.getAttribute('data-tool-tab') = FActiveToolTab, '0', '-1'));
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
      DrawActiveRoll(0);
  end
  else if FActiveToolTab = 'organize' then
    PrepareReview
  else if FActiveToolTab = 'remix' then
    RenderActiveChildTakes
  else if FActiveToolTab = 'master' then
  begin
    RenderMasterPanel;
    if (FResultJobId <> '') and ((FTrackMasters = nil) or (FTrackMastersJobId <> FResultJobId)) then
      LoadTrackMastersAsync(FResultJobId);
  end;
end;

procedure TStudioLearnWorkbench.SyncQueuePosition;
var
  I: Integer;
  LText: String;
begin
  FPlayQueueIdx := -1;
  LText := '';
  for I := 0 to High(FPlayQueue) do
    if FPlayQueue[I] = FResultJobId then
    begin
      FPlayQueueIdx := I;
      LText := IntToStr(I + 1) + ' / ' + IntToStr(Length(FPlayQueue));
      Break;
    end;
  if El('seat-position') <> nil then El('seat-position').textContent := LText;
end;

procedure TStudioLearnWorkbench.SyncStageScore;
var
  Host, Plot: TJSElement;
  Markup: String;
begin
  Host := El('seat-score');
  Plot := El('seat-notes');
  if (Host = nil) or (Plot = nil) then Exit;
  if (FActiveScore = nil) or (FActiveXRayJobId <> FResultJobId) or
     (FResultAudioSlot <> 'after') or (FResultPart > 6) then
  begin
    Host.setAttribute('hidden', '');
    Exit;
  end;
  if FStageMapScore <> FActiveScore then
  begin
    Markup := JobAttackMap(FActiveScore);
    Plot.innerHTML := Markup;
    FStageMapScore := FActiveScore;
    FStageMapVisible := Markup <> '';
  end;
  if FStageMapVisible then
  begin
    Host.removeAttribute('hidden');
    Host.setAttribute('data-part', IntToStr(FResultPart));
    SyncStageRange;
    SyncStageCursor;
  end
  else Host.setAttribute('hidden', '');
end;

procedure TStudioLearnWorkbench.SyncStageRange;
var
  Band: TJSHTMLElement;
  Span: Double;
begin
  Band := TJSHTMLElement(El('seat-range'));
  if Band = nil then Exit;
  Band.setAttribute('hidden', '');
  if (FLoopStart < 0) or (FLoopEnd <= FLoopStart) or (FActiveScore = nil) or
     (FActiveXRayJobId <> FResultJobId) or (FResultAudioSlot <> 'after') then Exit;
  { Audio may include a release tail beyond the last score event. Use the
    same duration as the attack plot and cursor, leaving the loop intact. }
  Span := JobRollSeconds(FActiveScore);
  if (Span <= 0) or (FLoopStart >= Span) then Exit;
  Band.style.setProperty('left', FormatFloat('0.0000', FLoopStart * 100 / Span) + '%');
  Band.style.setProperty('right', FormatFloat('0.0000', Max(0.0, 1.0 - FLoopEnd / Span) * 100) + '%');
  Band.removeAttribute('hidden');
end;

procedure TStudioLearnWorkbench.SyncStageCursor;
var
  Player: TJSHTMLAudioElement;
  Cursor: TJSHTMLInputElement;
  Span: Double;
begin
  if (not FStageMapVisible) or (FActiveXRayJobId <> FResultJobId) or
     (FResultAudioSlot <> 'after') or FDraggingMap then Exit;
  Player := AudioEl('learn-result-audio');
  Cursor := InputEl('seat-cursor');
  if (Player = nil) or (Cursor = nil) then Exit;
  Span := JobRollSeconds(FActiveScore);
  if Span <= 0 then Exit;
  Cursor.value := IntToStr(Round(Max(0.0, Min(1.0, Player.currentTime / Span)) * 10000));
  Cursor.setAttribute('aria-valuetext', FormatClock(Player.currentTime));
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
  if (FResultAudioSlot = 'orig') or (FResultAudioSlot = 'before') then
    LSub := FReferenceInfo
  else if (FResultPart = 6) and (FActiveMasterId <> '') then
    LSub := LSub + ' · Mastered';

  LArt1 := RenderWfcArt(LStyle + '|tag', LStyle, 'genre', LSum);
  LArt2 := RenderWfcArt(LStyle + '|tag', LStyle, 'genre', LSum);
  if El('stage-listen') <> nil then
  begin
    if FResultJobId = '' then El('stage-listen').setAttribute('hidden', '')
    else El('stage-listen').removeAttribute('hidden');
  end;
  if El('seat-title') <> nil then El('seat-title').textContent := LTitle;
  if El('seat-detail') <> nil then El('seat-detail').textContent := LSub;
  SyncQueuePosition;
  SyncStageScore;
  if El('np-art') <> nil then El('np-art').innerHTML := LArt1;
  if El('np-title') <> nil then El('np-title').textContent := LTitle;
  if El('np-sub') <> nil then El('np-sub').textContent := LSub;
  if El('tools-track-art') <> nil then El('tools-track-art').innerHTML := LArt2;
  if El('tools-track-title') <> nil then El('tools-track-title').textContent := LTitle;
  if El('tools-track-sub') <> nil then El('tools-track-sub').textContent := LSub;
  SyncXRaySongHeader;
end;

procedure TStudioLearnWorkbench.SeekResult(const AFraction: Double);
var
  Player: TJSHTMLAudioElement;
  Fraction: Double;
begin
  FIsSeeking := False;
  Player := AudioEl('learn-result-audio');
  if (Player = nil) or (FResultJobId = '') then Exit;
  Fraction := Max(0.0, Min(1.0, AFraction));
  { A deliberate scrub supersedes an automatic return to a bookmarked
    second, even in the interval between switching and loadedmetadata. }
  FPendingSeekSec := -1;
  FPendingSeekFrac := -1;
  if (Player.src <> '') and MediaDurationOk(Player.duration) then
  begin
    try
      Player.currentTime := Fraction * Player.duration;
    except
    end;
  end
  else
  begin
    FPendingSeekFrac := Fraction;
    if (Player.src = '') or (Player.error <> nil) then ToggleNowPlayingPlay;
  end;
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

function TStudioLearnWorkbench.PlayingTakeTime(const AJobId: String): Double;
var
  LAudio: TJSHTMLAudioElement;
begin
  Result := -1;
  if (AJobId <> FResultJobId) or (FResultAudioSlot <> 'after') then Exit;
  LAudio := AudioEl('learn-result-audio');
  if (LAudio <> nil) and not LAudio.paused and not LAudio.ended and MediaDurationOk(LAudio.duration) then
    Result := LAudio.currentTime;
end;

procedure TStudioLearnWorkbench.ToggleNowPlayingPlay;
var
  LAudio: TJSHTMLAudioElement;
  LTracks: TJSArray;
  LPreviewTime: Double;
begin
  LAudio := AudioEl('learn-result-audio');
  if LAudio = nil then Exit;
  if (FInpaintStudio <> nil) and ((FResultAudioSlot = 'after') or (FResultAudioSlot = '')) and
     (FPendingSeekFrac < 0) and (FPendingSeekSec < 0) then
  begin
    LPreviewTime := FInpaintStudio.PlayingMixerTime(FResultJobId);
    if LPreviewTime >= 0 then
    begin
      if MediaDurationOk(LAudio.duration) then LAudio.currentTime := Min(LPreviewTime, LAudio.duration)
      else FPendingSeekSec := LPreviewTime;
    end;
  end;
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
    SafePlayAudio(LAudio);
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
    SyncQueuePosition;
    ToggleNowPlayingPlay;
    Exit;
  end;

  ShowJobResult(LTarget, False, AAutoPlay);
end;

procedure TStudioLearnWorkbench.PlayRelativeQueue(const ADelta: Integer);
var
  LTracks: TJSArray;
  I, LNext, LIndex: Integer;
  LNow: Double;
begin
  { An album, even with just one match, is an intentional audition queue.
    Only a directly opened take has no queue. Respect active filters then. }
  if Length(FPlayQueue) = 0 then
  begin
    LTracks := GetCompletedTracks;
    LNow := TJSDate.now;
    for I := 0 to LTracks.length - 1 do
      if TrackMatchesSearch(TJSObject(LTracks[I]), FPlayerSearch, FPlayerFitFilter, FPlayerDateFilter, LNow) then
      begin
        LIndex := Length(FPlayQueue);
        SetLength(FPlayQueue, LIndex + 1);
        FPlayQueue[LIndex] := JStr(TJSObject(LTracks[I]), 'job_id');
      end;
  end;
  if Length(FPlayQueue) = 0 then
  begin
    ShowToast('No takes match these filters.');
    Exit;
  end;
  SyncQueuePosition;
  if (Length(FPlayQueue) = 1) and (FPlayQueueIdx = 0) then
  begin
    ShowToast('Only one take in this selection.');
    Exit;
  end;
  if FPlayQueueIdx < 0 then
  begin
    if ADelta < 0 then LNext := High(FPlayQueue) else LNext := 0;
  end
  else LNext := FPlayQueueIdx + ADelta;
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
  LNodes := document.querySelectorAll('#player-filter-bar .shelf-pill');
  for I := 0 to LNodes.length - 1 do
  begin
    LB := TJSElement(LNodes.item(I));
    if LB.getAttribute('data-shelf') = AShelf then
    begin
      LB.classList.add('active');
      LB.setAttribute('aria-selected', 'true');
      LB.setAttribute('tabindex', '0');
    end
    else
    begin
      LB.classList.remove('active');
      LB.setAttribute('aria-selected', 'false');
      LB.setAttribute('tabindex', '-1');
    end;
  end;
  DrawMusicLibrary;
end;

procedure TStudioLearnWorkbench.SetPlayerFiltersOpen(const AOpen: Boolean);
var
  LOptions, LToggle: TJSElement;
begin
  LOptions := El('player-filter-options');
  LToggle := El('btn-player-filters-toggle');
  if (LOptions = nil) or (LToggle = nil) then Exit;
  if AOpen then LOptions.removeAttribute('hidden')
  else LOptions.setAttribute('hidden', 'hidden');
  LToggle.setAttribute('aria-expanded', IfThen(AOpen, 'true', 'false'));
end;

procedure TStudioLearnWorkbench.SetPlayerFilters(const AFit, ADateFilter: String);
var
  LInp: TJSHTMLInputElement;
  LBtnClr, LCount, LToggle: TJSElement;
  LIsDay: Boolean;
  LActive: Integer;

  procedure UpdateGroup(const AAttribute, AValue: String);
  var
    LNodes: TJSNodeList;
    I: Integer;
    LB: TJSElement;
  begin
    LNodes := document.querySelectorAll('#player-filter-options [' + AAttribute + ']');
    for I := 0 to LNodes.length - 1 do
    begin
      LB := TJSElement(LNodes.item(I));
      LB.setAttribute('aria-pressed', IfThen(LB.getAttribute(AAttribute) = AValue, 'true', 'false'));
    end;
  end;

begin
  if (FPlayerFitFilter <> AFit) or (FPlayerDateFilter <> Trim(ADateFilter)) then
  begin
    FPlayQueue := nil;
    SyncQueuePosition;
  end;
  FPlayerFitFilter := AFit;
  FPlayerDateFilter := Trim(ADateFilter);
  UpdateGroup('data-player-fit', FPlayerFitFilter);
  UpdateGroup('data-player-date', FPlayerDateFilter);
  LIsDay := Pos('day:', FPlayerDateFilter) = 1;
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

  LActive := 0;
  if FPlayerFitFilter <> '' then Inc(LActive);
  if FPlayerDateFilter <> '' then Inc(LActive);
  LCount := El('player-filter-count');
  if LCount <> nil then LCount.textContent := IntToStr(LActive);
  LToggle := El('btn-player-filters-toggle');
  if LToggle <> nil then
  begin
    if LActive > 0 then LToggle.classList.add('has-active')
    else LToggle.classList.remove('has-active');
  end;
  LBtnClr := El('btn-player-filters-clear');
  if LBtnClr <> nil then
  begin
    if LActive > 0 then LBtnClr.removeAttribute('hidden')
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
  LAnyDisabled, LHarmOff, LGrooveOff, LMotifsOff, LEntriesOff, LDynOff, LMatch: Boolean;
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
  LEntriesOff := (InputEl(ALayerPrefix + 'entries') <> nil) and
    not InputEl(ALayerPrefix + 'entries').checked;
  LMatch := not (LGrooveOff or LMotifsOff) and
    (InputEl(ALayerPrefix + 'match') <> nil) and InputEl(ALayerPrefix + 'match').checked;
  if LAnyDisabled or LHarmOff or LGrooveOff or LMotifsOff or LEntriesOff or LDynOff or LMatch then
  begin
    if AMultiGraph = nil then
      AMultiGraph := TJSObject.new;
    if LAnyDisabled then
      AMultiGraph['enabled_parts'] := LParts;
    if LHarmOff then
      AMultiGraph['harmonic_clash_guard'] := False;
    if LGrooveOff then
      AMultiGraph['disable_learned_groove'] := True;
    if LEntriesOff then
      AMultiGraph['disable_learned_entries'] := True;
    if LMotifsOff then
      AMultiGraph['disable_learned_motifs'] := True;
    if LMatch then
      AMultiGraph['match_phrase_backing'] := True;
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
  LActive, LPhysicalStrings: Boolean;
begin
  LPhysicalStrings := (InputEl('reperf-phys-strings') = nil) or
    InputEl('reperf-phys-strings').checked;
  for I := 0 to 2 do
  begin
    LSel := SelectEl(CSelIds[I]);
    LInstId := '';
    if LSel <> nil then LInstId := Trim(LSel.value);
    TStudioToneRigModal.SanitizePickSeparation(LInstId, LPhysicalStrings,
      FReperfToneRigs[I]);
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
        if CanDoubleTrackGuitar(LInstId) and (FReperfToneRigs[I].DoubleTrack > 0) then
          LBadge := LBadge + ' · 2nd ' + IntToStr(Round(FReperfToneRigs[I].DoubleTrack * 100)) + '%';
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

procedure TStudioLearnWorkbench.OpenReperfToneRig(const ARole: Integer; const AStartFrame: Double);
const
  CSelIds: array[0..2] of String = ('reperf-bass', 'reperf-harmony', 'reperf-lead');
var
  LSel: TJSHTMLSelectElement;
  LInstId, LInstCaption, LJobId, LCueLabel: String;
  LRate: Double;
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
  LCueLabel := '';
  if AStartFrame >= 0 then
  begin
    if FActiveScore = nil then Exit;
    LRate := JNum(FActiveScore, 'sample_rate', 0);
    if LRate <= 0 then Exit;
    LCueLabel := 'From ' + FloatToStrF(AStartFrame / LRate, ffFixed, 12, 2) + ' s';
  end;
  PauseStagePlaybackIfPlaying;
  FToneRigModal.OpenForRole(ARole, LJobId, LInstId, LInstCaption, LPhysOn, LHarmOn,
    FReperfToneRigs[ARole], AStartFrame, LCueLabel);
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
      // Album detail keeps the library's selection but hides the shelf controls.
      if El('player-filter-bar') <> nil then El('player-filter-bar').setAttribute('hidden', 'hidden');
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
      ClearPlaybackJob;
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
  { The picker keeps its focused checkbox and scroll position. }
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
    LRow, LChoice, LInfo: TJSElement;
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

    LRow := document.createElement('div');
    LRow.className := 'bulk-pick-clip';
    LChoice := document.createElement('label');
    LChoice.className := 'bulk-clip-choice';
    LChk := TJSHTMLInputElement(document.createElement('input'));
    LChk.setAttribute('type', 'checkbox');
    LChk.setAttribute('aria-label', 'Select clip ' + LEnt.Title + ' ' + LRng);
    LChk.checked := LSel;
    Listen(LChk, 'change', procedure(AE: TJSEvent)
    begin
      ToggleItemInBulkBasket(LEnt);
    end);
    LChoice.appendChild(LChk);
    // Inline audition: hear a clip before adding it to the training set
    LPlay := TJSHTMLButtonElement(document.createElement('button'));
    LPlay.setAttribute('type', 'button');
    LPlay.className := 'clip-play-btn bulk-play-btn';
    LPlay.setAttribute('data-audition-key', 'clip:' + JStr(ACl, 'clip_id'));
    LPlay.setAttribute('aria-describedby', 'bulk-clip-name-' + LEnt.ClipId);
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
    LInfo := document.createElement('span');
    LInfo.className := 'bulk-pick-copy';
    LInfo.setAttribute('id', 'bulk-clip-name-' + LEnt.ClipId);
    LInfo.innerHTML :=
      '<strong>' + EscapeHtml(IfThen(LLab <> '', LLab, LRng)) + '</strong>' +
      '<span>' + IfThen(LLab <> '', EscapeHtml(LRng) + ' · ', '') + EscapeHtml(LDur) +
      IfThen(LTg <> '', ' · ' + EscapeHtml(LTg), '') + '</span>';
    LChoice.appendChild(LInfo);
    LRow.appendChild(LChoice);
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
    procedure ShowClips;
    var
      K: Integer;
    begin
      LChv.setAttribute('aria-expanded', IfThen(LExp, 'true', 'false'));
      LChv.innerHTML := IfThen(LExp, SvgIcon('chevron-down'), SvgIcon('chevron-right'));
      if LExp then
      begin
        LGrp.classList.add('is-expanded');
        if LCList = nil then
        begin
          LCList := document.createElement('div');
          LCList.className := 'source-children';
          for K := 0 to AChildClips.length - 1 do
            AppendBulkClipRow(LCList, TJSObject(AChildClips[K]));
          LGrp.appendChild(LCList);
        end;
        LCList.removeAttribute('hidden');
      end
      else
      begin
        LGrp.classList.remove('is-expanded');
        if LCList <> nil then LCList.setAttribute('hidden', 'hidden');
      end;
    end;
    procedure ToggleClips(AE: TJSEvent);
    begin
      LExp := not LExp;
      FBulkExpandedSources[LId] := LExp;
      ShowClips;
    end;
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
    LGrp.className := 'source-group bulk-source-group';

    LHd := document.createElement('div');
    LHd.className := 'bulk-parent-row';

    LSrcPlay := TJSHTMLButtonElement(document.createElement('button'));
    LSrcPlay.setAttribute('type', 'button');
    LSrcPlay.className := 'clip-play-btn source-play-btn bulk-play-btn';
    LSrcPlay.setAttribute('data-audition-key', 'source:' + LId);
    LSrcPlay.setAttribute('aria-describedby', 'bulk-song-name-' + LId);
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
    LWholeLbl.className := 'bulk-whole-pill';
    LWholeChk := TJSHTMLInputElement(document.createElement('input'));
    LWholeChk.setAttribute('type', 'checkbox');
    LWholeChk.setAttribute('aria-label', 'Select full song ' + LDisp);
    LWholeChk.checked := LWholeSel;
    Listen(LWholeChk, 'change', procedure(AE: TJSEvent)
    begin
      ToggleItemInBulkBasket(LEnt);
    end);
    LWholeLbl.appendChild(LWholeChk);
    LWholeLbl.appendChild(document.createTextNode(' Full song'));
    LHd.appendChild(LWholeLbl);

    LInfo := document.createElement('div');
    LInfo.className := 'bulk-parent-info';
    LInfo.setAttribute('id', 'bulk-song-name-' + LId);
    LInfo.innerHTML :=
      '<div class="source-parent-title"><span class="cat-badge">' + EscapeHtml(LColName) + '</span> ' +
      '<span class="source-title-text">' + EscapeHtml(LDisp) + '</span>' +
      IfThen(LClipPill <> '', ' <span class="clip-count-pill">' + EscapeHtml(LClipPill) + '</span>', '') +
      '</div>' +
      '<div class="source-parent-meta">' + FormatClock(JNum(AEntry, 'duration_ms', 0) / 1000.0) + '</div>';
    LHd.appendChild(LInfo);
    LGrp.appendChild(LHd);

    if AChildClips.length > 0 then
    begin
      LCList := nil;
      LChv := document.createElement('button');
      LChv.setAttribute('type', 'button');
      LChv.setAttribute('aria-label', 'Clips for ' + LDisp);
      LChv.className := 'source-chevron-btn';
      Listen(LChv, 'click', @ToggleClips);
      Listen(LInfo, 'click', @ToggleClips);
      LHd.appendChild(LChv);
      ShowClips;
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
    LChip.setAttribute('aria-pressed', IfThen(FBulkPickerCollection = '', 'true', 'false'));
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
      LChip.setAttribute('aria-pressed', IfThen(FBulkPickerCollection = LCol, 'true', 'false'));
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
    LSelectAllBtn.textContent := 'Add matching clips (' + IntToStr(LVisibleClipCount) + ')';
    LSelectAllBtn.disabled := (LVisibleClipCount = 0);
  end;
  // Reflect any active audition on freshly rendered play buttons
  SyncSlicerAuditionUI;

  if LShown = 0 then
    if (LQ <> '') or (FBulkPickerCollection <> '') then
      LHost.innerHTML := '<p class="muted">No matches. Try another search or collection.</p>'
    else
      LHost.innerHTML := '<p class="muted">Add a recording in Samples to start learning.</p>';
end;

procedure TStudioLearnWorkbench.DrawBulkBasket;
var
  LHost: TJSElement;
  I: Integer;
  LIsBatch: Boolean;
  LCta: String;
  LSliders: array of TJSHTMLInputElement;
  LShares: array of TJSElement;
  procedure RefreshWeights;
  var
    K, LTotal, LWeight, LPct: Integer;
  begin
    { Keep existing range inputs alive throughout a drag or keyboard edit. }
    LTotal := 0;
    for K := 0 to High(FBulkBasket) do
      Inc(LTotal, Max(1, FBulkBasket[K].Influence));
    for K := 0 to High(FBulkBasket) do
    begin
      LWeight := Max(1, FBulkBasket[K].Influence);
      LPct := Round((LWeight / LTotal) * 100.0);
      LShares[K].textContent := IntToStr(LWeight) + ' · ' + IntToStr(LPct) + '%';
      LSliders[K].setAttribute('aria-valuetext', IntToStr(LWeight) + ' of 16, ' +
        IntToStr(LPct) + '% of total weight');
    end;
  end;
  procedure RenderBasketRow(const AIdx: Integer);
  var
    LRow, LTop, LMeta, LWeightRow: TJSElement;
    LSlider: TJSHTMLInputElement;
    LRmBtn: TJSHTMLButtonElement;
    LEnt: TQueueEntry;
    LRng: String;
  begin
    LEnt := FBulkBasket[AIdx];
    if LEnt.WholeTrack then LRng := 'Full song'
    else LRng := FormatClock(LEnt.StartFrame / Max(1, LEnt.SampleRate)) + ' → ' +
      FormatClock(LEnt.EndFrame / Max(1, LEnt.SampleRate));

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
    LRmBtn.setAttribute('aria-label', 'Remove ' + LEnt.Title + ', ' + LRng + ' from selection');
    LRmBtn.setAttribute('id', 'bulk-remove-' + IntToStr(AIdx));
    LRmBtn.innerHTML := SvgIcon('close');
    Listen(LRmBtn, 'click', procedure(AE: TJSEvent)
    var
      K: Integer;
      LNext: TJSElement;
    begin
      for K := AIdx to High(FBulkBasket) - 1 do
        FBulkBasket[K] := FBulkBasket[K + 1];
      SetLength(FBulkBasket, Length(FBulkBasket) - 1);
      DrawBulkSourcePicker;
      DrawBulkBasket;
      if Length(FBulkBasket) = 0 then
        LNext := El('bulk-picker-search')
      else
        LNext := El('bulk-remove-' + IntToStr(Min(AIdx, High(FBulkBasket))));
      if LNext <> nil then TJSHTMLElement(LNext).focus;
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
      LSlider.setAttribute('aria-label', 'Weight for ' + LEnt.Title + ', ' + LRng);
      LSlider.value := IntToStr(Max(1, Min(16, LEnt.Influence)));
      LSliders[AIdx] := LSlider;
      Listen(LSlider, 'input', procedure(AE: TJSEvent)
      begin
        FBulkBasket[AIdx].Influence := Max(1, Min(16, StrToIntDef(TJSHTMLInputElement(AE.currentTarget).value, 4)));
        RefreshWeights;
      end);
      LWeightRow.appendChild(LSlider);
      LMeta := document.createElement('strong');
      LMeta.className := 'bulk-weight-pct';
      LShares[AIdx] := LMeta;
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
  if El('bulk-basket-title') <> nil then
    El('bulk-basket-title').textContent := IfThen(LIsBatch, 'Selected sources', 'Source weights');
  if El('bulk-learn-cta-text') <> nil then
  begin
    LCta := 'Learn and generate';
    if LIsBatch and (Length(FBulkBasket) > 1) then
      LCta := LCta + ' ' + IntToStr(Length(FBulkBasket)) + ' tracks';
    El('bulk-learn-cta-text').textContent := LCta;
  end;
  if El('btn-bulk-learn-start') <> nil then
    TJSHTMLButtonElement(El('btn-bulk-learn-start')).disabled := (Length(FBulkBasket) = 0);
  if El('btn-bulk-clear-all') <> nil then
    TJSHTMLButtonElement(El('btn-bulk-clear-all')).disabled := (Length(FBulkBasket) = 0);
  if InputEl('bulk-style-name') <> nil then
  begin
    if LIsBatch and (Length(FBulkBasket) > 1) then
      InputEl('bulk-style-name').placeholder := 'Use each source name'
    else if Length(FBulkBasket) > 0 then
      InputEl('bulk-style-name').placeholder := SuggestAutoSaveStyleName(FBulkBasket)
    else
      InputEl('bulk-style-name').placeholder := 'Use the source name';
  end;

  LHost := El('bulk-basket-list');
  if LHost = nil then Exit;
  LHost.innerHTML := '';
  if Length(FBulkBasket) = 0 then
  begin
    LHost.innerHTML := '<p class="muted">Select a full song or a clip to get started.</p>';
    Exit;
  end;

  if not LIsBatch then
  begin
    SetLength(LSliders, Length(FBulkBasket));
    SetLength(LShares, Length(FBulkBasket));
  end;
  for I := 0 to High(FBulkBasket) do
    RenderBasketRow(I);
  if not LIsBatch then RefreshWeights;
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
    True, LItemName, False, True);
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
    ShowToast('Select a full song or a clip to get started.', True);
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

procedure TStudioLearnWorkbench.BindPhraseMatch(const APrefix: String);
var
  LMatch, LGroove, LMotifs, LEntries: TJSHTMLInputElement;
  LSync: TLearnEventProc;
begin
  LMatch := InputEl(APrefix + 'match');
  LEntries := InputEl(APrefix + 'entries');
  LGroove := InputEl(APrefix + 'groove');
  LMotifs := InputEl(APrefix + 'motifs');
  if (LMatch = nil) or (LGroove = nil) or (LMotifs = nil) then Exit;
  LSync := procedure(AE: TJSEvent)
    begin
      if LEntries <> nil then LEntries.disabled := not LGroove.checked;
      LMatch.disabled := not (LGroove.checked and LMotifs.checked);
      if LMatch.disabled then LMatch.checked := False;
    end;
  Listen(LGroove, 'change', LSync);
  Listen(LMotifs, 'change', LSync);
  LSync(nil);
end;

procedure TStudioLearnWorkbench.BindMonitor;
const
  StorageKey = 'pythian_studio_listening_v1';
  { Front to back when a picker covers another playback surface. }
  Layers: array[0..5] of String = ('clip-xray-backdrop', 'drum-rig-modal',
    'tone-rig-modal', 'inst-picker-modal', 'studio-tools-drawer', 'now-playing-dock');
var
  LSlider: TJSHTMLInputElement;
  LMute, LPanel, LOutput, LLayer: TJSElement;
  LOpenMic: TJSHTMLAudioElement;
  LObserver: TJSMutationObserver;
  LOptions: TJSObject;
  LSaved, LLevel, LLastNative, K: Integer;
  LMuted, LApplying: Boolean;
  LMediaEvent: TLearnEventProc;

  procedure PlaceMonitor;
  var
    I: Integer;
    LHost, LSurface, LFocus: TJSElement;
  begin
    LHost := nil;
    for I := Low(Layers) to High(Layers) do
    begin
      LSurface := El(Layers[I]);
      if (LSurface = nil) or LSurface.hasAttribute('hidden') then Continue;
      LHost := LSurface.querySelector('.audition-monitor-slot, #monitor-tools');
      if LHost <> nil then Break;
    end;
    if LHost = nil then LHost := El('monitor-home');
    if (LHost = nil) or (LPanel.parentElement = LHost) then Exit;
    LFocus := document.activeElement;
    if isFunction(TJSObject(LHost)['moveBefore']) then
      TMonitorHost(LHost).moveBefore(LPanel, nil)
    else
      LHost.appendChild(LPanel);
    if ((LFocus = LSlider) or (LFocus = LMute)) and (document.activeElement <> LFocus) then
      TJSHTMLElement(LFocus).focus;
  end;

  procedure UpdateReadout;
  var
    I: Integer;
    LMedia: TJSNodeList;
    LItem: TJSHTMLMediaElement;
    LValue, LMessage: String;
    LDevice: Boolean;
  begin
    LValue := IntToStr(IfThen(LMuted, 0, LLevel));
    LDevice := False;
    if not LMuted then
    begin
      LMedia := document.querySelectorAll('audio, video');
      for I := 0 to LMedia.length - 1 do
      begin
        LItem := TJSHTMLMediaElement(LMedia.item(I));
        if not LItem.paused and not LItem.ended and
           (Abs(TMonitorMedia(LItem).volume - MonitorLevel) > 0.005) then
        begin
          LDevice := True;
          Break;
        end;
      end;
    end;
    if LDevice then
    begin
      LOutput.textContent := 'Device';
      LOutput.setAttribute('data-device-limited', 'true');
      LMessage := 'Use device volume for this audio. Synthesized previews are at ' +
        LValue + ' percent. Mute still works.';
    end
    else
    begin
      LOutput.textContent := LValue + '%';
      LOutput.removeAttribute('data-device-limited');
      LMessage := LValue + ' percent';
    end;
    LOutput.setAttribute('title', LMessage);
    LSlider.setAttribute('aria-valuetext', LMessage);
  end;

  procedure SetMediaLevel(const AItem: TMonitorMedia);
  begin
    AItem.muted := LMuted;
    try AItem.volume := MonitorLevel; except end;
  end;

  procedure ApplyLevel(const ASave: Boolean);
  var
    I, LValue: Integer;
    LMedia: TJSNodeList;
    LMessage: String;
  begin
    LValue := LLevel;
    if LMuted then LValue := 0;
    SetMonitorLevel(LValue / 100.0);
    LSlider.value := IntToStr(LValue);
    LSlider.style.setProperty('--listening-level', IntToStr(LValue) + '%');
    LMute.setAttribute('aria-pressed', IfThen(LMuted, 'true', 'false'));
    LMessage := IfThen(LMuted, 'Unmute playback', 'Mute playback');
    LMute.setAttribute('aria-label', LMessage);
    LMute.setAttribute('title', LMessage);
    LApplying := True;
    try
      LMedia := document.querySelectorAll('audio, video');
      for I := 0 to LMedia.length - 1 do
        SetMediaLevel(TMonitorMedia(LMedia.item(I)));
      { Native volumechange events can arrive after this entire update. }
      if LOpenMic <> nil then
        LLastNative := Round(TMonitorMedia(LOpenMic).volume * 100.0);
    finally
      LApplying := False;
    end;
    UpdateReadout;
    if ASave then
      try
        window.localStorage.setItem(StorageKey, IntToStr(IfThen(LMuted, -LLevel, LLevel)));
      except
        { A private browsing session may deny persistence. }
      end;
  end;
begin
  LSlider := InputEl('monitor-volume');
  LMute := El('btn-monitor-mute');
  LPanel := El('studio-monitor');
  LOutput := El('monitor-value');
  if (LSlider = nil) or (LMute = nil) or (LPanel = nil) or (LOutput = nil) then Exit;
  LOpenMic := AudioEl('openmic-audio-player');
  LSaved := 100;
  try
    LSaved := StrToIntDef(String(window.localStorage.getItem(StorageKey)), 100);
  except
  end;
  if (LSaved < -100) or (LSaved > 100) or (LSaved = 0) then LSaved := 100;
  LLevel := Abs(LSaved);
  LMuted := LSaved < 0;
  ApplyLevel(False);
  Listen(LSlider, 'input', procedure(AE: TJSEvent)
  var
    LValue: Integer;
  begin
    LValue := Max(0, Min(100, StrToIntDef(LSlider.value, 0)));
    LMuted := LValue = 0;
    if not LMuted then LLevel := LValue;
    ApplyLevel(True);
  end);
  Listen(LMute, 'click', procedure(AE: TJSEvent)
  begin
    LMuted := not LMuted;
    ApplyLevel(True);
  end);
  Listen(LOpenMic, 'volumechange', procedure(AE: TJSEvent)
  var
    LValue: Integer;
    LNativeMuted: Boolean;
  begin
    if LApplying then Exit;
    LValue := Round(TMonitorMedia(LOpenMic).volume * 100.0);
    LNativeMuted := TMonitorMedia(LOpenMic).muted;
    if (LValue = LLastNative) and (LMuted = LNativeMuted) then Exit;
    LMuted := LNativeMuted;
    if LValue <> LLastNative then
    begin
      if LValue = 0 then LMuted := True
      else LLevel := LValue;
    end;
    ApplyLevel(True);
  end);
  LMediaEvent := procedure(AE: TJSEvent)
  var
    LPlaying: TJSHTMLMediaElement;
  begin
    LPlaying := TJSHTMLMediaElement(AE.target);
    { A queued play event can arrive after a newer source has paused it. }
    if (LPlaying = nil) or LPlaying.paused then Exit;
    SetMediaLevel(TMonitorMedia(LPlaying));
    PauseOtherPlayback(nil, LPlaying);
    UpdateReadout;
  end;
  document.addEventListener('play', JSValue(LMediaEvent), True);
  LMediaEvent := procedure(AE: TJSEvent) begin UpdateReadout; end;
  document.addEventListener('pause', JSValue(LMediaEvent), True);
  document.addEventListener('ended', JSValue(LMediaEvent), True);

  LObserver := TJSMutationObserver.new(
    procedure(AMutations: TJSMutationRecordArray; AObserver: TJSMutationObserver)
    begin
      PlaceMonitor;
    end);
  LOptions := TJSObject.new;
  LOptions['attributes'] := True;
  LOptions['attributeFilter'] := TJSArray.new('hidden');
  for K := Low(Layers) to High(Layers) do
  begin
    LLayer := El(Layers[K]);
    if LLayer <> nil then LObserver.observe(LLayer, LOptions);
  end;
  PlaceMonitor;
end;

procedure TStudioLearnWorkbench.BindUI;
var
  LNodes: TJSNodeList;
  I: Integer;
  LVisibilityGuard: TLearnEventProc;
  procedure NavigateTabs(const AE: TJSEvent; const AAttribute: String);
  var
    LTab, LNext: TJSElement;
  begin
    LTab := TJSElement(AE.target);
    if not LTab.hasAttribute(AAttribute) then Exit;
    case TJSKeyboardEvent(AE).key of
      'ArrowLeft':
        begin
          LNext := LTab.previousElementSibling;
          if LNext = nil then LNext := LTab.parentElement.lastElementChild;
        end;
      'ArrowRight':
        begin
          LNext := LTab.nextElementSibling;
          if LNext = nil then LNext := LTab.parentElement.firstElementChild;
        end;
      'Home': LNext := LTab.parentElement.firstElementChild;
      'End': LNext := LTab.parentElement.lastElementChild;
    else
      Exit;
    end;
    AE.preventDefault;
    if AAttribute = 'data-shelf' then SetPlayerShelf(LNext.getAttribute(AAttribute))
    else SwitchToolTab(LNext.getAttribute(AAttribute));
    TJSHTMLElement(LNext).focus;
  end;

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
    RememberSlice;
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
  BindMonitor;
  BindPhraseMatch('learn-layer-');
  BindPhraseMatch('style-layer-');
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
  Listen(El('style-gen-returns'), 'change', procedure(AE: TJSEvent)
  begin
    InputEl('style-gen-bar').disabled :=
      (SelectEl('style-gen-returns').value <> 'pin') and
      (SelectEl('style-gen-returns').value <> 'vary-pin');
  end);
  Listen(El('learn-pop-returns'), 'change', procedure(AE: TJSEvent)
  begin
    InputEl('learn-pop-bar').disabled :=
      (SelectEl('learn-pop-returns').value <> 'pin') and
      (SelectEl('learn-pop-returns').value <> 'vary-pin');
  end);
  Listen(El('xray-opening'), 'click', procedure(AE: TJSEvent)
  var
    LTarget: TJSElement;
    LValue: String;
    LStep: Integer;
  begin
    if AE.target = nil then Exit;
    LTarget := TJSElement(AE.target);
    if LTarget.hasAttribute('data-hook-edit') then
    begin
      if StageHookEdit(StrToIntDef(LTarget.getAttribute('data-hook-edit'), -1),
        LTarget.getAttribute('data-job'), LTarget.getAttribute('data-plan')) then
        TJSHTMLElement(El('regen-card')).scrollIntoView(True)
      else ShowToast('This passage has changed. Open its performance again.', True);
      Exit;
    end;
    if LTarget.hasAttribute('data-return') then
    begin
      LValue := LTarget.getAttribute('data-return');
      LStep := StrToIntDef(LValue, -2);
      if not StageOpeningReturn(LValue,
        LTarget.getAttribute('data-answer') = 'backed') then Exit;
      if LStep > 0 then LValue := 'require a return at bar ' + LValue
      else LValue := LTarget.textContent;
      El('opening-next').textContent := 'Staged for Styles · ' + LValue +
        '. Review the opening settings before generating.';
      Exit;
    end;
    if not LTarget.hasAttribute('data-end') then Exit;
    LValue := LTarget.getAttribute('data-end');
    LStep := StrToIntDef(LValue, -1);
    if (LStep < 0) or (LStep > 16) then Exit;
    if LStep = 0 then
    begin
      SelectEl('style-gen-returns').value := 'auto';
      InputEl('style-gen-bar').disabled := True;
    end;
    InputEl('style-gen-hook').checked := LStep > 0;
    InputEl('style-gen-wait').checked := LStep > 0;
    SelectEl('style-gen-boundary').value := LValue;
    El('opening-next').textContent := IfThen(LStep > 0,
      'Staged for Styles · drums wait ' + LValue + ' eighths. Review Opening and guitar replies before you generate.',
      'Automatic style generation restored. Saved style locks still apply.');
  end);
  Listen(El('xray-wfc-card'), 'click', procedure(AE: TJSEvent) begin OpenSongXRay(FResultJobId); end);
  Listen(El('btn-stage-open-inpaint'), 'click', procedure(AE: TJSEvent) begin OpenSongInpaint(FResultJobId); end);
  Listen(El('btn-np-stems'), 'click', procedure(AE: TJSEvent)
  begin
    SetToolsOpen(not (FToolsOpen and (FActiveToolTab = 'stems')), 'stems');
  end);
  Listen(El('btn-np-inpaint'), 'click', procedure(AE: TJSEvent) begin OpenSongInpaint(FResultJobId, True); end);
  Listen(El('btn-np-xray'), 'click', procedure(AE: TJSEvent) begin OpenSongXRay(FResultJobId); end);
  Listen(El('btn-xray-back'), 'click', procedure(AE: TJSEvent)
  var
    Cue: Double;
    Player: TJSHTMLAudioElement;
  begin
    Cue := -1;
    if FInpaintStudio <> nil then Cue := FInpaintStudio.MixerCue(FResultJobId);
    SwitchStageMode('learned');
    if (Cue < 0) or ((FResultAudioSlot <> 'after') and (FResultAudioSlot <> '')) then Exit;
    Player := AudioEl('learn-result-audio');
    if (FResultAudioSlot = '') or (Player = nil) or (Player.src = '') then
    begin
      FPendingSeekSec := Cue;
      PlayResultPart(6, False);
    end
    else if MediaDurationOk(Player.duration) then Player.currentTime := Min(Cue, Player.duration)
    else FPendingSeekSec := Cue;
  end);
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
      ShowToast('All matching clips are already selected.')
    else
      ShowToast('Added ' + IntToStr(LAdded) + IfThen(LAdded = 1, ' clip.', ' clips.'));
  end);
  Listen(El('bulk-mode-unified'), 'change', procedure(AE: TJSEvent) begin DrawBulkBasket; end);
  Listen(El('bulk-mode-batch'), 'change', procedure(AE: TJSEvent) begin DrawBulkBasket; end);
  Listen(El('btn-bulk-learn-start'), 'click', procedure(AE: TJSEvent) begin StartBulkStyleLearn; end);

  // Library search, view tabs and optional filters
  Listen(El('player-search-input'), 'input', procedure(AE: TJSEvent)
  begin
    FPlayQueue := nil;
    SyncQueuePosition;
    FPlayerSearch := InputEl('player-search-input').value;
    DrawMusicLibrary;
  end);
  Listen(El('btn-player-search-clear'), 'click', procedure(AE: TJSEvent)
  begin
    FPlayQueue := nil;
    SyncQueuePosition;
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
    FPlayQueue := nil;
    SyncQueuePosition;
    FPlayerSearch := '';
    if InputEl('player-search-input') <> nil then InputEl('player-search-input').value := '';
    SetPlayerFilters('', '');
    if InputEl('player-search-input') <> nil then InputEl('player-search-input').focus;
  end);
  Listen(El('btn-player-filters-toggle'), 'click', procedure(AE: TJSEvent)
  begin
    SetPlayerFiltersOpen(TJSElement(AE.currentTarget).getAttribute('aria-expanded') <> 'true');
  end);
  Listen(El('btn-player-filters-clear'), 'click', procedure(AE: TJSEvent)
  begin
    SetPlayerFilters('', '');
    TJSHTMLElement(El('btn-player-filters-toggle')).focus;
  end);
  Listen(El('player-filter-bar'), 'keydown', procedure(AE: TJSEvent)
  var
    LKey: String;
  begin
    LKey := TJSKeyboardEvent(AE).key;
    if (LKey = 'Escape') and not El('player-filter-options').hasAttribute('hidden') then
    begin
      AE.preventDefault;
      AE.stopPropagation;
      SetPlayerFiltersOpen(False);
      TJSHTMLElement(El('btn-player-filters-toggle')).focus;
      Exit;
    end;
    NavigateTabs(AE, 'data-shelf');
  end);

  LNodes := document.querySelectorAll('#player-filter-bar .shelf-pill');
  for I := 0 to LNodes.length - 1 do
    Listen(TJSElement(LNodes.item(I)), 'click', procedure(AE: TJSEvent)
    begin
      SetPlayerShelf(TJSElement(AE.currentTarget).getAttribute('data-shelf'));
    end);

  LNodes := document.querySelectorAll('#player-filter-options [data-player-fit]');
  for I := 0 to LNodes.length - 1 do
    Listen(TJSElement(LNodes.item(I)), 'click', procedure(AE: TJSEvent)
    begin
      SetPlayerFilters(TJSElement(AE.currentTarget).getAttribute('data-player-fit'), FPlayerDateFilter);
    end);

  LNodes := document.querySelectorAll('#player-filter-options [data-player-date]');
  for I := 0 to LNodes.length - 1 do
    Listen(TJSElement(LNodes.item(I)), 'click', procedure(AE: TJSEvent)
    begin
      SetPlayerFilters(FPlayerFitFilter, TJSElement(AE.currentTarget).getAttribute('data-player-date'));
    end);

  Listen(El('player-date-input'), 'change', procedure(AE: TJSEvent)
  var
    LDay: String;
  begin
    LDay := Trim(InputEl('player-date-input').value);
    if LDay <> '' then
      SetPlayerFilters(FPlayerFitFilter, 'day:' + LDay)
    else
      SetPlayerFilters(FPlayerFitFilter, '');
  end);
  Listen(El('btn-player-date-clear'), 'click', procedure(AE: TJSEvent)
  begin
    SetPlayerFilters(FPlayerFitFilter, '');
    InputEl('player-date-input').focus;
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
  Listen(El('seat-review'), 'click', procedure(AE: TJSEvent) begin SetToolsOpen(True, 'organize'); end);
  Listen(El('seat-compare'), 'click', procedure(AE: TJSEvent) begin SetToolsOpen(True, 'stems'); end);
  Listen(El('seat-cursor'), 'input', procedure(AE: TJSEvent) begin FDraggingMap := True; end);
  Listen(El('seat-cursor'), 'pointercancel', procedure(AE: TJSEvent) begin FDraggingMap := False; SyncStageCursor; end);
  Listen(El('seat-cursor'), 'change', procedure(AE: TJSEvent)
  var
    Sec: Double;
  begin
    FDraggingMap := False;
    if (FActiveScore = nil) or (FActiveXRayJobId <> FResultJobId) or
       (ActiveXRayTargetId <> FResultJobId) or (FResultAudioSlot <> 'after') then Exit;
    Sec := StrToIntDef(InputEl('seat-cursor').value, 0) * JobRollSeconds(FActiveScore) / 10000;
    HandleVoxelSeek(Sec);
  end);
  Listen(El('btn-np-prev'), 'click', procedure(AE: TJSEvent) begin PlayRelativeQueue(-1); end);
  Listen(El('btn-np-next'), 'click', procedure(AE: TJSEvent) begin PlayRelativeQueue(1); end);
  Listen(El('btn-np-info'), 'click', procedure(AE: TJSEvent)
  begin
    SetToolsOpen(not (FToolsOpen and (FActiveToolTab = 'organize')), 'organize');
  end);
  Listen(El('btn-close-tools'), 'click', procedure(AE: TJSEvent) begin SetToolsOpen(False); end);
  Listen(El('studio-tools-backdrop'), 'click', procedure(AE: TJSEvent) begin SetToolsOpen(False); end);

  Listen(El('tools-subtabs'), 'keydown', procedure(AE: TJSEvent)
  begin
    NavigateTabs(AE, 'data-tool-tab');
  end);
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

  Listen(El('btn-loop-start'), 'click', procedure(AE: TJSEvent) begin MarkPhraseLoop(False); end);
  Listen(El('btn-loop-end'), 'click', procedure(AE: TJSEvent) begin MarkPhraseLoop(True); end);
  Listen(El('btn-mixer-loop-clear'), 'click', procedure(AE: TJSEvent)
  begin
    if (FInpaintStudio = nil) or (FInpaintStudio.ActiveJobId <> FResultJobId) then Exit;
    ClearPhraseLoop;
  end);
  Listen(El('btn-loop-clear'), 'click', procedure(AE: TJSEvent) begin ClearPhraseLoop; end);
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
    else if (FResultAudioSlot <> 'orig') and (FResultAudioSlot <> 'before') and
      (TrackDurationSeconds(FindJobById(FResultJobId)) > 0) then
    begin
      // Not loaded yet: preview the target time against the known track length
      LPos := (StrToFloatDef(InputEl('np-seek').value, 0) / 1000.0) * TrackDurationSeconds(FindJobById(FResultJobId));
      if El('np-time-cur') <> nil then El('np-time-cur').textContent := FormatClock(LPos);
    end;
  end);
  Listen(El('np-seek'), 'change', procedure(AE: TJSEvent)
  begin
    SeekResult(StrToFloatDef(InputEl('np-seek').value, 0) / 1000.0);
  end);

  Listen(El('learn-result-audio'), 'play', procedure(AE: TJSEvent)
  begin
    if FInpaintStudio <> nil then FInpaintStudio.FollowPlayingTake;
    PauseSlicerAuditionIfPlaying;
    SyncPlayingUI;
  end);
  Listen(El('learn-result-audio'), 'pause', procedure(AE: TJSEvent)
  begin
    SyncPlayingUI;
    CaptureWorkspace;
  end);
  Listen(El('learn-result-audio'), 'seeked', procedure(AE: TJSEvent) begin CaptureWorkspace; end);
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
    FWorkspaceLoading := nil;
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
        LTargetSec := Max(0.0, Min(LAudio.duration, FPendingSeekSec));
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
      if (FActiveScore <> nil) and (FActiveXRayJobId = FResultJobId) and
         (FResultAudioSlot = 'after') and (JobRollSeconds(FActiveScore) > 0) then
        DrawActiveRoll(LAudio.currentTime / JobRollSeconds(FActiveScore));
    end;
    SyncPlayingUI;
  end);
  BindRollAttacks;
  Listen(El('learn-result-audio'), 'timeupdate', procedure(AE: TJSEvent)
  var
    LAudio: TJSHTMLAudioElement;
  begin
    LAudio := AudioEl('learn-result-audio');
    if (LAudio = nil) or FIsSeeking then Exit;
    if FLoopEnd > 0 then RepeatPhrase(False);
    if TJSDate.now - FWorkspaceTick >= 5000 then
    begin
      FWorkspaceTick := TJSDate.now;
      CaptureWorkspace;
    end;
    SyncStageCursor;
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
    if RepeatPhrase(True) then Exit;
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

  Listen(El('workspace-retry'), 'click', procedure(AE: TJSEvent) begin ResumeConnection; end);
  Listen(window, 'offline', procedure(AE: TJSEvent)
  begin
    RememberSlice;
    if FInpaintStudio <> nil then FInpaintStudio.PersistDrafts;
    CaptureWorkspace;
    Inc(FJobsLoadSeq);
    Inc(FJobPollSeq);
    window.clearTimeout(FPollTimer);
    ConnectionLost;
  end);
  Listen(window, 'online', procedure(AE: TJSEvent) begin ResumeConnection; end);
  Listen(window, 'pageshow', procedure(AE: TJSEvent)
  begin
    if TJSObject(AE)['persisted'] = True then ResumeConnection;
  end);
  // Resume active background job polling immediately when mobile tab returns to foreground
  Listen(window, 'pagehide', procedure(AE: TJSEvent)
  begin
    RememberSlice;
    if FInpaintStudio <> nil then FInpaintStudio.PersistDrafts;
    CaptureWorkspace;
  end);
  LVisibilityGuard := procedure(AE: TJSEvent)
  begin
    if document.hidden then
    begin
      RememberSlice;
      if FInpaintStudio <> nil then FInpaintStudio.PersistDrafts;
      CaptureWorkspace;
    end
    else if FOnline or FConnectionLost then ResumeConnection;
  end;
  document.addEventListener('visibilitychange', JSValue(LVisibilityGuard), False);

  // Close the Clip Slicer (stops its audition) to return focus to Source Media
  Listen(El('btn-slicer-close'), 'click', procedure(AE: TJSEvent) begin CloseSlicer; end);

  Listen(El('slicer-clip-label'), 'input', procedure(AE: TJSEvent) begin RememberSlice; end);
  Listen(El('slicer-tags'), 'input', procedure(AE: TJSEvent) begin RememberSlice; end);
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
  begin
    if FResultJobId <> '' then PlayResultPart(8, True);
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
         (LTag = 'A') or (LTag = 'SUMMARY') or (LTarget.getAttribute('contenteditable') = 'true') or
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
    else if not FToolsOpen and (El('tab-library') <> nil) and (not El('tab-library').hasAttribute('hidden')) and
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
  Listen(El('btn-cmp-orig'), 'click', procedure(AE: TJSEvent) begin PlayCompareSlot('orig', True); end);
  Listen(El('btn-cmp-before'), 'click', procedure(AE: TJSEvent) begin PlayCompareSlot('before', True); end);
  Listen(El('btn-cmp-after'), 'click', procedure(AE: TJSEvent) begin PlayCompareSlot('after', True); end);

  // Re-Perform, Pedalboard Tone Rig Modal & Passage Re-Solve
  Listen(El('btn-reperform'), 'click', procedure(AE: TJSEvent) begin StartReperform; end);
  Listen(El('btn-reperf-note-length'), 'click',
    procedure(AE: TJSEvent) begin StartNoteLengthReperform; end);
  Listen(El('reperf-note-length-bass'), 'input',
    procedure(AE: TJSEvent) begin SyncReperformNoteLengths; end);
  Listen(El('reperf-note-length-harmony'), 'input',
    procedure(AE: TJSEvent) begin SyncReperformNoteLengths; end);
  Listen(El('reperf-note-length-lead'), 'input',
    procedure(AE: TJSEvent) begin SyncReperformNoteLengths; end);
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
  FInpaintStudio.PlaybackClock := @PlayingTakeTime;
  FCollabPanel := TStudioCollabPanel.Create(@XRayApiFetch,
    @HandleCollabOpenJob, @HandleInpaintToast);
  FCollabPanel.OnOpenAudition := @HandleCollabOpenAudition;
  BindPinLink;
  BindComparePin(0);
  BindComparePin(1);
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
  Listen(El('reperf-phys-strings'), 'change', procedure(AE: TJSEvent) begin SyncReperfToneButtons; end);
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
    560, 320, 1240, 0.82, 0.0, 0);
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
  Listen(El('regen-reset-scope'), 'click', procedure(AE: TJSEvent) begin ClearHookEdit; end);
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
  Listen(El('learn-style-popover'), 'input', procedure(AE: TJSEvent)
  begin
    if FInvalidLearnField <> '' then LearnOptionError('', '');
  end);
  Listen(El('learn-pop-styles'), 'keydown', procedure(AE: TJSEvent)
  var
    LCurrent, LNext: TJSElement;
  begin
    LCurrent := TJSElement(AE.target);
    if LCurrent.getAttribute('role') <> 'radio' then Exit;
    case TJSKeyboardEvent(AE).key of
      'ArrowLeft', 'ArrowUp':
        begin
          LNext := LCurrent.previousElementSibling;
          if LNext = nil then LNext := LCurrent.parentElement.lastElementChild;
        end;
      'ArrowRight', 'ArrowDown':
        begin
          LNext := LCurrent.nextElementSibling;
          if LNext = nil then LNext := LCurrent.parentElement.firstElementChild;
        end;
      'Home': LNext := LCurrent.parentElement.firstElementChild;
      'End': LNext := LCurrent.parentElement.lastElementChild;
    else
      Exit;
    end;
    AE.preventDefault;
    TJSHTMLElement(LNext).click;
    TJSHTMLElement(LNext).focus;
  end);
  Listen(InputEl('learn-pop-auto-save'), 'change', procedure(AE: TJSEvent) begin SyncLearnPopAutoSaveUI; end);
  Listen(El('btn-learn-pop-fresh'), 'click', procedure(AE: TJSEvent)
  var
    LSaveName: String;
  begin
    LSaveName := ResolveLearnPopSaveName(FLearnPopItems);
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
  Listen(El('btn-studio-runs'), 'click', procedure(AE: TJSEvent)
  begin
    TRunsDialog(El('studio-runs')).showModal;
    DrawGenerations;
    if FOnline then LoadJobsMetaAsync;
  end);
  Listen(El('runs-list'), 'click', procedure(AE: TJSEvent)
  begin
    ChooseGeneration(TJSElement(AE.target));
  end);
  Listen(El('runs-activity'), 'click', procedure(AE: TJSEvent)
  begin
    TRunsDialog(El('studio-runs')).close;
    TJSHTMLElement(El('btn-global-open-activity')).click;
  end);
  Listen(El('btn-job-detail'), 'click', procedure(AE: TJSEvent)
  var
    Button: TJSElement;
    Expanded: Boolean;
  begin
    Button := TJSElement(AE.currentTarget);
    Expanded := Button.getAttribute('aria-expanded') <> 'true';
    if Expanded then El('global-job-bar').classList.add('is-detailed')
    else El('global-job-bar').classList.remove('is-detailed');
    Button.setAttribute('aria-expanded', IfThen(Expanded, 'true', 'false'));
    Button.textContent := IfThen(Expanded, 'Less', 'Details');
  end);
  Listen(El('btn-global-open-activity'), 'click', procedure(AE: TJSEvent)
  var
    LTabBtn, LSubBtn: TJSElement;
  begin
    LTabBtn := document.querySelector('[data-tab="synth"]');
    if LTabBtn <> nil then TJSHTMLElement(LTabBtn).click;
    LSubBtn := document.querySelector('[data-synth-sub="reviews"]');
    if LSubBtn <> nil then TJSHTMLElement(LSubBtn).click;
    if El('jobs-history') <> nil then
    begin
      TJSHTMLElement(El('jobs-history')).focus;
      TJSHTMLElement(El('jobs-history')).scrollIntoView(True);
    end;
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

  Listen(El('blend-mix'), 'input', procedure(AE: TJSEvent) begin UpdateBlendPreview; end);
  Listen(El('blend-style-a'), 'change', procedure(AE: TJSEvent) begin UpdateBlendPreview; end);
  Listen(El('blend-style-b'), 'change', procedure(AE: TJSEvent) begin UpdateBlendPreview; end);
  Listen(El('blend-tempo'), 'change', procedure(AE: TJSEvent) begin UpdateBlendPreview; end);
  Listen(El('blend-dims-enable'), 'change', procedure(AE: TJSEvent) begin UpdateBlendPreview; end);
  Listen(El('btn-blend-inspect-a'), 'click', procedure(AE: TJSEvent)
  begin
    if SelectEl('blend-style-a') <> nil then InspectStyleAncestry(SelectEl('blend-style-a').value);
  end);
  Listen(El('btn-blend-inspect-b'), 'click', procedure(AE: TJSEvent)
  begin
    if SelectEl('blend-style-b') <> nil then InspectStyleAncestry(SelectEl('blend-style-b').value);
  end);
  Listen(El('btn-style-ancestry-close'), 'click', procedure(AE: TJSEvent)
  begin
    if El('style-ancestry-card') <> nil then El('style-ancestry-card').setAttribute('hidden', 'hidden');
  end);
  LNodes := document.querySelectorAll('#blend-dims-grid input[type="range"], #blend-dims-grid select');
  for I := 0 to LNodes.length - 1 do
    Listen(TJSElement(LNodes.item(I)), 'input', procedure(AE: TJSEvent) begin UpdateBlendPreview; end);

  LNodes := document.querySelectorAll('.part-solo-bar .part-play-btn, .seat-parts .part-play-btn');
  for I := 0 to LNodes.length - 1 do
    BindPartButton(TJSElement(LNodes.item(I)));

  // Style-Fit Assessment & Reviews/Jobs Organization Filters
  LNodes := document.querySelectorAll('.fit-btn');
  for I := 0 to LNodes.length - 1 do
    Listen(TJSElement(LNodes.item(I)), 'click', procedure(AE: TJSEvent)
    begin
      SetFitDraft(TJSElement(AE.currentTarget).getAttribute('data-fit'));
      UpdateFitDraft;
    end);
  Listen(El('fit-style-input'), 'input', procedure(AE: TJSEvent) begin UpdateFitDraft; end);
  Listen(El('fit-note-input'), 'input', procedure(AE: TJSEvent) begin UpdateFitDraft; end);
  Listen(El('fit-discard'), 'click', procedure(AE: TJSEvent) begin RestoreFitDraft(True); end);
  Listen(El('audition-submit'), 'click', procedure(AE: TJSEvent) begin ShareAudition(False); end);
  Listen(El('audition-link'), 'click', procedure(AE: TJSEvent) begin ShareAudition(True); end);
  Listen(El('audition-question'), 'input', procedure(AE: TJSEvent)
  begin
    UpdateQuestionDraft;
    El('audition-link-box').setAttribute('hidden', '');
  end);
  Listen(El('audition-url'), 'click', procedure(AE: TJSEvent) begin InputEl('audition-url').select; end);
  Listen(El('audition-error-close'), 'click', procedure(AE: TJSEvent) begin AuditionNotice(''); end);
  Listen(El('seat-recue'), 'click', procedure(AE: TJSEvent)
  begin
    if FSharedAudition = nil then Exit;
    Inc(FAuditionOpenSeq);
    OpenAudition(FSharedAudition, FAuditionOpenSeq, False);
  end);
  Listen(window, 'hashchange', procedure(AE: TJSEvent) begin ReadAuditionLink; end);
  Listen(El('learn-result-audio'), 'loadedmetadata', procedure(AE: TJSEvent)
  begin
    SyncAuditionOffer;
    FinishWorkspace;
    ConfirmWorkspaceAudio;
  end);
  Listen(El('learn-result-audio'), 'error', procedure(AE: TJSEvent) begin SyncAuditionOffer; end);
  Listen(El('fit-cue'), 'click', procedure(AE: TJSEvent) begin MarkFitCue; end);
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
  Listen(El('btn-mg-reuse'), 'click', procedure(AE: TJSEvent)
  var
    Seed: Integer;
  begin
    if (FActiveXRay = nil) or (InputEl('mg-seed') = nil) then Exit;
    Seed := Trunc(JNum(FActiveXRay, 'take_seed', 0));
    if Seed < 1 then Exit;
    InputEl('mg-seed').value := IntToStr(Seed);
    InputEl('mg-seed').focus;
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

  Listen(El('jobs-newer'), 'click', procedure(AE: TJSEvent) begin ShowHistoryPage(FHistoryPage - 1); end);
  Listen(El('jobs-older'), 'click', procedure(AE: TJSEvent) begin ShowHistoryPage(FHistoryPage + 1); end);
  Listen(El('jobs-filter-status'), 'change', procedure(AE: TJSEvent)
  begin
    FJobsStatusFilter := SelectEl('jobs-filter-status').value;
    ShowHistoryPage(0);
  end);
  Listen(El('jobs-filter-style'), 'change', procedure(AE: TJSEvent)
  begin
    FJobsStyleFilter := SelectEl('jobs-filter-style').value;
    ShowHistoryPage(0);
  end);
  Listen(El('jobs-filter-fit'), 'change', procedure(AE: TJSEvent)
  begin
    FJobsFitFilter := SelectEl('jobs-filter-fit').value;
    ShowHistoryPage(0);
  end);
  Listen(El('jobs-filter-search'), 'input', procedure(AE: TJSEvent)
  begin
    FJobsSearchFilter := Trim(InputEl('jobs-filter-search').value);
    ShowHistoryPage(0);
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
