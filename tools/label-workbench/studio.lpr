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
  pythian.audio,
  pythian.time,
  pythian.music,
  pythian.oscillator,
  pythian.svf,
  pythian.synth,
  pythian.percussion,
  pythian.source.wind,
  pythian.source.modal,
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
  pythian.studio.picker,
  pythian.studio.learn,
  pythian.studio.progress,
  pythian.studio.requests;

type
  TFetchWindow = class external name 'Window' (TJSWindow)
    function fetch(const AUrl: String): TJSPromise; overload;
    function fetch(const AUrl: String; const AInit: TJSObject): TJSPromise; overload;
  end;

  TStudioEventProc = reference to procedure(AE: TJSEvent);

  TStudioSnapshot = record
    Valid: Boolean;
    Config: TLatticeMusicConfig;
    Solved: TLatticeSolveResult;
  end;

  TStudioApp = class
  private
    FPlayer: TStudioAudioPlayer;
    FPicker: TStudioInstrumentPicker;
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
    FRackBaseRecipe: TInstrumentRecipe;
    FRackHasBase: Boolean;
    FRackEdited: Boolean;
    FRackDrumChar: TPercussionCharacter;
    FActiveTab: String;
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
    procedure PopulateDrumKitSelects;
    procedure UpdateDrumPadLabels;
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
    function CurrentRolePatch(const ARole: Integer): String;
    procedure OpenCustomInstrumentPicker(const ATitle: String; const ADefaultRole: Integer;
      const ACurrentId: String; const AOnPick: TLearnInstPicked);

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
    pkCowbell: Result := 'Cowbell';
  else
    Result := 'Drum';
  end;
end;

function PickStr(const ACond: Boolean; const AT, AF: String): String;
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

constructor TStudioApp.Create;
var
  I: Integer;
begin
  inherited Create;
  FPlayer := TStudioAudioPlayer.Create;
  FPlayer.OnEnded := @OnPlaybackEnded;
  FLearn := TStudioLearnWorkbench.Create(@CurrentRolePatch, @SwitchTab);
  FLearn.SetReconnectHandler(@RetryConnection);
  FLearn.SetInstrumentPicker(@OpenCustomInstrumentPicker);
  FConfig := DefaultLatticeMusicConfig;
  FRecipes := BuiltInInstrumentRecipes;
  FPicker := TStudioInstrumentPicker.Create(FRecipes, FPlayer);
  FRackHasBase := False;
  FRackEdited := False;
  FRackDrumChar := pcRichStudio;
  FActiveTab := 'library';
  FSoloRole := -1;
  FLoopPlayback := True;
  FSelectedEventIdx := -1;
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
  FPicker.Free;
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

procedure TStudioApp.OpenCustomInstrumentPicker(const ATitle: String;
  const ADefaultRole: Integer; const ACurrentId: String;
  const AOnPick: TLearnInstPicked);
begin
  if FPicker = nil then Exit;
  FPicker.OpenForCustomPick(ATitle, ADefaultRole, ACurrentId,
    procedure(const AInstrumentId: String)
    begin
      if Assigned(AOnPick) then
        AOnPick(AInstrumentId);
    end);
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
begin
  FPicker.AttachInstrumentSelect('patch-bass', 'Choose Bass Instrument', 0);
  FPicker.AttachInstrumentSelect('patch-harmony', 'Choose Harmony / Chords Instrument', 1);
  FPicker.AttachInstrumentSelect('patch-lead', 'Choose Lead Instrument', 2);
  FPicker.AttachInstrumentSelect('rack-patch', 'Choose Synth & FX Rack Instrument', -1);
  FPicker.AttachInstrumentSelect('reperf-bass', 'Swap Bass Instrument', 0);
  FPicker.AttachInstrumentSelect('reperf-harmony', 'Swap Chords Instrument', 1);
  FPicker.AttachInstrumentSelect('reperf-lead', 'Swap Lead Instrument', 2);
  FPicker.AttachPaletteSelect('learn-sound-palette');
  FPicker.BindModalEvents;

  if SelectEl('patch-bass') <> nil then SelectEl('patch-bass').value := FConfig.BassPatch;
  if SelectEl('patch-harmony') <> nil then SelectEl('patch-harmony').value := FConfig.HarmonyPatch;
  if SelectEl('patch-lead') <> nil then SelectEl('patch-lead').value := FConfig.LeadPatch;
  if SelectEl('rack-patch') <> nil then SelectEl('rack-patch').value := 'shakuhachi';
  if SelectEl('reperf-bass') <> nil then SelectEl('reperf-bass').value := FConfig.BassPatch;
  if SelectEl('reperf-harmony') <> nil then SelectEl('reperf-harmony').value := FConfig.HarmonyPatch;
  if SelectEl('reperf-lead') <> nil then SelectEl('reperf-lead').value := FConfig.LeadPatch;
  FPicker.SyncAllTriggers;
  PopulateDrumKitSelects;
