(*
Copyright (c) 2026 mr-highball
SPDX-License-Identifier: LicenseRef-Pythian-NC-1.0
Pythian - noncommercial research and use with attribution.
Commercial use requires written permission. See LICENSE and NOTICE.md.
*)
unit pythian.studio.xray;

{$mode delphi}
{$H+}
{$modeswitch externalclass}

interface

uses
  JS,
  Web,
  pythian.studio.monitor;

type
  TXRayEventProc = reference to procedure(AE: TJSEvent);
  TXRayFetchFunc = function(const AUrl, AMethod, ABody: String): TJSPromise of object;
  TXRayApplyBpmProc = procedure(const ABpm: Integer) of object;

  TStudioClipXRay = class
  private
    FFetch: TXRayFetchFunc;
    FOnApplyBpm: TXRayApplyBpmProc;
    FLastRequest: TJSObject;
    FOriginalUrl: String;
    FTitle: String;
    FData: TJSObject;
    FSelectedBar: Integer;
    FAuditionMode: String; // 'original' | 'harmonic' | 'percussive' | 'transcribed'
    FMuteBass: Boolean;
    FMuteChord: Boolean;
    FMuteLead: Boolean;
    FMuteDrums: Boolean;
    FAudioEl: TJSHTMLAudioElement;
    FAudioBlobUrl: String;
    FAudioLoadedMode: String;
    FWebAudioCtx: TMonitorContext;
    FTranscribedGain: TWebAudioGainNode;
    FTranscribedBuf: JSValue;
    FTranscribedSrc: JSValue;
    FTranscribedPlaying: Boolean;
    FPlaybackRequest: Integer;
    FTranscribedStartCtxTime: Double;
    FTranscribedOffsetSec: Double;
    FTranscribedDurSec: Double;
    FPlayheadSec: Double;
    FRafId: NativeInt;
    FLoading: Boolean;
    procedure StopPlayback(const AResetPos: Boolean);
    procedure PauseTranscription;
    procedure StopTranscribedSource;
    procedure ClearBlobUrl;
    procedure StartRaf;
    procedure StopRaf;
    procedure OnRafFrame(ATime: Double);
    procedure SetStatus(const AText: String; const AIsError: Boolean = False);
    procedure SetMode(const AMode: String);
    procedure UpdateModeButtons;
    procedure UpdateTransportUi;
    procedure RenderAll;
    procedure RenderSummary;
    procedure RenderCanvas;
    procedure RenderSelectedBarCard;
    procedure RenderPatternsAndProbs;
    procedure RebuildTranscribedBuffer;
    procedure PlayTranscribedFrom(const AOffsetSec: Double);
    procedure StartOrTogglePlay; async;
    procedure SeekToFraction(const AFrac: Double; const AKeepBar: Integer = -1);
    procedure CueUpperAttack(const ABar, AStep: Integer);
    procedure RunInspect(const AForcedBpm: Integer); async;
    procedure OnCanvasClick(AE: TJSEvent);
    procedure BindDom;
  public
    constructor Create(const AFetch: TXRayFetchFunc; const AOnApplyBpm: TXRayApplyBpmProc);
    destructor Destroy; override;
    procedure OpenForSlice(const ARevision: Integer; const AEntryId, ASnapshot: String;
      const AStartFrame, AEndFrame: Double; const AOriginalUrl, ATitle: String);
    procedure OpenForSavedClip(const AClipId, AOriginalUrl, ATitle: String);
    procedure Close;
  end;

implementation

uses
  SysUtils,
  StrUtils,
  Math,
  pythian.studio.canvas;

const
  CChromaNames: array[0..11] of String = (
    'C', 'C#', 'D', 'Eb', 'E', 'F', 'F#', 'G', 'Ab', 'A', 'Bb', 'B'
  );

function El(const AId: String): TJSHTMLElement;
begin
  Result := TJSHTMLElement(document.getElementById(AId));
end;

procedure SetClass(const AE: TJSHTMLElement; const ACls: String; const AOn: Boolean);
begin
  if AE = nil then Exit;
  if AOn then AE.classList.add(ACls)
  else AE.classList.remove(ACls);
end;

procedure Listen(const AE: TJSElement; const AEvt: String; const AFn: TXRayEventProc);
begin
  if AE = nil then Exit;
  asm
    AE.addEventListener(AEvt, AFn);
  end;
end;

function JStr(const AObj: TJSObject; const AKey: String; const ADef: String = ''): String;
var
  V: JSValue;
begin
  if AObj = nil then Exit(ADef);
  V := AObj[AKey];
  if isString(V) then Result := String(V)
  else Result := ADef;
end;

function JNum(const AObj: TJSObject; const AKey: String; const ADef: Double = 0.0): Double;
var
  V: JSValue;
begin
  if AObj = nil then Exit(ADef);
  V := AObj[AKey];
  if isNumber(V) then Result := Double(V)
  else Result := ADef;
end;

function JBool(const AObj: TJSObject; const AKey: String; const ADef: Boolean = False): Boolean;
var
  V: JSValue;
begin
  if AObj = nil then Exit(ADef);
  V := AObj[AKey];
  if isBoolean(V) then Result := Boolean(V)
  else Result := ADef;
end;

function JArr(const AObj: TJSObject; const AKey: String): TJSArray;
var
  V: JSValue;
begin
  if AObj = nil then Exit(nil);
  V := AObj[AKey];
  if isArray(V) then Result := TJSArray(V)
  else Result := nil;
end;

function JObj(const AObj: TJSObject; const AKey: String): TJSObject;
var
  V: JSValue;
begin
  if AObj = nil then Exit(nil);
  V := AObj[AKey];
  if isObject(V) and (not isArray(V)) then Result := TJSObject(V)
  else Result := nil;
end;

function EscHtml(const S: String): String;
begin
  Result := StringReplace(S, '&', '&amp;', [rfReplaceAll]);
  Result := StringReplace(Result, '<', '&lt;', [rfReplaceAll]);
  Result := StringReplace(Result, '>', '&gt;', [rfReplaceAll]);
  Result := StringReplace(Result, '"', '&quot;', [rfReplaceAll]);
end;

function FmtClock(const ASec: Double): String;
var
  LTot, LM, LS: Integer;
begin
  LTot := Max(0, Round(ASec));
  LM := LTot div 60;
  LS := LTot mod 60;
  Result := Format('%.2d:%.2d', [LM, LS]);
end;

function PctStr(const V01: Double): String;
begin
  Result := IntToStr(Max(0, Min(100, Round(V01 * 100.0)))) + '%';
end;

function MidiFreq(const AMidi: Integer): Double;
begin
  Result := 440.0 * Power(2.0, (AMidi - 69.0) / 12.0);
end;

constructor TStudioClipXRay.Create(const AFetch: TXRayFetchFunc;
  const AOnApplyBpm: TXRayApplyBpmProc);
begin
  inherited Create;
  FFetch := AFetch;
  FOnApplyBpm := AOnApplyBpm;
  FAuditionMode := 'original';
  FSelectedBar := 0;
  BindDom;
end;

destructor TStudioClipXRay.Destroy;
begin
  Inc(FPlaybackRequest);
  StopRaf;
  StopTranscribedSource;
  ReleaseMonitorGain(FTranscribedGain);
  if (FWebAudioCtx <> nil) and (FWebAudioCtx.state <> 'closed') then FWebAudioCtx.close;
  if FAudioEl <> nil then FAudioEl.pause;
  ClearBlobUrl;
  inherited Destroy;
end;

procedure TStudioClipXRay.BindDom;
var
  LBack: TJSHTMLElement;
