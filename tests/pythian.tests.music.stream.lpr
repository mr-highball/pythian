(*
Copyright (c) 2026 mr-highball
SPDX-License-Identifier: LicenseRef-Pythian-NC-1.0
Pythian - noncommercial research and use with attribution.
Commercial use requires written permission. See LICENSE and NOTICE.md.
*)
program InstrumentMusicStreamConformance;

{$mode delphi}
{$H+}

uses SysUtils, Math, pythian.audio, pythian.source, pythian.synth,
  pythian.automation, pythian.oscillator,
  pythian.instrument, pythian.bus, pythian.echo, pythian.chord,
  pythian.music.stream, pythian.progress, pythian.music.controls,
  pythian.music.articulation;

type
  TProbeFactory = class;
  TProbeSource = class(TAudioSource)
    Factory: TProbeFactory;
    Frames: Integer;
    constructor Create(const AFactory: TProbeFactory);
    destructor Destroy; override;
    procedure Reset; override;
    procedure NoteOff; override;
    function ReadFrame(const AFrequencyHz: Double; out ALeft, ARight: Double): Boolean; override;
  end;
  TProbeFactory = class(TAudioSourceFactory)
    Created: Integer;
    Destroyed: Integer;
    Frequencies: array[0..511] of Double;
    OffCount: Integer;
    OffFrame: Integer;
    Reads: Integer;
    Fail: Boolean;
    Cost: Integer;
    function CreateSource(const ASampleRate: Integer; const ASeed: Cardinal): TAudioSource; override;
    function FrameCost(const ASampleRate: Integer): Integer; override;
    function Channels: Integer; override;
  end;
  TObserver = class
    Stream: TInstrumentMusicStream;
    AbortStage: String;
    Reenter: Boolean;
    Rejected: Integer;
    Expression: TMusicalExpressions;
    Gates: TMusicAttackGates;
    procedure Receive(const AProgress: TWorkProgress);
  end;

var
  GChecks: Integer;

procedure Check(const AValue: Boolean; const AMessage: String);
begin
  Inc(GChecks);
  if not AValue then raise Exception.Create(AMessage);
end;

constructor TProbeSource.Create(const AFactory: TProbeFactory);
begin
  inherited Create;
  Factory := AFactory;
  Inc(Factory.Created);
end;

destructor TProbeSource.Destroy;
begin
  Inc(Factory.Destroyed);
  inherited Destroy;
end;

procedure TProbeSource.Reset;
begin
  Frames := 0;
end;

procedure TProbeSource.NoteOff;
begin
  Inc(Factory.OffCount);
  Factory.OffFrame := Frames;
end;

function TProbeSource.ReadFrame(const AFrequencyHz: Double;
  out ALeft, ARight: Double): Boolean;
begin
  if Frames <= High(Factory.Frequencies) then Factory.Frequencies[Frames] := AFrequencyHz;
  Inc(Frames);
  Inc(Factory.Reads);
  ALeft := Sin(Frames * 0.17) * 0.1;
  ARight := ALeft * 0.5;
  Result := True;
end;

function TProbeFactory.CreateSource(const ASampleRate: Integer;
  const ASeed: Cardinal): TAudioSource;
begin
  Result := nil;
  if not Fail then Result := TProbeSource.Create(Self);
end;

function TProbeFactory.FrameCost(const ASampleRate: Integer): Integer;
begin
  Result := Max(1, Cost);
end;

function TProbeFactory.Channels: Integer;
begin
  Result := 2;
end;

procedure TObserver.Receive(const AProgress: TWorkProgress);
begin
  if (AProgress.Stage = 'instrument_stream_prepare') and (Length(Expression) > 0) then
    Expression[0].VelocityPercent := 200;
  if (AProgress.Stage = 'instrument_stream_prepare') and (Length(Gates) > 0) then
  begin
    Gates[0].SpanFrames := 1;
    Gates[0].GateFrames := 1;
  end;
  if Reenter then
  begin
    try
      Stream.Stop;
      raise Exception.Create('Reentrant Stop accepted');
    except
      on EAudio do Inc(Rejected);
    end;
  end;
  if AProgress.Stage = AbortStage then raise EAudio.Create('Caller cancelled');
end;

function Graph(const ARate: Integer; const AEcho: Boolean = False): TBusGraph;
var
  LSettings: array[0..0] of TBusSettings;
  LEcho: TEchoSettings;
begin
  LSettings[0] := DefaultBusSettings;
  Result := TBusGraph.Create(ARate, LSettings);
  if AEcho then
  begin
    LEcho := DefaultEchoSettings(ARate);
    LEcho.DelayFrames := 47;
    LEcho.Feedback := 0.65;
    LEcho.WetGain := 0.3;
    Result.AddEffect(0, TEchoEffect.Create(ARate, LEcho));
  end;
end;

function Instrument(const AFactory: TAudioSourceFactory = nil;
  const APitch: TAutomationCurve = nil; const ACutoff: TAutomationCurve = nil): TInstrument;
var
  LZone: TInstrumentZone;
begin
  LZone := Default(TInstrumentZone);
  LZone.MaximumKey := 127;
  LZone.MinimumVelocity := 1;
  LZone.MaximumVelocity := 127;
  LZone.Voice := DefaultSynthVoice;
  LZone.Voice.SourceFactory := AFactory;
  LZone.Voice.Automation.PitchCents := APitch;
  LZone.Voice.Automation.CutoffHz := ACutoff;
  LZone.Voice.Envelope.AttackSeconds := 0.002;
  LZone.Voice.Envelope.DecaySeconds := 0.003;
  LZone.Voice.Envelope.SustainLevel := 0.6;
  LZone.Voice.Envelope.ReleaseSeconds := 0.005;
  Result := TInstrument.Create([LZone]);
end;

