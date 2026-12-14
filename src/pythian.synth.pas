(*
Copyright (c) 2026 mr-highball
SPDX-License-Identifier: LicenseRef-Pythian-NC-1.0
Pythian - noncommercial research and use with attribution.
Commercial use requires written permission. See LICENSE and NOTICE.md.
*)
unit pythian.synth;

{$mode delphi}
{$H+}

interface

uses
  pythian.audio,
  pythian.progress,
  pythian.automation,
  pythian.source,
  pythian.biquad,
  pythian.svf,
  pythian.oscillator,
  pythian.envelope,
  pythian.filter;

const
  SynthesisVersion = 1;
  MaximumRenderVisits = 100000000;
  MaximumToneEvents = 65536;

type
  TVoiceFilterModel = (vfmOnePole, vfmBiquad, vfmSvf, vfmLadder);
  { Optional immutable curves borrowed for synchronous rendering. Frame zero is
    note-on. Nil uses the voice/tone value; gain is a multiplier and cents add
    to the selected base frequency. Pan/cutoff/frequency curves are absolute. }
  TVoiceAutomation = record
    FrequencyHz: TAutomationCurve;
    PitchCents: TAutomationCurve;
    GainMultiplier: TAutomationCurve;
    Pan: TAutomationCurve;
    CutoffHz: TAutomationCurve;
  end;

  TSynthVoice = record
    Shape: TWaveShape;
    OscillatorQuality: TOscillatorQuality;
    Envelope: TAdsr;
    { Optional borrowed definition replacing ADSR; playing/scheduled notes clone it. }
    GateEnvelope: TGateEnvelope;
    CutoffHz: Double;
    FilterKind: TFilterKind;
    FilterModel: TVoiceFilterModel;
    BiquadKind: TBiquadKind;
    BiquadQ: Double;
    BiquadGainDb: Double;
    SvfKind: TSvfKind;
    LadderDrive: Double;
    Pan: Double;
    Gain: Double;
    { Optional velocity-to-cutoff timbre sensitivity (0..1; 0 preserves legacy static cutoff). }
    VelocityCutoffAmount: Double;
    { Optional pitch-to-cutoff key tracking relative to C4 (0..1; 0 preserves legacy static cutoff). }
    KeyTrackAmount: Double;
    Automation: TVoiceAutomation;
    { Borrowed reusable definition; nil uses Shape/OscillatorQuality. }
    SourceFactory: TAudioSourceFactory;
  end;

  TTone = record
    StartSeconds: Double;
    GateSeconds: Double;
    FrequencyHz: Double;
    Velocity: Double;
    Voice: TSynthVoice;
    Seed: Cardinal;
  end;
  TTones = array of TTone;

  TFrameTone = record
    StartFrame: Int64;
    GateFrames: Int64;
    FrequencyHz: Double;
    Velocity: Double;
    Voice: TSynthVoice;
    Seed: Cardinal;
  end;
  TFrameTones = array of TFrameTone;


  { Shared stateful note renderer. Automation is copied; SourceFactory is borrowed. }
  TPlayingTone = class
  private
    type
      TFilter = class
      private
        FOnePole: TOnePoleFilter;
        FBiquad: TBiquadFilter;
        FSvf: TSvfFilter;
        FLadder: TLadderFilter;
      public
        constructor Create(const ASampleRate: Integer; const AVoice: TSynthVoice);
        destructor Destroy; override;
        procedure SetCutoff(const ACutoffHz: Double);
        function Process(const AInput: Double): Double;
      end;
  private
    FTone: TTone;
    FSampleRate: Integer;
    FInvSampleRate: Double;
    FGainVelocity: Double;
    FHasAnyAutomation: Boolean;
    FFrame: Int64;
    FGateFrames: Int64;
    FFrameCount: Int64;
    FSource: TAudioSource;
    FEnvelope: TGateEnvelope;
    FOscillator: TOscillator;
    FFilter: TFilter;
    FRightFilter: TFilter;
    FLeft: Double;
    FRight: Double;
    FCutoff: Double;
    FCutoffMult: Double;
    FMotionCutoff, FStagedCutoff: TAutomationCurve;
    FNoteOff: Boolean;
    FFailed: Boolean;
    procedure Initialize(const ASampleRate: Integer; const ATone: TTone;
      const AGateFrames, AFrameCount: Int64);
    procedure NotifyGate;
    function ReadValues(out AValue, ARightValue, ALeftPan, ARightPan: Double): Boolean;
    function GetFinished: Boolean;
  public
    constructor Create(const ASampleRate: Integer; const ATone: TFrameTone);
    { Bounded offline compatibility: fractional envelope gate, integer source gate/end. }
    constructor CreatePrepared(const ASampleRate: Integer; const ATone: TTone;
      const AGateFrames, AFrameCount: Int64);
    destructor Destroy; override;
    { Linear offsets relative to the patch's minimum low-pass cutoff.
      Frames are local to this update. Returns additional reserved work.
      Finish before rendering. Discard on a failed batch. }
    function StageLowPass(const AOffsets: TAutomationPoints): Integer;
    procedure FinishLowPass(const APublish: Boolean);
    procedure Release;
    function ReadFrame(out ALeft, ARight: Double): Boolean;
    property Frame: Int64 read FFrame;
    property FrameCount: Int64 read FFrameCount;
    property Finished: Boolean read GetFinished;
    property Failed: Boolean read FFailed;
  end;

{ A gate and its release are each bounded to one day; the release may follow a
  complete one-day gate. Absolute starts/ends use checked Int64 frames. }
function ValidateFrameTone(const ATone: TFrameTone; const ASampleRate: Integer): Int64;
{ Policy work: source plus gate envelope and each evaluated automation curve.
  Scheduling reserves a separate 16 units for voice processing overhead. }
