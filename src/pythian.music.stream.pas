(*
Copyright (c) 2026 mr-highball
SPDX-License-Identifier: LicenseRef-Pythian-NC-1.0
Pythian - noncommercial research and use with attribution.
Commercial use requires written permission. See LICENSE and NOTICE.md.
*)
unit pythian.music.stream;

{$mode delphi}
{$H+}

interface

uses pythian.audio, pythian.chord, pythian.instrument, pythian.bus,
  pythian.schedule, pythian.progress, pythian.music.controls, pythian.music.articulation;

const
  InstrumentMusicStreamVersion = 3;
  InstrumentStreamBlockFrames = 2048;

type
  TInstrumentStreamState = (issReady, issPaused, issCompleted, issStopped, issFailed);
  TInstrumentStreamBinding = record
    Instrument: TInstrument;
    Bus: Integer;
    MaximumTones: Integer;
    { Zero sustains until attack/rest/end. Positive frames make independent
      one-shots: later attacks/rests do not cut their natural gate/release. }
    GateFrames: Int64;
    { Optional one-shot choke group (e.g. closed hi-hat choking open hi-hat):
      when > 0 on a one-shot binding, attacks with velocity <= ChokeTriggerMaxVelocity
      schedule a deferred release on active voices in Group=LVoice. Attacks with
      velocity >= ChokeExcludeMinVelocity (e.g. crash cymbals) use Group=LVoice+64
      so closed hats choke open hats without ever cutting off a ringing crash. }
    ChokeTriggerMaxVelocity: Integer;
    ChokeExcludeMinVelocity: Integer;
  end;
  TInstrumentStreamBindings = array of TInstrumentStreamBinding;
  { Optional per-part micro-timing & guitar chord strum spread for AdmitFrame.
    DelayFrames shifts attack start forward within the current interval;
    StrumStepFrames staggers multi-tone chord attacks (>0 downstroke, <0 upstroke). }
  TMusicMicroTiming = pythian.music.articulation.TMusicMicroTiming;
  TMusicMicroTimings = pythian.music.articulation.TMusicMicroTimings;
  TInstrumentStreamOptions = record
    MusicFrames: Int64;
    TailFrames: Int64;
    VoiceLimit: Integer;
    WorkLimit: Integer;
    Seed: Cardinal;
  end;

  { bounded stereo performance of native rest/attack/hold frames.
    Instruments/factories and the bus graph are borrowed and immutable except
    for deliberate external bus controls between calls. Graph processing is
    exclusive to this stream; no reset occurs at musical/planning boundaries.
    A hold keeps the actual playing voices, oscillator/filter/envelope/source
    state and effect history. Only one input interval and a bounded PCM pull
    are retained. No full score, note ledger or duration-sized PCM is allocated.

    Admit only at NeedsInput. Bad admission, staging failure and cancelled
    preparation preserve the last input and scheduler. A scheduler publication
    failure or any processing/observer failure during ReadSamples is terminal.
    Earlier delivered PCM remains identifiable by Position. ReadSamples never
    returns a partial failed block. Pause preserves every clock/state; Stop
    discards future output. Calls/observers must not reenter or mutate bindings. }
  TInstrumentMusicStream = class
  private
    FBindings: TInstrumentStreamBindings;
    FDepth: array of record
      Tone, Pitch, AttackDynamics: Double;
    end;
    FCapacities: TChordCapacities;
    FPrevious: TChordFrame;
    FNoteEnds: TMusicGateEnds;
    FOptions: TInstrumentStreamOptions;
    FGraph: TBusGraph;
    FSynth: TScheduledSynth;
    FState: TInstrumentStreamState;
    FBusy: Boolean;
    FEnded: Boolean;
    FAdmittedFrames: Int64;
    FRemainingFrames: Int64;
    FPosition: Int64;
    FFrameCount: Int64;
    FPeakVoices: Integer;
    procedure RequireIdle;
    procedure RequireReady;
    procedure EndMusic(const AProgress: TWorkProgressCallback);
    function GetNeedsInput: Boolean;
    function GetSampleRate: Integer;
    function GetVoices: Integer;
  public
    constructor Create(const ABindings: TInstrumentStreamBindings;
      const AGraph: TBusGraph; const AOptions: TInstrumentStreamOptions);
    destructor Destroy; override;
    { Optional role expression is copied before callbacks, consumed here and
      never retained. Velocity applies to new attacks. Held voices keep
      their original velocity and can receive fresh filter gestures.
      Shortened sustained attacks require explicit complete-span/gate timing.
      Fixed one-shots already have known default spans. Timing is copied before
      callbacks; declared logical ends must agree with subsequent input. }
    procedure AdmitFrame(const AFrame: TChordFrame; const AFrameCount: Int64;
      const AProgress: TWorkProgressCallback = nil;
      const AExpression: TMusicalExpressions = nil;
      const AGates: TMusicAttackGates = nil;
      const AMicroTimings: TMusicMicroTimings = nil);
    { At most2048 frames and the primary weighted-work bound. False/nil means
      input is needed, paused/stopped, or complete; inspect State/NeedsInput.
      The final input automatically releases held notes before TailFrames. }
    function ReadSamples(const AMaximumFrames: Integer; out ASamples: TAudioSamples;
      const AProgress: TWorkProgressCallback = nil): Boolean;
    { One performance supplies master plus detached selected bus taps. Each
      output has the same bounded frame extent. Failure publishes neither.
      Copy work also counts toward the pull budget. }
    function ReadOutputs(const AMaximumFrames: Integer; const AOutputBuses: array of Integer;
      out ASamples: TAudioSamples; out AOutputs: TBusSampleBlocks;
      const AProgress: TWorkProgressCallback = nil): Boolean;
    { Non-mutating extent/bus preflight for adapters before musical admission. }
    procedure ValidatePull(const AMaximumFrames: Integer; const AOutputBuses: array of Integer);
    { Zero-click dynamic instrument & bus handoff between admitted intervals.
      Already-sounding voices finish decaying on their cloned oscillators/bus;
      all subsequent attacks plan on AInstrument routed to ABus. }
    procedure SetBindingTarget(const AVoiceIndex: Integer;
      const AInstrument: TInstrument; const ABus: Integer);
    { Future attacks only. All depths default to one. At zero the attack
      uses velocity 80, while tone and pitch retain their patch motion. }
    procedure SetMotionDepth(const AVoiceIndex: Integer; const ATone, APitch: Double;
      const AAttackDynamics: Double = 1.0);
    procedure Pause;
    procedure Resume;
    procedure Stop;
    property State: TInstrumentStreamState read FState;
    property NeedsInput: Boolean read GetNeedsInput;
    property Position: Int64 read FPosition;
    property AdmittedFrames: Int64 read FAdmittedFrames;
    property FrameCount: Int64 read FFrameCount;
    property SampleRate: Integer read GetSampleRate;
    property Voices: Integer read GetVoices;
    property PeakVoices: Integer read FPeakVoices;
  end;