function Binding(const AInstrument: TInstrument; const AGate: Int64 = 0): TInstrumentStreamBinding;
begin
  Result := Default(TInstrumentStreamBinding);
  Result.Instrument := AInstrument;
  Result.MaximumTones := 1;
  Result.GateFrames := AGate;
end;

function Frame(const AAction: TChordAction): TChordFrame;
begin
  Result := nil;
  SetLength(Result, 1);
  Result[0].Action := AAction;
  if AAction <> caRest then
  begin
    SetLength(Result[0].Tones, 1);
    Result[0].Tones[0].Pitch := 60;
    Result[0].Tones[0].Velocity := 90;
  end;
end;

function Render(const ASplit: Boolean; const APull: Integer;
  const AAttackPercent: Integer = 100; const AHoldPercent: Integer = 100;
  const AChangeInput: Boolean = False; const AKnownGatePercent: Integer = 0;
  const ACutoff: TAutomationCurve = nil; const AControls: TMusicAttackGates = nil;
  const ADynamics: Double = 1): TAudioSamples;
var
  LInstrument: TInstrument;
  LGraph: TBusGraph;
  LStream: TInstrumentMusicStream;
  LOptions: TInstrumentStreamOptions;
  LSamples: TAudioSamples;
  LFrame: TChordFrame;
  LAt, I: Integer;
  LExpression: TMusicalExpressions;
  LObserver: TObserver;
  LProgress: TWorkProgressCallback;
  LGates: TMusicAttackGates;
begin
  Result := nil;
  LInstrument := Instrument(nil, nil, ACutoff);
  LGates := Copy(AControls);
  LGraph := Graph(8000, True);
  LOptions := DefaultInstrumentStreamOptions(1600);
  LOptions.TailFrames := 400;
  LStream := TInstrumentMusicStream.Create([Binding(LInstrument)], LGraph, LOptions);
  SetLength(LExpression, 1);
  LExpression[0] := DefaultMusicalExpression;
  LObserver := nil;
  LProgress := nil;
  if AChangeInput then
  begin
    LObserver := TObserver.Create;
    LObserver.Expression := LExpression;
    LProgress := LObserver.Receive;
  end;
  try
    LStream.SetMotionDepth(0, 1, 1, ADynamics);
    SetLength(Result, 4000);
    LAt := 0;
    while LStream.State = issReady do
    begin
      if LStream.NeedsInput then
      begin
        if LStream.AdmittedFrames = 0 then
        begin
          LFrame := Frame(caAttack);
          LExpression[0].VelocityPercent := AAttackPercent;
          if AKnownGatePercent > 0 then
          begin
            LExpression[0].GatePercent := AKnownGatePercent;
            SetLength(LGates, 1);
            LGates[0] := MakeMusicAttackGate(1600, AKnownGatePercent);
          end;
          if ASplit then LStream.AdmitFrame(LFrame, 320, LProgress, LExpression, LGates)
          else LStream.AdmitFrame(LFrame, 1600, LProgress, LExpression, LGates);
          { Caller-owned nested arrays must not become retained stream state. }
          LFrame[0].Tones[0].Pitch := 72;
        end
        else
        begin
          LExpression[0].VelocityPercent := AHoldPercent;
          LStream.AdmitFrame(Frame(caHold), 640, LProgress, LExpression);
        end;
      end;
      if LStream.ReadSamples(APull, LSamples) then
      begin
        Check(Length(LSamples) <= InstrumentStreamBlockFrames * 2, 'Bounded PCM block');
        for I := 0 to High(LSamples) do
        begin
          Result[LAt] := LSamples[I];
          Inc(LAt);
        end;
      end;
    end;
    Check((LStream.State = issCompleted) and (LAt = Length(Result)) and
      (LStream.Position = 2000), 'Exact music plus release/effect tail extent');
  finally
    LObserver.Free;
    LStream.Free;
    LGraph.Free;
    LInstrument.Free;
  end;
end;

procedure CheckPitchedProjection;
var
  Gate, Saved: TMusicAttackGate;
  Percent: Integer;
  Failed: Boolean;
begin
  Gate := MakeMusicAttackGate(400, 75, mgOneShot);
  Gate.Timing.DelayFrames := 17;
  Gate.Timing.StrumStepFrames := -3;
  Gate.JoinPrevious := True;
  Gate.ToneHz[0] := 880;
  Gate.PitchCents[0] := 15;
  Gate.PitchCents[2] := -15;
  Saved := Gate;
  Percent := 75;
  ProjectPitchedSynthAttack(Gate, Percent);
  ValidateMusicAttackGate(Gate, caAttack, Percent);
  Check((Percent = 100) and (Gate.Mode = mgUnspecified) and
    (Gate.GateFrames = 0) and (Gate.SpanFrames = 0) and Gate.JoinPrevious and
    (Gate.Timing.DelayFrames = 17) and (Gate.Timing.StrumStepFrames = -3) and
    (Gate.ToneHz[0] = 880) and (Gate.PitchCents[2] = -15),
    'Projected production attack must keep all the performed gestures');
  Check((Saved.Mode = mgOneShot) and (Saved.GateFrames = 300), 'Original player gate changed');
  Gate := MakeMusicAttackGate(400, 75, mgSustained);
  Percent := 75;
  ProjectPitchedSynthAttack(Gate, Percent);
  Check((Percent = 75) and (Gate.Mode = mgSustained) and (Gate.GateFrames = 300),
    'Do not lose a sustained length edit');
  Gate := Saved;
  Inc(Gate.GateFrames);
  Failed := False;
  try
    ProjectPitchedSynthAttack(Gate, Percent);
  except
    on EAudio do Failed := True;
  end;
  Check(Failed and (Percent = 75) and (Gate.Mode = mgOneShot), 'Do not conceal a broken physical release');
end;

procedure CheckAttackDynamics;
var
  LFlat, LHot, LNeutral, LHalf, LMedium, LTie, LUp: TAudioSamples;
  I: Integer;
  Rejected: Boolean;