end;

procedure TStudioApp.PopulateDrumKitSelects;
var
  LIds: array[0..2] of String;
  S: Integer;
  LSel: TJSHTMLSelectElement;
  LOpt: TJSHTMLOptionElement;
  LChar: TPercussionCharacter;
begin
  LIds[0] := 'rack-drum-kit';
  LIds[1] := 'learn-drum-kit';
  LIds[2] := 'reperf-drum-kit';
  for S := 0 to 2 do
  begin
    LSel := SelectEl(LIds[S]);
    if LSel = nil then Continue;
    LSel.innerHTML := '';
    if S > 0 then
    begin
      LOpt := TJSHTMLOptionElement(document.createElement('option'));
      LOpt.value := 'auto';
      LOpt.textContent := 'Auto · Match Audio & Palette';
      LSel.appendChild(LOpt);
    end;
    for LChar := Low(TPercussionCharacter) to High(TPercussionCharacter) do
    begin
      LOpt := TJSHTMLOptionElement(document.createElement('option'));
      LOpt.value := PercussionCharacterKey(LChar);
      LOpt.textContent := PercussionCharacterLabel(LChar);
      LSel.appendChild(LOpt);
    end;
    if S = 0 then LSel.value := PercussionCharacterKey(FRackDrumChar)
    else LSel.value := 'auto';
  end;
  UpdateDrumPadLabels;
end;

procedure TStudioApp.UpdateDrumPadLabels;
var
  LNodes: TJSNodeList;
  I, LIdx: Integer;
  LB: TJSElement;
  LTitle, LSub: String;
