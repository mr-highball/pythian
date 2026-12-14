(*
Copyright (c) 2026 mr-highball
SPDX-License-Identifier: LicenseRef-Pythian-NC-1.0
Pythian - noncommercial research and use with attribution.
Commercial use requires written permission. See LICENSE and NOTICE.md.
*)
program pythian_tests_instrumental_decisions;

{$mode delphi}
{$H+}

uses SysUtils, Math, pythian.audio, pythian.chord, pythian.time, pythian.progress,
  pythian.bus, pythian.echo, pythian.instrument, pythian.percussion, pythian.synth,
  pythian.oscillator, pythian.music.stream, pythian.music.decisions,
  pythian.music.replay, pythian.music.pattern, pythian.pitch.track, pythian.music.form,
  pythian.stream.bytes, pythian.hash, pythian.music.controls, pythian.music.articulation,
  pythian.phys.render, pythian.phys.types, pythian.phys.drum.render, pythian.acoustic.profile,
  pythian.music.proposal, pythian.wfc.style.learner, pythian.wfc.production,
  pythian.wfc.instrumental, pythian.wfc.instrumental.starter,
  pythian.wfc.instrumental.stream, pythian.wfc.percussion, pythian.wfc.rhythm.lattice,
  pythian.wfc.musical.context, wfc_sequence, wfc_music_voices_graph;

type
  TCaptured = class
    Storage: TAudioBytesStream;
    Writer: TMusicDecisionWriter;
    Starter: TInstrumentalStarter;
    Definitions: TPercussionDefinitions;
    Holds: Integer;
    Chunks: Integer;
    Abort: Boolean;
    Energy: Boolean;
    procedure Capture(const AChunk: TMusicDecisionChunk);
    constructor Create(const AStarter: TInstrumentalStarter);
    destructor Destroy; override;
  end;
  TGateCapture = class
    Starts, Ends: array of Int64;
    Gates: TMusicAttackGates;
    Performed: TMusicAttackGates;
    Crossed: Boolean;
    procedure Logical(const AChunk: TMusicDecisionChunk);
    procedure Played(const AChunk: TMusicDecisionChunk);
  end;
var Checks: Integer;

procedure Check(const AValue: Boolean; const AMessage: String);
begin
  Inc(Checks);
  if not AValue then raise Exception.Create(AMessage);
end;

procedure CheckBassSustains;
var
  Prev, Current: TChordFrame;