begin
  { Fixture velocity 90. Expression 44, 67 and 89% yield 40, 60 and
    80. Changing the expression of a hold cannot rescale the attack. }
  LFlat := Render(True, 17, 44, 200, False, 0, nil, nil, 0);
  LHot := Render(False, 2048, 200, 100, False, 0, nil, nil, 0);
  LNeutral := Render(False, 173, 89);
  LHalf := Render(True, 1, 44, 1, False, 0, nil, nil, 0.5);
  LMedium := Render(False, 2048, 67);
  { 46% of the fixture velocity gives 41. Half depth gives 60.5. }
  LTie := Render(False, 17, 46, 100, False, 0, nil, nil, 0.5);
  LUp := Render(False, 17, 68);
  for I := 0 to High(LFlat) do
  begin
    Check((LFlat[I] = LNeutral[I]) and (LHot[I] = LFlat[I]),
      'Zero depth must play velocity 80 for both soft and saturated attacks');
    Check(LHalf[I] = LMedium[I], 'Interpolate velocity after expression, before instrument response');
    Check(LTie[I] = LUp[I], 'Velocity ties round up on every target');
  end;
  Rejected := False;
  try
    Render(False, 1, 100, 100, False, 0, nil, nil, -0.1);
  except
    on EAudio do Rejected := True;
  end;
  Check(Rejected, 'Out-of-range dynamics accepted');
end;

procedure Continuity;
var
  LWhole, LSplit, LPulls: TAudioSamples;
  I: Integer;
  LEnergy: Double;
begin
  LWhole := Render(False, 2048);
  LSplit := Render(True, 173);
  LPulls := Render(True, 1);
  LEnergy := 0;
  for I := 0 to High(LWhole) do
  begin
    Check((LWhole[I] = LSplit[I]) and (LWhole[I] = LPulls[I]),
      'Holds, oscillators, envelopes and echo survive planning/pull boundaries exactly');
    if I >= 3280 then LEnergy := LEnergy + Abs(LWhole[I]);
  end;
  Check(LEnergy > 0.0001, 'Real echo history sounds after note release');
  LWhole := Render(False, 2048, 50);
  LSplit := Render(True, 173, 50, 150);
  LEnergy := 0;
  for I := 0 to High(LWhole) do
  begin
    Check(LWhole[I] = LSplit[I], 'New section expression never restarts or rescales an existing held note');
    LEnergy := LEnergy + Abs(LWhole[I] - LPulls[I]);
  end;
  Check(LEnergy > 0.1, 'Attack expression changes actual primary instrument PCM');
  LSplit := Render(False, 173, 50, 100, True);
  for I := 0 to High(LWhole) do
    Check(LWhole[I] = LSplit[I], 'Callbacks cannot change staged attack expression through caller aliases');
end;

procedure OneShots;
var
  LFactory: TProbeFactory;
  LInstrument: TInstrument;
  LGraph: TBusGraph;
  LStream: TInstrumentMusicStream;
  LSamples: TAudioSamples;
begin
  LFactory := TProbeFactory.Create;
  LInstrument := Instrument(LFactory);
  LGraph := Graph(8000);
  LStream := TInstrumentMusicStream.Create([Binding(LInstrument, 200)], LGraph,
    DefaultInstrumentStreamOptions(400));
  try
    LStream.AdmitFrame(Frame(caAttack), 100);
    while LStream.ReadSamples(41, LSamples) do ;
    LStream.AdmitFrame(Frame(caRest), 300);
    while LStream.ReadSamples(31, LSamples) do ;
    Check((LFactory.Created = 1) and (LFactory.OffCount = 1) and
      (LFactory.OffFrame = 200), 'A percussion rest does not choke the previous one-shot');
    Check(LFactory.Destroyed = 1, 'Natural one-shot and release retire their playback source');
  finally
    LStream.Free;
    LGraph.Free;
    LInstrument.Free;
    LFactory.Free;
  end;
end;

procedure AdmissionAndControl;
var
  LFactory, LBadFactory: TProbeFactory;
  LInstrument, LBadInstrument: TInstrument;
  LGraph: TBusGraph;
  LStream: TInstrumentMusicStream;
  LObserver: TObserver;
  LFrame: TChordFrame;
  LSamples: TAudioSamples;
  LRejected: Boolean;
  LGates: TMusicAttackGates;
  LBefore: Int64;
