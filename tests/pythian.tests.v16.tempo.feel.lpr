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
program pythian.tests.v16.tempo.feel;

{$mode delphi}
{$H+}

uses
  SysUtils,
  Math,
  fpjson,
  pythian.audio,
  pythian.bus,
  pythian.chord,
  pythian.music.stream,
  pythian.music.pattern,
  pythian.pitch.track,
  pythian.music.decisions,
  pythian.music.proposal,
  pythian.acoustic.profile,
  pythian.wfc.style.learner,
  pythian.wfc.production,
  pythian.wfc.instrumental.starter,
  pythian.wfc.instrumental.stream,
  pythian.tools.studio.style.json;

procedure Require(const ACondition: Boolean; const AMessage: String);
begin
  if not ACondition then
  begin
    WriteLn('FAIL: ', AMessage);
    Halt(1);
  end;
end;

function MakeGraph(const ARate: Integer): TBusGraph;
var
  LSettings: array[0..6] of TBusSettings;
  I: Integer;
begin
  for I := 0 to 6 do
  begin
    LSettings[I] := DefaultBusSettings;
    LSettings[I].Gain := 0.22;
  end;
  LSettings[6].Gain := 1.0;
  Result := TBusGraph.Create(ARate, LSettings);
  for I := 0 to 5 do
    Result.AddSend(I, 6, stPostFader, 1.0, 0.0);
end;

function MakeStarter: TInstrumentalStarter;
var
  LPattern: TPitchPattern;
  I: Integer;
begin
  LPattern := nil;
  SetLength(LPattern, 8);
  for I := 0 to High(LPattern) do
  begin
    LPattern[I] := Default(TPitchPatternCell);
    LPattern[I].Kind := pskPitch;
    LPattern[I].Note := 57 + (I div 2) * 2;
    LPattern[I].Velocity := 88;
    LPattern[I].Attack := (I mod 2) = 0;
  end;
  Result := TInstrumentalStarter.Create(0, False, LPattern);
end;

function MakeSyntheticTempoClip: TAudioClip;
const
  CSr = 24000;
var
  LSamples: TAudioSamples;
  LBar, LBeat, LStart, LLen, K, I: Integer;
  LPos, LBeatSec, LFreq, LEnv, LT: Double;
begin
  { 8 bars at ~120 BPM base (16 seconds):
    Bars 0..3 = straight 120 BPM (0.500s per beat: low kick on beats 0,2; bright snare on 1,3)
    Bars 4..7 = slower 104 BPM half-time (~0.577s per beat: heavy kick on beat 0; booming hit on beat 2) }
  SetLength(LSamples, CSr * 16);
  for I := 0 to High(LSamples) do LSamples[I] := 0.0;

  LPos := 0.0;
  for LBar := 0 to 7 do
  begin
    if LBar < 4 then LBeatSec := 0.500
    else LBeatSec := 0.577;
    for LBeat := 0 to 3 do
    begin
      LStart := Round(LPos * CSr);
      if LBar < 4 then
      begin
        if (LBeat = 0) or (LBeat = 2) then LFreq := 65.0
        else LFreq := 190.0;
        LLen := Round(0.11 * CSr);
        for K := 0 to LLen - 1 do
          if LStart + K < Length(LSamples) then
          begin
            LT := K / Double(CSr);
            LEnv := Exp(-LT * 24.0);
            LSamples[LStart + K] := LSamples[LStart + K] + Single(0.75 * LEnv * Sin(2.0 * Pi * LFreq * LT));
          end;
      end
      else
      begin
        if (LBeat = 0) or (LBeat = 2) then
        begin
          if LBeat = 0 then LFreq := 58.0 else LFreq := 180.0;
          LLen := Round(0.16 * CSr);
          for K := 0 to LLen - 1 do
            if LStart + K < Length(LSamples) then
            begin
              LT := K / Double(CSr);
              LEnv := Exp(-LT * 16.0);
              LSamples[LStart + K] := LSamples[LStart + K] + Single(0.85 * LEnv * Sin(2.0 * Pi * LFreq * LT));
            end;
        end;
      end;
      LPos := LPos + LBeatSec;
    end;
  end;
  Result := TAudioClip.Create(CSr, 1, LSamples);
end;

procedure TestBarTempoMeasurement;
var
  LClip: TAudioClip;
  LObs: TBarTempoObservations;
  I: Integer;
  LAvgEarly, LAvgLate, LHalfEarly, LHalfLate: Double;
