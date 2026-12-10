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
unit pythian.tools.studio.instrumental.output;
{$mode delphi}
{$H+}

interface

uses fpjson, pythian.audio, pythian.bus, pythian.dynamics, pythian.mix.recipe,
  pythian.wave.stream,
  pythian.acoustic.profile, pythian.fx.sends, pythian.wfc.production,
  pythian.tools.listen.assets, pythian.progress;

const
  StudioInstrumentalOutputCount = 7;
  StudioInstrumentalTailSeconds = 1;
  StudioInstrumentalOutputReserve: Int64 = 268435456;
  StudioMasterOnlyThresholdFrames: Int64 = 29520000; { 10 min + 15 s tail @ 48 kHz; matches FMasterOnly }
  StudioInstrumentalStemBuses: array[0..5] of Integer = (6, 7, 8, 9, 10, 11);

type
  TStudioStemBuses = array[0..5] of Integer;
  { One shared graph and bounded PCM sinks. Tracks <=10m retain mix + 6 stems;
    marathon streaming tracks (>10m, up to 24h) stream Master-Only to save 85%
    disk I/O while keeping full 6-bus DSP & hot-loaded dynamic mix in RAM. }
  TStudioInstrumentalOutput = class
  private
    FGraph: TBusGraph;
    FCleanBusOffset: Integer;
    FStemBuses: TStudioStemBuses;
    FAssets: array[0..6] of TListeningAssetWriter;
    FWriters: array[0..6] of TWavePcm16Writer;
    FMasterTruePeak: TTruePeakLimiter;
    FMasterTpSkipped: Integer;
    FMasterOnly: Boolean;
    FMasterFramesWritten: Int64;
    FFailed: Boolean;
    FFinished: Boolean;
    FSeed: Cardinal;
    FSampleRate: Integer;
    FRecipe: TStemMixRecipe;
    { Opt-in macro-arc continuous filter sweep, kick-to-bass/pad sidechain ducking
      & Graph 2 Pass 3 per-stem isolated parallel dynamic FX send rack }
    FDynamicEnabled: Boolean;
    FDynamicPlan: TProductionPlan;
    FWindowStartBar: Int64;
    FDynamicProfile: TAcousticProfile;
    FFramesPerBar: Int64;
    FBaseTempoUs: Integer;
    FBarStartFrames: array of Int64;
    FBarCursor: Integer;
    FLastFxBarIdx: Integer;
    FFxSendRack: TDynamicFxSendRack;
    FProcessedFrames: Int64;
    FKickEnv: Double;
    FSmoothCutoffScale: Double;
    FPadLpL, FPadLpR: Double;
    FLeadLpL, FLeadLpR: Double;
    FSidechainBassDepth: Double;
    FSidechainPadDepth: Double;
    FBasePadCutoffHz: Double;
    FBaseLeadCutoffHz: Double;
    FBypassFilterSweep: Boolean;
    procedure AssignBarStartFrames(const ABarStartFrames: array of Int64);
    function BuildBarFxTarget(const ABar: TProductionBarPlan): TDynamicFxBarTarget;
    procedure WriteMasterBlock(const ASamples: TAudioSamples);
    procedure DrainMasterTruePeak;
  public
    constructor Create(const ACatalogRoot, AJobId: String; const ASampleRate: Integer;
      const AFrames: Int64; const ALevels: TJSONArray; const ASeed: Cardinal); overload;
    constructor Create(const ACatalogRoot, AJobId: String; const ASampleRate: Integer;
      const AFrames: Int64; const ALevels: TJSONArray; const ASeed: Cardinal;
      const AMix: TStemMixRecipe); overload;
    constructor Create(const ACatalogRoot, AJobId: String; const ASampleRate: Integer;
      const AFrames: Int64; const ALevels: TJSONArray; const ASeed: Cardinal;
      const AMix: TStemMixRecipe; const ACleanParts: TPartMixRecipes); overload;
    destructor Destroy; override;
    procedure ConfigureDynamicMix(const APlan: TProductionPlan;
      const AProfile: TAcousticProfile; const AFramesPerBar: Int64;
      const ABaseTempoUs: Integer = 500000); overload;
    procedure ConfigureDynamicMix(const APlan: TProductionPlan;
      const AProfile: TAcousticProfile; const AFramesPerBar: Int64;
      const ABarStartFrames: array of Int64;
      const ABaseTempoUs: Integer = 500000); overload;
    procedure UpdateDynamicMixPlan(const APlan: TProductionPlan;
      const AWindowStartBar: Int64;
      const ABaseTempoUs: Integer = 0); overload;
    procedure UpdateDynamicMixPlan(const APlan: TProductionPlan;
      const AWindowStartBar: Int64; const ABarStartFrames: array of Int64;
      const ABaseTempoUs: Integer = 0); overload;
    procedure Append(const AMaster: TAudioSamples; const AStems: TBusSampleBlocks);
    procedure FlushMaster;
    function MasterStagePath: String;
    function Finish(const AProgress: TWorkProgressCallback = nil): TJSONObject;
    function CopyMixRecipe: TStemMixRecipe;
    function StemBusIndices: TStudioStemBuses;
    property Graph: TBusGraph read FGraph;
    property CleanBusOffset: Integer read FCleanBusOffset;
    property MasterOnly: Boolean read FMasterOnly;
    property MasterFramesWritten: Int64 read FMasterFramesWritten;
  end;

{ Owned estimate, no payload allocation. Includes all seven retained files,
  primary RIFF/RF64 headers and a fixed metadata/free-space reserve. }