begin
  LFactory := TProbeFactory.Create;
  LBadFactory := TProbeFactory.Create;
  LInstrument := Instrument(LFactory);
  LBadInstrument := Instrument(LBadFactory);
  LGraph := Graph(8000);
  LObserver := TObserver.Create;
  LStream := TInstrumentMusicStream.Create([Binding(LInstrument), Binding(LBadInstrument)],
    LGraph, DefaultInstrumentStreamOptions(1000));
  LObserver.Stream := LStream;
  try
    LFrame := Frame(caAttack);
    SetLength(LFrame, 2);
    LStream.AdmitFrame(LFrame, 320);
    while LStream.ReadSamples(173, LSamples) do ;
    LFrame[1] := Frame(caAttack)[0];
    { The second part owns both temporary curves while the first has
      none. Failure, cancellation and retry must release each clone. }
    SetLength(LGates, 2);
    LGates[1].PitchCents[0] := -20;
    LGates[1].PitchCents[4] := 20;
    LGates[1].ToneHz[0] := 300;
    LGates[1].ToneHz[1] := 850;
    LBadFactory.Fail := True;
    LRejected := False;
    try LStream.AdmitFrame(LFrame, 320, nil, nil, LGates);
    except on EAudio do LRejected := True end;
    Check(LRejected and LStream.NeedsInput and (LStream.AdmittedFrames = 320) and
      (LStream.State = issReady), 'A failed second layer preserves the musical cursor');
    Check((LFactory.Created = 2) and (LFactory.Destroyed = 1) and
      (LFactory.OffCount = 0), 'Failed multi-instrument admission preserves the sounding predecessor');
    LBadFactory.Fail := False;
    LObserver.AbortStage := 'schedule_batch_ready';
    LRejected := False;
    try LStream.AdmitFrame(LFrame, 320, LObserver.Receive, nil, LGates);
    except on EAudio do LRejected := True end;
    Check(LRejected and (LStream.AdmittedFrames = 320) and (LFactory.OffCount = 0),
      'Cancelled source staging does not release the current sound');
    LObserver.AbortStage := '';
    LObserver.Reenter := True;
    LStream.AdmitFrame(LFrame, 320, LObserver.Receive, nil, LGates);
    Check(LObserver.Rejected > 0, 'Admission callbacks cannot stop or reenter the stream');
    LObserver.Reenter := False;
    Check(LStream.ReadSamples(17, LSamples), 'Admitted audio can be pulled');
    Check((Abs(LFactory.Frequencies[0] - MidiFrequency(60)) < 0.000001) and
      (Abs(LBadFactory.Frequencies[0] - FrequencyWithCents(MidiFrequency(60), -20)) < 0.000001),
      'Retry must keep both gestures local to the second part');
    LBefore := LStream.Position;
    LStream.Pause;
    Check(not LStream.ReadSamples(17, LSamples) and (LSamples = nil) and
      (LStream.Position = LBefore), 'Pause freezes the clock and returns no PCM');
    LStream.Resume;
    Check(LStream.ReadSamples(17, LSamples) and (LStream.Position = LBefore + 17),
      'Resume continues the same source and clock');
    LStream.Stop;
    Check((LStream.State = issStopped) and (LStream.Voices = 0) and
      not LStream.ReadSamples(17, LSamples), 'Stop discards future output and releases owned voices');
    Check((LFactory.Created = LFactory.Destroyed) and
      (LBadFactory.Created = LBadFactory.Destroyed), 'Staging, cancellation and Stop leave no sources');
  finally
    LStream.Free;
    LObserver.Free;
    LGraph.Free;
    LInstrument.Free;
    LBadInstrument.Free;
    LFactory.Free;
    LBadFactory.Free;
  end;
end;

procedure LongClockAndFailure;
var
  LInstrument: TInstrument;
  LGraph: TBusGraph;
  LStream: TInstrumentMusicStream;
  LOptions: TInstrumentStreamOptions;
  LObserver: TObserver;
  LSamples: TAudioSamples;
  LRejected: Boolean;
begin
  LInstrument := Instrument;
  LGraph := Graph(48000);
  LOptions := DefaultInstrumentStreamOptions(Int64(48000) * 86400);
  LOptions.TailFrames := 48000;
  LObserver := TObserver.Create;
  LStream := TInstrumentMusicStream.Create([Binding(LInstrument)], LGraph, LOptions);
  LObserver.Stream := LStream;
  try
    LRejected := False;
    try LStream.AdmitFrame(Frame(caAttack), 0);
    except on EAudio do LRejected := True end;
    Check(LRejected and LStream.NeedsInput, 'An empty interval cannot bypass musical progress');
    LStream.AdmitFrame(Frame(caAttack), LOptions.MusicFrames);
    Check((LStream.FrameCount = Int64(4147248000)) and (LStream.Voices = 1),
      'A24-hour gate plus release uses exact wide clocks and one live voice');
    Check(LStream.ReadSamples(65536, LSamples) and
      (Length(LSamples) <= InstrumentStreamBlockFrames * 2),
      'Long planning never allocates full-duration PCM');
    LObserver.AbortStage := 'instrument_stream_ready';
    LRejected := False;
    try LStream.ReadSamples(512, LSamples, LObserver.Receive);
    except on EAudio do LRejected := True end;
    Check(LRejected and (LStream.State = issFailed) and (LSamples = nil) and
      (LStream.Position = InstrumentStreamBlockFrames),
      'Cancelled post-render publication is terminal and exposes no partial failed block');
    LRejected := False;
    try LStream.ReadSamples(1, LSamples);
    except on EAudio do LRejected := True end;
    Check(LRejected, 'Failed processing cannot silently resume with an advanced source');
  finally
    LStream.Free;
    LObserver.Free;
    LGraph.Free;
    LInstrument.Free;
  end;
end;

procedure CombinedWorkLimit;
var
  LFactory: TProbeFactory;
  LInstrument: TInstrument;
  LGraph: TBusGraph;
  LStream: TInstrumentMusicStream;
  LOptions: TInstrumentStreamOptions;
  LSamples: TAudioSamples;
  LRejected: Boolean;
begin
  LFactory := TProbeFactory.Create;
  LFactory.Cost := MaximumRenderVisits - 16;
  LInstrument := Instrument(LFactory);
  LGraph := Graph(8000);
  LOptions := DefaultInstrumentStreamOptions(1000);
  LOptions.WorkLimit := MaximumRenderVisits;
  LStream := TInstrumentMusicStream.Create([Binding(LInstrument)], LGraph, LOptions);
  try
    LStream.AdmitFrame(Frame(caAttack), 1000);
    LRejected := False;
    try LStream.ReadSamples(1, LSamples);
    except on EAudio do LRejected := True end;
    Check(LRejected and (LStream.State = issFailed) and (LStream.Position = 0) and
      (LSamples = nil), 'Voice plus bus work cannot bypass the pull budget by forcing one frame');
  finally
    LStream.Free;
    LGraph.Free;
    LInstrument.Free;
    LFactory.Free;
  end;
end;