begin
  LNodes := document.querySelectorAll('#drum-pads .drum-pad');
  for I := 0 to LNodes.length - 1 do
  begin
    LB := TJSElement(LNodes.item(I));
    LIdx := StrToIntDef(LB.getAttribute('data-drum'), -1);
    case FRackDrumChar of
      pcWorldHand:
        case LIdx of
          0: begin LTitle := 'Djembe / Taiko'; LSub := 'Deep Hand Bass'; end;
          1: begin LTitle := 'Djembe Slap'; LSub := 'Tabla / Cajón Snap'; end;
          2: begin LTitle := 'Shaker'; LSub := 'Maraca / Caxixi'; end;
          3: begin LTitle := 'Cabasa'; LSub := 'Shekere Sweep'; end;
          4: begin LTitle := 'Handclap'; LSub := 'Organic Clap'; end;
          5: begin LTitle := 'Conga'; LSub := 'Hand Membrane'; end;
          6: begin LTitle := 'Wood Clave'; LSub := 'Hardwood Click'; end;
          7: begin LTitle := 'Hand Bell'; LSub := 'Small Bronze Gong'; end;
        else
          begin LTitle := 'Agogô Bell'; LSub := 'Dual Bronze Bell'; end;
        end;
      pcOrchestral:
        case LIdx of
          0: begin LTitle := 'Gran Cassa'; LSub := 'Timpani Boom'; end;
          1: begin LTitle := 'Concert Snare'; LSub := 'Taut Gut/Wire'; end;
          2: begin LTitle := 'Woodblock'; LSub := 'Crisp Tick'; end;
          3: begin LTitle := 'Susp. Cymbal'; LSub := 'Orchestral Swell'; end;
          4: begin LTitle := 'Whip / Clap'; LSub := 'Sharp Crack'; end;
          5: begin LTitle := 'Tenor Drum'; LSub := 'Concert Tom'; end;
          6: begin LTitle := 'Rim Click'; LSub := 'Woody Rim'; end;
          7: begin LTitle := 'Tam-Tam'; LSub := 'Orchestral Gong'; end;
        else
          begin LTitle := 'Triangle'; LSub := 'Concert Shimmer'; end;
        end;
      pcBrushedJazz:
        case LIdx of
          0: begin LTitle := 'Bebop Kick'; LSub := 'Wool Felt Beater'; end;
          1: begin LTitle := 'Brush Snare'; LSub := 'Wire Brush Sweep'; end;
          2: begin LTitle := 'Closed Hat'; LSub := 'Feathered Chick'; end;
          3: begin LTitle := 'Sizzle Hat'; LSub := 'Warm Jazz Wash'; end;
          4: begin LTitle := 'Snap / Clap'; LSub := 'Intimate Accent'; end;
          5: begin LTitle := 'Jazz Tom'; LSub := 'High Open Ring'; end;
          6: begin LTitle := 'Cross-Stick'; LSub := 'Dry Maple Rim'; end;
          7: begin LTitle := 'Turkish Ride'; LSub := 'Dry Bronze Ping'; end;
        else
          begin LTitle := 'Ride Bell'; LSub := 'Dry Bronze Bell'; end;
        end;
      pcAnalog808:
        case LIdx of
          0: begin LTitle := '808 Kick'; LSub := 'Long Sub Boom'; end;
          1: begin LTitle := '808 Snare'; LSub := 'Dual Tone + Snap'; end;
          2: begin LTitle := '808 Hat'; LSub := 'Tight Metallic'; end;
          3: begin LTitle := '808 Open Hat'; LSub := 'Analog Sizzle'; end;
          4: begin LTitle := '808 Clap'; LSub := 'Multi-Burst'; end;
          5: begin LTitle := '808 Tom'; LSub := 'Sine Pitch Drop'; end;
          6: begin LTitle := '808 Rim'; LSub := 'Short Click'; end;
          7: begin LTitle := '808 Cymbal'; LSub := 'Metallic Ring'; end;
        else
          begin LTitle := '808 Cowbell'; LSub := 'Dual Square Bell'; end;
        end;
    else
      case LIdx of
        0: begin LTitle := 'Kick'; LSub := 'Sub + Beater'; end;
        1: begin LTitle := 'Snare'; LSub := 'Shell + Wire'; end;
        2: begin LTitle := 'Closed Hat'; LSub := 'Tight Bronze'; end;
        3: begin LTitle := 'Open Hat'; LSub := 'Sizzle Decay'; end;
        4: begin LTitle := 'Clap'; LSub := 'Multi-Burst'; end;
        5: begin LTitle := 'Tom'; LSub := 'Resonant Shell'; end;
        6: begin LTitle := 'Rimshot'; LSub := 'Woody Click'; end;
        7: begin LTitle := 'Ride'; LSub := 'Shimmer Bell'; end;
      else
        begin LTitle := 'Cowbell'; LSub := 'Metallic Rock Bell'; end;
      end;
    end;
    LB.innerHTML := '<strong>' + LTitle + '</strong><span>' + LSub + '</span>';
  end;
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
  FPicker.SyncAllTriggers;
end;

procedure TStudioApp.SwitchTab(const ATab: String);
var
  LButtons, LPanels: TJSNodeList;
  I: Integer;
  LB: TJSElement;
  LName: String;
begin
  FActiveTab := ATab;
  LButtons := document.querySelectorAll('.tab-btn');
  for I := 0 to LButtons.length - 1 do
  begin
    LB := TJSElement(LButtons.item(I));
    LName := LB.getAttribute('data-tab');
    if LName = ATab then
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
    if LB.id = 'tab-' + ATab then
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
  if ATab = 'compose' then
    DrawPianoRoll(CanvasEl('piano-roll-canvas'), FSolved, FMuted, FSoloRole,
      FPlayer.PlaybackFraction, FPlayer.IsPlaying, FSelectedEventIdx)
  else if ATab = 'synth' then
    UpdateRackReadouts
  else if ATab = 'library' then
    RefreshNativeData;
  if FLearn <> nil then
    FLearn.SetOpenMicTabVisible(ATab = 'openmic');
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
    LEngine.SetDrumCharacter(FRackDrumChar);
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

procedure TStudioApp.LoadPatchIntoRack(const APatchId: String);
var
  LR: TInstrumentRecipe;
  LZ: TInstrumentZoneRecipe;