begin
  LClip := MakeSyntheticTempoClip;
  try
    LObs := MeasureBarTempoObservations(LClip, 500000, 8);
    Require(Length(LObs) = 8, 'MeasureBarTempoObservations must return requested bar count');
    LAvgEarly := 0.0;
    LAvgLate := 0.0;
    LHalfEarly := 0.0;
    LHalfLate := 0.0;
    for I := 0 to 7 do
    begin
      Require((LObs[I].TempoRatio >= 0.72) and (LObs[I].TempoRatio <= 1.38),
        'Measured tempo ratio must stay within musical bounds');
      if I <= 2 then
      begin
        LAvgEarly := LAvgEarly + LObs[I].TempoRatio;
        LHalfEarly := LHalfEarly + LObs[I].HalfTimeRatio;
      end
      else if I >= 5 then
      begin
        LAvgLate := LAvgLate + LObs[I].TempoRatio;
        LHalfLate := LHalfLate + LObs[I].HalfTimeRatio;
      end;
    end;
    LAvgEarly := LAvgEarly / 3.0;
    LAvgLate := LAvgLate / 3.0;
    LHalfEarly := LHalfEarly / 3.0;
    LHalfLate := LHalfLate / 3.0;
    WriteLn(Format('DSP BarTempo: early=%.3f (half=%.3f), late=%.3f (half=%.3f)',
      [LAvgEarly, LHalfEarly, LAvgLate, LHalfLate]));
    Require(LAvgEarly > LAvgLate + 0.05,
      'Per-bar DSP tempo detector must distinguish 120 BPM bars from 104 BPM bars');
    Require(LHalfLate > LHalfEarly,
      'Half-time pulse detector must score higher on half-time bars than straight bars');
  finally
    LClip.Free;
  end;
end;

function MakeTestLearnedCorpus(const AHeavyHalfTime: Boolean): TLearnedProductionCorpus;
var
  LGrid: TProposedMusicalGrid;
  LProf: TAcousticProfile;
  LObs: TBarTempoObservations;
  I, S, C: Integer;