function DefaultInstrumentStreamOptions(const AMusicFrames: Int64): TInstrumentStreamOptions;

implementation

uses Math, SysUtils, pythian.synth, pythian.time, pythian.automation;

function DefaultInstrumentStreamOptions(const AMusicFrames: Int64): TInstrumentStreamOptions;
begin
  Result := Default(TInstrumentStreamOptions);
  Result.MusicFrames := AMusicFrames;
  Result.VoiceLimit := 128;
  Result.WorkLimit := 1000000;
  Result.Seed := 731;
end;

constructor TInstrumentMusicStream.Create(const ABindings: TInstrumentStreamBindings;
  const AGraph: TBusGraph; const AOptions: TInstrumentStreamOptions);
var
  LIndex: Integer;
  LMaximumFrames: Int64;
begin
  inherited Create;
  if (AGraph = nil) or (Length(ABindings) < 1) or
    (Length(ABindings) > MaximumChordVoices) then
  begin
    raise EAudio.Create('Instrument stream requires a bus graph and ordered instruments');
  end;
  LMaximumFrames := Int64(AGraph.SampleRate) * 86400;
  RequireExactTimingCounter(AOptions.MusicFrames, 'Instrument music length');
  RequireExactTimingCounter(AOptions.TailFrames, 'Instrument tail length');
  if (AOptions.MusicFrames < 1) or (AOptions.MusicFrames > LMaximumFrames) or
    (AOptions.TailFrames < 0) or (AOptions.TailFrames > LMaximumFrames) then
  begin
    raise EAudio.Create('Instrument music and tail lengths each have a one-day bound');
  end;
  FGraph := AGraph;
  FOptions := AOptions;
  FFrameCount := AOptions.MusicFrames + AOptions.TailFrames;
  FBindings := Copy(ABindings);
  SetLength(FDepth, Length(FBindings));
  SetLength(FCapacities, Length(FBindings));
  SetLength(FPrevious, Length(FBindings));
  for LIndex := 0 to High(FBindings) do
  begin
    if (FBindings[LIndex].Instrument = nil) or
      (FBindings[LIndex].Bus < 0) or (FBindings[LIndex].Bus >= AGraph.BusCount) or
      (FBindings[LIndex].GateFrames < 0) or
      (FBindings[LIndex].GateFrames > LMaximumFrames) then
    begin
      raise EAudio.Create('Instrument stream binding is invalid');
    end;
    FCapacities[LIndex] := FBindings[LIndex].MaximumTones;
    FDepth[LIndex].Tone := 1;
    FDepth[LIndex].Pitch := 1;
    FDepth[LIndex].AttackDynamics := 1;
  end;
  ValidateChordTransition(FPrevious, FPrevious, FCapacities);
  FSynth := TScheduledSynth.Create(AGraph, AOptions.VoiceLimit, AOptions.WorkLimit);
