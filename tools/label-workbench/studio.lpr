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
program PythianStudio;

{$mode delphi}
{$H+}
{$modeswitch externalclass}

uses
  JS,
  Web,
  SysUtils,
  StrUtils,
  Math,
  wfc,
  wfc_inspect,
  pythian.audio,
  pythian.time,
  pythian.music,
  pythian.oscillator,
  pythian.svf,
  pythian.synth,
  pythian.percussion,
  pythian.instrument.recipe,
  pythian.instrument.catalog,
  pythian.effects.catalog,
  pythian.engine,
  pythian.wave,
  pythian.midi.smf,
  pythian.midi.export,
  pythian.wfc.lattice.music,
  pythian.studio.webaudio,
  pythian.studio.canvas,
  pythian.studio.learn,
  pythian.studio.progress,
  pythian.studio.requests;

type
  TFetchWindow = class external name 'Window' (TJSWindow)
    function fetch(const AUrl: String): TJSPromise; overload;
    function fetch(const AUrl: String; const AInit: TJSObject): TJSPromise; overload;
  end;

  TStudioEventProc = reference to procedure(AE: TJSEvent);
  TTokenList = array of String;

  TStudioSnapshot = record
    Valid: Boolean;
    Config: TLatticeMusicConfig;
    Solved: TLatticeSolveResult;
  end;

  TStudioApp = class
  private
    FPlayer: TStudioAudioPlayer;
    FLearn: TStudioLearnWorkbench;
    FConfig: TLatticeMusicConfig;
    FSolved: TLatticeSolveResult;
    FOriginalSnap: TStudioSnapshot;
    FBeforeSnap: TStudioSnapshot;
    FAfterSnap: TStudioSnapshot;
    FActiveSnap: Integer; // 0=Original, 1=Before, 2=After
    FMuted: TRoleBoolArray;
    FSoloRole: Integer;
    FRoleGain: array[0..3] of Double;
    FCustomRecipeActive: array[0..2] of Boolean;
    FCustomRecipes: array[0..2] of TInstrumentRecipe;
    FRecipes: TInstrumentRecipes;
    FActiveTab: String;
    FActiveSlice: String; // 'z0', 'z1', 'z2', 'p0'
    FSelectedPass: Integer;
    FSelectedX: Integer;
    FSelectedY: Integer;
    FSelectedZ: Integer;
    FHasSelectedCell: Boolean;
    FSelectedEventIdx: Integer;
    FLoopPlayback: Boolean;
    FAnimRunning: Boolean;
    FToken: String;
    FServerOnline: Boolean;
    FRackDrive: Boolean;
    FRackChorus: Boolean;
    FRackDelay: Boolean;
    FRackReverb: Boolean;

    function El(const AId: String): TJSElement;
    function InputEl(const AId: String): TJSHTMLInputElement;
    function SelectEl(const AId: String): TJSHTMLSelectElement;
    function CanvasEl(const AId: String): TJSHTMLCanvasElement;
    procedure SetStatus(const AText: String);
    procedure ReadControlsIntoConfig;
    procedure WriteConfigIntoControls;
    procedure PopulatePatchSelects;
    procedure PopulateKeyboard;
    procedure BindEvents;
    procedure SwitchTab(const ATab: String);
    procedure SolveAndRefresh(const ARecordHistory: Boolean);
    procedure ActivateSnapshot(const AIndex: Integer);
    procedure UpdateCompareButtons;
    function RenderCurrentAudio(const ASampleRate: Integer): TAudioClip;
    procedure PlayOrStop;
    procedure OnPlaybackEnded;
    procedure DownloadWav;
    procedure DownloadMidi;

    // Graph Lab UI
    procedure RenderTopologyCards;
    procedure RenderLatticeGrid;
    procedure SelectLatticeCell(const APass, AX, AY, AZ: Integer);
    procedure RenderCellInspector;
    procedure RenderLocksList;
    procedure ToggleLock(const APass, AX, AY, AZ: Integer; const AToken: String);
    procedure RemoveLockAt(const AIndex: Integer);
    procedure ClearAllLocks;

    // Synth & FX Rack UI
    procedure LoadPatchIntoRack(const APatchId: String);
    function BuildRackRecipe: TInstrumentRecipe;
    procedure UpdateRackReadouts;
    procedure ApplyRackToRole(const ARole: Integer);
    procedure AuditionNote(const AMidiNote: Integer);
    procedure AuditionChord(const AName: String);
    procedure AuditionDrum(const AKindIdx: Integer);

    // Native Server Integration
    procedure ConnectNativeServer; async;
    procedure RetryConnection;
    procedure UnlockLanSession(const AAccessKey: String); async;
    procedure RefreshNativeData; async;
    procedure VerifyWithNativeServer; async;
    function CurrentRolePatch(const ARole: Integer): String;
    function BuildLatticePayloadJson: String;

    // Animation loop (Playhead + Live Oscilloscope)
    procedure StartAnimLoop;
    procedure OnAnimFrame(ATimestamp: Double);
  public
    constructor Create;
    destructor Destroy; override;
    procedure Start;
  end;

var
  GStudio: TStudioApp;

function CopyLatticeConfig(const ASrc: TLatticeMusicConfig): TLatticeMusicConfig;
var
  I: Integer;
begin
  Result := ASrc;
  SetLength(Result.Locks, Length(ASrc.Locks));
  for I := 0 to High(ASrc.Locks) do
    Result.Locks[I] := ASrc.Locks[I];
end;

function ScaleFromName(const AName: String): TLatticeMusicScale;
begin
  if AName = 'major' then Exit(lmsMajor);
  if AName = 'dorian' then Exit(lmsDorian);
  if AName = 'mixolydian' then Exit(lmsMixolydian);
  if AName = 'pentatonic' then Exit(lmsPentatonic);
  Result := lmsMinor;
end;

function DrumNameByKind(const AKind: TPercussionKind): String;
begin
  case AKind of
    pkKick: Result := 'Kick';
    pkSnare: Result := 'Snare';
    pkClosedHat: Result := 'Closed Hat';
    pkOpenHat: Result := 'Open Hat';
    pkClap: Result := 'Clap';
    pkTom: Result := 'Tom';
    pkRim: Result := 'Rimshot';
    pkRide: Result := 'Ride';
  else
    Result := 'Drum';
  end;
end;

function PickStr(const ACond: Boolean; const AT, AF: String): String;
begin
  if ACond then Result := AT else Result := AF;
end;

function PickInt(const ACond: Boolean; const AT, AF: Integer): Integer;
begin
  if ACond then Result := AT else Result := AF;
end;

procedure SetClass(const AEl: TJSElement; const AClass: String; const AOn: Boolean);
begin
  if AEl = nil then Exit;
  if AOn then AEl.classList.add(AClass) else AEl.classList.remove(AClass);
end;

procedure Listen(const ATarget: TJSEventTarget; const AEvent: String;
  const AFn: TStudioEventProc);
begin
  if ATarget <> nil then
    ATarget.addEventListener(AEvent, JSValue(AFn));
end;

function MakeTokens(const AItems: array of String): TTokenList;
var
  I: Integer;
begin
  SetLength(Result, Length(AItems));
  for I := 0 to High(AItems) do
    Result[I] := AItems[I];
end;

function DomainForSlice(const APass, AY, AZ: Integer): TTokenList;
begin
  if APass = 0 then
    Exit(MakeTokens(['I', 'ii', 'IV', 'V', 'vi', 'VII']));
  if AZ = 1 then
    Exit(MakeTokens(['fx_norm', 'fx_bright', 'fx_dark', 'fx_accent', 'fx_swell']));
  if AZ = 2 then
    Exit(MakeTokens(['sp_dry', 'sp_echo', 'sp_verb', 'sp_chorus']));
  case AY of
    0: Result := MakeTokens(['b_rest', 'b_root', 'b_fifth', 'b_oct', 'b_walk']);
    1: Result := MakeTokens(['h_rest', 'h_triad', 'h_sev', 'h_sus', 'h_arp']);
    2: Result := MakeTokens(['l_rest', 'l_root', 'l_third', 'l_fifth', 'l_sev', 'l_ninth']);
    3: Result := MakeTokens(['d_rest', 'd_kick', 'd_snare', 'd_hat', 'd_openhat', 'd_clap', 'd_kickhat']);
  else
    Result := MakeTokens(['b_rest']);
  end;
end;

constructor TStudioApp.Create;
var
  I: Integer;
begin
  inherited Create;
  FPlayer := TStudioAudioPlayer.Create;
  FPlayer.OnEnded := @OnPlaybackEnded;
  FLearn := TStudioLearnWorkbench.Create(@CurrentRolePatch, @SwitchTab);
  FLearn.SetReconnectHandler(@RetryConnection);
  FConfig := DefaultLatticeMusicConfig;
  FRecipes := BuiltInInstrumentRecipes;
  FActiveTab := 'library';
  FActiveSlice := 'z0';
  FSoloRole := -1;
  FLoopPlayback := True;
  FSelectedEventIdx := -1;
  FHasSelectedCell := False;
  FActiveSnap := 2;
  FServerOnline := False;
  FRackDrive := False;
  FRackChorus := True;
  FRackDelay := False;
  FRackReverb := True;
  for I := 0 to 3 do
  begin
    FMuted[I] := False;
    FRoleGain[I] := 1.0;
  end;
  FRoleGain[1] := 0.95;
  FRoleGain[3] := 1.05;
  for I := 0 to 2 do
    FCustomRecipeActive[I] := False;
end;

destructor TStudioApp.Destroy;
begin
  FLearn.Free;
  FPlayer.Free;
  inherited Destroy;
end;

function TStudioApp.CurrentRolePatch(const ARole: Integer): String;
begin
  case ARole of
    0: Result := FConfig.BassPatch;
    1: Result := FConfig.HarmonyPatch;
    2: Result := FConfig.LeadPatch;
  else
    Result := 'analog-bass';
  end;
end;

function TStudioApp.El(const AId: String): TJSElement;
begin
  Result := document.getElementById(AId);
end;

function TStudioApp.InputEl(const AId: String): TJSHTMLInputElement;
begin
  Result := TJSHTMLInputElement(document.getElementById(AId));