begin
  LGrid := Default(TProposedMusicalGrid);
  LGrid.TempoMicroseconds := 500000;
  SetLength(LGrid.Frames, 16 * 8);
  SetLength(LGrid.Known, 16 * 8);
  SetLength(LGrid.Drums, 16 * 8);
  SetLength(LObs, 16);
  for I := 0 to 15 do
  begin
    LObs[I].Confidence := 0.85;
    if AHeavyHalfTime then
    begin
      if I in [0, 1] then begin LObs[I].TempoRatio := 0.90; LObs[I].HalfTimeRatio := 0.35; LObs[I].DoubleTimeRatio := 0.10; end
      else if I in [4, 5, 6, 7] then begin LObs[I].TempoRatio := 0.88; LObs[I].HalfTimeRatio := 0.72; LObs[I].DoubleTimeRatio := 0.08; end
      else if I in [10, 11] then begin LObs[I].TempoRatio := 1.11; LObs[I].HalfTimeRatio := 0.12; LObs[I].DoubleTimeRatio := 0.25; end
      else if I = 15 then begin LObs[I].TempoRatio := 0.86; LObs[I].HalfTimeRatio := 0.40; LObs[I].DoubleTimeRatio := 0.05; end
      else begin LObs[I].TempoRatio := 1.00; LObs[I].HalfTimeRatio := 0.20; LObs[I].DoubleTimeRatio := 0.15; end;
    end
    else
    begin
      if I in [8, 9, 10, 11] then begin LObs[I].TempoRatio := 1.12; LObs[I].HalfTimeRatio := 0.08; LObs[I].DoubleTimeRatio := 0.68; end
      else begin LObs[I].TempoRatio := 1.00; LObs[I].HalfTimeRatio := 0.12; LObs[I].DoubleTimeRatio := 0.22; end;
    end;
    for S := 0 to 7 do
    begin
      C := I * 8 + S;
      LGrid.Known[C] := True;
      SetLength(LGrid.Frames[C], 3);
      { Bass }
      if S in [0, 3, 4] then LGrid.Frames[C][0].Action := caAttack
      else LGrid.Frames[C][0].Action := caHold;
      SetLength(LGrid.Frames[C][0].Tones, 1);
      LGrid.Frames[C][0].Tones[0].Pitch := 40 + (I mod 4) * 2;
      LGrid.Frames[C][0].Tones[0].Velocity := 92;
      { Harmony }
      if (S = 0) or ((not AHeavyHalfTime) and (S = 4)) or ((I in [8..11]) and (S in [3, 6])) then
      begin
        LGrid.Frames[C][1].Action := caAttack;
        SetLength(LGrid.Frames[C][1].Tones, 3);
        LGrid.Frames[C][1].Tones[0].Pitch := 48 + (I mod 4) * 2;
        LGrid.Frames[C][1].Tones[0].Velocity := 88 + Ord((I >= 4) and (I <= 11)) * 18;
        LGrid.Frames[C][1].Tones[1].Pitch := 55 + (I mod 4) * 2;
        LGrid.Frames[C][1].Tones[1].Velocity := 84 + Ord((I >= 4) and (I <= 11)) * 18;
        LGrid.Frames[C][1].Tones[2].Pitch := 60 + (I mod 4) * 2;
        LGrid.Frames[C][1].Tones[2].Velocity := 80 + Ord((I >= 4) and (I <= 11)) * 18;
      end
      else
        LGrid.Frames[C][1].Action := caRest;
      { Lead }
      if S in [0, 2, 5] then
      begin
        LGrid.Frames[C][2].Action := caAttack;
        SetLength(LGrid.Frames[C][2].Tones, 1);
        LGrid.Frames[C][2].Tones[0].Pitch := 64 + (S mod 5);
        LGrid.Frames[C][2].Tones[0].Velocity := 96;
      end
      else
        LGrid.Frames[C][2].Action := caRest;
      { Drums }
      LGrid.Drums[C][0] := IfThen((S = 0) or ((S = 3) and (I >= 2)), 104, 0);
      if AHeavyHalfTime and (I in [4..7]) then
        LGrid.Drums[C][1] := IfThen(S = 4, 112, 0)
      else
        LGrid.Drums[C][1] := IfThen((S = 2) or (S = 6), 106, 0);
      LGrid.Drums[C][2] := IfThen((S and 1) = 0, 76, 0);
    end;
  end;
  LProf := DefaultAcousticProfile;
  LProf.Valid := True;
  LProf.TimbreFamily := atfRockGuitar;
  LProf.Grit01 := 0.65;
  LProf.GuitarFuzz01 := 0.78;
  LProf.DrumPresence01 := 0.70;
  LProf.SubBeatDrive01 := 0.50;
  Result := LearnProductionCorpusFromGrid(LGrid, LProf, 'test-stoner', LObs, 500000);
end;

procedure TestLearnerJsonBlendAnd3PassPlan;
var
  LC1, LC2, LDec, LLegacy, LBlend: TLearnedProductionCorpus;
  LJson, LLegacyJson: TJSONObject;
  LProf: TAcousticProfile;
  LPlan1, LPlan2, LPinned: TProductionPlan;
  LPins: TProductionBarPins;
  I, LFeelChanges: Integer;
  LMaxBarJump, LJump: Double;