function StudioInstrumentalOutputEstimate(const ADurationMs: Int64;
  const ATailFrames: Int64 = -1): TJSONObject;
{ Exact musical clocks, including section lengths at fractional BPM, reuse the
  same resource accounting without rounding through milliseconds. }
function StudioInstrumentalOutputEstimateFrames(const AMusicFrames: Int64;
  const ATailFrames: Int64 = -1; const ASampleRate: Integer = 0): TJSONObject;
{ Native host volume check, before learning/rendering. Does not reserve space
  against other writers; later I/O failures remain normal terminal job errors. }
procedure AdmitStudioInstrumentalOutput(const ACatalogRoot: String;
  const ADurationMs: Int64; const ATailFrames: Int64 = -1);
procedure AdmitStudioInstrumentalOutputFrames(const ACatalogRoot: String;
  const AMusicFrames: Int64; const ATailFrames: Int64 = -1;
  const ASampleRate: Integer = 0);

implementation

uses Classes, SysUtils,
  {$IFDEF MSWINDOWS}Windows,{$ENDIF}
  {$IFDEF UNIX}Unix, BaseUnix,{$ENDIF}
  Math, pythian.effects, pythian.effects.catalog, pythian.effects.rack,
  pythian.tools.studio.instrumental.config;

const
  CPartNames: array[0..5] of String = ('Bass', 'Harmony', 'Lead', 'Kick', 'Snare', 'Hat');

procedure ApplyPartLevelScale(var APart: TPartMixRecipe; const ALevelPct: Double);
var
  LScale, LTargetGain, LRemainDb, LCurDb, LAddDb: Double;
  J, K, LAt: Integer;
  LDef: TEffectDefinition;
  LRec: TCatalogEffectRecipe;
begin
  LScale := Max(0.0, Min(2.0, ALevelPct / 100.0));
  LTargetGain := APart.Gain * LScale;
  if LTargetGain <= 1.0 then
  begin
    APart.Gain := Max(0.0, LTargetGain);
    Exit;
  end;
  APart.Gain := 1.0;
  if APart.BypassEffects then Exit;
  LRemainDb := 20.0 * Log10(LTargetGain);
  LDef := EffectDefinition(ceGain);
  for J := 0 to High(APart.Effects) do
  begin
    if (LRemainDb <= 0.001) then Break;
    if (APart.Effects[J].Settings.Kind = ceGain) and (not APart.Effects[J].Bypass) then
    begin
      for K := 0 to High(LDef.Parameters) do
        if (LDef.Parameters[K].Key = 'gain_db') and (K <= High(APart.Effects[J].Settings.Values)) then
        begin
          LCurDb := APart.Effects[J].Settings.Values[K];
          if LCurDb < 12.0 then
          begin
            LAddDb := Min(LRemainDb, 12.0 - LCurDb);
            APart.Effects[J].Settings.Values[K] := LCurDb + LAddDb;
            LRemainDb := LRemainDb - LAddDb;
          end;
        end;
    end;
  end;
  if (LRemainDb > 0.001) and (Length(APart.Effects) + Ord(APart.Pan <> 0) < MaximumEffects) then
  begin
    LRec := DefaultEffectRecipe(ceGain);
    for K := 0 to High(LDef.Parameters) do
      if LDef.Parameters[K].Key = 'gain_db' then
        LRec.Settings.Values[K] := Min(12.0, LRemainDb);
    LAt := Length(APart.Effects);
    SetLength(APart.Effects, LAt + 1);
    APart.Effects[LAt] := LRec;
  end;
end;

function StudioInstrumentalOutputEstimate(const ADurationMs: Int64;
  const ATailFrames: Int64): TJSONObject;
begin
  if (ADurationMs < 2000) or (ADurationMs > 86400000) then
    raise EAudio.Create('Track length must be 2 seconds to 24 hours');
  Result := StudioInstrumentalOutputEstimateFrames(
    ADurationMs * StudioInstrumentalRate div 1000, ATailFrames);
end;

function StudioInstrumentalOutputEstimateFrames(const AMusicFrames: Int64;
  const ATailFrames: Int64; const ASampleRate: Integer): TJSONObject;
var
  LFrames, LBytes, LTailFrames, LThreshold: Int64;
  LOutCount, LRate: Integer;
begin
  LRate := ASampleRate;
  if LRate <= 0 then LRate := StudioInstrumentalRate;
  if (AMusicFrames < 1) or
    (AMusicFrames > Int64(86400) * LRate) then
    raise EAudio.Create('Musical clock must span 1 frame to 24 hours');
  LTailFrames := ATailFrames;
  if LTailFrames = -1 then
  begin
    LTailFrames := Int64(StudioInstrumentalTailSeconds) * LRate;
  end;
  if (LTailFrames < 0) or (LTailFrames > Int64(86400) * LRate) then
  begin
    raise EAudio.Create('Effect tail must be 0 to 24 hours');
  end;
  LFrames := AMusicFrames + LTailFrames;
  LBytes := WavePcm16ByteCount(LRate, 2, LFrames);
  LThreshold := Int64(600) * Int64(LRate);
  if AMusicFrames > LThreshold then LOutCount := 1
  else LOutCount := StudioInstrumentalOutputCount;
  Result := TJSONObject.Create;
  Result.Add('sample_rate', LRate);
  Result.Add('channels', 2);
  Result.Add('bits_per_sample', 16);
  Result.Add('music_frames', AMusicFrames);
  Result.Add('tail_frames', LTailFrames);
  Result.Add('frame_count', LFrames);
  Result.Add('wav_bytes_each', LBytes);
  Result.Add('retained_outputs', LOutCount);
  Result.Add('master_only', LOutCount = 1);
  Result.Add('audio_bytes', LBytes * LOutCount);
  Result.Add('required_free_bytes', LBytes * LOutCount + StudioInstrumentalOutputReserve);
  Result.Add('lookahead_cells', 16);
  Result.Add('pcm_block_frames', 2048);
  if LOutCount = 1 then
    Result.Add('storage_note', 'Long-form streaming master WAV (>10 min mode saves 85% disk space while keeping full 6-bus WFC synthesis and dynamic mixing).')
  else
    Result.Add('storage_note', 'Mix plus six stems; retained musical decisions and analysis caches are additional. Space is checked again when the native job starts.');