function SynthFrameCost(const AVoice: TSynthVoice; const ASampleRate: Integer): Integer;
function SynthReleaseFrames(const AVoice: TSynthVoice; const ASampleRate: Integer): Int64;

function DefaultSynthVoice: TSynthVoice;
{ Offline stereo rendering: per-note phase/filter state, equal-power pan,
  explicit seed. Output length includes release, and silence may be appended. }
function RenderTones(const ATones: TTones; const ASampleRate: Integer;
  const AMinimumSeconds: Double = 0; const AProgress: TWorkProgressCallback = nil): TAudioClip;
{ Exact integer placement and gate duration; release alone rounds up to frames. }
function RenderFrameTones(const ATones: TFrameTones; const ASampleRate: Integer;
  const AMinimumFrames: Int64 = 0; const AProgress: TWorkProgressCallback = nil): TAudioClip;

implementation

uses
  Math,
  pythian.time;

function IsSynthFinite(const AValue: Double): Boolean; inline;
begin
  {$ifndef pas2js}
  {$ifdef ENDIAN_LITTLE}
  Result := (PQWord(@AValue)^ and QWord($7FF0000000000000)) <> QWord($7FF0000000000000);
  {$else}
  Result := (not IsNan(AValue)) and (not IsInfinite(AValue));
  {$endif}
  {$else}
  Result := (not IsNan(AValue)) and (not IsInfinite(AValue));
  {$endif}
end;

procedure RaiseSynthNonFinite(const AValue: Double;
  const AName: {$ifdef pas2js}String{$else}PChar{$endif});
begin
  RequireFinite(AValue, String(AName));
end;

function DefaultSynthVoice: TSynthVoice;
begin
  Result.Shape := wsTriangle;
  Result.OscillatorQuality := oqNaive;
  Result.Envelope := DefaultAdsr;
  Result.GateEnvelope := nil;
  Result.CutoffHz := 1800;
  Result.FilterKind := fkLowPass;
  Result.FilterModel := vfmOnePole;
  Result.BiquadKind := bkLowPass;
  Result.BiquadQ := Sqrt(0.5);
  Result.BiquadGainDb := 0;
  Result.SvfKind := svfLowPass;
  Result.LadderDrive := 1.25;
  Result.Pan := 0;
  Result.Gain := 0.32;
  Result.VelocityCutoffAmount := 0;
  Result.KeyTrackAmount := 0;
  Result.Automation.FrequencyHz := nil;
  Result.Automation.PitchCents := nil;
  Result.Automation.GainMultiplier := nil;
  Result.Automation.Pan := nil;
  Result.Automation.CutoffHz := nil;
  Result.SourceFactory := nil;
end;

type
  TPreparedTone = record
    Tone: TTone;
    StartFrame: Integer;
    FrameCount: Integer;
    GateFrames: Integer;
  end;
  TPreparedTones = array of TPreparedTone;

function VoiceBiquadSettings(const AVoice: TSynthVoice; const AFrequency: Double): TBiquadSettings;
begin
  Result.Kind := AVoice.BiquadKind;
  Result.Q := AVoice.BiquadQ;
  Result.GainDb := AVoice.BiquadGainDb;
  Result.FrequencyHz := AFrequency;
end;

function VoiceSvfSettings(const AVoice: TSynthVoice; const AFrequency: Double): TSvfSettings;
begin
  Result.Kind := AVoice.SvfKind;
  Result.CutoffHz := AFrequency;
  Result.ResonanceQ := Max(MinimumSvfQ, Min(MaximumSvfQ, AVoice.BiquadQ));
end;

function VoiceLadderSettings(const AVoice: TSynthVoice; const AFrequency: Double): TLadderSettings;
begin
  Result.CutoffHz := AFrequency;
  Result.Resonance := Max(0.0, Min(0.98, (AVoice.BiquadQ - 0.5) / 10.0));
  if AVoice.LadderDrive <= 0 then
    Result.Drive := 1.25
  else
    Result.Drive := Max(MinimumLadderDrive, Min(MaximumLadderDrive, AVoice.LadderDrive));
end;

constructor TPlayingTone.TFilter.Create(const ASampleRate: Integer; const AVoice: TSynthVoice);
begin
  inherited Create;
  case AVoice.FilterModel of
    vfmBiquad:
      FBiquad := TBiquadFilter.Create(ASampleRate, VoiceBiquadSettings(AVoice, AVoice.CutoffHz));
    vfmSvf:
      FSvf := TSvfFilter.Create(ASampleRate, VoiceSvfSettings(AVoice, AVoice.CutoffHz));
    vfmLadder:
      FLadder := TLadderFilter.Create(ASampleRate, VoiceLadderSettings(AVoice, AVoice.CutoffHz));
  else
    FOnePole := TOnePoleFilter.Create(ASampleRate, AVoice.CutoffHz, AVoice.FilterKind);
  end;
end;

destructor TPlayingTone.TFilter.Destroy;
begin
  FLadder.Free;
  FSvf.Free;
  FBiquad.Free;
  FOnePole.Free;
  inherited;
end;

procedure TPlayingTone.TFilter.SetCutoff(const ACutoffHz: Double);
begin
  if FLadder <> nil then
    FLadder.SetCutoff(ACutoffHz)
  else if FSvf <> nil then
    FSvf.SetCutoff(ACutoffHz)
  else if FBiquad <> nil then
    FBiquad.SetFrequency(ACutoffHz)
  else
    FOnePole.SetCutoff(ACutoffHz);
end;

function TPlayingTone.TFilter.Process(const AInput: Double): Double;
begin
  if FLadder <> nil then
    Result := FLadder.Process(AInput)
  else if FSvf <> nil then
    Result := FSvf.Process(AInput)
  else if FBiquad <> nil then
    Result := FBiquad.Process(AInput)
  else
    Result := FOnePole.Process(AInput);
end;