begin
  LC1 := MakeTestLearnedCorpus(True);
  LC2 := MakeTestLearnedCorpus(False);
  Require(LC1.Valid and LC1.HasLearnedTempoFeel, 'Corpus must mark HasLearnedTempoFeel=True');
  Require(LC1.HasLearnedGroove, 'Corpus must mark HasLearnedGroove=True');
  Require(LC1.DrumStepProb[0, 0] > 0.80, 'Aligned downbeat step 0 must capture primary kick anchor');
  Require(LC1.BassStepProb[0] > 0.80, 'Aligned downbeat step 0 must capture primary bass attack');
  Require(LC1.TempoSpreadRatio > 0.08, 'Corpus must record non-trivial tempo spread');
  Require(LC1.ObservedMinTempoRatio < 0.92, 'Corpus must record slower min tempo ratio');
  Require(LC1.ObservedMaxTempoRatio > 1.05, 'Corpus must record faster max tempo ratio');
  Require(LC1.FeelWeights[SL_FEEL_HALFTIME] > 0.05, 'Stoner corpus must learn halftime feel weight');
  Require(LC2.FeelWeights[SL_FEEL_DOUBLETIME] > 0.05, 'Fast corpus must learn doubletime feel weight');

  { JSON round-trip }
  LJson := EncodeLearnedProductionCorpus(LC1);
  try
    LDec := DecodeLearnedProductionCorpus(LJson);
    Require(LDec.Valid and LDec.HasLearnedTempoFeel and LDec.HasLearnedGroove,
      'JSON round-trip must preserve HasLearnedTempoFeel and HasLearnedGroove');
    Require(Abs(LDec.DrumStepProb[0, 0] - LC1.DrumStepProb[0, 0]) < 0.002, 'JSON round-trip drum_step_prob');
    Require(Abs(LDec.BassStepProb[0] - LC1.BassStepProb[0]) < 0.002, 'JSON round-trip bass_step_prob');
    Require(Abs(LDec.TempoSpreadRatio - LC1.TempoSpreadRatio) < 0.002, 'JSON round-trip tempo_spread_ratio');
    Require(Abs(LDec.FeelWeights[SL_FEEL_HALFTIME] - LC1.FeelWeights[SL_FEEL_HALFTIME]) < 0.002,
      'JSON round-trip feel_weights');
    { Backward compatibility: strip v16 feel + groove fields and verify safe decode }
    LLegacyJson := TJSONObject(LJson.Clone);
    try
      LLegacyJson.Delete('has_learned_tempo_feel');
      LLegacyJson.Delete('feel_weights');
      LLegacyJson.Delete('feel_trans');
      LLegacyJson.Delete('has_learned_groove');
      LLegacyJson.Delete('drum_step_prob');
      LLegacy := DecodeLearnedProductionCorpus(LLegacyJson);
      Require(LLegacy.Valid and (not LLegacy.HasLearnedTempoFeel) and (not LLegacy.HasLearnedGroove),
        'Pre-v16 JSON without feel/groove fields must decode cleanly');
    finally
      LLegacyJson.Free;
    end;
  finally
    LJson.Free;
  end;

  { Multi-donor blending }
  LBlend := BlendProductionCorpora([LC1, LC2], [60.0, 40.0]);
  Require(LBlend.Valid and LBlend.HasLearnedTempoFeel and LBlend.HasLearnedGroove,
    'Blended corpus must preserve learned tempo feel and learned groove matrix');
  Require((LBlend.FeelWeights[SL_FEEL_HALFTIME] > 0.02) and (LBlend.FeelWeights[SL_FEEL_DOUBLETIME] > 0.02),
    'Blended corpus must combine both halftime and doubletime donors');
  WriteLn('Blended Corpus: ', SummarizeLearnedProductionCorpus(LBlend));

  { 3-pass Graph 2 solve + deterministic replay }
  LProf := DefaultAcousticProfile;
  LProf.Valid := True;
  LProf.TimbreFamily := atfRockGuitar;
  LProf.Grit01 := 0.65;
  LProf.GuitarFuzz01 := 0.78;
  LProf.DrumPresence01 := 0.70;
  LPlan1 := SolveWfcProductionPlan(16, LProf, 4242, nil, LC1);
  LPlan2 := SolveWfcProductionPlan(16, LProf, 4242, nil, LC1);
  Require(LPlan1.Solved and (Length(LPlan1.Bars) = 16), '3-pass Graph 2 must solve 16 bars');
  Require(WfcProductionPassCount = 3, 'WfcProductionPassCount must be 3');
  Require(LPlan1.HasTempoVariation, 'Corpus with tempo spread must enable HasTempoVariation');
  Require(LPlan1.MinTempoScale < LPlan1.MaxTempoScale - 0.05, 'Solved plan must carry tempo scale spread');
  Require(LPlan1.FeelSummary = LPlan2.FeelSummary, '3-pass Graph 2 feel solve must be deterministic');
  LFeelChanges := 0;
  LMaxBarJump := 0.0;
  for I := 0 to 15 do
  begin
    Require((LPlan1.Bars[I].Feel = LPlan2.Bars[I].Feel) and
            (Abs(LPlan1.Bars[I].TempoScaleStart - LPlan2.Bars[I].TempoScaleStart) < 1e-6),
      'Per-bar feel & tempo scale must replay deterministically');
    if I < 15 then
      Require(LPlan1.Bars[I].Feel <> pfkRitard,
        'Unpinned mid-song bars must never trigger feel_ritard');
    if I > 0 then
    begin
      if LPlan1.Bars[I].Feel <> LPlan1.Bars[I - 1].Feel then
        Inc(LFeelChanges);
      LJump := Abs(LPlan1.Bars[I].TempoScaleStart - LPlan1.Bars[I - 1].TempoScaleEnd);
      if LJump > LMaxBarJump then LMaxBarJump := LJump;
      if LPlan1.Bars[I].Feel = pfkRitard then
        Require(LJump <= 0.02, 'feel_ritard must begin seamlessly from previous bar ending tempo');
    end;
  end;
  Require(LFeelChanges <= 4,
    Format('Unpinned 16-bar plan must stay section-locked (<=4 feel shifts, got %d)', [LFeelChanges]));
  Require(LMaxBarJump <= 0.125,
    Format('Adjacent unpinned bars must not whiplash tempo (>12.5%% jump, got %.3f)', [LMaxBarJump]));
  WriteLn(Format('3-Pass Plan: scale %.3f..%.3f | shifts=%d | maxJump=%.3f | feels: %s',
    [LPlan1.MinTempoScale, LPlan1.MaxTempoScale, LFeelChanges, LMaxBarJump, LPlan1.FeelSummary]));

  { Explicit operator feel pinning }
  SetLength(LPins, 4);
  LPins[0].BarIndex := 2;  LPins[0].ArcToken := ''; LPins[0].TextureToken := ''; LPins[0].FeelToken := 'feel_halftime';
  LPins[1].BarIndex := 6;  LPins[1].ArcToken := ''; LPins[1].TextureToken := ''; LPins[1].FeelToken := 'feel_doubletime';
  LPins[2].BarIndex := 10; LPins[2].ArcToken := ''; LPins[2].TextureToken := ''; LPins[2].FeelToken := 'feel_breakdown';
  LPins[3].BarIndex := 15; LPins[3].ArcToken := ''; LPins[3].TextureToken := ''; LPins[3].FeelToken := 'feel_ritard';
  LPinned := SolveWfcProductionPlan(16, LProf, 4242, LPins, LC1);
  Require(LPinned.Solved, 'Pinned tempo_feel plan must solve cleanly');
  Require(LPinned.Bars[2].Feel = pfkHalfTime, 'Bar 2 must honor feel_halftime pin');
  Require(LPinned.Bars[6].Feel = pfkDoubleTime, 'Bar 6 must honor feel_doubletime pin');
  Require(LPinned.Bars[10].Feel = pfkBreakdown, 'Bar 10 must honor feel_breakdown pin');
  Require(LPinned.Bars[15].Feel = pfkRitard, 'Bar 15 must honor feel_ritard pin');
  Require(LPinned.Bars[15].TempoScaleEnd < LPinned.Bars[15].TempoScaleStart - 0.03,
    'feel_ritard must decelerate from TempoScaleStart to TempoScaleEnd');
  WriteLn('Pinned Plan Feels: ', LPinned.FeelSummary);