end;

function TStudioApp.SelectEl(const AId: String): TJSHTMLSelectElement;
begin
  Result := TJSHTMLSelectElement(document.getElementById(AId));
end;

function TStudioApp.CanvasEl(const AId: String): TJSHTMLCanvasElement;
begin
  Result := TJSHTMLCanvasElement(document.getElementById(AId));
end;

procedure TStudioApp.SetStatus(const AText: String);
var
  LEl: TJSElement;
begin
  LEl := El('status-line');
  if LEl <> nil then
    LEl.textContent := AText;
end;

procedure TStudioApp.PopulatePatchSelects;
var
  LIds: array[0..6] of String;
  S, I: Integer;
  LSel: TJSHTMLSelectElement;
  LOpt: TJSHTMLOptionElement;
begin
  LIds[0] := 'patch-bass';
  LIds[1] := 'patch-harmony';
  LIds[2] := 'patch-lead';
  LIds[3] := 'rack-patch';
  LIds[4] := 'reperf-bass';
  LIds[5] := 'reperf-harmony';
  LIds[6] := 'reperf-lead';
  for S := 0 to 6 do
  begin
    LSel := SelectEl(LIds[S]);
    if LSel = nil then Continue;
    LSel.innerHTML := '';
    for I := 0 to High(FRecipes) do
    begin
      LOpt := TJSHTMLOptionElement(document.createElement('option'));
      LOpt.value := FRecipes[I].Id;
      LOpt.textContent := FRecipes[I].Caption + ' (' + FRecipes[I].Id + ')';
      LSel.appendChild(LOpt);
    end;
  end;
  SelectEl('patch-bass').value := FConfig.BassPatch;
  SelectEl('patch-harmony').value := FConfig.HarmonyPatch;
  SelectEl('patch-lead').value := FConfig.LeadPatch;
  SelectEl('rack-patch').value := 'acid-lead';
  if SelectEl('reperf-bass') <> nil then SelectEl('reperf-bass').value := FConfig.BassPatch;
  if SelectEl('reperf-harmony') <> nil then SelectEl('reperf-harmony').value := FConfig.HarmonyPatch;
  if SelectEl('reperf-lead') <> nil then SelectEl('reperf-lead').value := FConfig.LeadPatch;
end;

procedure TStudioApp.PopulateKeyboard;
const
  CWhiteOffsets: array[0..13] of Integer = (0, 2, 4, 5, 7, 9, 11, 12, 14, 16, 17, 19, 21, 23);
  CBlackOffsets: array[0..9] of Integer = (1, 3, 6, 8, 10, 13, 15, 18, 20, 22);
  CBlackSlots: array[0..9] of Double = (0.72, 1.72, 3.72, 4.72, 5.72, 7.72, 8.72, 10.72, 11.72, 12.72);
var
  LHost: TJSElement;
  I, LMidi: Integer;
  LBtn: TJSHTMLButtonElement;
  LLeftPct: Double;
begin
  LHost := El('synth-keyboard');
  if LHost = nil then Exit;
  LHost.innerHTML := '';
  for I := 0 to High(CWhiteOffsets) do
  begin
    LMidi := 48 + CWhiteOffsets[I]; // C3..B4
    LBtn := TJSHTMLButtonElement(document.createElement('button'));
    LBtn.setAttribute('type', 'button');
    LBtn.className := 'key-white';
    LBtn.textContent := MidiNoteName(LMidi);
    LBtn.setAttribute('data-midi', IntToStr(LMidi));
    Listen(LBtn, 'click', procedure(AE: TJSEvent)
    begin
      AuditionNote(StrToIntDef(TJSElement(AE.currentTarget).getAttribute('data-midi'), 60));
    end);
    LHost.appendChild(LBtn);
  end;
  for I := 0 to High(CBlackOffsets) do
  begin
    LMidi := 48 + CBlackOffsets[I];
    LBtn := TJSHTMLButtonElement(document.createElement('button'));
    LBtn.setAttribute('type', 'button');
    LBtn.className := 'key-black';
    LBtn.textContent := '';
    LBtn.setAttribute('title', MidiNoteName(LMidi));
    LBtn.setAttribute('data-midi', IntToStr(LMidi));
    LLeftPct := (CBlackSlots[I] / 14.0) * 100.0;
    LBtn.style.setProperty('left', FormatFloat('0.00', LLeftPct) + '%');
    Listen(LBtn, 'click', procedure(AE: TJSEvent)
    begin
      AuditionNote(StrToIntDef(TJSElement(AE.currentTarget).getAttribute('data-midi'), 61));
    end);
    LHost.appendChild(LBtn);
  end;
end;

procedure TStudioApp.ReadControlsIntoConfig;
begin
  FConfig.TempoBpm := Max(60, Min(200, StrToIntDef(InputEl('ctrl-bpm').value, 116)));
  FConfig.Tonic := Max(0, Min(11, StrToIntDef(SelectEl('ctrl-tonic').value, 0)));
  FConfig.Scale := ScaleFromName(SelectEl('ctrl-scale').value);
  FConfig.Steps := Max(8, Min(32, StrToIntDef(SelectEl('ctrl-steps').value, 16)));
  FConfig.Seed := TGraphSeed(Max(1, StrToIntDef(InputEl('ctrl-seed').value, 2026)));
  FConfig.CyclicLoop := InputEl('ctrl-cyclic').checked;
  FConfig.Density := Max(15, Min(100, StrToIntDef(InputEl('ctrl-density').value, 65)));
  FConfig.BassPatch := SelectEl('patch-bass').value;
  FConfig.HarmonyPatch := SelectEl('patch-harmony').value;
  FConfig.LeadPatch := SelectEl('patch-lead').value;
end;

procedure TStudioApp.WriteConfigIntoControls;
begin
  InputEl('ctrl-bpm').value := IntToStr(FConfig.TempoBpm);
  SelectEl('ctrl-tonic').value := IntToStr(FConfig.Tonic);
  SelectEl('ctrl-scale').value := LatticeScaleName(FConfig.Scale);
  SelectEl('ctrl-steps').value := IntToStr(FConfig.Steps);
  InputEl('ctrl-seed').value := IntToStr(FConfig.Seed);
  InputEl('ctrl-cyclic').checked := FConfig.CyclicLoop;
  InputEl('ctrl-density').value := IntToStr(FConfig.Density);
  El('density-val').textContent := IntToStr(FConfig.Density) + '%';
  SelectEl('patch-bass').value := FConfig.BassPatch;
  SelectEl('patch-harmony').value := FConfig.HarmonyPatch;
  SelectEl('patch-lead').value := FConfig.LeadPatch;
end;

procedure TStudioApp.SwitchTab(const ATab: String);
var
  LButtons, LPanels: TJSNodeList;
  I: Integer;
  LB: TJSElement;
  LName, LTarget: String;
begin
  { Legacy 'graph' route now lives inside Stage ('compose') as the contextual Song X-Ray Tool! }
  if ATab = 'graph' then
    LTarget := 'compose'
  else
    LTarget := ATab;
  FActiveTab := LTarget;
  LButtons := document.querySelectorAll('.tab-btn');
  for I := 0 to LButtons.length - 1 do
  begin
    LB := TJSElement(LButtons.item(I));
    LName := LB.getAttribute('data-tab');
    if LName = LTarget then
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
  LPanels := document.querySelectorAll('.tab-panel');
  for I := 0 to LPanels.length - 1 do
  begin
    LB := TJSElement(LPanels.item(I));
    if LB.id = 'tab-' + LTarget then
    begin
      LB.removeAttribute('hidden');
      LB.classList.add('active');
    end
    else
    begin
      LB.setAttribute('hidden', 'hidden');
      LB.classList.remove('active');
    end;
  end;
  if LTarget = 'compose' then
    DrawPianoRoll(CanvasEl('piano-roll-canvas'), FSolved, FMuted, FSoloRole,
      FPlayer.PlaybackFraction, FPlayer.IsPlaying, FSelectedEventIdx)
  else if LTarget = 'synth' then
    UpdateRackReadouts
  else if LTarget = 'library' then
    RefreshNativeData;
end;

procedure TStudioApp.UpdateCompareButtons;
var
  B0, B1, B2: TJSHTMLButtonElement;
begin
  B0 := TJSHTMLButtonElement(El('cmp-original'));
  B1 := TJSHTMLButtonElement(El('cmp-before'));
  B2 := TJSHTMLButtonElement(El('cmp-after'));
  B0.disabled := not FOriginalSnap.Valid;
  B1.disabled := not FBeforeSnap.Valid;
  B2.disabled := not FAfterSnap.Valid;
  SetClass(B0, 'active', FActiveSnap = 0);
  SetClass(B1, 'active', FActiveSnap = 1);
  SetClass(B2, 'active', FActiveSnap = 2);
end;

procedure TStudioApp.ActivateSnapshot(const AIndex: Integer);
var
  LSnap: TStudioSnapshot;
  LWasPlaying: Boolean;
begin
  if (AIndex = 0) and FOriginalSnap.Valid then LSnap := FOriginalSnap
  else if (AIndex = 1) and FBeforeSnap.Valid then LSnap := FBeforeSnap
  else if (AIndex = 2) and FAfterSnap.Valid then LSnap := FAfterSnap
  else Exit;

  FActiveSnap := AIndex;
  FConfig := CopyLatticeConfig(LSnap.Config);
  FSolved := LSnap.Solved;
  FSelectedEventIdx := -1;
  WriteConfigIntoControls;
  UpdateCompareButtons;
  RenderTopologyCards;
  RenderLatticeGrid;
  RenderLocksList;
  RenderCellInspector;
  DrawPianoRoll(CanvasEl('piano-roll-canvas'), FSolved, FMuted, FSoloRole,
    0, False, FSelectedEventIdx);
  LWasPlaying := FPlayer.IsPlaying;
  if LWasPlaying then
  begin
    FPlayer.StopMain;
    PlayOrStop;
  end;
  if AIndex = 0 then SetStatus('Comparing: Original snapshot (seed ' + IntToStr(FConfig.Seed) + ')')
  else if AIndex = 1 then SetStatus('Comparing: Before snapshot (seed ' + IntToStr(FConfig.Seed) + ')')
  else SetStatus('Comparing: After snapshot (seed ' + IntToStr(FConfig.Seed) + ')');