begin
  FAudioEl := TJSHTMLAudioElement(El('clip-xray-audio'));
  Listen(FAudioEl, 'ended', procedure(AE: TJSEvent)
  begin
    FPlayheadSec := 0.0;
    StopRaf;
    UpdateTransportUi;
    RenderCanvas;
  end);

  Listen(El('btn-clip-xray-close'), 'click', procedure(AE: TJSEvent) begin Close; end);
  Listen(El('btn-clip-xray-close-foot'), 'click', procedure(AE: TJSEvent) begin Close; end);

  LBack := El('clip-xray-backdrop');
  Listen(LBack, 'click', procedure(AE: TJSEvent)
  begin
    if AE.target = LBack then Close;
  end);

  asm
    var self = this;
    document.addEventListener('keydown', function(e) {
      if (LBack && !LBack.hidden && e && e.key === 'Escape') {
        e.preventDefault();
        self.Close();
      }
    });
  end;

  Listen(El('btn-clip-xray-play'), 'click', procedure(AE: TJSEvent) begin StartOrTogglePlay; end);
  Listen(El('btn-xray-stop'), 'click', procedure(AE: TJSEvent) begin StopPlayback(True); end);

  Listen(El('btn-xray-mode-original'), 'click', procedure(AE: TJSEvent) begin SetMode('original'); end);
  Listen(El('btn-xray-mode-harmonic'), 'click', procedure(AE: TJSEvent) begin SetMode('harmonic'); end);
  Listen(El('btn-xray-mode-percussive'), 'click', procedure(AE: TJSEvent) begin SetMode('percussive'); end);
  Listen(El('btn-xray-mode-transcribed'), 'click', procedure(AE: TJSEvent) begin SetMode('transcribed'); end);

  Listen(El('btn-xray-mute-bass'), 'click', procedure(AE: TJSEvent)
  begin
    FMuteBass := not FMuteBass;
    SetClass(TJSHTMLElement(AE.currentTarget), 'is-muted', FMuteBass);
    RebuildTranscribedBuffer;
    if FTranscribedPlaying then PlayTranscribedFrom(FPlayheadSec);
  end);

  Listen(El('btn-xray-mute-chord'), 'click', procedure(AE: TJSEvent)
  begin
    FMuteChord := not FMuteChord;
    SetClass(TJSHTMLElement(AE.currentTarget), 'is-muted', FMuteChord);
    RebuildTranscribedBuffer;
    if FTranscribedPlaying then PlayTranscribedFrom(FPlayheadSec);
  end);

  Listen(El('btn-xray-mute-lead'), 'click', procedure(AE: TJSEvent)
  begin
    FMuteLead := not FMuteLead;
    SetClass(TJSHTMLElement(AE.currentTarget), 'is-muted', FMuteLead);
    RebuildTranscribedBuffer;
    if FTranscribedPlaying then PlayTranscribedFrom(FPlayheadSec);
  end);

  Listen(El('btn-xray-mute-drums'), 'click', procedure(AE: TJSEvent)
  begin
    FMuteDrums := not FMuteDrums;
    SetClass(TJSHTMLElement(AE.currentTarget), 'is-muted', FMuteDrums);
    RebuildTranscribedBuffer;
    if FTranscribedPlaying then PlayTranscribedFrom(FPlayheadSec);
  end);

  Listen(El('btn-xray-bpm-auto'), 'click', procedure(AE: TJSEvent) begin RunInspect(0); end);

  Listen(El('btn-xray-bpm-half'), 'click', procedure(AE: TJSEvent)
  var
    LSum: TJSObject;
    LBpm: Integer;
  begin
    LSum := JObj(FData, 'summary');
    LBpm := Max(40, Round(JNum(LSum, 'tempo_bpm', 120) * 0.5));
    RunInspect(LBpm);
  end);

  Listen(El('btn-xray-bpm-double'), 'click', procedure(AE: TJSEvent)
  var
    LSum: TJSObject;
    LBpm: Integer;
  begin
    LSum := JObj(FData, 'summary');
    LBpm := Min(240, Round(JNum(LSum, 'tempo_bpm', 120) * 2.0));
    RunInspect(LBpm);
  end);

  Listen(El('btn-xray-bpm-probe'), 'click', procedure(AE: TJSEvent)
  var
    LInp: TJSHTMLInputElement;
    LBpm: Integer;
  begin
    LInp := TJSHTMLInputElement(El('xray-bpm-input'));
    if LInp = nil then Exit;
    LBpm := StrToIntDef(Trim(LInp.value), 0);
    if (LBpm >= 40) and (LBpm <= 240) then
      RunInspect(LBpm)
    else
      SetStatus('Enter a probe BPM between 40 and 240.', True);
  end);

  Listen(El('btn-xray-apply-bpm'), 'click', procedure(AE: TJSEvent)
  var
    LSum: TJSObject;
    LBpm: Integer;
  begin
    LSum := JObj(FData, 'summary');
    LBpm := Round(JNum(LSum, 'tempo_bpm', 0));
    if (LBpm >= 40) and (LBpm <= 240) and Assigned(FOnApplyBpm) then
    begin
      FOnApplyBpm(LBpm);
      SetStatus('Applied ' + IntToStr(LBpm) + ' BPM to Studio learn settings.', False);
    end;
  end);

  Listen(El('clip-xray-canvas'), 'click', procedure(AE: TJSEvent) begin OnCanvasClick(AE); end);
end;

procedure TStudioClipXRay.ClearBlobUrl;
begin
  if FAudioBlobUrl <> '' then
  begin
    asm
      try { URL.revokeObjectURL(this.FAudioBlobUrl); } catch (e) {}
    end;
    FAudioBlobUrl := '';
  end;
  FAudioLoadedMode := '';
end;

procedure TStudioClipXRay.StopTranscribedSource;
begin
  if FTranscribedSrc <> nil then
  begin
    asm
      try { this.FTranscribedSrc.onended = null; this.FTranscribedSrc.stop(); } catch (e) {}
    end;
    TWebAudioNode(FTranscribedSrc).disconnect;
    FTranscribedSrc := nil;
  end;
  FTranscribedPlaying := False;
end;

procedure TStudioClipXRay.StopPlayback(const AResetPos: Boolean);
begin
  Inc(FPlaybackRequest);
  StopTranscribedSource;
  if FAudioEl <> nil then
  begin
    FAudioEl.pause;
    if AResetPos then
      FAudioEl.currentTime := 0.0;
  end;
  if AResetPos then
  begin
    FPlayheadSec := 0.0;
    FTranscribedOffsetSec := 0.0;
  end;
  StopRaf;
  UpdateTransportUi;
  RenderCanvas;
end;

procedure TStudioClipXRay.PauseTranscription;
begin
  if not FTranscribedPlaying then Exit;
  StopTranscribedSource;
  StopRaf;
  UpdateTransportUi;
  RenderCanvas;
end;

procedure TStudioClipXRay.StartRaf;
begin
  if FRafId <> 0 then Exit;
  FRafId := window.requestAnimationFrame(@OnRafFrame);
end;

procedure TStudioClipXRay.StopRaf;
begin
  if FRafId <> 0 then
  begin
    window.cancelAnimationFrame(FRafId);
    FRafId := 0;
  end;
end;

procedure TStudioClipXRay.OnRafFrame(ATime: Double);
var
  LPlaying: Boolean;
  LCtxTime: Double;
begin
  FRafId := 0;
  LPlaying := False;
  if FAuditionMode = 'transcribed' then
  begin
    if FTranscribedPlaying then
    begin
      LPlaying := True;
      asm
        LCtxTime = this.FWebAudioCtx ? this.FWebAudioCtx.currentTime : 0;
      end;
      FPlayheadSec := FTranscribedOffsetSec + Max(0.0, LCtxTime - FTranscribedStartCtxTime);
      if (FTranscribedDurSec > 0.0) and (FPlayheadSec >= FTranscribedDurSec) then
      begin
        StopPlayback(True);
        Exit;
      end;
    end;
  end
  else if (FAudioEl <> nil) and (not FAudioEl.paused) and (not FAudioEl.ended) then
  begin
    LPlaying := True;
    FPlayheadSec := FAudioEl.currentTime;
  end;
  UpdateTransportUi;
  RenderCanvas;
  if LPlaying then
    FRafId := window.requestAnimationFrame(@OnRafFrame);
end;

procedure TStudioClipXRay.SetStatus(const AText: String; const AIsError: Boolean);
var
  LE: TJSHTMLElement;
begin
  LE := El('clip-xray-status');
  if LE = nil then Exit;
  LE.textContent := AText;
  LE.hidden := (AText = '');
  SetClass(LE, 'is-error', AIsError);
end;

procedure TStudioClipXRay.SetMode(const AMode: String);
var
  LWasPlaying: Boolean;
  LResumePos: Double;
begin
  if FAuditionMode = AMode then Exit;
  LWasPlaying := FTranscribedPlaying or
    ((FAudioEl <> nil) and (not FAudioEl.paused) and (not FAudioEl.ended));
  LResumePos := FPlayheadSec;
  StopPlayback(False);
  FAuditionMode := AMode;
  FPlayheadSec := LResumePos;
  UpdateModeButtons;
  UpdateTransportUi;
  if LWasPlaying then
    StartOrTogglePlay;
end;

procedure TStudioClipXRay.UpdateModeButtons;
var
  LHpss: TJSObject;
  LHasHpss: Boolean;
  LE: TJSHTMLElement;
begin
  LHpss := JObj(FData, 'hpss_audio');
  LHasHpss := JBool(LHpss, 'available', False);

  LE := El('btn-xray-mode-original');
  SetClass(LE, 'active', FAuditionMode = 'original');

  LE := El('btn-xray-mode-harmonic');
  if LE <> nil then
  begin
    SetClass(LE, 'active', FAuditionMode = 'harmonic');
    TJSHTMLButtonElement(LE).disabled := not LHasHpss;
  end;

  LE := El('btn-xray-mode-percussive');
  if LE <> nil then
  begin
    SetClass(LE, 'active', FAuditionMode = 'percussive');
    TJSHTMLButtonElement(LE).disabled := not LHasHpss;
  end;

  LE := El('btn-xray-mode-transcribed');
  SetClass(LE, 'active', FAuditionMode = 'transcribed');

  LE := El('clip-xray-voice-mutes');
  if LE <> nil then LE.hidden := (FAuditionMode <> 'transcribed');
end;

procedure TStudioClipXRay.UpdateTransportUi;
var
  LBtn, LClk: TJSHTMLElement;
  LPlaying: Boolean;
  LDurSec: Double;