end;

type
  TDecisionCollector = class
  public
    TotalCells: Int64;
    TotalFrames: Int64;
    MinCellFrames: Int64;
    MaxCellFrames: Int64;
    procedure Sink(const AChunk: TMusicDecisionChunk);
  end;

procedure TDecisionCollector.Sink(const AChunk: TMusicDecisionChunk);
var
  I: Integer;
  LF: Int64;
begin
  for I := 0 to High(AChunk.Cells) do
  begin
    LF := AChunk.Cells[I].FrameCount;
    Require(LF > 0, 'Every variable-tempo decision cell must have FrameCount > 0');
    Inc(TotalCells);
    Inc(TotalFrames, LF);
    if (MinCellFrames = 0) or (LF < MinCellFrames) then MinCellFrames := LF;
    if LF > MaxCellFrames then MaxCellFrames := LF;
  end;
end;

procedure TestVariableTempoStreamAndReplay;
var
  LStarter1, LStarter2: TInstrumentalStarter;
  LGraph1, LGraph2: TBusGraph;
  LOpts: TInstrumentalStreamOptions;
  LStream1, LStream2: TInstrumentalMusicStream;
  LCol1, LCol2: TDecisionCollector;
  LBlock1, LBlock2: TAudioSamples;
  LTaps1, LTaps2: TBusSampleBlocks;
  LPins: TProductionBarPins;
  LFrames1, LFrames2: Int64;
  I: Integer;
  LPeak: Double;