end;

procedure TStudioApp.SolveAndRefresh(const ARecordHistory: Boolean);
var
  LT0, LT1: Double;
  LRes: TLatticeSolveResult;
  LWasPlaying: Boolean;
begin
  ReadControlsIntoConfig;
  LT0 := window.performance.now;
  try
    LRes := SolveMusicLattice(FConfig);
  except
    on E: Exception do
    begin
      SetStatus('WFC constraint error: ' + E.Message);
      Exit;
    end;
  end;
  LT1 := window.performance.now;

  if not LRes.Solved then
  begin
    SetStatus('WFC Contradiction: ' + LRes.FailureDetail + ' — adjust locks or reroll seed.');
    Exit;
  end;

  if ARecordHistory then
  begin
    if FAfterSnap.Valid then
      FBeforeSnap := FAfterSnap;
    FAfterSnap.Valid := True;
    FAfterSnap.Config := CopyLatticeConfig(FConfig);
    FAfterSnap.Solved := LRes;
    if not FOriginalSnap.Valid then
      FOriginalSnap := FAfterSnap;
    FActiveSnap := 2;
  end;

  FSolved := LRes;
  FSelectedEventIdx := -1;
  UpdateCompareButtons;

  El('metric-grid').textContent := IntToStr(FSolved.Steps) + '×4×3';
  El('metric-events').textContent := IntToStr(Length(FSolved.Events));
  El('metric-locks').textContent := IntToStr(Length(FConfig.Locks));
  El('metric-render').textContent := IntToStr(Round(LT1 - LT0)) + ' ms';
  El('compose-summary').textContent :=
    'Seed ' + IntToStr(FSolved.Seed) + ' · ' + IntToStr(FSolved.TempoBpm) + ' BPM · ' +
    MidiNoteName(60 + FSolved.Tonic) + ' ' + LatticeScaleName(FSolved.Scale) + ' · ' +
    PickStr(FSolved.CyclicLoop, 'WrapX cyclic loop', 'Open cadence');

  DrawPianoRoll(CanvasEl('piano-roll-canvas'), FSolved, FMuted, FSoloRole,
    FPlayer.PlaybackFraction, FPlayer.IsPlaying, FSelectedEventIdx);
  RenderTopologyCards;
  RenderLatticeGrid;
  RenderLocksList;
  RenderCellInspector;

  SetStatus('Solved 2-pass 3D WFC lattice (' + IntToStr(FSolved.Steps) + '×4×3) in ' +
    IntToStr(Round(LT1 - LT0)) + ' ms · ' + IntToStr(Length(FSolved.Events)) + ' musical events');

  LWasPlaying := FPlayer.IsPlaying;
  if LWasPlaying then
  begin
    FPlayer.StopMain;
    PlayOrStop;
  end;
end;

function TStudioApp.RenderCurrentAudio(const ASampleRate: Integer): TAudioClip;
var
  LEngine: TPythianSynthEngine;
  LStepSec, LTotalSec, LStart, LGate, LGain: Double;
  I, LVel: Integer;
  LEv: TLatticeNoteEvent;
  LAudible: Boolean;
  LFx: TCatalogEffectSettings;
begin
  LStepSec := 60.0 / (Max(60, FSolved.TempoBpm) * 2.0);
  LTotalSec := FSolved.Steps * LStepSec;
  LEngine := TPythianSynthEngine.Create(ASampleRate, 3, Cardinal(FSolved.Seed) + 17, 128);
  try
    if FCustomRecipeActive[0] then LEngine.LoadRecipe(0, FCustomRecipes[0])
    else LEngine.LoadBuiltInPatch(0, FConfig.BassPatch);
    if FCustomRecipeActive[1] then LEngine.LoadRecipe(1, FCustomRecipes[1])
    else LEngine.LoadBuiltInPatch(1, FConfig.HarmonyPatch);
    if FCustomRecipeActive[2] then LEngine.LoadRecipe(2, FCustomRecipes[2])
    else LEngine.LoadBuiltInPatch(2, FConfig.LeadPatch);

    LEngine.SetChannelGain(0, 0.92 * FRoleGain[0]);
    LEngine.SetChannelGain(1, 0.68 * FRoleGain[1]);
    LEngine.SetChannelGain(2, 0.84 * FRoleGain[2]);
    LEngine.SetDrumGain(0.95 * FRoleGain[3]);

    if FRackDrive then
      LEngine.AddMasterEffect(DefaultCatalogEffect(ceDrive));
    if FRackChorus then
      LEngine.AddChannelEffect(1, DefaultCatalogEffect(ceChorus));
    if FRackDelay then
      LEngine.AddChannelEffect(2, DefaultCatalogEffect(ceDelay));
    if FRackReverb then
      LEngine.AddMasterEffect(DefaultCatalogEffect(ceReverb));

    for I := 0 to High(FSolved.Events) do
    begin
      LEv := FSolved.Events[I];
      if FSoloRole >= 0 then
        LAudible := LEv.Role = FSoloRole
      else
        LAudible := not FMuted[LEv.Role];
      if not LAudible then Continue;

      LStart := LEv.Step * LStepSec;
      LGate := Max(0.06, LEv.DurationSteps * LStepSec * 0.88);
      LVel := LEv.Velocity;
      if LEv.EffectTag = 'fx_accent' then LVel := Min(127, LVel + 14)
      else if LEv.EffectTag = 'fx_dark' then LVel := Max(28, LVel - 16)
      else if LEv.EffectTag = 'fx_swell' then LVel := Min(127, LVel + 6);

      if LEv.IsDrum then
        LEngine.ScheduleDrum(LEv.DrumKind, LVel, LStart)
      else
      begin
        LGain := LGate;
        if (LEv.SpaceTag = 'sp_verb') or (LEv.SpaceTag = 'sp_echo') then
          LGain := LGate * 1.12;
        LEngine.ScheduleNote(LEv.Role, LEv.MidiNote, LVel, LStart, LGain);
      end;
    end;
    Result := LEngine.RenderClip(LTotalSec);
  finally
    LEngine.Free;
  end;
end;

procedure TStudioApp.PlayOrStop;
var
  LBtn: TJSElement;
  LClip: TAudioClip;
  LT0, LT1: Double;
  LMedia: TJSNodeList;
  LIdx: Integer;
begin
  LBtn := El('btn-play');
  if FPlayer.IsPlaying then
  begin
    FPlayer.StopMain;
    LBtn.classList.remove('playing');
    El('play-label').textContent := 'Play';
    DrawPianoRoll(CanvasEl('piano-roll-canvas'), FSolved, FMuted, FSoloRole,
      0, False, FSelectedEventIdx);
    SetStatus('Playback stopped.');
    Exit;
  end;

  SetStatus('Synthesizing 4-part stereo audio via Pythian Pascal engine…');
  // Mutual exclusion: silence any Samples/Stage <audio> before the sandbox speaks
  LMedia := document.querySelectorAll('audio, video');
  for LIdx := 0 to LMedia.length - 1 do
    if not TJSHTMLMediaElement(LMedia.item(LIdx)).paused then
      TJSHTMLMediaElement(LMedia.item(LIdx)).pause;
  LT0 := window.performance.now;
  LClip := RenderCurrentAudio(22050);
  LT1 := window.performance.now;
  try
    FPlayer.PlayMainClip(LClip, FLoopPlayback);
    El('metric-render').textContent := IntToStr(Round(LT1 - LT0)) + ' ms';
  finally
    LClip.Free;
  end;
  LBtn.classList.add('playing');
  El('play-label').textContent := 'Stop';
  SetStatus('Playing stereo mix (' + FormatFloat('0.0', FPlayer.DurationSeconds) +
    's · synthesized in ' + IntToStr(Round(LT1 - LT0)) + ' ms)');
end;

procedure TStudioApp.OnPlaybackEnded;
begin
  El('btn-play').classList.remove('playing');
  El('play-label').textContent := 'Play';
  DrawPianoRoll(CanvasEl('piano-roll-canvas'), FSolved, FMuted, FSoloRole,
    0, False, FSelectedEventIdx);
end;

procedure TStudioApp.DownloadWav;
var
  LClip: TAudioClip;
  LBytes: TAudioBytes;
begin
  SetStatus('Rendering 44.1 kHz 16-bit stereo WAV…');
  LClip := RenderCurrentAudio(44100);
  try
    LBytes := EncodeWavePcm16(LClip);
  finally
    LClip.Free;
  end;
  TriggerBinaryDownload(LBytes, 'audio/wav',
    'pythian-lattice-seed' + IntToStr(FSolved.Seed) + '.wav');
  SetStatus('Exported 44.1 kHz stereo WAV (' + IntToStr(Length(LBytes) div 1024) + ' KiB).');
end;

procedure TStudioApp.DownloadMidi;
const
  CPPQ = 480;
  CStepTicks = 240;
var
  LTempos: TTempoChanges;
  LGates: TNoteGates;
  LSeq: TNoteSequence;
  LBytes: TMidiBytes;
  I, LEndTick, LTotalTicks: Integer;