procedure ValidateCurve(const ACurve: TAutomationCurve; const AMinimum, AMaximum: Double;
  const AOpenMinimum, AOpenMaximum: Boolean; const AName: String);
begin
  if ACurve = nil then
  begin
    Exit;
  end;
  if (ACurve.Minimum < AMinimum) or (ACurve.Maximum > AMaximum) or
    (AOpenMinimum and (ACurve.Minimum = AMinimum)) or
    (AOpenMaximum and (ACurve.Maximum = AMaximum)) then
  begin
    raise EAudio.Create(AName + ' automation outside synthesis range');
  end;
end;

procedure ValidateTone(const ATone: TTone; const ASampleRate: Integer);
var
  LMaximumFrequency: Double;
  LMinimumFrequency: Double;
begin
  if ATone.Voice.GateEnvelope = nil then
  begin
    ValidateAdsr(ATone.Voice.Envelope);
  end
  else
  begin
    SynthReleaseFrames(ATone.Voice, ASampleRate);
  end;
  if (ATone.Voice.SourceFactory = nil) and
    (not (ATone.Voice.Shape in [wsSine, wsTriangle, wsSaw, wsSquare, wsNoise]) or
    not (ATone.Voice.OscillatorQuality in [oqNaive, oqPolynomial])) then
  begin
    raise EAudio.Create('Invalid voice oscillator configuration');
  end;
  if (ATone.Voice.FilterModel = vfmOnePole) and
    not (ATone.Voice.FilterKind in [fkLowPass, fkHighPass]) then
  begin
    raise EAudio.Create('Invalid voice one-pole filter kind');
  end;
  RequireFinite(ATone.FrequencyHz, 'Tone frequency');
  RequireFinite(ATone.Velocity, 'Velocity');
  RequireFinite(ATone.Voice.CutoffHz, 'Cutoff');
  RequireFinite(ATone.Voice.Pan, 'Pan');
  RequireFinite(ATone.Voice.Gain, 'Gain');
  RequireFinite(ATone.Voice.VelocityCutoffAmount, 'Velocity cutoff amount');
  RequireFinite(ATone.Voice.KeyTrackAmount, 'Key track amount');
  if (ATone.FrequencyHz < 0) or (ATone.FrequencyHz >= ASampleRate * 0.5) or
    (ATone.Velocity < 0) or (ATone.Velocity > 1) or
    (Abs(ATone.Voice.Pan) > 1) or (ATone.Voice.Gain < 0) or
    (ATone.Voice.Gain > 1) or (ATone.Voice.CutoffHz <= 0) or
    (ATone.Voice.CutoffHz >= ASampleRate * 0.5) or
    (ATone.Voice.VelocityCutoffAmount < 0) or (ATone.Voice.VelocityCutoffAmount > 1) or
    (ATone.Voice.KeyTrackAmount < 0) or (ATone.Voice.KeyTrackAmount > 1) then
  begin
    raise EAudio.Create('Tone parameters outside synthesis contract');
  end;
  ValidateCurve(ATone.Voice.Automation.FrequencyHz, 0, ASampleRate * 0.5,
    False, True, 'Frequency');
  ValidateCurve(ATone.Voice.Automation.PitchCents, -19200, 19200,
    False, False, 'Pitch');
  ValidateCurve(ATone.Voice.Automation.GainMultiplier, 0, 16,
    False, False, 'Gain');
  ValidateCurve(ATone.Voice.Automation.Pan, -1, 1, False, False, 'Pan');
  ValidateCurve(ATone.Voice.Automation.CutoffHz, 0, ASampleRate * 0.5,
    True, True, 'Cutoff');
  if not (ATone.Voice.FilterModel in [vfmOnePole, vfmBiquad, vfmSvf, vfmLadder]) then
  begin
    raise EAudio.Create('Unknown voice filter model');
  end;
  if ATone.Voice.FilterModel = vfmBiquad then
  begin
    DesignBiquad(ASampleRate, VoiceBiquadSettings(ATone.Voice, ATone.Voice.CutoffHz));
    if ATone.Voice.Automation.CutoffHz <> nil then
    begin
      DesignBiquad(ASampleRate, VoiceBiquadSettings(ATone.Voice,
        ATone.Voice.Automation.CutoffHz.Minimum));
      DesignBiquad(ASampleRate, VoiceBiquadSettings(ATone.Voice,
        ATone.Voice.Automation.CutoffHz.Maximum));
    end;
  end
  else if ATone.Voice.FilterModel = vfmSvf then
  begin
    ValidateSvfSettings(ASampleRate, VoiceSvfSettings(ATone.Voice, ATone.Voice.CutoffHz));
    if ATone.Voice.Automation.CutoffHz <> nil then
    begin
      ValidateSvfSettings(ASampleRate, VoiceSvfSettings(ATone.Voice,
        ATone.Voice.Automation.CutoffHz.Minimum));
      ValidateSvfSettings(ASampleRate, VoiceSvfSettings(ATone.Voice,
        ATone.Voice.Automation.CutoffHz.Maximum));
    end;
  end
  else if ATone.Voice.FilterModel = vfmLadder then
  begin
    ValidateLadderSettings(ASampleRate, VoiceLadderSettings(ATone.Voice, ATone.Voice.CutoffHz));
    if ATone.Voice.Automation.CutoffHz <> nil then
    begin
      ValidateLadderSettings(ASampleRate, VoiceLadderSettings(ATone.Voice,
        ATone.Voice.Automation.CutoffHz.Minimum));
      ValidateLadderSettings(ASampleRate, VoiceLadderSettings(ATone.Voice,
        ATone.Voice.Automation.CutoffHz.Maximum));
    end;
  end;
  LMaximumFrequency := ATone.FrequencyHz;
  LMinimumFrequency := ATone.FrequencyHz;
  if ATone.Voice.Automation.FrequencyHz <> nil then
  begin
    LMaximumFrequency := ATone.Voice.Automation.FrequencyHz.Maximum;
    LMinimumFrequency := ATone.Voice.Automation.FrequencyHz.Minimum;
  end;
  if ATone.Voice.Automation.PitchCents <> nil then
  begin
    LMaximumFrequency := FrequencyWithCents(LMaximumFrequency,
      ATone.Voice.Automation.PitchCents.Maximum);
    LMinimumFrequency := FrequencyWithCents(LMinimumFrequency,
      ATone.Voice.Automation.PitchCents.Minimum);
    if LMaximumFrequency >= ASampleRate * 0.5 then
    begin
      raise EAudio.Create('Combined frequency/pitch automation reaches Nyquist');
    end;
  end;
  if ATone.Voice.SourceFactory <> nil then
  begin
    ATone.Voice.SourceFactory.ValidateRange(LMinimumFrequency, LMaximumFrequency, ASampleRate);
  end;
