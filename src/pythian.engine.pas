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
unit pythian.engine;

{$mode delphi}
{$H+}

interface

uses
  pythian.audio,
  pythian.bus,
  pythian.schedule,
  pythian.instrument.recipe,
  pythian.percussion,
  pythian.effects.catalog,
  pythian.effects.rack;

const
  SynthEngineVersion = 1;
  MaximumEngineChannels = 16;

type
  { High-level, WFC-free, device-free Pascal synthesis engine facade.
    Composes Pythian's primary TBusGraph, TScheduledSynth, TRecipeInstrument,
    TPercussionInstrument, and TEffectChain into a clean multi-channel
    instrument + drum + master-FX runtime usable from native apps, DAW plugins,
    games, and pas2js/Web Audio worklets. }
  TPythianSynthEngine = class
  private
    FSampleRate: Integer;
    FChannelCount: Integer;
    FMasterBus: Integer;
    FDrumBus: Integer;
    FSeed: Cardinal;
    FNextNoteSeed: Cardinal;
    FGraph: TBusGraph;
    FScheduler: TScheduledSynth;
    FChannels: array of TRecipeInstrument;
    FDrums: array[TPercussionKind] of TPercussionInstrument;
    procedure CheckChannel(const AChannel: Integer);
    function NextSeed: Cardinal;
    function GetCurrentFrame: Int64;
    function GetActiveVoices: Integer;
  public
    constructor Create(const ASampleRate: Integer = 44100;
      const AChannelCount: Integer = 8;
      const ASeed: Cardinal = 731;
      const AVoiceLimit: Integer = 128);
    destructor Destroy; override;

    { Load a built-in patch by ID (e.g. 'analog-bass', 'unison-pad',
      'plucked-string', 'electric-piano', 'acid-lead', 'lofi-keys', 'fm-bell'). }
    procedure LoadBuiltInPatch(const AChannel: Integer; const APatchId: String);
    { Load any custom detached TInstrumentRecipe onto a channel. }
    procedure LoadRecipe(const AChannel: Integer; const ARecipe: TInstrumentRecipe;
      const ASamples: TInstrumentSampleBindings = nil);

    { Adjust channel or master gain (0..2). }
    procedure SetChannelGain(const AChannel: Integer; const AGain: Double);
    procedure SetDrumGain(const AGain: Double);
    procedure SetMasterGain(const AGain: Double);

    { Attach catalog effects to a channel, drum bus, or master bus. }
    procedure AddChannelEffect(const AChannel: Integer; const ASettings: TCatalogEffectSettings);
    procedure AddDrumEffect(const ASettings: TCatalogEffectSettings);
    procedure AddMasterEffect(const ASettings: TCatalogEffectSettings);

    { Schedule pitched notes (StartOffsetSeconds relative to current engine frame). }
    function ScheduleNote(const AChannel, AMidiKey, AVelocity: Integer;
      const AStartOffsetSeconds, AGateSeconds: Double): Boolean;
    { Trigger a note immediately at the current engine frame. }
    function NoteOn(const AChannel, AMidiKey, AVelocity: Integer;
      const AGateSeconds: Double = 0.5): Boolean;
    { Release all currently playing notes on a channel cleanly via their envelopes. }
    procedure ReleaseChannel(const AChannel: Integer);

    { Schedule or trigger any of Pythian's 8 built-in percussion instruments. }
    procedure SetDrumCharacter(const ACharacter: TPercussionCharacter);
    function ScheduleDrum(const AKind: TPercussionKind; const AVelocity: Integer;
      const AStartOffsetSeconds: Double): Boolean;
    function TriggerDrum(const AKind: TPercussionKind; const AVelocity: Integer = 100): Boolean;

    { Pull interleaved stereo samples from the live engine clock (real-time / Web Audio). }
    function ProcessBlock(const AFrames: Integer): TAudioSamples;
    { Render a stereo TAudioClip of the requested duration from the current frame. }
    function RenderClip(const ADurationSeconds: Double): TAudioClip;
    { Reset active voices, bus history, and frame clock back to zero. }
    procedure Reset;

    property SampleRate: Integer read FSampleRate;
    property ChannelCount: Integer read FChannelCount;
    property CurrentFrame: Int64 read GetCurrentFrame;
    property ActiveVoices: Integer read GetActiveVoices;
  end;

implementation

uses
  Math,
  pythian.time,
  pythian.synth,
  pythian.effects,
  pythian.instrument.catalog;

constructor TPythianSynthEngine.Create(const ASampleRate, AChannelCount: Integer;
  const ASeed: Cardinal; const AVoiceLimit: Integer);
var
  LSettings: array of TBusSettings;
  I: Integer;
  LKind: TPercussionKind;
begin
  inherited Create;
  ValidateAudioFormat(ASampleRate, 2);
  if (AChannelCount < 1) or (AChannelCount > MaximumEngineChannels) then
    raise EAudio.Create('Synth engine requires 1..16 channels');
  FSampleRate := ASampleRate;
  FChannelCount := AChannelCount;
  FDrumBus := AChannelCount;
  FMasterBus := AChannelCount + 1;
  FSeed := ASeed;
  FNextNoteSeed := ASeed;

  SetLength(LSettings, FMasterBus + 1);
  for I := 0 to High(LSettings) do
  begin
    LSettings[I] := DefaultBusSettings;
    LSettings[I].Gain := 1.0;
    LSettings[I].SmoothingSeconds := 0.01;
  end;
  LSettings[FMasterBus].Gain := 0.85;

  FGraph := TBusGraph.Create(FSampleRate, LSettings);
  for I := 0 to FChannelCount - 1 do
    FGraph.AddSend(I, FMasterBus, stPostFader, 1.0, 0);
  FGraph.AddSend(FDrumBus, FMasterBus, stPostFader, 1.0, 0);
  // Default protective master peak limiter (-1 dBFS)
  FGraph.AddEffect(FMasterBus, CreateCatalogEffect(FSampleRate, DefaultCatalogEffect(ceLimiter)));

  FScheduler := TScheduledSynth.Create(FGraph, AVoiceLimit, 4000000, 0);
  SetLength(FChannels, FChannelCount);
  for I := 0 to FChannelCount - 1 do
    FChannels[I] := nil;
  for LKind := Low(TPercussionKind) to High(TPercussionKind) do
    FDrums[LKind] := TPercussionInstrument.Create(FSampleRate,
      DefaultPercussionSettings(LKind, FSampleRate));
end;

destructor TPythianSynthEngine.Destroy;
var
  I: Integer;
  LKind: TPercussionKind;
begin
  FScheduler.Free;
  for I := 0 to High(FChannels) do
    FChannels[I].Free;
  for LKind := Low(TPercussionKind) to High(TPercussionKind) do
    FDrums[LKind].Free;
  FGraph.Free;
  inherited Destroy;
end;

procedure TPythianSynthEngine.CheckChannel(const AChannel: Integer);
begin
  if (AChannel < 0) or (AChannel >= FChannelCount) then
    raise EAudio.Create('Synth engine channel index out of range');
end;

function TPythianSynthEngine.NextSeed: Cardinal;
begin
  Inc(FNextNoteSeed);
  Result := FNextNoteSeed;
end;

function TPythianSynthEngine.GetCurrentFrame: Int64;
begin
  Result := FScheduler.NextFrame;
end;

function TPythianSynthEngine.GetActiveVoices: Integer;
begin
  Result := FScheduler.ActiveCount;
end;

procedure TPythianSynthEngine.LoadBuiltInPatch(const AChannel: Integer;
  const APatchId: String);
var
  LRecipes: TInstrumentRecipes;
  LRecipe: TInstrumentRecipe;
begin
  CheckChannel(AChannel);
  LRecipes := BuiltInInstrumentRecipes;
  LRecipe := FindInstrumentRecipe(LRecipes, APatchId);
  LoadRecipe(AChannel, LRecipe);
end;

procedure TPythianSynthEngine.LoadRecipe(const AChannel: Integer;
  const ARecipe: TInstrumentRecipe; const ASamples: TInstrumentSampleBindings);
var
  LNext: TRecipeInstrument;
begin
  CheckChannel(AChannel);
  LNext := TRecipeInstrument.Create(ARecipe, FSampleRate, ASamples);
  try
    FScheduler.StopGroup(AChannel);
    FChannels[AChannel].Free;
    FChannels[AChannel] := LNext;
    LNext := nil;
  finally
    LNext.Free;
  end;
end;

procedure TPythianSynthEngine.SetChannelGain(const AChannel: Integer; const AGain: Double);
begin
  CheckChannel(AChannel);
  FGraph.SetBusGain(AChannel, AGain);
end;

procedure TPythianSynthEngine.SetDrumGain(const AGain: Double);
begin
  FGraph.SetBusGain(FDrumBus, AGain);
end;

procedure TPythianSynthEngine.SetMasterGain(const AGain: Double);
begin
  FGraph.SetBusGain(FMasterBus, AGain);
end;

procedure TPythianSynthEngine.AddChannelEffect(const AChannel: Integer;
  const ASettings: TCatalogEffectSettings);
var
  LEffect: TAudioEffect;
begin
  CheckChannel(AChannel);
  LEffect := CreateCatalogEffect(FSampleRate, ASettings);
  try
    FGraph.AddEffect(AChannel, LEffect);
    LEffect := nil;
  finally
    LEffect.Free;
  end;
end;

procedure TPythianSynthEngine.AddDrumEffect(const ASettings: TCatalogEffectSettings);
var
  LEffect: TAudioEffect;
begin
  LEffect := CreateCatalogEffect(FSampleRate, ASettings);
  try
    FGraph.AddEffect(FDrumBus, LEffect);
    LEffect := nil;
  finally
    LEffect.Free;
  end;
end;

procedure TPythianSynthEngine.AddMasterEffect(const ASettings: TCatalogEffectSettings);
var
  LEffect: TAudioEffect;
begin
  LEffect := CreateCatalogEffect(FSampleRate, ASettings);
  try
    FGraph.AddEffect(FMasterBus, LEffect);
    LEffect := nil;
  finally
    LEffect.Free;
  end;
end;

function TPythianSynthEngine.ScheduleNote(const AChannel, AMidiKey, AVelocity: Integer;
  const AStartOffsetSeconds, AGateSeconds: Double): Boolean;
var
  LStartFrame, LGateFrames, LId: Int64;
  LTones: TFrameTones;
  I: Integer;
begin
  CheckChannel(AChannel);
  if FChannels[AChannel] = nil then
    LoadBuiltInPatch(AChannel, 'analog-bass');
  RequireFinite(AStartOffsetSeconds, 'Note start offset');
  RequireFinite(AGateSeconds, 'Note gate seconds');
  if (AStartOffsetSeconds < 0) or (AGateSeconds <= 0) then
    raise EAudio.Create('Note offset must be nonnegative and gate must be positive');
  LStartFrame := FScheduler.NextFrame + SampleFramesFromSeconds(AStartOffsetSeconds, FSampleRate);
  LGateFrames := Max(1, SampleFramesFromSeconds(AGateSeconds, FSampleRate));
  LTones := FChannels[AChannel].Instrument.PlanNote(AMidiKey, AVelocity, FSampleRate,
    LStartFrame, LGateFrames, NextSeed);
  Result := Length(LTones) > 0;
  for I := 0 to High(LTones) do
  begin
    if FScheduler.TrySchedule(LTones[I], AChannel, AChannel, LId) <> srScheduled then
      Exit(False);
  end;
end;

function TPythianSynthEngine.NoteOn(const AChannel, AMidiKey, AVelocity: Integer;
  const AGateSeconds: Double): Boolean;
begin
  Result := ScheduleNote(AChannel, AMidiKey, AVelocity, 0, AGateSeconds);
end;

procedure TPythianSynthEngine.ReleaseChannel(const AChannel: Integer);
begin
  CheckChannel(AChannel);
  FScheduler.StopGroup(AChannel);
end;

procedure TPythianSynthEngine.SetDrumCharacter(const ACharacter: TPercussionCharacter);
var
  LKind: TPercussionKind;
  LSet: TPercussionSettings;
  LNext: TPercussionInstrument;
begin
  FScheduler.StopGroup(FDrumBus);
  for LKind := Low(TPercussionKind) to High(TPercussionKind) do
  begin
    LSet := DefaultPercussionSettings(LKind, FSampleRate);
    LSet.Character := ACharacter;
    LNext := TPercussionInstrument.Create(FSampleRate, LSet);
    FDrums[LKind].Free;
    FDrums[LKind] := LNext;
  end;
end;

function TPythianSynthEngine.ScheduleDrum(const AKind: TPercussionKind;
  const AVelocity: Integer; const AStartOffsetSeconds: Double): Boolean;
var
  LStartFrame, LId: Int64;
  LTones: TFrameTones;
  I: Integer;
begin
  RequireFinite(AStartOffsetSeconds, 'Drum start offset');
  if AStartOffsetSeconds < 0 then
    raise EAudio.Create('Drum start offset must be nonnegative');
  LStartFrame := FScheduler.NextFrame + SampleFramesFromSeconds(AStartOffsetSeconds, FSampleRate);
  LTones := FDrums[AKind].PlanHit(LStartFrame, AVelocity, NextSeed);
  Result := Length(LTones) > 0;
  for I := 0 to High(LTones) do
  begin
    if FScheduler.TrySchedule(LTones[I], FDrumBus, FDrumBus + Ord(AKind), LId) <> srScheduled then
      Exit(False);
  end;
end;

function TPythianSynthEngine.TriggerDrum(const AKind: TPercussionKind;
  const AVelocity: Integer): Boolean;
begin
  Result := ScheduleDrum(AKind, AVelocity, 0);
end;

function TPythianSynthEngine.ProcessBlock(const AFrames: Integer): TAudioSamples;
var
  I: Integer;
  LLeft, LRight: Double;
begin
  if (AFrames < 0) or (AFrames > MaximumClipSamples div 2) then
    raise EAudio.Create('ProcessBlock frame count out of bounds');
  Result := nil;
  SetLength(Result, AFrames * 2);
  for I := 0 to AFrames - 1 do
  begin
    FScheduler.Process(LLeft, LRight);
    Result[I * 2] := LLeft;
    Result[I * 2 + 1] := LRight;
  end;
end;

function TPythianSynthEngine.RenderClip(const ADurationSeconds: Double): TAudioClip;
var
  LFrames: Int64;
  LSamples: TAudioSamples;
begin
  RequireFinite(ADurationSeconds, 'Render duration');
  if ADurationSeconds <= 0 then
    raise EAudio.Create('Render duration must be positive');
  LFrames := SampleFramesFromSeconds(ADurationSeconds, FSampleRate);
  if LFrames > MaximumClipSamples div 2 then
    raise EAudio.Create('Render duration exceeds clip sample budget');
  LSamples := ProcessBlock(Integer(LFrames));
  Result := TAudioClip.Create(FSampleRate, 2, LSamples);
end;

procedure TPythianSynthEngine.Reset;
begin
  FScheduler.Reset(0);
  FNextNoteSeed := FSeed;
end;

end.