begin
  SetLength(Prev, 2);
  Prev[0].Action := caAttack;
  SetLength(Prev[0].Tones, 1);
  Prev[0].Tones[0].Pitch := 39;
  Prev[0].Tones[0].Velocity := 104;
  Current := CopyChordFrame(Prev);
  Current[0].Tones[0].Velocity := 62;
  Current[1].Action := caAttack;
  SetLength(Current[1].Tones, 2);
  Current[1].Tones[0].Pitch := 49;
  Current[1].Tones[0].Velocity := 94;
  Current[1].Tones[1].Pitch := 56;
  Current[1].Tones[1].Velocity := 90;
  { A passing Eb is legal here. A speculative hold used to turn it into
    a C# and the transition validator would then strike that new pitch. }
  ApplyUniversalHarmonicGuard(Current, 6, 'crunch-guitar', 0.7);
  TrySustainBass(Current, Prev, True);
  Check((Current[0].Action = caAttack) and (Current[0].Tones[0].Pitch = 39) and
    (Current[0].Tones[0].Velocity = 62), 'Speculative hold rewrote the passing note');
  Current[1].Tones[0].Pitch := 51;
  Prev[0].Tones[0].Pitch := 37;
  TrySustainBass(Current, Prev, True);
  Check(Current[0].Action = caAttack, 'Changed pitch tied');
  Prev[0].Tones[0].Pitch := 39;
  Prev[0].Action := caRest;
  TrySustainBass(Current, Prev, True);
  Check(Current[0].Action = caAttack, 'Tied over a gap');
  Prev[0].Action := caAttack;
  TrySustainBass(Current, Prev, True);
  Check((Current[0].Action = caHold) and (Current[0].Tones[0].Velocity = 104),
    'Compatible repeat did not sustain the preceding voice');
  ValidateChordTransition(Current, Prev, [1, 2]);
end;

constructor TCaptured.Create(const AStarter: TInstrumentalStarter);
begin
  inherited Create;
  Starter := AStarter;
  Definitions := Starter.CopyPercussion(8000);
  Storage := TAudioBytesStream.Create(8388608);
  Writer := TMusicDecisionWriter.Create(Storage);
end;

destructor TCaptured.Destroy;
begin
  Writer.Free;
  Storage.Free;
  inherited Destroy;
end;

procedure TCaptured.Capture(const AChunk: TMusicDecisionChunk);
var LModel: TWfcSequenceModel; I, J, K: Integer; LNames: TInstrumentalRoles;
begin
  if Abort then raise EAudio.Create('Deliberate decision capture stop');
  Check(Length(AChunk.Providers) = 9, 'All context/H/R/pitched/drum decisions are retained');
  LNames := Starter.CopyRoles;
  for I := 0 to High(AChunk.Providers) do
  begin
    LModel := nil;
    if AChunk.Providers[I].Key = MusicalContextPassName then LModel := Starter.ContextModel;
    if AChunk.Providers[I].Key = 'harmony' then LModel := Starter.Config.HarmonyModel;
    if AChunk.Providers[I].Key = 'rhythm' then LModel := Starter.Config.RhythmModel;
    for J := 0 to High(LNames) do
      if AChunk.Providers[I].Key = LNames[J].Name then LModel := Starter.Config.Voices[J].Model;
    for J := 0 to High(Definitions) do
      if AChunk.Providers[I].Key = Definitions[J].Name then LModel := Definitions[J].Model;
    Check(LModel <> nil, 'Decision rows bind the actual ordered providers');
    for J := 0 to High(AChunk.Cells) do
    begin
      Check((AChunk.Providers[I].States[J] < LModel.StateCount) and
        (LModel.ProjectStateToken(AChunk.Providers[I].States[J]) =
          AChunk.Providers[I].Tokens[J]), 'Saved latent states project to the actual public tokens');
    end;
  end;
  if AChunk.FirstCell > 0 then
    for K := 0 to High(AChunk.Cells[0].Parts) do
      if AChunk.Cells[0].Parts[K].Action = caHold then Inc(Holds);
  if Energy and (AChunk.Version >= MusicDecisionExpressionVersion) then
    for J := 0 to High(AChunk.Cells) do
      for K := 0 to High(AChunk.Cells[J].Parts) do
        Check(AChunk.Cells[J].Expression[K].VelocityPercent =
          50 + 100 * Ord(AChunk.FirstCell + J >= 12) -
          50 * Ord(AChunk.FirstCell + J >= 24),
          'Every actual pitched/drum cell retains its section-specific attack expression');
  if AChunk.Version = MusicDecisionGateVersion then
    for J := 0 to High(AChunk.Cells) do
      for K := 0 to High(AChunk.Cells[J].Parts) do
      begin
        Check(AChunk.Cells[J].Expression[K].GatePercent = 75,
          'Each pitched/drum part retains its requested articulation');
        if AChunk.Cells[J].Parts[K].Action = caAttack then
          Check((AChunk.Cells[J].Gates[K].Mode <> mgUnspecified) and
            (AChunk.Cells[J].Gates[K].GateFrames < AChunk.Cells[J].Gates[K].SpanFrames),
            'Actual attacks retain a shorter performed gate and complete span');
      end;
  Writer.Append(AChunk);
  Inc(Chunks);
end;

function Graph: TBusGraph;
var LSettings: array[0..6] of TBusSettings; LEcho: TEchoSettings; I: Integer;
begin
  for I := 0 to 6 do
  begin
    LSettings[I] := DefaultBusSettings;
    LSettings[I].Gain := 0.2;
  end;
  LSettings[6].Gain := 1;
  Result := TBusGraph.Create(8000, LSettings);
  for I := 0 to 5 do Result.AddSend(I, 6, stPostFader, 1, 0);
  LEcho := DefaultEchoSettings(8000);
  LEcho.DelayFrames := 311;
  Result.AddEffect(6, TEchoEffect.Create(8000, LEcho));
end;

procedure AddBlock(var AOutputs: TBusSampleBlocks; const ABlock: TBusSampleBlocks;
  const AAt: Integer);
var I, J: Integer;
begin
  for I := 0 to High(ABlock) do
    for J := 0 to High(ABlock[I]) do AOutputs[I][AAt + J] := ABlock[I][J];
end;

function Replay(const ABytes: TAudioBytes; const AStarter: TInstrumentalStarter;
  const AOptions: TInstrumentalStreamOptions; const AChanged: Boolean): TBusSampleBlocks;
var
  LGraph: TBusGraph;
  LStorage: TAudioBytesStream;
  LReplay: TMusicDecisionReplay;
  LBindings: TInstrumentStreamBindings;
  LRoles: TInstrumentalRoles;
  LDefinitions: TPercussionDefinitions;
  LDrums: array of TPercussionInstrument;
  LZones: TInstrumentZones;
  LChanged: TInstrument;
  LOptions: TInstrumentStreamOptions;
  LSamples: TAudioSamples;
  LBlock, LResult: TBusSampleBlocks;
  LAt, I: Integer;
begin
  LStorage := TAudioBytesStream.Create(8388608);
  LGraph := Graph;
  LReplay := nil;
  LChanged := nil;
  LRoles := AStarter.CopyRoles;
  LDefinitions := AStarter.CopyPercussion(8000);
  SetLength(LDrums, Length(LDefinitions));
  try
    SetLength(LBindings, Length(LRoles) + Length(LDefinitions));
    for I := 0 to High(LRoles) do
    begin
      LBindings[I].Instrument := LRoles[I].Instrument;
      LBindings[I].Bus := LRoles[I].OutputBus;
      LBindings[I].MaximumTones := 128;
    end;
    if AChanged then
    begin
      LZones := LRoles[0].Instrument.CopyZones;
      for I := 0 to High(LZones) do LZones[I].Voice.Shape := wsSquare;
      LChanged := TInstrument.Create(LZones);
      LBindings[0].Instrument := LChanged;
    end;
    for I := 0 to High(LDefinitions) do
    begin
      LDrums[I] := TPercussionInstrument.Create(8000, LDefinitions[I].Settings);
      LBindings[Length(LRoles) + I].Instrument := LDrums[I].Instrument;
      LBindings[Length(LRoles) + I].Bus := LDefinitions[I].OutputBus;
      LBindings[Length(LRoles) + I].MaximumTones := 1;
      LBindings[Length(LRoles) + I].GateFrames :=
        SampleFramesFromSeconds(LDefinitions[I].Settings.GateSeconds, 8000);
    end;
    WriteStreamBytesExact(LStorage, ABytes, 0, Length(ABytes));
    LStorage.Position := 0;
    LOptions := DefaultInstrumentStreamOptions(AOptions.MusicFrames);
    LOptions.TailFrames := AOptions.TailFrames;
    LOptions.Seed := AOptions.Seed;
    LReplay := TMusicDecisionReplay.Create(LStorage, LBindings, LGraph, LOptions);
    SetLength(LResult, 7);
    for I := 0 to 6 do SetLength(LResult[I], (AOptions.MusicFrames + AOptions.TailFrames) * 2);
    LAt := 0;
    while LReplay.ReadOutputs(173, [6, 0, 1, 2, 3, 4, 5], LSamples, LBlock) do
    begin
      AddBlock(LResult, LBlock, LAt);
      Inc(LAt, Length(LSamples));
    end;
    Check((LReplay.State = issCompleted) and (LAt = Length(LResult[0])),
      'Retained score completes through primary instruments without a model or solver');
    Check((LReplay.Stats.ReadCells = LReplay.CellCount) and
      (LReplay.Stats.ReadFrames = AOptions.MusicFrames) and
      (LReplay.Stats.Chunks > 0) and (LReplay.Stats.MaximumQueuedCells > 0) and
      (LReplay.Stats.MaximumQueuedCells <= MaximumMusicDecisionCells),
      'Retained playback reports actual bounded reads independently of the release tail');
    Result := LResult;
  finally
    LReplay.Free;
    for I := 0 to High(LDrums) do LDrums[I].Free;
    LChanged.Free;
    LGraph.Free;
    LStorage.Free;
  end;
end;

function Starter: TInstrumentalStarter;
var LPattern: TPitchPattern; I: Integer;
begin
  SetLength(LPattern, 8);
  for I := 0 to High(LPattern) do
  begin
    LPattern[I] := Default(TPitchPatternCell);
    LPattern[I].Kind := pskPitch;
    LPattern[I].Note := 60 + (I div 2) * 2;
    LPattern[I].Velocity := 80;
    LPattern[I].Attack := I mod 2 = 0;
  end;
  Result := TInstrumentalStarter.Create(0, False, LPattern);
end;

procedure TGateCapture.Logical(const AChunk: TMusicDecisionChunk);
var
  I: Integer;
  N: Integer;
  LFrame: Int64;
begin
  LFrame := AChunk.StartFrame;
  for I := 0 to High(AChunk.Cells) do
  begin
    if (I = 0) and (AChunk.Cells[I].Parts[2].Action = caHold) then
      Crossed := True;
    if AChunk.Cells[I].Parts[2].Action = caAttack then
    begin
      N := Length(Starts);
      SetLength(Starts, N + 1);
      SetLength(Ends, N + 1);
      SetLength(Gates, N + 1);
      Starts[N] := LFrame;
      Gates[N] := AChunk.Cells[I].Gates[2];
    end;
    if (AChunk.Cells[I].Parts[2].Action <> caRest) and (Length(Ends) > 0) then
      Ends[High(Ends)] := LFrame + AChunk.Cells[I].FrameCount;
    Inc(LFrame, AChunk.Cells[I].FrameCount);
  end;
end;

procedure TGateCapture.Played(const AChunk: TMusicDecisionChunk);
var
  I: Integer;
begin
  for I := 0 to High(AChunk.Cells) do
    if AChunk.Cells[I].Parts[2].Action = caAttack then
    begin
      SetLength(Performed, Length(Performed) + 1);
      Performed[High(Performed)] := AChunk.Cells[I].Gates[2];
    end;
end;

procedure CheckLearnedSplits(const AMode: TRhythmSubdivisionMode; const APin: Boolean = False);
const
  CAttacks: array[0..15] of Integer = (1, 1, 0, 1, 2, 0, 1, 2, 0, 0, 0, 0, 0, 0, 0, 0);
var
  LCaptured: TCaptured;
  LReader: TMusicDecisionReader;
  LChunk: TMusicDecisionChunk;
  LAt, LStep, LLastPitch: Integer;
  LCounts: array[0..15] of Integer;
  LStarter: TInstrumentalStarter;
  LGraph: TBusGraph;
  LStream: TInstrumentalMusicStream;
  LOptions: TInstrumentalStreamOptions;
  LSamples: TAudioSamples;
  LLedger: TPhysicalDrumLedger;
  I, LHats, LExtraBass, LExtraChords: Integer;
  LLastHat: Int64;
begin
  LCaptured := nil;
  LReader := nil;
  LStarter := TInstrumentalStarter.Create;
  LGraph := nil;
  LStream := nil;
  try
    LGraph := Graph;
    LCaptured := TCaptured.Create(LStarter);
    LOptions := DefaultInstrumentalStreamOptions(32000);
    LOptions.Seed := 2026;
    LOptions.TempoMicroseconds := 500000;
    LOptions.SegmentCells := 8;
    LOptions.EnableProductionGraph := True;
    LOptions.EnablePhysicalDrums := True;
    with LOptions.AcousticProfile do
    begin
      Valid := True;
      DrumPresence01 := 0.9;
      CymbalWash01 := 0.45;
      if AMode = rsmStraight16 then
        PulseSubdivision := 4
      else if AMode = rsmGallop then
        GallopFeel01 := 0.8
      else if AMode = rsmOffbeatSkank then
      begin
        Syncopation01 := 0.7;
        RhythmicRest01 := 0.42;
      end
      else
      begin
        PulseSubdivision := 3;
        TripletFeel01 := 0.85;
        if AMode = rsmTripletOffbeat then Syncopation01 := 0.8;
        if AMode = rsmSextuplet6 then PulseSubdivision := 6;
      end;
    end;
    { A single after a rest, a measured pair with a tie, a delayed
      entry and a second pair on the offbeat. Leave the next bar empty,
      even if the backing asks for sixteenth-note arpeggios. }
    SetLength(LOptions.PhrasePins, 1);
    LOptions.PhrasePins[0].RoleToken := 'phr_learned_motif';
    LOptions.PhrasePins[0].DensityToken := 'cd_driving_peak';
    LOptions.LearnedMotifs.Valid := True;
    SetLength(LOptions.LearnedMotifs.Motifs, 1);
    with LOptions.LearnedMotifs.Motifs[0] do
    begin
      Weight := 1;
      for I := 0 to 7 do
        if CAttacks[I] > 0 then
        begin
          Action[I] := lmsAttack;
          Accent[I] := 86;
          RelSemitone[I] := I mod 5;
          ExprFlags[I] := CLgfMoving;
          SubCount[I] := CAttacks[I];
        end;
      SubDelta1[4] := 3;
      Action[5] := lmsHold;
      RelSemitone[5] := RelSemitone[4] + SubDelta1[4];
      SubOffsetQ[6] := 2;
      Touches[6][0].ToneHz[1] := 780;
      Touches[1][0].ToneHz[1] := 640;
      SubDelta1[7] := -2;
    end;
    { A two-stroke pattern with no measured kit subdivisions. }
    with LOptions.LearnedProduction do
    begin
      Valid := True;
      HasLearnedGroove := True;
      SourceBarCount := 8;
      DrumBarDensity[2] := 1.5;
      DrumStepProb[2, 0] := 1;
      DrumStepProb[2, 3] := 0.5;
      SetLength(DrumPatterns, 1);
      DrumPatterns[0].Weight := 1;
      DrumPatterns[0].Steps[2, 0] := 100;
      DrumPatterns[0].Steps[2, 3] := 75;
      DrumPatterns[0].HitCount := 2;
      { The bass and chord have their own paired pattern. Even a
        measured rest before the loop must survive the kit's pickup. }
      DrumPatterns[0].HasBassPocket := True;
      for I := 0 to 6 do
        if Odd(I) then DrumPatterns[0].BassSteps[I] := 208
        else DrumPatterns[0].BassSteps[I] := 90;
      for I := 0 to 7 do
        if Odd(I) then DrumPatterns[0].ChordSteps[I] := 128
        else DrumPatterns[0].ChordSteps[I] := 96;
    end;
    SetLength(LOptions.ProductionPins, 2);
    with LOptions.ProductionPins[0] do
    begin
      BarIndex := 0;
      ArcToken := 'arc_lift';
      if APin and (AMode = rsmGallop) then TextureToken := 'tex_gallop_drive'
      else if APin then TextureToken := 'tex_triplet_groove'
      else TextureToken := 'tex_warm_pocket';
      FeelToken := 'feel_steady';
      DrumPhraseToken := 'drum_pocket_a';
      GroovePatternToken := 'gp_core_0';
      VoicingToken := 'voic_open_triad';
    end;
    if AMode = rsmStraight16 then
    begin
      LOptions.ProductionPins[0].TextureToken := 'tex_arp16_up';
      LOptions.ProductionPins[0].VoicingToken := 'voic_arp_ripple';
    end;
    LOptions.ProductionPins[1] := LOptions.ProductionPins[0];
    LOptions.ProductionPins[1].BarIndex := 1;
    LStream := TInstrumentalMusicStream.Create(LStarter.Config, LStarter.CopyRoles,
      LStarter.CopyPercussion(8000), LGraph, LOptions, LStarter.ContextModel);
    LStream.SetPerformedDecisionSink(LCaptured.Writer.Append);
    while LStream.ReadSamples(511, LSamples) do Continue;
    Check((LStream.RhythmLatticeBarsSolved = 2) and (LStream.DominantRhythmSubMode = AMode),
      'Expected solved kit subdivision ' + IntToStr(Ord(AMode)));
    LLedger := LStream.CopyPhysicalDrumLedger;
    LHats := 0;
    LLastHat := -1;
    for I := 0 to LLedger.Count - 1 do
      if LLedger.Hits[I].Piece in [pkClosedHat, pkOpenHat, pkRide] then
      begin
        Inc(LHats);
        LLastHat := LLedger.Hits[I].Frame;
      end;
    Check(LHats = 4, 'Subdivision added hits to the learned hat pattern: ' + IntToStr(LHats));
    if AMode in [rsmTriplet3, rsmTripletOffbeat] then
      Check((LLastHat >= 22666) and (LLastHat < 22900), 'Keep the odd hit at two thirds of beat two');
    LCaptured.Writer.Seal;
    LCaptured.Storage.Position := 0;
    LReader := TMusicDecisionReader.Create(LCaptured.Storage);
    for I := 0 to High(LCounts) do LCounts[I] := 0;
    LLastPitch := -1;
    LExtraBass := 0;
    LExtraChords := 0;
    while LReader.TryNext(LChunk) do
    begin
      LAt := LChunk.StartFrame;
      for I := 0 to High(LChunk.Cells) do
      begin
        LStep := LAt div 2000;
        if ((AMode = rsmTripletOffbeat) and not Odd(LStep)) or
           ((AMode = rsmGallop) and Odd(LStep)) then
          if (LAt mod 2000) <> 0 then
          begin
            if not APin then
            begin
              Check(LChunk.Cells[I].Parts[1].Action <> caAttack,
                'Subdivision duplicated a chord strike in step ' + IntToStr(LStep));
              Check(LChunk.Cells[I].Parts[0].Action <> caAttack,
                'Subdivision duplicated a bass strike in step ' + IntToStr(LStep));
            end;
            if LChunk.Cells[I].Parts[1].Action = caAttack then Inc(LExtraChords);
            if LChunk.Cells[I].Parts[0].Action = caAttack then Inc(LExtraBass);
          end;
        if not APin and (LStep mod 8 = 7) then
          Check(LChunk.Cells[I].Parts[0].Action = caRest, 'Subdivision filled a bass rest');
        with LChunk.Cells[I].Parts[2] do
        begin
          if Action = caAttack then
          begin
            Inc(LCounts[LStep]);
            if (LStep in [1, 3]) and (AMode in [rsmTriplet3, rsmTripletOffbeat]) then
              Check(LAt mod 2000 = 666, 'Triplet pickup played before its slot');
            if LStep = 1 then
              Check(LChunk.Cells[I].Gates[2].ToneHz[1] = 640, 'First touch must follow the note');
            if LStep = 6 then
              Check((LAt > 12000) and (LChunk.Cells[I].Gates[2].ToneHz[1] = 780),
                'Pickup lost its delay or tone');
            LLastPitch := Tones[0].Pitch;
          end;
          if LStep = 5 then
            Check((Action = caHold) and (Tones[0].Pitch = LLastPitch), 'Tie lost the end of the pair');
        end;
        Inc(LAt, LChunk.Cells[I].FrameCount);
      end;
    end;
    if APin then
      Check((LExtraChords > 0) and (LExtraBass > 0), 'Pinned texture lost its extra strikes');
    for I := 0 to High(LCounts) do
      Check(LCounts[I] = CAttacks[I], Format('Lead attacks in mode %d, step %d: %d',
        [Ord(AMode), I, LCounts[I]]));
  finally
    LReader.Free;
    LStream.Free;
    LCaptured.Free;
    LGraph.Free;
    LStarter.Free;
  end;
end;

procedure CheckSectionHarmony;
var
  Memory: TSectionHarmony;
  Frame, Previous: TChordFrame;
  Step: Integer;

  procedure Play(const AStep, ABass, AChord: Integer);
  begin
    Frame := nil;
    SetLength(Frame, 2);
    if ABass <> 0 then
    begin
      Frame[0].Action := caAttack;
      SetLength(Frame[0].Tones, 1);
      Frame[0].Tones[0].Pitch := ABass;
      Frame[0].Tones[0].Velocity := 80;
    end;
    if AChord <> 0 then
    begin
      Frame[1].Action := caAttack;
      SetLength(Frame[1].Tones, 1 + Ord(AStep = 4));
      Frame[1].Tones[0].Pitch := AChord;
      Frame[1].Tones[0].Velocity := 83;
      if AStep = 4 then
      begin
        Frame[1].Tones[1].Pitch := AChord + 7;
        Frame[1].Tones[1].Velocity := 77;
      end;
    end;
    Memory.Apply(AStep, Frame);
  end;

begin
  Memory := Default(TSectionHarmony);
  for Step := 0 to 4 do
  begin
    Play(Step, 36 + Step, 60 + Step);
    Check((Frame[0].Tones[0].Pitch = 36 + Step) and (Frame[1].Tones[0].Pitch = 60 + Step),
      'The downbeat replaced new material on the first statement');
  end;
  Play(5, 0, 65);
  Play(6, 42, 0);
  Play(7, 43, 67);
  Frame[1].Tones[0].Pitch := 72;
  Play(0, 41, 65);
  Check((Frame[0].Tones[0].Pitch = 36) and (Frame[1].Tones[0].Pitch = 60),
    'Lost the opening pitches on the return');
  Play(3, 40, 64);
  Check((Frame[0].Tones[0].Pitch = 39) and (Frame[1].Tones[0].Pitch = 63),
    'Lost an inner chord on the return');
  Previous := CopyChordFrame(Frame);
  Frame[1].Action := caHold;
  Frame[1].Tones[0].Velocity := 64;
  Memory.Apply(4, Frame);
  Check((Frame[1].Action = caHold) and (Length(Frame[1].Tones) = 2) and
    (Frame[1].Tones[0].Velocity = 64) and (Frame[1].Tones[1].Pitch = 71) and
    (Frame[1].Tones[1].Velocity > 0), 'Pitch recall must keep the new touch and leave tie validation intact');
  SanitizeChordFrameTransition(Frame, Previous);
  Check(Frame[1].Action = caAttack, 'Cannot hold across a changed chord');
  Play(5, 46, 70);
  Check((Frame[0].Tones[0].Pitch = 46) and (Frame[1].Tones[0].Pitch = 65),
    'Missing bass was inferred from the chord');
  Play(6, 37, 70);
  Check((Frame[0].Tones[0].Pitch = 42) and (Frame[1].Tones[0].Pitch = 70),
    'Independent bass change was lost');
  Play(7, 0, 0);
  Check((Frame[0].Action = caRest) and (Frame[1].Action = caRest),
    'A return must not fill a new rest');
  Play(7, 35, 60);
  Check((Frame[0].Tones[0].Pitch = 43) and (Frame[1].Tones[0].Pitch = 67),
    'A later variation rewrote the first performance');
end;

procedure CheckGatedChords(const APin: Boolean);
var
  Starter: TInstrumentalStarter;
  Trace: TCaptured;
  Bus: TBusGraph;
  Player: TInstrumentalMusicStream;
  Options: TInstrumentalStreamOptions;
  Samples: TAudioSamples;
  Plan: TProductionPlan;
  Reader: TMusicDecisionReader;
  Chunk: TMusicDecisionChunk;
  Step, I, Frames, B: Integer;
  SelectedAttack, ExtraPulse: Boolean;
begin
  Starter := TInstrumentalStarter.Create;
  Trace := nil;
  Player := nil;
  Bus := nil;
  Reader := nil;
  try
    Options := DefaultInstrumentalStreamOptions(32000);
    Options.Seed := 2026;
    Options.TempoMicroseconds := 500000;
    Options.EnableProductionGraph := True;
    with Options.LearnedProduction do
    begin
      Valid := True;
      HasLearnedGroove := True;
      SourceBarCount := 16;
      TexWeights[Ord(ptkGatedPulse)] := 1;
      ArcWeights[Ord(pakPulse)] := 1;
      ArcTexCooccur[Ord(pakPulse), Ord(ptkGatedPulse)] := 1;
      TexTrans[Ord(ptkGatedPulse), Ord(ptkGatedPulse)] := 1;
      SetLength(DrumPatterns, 1);
      DrumPatterns[0].Weight := 1;
      DrumPatterns[0].KitUnknown := True;
      for I := 0 to 7 do DrumPatterns[0].ChordSteps[I] := 128;
      DrumPatterns[0].ChordSteps[0] := 96;
      DrumPatterns[0].ChordSteps[3] := 87;
    end;
    SetLength(Options.ProductionPins, 2);
    for B := 0 to 1 do
      with Options.ProductionPins[B] do
      begin
        BarIndex := B;
        ArcToken := 'arc_pulse';
        FeelToken := 'feel_steady';
        GroovePatternToken := 'gp_core_0';
        VoicingToken := 'voic_open_triad';
        if APin then TextureToken := 'tex_gated_pulse';
      end;
    Bus := Graph;
    Trace := TCaptured.Create(Starter);
    Player := TInstrumentalMusicStream.Create(Starter.Config, Starter.CopyRoles,
      Starter.CopyPercussion(8000), Bus, Options, Starter.ContextModel);
    Player.SetPerformedDecisionSink(Trace.Writer.Append);
    while Player.ReadSamples(511, Samples) do Continue;
    Plan := Player.CopyProductionPlan;
    Check((Length(Plan.Bars) >= 2) and (Plan.Bars[0].ArpStyle = pasGatedPad) and
      (Plan.Bars[0].GroovePatternIndex = 0), 'Expected the same gated pad with both pin settings');
    SelectedAttack := False;
    ExtraPulse := False;
    Trace.Writer.Seal;
    Trace.Storage.Position := 0;
    Reader := TMusicDecisionReader.Create(Trace.Storage);
    while Reader.TryNext(Chunk) do
    begin
      Frames := Chunk.StartFrame;
      for I := 0 to High(Chunk.Cells) do
      begin
        Step := Frames div 2000;
        { The first bar sustains the same notes up to the accent at
          step four. A groove pin alone cannot request a gated pad. }
        if (Step = 2) and (Chunk.Cells[I].Parts[1].Action = caAttack) then ExtraPulse := True;
        if (Step = 3) and (Chunk.Cells[I].Parts[1].Action = caAttack) then SelectedAttack := True;
        Inc(Frames, Chunk.Cells[I].FrameCount);
      end;
    end;
    Check(SelectedAttack, 'Lost the recorded offbeat chord attack');
    Check(ExtraPulse = APin, 'Automatic gated pad overrode a tie or suppressed the operator pulse');
  finally
    Reader.Free;
    Player.Free;
    Trace.Free;
    Bus.Free;
    Starter.Free;
  end;
end;

procedure CheckChordStrength;
var
  Starter: TInstrumentalStarter;
  Plain, Measured: TCaptured;
  A, B: TMusicDecisionReader;
  Base, Played: TMusicDecisionChunk;
  N, K, Peak, Power, Expected, Changed, Locked, Step: Integer;
  UnlockedFrame: Int64;

  procedure Perform(const ATrace: TCaptured; const AMeasured: Boolean);
  var
    Options: TInstrumentalStreamOptions;
    Bus: TBusGraph;
    Player: TInstrumentalMusicStream;
    Samples: TAudioSamples;
    Index: Integer;
  begin
    Options := DefaultInstrumentalStreamOptions(64000);
    Options.Seed := 2026;
    Options.TempoMicroseconds := 500000;
    Options.EnableProductionGraph := True;
    Options.OrchestrationConfig := DefaultProductionOrchestrationConfig;
    with Options.OrchestrationConfig do
    begin
      Enabled := True;
      DynamicMode := True;
      Corpus := MakeAuthoredOrchestrationCorpus(DefaultBassId, DefaultHarmId, DefaultLeadId, DefaultKit);
      Index := FindOrchestrationVoiceIndex(Corpus, DefaultHarmId);
      { Controlled band evidence for the same instrument and score. }
      Corpus.Voices[Index].AuthoredBoost := False;
      Corpus.Voices[Index].HarmTimbre.Valid := AMeasured;
      Corpus.Voices[Index].HarmTimbre.EnergyRms := 0.1;
    end;
    SetLength(Options.ProductionPins, 1);
    Options.ProductionPins[0].BarIndex := 0;
    Options.ProductionPins[0].HarmInstId := Options.OrchestrationConfig.DefaultHarmId;
    Bus := Graph;
    Player := nil;
    try
      Player := TInstrumentalMusicStream.Create(Starter.Config, Starter.CopyRoles,
        Starter.CopyPercussion(8000), Bus, Options, Starter.ContextModel);
      Player.SetPerformedDecisionSink(ATrace.Writer.Append);
      while Player.ReadSamples(317, Samples) do Continue;
      Check(Length(Player.CopyBarStartFrames) > 1, 'Expected more than one bar');
      UnlockedFrame := Player.CopyBarStartFrames[1];
      ATrace.Writer.Seal;
      ATrace.Storage.Position := 0;
    finally
      Player.Free;
      Bus.Free;
    end;
  end;

begin
  Starter := TInstrumentalStarter.Create;
  Plain := nil;
  Measured := nil;
  A := nil;
  B := nil;
  try
    Plain := TCaptured.Create(Starter);
    Measured := TCaptured.Create(Starter);
    Perform(Plain, False);
    Perform(Measured, True);
    A := TMusicDecisionReader.Create(Plain.Storage);
    B := TMusicDecisionReader.Create(Measured.Storage);
    Changed := 0;
    Locked := 0;
    while A.TryNext(Base) do
    begin
      Check(B.TryNext(Played) and (Base.StartFrame = Played.StartFrame) and
        (Length(Base.Cells) = Length(Played.Cells)), 'Harmony balance moved a cell');
      for Step := 0 to High(Base.Cells) do
      begin
        Expected := Base.Cells[Step].Expression[1].VelocityPercent;
        with Base.Cells[Step].Parts[1] do
          if (Action = caAttack) and (Length(Tones) > 1) then
          begin
            if Base.StartFrame < UnlockedFrame then Inc(Locked)
            else
            begin
              Power := 0;
              Peak := 0;
              for N := 0 to High(Tones) do
              begin
                Inc(Power, Sqr(Integer(Tones[N].Velocity)));
                Peak := Max(Peak, Tones[N].Velocity);
              end;
              Expected := Round(Expected * Peak / Sqrt(Power));
              Inc(Changed);
            end;
          end;
        Check(Played.Cells[Step].Expression[1].VelocityPercent = Expected,
          'Share one chord accent across the performed tones only on unlocked attacks');
        for K := 0 to High(Base.Cells[Step].Parts) do
          if K <> 1 then
            Check(Played.Cells[Step].Expression[K].VelocityPercent =
              Base.Cells[Step].Expression[K].VelocityPercent, 'Harmony changed another expression');
      end;
    end;
    Check((Changed > 0) and (Locked > 0) and not B.TryNext(Played), 'Exercise locked and automatic chords');
  finally
    B.Free;
    A.Free;
    Measured.Free;
    Plain.Free;
    Starter.Free;
  end;
end;

procedure CheckFillStrokes;
var
  LStarter: TInstrumentalStarter;
  LGraph: TBusGraph;
  LStream: TInstrumentalMusicStream;
  LOptions: TInstrumentalStreamOptions;
  LSamples: TAudioSamples;
  LLedger: TPhysicalDrumLedger;
  LPlan: TProductionPlan;
  LStarts: TInt64Array;
  B, H, LHits, LReplies: Integer;
begin
  LStarter := TInstrumentalStarter.Create;
  LGraph := nil;
  LStream := nil;
  try
    LGraph := Graph;
    LOptions := DefaultInstrumentalStreamOptions(256000);
    LOptions.Seed := 2026;
    LOptions.TempoMicroseconds := 500000;
    LOptions.SegmentCells := 8;
    LOptions.EnableProductionGraph := True;
    LOptions.EnablePhysicalDrums := True;
    LOptions.AcousticProfile.Valid := True;
    LOptions.AcousticProfile.DrumPresence01 := 0.9;
    { One main stroke in the fill, even if the production graph chooses
      a big turnaround. Do not pin the bar to obtain the test case. }
    with LOptions.LearnedProduction do
    begin
      Valid := True;
      SourceBarCount := 16;
      HasLearnedGroove := True;
      DrumBarDensity[0] := 1;
      DrumBarDensity[1] := 1;
      DrumStepProb[0, 0] := 1;
      DrumStepProb[1, 4] := 1;
      SetLength(DrumPatterns, 2);
      DrumPatterns[0].Weight := 0.75;
      DrumPatterns[0].Steps[0, 0] := 112;
      DrumPatterns[0].Steps[1, 4] := 100;
      DrumPatterns[0].HitCount := 2;
      DrumPatterns[1] := DrumPatterns[0];
      DrumPatterns[1].Weight := 0.25;
      DrumPatterns[1].IsFill := True;
      DrumPatterns[1].Steps[0, 3] := 80;
      DrumPatterns[1].HitCount := 3;
    end;
    LStream := TInstrumentalMusicStream.Create(LStarter.Config, LStarter.CopyRoles,
      LStarter.CopyPercussion(8000), LGraph, LOptions, LStarter.ContextModel);
    while LStream.ReadSamples(511, LSamples) do Continue;
    LPlan := LStream.CopyProductionPlan;
    LStarts := LStream.CopyBarStartFrames;
    LLedger := LStream.CopyPhysicalDrumLedger;
    LReplies := 0;
    for B := 0 to High(LPlan.Bars) - 1 do
      if (LPlan.Bars[B].GroovePatternIndex = 1) and
         (LPlan.Bars[B].DrumPhrase in [dprFillLight, dprFillBig]) then
      begin
        LHits := 0;
        for H := 0 to LLedger.Count - 1 do
          if (LLedger.Hits[H].Frame >= LStarts[B]) and (LLedger.Hits[H].Frame < LStarts[B + 1]) and
             (LLedger.Hits[H].Piece in [pkSnare, pkTom]) then Inc(LHits);
        Check(LHits <= 1, 'Physical player doubled a learned fill');
        Inc(LReplies, LHits);
      end;
    Check(LReplies > 0, 'Expected a fill reply on the physical kit');
  finally
    LStream.Free;
    LGraph.Free;
    LStarter.Free;
  end;
end;

procedure CheckCymbalScore;
var
  LStarter: TInstrumentalStarter;
  LGraph: TBusGraph;
  LStream: TInstrumentalMusicStream;
  LOptions: TInstrumentalStreamOptions;
  LSamples: TAudioSamples;
  LLedger: TPhysicalDrumLedger;
  LCaptured: TCaptured;
  LReader: TMusicDecisionReader;
  LChunk: TMusicDecisionChunk;
  LKeys: set of Byte;
  LShort: TPhysicalDrumLedger;
  I, H, LKey, LDelayed: Integer;
  LFrame: Int64;
begin
  LStarter := TInstrumentalStarter.Create;
  LGraph := nil;
  LStream := nil;
  LCaptured := nil;
  LReader := nil;
  try
    LGraph := Graph;
    LCaptured := TCaptured.Create(LStarter);
    LOptions := DefaultInstrumentalStreamOptions(128000);
    LOptions.Seed := 2026;
    LOptions.TempoMicroseconds := 500000;
    LOptions.SegmentCells := 8;
    LOptions.EnableProductionGraph := True;
    LOptions.EnablePhysicalDrums := True;
    { Authored probabilities exercise all four Graph 4 cymbal choices. }
    LOptions.AcousticProfile.Valid := True;
    LOptions.AcousticProfile.DrumPresence01 := 0.9;
    LOptions.AcousticProfile.CymbalWash01 := 0.65;
    LOptions.AcousticProfile.DrumMicroJitter01 := 0.65;
    with LOptions.LearnedProduction do
    begin
      Valid := True;
      HasLearnedGroove := True;
      for I := 0 to 7 do
      begin
        DrumStepProb[2, I] := 0.9;
        DrumStepVel[2, I] := 0.5;
      end;
      DrumBarDensity[2] := 7.2;
      DrumBarDensity[1] := 2;
      DrumBarDensity[0] := 2;
      DrumStepProb[0, 0] := 1;
      DrumStepProb[0, 4] := 1;
      DrumStepProb[1, 2] := 1;
      DrumStepProb[1, 6] := 1;
    end;
    LStream := TInstrumentalMusicStream.Create(LStarter.Config, LStarter.CopyRoles,
      LStarter.CopyPercussion(8000), LGraph, LOptions, LStarter.ContextModel);
    LStream.SetPerformedDecisionSink(LCaptured.Writer.Append);
    while LStream.ReadSamples(511, LSamples) do Continue;
    Check(LStream.RhythmLatticeBarsSolved = 8, 'Cymbal fixture requires eight solved bars');
    LLedger := LStream.CopyPhysicalDrumLedger;
    LCaptured.Writer.Seal;
    LCaptured.Storage.Position := 0;
    LReader := TMusicDecisionReader.Create(LCaptured.Storage);
    LKeys := [];
    H := 0;
    LDelayed := 0;
    while LReader.TryNext(LChunk) do
    begin
      LFrame := LChunk.StartFrame;
      for I := 0 to High(LChunk.Cells) do
      begin
        with LChunk.Cells[I].Parts[5] do
          if Action = caAttack then
          begin
            { Here the unscaled velocity tiers independently identify the
              intended token. Production replay must use the actual key. }
            case Tones[0].Velocity of
              1..78: LKey := 42;
              79..96: LKey := 51;
              97..114: LKey := 46;
            else
              LKey := 49;
            end;
            Check(Tones[0].Pitch = LKey, 'Performed cymbal key lost in journal');
            LKeys := LKeys + [Byte(LKey)];
            while (H < LLedger.Count) and
              not (LLedger.Hits[H].Piece in [pkClosedHat, pkOpenHat, pkRide]) do Inc(H);
            Check((H < LLedger.Count) and (LLedger.Hits[H].MidiNote = LKey),
              'Physical cymbal differs from performed journal');
            if LChunk.Cells[I].Gates[5].Timing.DelayFrames > 0 then Inc(LDelayed);
            Check(LLedger.Hits[H].Frame = LFrame + LChunk.Cells[I].Gates[5].Timing.DelayFrames,
              'Physical cymbal played off the saved clock');
            Inc(H);
          end;
        Inc(LFrame, LChunk.Cells[I].FrameCount);
      end;
    end;
    Check(LDelayed > 0, 'Expected at least one delayed cymbal');
    Check(LKeys = [42, 46, 49, 51], 'Exercise hats, crash and ride');
    while H < LLedger.Count do
    begin
      Check(not (LLedger.Hits[H].Piece in [pkClosedHat, pkOpenHat, pkRide]), 'Unscored cymbal');
      Inc(H);
    end;

    { The same plan with only short tails measured. Keep the strike
      clock even when a crash becomes a closed hi-hat. }
    FreeAndNil(LStream);
    FreeAndNil(LGraph);
    LGraph := Graph;
    for I := 0 to 7 do LOptions.LearnedProduction.HatDecayProb[I] := 0.5;
    LStream := TInstrumentalMusicStream.Create(LStarter.Config, LStarter.CopyRoles,
      LStarter.CopyPercussion(8000), LGraph, LOptions, LStarter.ContextModel);
    while LStream.ReadSamples(317, LSamples) do Continue;
    LShort := LStream.CopyPhysicalDrumLedger;
    Check(LShort.Count = LLedger.Count, 'Decay changed the drum count');
    for I := 0 to LLedger.Count - 1 do
    begin
      Check(LLedger.Hits[I].Frame = LShort.Hits[I].Frame, 'Decay moved a strike');
      if LLedger.Hits[I].Piece in [pkClosedHat, pkOpenHat, pkRide] then
        Check((LShort.Hits[I].Piece = pkClosedHat) and (LShort.Hits[I].MidiNote = 42),
          'Short evidence must reach the physical performer')
      else
        Check(LLedger.Hits[I].MidiNote = LShort.Hits[I].MidiNote, 'Decay changed another drum');
    end;
  finally
    LReader.Free;
    LStream.Free;
    LCaptured.Free;
    LGraph.Free;
    LStarter.Free;
  end;
end;

procedure CheckThemeHold(const ASingle: Boolean; const AWithReply: Boolean = False;
  const ASecondBreak: Boolean = False);
var
  LStarter: TInstrumentalStarter;
  LGraph: TBusGraph;
  LStream: TInstrumentalMusicStream;
  LOptions: TInstrumentalStreamOptions;
  LSamples: TAudioSamples;
  LCaptured: TCaptured;
  LReader: TMusicDecisionReader;
  LChunk: TMusicDecisionChunk;
  I, J, LAttacks, LRoot, LLast, LAnswer: Integer;
  LTied: Boolean;
begin
  LStarter := TInstrumentalStarter.Create;
  LGraph := nil;
  LStream := nil;
  LCaptured := nil;
  LReader := nil;
  try
    LGraph := Graph;
    LCaptured := TCaptured.Create(LStarter);
    LOptions := DefaultInstrumentalStreamOptions(128000);
    LOptions.Seed := 18;
    LOptions.EnableProductionGraph := True;
    LOptions.EnablePhysicalStrings := True;
    LOptions.OrchestrationConfig.DefaultLeadId := 'fuzz-guitar';
    SetLength(LOptions.PhrasePins, 1);
    LOptions.PhrasePins[0].RoleToken := 'phr_learned_motif';
    if ASecondBreak then
    begin
      LOptions.Seed := 5;
      LOptions.PhrasePins[0].DensityToken := 'cd_sparse_sing';
    end
    else LOptions.PhrasePins[0].DensityToken := 'cd_lyrical_hook';
    LOptions.LearnedMotifs.Valid := True;
    if ASingle then LOptions.LearnedMotifs.MeanPhraseSteps := 4;
    SetLength(LOptions.LearnedMotifs.Motifs, 2);
    { The triplet leads into a tie, then a rest. In the sparse case
      a second break exposes two attacks in the last four steps. }
    for J := 0 to 1 do
      with LOptions.LearnedMotifs.Motifs[J] do
      begin
        Weight := 0.5;
        ExampleCount := 1;
        Examples[0].SourceId := 'test';
        for I := 0 to 15 do
        begin
          if not (I in [0..4, 8..13]) or (ASecondBreak and (I in [8..11])) then Continue;
          Action[I] := lmsAttack;
          Accent[I] := 80;
          RelSemitone[I] := -6 + (I mod 3) * 3;
          { A high reply makes a fresh local transposition audible. }
          if ASecondBreak and (I >= 12) then Inc(RelSemitone[I], 15);
          ExprFlags[I] := CLgfMoving;
          SubCount[I] := 1;
          if I = 4 then
          begin
            Action[I] := lmsHold;
            Continue;
          end;
          Include(Examples[0].Lead.Known, I);
          Examples[0].Lead.Pitch[I] := 60 + RelSemitone[I];
        end;
        SubCount[3] := 3;
        SubDelta1[3] := 2;
        SubDelta2[3] := 5;
        { A different occurrence represents this motif. The selected
          one starts later, has an unmeasured attack, and a colored tie. }
        Touches[0][0].ToneHz[1] := 870;
        Touches[1][0].ToneHz[1] := 880;
        Touches[3][1].EntryPermille := 250;
        Touches[4][0].ToneHz[1] := 890;
        SetLength(Examples[0].TouchSteps, 16);
        for I := 0 to 4 do
          if I <> 1 then
          begin
            Examples[0].TouchSteps[I].Action := Action[I];
            Examples[0].TouchSteps[I].SubCount := SubCount[I];
            Examples[0].TouchSteps[I].SubDelta1 := SubDelta1[I];
            Examples[0].TouchSteps[I].SubDelta2 := SubDelta2[I];
            Examples[0].TouchSteps[I].Touches[0].ToneHz[1] := 500 + I;
          end;
        Examples[0].TouchSteps[3].Touches[1].EntryPermille := 400;
        if AWithReply then Examples[0].Lead.BackingBreaks := [0..2];
        if ASecondBreak then Examples[0].Lead.BackingBreaks := [0..2, 12, 13];
        if not ASingle then
          with Examples[0].Recurrence do
          begin
            Lag := 2;
            Role := 2;
            Matches := 10;
            LeadMatches := 10;
          end;
      end;
    LStream := TInstrumentalMusicStream.Create(LStarter.Config, LStarter.CopyRoles,
      LStarter.CopyPercussion(8000), LGraph, LOptions, LStarter.ContextModel);
    LStream.SetPerformedDecisionSink(LCaptured.Writer.Append);
    with LStream.CopyPhrasePlan.Phrases[0] do
    begin
      if ASecondBreak then
        Check((Reply.BreakSteps = [0..2, 12, 13]) and
          (ThemeLine.Played = [0..4, 12, 13]) and not Reply.Linked, 'Second independent break')
      else
      begin
        if AWithReply then
          Check((Reply.BreakSteps = [0..2]) and (ThemeLine.Example = Reply.SourceIndex),
            'Backing break and passage must use the same example');
        Check((RegisterShift < 0) and (ThemeLine.Played = [0..4, 8..13]), 'Missing low theme');
      end;
      Check(ThemeLine.SinglePassage = ASingle, 'Wrong origin for the two-bar line');
    end;
    while (LStream.Position < 32000) and LStream.ReadSamples(317, LSamples) do Continue;
    LCaptured.Writer.Seal;
    LCaptured.Storage.Position := 0;
    LReader := TMusicDecisionReader.Create(LCaptured.Storage);
    LAttacks := 0;
    LRoot := 0;
    LLast := 0;
    LTied := False;
    LAnswer := 0;
    while LReader.TryNext(LChunk) do
      for I := 0 to High(LChunk.Cells) do
        with LChunk.Cells[I].Parts[2] do
        begin
          if LChunk.StartFrame >= 32000 then Continue;
          if LChunk.StartFrame >= 16000 then
          begin
            if Action = caAttack then
            begin
              if ASecondBreak then
              begin
                Check(Tones[0].Pitch = LRoot + 15 + 3 * LAnswer,
                  'Second break changed key');
                Check((LChunk.Cells[I].Parts[0].Action = caRest) and
                  (LChunk.Cells[I].Parts[1].Action = caRest), 'Backing leaked into second break');
              end;
              Inc(LAnswer);
            end;
            Continue;
          end;
          if (LAttacks = 6) and not LTied then
          begin
            Check((Action = caHold) and (Tones[0].Pitch = LLast),
              'The last triplet note must continue into the hold');
            Check(LChunk.Cells[I].Gates[2].ToneHz[1] = 504, 'Tie borrowed the representative tone');
            LTied := True;
            Break;
          end;
          if Action <> caAttack then Continue;
          Inc(LAttacks);
          LLast := Tones[0].Pitch;
          case LAttacks of
            1:
              begin
                LRoot := LLast;
                Check(LChunk.Cells[I].Gates[2].ToneHz[1] = 500, 'Theme lost the selected attack');
              end;
            2:
              begin
                Check((LLast - LRoot - 3) mod 12 = 0, 'Flattened the low note');
                Check(not HasMusicTone(LChunk.Cells[I].Gates[2].ToneHz), 'Filled an unknown attack');
              end;
            5: Check(LChunk.StartFrame = 6800, 'Triplet borrowed the representative clock');
            6: Check((LLast - LRoot - 5) mod 12 = 0, 'Changed the triplet ending');
          end;
        end;
    Check(LTied, 'No tie after the triplet');
    if AWithReply and not ASecondBreak then
      Check(LRoot = 52, 'The continuation transposed the exposed E3');
    if ASecondBreak then Check(LAnswer = 2, 'Lost a late attack')
    else Check(LAnswer = 6, 'The bank average cut off the second bar');
  finally
    LReader.Free;
    LStream.Free;
    LCaptured.Free;
    LGraph.Free;
    LStarter.Free;
  end;
end;

procedure CheckJoinedLead;
const
  CStart: array[0..8] of Integer = (0, 500, 1400, 2000, 2666, 3332, 4000, 5200, 6000);
var
  LStarter: TInstrumentalStarter;
  LGraph: TBusGraph;
  LStream: TInstrumentalMusicStream;
  LOptions: TInstrumentalStreamOptions;
  LSamples: TAudioSamples;
  LLedgers: TPhysicalRoleLedgers;
  LCaptured: TCaptured;
  LReader: TMusicDecisionReader;
  LChunk: TMusicDecisionChunk;
  I, J, LAttacks, LJoined, LHolds, LTimed: Integer;
  LRejected: Boolean;

  function RequiredVersion(const ABase: Integer): Integer;
  var
    Part: Integer;
  begin
    Result := ABase;
    for Part := 0 to High(LChunk.Cells[I].Gates) do
      with LChunk.Cells[I].Gates[Part].Timing do
        if (DelayFrames <> 0) or (StrumStepFrames <> 0) then
        begin
          Inc(LTimed);
          Exit(MusicDecisionTimingVersion);
        end;
  end;

begin
  LStarter := TInstrumentalStarter.Create;
  LGraph := nil;
  LStream := nil;
  LCaptured := nil;
  LReader := nil;
  try
    LGraph := Graph;
    LCaptured := TCaptured.Create(LStarter);
    LOptions := DefaultInstrumentalStreamOptions(32000);
    LOptions.Seed := 2026;
    LOptions.TempoMicroseconds := 500000;
    LOptions.SegmentCells := 8;
    LOptions.EnableProductionGraph := True;
    LOptions.EnablePhysicalStrings := True;
    LOptions.OrchestrationConfig.DefaultLeadId := 'fuzz-guitar';
    SetLength(LOptions.PhrasePins, 1);
    LOptions.PhrasePins[0].RoleToken := 'phr_learned_motif';
    LOptions.PhrasePins[0].DensityToken := 'cd_driving_peak';
    LOptions.LearnedMotifs.Valid := True;
    SetLength(LOptions.LearnedMotifs.Motifs, 1);
    with LOptions.LearnedMotifs.Motifs[0] do
    begin
      Weight := 1.0;
      for I := 0 to 15 do
      begin
        Action[I] := lmsAttack;
        Accent[I] := 80;
        RelSemitone[I] := (I mod 3) * 2;
        ExprFlags[I] := CLgfMoving;
        SubCount[I] := 1;
      end;
      { A joined pair, an independent pair, and a joined triplet. }
      SubCount[2] := 2;
      SubDelta1[2] := 2;
      ExprFlags[2] := CLgfMoving or CLgfLegato;
      SubCount[4] := 2;
      SubDelta1[4] := 2;
      SubCount[6] := 3;
      SubDelta1[6] := 2;
      SubDelta2[6] := -1;
      ExprFlags[6] := CLgfMoving or CLgfLegato;
      { In the next two triplets the hand changes just once. }
      for I := 0 to 1 do
      begin
        SubCount[I] := 3;
        SubDelta1[I] := 2;
        SubDelta2[I] := 1;
      end;
      for I := 0 to 2 do
      begin
        Touches[0][I].ToneHz[1] := 450 + 100 * I;
        Touches[0][I].AccentPercent := 70 + 30 * I;
      end;
      Touches[0][1].PitchCents[0] := -30;
      Touches[0][1].PitchCents[2] := 30;
      Touches[0][1].EntryPermille := 250;
      Touches[0][2].EntryPermille := 700;
      Touches[2][1].EntryPermille := 600;
      { Ask at the head, across a one-semitone approach and across a
        six-semitone leap. Only the adjacent approach should survive. }
      ExprFlags[0] := CLgfMoving or CLgfJoinSecond or CLgfJoinFirst;
      ExprFlags[1] := CLgfMoving or CLgfJoinThird or CLgfJoinFirst;
      ExprFlags[3] := CLgfMoving or CLgfJoinFirst;
      Action[8] := lmsHold;
      RelSemitone[8] := RelSemitone[7];
      Touches[8][0].ToneHz[1] := 670;
    end;
    LStream := TInstrumentalMusicStream.Create(LStarter.Config, LStarter.CopyRoles,
      LStarter.CopyPercussion(8000), LGraph, LOptions, LStarter.ContextModel);
    LStream.SetPerformedDecisionSink(LCaptured.Writer.Append);
    while LStream.ReadSamples(317, LSamples) do Continue;
    LLedgers := LStream.CopyPhysicalRoleLedgers;
    LCaptured.Writer.Seal;
    LCaptured.Storage.Position := 0;
    LReader := TMusicDecisionReader.Create(LCaptured.Storage);
    LAttacks := 0;
    LJoined := 0;
    LHolds := 0;
    LTimed := 0;
    while LReader.TryNext(LChunk) do
      for I := 0 to High(LChunk.Cells) do
      begin
        for J := 0 to High(LChunk.Cells[I].Gates) do
          if J <> 2 then Check(not LChunk.Cells[I].Gates[J].JoinPrevious, 'Join escaped the lead');
        if (LChunk.Cells[I].Parts[2].Action = caHold) and HasMusicTone(LChunk.Cells[I].Gates[2].ToneHz) then
        begin
          Inc(LHolds);
          Check((LChunk.Version = RequiredVersion(MusicDecisionHeldToneVersion)) and (LChunk.StartFrame = 16000) and
            (LChunk.Cells[I].Gates[2].ToneHz[1] = 670), 'Held tone lost its performed step');
          with LLedgers[2].Notes[LAttacks - 1].Request do
            Check((Length(HeldTones) = 1) and (HeldTones[0].StartFrame = 16000) and
              (HeldTones[0].ToneHz[1] = 670), 'Saved and played sustain disagree');
        end;
        if LChunk.Cells[I].Parts[2].Action <> caAttack then Continue;
        Check((LAttacks < LLedgers[2].Count) and
          (LLedgers[2].Notes[LAttacks].Request.JoinPrevious = LChunk.Cells[I].Gates[2].JoinPrevious),
          'Saved and played joins disagree');
        Inc(LAttacks);
        { At 8 kHz, the opening steps occupy 2000 frames apiece. }
        if LAttacks <= Length(CStart) - 1 then
        begin
          Check(LChunk.Cells[I].FrameCount = CStart[LAttacks] - CStart[LAttacks - 1],
            'Wrong performed length at attack ' + IntToStr(LAttacks));
          Check(LLedgers[2].Notes[LAttacks - 1].Request.StartFrame = CStart[LAttacks - 1],
            'Physical entry moved at attack ' + IntToStr(LAttacks));
        end;
        if LAttacks <= 6 then
          Check(LChunk.Cells[I].Gates[2].JoinPrevious = (LAttacks in [2, 4, 6]),
            'Mixed triplet joined the wrong attack');
        if LAttacks <= 3 then
        begin
          if LAttacks = 2 then
            Check((LChunk.Version = RequiredVersion(MusicDecisionPitchVersion)) and
              (LChunk.Cells[I].Gates[2].PitchCents[0] = -30) and
              (LLedgers[2].Notes[1].Request.PitchCents[2] = 30), 'Lost pitch on pending attack')
          else
            Check((LChunk.Version = RequiredVersion(MusicDecisionToneVersion)) and
              not HasMusicPitchMotion(LLedgers[2].Notes[LAttacks-1].Request.PitchCents),
              'Pitch leaked to a different note');
          Check((LChunk.Version >= MusicDecisionToneVersion) and
            (LChunk.Cells[I].Gates[2].ToneHz[1] = 350 + LAttacks * 100) and
            (LLedgers[2].Notes[LAttacks - 1].Request.ToneHz[1] = 350 + LAttacks * 100),
            'Tone did not reach the performed note and ledger together');
          if LAttacks > 1 then
            Check(LLedgers[2].Notes[LAttacks - 1].Request.Velocity01 >
              LLedgers[2].Notes[LAttacks - 2].Request.Velocity01, 'Measured crescendo became a fixed accent');
          if LChunk.Cells[I].Gates[2].JoinPrevious then Inc(LJoined);
          Continue;
        end;
        if not LChunk.Cells[I].Gates[2].JoinPrevious then
        begin
          Check(LChunk.Version = RequiredVersion(MusicDecisionGateVersion), 'Wrong unmarked attack version');
          Continue;
        end;
        Inc(LJoined);
        Check(LChunk.Version = RequiredVersion(MusicDecisionJoinVersion), 'Join record version');
        LChunk.Version := MusicDecisionGateVersion;
        LRejected := False;
        try ValidateMusicDecisionChunk(LChunk);
        except on EAudio do LRejected := True; end;
        Check(LRejected, 'Old record silently discarded a join');
      end;
    Check(LTimed > 0, 'Lost all timing across the performed parts');
    Check(LHolds = 1, 'Expected one tone change during a hold');
    Check((LJoined = 6) and (LAttacks = LLedgers[2].Count),
      'Expected six connected continuations, got ' + IntToStr(LJoined));
  finally
    LReader.Free;
    LStream.Free;
    LCaptured.Free;
    LGraph.Free;
    LStarter.Free;
  end;
end;

procedure CheckPhysicalReleases(const AGate, ABlock: Integer);
var
  LStarter: TInstrumentalStarter;
  LGraph: TBusGraph;
  LStream: TInstrumentalMusicStream;
  LCapture: TGateCapture;
  LOptions: TInstrumentalStreamOptions;
  LExpression: TMusicalExpressions;
  LSamples: TAudioSamples;
  LLedgers: TPhysicalRoleLedgers;
  LRendered: TPhysicalRoleRenderResult;
  I: Integer;
begin
  LStarter := Starter;
  LGraph := Graph;
  LCapture := TGateCapture.Create;
  LStream := nil;
  try
    LOptions := DefaultInstrumentalStreamOptions(64000);
    LOptions.SegmentCells := 15;
    LOptions.EnablePhysicalStrings := True;
    LOptions.OrchestrationConfig.DefaultLeadId := 'fuzz-guitar';
    SetLength(LExpression, 6);
    for I := 0 to High(LExpression) do
      LExpression[I] := DefaultMusicalExpression;
    { Exercise both known shortened guitar gates and a neutral guitar
      sharing the same journal with an articulated bass. }
    LExpression[0].GatePercent := 75;
    LExpression[2].GatePercent := AGate;
    LStream := TInstrumentalMusicStream.Create(LStarter.Config, LStarter.CopyRoles,
      LStarter.CopyPercussion(8000), LGraph, LOptions, LStarter.ContextModel,
      LCapture.Logical, nil, nil, nil, nil, LExpression);
    LStream.SetPerformedDecisionSink(LCapture.Played);
    while LStream.ReadSamples(ABlock, LSamples) do
      Continue;
    LLedgers := LStream.CopyPhysicalRoleLedgers;
    Check(LCapture.Crossed, 'Expected a held guitar note across stream prefixes');
    Check((Length(LCapture.Gates) > 1) and (LLedgers[2].Count = Length(LCapture.Gates)) and
      (Length(LCapture.Performed) = LLedgers[2].Count), 'A hold must not pick the string again');
    for I := 0 to LLedgers[2].Count - 1 do
    begin
      Check(LLedgers[2].Notes[I].Request.StartFrame = LCapture.Starts[I], 'Guitar onset');
      if AGate = 100 then
      begin
        Check((LCapture.Gates[I].Mode = mgUnspecified) and
          (LCapture.Performed[I].Mode = mgUnspecified), 'Neutral attack acquired a gate');
        Check(LLedgers[2].Notes[I].Request.EndFrame = LCapture.Ends[I],
          'Neutral release must follow the last hold');
        Continue;
      end;
      Check(LLedgers[2].Notes[I].Request.EndFrame =
        LCapture.Starts[I] + LCapture.Gates[I].GateFrames,
        Format('Guitar release %d expected %d got %d', [I,
          LCapture.Starts[I] + LCapture.Gates[I].GateFrames, LLedgers[2].Notes[I].Request.EndFrame]));
      Check((LCapture.Performed[I].Mode = mgSustained) and
        (LCapture.Performed[I].GateFrames = LCapture.Gates[I].GateFrames) and
        (LCapture.Performed[I].SpanFrames = LCapture.Gates[I].SpanFrames),
        'Performed score must retain the exact attack span, including its holds');
    end;
    RenderPhysicalRoleStem(LLedgers[2], 8000, LOptions.MusicFrames, pqtDraft,
      DefaultAcousticProfile, 0, 2026, LRendered);
    Check(LRendered.Active and (LRendered.PeakLevel > 0), 'Silent physical lead');
  finally
    LStream.Free;
    LCapture.Free;
    LGraph.Free;
    LStarter.Free;
  end;
end;

procedure Run(const AEnergy: Boolean = False; const AArticulation: Boolean = False);
var
  LStarter: TInstrumentalStarter;
  LGraph: TBusGraph;
  LStream: TInstrumentalMusicStream;
  LCaptured: TCaptured;
  LOptions: TInstrumentalStreamOptions;
  LBadOptions: TInstrumentalStreamOptions;
  LOriginal, LReplay, LChanged, LBlock: TBusSampleBlocks;
  LSamples: TAudioSamples;
  LBytes, LBadBytes: TAudioBytes;
  LChunk: TMusicDecisionChunk;
  LHash: String;
  LAt, I, J: Integer;
  LEqual, LDifferent, LRejected: Boolean;
  LForm: TMusicForm;
  LExpression: TMusicalExpressions;
begin
  LStarter := Starter;
  LGraph := Graph;
  LCaptured := TCaptured.Create(LStarter);
  LCaptured.Energy := AEnergy;
  LStream := nil;
  LOptions := DefaultInstrumentalStreamOptions(72017);
  LOptions.TailFrames := 800;
  LOptions.TempoMicroseconds := 500003;
  LOptions.SegmentCells := 15;
  LForm := nil;
  LExpression := nil;
  if AArticulation then
  begin
    SetLength(LExpression, 6);
    for I := 0 to High(LExpression) do
    begin
      LExpression[I] := DefaultMusicalExpression;
      LExpression[I].GatePercent := 75;
    end;
  end;
  if AEnergy then
  begin
    LOptions.MusicFrames := 72000;
    LOptions.SegmentCells := 12;
    SetLength(LForm, 3);
    for I := 0 to 2 do
    begin
      LForm[I].Section := 'Energy';
      LForm[I].Name := 'Section ' + IntToStr(I);
      LForm[I].Cells := 12;
      LForm[I].RepeatFrom := -1;
    end;
    LForm[0].EnergyOffset := -50;
    LForm[1].EnergyOffset := 50;
  end;
  try
    LStream := TInstrumentalMusicStream.Create(LStarter.Config, LStarter.CopyRoles,
      LStarter.CopyPercussion(8000), LGraph, LOptions, LStarter.ContextModel,
      LCaptured.Capture, LForm, nil, nil, nil, LExpression);
    SetLength(LOriginal, 7);
    for I := 0 to 6 do SetLength(LOriginal[I], LStream.FrameCount * 2);
    LAt := 0;
    while LStream.ReadOutputs(511, [6, 0, 1, 2, 3, 4, 5], LSamples, LBlock) do
    begin
      AddBlock(LOriginal, LBlock, LAt);
      Inc(LAt, Length(LSamples));
    end;
    Check((LStream.State = issCompleted) and (LCaptured.Writer.FrameCount = LOptions.MusicFrames) and
      (LCaptured.Writer.CellCount = LStream.TotalCells) and (LCaptured.Chunks = 3),
      'Actual WFC performance saves bounded decisions and its partial final cell');
    Check(LCaptured.Holds > 0, 'Actual continuation holds survive chunk boundaries');
    LChunk := LStream.CopyLastDecisions;
    if AEnergy and not AArticulation then
      Check((LChunk.Version = MusicDecisionExpressionVersion) and
        (LChunk.Cells[0].Expression[0].VelocityPercent = 100),
        'The last section records its own neutral performance after soft and strong sections');
    if AArticulation then
    begin
      Check((LChunk.Version = MusicDecisionGateVersion) and
        (LStream.MaximumQueuedCells <= LOptions.ArticulationLookaheadCells),
        'Shortened performance retains V3 gates with bounded committed lookahead');
      if not AEnergy then
        Check(LStream.MaximumQueuedCells > LOptions.SegmentCells,
          'The real generated hold requires and uses another committed prefix');
    end;
    LChunk.Cells[0].FrameCount := 1;
    Check(LStream.CopyLastDecisions.Cells[0].FrameCount <> 1,
      'Public stream chunk copies are detached');
    LHash := LCaptured.Writer.Seal;
    LBytes := LCaptured.Storage.Snapshot;
    Check(Sha256Bytes(LBytes) = LHash, 'Actual WFC journal digest binds all accepted decisions');
    LReplay := Replay(LBytes, LStarter, LOptions, False);
    LChanged := Replay(LBytes, LStarter, LOptions, True);
    for I := 0 to 6 do
    begin
      LEqual := True;
      LDifferent := False;
      for J := 0 to High(LOriginal[I]) do
      begin
        if LOriginal[I][J] <> LReplay[I][J] then LEqual := False;
        if LOriginal[I][J] <> LChanged[I][J] then LDifferent := True;
      end;
      Check(LEqual, 'Master and each actual part replay exactly across different pull sizes');
      if I <= 1 then Check(LDifferent, 'Changed bass instrument changes bass and master')
      else Check(not LDifferent, 'Unedited part PCM remains exact');
    end;
    Check(Sha256Bytes(LBytes) = LHash, 'Sound edits never mutate retained graph/score decisions');
    LBadOptions := LOptions;
    Dec(LBadOptions.MusicFrames);
    LRejected := False;
    try LReplay := Replay(LBytes, LStarter, LBadOptions, False);
    except on EAudio do LRejected := True; end;
    Check(LRejected, 'A changed declared music extent cannot silently truncate saved notes');
    LBadBytes := Copy(LBytes, 0, Length(LBytes) - 1);
    LRejected := False;
    try LReplay := Replay(LBadBytes, LStarter, LOptions, False);
    except on Exception do LRejected := True; end;
    Check(LRejected, 'Truncated saved decisions fail instead of completing a shorter performance');
    FreeAndNil(LStream);
    LGraph.Free;
    LGraph := Graph;
    LCaptured.Abort := True;
    LStream := TInstrumentalMusicStream.Create(LStarter.Config, LStarter.CopyRoles,
      LStarter.CopyPercussion(8000), LGraph, LOptions, LStarter.ContextModel,
      LCaptured.Capture, LForm, nil, nil, nil, LExpression);
    LRejected := False;
    try LStream.ReadOutputs(511, [], LSamples, LBlock);
    except on EAudio do LRejected := True; end;
    Check(LRejected and (LStream.State = issFailed) and (LStream.Position = 0) and
      (Length(LSamples) = 0) and (Length(LBlock) = 0),
      'Capture rejection publishes no failed PCM or completed performance');
    WriteLn('PASS instrumental decisions: ', Checks, ' checks');
  finally
    LStream.Free;
    LCaptured.Free;
    LGraph.Free;
    LStarter.Free;
  end;
end;

begin
  try
    CheckBassSustains;
    CheckCymbalScore;
    CheckChordStrength;
    CheckSectionHarmony;
    CheckGatedChords(False);
    CheckGatedChords(True);
    CheckFillStrokes;
    CheckLearnedSplits(rsmTriplet3);
    CheckLearnedSplits(rsmTripletOffbeat);
    CheckLearnedSplits(rsmSextuplet6);
    CheckLearnedSplits(rsmOffbeatSkank);
    CheckLearnedSplits(rsmStraight16);
    CheckLearnedSplits(rsmGallop);
    CheckLearnedSplits(rsmTripletOffbeat, True);
    CheckLearnedSplits(rsmGallop, True);
    CheckJoinedLead;
    CheckThemeHold(False);
    CheckThemeHold(True);
    CheckThemeHold(True, True);
    CheckThemeHold(True, True, True);
    CheckPhysicalReleases(75, 511);
    CheckPhysicalReleases(100, 317);
    Run; Run(True); Run(False, True); Run(True, True);
  except
    on E: Exception do
    begin
      WriteLn(E.ClassName, ': ', E.Message);
      ExitCode := 1;
    end;
  end;
end.