end;

destructor TInstrumentMusicStream.Destroy;
begin
  FSynth.Free;
  inherited Destroy;
end;

procedure TInstrumentMusicStream.RequireIdle;
begin
  if FBusy then
  begin
    raise EAudio.Create('Instrument stream calls cannot reenter');
  end;
end;

procedure TInstrumentMusicStream.RequireReady;
begin
  RequireIdle;
  if FState <> issReady then
  begin
    raise EAudio.Create('Instrument stream is paused or terminal');
  end;
end;

function TInstrumentMusicStream.GetNeedsInput: Boolean;
begin
  Result := (FState = issReady) and not FEnded and (FRemainingFrames = 0) and
    (FAdmittedFrames < FOptions.MusicFrames);
end;

function TInstrumentMusicStream.GetSampleRate: Integer;
begin
  Result := FGraph.SampleRate;
end;

function TInstrumentMusicStream.GetVoices: Integer;
begin
  Result := 0;
  if FSynth <> nil then Result := FSynth.ScheduledCount;
end;

function PitchPoints(const ACurve: TMusicPitchCurve; const ASpan: Int64;
  const AOpen: Boolean; const ADepth: Double): TAutomationPoints;
var
  LPoints: TAutomationPoints;
  I, N: Integer;
  LCenter: Int64;

  procedure Add(const AFrame: Int64; const ACents: Double);
  begin
    if (N > 0) and (LPoints[N - 1].Frame >= AFrame) then Exit;
    LPoints[N].Frame := AFrame;
    LPoints[N].Value := ACents * ADepth;
    LPoints[N].Transition := atLinear;
    Inc(N);
  end;

begin
  { A center can fall between samples. Keep both neighboring frame
    values so the linear pieces meet at the same samples as the
    continuous physical gesture, even for short notes. }
  SetLength(LPoints, 2 * Length(ACurve) + 1);
  N := 0;
  for I := 0 to High(ACurve) do
  begin
    LCenter := ASpan * (2 * I + 1) div (2 * Length(ACurve));
    Add(LCenter, 100.0 * MusicPitchOffset(ACurve, LCenter / ASpan));
    if LCenter + 1 < ASpan then
      Add(LCenter + 1, 100.0 * MusicPitchOffset(ACurve, (LCenter + 1) / ASpan));
  end;
  { An open attack carries observations for this interval only. End
    its gesture at center without shortening the gate or guessing
    when a subsequent hold will release. }
  if AOpen then Add(ASpan, 0);
  SetLength(LPoints, N);
  Result := LPoints;
end;

function ToneMotionPoints(const ACurve: TMusicToneCurve; const ASpan: Int64;
  const AOpen, AHeld: Boolean; const ADepth: Double): TAutomationPoints;
var
  LPoints: TAutomationPoints;
  LCenter: Double;
  LCount, N, I: Integer;

  procedure Add(const AFrame: Int64; const AOffset: Double);
  begin
    if (N > 0) and (AFrame <= LPoints[N - 1].Frame) then Exit;
    LPoints[N].Frame := AFrame;
    LPoints[N].Value := AOffset * ADepth;
    LPoints[N].Transition := atLinear;
    Inc(N);
  end;