end;


function SynthFrameCost(const AVoice: TSynthVoice; const ASampleRate: Integer): Integer;

  function CurveWork(const ACurve: TAutomationCurve): Integer;
  begin
    Result := 0;
    if ACurve <> nil then
    begin
      { Match the gate-envelope convention. Depth includes the bounded point
        lookup or LFO leaf and each affine or point-offset layer. }
      Result := 16 * ACurve.Depth;
    end;
  end;

begin
  ValidateAudioFormat(ASampleRate, 2);
  Result := 1;
  if AVoice.SourceFactory <> nil then
  begin
    ValidateAudioFormat(ASampleRate, AVoice.SourceFactory.Channels);
    Result := AVoice.SourceFactory.FrameCost(ASampleRate);
    if (Result < 1) or (Result > MaximumRenderVisits) then
    begin
      raise EAudio.Create('Source frame cost outside rendering budget');
    end;
  end;
  if AVoice.GateEnvelope <> nil then
  begin
    Inc(Result, AVoice.GateEnvelope.FrameCost);
  end;
  Inc(Result, CurveWork(AVoice.Automation.FrequencyHz));
  Inc(Result, CurveWork(AVoice.Automation.PitchCents));
  Inc(Result, CurveWork(AVoice.Automation.GainMultiplier));
  Inc(Result, CurveWork(AVoice.Automation.Pan));
  Inc(Result, CurveWork(AVoice.Automation.CutoffHz));
  if Result > MaximumRenderVisits then
  begin
    raise EAudio.Create('Source, envelope and automation frame cost exceed rendering budget');
  end;
end;

function SynthReleaseFrames(const AVoice: TSynthVoice; const ASampleRate: Integer): Int64;
begin
  ValidateAudioFormat(ASampleRate, 2);
  if AVoice.GateEnvelope <> nil then
  begin
    Result := AVoice.GateEnvelope.ReleaseFrames;
  end
  else
  begin
    ValidateAdsr(AVoice.Envelope);
    if AVoice.Envelope.ReleaseSeconds > 86400 then
    begin
      raise EAudio.Create('Voice release exceeds one-day duration bound');
    end;
    Result := SampleFramesFromSeconds(AVoice.Envelope.ReleaseSeconds, ASampleRate);
  end;
  if Result > Int64(ASampleRate) * 86400 then
  begin
    raise EAudio.Create('Voice release exceeds one-day duration bound');
  end;
end;

function FrameToneValue(const ATone: TFrameTone; const ASampleRate: Integer): TTone;
begin
  Result := Default(TTone);
  Result.FrequencyHz := ATone.FrequencyHz;
  Result.Velocity := ATone.Velocity;
  Result.Voice := ATone.Voice;
  Result.Seed := ATone.Seed;
  Result.GateSeconds := ATone.GateFrames / ASampleRate;
end;

function ValidateFrameTone(const ATone: TFrameTone; const ASampleRate: Integer): Int64;
var
  LTone: TTone;
  LMaximumFrames: Int64;
begin
  ValidateAudioFormat(ASampleRate, 2);
  RequireExactTimingCounter(ATone.StartFrame, 'Voice start');
  RequireExactTimingCounter(ATone.GateFrames, 'Voice gate');
  LTone := FrameToneValue(ATone, ASampleRate);
  ValidateTone(LTone, ASampleRate);
  LMaximumFrames := Int64(ASampleRate) * 86400;
  if (ATone.StartFrame < 0) or (ATone.GateFrames < 0) or
    (ATone.GateFrames > LMaximumFrames) then
  begin
    raise EAudio.Create('Voice time exceeds nonnegative one-day duration bound');
  end;
  Result := ATone.GateFrames + SynthReleaseFrames(ATone.Voice, ASampleRate);
  if ATone.StartFrame > MaximumTimingInteger - Result then
  begin
    raise EAudio.Create('Voice end exceeds duration or absolute frame bound');
  end;
end;

function CopyCurve(const ACurve: TAutomationCurve): TAutomationCurve;
begin
  Result := nil;
  if ACurve <> nil then
  begin
    Result := ACurve.Clone;
  end;
end;

function EffectiveToneCutoff(const ABaseCutoff, ACutoffMult: Double;
  const ASampleRate: Integer; const AFilterModel: TVoiceFilterModel): Double;
var
  LMinHz, LMaxHz: Double;
begin
  if ACutoffMult = 1.0 then
    Exit(ABaseCutoff);
  Result := ABaseCutoff * ACutoffMult;
  LMaxHz := ASampleRate * 0.44;
  if AFilterModel = vfmBiquad then
  begin
    BiquadFrequencyBounds(ASampleRate, LMinHz, LMaxHz);
    if LMaxHz > ASampleRate * 0.44 then
      LMaxHz := ASampleRate * 0.44;
  end
  else
  begin
    LMinHz := Min(LMaxHz * 0.5, Max(1.0, ASampleRate * MinimumBiquadFrequencyRatio));
  end;
  if Result < LMinHz then
    Result := LMinHz
  else if Result > LMaxHz then
    Result := LMaxHz;