function RenderOutputs(const APull: Integer): TBusSampleBlocks;
var
  LSettings: array[0..2] of TBusSettings;
  LGraph: TBusGraph;
  LInstrument: TInstrument;
  LFactory: TProbeFactory;
  LStream: TInstrumentMusicStream;
  LOptions: TInstrumentStreamOptions;
  LEcho: TEchoSettings;
  LMaster: TAudioSamples;
  LTaps: TBusSampleBlocks;
  LFrame: TStereoFrame;
  LAt, I, J: Integer;
  LRejected: Boolean;
begin
  Result := nil;
  LFactory := TProbeFactory.Create;
  LInstrument := Instrument(LFactory);
  for I := 0 to 2 do LSettings[I] := DefaultBusSettings;
  LSettings[1].Gain := 0.5;
  LSettings[2].Gain := 0.7;
  LGraph := TBusGraph.Create(8000, LSettings);
  LStream := nil;
  try
    LGraph.AddSend(0, 1, stPostFader, 1, 0);
    LGraph.AddSend(0, 2, stPostFader, 1, 0);
    LEcho := DefaultEchoSettings(8000);
    LEcho.DelayFrames := 47;
    LEcho.Feedback := 0.65;
    LEcho.WetGain := 0.3;
    LGraph.AddEffect(1, TEchoEffect.Create(8000, LEcho));
    LEcho.DelayFrames := 59;
    LGraph.AddEffect(2, TEchoEffect.Create(8000, LEcho));
    LRejected := False;
    try LFrame := LGraph.LastOutput(0);
    except on EAudio do LRejected := True; end;
    Check(LRejected, 'No bus output before processing');
    LOptions := DefaultInstrumentStreamOptions(600);
    LOptions.TailFrames := 320;
    LStream := TInstrumentMusicStream.Create([Binding(LInstrument)], LGraph, LOptions);
    LRejected := False;
    try LStream.ReadOutputs(APull, [3], LMaster, LTaps);
    except on EAudio do LRejected := True; end;
    Check(LRejected and (LStream.Position = 0) and (LFactory.Created = 0) and
      LStream.NeedsInput, 'Bad tap rejects before admission or render');
    SetLength(Result, 4);
    for I := 0 to 3 do SetLength(Result[I], 1840);
    LStream.AdmitFrame(Frame(caAttack), 600);
    LAt := 0;
    while LStream.ReadOutputs(APull, [0, 1, 2], LMaster, LTaps) do
    begin
      Check((Length(LTaps) = 3) and (Length(LMaster) <= 4096), 'Bounded multiple outputs');
      for I := 0 to High(LMaster) do
      begin
        Check(LMaster[I] = LTaps[2][I], 'Master and its tap share the completed frame');
        Result[3][LAt + I] := LMaster[I];
        for J := 0 to 2 do Result[J][LAt + I] := LTaps[J][I];
      end;
      Inc(LAt, Length(LMaster));
      { Neither a returned tap nor a record read aliases retained bus state. }
      LFrame := LGraph.LastOutput(0);
      LFrame.Left := 123;
      Check(LGraph.LastOutput(0).Left <> 123, 'Detached bus frame');
      LTaps[0][0] := 123;
    end;
    Check((LAt = 1840) and (LFactory.Created = 1) and (LFactory.Reads <= 920),
      'One instrument performance supplies every output');
    LGraph.Reset;
    LRejected := False;
    try LFrame := LGraph.LastOutput(0);
    except on EAudio do LRejected := True; end;
    Check(LRejected, 'Reset hides the prior bus output');
  finally
    LStream.Free;
    LGraph.Free;
    LInstrument.Free;
    LFactory.Free;
  end;
end;

procedure KnownArticulation;
var
  LFactory: TProbeFactory;
  LInstrument: TInstrument;
  LGraph: TBusGraph;
  LStream: TInstrumentMusicStream;
  LOptions: TInstrumentStreamOptions;
  LExpression: TMusicalExpressions;
  LGates: TMusicAttackGates;
  LObserver: TObserver;
  LSamples, LNeutral, LKnown, LShort: TAudioSamples;
  LRejected, LDifferent: Boolean;
  I: Integer;