begin
  LPlaying := FTranscribedPlaying or
    ((FAudioEl <> nil) and (not FAudioEl.paused) and (not FAudioEl.ended));
  LDurSec := JNum(FData, 'duration_ms', 0) / 1000.0;
  LBtn := El('btn-clip-xray-play');
  if LBtn <> nil then
  begin
    if LPlaying then LBtn.textContent := 'Pause'
    else LBtn.textContent := 'Play';
    SetClass(LBtn, 'is-playing', LPlaying);
  end;
  LClk := El('clip-xray-clock');
  if LClk <> nil then
    LClk.textContent := FmtClock(FPlayheadSec) + ' / ' + FmtClock(LDurSec);
end;

procedure TStudioClipXRay.RebuildTranscribedBuffer;
var
  LBars, LSteps, LChords: TJSArray;
  LBar, LStepObj: TJSObject;
  LSr, LTotalFrames, B, S, K, N, LStartF, LEndF, LLenF, LNoteLen: Integer;
  LDurSec, LBarStartSec, LBarEndSec, LStepSec, LFreq, LT, LEnv, LVal, LAmp: Double;
  LBassM, LLeadM, LKickV, LSnareV, LHatV, LChordM, LAct: Integer;
  LNoiseState: Cardinal;
  LBuf: JSValue;
  LChData: TJSFloat32Array;
begin
  FTranscribedBuf := nil;
  FTranscribedDurSec := 0.0;
  if FData = nil then Exit;
  LBars := JArr(FData, 'bars');
  if (LBars = nil) or (LBars.length = 0) then Exit;
  LDurSec := Max(1.0, JNum(FData, 'duration_ms', 1000) / 1000.0);
  LSr := 22050;
  LTotalFrames := Min(LSr * 125, Round(LDurSec * LSr));
  if LTotalFrames < 1024 then Exit;

  asm
    if (!this.FWebAudioCtx) {
      var Ctx = window.AudioContext || window.webkitAudioContext;
      if (Ctx) this.FWebAudioCtx = new Ctx();
    }
    if (this.FWebAudioCtx) {
      LBuf = this.FWebAudioCtx.createBuffer(1, LTotalFrames, LSr);
      LChData = LBuf.getChannelData(0);
    } else {
      LBuf = null;
      LChData = null;
    }
  end;
  if LChData = nil then Exit;

  LNoiseState := $13579BDF;
  for B := 0 to LBars.length - 1 do
  begin
    LBar := TJSObject(LBars[B]);
    LBarStartSec := JNum(LBar, 'start_ms', 0) / 1000.0;
    LBarEndSec := JNum(LBar, 'end_ms', (LBarStartSec + 2.0) * 1000.0) / 1000.0;
    LStepSec := Max(0.04, (LBarEndSec - LBarStartSec) / 8.0);
    LSteps := JArr(LBar, 'steps');
    if LSteps = nil then Continue;

    for S := 0 to Min(7, LSteps.length - 1) do
    begin
      LStepObj := TJSObject(LSteps[S]);
      LStartF := Max(0, Round((LBarStartSec + S * LStepSec) * LSr));
      LEndF := Min(LTotalFrames, Round((LBarStartSec + (S + 1) * LStepSec) * LSr));
      LLenF := LEndF - LStartF;
      if LLenF <= 16 then Continue;

      { Bass voice (warm fundamental + gentle 2nd harmonic) }
      if not FMuteBass then
      begin
        LBassM := Round(JNum(LStepObj, 'bass', -1));
        LAct := Round(JNum(LStepObj, 'bass_act', 0));
        if (LBassM >= 24) and (LBassM <= 72) and (LAct <> 0) then
        begin
          LFreq := MidiFreq(LBassM);
          LNoteLen := Min(LTotalFrames - LStartF, Round(LLenF * 0.95));
          for N := 0 to LNoteLen - 1 do
          begin
            LT := N / LSr;
            LEnv := Min(1.0, N / 120.0) * Exp(-LT * 2.2);
            LVal := (Sin(2.0 * Pi * LFreq * LT) * 0.72 + Sin(4.0 * Pi * LFreq * LT) * 0.28) * 0.24 * LEnv;
            LChData[LStartF + N] := LChData[LStartF + N] + LVal;
          end;
        end;
      end;

      { Harmony chord voice (soft triad pad) }
      if not FMuteChord then
      begin
        LChords := JArr(LStepObj, 'chord');
        LAct := Round(JNum(LStepObj, 'chord_act', 0));
        if (LChords <> nil) and (LChords.length > 0) and (LAct <> 0) then
        begin
          LAmp := 0.14 / Sqrt(Max(1, LChords.length));
          LNoteLen := Min(LTotalFrames - LStartF, Round(LLenF * 0.96));
          for K := 0 to Min(3, LChords.length - 1) do
          begin
            LChordM := Round(Double(LChords[K]));
            if (LChordM < 36) or (LChordM > 96) then Continue;
            LFreq := MidiFreq(LChordM);
            for N := 0 to LNoteLen - 1 do
            begin
              LT := N / LSr;
              LEnv := Min(1.0, N / 240.0) * Exp(-LT * 1.4);
              LVal := (Sin(2.0 * Pi * LFreq * LT) * 0.8 + Sin(6.0 * Pi * LFreq * LT) * 0.12) * LAmp * LEnv;
              LChData[LStartF + N] := LChData[LStartF + N] + LVal;
            end;
          end;
        end;
      end;

      { Lead voice (clear singing tone) }
      if not FMuteLead then
      begin
        LLeadM := Round(JNum(LStepObj, 'lead', -1));
        LAct := Round(JNum(LStepObj, 'lead_act', 0));
        if (LLeadM >= 48) and (LLeadM <= 104) and (LAct <> 0) then
        begin
          LFreq := MidiFreq(LLeadM);
          LNoteLen := Min(LTotalFrames - LStartF, Round(LLenF * 0.88));
          for N := 0 to LNoteLen - 1 do
          begin
            LT := N / LSr;
            LEnv := Min(1.0, N / 140.0) * Exp(-LT * 3.0);
            LVal := (Sin(2.0 * Pi * LFreq * LT) * 0.78 + Sin(4.0 * Pi * LFreq * LT) * 0.22) * 0.18 * LEnv;
            LChData[LStartF + N] := LChData[LStartF + N] + LVal;
          end;
        end;
      end;

      { Extracted 3-band Drum clicks (Kick pitch-drop, Snare noise-crack, Hat tick) }
      if not FMuteDrums then
      begin
        LKickV := Round(JNum(LStepObj, 'kick', 0));
        LSnareV := Round(JNum(LStepObj, 'snare', 0));
        LHatV := Round(JNum(LStepObj, 'hat', 0));
        if LKickV > 0 then
        begin
          LAmp := (LKickV / 127.0) * 0.34;
          LNoteLen := Min(LTotalFrames - LStartF, Round(0.14 * LSr));
          for N := 0 to LNoteLen - 1 do
          begin
            LT := N / LSr;
            LEnv := Exp(-LT * 24.0);
            LVal := Sin(2.0 * Pi * (52.0 * LT + 12.0 * (1.0 - Exp(-LT * 32.0)) / 32.0)) * LAmp * LEnv;
            LChData[LStartF + N] := LChData[LStartF + N] + LVal;
          end;
        end;
        if LSnareV > 0 then
        begin
          LAmp := (LSnareV / 127.0) * 0.26;
          LNoteLen := Min(LTotalFrames - LStartF, Round(0.11 * LSr));
          for N := 0 to LNoteLen - 1 do
          begin
            LT := N / LSr;
            LNoiseState := (LNoiseState * 1664525 + 1013904223) and $FFFFFFFF;
            LEnv := Exp(-LT * 32.0);
            LVal := (Sin(2.0 * Pi * 190.0 * LT) * 0.42 +
              ((Double(LNoiseState and $FFFF) / 32768.0) - 1.0) * 0.58) * LAmp * LEnv;
            LChData[LStartF + N] := LChData[LStartF + N] + LVal;
          end;
        end;
        if LHatV > 0 then
        begin
          LAmp := (LHatV / 127.0) * 0.14;
          LNoteLen := Min(LTotalFrames - LStartF, Round(0.045 * LSr));
          for N := 0 to LNoteLen - 1 do
          begin
            LT := N / LSr;
            LNoiseState := (LNoiseState * 1664525 + 1013904223) and $FFFFFFFF;
            LEnv := Exp(-LT * 80.0);
            LVal := ((Double(LNoiseState and $FFFF) / 32768.0) - 1.0) * LAmp * LEnv;
            LChData[LStartF + N] := LChData[LStartF + N] + LVal;
          end;
        end;
      end;
    end;
  end;

  { Gentle soft clip to prevent digital clipping }
  for N := 0 to LTotalFrames - 1 do
  begin
    LVal := LChData[N];
    if LVal > 0.92 then LChData[N] := 0.92 + 0.07 * ((LVal - 0.92) / (0.25 + (LVal - 0.92)))
    else if LVal < -0.92 then LChData[N] := -0.92 - 0.07 * ((-LVal - 0.92) / (0.25 + (-LVal - 0.92)));
  end;

  FTranscribedBuf := LBuf;
  FTranscribedDurSec := LTotalFrames / Double(LSr);