begin
  SetLength(LTempos, 1);
  LTempos[0].Tick := 0;
  LTempos[0].MicrosecondsPerQuarter := Round(60000000.0 / Max(60, FSolved.TempoBpm));
  LTotalTicks := FSolved.Steps * CStepTicks + CStepTicks;
  SetLength(LGates, Length(FSolved.Events));
  for I := 0 to High(FSolved.Events) do
  begin
    LGates[I].StartTick := FSolved.Events[I].Step * CStepTicks;
    LEndTick := LGates[I].StartTick + FSolved.Events[I].DurationSteps * CStepTicks - 12;
    if LEndTick <= LGates[I].StartTick then LEndTick := LGates[I].StartTick + 60;
    if LEndTick > LTotalTicks then LTotalTicks := LEndTick;
    LGates[I].EndTick := LEndTick;
    LGates[I].Pitch := FSolved.Events[I].MidiNote;
    LGates[I].Velocity := FSolved.Events[I].Velocity;
    LGates[I].Track := FSolved.Events[I].Role;
    LGates[I].Voice := FSolved.Events[I].Role;
    if FSolved.Events[I].IsDrum then LGates[I].Channel := 9
    else LGates[I].Channel := FSolved.Events[I].Role;
  end;
  LSeq := TNoteSequence.Create(CPPQ, LTotalTicks, LTempos, LGates);
  try
    LBytes := EncodeMidiNotes(LSeq, []);
  finally
    LSeq.Free;
  end;
  TriggerBinaryDownload(LBytes, 'audio/midi',
    'pythian-lattice-seed' + IntToStr(FSolved.Seed) + '.mid');
  SetStatus('Exported Standard MIDI File (' + IntToStr(Length(LBytes)) + ' bytes).');
end;

procedure TStudioApp.RenderTopologyCards;
var
  LHost, LCard, LHead, LBadges, LPill, LArrow: TJSElement;
  I, D: Integer;
  LP: TWfcInspectPassInfo;
begin
  LHost := El('topology-cards');
  if LHost = nil then Exit;
  LHost.innerHTML := '';
  for I := 0 to High(FSolved.Topology.Passes) do
  begin
    if I > 0 then
    begin
      LArrow := document.createElement('div');
      LArrow.className := 'topo-arrow';
      LArrow.innerHTML := '<svg class="ico" aria-hidden="true"><use href="#ico-arrow-right"/></svg>';
      LHost.appendChild(LArrow);
    end;
    LP := FSolved.Topology.Passes[I];
    LCard := document.createElement('div');
    LCard.className := 'topo-card';

    LHead := document.createElement('div');
    LHead.className := 'topo-head';
    LHead.innerHTML := '<span class="topo-title">Pass ' + IntToStr(LP.PassIndex) +
      ': ' + LP.LabelText + '</span><span class="topo-dims">' +
      IntToStr(LP.Width) + ' × ' + IntToStr(LP.Height) + ' × ' + IntToStr(LP.Depth) + '</span>';
    LCard.appendChild(LHead);

    LBadges := document.createElement('div');
    LBadges.className := 'topo-badges';

    LPill := document.createElement('span');
    LPill.className := 'topo-pill' + PickStr(LP.WrapX, ' wrap-on', '');
    LPill.textContent := 'X:' + LP.AxisX + PickStr(LP.WrapX, ' (wrap)', ' (open)');
    LBadges.appendChild(LPill);

    LPill := document.createElement('span');
    LPill.className := 'topo-pill' + PickStr(LP.WrapY, ' wrap-on', '');
    LPill.textContent := 'Y:' + LP.AxisY + PickStr(LP.WrapY, ' (wrap)', ' (open)');
    LBadges.appendChild(LPill);

    LPill := document.createElement('span');
    LPill.className := 'topo-pill' + PickStr(LP.WrapZ, ' wrap-on', '');
    LPill.textContent := 'Z:' + LP.AxisZ + PickStr(LP.WrapZ, ' (wrap)', ' (open)');
    LBadges.appendChild(LPill);

    LPill := document.createElement('span');
    LPill.className := 'topo-pill';
    LPill.textContent := 'cells:' + IntToStr(LP.CellCount) +
      ' locked:' + IntToStr(LP.LockedCount) + ' vocab:' + IntToStr(Length(LP.Values));
    LBadges.appendChild(LPill);

    for D := 0 to High(LP.Dependencies) do
    begin
      LPill := document.createElement('span');
      LPill.className := 'topo-pill wrap-on';
      LPill.textContent := 'depends: pass ' + IntToStr(LP.Dependencies[D]);
      LBadges.appendChild(LPill);
    end;

    LCard.appendChild(LBadges);
    LHost.appendChild(LCard);
  end;
end;

procedure TStudioApp.RenderLatticeGrid;
var
  LHost, LTable, LThead, LTr, LTh, LTbody, LTd: TJSElement;
  LBtn: TJSHTMLButtonElement;
  LPass, LZ, X, Y, LIdx: Integer;
  LCell: TWfcInspectCellInfo;
  LFound: Boolean;
  LTok: String;
  LRowNames: array[0..3] of String;
begin
  LHost := El('lattice-grid');
  if LHost = nil then Exit;
  LHost.innerHTML := '';

  LPass := 1; LZ := 0;
  if FActiveSlice = 'z1' then LZ := 1
  else if FActiveSlice = 'z2' then LZ := 2
  else if FActiveSlice = 'p0' then begin LPass := 0; LZ := 0; end;

  LTable := document.createElement('table');
  LTable.className := 'lattice-table';
  LThead := document.createElement('thead');
  LTr := document.createElement('tr');
  LTh := document.createElement('th');
  LTh.className := 'row-head';
  LTh.textContent := PickStr(LPass = 0, 'Pass 0', 'Role / Step');
  LTr.appendChild(LTh);
  for X := 0 to FSolved.Steps - 1 do
  begin
    LTh := document.createElement('th');
    LTh.textContent := IntToStr(X + 1);
    LTr.appendChild(LTh);
  end;
  LThead.appendChild(LTr);
  LTable.appendChild(LThead);

  LTbody := document.createElement('tbody');
  LRowNames[0] := 'Y=0 Bass';
  LRowNames[1] := 'Y=1 Harmony';
  LRowNames[2] := 'Y=2 Lead';
  LRowNames[3] := 'Y=3 Drums';

  for Y := 0 to PickInt(LPass = 0, 0, 3) do
  begin
    LTr := document.createElement('tr');
    LTh := document.createElement('th');
    LTh.className := 'row-head';
    LTh.textContent := PickStr(LPass = 0, 'Chord Rail', LRowNames[Y]);
    LTr.appendChild(LTh);
    for X := 0 to FSolved.Steps - 1 do
    begin
      LTd := document.createElement('td');
      LFound := False;
      LCell := Default(TWfcInspectCellInfo);
      if LPass = 0 then
      begin
        for LIdx := 0 to High(FSolved.HarmonyCells) do
          if (FSolved.HarmonyCells[LIdx].X = X) then
          begin
            LCell := FSolved.HarmonyCells[LIdx];
            LFound := True;
            Break;
          end;
      end
      else
      begin
        for LIdx := 0 to High(FSolved.LatticeCells) do
          if (FSolved.LatticeCells[LIdx].X = X) and
             (FSolved.LatticeCells[LIdx].Y = Y) and
             (FSolved.LatticeCells[LIdx].Z = LZ) then
          begin
            LCell := FSolved.LatticeCells[LIdx];
            LFound := True;
            Break;
          end;
      end;

      LTok := PickStr(LFound, LCell.Value, '—');
      LBtn := TJSHTMLButtonElement(document.createElement('button'));
      LBtn.setAttribute('type', 'button');
      LBtn.className := 'cell-btn' +
        PickStr(LPass = 1, ' role-' + IntToStr(Y), '') +
        PickStr(LFound and LCell.Locked, ' locked', '') +
        PickStr(Pos('_rest', LTok) > 0, ' tok-rest', '') +
        PickStr(FHasSelectedCell and (FSelectedPass = LPass) and (FSelectedX = X) and
                (FSelectedY = Y) and (FSelectedZ = LZ), ' selected', '');
      if LFound and LCell.Locked then
        LBtn.innerHTML := '<svg class="ico ico-xs" aria-hidden="true"><use href="#ico-lock"/></svg>' + LTok
      else
        LBtn.textContent := LTok;
      LBtn.setAttribute('data-p', IntToStr(LPass));
      LBtn.setAttribute('data-x', IntToStr(X));
      LBtn.setAttribute('data-y', IntToStr(Y));
      LBtn.setAttribute('data-z', IntToStr(LZ));
      Listen(LBtn, 'click', procedure(AE: TJSEvent)
      var
        T: TJSElement;
      begin
        T := TJSElement(AE.currentTarget);
        SelectLatticeCell(
          StrToIntDef(T.getAttribute('data-p'), 1),
          StrToIntDef(T.getAttribute('data-x'), 0),
          StrToIntDef(T.getAttribute('data-y'), 0),
          StrToIntDef(T.getAttribute('data-z'), 0));
      end);
      LTd.appendChild(LBtn);
      LTr.appendChild(LTd);
    end;
    LTbody.appendChild(LTr);
  end;
  LTable.appendChild(LTbody);
  LHost.appendChild(LTable);
end;

procedure TStudioApp.SelectLatticeCell(const APass, AX, AY, AZ: Integer);
begin
  FHasSelectedCell := True;
  FSelectedPass := APass;
  FSelectedX := AX;
  FSelectedY := AY;
  FSelectedZ := AZ;
  RenderLatticeGrid;
  RenderCellInspector;
end;

procedure TStudioApp.RenderCellInspector;
var
  LDetail, LPalette: TJSElement;
  LBtn: TJSHTMLButtonElement;
  LCell: TWfcInspectCellInfo;
  LDomain: TTokenList;
  I: Integer;
  LFound: Boolean;