begin
  LNeutral := Render(False, 2048);
  LKnown := Render(True, 17, 100, 100, False, 100);
  LShort := Render(True, 31, 100, 100, False, 75);
  LDifferent := False;
  for I := 0 to High(LNeutral) do
  begin
    Check(LNeutral[I] = LKnown[I], 'Known neutral span preserves exact PCM and effect state');
    LDifferent := LDifferent or (LNeutral[I] <> LShort[I]);
  end;
  Check(LDifferent, 'Shortened held attack changes actual synthesized PCM');
  LFactory := TProbeFactory.Create;
  LInstrument := Instrument(LFactory);
  LGraph := Graph(8000);
  LOptions := DefaultInstrumentStreamOptions(1000);
  LOptions.TailFrames := 80;
  LStream := TInstrumentMusicStream.Create([Binding(LInstrument)], LGraph, LOptions);
  LObserver := TObserver.Create;
  SetLength(LExpression, 1);
  LExpression[0] := DefaultMusicalExpression;
  LExpression[0].GatePercent := 75;
  SetLength(LGates, 1);
  LGates[0] := MakeMusicAttackGate(600, 75);
  try
    LRejected := False;
    try LStream.AdmitFrame(Frame(caAttack), 200, nil, LExpression);
    except on EAudio do LRejected := True end;
    Check(LRejected and (LStream.AdmittedFrames = 0) and (LFactory.Created = 0),
      'Unknown shortened span rejects before scheduler or clock publication');
    LObserver.Gates := LGates;
    LStream.AdmitFrame(Frame(caAttack), 200, LObserver.Receive, LExpression, LGates);
    while LStream.ReadSamples(13, LSamples) do ;
    LRejected := False;
    try LStream.AdmitFrame(Frame(caRest), 400);
    except on EAudio do LRejected := True end;
    Check(LRejected and (LStream.AdmittedFrames = 200) and (LFactory.OffCount = 0),
      'Early rest preserves the declared note, scheduler and cursor');
    LStream.AdmitFrame(Frame(caHold), 400, nil, LExpression);
    while LStream.ReadSamples(19, LSamples) do ;
    Check((LFactory.OffCount = 1) and (LFactory.OffFrame = 450) and (LFactory.Created = 1),
      'Real source releases at450 across held intervals; callback mutation stays detached');
    LRejected := False;
    try LStream.AdmitFrame(Frame(caHold), 100);
    except on EAudio do LRejected := True end;
    Check(LRejected and (LStream.AdmittedFrames = 600), 'Hold cannot exceed its declared end');
    LStream.AdmitFrame(Frame(caRest), 400);
    while LStream.ReadSamples(17, LSamples) do ;
    Check((LStream.State = issCompleted) and (LStream.Position = 1080) and
      (LFactory.OffCount = 1), 'Logical rest/end keeps the already released tail and exact clock');
  finally
    LObserver.Free;
    LStream.Free;
    LGraph.Free;
    LInstrument.Free;
    LFactory.Free;
  end;
  LFactory := TProbeFactory.Create;
  LInstrument := Instrument(LFactory);
  LGraph := Graph(8000);
  LStream := TInstrumentMusicStream.Create([Binding(LInstrument, 600)], LGraph, LOptions);
  try
    LGates[0] := Default(TMusicAttackGate);
    LGates[0].Timing.DelayFrames := 13;
    LGates[0].PitchCents[0] := 24;
    LGates[0].PitchCents[4] := -24;
    LStream.AdmitFrame(Frame(caAttack), 200, nil, LExpression, LGates);
    while LStream.ReadSamples(17, LSamples) do ;
    Check((LFactory.Reads = 187) and
      (Abs(LFactory.Frequencies[45] - FrequencyWithCents(MidiFrequency(60), 24)) < 0.000001) and
      (Abs(LFactory.Frequencies[135] - MidiFrequency(60)) < 0.000001),
      'Implicit shortened gate retains onset and its own pitch clock');
    LStream.AdmitFrame(Frame(caRest), 800);
    while LStream.ReadSamples(17, LSamples) do ;
    Check((LFactory.OffFrame = 450) and (LFactory.OffCount = 1),
      'Known one-shot shortening ignores a later logical rest');
  finally
    LStream.Free;
    LGraph.Free;
    LInstrument.Free;
    LFactory.Free;
  end;
end;

procedure CheckHeldTone;
type
  TMode = (hmBare, hmReference, hmObserved, hmCancel, hmLimit, hmBypass);
var
  LReference, LPlayed, LSplit, LBare, LCancelled, LRejected, LBypassed: TAudioSamples;
  LChange: Double;
  I: Integer;

  function Perform(const AMode: TMode; const APull: Integer): TAudioSamples;
  var
    LFactory: TProbeFactory;
    LPatch: TAutomationCurve;
    LPoints: TAutomationPoints;
    LVoice, LReplacement: TInstrument;
    LGraph: TBusGraph;
    LPlayer: TInstrumentMusicStream;
    LOptions: TInstrumentStreamOptions;
    LGates: TMusicAttackGates;
    LSamples, LAudio: TAudioSamples;
    LAt, H: Integer;
    LObserver: TObserver;
    LFailed: Boolean;

    procedure Point(const AFrame, AOffset: Integer);
    var
      K: Integer;
    begin
      K := Length(LPoints);
      SetLength(LPoints, K + 1);
      LPoints[K].Frame := AFrame;
      LPoints[K].Value := 1800 - AFrame + AOffset;
      LPoints[K].Transition := atLinear;
    end;

    procedure Drain;
    var
      K: Integer;
    begin
      while LPlayer.ReadSamples(APull, LSamples) do
        for K := 0 to High(LSamples) do
        begin
          LAudio[LAt] := LSamples[K];
          Inc(LAt);
        end;
    end;

  begin
    LPoints := nil;
    Point(0, 0);
    if AMode = hmReference then
    begin
      { Note age is eight frames behind the absolute clock. }
      Point(120, 0);
      Point(140, -300);
      Point(180, 0);
      Point(220, 300);
      Point(240, 0);
      Point(260, 120);
      Point(280, 0);
      Point(320, 0);
      Point(340, -120);
      Point(360, 0);
    end;
    Point(600, 0);
    LPatch := TAutomationCurve.Create(LPoints);
    LFactory := TProbeFactory.Create;
    LVoice := Instrument(LFactory, nil, LPatch);
    LReplacement := Instrument;
    LGraph := Graph(8000, True);
    LOptions := DefaultInstrumentStreamOptions(472);
    LOptions.WorkLimit := 49;
    if AMode = hmLimit then LOptions.WorkLimit := 33;
    LObserver := TObserver.Create;
    LPlayer := TInstrumentMusicStream.Create([Binding(LVoice)], LGraph, LOptions);
    try
      if AMode = hmBypass then LPlayer.SetMotionDepth(0, 0, 1);
      if AMode = hmObserved then
      begin
        LFailed := False;
        try LPlayer.SetMotionDepth(0, 0, 1.01);
        except on EAudio do LFailed := True end;
        Check(LFailed, 'Invalid pitch depth accepted');
      end;
      SetLength(LAudio, 944);
      LAt := 0;
      SetLength(LGates, 1);
      LGates[0].Timing.DelayFrames := 8;
      LPlayer.AdmitFrame(Frame(caAttack), 128, nil, nil, LGates);
      Drain;
      LPlayer.SetBindingTarget(0, LReplacement, 0);
      for H := 0 to 1 do
      begin
        LGates[0] := Default(TMusicAttackGate);
        if H = 0 then
        begin
          LGates[0].ToneHz[0] := 225;
          LGates[0].ToneHz[1] := 300;
          LGates[0].ToneHz[2] := 375;
        end
        else
        begin
          LGates[0].ToneHz[0] := 330;
          LGates[0].ToneHz[2] := 270;
        end;
        if AMode in [hmCancel, hmLimit] then
        begin
          if AMode = hmCancel then LObserver.AbortStage := 'schedule_batch_ready';
          LFailed := False;
          try LPlayer.AdmitFrame(Frame(caHold), 120, LObserver.Receive, nil, LGates);
          except on EAudio do LFailed := True end;
          Check(LFailed and LPlayer.NeedsInput and (LPlayer.AdmittedFrames = 128 + H * 120),
            'Cancelled or over-budget hold must leave the gate and cursor unchanged');
        end;
        if AMode in [hmObserved, hmBypass] then
          LPlayer.AdmitFrame(Frame(caHold), 120, nil, nil, LGates)
        else LPlayer.AdmitFrame(Frame(caHold), 120);
        LGates[0] := Default(TMusicAttackGate);
        Drain;
      end;
      LPlayer.AdmitFrame(Frame(caRest), 104);
      Drain;
      Check((LAt = 944) and (LFactory.Created = 1) and (LFactory.OffCount = 1) and
        (LFactory.OffFrame = 360), 'Held tone restarted or lost the original instrument');
      Result := LAudio;
    finally
      LPlayer.Free;
      LObserver.Free;
      LGraph.Free;
      LReplacement.Free;
      LVoice.Free;
      LFactory.Free;
      LPatch.Free;
    end;
  end;