end;

procedure TPlayingTone.Initialize(const ASampleRate: Integer; const ATone: TTone;
  const AGateFrames, AFrameCount: Int64);
var
  LChannels: Integer;
  LVelFactor: Double;
  LKeyFactor: Double;
  LFilterVoice: TSynthVoice;
begin
  FSampleRate := ASampleRate;
  FInvSampleRate := 1.0 / ASampleRate;
  FTone := ATone;
  FGainVelocity := ATone.Voice.Gain * ATone.Velocity;
  FTone.Voice.GateEnvelope := nil;
  FTone.Voice.Automation := Default(TVoiceAutomation);
  FTone.Voice.Automation.FrequencyHz := CopyCurve(ATone.Voice.Automation.FrequencyHz);
  FTone.Voice.Automation.PitchCents := CopyCurve(ATone.Voice.Automation.PitchCents);
  FTone.Voice.Automation.GainMultiplier := CopyCurve(ATone.Voice.Automation.GainMultiplier);
  FTone.Voice.Automation.Pan := CopyCurve(ATone.Voice.Automation.Pan);
  FTone.Voice.Automation.CutoffHz := CopyCurve(ATone.Voice.Automation.CutoffHz);
  FHasAnyAutomation :=
    (FTone.Voice.Automation.FrequencyHz <> nil) or
    (FTone.Voice.Automation.PitchCents <> nil) or
    (FTone.Voice.Automation.GainMultiplier <> nil) or
    (FTone.Voice.Automation.Pan <> nil) or
    (FTone.Voice.Automation.CutoffHz <> nil);
  if ATone.Voice.GateEnvelope <> nil then
  begin
    FEnvelope := ATone.Voice.GateEnvelope.Clone;
  end;
  FGateFrames := AGateFrames;
  FFrameCount := AFrameCount;
  LChannels := 1;
  if ATone.Voice.SourceFactory = nil then
  begin
    FOscillator := TOscillator.Create(ASampleRate, ATone.Seed, ATone.Voice.OscillatorQuality);
  end
  else
  begin
    LChannels := ATone.Voice.SourceFactory.Channels;
    FSource := ATone.Voice.SourceFactory.CreateSource(ASampleRate, ATone.Seed);
    if FSource = nil then
    begin
      raise EAudio.Create('Source factory returned no playback instance');
    end;
  end;
  LVelFactor := 1.0;
  if FTone.Voice.VelocityCutoffAmount > 0 then
  begin
    LVelFactor := (1.0 - 0.55 * FTone.Voice.VelocityCutoffAmount) +
      (1.40 * FTone.Voice.VelocityCutoffAmount) * FTone.Velocity;
  end;
  LKeyFactor := 1.0;
  if (FTone.Voice.KeyTrackAmount > 0) and (FTone.FrequencyHz > 0) then
  begin
    LKeyFactor := Power(Max(0.25, Min(8.0, FTone.FrequencyHz / 261.63)),
      FTone.Voice.KeyTrackAmount * 0.75);
  end;
  FCutoffMult := LVelFactor * LKeyFactor;
  LFilterVoice := ATone.Voice;
  LFilterVoice.CutoffHz := EffectiveToneCutoff(ATone.Voice.CutoffHz,
    FCutoffMult, ASampleRate, ATone.Voice.FilterModel);
  FFilter := TFilter.Create(ASampleRate, LFilterVoice);
  if LChannels = 2 then
  begin
    FRightFilter := TFilter.Create(ASampleRate, LFilterVoice);
  end;
  FLeft := Cos((FTone.Voice.Pan + 1) * Pi / 4);
  FRight := Sin((FTone.Voice.Pan + 1) * Pi / 4);
  FCutoff := LFilterVoice.CutoffHz;
end;

constructor TPlayingTone.CreatePrepared(const ASampleRate: Integer; const ATone: TTone;
  const AGateFrames, AFrameCount: Int64);
var
  LMaximumGateSeconds: Double;
begin
  inherited Create;
  ValidateAudioFormat(ASampleRate, 2);
  ValidateTone(ATone, ASampleRate);
  SynthFrameCost(ATone.Voice, ASampleRate);
  RequireFinite(ATone.GateSeconds, 'Prepared envelope gate');
  { Compare like precision: a stored Double gate may round above an x87 quotient. }
  LMaximumGateSeconds := AFrameCount / ASampleRate;
  if (AGateFrames < 0) or (AGateFrames > AFrameCount) or
    (AFrameCount > MaximumClipSamples div 2) or (ATone.GateSeconds < 0) or
    (ATone.GateSeconds > LMaximumGateSeconds) then
  begin
    raise EAudio.Create('Prepared voice gate or duration exceeds offline bounds');
  end;
  Initialize(ASampleRate, ATone, AGateFrames, AFrameCount);
end;

constructor TPlayingTone.Create(const ASampleRate: Integer; const ATone: TFrameTone);
var
  LCount: Int64;
begin
  inherited Create;
  LCount := ValidateFrameTone(ATone, ASampleRate);
  SynthFrameCost(ATone.Voice, ASampleRate);
  Initialize(ASampleRate, FrameToneValue(ATone, ASampleRate), ATone.GateFrames, LCount);
end;

destructor TPlayingTone.Destroy;
begin
  FEnvelope.Free;
  FRightFilter.Free;
  FFilter.Free;
  FSource.Free;
  FOscillator.Free;
  FStagedCutoff.Free;
  FMotionCutoff.Free;
  FTone.Voice.Automation.CutoffHz.Free;
  FTone.Voice.Automation.Pan.Free;
  FTone.Voice.Automation.GainMultiplier.Free;
  FTone.Voice.Automation.PitchCents.Free;
  FTone.Voice.Automation.FrequencyHz.Free;
  inherited;