begin
  Result := nil;
  if ASpan < 6 then Exit;
  { A harmonic center is not a filter cutoff. Transfer only the relative
    change within the segment. A single reading gives no direction. }
  LCenter := 0;
  LCount := 0;
  for I := 0 to High(ACurve) do
    if ACurve[I] > 0 then
    begin
      LCenter := LCenter + ACurve[I];
      Inc(LCount);
    end;
  if LCount < 2 then Exit;
  LCenter := LCenter / LCount;
  SetLength(LPoints, 2 * Length(ACurve) + 2);
  N := 0;
  { A held voice must meet its current cutoff before moving again. }
  if AHeld then Add(0, 0);
  for I := 0 to High(ACurve) do
    if ACurve[I] > 0 then
      Add(ASpan * (2 * I + 1) div (2 * Length(ACurve)), (ACurve[I] - LCenter) / LCenter)
    else
    begin
      { Stay at the patch cutoff over the entire missing third. }
      Add(ASpan * I div Length(ACurve), 0);
      Add(ASpan * (I + 1) div Length(ACurve), 0);
    end;
  if AOpen then Add(ASpan, 0);
  SetLength(LPoints, N);
  Result := LPoints;
end;

procedure TInstrumentMusicStream.AdmitFrame(const AFrame: TChordFrame;
  const AFrameCount: Int64; const AProgress: TWorkProgressCallback;
  const AExpression: TMusicalExpressions; const AGates: TMusicAttackGates;
  const AMicroTimings: TMusicMicroTimings);
var
  LPrepared: TScheduledTones;
  LMotion: array of TAutomationCurve;
  LStarts, LHolds: TScheduledFilterMotions;
  LToneOffsets: TAutomationPoints;
  LHasTone, LHasPitch: Boolean;
  LOffsets: TAutomationPoints;
  LOpen: Boolean;
  LSpan: Int64;
  LPart: TFrameTones;
  LFrame: TChordFrame;
  LDeferredReleases: TScheduledGroupReleases;
  LReleaseDelay: Int64;
  LVoice: Integer;
  LTone: Integer;
  LToneCount: Integer;
  LLayer: Integer;
  LCount: Integer;
  LGate: Int64;
  LToneGate: Int64;
  LStartFrame: Int64;
  LMaxOffset: Int64;
  LToneOffset: Int64;
  LBaseDelay: Int64;
  LStrumStep: Int64;
  LId: Int64;
  LSeed: Cardinal;
  LVelocity: Integer;
  LFirstVelocity: Integer;
  LVoiceGroup: Integer;
  LExpression: TMusicalExpressions;
  LGates: TMusicAttackGates;
  LMicro: TMusicMicroTimings;
  LNoteEnds: TMusicGateEnds;
  LPercent: Integer;
  LResult: TScheduleResult;