begin
  LR := FindInstrumentRecipe(FRecipes, APatchId);
  FRackBaseRecipe := CopyInstrumentRecipe(LR);
  FRackHasBase := True;
  FRackEdited := False;
  LZ := LR.Zones[0];
  case LZ.Source.Kind of
    iskUnison: SelectEl('rack-source').value := 'unison';
    iskKarplus: SelectEl('rack-source').value := 'karplus';
    iskFm: SelectEl('rack-source').value := 'fm';
    iskPm: SelectEl('rack-source').value := 'pm';
    iskAdditive: SelectEl('rack-source').value := 'additive';
    iskWind: SelectEl('rack-source').value := 'wind';
    iskModal: SelectEl('rack-source').value := 'modal';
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
  LSrc, LWave, LFilt, LBaseSrc: String;
  LDetune, LCutoff, LQ, LDrive, LA, LD, LS, LR: Double;
  I: Integer;
begin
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

  { Preserve full multi-zone physical recipe (Karplus, Wind, Modal, Additive,
    Wavetable, Automation curves) when auditioning or tweaking a built-in patch! }
  if FRackHasBase and (Length(FRackBaseRecipe.Zones) > 0) then
  begin
    case FRackBaseRecipe.Zones[0].Source.Kind of
      iskUnison: LBaseSrc := 'unison';
      iskKarplus: LBaseSrc := 'karplus';
      iskFm: LBaseSrc := 'fm';
      iskPm: LBaseSrc := 'pm';
      iskAdditive: LBaseSrc := 'additive';
      iskWind: LBaseSrc := 'wind';
      iskModal: LBaseSrc := 'modal';
    else
      LBaseSrc := 'osc';
    end;
    if LSrc = LBaseSrc then
    begin
      Result := CopyInstrumentRecipe(FRackBaseRecipe);
      if FRackEdited then
      begin
        for I := 0 to High(Result.Zones) do
        begin
          if Result.Zones[I].Voice.FilterModel <> vfmBiquad then
          begin
            Result.Zones[I].Voice.CutoffHz := Min(9800.0, LCutoff);
            Result.Zones[I].Voice.BiquadQ := Max(0.5, LQ);
            if Result.Zones[I].Voice.FilterModel = vfmLadder then
              Result.Zones[I].Voice.LadderDrive := Max(1.0, LDrive);
          end;
          Result.Zones[I].Voice.Envelope.AttackSeconds := Max(0.001, LA);
          Result.Zones[I].Voice.Envelope.DecaySeconds := Max(0.01, LD);
          Result.Zones[I].Voice.Envelope.SustainLevel := LS;
          Result.Zones[I].Voice.Envelope.ReleaseSeconds := Max(0.015, LR);
        end;
      end;
      Exit;
    end;
  end;

  Result := Default(TInstrumentRecipe);
  Result.Id := 'custom-rack';
  Result.Caption := 'Custom Synth Rack';
  Result.Origin := 'Operator live rack';
  SetLength(Result.Zones, 1);
  Result.Zones[0] := DefaultInstrumentZoneRecipe;

  with Result.Zones[0] do
  begin
    Voice.Gain := 0.28;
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
    else if LSrc = 'wind' then
    begin
      Source.Kind := iskWind;
      Source.Wind.Excitation := wekAirJet;
      Source.Wind.BreathNoise := 0.24;
      Source.Wind.ChiffAmount := 0.42;
      Source.Wind.ReedHardness := Max(0.1, Min(0.9, LDetune / 60.0));
    end
    else if LSrc = 'modal' then
    begin
      Source.Kind := iskModal;
      Source.Modal.Profile := mpHandpan;
      Source.Modal.MalletHardness := Max(0.15, Min(0.92, LCutoff / 8000.0));
      Source.Modal.DecaySeconds := Max(0.4, Min(4.0, LD * 3.0));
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
  SetStatus('Applied custom Synth Rack patch to 3D Scratch Sandbox ' + LatticeRoleName(ARole) + ' role.');
  if FLearn <> nil then
    FLearn.ShowToast('Assigned "' + FCustomRecipes[ARole].Caption + '" to 3D Scratch Sandbox ' + LatticeRoleName(ARole) + '.');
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
    LEngine.SetDrumCharacter(FRackDrumChar);
    LEngine.TriggerDrum(LKind, 118);
    LClip := LEngine.RenderClip(0.85);
    try
      FPlayer.PlayOneShot(LClip);
    finally
      LClip.Free;
    end;
  finally
    LEngine.Free;
  end;
  El('rack-note-badge').textContent := PercussionCharacterLabel(FRackDrumChar) + ' · ' + DrumNameByKind(LKind);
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
      FLearn.ReportConnectionError('LAN access key required to unlock ' + window.location.host + '. Enter the key above to unlock native endpoints.');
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
      if El('lan-key-bar') <> nil then El('lan-key-bar').removeAttribute('hidden');
      FLearn.ReportConnectionError('LAN access key rejected (HTTP ' + IntToStr(LResp.status) + ') at ' + window.location.origin + '.');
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
      if El('lan-key-bar') <> nil then El('lan-key-bar').setAttribute('hidden', 'hidden');
      LPill := El('server-pill');
      if LPill <> nil then
        LPill.textContent := 'Native FPC';
      FLearn.SetConnection(True, FToken);
    end;
  except
    on E: Exception do
      FLearn.ReportConnectionError('LAN unlock error: ' + E.Message);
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
  Listen(El('btn-reroll'), 'click', procedure(AE: TJSEvent)
  begin
    InputEl('ctrl-seed').value := IntToStr(StrToIntDef(InputEl('ctrl-seed').value, 2026) + 17);
    SolveAndRefresh(True);
  end);
  Listen(El('btn-wav'), 'click', procedure(AE: TJSEvent) begin DownloadWav; end);
  Listen(El('btn-midi'), 'click', procedure(AE: TJSEvent) begin DownloadMidi; end);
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

  // Synth Rack controls
  Listen(El('rack-patch'), 'change', procedure(AE: TJSEvent)
  begin
    LoadPatchIntoRack(SelectEl('rack-patch').value);
    AuditionNote(60);
  end);
  Listen(El('rack-source'), 'change', procedure(AE: TJSEvent) begin FRackEdited := True; end);
  Listen(El('rack-wave'), 'change', procedure(AE: TJSEvent) begin FRackEdited := True; end);
  Listen(El('rack-filter'), 'change', procedure(AE: TJSEvent) begin FRackEdited := True; end);
  Listen(El('rack-drum-kit'), 'change', procedure(AE: TJSEvent)
  var
    LNewChar: TPercussionCharacter;
  begin
    if TryParsePercussionCharacter(SelectEl('rack-drum-kit').value, LNewChar) then
    begin
      FRackDrumChar := LNewChar;
      UpdateDrumPadLabels;
      AuditionDrum(0);
    end;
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
    Listen(LEl, 'input', procedure(AE: TJSEvent)
    begin
      FRackEdited := True;
      UpdateRackReadouts;
    end);
  end;
  Listen(El('fx-drive'), 'change', procedure(AE: TJSEvent) begin FRackDrive := InputEl('fx-drive').checked; end);
  Listen(El('fx-chorus'), 'change', procedure(AE: TJSEvent) begin FRackChorus := InputEl('fx-chorus').checked; end);
  Listen(El('fx-delay'), 'change', procedure(AE: TJSEvent) begin FRackDelay := InputEl('fx-delay').checked; end);
  Listen(El('fx-reverb'), 'change', procedure(AE: TJSEvent) begin FRackReverb := InputEl('fx-reverb').checked; end);
  Listen(El('btn-apply-bass'), 'click', procedure(AE: TJSEvent) begin ApplyRackToRole(0); end);
  Listen(El('btn-apply-harmony'), 'click', procedure(AE: TJSEvent) begin ApplyRackToRole(1); end);
  Listen(El('btn-apply-lead'), 'click', procedure(AE: TJSEvent) begin ApplyRackToRole(2); end);
  Listen(El('btn-rack-open-sandbox'), 'click', procedure(AE: TJSEvent)
  begin
    SwitchTab('compose');
    if FLearn <> nil then FLearn.SwitchStageMode('sandbox');
  end);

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
  Listen(El('btn-lan-unlock'), 'click', procedure(AE: TJSEvent)
  begin
    UnlockLanSession(InputEl('lan-key-input').value);
  end);
end;

procedure TStudioApp.Start;
begin
  try PopulatePatchSelects; except end;
  try PopulateKeyboard; except end;
  try LoadPatchIntoRack('shakuhachi'); except end;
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