begin
  LReference := Perform(hmReference, 2048);
  LPlayed := Perform(hmObserved, 1);
  LSplit := Perform(hmObserved, 17);
  LBare := Perform(hmBare, 2048);
  LCancelled := Perform(hmCancel, 17);
  LRejected := Perform(hmLimit, 1);
  LBypassed := Perform(hmBypass, 17);
  LChange := 0;
  for I := 0 to High(LReference) do
  begin
    Check(Abs(LReference[I] - LPlayed[I]) < 0.000001,
      'Held sweep lost its patch or time at sample ' + IntToStr(I));
    Check(LPlayed[I] = LSplit[I], 'Held sweep depends on pull size');
    Check(LBypassed[I] = LBare[I], 'Zero depth changed the original held sweep');
    Check((LCancelled[I] = LBare[I]) and (LRejected[I] = LBare[I]),
      'Rejected hold changed later playback');
    if I < 256 then Check(LBare[I] = LPlayed[I], 'Hold changed the preceding attack');
    LChange := LChange + Abs(LPlayed[I] - LBare[I]);
  end;
  Check(LChange > 0.01, 'No response to measured holds');
end;

procedure CheckToneMotion;
var
  LBase, LReference: TAutomationCurve;
  LPoints: TAutomationPoints;
  LGates: TMusicAttackGates;
  LWave, LPulls, LExpected, LNeutral, LSingle, LFlat: TAudioSamples;
  I: Integer;
  LChange: Double;

  procedure Point(const AIndex, AFrame, ACutoff: Integer);
  begin
    LPoints[AIndex].Frame := AFrame;
    LPoints[AIndex].Value := ACutoff;
    LPoints[AIndex].Transition := atLinear;
  end;