begin
  RequireReady;
  if not NeedsInput then
  begin
    raise EAudio.Create('Drain the current instrument interval before admitting another');
  end;
  RequireExactTimingCounter(AFrameCount, 'Instrument interval length');
  if (AFrameCount < 1) or (AFrameCount > FOptions.MusicFrames - FAdmittedFrames) then
  begin
    raise EAudio.Create('Instrument interval exceeds the declared musical extent');
  end;
  if (Length(AExpression) <> 0) and (Length(AExpression) <> Length(FBindings)) then
    raise EAudio.Create('Stream expression requires one control per instrument');
  for LVoice := 0 to High(AExpression) do
  begin
    ValidateMusicalExpression(AExpression[LVoice]);
  end;
  LExpression := Copy(AExpression);
  if (Length(AGates) <> 0) and (Length(AGates) <> Length(FBindings)) then
    raise EAudio.Create('Attack gate timings require one entry per instrument');
  LGates := Copy(AGates);
  if Length(LGates) = 0 then SetLength(LGates, Length(FBindings));
  if (Length(AMicroTimings) <> 0) and (Length(AMicroTimings) <> Length(FBindings)) then
    raise EAudio.Create('Micro timings require one entry per instrument');
  LMicro := Copy(AMicroTimings);
  FBusy := True;
  LPrepared := nil;
  LMotion := nil;
  LStarts := nil;
  LHolds := nil;
  LDeferredReleases := nil;
  try
    try
      ValidateChordTransition(AFrame, FPrevious, FCapacities);
      LFrame := CopyChordFrame(AFrame);
      for LVoice := 0 to High(LFrame) do
      begin
        LPercent := 100;
        if Length(LExpression) > 0 then LPercent := LExpression[LVoice].GatePercent;
        if (LFrame[LVoice].Action = caAttack) and (LPercent <> 100) and
          (LGates[LVoice].Mode = mgUnspecified) and (FBindings[LVoice].GateFrames > 0) then
        begin
          { Infer the duration only. Keep the supplied attack controls. }
          ValidateMusicAttackGate(LGates[LVoice], caAttack, 100);
          LGates[LVoice].Mode := mgOneShot;
          LGates[LVoice].SpanFrames := FBindings[LVoice].GateFrames;
          LGates[LVoice].GateFrames := MusicalExpressionGateLength(
            FBindings[LVoice].GateFrames, LPercent);
        end;
        ValidateMusicAttackGate(LGates[LVoice], LFrame[LVoice].Action, LPercent);
        if LGates[LVoice].Mode = mgSustained then
        begin
          if (FBindings[LVoice].GateFrames <> 0) or
            (LGates[LVoice].SpanFrames > FOptions.MusicFrames - FAdmittedFrames) then
            raise EAudio.Create('Sustained attack span exceeds its binding or music extent');
        end
        else if LGates[LVoice].Mode = mgOneShot then
        begin
          if (FBindings[LVoice].GateFrames = 0) or
            (LGates[LVoice].SpanFrames > Int64(SampleRate) * 86400) then
            raise EAudio.Create('One-shot attack needs a fixed bounded binding');
        end;
      end;
      LNoteEnds := NextMusicGateEnds(LFrame, FAdmittedFrames, AFrameCount, LGates, FNoteEnds);
      for LVoice := 0 to High(LFrame) do
      begin
        ReportWork(AProgress, 'instrument_stream_prepare', wuItems, LVoice, Length(LFrame));
        if LFrame[LVoice].Action = caHold then
        begin
          { A fixed one-shot may overlap unrelated earlier hits. Only a
            sustained binding has a continuing voice for this hold. }
          if (FBindings[LVoice].GateFrames = 0) and (FDepth[LVoice].Tone > 0) and
            HasMusicTone(LGates[LVoice].ToneHz) then
          begin
            if Length(LHolds) = 0 then SetLength(LHolds, Length(LFrame));
            LHolds[LVoice] := ToneMotionPoints(LGates[LVoice].ToneHz, AFrameCount,
              True, True, FDepth[LVoice].Tone);
          end;
          Continue;
        end;
        if LFrame[LVoice].Action <> caAttack then
        begin
          if FBindings[LVoice].GateFrames = 0 then
          begin
            LCount := Length(LDeferredReleases);
            SetLength(LDeferredReleases, LCount + 1);
            LDeferredReleases[LCount].Group := LVoice;
            LDeferredReleases[LCount].ReleaseFrame := FAdmittedFrames;
          end;
          Continue;
        end;
        LGate := FBindings[LVoice].GateFrames;
        if LGates[LVoice].Mode <> mgUnspecified then LGate := LGates[LVoice].GateFrames;
        if LGate = 0 then LGate := FOptions.MusicFrames - FAdmittedFrames;
        LToneCount := Length(LFrame[LVoice].Tones);
        if AFrameCount > 32 then
          LMaxOffset := Min(AFrameCount - 16, FOptions.MusicFrames - FAdmittedFrames - 1)
        else
          LMaxOffset := Min(AFrameCount - 1, FOptions.MusicFrames - FAdmittedFrames - 1);
        if LMaxOffset < 0 then LMaxOffset := 0;
        LBaseDelay := LGates[LVoice].Timing.DelayFrames;
        LStrumStep := LGates[LVoice].Timing.StrumStepFrames;
        if Length(LMicro) > 0 then
        begin
          LBaseDelay := Max(0, LMicro[LVoice].DelayFrames);
          LStrumStep := LMicro[LVoice].StrumStepFrames;
        end;
        if FBindings[LVoice].GateFrames = 0 then
        begin
          LReleaseDelay := Min(LBaseDelay, LMaxOffset);
          if LReleaseDelay < 0 then LReleaseDelay := 0;
          LCount := Length(LDeferredReleases);
          SetLength(LDeferredReleases, LCount + 1);
          LDeferredReleases[LCount].Group := LVoice;
          LDeferredReleases[LCount].ReleaseFrame := FAdmittedFrames + LReleaseDelay;
        end
        else if (FBindings[LVoice].ChokeTriggerMaxVelocity > 0) and (LToneCount > 0) then
        begin
          LFirstVelocity := LFrame[LVoice].Tones[0].Velocity;
          if Length(LExpression) > 0 then
            LFirstVelocity := MusicalExpressionVelocity(LFirstVelocity, LExpression[LVoice].VelocityPercent);
          if LFirstVelocity <= FBindings[LVoice].ChokeTriggerMaxVelocity then
          begin
            LReleaseDelay := Min(LBaseDelay, LMaxOffset);
            if LReleaseDelay < 0 then LReleaseDelay := 0;
            LCount := Length(LDeferredReleases);
            SetLength(LDeferredReleases, LCount + 1);
            LDeferredReleases[LCount].Group := LVoice;
            LDeferredReleases[LCount].ReleaseFrame := FAdmittedFrames + LReleaseDelay;
          end;
        end;
        for LTone := 0 to LToneCount - 1 do
        begin
          { Absolute musical time/role/tone identity, independent of PCM pulls. }
          LSeed := FOptions.Seed xor Cardinal(FAdmittedFrames mod Int64(4294967296)) xor
            Cardinal(LVoice * 4099 + LTone * 131);
          LVelocity := LFrame[LVoice].Tones[LTone].Velocity;
          if Length(LExpression) > 0 then
            LVelocity := MusicalExpressionVelocity(LVelocity, LExpression[LVoice].VelocityPercent);
          if FDepth[LVoice].AttackDynamics < 1 then
            LVelocity := Trunc(MusicalAttackVelocity(LVelocity, FDepth[LVoice].AttackDynamics) + 0.5);
          LToneOffset := MusicAttackOffset(LBaseDelay, LStrumStep, LTone, LToneCount);
          if LToneOffset < 0 then LToneOffset := 0
          else if LToneOffset > LMaxOffset then LToneOffset := LMaxOffset;
          LStartFrame := FAdmittedFrames + LToneOffset;
          LToneGate := LGate;
          if (LToneOffset > 0) and (FBindings[LVoice].GateFrames = 0) then
            LToneGate := Max(Int64(1), Min(LGate, FOptions.MusicFrames - LStartFrame));
          LPart := FBindings[LVoice].Instrument.PlanNote(LFrame[LVoice].Tones[LTone].Pitch,
            LVelocity, SampleRate, LStartFrame, LToneGate, LSeed);
          LCount := Length(LPrepared);
          if Length(LPart) > MaximumScheduledVoices - LCount then
          begin
            raise EAudio.Create('Instrument frame exceeds the layered voice budget');
          end;
          LVoiceGroup := LVoice;
          if (FBindings[LVoice].GateFrames > 0) and
             (FBindings[LVoice].ChokeExcludeMinVelocity > 0) and
             (LVelocity >= FBindings[LVoice].ChokeExcludeMinVelocity) then
            LVoiceGroup := LVoice + 64;
          LOffsets := nil;
          LHasTone := (FDepth[LVoice].Tone > 0) and HasMusicTone(LGates[LVoice].ToneHz);
          LHasPitch := (FDepth[LVoice].Pitch > 0) and HasMusicPitchMotion(LGates[LVoice].PitchCents);
          if LHasTone or LHasPitch then
          begin
            LOpen := (LGates[LVoice].Mode = mgUnspecified) and (FBindings[LVoice].GateFrames = 0);
            if LOpen then LSpan := Max(Int64(1), AFrameCount - LToneOffset)
            else LSpan := LToneGate;
            if LHasPitch then
            begin
              LOffsets := PitchPoints(LGates[LVoice].PitchCents, LSpan, LOpen, FDepth[LVoice].Pitch);
              SetLength(LMotion, LCount + Length(LPart));
            end;
            if LHasTone then
            begin
              LToneOffsets := ToneMotionPoints(LGates[LVoice].ToneHz, LSpan, LOpen, False, FDepth[LVoice].Tone);
              SetLength(LStarts, LCount + Length(LPart));
            end;
          end;
          SetLength(LPrepared, LCount + Length(LPart));
          for LLayer := 0 to High(LPart) do
          begin
            LPrepared[LCount + LLayer].Tone := LPart[LLayer];
            if Length(LOffsets) > 0 then
            begin
              LMotion[LCount + LLayer] := TAutomationCurve.CreateWithOffsets(
                LPart[LLayer].Voice.Automation.PitchCents, LOffsets);
              LPrepared[LCount + LLayer].Tone.Voice.Automation.PitchCents := LMotion[LCount + LLayer];
            end;
            if LHasTone then LStarts[LCount + LLayer] := LToneOffsets;
            LPrepared[LCount + LLayer].Bus := FBindings[LVoice].Bus;
            LPrepared[LCount + LLayer].Group := LVoiceGroup;
          end;
        end;
      end;
      LResult := FSynth.TryScheduleBatchDeferred(LPrepared, LDeferredReleases, LId,
        AProgress, LStarts, LHolds);
      if LResult <> srScheduled then
      begin
        raise EAudio.Create('Instrument frame exceeds its active voice or work budget');
      end;
      FPrevious := LFrame;
      FNoteEnds := LNoteEnds;
      Inc(FAdmittedFrames, AFrameCount);
      FRemainingFrames := AFrameCount;
      FPeakVoices := Max(FPeakVoices, FSynth.ScheduledCount);
    except
      if FSynth.Failed then FState := issFailed;
      raise;
    end;
  finally
    { The scheduler owns its clones, including when a later voice
      rejected the batch. Never release a borrowed recipe curve. }
    for LLayer := 0 to High(LMotion) do LMotion[LLayer].Free;
    FBusy := False;
  end;