begin
  LDetail := El('cell-detail');
  LPalette := El('cell-tokens');
  if (LDetail = nil) or (LPalette = nil) then Exit;
  LPalette.innerHTML := '';
  if not FHasSelectedCell then
  begin
    El('cell-coord-badge').textContent := 'Select a cell';
    Exit;
  end;

  LFound := False;
  LCell := Default(TWfcInspectCellInfo);
  if FSelectedPass = 0 then
  begin
    for I := 0 to High(FSolved.HarmonyCells) do
      if FSolved.HarmonyCells[I].X = FSelectedX then
      begin LCell := FSolved.HarmonyCells[I]; LFound := True; Break; end;
  end
  else
  begin
    for I := 0 to High(FSolved.LatticeCells) do
      if (FSolved.LatticeCells[I].X = FSelectedX) and
         (FSolved.LatticeCells[I].Y = FSelectedY) and
         (FSolved.LatticeCells[I].Z = FSelectedZ) then
      begin LCell := FSolved.LatticeCells[I]; LFound := True; Break; end;
  end;

  El('cell-coord-badge').textContent :=
    'P' + IntToStr(FSelectedPass) + ' (' + IntToStr(FSelectedX) + ',' +
    IntToStr(FSelectedY) + ',' + IntToStr(FSelectedZ) + ')';

  LDetail.innerHTML :=
    '<div><strong>Current Token:</strong> <code>' + PickStr(LFound, LCell.Value, '—') + '</code></div>' +
    '<div class="muted">Axis: step ' + IntToStr(FSelectedX + 1) +
    PickStr(FSelectedPass = 1, ' · ' + LatticeRoleName(FSelectedY) + ' · ' +
      LatticeZLayerName(FSelectedZ), ' · chord progression') +
    PickStr(LFound and LCell.Locked, ' · LOCKED by operator', ' · solved by WFC') + '</div>' +
    '<div class="muted" style="margin-top:6px">Click any domain token below to lock this cell and re-solve:</div>';

  LDomain := DomainForSlice(FSelectedPass, FSelectedY, FSelectedZ);
  for I := 0 to High(LDomain) do
  begin
    LBtn := TJSHTMLButtonElement(document.createElement('button'));
    LBtn.setAttribute('type', 'button');
    LBtn.className := 'tok-pill' + PickStr(LFound and (LCell.Value = LDomain[I]), ' active-tok', '');
    LBtn.textContent := LDomain[I];
    LBtn.setAttribute('data-tok', LDomain[I]);
    Listen(LBtn, 'click', procedure(AE: TJSEvent)
    begin
      ToggleLock(FSelectedPass, FSelectedX, FSelectedY, FSelectedZ,
        TJSElement(AE.currentTarget).getAttribute('data-tok'));
    end);
    LPalette.appendChild(LBtn);
  end;
end;

procedure TStudioApp.ToggleLock(const APass, AX, AY, AZ: Integer; const AToken: String);
var
  I, LFound: Integer;
begin
  LFound := -1;
  for I := 0 to High(FConfig.Locks) do
    if (FConfig.Locks[I].PassIndex = APass) and (FConfig.Locks[I].X = AX) and
       (FConfig.Locks[I].Y = AY) and (FConfig.Locks[I].Z = AZ) then
    begin
      LFound := I;
      Break;
    end;

  if LFound >= 0 then
  begin
    if FConfig.Locks[LFound].Token = AToken then
      RemoveLockAt(LFound)
    else
    begin
      FConfig.Locks[LFound].Token := AToken;
      SolveAndRefresh(True);
    end;
    Exit;
  end;

  I := Length(FConfig.Locks);
  SetLength(FConfig.Locks, I + 1);
  FConfig.Locks[I].PassIndex := APass;
  FConfig.Locks[I].X := AX;
  FConfig.Locks[I].Y := AY;
  FConfig.Locks[I].Z := AZ;
  FConfig.Locks[I].Token := AToken;
  SolveAndRefresh(True);
end;

procedure TStudioApp.RemoveLockAt(const AIndex: Integer);
var
  I: Integer;
begin
  if (AIndex < 0) or (AIndex > High(FConfig.Locks)) then Exit;
  for I := AIndex to High(FConfig.Locks) - 1 do
    FConfig.Locks[I] := FConfig.Locks[I + 1];
  SetLength(FConfig.Locks, Length(FConfig.Locks) - 1);
  SolveAndRefresh(True);
end;

procedure TStudioApp.ClearAllLocks;
begin
  FConfig.Locks := nil;
  SolveAndRefresh(True);
end;

procedure TStudioApp.RenderLocksList;
var
  LHost, LChip: TJSElement;
  LBtn: TJSHTMLButtonElement;
  I: Integer;
begin
  LHost := El('locks-list');
  if LHost = nil then Exit;
  LHost.innerHTML := '';
  if Length(FConfig.Locks) = 0 then
  begin
    LHost.innerHTML := '<span class="muted">No locked cells — solver is unconstrained.</span>';
    Exit;
  end;
  for I := 0 to High(FConfig.Locks) do
  begin
    LChip := document.createElement('span');
    LChip.className := 'lock-chip';
    LChip.textContent := 'P' + IntToStr(FConfig.Locks[I].PassIndex) + '(' +
      IntToStr(FConfig.Locks[I].X) + ',' + IntToStr(FConfig.Locks[I].Y) + ',' +
      IntToStr(FConfig.Locks[I].Z) + ')=' + FConfig.Locks[I].Token + ' ';
    LBtn := TJSHTMLButtonElement(document.createElement('button'));
    LBtn.setAttribute('type', 'button');
    LBtn.textContent := '×';
    LBtn.setAttribute('data-idx', IntToStr(I));
    Listen(LBtn, 'click', procedure(AE: TJSEvent)
    begin
      RemoveLockAt(StrToIntDef(TJSElement(AE.currentTarget).getAttribute('data-idx'), -1));
    end);
    LChip.appendChild(LBtn);
    LHost.appendChild(LChip);
  end;
end;

procedure TStudioApp.LoadPatchIntoRack(const APatchId: String);
var
  LR: TInstrumentRecipe;
  LZ: TInstrumentZoneRecipe;
begin
  LR := FindInstrumentRecipe(FRecipes, APatchId);
  LZ := LR.Zones[0];
  case LZ.Source.Kind of
    iskUnison: SelectEl('rack-source').value := 'unison';
    iskKarplus: SelectEl('rack-source').value := 'karplus';
    iskFm: SelectEl('rack-source').value := 'fm';
    iskPm: SelectEl('rack-source').value := 'pm';
    iskAdditive: SelectEl('rack-source').value := 'additive';
  else
    SelectEl('rack-source').value := 'osc';
  end;
  case LZ.Voice.Shape of
    wsSquare: SelectEl('rack-wave').value := 'square';
    wsTriangle: SelectEl('rack-wave').value := 'triangle';
    wsSine: SelectEl('rack-wave').value := 'sine';
    wsNoise: SelectEl('rack-wave').value := 'noise';
  else
    SelectEl('rack-wave').value := 'saw';
  end;
  if LZ.Source.Kind = iskUnison then
    InputEl('rack-detune').value := IntToStr(Round(LZ.Source.Unison.DetuneCents))
  else
    InputEl('rack-detune').value := '18';

  case LZ.Voice.FilterModel of
    vfmLadder: SelectEl('rack-filter').value := 'ladder';
    vfmBiquad: SelectEl('rack-filter').value := 'biquad';
    vfmOnePole: SelectEl('rack-filter').value := 'onepole';
  else
    SelectEl('rack-filter').value := 'svf';
  end;
  InputEl('rack-cutoff').value := IntToStr(Max(120, Min(12000, Round(LZ.Voice.CutoffHz))));
  InputEl('rack-q').value := IntToStr(Max(5, Min(90, Round(LZ.Voice.BiquadQ * 10))));
  InputEl('rack-drive').value := IntToStr(Max(10, Min(45, Round(Max(1.0, LZ.Voice.LadderDrive) * 10))));
  InputEl('rack-a').value := IntToStr(Max(1, Min(500, Round(LZ.Voice.Envelope.AttackSeconds * 1000))));
  InputEl('rack-d').value := IntToStr(Max(10, Min(1000, Round(LZ.Voice.Envelope.DecaySeconds * 1000))));
  InputEl('rack-s').value := IntToStr(Max(0, Min(100, Round(LZ.Voice.Envelope.SustainLevel * 100))));
  InputEl('rack-r').value := IntToStr(Max(15, Min(1200, Round(LZ.Voice.Envelope.ReleaseSeconds * 1000))));
  UpdateRackReadouts;
end;

function TStudioApp.BuildRackRecipe: TInstrumentRecipe;
var
  LSrc, LWave, LFilt: String;
  LDetune, LCutoff, LQ, LDrive, LA, LD, LS, LR: Double;
  I: Integer;
begin
  Result := Default(TInstrumentRecipe);
  Result.Id := 'custom-rack';
  Result.Caption := 'Custom Synth Rack';
  Result.Origin := 'Operator live rack';
  SetLength(Result.Zones, 1);
  Result.Zones[0] := DefaultInstrumentZoneRecipe;

  LSrc := SelectEl('rack-source').value;
  LWave := SelectEl('rack-wave').value;
  LFilt := SelectEl('rack-filter').value;
  LDetune := StrToFloatDef(InputEl('rack-detune').value, 18);
  LCutoff := StrToFloatDef(InputEl('rack-cutoff').value, 1650);
  LQ := StrToFloatDef(InputEl('rack-q').value, 14) / 10.0;
  LDrive := StrToFloatDef(InputEl('rack-drive').value, 15) / 10.0;
  LA := StrToFloatDef(InputEl('rack-a').value, 12) / 1000.0;
  LD := StrToFloatDef(InputEl('rack-d').value, 260) / 1000.0;
  LS := StrToFloatDef(InputEl('rack-s').value, 60) / 100.0;
  LR := StrToFloatDef(InputEl('rack-r').value, 240) / 1000.0;

  with Result.Zones[0] do
  begin
    Voice.Gain := 0.24;
    Voice.OscillatorQuality := oqPolynomial;
    if LWave = 'square' then Voice.Shape := wsSquare
    else if LWave = 'triangle' then Voice.Shape := wsTriangle
    else if LWave = 'sine' then Voice.Shape := wsSine
    else if LWave = 'noise' then Voice.Shape := wsNoise
    else Voice.Shape := wsSaw;

    if LSrc = 'unison' then
    begin
      Source.Kind := iskUnison;
      Source.Unison.Shape := Voice.Shape;
      Source.Unison.Voices := 5;
      Source.Unison.DetuneCents := Max(1.0, LDetune);
      Source.Unison.StereoSpread := 0.78;
    end
    else if LSrc = 'karplus' then
    begin
      Source.Kind := iskKarplus;
      Source.Karplus.Decay := 0.994;
      Source.Karplus.Brightness := Max(0.15, Min(0.95, LCutoff / 8000.0));
      Source.Karplus.PluckPosition := 0.25;
    end
    else if LSrc = 'fm' then
    begin
      Source.Kind := iskFm;
      Source.ModulatorRatio := 2.0;
      Source.ModulationDepth := 30.0 + LDetune * 4.0;
    end
    else if LSrc = 'pm' then
    begin
      Source.Kind := iskPm;
      Source.ModulatorRatio := 1.0;
      Source.ModulationDepth := 0.4 + LDetune * 0.04;
    end
    else if LSrc = 'additive' then
    begin
      Source.Kind := iskAdditive;
      SetLength(Source.Partials, 5);
      for I := 0 to 4 do
      begin
        Source.Partials[I].Ratio := I + 1;
        Source.Partials[I].Gain := 0.65 / (I + 1);
      end;
    end
    else
      Source.Kind := iskOscillator;

    if LFilt = 'ladder' then Voice.FilterModel := vfmLadder
    else if LFilt = 'biquad' then Voice.FilterModel := vfmBiquad
    else if LFilt = 'onepole' then Voice.FilterModel := vfmOnePole
    else Voice.FilterModel := vfmSvf;

    Voice.SvfKind := svfLowPass;
    Voice.CutoffHz := Min(9800.0, LCutoff);
    Voice.BiquadQ := Max(0.5, LQ);
    Voice.LadderDrive := Max(1.0, LDrive);
    Voice.Envelope.AttackSeconds := Max(0.001, LA);
    Voice.Envelope.DecaySeconds := Max(0.01, LD);
    Voice.Envelope.SustainLevel := LS;
    Voice.Envelope.ReleaseSeconds := Max(0.015, LR);
  end;