begin
  LStarter1 := MakeStarter;
  LStarter2 := MakeStarter;
  LGraph1 := MakeGraph(8000);
  LGraph2 := MakeGraph(8000);
  LCol1 := TDecisionCollector.Create;
  LCol2 := TDecisionCollector.Create;
  LStream1 := nil;
  LStream2 := nil;
  try
    SetLength(LPins, 3);
    LPins[0].BarIndex := 2; LPins[0].ArcToken := 'arc_pulse'; LPins[0].TextureToken := 'tex_halftime_heavy'; LPins[0].FeelToken := 'feel_halftime';
    LPins[1].BarIndex := 6; LPins[1].ArcToken := 'arc_peak';  LPins[1].TextureToken := 'tex_power_riff';     LPins[1].FeelToken := 'feel_doubletime';
    LPins[2].BarIndex := 11; LPins[2].ArcToken := 'arc_resolve'; LPins[2].TextureToken := '';                LPins[2].FeelToken := 'feel_ritard';

    { 12 bars (~24s at 8 kHz => 192000 music frames) }
    LOpts := DefaultInstrumentalStreamOptions(192000);
    LOpts.TempoMicroseconds := 500000;
    LOpts.StepTicks := 240;
    LOpts.TicksPerQuarter := 480;
    LOpts.TailFrames := 400;
    LOpts.SegmentCells := 16;
    LOpts.Seed := 7777;
    LOpts.EnableProductionGraph := True;
    LOpts.AcousticProfile := DefaultAcousticProfile;
    LOpts.AcousticProfile.Valid := True;
    LOpts.AcousticProfile.TimbreFamily := atfRockGuitar;
    LOpts.AcousticProfile.Grit01 := 0.65;
    LOpts.AcousticProfile.GuitarFuzz01 := 0.78;
    LOpts.AcousticProfile.DrumPresence01 := 0.72;
    LOpts.LearnedProduction := MakeTestLearnedCorpus(True);
    LOpts.ProductionPins := LPins;

    LStream1 := TInstrumentalMusicStream.Create(LStarter1.Config, LStarter1.CopyRoles,
      LStarter1.CopyPercussion(8000), LGraph1, LOpts, LStarter1.ContextModel, LCol1.Sink);
    LStream2 := TInstrumentalMusicStream.Create(LStarter2.Config, LStarter2.CopyRoles,
      LStarter2.CopyPercussion(8000), LGraph2, LOpts, LStarter2.ContextModel, LCol2.Sink);

    LFrames1 := 0;
    LFrames2 := 0;
    LPeak := 0.0;
    while LStream1.ReadOutputs(2048, [6], LBlock1, LTaps1) do
    begin
      Require(LStream2.ReadOutputs(2048, [6], LBlock2, LTaps2), 'Replay stream ended early');
      Require(Length(LBlock1) = Length(LBlock2), 'Replay block lengths must match');
      for I := 0 to High(LBlock1) do
      begin
        Require(LBlock1[I] = LBlock2[I], 'Variable-tempo replay must be bit-exact');
        if Abs(LBlock1[I]) > LPeak then LPeak := Abs(LBlock1[I]);
      end;
      Inc(LFrames1, Length(LBlock1) div 2);
      Inc(LFrames2, Length(LBlock2) div 2);
    end;
    Require(not LStream2.ReadOutputs(2048, [6], LBlock2, LTaps2), 'Replay stream must finish together');
    Require(LStream1.State = issCompleted, 'Variable-tempo stream must complete cleanly');
    Require(LFrames1 = LStream1.FrameCount, 'Rendered frames must equal FrameCount');
    Require(LCol1.TotalFrames = LOpts.MusicFrames, 'Decision journal frames must equal exact MusicFrames');
    Require(LCol1.TotalCells = LStream1.TotalCells, 'Decision journal cells must equal TotalCells');
    Require(LCol1.MaxCellFrames > Round(LCol1.MinCellFrames * 1.15),
      'Variable-tempo stream must emit genuinely varying cell durations (>15% spread)');
    Require(LPeak > 0.001, 'Variable-tempo stream must produce audible signal');
    WriteLn(Format('Stream Variable-Tempo OK: cells=%d, frames=%d, cellFrames=%d..%d (%.1f%% spread), peak=%.4f',
      [LCol1.TotalCells, LCol1.TotalFrames, LCol1.MinCellFrames, LCol1.MaxCellFrames,
       100.0 * (LCol1.MaxCellFrames - LCol1.MinCellFrames) / Max(1, LCol1.MinCellFrames), LPeak]));
  finally
    LStream1.Free;
    LStream2.Free;
    LCol1.Free;
    LCol2.Free;
    LGraph1.Free;
    LGraph2.Free;
    LStarter1.Free;
    LStarter2.Free;
  end;
end;

begin
  TestBarTempoMeasurement;
  TestLearnerJsonBlendAnd3PassPlan;
  TestVariableTempoStreamAndReplay;
  WriteLn('PASS: pythian.tests.v16.tempo.feel');
end.