end;

function TPlayingTone.GetFinished: Boolean;
begin
  Result := FFrame >= FFrameCount;
end;

function TPlayingTone.StageLowPass(const AOffsets: TAutomationPoints): Integer;
var
  LBase: TAutomationCurve;
  LPoints: TAutomationPoints;
  LMin, LMax, LScale, LConstant, LDelta: Double;
  I: Integer;
begin
  Result := 0;
  if FStagedCutoff <> nil then
    raise EAudio.Create('A filter change is already staged');
  if FFailed then raise EAudio.Create('Failed voice cannot be reused');
  if (Length(AOffsets) = 0) or (FFrame >= FGateFrames) then Exit;
  case FTone.Voice.FilterModel of
    vfmOnePole: if FTone.Voice.FilterKind <> fkLowPass then Exit;
    vfmBiquad: if FTone.Voice.BiquadKind <> bkLowPass then Exit;
    vfmSvf: if FTone.Voice.SvfKind <> svfLowPass then Exit;
    vfmLadder: ;
  end;
  if Length(AOffsets) > MaximumAutomationPoints then
    raise EAudio.Create('Too many low-pass control points');
  LDelta := 0;
  for I := 0 to High(AOffsets) do
  begin
    RequireFinite(AOffsets[I].Value, 'Relative cutoff offset');
    if (AOffsets[I].Frame < 0) or (AOffsets[I].Frame > Int64(FSampleRate) * 86400) or
       ((I > 0) and (AOffsets[I].Frame <= AOffsets[I-1].Frame)) or
       (AOffsets[I].Transition <> atLinear) or (Abs(AOffsets[I].Value) > MaximumAutomationMagnitude) then
      raise EAudio.Create('Invalid linear low-pass gesture');
    LDelta := Max(LDelta, Abs(AOffsets[I].Value));
  end;
  if LDelta = 0 then Exit;
  { Use the immutable patch each time. A new gesture replaces the prior
    gesture, while the original cutoff sweep keeps its note clock. }
  LBase := FTone.Voice.Automation.CutoffHz;
  if LBase = nil then
  begin
    LConstant := FTone.Voice.CutoffHz;
    LMin := LConstant;
    LMax := LConstant;
  end
  else
  begin
    LConstant := 0;
    LMin := LBase.Minimum;
    LMax := LBase.Maximum;
  end;
  LScale := Min(0.5 * LMin, Min(LMin - FSampleRate * MinimumBiquadFrequencyRatio,
    0.44 * FSampleRate - LMax));
  if LScale <= 0 then Exit;
  if LDelta > LScale / LMin then LScale := LScale / LDelta
  else LScale := LMin;

  LPoints := Copy(AOffsets);
  for I := 0 to High(LPoints) do
  begin
    Inc(LPoints[I].Frame, FFrame);
    LPoints[I].Value := LConstant + LScale * AOffsets[I].Value;
  end;
  if (FFrame > 0) and (FMotionCutoff <> nil) and (LPoints[0].Frame = FFrame) then
  begin
    { Meet the old curve exactly at a new boundary. }
    LPoints[0].Value := FMotionCutoff.ValueAt(FFrame);
    if LBase <> nil then LPoints[0].Value := LPoints[0].Value - LBase.ValueAt(FFrame);
  end;
  FStagedCutoff := TAutomationCurve.CreateWithOffsets(LBase, LPoints);
  if FMotionCutoff = nil then Result := 16;
end;

procedure TPlayingTone.FinishLowPass(const APublish: Boolean);
begin
  if FStagedCutoff = nil then Exit;
  if APublish then
  begin
    FMotionCutoff.Free;
    FMotionCutoff := FStagedCutoff;
    FHasAnyAutomation := True;
  end
  else FStagedCutoff.Free;
  FStagedCutoff := nil;
end;

procedure TPlayingTone.Release;
begin
  if FFailed then
  begin
    raise EAudio.Create('Failed voice cannot be released or reused');
  end;
  if FFrame < FGateFrames then
  begin
    FGateFrames := FFrame;
    FTone.GateSeconds := FGateFrames / FSampleRate;
    if FEnvelope <> nil then
    begin
      FFrameCount := FGateFrames + FEnvelope.ReleaseFrames;
    end
    else
    begin
      FFrameCount := FGateFrames + SampleFramesFromSeconds(FTone.Voice.Envelope.ReleaseSeconds, FSampleRate);
    end;
  end;
end;

procedure TPlayingTone.NotifyGate;
begin
  if not FNoteOff and (FFrame >= FGateFrames) then
  begin
    if FSource <> nil then
    begin
      FSource.NoteOff;
    end;
    FNoteOff := True;
  end;
end;

function TPlayingTone.ReadValues(out AValue, ARightValue, ALeftPan, ARightPan: Double): Boolean;
var
  LFrequency: Double;
  LNextCutoff: Double;
  LCutoff: TAutomationCurve;
  LPan: Double;
  LSourceLeft: Double;
  LSourceRight: Double;
  LValue: Double;
  LRightValue: Double;
  LGain: Double;
  LEnvelope: Double;