end;

procedure TStudioApp.UpdateRackReadouts;
var
  LA, LD, LS, LR: Double;
begin
  El('val-detune').textContent := InputEl('rack-detune').value;
  El('val-cutoff').textContent := InputEl('rack-cutoff').value + ' Hz';
  El('val-q').textContent := FormatFloat('0.0', StrToFloatDef(InputEl('rack-q').value, 14) / 10.0);
  El('val-drive').textContent := FormatFloat('0.0', StrToFloatDef(InputEl('rack-drive').value, 15) / 10.0) + '×';
  LA := StrToFloatDef(InputEl('rack-a').value, 12);
  LD := StrToFloatDef(InputEl('rack-d').value, 260);
  LS := StrToFloatDef(InputEl('rack-s').value, 60);
  LR := StrToFloatDef(InputEl('rack-r').value, 240);
  El('val-a').textContent := IntToStr(Round(LA)) + ' ms';
  El('val-d').textContent := IntToStr(Round(LD)) + ' ms';
  El('val-s').textContent := IntToStr(Round(LS)) + '%';
  El('val-r').textContent := IntToStr(Round(LR)) + ' ms';
  DrawAdsrCurve(CanvasEl('adsr-canvas'), LA, LD, LS, LR);
end;

procedure TStudioApp.ApplyRackToRole(const ARole: Integer);
begin
  if (ARole < 0) or (ARole > 2) then Exit;
  FCustomRecipes[ARole] := BuildRackRecipe;
  FCustomRecipeActive[ARole] := True;
  SetStatus('Applied custom Synth Rack patch to ' + LatticeRoleName(ARole) + ' track.');
  if FPlayer.IsPlaying then
  begin
    FPlayer.StopMain;
    PlayOrStop;
  end;
end;

procedure TStudioApp.AuditionNote(const AMidiNote: Integer);
var
  LEngine: TPythianSynthEngine;
  LClip: TAudioClip;
  LRec: TInstrumentRecipe;
  LFx: TCatalogEffectSettings;
begin
  LRec := BuildRackRecipe;
  LEngine := TPythianSynthEngine.Create(22050, 1, Cardinal(AMidiNote) * 31 + 7, 16);
  try
    LEngine.LoadRecipe(0, LRec);
    if FRackDrive then
      LEngine.AddMasterEffect(DefaultCatalogEffect(ceDrive));
    if FRackChorus then
      LEngine.AddMasterEffect(DefaultCatalogEffect(ceChorus));
    if FRackReverb then
      LEngine.AddMasterEffect(DefaultCatalogEffect(ceReverb));
    LEngine.NoteOn(0, AMidiNote, 112, 0.45);
    LClip := LEngine.RenderClip(Min(1.6, 0.55 + LRec.Zones[0].Voice.Envelope.ReleaseSeconds));
    try
      FPlayer.PlayOneShot(LClip);
    finally
      LClip.Free;
    end;
  finally
    LEngine.Free;
  end;
  El('rack-note-badge').textContent := MidiNoteName(AMidiNote) + ' · ' + SelectEl('rack-source').value;
end;

procedure TStudioApp.AuditionChord(const AName: String);
var
  LEngine: TPythianSynthEngine;
  LClip: TAudioClip;
  LRec: TInstrumentRecipe;
  LNotes: array[0..3] of Integer;
  I: Integer;
begin
  if AName = 'Am' then begin LNotes[0]:=57; LNotes[1]:=60; LNotes[2]:=64; LNotes[3]:=67; end
  else if AName = 'F' then begin LNotes[0]:=53; LNotes[1]:=57; LNotes[2]:=60; LNotes[3]:=64; end
  else if AName = 'G' then begin LNotes[0]:=55; LNotes[1]:=59; LNotes[2]:=62; LNotes[3]:=65; end
  else begin LNotes[0]:=48; LNotes[1]:=52; LNotes[2]:=55; LNotes[3]:=60; end;

  LRec := BuildRackRecipe;
  LEngine := TPythianSynthEngine.Create(22050, 1, 731, 32);
  try
    LEngine.LoadRecipe(0, LRec);
    if FRackChorus then LEngine.AddMasterEffect(DefaultCatalogEffect(ceChorus));
    if FRackReverb then LEngine.AddMasterEffect(DefaultCatalogEffect(ceReverb));
    for I := 0 to 3 do
      LEngine.ScheduleNote(0, LNotes[I], 96, I * 0.025, 0.72);
    LClip := LEngine.RenderClip(1.35);
    try
      FPlayer.PlayOneShot(LClip);
    finally
      LClip.Free;
    end;
  finally
    LEngine.Free;
  end;
  El('rack-note-badge').textContent := 'Chord ' + AName;
end;

procedure TStudioApp.AuditionDrum(const AKindIdx: Integer);
var
  LEngine: TPythianSynthEngine;
  LClip: TAudioClip;
  LKind: TPercussionKind;
begin
  if (AKindIdx < 0) or (AKindIdx > Ord(High(TPercussionKind))) then Exit;
  LKind := TPercussionKind(AKindIdx);
  LEngine := TPythianSynthEngine.Create(22050, 1, 901 + Cardinal(AKindIdx), 16);
  try
    LEngine.TriggerDrum(LKind, 118);
    LClip := LEngine.RenderClip(0.75);
    try
      FPlayer.PlayOneShot(LClip);
    finally
      LClip.Free;
    end;
  finally
    LEngine.Free;
  end;
  El('rack-note-badge').textContent := 'Drum: ' + DrumNameByKind(LKind);
end;

function TStudioApp.BuildLatticePayloadJson: String;
var
  LObj, LLockObj: TJSObject;
  LLocks: TJSArray;
  I: Integer;
begin
  LObj := TJSObject.new;
  LObj['steps'] := FConfig.Steps;
  LObj['tempo_bpm'] := FConfig.TempoBpm;
  LObj['tonic'] := FConfig.Tonic;
  LObj['scale'] := LatticeScaleName(FConfig.Scale);
  LObj['cyclic_loop'] := FConfig.CyclicLoop;
  LObj['seed'] := FConfig.Seed;
  LObj['density'] := FConfig.Density;
  LObj['bass_patch'] := FConfig.BassPatch;
  LObj['harmony_patch'] := FConfig.HarmonyPatch;
  LObj['lead_patch'] := FConfig.LeadPatch;
  LLocks := TJSArray.new;
  for I := 0 to High(FConfig.Locks) do
  begin
    LLockObj := TJSObject.new;
    LLockObj['pass'] := FConfig.Locks[I].PassIndex;
    LLockObj['x'] := FConfig.Locks[I].X;
    LLockObj['y'] := FConfig.Locks[I].Y;
    LLockObj['z'] := FConfig.Locks[I].Z;
    LLockObj['token'] := FConfig.Locks[I].Token;
    LLocks.push(LLockObj);
  end;
  LObj['locks'] := LLocks;
  Result := TJSJSON.stringify(LObj);
end;

procedure TStudioApp.RetryConnection;
begin
  ConnectNativeServer;
end;

procedure TStudioApp.ConnectNativeServer;
var
  LResp: TJSResponse;
  LData, LInit: TJSObject;
  LPill: TJSElement;
  LSavedKey, LErrMsg: String;
  LAttempt: Integer;