end;

procedure TStudioClipXRay.PlayTranscribedFrom(const AOffsetSec: Double);
var
  LOff: Double;
begin
  StopTranscribedSource;
  if FTranscribedBuf = nil then
    RebuildTranscribedBuffer;
  if FTranscribedBuf = nil then Exit;
  if FTranscribedGain = nil then
    FTranscribedGain := CreateMonitorGain(FWebAudioCtx, 1.0, nil, @PauseTranscription);
  LOff := Max(0.0, Min(Max(0.0, FTranscribedDurSec - 0.05), AOffsetSec));
  FTranscribedOffsetSec := LOff;
  asm
    var ctx = this.FWebAudioCtx;
    if (ctx && ctx.state === 'suspended') { ctx.resume(); }
    var src = ctx.createBufferSource();
    src.buffer = this.FTranscribedBuf;
    src.connect(this.FTranscribedGain);
    var self = this;
    src.onended = function() {
      src.disconnect();
      if (self.FTranscribedSrc === src) {
        self.FTranscribedPlaying = false;
        self.FTranscribedSrc = null;
        self.UpdateTransportUi();
      }
    };
    this.FTranscribedStartCtxTime = ctx.currentTime;
    this.FTranscribedSrc = src;
    this.FTranscribedPlaying = true;
    src.start(0, LOff);
  end;
  PauseOtherPlayback(FTranscribedGain);
  FPlayheadSec := LOff;
  UpdateTransportUi;
  StartRaf;
end;

procedure TStudioClipXRay.StartOrTogglePlay;
var
  LUrl: String;
  LHpss: TJSObject;
  LResp: TJSResponse;
  LBlob: JSValue;
  LTargetSec: Double;
  LRequest: Integer;
begin
  if FData = nil then Exit;
  Inc(FPlaybackRequest);
  LRequest := FPlaybackRequest;
  if FAuditionMode = 'transcribed' then
  begin
    if FTranscribedPlaying then
      StopPlayback(False)
    else
      PlayTranscribedFrom(FPlayheadSec);
    Exit;
  end;

  if FAudioEl = nil then Exit;
  if (FAudioLoadedMode = FAuditionMode) and (not FAudioEl.paused) and (not FAudioEl.ended) then
  begin
    FPlayheadSec := FAudioEl.currentTime;
    FAudioEl.pause;
    StopRaf;
    UpdateTransportUi;
    Exit;
  end;

  LTargetSec := FPlayheadSec;
  if FAudioLoadedMode <> FAuditionMode then
  begin
    if FAuditionMode = 'original' then
      LUrl := FOriginalUrl
    else
    begin
      LHpss := JObj(FData, 'hpss_audio');
      if FAuditionMode = 'harmonic' then
        LUrl := JStr(LHpss, 'harmonic_url')
      else
        LUrl := JStr(LHpss, 'percussive_url');
    end;
    if LUrl = '' then
    begin
      SetStatus('Audio preview URL unavailable for ' + FAuditionMode, True);
      Exit;
    end;
    SetStatus('Loading ' + FAuditionMode + ' audio…', False);
    try
      LResp := await(TJSResponse, FFetch(LUrl, 'GET', ''));
      if LRequest <> FPlaybackRequest then Exit;
      if not LResp.ok then
      begin
        SetStatus('Failed to load ' + FAuditionMode + ' audio (HTTP ' + IntToStr(LResp.status) + ')', True);
        Exit;
      end;
      LBlob := await(JSValue, LResp.blob);
      if LRequest <> FPlaybackRequest then Exit;
      ClearBlobUrl;
      asm
        this.FAudioBlobUrl = URL.createObjectURL(LBlob);
      end;
      FAudioEl.src := FAudioBlobUrl;
      FAudioLoadedMode := FAuditionMode;
      SetStatus('', False);
    except
      on E: Exception do
      begin
        if LRequest <> FPlaybackRequest then Exit;
        SetStatus('Audio load error: ' + E.Message, True);
        Exit;
      end;
    end;
  end;

  if (LTargetSec > 0.05) then
  begin
    try
      FAudioEl.currentTime := LTargetSec;
    except
    end;
  end;
  FAudioEl.play;
  UpdateTransportUi;
  StartRaf;
end;

procedure TStudioClipXRay.CueUpperAttack(const ABar, AStep: Integer);
var
  LBars, LSteps: TJSArray;
  LMs, LDuration: Double;