end;

procedure TInstrumentMusicStream.EndMusic(const AProgress: TWorkProgressCallback);
var
  LRelease: array of Integer;
  LVoice: Integer;
  LCount: Integer;
  LId: Int64;
begin
  LRelease := nil;
  for LVoice := 0 to High(FBindings) do
  begin
    if FBindings[LVoice].GateFrames = 0 then
    begin
      LCount := Length(LRelease);
      SetLength(LRelease, LCount + 1);
      LRelease[LCount] := LVoice;
    end;
  end;
  FSynth.TryScheduleBatch([], LRelease, LId, AProgress);
  FEnded := True;
end;

function TInstrumentMusicStream.ReadSamples(const AMaximumFrames: Integer;
  out ASamples: TAudioSamples; const AProgress: TWorkProgressCallback): Boolean;
var
  LOutputs: TBusSampleBlocks;
begin
  Result := ReadOutputs(AMaximumFrames, [], ASamples, LOutputs, AProgress);
end;

procedure TInstrumentMusicStream.ValidatePull(const AMaximumFrames: Integer;
  const AOutputBuses: array of Integer);
var
  I: Integer;
begin
  RequireIdle;
  if (AMaximumFrames < 1) or (AMaximumFrames > 65536) then
    raise EAudio.Create('Instrument pull must request1..65536 frames');
  if Length(AOutputBuses) > MaximumBuses then
    raise EAudio.Create('Instrument output taps exceed the bus bound');
  for I := 0 to High(AOutputBuses) do
    if (AOutputBuses[I] < 0) or (AOutputBuses[I] >= FGraph.BusCount) then
      raise EAudio.Create('Instrument output tap is outside the graph');