end;

procedure AdmitStudioInstrumentalOutput(const ACatalogRoot: String;
  const ADurationMs: Int64; const ATailFrames: Int64);
var
  LEstimate: TJSONObject;
begin
  LEstimate := StudioInstrumentalOutputEstimate(ADurationMs, ATailFrames);
  try
    AdmitStudioInstrumentalOutputFrames(ACatalogRoot, LEstimate.Int64s['music_frames'],
      LEstimate.Int64s['tail_frames'], LEstimate.Integers['sample_rate']);
  finally
    LEstimate.Free;
  end;
end;

procedure AdmitStudioInstrumentalOutputFrames(const ACatalogRoot: String;
  const AMusicFrames: Int64; const ATailFrames: Int64;
  const ASampleRate: Integer);
var
  LEstimate: TJSONObject;
  LRoot: String;
  LFree: Int64;
  {$IFDEF MSWINDOWS}
  LTotal: Int64;
  {$ENDIF}
  {$IFDEF UNIX}
  LInfo: TStatfs;
  {$ENDIF}
begin
  LEstimate := StudioInstrumentalOutputEstimateFrames(AMusicFrames, ATailFrames, ASampleRate);
  try
    EnsureListeningAssetStorage(ACatalogRoot);
    LRoot := ListeningAssetDirectory(ACatalogRoot);
    LFree := -1;
    {$IFDEF MSWINDOWS}
    if not GetDiskFreeSpaceEx(PChar(LRoot), LFree, LTotal, nil) then
      raise EAudio.Create('Could not check available audio storage');
    {$ENDIF}
    {$IFDEF UNIX}
    if fpStatFS(PChar(LRoot), @LInfo) <> 0 then
      raise EAudio.Create('Could not check available audio storage');
    LFree := Int64(LInfo.bavail) * Int64(LInfo.bsize);
    {$ENDIF}
    if (LFree >= 0) and (LFree < LEstimate.Int64s['required_free_bytes']) then
      raise EAudio.Create('Not enough space for the mix and six stems. Choose a shorter track or free audio storage.');
  finally
    LEstimate.Free;
  end;
end;

constructor TStudioInstrumentalOutput.Create(const ACatalogRoot, AJobId: String;
  const ASampleRate: Integer; const AFrames: Int64; const ALevels: TJSONArray;
  const ASeed: Cardinal);
begin
  Create(ACatalogRoot, AJobId, ASampleRate, AFrames, ALevels, ASeed,
    DefaultStemMixRecipe(6));
end;

constructor TStudioInstrumentalOutput.Create(const ACatalogRoot, AJobId: String;
  const ASampleRate: Integer; const AFrames: Int64; const ALevels: TJSONArray;
  const ASeed: Cardinal; const AMix: TStemMixRecipe);
begin
  Create(ACatalogRoot, AJobId, ASampleRate, AFrames, ALevels, ASeed, AMix, nil);
end;

constructor TStudioInstrumentalOutput.Create(const ACatalogRoot, AJobId: String;
  const ASampleRate: Integer; const AFrames: Int64; const ALevels: TJSONArray;
  const ASeed: Cardinal; const AMix: TStemMixRecipe;
  const ACleanParts: TPartMixRecipes);
var
  LRecipe: TStemMixRecipe;
  LCleanScaled: TPartMixRecipes;
  LStemOff, LMasterBus: Integer;
  I: Integer;