begin
  { The patch sweeps down at 1 Hz/frame. The two observations sit
    25% below and above their mean. The missing middle third and
    all later holds must retain the patch's own sweep. }
  SetLength(LPoints, 2);
  Point(0, 0, 1800);
  Point(1, 600, 1200);
  LBase := TAutomationCurve.Create(LPoints);
  LReference := nil;
  try
    SetLength(LPoints, 7);
    Point(0, 0, 1500);
    Point(1, 53, 1447);
    Point(2, 106, 1694);
    Point(3, 213, 1587);
    Point(4, 266, 1834);
    Point(5, 320, 1480);
    Point(6, 600, 1200);
    LReference := TAutomationCurve.Create(LPoints);
    LNeutral := Render(True, 2048, 100, 100, False, 0, LBase);
    LExpected := Render(True, 17, 100, 100, False, 0, LReference);
    SetLength(LGates, 1);
    LGates[0].ToneHz[0] := 225;
    LSingle := Render(True, 2048, 100, 100, False, 0, LBase, LGates);
    LGates[0].ToneHz[2] := 225;
    LFlat := Render(True, 2048, 100, 100, False, 0, LBase, LGates);
    LGates[0].ToneHz[2] := 375;
    LWave := Render(True, 1, 100, 100, False, 0, LBase, LGates);
    LPulls := Render(True, 2048, 100, 100, False, 0, LBase, LGates);
    LChange := 0;
    for I := 0 to High(LWave) do
    begin
      Check((LSingle[I] = LNeutral[I]) and (LFlat[I] = LNeutral[I]),
        'A single or flat observation must leave the patch alone');
      Check(Abs(LWave[I] - LExpected[I]) < 0.000001,
        'Measured and authored sweeps disagree at sample ' + IntToStr(I));
      Check(LWave[I] = LPulls[I], 'Tone motion depends on pull size');
      LChange := LChange + Abs(LWave[I] - LNeutral[I]);
    end;
    Check(LChange > 0.01, 'Tone curve never reached the filter');
  finally
    LReference.Free;
    LBase.Free;
  end;
end;

procedure CheckOffsetLayers;
var
  LBase, LComposed, LNext: TAutomationCurve;
  LOffsets: TAutomationPoints;
  LRejected: Boolean;
begin
  SetLength(LOffsets, 2);
  LOffsets[0].Frame := 0;
  LOffsets[0].Value := 2;
  LOffsets[0].Transition := atLinear;
  LOffsets[1].Frame := 8;
  LOffsets[1].Value := -2;
  LOffsets[1].Transition := atHold;
  LBase := TAutomationCurve.CreateWithOffsets(nil, LOffsets);
  LComposed := nil;
  try
    Check((LBase.Kind = akPoints) and (LBase.Depth = 1) and (LBase.ValueAt(4) = 0),
      'Standalone offsets need only one point curve');
    LComposed := TAutomationCurve.CreateWithOffsets(LBase, LOffsets);
    LOffsets[0].Value := 0;
    FreeAndNil(LBase);
    LBase := LComposed.Clone;
    FreeAndNil(LComposed);
    Check((LBase.Depth = 2) and (LBase.Minimum = -4) and (LBase.Maximum = 4) and
      (LBase.ValueAt(2) = 2) and (LBase.ValueAt(9) = -4),
      'Offset clone retains independent points and combined bounds');
    LOffsets[0].Value := MaximumAutomationMagnitude;
    LRejected := False;
    try LComposed := TAutomationCurve.CreateWithOffsets(LBase, LOffsets);
    except on EAudio do LRejected := True end;
    Check(LRejected, 'Combined bounds must be checked');
    LOffsets[0].Value := 1;
    while LBase.Depth < MaximumAutomationDepth do
    begin
      LNext := TAutomationCurve.CreateWithOffsets(LBase, LOffsets);
      LBase.Free;
      LBase := LNext;
    end;
    LRejected := False;
    try LComposed := TAutomationCurve.CreateWithOffsets(LBase, LOffsets);
    except on EAudio do LRejected := True end;
    Check(LRejected and (LBase.ValueAt(0) = MaximumAutomationDepth + 2),
      'Offset depth rejection leaves the source intact');
  finally
    LComposed.Free;
    LBase.Free;
  end;
end;

procedure CheckPitchMotion(const AKnown: Boolean; const APull: Integer;
  const ADepth: Double = 1.0);
const
  Onset = 17;
  Interval = 220;
  Span = 500;
var
  Factory: TProbeFactory;
  Authored: TAutomationCurve;
  Definition: TInstrument;
  Mixer: TBusGraph;
  Player: TInstrumentMusicStream;
  Options: TInstrumentStreamOptions;
  Wave: TAudioSamples;
  Gates: TMusicAttackGates;
  Motion: TMusicPitchCurve;
  I, Duration: Integer;
  Expected, Cents: Double;
begin
  Factory := TProbeFactory.Create;
  Authored := TAutomationCurve.CreateLfo(61, alsSine);
  Definition := Instrument(Factory, Authored);
  Mixer := Graph(8000);
  Options := DefaultInstrumentStreamOptions(Span + 100);
  Player := TInstrumentMusicStream.Create([Binding(Definition)], Mixer, Options);
  try
    Player.SetMotionDepth(0, 1, ADepth);
    Motion[0] := -20;
    Motion[1] := 14;
    Motion[2] := 22;
    Motion[3] := -9;
    Motion[4] := -7;
    SetLength(Gates, 1);
    if AKnown then
      Gates[0] := MakeMusicAttackGate(Span, 100, mgSustained);
    Gates[0].Timing.DelayFrames := Onset;
    Gates[0].PitchCents := Motion;
    Player.AdmitFrame(Frame(caAttack), Interval, nil, nil, Gates);
    Gates[0] := Default(TMusicAttackGate);
    while Player.ReadSamples(APull, Wave) do Continue;
    Player.AdmitFrame(Frame(caHold), Span - Interval);
    while Player.ReadSamples(APull, Wave) do Continue;
    Player.AdmitFrame(Frame(caRest), 100);
    while Player.ReadSamples(APull, Wave) do Continue;
    Check(Factory.Created = 1, 'A pitch gesture restarted the instrument');
    Check(Factory.OffFrame = Span - Onset, 'Pitch automation moved the performed release');
    if AKnown then Duration := Span
    else Duration := Interval - Onset;
    for I := 0 to Span - Onset - 1 do
    begin
      Cents := Authored.ValueAt(I);
      if AKnown or (I * 10 <= 9 * Duration) then
        Cents := Cents + ADepth * 100 * MusicPitchOffset(Motion, I / Duration)
      else if I < Duration then
        Cents := Cents + ADepth * Motion[4] * (Duration - I) / (Duration - (Duration * 9 div 10 + 1));
      Expected := FrequencyWithCents(MidiFrequency(60), Cents);
      Check(Abs(Factory.Frequencies[I] - Expected) < 0.000001,
        'Lost the authored or measured pitch at frame ' + IntToStr(I));
    end;
  finally
    Player.Free;
    Mixer.Free;
    Definition.Free;
    Authored.Free;
    Factory.Free;
  end;
end;

procedure MultiOutput;
var
  LOne, LSplit: TBusSampleBlocks;
  I, J: Integer;
  LDifferent: Boolean;
begin
  LOne := RenderOutputs(2048);
  LSplit := RenderOutputs(17);
  LDifferent := False;
  for J := 0 to High(LOne) do
    for I := 0 to High(LOne[J]) do
    begin
      Check(LOne[J][I] = LSplit[J][I], 'Every tap preserves partition replay and FX history');
      if (J = 1) and (LOne[1][I] <> LOne[2][I]) then LDifferent := True;
    end;
  Check(LDifferent, 'Independent stem/master processing is audible in actual samples');
end;

begin
  KnownArticulation;
  CheckOffsetLayers;
  CheckToneMotion;
  CheckHeldTone;
  CheckPitchMotion(True, 1);
  CheckPitchMotion(True, 17, 0);
  CheckPitchMotion(False, 17, 0.5);
  CheckPitchMotion(False, 17);
  CheckPitchMotion(False, 2048);
  MultiOutput;
  CheckPitchedProjection;
  CheckAttackDynamics;
  Continuity;
  OneShots;
  AdmissionAndControl;
  LongClockAndFailure;
  CombinedWorkLimit;
  WriteLn('PASS ', GChecks, ' continuous instrument stream checks');
end.