begin
  if FFailed then
    raise EAudio.Create('Failed voice cannot be reused');
  try
    if (not FNoteOff) and (FFrame >= FGateFrames) then
      NotifyGate;
    if FFrame >= FFrameCount then
    begin
      AValue := 0;
      ARightValue := 0;
      ALeftPan := FLeft;
      ARightPan := FRight;
      Exit(False);
    end;
    LFrequency := FTone.FrequencyHz;
    if FHasAnyAutomation then
    begin
      if FTone.Voice.Automation.FrequencyHz <> nil then
        LFrequency := FTone.Voice.Automation.FrequencyHz.ValueAt(FFrame);
      if FTone.Voice.Automation.PitchCents <> nil then
        LFrequency := FrequencyWithCents(LFrequency,
          FTone.Voice.Automation.PitchCents.ValueAt(FFrame));
      LCutoff := FMotionCutoff;
      if LCutoff = nil then LCutoff := FTone.Voice.Automation.CutoffHz;
      if LCutoff <> nil then
      begin
        LNextCutoff := EffectiveToneCutoff(LCutoff.ValueAt(FFrame),
          FCutoffMult, FSampleRate, FTone.Voice.FilterModel);
        if LNextCutoff <> FCutoff then
        begin
          FFilter.SetCutoff(LNextCutoff);
          if FRightFilter <> nil then
            FRightFilter.SetCutoff(LNextCutoff);
          FCutoff := LNextCutoff;
        end;
      end;
      if FTone.Voice.Automation.Pan <> nil then
      begin
        LPan := FTone.Voice.Automation.Pan.ValueAt(FFrame);
        FLeft := Cos((LPan + 1) * Pi / 4);
        FRight := Sin((LPan + 1) * Pi / 4);
      end;
    end;
    if FSource = nil then
    begin
      LSourceLeft := FOscillator.Next(FTone.Voice.Shape, LFrequency);
      LSourceRight := LSourceLeft;
    end
    else
    begin
      if not FSource.ReadFrame(LFrequency, LSourceLeft, LSourceRight) then
      begin
        LSourceLeft := 0;
        LSourceRight := 0;
      end;
      if not IsSynthFinite(LSourceLeft) then
        RaiseSynthNonFinite(LSourceLeft, 'Source left sample');
      if not IsSynthFinite(LSourceRight) then
        RaiseSynthNonFinite(LSourceRight, 'Source right sample');
    end;
    if FEnvelope <> nil then
      LEnvelope := FEnvelope.ValueAt(FFrame, FGateFrames) * FGainVelocity
    else
      LEnvelope := EnvelopeAt(FTone.Voice.Envelope,
        FFrame * FInvSampleRate, FTone.GateSeconds) * FGainVelocity;
    LValue := FFilter.Process(LSourceLeft) * LEnvelope;
    if FRightFilter <> nil then
      LRightValue := FRightFilter.Process(LSourceRight) * LEnvelope
    else
      LRightValue := LValue;
    if FHasAnyAutomation and (FTone.Voice.Automation.GainMultiplier <> nil) then
    begin
      LGain := FTone.Voice.Automation.GainMultiplier.ValueAt(FFrame);
      LValue := LValue * LGain;
      LRightValue := LRightValue * LGain;
    end;
    if not IsSynthFinite(LValue) then
      RaiseSynthNonFinite(LValue, 'Voice left output');
    if not IsSynthFinite(LRightValue) then
      RaiseSynthNonFinite(LRightValue, 'Voice right output');
    Inc(FFrame);
    if (not FNoteOff) and (FFrame >= FGateFrames) then
      NotifyGate;
    AValue := LValue;
    ARightValue := LRightValue;
    ALeftPan := FLeft;
    ARightPan := FRight;
    Result := True;
  except
    FFailed := True;
    raise;
  end;
end;

function TPlayingTone.ReadFrame(out ALeft, ARight: Double): Boolean;
var
  LValue: Double;
  LRightValue: Double;
  LLeftPan: Double;
  LRightPan: Double;
begin
  Result := ReadValues(LValue, LRightValue, LLeftPan, LRightPan);
  ALeft := LValue * LLeftPan;
  ARight := LRightValue * LRightPan;
end;

function RenderPrepared(const ATones: TPreparedTones; const ASampleRate,
  AMinimumFrames: Integer; const AProgress: TWorkProgressCallback): TAudioClip;
var
  LSamples: TAudioSamples;
  LVoice: TPlayingTone;
  LIndex: Integer;
  LFrame: Integer;
  LStart: Integer;
  LFrames: Integer;
  LVisits: Int64;
  LTotalFrames: Int64;
  LDone: Int64;
  LValue: Double;
  LRightValue: Double;
  LLeftPan: Double;
  LRightPan: Double;