begin
  inherited Create;
  if (ALevels = nil) or (ALevels.Count <> 6) then
    raise EAudio.Create('Instrumental output requires six part levels');
  FSeed := ASeed;
  FSampleRate := ASampleRate;
  FCleanBusOffset := -1;
  for I := 0 to 5 do FStemBuses[I] := StudioInstrumentalStemBuses[I];
  FMasterOnly := AFrames > (Int64(600) * Int64(ASampleRate) + Int64(ASampleRate) * 15);
  FMasterFramesWritten := 0;
  FMasterTruePeak := nil;
  FMasterTpSkipped := 0;
  FWindowStartBar := 0;
  FBaseTempoUs := 500000;
  FBarStartFrames := nil;
  FBarCursor := 0;
  FLastFxBarIdx := -1;
  FFxSendRack := nil;
  FDynamicEnabled := False;
  LRecipe := CopyStemMixRecipe(AMix);
  if Length(LRecipe.Parts) <> 6 then
  begin
    raise EAudio.Create('Instrumental output requires six part mix recipes');
  end;
  for I := 0 to 5 do
  begin
    ApplyPartLevelScale(LRecipe.Parts[I], ALevels.Floats[I]);
  end;
  { When a real mastering chain is active, let the master bus limiter's -1.0 dB
    ceiling own true peak output rather than attenuating another -3.1 dB after it.
    Dry/bypassed legacy oscillator mixes retain the historical 0.7 master gain. }
  if (not LRecipe.BypassEffects) and (Length(LRecipe.MasterEffects) > 0) then
  begin
    LRecipe.MasterGain := 1.0;
    LRecipe.StemGain := 1.0;
  end;
  if Length(ACleanParts) > 0 then
  begin
    SetLength(LCleanScaled, Length(ACleanParts));
    for I := 0 to High(ACleanParts) do
    begin
      LCleanScaled[I] := ACleanParts[I];
      LCleanScaled[I].Effects := Copy(ACleanParts[I].Effects);
      if I <= 5 then
        ApplyPartLevelScale(LCleanScaled[I], ALevels.Floats[I]);
    end;
    FGraph := CreateDualClassStemMixGraph(LRecipe, LCleanScaled, ASampleRate,
      FCleanBusOffset, LStemOff, LMasterBus);
    for I := 0 to 5 do FStemBuses[I] := LStemOff + I;
  end
  else
    FGraph := CreateStemMixGraph(LRecipe, ASampleRate);
  FRecipe := CopyStemMixRecipe(LRecipe);
  for I := 0 to 6 do
  begin
    FAssets[I] := nil;
    FWriters[I] := nil;
    if FMasterOnly and (I < 6) then Continue;
    FAssets[I] := TListeningAssetWriter.Create(ACatalogRoot, AJobId + '-part-' + IntToStr(I));
    FWriters[I] := TWavePcm16Writer.Create(FAssets[I], ASampleRate, 2, AFrames);
  end;
  { Pass 1 streaming master upgrade: 4x oversampled lookahead true-peak limiting
    plus deterministic TPDF dither on active master chains (both short and marathon streams). }
  if (not FRecipe.BypassEffects) and (Length(FRecipe.MasterEffects) > 0) then
  begin
    if FRecipe.LimitOutputs then
      FMasterTruePeak := TTruePeakLimiter.Create(ASampleRate, FRecipe.CeilingDb,
        Max(0.04, FRecipe.LimiterReleaseSeconds), 0.002);
    if FWriters[6] <> nil then
      FWriters[6].EnableDither(True, FSeed xor $517CC1B7);
  end;
end;

procedure TStudioInstrumentalOutput.WriteMasterBlock(const ASamples: TAudioSamples);
var
  LFrames, LLat, F, LOutPos: Integer;
  LOutL, LOutR: Double;
  LOutBuf: TAudioSamples;
begin
  if FMasterTruePeak = nil then
  begin
    FWriters[6].AppendSamples(ASamples);
    Inc(FMasterFramesWritten, Length(ASamples) div 2);
    Exit;
  end;
  LFrames := Length(ASamples) div 2;
  if LFrames <= 0 then Exit;
  LLat := FMasterTruePeak.LatencyFrames;
  SetLength(LOutBuf, LFrames * 2);
  LOutPos := 0;
  for F := 0 to LFrames - 1 do
  begin
    FMasterTruePeak.Process(ASamples[2 * F], ASamples[2 * F + 1], LOutL, LOutR);
    if FMasterTpSkipped < LLat then
      Inc(FMasterTpSkipped)
    else
    begin
      LOutBuf[LOutPos] := LOutL;
      LOutBuf[LOutPos + 1] := LOutR;
      Inc(LOutPos, 2);
    end;
  end;
  if LOutPos > 0 then
  begin
    SetLength(LOutBuf, LOutPos);
    FWriters[6].AppendSamples(LOutBuf);
    Inc(FMasterFramesWritten, LOutPos div 2);
  end;
end;

procedure TStudioInstrumentalOutput.DrainMasterTruePeak;
var
  LLat, F, LOutPos: Integer;
  LOutL, LOutR: Double;
  LOutBuf: TAudioSamples;
begin
  if (FMasterTruePeak = nil) or (FWriters[6] = nil) then Exit;
  LLat := FMasterTruePeak.LatencyFrames;
  if LLat <= 0 then Exit;
  SetLength(LOutBuf, LLat * 2);
  LOutPos := 0;
  for F := 0 to LLat - 1 do
  begin
    FMasterTruePeak.Process(0.0, 0.0, LOutL, LOutR);
    if FMasterTpSkipped < LLat then
      Inc(FMasterTpSkipped)
    else
    begin
      LOutBuf[LOutPos] := LOutL;
      LOutBuf[LOutPos + 1] := LOutR;
      Inc(LOutPos, 2);
    end;
  end;
  if LOutPos > 0 then
  begin
    SetLength(LOutBuf, LOutPos);
    FWriters[6].AppendSamples(LOutBuf);
    Inc(FMasterFramesWritten, LOutPos div 2);
  end;
end;

function TStudioInstrumentalOutput.MasterStagePath: String;
begin
  if FAssets[6] <> nil then Result := FAssets[6].StagePath
  else Result := '';
end;

procedure TStudioInstrumentalOutput.FlushMaster;
begin
  if (FAssets[6] <> nil) and (not FFailed) and (not FFinished) then
    FAssets[6].FlushOutput;
end;

procedure TStudioInstrumentalOutput.AssignBarStartFrames(
  const ABarStartFrames: array of Int64);
var
  I, LCount: Integer;
begin
  FBarStartFrames := nil;
  FBarCursor := 0;
  if Length(ABarStartFrames) = 0 then Exit;
  LCount := 1;
  for I := 1 to High(ABarStartFrames) do
  begin
    if ABarStartFrames[I] <= ABarStartFrames[I - 1] then Break;
    Inc(LCount);
  end;
  SetLength(FBarStartFrames, LCount);
  for I := 0 to LCount - 1 do
    FBarStartFrames[I] := ABarStartFrames[I];
end;

function TStudioInstrumentalOutput.BuildBarFxTarget(
  const ABar: TProductionBarPlan): TDynamicFxBarTarget;