end;

function TInstrumentMusicStream.ReadOutputs(const AMaximumFrames: Integer;
  const AOutputBuses: array of Integer; out ASamples: TAudioSamples;
  out AOutputs: TBusSampleBlocks; const AProgress: TWorkProgressCallback): Boolean;
var
  LCount: Integer;
  LIndex: Integer;
  LLimit: Integer;
  LLeft: Double;
  LRight: Double;
  LSamples: TAudioSamples;
  LOutputs: TBusSampleBlocks;
  LTap: Integer;
  LFrame: TStereoFrame;
begin
  RequireIdle;
  ASamples := nil;
  AOutputs := nil;
  Result := False;
  ValidatePull(AMaximumFrames, AOutputBuses);
  if FState = issFailed then
  begin
    raise EAudio.Create('Instrument stream processing previously failed');
  end;
  if FState <> issReady then Exit;
  if NeedsInput then Exit;
  FBusy := True;
  try
    try
      if not FEnded and (FRemainingFrames = 0) then EndMusic(AProgress);
      LLimit := MaximumRenderVisits div Max(Int64(1),
        Int64(FSynth.ReservedWork) + FGraph.FrameCost + 2 * Length(AOutputBuses));
      if LLimit < 1 then
        raise EAudio.Create('Instrument and effect work exceeds the per-pull budget');
      LCount := Min(AMaximumFrames, Min(InstrumentStreamBlockFrames, LLimit));
      LCount := Min(Int64(LCount), FFrameCount - FPosition);
      if not FEnded then LCount := Min(Int64(LCount), FRemainingFrames);
      SetLength(LSamples, LCount * 2);
      SetLength(LOutputs, Length(AOutputBuses));
      for LTap := 0 to High(LOutputs) do SetLength(LOutputs[LTap], LCount * 2);
      ReportWork(AProgress, 'instrument_stream_render', wuFrames, FPosition, FFrameCount);
      for LIndex := 0 to LCount - 1 do
      begin
        FSynth.Process(LLeft, LRight);
        LSamples[LIndex * 2] := LLeft;
        LSamples[LIndex * 2 + 1] := LRight;
        for LTap := 0 to High(LOutputs) do
        begin
          LFrame := FGraph.LastOutput(AOutputBuses[LTap]);
          LOutputs[LTap][LIndex * 2] := LFrame.Left;
          LOutputs[LTap][LIndex * 2 + 1] := LFrame.Right;
        end;
        if Assigned(AProgress) and (((LIndex + 1) and 255) = 0) then
        begin
          ReportWork(AProgress, 'instrument_stream_render', wuFrames,
            FPosition + LIndex + 1, FFrameCount);
        end;
      end;
      ReportWork(AProgress, 'instrument_stream_ready', wuFrames,
        FPosition + LCount, FFrameCount);
      Inc(FPosition, LCount);
      if not FEnded then Dec(FRemainingFrames, LCount);
      if FPosition = FFrameCount then FState := issCompleted;
      ASamples := LSamples;
      AOutputs := LOutputs;
      Result := LCount > 0;
    except
      FState := issFailed;
      raise;
    end;
  finally
    FBusy := False;
  end;