begin
  LFrames := AMinimumFrames;
  LVisits := 0;
  LTotalFrames := 0;
  for LIndex := 0 to High(ATones) do
  begin
    LFrames := Max(LFrames, ATones[LIndex].StartFrame + ATones[LIndex].FrameCount);
    Inc(LTotalFrames, ATones[LIndex].FrameCount);
    Inc(LVisits, Int64(ATones[LIndex].FrameCount) *
      SynthFrameCost(ATones[LIndex].Tone.Voice, ASampleRate));
    if LVisits > MaximumRenderVisits then
    begin
      raise EAudio.Create('Tone rendering exceeds visit budget');
    end;
  end;
  ReportWork(AProgress, 'synth_allocate_frames', wuFrames, 0, LFrames);
  SetLength(LSamples, LFrames * 2);
  ReportWork(AProgress, 'synth_allocate_frames', wuFrames, LFrames, LFrames);
  LDone := 0;
  ReportWork(AProgress, 'synth_voice_frames', wuFrames, 0, LTotalFrames);
  for LIndex := 0 to High(ATones) do
  begin
    LVoice := TPlayingTone.CreatePrepared(ASampleRate, ATones[LIndex].Tone,
      ATones[LIndex].GateFrames, ATones[LIndex].FrameCount);
    try
      LStart := ATones[LIndex].StartFrame;
      for LFrame := 0 to ATones[LIndex].FrameCount - 1 do
      begin
        LVoice.ReadValues(LValue, LRightValue, LLeftPan, LRightPan);
        { Preserve the offline path's Single accumulation and expression ordering. }
        LSamples[(LStart + LFrame) * 2] := LSamples[(LStart + LFrame) * 2] + LValue * LLeftPan;
        LSamples[(LStart + LFrame) * 2 + 1] :=
          LSamples[(LStart + LFrame) * 2 + 1] + LRightValue * LRightPan;
        Inc(LDone);
        if (LDone mod 4096 = 0) and (LDone < LTotalFrames) then
          ReportWork(AProgress, 'synth_voice_frames', wuFrames, LDone, LTotalFrames);
      end;
    finally
      LVoice.Free;
    end;
  end;
  ReportWork(AProgress, 'synth_voice_frames', wuFrames, LDone, LTotalFrames);
  Result := TAudioClip.Create(ASampleRate, 2, LSamples);
end;

function RenderTones(const ATones: TTones; const ASampleRate: Integer;
  const AMinimumSeconds: Double; const AProgress: TWorkProgressCallback): TAudioClip;
var
  LPrepared: TPreparedTones;
  LTone: TTone;
  LIndex: Integer;
  LEnd: Double;
begin
  ValidateAudioFormat(ASampleRate, 2);
  RequireFinite(AMinimumSeconds, 'Minimum duration');
  if (AMinimumSeconds < 0) or
    (AMinimumSeconds > MaximumClipSamples / (2 * ASampleRate)) then
  begin
    raise EAudio.Create('Render duration outside sample budget');
  end;
  if Length(ATones) > MaximumToneEvents then
  begin
    raise EAudio.Create('Too many tone events');
  end;
  SetLength(LPrepared, Length(ATones));
  for LIndex := 0 to High(ATones) do
  begin
    LTone := ATones[LIndex];
    ValidateTone(LTone, ASampleRate);
    RequireFinite(LTone.StartSeconds, 'Tone start');
    RequireFinite(LTone.GateSeconds, 'Tone gate');
    if (LTone.StartSeconds < 0) or (LTone.GateSeconds < 0) then
    begin
      raise EAudio.Create('Tone time must be nonnegative');
    end;
    if LTone.Voice.GateEnvelope <> nil then
    begin
      LEnd := LTone.StartSeconds + LTone.GateSeconds +
        SynthReleaseFrames(LTone.Voice, ASampleRate) / ASampleRate;
    end
    else
    begin
      LEnd := LTone.StartSeconds + LTone.GateSeconds + LTone.Voice.Envelope.ReleaseSeconds;
    end;
    if LEnd > (MaximumClipSamples div 2 - 1) / ASampleRate then
    begin
      raise EAudio.Create('Tone exceeds output sample budget');
    end;
    LPrepared[LIndex].Tone := LTone;
    LPrepared[LIndex].StartFrame := SampleFramesFromSeconds(LTone.StartSeconds, ASampleRate, frFloor);
    LPrepared[LIndex].GateFrames := SampleFramesFromSeconds(LTone.GateSeconds, ASampleRate);
    if LTone.Voice.GateEnvelope <> nil then
    begin
      LPrepared[LIndex].FrameCount := LPrepared[LIndex].GateFrames +
        SynthReleaseFrames(LTone.Voice, ASampleRate);
    end
    else
    begin
      LPrepared[LIndex].FrameCount :=
        SampleFramesFromSeconds(LTone.GateSeconds + LTone.Voice.Envelope.ReleaseSeconds, ASampleRate);
    end;
  end;
  Result := RenderPrepared(LPrepared, ASampleRate, SampleFramesFromSeconds(AMinimumSeconds, ASampleRate), AProgress);
end;

function RenderFrameTones(const ATones: TFrameTones; const ASampleRate: Integer;
  const AMinimumFrames: Int64; const AProgress: TWorkProgressCallback): TAudioClip;
var
  LPrepared: TPreparedTones;
  LIndex: Integer;
  LReleaseFrames: Int64;
  LTone: TTone;
begin
  ValidateAudioFormat(ASampleRate, 2);
  if (AMinimumFrames < 0) or (AMinimumFrames > MaximumClipSamples div 2) then
  begin
    raise EAudio.Create('Render duration outside sample budget');
  end;
  if Length(ATones) > MaximumToneEvents then
  begin
    raise EAudio.Create('Too many tone events');
  end;
  SetLength(LPrepared, Length(ATones));
  for LIndex := 0 to High(ATones) do
  begin
    RequireExactTimingCounter(ATones[LIndex].StartFrame, 'Voice start');
    RequireExactTimingCounter(ATones[LIndex].GateFrames, 'Voice gate');
    LTone := Default(TTone);
    LTone.FrequencyHz := ATones[LIndex].FrequencyHz;
    LTone.Velocity := ATones[LIndex].Velocity;
    LTone.Voice := ATones[LIndex].Voice;
    LTone.Seed := ATones[LIndex].Seed;
    ValidateTone(LTone, ASampleRate);
    if (ATones[LIndex].StartFrame < 0) or (ATones[LIndex].GateFrames < 0) or
      (ATones[LIndex].StartFrame > MaximumClipSamples div 2) or
      (ATones[LIndex].GateFrames > MaximumClipSamples div 2) then
    begin
      raise EAudio.Create('Tone exceeds output sample budget');
    end;
    LReleaseFrames := SynthReleaseFrames(LTone.Voice, ASampleRate);
    if ATones[LIndex].StartFrame + ATones[LIndex].GateFrames + LReleaseFrames >
      MaximumClipSamples div 2 then
    begin
      raise EAudio.Create('Tone exceeds output sample budget');
    end;
    LTone.GateSeconds := ATones[LIndex].GateFrames / ASampleRate;
    LPrepared[LIndex].Tone := LTone;
    LPrepared[LIndex].StartFrame := ATones[LIndex].StartFrame;
    LPrepared[LIndex].GateFrames := ATones[LIndex].GateFrames;
    LPrepared[LIndex].FrameCount := ATones[LIndex].GateFrames + LReleaseFrames;
  end;
  Result := RenderPrepared(LPrepared, ASampleRate, AMinimumFrames, AProgress);
end;

end.