var
  LBarTempoUs: Double;
  LEchoRatio: Double;
begin
  Result := DefaultDynamicFxBarTarget;
  LEchoRatio := FDynamicPlan.Profile.EchoDelayBeatRatio;
  if (not FDynamicPlan.Profile.Valid) or IsNan(LEchoRatio) or IsInfinite(LEchoRatio) or
     (LEchoRatio < 0.25) or (LEchoRatio > 2.0) then
  begin
    if FDynamicProfile.Valid and (not IsNan(FDynamicProfile.EchoDelayBeatRatio)) and
       (not IsInfinite(FDynamicProfile.EchoDelayBeatRatio)) and
       (FDynamicProfile.EchoDelayBeatRatio >= 0.25) and
       (FDynamicProfile.EchoDelayBeatRatio <= 2.0) then
      LEchoRatio := FDynamicProfile.EchoDelayBeatRatio
    else
      LEchoRatio := 0.75;
  end;
  LBarTempoUs := Round(FBaseTempoUs / Max(0.65, ABar.TempoScaleStart));
  Result.HarmonyBloomSend := ABar.BloomSend01;
  Result.LeadBloomSend := ABar.BloomSend01 * 0.72;
  Result.BloomDuckDepth := ABar.BloomDuck01;
  Result.BloomShimmer := ABar.BloomShimmer01;
  Result.HarmonyEchoSend := ABar.EchoSend01 * 0.55;
  Result.LeadEchoSend := ABar.EchoSend01;
  Result.EchoFeedback := Max(0.18, Min(0.58, 0.22 + 0.34 * ABar.EchoSend01));
  Result.EchoDelaySeconds := Max(0.08, Min(1.35, (LBarTempoUs / 1000000.0) * LEchoRatio));
  Result.HarmonyChorusSend := ABar.ChorusSend01;
  Result.LeadChorusSend := ABar.ChorusSend01 * 0.55;
  Result.HarmonyPhaserSend := ABar.PhaserSend01;
  Result.LeadPhaserSend := ABar.PhaserSend01 * 0.50;
  Result.StereoWidth := ABar.StereoWidth;
  Result.SnareHallSend := ABar.DrumHallSend01;
  Result.HatAirSend := ABar.DrumHallSend01 * 0.22;
  Result.SnareGateAmount := ABar.SnareGate01;
  Result.WetMasterGain := ABar.FxWetScale01;
  Result.SidechainPumpDepth := ABar.SidechainPump01;
end;

procedure TStudioInstrumentalOutput.UpdateDynamicMixPlan(const APlan: TProductionPlan;
  const AWindowStartBar: Int64; const ABaseTempoUs: Integer);
begin
  UpdateDynamicMixPlan(APlan, AWindowStartBar, [], ABaseTempoUs);
end;

procedure TStudioInstrumentalOutput.UpdateDynamicMixPlan(const APlan: TProductionPlan;
  const AWindowStartBar: Int64; const ABarStartFrames: array of Int64;
  const ABaseTempoUs: Integer);
begin
  if not FDynamicEnabled then Exit;
  if ABaseTempoUs > 0 then
    FBaseTempoUs := Max(100000, Min(2000000, ABaseTempoUs));
  if APlan.Enabled and APlan.Solved and (Length(APlan.Bars) > 0) then
  begin
    FDynamicPlan := CopyProductionPlan(APlan);
    FWindowStartBar := AWindowStartBar;
    AssignBarStartFrames(ABarStartFrames);
    if FFxSendRack = nil then
      FFxSendRack := TDynamicFxSendRack.Create(FSampleRate);
    FLastFxBarIdx := -1;
  end;
end;

function TStudioInstrumentalOutput.CopyMixRecipe: TStemMixRecipe;
begin
  Result := CopyStemMixRecipe(FRecipe);
end;

function TStudioInstrumentalOutput.StemBusIndices: TStudioStemBuses;
begin
  Result := FStemBuses;
end;

destructor TStudioInstrumentalOutput.Destroy;
var
  I: Integer;
begin
  for I := 0 to 6 do
  begin
    FWriters[I].Free;
    FAssets[I].Free;
  end;
  FMasterTruePeak.Free;
  FFxSendRack.Free;
  FGraph.Free;
  inherited Destroy;
end;

procedure TStudioInstrumentalOutput.ConfigureDynamicMix(const APlan: TProductionPlan;
  const AProfile: TAcousticProfile; const AFramesPerBar: Int64;
  const ABaseTempoUs: Integer);
begin
  ConfigureDynamicMix(APlan, AProfile, AFramesPerBar, [], ABaseTempoUs);
end;

procedure TStudioInstrumentalOutput.ConfigureDynamicMix(const APlan: TProductionPlan;
  const AProfile: TAcousticProfile; const AFramesPerBar: Int64;
  const ABarStartFrames: array of Int64; const ABaseTempoUs: Integer);
var
  LPulse: Double;