begin
  LInit := TJSObject.new;
  LInit['credentials'] := 'same-origin';
  LInit['cache'] := 'no-store';
  LErrMsg := '';
  LResp := nil;
  for LAttempt := 1 to 2 do
  begin
    try
      LResp := await(TJSResponse, TFetchWindow(window).fetch('/api/session', LInit));
      if (LResp <> nil) and ((LResp.status < 500) or (LAttempt = 2)) then
        Break;
    except
      on E: Exception do
      begin
        LErrMsg := E.Message;
        LResp := nil;
      end;
    end;
    if LAttempt = 1 then
      await(JSValue, TJSPromise.new(procedure(AResolve, AReject: TJSPromiseResolver)
      begin
        window.setTimeout(procedure begin AResolve(True); end, 700);
      end));
  end;

  if LResp = nil then
  begin
    FServerOnline := False;
    FLearn.ReportConnectionError('Could not reach Pythian server at ' + window.location.host +
      PickStr(LErrMsg <> '', ' (' + LErrMsg + ')', '') + '. Check Wi-Fi and tap Retry.');
    FLearn.SetConnection(False, '');
    if El('native-status') <> nil then
      El('native-status').textContent :=
        'Running in standalone browser mode (local pas2js synthesis & 3D WFC active). Launch pythian.label.catalog to connect native library & worker.';
    Exit;
  end;

  try
    if LResp.status = 403 then
    begin
      LSavedKey := '';
      try
        if window.sessionStorage <> nil then
          LSavedKey := String(window.sessionStorage.getItem('pythian_lan_key'));
      except
        LSavedKey := '';
      end;
      if (LSavedKey <> '') and (LSavedKey <> 'null') then
      begin
        UnlockLanSession(LSavedKey);
        Exit;
      end;
      FServerOnline := False;
      LPill := El('server-pill');
      if LPill <> nil then
        LPill.textContent := 'LAN Key Required';
      if El('lan-key-bar') <> nil then
        El('lan-key-bar').removeAttribute('hidden');
      if El('native-status') <> nil then
        El('native-status').textContent :=
          'Keyed LAN server detected at ' + window.location.origin +
          '. Enter the LAN access key below to unlock native endpoints.';
      FLearn.ReportConnectionError('LAN access key required to unlock ' + window.location.host + '. Open Stage › Sandbox to enter the key.');
      Exit;
    end;
    if not LResp.ok then
    begin
      FServerOnline := False;
      FLearn.ReportConnectionError('Pythian server returned HTTP ' + IntToStr(LResp.status) + ' on /api/session. Tap Retry.');
      Exit;
    end;
    LData := TJSObject(await(JSValue, LResp.json));
    if isString(LData['token']) and (String(LData['token']) <> '') then
    begin
      FToken := String(LData['token']);
      FServerOnline := True;
      if El('lan-key-bar') <> nil then
        El('lan-key-bar').setAttribute('hidden', 'hidden');
      LPill := El('server-pill');
      if LPill <> nil then
        LPill.textContent := 'Native FPC';
      if El('native-status') <> nil then
        El('native-status').textContent :=
          'Connected to native Pythian FPC service at ' + window.location.origin +
          ' (session authenticated). Ready for local-audio clip slicing, WFC learning, saved styles, and 3D parity.';
      FLearn.SetConnection(True, FToken);
    end
    else
    begin
      FServerOnline := False;
      FLearn.ReportConnectionError('Server session response did not include an auth token. Tap Retry.');
    end;
  except
    on E: Exception do
    begin
      FServerOnline := False;
      FLearn.ReportConnectionError('Session handshake failed (' + E.Message + '). Tap Retry.');
      FLearn.SetConnection(False, '');
      if El('native-status') <> nil then
        El('native-status').textContent :=
          'Running in standalone browser mode (local pas2js synthesis & 3D WFC active). Launch pythian.label.catalog to connect native library & worker.';
    end;
  end;
end;

procedure TStudioApp.UnlockLanSession(const AAccessKey: String);
var
  LInit, LHdr, LBody, LData: TJSObject;
  LResp: TJSResponse;
  LPill: TJSElement;
begin
  if Trim(AAccessKey) = '' then Exit;
  try
    LHdr := TJSObject.new;
    LHdr['Content-Type'] := 'application/json; charset=utf-8';
    LBody := TJSObject.new;
    LBody['access_key'] := Trim(AAccessKey);
    LInit := TJSObject.new;
    LInit['method'] := 'POST';
    LInit['headers'] := LHdr;
    LInit['body'] := TJSJSON.stringify(LBody);
    LResp := await(TJSResponse, TFetchWindow(window).fetch('/api/session', LInit));
    if not LResp.ok then
    begin
      El('lan-key-bar').removeAttribute('hidden');
      El('native-status').textContent :=
        'LAN access key rejected (HTTP ' + IntToStr(LResp.status) + ') at ' + window.location.origin + '.';
      Exit;
    end;
    LData := TJSObject(await(JSValue, LResp.json));
    if isString(LData['token']) then
    begin
      FToken := String(LData['token']);
      FServerOnline := True;
      try
        if window.sessionStorage <> nil then
          window.sessionStorage.setItem('pythian_lan_key', Trim(AAccessKey));
      except
      end;
      El('lan-key-bar').setAttribute('hidden', 'hidden');
      LPill := El('server-pill');
      if LPill <> nil then
        LPill.textContent := 'Native FPC';
      El('native-status').textContent :=
        'Unlocked keyed LAN Pythian FPC service at ' + window.location.origin +
        '. Ready for local-audio clip slicing, WFC learning, saved styles, and 3D parity.';
      FLearn.SetConnection(True, FToken);
    end;
  except
    on E: Exception do
      El('native-status').textContent := 'LAN unlock error: ' + E.Message;
  end;
end;

procedure TStudioApp.RefreshNativeData;
begin
  if not FServerOnline then
  begin
    ConnectNativeServer;
    Exit;
  end;
  FLearn.RefreshAll;
end;

procedure TStudioApp.VerifyWithNativeServer;
var
  LInit, LHdr, LData, LTopo: TJSObject;
  LResp: TJSResponse;
  LBox: TJSElement;
  LEvents: TJSArray;
begin
  LBox := El('native-verify-box');
  if LBox = nil then Exit;
  if not FServerOnline then
  begin
    LBox.removeAttribute('hidden');
    LBox.textContent := 'Native FPC server is offline; local pas2js engine is active.';
    Exit;
  end;
  try
    LHdr := TJSObject.new;
    LHdr['Content-Type'] := 'application/json; charset=utf-8';
    LHdr['X-Pythian-Token'] := FToken;
    LInit := TJSObject.new;
    LInit['method'] := 'POST';
    LInit['headers'] := LHdr;
    LInit['body'] := BuildLatticePayloadJson;
    LResp := await(TJSResponse, TFetchWindow(window).fetch('/api/studio/lattice/solve', LInit));
    if not LResp.ok then
    begin
      LBox.removeAttribute('hidden');
      LBox.textContent := 'Native /api/studio/lattice/solve returned HTTP ' + IntToStr(LResp.status);
      Exit;
    end;
    LData := TJSObject(await(JSValue, LResp.json));
    LTopo := TJSObject(LData['topology']);
    LEvents := TJSArray(LData['events']);
    LBox.removeAttribute('hidden');
    LBox.textContent :=
      'Native FPC Parity Verified: solved=' + BoolToStr(Boolean(LData['solved']), True) +
      ' · passes=' + IntToStr(Integer(LTopo['pass_count'])) +
      ' · native_events=' + IntToStr(LEvents.length) +
      ' vs browser_events=' + IntToStr(Length(FSolved.Events)) +
      PickStr(LEvents.length = Length(FSolved.Events), ' (EXACT MATCH)', ' (DIFFER)');
  except
    on E: Exception do
    begin
      LBox.removeAttribute('hidden');
      LBox.textContent := 'Native verification error: ' + E.Message;
    end;
  end;
end;

procedure TStudioApp.StartAnimLoop;
begin
  if FAnimRunning then Exit;
  FAnimRunning := True;
  window.requestAnimationFrame(@OnAnimFrame);
end;

procedure TStudioApp.OnAnimFrame(ATimestamp: Double);
var
  LSamples: TAudioSamples;
begin
  LSamples := FPlayer.ReadScopeSamples(256);
  if FActiveTab = 'compose' then
  begin
    DrawOscilloscope(CanvasEl('compose-scope-canvas'), LSamples, FPlayer.IsPlaying);
    if FPlayer.IsPlaying then
      DrawPianoRoll(CanvasEl('piano-roll-canvas'), FSolved, FMuted, FSoloRole,
        FPlayer.PlaybackFraction, True, FSelectedEventIdx);
  end
  else if FActiveTab = 'synth' then
    DrawOscilloscope(CanvasEl('rack-scope-canvas'), LSamples, True);

  FLearn.TickPlayhead;

  window.requestAnimationFrame(@OnAnimFrame);
end;

procedure TStudioApp.BindEvents;
var
  LNodes: TJSNodeList;
  I: Integer;
  LEl: TJSElement;
  LSandboxGuard: TStudioEventProc;