begin
  LBars := JArr(FData, 'bars');
  if (LBars = nil) or (ABar < 0) or (ABar >= LBars.length) then Exit;
  LSteps := JArr(TJSObject(LBars[ABar]), 'steps');
  if (LSteps = nil) or (AStep < 0) or (AStep >= LSteps.length) then Exit;
  LMs := JNum(TJSObject(LSteps[AStep]), 'upper_attack_ms', -1);
  LDuration := JNum(FData, 'duration_ms', 0);
  if (LDuration <= 0) or (LMs < 0) or (LMs >= LDuration) then Exit;
  { Leave the attack's bar selected even when its lead-in crosses a bar line. }
  SeekToFraction(Max(0, LMs - 150) / LDuration, ABar);
  if El('xray-rise-' + IntToStr(AStep)) <> nil then
    El('xray-rise-' + IntToStr(AStep)).focus;
end;

procedure TStudioClipXRay.SeekToFraction(const AFrac: Double; const AKeepBar: Integer);
var
  LDurSec, LSec: Double;
  LBars: TJSArray;
  B: Integer;
  LBar: TJSObject;
  LWasPlaying: Boolean;
begin
  if FData = nil then Exit;
  LDurSec := JNum(FData, 'duration_ms', 0) / 1000.0;
  LSec := Max(0.0, Min(LDurSec, AFrac * LDurSec));
  FPlayheadSec := LSec;

  { Select the bar containing the clicked timestamp }
  LBars := JArr(FData, 'bars');
  if (LBars <> nil) and (AKeepBar >= 0) and (AKeepBar < LBars.length) then
    FSelectedBar := AKeepBar
  else if LBars <> nil then
  begin
    for B := 0 to LBars.length - 1 do
    begin
      LBar := TJSObject(LBars[B]);
      if (LSec * 1000.0 >= JNum(LBar, 'start_ms', 0)) and
         (LSec * 1000.0 <= JNum(LBar, 'end_ms', 0)) then
      begin
        FSelectedBar := B;
        Break;
      end;
    end;
  end;

  LWasPlaying := FTranscribedPlaying or
    ((FAudioEl <> nil) and (not FAudioEl.paused) and (not FAudioEl.ended));
  if FAuditionMode = 'transcribed' then
  begin
    FTranscribedOffsetSec := LSec;
    if LWasPlaying then PlayTranscribedFrom(LSec);
  end
  else if (FAudioEl <> nil) and (FAudioLoadedMode = FAuditionMode) then
  begin
    try
      FAudioEl.currentTime := LSec;
    except
    end;
  end;

  UpdateTransportUi;
  RenderCanvas;
  RenderSelectedBarCard;
end;

procedure TStudioClipXRay.OnCanvasClick(AE: TJSEvent);
var
  LCanvas: TJSHTMLCanvasElement;
  LRect: TJSDOMRect;
  LMouse: TJSMouseEvent;
  LX, LFrac: Double;
begin
  LCanvas := TJSHTMLCanvasElement(El('clip-xray-canvas'));
  if LCanvas = nil then Exit;
  LMouse := TJSMouseEvent(AE);
  LRect := LCanvas.getBoundingClientRect;
  if LRect.width <= 1.0 then Exit;
  LX := (LMouse.clientX - LRect.left) * (LCanvas.width / LRect.width);
  LFrac := Max(0.0, Min(1.0, (LX - 56.0) / Max(1.0, LCanvas.width - 66.0)));
  SeekToFraction(LFrac);
end;

procedure TStudioClipXRay.RenderSummary;
var
  LSum, LProf: TJSObject;
  LChroma, LTags, LWarns: TJSArray;
  LE: TJSHTMLElement;
  LH, LKeyLbl, LModeTag, LPills, LChromaHtml, LWarnHtml: String;
  LTonic, I: Integer;
  LHarmPct, LPercPct, LMaxC, CV: Double;
begin
  LSum := JObj(FData, 'summary');
  LProf := JObj(FData, 'acoustic_profile');
  if LSum = nil then Exit;

  LKeyLbl := JStr(LSum, 'key_label', 'Unknown');
  LTonic := Round(JNum(LSum, 'tonic', 0)) mod 12;
  LModeTag := '';
  if JBool(LSum, 'half_time_detected', False) then
    LModeTag := ' <span class="badge badge-warn">Half-Time</span>';

  { 12-pitch-class Chroma mini-bars }
  LChroma := JArr(LSum, 'chroma_12');
  LChromaHtml := '<div class="xray-chroma-bars">';
  LMaxC := 0.01;
  if LChroma <> nil then
    for I := 0 to Min(11, LChroma.length - 1) do
      if Double(LChroma[I]) > LMaxC then LMaxC := Double(LChroma[I]);
  for I := 0 to 11 do
  begin
    if (LChroma <> nil) and (I < LChroma.length) then CV := Double(LChroma[I]) else CV := 0.0;
    LChromaHtml := LChromaHtml +
      '<div class="xray-chroma-col' + IfThen(I = LTonic, ' is-tonic', '') + '" title="' +
      CChromaNames[I] + ': ' + PctStr(CV) + '">' +
      '<div class="xray-chroma-bar" style="height:' + IntToStr(Max(6, Round((CV / LMaxC) * 100.0))) + '%"></div>' +
      '<span>' + CChromaNames[I] + '</span></div>';
  end;
  LChromaHtml := LChromaHtml + '</div>';

  LHarmPct := Round(JNum(LSum, 'harmonic_share', 0.5) * 100.0);
  LPercPct := 100.0 - LHarmPct;

  LH :=
    '<div class="xray-kpi-grid">' +
      '<div class="xray-kpi-card">' +
        '<div class="xray-kpi-label">Detected Key &amp; Chroma</div>' +
        '<div class="xray-kpi-val">' + EscHtml(LKeyLbl) +
          ' <span class="muted">(' + PctStr(JNum(LSum, 'key_confidence', 0)) + ')</span></div>' +
        LChromaHtml +
      '</div>' +
      '<div class="xray-kpi-card">' +
        '<div class="xray-kpi-label">Tempo &amp; Grid Lock</div>' +
        '<div class="xray-kpi-val">' + IntToStr(Round(JNum(LSum, 'tempo_bpm', 120))) + ' BPM' + LModeTag + '</div>' +
        '<div class="xray-kpi-sub">Range ' + IntToStr(Round(JNum(LSum, 'tempo_min_bpm', 120))) + '–' +
          IntToStr(Round(JNum(LSum, 'tempo_max_bpm', 120))) + ' · Beat Conf ' +
          PctStr(JNum(LSum, 'beat_confidence', 0)) + ' · ' +
          IntToStr(Round(JNum(LSum, 'bar_count', 0))) + ' bars</div>' +
      '</div>' +
      '<div class="xray-kpi-card">' +
        '<div class="xray-kpi-label">HPSS Separation Split</div>' +
        '<div class="xray-kpi-val">' + IntToStr(Round(LHarmPct)) + '% Harm / ' +
          IntToStr(Round(LPercPct)) + '% Perc</div>' +
        '<div class="xray-hpss-meter">' +
          '<div class="xray-hpss-harm" style="width:' + IntToStr(Round(LHarmPct)) + '%"></div>' +
          '<div class="xray-hpss-perc" style="width:' + IntToStr(Round(LPercPct)) + '%"></div>' +
        '</div>' +
        '<div class="xray-kpi-sub">' + EscHtml(JStr(LSum, 'timbre_label', '')) + '</div>' +
      '</div>' +
      '<div class="xray-kpi-card">' +
        '<div class="xray-kpi-label">Cell Extraction Coverage</div>' +
        '<div class="xray-kpi-val">' + IntToStr(Round(JNum(LSum, 'known_cell_pct', 0))) + '% Known</div>' +
        '<div class="xray-kpi-sub">YIN ' + IntToStr(Round(JNum(LSum, 'periodic_pitch_pct', 0))) +
          '% · Spectral ' + IntToStr(Round(JNum(LSum, 'spectral_pitch_pct', 0))) +
          '% · Unk ' + IntToStr(Round(JNum(LSum, 'unknown_pct', 0))) + '%</div>' +
      '</div>' +
    '</div>';

  { Human-readable Pocket & Acoustic Pills }
  LPills := '<div class="xray-pills-row">';
  LTags := JArr(LSum, 'pocket_tags');
  if LTags <> nil then
    for I := 0 to LTags.length - 1 do
      LPills := LPills + '<span class="badge badge-accent">' + EscHtml(String(LTags[I])) + '</span>';
  if LProf <> nil then
  begin
    LPills := LPills +
      '<span class="badge">Grit ' + PctStr(JNum(LProf, 'grit', 0)) + '</span>' +
      '<span class="badge">Bright ' + PctStr(JNum(LProf, 'brightness', 0)) + '</span>' +
      '<span class="badge">Space ' + PctStr(JNum(LProf, 'space_tail', 0)) + '</span>' +
      '<span class="badge">Bloom ' + PctStr(JNum(LProf, 'key_down_bloom', 0)) + '</span>' +
      '<span class="badge">Echo ' + PctStr(JNum(LProf, 'echo_strength', 0)) + '</span>' +
      '<span class="badge">Jitter ' + PctStr(JNum(LProf, 'drum_micro_jitter', 0)) + '</span>' +
      '<span class="badge">Layback ' + PctStr(JNum(LProf, 'snare_layback', 0)) + '</span>' +
      '<span class="badge">16thHat ' + PctStr(JNum(LProf, 'hat_subdiv_16th', 0)) + '</span>' +
      '<span class="badge">DynC ' + PctStr(JNum(LProf, 'drum_dyn_contrast', 0)) + '</span>';
  end;
  LPills := LPills + '</div>';

  LWarnHtml := '';
  LWarns := JArr(LSum, 'warnings');
  if (LWarns <> nil) and (LWarns.length > 0) then
  begin
    LWarnHtml := '<div class="xray-warnings">';
    for I := 0 to LWarns.length - 1 do
      LWarnHtml := LWarnHtml + '<div class="xray-warn-item">⚠ ' + EscHtml(String(LWarns[I])) + '</div>';
    LWarnHtml := LWarnHtml + '</div>';
  end;

  LE := El('clip-xray-summary');
  if LE <> nil then
    LE.innerHTML := LH + LPills + LWarnHtml;

  if El('xray-bpm-input') <> nil then
    TJSHTMLInputElement(El('xray-bpm-input')).value := IntToStr(Round(JNum(LSum, 'tempo_bpm', 120)));
end;

procedure TStudioClipXRay.RenderCanvas;
var
  LCanvas: TJSHTMLCanvasElement;
  Ctx: TJSCanvasRenderingContext2D;
  LBins, LBars, LSteps, LChords: TJSArray;
  LBin, LBar, LStepObj: TJSObject;
  W, H, LLeft, LGridW, I, B, S, K: Integer;
  LDurMs, LX, LW, LYMid, LY1, LY2, LMaxHpss, LX0, LX1, LStepW: Double;
  LBassM, LLeadM, LChordM, LKickV, LSnareV, LHatV: Integer;
  LOrigin: String;
  LKnown: Boolean;

  function TimeToX(const AMs: Double): Double;
  begin
    if LDurMs <= 1.0 then Exit(LLeft);
    Result := LLeft + (AMs / LDurMs) * LGridW;
  end;

  function MidiToY(const AMidi: Integer): Double;
  var
    LNorm: Double;
  begin
    LNorm := Max(0.0, Min(1.0, (AMidi - 32.0) / 56.0));
    Result := 264.0 - LNorm * 92.0;
  end;
begin
  LCanvas := TJSHTMLCanvasElement(El('clip-xray-canvas'));
  if (LCanvas = nil) or (FData = nil) then Exit;
  Ctx := TJSCanvasRenderingContext2D(LCanvas.getContext('2d'));
  W := LCanvas.width;
  H := LCanvas.height;
  LLeft := 56;
  LGridW := W - LLeft - 10;
  LDurMs := Max(100.0, JNum(FData, 'duration_ms', 1000));

  Ctx.fillStyle := '#070a10';
  Ctx.fillRect(0, 0, W, H);

  { Lane dividers & labels }
  Ctx.strokeStyle := '#1f2a40';
  Ctx.lineWidth := 1;
  for I := 0 to 3 do
  begin
    case I of
      0: LY1 := 96;
      1: LY1 := 152;
      2: LY1 := 270;
    else
      LY1 := 356;
    end;
    Ctx.beginPath;
    Ctx.moveTo(0, LY1);
    Ctx.lineTo(W, LY1);
    Ctx.stroke;
  end;

  Ctx.fillStyle := '#8fa3c4';
  Ctx.font := 'bold 10px ui-monospace, monospace';
  Ctx.fillText('WAVE', 8, 52);
  Ctx.fillText('HPSS', 8, 128);
  Ctx.fillText('NOTES', 8, 214);
  Ctx.fillText('KCK', 8, 291);
  Ctx.fillText('SNR', 8, 319);
  Ctx.fillText('HAT', 8, 345);

  LBars := JArr(FData, 'bars');
  { Background bar highlight & cell confidence tint }
  if LBars <> nil then
  begin
    for B := 0 to LBars.length - 1 do
    begin
      LBar := TJSObject(LBars[B]);
      LX0 := TimeToX(JNum(LBar, 'start_ms', 0));
      LX1 := TimeToX(JNum(LBar, 'end_ms', 0));
      if B = FSelectedBar then
      begin
        Ctx.fillStyle := 'rgba(56, 189, 248, 0.10)';
        Ctx.fillRect(LX0, 0, Max(1.0, LX1 - LX0), H);
      end;

      LSteps := JArr(LBar, 'steps');
      if (LSteps <> nil) and (LSteps.length > 0) then
      begin
        LStepW := (LX1 - LX0) / LSteps.length;
        for S := 0 to LSteps.length - 1 do
        begin
          LStepObj := TJSObject(LSteps[S]);
          LKnown := JBool(LStepObj, 'known', True);
          LOrigin := JStr(LStepObj, 'origin', 'spectral');
          if not LKnown then
            Ctx.fillStyle := 'rgba(244, 63, 94, 0.16)'
          else if LOrigin = 'periodic' then
            Ctx.fillStyle := 'rgba(34, 211, 238, 0.08)'
          else if LOrigin = 'silence' then
            Ctx.fillStyle := 'rgba(100, 116, 139, 0.08)'
          else
            Ctx.fillStyle := 'rgba(251, 191, 36, 0.04)';
          Ctx.fillRect(LX0 + S * LStepW, 0, Max(1.0, LStepW), 95);
        end;
      end;
    end;
  end;

  { Lane 1: Waveform silhouette }
  LBins := JArr(FData, 'waveform_bins');
  if (LBins <> nil) and (LBins.length > 0) then
  begin
    LW := LGridW / LBins.length;
    LYMid := 50.0;
    Ctx.fillStyle := 'rgba(148, 163, 184, 0.45)';
    for I := 0 to LBins.length - 1 do
    begin
      LBin := TJSObject(LBins[I]);
      LX := LLeft + I * LW;
      LY1 := LYMid - Max(0.0, Min(1.0, JNum(LBin, 'max', 0))) * 40.0;
      LY2 := LYMid - Max(-1.0, Min(0.0, JNum(LBin, 'min', 0))) * 40.0;
      Ctx.fillRect(LX, LY1, Max(1.2, LW - 0.3), Max(1.0, LY2 - LY1));
    end;

    { Lane 2: HPSS Harmonic (violet) vs Percussive (amber) energy ribbon }
    LMaxHpss := 0.02;
    for I := 0 to LBins.length - 1 do
    begin
      LBin := TJSObject(LBins[I]);
      LMaxHpss := Max(LMaxHpss, Max(JNum(LBin, 'harm', 0), JNum(LBin, 'perc', 0)));
    end;
    Ctx.fillStyle := 'rgba(167, 139, 250, 0.55)';
    for I := 0 to LBins.length - 1 do
    begin
      LBin := TJSObject(LBins[I]);
      LX := LLeft + I * LW;
      LY1 := (JNum(LBin, 'harm', 0) / LMaxHpss) * 44.0;
      Ctx.fillRect(LX, 150.0 - LY1, Max(1.2, LW), LY1);
    end;
    Ctx.fillStyle := 'rgba(251, 146, 60, 0.72)';
    for I := 0 to LBins.length - 1 do
    begin
      LBin := TJSObject(LBins[I]);
      LX := LLeft + I * LW;
      LY1 := (JNum(LBin, 'perc', 0) / LMaxHpss) * 44.0;
      Ctx.fillRect(LX, 150.0 - LY1, Max(1.2, LW * 0.7), LY1);
    end;
  end;

  { Bar grid lines, Chord labels, Melodic Piano-Roll (Lane 3), Drum Grid (Lane 4) }
  if LBars <> nil then
  begin
    for B := 0 to LBars.length - 1 do
    begin
      LBar := TJSObject(LBars[B]);
      LX0 := TimeToX(JNum(LBar, 'start_ms', 0));
      LX1 := TimeToX(JNum(LBar, 'end_ms', 0));
      Ctx.strokeStyle := IfThen(B = FSelectedBar, '#38bdf8', 'rgba(148, 163, 184, 0.28)');
      Ctx.lineWidth := IfThen(B = FSelectedBar, 1.5, 1.0);
      Ctx.beginPath;
      Ctx.moveTo(LX0, 0);
      Ctx.lineTo(LX0, H);
      Ctx.stroke;

      Ctx.fillStyle := '#cbd5e1';
      Ctx.font := '10px ui-monospace, monospace';
      if (LX1 - LX0) >= 24 then
      begin
        Ctx.fillText('B' + IntToStr(B + 1), LX0 + 3, 12);
        Ctx.fillStyle := '#a78bfa';
        Ctx.fillText(JStr(LBar, 'chord_label', '—'), LX0 + 3, 165);
      end;

      LSteps := JArr(LBar, 'steps');
      if (LSteps = nil) or (LSteps.length = 0) then Continue;
      LStepW := (LX1 - LX0) / LSteps.length;
      for S := 0 to LSteps.length - 1 do
      begin
        LStepObj := TJSObject(LSteps[S]);
        LX := LX0 + S * LStepW;
        if S > 0 then
        begin
          Ctx.strokeStyle := 'rgba(148, 163, 184, 0.08)';
          Ctx.beginPath;
          Ctx.moveTo(LX, 0);
          Ctx.lineTo(LX, H);
          Ctx.stroke;
        end;

        { Lane 3: Bass, Chords, Lead }
        LBassM := Round(JNum(LStepObj, 'bass', -1));
        if LBassM >= 24 then
        begin
          Ctx.fillStyle := '#fb7185';
          Ctx.fillRect(LX + 0.5, MidiToY(LBassM) - 2, Max(2.0, LStepW - 1.0), 4);
        end;
        LChords := JArr(LStepObj, 'chord');
        if LChords <> nil then
        begin
          Ctx.fillStyle := 'rgba(167, 139, 250, 0.65)';
          for K := 0 to Min(3, LChords.length - 1) do
          begin
            LChordM := Round(Double(LChords[K]));
            Ctx.fillRect(LX + 0.5, MidiToY(LChordM) - 1.5, Max(2.0, LStepW - 1.0), 3);
          end;
        end;
        LLeadM := Round(JNum(LStepObj, 'lead', -1));
        if LLeadM >= 36 then
        begin
          LOrigin := JStr(LStepObj, 'origin', 'spectral');
          if LOrigin = 'periodic' then
          begin
            Ctx.fillStyle := '#22d3ee';
            Ctx.fillRect(LX + 0.5, MidiToY(LLeadM) - 2.5, Max(2.5, LStepW - 1.0), 5);
          end
          else
          begin
            Ctx.strokeStyle := '#38bdf8';
            Ctx.lineWidth := 1.2;
            Ctx.strokeRect(LX + 1.0, MidiToY(LLeadM) - 2.0, Max(2.0, LStepW - 2.0), 4);
          end;
        end;

        { Lane 4: Kick / Snare / Hat velocity dots }
        LKickV := Round(JNum(LStepObj, 'kick', 0));
        LSnareV := Round(JNum(LStepObj, 'snare', 0));
        LHatV := Round(JNum(LStepObj, 'hat', 0));
        if LKickV > 0 then
        begin
          Ctx.fillStyle := '#f97316';
          Ctx.beginPath;
          Ctx.arc(LX + LStepW * 0.4, 287, 2.2 + (LKickV / 127.0) * 5.0, 0, 2.0 * Pi);
          Ctx.fill;
        end;
        if LSnareV > 0 then
        begin
          Ctx.fillStyle := '#f43f5e';
          Ctx.beginPath;
          Ctx.arc(LX + LStepW * 0.4, 315, 2.2 + (LSnareV / 127.0) * 5.0, 0, 2.0 * Pi);
          Ctx.fill;
        end;
        if LHatV > 0 then
        begin
          Ctx.fillStyle := '#eab308';
          Ctx.beginPath;
          Ctx.arc(LX + LStepW * 0.4, 341, 1.8 + (LHatV / 127.0) * 4.2, 0, 2.0 * Pi);
          Ctx.fill;
        end;
      end;
    end;
  end;

  { Live Playhead }
  LX := TimeToX(FPlayheadSec * 1000.0);
  Ctx.strokeStyle := '#22d3ee';
  Ctx.lineWidth := 2;
  Ctx.beginPath;
  Ctx.moveTo(LX, 0);
  Ctx.lineTo(LX, H);
  Ctx.stroke;
end;

procedure TStudioClipXRay.RenderSelectedBarCard;
var
  LBars, LSteps, LChords: TJSArray;
  LBar, LStepObj: TJSObject;
  LE: TJSHTMLElement;
  LH, LChStr, LLevel, LBassNote: String;
  LDb: Double;
  LShowLevels: Boolean;
  S, K, LBassM, LLeadM, LKV, LSV, LHV: Integer;
  LNextBar, LNextStep: Integer;
  LRises, LLabel, LAction, LHint: String;
  LHasRise: Boolean;
  LMs: Double;

  procedure BindCue(const AId: String; const ABar, AStep: Integer);
  begin
    Listen(El(AId), 'click', procedure(AE: TJSEvent)
      begin CueUpperAttack(ABar, AStep); end);
  end;

  procedure FindNextHat;
  var
    I, J, B: Integer;
    LOther: TJSArray;
  begin
    LNextBar := -1;
    for I := 1 to LBars.length - 1 do
    begin
      B := (FSelectedBar + I) mod LBars.length;
      LOther := JArr(TJSObject(LBars[B]), 'steps');
      if LOther = nil then Continue;
      for J := 0 to LOther.length - 1 do
        if JBool(TJSObject(LOther[J]), 'hat_from_attack', False) and
           (JNum(TJSObject(LOther[J]), 'upper_attack_ms', -1) >= 0) and
           (JNum(TJSObject(LOther[J]), 'upper_attack_ms', -1) < JNum(FData, 'duration_ms', 0)) then
        begin
          LNextBar := B;
          LNextStep := J;
          Exit;
        end;
    end;
  end;

begin
  LE := El('clip-xray-bar-detail');
  if LE = nil then Exit;
  LBars := JArr(FData, 'bars');
  if (LBars = nil) or (LBars.length = 0) then
  begin
    LE.innerHTML := '<p class="muted">No complete bars extracted in this selection.</p>';
    Exit;
  end;
  if (FSelectedBar < 0) or (FSelectedBar >= LBars.length) then FSelectedBar := 0;
  LBar := TJSObject(LBars[FSelectedBar]);
  LSteps := JArr(LBar, 'steps');
  LShowLevels := False;
  LRises := '';
  LHasRise := False;
  if LSteps <> nil then
    for S := 0 to LSteps.length - 1 do
    begin
      LStepObj := TJSObject(LSteps[S]);
      if JNum(LStepObj, 'low_band_dbfs', 1) <= 0 then LShowLevels := True;
      LMs := JNum(LStepObj, 'upper_attack_ms', -1);
      if (LMs < 0) or (LMs >= JNum(FData, 'duration_ms', 0)) then
      begin
        LRises := LRises + '<span class="xray-no-rise" aria-hidden="true">' +
          IntToStr(S + 1) + '</span>';
        Continue;
      end;
      LHasRise := True;
      LAction := '';
      if JBool(LStepObj, 'hat_from_attack', False) then
      begin
        LLabel := '+ Hat';
        LAction := ' is-proposal';
      end
      else if JNum(LStepObj, 'hat', 0) > 0 then LLabel := 'Hat'
      else if JNum(LStepObj, 'snare', 0) > 0 then LLabel := 'Snare'
      else LLabel := 'No vote';
      LHint := 'Cue step ' + IntToStr(S + 1) + ', ' +
        IfThen(LAction <> '', 'Hat proposed', LLabel) + ', ' + Format('%.2f', [LMs / 1000]) + ' seconds';
      LRises := LRises + '<button type="button" id="xray-rise-' + IntToStr(S) +
        '" class="xray-rise' + LAction + '" aria-label="' + LHint + '" title="' + LHint + '">' +
        IntToStr(S + 1) + '<b>' + LLabel + '</b></button>';
    end;
  FindNextHat;
  if LHasRise then
    LRises := '<div class="xray-pulse">' + LRises + '</div>' +
      '<small>+ Hat is a suggestion. Choose a step to cue 150 ms before the attack.</small>'
  else LRises := '';
  if LNextBar >= 0 then
    LRises := '<button type="button" class="xray-rise is-next" id="xray-next-hat">' +
      'Next + Hat · bar ' + IntToStr(LNextBar + 1) + ' →</button>' + LRises;
  if LRises <> '' then
    LRises := '<div class="xray-rises"><span>Bright attacks · Experimental</span>' +
      LRises + '</div>';

  LH :=
    '<div class="xray-bar-head">' +
      '<strong>Bar ' + IntToStr(FSelectedBar + 1) + ' / ' + IntToStr(LBars.length) + '</strong> ' +
      '<span class="badge">' + Format('%.1f', [JNum(LBar, 'local_bpm', 120)]) + ' BPM</span> ' +
      '<span class="badge badge-accent">Chord ' + EscHtml(JStr(LBar, 'chord_label', '—')) +
        ' (' + PctStr(JNum(LBar, 'chord_conf', 0)) + ')</span> ' +
      '<span class="badge">Beat ' + PctStr(JNum(LBar, 'beat_conf', 0)) + '</span> ' +
      '<span class="badge">FX ' + EscHtml(JStr(LBar, 'fx_space', '')) + '</span> ' +
      '<span class="badge">' + IntToStr(Round(JNum(LBar, 'drum_hits', 0))) + ' drum hits</span>' +
    '</div>' +
    LRises + '<div class="xray-step-table-wrap"><table class="xray-step-table"><thead><tr>' +
      '<th>Step</th><th>Origin</th><th>Bass</th>' +
      IfThen(LShowLevels, '<th title="Low frequencies in the full mix, RMS in dBFS">Low dBFS</th>', '') +
      '<th>Chord</th><th>Lead</th><th>Kick</th><th>Snare</th><th>Hat</th>' +
    '</tr></thead><tbody>';

  if LSteps <> nil then
  begin
    for S := 0 to LSteps.length - 1 do
    begin
      LStepObj := TJSObject(LSteps[S]);
      LBassM := Round(JNum(LStepObj, 'bass', -1));
      LLeadM := Round(JNum(LStepObj, 'lead', -1));
      LKV := Round(JNum(LStepObj, 'kick', 0));
      LSV := Round(JNum(LStepObj, 'snare', 0));
      LHV := Round(JNum(LStepObj, 'hat', 0));
      LBassNote := MidiNoteName(LBassM);
      if (LBassM >= 0) and (JNum(LStepObj, 'bass_act', -1) = 2) then
        LBassNote := LBassNote + ' hold';
      LLevel := '';
      if LShowLevels then
      begin
        LDb := JNum(LStepObj, 'low_band_dbfs', 1);
        if LDb <= 0 then LLevel := Format('%.1f', [LDb]) else LLevel := '—';
        LLevel := '<td data-label="Low dBFS">' + LLevel + '</td>';
      end;
      LChStr := '—';
      LChords := JArr(LStepObj, 'chord');
      if (LChords <> nil) and (LChords.length > 0) then
      begin
        LChStr := '';
        for K := 0 to LChords.length - 1 do
        begin
          if K > 0 then LChStr := LChStr + ' ';
          LChStr := LChStr + MidiNoteName(Round(Double(LChords[K])));
        end;
      end;
      LH := LH +
        '<tr class="' + IfThen(not JBool(LStepObj, 'known', True), 'is-unknown', '') + '">' +
        '<td data-label="Step">' + IntToStr(S + 1) + '</td>' +
        '<td data-label="Origin">' + EscHtml(JStr(LStepObj, 'origin', '')) + '</td>' +
        '<td data-label="Bass">' + LBassNote + '</td>' + LLevel +
        '<td data-label="Chord">' + EscHtml(LChStr) + '</td>' +
        '<td data-label="Lead">' + MidiNoteName(LLeadM) + '</td>' +
        '<td data-label="Kick">' + IfThen(LKV > 0, IntToStr(LKV), '·') + '</td>' +
        '<td data-label="Snare">' + IfThen(LSV > 0, IntToStr(LSV), '·') + '</td>' +
        '<td data-label="Hat">' + IfThen(LHV > 0, IntToStr(LHV), '·') + '</td>' +
        '</tr>';
    end;
  end;
  LH := LH + '</tbody></table></div>';
  LE.innerHTML := LH;
  if LRises <> '' then
  begin
    if LSteps <> nil then
      for S := 0 to LSteps.length - 1 do
        BindCue('xray-rise-' + IntToStr(S), FSelectedBar, S);
    if LNextBar >= 0 then BindCue('xray-next-hat', LNextBar, LNextStep);
  end;
end;

procedure TStudioClipXRay.RenderPatternsAndProbs;
var
  LPats, LBass, LReleases: TJSArray;
  LProbs, LPat: TJSObject;
  LE: TJSHTMLElement;
  LH: String;
  I: Integer;
  LHasBass, LHasChords: Boolean;

  function PatternLane(const AName, AKey: String; const ACarry: Integer = 0): String;
  var
    K, V: Integer;
    LValues: TJSArray;
    LClass, LText, LDescription: String;
  begin
    Result := '';
    LValues := JArr(LPat, AKey);
    if (LValues = nil) or (LValues.length <> 8) then Exit;
    Result := '<div class="xray-pat-lane"><span class="xray-prob-lbl">' + AName + '</span>';
    for K := 0 to 7 do
    begin
      V := Round(Double(LValues[K]));
      LClass := '';
      LDescription := AName + ' step ' + IntToStr(K + 1);
      if V = 0 then
      begin
        LText := '·';
        if AKey = 'chord_steps' then LDescription := LDescription + ' · No proposal'
        else LDescription := LDescription + ' · No strike';
      end
      else if V >= 128 then
      begin
        LText := '—';
        LDescription := LDescription + ' · Hold';
        LClass := ' is-held';
      end
      else
      begin
        LText := IntToStr(V);
        LDescription := LDescription + ' · Velocity ' + LText;
        if V >= 96 then LClass := ' is-strong' else LClass := ' is-hit';
        if (ACarry and (1 shl K)) <> 0 then
        begin
          LClass := LClass + ' can-hold';
          LDescription := LDescription + ' · WFC can sustain a repeated note';
        end;
      end;
      if (AKey = 'bass_steps') and ((Round(JNum(LPat, 'bass_optional_mask', 0)) and (1 shl K)) <> 0) then
      begin
        LClass := LClass + ' rest-option';
        LDescription := LDescription + ' · Optional bass due to weak low frequencies';
      end;
      if (AKey = 'chord_steps') and (LReleases <> nil) and (LReleases.length = 8) and
         (Integer(LReleases[K]) > 0) then
      begin
        LText := IntToStr(Integer(LReleases[K])) + '%';
        LDescription := LDescription + ' · Release at ' + LText + ' of step';
      end;
      Result := Result + '<span class="xray-pat-dot' + LClass +
        '" title="' + LDescription + '" role="img" aria-label="' + LDescription + '">' + LText + '</span>';
    end;
    Result := Result + '</div>';
  end;

  function ProbRowHtml(const ALabel, AColor: String; const AArr: TJSArray): String;
  var
    K: Integer;
    LV: Double;
  begin
    Result := '<div class="xray-prob-row"><span class="xray-prob-lbl">' + ALabel + '</span>';
    for K := 0 to 7 do
    begin
      if (AArr <> nil) and (K < AArr.length) then LV := Double(AArr[K]) else LV := 0.0;
      Result := Result + '<span class="xray-prob-cell" style="background:' + AColor +
        ';opacity:' + Format('%.2f', [0.12 + 0.88 * Max(0.0, Min(1.0, LV))]) +
        '" title="Step ' + IntToStr(K + 1) + ': ' + PctStr(LV) + '">' +
        IntToStr(Round(LV * 100.0)) + '</span>';
    end;
    Result := Result + '</div>';
  end;
begin
  LE := El('clip-xray-patterns');
  if LE = nil then Exit;
  LH := '';
  LProbs := JObj(FData, 'step_probs');
  if LProbs <> nil then
  begin
    LH := LH +
      '<div class="xray-subblock"><h4>Learned 8-Step Pocket Probabilities (K=' +
      Format('%.1f', [JNum(LProbs, 'bar_density_kick', 0)]) + '/bar · S=' +
      Format('%.1f', [JNum(LProbs, 'bar_density_snare', 0)]) + '/bar · H=' +
      Format('%.1f', [JNum(LProbs, 'bar_density_hat', 0)]) + '/bar)</h4>' +
      ProbRowHtml('Kick', '#f97316', JArr(LProbs, 'kick')) +
      ProbRowHtml('Snare', '#f43f5e', JArr(LProbs, 'snare')) +
      ProbRowHtml('Hat', '#eab308', JArr(LProbs, 'hat')) +
      ProbRowHtml('Bass', '#fb7185', JArr(LProbs, 'bass')) +
      ProbRowHtml('Chord', '#a78bfa', JArr(LProbs, 'chord')) +
      '</div>';
  end;

  LPats := JArr(FData, 'drum_patterns');
  if (LPats <> nil) and (LPats.length > 0) then
  begin
    LH := LH + '<div class="xray-subblock"><h4>One-bar patterns · velocity</h4>' +
      '<div class="xray-pat-grid">';
    LHasBass := False;
    LHasChords := False;
    for I := 0 to LPats.length - 1 do
    begin
      LPat := TJSObject(LPats[I]);
      LBass := JArr(LPat, 'bass_steps');
      if JArr(LPat, 'chord_steps') <> nil then LHasChords := True;
      LReleases := JArr(LPat, 'chord_releases');
      if (LBass <> nil) and (LBass.length = 8) then LHasBass := True;
      LH := LH + '<div class="xray-pat-card">' +
        '<div class="xray-pat-title">' +
        IfThen(JBool(LPat, 'is_fill', False), 'Fill ', 'Core ') + IntToStr(I + 1) +
        ' <span class="muted">· Weight ' + Format('%.2f', [JNum(LPat, 'weight', 1)]) + '</span></div>' +
        IfThen(JBool(LPat, 'kit_unknown', False), '<p class="muted">Drum pattern unknown</p>',
          PatternLane('Kick', 'kick') + PatternLane('Snare', 'snare') + PatternLane('Hat', 'hat')) +
        PatternLane('Bass', 'bass_steps', Round(JNum(LPat, 'bass_carry_mask', 0))) +
        PatternLane('Chords', 'chord_steps') +
        '</div>';
    end;
    LH := LH + '</div>';
    if LHasChords then
      LH := LH + '<p class="xray-pat-key">Chords · Experimental. Numbers show proposed attack velocity. ' +
        'A dash holds the chord. A percentage marks a release within that step. A dot means no proposal.</p>';
    if LHasBass then
      LH := LH + '<p class="xray-pat-key">Bass · Experimental. A dash holds the note. ' +
        'An outline offers a sustain. A dotted edge offers a rest. Low dBFS measures low frequencies in the full mix.</p>';
    LH := LH + '</div>';
  end;
  LE.innerHTML := LH;
end;

procedure TStudioClipXRay.RenderAll;
var
  LE: TJSHTMLElement;
begin
  LE := El('clip-xray-title');
  if LE <> nil then
    LE.textContent := 'Clip X-Ray · ' + IfThen(FTitle <> '', FTitle, JStr(FData, 'title', 'Selection'));
  UpdateModeButtons;
  UpdateTransportUi;
  RenderSummary;
  RenderCanvas;
  RenderSelectedBarCard;
  RenderPatternsAndProbs;
end;

procedure TStudioClipXRay.RunInspect(const AForcedBpm: Integer);
var
  LBody: TJSObject;
  LResp: TJSResponse;
  LJson: TJSObject;
  LErr: String;
begin
  if (FLastRequest = nil) or FLoading then Exit;
  FLoading := True;
  StopPlayback(True);
  ClearBlobUrl;
  FTranscribedBuf := nil;

  LBody := TJSObject(TJSJSON.parse(TJSJSON.stringify(FLastRequest)));
  LBody['include_hpss_audio'] := True;
  LBody['waveform_bins'] := 240;
  if AForcedBpm > 0 then
    LBody['forced_tempo_bpm'] := AForcedBpm
  else
    LBody['forced_tempo_bpm'] := 0;

  SetStatus('Running pure-DSP HPSS, beat-phase, pitch & groove X-Ray…', False);
  try
    LResp := await(TJSResponse, FFetch('/api/studio/clip-xray', 'POST', TJSJSON.stringify(LBody)));
    if not LResp.ok then
    begin
      LErr := Trim(String(await(JSValue, LResp.text)));
      SetStatus('Clip X-Ray failed: ' + IfThen(LErr <> '', LErr, 'HTTP ' + IntToStr(LResp.status)), True);
      FLoading := False;
      Exit;
    end;
    LJson := TJSObject(await(JSValue, LResp.json));
    FData := LJson;
    FSelectedBar := 0;
    FPlayheadSec := 0.0;
    SetStatus('', False);
    RenderAll;
  except
    on E: Exception do
      SetStatus('Clip X-Ray error: ' + E.Message, True);
  end;
  FLoading := False;
end;

procedure TStudioClipXRay.OpenForSlice(const ARevision: Integer;
  const AEntryId, ASnapshot: String; const AStartFrame, AEndFrame: Double;
  const AOriginalUrl, ATitle: String);
var
  LModal, LBodyEl: TJSHTMLElement;
begin
  FLastRequest := TJSObject.new;
  FLastRequest['revision'] := ARevision;
  FLastRequest['entry'] := AEntryId;
  FLastRequest['snapshot'] := ASnapshot;
  FLastRequest['start_frame'] := Trunc(AStartFrame);
  FLastRequest['end_frame'] := Trunc(AEndFrame);
  FOriginalUrl := AOriginalUrl;
  FTitle := ATitle;
  FAuditionMode := 'original';
  LModal := El('clip-xray-backdrop');
  if LModal <> nil then LModal.hidden := False;
  asm if (document.body) { document.body.style.overflow = 'hidden'; } end;
  LBodyEl := El('clip-xray-body');
  if LBodyEl <> nil then LBodyEl.scrollTop := 0;
  RunInspect(0);
end;

procedure TStudioClipXRay.OpenForSavedClip(const AClipId, AOriginalUrl, ATitle: String);
var
  LModal, LBodyEl: TJSHTMLElement;
begin
  FLastRequest := TJSObject.new;
  FLastRequest['clip_id'] := AClipId;
  FOriginalUrl := AOriginalUrl;
  FTitle := ATitle;
  FAuditionMode := 'original';
  LModal := El('clip-xray-backdrop');
  if LModal <> nil then LModal.hidden := False;
  asm if (document.body) { document.body.style.overflow = 'hidden'; } end;
  LBodyEl := El('clip-xray-body');
  if LBodyEl <> nil then LBodyEl.scrollTop := 0;
  RunInspect(0);
end;

procedure TStudioClipXRay.Close;
var
  LModal: TJSHTMLElement;
begin
  StopPlayback(True);
  ReleaseMonitorGain(FTranscribedGain);
  ClearBlobUrl;
  LModal := El('clip-xray-backdrop');
  if LModal <> nil then LModal.hidden := True;
  asm if (document.body) { document.body.style.overflow = ''; } end;
end;

end.