begin
  FDynamicEnabled := APlan.Enabled and APlan.Solved and
    (Length(APlan.Bars) > 0) and (AFramesPerBar > 0) and (FSampleRate >= 8000);
  if not FDynamicEnabled then Exit;
  FDynamicPlan := CopyProductionPlan(APlan);
  FDynamicProfile := AProfile;
  FFramesPerBar := AFramesPerBar;
  if ABaseTempoUs > 0 then
    FBaseTempoUs := Max(100000, Min(2000000, ABaseTempoUs))
  else
    FBaseTempoUs := 500000;
  AssignBarStartFrames(ABarStartFrames);
  if FFxSendRack = nil then
    FFxSendRack := TDynamicFxSendRack.Create(FSampleRate)
  else
    FFxSendRack.Reset;
  FLastFxBarIdx := -1;
  FProcessedFrames := 0;
  FKickEnv := 0.0;
  FSmoothCutoffScale := Max(0.45, Min(1.60, FDynamicPlan.Bars[0].FilterCutoffScale));
  FPadLpL := 0.0;
  FPadLpR := 0.0;
  FLeadLpL := 0.0;
  FLeadLpR := 0.0;
  FBypassFilterSweep := False;
  if AProfile.Valid then
  begin
    if (AProfile.TimbreFamily in [atfAcousticPiano, atfChamberStrings]) then
    begin
      { Pure Concert-Hall Acoustic Piano / Chamber Strings: ZERO synthetic filter
        sweeps and ZERO EDM sidechain ducking — preserve transparent acoustic tone! }
      FSidechainBassDepth := 0.0;
      FSidechainPadDepth := 0.0;
      FBasePadCutoffHz := FSampleRate * 0.45;
      FBaseLeadCutoffHz := FSampleRate * 0.45;
      FBypassFilterSweep := True;
    end
    else if (AProfile.TimbreFamily = atfRockGuitar) or (AProfile.GuitarFuzz01 >= 0.42) then
    begin
      { Rock / Fuzz Guitar Band: preserve raw 4x12 amp/cab tone and organic band
        dynamics — ZERO EDM pad pumping and ZERO synthwave low-pass sweeps!
        Only a transparent 6% kick-to-bass pocket tuck keeps low-end crisp. }
      FSidechainBassDepth := 0.06;
      FSidechainPadDepth := 0.0;
      FBasePadCutoffHz := FSampleRate * 0.45;
      FBaseLeadCutoffHz := FSampleRate * 0.45;
      FBypassFilterSweep := True;
    end
    else if AProfile.TimbreFamily = atfCleanPlucked then
    begin
      { Clean Plucked / Indie / Acoustic Keys: natural open dynamics with gentle
        kick-bass pocket and wide warm upper headroom. }
      FSidechainBassDepth := 0.08;
      FSidechainPadDepth := 0.05;
      FBasePadCutoffHz := 7600.0 + AProfile.Brightness01 * 4400.0;
      FBaseLeadCutoffHz := 8800.0 + AProfile.Brightness01 * 4400.0;
    end
    else
    begin
      { Electronic / Synth & Ambient / Wash: scale kick sidechain depth smoothly
        by measured rhythmic driving pulse so mellow low-drive grooves stay open
        while driving synthwave/EDM preserves rhythmic ducking. }
      LPulse := Max(0.0, Min(1.0, Max(AProfile.SubBeatDrive01, AProfile.BassPulse01)));
      FSidechainBassDepth := 0.08 + 0.18 * LPulse + 0.06 * AProfile.SubWeight01 * LPulse;
      FSidechainPadDepth := 0.05 + 0.23 * LPulse;
      FBasePadCutoffHz := 4200.0 + AProfile.Brightness01 * 4800.0;
      FBaseLeadCutoffHz := 5600.0 + AProfile.Brightness01 * 5600.0;
    end;
  end
  else
  begin
    FSidechainBassDepth := 0.16;
    FSidechainPadDepth := 0.20;
    FBasePadCutoffHz := 5200.0;
    FBaseLeadCutoffHz := 7200.0;
  end;
end;

procedure TStudioInstrumentalOutput.Append(const AMaster: TAudioSamples;
  const AStems: TBusSampleBlocks);
var
  I, F, LFrameCount, LBarIdx: Integer;
  LAbsFrame: Int64;
  LMaster: TAudioSamples;
  LStems: TBusSampleBlocks;
  LAtkAlpha, LRelAlpha, LCutAlpha: Double;
  LTargetScale, LK, LDuck, LBassGain, LPadGain: Double;
  LPadCutHz, LLeadCutHz, LaPad, LaLead: Double;
  LOldBL, LOldBR, LOldPL, LOldPR, LOldLL, LOldLR: Double;
  LOldKL, LOldKR, LOldSL, LOldSR, LOldHL, LOldHR: Double;
  LNewBL, LNewBR, LNewPL, LNewPR, LNewLL, LNewLR: Double;
  LNewKL, LNewKR, LNewSL, LNewSR, LNewHL, LNewHR: Double;
  LDeltaL, LDeltaR, LDeltaScale: Double;
  LMid, LSide, LML, LMR: Double;

  function SoftLimit(const X: Double): Double;
  const
    CThresh = 0.81;
    CCeil = 0.891;
  var
    A, Ex: Double;
  begin
    A := Abs(X);
    if A <= CThresh then Exit(X);
    Ex := (A - CThresh) / (CCeil - CThresh);
    Result := Sign(X) * (CThresh + (CCeil - CThresh) * (Ex / (1.0 + Ex)));
  end;

