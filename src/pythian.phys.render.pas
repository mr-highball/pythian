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
unit pythian.phys.render;

{$mode delphi}
{$H+}

interface

uses
  pythian.audio,
  pythian.acoustic.profile,
  pythian.progress,
  pythian.phys.types,
  pythian.phys.performer.fretted,
  pythian.tone.rig;

type
  TPhysFloatSamples = array of Single;

  { One recorded musical note in a role's offline lookahead ledger }
  TPhysicalLedgerNote = record
    Request: TMusicalNoteRequest;
    InstrumentId: String;
  end;
  TPhysicalLedgerNotes = array of TPhysicalLedgerNote;

  { Full-track (or chapter-window) note ledger for one musical role (0=Bass, 1=Harmony, 2=Lead) }
  TPhysicalRoleLedger = record
    RoleIndex: Integer;
    Notes: TPhysicalLedgerNotes;
    Count: Integer;
    HasPhysicalNotes: Boolean;
    DefaultInstrumentId: String;
    ToneRig: TRoleToneRig;
  end;
  TPhysicalRoleLedgers = array[0..2] of TPhysicalRoleLedger;

  TPhysicalRoleRenderResult = record
    RoleIndex: Integer;
    Active: Boolean;
    Samples: TPhysFloatSamples; { Interleaved stereo float32 [L0, R0, L1, R1, ...] }
    NoteCount: Integer;
    RigCount: Integer;
    PeakLevel: Double;
    RmsLevel: Double;
    Summary: String;
  end;
  TPhysicalRoleRenderResults = array[0..2] of TPhysicalRoleRenderResult;

  TPhysicalRenderCheck = procedure of object;

procedure InitPhysicalRoleLedgers(var ALedgers: TPhysicalRoleLedgers);
procedure AppendPhysicalLedgerNote(var ALedger: TPhysicalRoleLedger;
  const ANote: TMusicalNoteRequest; const AInstrumentId: String);

{ Renders one role's physical string stem across all distinct physical string
  instruments used by that role (handling Graph 2 dynamic switches cleanly by
  running a dedicated persistent rig per physical instrument ID with full-song
  offline biomechanical lookahead!). }
procedure RenderPhysicalRoleStem(const ALedger: TPhysicalRoleLedger;
  const ASampleRate: Integer; const ATotalFrames: Int64;
  const AQuality: TPhysicalQualityTier; const AAcoustic: TAcousticProfile;
  const ATonicPitchClass: Integer; const ASeed: Cardinal;
  out AResult: TPhysicalRoleRenderResult;
  const ACheck: TPhysicalRenderCheck = nil);

{ Renders all active physical roles (0=Bass, 1=Harmony, 2=Lead) concurrently on
  dedicated native threads (sequential fallback under pas2js) with 100% bit-exact
  determinism! }
procedure RenderPhysicalRoleStemsParallel(const ALedgers: TPhysicalRoleLedgers;
  const ASampleRate: Integer; const ATotalFrames: Int64;
  const AQuality: TPhysicalQualityTier; const AAcoustic: TAcousticProfile;
  const ATonicPitchClass: Integer; const ASeed: Cardinal;
  out AResults: TPhysicalRoleRenderResults;
  const ACheck: TPhysicalRenderCheck = nil;
  const AProgress: TWorkProgressCallback = nil);

implementation

uses
  {$IFNDEF PAS2JS}Classes, {$ENDIF}SysUtils, Math,
  pythian.phys.obstacles.world,
  pythian.phys.rig,
  pythian.phys.section;

procedure InitPhysicalRoleLedgers(var ALedgers: TPhysicalRoleLedgers);
var
  I: Integer;
begin
  for I := 0 to 2 do
  begin
    ALedgers[I] := Default(TPhysicalRoleLedger);
    ALedgers[I].RoleIndex := I;
    ALedgers[I].ToneRig := DefaultRoleToneRig;
  end;
end;

procedure AppendPhysicalLedgerNote(var ALedger: TPhysicalRoleLedger;
  const ANote: TMusicalNoteRequest; const AInstrumentId: String);
var
  LCap: Integer;
begin
  if ALedger.Count >= Length(ALedger.Notes) then
  begin
    LCap := Max(64, Length(ALedger.Notes) * 2);
    SetLength(ALedger.Notes, LCap);
  end;
  ALedger.Notes[ALedger.Count].Request := ANote;
  ALedger.Notes[ALedger.Count].InstrumentId := AInstrumentId;
  Inc(ALedger.Count);
  ALedger.HasPhysicalNotes := True;
end;

function CalibratedRoleGain(const ARoleIndex: Integer;
  const AKind: TPhysicalInstrumentKind): Double;
begin
  { Deterministic gain calibration per physical instrument class (preserves exact
    dynamic contrast without normalizing quiet drops upward!) }
  case AKind of
    pikElectricGuitarFuzz:
      if ARoleIndex = 2 then Result := 0.74 else Result := 0.82;
    pikElectricGuitarCrunch:
      if ARoleIndex = 1 then Result := 0.86 else Result := 0.76;
    pikElectricGuitarClean, pikHollowbodyJazzGuitar:
      Result := 1.02;
    pikElectricBassPicked:
      Result := 0.98;
    pikElectricBassFingered, pikElectricBassSlap:
      Result := 1.05;
    pikAcousticSteelGuitar, pikClassicalNylonGuitar, pikMandolin, pikBanjo,
    pikCharango, pikCuatro, pikAppalachianDulcimer, pikConcertHarp, pikKora:
      Result := 1.15;
    pikUprightBass, pikGuitarron:
      Result := 1.10;
    pikSitar, pikBiwa, pikShamisen, pikKoto, pikOud, pikBerimbau:
      Result := 1.25;
    pikSoloViolin, pikFolkFiddle, pikBowedViola, pikSoloCello, pikBowedContrabass:
      Result := 0.96;
    pikBowedEnsemble, pikPizzicatoEnsemble:
      Result := 1.22;
    pikGrandPiano, pikUprightPiano, pikHarpsichord, pikClavinet:
      Result := 1.05;
  else
    Result := 0.85;
  end;
end;

procedure RenderPhysicalRoleStem(const ALedger: TPhysicalRoleLedger;
  const ASampleRate: Integer; const ATotalFrames: Int64;
  const AQuality: TPhysicalQualityTier; const AAcoustic: TAcousticProfile;
  const ATonicPitchClass: Integer; const ASeed: Cardinal;
  out AResult: TPhysicalRoleRenderResult;
  const ACheck: TPhysicalRenderCheck);
type
  TInstBucket = record
    InstId: String;
    Kind: TPhysicalInstrumentKind;
    Notes: TMusicalNoteRequests;
    Count: Integer;
    FirstFrame: Int64;
    LastFrame: Int64;
  end;
var
  LBuckets: array of TInstBucket;
  LBucketCount, I, B, LFound, LFrameCount, F, LEndF: Integer;
  LKind: TPhysicalInstrumentKind;
  LProf: TPhysicalRigProfile;
  LSec: TStringSectionEnsemble;
  LL, LR, LGain, LSumSq, LPeak, LMono, LPan, LPanL, LPanR: Double;
  LInstId: String;
  LAnyAmpEnabled: Boolean;
begin
  AResult := Default(TPhysicalRoleRenderResult);
  AResult.RoleIndex := ALedger.RoleIndex;
  if (not ALedger.HasPhysicalNotes) or (ALedger.Count <= 0) or (ATotalFrames <= 0) then
    Exit;

  LFrameCount := Integer(Min(Int64(High(Integer) div 2), ATotalFrames));
  SetLength(AResult.Samples, LFrameCount * 2);
  for I := 0 to High(AResult.Samples) do
    AResult.Samples[I] := 0.0;

  { Partition ledger notes by physical instrument ID (supports Graph 2 dynamic
    instrument switches mid-song without ever clicking or cutting ringing tails!) }
  LBuckets := nil;
  LBucketCount := 0;
  for I := 0 to ALedger.Count - 1 do
  begin
    LInstId := ALedger.Notes[I].InstrumentId;
    if LInstId = '' then LInstId := ALedger.DefaultInstrumentId;
    if not TryMapRecipeIdToPhysicalKind(LInstId, LKind) then Continue;

    LFound := -1;
    for B := 0 to LBucketCount - 1 do
      if LBuckets[B].InstId = LInstId then
      begin
        LFound := B;
        Break;
      end;
    if LFound < 0 then
    begin
      LFound := LBucketCount;
      Inc(LBucketCount);
      SetLength(LBuckets, LBucketCount);
      LBuckets[LFound] := Default(TInstBucket);
      LBuckets[LFound].InstId := LInstId;
      LBuckets[LFound].Kind := LKind;
      LBuckets[LFound].FirstFrame := ALedger.Notes[I].Request.StartFrame;
      LBuckets[LFound].LastFrame := ALedger.Notes[I].Request.EndFrame;
    end;

    if LBuckets[LFound].Count >= Length(LBuckets[LFound].Notes) then
      SetLength(LBuckets[LFound].Notes, Max(32, Length(LBuckets[LFound].Notes) * 2));
    LBuckets[LFound].Notes[LBuckets[LFound].Count] := ALedger.Notes[I].Request;
    Inc(LBuckets[LFound].Count);
    if ALedger.Notes[I].Request.StartFrame < LBuckets[LFound].FirstFrame then
      LBuckets[LFound].FirstFrame := ALedger.Notes[I].Request.StartFrame;
    if ALedger.Notes[I].Request.EndFrame > LBuckets[LFound].LastFrame then
      LBuckets[LFound].LastFrame := ALedger.Notes[I].Request.EndFrame;
  end;

  if LBucketCount = 0 then Exit;

  { Subtle stereo stage placement for Harmony vs Lead while Bass anchors center }
  case ALedger.RoleIndex of
    0: LPan :=  0.00;
    1: LPan := -0.18;
  else LPan :=  0.22;
  end;
  LPanL := Cos((LPan + 1.0) * Pi * 0.25) * 1.41421356;
  LPanR := Sin((LPan + 1.0) * Pi * 0.25) * 1.41421356;

  AResult.Summary := '';
  LAnyAmpEnabled := False;
  for B := 0 to LBucketCount - 1 do
  begin
    SetLength(LBuckets[B].Notes, LBuckets[B].Count);
    LProf := DefaultPhysicalRigProfile(LBuckets[B].Kind, AQuality);
    if AAcoustic.Valid then
      AdaptPhysicalRigProfile(LProf,
        AAcoustic.Brightness01, AAcoustic.GuitarFuzz01, AAcoustic.Grit01,
        AAcoustic.SubWeight01, 1.0 - AAcoustic.AttackSoftness01, AAcoustic.SpaceTail01,
        AAcoustic.MidStereoWidth01, AAcoustic.DynamicRange01);
    if IsRoleToneRigActive(ALedger.ToneRig) then
      ApplyToneRigToPhysicalProfile(LProf, ALedger.ToneRig);
    if LProf.Amp.Enabled then
      LAnyAmpEnabled := True;
    if LBuckets[B].Kind = pikSitar then
      TuneSympatheticStringsToTonic(LProf, ATonicPitchClass, False);

    LGain := CalibratedRoleGain(ALedger.RoleIndex, LBuckets[B].Kind);
    if AResult.Summary <> '' then AResult.Summary := AResult.Summary + ', ';
    AResult.Summary := AResult.Summary + LBuckets[B].InstId +
      '(' + IntToStr(LBuckets[B].Count) + ')';

    LSec := TStringSectionEnsemble.Create(LProf, ASampleRate,
      ASeed xor Cardinal(ALedger.RoleIndex * 7919 + B * 104729));
    try
      LSec.PlanAndScheduleNotes(LBuckets[B].Notes);
      { Render cleanly through last note + 2.5s natural acoustic/cabinet tail }
      LEndF := Min(LFrameCount, Integer(LBuckets[B].LastFrame + Int64(ASampleRate) * 3));
      for F := 0 to LEndF - 1 do
      begin
        if Assigned(ACheck) and ((F and 16383) = 0) then
          ACheck;
        LSec.ReadFrame(LL, LR);
        if ALedger.RoleIndex = 0 then
        begin
          { Keep physical bass tight & phase-coherent in stereo center }
          LMono := 0.5 * (LL + LR);
          LL := LMono + 0.18 * (LL - LR);
          LR := LMono - 0.18 * (LL - LR);
        end
        else
        begin
          LL := LL * LPanL;
          LR := LR * LPanR;
        end;
        AResult.Samples[F * 2]     := AResult.Samples[F * 2]     + Single(LL * LGain);
        AResult.Samples[F * 2 + 1] := AResult.Samples[F * 2 + 1] + Single(LR * LGain);
      end;
    finally
      LSec.Free;
    end;
    Inc(AResult.NoteCount, LBuckets[B].Count);
    Inc(AResult.RigCount);
  end;

  { Apply post-amp pedalboard stompbox chain (Modulation, Tape Echo, Bloom Reverb,
    Compression, Tape Warmth, Stereo Width — and Drive/EQ if acoustic non-amp rig). }
  if IsRoleToneRigActive(ALedger.ToneRig) then
    ApplyToneRigPostChainToStereoSamples(AResult.Samples, LFrameCount, ASampleRate,
      ALedger.ToneRig, LAnyAmpEnabled);

  { Measure final stem RMS & Peak }
  LSumSq := 0.0;
  LPeak := 0.0;
  for F := 0 to LFrameCount - 1 do
  begin
    LL := AResult.Samples[F * 2];
    LR := AResult.Samples[F * 2 + 1];
    LMono := 0.5 * (LL + LR);
    LSumSq := LSumSq + LMono * LMono;
    if Abs(LL) > LPeak then LPeak := Abs(LL);
    if Abs(LR) > LPeak then LPeak := Abs(LR);
  end;
  AResult.RmsLevel := Sqrt(LSumSq / Double(Max(1, LFrameCount)));
  AResult.PeakLevel := LPeak;
  AResult.Active := True;
end;

{$IFNDEF PAS2JS}
type
  TPhysicalRoleWorkerThread = class(TThread)
  private
    FLedger: TPhysicalRoleLedger;
    FSampleRate: Integer;
    FTotalFrames: Int64;
    FQuality: TPhysicalQualityTier;
    FAcoustic: TAcousticProfile;
    FTonic: Integer;
    FSeed: Cardinal;
    FResult: TPhysicalRoleRenderResult;
    FErrorMessage: String;
    FDone: Boolean;
    procedure CheckTerminated;
  protected
    procedure Execute; override;
  public
    constructor CreateWorker(const ALedger: TPhysicalRoleLedger;
      const ASampleRate: Integer; const ATotalFrames: Int64;
      const AQuality: TPhysicalQualityTier; const AAcoustic: TAcousticProfile;
      const ATonic: Integer; const ASeed: Cardinal);
    property RenderResult: TPhysicalRoleRenderResult read FResult;
    property ErrorMessage: String read FErrorMessage;
    property Done: Boolean read FDone;
  end;

constructor TPhysicalRoleWorkerThread.CreateWorker(
  const ALedger: TPhysicalRoleLedger; const ASampleRate: Integer;
  const ATotalFrames: Int64; const AQuality: TPhysicalQualityTier;
  const AAcoustic: TAcousticProfile; const ATonic: Integer;
  const ASeed: Cardinal);
begin
  inherited Create(True);
  FreeOnTerminate := False;
  FLedger := ALedger;
  FLedger.Notes := Copy(ALedger.Notes, 0, ALedger.Count);
  FSampleRate := ASampleRate;
  FTotalFrames := ATotalFrames;
  FQuality := AQuality;
  FAcoustic := AAcoustic;
  FTonic := ATonic;
  FSeed := ASeed;
  FErrorMessage := '';
  FDone := False;
end;

procedure TPhysicalRoleWorkerThread.CheckTerminated;
begin
  if Terminated then
    raise EAbort.Create('Physical string render cancelled');
end;

procedure TPhysicalRoleWorkerThread.Execute;
begin
  try
    try
      RenderPhysicalRoleStem(FLedger, FSampleRate, FTotalFrames, FQuality,
        FAcoustic, FTonic, FSeed, FResult, CheckTerminated);
    except
      on E: EAbort do
        FErrorMessage := 'cancelled';
      on E: Exception do
        FErrorMessage := E.ClassName + ': ' + E.Message;
    end;
  finally
    FDone := True;
  end;
end;
{$ENDIF}

procedure RenderPhysicalRoleStemsParallel(const ALedgers: TPhysicalRoleLedgers;
  const ASampleRate: Integer; const ATotalFrames: Int64;
  const AQuality: TPhysicalQualityTier; const AAcoustic: TAcousticProfile;
  const ATonicPitchClass: Integer; const ASeed: Cardinal;
  out AResults: TPhysicalRoleRenderResults;
  const ACheck: TPhysicalRenderCheck;
  const AProgress: TWorkProgressCallback);
var
  I, LActiveCount, LDoneCount: Integer;
{$IFNDEF PAS2JS}
  LThreads: array[0..2] of TPhysicalRoleWorkerThread;
  LErr: String;
  LAllDone: Boolean;
{$ENDIF}
begin
  LActiveCount := 0;
  for I := 0 to 2 do
  begin
    AResults[I] := Default(TPhysicalRoleRenderResult);
    AResults[I].RoleIndex := I;
    if ALedgers[I].HasPhysicalNotes and (ALedgers[I].Count > 0) then
      Inc(LActiveCount);
  end;
  if LActiveCount = 0 then Exit;

  ReportWork(AProgress, 'instrumental_physical_strings', wuItems, 0, LActiveCount);

{$IFDEF PAS2JS}
  LDoneCount := 0;
  for I := 0 to 2 do
  begin
    if ALedgers[I].HasPhysicalNotes and (ALedgers[I].Count > 0) then
    begin
      RenderPhysicalRoleStem(ALedgers[I], ASampleRate, ATotalFrames, AQuality,
        AAcoustic, ATonicPitchClass, ASeed, AResults[I], ACheck);
      Inc(LDoneCount);
      ReportWork(AProgress, 'instrumental_physical_strings', wuItems, LDoneCount, LActiveCount);
    end;
  end;
{$ELSE}
  for I := 0 to 2 do LThreads[I] := nil;
  try
    for I := 0 to 2 do
    begin
      if ALedgers[I].HasPhysicalNotes and (ALedgers[I].Count > 0) then
      begin
        LThreads[I] := TPhysicalRoleWorkerThread.CreateWorker(
          ALedgers[I], ASampleRate, ATotalFrames, AQuality,
          AAcoustic, ATonicPitchClass, ASeed);
        LThreads[I].Start;
      end;
    end;

    repeat
      LDoneCount := 0;
      LAllDone := True;
      for I := 0 to 2 do
      begin
        if LThreads[I] <> nil then
        begin
          if LThreads[I].Done then
            Inc(LDoneCount)
          else
            LAllDone := False;
        end;
      end;
      ReportWork(AProgress, 'instrumental_physical_strings', wuItems, LDoneCount, LActiveCount);
      if not LAllDone then
      begin
        if Assigned(ACheck) then ACheck;
        Sleep(25);
      end;
    until LAllDone;

    LErr := '';
    for I := 0 to 2 do
    begin
      if LThreads[I] <> nil then
      begin
        LThreads[I].WaitFor;
        if (LErr = '') and (LThreads[I].ErrorMessage <> '') then
          LErr := LThreads[I].ErrorMessage;
        AResults[I] := LThreads[I].RenderResult;
      end;
    end;
    if LErr <> '' then
      raise EAudio.Create('Physical string rig render failed: ' + LErr);
  finally
    for I := 0 to 2 do
      if LThreads[I] <> nil then
      begin
        LThreads[I].Terminate;
        LThreads[I].WaitFor;
        LThreads[I].Free;
      end;
  end;
{$ENDIF}
end;

end.