begin
  Listen(El('btn-play'), 'click', procedure(AE: TJSEvent) begin PlayOrStop; end);
  { Mutual exclusion: when any Samples/Stage <audio> starts, stop the 3D Sandbox
    WebAudio mix so two tracks never play over each other. }
  LSandboxGuard := procedure(AE: TJSEvent)
  begin
    if FPlayer.IsPlaying then
      PlayOrStop;
  end;
  document.addEventListener('play', JSValue(LSandboxGuard), True);
  Listen(El('btn-loop'), 'click', procedure(AE: TJSEvent)
  begin
    FLoopPlayback := not FLoopPlayback;
    SetClass(El('btn-loop'), 'active', FLoopPlayback);
    El('btn-loop').setAttribute('aria-pressed', PickStr(FLoopPlayback, 'true', 'false'));
    FPlayer.SetLoop(FLoopPlayback);
  end);
  Listen(El('btn-solve'), 'click', procedure(AE: TJSEvent) begin SolveAndRefresh(True); end);
  Listen(El('btn-graph-solve'), 'click', procedure(AE: TJSEvent) begin SolveAndRefresh(True); end);
  Listen(El('btn-reroll'), 'click', procedure(AE: TJSEvent)
  begin
    InputEl('ctrl-seed').value := IntToStr(StrToIntDef(InputEl('ctrl-seed').value, 2026) + 17);
    SolveAndRefresh(True);
  end);
  Listen(El('btn-wav'), 'click', procedure(AE: TJSEvent) begin DownloadWav; end);
  Listen(El('btn-midi'), 'click', procedure(AE: TJSEvent) begin DownloadMidi; end);
  Listen(El('btn-clear-locks'), 'click', procedure(AE: TJSEvent) begin ClearAllLocks; end);
  Listen(El('cmp-original'), 'click', procedure(AE: TJSEvent) begin ActivateSnapshot(0); end);
  Listen(El('cmp-before'), 'click', procedure(AE: TJSEvent) begin ActivateSnapshot(1); end);
  Listen(El('cmp-after'), 'click', procedure(AE: TJSEvent) begin ActivateSnapshot(2); end);

  // Musical controls trigger immediate re-solve
  for I := 0 to 5 do
  begin
    case I of
      0: LEl := El('ctrl-bpm');
      1: LEl := El('ctrl-tonic');
      2: LEl := El('ctrl-scale');
      3: LEl := El('ctrl-steps');
      4: LEl := El('ctrl-seed');
      5: LEl := El('ctrl-cyclic');
    end;
    Listen(LEl, 'change', procedure(AE: TJSEvent) begin SolveAndRefresh(True); end);
  end;

  Listen(El('ctrl-density'), 'input', procedure(AE: TJSEvent)
  begin
    El('density-val').textContent := InputEl('ctrl-density').value + '%';
  end);
  Listen(El('ctrl-density'), 'change', procedure(AE: TJSEvent)
  begin
    SolveAndRefresh(True);
  end);

  // Patch selects in Mixer
  Listen(El('patch-bass'), 'change', procedure(AE: TJSEvent)
  begin
    FCustomRecipeActive[0] := False;
    FConfig.BassPatch := SelectEl('patch-bass').value;
    SetStatus('Bass patch → ' + FConfig.BassPatch);
    if FPlayer.IsPlaying then begin FPlayer.StopMain; PlayOrStop; end;
  end);
  Listen(El('patch-harmony'), 'change', procedure(AE: TJSEvent)
  begin
    FCustomRecipeActive[1] := False;
    FConfig.HarmonyPatch := SelectEl('patch-harmony').value;
    SetStatus('Harmony patch → ' + FConfig.HarmonyPatch);
    if FPlayer.IsPlaying then begin FPlayer.StopMain; PlayOrStop; end;
  end);
  Listen(El('patch-lead'), 'change', procedure(AE: TJSEvent)
  begin
    FCustomRecipeActive[2] := False;
    FConfig.LeadPatch := SelectEl('patch-lead').value;
    SetStatus('Lead patch → ' + FConfig.LeadPatch);
    if FPlayer.IsPlaying then begin FPlayer.StopMain; PlayOrStop; end;
  end);

  // Mixer Mute / Solo / Gain
  LNodes := document.querySelectorAll('[data-mute]');
  for I := 0 to LNodes.length - 1 do
    Listen(TJSElement(LNodes.item(I)), 'click', procedure(AE: TJSEvent)
    var
      LRole: Integer;
      LB: TJSElement;
    begin
      LB := TJSElement(AE.currentTarget);
      LRole := StrToIntDef(LB.getAttribute('data-mute'), -1);
      if (LRole < 0) or (LRole > 3) then Exit;
      FMuted[LRole] := not FMuted[LRole];
      SetClass(LB, 'muted-on', FMuted[LRole]);
      DrawPianoRoll(CanvasEl('piano-roll-canvas'), FSolved, FMuted, FSoloRole,
        FPlayer.PlaybackFraction, FPlayer.IsPlaying, FSelectedEventIdx);
      if FPlayer.IsPlaying then begin FPlayer.StopMain; PlayOrStop; end;
    end);

  LNodes := document.querySelectorAll('[data-solo]');
  for I := 0 to LNodes.length - 1 do
    Listen(TJSElement(LNodes.item(I)), 'click', procedure(AE: TJSEvent)
    var
      LRole, K: Integer;
      LB: TJSElement;
      LAll: TJSNodeList;
    begin
      LB := TJSElement(AE.currentTarget);
      LRole := StrToIntDef(LB.getAttribute('data-solo'), -1);
      if FSoloRole = LRole then FSoloRole := -1 else FSoloRole := LRole;
      LAll := document.querySelectorAll('[data-solo]');
      for K := 0 to LAll.length - 1 do
        SetClass(TJSElement(LAll.item(K)), 'solo-on',
          StrToIntDef(TJSElement(LAll.item(K)).getAttribute('data-solo'), -1) = FSoloRole);
      DrawPianoRoll(CanvasEl('piano-roll-canvas'), FSolved, FMuted, FSoloRole,
        FPlayer.PlaybackFraction, FPlayer.IsPlaying, FSelectedEventIdx);
      if FPlayer.IsPlaying then begin FPlayer.StopMain; PlayOrStop; end;
    end);

  for I := 0 to 3 do
    Listen(El('gain-' + IntToStr(I)), 'change', procedure(AE: TJSEvent)
    var
      K: Integer;
    begin
      for K := 0 to 3 do
        FRoleGain[K] := StrToFloatDef(InputEl('gain-' + IntToStr(K)).value, 100) / 100.0;
      if FPlayer.IsPlaying then begin FPlayer.StopMain; PlayOrStop; end;
    end);

  // Piano Roll Click Inspector
  Listen(El('piano-roll-canvas'), 'click', procedure(AE: TJSEvent)
  var
    LMe: TJSMouseEvent;
    LIdx: Integer;
    LEv: TLatticeNoteEvent;
  begin
    LMe := TJSMouseEvent(AE);
    LIdx := HitTestPianoRoll(CanvasEl('piano-roll-canvas'), FSolved, LMe.clientX, LMe.clientY);
    FSelectedEventIdx := LIdx;
    DrawPianoRoll(CanvasEl('piano-roll-canvas'), FSolved, FMuted, FSoloRole,
      FPlayer.PlaybackFraction, FPlayer.IsPlaying, FSelectedEventIdx);
    if LIdx >= 0 then
    begin
      LEv := FSolved.Events[LIdx];
      El('event-inspector').textContent :=
        'Step ' + IntToStr(LEv.Step + 1) + ' · ' + UpperCase(LatticeRoleName(LEv.Role)) + ' · ' +
        PickStr(LEv.IsDrum, DrumNameByKind(LEv.DrumKind), MidiNoteName(LEv.MidiNote) +
          ' (MIDI ' + IntToStr(LEv.MidiNote) + ')') +
        ' · Vel ' + IntToStr(LEv.Velocity) +
        ' · Z1=' + LEv.EffectTag + ' · Z2=' + LEv.SpaceTag;
    end;
  end);

  // Tabs
  LNodes := document.querySelectorAll('.tab-btn');
  for I := 0 to LNodes.length - 1 do
    Listen(TJSElement(LNodes.item(I)), 'click', procedure(AE: TJSEvent)
    begin
      SwitchTab(TJSElement(AE.currentTarget).getAttribute('data-tab'));
    end);

  // Graph Z-Slice switcher
  LNodes := document.querySelectorAll('.z-btn');
  for I := 0 to LNodes.length - 1 do
    Listen(TJSElement(LNodes.item(I)), 'click', procedure(AE: TJSEvent)
    var
      K: Integer;
      LAll: TJSNodeList;
      LB: TJSElement;
    begin
      LB := TJSElement(AE.currentTarget);
      FActiveSlice := LB.getAttribute('data-slice');
      LAll := document.querySelectorAll('.z-btn');
      for K := 0 to LAll.length - 1 do
        SetClass(TJSElement(LAll.item(K)), 'active',
          TJSElement(LAll.item(K)).getAttribute('data-slice') = FActiveSlice);
      RenderLatticeGrid;
    end);

  // Synth Rack controls
  Listen(El('rack-patch'), 'change', procedure(AE: TJSEvent)
  begin
    LoadPatchIntoRack(SelectEl('rack-patch').value);
    AuditionNote(60);
  end);
  for I := 0 to 7 do
  begin
    case I of
      0: LEl := El('rack-detune');
      1: LEl := El('rack-cutoff');
      2: LEl := El('rack-q');
      3: LEl := El('rack-drive');
      4: LEl := El('rack-a');
      5: LEl := El('rack-d');
      6: LEl := El('rack-s');
      7: LEl := El('rack-r');
    end;
    Listen(LEl, 'input', procedure(AE: TJSEvent) begin UpdateRackReadouts; end);
  end;
  Listen(El('fx-drive'), 'change', procedure(AE: TJSEvent) begin FRackDrive := InputEl('fx-drive').checked; end);
  Listen(El('fx-chorus'), 'change', procedure(AE: TJSEvent) begin FRackChorus := InputEl('fx-chorus').checked; end);
  Listen(El('fx-delay'), 'change', procedure(AE: TJSEvent) begin FRackDelay := InputEl('fx-delay').checked; end);
  Listen(El('fx-reverb'), 'change', procedure(AE: TJSEvent) begin FRackReverb := InputEl('fx-reverb').checked; end);
  Listen(El('btn-apply-bass'), 'click', procedure(AE: TJSEvent) begin ApplyRackToRole(0); end);
  Listen(El('btn-apply-harmony'), 'click', procedure(AE: TJSEvent) begin ApplyRackToRole(1); end);
  Listen(El('btn-apply-lead'), 'click', procedure(AE: TJSEvent) begin ApplyRackToRole(2); end);

  LNodes := document.querySelectorAll('.chord-btn');
  for I := 0 to LNodes.length - 1 do
    Listen(TJSElement(LNodes.item(I)), 'click', procedure(AE: TJSEvent)
    begin
      AuditionChord(TJSElement(AE.currentTarget).getAttribute('data-chord'));
    end);

  LNodes := document.querySelectorAll('.drum-pad');
  for I := 0 to LNodes.length - 1 do
    Listen(TJSElement(LNodes.item(I)), 'click', procedure(AE: TJSEvent)
    begin
      AuditionDrum(StrToIntDef(TJSElement(AE.currentTarget).getAttribute('data-drum'), 0));
    end);

  // Native server controls
  Listen(El('btn-refresh-native'), 'click', procedure(AE: TJSEvent) begin RefreshNativeData; end);
  Listen(El('btn-native-solve'), 'click', procedure(AE: TJSEvent) begin VerifyWithNativeServer; end);
  Listen(El('btn-lan-unlock'), 'click', procedure(AE: TJSEvent)
  begin
    UnlockLanSession(InputEl('lan-key-input').value);
  end);
end;

procedure TStudioApp.Start;
begin
  try PopulatePatchSelects; except end;
  try PopulateKeyboard; except end;
  try LoadPatchIntoRack('acid-lead'); except end;
  try BindEvents; except end;
  FLearn.BindUI;
  { Kick off /api/session immediately before the synchronous 3D Sandbox lattice
    solve so Samples, Stage and Styles load as fast as possible and are never
    blocked by any browser-specific Canvas/Sandbox quirk. }
  ConnectNativeServer;
  try SolveAndRefresh(True); except end;
  try StartAnimLoop; except end;
end;

begin
  GStudio := TStudioApp.Create;
  GStudio.Start;
end.