begin
  if FFailed or FFinished then raise EAudio.Create('Instrumental output is closed or failed');
  if (Length(AStems) <> 6) or (Length(AMaster) = 0) then
    raise EAudio.Create('Instrumental output requires matching master and six stem blocks');
  for I := 0 to 5 do
    if Length(AStems[I]) <> Length(AMaster) then
      raise EAudio.Create('Instrumental output blocks have different clocks');
  try
    if not FDynamicEnabled then
    begin
      if not FMasterOnly then
        for I := 0 to 5 do FWriters[I].AppendSamples(AStems[I]);
      WriteMasterBlock(AMaster);
      Exit;
    end;

    LMaster := Copy(AMaster);
    SetLength(LStems, 6);
    for I := 0 to 5 do LStems[I] := Copy(AStems[I]);

    LFrameCount := Length(LMaster) div 2;
    LAtkAlpha := 1.0 - Exp(-1.0 / Max(1.0, 0.003 * FSampleRate));
    LRelAlpha := 1.0 - Exp(-1.0 / Max(1.0, 0.145 * FSampleRate));
    LCutAlpha := 1.0 - Exp(-1.0 / Max(1.0, 0.55 * FSampleRate));
    if (not FRecipe.BypassEffects) and (Length(FRecipe.MasterEffects) > 0) then
      LDeltaScale := 0.90
    else if FRecipe.StemGain > 1E-6 then
      LDeltaScale := FRecipe.MasterGain / FRecipe.StemGain
    else
      LDeltaScale := 1.0;

    for F := 0 to LFrameCount - 1 do
    begin
      LAbsFrame := FProcessedFrames + F;
      if Length(FBarStartFrames) > 0 then
      begin
        while (FBarCursor + 1 < Length(FBarStartFrames)) and
          (LAbsFrame >= FBarStartFrames[FBarCursor + 1]) do
          Inc(FBarCursor);
        LBarIdx := Min(High(FDynamicPlan.Bars), Max(0, FBarCursor));
      end
      else
        LBarIdx := Min(High(FDynamicPlan.Bars), Max(0, Integer((LAbsFrame div FFramesPerBar) - FWindowStartBar)));
      if (FFxSendRack <> nil) and (LBarIdx <> FLastFxBarIdx) then
      begin
        FLastFxBarIdx := LBarIdx;
        FFxSendRack.SetBarTarget(BuildBarFxTarget(FDynamicPlan.Bars[LBarIdx]));
      end;
      LTargetScale := Max(0.45, Min(1.60, FDynamicPlan.Bars[LBarIdx].FilterCutoffScale));
      FSmoothCutoffScale := FSmoothCutoffScale + LCutAlpha * (LTargetScale - FSmoothCutoffScale);

      { Envelope follower on Kick stem (Part 3) }
      LOldKL := LStems[3][2 * F];
      LOldKR := LStems[3][2 * F + 1];
      LK := Max(Abs(LOldKL), Abs(LOldKR));
      if LK > FKickEnv then
        FKickEnv := FKickEnv + LAtkAlpha * (LK - FKickEnv)
      else
        FKickEnv := FKickEnv + LRelAlpha * (LK - FKickEnv);
      LDuck := Min(1.0, FKickEnv * 2.15);
      LBassGain := 1.0 - FSidechainBassDepth * LDuck;
      LPadGain := 1.0 - FSidechainPadDepth * LDuck;

      { Smooth macro-arc low-pass coefficients (Harmony & Lead) }
      LPadCutHz := Max(1200.0, Min(FSampleRate * 0.44, FBasePadCutoffHz * FSmoothCutoffScale));
      LLeadCutHz := Max(1800.0, Min(FSampleRate * 0.45, FBaseLeadCutoffHz * FSmoothCutoffScale));
      LaPad := 1.0 - Exp(-2.0 * Pi * LPadCutHz / FSampleRate);
      LaLead := 1.0 - Exp(-2.0 * Pi * LLeadCutHz / FSampleRate);

      { Part 0: Bass — sidechain pocket + tight mono-focused sub center }
      LOldBL := LStems[0][2 * F];
      LOldBR := LStems[0][2 * F + 1];
      LMid := 0.5 * (LOldBL + LOldBR);
      LSide := 0.25 * 0.5 * (LOldBL - LOldBR);
      LNewBL := (LMid + LSide) * LBassGain;
      LNewBR := (LMid - LSide) * LBassGain;

      { Part 1: Harmony / Pad — macro-arc dynamic filter sweep + kick sidechain breathing
        (bypassed on organic rock guitar bands so 4x12 amp/cab tone stays vivid) }
      LOldPL := LStems[1][2 * F];
      LOldPR := LStems[1][2 * F + 1];
      if FBypassFilterSweep then
      begin
        LNewPL := LOldPL * LPadGain;
        LNewPR := LOldPR * LPadGain;
      end
      else
      begin
        FPadLpL := FPadLpL + LaPad * (LOldPL - FPadLpL);
        FPadLpR := FPadLpR + LaPad * (LOldPR - FPadLpR);
        LNewPL := FPadLpL * LPadGain;
        LNewPR := FPadLpR * LPadGain;
      end;

      { Part 2: Lead / Arp — gentle macro-arc air bloom (bypassed on raw guitar solo rigs) }
      LOldLL := LStems[2][2 * F];
      LOldLR := LStems[2][2 * F + 1];
      if FBypassFilterSweep then
      begin
        LNewLL := LOldLL;
        LNewLR := LOldLR;
      end
      else
      begin
        FLeadLpL := FLeadLpL + LaLead * (LOldLL - FLeadLpL);
        FLeadLpR := FLeadLpR + LaLead * (LOldLR - FLeadLpR);
        LNewLL := FLeadLpL;
        LNewLR := FLeadLpR;
      end;

      { Part 3..5: Kick, Snare, Hat }
      LNewKL := LOldKL;
      LNewKR := LOldKR;
      LOldSL := LStems[4][2 * F];
      LOldSR := LStems[4][2 * F + 1];
      LNewSL := LOldSL;
      LNewSR := LOldSR;
      LOldHL := LStems[5][2 * F];
      LOldHR := LStems[5][2 * F + 1];
      LNewHL := LOldHL;
      LNewHR := LOldHR;

      { Graph 2 Pass 3 per-stem isolated parallel dynamic FX send rack:
        Bass (0) and Kick (3) stay 100% dry passthrough; Harmony (1), Lead (2),
        Snare (4), and Hat (5) receive isolated wet tails BEFORE stem writing
        and summing into the master mix. }
      if FFxSendRack <> nil then
      begin
        FFxSendRack.ProcessStemPair(0, LNewBL, LNewBR, LNewBL, LNewBR);
        FFxSendRack.ProcessStemPair(1, LNewPL, LNewPR, LNewPL, LNewPR);
        FFxSendRack.ProcessStemPair(2, LNewLL, LNewLR, LNewLL, LNewLR);
        FFxSendRack.ProcessStemPair(3, LNewKL, LNewKR, LNewKL, LNewKR);
        FFxSendRack.ProcessStemPair(4, LNewSL, LNewSR, LNewSL, LNewSR);
        FFxSendRack.ProcessStemPair(5, LNewHL, LNewHR, LNewHL, LNewHR);
        { Protect post-FX wet solo stems against > -1.0 dBFS clipping while
          staying 100% linear below 0.81 (-1.83 dBFS). }
        LNewPL := SoftLimit(LNewPL);
        LNewPR := SoftLimit(LNewPR);
        LNewLL := SoftLimit(LNewLL);
        LNewLR := SoftLimit(LNewLR);
        LNewSL := SoftLimit(LNewSL);
        LNewSR := SoftLimit(LNewSR);
        LNewHL := SoftLimit(LNewHL);
        LNewHR := SoftLimit(LNewHR);
      end;

      LStems[0][2 * F] := LNewBL;
      LStems[0][2 * F + 1] := LNewBR;
      LStems[1][2 * F] := LNewPL;
      LStems[1][2 * F + 1] := LNewPR;
      LStems[2][2 * F] := LNewLL;
      LStems[2][2 * F + 1] := LNewLR;
      LStems[3][2 * F] := LNewKL;
      LStems[3][2 * F + 1] := LNewKR;
      LStems[4][2 * F] := LNewSL;
      LStems[4][2 * F + 1] := LNewSR;
      LStems[5][2 * F] := LNewHL;
      LStems[5][2 * F + 1] := LNewHR;

      { Preserve Master bus compression/EQ glue while applying exact sculpted stem deltas }
      LDeltaL := (LNewBL - LOldBL) + (LNewPL - LOldPL) + (LNewLL - LOldLL) +
                 (LNewKL - LOldKL) + (LNewSL - LOldSL) + (LNewHL - LOldHL);
      LDeltaR := (LNewBR - LOldBR) + (LNewPR - LOldPR) + (LNewLR - LOldLR) +
                 (LNewKR - LOldKR) + (LNewSR - LOldSR) + (LNewHR - LOldHR);
      LML := LMaster[2 * F] + LDeltaScale * LDeltaL;
      LMR := LMaster[2 * F + 1] + LDeltaScale * LDeltaR;
      if FMasterTruePeak <> nil then
      begin
        LMaster[2 * F] := LML;
        LMaster[2 * F + 1] := LMR;
      end
      else
      begin
        LMaster[2 * F] := SoftLimit(LML);
        LMaster[2 * F + 1] := SoftLimit(LMR);
      end;
    end;

    Inc(FProcessedFrames, LFrameCount);
    if not FMasterOnly then
      for I := 0 to 5 do FWriters[I].AppendSamples(LStems[I]);
    WriteMasterBlock(LMaster);
  except
    FFailed := True;
    raise;
  end;