end;

procedure TInstrumentMusicStream.SetBindingTarget(const AVoiceIndex: Integer;
  const AInstrument: TInstrument; const ABus: Integer);
begin
  RequireIdle;
  RequireReady;
  if (AVoiceIndex < 0) or (AVoiceIndex >= Length(FBindings)) then
    raise EAudio.Create('Stream binding voice index out of range');
  if (AInstrument = nil) or (ABus < 0) or (ABus >= FGraph.BusCount) then
    raise EAudio.Create('Dynamic instrument stream binding target is invalid');
  FBindings[AVoiceIndex].Instrument := AInstrument;
  FBindings[AVoiceIndex].Bus := ABus;
end;

procedure TInstrumentMusicStream.SetMotionDepth(const AVoiceIndex: Integer;
  const ATone, APitch, AAttackDynamics: Double);
begin
  RequireIdle;
  RequireReady;
  RequireFinite(ATone, 'Tone motion');
  RequireFinite(APitch, 'Pitch motion');
  RequireFinite(AAttackDynamics, 'Attack dynamics');
  if (AVoiceIndex < 0) or (AVoiceIndex > High(FDepth)) or
    (ATone < 0) or (ATone > 1) or (APitch < 0) or (APitch > 1) or
    (AAttackDynamics < 0) or (AAttackDynamics > 1) then
    raise EAudio.Create('Motion depth requires a bound voice and values in 0..1');
  FDepth[AVoiceIndex].Tone := ATone;
  FDepth[AVoiceIndex].Pitch := APitch;
  FDepth[AVoiceIndex].AttackDynamics := AAttackDynamics;
end;

procedure TInstrumentMusicStream.Pause;
begin
  RequireIdle;
  if FState = issReady then FState := issPaused;
end;

procedure TInstrumentMusicStream.Resume;
begin
  RequireIdle;
  if FState = issPaused then FState := issReady;
end;

procedure TInstrumentMusicStream.Stop;
begin
  RequireIdle;
  if FState in [issReady, issPaused] then
  begin
    FBusy := True;
    try
      FState := issStopped;
      FreeAndNil(FSynth);
    finally
      FBusy := False;
    end;
  end;
end;

end.