end;

function TStudioInstrumentalOutput.Finish(const AProgress: TWorkProgressCallback): TJSONObject;
var
  LAsset, LRow: TJSONObject;
  LParts, LOutputs: TJSONArray;
  I: Integer;
begin
  if FFailed or FFinished then raise EAudio.Create('Instrumental output is closed or failed');
  Result := TJSONObject.Create;
  try
    try
      { Drain lookahead true-peak tail before validating writers }
      DrainMasterTruePeak;
      { Validate every active writer before publishing the first asset. }
      for I := 0 to 6 do
        if FWriters[I] <> nil then FWriters[I].Finish;
      LParts := TJSONArray.Create;
      Result.Add('parts', LParts);
      LOutputs := TJSONArray.Create;
      Result.Add('outputs', LOutputs);
      for I := 0 to 6 do
      begin
        if FAssets[I] = nil then Continue;
        ReportWork(AProgress, 'instrumental_publish', wuItems, I, 8);
        LAsset := FAssets[I].Finish;
        try
          LRow := TJSONObject.Create;
          if I < 6 then LParts.Add(LRow) else LOutputs.Add(LRow);
          LRow.Add('storage', 'listening');
          LRow.Add('wav_sha256', LAsset.Strings['sha256']);
          LRow.Add('wav_bytes', LAsset.Int64s['bytes']);
          LRow.Add('sample_rate', LAsset.Integers['sample_rate']);
          LRow.Add('channels', LAsset.Integers['channels']);
          LRow.Add('frame_count', LAsset.Int64s['frames']);
          LRow.Add('seed', Int64(FSeed));
          LRow.Add('status', 'verified');
          if I < 6 then
          begin
            LRow.Add('name', CPartNames[I]);
            LRow.Add('part_index', I);
          end;
        finally LAsset.Free; end;
        { Seven confirmed audio outputs; the eighth step is final reference,
          metadata and review publication. Only terminal job success closes it. }
        ReportWork(AProgress, 'instrumental_publish', wuItems, I + 1, 8);
      end;
      FFinished := True;
    except
      FFailed := True;
      raise;
    end;
  except
    Result.Free;
    raise;
  end;
end;
end.
