(*
Copyright (c) 2026 mr-highball
SPDX-License-Identifier: LicenseRef-Pythian-NC-1.0
Pythian - noncommercial research and use with attribution.
Commercial use requires written permission. See LICENSE and NOTICE.md.
*)
program PythianSharedRiffTests;

{$mode delphi}
{$H+}

uses
  SysUtils, fpjson, pythian.audio, pythian.chord, pythian.bus,
  pythian.music.proposal, pythian.music.backing, pythian.music.decisions, pythian.acoustic.profile,
  pythian.phys.drum.render,
  pythian.wfc.entrance, pythian.wfc.style.learner, pythian.wfc.phrase, pythian.wfc.instrumental.starter,
  pythian.wfc.instrumental.stream, pythian.tools.studio.style.json,
  pythian.tools.studio.instrumental.settings,
  pythian.wfc.production, pythian.wfc.rhythm.lattice, wfc, pythian.music.directions, pythian.wfc.hook;

const
  CNotes: array[0..15] of Integer = (0, 0, 3, 5, 6, 5, 3, 0, 0, 3, 5, 3, 2, 0, -2, 0);

type
  TReplyCapture = class
    Kit: TPhysicalDrumLedger;
    Returns: THookSteps;
    Continued, Released: Boolean;
  end;

  TPerformance = class
    Lead: array[0..31] of Integer;
    CheckReturn, CheckReplyTie, Continued, Released: Boolean;
    ReplyPitch: Integer;
    Breaks: THookSteps;
    Intervals, ResolveDelta: array[0..15] of Integer;
    ExpectedReturns, PlayedReturns: THookSteps;
    Count: Integer;
    Together, KitAfter, Boundary, StepFrames: Integer;
    procedure ExpectPair(const AStep: Integer; const APair: TPitchPair);
    procedure Capture(const AChunk: TMusicDecisionChunk);
  end;

procedure Check(const AValue: Boolean; const AMessage: String);
begin
  if not AValue then
    raise Exception.Create(AMessage);
end;

type
  TKitObservation = (koMeasured, koUnknown, koHit, koFlat, koNoReentry, koNoSupport);

function MakeBank(const ATag: String; const APartners, ATonic: Integer;
  const AReturn: Boolean = False; const AGap: Boolean = False;
  const AChangingChords: Boolean = False; const AWithBreaks: Boolean = False;
  const ARotation: Integer = 0; const AWithPairs: Boolean = False;
  const AWithLink: Boolean = False;
  const AKit: TKitObservation = koMeasured; const AEntry: Integer = 0;
  const ACutHold: Boolean = False): TLearnedMotifBank;
var
  LGrid: TProposedMusicalGrid;
  LStep: Integer;
  LRole: Integer;
  LPitch: Integer;
begin
  LGrid := Default(TProposedMusicalGrid);
  if AReturn then SetLength(LGrid.Frames, 48) else SetLength(LGrid.Frames, 16);
  if AReturn then SetLength(LGrid.Drums, Length(LGrid.Frames));
  LGrid.SampleRate := 48000;
  LGrid.SourceId := ATag;
  if AEntry <> 0 then
  begin
    SetLength(LGrid.LeadGestures, Length(LGrid.Frames));
    SetLength(LGrid.LeadConnections, Length(LGrid.Frames));
    for LStep := 0 to High(LGrid.Frames) do
    begin
      LGrid.LeadConnections[LStep] := CLgfJoinFirst or CLgfJoinSecond;
      with LGrid.LeadGestures[LStep] do
      begin
        SubCount := 2;
        SubDelta1 := 2;
        Touches[0].ToneHz[1] := AEntry + LStep;
        Touches[1].ToneHz[1] := 1000 + LStep;
        Touches[1].EntryPermille := AEntry;
        if AEntry < 500 then Touches[0].AccentPercent := 125
        else Touches[0].AccentPercent := 75;
        Touches[1].AccentPercent := 200 - Touches[0].AccentPercent;
        Touches[0].PitchCents[1] := 20;
        Touches[0].PitchCents[4] := -20;
      end;
    end;
  end;
  if AWithPairs then SetLength(LGrid.LeadPairs, Length(LGrid.Frames));
  if AWithLink then
  begin
    SetLength(LGrid.Drums, Length(LGrid.Frames));
    SetLength(LGrid.LowBandLevels, Length(LGrid.Frames));
    SetLength(LGrid.Known, Length(LGrid.Frames));
    for LStep := 0 to High(LGrid.Frames) do
    begin
      LGrid.Known[LStep] := True;
      LGrid.LowBandLevels[LStep] := 100000;
      if LStep in [2..4] then LGrid.LowBandLevels[LStep] := 20000;
      if LStep in [8..10] then LGrid.LowBandLevels[LStep] := 30000;
      if LStep in [1, 5, 7, 11] then LGrid.Drums[LStep][LStep div 6] := 98;
    end;
    case AKit of
      koMeasured: ;
      koUnknown: LGrid.Known[7] := False;
      koHit: LGrid.Drums[4][1] := 70;
      koFlat: for LStep := 8 to 10 do LGrid.LowBandLevels[LStep] := 90000;
      koNoReentry: LGrid.Drums[11][1] := 0;
      koNoSupport: LGrid.Drums[1][0] := 0;
    end;
    SetLength(LGrid.ReplyLinks, Length(LGrid.Frames));
    with LGrid.ReplyLinks[2] do
    begin
      First := 2;
      Second := 8;
      Span := 3;
      LagFrames := 72345;
      Similarity1000 := 687;
    end;
  end;
  if AWithBreaks then
  begin
    SetLength(LGrid.BackingBreaks, Length(LGrid.Frames));
    for LStep := 0 to High(LGrid.Frames) do
      LGrid.BackingBreaks[LStep] := LStep in [2..4, 8..10];
  end;
  if AGap then
  begin
    SetLength(LGrid.Known, Length(LGrid.Frames));
    for LStep := 0 to High(LGrid.Known) do LGrid.Known[LStep] := LStep <> 3;
  end;
  LGrid.SourceOffset := Int64(1) shl 32;
  SetLength(LGrid.CellOffsets, Length(LGrid.Frames) + 1);
  for LStep := 0 to High(LGrid.CellOffsets) do
    LGrid.CellOffsets[LStep] := 113 + 12000 * LStep;
  for LStep := 0 to High(LGrid.Frames) do
  begin
    SetLength(LGrid.Frames[LStep], 3);
    if (LStep >= 16) and (LStep < 32) then Continue;
    if AReturn and (LStep mod 8 = 0) then LGrid.Drums[LStep][0] := 120;
    for LRole := 0 to 2 do
    begin
      LPitch := 36 + 12 * LRole + (ATonic + CNotes[(ARotation + LStep) mod 16] + 12 + 5 * (LStep div 32)) mod 12;
      if (LRole = 1) and ((APartners and RiffHarmony) = 0) then
        LPitch := 48
      else if (LRole = 2) and ((APartners and RiffLead) = 0) then
        LPitch := 60 + (LStep mod 3);
      { Move the harmony independently of a lead crossing an octave boundary.
        Using a fixed chord would give the two rendering paths identical input. }
      if AChangingChords then
        case LRole of
          0: LPitch := 36;
          1: LPitch := 48 + (LStep div 3) mod 4 * 2;
          2: LPitch := 70 + CNotes[LStep mod 16];
        end;
      if (LStep >= 32) and (LRole = 2) and ((APartners and RiffLead) = 0) then Continue;
      LGrid.Frames[LStep][LRole].Action := caAttack;
      SetLength(LGrid.Frames[LStep][LRole].Tones, 1);
      LGrid.Frames[LStep][LRole].Tones[0].Pitch := LPitch;
      if AWithPairs and (LRole = 2) and LGrid.BackingBreaks[LStep] then
      begin
        LGrid.LeadPairs[LStep][0].Lower := LPitch;
        LGrid.LeadPairs[LStep][0].Upper := LPitch + 3 + LStep mod 3;
        if LStep mod 16 = 3 then LGrid.LeadPairs[LStep][0].Approach := LPitch;
      end;
      LGrid.Frames[LStep][LRole].Tones[0].Velocity := 82 + LStep mod 16;
    end;
  end;
  if ACutHold then
  begin
    { The window cuts through a sounding note. A second hold follows
      a gap in the extracted voice, with another hold inside the run. }
    LGrid.Frames[0][2].Action := caHold;
    LGrid.Frames[3][2].Action := caRest;
    LGrid.Frames[3][2].Tones := nil;
    LGrid.Frames[4][2].Action := caHold;
    LGrid.Frames[5][2].Action := caHold;
  end;
  Result := LearnMotifBankFromGrid(LGrid, DefaultAcousticProfile, ATag);
end;

function TestLearningAndStorage: TLearnedMotifBank;
var
  LA: TLearnedStyleGraph;
  LB: TLearnedStyleGraph;
  LC: TLearnedStyleGraph;
  LSelected: TLearnedStyleGraph;
  LBank: TLearnedMotifBank;
  LJson: TJSONObject;
  LRow: TJSONObject;
  LStep: Integer;
  LRejected: Boolean;
begin
  LA := DefaultLearnedStyleGraph;
  LA.Valid := True;
  LA.MotifBank := MakeBank('A', RiffHarmony or RiffLead, 10);
  Check(Length(LA.MotifBank.Motifs) = 1, 'Constant chord-relative lead lost its moving riff');
  Check(LA.MotifBank.UnisonRiffRatio01 = 1, 'Every bass change is shared');
  LBank := MakeBank('transposed', RiffHarmony, 4);
  for LStep := 0 to 15 do
  begin
    Check(LA.MotifBank.Motifs[0].SharedRiff[LStep].Semitones = CNotes[LStep],
      'Pitch class wrap at step ' + IntToStr(LStep));
    Check(LBank.Motifs[0].SharedRiff[LStep].Semitones = CNotes[LStep],
      'Transposition changed the shared shape');
    Check(LBank.Motifs[0].SharedRiff[LStep].Partners = RiffHarmony,
      'Unrelated lead follows the bass');
  end;
  LB := DefaultLearnedStyleGraph;
  LB.Valid := True;
  LB.MotifBank := MakeBank('B', 0, 4);
  Check(LB.MotifBank.Valid and (LB.MotifBank.UnisonRiffRatio01 = 0),
    'Independent donor must contribute measured zero');
  SetLength(LA.Archetypes, 1);
  LA.Archetypes[0] := DefaultLearnedSongArchetype;
  LA.Archetypes[0].Weight := 1;
  LA.Archetypes[0].MedianTempoUs := 640000;
  LA.Profile.Valid := True;
  LA.Profile.Brightness01 := 0.25;
  LB.Profile.Valid := True;
  LB.Profile.Brightness01 := 0.75;
  LA.ProductionCorpus.Valid := True;
  LA.ProductionCorpus.HasLearnedGroove := True;
  LA.ProductionCorpus.DrumStepProb[0, 0] := 0.25;
  LB.ProductionCorpus.Valid := True;
  LB.ProductionCorpus.HasLearnedGroove := True;
  LB.ProductionCorpus.DrumStepProb[0, 0] := 0.75;
  EnrichDrumPossibilities(LA.ProductionCorpus, LB.ProductionCorpus, 50);
  EnrichDrumPossibilities(LA.ProductionCorpus, LB.ProductionCorpus, 50);
  Check((LA.ProductionCorpus.DrumStepProb[0, 0] = 0.25) and
    (LA.ProductionCorpus.DrumSuggestions[0, 0] = 0.375) and
    (LB.ProductionCorpus.DrumSuggestions[0, 0] = 0), 'Enrichment contaminated measurements or parents');
  LA.Archetypes[0].Profile := LA.Profile;
  LA.Archetypes[0].ProductionCorpus := CopyLearnedProductionCorpus(LA.ProductionCorpus);
  LA.Archetypes[0].MotifBank := CopyLearnedMotifBank(LA.MotifBank);
  LA.MotifBank := BlendMotifBanks([LA.MotifBank], [1.0]);
  with LA.MotifBank.Motifs[0] do
  begin
    SubCount[4] := 1;
    ExprFlags[4] := CLgfMoving;
    Touches[4][0].ToneHz[2] := 825;
  end;
  { Replay below checks one doubled note per step. Add a triplet only
    to the blend fixture, after saving the unaltered replay fixture. }
  LJson := EncodeLearnedMotifBank(LA.MotifBank);
  try
    Result := DecodeLearnedMotifBank(LJson);
  finally
    LJson.Free;
  end;
  with LA.MotifBank.Motifs[0] do
  begin
    SubCount[5] := 3;
    SubDelta1[5] := 2;
    SubDelta2[5] := -1;
    Touches[5][1].EntryPermille := 250;
    Touches[5][2].EntryPermille := 700;
    SubCount[6] := 2;
    SubDelta1[6] := 3;
    Touches[6][1].EntryPermille := 425;
    Touches[6][1].PitchCents[1] := 27;
    Touches[6][1].PitchCents[4] := -27;
  end;
  LC := BlendStyleGraphs([LA, LB], [50.0, 50.0], True);
  LJson := EncodeLearnedStyleGraph(LC);
  try
    LC := DecodeLearnedStyleGraph(LJson);
    Check(Abs(LC.ProductionCorpus.DrumSuggestions[0, 0] - 0.1875) < 1e-5,
      'Lost optional donor suggestion in saved blend');
  finally
    LJson.Free;
  end;
  LSelected := SelectSongArchetypeForSeed(LC, 42, 0);
  Check(LSelected.SelectedArchetypeTempoUs = 640000, 'Lost archetype clock');
  Check(Abs(LSelected.Profile.Brightness01 - 0.5) < 1e-5, 'Archetype replaced blended timbre');
  Check(Abs(LSelected.ProductionCorpus.DrumStepProb[0, 0] - 0.5) < 1e-5,
    'Archetype replaced blended groove');
  Check(Length(LSelected.MotifBank.Motifs) = 2, 'Archetype discarded a blend parent');
  Check((LSelected.MotifBank.Motifs[0].ExampleCount = 1) and
    (LSelected.MotifBank.Motifs[0].Examples[0].FirstFrame = (Int64(1) shl 32) + 113) and
    (LSelected.MotifBank.Motifs[0].Examples[0].EndFrame = (Int64(1) shl 32) + 192113) and
    (LSelected.MotifBank.Motifs[1].Examples[0].SourceId = 'B'), 'Source geometry lost');
  Check(LSelected.MotifBank.UnisonRiffRatio01 = 0.5, 'Equal blend did not survive reload');
  Check((LSelected.MotifBank.Motifs[0].Examples[0].Lead.BassMatches = [0..15]) and
    (LSelected.MotifBank.Motifs[1].Examples[0].Lead.BassMatches =
       LB.MotifBank.Motifs[0].Examples[0].Lead.BassMatches) and
    (LSelected.MotifBank.Motifs[1].Examples[0].Lead.BassMatches <> [0..15]),
    'A saved blend must keep bass matches with the observed example');
  Check((LSelected.MotifBank.Motifs[0].SourceTag = 'A') and
    (LSelected.MotifBank.Motifs[1].SourceTag = 'B') and
    (LSelected.MotifBank.Motifs[0].Weight = 0.5), 'Lost donor identity or mass');
  Check((LSelected.MotifBank.Motifs[0].SharedRiff[4].Semitones = 6) and
    (LSelected.MotifBank.Motifs[0].SharedRiff[4].Attacks = 3) and
    (LSelected.MotifBank.Motifs[1].SharedRiff[4].Partners = 0), 'Shared motion leaked across donors');
  Check((LSelected.MotifBank.Motifs[0].Touches[4][0].ToneHz[2] = 825) and
    (LSelected.MotifBank.Motifs[1].Touches[4][0].ToneHz[2] = 0),
    'Measured tone moved to the wrong donor in a saved blend');
  Check((LSelected.MotifBank.Motifs[0].Touches[5][1].EntryPermille = 250) and
    (LSelected.MotifBank.Motifs[0].Touches[5][2].EntryPermille = 700) and
    (LSelected.MotifBank.Motifs[1].Touches[5][1].EntryPermille = 0),
    'Measured timing moved to the wrong donor in a saved blend');
  Check((LSelected.MotifBank.Motifs[0].Touches[6][1].EntryPermille = 425) and
    (LSelected.MotifBank.Motifs[0].Touches[6][1].PitchCents[4] = -27) and
    (LSelected.MotifBank.Motifs[1].Touches[6][1].PitchCents[1] = 0),
    'Pitch movement lost its donor or attack');
  LBank := BlendMotifBanks([LC.MotifBank, LB.MotifBank, LA.MotifBank], [1.0, 1.0, 0.0]);
  Check(LBank.UnisonRiffRatio01 = 0.25, 'Weighted reblend or zero-weight exclusion failed');
  for LStep := 0 to High(LBank.Motifs) do
    Check(LBank.Motifs[LStep].ExampleCount = 1, 'Shared ancestor duplicated a source occurrence');

  LJson := EncodeLearnedMotifBank(LA.MotifBank);
  try
    LRow := LJson.Arrays['motifs'].Objects[0];
    Check((LRow.Arrays['lead_touches'].Arrays[4].Count = 4) and
      (LRow.Arrays['lead_touches'].Arrays[5].Count = 14), 'Optional timing changed older shapes');
    LRow.Arrays['lead_touches'].Arrays[6].Integers[18] := 28;
    LRejected := False;
    try
      DecodeLearnedMotifBank(LJson);
    except
      on EAudio do LRejected := True;
    end;
    Check(LRejected, 'Uncentered bend changed the tuning');
    LRow.Arrays['lead_touches'].Arrays[6].Integers[18] := -27;
    LRow.Arrays['lead_touches'].Arrays[5].Integers[12] := 455;
    LRow.Arrays['lead_touches'].Arrays[5].Integers[13] := 545;
    LRejected := False;
    try
      DecodeLearnedMotifBank(LJson);
    except
      on EAudio do LRejected := True;
    end;
    Check(LRejected, 'Collapsed middle note accepted');
    LRow.Arrays['lead_touches'].Arrays[5].Delete(13);
    LRow.Arrays['lead_touches'].Arrays[5].Delete(12);
    LBank := DecodeLearnedMotifBank(LJson);
    Check(LBank.Motifs[0].Touches[5][2].EntryPermille = 0, 'Older style invented an entry');
    LRow.Arrays['lead_touches'].Arrays[4].Integers[2] := 19;
    LRejected := False;
    try
      DecodeLearnedMotifBank(LJson);
    except
      on EAudio do LRejected := True;
    end;
    Check(LRejected, 'Invalid harmonic center accepted');
    LRow.Delete('lead_touches');
    LBank := DecodeLearnedMotifBank(LJson);
    Check(LBank.Motifs[0].Touches[4][0].ToneHz[2] = 0, 'Legacy style invented tone');
    LRow.Arrays['shared_riff'].Objects[0].Integers['step'] := 16;
    LRejected := False;
    try
      DecodeLearnedMotifBank(LJson);
    except
      on EAudio do
        LRejected := True;
    end;
    Check(LRejected, 'Invalid step accepted');
    LRow.Delete('shared_riff');
    LJson.Delete('unison_riff_ratio');
    LBank := DecodeLearnedMotifBank(LJson);
    Check((LBank.UnisonRiffRatio01 = 0) and (LBank.Motifs[0].SharedRiff[0].Partners = 0),
      'Missing evidence created a riff');
  finally
    LJson.Free;
  end;
end;

procedure TPerformance.ExpectPair(const AStep: Integer; const APair: TPitchPair);
begin
  Intervals[AStep] := APair.Upper - APair.Lower;
  if APair.ResolveTo <> 0 then
  begin
    Include(ExpectedReturns, AStep);
    ResolveDelta[AStep] := APair.ResolveTo - APair.Lower;
  end;
end;

procedure TPerformance.Capture(const AChunk: TMusicDecisionChunk);
var
  LFrame: TChordFrame;
begin
  if (Count >= 32) or ((Count >= 16) and not CheckReturn) then
    Exit;
  LFrame := AChunk.Cells[0].Parts;
  if CheckReplyTie then
  begin
    if AChunk.StartFrame div StepFrames = 4 then
      ReplyPitch := LFrame[2].Tones[0].Pitch;
    if AChunk.StartFrame div StepFrames = 5 then
    begin
      Check(LFrame[2].Action <> caAttack, 'Chord return invented another pick');
      if LFrame[2].Action = caHold then
      begin
        Check((ReplyPitch > 0) and (Length(LFrame[2].Tones) = 1) and
          (LFrame[2].Tones[0].Pitch = ReplyPitch), 'Tie lost the last reply pitch');
        Continued := True;
      end
      else Released := True;
      if AChunk.StartFrame = 5 * StepFrames then Inc(Count);
      Exit;
    end;
    if AChunk.StartFrame = 6 * StepFrames then
      Check(LFrame[2].Action = caAttack, 'The next written pick disappeared');
  end;
  { A kit subdivision is not a second melodic step. Still check that
    a held subdivision cannot restart the backing during a reply. }
  if (StepFrames > 0) and (AChunk.StartFrame < Count * StepFrames) then
  begin
    if (Count - 1) in Breaks then
      Check((LFrame[0].Action = caRest) and (LFrame[1].Action = caRest),
        'Subdivision filled a reply');
    if (Count - 1) in ExpectedReturns then
    begin
      Check((AChunk.StartFrame = Count * StepFrames - StepFrames div 2) and
        (LFrame[2].Action = caAttack) and (Length(LFrame[2].Tones) = 1) and
        (LFrame[2].Tones[0].Pitch = Lead[Count - 1] + ResolveDelta[Count - 1]),
        'Pair did not return to its measured member on the half step');
      Include(PlayedReturns, Count - 1);
    end;
    Exit;
  end;
  if StepFrames > 0 then Check(AChunk.StartFrame = Count * StepFrames, 'Moved step boundary');
  if Boundary > 0 then
  begin
    if (LFrame[3].Action = caAttack) or (LFrame[4].Action = caAttack) or
       (LFrame[5].Action = caAttack) then
    begin
      Check(Count >= Boundary, 'Played kit before guitar release');
      Inc(KitAfter);
    end;
    if Count mod 16 >= Boundary then
    begin
      Check(LFrame[2].Action = caRest, 'Played through a directed guitar rest');
      Inc(Count);
      Exit;
    end;
  end;
  Check((LFrame[2].Action <> caRest) and (Length(LFrame[2].Tones) > 0),
    'Missing lead at step ' + IntToStr(Count));
  Lead[Count] := LFrame[2].Tones[0].Pitch;
  if Intervals[Count mod 16] > 0 then
    Check((Length(LFrame[2].Tones) = 2) and
      (LFrame[2].Tones[1].Pitch - Lead[Count] = Intervals[Count mod 16]),
      'Lost interval in actual performance at step ' + IntToStr(Count))
  else if Count mod 16 in Breaks then
    Check(Length(LFrame[2].Tones) = 1, 'Unselected extra voice');
  if Count mod 16 in Breaks then
    Check((LFrame[0].Action = caRest) and (LFrame[1].Action = caRest) and
      (Length(LFrame[0].Tones) = 0) and (Length(LFrame[1].Tones) = 0),
      'Backing break overwritten in performance');
  if not CheckReturn and (LFrame[0].Action <> caRest) and (LFrame[1].Action <> caRest) then
  begin
    Check((LFrame[0].Tones[0].Pitch mod 12 = Lead[Count] mod 12) and
      (LFrame[1].Tones[0].Pitch mod 12 = Lead[Count] mod 12), 'Doubled pitches disagree');
    Inc(Together);
  end;
  Inc(Count);
end;

function Render(const ABank: TLearnedMotifBank; const ABlock: Integer;
  const AEnd: Integer = 0; const AReturn: Boolean = False;
  const AFollow: Boolean = True; const ABreakSeed: Integer = 0;
  const AReplySeed: Integer = 0; const AMode: TReplyMode = rmExplore;
  const ACollect: TReplyCapture = nil; const AExpectLink: Boolean = False): TAudioSamples;
var
  LStarter: TInstrumentalStarter;
  LOptions: TInstrumentalStreamOptions;
  LGraph: TBusGraph;
  LSettings: array[0..6] of TBusSettings;
  LStream: TInstrumentalMusicStream;
  LPlan: TPhrasePlan;
  LPerformance: TPerformance;
  LSamples: TAudioSamples;
  LAt: Integer;
  I: Integer;
begin
  LStarter := TInstrumentalStarter.Create;
  LGraph := nil;
  LStream := nil;
  LPerformance := TPerformance.Create;
  try
    for I := 0 to 6 do
      LSettings[I] := DefaultBusSettings;
    LGraph := TBusGraph.Create(8000, LSettings);
    for I := 0 to 5 do
      LGraph.AddSend(I, 6, stPostFader, 0.1, 0.0);
    if AReturn then LOptions := DefaultInstrumentalStreamOptions(72000)
    else LOptions := DefaultInstrumentalStreamOptions(40000);
    LOptions.Seed := 2026;
    LOptions.TempoMicroseconds := 500000;
    LOptions.SegmentCells := 8;
    LOptions.EnableProductionGraph := True;
    LOptions.HarmonicClashGuard := True;
    LOptions.LearnedMotifs := ABank;
    LOptions.EnablePhysicalDrums := ACollect <> nil;
    if AEnd > 0 then
    begin
      LOptions.Directions := DefaultCompositionDirections;
      LOptions.Directions.PhraseEndStep := AEnd;
      LOptions.Directions.WaitForGuitar := True;
      LPerformance.Boundary := AEnd;
      if AReturn then
      begin
        LOptions.Directions.ReturnBar := 3;
        LOptions.Directions.FollowContour := AFollow;
        { Isolate the transposition from the optional semitone clash filter. }
        LOptions.HarmonicClashGuard := False;
        LPerformance.CheckReturn := True;
      end;
    end;
    SetLength(LOptions.PhrasePins, 1);
    LOptions.PhrasePins[0].RoleToken := 'phr_learned_motif';
    LOptions.PhrasePins[0].DensityToken := 'cd_driving_peak';
    SetLength(LOptions.ProductionPins, 2);
    for I := 0 to 1 do
    begin
      LOptions.ProductionPins[I].BarIndex := I;
      LOptions.ProductionPins[I].ArcToken := 'arc_pulse';
      LOptions.ProductionPins[I].TextureToken := 'tex_eighth_drive';
      LOptions.ProductionPins[I].FeelToken := 'feel_steady';
    end;
    if ABreakSeed > 0 then
    begin
      LOptions.Directions.RequireBreaks := True;
      LOptions.Seed := ABreakSeed;
    end;
    if (ABreakSeed > 0) or (AReplySeed > 0) then
      LPerformance.StepFrames := 2000;  { 8 kHz at 120 bpm }
    if AReplySeed > 0 then
    begin
      LOptions.Seed := AReplySeed;
      LOptions.Directions.Replies := AMode;
    end;
    LStream := TInstrumentalMusicStream.Create(LStarter.Config, LStarter.CopyRoles,
      LStarter.CopyPercussion(8000), LGraph, LOptions, LStarter.ContextModel);
    LPlan := LStream.CopyPhrasePlan;
    Check(LPlan.Solved and (LPlan.Phrases[0].MotifSlot = 0) and
      (LPlan.Phrases[0].Role = prLearnedMotif), 'WFC did not select the mined slot');
    if ABreakSeed > 0 then
    begin
      LPerformance.Breaks := LStream.Opening.BreakSteps;
      for I := 0 to 15 do
        if I in LStream.Opening.PairSteps then
          LPerformance.ExpectPair(I, LStream.Opening.Contour.Pairs[I][0]);
      Check(LPerformance.Breaks <> [], 'Stream dropped the solved breaks');
    end;
    if AReplySeed > 0 then
      with LPlan.Phrases[0].Reply do
      begin
        Check(not LPlan.Phrases[0].PlaysHook and (Offered = [2..4, 8..10]),
          'Ordinary motif lost its observed replies');
        if AMode = rmThrough then
          Check(BreakSteps = [], 'Forced backing release')
        else Check(BreakSteps = Offered, 'Missing measured reply');
        Check((PairSteps <> []) = (AMode = rmExplore), 'Reply voicing mismatch');
        if Linked then Check(KitChoice, 'Kit evidence lost during stream setup');
        Check(Linked = AExpectLink, 'Unexpected linked reply choice');
        LPerformance.Breaks := BreakSteps;
        LPerformance.CheckReplyTie := (4 in BreakSteps) and (ABank.Motifs[0].Action[5] = lmsHold);
        for I := 0 to 15 do
          if I in PairSteps then
            LPerformance.ExpectPair(I, Contour.Pairs[I][0]);
      end;
    LStream.SetPerformedDecisionSink(LPerformance.Capture);
    Result := nil;
    while LStream.ReadSamples(ABlock, LSamples) do
    begin
      LAt := Length(Result);
      SetLength(Result, LAt + Length(LSamples));
      for I := 0 to High(LSamples) do
        Result[LAt + I] := LSamples[I];
    end;
    if (ABreakSeed > 0) or (AReplySeed > 0) then
    begin
      Check(LPerformance.Count = 16, 'Incomplete break performance');
      if ACollect <> nil then
      begin
        ACollect.Kit := LStream.CopyPhysicalDrumLedger;
        ACollect.Returns := LPerformance.PlayedReturns;
        ACollect.Continued := LPerformance.Continued;
        ACollect.Released := LPerformance.Released;
      end;
      Check(LPerformance.PlayedReturns = LPerformance.ExpectedReturns,
        'Missed a selected return to a single pitch');
      if (AReplySeed > 0) and (AMode <> rmThrough) then
        for I := 1 to 15 do
          if (I in LPerformance.Breaks) and (I - 1 in LPerformance.Breaks) then
          begin
            if AExpectLink and (I in [9..10]) then
              Check(LPerformance.Lead[I] = LPerformance.Lead[I-6], 'Linked response changed key')
            else
              Check(LPerformance.Lead[I] - LPerformance.Lead[I-1] = CNotes[I] - CNotes[I-1],
                'Silent chord retuned the reply at step ' + IntToStr(I));
          end;
      if AExpectLink then
        Check((LPerformance.Lead[8] = LPerformance.Lead[2]) and
          (LPerformance.PlayedReturns = [2,8]), 'Lost a linked attack across segment boundary');
      Exit;
    end;
    if AReturn then
    begin
      Check(Length(LPlan.Phrases) >= 2, 'No return phrase');
      Check((LPerformance.Count = 32) and LPlan.Phrases[1].PlaysHook and
        LPlan.Phrases[1].ReturnPinned, 'Stream lost a required return');
      if AFollow then
      begin
        Check(LStream.Opening.Contour.Known <> [], 'No selected contour');
        for I := 1 to AEnd - 1 do
          if (I <> LStream.Opening.Split) and (I in LStream.Opening.Contour.Known) and
             ((I - 1) in LStream.Opening.Contour.Known) then
            Check((LPerformance.Lead[I] - LPerformance.Lead[I-1] -
              Integer(LStream.Opening.Contour.Pitch[I]) + LStream.Opening.Contour.Pitch[I-1]) mod 12 = 0,
              'Harmonic anchor lost the source interval at step ' + IntToStr(I));
      end
      else Check(LStream.Opening.Contour.Known = [], 'Applied a disabled contour');
      for I := 1 to AEnd - 1 do
        Check(LPerformance.Lead[16 + I] - LPerformance.Lead[16] =
          LPerformance.Lead[I] - LPerformance.Lead[0], 'Changed return interval at step ' + IntToStr(I));
      Exit;
    end;
    Check((LPerformance.Count = 16) and (LPerformance.Together >= 4),
      'Two-bar shared performance was not exercised');
    if AEnd > 0 then
    begin
      Check(LPlan.Phrases[0].PlaysHook, 'Generated hook lost by phrase plan');
      Check(LPerformance.KitAfter > 0, 'Kit stayed silent in the open window');
      for I := 0 to AEnd - 1 do
        Check(LPerformance.Lead[I] - LPerformance.Lead[0] =
          LStream.Opening.Motif.SharedRiff[I].Semitones, 'Hook pitch lost at step ' + IntToStr(I));
    end
    else for I := 0 to 15 do
      Check(LPerformance.Lead[I] - LPerformance.Lead[0] = CNotes[I],
        'Performed interval differs at ' + IntToStr(I));
    WriteLn('Shared on ', LPerformance.Together, ' simultaneous cells');
  finally
    LPerformance.Free;
    LStream.Free;
    LGraph.Free;
    LStarter.Free;
  end;
end;

procedure TestVariedReturnWeight;
  procedure Compare(const AMatches, AExpected: Integer;
    const AHold, AUnknown, APedal: Boolean);
  var
    G: TProposedMusicalGrid;
    S, R, P: Integer;
    Before, After: Double;
    function Odds(const ABank: TLearnedMotifBank): Double;
    var
      I, J: Integer;
      LHead: Boolean;
    begin
      for I := 0 to High(ABank.Motifs) do
      begin
        LHead := True;
        for J := 0 to 15 do
          if ABank.Motifs[I].SharedRiff[J].Semitones <> CNotes[J] then
            LHead := False;
        if LHead then
        begin
          Result := ABank.Motifs[I].Weight;
          Check((Result > 0) and (Result < 1), 'No competing motif');
          Exit(Result / (1 - Result));
        end;
      end;
      raise Exception.Create('Missing original contour');
    end;
  begin
    G := Default(TProposedMusicalGrid);
    G.SampleRate := 48000;
    SetLength(G.Frames, 32);
    SetLength(G.Known, 32);
    SetLength(G.Drums, 32);
    SetLength(G.CellOffsets, 33);
    for S := 0 to 31 do
    begin
      G.CellOffsets[S + 1] := (S + 1) * 12000;
      G.Known[S] := not (AUnknown and (S = 20));
      if S mod 8 = 0 then G.Drums[S][0] := 120;
      SetLength(G.Frames[S], 3);
      for R := 0 to 2 do
      begin
        P := CNotes[S mod 16];
        if APedal and (R = 2) then P := 0;
        { Keep the backing strongly related even in the weak lead case. }
        if (S >= 16 + AMatches) and ((R = 2) or (S >= 29)) then Inc(P);
        with G.Frames[S][R] do
        begin
          Action := caAttack;
          if AHold and (S = 17) and (R = 2) then Action := caHold;
          SetLength(Tones, 1);
          Tones[0].Pitch := 36 + R * 12 + (3 + P + 5 * (S div 16)) mod 12;
          Tones[0].Velocity := 88;
        end;
      end;
    end;
    { Without a recording identity there are no traceable return examples.
      The ratio against other motifs removes the common normalization. }
    Before := Odds(LearnMotifBankFromGrid(G, DefaultAcousticProfile, 'test'));
    G.SourceId := 'observed';
    After := Odds(LearnMotifBankFromGrid(G, DefaultAcousticProfile, 'test'));
    Check(Abs(After / Before - Sqrt(1 + AExpected / 16)) < 0.000001,
      'Return support changed for ' + IntToStr(AMatches) + ' matches and ' +
      IntToStr(AExpected) + ' repeated picks');
  end;
begin
  Compare(12, 12, False, False, False);
  Compare(12, 10, True, True, False);
  Compare(8, 0, False, False, False);
  Compare(12, 0, False, False, True);
  Compare(16, 0, False, False, False);
end;

procedure TestReblendedObservations;
var
  A, B, C, D: TLearnedMotifBank;
  BeforeA, BeforeB, BeforeC: String;
  I, J, First, Overlap, Other: Integer;
  SameShare, OtherShare: Double;
  Reading: TMotifReply;
  Plan, Early, Late: THookPlan;
  Focused: TLearnedMotifBank;
  Direction: TCompositionDirections;
  Bound: TLeadTouches;
  function Snapshot(const Bank: TLearnedMotifBank): String;
  var
    Data: TJSONObject;
  begin
    Data := EncodeLearnedMotifBank(Bank);
    try Result := Data.AsJSON finally Data.Free end;
  end;
  function Reopen(const Bank: TLearnedMotifBank): TLearnedMotifBank;
  var
    Data: TJSONObject;
  begin
    Data := EncodeLearnedMotifBank(Bank);
    try Result := DecodeLearnedMotifBank(Data) finally Data.Free end;
  end;
begin
  { Two overlapping passages from one recording and the same musical
    shape at the original time in a second recording. Only the exact
    shared ancestor should collapse into one occurrence on reblend. }
  A := MakeBank('one', RiffLead or RiffHarmony, 0, False, False, False, True, 0, True,
    False, koMeasured, 420);
  B := MakeBank('two', RiffLead or RiffHarmony, 0, False, False, False, True, 0, True);
  with A.Motifs[0].Examples[0] do
  begin
    FirstFrame := 0;
    EndFrame := 192000;
    Lead.Pairs[2][0].ResolveTo := Lead.Pairs[2][0].Lower;
  end;
  SetLength(B.Motifs, 2);
  B.Motifs[1] := B.Motifs[0];
  D := MakeBank('one', RiffLead or RiffHarmony, 0, False, False, False, True, 0, True,
    False, koMeasured, 580);
  B.Motifs[0] := D.Motifs[0];
  B.Motifs[0].Weight := 0.5;
  B.Motifs[1].Weight := 0.5;
  with B.Motifs[0].Examples[0] do
  begin
    FirstFrame := 96000;
    EndFrame := 288000;
    Lead.Pairs[2][0].ResolveTo := Lead.Pairs[2][0].Upper;
  end;
  with B.Motifs[1].Examples[0] do
  begin
    FirstFrame := 0;
    EndFrame := 192000;
  end;
  BeforeA := Snapshot(A);
  BeforeB := Snapshot(B);
  C := Reopen(BlendMotifBanks([A, B], [0.5, 0.5]));
  BeforeC := Snapshot(C);
  D := Reopen(BlendMotifBanks([C, A], [0.5, 0.5]));
  Check((Snapshot(A) = BeforeA) and (Snapshot(B) = BeforeB) and
    (Snapshot(C) = BeforeC), 'Reblend changed an ancestor');
  First := 0;
  Overlap := 0;
  Other := 0;
  SameShare := 0;
  OtherShare := 0;
  Check(Length(D.Motifs) = 2, 'Unexpected number of source groups');
  for I := 0 to High(D.Motifs) do
    with D.Motifs[I] do
    begin
      if SourceTag = 'one' then SameShare := SameShare + Weight
      else OtherShare := OtherShare + Weight;
      for J := 0 to ExampleCount - 1 do
        with Examples[J] do
        begin
          Check((SourceId = SourceTag) and (SampleRate = 48000) and
            (EndFrame - FirstFrame = 192000), 'An observation moved between recordings');
          Reading := Default(TMotifReply);
          Reading.SourceIndex := J;
          Reading.BreakSteps := [2..4];
          ApplyMotifReply(D.Motifs[I], Reading, Plan);
          Bound := Plan.Motif.Touches[2];
          with Lead.Pairs[2][0] do
            if SourceId = 'two' then
            begin
              Inc(Other);
              Check(Bound[1].EntryPermille = 0, 'Created a touch for a source without gestures');
              Check((FirstFrame = 0) and (ResolveTo = 0), 'A pitch leaked to the second recording');
            end
            else if FirstFrame = 0 then
            begin
              Inc(First);
              Check((Bound[1].EntryPermille = 420) and (Bound[0].AccentPercent = 125) and
                (Bound[0].ToneHz[1] = 422), 'Shared ancestor lost the earlier attack');
              Check((Lower <> 0) and (ResolveTo = Lower), 'Shared ancestor lost the lower pitch');
            end
            else
            begin
              Inc(Overlap);
              Check((Bound[1].EntryPermille = 580) and (Bound[0].AccentPercent = 75) and
                (Bound[0].ToneHz[1] = 582) and (Bound[0].PitchCents[4] = -20),
                'Overlap borrowed the earlier attack');
              Check((FirstFrame = 96000) and (Upper <> 0) and (ResolveTo = Upper),
                'Overlap acquired its neighbor''s pitch');
            end;
        end;
    end;
  Check((First = 1) and (Overlap = 1) and (Other = 1), 'Duplicated or erased a recording interval');
  Check((Abs(SameShare - 0.875) < 1e-6) and (Abs(OtherShare - 0.125) < 1e-6),
    'Reblend lost the contribution of a shared recording');
  { The two outside edges select different performances of the same
    figure. Keep its other recording out of the focus experiment. }
  Focused := CopyLearnedMotifBank(D);
  if Focused.Motifs[0].SourceTag <> 'one' then Focused.Motifs[0] := Focused.Motifs[1];
  SetLength(Focused.Motifs, 1);
  Direction := DefaultCompositionDirections;
  Direction.FollowPairs := False;
  Direction.WaitForGuitar := True;
  Direction.PhraseEndStep := 12;
  Direction.GuitarFocus.SourceId := 'one';
  Direction.GuitarFocus.EndMs := 1000;
  Early := SolveHook(Focused, Direction, 2026);
  Direction.GuitarFocus.StartMs := 4500;
  Direction.GuitarFocus.EndMs := 5500;
  Late := SolveHook(Focused, Direction, 2026);
  Check((Early.Status = gnsSolved) and (Late.Status = gnsSolved) and
    (Early.HeadExample.FirstFrame = 0) and (Late.HeadExample.FirstFrame = 96000) and
    (Early.Split = Late.Split) and (Early.AnswerStart = Late.AnswerStart) and
    (Early.CandidateCount = Late.CandidateCount), 'Focus changed the solve or lost its source');
  for I := 0 to 11 do
    Check((Early.Motif.Touches[I][1].EntryPermille = 420) and
      (Late.Motif.Touches[I][1].EntryPermille = 580), 'Focus lost local timing in a fragment');
  Check((Snapshot(A) = BeforeA) and (Snapshot(B) = BeforeB) and
    (Snapshot(C) = BeforeC), 'Reading a reply changed its parent');
  WriteLn('PASS saved reblend with overlapping passages, distinct attacks and 7:1 ancestry');
end;

procedure TestMotifBacking;
var
  G: TProposedMusicalGrid;
  B, Mixed: TLearnedMotifBank;
  S, R: Integer;
  J: TJSONObject;
  Profile: TAcousticProfile;

  function Learn: TLearnedMotifBank;
  begin
    Result := LearnMotifBankFromGrid(G, Profile, 'window');
    Check(Result.Valid and (Length(Result.Motifs) = 1) and
      (Result.Motifs[0].ExampleCount = 1), 'Expected one source occurrence');
  end;

begin
  Profile := DefaultAcousticProfile;
  G := Default(TProposedMusicalGrid);
  G.SourceId := StringOfChar('c', 64);
  G.SourceOffset := 120001;
  G.SampleRate := 48000;
  G.SourceFrames := 192000;
  SetLength(G.Frames, 16);
  SetLength(G.Drums, 16);
  SetLength(G.Known, 16);
  SetLength(G.PitchOrigins, 16);
  SetLength(G.CellOffsets, 17);
  for S := 0 to 15 do
  begin
    G.Known[S] := S <> 2;
    G.CellOffsets[S + 1] := (S + 1) * 12000;
    SetLength(G.Frames[S], 3);
    if S = 5 then
    begin
      G.PitchOrigins[S] := mppSilence;
      Continue;
    end;
    if S mod 4 = 0 then G.Drums[S][0] := 110;
    if S mod 4 = 2 then G.Drums[S][1] := 97;
    if S mod 2 = 1 then G.Drums[S][2] := 70;
    for R := 0 to 2 do
      with G.Frames[S][R] do
      begin
        Action := caAttack;
        if (S = 8) and (R = 0) then Action := caHold;
        SetLength(Tones, 1);
        Tones[0].Pitch := 36 + R * 12 + CNotes[S];
        Tones[0].Velocity := 88;
      end;
  end;
  G.CellOffsets[8] := 94123;
  B := Learn;
  Mixed := BlendMotifBanks([B, B], [0.5, 0.5]);
  J := EncodeLearnedMotifBank(Mixed);
  try
    Mixed := DecodeLearnedMotifBank(J);
  finally
    J.Free;
  end;
  Check((Length(Mixed.Motifs) = 1) and (Mixed.Motifs[0].ExampleCount = 1),
    'Blending the same performance duplicated a source occurrence');
  with Mixed.Motifs[0].Examples[0].Backing do
  begin
    Check((SplitFrame = 214124) and (Known = $FFFB) and (Silent = $0020),
      'Lost the source clock, silence or unknown step');
    Check((BassHold = $0100) and (BassAttack = $FEDB) and
      (Kit[0] = $1111) and (Kit[1] = $4440) and (Kit[2] = $AA8A),
      'Bass and kit no longer belong to the same two bars');
  end;
  G.CellOffsets[8] := G.CellOffsets[7];
  B := Learn;
  Check(B.Motifs[0].Examples[0].Backing.SplitFrame = 0, 'Invalid source boundary accepted');
  G.CellOffsets[8] := 94123;
  Profile.Valid := True;
  Profile.DrumPresence01 := 0;
  B := Learn;
  Check(B.Motifs[0].Examples[0].Backing.SplitFrame = 0, 'Unknown kit claimed a backing');
end;

procedure TestPassageTouches;
var
  Bank, Detached: TLearnedMotifBank;
  Guide: TCompositionDirections;
  Plan, Replay: THookPlan;
  Reading: TMotifReply;
  Data, Source: TJSONObject;
  Rows: TJSONArray;
  I, S: Integer;
  procedure RejectRows;
  var
    Rejected: Boolean;
  begin
    Rejected := False;
    try
      DecodeLearnedMotifBank(Data);
    except
      on EAudio do Rejected := True;
    end;
    Check(Rejected, 'Accepted inconsistent source touches');
  end;
begin
  Bank := MakeBank('cut', RiffLead or RiffHarmony, 0, False, False, False, False,
    0, False, False, koMeasured, 420, True);
  Data := EncodeLearnedMotifBank(Bank);
  try
    Detached := DecodeLearnedMotifBank(Data);
    with Detached.Motifs[0] do
    begin
      for I in [0, 4, 5] do
        Check(not (I in Examples[0].Lead.Known) and
          (Examples[0].TouchSteps[I].Action = lmsHold) and
          (Examples[0].TouchSteps[I].Touches[0].ToneHz[1] = 420 + I),
          'Hold mislabeled as a source pick');
      Check((Action[0] = lmsAttack) and (Action[4] = lmsAttack) and
        (Action[5] = lmsHold), 'Window cannot restart a cut note');
      Check((ExampleTouches(Detached.Motifs[0], Examples[0], 0)[0].ToneHz[1] = 0) and
        (ExampleTouches(Detached.Motifs[0], Examples[0], 5)[0].ToneHz[1] = 425),
        'A restart borrowed hold expression or a real hold lost it');
    end;
    Rows := Data.Arrays['motifs'].Objects[0].Arrays['examples'].Objects[0].Arrays['lead_touch_steps'];
    Rows.Arrays[0].Integers[1] := Ord(lmsAttack);
    RejectRows;
  finally
    Data.Free;
  end;
  Bank := MakeBank('take', RiffLead or RiffHarmony, 0, False, False, False, False,
    0, False, False, koMeasured, 420);
  Guide := DefaultCompositionDirections;
  Guide.WaitForGuitar := True;
  Guide.PhraseEndStep := 12;
  Plan := SolveHook(Bank, Guide, 2026);
  Check((Plan.Status = gnsSolved) and (Plan.AnswerStart <> Plan.Split), 'Need a shifted answer');
  for I := 0 to 11 do
  begin
    if I < Plan.Split then S := I else S := Plan.AnswerStart + I - Plan.Split;
    Check((Plan.Motif.Touches[I][0].ToneHz[1] = 420 + S) and
      (Plan.Motif.Touches[I][1].EntryPermille = 420), 'Hook lost the selected attack');
    Check((Plan.Motif.ExprFlags[I] and CLgfJoinSecond) <> 0, 'Discarded an internal join');
    Check(((Plan.Motif.ExprFlags[I] and CLgfJoinFirst) <> 0) =
      ((S > 0) and (I <> Plan.Split)), 'Approach crossed a fragment boundary');
  end;
  Check(Plan.Motif.Touches[12][0].ToneHz[1] = 0, 'Touch escaped past the ending');
  Detached := CopyLearnedMotifBank(Bank);
  with Detached.Motifs[0].Examples[0] do
  begin
    TouchSteps[0] := Default(TExampleTouchStep);
    TouchSteps[1].SubOffsetQ := 2;
    TouchSteps[2].SubDelta1 := -10;
  end;
  Replay := SolveHook(Detached, Guide, 2026);
  Check((Replay.Status = gnsSolved) and (Plan.Split = Replay.Split) and
    (Plan.AnswerStart = Replay.AnswerStart) and (Plan.CandidateCount = Replay.CandidateCount),
    'Expression changed the legal figures');
  for I := 0 to 2 do
    Check((Replay.Motif.Touches[I][1].EntryPermille = 0) and
      (Bank.Motifs[0].Examples[0].TouchSteps[I].Touches[1].EntryPermille = 420),
      'Unknown or incompatible timing borrowed a representative or mutated a parent');

  Reading := Default(TMotifReply);
  Reading.SourceIndex := 0;
  Reading.Linked := True;
  Reading.Link.First := 2;
  Reading.Link.Second := 8;
  Reading.Link.Span := 3;
  Reading.BreakSteps := [2..4, 8..10];
  Bank.Motifs[0].Accent[8] := 60;
  ApplyMotifReply(Bank.Motifs[0], Reading, Replay);
  Check((Replay.Motif.Accent[8] = 60) and (Replay.Motif.Touches[8][0].ToneHz[1] = 422) and
    (Replay.Motif.Touches[9][0].ToneHz[1] = 423), 'Linked reply lost its inner figure or local accent');
  Reading.Linked := False;
  Reading.PairSteps := [2];
  Reading.Contour.Pitch[2] := 60;
  Reading.Contour.Pairs[2][1].Lower := 50;
  ApplyMotifReply(Bank.Motifs[0], Reading, Replay);
  Check((Replay.Motif.SubDelta1[2] = -10) and (Replay.Motif.Touches[2][1].EntryPermille = 0) and
    (Replay.Motif.Touches[2][0].PitchCents[1] = 0) and (Replay.Motif.Touches[3][1].EntryPermille = 420),
    'An octave substitution retained unrelated expression or erased the next group');

  Data := EncodeLearnedMotifBank(Bank);
  try
    Source := Data.Arrays['motifs'].Objects[0].Arrays['examples'].Objects[0];
    Rows := Source.Arrays['lead_touch_steps'];
    Rows.Arrays[1].Integers[0] := 0;
    RejectRows;
    Rows.Arrays[1].Integers[0] := 1;
    Rows.Arrays[0].Arrays[6].Integers[8] := 990;
    RejectRows;
    Rows.Clear;
    Detached := DecodeLearnedMotifBank(Data);
    Replay := SolveHook(Detached, Guide, 2026);
    Check(Replay.Motif.Touches[0][1].EntryPermille = 0, 'Empty measurements inherited timing');
    Source.Delete('lead_touch_steps');
    Detached := DecodeLearnedMotifBank(Data);
    Replay := SolveHook(Detached, Guide, 2026);
    Check(Replay.Motif.Touches[0][1].EntryPermille = 420, 'Legacy single example lost its timing');
  finally
    Data.Free;
  end;
  WriteLn('PASS selected hook, splice, linked answer, octave substitution and missing touches');
end;

procedure TestFullBanks;
var
  LA, LB, LC: TLearnedMotifBank;
  I: Integer;
  LShare: Double;
begin
  LA := MakeBank('A', RiffHarmony, 4);
  LB := MakeBank('B', RiffHarmony, 4);
  SetLength(LA.Motifs, 8);
  SetLength(LB.Motifs, 8);
  for I := 0 to 7 do
  begin
    LA.Motifs[I] := LA.Motifs[0];
    LB.Motifs[I] := LB.Motifs[0];
    LA.Motifs[I].SharedRiff[1].Semitones := I;
    LB.Motifs[I].SharedRiff[1].Semitones := -I;
    LA.Motifs[I].Weight := 0.125;
    LB.Motifs[I].Weight := (8 - I) / 36.0;
  end;
  LC := BlendMotifBanks([LA, LB], [0.5, 0.5]);
  Check(Length(LC.Motifs) = MaximumLearnedMotifs, 'Did not exercise bank pruning');
  LShare := 0.0;
  for I := 0 to High(LC.Motifs) do
    if LC.Motifs[I].SourceTag = 'A' then
      LShare := LShare + LC.Motifs[I].Weight;
  Check(Abs(LShare - 0.5) < 1e-6, 'Pruning changed a represented donor share');
  { An identical pair used to expose only the first seven slots from each
    eight-slot bank. Reblending must also retain the eighth example. }
  LA.Motifs[7].Examples[0].Lead.Pitch[2] := 81;
  LC := BlendMotifBanks([LA, LA], [0.5, 0.5]);
  LC := BlendMotifBanks([LC, LA], [0.5, 0.5]);
  Check(Length(LC.Motifs) = 8, 'Repeated parent lost a lower-ranked motif');
  LShare := 0;
  for I := 0 to High(LC.Motifs) do
  begin
    Check(LC.Motifs[I].ExampleCount = 1, 'Repeated source acquired extra evidence');
    if LC.Motifs[I].Examples[0].Lead.Pitch[2] = 81 then
      LShare := LShare + LC.Motifs[I].Weight;
  end;
  Check(Abs(LShare - 0.125) < 1e-6, 'A returning parent changed the tail example or its share');
  SetLength(LB.Motifs, 1);
  LC := BlendMotifBanks([LA, LB], [0.25, 0.75]);
  Check(Length(LC.Motifs) = 9, 'Small donor left empty slots despite distinct observations');
  LShare := 0;
  for I := 0 to High(LC.Motifs) do
    if LC.Motifs[I].SourceTag = 'A' then LShare := LShare + LC.Motifs[I].Weight;
  Check(Abs(LShare - 0.25) < 1e-6, 'Filling unused slots changed donor mass');
end;

procedure TestMixedPhraseDomains;
var
  LOptions: TPhraseGraphOptions;
  LPlan: TPhrasePlan;
  LSeed, I, LSlot, LShared: Integer;
begin
  LOptions := Default(TPhraseGraphOptions);
  LOptions.BarCount := 8;
  LOptions.LearnedMotifs := BlendMotifBanks(
    [MakeBank('linked', RiffHarmony, 4), MakeBank('independent', 0, 4)], [0.5, 0.5]);
  SetLength(LOptions.Pins, 4);
  for I := 0 to 3 do
  begin
    LOptions.Pins[I].PhraseIndex := I;
    LOptions.Pins[I].RoleToken := 'phr_learned_motif';
    LOptions.Pins[I].DensityToken := 'cd_lyrical_hook';
  end;
  for LSeed := 1 to 8 do
  begin
    LOptions.Seed := LSeed;
    LPlan := SolvePhrasePlan(LOptions);
    Check(LPlan.Solved, 'Mixed bank did not solve');
    LShared := 0;
    for I := 0 to 3 do
    begin
      LSlot := LPlan.Phrases[I].MotifSlot;
      Check((LSlot >= 0) and (LPlan.Phrases[I].Role = prLearnedMotif),
        'Lost active phrase or role pin');
      if LOptions.LearnedMotifs.Motifs[LSlot].SourceTag = 'linked' then
        Inc(LShared);
    end;
    Check(LShared = 2, 'Short solve lost a motif family');
  end;
end;

procedure TestWindowInheritance(const ASource: TLearnedProductionCorpus);
var
  A, B, Child, Reloaded, Next, Untracked: TLearnedStyleGraph;
  Data: TJSONObject;
  Rows: TJSONArray;
  Rejected: Boolean;

  function Parent(const AId: String; const APhrases: Integer): TLearnedStyleGraph;
  var
    Profile: TAcousticProfile;
  begin
    Result := DefaultLearnedStyleGraph;
    Result.Valid := True;
    Result.ProductionCorpus := CopyLearnedProductionCorpus(ASource);
    Result.ProductionCorpus.WindowCounts := SingleWindowCount(AId, ASource.SourceBarCount);
    Result.MotifBank := MakeBank(AId, 1, 0);
    Result.MotifBank.SourcePhraseCount := APhrases;
    Result.MotifBank.WindowCounts := SingleWindowCount(AId, APhrases);
    Profile := DefaultAcousticProfile;
    Profile.Valid := True;
    Result.OrchestrationCorpus := LearnOrchestrationCorpusFromWindows(
      [Profile], [Result.ProductionCorpus], [1.0], [0], 'test');
  end;

  procedure CheckCounts(const Style: TLearnedStyleGraph);
  begin
    Check((Style.ProductionCorpus.SourceClipCount = 2) and
      (Style.ProductionCorpus.SourceBarCount = 2 * ASource.SourceBarCount) and
      (Length(Style.ProductionCorpus.WindowCounts) = 2) and
      (Style.MotifBank.SourcePhraseCount = 7) and (Length(Style.MotifBank.WindowCounts) = 2) and
      (Style.OrchestrationCorpus.SourceWindowCount = 2) and
      (Length(Style.OrchestrationCorpus.WindowCounts) = 2), 'Lost or repeated source window');
  end;

  procedure ExpectInvalid;
  begin
    Rejected := False;
    try
      Next := DecodeLearnedStyleGraph(Data);
    except
      on E: EAudio do Rejected := True;
    end;
    Check(Rejected, 'Invalid evidence accepted');
  end;

begin
  A := Parent(StringOfChar('b', 64), 4);
  B := Parent(StringOfChar('a', 64), 3);
  Child := BlendStyleGraphs([A, B], [1.0, 1.0]);
  CheckCounts(Child);
  Data := EncodeLearnedStyleGraph(Child);
  try
    Reloaded := DecodeLearnedStyleGraph(Data);
    CheckCounts(Reloaded);
    Rows := Data.Objects['motif_bank'].Arrays['window_counts_v1'];
    Rows.Arrays[0].Integers[1] := 2;
    ExpectInvalid;
    Rows.Arrays[0].Integers[1] := 3;
    Rows.Arrays[1].Strings[0] := Rows.Arrays[0].Strings[0];
    ExpectInvalid;
  finally
    Data.Free;
  end;
  Next := BlendStyleGraphs([Reloaded, B], [1.0, 1.0]);
  CheckCounts(Next);
  Next := BlendStyleGraphs([A, Next], [0.4, 0.6]);
  CheckCounts(Next);
  Next.MotifBank.WindowCounts[0].Observations := 10;
  Check((B.MotifBank.WindowCounts[0].Observations = 3) and
    (Reloaded.MotifBank.WindowCounts[0].Observations = 3), 'Reblend changed a saved parent');
  Untracked := CopyLearnedStyleGraph(B);
  Untracked.MotifBank.WindowCounts := nil;
  Next := BlendStyleGraphs([Reloaded, Untracked], [1.0, 0.0]);
  CheckCounts(Next);
  Next := BlendStyleGraphs([Reloaded, Untracked], [1.0, 1.0]);
  Check((Length(Next.MotifBank.WindowCounts) = 0) and (Next.MotifBank.SourcePhraseCount = 10)
    and (Next.ProductionCorpus.SourceClipCount = 2), 'Legacy aggregate given a false history');
  Untracked := CopyLearnedStyleGraph(B);
  Untracked.MotifBank.SourcePhraseCount := 5;
  Untracked.MotifBank.WindowCounts[0].Observations := 5;
  Next := BlendStyleGraphs([Reloaded, Untracked], [1.0, 1.0]);
  Check((Length(Next.MotifBank.WindowCounts) = 0) and (Next.MotifBank.SourcePhraseCount = 12),
    'Conflicting observations treated as identical');

  { A half step between two stored values exposed first-render drift on reopen. }
  A.Profile.Valid := True;
  A.Profile.Brightness01 := 0.123;
  B.Profile.Valid := True;
  B.Profile.Brightness01 := 0.124;
  Child := BlendStoredStyleGraphs([A, B], [1.0, 1.0], True);
  Data := EncodeLearnedStyleGraph(Child);
  try
    Reloaded := DecodeLearnedStyleGraph(Data);
    CheckCounts(Reloaded);
    Check(Child.Profile.Valid and Reloaded.Profile.Valid and
      (Child.Profile.Brightness01 = Reloaded.Profile.Brightness01) and
      (Abs(Child.Profile.Brightness01 - 0.1235) <= 0.000501),
      'Studio used a higher precision profile on the first render');
  finally
    Data.Free;
  end;
end;

procedure TestStyleBassInheritance(const ASource: TLearnedProductionCorpus);
var
  A, B, Child, Reloaded, Next: TLearnedStyleGraph;
  Data: TJSONObject;
  Plan: TProductionPlan;
  I, Index: Integer;
  Heard: set of 0..1;
begin
  A := DefaultLearnedStyleGraph;
  A.Valid := True;
  A.ProductionCorpus := CopyLearnedProductionCorpus(ASource);
  B := CopyLearnedStyleGraph(A);
  B.ProductionCorpus.DrumPatterns[0].BassSteps[2] := 99;
  B.ProductionCorpus.DrumPatterns[0].BassCarryMask := 0;
  Child := BlendStyleGraphs([A, B], [0.5, 0.5]);
  Check(Length(Child.ProductionCorpus.DrumPatterns) = 2,
    'Equal drum lanes erased the second bass performance');
  Data := EncodeLearnedStyleGraph(Child);
  try
    Reloaded := DecodeLearnedStyleGraph(Data);
  finally
    Data.Free;
  end;
  Check((Length(Reloaded.ProductionCorpus.DrumPatterns) = 2) and
    (Reloaded.ProductionCorpus.DrumPatterns[0].Weight = 0.5) and
    (Reloaded.ProductionCorpus.DrumPatterns[1].Weight = 0.5), 'Lost 50/50 bass choices');
  Plan := SolveWfcProductionPlan(24, DefaultAcousticProfile, 42, nil, Reloaded.ProductionCorpus);
  Heard := [];
  for I := 0 to High(Plan.Bars) do
  begin
    Index := Plan.Bars[I].GroovePatternIndex;
    if Index < 0 then Continue;
    Check(Index <= 1, 'Unexpected pattern in two-parent solve');
    Include(Heard, Index);
    Check(SelectedBassCarry(Plan.Bars[I], Reloaded.ProductionCorpus, 2) =
      (SelectedBassStep(Plan.Bars[I], Reloaded.ProductionCorpus, 2) = 52),
      'Broke the link between bass strength and sustain');
  end;
  Check(Plan.Solved and (Heard = [0, 1]), 'Both inherited bass patterns must be playable');
  Next := BlendStyleGraphs([Reloaded, B], [0.5, 0.5]);
  Check((Length(Next.ProductionCorpus.DrumPatterns) = 2) and
    (Next.ProductionCorpus.DrumPatterns[0].Weight = 0.75) and
    (Next.ProductionCorpus.DrumPatterns[0].BassSteps[2] = 99) and
    (Next.ProductionCorpus.DrumPatterns[1].Weight = 0.25) and
    (Next.ProductionCorpus.DrumPatterns[1].BassCarryMask = 12),
    'Shared parent duplicated a pocket or lost reblend weight');
  B.ProductionCorpus.DrumPatterns[0].BassCarryMask := 12;
  Next := BlendStyleGraphs([B, A], [0.5, 0.5]);
  Check(Length(Next.ProductionCorpus.DrumPatterns) = 2, 'Lost accent-only contrast');
  Next := BlendStyleGraphs([B, A], [0.0, 1.0]);
  Check((Length(Next.ProductionCorpus.DrumPatterns) = 1) and
    (Next.ProductionCorpus.DrumPatterns[0].BassSteps[2] = 52), 'Zero-weight parent changed pocket');
  B := CopyLearnedStyleGraph(A);
  B.ProductionCorpus.DrumPatterns[0].BassOptionalMask := 2;
  Next := BlendStyleGraphs([A, B], [0.5, 0.5]);
  Check((Length(Next.ProductionCorpus.DrumPatterns) = 2) and
    (Next.ProductionCorpus.DrumPatterns[0].BassOptionalMask <>
     Next.ProductionCorpus.DrumPatterns[1].BassOptionalMask),
    'Pooling a child erased the optional bass choice');
end;

type
  TReleaseTrace = class
    FirstStep, EndFrame, FirstRest: Int64;
    procedure Score(const Chunk: TMusicDecisionChunk);
    procedure Played(const Chunk: TMusicDecisionChunk);
  end;

procedure TReleaseTrace.Score(const Chunk: TMusicDecisionChunk);
begin
  if Chunk.FirstCell = 0 then FirstStep := Chunk.Cells[0].FrameCount;
end;

procedure TReleaseTrace.Played(const Chunk: TMusicDecisionChunk);
var
  I: Integer;
begin
  Check(EndFrame = Chunk.StartFrame, 'Gap in performed clock');
  for I := 0 to High(Chunk.Cells) do
    with Chunk.Cells[I] do
    begin
      if (EndFrame = 0) then Check(Parts[1].Action = caAttack, 'Missing first chord');
      if (FirstRest = 0) and (Parts[1].Action = caRest) then FirstRest := EndFrame;
      if (FirstRest > 0) and (EndFrame < FirstStep) then
        Check(Parts[1].Action = caRest, 'A queued subdivision revived the chord');
      Inc(EndFrame, FrameCount);
    end;
end;

procedure TestReleasePerformance(const ACorpus: TLearnedProductionCorpus; const ADisabled: Boolean);
var
  Starter: TInstrumentalStarter;
  Options: TInstrumentalStreamOptions;
  Graph: TBusGraph;
  Settings: array[0..6] of TBusSettings;
  Stream: TInstrumentalMusicStream;
  Trace: TReleaseTrace;
  Samples: TAudioSamples;
  I: Integer;
begin
  Starter := TInstrumentalStarter.Create;
  Graph := nil;
  Stream := nil;
  Trace := TReleaseTrace.Create;
  try
    for I := 0 to 6 do Settings[I] := DefaultBusSettings;
    Graph := TBusGraph.Create(8000, Settings);
    for I := 0 to 5 do Graph.AddSend(I, 6, stPostFader, 0.1, 0.0);
    Options := DefaultInstrumentalStreamOptions(40000);
    Options.Seed := 2026;
    Options.DisableLearnedGroove := ADisabled;
    Options.TempoMicroseconds := 500000;
    Options.SegmentCells := 8;
    Options.EnableProductionGraph := True;
    Options.LearnedProduction := CopyLearnedProductionCorpus(ACorpus);
    Options.LearnedProduction.DrumPatterns[0].IsFill := False;
    Options.LearnedProduction.DrumPatterns[0].ChordReleases[0] := 33;
    SetLength(Options.ProductionPins, 1);
    Options.ProductionPins[0].BarIndex := 0;
    Options.ProductionPins[0].GroovePatternToken := 'gp_core_0';
    Options.ProductionPins[0].TextureToken := 'tex_eighth_drive';
    Options.ProductionPins[0].FeelToken := 'feel_steady';
    Stream := TInstrumentalMusicStream.Create(Starter.Config, Starter.CopyRoles,
      Starter.CopyPercussion(8000), Graph, Options, Starter.ContextModel, Trace.Score);
    with Stream.CopyProductionPlan do
      Check(Solved and LearnedFromCorpus and (LearnedBarCount = 1) and
        (Bars[0].GroovePatternIndex = 0), 'Single-bar groove pin lost its pattern');
    Stream.SetPerformedDecisionSink(Trace.Played);
    while Stream.ReadSamples(317, Samples) do ;
    Check((Trace.FirstStep > 0) and (Trace.EndFrame = 40000), 'Release changed the clock');
    if ADisabled then
      Check((Trace.FirstRest = 0) or (Trace.FirstRest >= Trace.FirstStep), 'Disabled cutoff reached player')
    else
      Check(Trace.FirstRest = (Trace.FirstStep * 33 + 50) div 100,
        Format('Chord release at %d of %d frames', [Trace.FirstRest, Trace.FirstStep]));
  finally
    Stream.Free;
    Graph.Free;
    Starter.Free;
    Trace.Free;
  end;
end;

procedure TestChordTiming;
var
  Grid: TProposedMusicalGrid;
  A, B, Child: TLearnedStyleGraph;
  Learned: TLearnedProductionCorpus;
  Data, Pattern: TJSONObject;
  Plan: TProductionPlan;
  I, Index: Integer;
  Heard: set of 0..1;

  procedure RejectSteps(const Steps: TJSONArray);
  begin
    Pattern.Delete('chord_steps');
    Pattern.Add('chord_steps', Steps);
    try
      Learned := DecodeLearnedProductionCorpus(Data);
      Check(False, 'Accepted invalid chord timing');
    except
      on E: EAudio do Check(Pos('chord step', E.Message) > 0, 'Unexpected timing error');
    end;
  end;

begin
  Grid := Default(TProposedMusicalGrid);
  SetLength(Grid.Frames, 8);
  SetLength(Grid.Drums, 8);
  SetLength(Grid.Known, 8);
  Grid.SampleRate := 48000;
  Grid.TempoMicroseconds := 500000;
  for I := 0 to 7 do
  begin
    Grid.Known[I] := I <> 7;
    SetLength(Grid.Frames[I], 2);
    Grid.Frames[I][0].Action := caRest;
    with Grid.Frames[I][1] do
    begin
      if I in [0, 3, 7] then Action := caAttack else Action := caHold;
      SetLength(Tones, 2);
      Tones[0].Pitch := 50;
      Tones[0].Velocity := 80;
      Tones[1].Pitch := 57;
      Tones[1].Velocity := 102;
    end;
    Grid.Drums[I][2] := 78;
  end;
  Grid.Drums[0][0] := 110;
  Grid.Drums[4][0] := 100;
  SetLength(Grid.ChordReleases, 8);
  Grid.ChordReleases[2] := 67;
  Grid.ChordReleases[7] := 33;
  SetLength(Grid.ChordAttacks, 8);
  Grid.ChordAttacks[0].Level := 82000;
  Grid.ChordAttacks[0].SpreadMS := -20;
  Grid.ChordAttacks[1].Level := 34000;
  Grid.ChordAttacks[3].Level := 132000;
  Grid.ChordAttacks[3].SpreadMS := 15;
  SetLength(Grid.HatDecays, 8);
  Grid.HatDecays[0] := hdRinging;
  Grid.HatDecays[2] := hdShort;
  Grid.HatDecays[7] := hdRinging;
  SetLength(Grid.Known, 7);
  Learned := LearnProductionCorpusFromGrid(Grid, DefaultAcousticProfile);
  Check(Learned.HatDecayProb[7] = 0, 'Truncated observation supplied a pedal vote');
  SetLength(Grid.Known, 8);
  Grid.Known[7] := False;
  Learned := LearnProductionCorpusFromGrid(Grid, DefaultAcousticProfile);
  Check((Length(Learned.DrumPatterns) = 1) and not Learned.DrumPatterns[0].HasBassPocket,
    'Chord timing should not depend on a bass part');
  Data := EncodeLearnedProductionCorpus(Learned);
  try
    Pattern := Data.Arrays['drum_patterns'].Objects[0];
    A := DefaultLearnedStyleGraph;
    A.Valid := True;
    A.ProductionCorpus := DecodeLearnedProductionCorpus(Data);
    with A.ProductionCorpus do
      Check((HatDecayProb[0] = 1) and (HatRingProb[0] = 1) and
        (HatDecayProb[2] = 1) and (HatRingProb[2] = 0) and (HatDecayProb[7] = 0),
        'Style lost measured, short or unknown hat decays');
    Data.Arrays['hat_ring_prob'].Floats[0] := 1.1;
    Learned := DecodeLearnedProductionCorpus(Data);
    Check(Learned.HatRingProb[0] = 0, 'Accepted more ringing hats than measured attacks');
    Data.Delete('hat_ring_prob');
    Data.Delete('hat_decay_prob');
    Learned := DecodeLearnedProductionCorpus(Data);
    Check(Learned.HatDecayProb[2] = 0, 'Legacy style gained a pedal reading');
    with A.ProductionCorpus.DrumPatterns[0] do
      Check((ChordAttacks[0].Level = 82000) and (ChordAttacks[0].SpreadMS = -20) and
        (ChordAttacks[1].Level = 0) and (ChordAttacks[3].SpreadMS = 15), 'Lost attack timing or measured a hold');
    Pattern.Arrays['chord_attacks_v1'].Arrays[0].Integers[1] := -41;
    try
      Learned := DecodeLearnedProductionCorpus(Data);
      Check(False, 'Accepted out-of-range strum');
    except
      on E: EAudio do Check(Pos('chord attack', E.Message) > 0, 'Wrong strum error');
    end;
    Pattern.Delete('chord_attacks_v1');
    Learned := DecodeLearnedProductionCorpus(Data);
    Check(Learned.DrumPatterns[0].ChordAttacks[0].Level = 0, 'Old style acquired strum data');
    TestReleasePerformance(A.ProductionCorpus, False);
    TestReleasePerformance(A.ProductionCorpus, True);
    with A.ProductionCorpus.DrumPatterns[0] do
      Check((ChordSteps[3] = 102) and (ChordSteps[4] = 128) and (ChordSteps[7] = 0),
        'Lost a chord attack or tie, or filled an unknown step');
    with A.ProductionCorpus.DrumPatterns[0] do
      Check((ChordReleases[2] = 67) and (ChordReleases[7] = 0), 'Release on unknown chord step');
    Pattern.Arrays['chord_releases'].Integers[2] := 101;
    try
      Learned := DecodeLearnedProductionCorpus(Data);
      Check(False, 'Accepted out-of-range release');
    except
      on E: EAudio do Check(Pos('chord release', E.Message) > 0, 'Wrong release error');
    end;
    Pattern.Delete('chord_releases');
    Learned := DecodeLearnedProductionCorpus(Data);
    Check(Learned.DrumPatterns[0].ChordReleases[2] = 0, 'Legacy style gained a release');
    RejectSteps(TJSONArray.Create([1, 128]));
    RejectSteps(TJSONArray.Create([1, 128, 0, 12.5, 0, 0, 0, 0]));
    RejectSteps(TJSONArray.Create([1, 128, 0, 129, 0, 0, 0, 0]));
    Pattern.Delete('chord_steps');
    Learned := DecodeLearnedProductionCorpus(Data);
    Check(Learned.DrumPatterns[0].ChordSteps[3] = 0, 'Old pattern gained chord evidence');
  finally
    Data.Free;
  end;
  B := CopyLearnedStyleGraph(A);
  B.ProductionCorpus.HatRingProb[0] := 0;
  B.ProductionCorpus.HatDecayProb[2] := 0;
  Child := BlendStyleGraphs([A, B], [0.25, 0.75]);
  with Child.ProductionCorpus do
    Check((Abs(HatRingProb[0] - 0.25) < 1e-6) and (Abs(HatDecayProb[0] - 1) < 1e-6) and
      (Abs(HatDecayProb[2] - 0.25) < 1e-6), 'Unknown pedal votes counted as closed in blend');
  B.ProductionCorpus.DrumPatterns[0].ChordAttacks[0].SpreadMS := 20;
  Child := BlendStyleGraphs([A, B], [0.5, 0.5]);
  Check(Length(Child.ProductionCorpus.DrumPatterns) = 2, 'Merged opposite stroke directions');
  B.ProductionCorpus.DrumPatterns[0].ChordAttacks[0].SpreadMS := -20;
  B.ProductionCorpus.DrumPatterns[0].ChordReleases[2] := 0;
  Child := BlendStyleGraphs([A, B], [0.5, 0.5]);
  Check(Length(Child.ProductionCorpus.DrumPatterns) = 2, 'Merged distinct chord releases');
  B.ProductionCorpus.DrumPatterns[0].ChordReleases[2] := 67;
  B.ProductionCorpus.DrumPatterns[0].ChordSteps[3] := 128;
  Child := BlendStyleGraphs([A, B], [0.5, 0.5]);
  Check(Length(Child.ProductionCorpus.DrumPatterns) = 2, 'Merged distinct chord rhythms');
  Plan := SolveWfcProductionPlan(24, DefaultAcousticProfile, 42, nil, Child.ProductionCorpus);
  Heard := [];
  for I := 0 to High(Plan.Bars) do
  begin
    Index := Plan.Bars[I].GroovePatternIndex;
    if Index < 0 then Continue;
    Check(SelectedChordStep(Plan.Bars[I], Child.ProductionCorpus, 3) =
      Child.ProductionCorpus.DrumPatterns[Index].ChordSteps[3], 'Wrong selected chord pattern');
    Include(Heard, Index);
  end;
  Check(Heard = [0, 1], 'Both chord rhythms must reach WFC');
end;

type
  TEntryTrace = class
    NowFrame, FirstBass, FirstKit: Int64;
    HeardBass, HeardKit, HeardHarmony: Boolean;
    procedure Played(const Chunk: TMusicDecisionChunk);
  end;

procedure TEntryTrace.Played(const Chunk: TMusicDecisionChunk);
var
  I, D: Integer;
begin
  Check(Chunk.StartFrame = NowFrame, 'Lost frames during the entrance');
  for I := 0 to High(Chunk.Cells) do
    with Chunk.Cells[I] do
    begin
      if (NowFrame = 0) and (Parts[1].Action = caAttack) then HeardHarmony := True;
      if (Parts[0].Action <> caRest) and not HeardBass then
      begin
        Check(Parts[0].Action = caAttack, 'Orphaned bass hold at entrance');
        FirstBass := NowFrame;
        HeardBass := True;
      end;
      for D := 3 to High(Parts) do
        if not HeardKit and (Parts[D].Action <> caRest) then
        begin
          FirstKit := NowFrame;
          HeardKit := True;
        end;
      Inc(NowFrame, FrameCount);
    end;
end;

procedure TestEntryPerformance(const ACorpus: TLearnedProductionCorpus; ADisabled: Boolean);
var
  Starter: TInstrumentalStarter;
  Options: TInstrumentalStreamOptions;
  Graph: TBusGraph;
  Settings: array[0..6] of TBusSettings;
  Stream: TInstrumentalMusicStream;
  Trace: TEntryTrace;
  Starts: TInt64Array;
  Samples: TAudioSamples;
  I: Integer;
  R: TEntryRole;
begin
  Starter := TInstrumentalStarter.Create;
  Graph := nil;
  Stream := nil;
  Trace := TEntryTrace.Create;
  try
    for I := 0 to 6 do Settings[I] := DefaultBusSettings;
    Graph := TBusGraph.Create(8000, Settings);
    for I := 0 to 5 do Graph.AddSend(I, 6, stPostFader, 0.1, 0.0);
    Options := DefaultInstrumentalStreamOptions(128000);
    Options.Seed := 2026;
    Options.TempoMicroseconds := 500000;
    Options.SegmentCells := 8;
    Options.EnableProductionGraph := True;
    Options.DisableLearnedEntries := ADisabled;
    Options.LearnedProduction := CopyLearnedProductionCorpus(ACorpus);
    for R := Low(R) to High(R) do
      with Options.LearnedProduction.EntryCues[R] do
      begin
        Position := 0.5;
        Support := 1;
        Level := 0.40;
      end;
    Stream := TInstrumentalMusicStream.Create(Starter.Config, Starter.CopyRoles,
      Starter.CopyPercussion(8000), Graph, Options, Starter.ContextModel, nil);
    Starts := Stream.CopyBarStartFrames;
    Check(Stream.EntryPlan.Solved <> ADisabled, 'Entry override did not reach the production stream');
    Stream.SetPerformedDecisionSink(Trace.Played);
    while Stream.ReadSamples(317, Samples) do ;
    Check(Trace.HeardHarmony and Trace.HeardBass and Trace.HeardKit and (Trace.NowFrame = 128000),
      'Missing opening harmony, later entrance or performed time');
    if ADisabled then
      Check(Trace.FirstBass < Starts[1], 'Turning off the entry removed the original bass')
    else
    begin
      I := Stream.EntryPlan.FirstBar[erBass];
      Check((I > 0) and (I = Stream.EntryPlan.FirstBar[erKit]) and
        (Trace.FirstBass >= Starts[I]) and (Trace.FirstKit >= Starts[I]),
        'A subdivision leaked before the joint entrance');
    end;
  finally
    Stream.Free;
    Graph.Free;
    Starter.Free;
    Trace.Free;
  end;
end;

procedure TestBassSpace(const AGrid: TProposedMusicalGrid);
var
  Grid, Other: TProposedMusicalGrid;
  Learned, Saved: TLearnedProductionCorpus;
  Plan: TProductionBarPlan;
  Data, Pattern: TJSONObject;
  I, Played, Rested: Integer;
  Mask: Byte;
begin
  Grid := CopyProposedMusicalGrid(AGrid);
  SetLength(Grid.WeakLowBand, 8);
  for I := 0 to 4 do Grid.WeakLowBand[I] := True;
  Other := CopyProposedMusicalGrid(Grid);
  Other.WeakLowBand[1] := False;
  Learned := LearnProductionCorpusFromGrid(Grid, DefaultAcousticProfile);
  Check(Learned.DrumPatterns[0].BassOptionalMask = 14, 'Kick or unrelated level became optional');
  Plan := Default(TProductionBarPlan);
  Plan.GroovePatternIndex := 0;
  Data := EncodeLearnedProductionCorpus(Learned);
  try
    Saved := DecodeLearnedProductionCorpus(Data);
    Check(Saved.DrumPatterns[0].BassOptionalMask = 14, 'Bass alternatives lost on save');
    Pattern := Data.Arrays['drum_patterns'].Objects[0];
    Pattern.Integers['bass_optional_mask'] := 1;
    try
      Saved := DecodeLearnedProductionCorpus(Data);
      Check(False, 'Accepted optional bass over an observed kick');
    except
      on E: EAudio do Check(Pos('Optional bass', E.Message) > 0, 'Wrong optional bass error');
    end;
    Pattern.Delete('bass_optional_mask');
    Saved := DecodeLearnedProductionCorpus(Data);
    Check(SolveBassSpace(Plan, Saved, 1, 0, False) = 0, 'Old style gained rests');
  finally
    Data.Free;
  end;
  Played := 0;
  Rested := 0;
  with Learned.DrumPatterns[0] do
  begin
    BassSteps[2] := 232;
    BassSteps[3] := 232;
  end;
  for I := 1 to 32 do
  begin
    Mask := SolveBassSpace(Plan, Learned, I, 0, False);
    Check(Mask = SolveBassSpace(Plan, Learned, I, 0, False), 'Rest solve changed on replay');
    Check(Mask in [0, 8, 12, 14], 'Orphan continuation after an omitted attack');
    if (Mask and 2) = 0 then Inc(Played) else Inc(Rested);
    Check((SolveBassSpace(Plan, Learned, I, 2, False) and 2) = 0, 'A locked accent was lost');
  end;
  Check((Played > 0) and (Rested > 0), 'Weak bass lost a legal interpretation');
  with Learned.DrumPatterns[0] do
  begin
    Steps[0, 0] := 0;
    BassSteps[0] := 232;
    BassOptionalMask := 1;
  end;
  Check(SolveBassSpace(Plan, Learned, 1, 0, True) = 1, 'Bar boundary restarted an omitted note');
  Learned.DrumPatterns[0].UnknownSteps := 1;
  Check(SolveBassSpace(Plan, Learned, 1, 0, False) = 0, 'Missing pitch gained a bass rest');
end;

procedure TestBassExpression;
const
  Levels: array[0..7] of Integer = (360000, 190000, 95000, 102000, 180000, 85000, 0, 65000);
var
  Grid, Copied: TProposedMusicalGrid;
  Learned, Restored: TLearnedProductionCorpus;
  Data, Pattern: TJSONObject;
  Request: TRhythmBarRequest;
  Solution: TRhythmBarSolution;
  I, Holds, Attacks: Integer;
begin
  Grid := Default(TProposedMusicalGrid);
  SetLength(Grid.Frames, 8);
  SetLength(Grid.Drums, 8);
  SetLength(Grid.Known, 8);
  Grid.SampleRate := 48000;
  Grid.TempoMicroseconds := 500000;
  for I := 0 to 7 do
  begin
    Grid.Known[I] := True;
    SetLength(Grid.Frames[I], 1);
    Grid.Frames[I][0].Action := caAttack;
    SetLength(Grid.Frames[I][0].Tones, 1);
    Grid.Frames[I][0].Tones[0].Pitch := 40 + Ord(I >= 5);
    Grid.Frames[I][0].Tones[0].Velocity := 104;
    Grid.Drums[I][2] := 78;
  end;
  Grid.Drums[0][0] := 110;
  Grid.Drums[4][0] := 100;
  Learned := LearnProductionCorpusFromGrid(Grid, DefaultAcousticProfile);
  Check((Length(Learned.DrumPatterns) = 1) and
    (Learned.DrumPatterns[0].BassSteps[2] = 104) and
    (Learned.DrumPatterns[0].BassCarryMask = 0), 'Missing dynamics changed the score');
  SetLength(Grid.LowBandLevels, 8);
  for I := 0 to 7 do Grid.LowBandLevels[I] := Levels[I];
  Copied := CopyProposedMusicalGrid(Grid);
  Copied.LowBandLevels[2] := 0;
  Learned := LearnProductionCorpusFromGrid(Grid, DefaultAcousticProfile);
  Check((Learned.DrumPatterns[0].BassSteps[2] = 52) and
    (Learned.DrumPatterns[0].BassSteps[6] = 104) and
    (Grid.Frames[2][0].Tones[0].Velocity = 104), 'Bass accent outside performance layer');
  Check(Learned.DrumPatterns[0].BassCarryMask = 12, 'Wrong bass continuation candidates');
  TestEntryPerformance(Learned, False);
  TestEntryPerformance(Learned, True);
  TestStyleBassInheritance(Learned);
  TestBassSpace(Grid);
  TestWindowInheritance(Learned);
  Data := EncodeLearnedProductionCorpus(Learned);
  try
    Restored := DecodeLearnedProductionCorpus(Data);
    Check((Restored.DrumPatterns[0].BassSteps[2] = 52) and
      (Restored.DrumPatterns[0].BassCarryMask = 12), 'Lost bass expression in style');
    Pattern := Data.Arrays['drum_patterns'].Objects[0];
    Pattern.Integers['bass_carry_mask'] := 1;
    try
      Restored := DecodeLearnedProductionCorpus(Data);
      Check(False, 'Accepted a carry at the start of a bar');
    except
      on E: EAudio do Check(Pos('bass carry', E.Message) > 0, 'Wrong mask error');
    end;
    Pattern.Delete('bass_carry_mask');
    Restored := DecodeLearnedProductionCorpus(Data);
    Check(Restored.DrumPatterns[0].BassCarryMask = 0, 'Old style gained carries');
  finally
    Data.Free;
  end;
  Request := DefaultRhythmBarRequest;
  Request.HasLearnedGroove := True;
  Request.Learned := Learned;
  Request.BarPlan.GroovePatternIndex := 0;
  Request.BarPlan.DrumDensityPercent := 80;
  Request.AllowKick := False;
  Holds := 0;
  Attacks := 0;
  for I := 1 to 24 do
  begin
    Request.Seed := I;
    Solution := SolveWfcRhythmBar(Request);
    Check(Solution.Solved and (Solution.Bass[5] in [rbtRoot, rbtAccent]),
      'New pitch or weak repeat became an invalid solution');
    case Solution.Bass[2] of
      rbtHold: Inc(Holds);
      rbtAccent, rbtRoot: Inc(Attacks);
      else Check(False, 'Weak repeat became a rest');
    end;
  end;
  Check((Holds > 0) and (Attacks > 0), 'Repeats never explored both choices');
  Request.HasPinnedSteps := True;
  Request.PinnedSteps[2] := True;
  Request.PinnedBass[2] := rbtRoot;
  Solution := SolveWfcRhythmBar(Request);
  Check(Solution.Solved and (Solution.Bass[2] = rbtRoot), 'Ignored re-pick lock');
  Grid.Known[2] := False;
  Grid.Frames[5][0].Action := caHold;
  Learned := LearnProductionCorpusFromGrid(Grid, DefaultAcousticProfile);
  Check((Learned.DrumPatterns[0].BassCarryMask = 0) and
    (Learned.DrumPatterns[0].BassSteps[5] = 232), 'Bridged missing evidence or changed hold');
end;

procedure TestLearnedEntrances;
var
  Windows: array[0..3] of TEntryWindow;
  Profiles: array[0..3] of TAcousticProfile;
  Cues, Test: TEntryCues;
  Plan, Again: TEntryPlan;
  A, B, Mix: TLearnedProductionCorpus;
  Data: TJSONObject;
  I, Delays: Integer;
begin
  for I := 0 to 3 do
  begin
    Windows[I].SourceIndex := 0;
    Windows[I].SampleRate := 24000;
    Windows[I].Frames := 360000;
    Windows[I].Start := I * Windows[I].Frames;
    Windows[I].Rms := 0.30;
    Windows[I].Weight := 1;
    Profiles[I] := DefaultAcousticProfile;
    Profiles[I].Valid := True;
    Profiles[I].BassPulse01 := 0.8;
    Profiles[I].SubWeight01 := 0.7;
    Profiles[I].DrumPresence01 := 0.9;
    Profiles[I].AttackSoftness01 := 0.45;
  end;
  Cues := LearnEntryCues(Windows, Profiles);
  Check(not SolveEntryPlan(Cues, 40, 42).Solved, 'A flat recording acquired an entrance');
  Windows[0].Rms := 0.10;
  Profiles[0].BassPulse01 := 0;
  Profiles[0].SubWeight01 := 0.1;
  Profiles[0].DrumPresence01 := 0;
  Cues := LearnEntryCues(Windows, Profiles);
  Check((Cues[erBass].Position = 0.25) and (Cues[erKit].Position = 0.25) and
    (Cues[erLead].Support = 0), 'Lost an independent low and percussion rise');
  Windows[0].SourceIndex := 1;
  Test := LearnEntryCues(Windows, Profiles);
  Check(Test[erKit].Support = 0, 'Learned a transition between separate recordings');
  Windows[0].SourceIndex := 0;
  Inc(Windows[1].Start);
  Test := LearnEntryCues(Windows, Profiles);
  Check(Test[erKit].Support = 0, 'A gap in the selection became a transition');
  Dec(Windows[1].Start);
  A := DefaultLearnedProductionCorpus;
  A.Valid := True;
  A.SourceClipCount := 1;
  A.SourceBarCount := 6;
  B := A;
  A.EntryCues := Cues;
  Mix := BlendProductionCorpora([A, B], [1.0, 1.0]);
  Check((Abs(Mix.EntryCues[erKit].Support - 0.5) < 1e-6) and
    (Mix.EntryCues[erKit].Position = 0.25), 'Blending moved a late entrance towards zero');
  Data := EncodeLearnedProductionCorpus(Mix);
  try
    Mix := DecodeLearnedProductionCorpus(Data);
    Data.Objects['entry_cues_v1'].Objects['bass'].Floats['position'] := 1.1;
    try
      DecodeLearnedProductionCorpus(Data);
      Check(False, 'Accepted an entrance outside the take');
    except
      on E: EAudio do Check(Pos('entry', LowerCase(E.Message)) > 0, 'Wrong cue error');
    end;
    Data.Delete('entry_cues_v1');
    B := DecodeLearnedProductionCorpus(Data);
    Check(not SolveEntryPlan(B.EntryCues, 40, 1).Solved, 'Legacy style gained a new solve');
  finally
    Data.Free;
  end;
  Delays := 0;
  for I := 1 to 64 do
  begin
    Plan := SolveEntryPlan(Mix.EntryCues, 40, I);
    Again := SolveEntryPlan(Mix.EntryCues, 40, I);
    Check(Plan.Solved and (Plan.FirstBar[erLead] = 0) and
      (Plan.FirstBar[erKit] = Plan.FirstBar[erBass]) and
      (Plan.FirstBar[erKit] = Again.FirstBar[erKit]), 'Entry choice lost linkage or replay');
    if Plan.FirstBar[erKit] > 0 then
    begin
      Inc(Delays);
      Check((Plan.FirstBar[erKit] in [9..11]) and (Plan.OpeningLevel in [56..59]),
        'WFC did not follow the measured relative time and level');
    end;
  end;
  Check((Delays > 0) and (Delays < 64), 'Entry graph did not explore both choices');
end;

procedure TestUncertainGroove;
var
  Grid: TProposedMusicalGrid;
  Partial, Full, Mixed, ReadBack: TLearnedProductionCorpus;
  Request: TRhythmBarRequest;
  Bar: TRhythmBarSolution;
  Data, Pattern: TJSONObject;
  I, J, Notes, Rests: Integer;
begin
  Grid := Default(TProposedMusicalGrid);
  Grid.SampleRate := 48000;
  Grid.TempoMicroseconds := 500000;
  SetLength(Grid.Frames, 8);
  SetLength(Grid.Drums, 8);
  SetLength(Grid.Known, 8);
  SetLength(Grid.PitchOrigins, 8);
  for I := 0 to 7 do
  begin
    Grid.Known[I] := True;
    Grid.PitchOrigins[I] := mppSpectral;
    Grid.Drums[I][2] := 78;
    SetLength(Grid.Frames[I], 2);
    for J := 0 to 1 do
      with Grid.Frames[I][J] do
      begin
        Action := caAttack;
        SetLength(Tones, 1);
        Tones[0].Pitch := 40 + J * 12;
        Tones[0].Velocity := 96;
      end;
  end;
  Grid.Drums[0][0] := 110;
  Grid.Drums[4][0] := 100;
  Grid.Drums[5][2] := 0;
  Grid.PitchOrigins[5] := mppSilence;
  Grid.Frames[5] := nil;
  Full := LearnProductionCorpusFromGrid(Grid, DefaultAcousticProfile);
  Check(not Full.HasStepCoverage, 'Full evidence should keep the existing wire format');
  { A caller can mask an existing pitch estimate without removing its drum. }
  Grid.Known[3] := False;
  Partial := LearnProductionCorpusFromGrid(Grid, DefaultAcousticProfile);
  Check(Partial.Valid and Partial.HasStepCoverage and (Partial.StepCoverage[3] = 0) and
    (Partial.StepCoverage[5] = 1) and (Partial.BassStepProb[3] = 0) and
    (Partial.ChordStepProb[3] = 0) and (Partial.DrumStepProb[2, 3] = 1),
    'Missing pitch voted, or erased independently measured drums');
  Check((Length(Partial.DrumPatterns) = 1) and (Partial.DrumPatterns[0].UnknownSteps = 8) and
    (Partial.DrumPatterns[0].SilentSteps = 32) and (Partial.DrumPatterns[0].Steps[2, 3] > 0),
    'Pitch and drum evidence are not independent');
  Data := EncodeLearnedProductionCorpus(Partial);
  try
    ReadBack := DecodeLearnedProductionCorpus(Data);
    Check((ReadBack.DrumPatterns[0].UnknownSteps = 8) and ReadBack.HasStepCoverage and
      (ReadBack.StepCoverage[3] = 0), 'Missing pitch lost in a saved style');
    Pattern := Data.Arrays['drum_patterns'].Objects[0];
    Pattern.Integers['unknown_steps'] := 40;
    try
      DecodeLearnedProductionCorpus(Data);
      Check(False, 'Accepted missing and silent on the same step');
    except
      on E: EAudio do Check(Pos('Unknown step', E.Message) > 0, 'Wrong contradiction error');
    end;
    Pattern.Integers['unknown_steps'] := 8;
    Data.Arrays['step_coverage'].Floats[3] := -0.5;
    try
      DecodeLearnedProductionCorpus(Data);
      Check(False, 'Accepted negative coverage');
    except
      on E: EAudio do Check(Pos('coverage', E.Message) > 0, 'Wrong coverage error');
    end;
  finally
    Data.Free;
  end;
  Mixed := BlendProductionCorpora([ReadBack, Full], [1.0, 1.0]);
  Check(Mixed.HasStepCoverage and (Abs(Mixed.StepCoverage[3] - 0.5) < 1e-6) and
    (Mixed.BassStepProb[3] = 1) and (Mixed.ChordStepProb[3] = 1) and
    (Mixed.BassStepProb[5] = 0) and (Length(Mixed.DrumPatterns) = 2),
    'Missing evidence diluted the measured attack during pooling');
  Mixed := BlendProductionCorpora([Mixed, Partial], [1.0, 1.0]);
  Check((Abs(Mixed.StepCoverage[3] - 0.25) < 1e-6) and (Mixed.BassStepProb[3] = 1),
    'Reblending converted an unknown into a rest');
  Request := DefaultRhythmBarRequest;
  Request.HasLearnedGroove := True;
  Request.Learned := ReadBack;
  Request.BarPlan.GroovePatternIndex := 0;
  Request.BarPlan.DrumDensityPercent := 80;
  Request.AllowKick := False;
  Check((SelectedBassStep(Request.BarPlan, ReadBack, 3) = -1) and
    (SelectedBassStep(Request.BarPlan, ReadBack, 5) = 0), 'Collapsed missing pitch to silence');
  Notes := 0;
  Rests := 0;
  for I := 1 to 64 do
  begin
    Request.Seed := I;
    Bar := SolveWfcRhythmBar(Request);
    Check(Bar.Solved and (Bar.Bass[5] = rbtRest), 'Changed a measured rest');
    if Bar.Bass[3] = rbtRest then Inc(Rests) else Inc(Notes);
  end;
  Check((Notes > 0) and (Rests > 0), 'Uncertain step did not allow both sound and rest');
end;

procedure TestBassPocket;
var
  LRequest: TRhythmBarRequest;
  LBar: TRhythmBarSolution;
  I: Integer;
begin
  LRequest := DefaultRhythmBarRequest;
  LRequest.HasLearnedGroove := True;
  LRequest.Learned.Valid := True;
  LRequest.Learned.HasLearnedGroove := True;
  SetLength(LRequest.Learned.DrumPatterns, 1);
  LRequest.BarPlan.GroovePatternIndex := 0;
  Check(SelectedBassStep(LRequest.BarPlan, LRequest.Learned, 0) = -1, 'Missing bass treated as rest');
  LRequest.Learned.DrumPatterns[0].HasBassPocket := True;
  for I := 0 to 7 do
    if Odd(I) then LRequest.Learned.DrumPatterns[0].BassSteps[I] := 88;
  LBar := SolveWfcRhythmBar(LRequest);
  Check(LBar.Solved, 'Bass pocket contradiction');
  for I := 0 to 7 do
    if Odd(I) then
      Check(LBar.Bass[I] in [rbtRoot, rbtAccent], 'Lost measured attack')
    else
      Check(LBar.Bass[I] = rbtRest, 'Filled measured bass rest');
  LRequest.BarPlan.DrumDensityPercent := 90;
  LRequest.Learned.DrumStepProb[0, 1] := 0.9;
  LRequest.Learned.DrumPatterns[0].SilentSteps := $55;
  LRequest.Learned.DrumSuggestions[0, 0] := 1;
  LBar := SolveWfcRhythmBar(LRequest);
  Check(LBar.Solved, 'Confirmed rests made rhythm unsolvable');
  for I := 0 to 7 do
    if not Odd(I) then
      Check((LBar.Kick[I] = rktRest) and (LBar.Snare[I] = rstRest) and
        (LBar.Hat[I] = rhtRest), 'Filled a confirmed silent step');
  Check((LBar.KickCount + LBar.SnareMainCount + LBar.HatCount) > 0,
    'Missing evidence closed all drum lanes');
  LRequest.HasPinnedSteps := True;
  LRequest.PinnedSteps[3] := True;
  LRequest.PinnedKick[3] := rktAccent;
  LRequest.KitRestMask := 1 shl 3;
  try
    LBar := SolveWfcRhythmBar(LRequest);
    Check(False, 'Conflicting kit lock discarded');
  except
    on E: EArgumentException do
      Check(Pos('step 3', E.Message) > 0, 'Conflict omitted drum step');
  end;
end;

procedure TestDirectionSettings;
var
  LSettings, LData, LRequired: TJSONObject;
  D: TCompositionDirections;
  LRejected: Boolean;
begin
  LSettings := TJSONObject.Create;
  try
    LData := TJSONObject.Create(['version', 1, 'wait_for_guitar', True,
      'prefer_bass_accents', True, 'focus_end_ms', 12000, 'phrase_end_step', 12]);
    LSettings.Add('directions', LData);
    ValidateStudioMultiGraphOverrides(LSettings);
    D := DecodeCompositionDirections(LSettings);
    Check(D.Enabled and D.WaitForGuitar and D.PreferBassAccents and
      (D.GuitarFocus.EndMs = 12000) and (D.PhraseEndStep = 12) and (D.ReturnBar = 0), 'Lost Studio directions');
    Check(D.FollowContour and D.FollowBreaks and D.FollowPairs, 'Missing contour or backing default');
    LData.Add('follow_pairs', False);
    Check(not DecodeCompositionDirections(LSettings).FollowPairs, 'Pair override ignored');
    LData.Add('follow_breaks', False);
    Check(not DecodeCompositionDirections(LSettings).FollowBreaks, 'Backing override ignored');
    LData.Add('require_breaks', True);
    LRejected := False;
    try
      DecodeCompositionDirections(LSettings);
    except
      on EAudio do LRejected := True;
    end;
    Check(LRejected, 'Contradictory break controls accepted');
    LData.Booleans['follow_breaks'] := True;
    Check(DecodeCompositionDirections(LSettings).RequireBreaks, 'Required break lost');
    LData.Add('follow_contour', False);
    Check(not DecodeCompositionDirections(LSettings).FollowContour, 'Explicit contour override ignored');
    LData.Add('return_bar', -1);
    Check(DecodeCompositionDirections(LSettings).ReturnBar = -1, 'Disabled return lost');
    LData.Integers['return_bar'] := 9;
    Check(DecodeCompositionDirections(LSettings).ReturnBar = 9, 'Required return lost');
    LData.Integers['return_bar'] := 4;
    LRejected := False;
    try
      ValidateStudioMultiGraphOverrides(LSettings);
    except
      on E: EAudio do LRejected := True;
    end;
    Check(LRejected, 'Mid-phrase return accepted');
    LData.Delete('return_bar');
    LData.Add('focus_start_ms', 12000);
    LRejected := False;
    try
      ValidateStudioMultiGraphOverrides(LSettings);
    except
      on E: EAudio do LRejected := True;
    end;
    Check(LRejected, 'Empty source passage accepted');
    LData.Delete('focus_start_ms');
    LData.Add('unrecognized_lock', True);
    LRejected := False;
    try
      ValidateStudioMultiGraphOverrides(LSettings);
    except
      on E: EAudio do LRejected := True;
    end;
    Check(LRejected, 'Unrecognized lock ignored');
    LData.Clear;
    LData.Add('version', 1);
    LData.Add('opening', False);
    LData.Add('replies', 'single');
    ValidateStudioMultiGraphOverrides(LSettings);
    D := DecodeCompositionDirections(LSettings);
    Check(not D.Enabled and (D.Replies = rmSingle), 'Reply control enabled a hook');
    LData.Strings['replies'] := 'through';
    Check(DecodeCompositionDirections(LSettings).Replies = rmThrough, 'Lost backing override');
    LData.Strings['replies'] := 'force';
    LRejected := False;
    try
      ValidateStudioMultiGraphOverrides(LSettings);
    except
      on EAudio do LRejected := True;
    end;
    Check(LRejected, 'Unknown reply mode accepted');
    LData.Strings['replies'] := 'auto';
    LData.Add('wait_for_guitar', True);
    LRejected := False;
    try
      DecodeCompositionDirections(LSettings);
    except
      on EAudio do LRejected := True;
    end;
    Check(LRejected, 'Wait accepted without an opening');
  finally
    LSettings.Free;
  end;

  { Requiring a source figure is explicit and focus-bound. Omitting it keeps
    the old soft/default behavior, including disabling the soft preference. }
  LSettings := TJSONObject.Create;
  try
    LData := TJSONObject.Create(['version', 1, 'opening', True,
      'source_id', StringOfChar('a', 64), 'focus_start_ms', 100,
      'focus_end_ms', 12100, 'require_figure', True]);
    LSettings.Add('directions', LData);
    ValidateStudioMultiGraphOverrides(LSettings);
    D := DecodeCompositionDirections(LSettings);
    Check(D.Enabled and D.RequireFigure and
      (D.GuitarFocus.SourceId = StringOfChar('a', 64)) and
      (D.GuitarFocus.StartMs = 100) and (D.GuitarFocus.EndMs = 12100),
      'Explicit focused figure requirement was not decoded');

    LData.Delete('require_figure');
    ValidateStudioMultiGraphOverrides(LSettings);
    Check(not DecodeCompositionDirections(LSettings).RequireFigure,
      'Omitted figure requirement did not default off');
    LSettings.Add('match_phrase_backing', False);
    ValidateStudioMultiGraphOverrides(LSettings);
    Check(not DecodeCompositionDirections(LSettings).RequireFigure,
      'Disabling the soft phrase preference created a hard requirement');
    LSettings.Delete('match_phrase_backing');

    LData.Add('require_figure', 1);
    LRejected := False;
    try
      ValidateStudioMultiGraphOverrides(LSettings);
    except
      on EAudio do LRejected := True;
    end;
    Check(LRejected, 'Nonboolean figure requirement accepted');
    LData.Delete('require_figure');
    LData.Add('require_figure', True);

    LRequired := TJSONObject.Create(['version', 1, 'opening', True,
      'require_figure', True]);
    LSettings.Objects['directions'] := LRequired;
    LRejected := False;
    try
      ValidateStudioMultiGraphOverrides(LSettings);
    except
      on EAudio do LRejected := True;
    end;
    Check(LRejected, 'Figure requirement without a focus accepted');

    LRequired.Add('focus_end_ms', 12000);
    LRequired.Booleans['opening'] := False;
    LRejected := False;
    try
      ValidateStudioMultiGraphOverrides(LSettings);
    except
      on EAudio do LRejected := True;
    end;
    Check(LRejected, 'Figure requirement enabled a disabled opening');

    LRequired.Booleans['opening'] := True;
    LSettings.Add('disable_learned_groove', True);
    LRejected := False;
    try
      ValidateStudioMultiGraphOverrides(LSettings);
    except
      on EAudio do LRejected := True;
    end;
    Check(LRejected, 'Required figure accepted with Learned Groove disabled');
    LSettings.Delete('disable_learned_groove');
    LSettings.Add('disable_learned_motifs', True);
    LRejected := False;
    try
      ValidateStudioMultiGraphOverrides(LSettings);
    except
      on EAudio do LRejected := True;
    end;
    Check(LRejected, 'Required figure accepted with Learned Motifs disabled');
  finally
    LSettings.Free;
  end;

  { Developing a return is opt-in and only meaningful when an exposed
    contour will actually return. Keep these transport failures separate
    from the musical candidate tests below. }
  LSettings := TJSONObject.Create;
  try
    LData := TJSONObject.Create(['version', 1, 'opening', True,
      'follow_contour', True, 'return_bar', 3, 'develop_answer', True]);
    LSettings.Add('directions', LData);
    ValidateStudioMultiGraphOverrides(LSettings);
    D := DecodeCompositionDirections(LSettings);
    Check(D.DevelopAnswer and D.Enabled and D.FollowContour and
      (D.ReturnBar = 3), 'Developed answer direction was not decoded');

    LData.Delete('develop_answer');
    Check(not DecodeCompositionDirections(LSettings).DevelopAnswer,
      'Omitted developed answer did not default off');
    LData.Add('develop_answer', 1);
    LRejected := False;
    try
      ValidateStudioMultiGraphOverrides(LSettings);
    except
      on EAudio do LRejected := True;
    end;
    Check(LRejected, 'Nonboolean developed answer accepted');

    LData.Delete('develop_answer');
    LData.Add('develop_answer', True);
    LData.Booleans['opening'] := False;
    LRejected := False;
    try
      ValidateStudioMultiGraphOverrides(LSettings);
    except
      on EAudio do LRejected := True;
    end;
    Check(LRejected, 'Developed answer enabled a disabled opening');

    LData.Booleans['opening'] := True;
    LData.Booleans['follow_contour'] := False;
    LRejected := False;
    try
      ValidateStudioMultiGraphOverrides(LSettings);
    except
      on EAudio do LRejected := True;
    end;
    Check(LRejected, 'Developed answer ignored disabled contour');

    LData.Booleans['follow_contour'] := True;
    LData.Integers['return_bar'] := -1;
    LRejected := False;
    try
      ValidateStudioMultiGraphOverrides(LSettings);
    except
      on EAudio do LRejected := True;
    end;
    Check(LRejected, 'Developed answer accepted without a return');
  finally
    LSettings.Free;
  end;
end;

procedure TestOpening;
var
  LBank, LDetached: TLearnedMotifBank;
  LPassage: TPassageSelection;
  I: Integer;
  LGuide: TCompositionDirections;
  LFirst, LSecond: THookPlan;
begin
  LBank := MakeBank('A', RiffLead or RiffHarmony, 0);
  LGuide := DefaultCompositionDirections;
  LGuide.GuitarFocus.SourceId := 'A';
  LGuide.GuitarFocus.StartMs := 89478000;
  LGuide.GuitarFocus.EndMs := 89489000;
  LGuide.PreferBassAccents := True;
  LGuide.WaitForGuitar := True;
  LGuide.PhraseEndStep := 12;
  LPassage := Default(TPassageSelection);
  LPassage.Focus := LGuide.GuitarFocus;
  ConsiderPassage(LPassage, LBank);
  LDetached := CopyLearnedMotifBank(LBank);
  LDetached.Motifs[0].Examples[0].FirstFrame := 0;
  LDetached.Motifs[0].Examples[0].EndFrame := 192000;
  LDetached.Motifs[0].Examples[0].SourceId := 'B';
  ReservePassage(LPassage, LDetached);
  Check(LDetached.Motifs[0].Examples[0].SourceId = 'B', 'Focus displaced a different source');
  LDetached.Motifs[0].Examples[0].SourceId := 'A';
  LDetached.Motifs[0].Weight := 0.25;
  ReservePassage(LPassage, LDetached);
  ReservePassage(LPassage, LDetached);
  Check((LDetached.Motifs[0].Examples[0].FirstFrame = (Int64(1) shl 32) + 113) and
    (LDetached.Motifs[0].Weight = 0.25) and (LBank.Motifs[0].Weight <> 0.25),
    'Focus lost its source frame or changed the bank share');
  LFirst := SolveHook(LBank, LGuide, 2026);
  Check(LFirst.Status = gnsSolved, LFirst.Detail);
  Check(LFirst.EndingCounts[12] = LFirst.CandidateCount, 'Displayed unsupported phrase end');
  Check((LFirst.KitEligible = 12) and (LFirst.FocusMatches = 1) and
    (LFirst.ClosestDifferences >= 2), 'Opening evidence or similarity');
  Check(LFirst.HarmonyVelocityPercent = 100, 'Created movement without evidence');
  for I := 0 to 15 do
    LDetached.Motifs[0].ExprFlags[I] := CLgfMoving;
  LSecond := SolveHook(LDetached, LGuide, 2026);
  Check((LSecond.Status = gnsSolved) and (LSecond.HarmonyVelocityPercent = 45) and
    (LSecond.CandidateCount = LFirst.CandidateCount), 'Focused expression removed a legal choice');
  LGuide.WaitForGuitar := False;
  LSecond := SolveHook(LDetached, LGuide, 2026);
  Check(LSecond.HarmonyVelocityPercent = 100, 'Automatic arrangement inherited an opening reduction');
  LGuide.WaitForGuitar := True;
  LGuide.PhraseEndStep := 14;
  LSecond := SolveHook(LBank, LGuide, 2026);
  Check((LSecond.Status = gnsSolved) and
    (LSecond.KitEligible = LFirst.KitEligible + 2), 'Moved entrance');
  LGuide.LatestEligibleStep := 12;
  LSecond := SolveHook(LBank, LGuide, 2026);
  Check((LSecond.Status = gnsContradiction) and (Pos('14', LSecond.Detail) > 0),
    'Conflicting drum limit was ignored');
  LGuide.PhraseEndStep := 0;
  LSecond := SolveHook(LBank, LGuide, 2026);
  Check((LSecond.Status = gnsSolved) and (LSecond.PhraseEnd <= 12),
    'Drum window did not restrict upstream choices');
  LGuide.WaitForGuitar := False;
  LBank := MakeBank('B', RiffHarmony, 2);
  LSecond := SolveHook(LBank, LGuide, 2026);
  Check((LSecond.Status = gnsSolved) and (LSecond.BassLinks = 0) and
    (LSecond.KitEligible = 0), 'Preference blocked a legal exception');
end;

procedure TestReturns;
var
  B, LOther: TLearnedMotifBank;
  O: TPhraseGraphOptions;
  P: TPhrasePlan;
  G: TCompositionDirections;
  J, R: TJSONObject;
  I: Integer;
  LRejected, LPlayed: Boolean;

  procedure ExpectConflict(const AReason: String);
  begin
    try
      SolvePhrasePlan(O);
    except
      on E: EArgumentException do Exit;
    end;
    Check(False, AReason);
  end;

begin
  B := MakeBank('return', RiffHarmony or RiffLead, 10, True);
  with B.Motifs[0].Examples[0].Recurrence do
    Check((Lag = 2) and (Shift = 5) and (Matches = 16) and (LeadMatches = 16) and
      (FirstFrame = (Int64(1) shl 32) + 113 + 32 * 12000) and
      (EndFrame = FirstFrame + 16 * 12000), 'Transposed return after silence lost');
  LOther := MakeBank('bass', RiffHarmony, 10, True);
  Check(LOther.Motifs[0].Examples[0].Recurrence.Lag = 0, 'Inferred a hook from bass without lead');
  J := EncodeLearnedMotifBank(B);
  try
    B := DecodeLearnedMotifBank(J);
    R := J.Arrays['motifs'].Objects[0].Arrays['examples'].Objects[0];
    R.Objects['recurrence'].Integers['shift'] := 12;
    LRejected := False;
    try
      DecodeLearnedMotifBank(J);
    except
      on EAudio do LRejected := True;
    end;
    Check(LRejected, 'Invalid shift accepted');
    R.Delete('recurrence');
    Check(B.Motifs[0].Examples[0].Lead.Pitch[2] = 61, 'Lost octave crossing in saved example');
    R.Arrays['lead_attacks'].Integers[2] := 128;
    LRejected := False;
    try
      DecodeLearnedMotifBank(J);
    except
      on EAudio do LRejected := True;
    end;
    Check(LRejected, 'Out of range source note accepted');
    R.Arrays['lead_attacks'].Integers[2] := 61;
    Check(B.Motifs[0].Examples[0].Lead.BassMatches = [0..15],
      'The measured bass and guitar octaves were lost in the saved style');
    R.Arrays['lead_bass_steps'].Integers[1] := 0;
    LRejected := False;
    try
      DecodeLearnedMotifBank(J);
    except
      on EAudio do LRejected := True;
    end;
    Check(LRejected, 'Duplicate bass evidence accepted');
    R.Arrays['lead_bass_steps'].Integers[1] := 1;
    R.Arrays['lead_attacks'].Integers[2] := -1;
    LRejected := False;
    try
      DecodeLearnedMotifBank(J);
    except
      on EAudio do LRejected := True;
    end;
    Check(LRejected, 'Matched a missing lead pitch to the bass');
    R.Delete('lead_bass_steps');
    Check(DecodeLearnedMotifBank(J).Motifs[0].Examples[0].Lead.BassMatches = [],
      'Invented a bass link in a legacy style');
    R.Delete('lead_attacks');
    Check(DecodeLearnedMotifBank(J).Motifs[0].Examples[0].Lead.Known = [],
      'Invented lead pitches for an older style');
    Check(DecodeLearnedMotifBank(J).Motifs[0].Examples[0].Recurrence.Lag = 0,
      'Made up a return in an older style');
  finally
    J.Free;
  end;
  O := Default(TPhraseGraphOptions);
  O.LearnedMotifs := BlendMotifBanks([B, LOther, MakeBank('other', 0, 0)], [0.6, 0.2, 0.2]);
  Check((Length(O.LearnedMotifs.Motifs) >= 3) and
    (O.LearnedMotifs.Motifs[0].Examples[0].Recurrence.Shift = 5), 'Blend lost return evidence');
  Check((O.LearnedMotifs.Motifs[0].Examples[0].Lead.Known = [0..15]) and
    (O.LearnedMotifs.Motifs[0].Examples[0].Lead.Pitch[2] = 61), 'Blend lost the measured line');
  O.BarCount := 6;
  O.ProductionPlan.Enabled := True;
  O.ProductionPlan.Solved := True;
  SetLength(O.ProductionPlan.Bars, 6);
  for I := 0 to 5 do
    with O.ProductionPlan.Bars[I] do
    begin
      Arc := pakPulse;
      Section := pskThemeA;
      BarInSection := I mod 4;
      SectionBlockIdx := I div 4;
    end;
  G := DefaultCompositionDirections;
  G.PhraseEndStep := 12;
  { Keep the measured head deterministic, then give the phrase graph a full bank. }
  SetLength(B.Motifs, 1);
  O.Opening := SolveHook(B, G, 2026);
  Check((O.Opening.Status = gnsSolved) and (O.Opening.Head = 0), 'Missing test opening');
  LPlayed := False;
  for I := 1 to 16 do
  begin
    O.Seed := I;
    P := SolvePhrasePlan(O);
    Check(P.Solved and P.Phrases[0].PlaysHook and not P.Phrases[1].ReturnSuggested and
      P.Phrases[2].ReturnSuggested and (P.Phrases[2].ReturnWeight > 0) and
      not P.Phrases[2].ReturnPinned, 'Lost soft theme suggestion');
    Check((P.Phrases[0].Theme[0].Weight = 0) and (P.Phrases[2].Theme[0].Weight = 0),
      'Automatic theme weighting competed with an explicit opening');
    LPlayed := LPlayed or P.Phrases[2].PlaysHook;
  end;
  Check(LPlayed, 'WFC never selected supported return');
  O.ProductionPlan.Bars[4].Arc := pakDrop;
  P := SolvePhrasePlan(O);
  Check(not P.Phrases[2].ReturnSuggested, 'Suggested return in drop');
  O.ProductionPlan.Bars[4].Arc := pakPulse;
  O.ProductionPlan.Bars[4].Section := pskContrastB;
  P := SolvePhrasePlan(O);
  Check(not P.Phrases[2].ReturnSuggested, 'Suggested return in a contrasting section');
  O.ProductionPlan.Bars[4].Section := pskThemeA;
  O.Opening.HeadExample.Recurrence := Default(TMotifReturn);
  P := SolvePhrasePlan(O);
  Check(not P.Phrases[2].ReturnSuggested, 'Invented recurrence with no evidence');
  O.Opening.HeadExample := B.Motifs[0].Examples[0];
  O.Opening.ReturnBar := -1;
  P := SolvePhrasePlan(O);
  Check(P.Phrases[0].PlaysHook and not P.Phrases[2].ReturnSuggested and
    not P.Phrases[2].PlaysHook, 'Opening only lost');
  O.Opening.ReturnBar := 3;
  P := SolvePhrasePlan(O);
  Check(P.Solved and P.Phrases[1].ReturnPinned and P.Phrases[1].PlaysHook,
    'Immediate required repeat blocked by anti-cloning');
  O.Opening.ReturnBar := 5;
  O.TotalCells := 44;
  P := SolvePhrasePlan(O);
  Check(P.Solved and P.Phrases[2].ReturnPinned and P.Phrases[2].PlaysHook,
    'Required return lost at exact end');
  O.TotalCells := 43;
  ExpectConflict('Truncated hook accepted');
  O.TotalCells := 48;
  SetLength(O.Pins, 1);
  O.Pins[0].PhraseIndex := 2;
  O.Pins[0].RoleToken := 'phr_breath';
  ExpectConflict('Hook overrode a role pin');
  O.Pins[0].RoleToken := '';
  O.Pins[0].DensityToken := 'cd_tacet';
  ExpectConflict('Hook overrode silence');
  O.Opening.ReturnBar := 0;
  P := SolvePhrasePlan(O);
  Check(P.Solved and not P.Phrases[2].PlaysHook and not P.Phrases[2].ReturnSuggested,
    'Suggestion ignored silence');
end;

procedure TestMovingRegisters;
var
  Plan: THookPlan;
  I: Integer;
begin
  Plan := Default(THookPlan);
  Plan.Split := 14;
  Plan.Contour.Known := [1, 4..6];
  for I := 0 to 15 do Plan.Motif.ExprFlags[I] := CLgfMoving;
  Plan.Contour.Pitch[1] := 53;
  Plan.Contour.Pitch[4] := 79;
  Plan.Motif.SubCount[4] := 2;
  Plan.Motif.SubDelta1[4] := -4;
  Plan.Contour.Pitch[5] := 75;
  Plan.Contour.Pitch[6] := 74;
  Check((FitMovingContour(Plan, 1, 19) = 72) and
    (FitMovingContour(Plan, 4, 19) = 74) and
    (FitMovingContour(Plan, 5, 19) = 70) and
    (FitMovingContour(Plan, 6, 19) = 69), 'Split-note octave jump');
  Plan.Split := 5;
  Check(FitMovingContour(Plan, 5, 19) = 82, 'Register leaked across the join');
  Plan.Split := 14;
  Plan.Motif.SharedRiff[4].Partners := RiffLead;
  Check(FitMovingContour(Plan, 5, 19) = 82, 'Register leaked across a shared anchor');
  Plan.Motif.SharedRiff[4].Partners := 0;
  Plan.Contour.Pitch[4] := 54;
  Plan.Contour.Pitch[5] := 52;
  Plan.Contour.Pitch[6] := 50;
  Plan.Motif.SubCount[6] := 3;
  Plan.Motif.SubDelta1[6] := 3;
  Plan.Motif.SubDelta2[6] := -4;
  Check((FitMovingContour(Plan, 4, -9) = 57) and
    (FitMovingContour(Plan, 6, -9) = 53), 'Lower triplet note clipped');
  Plan.Contour.Pitch[4] := 114;
  Plan.Contour.Pitch[5] := 8;
  for I := 4 to 6 do
    Check(FitMovingContour(Plan, I, 7) in [40..82], 'Unplayable octave fallback');
  Plan := Default(THookPlan);
  Plan.Contour.Known := [1, 2];
  Plan.PairSteps := [1, 2];
  Plan.Contour.Pitch[1] := 29;
  Plan.Contour.Pitch[2] := 81;
  Plan.Contour.Pairs[2][0].Lower := 81;
  Plan.Contour.Pairs[2][0].Upper := 85;
  Check(FitMovingContour(Plan, 2, 0) = 69, 'Range fallback clipped the upper paired pitch');
end;

procedure TestBackingMeasurement;
const
  Rate = 8000;
  StepFrames = 1600;
var
  Samples: TAudioSamples;
  Clip: TAudioClip;
  Clock: TMusicalCellOffsets;
  Observed: TMusicalProposalFlags;
  Grid: TProposedMusicalGrid;
  I, J, Mode: Integer;
  Time, Treble, Body, Left, Right: Double;
  LExpected: Boolean;
begin
  SetLength(Clock, 17);
  for I := 0 to 16 do Clock[I] := StepFrames * I;
  SetLength(Samples, StepFrames * 16 * 2);
  for Mode := 0 to 17 do
  begin
    for I := 0 to StepFrames * 16 - 1 do
    begin
      J := I div StepFrames;
      Time := I / Rate;
      Treble := 0.3 * Sin(2 * Pi * 1400 * Time);
      Body := 0.3 * Sin(2 * Pi * 75 * Time) + 0.2 * Sin(2 * Pi * 300 * Time);
      { The backing alternates strong and soft pulses after the gap.
        Two isolated hits, a missing middle, or a single supporting
        pulse must not establish a continuing body. }
      if (Mode >= 11) and (J > 6) then
      begin
        if not (J in [7, 9]) then Body := 0;
        if (J = 8) and (Mode in [11, 14..17]) then
          Body := 0.17 * Sin(2 * Pi * 75 * Time) + 0.2 * Sin(2 * Pi * 300 * Time);
        if (Mode = 13) and (J = 8) then Body := 0.25 * Sin(2 * Pi * 75 * Time);
        if (Mode = 14) and (J = 9) then Body := 0;
      end;
      Left := Treble + Body;
      Right := Left;
      if J in [4..6] then
        case Mode of
          0: begin Left := Treble; Right := Treble; end;
          1: begin Left := Left * 0.18; Right := Left; end;
          2: Right := Treble - Body;
          3: if J = 5 then begin Left := Treble; Right := Treble; end;
          4: begin Left := 0; Right := 0; end;
          { A sounding lead partly fills the wider measurement band. }
          5: Left := Treble + 0.325 * Sin(2 * Pi * 650 * Time);
          { A short tail may precede two clear cells. A sustained
            half-cell or a single clear cell is insufficient. }
          6: if I >= 4 * StepFrames + StepFrames div 5 then Left := Treble;
          7: if I >= 4 * StepFrames + StepFrames div 2 then Left := Treble;
          8: if (J < 6) and (I >= 4 * StepFrames + StepFrames div 5) then Left := Treble;
          { Losing bass alone must not mute a continuing lower voice. }
          9: Left := Treble + 0.2 * Sin(2 * Pi * 300 * Time);
          10: Left := Treble + 0.375 * Sin(2 * Pi * 450 * Time);
          11..14: Left := Treble + 0.09 * Sin(2 * Pi * 75 * Time);
          15: Left := Treble + 0.2 * Sin(2 * Pi * 300 * Time);
          { The bass rises an octave. Short attacks can disappear in
            the step average without the player ever taking a break. }
          16, 17:
            begin
              Left := Treble;
              if (I mod StepFrames) < (Mode - 15) * StepFrames div 8 then
                Left := Left + 0.3 * Sin(2 * Pi * 150 * Time);
            end;
        end;
      if Mode >= 5 then Right := Left;
      Samples[2 * I] := Left;
      Samples[2 * I + 1] := Right;
    end;
    Clip := TAudioClip.Create(Rate, 2, Samples);
    try
      Grid := Default(TProposedMusicalGrid);
      Grid.CellOffsets := Clock;
      MeasureBackingPerformance(Clip, Grid);
      Observed := Grid.BackingBreaks;
      Check(Length(Grid.LowBandLevels) = 16, 'Wrong bass clock');
      Check((Length(Grid.WeakLowBand) = 16) and not Grid.WeakLowBand[2],
        'Low-band support clock or sustained bass lost');
      if Mode = 0 then
        Check(Grid.WeakLowBand[5], 'Upper-only tone required a bass');
      if Mode in [1, 2, 4, 16, 17] then
        Check(not Grid.WeakLowBand[5], 'Fade, stereo bass, silence or short attack became optional');
      if Mode = 2 then
        Check(Grid.LowBandLevels[5] > 0.95 * Grid.LowBandLevels[2], 'Stereo bass cancelled');
      if Mode = 1 then
        Check(Grid.LowBandLevels[5] < 0.22 * Grid.LowBandLevels[2], 'Missed quiet bass level');
      Check(Length(Observed) = 16, 'Wrong backing clock');
      for J := 0 to 15 do
      begin
        LExpected := ((Mode in [0, 5, 6, 11]) and (J in [4..6])) or
          ((Mode = 7) and (J in [5, 6]));
        Check(Observed[J] = LExpected,
          Format('Backing detector mode %d step %d', [Mode, J]));
      end;
      if Mode = 0 then
      begin
        Clock[6] := Clock[5];
        Observed := MeasureBackingBreaks(Clip, Clock);
        Check(not Observed[5], 'Zero-duration evidence');
        Clock[6] := 6 * StepFrames;
      end;
    finally
      Clip.Free;
    end;
  end;
end;

procedure TestFocusedExchange;
var
  Bank, Answer: TLearnedMotifBank;
  Guide: TCompositionDirections;
  Plan, Replay: THookPlan;
  Seed, Kept, Free, PlayedThrough: Integer;
  procedure CheckOrdinary(const AReason: String);
  begin
    Replay := SolveHook(Bank, Guide, Kept);
    Check((Replay.Status = gnsSolved) and (Replay.ExchangeCandidates = 0) and
      not Replay.ExchangeSelected and (Replay.ExchangeSteps = []), AReason);
  end;
begin
  Bank := MakeBank('head', RiffHarmony or RiffLead, 0);
  Answer := MakeBank('answer', RiffHarmony or RiffLead, 0, False, False, False, False, 1);
  SetLength(Bank.Motifs, 2);
  Bank.Motifs[1] := Answer.Motifs[0];
  Bank.Motifs[0].Examples[0].Lead.BackingBreaks := [4, 5, 7, 8];
  Bank.Motifs[1].Examples[0].Lead.BackingBreaks := [3, 4];
  Guide := DefaultCompositionDirections;
  Guide.GuitarFocus.SourceId := 'head';
  Guide.GuitarFocus.StartMs := 89478000;
  Guide.GuitarFocus.EndMs := 89489000;
  Guide.PhraseEndStep := 12;
  Guide.WaitForGuitar := True;
  Kept := 0;
  Free := 0;
  PlayedThrough := 0;
  for Seed := 1 to 64 do
  begin
    Plan := SolveHook(Bank, Guide, Seed);
    Check((Plan.Status = gnsSolved) and (Plan.ExchangeCandidates = 1) and
      (Plan.ExchangeWeight = 2) and (Plan.CandidateCount > 1), 'Expected one complete exchange');
    if Plan.ExchangeSelected then
    begin
      Kept := Seed;
      Check((Plan.Head = 0) and (Plan.Answer = 1) and (Plan.Split = 6) and
        (Plan.AnswerStart = 2) and (Plan.ExchangeGroups = 2) and
        (Plan.ExchangeSteps = [4, 5, 7, 8]) and (Plan.BreakSteps = Plan.ExchangeSteps) and
        (Plan.PhraseEnd = 12) and (Plan.KitEligible = 12) and
        (Plan.ClosestDifferences >= 2), 'Wrong exchange or unsupported splice');
    end
    else
    begin
      if Plan.BreakSteps = [] then PlayedThrough := Seed;
      if (Plan.Head <> 0) or (Plan.Answer <> 1) or (Plan.Split <> 6) then Free := Seed;
    end;
    if (Kept > 0) and (Free > 0) and (PlayedThrough > 0) then Break;
  end;
  Check((Kept > 0) and (Free > 0) and (PlayedThrough > 0), 'Exchange suppressed a free choice');
  Replay := SolveHook(Bank, Guide, Kept);
  Check(Replay.ExchangeSelected and (Replay.ExchangeSteps = [4, 5, 7, 8]), 'Exchange replay');
  { The same two late attacks, but an extra release bridges the gap.
    Checking only whether the observed attacks are a subset would pass. }
  Bank.Motifs[1].Examples[0].Lead.BackingBreaks := [2..4];
  CheckOrdinary('A continuous release counted as two replies');
  Bank.Motifs[1].Examples[0].Lead.BackingBreaks := [3, 4];
  Bank.Motifs[1].SubOffsetQ[3] := 2;
  CheckOrdinary('A late pickup replaced an on-time answer');
  Bank.Motifs[1].SubOffsetQ[3] := 0;
  Bank.Motifs[0].Examples[0].Lead.BackingBreaks := [4, 5, 7, 9];
  CheckOrdinary('Nonadjacent steps confirmed an exchange');
  Bank.Motifs[0].Examples[0].Lead.BackingBreaks := [4, 5];
  Bank.Motifs[0].Examples[1] := Bank.Motifs[0].Examples[0];
  Bank.Motifs[0].Examples[1].Lead.BackingBreaks := [7, 8];
  Inc(Bank.Motifs[0].Examples[1].FirstFrame);
  Bank.Motifs[0].ExampleCount := 2;
  CheckOrdinary('Merged two observations to invent the relationship');
  Bank.Motifs[0].ExampleCount := 1;
  Bank.Motifs[0].Examples[0].Lead.BackingBreaks := [4, 5, 7, 8];
  Guide.PhraseEndStep := 8;
  CheckOrdinary('Ignored an earlier locked ending');
  Guide.PhraseEndStep := 12;
  Guide.FollowBreaks := False;
  CheckOrdinary('Ignored disabled breaks');
  Guide.FollowBreaks := True;
  Guide.GuitarFocus.SourceId := 'unrelated';
  CheckOrdinary('Offered a relationship from outside the focus');
  WriteLn('PASS focused exchange, gap, projection, ordinary alternatives and replay');
end;

procedure TestHookAnswers;
var
  Bank, Tail: TLearnedMotifBank;
  Guide: TCompositionDirections;
  Plan: THookPlan;
  Selected, Again: THookAnswer;
  I, Seed, Root, Shift: Integer;
  function Exchange: THookPlan;
  var
    S: Integer;
  begin
    for S := 1 to 64 do
    begin
      Result := SolveHook(Bank, Guide, S);
      if Result.ExchangeSelected and (Result.Answer = 1) then Exit;
    end;
    raise Exception.Create('Missing focused hook for answer test');
  end;
begin
  Bank := MakeBank('head', RiffHarmony or RiffLead, 0);
  Tail := MakeBank('tail', RiffHarmony or RiffLead, 0, False, False, False, False, 1);
  SetLength(Bank.Motifs, 4);
  Bank.Motifs[0].Examples[0].Lead.BackingBreaks := [4, 5, 7, 8];
  Bank.Motifs[1] := Tail.Motifs[0];
  with Bank.Motifs[1] do
  begin
    Action[2] := lmsRest;
    Examples[0].Lead.BackingBreaks := [3, 4];
    for I := 5 to 7 do Action[I] := lmsHold;
  end;
  Bank.Motifs[2] := Bank.Motifs[1];
  with Bank.Motifs[2] do
  begin
    Examples[0].Lead.Pitch[3] := 82;
    Examples[0].Lead.Pitch[4] := 79;
    SubCount[3] := 3;
    SubDelta1[3] := -7;
    SubDelta2[3] := -12;
    SubCount[4] := 2;
    SubDelta1[4] := -5;
  end;
  { Another key or overlapping window is not another musical choice. }
  Bank.Motifs[3] := Bank.Motifs[2];
  Dec(Bank.Motifs[3].Examples[0].Lead.Pitch[3], 5);
  Dec(Bank.Motifs[3].Examples[0].Lead.Pitch[4], 5);
  Guide := DefaultCompositionDirections;
  Guide.GuitarFocus.SourceId := 'head';
  Guide.GuitarFocus.StartMs := 89478000;
  Guide.GuitarFocus.EndMs := 89489000;
  Guide.PhraseEndStep := 12;
  Guide.WaitForGuitar := True;
  Plan := Exchange;
  Check(Length(Plan.Answers) = 1, 'Missing or duplicate hook answer');
  Selected := SolveHookAnswer(Plan, 97);
  Check((Selected.Choices = 1) and (Selected.Slot = 2) and (Selected.Start = 2) and
    (Selected.FirstStep = 7) and (Selected.FirstPitch = 82) and
    (Selected.LowPitch = 70) and (Selected.HighPitch = 82), 'Lost inner attack range or onset');
  for Root := 48 to 59 do
  begin
    Shift := HookAnswerShift(Selected, Root, 53, 72);
    Check(((Selected.FirstPitch + Shift - Root) mod 12 = 0) and
      (Selected.LowPitch + Shift >= 40) and (Selected.HighPitch + Shift <= 82),
      'Answer clipped or changed key');
  end;
  Check(HookAnswerShift(Selected, 53, 53, 72) = -17, 'Wrong sounding octave');
  Inc(Bank.Motifs[3].SubDelta2[3]);
  Plan := Exchange;
  Check(Length(Plan.Answers) = 2, 'A different last subdivision should be offered');
  for Seed := 1 to 8 do
  begin
    Selected := SolveHookAnswer(Plan, Seed);
    Again := SolveHookAnswer(Plan, Seed);
    Check((Selected.Choices = 2) and (Selected.Slot = Again.Slot) and
      (Selected.Slot in [2, 3]), 'Answer replay');
  end;
  SetLength(Bank.Motifs, 3);
  Bank.Motifs[2].Action[7] := lmsAttack;
  Plan := Exchange;
  Check(SolveHookAnswer(Plan, 1).Choices = 0, 'Overwrote a written hold');
  Bank.Motifs[2].Action[7] := lmsHold;
  Exclude(Bank.Motifs[2].Examples[0].Lead.Known, 4);
  Plan := Exchange;
  Check(Length(Plan.Answers) = 0, 'Answer without measured pitches');
  Include(Bank.Motifs[2].Examples[0].Lead.Known, 4);
  Guide.FollowContour := False;
  Plan := Exchange;
  Check(Length(Plan.Answers) = 0, 'Ignored disabled contour');
  WriteLn('PASS measured hook answer, deduplication, register, holds, overrides and replay');
end;

procedure TestDevelopedHookAnswer;
var
  Bank, Tail: TLearnedMotifBank;
  Guide, Disabled: TCompositionDirections;
  Plan, Replay, InvalidPlan: THookPlan;
  Pick, Again: THookAnswer;
  Variation, OriginalHead, OriginalTail, OriginalTransposition: TLearnedMotifItem;
  Seed, I, S, K, DonorStart, FirstAttack, SecondAttack, ThirdAttack: Integer;
  LHasVariation: Boolean;

  procedure CheckMotionWeights;
  var
    LBank: TLearnedMotifBank;
    LPlan: THookPlan;
    LPick: THookAnswer;
    H, J, T, N, LLeast, LMost, LExpected: Integer;
    LStill, LMoving: Boolean;
  begin
    LBank := CopyLearnedMotifBank(Bank);
    { Supply a legal repeated pitch on the donor's exact clock. A moving
      answer can carry a preference, but the unison must still win draws. }
    with LBank.Motifs[3] do
      for T := 0 to 15 do
        if Action[T] = lmsAttack then
        begin
          Examples[0].Lead.Pitch[T] := 64;
          RelSemitone[T] := 4;
          SubDelta1[T] := 0;
          SubDelta2[T] := 0;
        end;
    for H := 1 to 128 do
    begin
      LPlan := SolveHook(LBank, Guide, H);
      if Length(LPlan.Answers) < 2 then Continue;
      LLeast := High(Integer);
      LMost := 0;
      for J := 0 to High(LPlan.Answers) do
        with LPlan.Answers[J] do
        begin
          if Motion < LLeast then LLeast := Motion;
          if Motion > LMost then LMost := Motion;
          Check((PriorWeight > 0) and (Weight >= PriorWeight) and (Weight <= 2 * PriorWeight),
            'WFC motion changed the domain or exceeded twice the measured prior');
        end;
      if (LLeast <> 0) or (LMost = 0) then Continue;
      for J := 0 to High(LPlan.Answers) do
        with LPlan.Answers[J] do
        begin
          LExpected := PriorWeight + (Int64(PriorWeight) * Motion) div LMost;
          Check(Weight = LExpected, 'Return weight was not relative to this solved domain');
        end;
      LStill := False;
      LMoving := False;
      for N := 1 to 1024 do
      begin
        LPick := SolveHookAnswer(LPlan, N);
        if LPick.Motion = 0 then LStill := True else LMoving := True;
        if LStill and LMoving then Exit;
      end;
    end;
    Check(False, 'Could not select both moving and still measured answers');
  end;

  function FindDeveloped(const ADirections: TCompositionDirections): THookPlan;
  var
    S: Integer;
  begin
    for S := 1 to 128 do
    begin
      Result := SolveHook(Bank, ADirections, S);
      if (Result.Status = gnsSolved) and (Length(Result.Answers) > 0) then
      begin
        Seed := S;
        Exit;
      end;
    end;
    Result := SolveHook(Bank, ADirections, 1);
  end;

  procedure ExpectNoAnswer(const AReason: String);
  begin
    InvalidPlan := SolveHook(Bank, Guide, Seed);
    Check((InvalidPlan.Status = gnsSolved) and
      (Length(InvalidPlan.Answers) = 0) and
      (SolveHookAnswer(InvalidPlan, 77).Choices = 0), AReason);
  end;

begin
  Bank := MakeBank('develop-head', RiffHarmony, 0);
  Tail := MakeBank('develop-tail', RiffHarmony, 0,
    False, False, False, False, 1);
  SetLength(Bank.Motifs, 4);
  Bank.Motifs[1] := Tail.Motifs[0];
  with Bank.Motifs[1] do
  begin
    Action[2] := lmsRest;
    Examples[0].Lead.BackingBreaks := [3, 4];
    for I := 5 to 7 do Action[I] := lmsHold;
    Action[10] := lmsAttack;
    Action[14] := lmsAttack;
    Include(Examples[0].Lead.Known, 10);
    Include(Examples[0].Lead.Known, 14);
    Examples[0].Lead.Pitch[10] := 69;
    Examples[0].Lead.Pitch[14] := 72;
    RelSemitone[10] := 9;
    RelSemitone[14] := 12;
  end;
  Bank.Motifs[2] := Bank.Motifs[1];
  Bank.Motifs[3] := Bank.Motifs[1];
  { Slot 2 changes the measured contour without changing the performed
    clock. Slot 3 is only a transposition and must not become an option. }
  FirstAttack := -1;
  SecondAttack := -1;
  ThirdAttack := -1;
  for I := 8 to 15 do
    if Bank.Motifs[2].Action[I] = lmsAttack then
      if FirstAttack < 0 then FirstAttack := I
      else if SecondAttack < 0 then SecondAttack := I
      else if ThirdAttack < 0 then ThirdAttack := I;
  Check((FirstAttack >= 0) and (SecondAttack >= 0) and (ThirdAttack >= 0),
    'Developed answer fixture needs three attacks');
  Inc(Bank.Motifs[2].Examples[0].Lead.Pitch[FirstAttack], 7);
  Inc(Bank.Motifs[2].Examples[0].Lead.Pitch[SecondAttack], 3);
  Inc(Bank.Motifs[2].RelSemitone[FirstAttack], 7);
  Inc(Bank.Motifs[2].RelSemitone[SecondAttack], 3);
  Dec(Bank.Motifs[2].Examples[0].Lead.Pitch[ThirdAttack], 2);
  Dec(Bank.Motifs[2].RelSemitone[ThirdAttack], 2);
  for I := 0 to 15 do
    if Bank.Motifs[3].Action[I] = lmsAttack then
    begin
      Inc(Bank.Motifs[3].Examples[0].Lead.Pitch[I], 5);
      Inc(Bank.Motifs[3].RelSemitone[I], 5);
    end;
  Variation := Bank.Motifs[2];

  Guide := DefaultCompositionDirections;
  Guide.GuitarFocus.SourceId := 'develop-head';
  Guide.GuitarFocus.StartMs := 89478000;
  Guide.GuitarFocus.EndMs := 89489000;
  Guide.PhraseEndStep := 12;
  Guide.WaitForGuitar := True;
  Guide.FollowBreaks := False;
  Guide.ReturnBar := 3;
  Guide.DevelopAnswer := True;
  CheckMotionWeights;
  Plan := FindDeveloped(Guide);
  Check((Plan.Status = gnsSolved) and Plan.DevelopAnswer and
    not Plan.ExchangeSelected and (Plan.ExchangeCandidates = 0),
    'Developed answer was exposed as a backing exchange');
  LHasVariation := False;
  DonorStart := -1;
  for I := 0 to High(Plan.Answers) do
  begin
    Check(Plan.Answers[I].BackedReturn,
      'Exchange answer leaked into backed development');
    if Plan.Answers[I].Slot = 2 then
    begin
      LHasVariation := True;
      if DonorStart < 0 then DonorStart := Plan.Answers[I].Start;
    end;
  end;
  Check((Length(Plan.Answers) > 0) and LHasVariation,
    'Missing supported backed return');
  Pick := SolveHookAnswer(Plan, 97);
  Again := SolveHookAnswer(Plan, 97);
  Check(Pick.BackedReturn and (Pick.Choices = Length(Plan.Answers)) and
    (Pick.Slot = Again.Slot) and (Pick.Start = Again.Start),
    'Developed answer replay was not deterministic');

  Disabled := Guide;
  Disabled.DevelopAnswer := False;
  Replay := SolveHook(Bank, Disabled, Seed);
  Check((Length(Replay.Answers) = 0) and
    (Replay.Head = Plan.Head) and (Replay.Answer = Plan.Answer) and
    (Replay.Split = Plan.Split) and (Replay.PhraseEnd = Plan.PhraseEnd),
    'Disabled development changed the opening solve');

  { Remove other measured answer sources so each negative control proves
    that the indicated defect cannot manufacture an option. The selected
    answer keeps exactly the pitches needed to describe itself. }
  Bank.Motifs[0].Examples[0].Lead.Known := [];
  for S := Plan.Split to Plan.PhraseEnd - 1 do
  begin
    K := Plan.AnswerStart + S - Plan.Split;
    if Bank.Motifs[Plan.Answer].Action[K] = lmsAttack then
      Include(Bank.Motifs[Plan.Answer].Examples[0].Lead.Known, K);
  end;
  Bank.Motifs[1].Examples[0].Lead.Known := [];
  Bank.Motifs[3].Examples[0].Lead.Known := [];

  { Retain one exact donor fragment. This positive check is mandatory:
    otherwise clearing unrelated evidence could make every negative below
    pass without testing its stated rejection. }
  Variation.Examples[0].Lead.Known := [];
  for S := Plan.Split to Plan.PhraseEnd - 1 do
  begin
    K := DonorStart + S - Plan.Split;
    if Variation.Action[K] = lmsAttack then
      Include(Variation.Examples[0].Lead.Known, K);
  end;
  Bank.Motifs[2] := Variation;
  InvalidPlan := SolveHook(Bank, Guide, Seed);
  Check((InvalidPlan.Status = gnsSolved) and
    (InvalidPlan.Head = Plan.Head) and (InvalidPlan.Answer = Plan.Answer) and
    (InvalidPlan.Split = Plan.Split) and
    (InvalidPlan.AnswerStart = Plan.AnswerStart) and
    (Length(InvalidPlan.Answers) = 1) and
    InvalidPlan.Answers[0].BackedReturn and
    (InvalidPlan.Answers[0].Slot = 2) and
    (InvalidPlan.Answers[0].Start = DonorStart),
    'Isolated bank lost its chosen opener or sole measured donor');

  { A lead already owned by the band's shared riff cannot also be varied
    as an independent backed answer. Mark every possible selected attack,
    then restore the exact isolated fixture. }
  OriginalHead := Bank.Motifs[0];
  OriginalTail := Bank.Motifs[1];
  OriginalTransposition := Bank.Motifs[3];
  for I := 0 to High(Bank.Motifs) do
    for S := 0 to 15 do
      if Bank.Motifs[I].Action[S] = lmsAttack then
        Bank.Motifs[I].SharedRiff[S].Partners :=
          Bank.Motifs[I].SharedRiff[S].Partners or RiffLead;
  ExpectNoAnswer('Shared lead pitch admitted as an independent developed answer');
  Bank.Motifs[0] := OriginalHead;
  Bank.Motifs[1] := OriginalTail;
  Bank.Motifs[2] := Variation;
  Bank.Motifs[3] := OriginalTransposition;

  for I := 0 to 15 do
    if Bank.Motifs[2].Action[I] = lmsAttack then
      Bank.Motifs[2].Action[I] := lmsHold;
  ExpectNoAnswer('Changed attack/hold/rest admitted as a developed answer');
  Bank.Motifs[2] := Variation;
  for I := 0 to 15 do
    if Bank.Motifs[2].Action[I] = lmsAttack then Inc(Bank.Motifs[2].SubCount[I]);
  ExpectNoAnswer('Changed subdivision count admitted as a developed answer');
  Bank.Motifs[2] := Variation;
  for I := 0 to 15 do
    if Bank.Motifs[2].Action[I] = lmsAttack then Inc(Bank.Motifs[2].SubOffsetQ[I]);
  ExpectNoAnswer('Changed pickup offset admitted as a developed answer');
  Bank.Motifs[2] := Variation;
  Bank.Motifs[2].Examples[0].Lead.Known := [];
  ExpectNoAnswer('Unmeasured pitch admitted as a developed answer');
  Bank.Motifs[2] := Bank.Motifs[1];
  ExpectNoAnswer('Duplicate answer admitted as development');
  for I := 0 to 15 do
    if Bank.Motifs[2].Action[I] = lmsAttack then
    begin
      Inc(Bank.Motifs[2].Examples[0].Lead.Pitch[I], 5);
      Inc(Bank.Motifs[2].RelSemitone[I], 5);
    end;
  ExpectNoAnswer('Transposition-only answer admitted as development');
  Bank.Motifs[2] := Variation;
  K := 0;
  for I := 0 to 15 do
    if Bank.Motifs[2].Action[I] = lmsAttack then
    begin
      if (K and 1) = 0 then Bank.Motifs[2].Examples[0].Lead.Pitch[I] := 40
      else Bank.Motifs[2].Examples[0].Lead.Pitch[I] := 82;
      Inc(K);
    end;
  ExpectNoAnswer('Answer without transposition headroom was admitted');
  WriteLn('PASS backed developed answer, exact clock, evidence, deduplication and replay');
end;

procedure TestFocusedRepeatedFigure;
var
  Bank, Control: TLearnedMotifBank;
  Guide, RequiredGuide, ConflictGuide: TCompositionDirections;
  DefaultPlan, DisabledPlan, Plan, Replay, RequiredPlan, Again: THookPlan;
  I, Seed, SelectedSeed, FreeSeed, ExchangeSeed: Integer;

  procedure CheckAutomaticFigure;
  var
    LAutomatic: TCompositionDirections;
    LPlan, LAgain: THookPlan;
    LBank: TLearnedMotifBank;
    J, N: Integer;
    LSelected, LFree: Boolean;
  begin
    LAutomatic := Default(TCompositionDirections);
    Check(not SolveHook(Bank, LAutomatic, 2026, False).Enabled,
      'An undirected hook requires matching phrase backing');
    LSelected := False;
    LFree := False;
    for N := 1 to 128 do
    begin
      LPlan := SolveHook(Bank, LAutomatic, N, True);
      if not LPlan.Enabled then
      begin
        LFree := True;
        Check(not LPlan.AutomaticFigure and (Length(LPlan.Answers) = 0),
          'Free arrangement retained an inactive hook');
      end
      else
      begin
        LSelected := True;
        Check((LPlan.Status = gnsSolved) and LPlan.AutomaticFigure and LPlan.FigureSelected and
          not LPlan.RequireFigure and not LPlan.DevelopAnswer and not LPlan.InheritedLock and
          (LPlan.ReturnBar = 0) and (LPlan.FocusMatches = 0) and (LPlan.KitEligible = 0) and
          (LPlan.FigureAnchors <> []) and (LPlan.ClosestDifferences >= 2),
          'Automatic WFC opening invented a focus, drum delay, pin or copied answer');
        LAgain := SolveHook(Bank, LAutomatic, N, True);
        Check(LAgain.AutomaticFigure and (LAgain.Head = LPlan.Head) and
          (LAgain.Split = LPlan.Split) and (LAgain.Answer = LPlan.Answer) and
          (LAgain.AnswerStart = LPlan.AnswerStart), 'Automatic opening replay changed');
      end;
      if LSelected and LFree then Break;
    end;
    Check(LSelected and LFree, 'A repeated figure suppressed free or measured exploration');
    LBank := CopyLearnedMotifBank(Bank);
    for J := 0 to High(LBank.Motifs) do
      LBank.Motifs[J].Examples[0].Backing := Default(TMotifBacking);
    for N := 1 to 8 do
      Check(not SolveHook(LBank, LAutomatic, N, True).Enabled,
        'An automatic hook appeared without backing observations');
  end;

  procedure SetAction(const ASlot, AStep: Integer;
    const AAction: TLearnedMotifStepAction; const APitch: Integer);
  begin
    Bank.Motifs[ASlot].Action[AStep] := AAction;
    if AAction = lmsAttack then
    begin
      Include(Bank.Motifs[ASlot].Examples[0].Lead.Known, AStep);
      Bank.Motifs[ASlot].Examples[0].Lead.Pitch[AStep] := APitch;
    end
    else
      Exclude(Bank.Motifs[ASlot].Examples[0].Lead.Known, AStep);
  end;

  procedure CheckUnsupported(const AReason: String);
  begin
    Plan := SolveHook(Control, Guide, 2026, True);
    Check((Plan.Status = gnsSolved) and (Plan.FigureCandidates = 0) and
      not Plan.FigureSelected and (Plan.FigureSteps = []) and
      (Plan.FigureAnchors = []), AReason);
  end;

  function BarsDiffer(const APlan: THookPlan): Boolean;
  var
    S, LShift: Integer;
    LHaveShift: Boolean;
    function PlayedPitch(const AStep: Integer): Integer;
    begin
      if (APlan.Motif.SharedRiff[AStep].Partners and RiffLead) <> 0 then
        Result := APlan.Motif.SharedRiff[AStep].Semitones
      else
        Result := APlan.Motif.RelSemitone[AStep];
    end;
    function PlayedSubCount(const AStep: Integer): Integer;
    begin
      Result := APlan.Motif.SubCount[AStep];
      if Result < 1 then Result := 1;
    end;
  begin
    Result := False;
    LHaveShift := False;
    LShift := 0;
    for S := 0 to 7 do
    begin
      if APlan.Motif.Action[S] <> APlan.Motif.Action[S + 8] then Exit(True);
      if APlan.Motif.Action[S] <> lmsAttack then Continue;
      if not LHaveShift then
      begin
        LShift := PlayedPitch(S + 8) - PlayedPitch(S);
        LHaveShift := True;
      end
      else if PlayedPitch(S + 8) - PlayedPitch(S) <> LShift then Exit(True);
      if (PlayedSubCount(S) <> PlayedSubCount(S + 8)) or
         (APlan.Motif.SubOffsetQ[S] <> APlan.Motif.SubOffsetQ[S + 8]) or
         ((APlan.Motif.SubCount[S] >= 2) and
          (APlan.Motif.SubDelta1[S] <> APlan.Motif.SubDelta1[S + 8])) or
         ((APlan.Motif.SubCount[S] >= 3) and
          (APlan.Motif.SubDelta2[S] <> APlan.Motif.SubDelta2[S + 8])) then Exit(True);
    end;
  end;

begin
  Bank := MakeBank('figure-focus', RiffLead, 0);
  SetLength(Bank.Motifs, 3);
  Bank.Motifs[1] := Bank.Motifs[0];
  Bank.Motifs[2] := Bank.Motifs[0];
  for I := 0 to 2 do
    with Bank.Motifs[I] do
    begin
      Action := Default(TLearnedMotifItem).Action;
      Examples[0].Lead.Known := [];
      Examples[0].Backing.SplitFrame := Examples[0].FirstFrame +
        (Examples[0].EndFrame - Examples[0].FirstFrame) div 2;
      Examples[0].Backing.Known := $FFFF;
      Examples[0].Backing.Silent := 0;
      Examples[0].Backing.BassAttack := $0101;
      Examples[0].Backing.BassHold := 0;
      Examples[0].Backing.Kit[0] := $0101;
      Examples[0].Backing.Kit[1] := 0;
      Examples[0].Backing.Kit[2] := 0;
    end;

  { The focused observation contains the same four-attack figure in both
    bars. Step 7 is a one-off cadence and therefore not figure evidence. }
  for I := 0 to 2 do
  begin
    SetAction(I, 0, lmsAttack, 60);
    SetAction(I, 1, lmsAttack, 62);
    SetAction(I, 2, lmsAttack, 65);
    SetAction(I, 3, lmsHold, 0);
    SetAction(I, 6, lmsAttack, 67);
    SetAction(I, 7, lmsAttack, 60 + I);
    SetAction(I, 8, lmsAttack, 62);
    SetAction(I, 9, lmsAttack, 64);
    SetAction(I, 10, lmsAttack, 67);
    SetAction(I, 11, lmsHold, 0);
    SetAction(I, 14, lmsAttack, 69);
  end;
  Bank.Motifs[0].SubCount[8] := 2;
  Bank.Motifs[0].SubDelta1[8] := -12;
  { Legal answer donors keep the figure but provide genuinely different
    endings, so selecting the relationship cannot duplicate a whole bar. }
  Bank.Motifs[1].Action[15] := lmsAttack;
  Include(Bank.Motifs[1].Examples[0].Lead.Known, 15);
  Bank.Motifs[1].Examples[0].Lead.Pitch[15] := 72;
  Bank.Motifs[2].Action[14] := lmsRest;
  Exclude(Bank.Motifs[2].Examples[0].Lead.Known, 14);
  Bank.Motifs[2].Action[15] := lmsAttack;
  Include(Bank.Motifs[2].Examples[0].Lead.Known, 15);
  Bank.Motifs[2].Examples[0].Lead.Pitch[15] := 70;
  Bank.Motifs[0].Examples[0].SourceId := StringOfChar('a', 64);
  Bank.Motifs[1].Examples[0].SourceId := StringOfChar('b', 64);
  Bank.Motifs[2].Examples[0].SourceId := StringOfChar('c', 64);
  Check(ValidMotifBacking(Bank.Motifs[0].Examples[0]),
    'Synthetic repeated figure backing is invalid');

  Guide := DefaultCompositionDirections;
  CheckAutomaticFigure;
  Guide.GuitarFocus.SourceId := StringOfChar('a', 64);
  Guide.GuitarFocus.StartMs := 89478000;
  Guide.GuitarFocus.EndMs := 89489000;
  Guide.PhraseEndStep := 16;
  Guide.WaitForGuitar := True;

  DefaultPlan := SolveHook(Bank, Guide, 2026);
  DisabledPlan := SolveHook(Bank, Guide, 2026, False);
  Check((DefaultPlan.Status = DisabledPlan.Status) and
    (DefaultPlan.Head = DisabledPlan.Head) and
    (DefaultPlan.Answer = DisabledPlan.Answer) and
    (DefaultPlan.Split = DisabledPlan.Split) and
    (DefaultPlan.AnswerStart = DisabledPlan.AnswerStart) and
    (DefaultPlan.CandidateCount = DisabledPlan.CandidateCount) and
    (DisabledPlan.FigureCandidates = 0) and not DisabledPlan.FigureSelected,
    'Disabled phrase-backing switch changed the ordinary hook');

  SelectedSeed := 0;
  FreeSeed := 0;
  for Seed := 1 to 96 do
  begin
    Plan := SolveHook(Bank, Guide, Seed, True);
    Check((Plan.Status = gnsSolved) and (Plan.FigureCandidates > 0) and
      (Plan.FigureWeight = 3), Format('Each recurring interval should have one vote (seed=%d candidates=%d weight=%d exchange=%d)',
        [Seed, Plan.FigureCandidates, Plan.FigureWeight, Ord(Plan.ExchangeSelected)]));
    if Plan.FigureSelected then
    begin
      SelectedSeed := Seed;
      Check(([0, 1, 2, 6, 8, 9, 10, 14] <= Plan.FigureSteps) and
        ([0, 8] <= Plan.FigureAnchors) and
        (Plan.Motif.Action[0] = lmsAttack) and
        (Plan.Motif.Action[8] = lmsAttack),
        'Selected figure lost a repeated position, fragment or backing anchor');
      for I := 0 to 6 do
        Check((Plan.Motif.Action[I] = Bank.Motifs[0].Action[I]) and
          (Plan.Motif.Action[I + 8] = Bank.Motifs[0].Action[I]),
          'Changed a repeated attack, hold or rest');
      Check((Plan.Split in [1..14]) and (Plan.ClosestDifferences >= 2),
        'Figure did not span a novel splice');
      Check(BarsDiffer(Plan),
        'Repeated-figure preference duplicated both whole bars');
    end
    else
      FreeSeed := Seed;
    if (SelectedSeed > 0) and (FreeSeed > 0) then Break;
  end;
  Check((SelectedSeed > 0) and (FreeSeed > 0),
    'Repeated-figure preference suppressed selected or free exploration');
  Replay := SolveHook(Bank, Guide, SelectedSeed, True);
  Check(Replay.FigureSelected and
    ([0, 1, 2, 6, 8, 9, 10, 14] <= Replay.FigureSteps) and
    ([0, 8] <= Replay.FigureAnchors), 'Repeated-figure replay changed');

  { A requirement is independent of the optional preference switch and seed.
    It must select the retained figure exactly and replay deterministically. }
  RequiredGuide := Guide;
  RequiredGuide.RequireFigure := True;
  RequiredPlan := SolveHook(Bank, RequiredGuide, FreeSeed, False);
  Check((RequiredPlan.Status = gnsSolved) and RequiredPlan.RequireFigure and
    RequiredPlan.FigureSelected and (RequiredPlan.FigureCandidates > 0) and
    (RequiredPlan.FigureWeight = 3) and
    ([0, 1, 2, 6, 8, 9, 10, 14] <= RequiredPlan.FigureSteps) and
    ([0, 8] <= RequiredPlan.FigureAnchors),
    'Required figure depended on MatchPhraseBacking or the preference seed');
  Again := SolveHook(Bank, RequiredGuide, FreeSeed, False);
  Check((Again.Status = RequiredPlan.Status) and
    (Again.Detail = RequiredPlan.Detail) and
    (Again.Head = RequiredPlan.Head) and (Again.Answer = RequiredPlan.Answer) and
    (Again.Split = RequiredPlan.Split) and
    (Again.AnswerStart = RequiredPlan.AnswerStart) and
    (Again.PhraseEnd = RequiredPlan.PhraseEnd) and
    (Again.FigureCandidates = RequiredPlan.FigureCandidates) and
    (Again.FigureWeight = RequiredPlan.FigureWeight) and
    (Again.FigureSteps = RequiredPlan.FigureSteps) and
    (Again.FigureAnchors = RequiredPlan.FigureAnchors),
    'Required figure did not replay exactly');

  { Optional exchange sampling must not discard every mandatory figure. }
  Control := CopyLearnedMotifBank(Bank);
  for I := 0 to High(Control.Motifs) do
    with Control.Motifs[I] do
    begin
      Action[4] := lmsAttack;
      Action[5] := lmsAttack;
      Action[12] := lmsAttack;
      Action[13] := lmsAttack;
      Examples[0].Lead.Known := Examples[0].Lead.Known + [4, 5, 12, 13];
      Examples[0].Lead.Pitch[4] := 64;
      Examples[0].Lead.Pitch[5] := 66;
      Examples[0].Lead.Pitch[12] := 66;
      Examples[0].Lead.Pitch[13] := 68;
      Examples[0].Lead.BackingBreaks := [4, 5, 12, 13];
    end;
  ExchangeSeed := 0;
  for Seed := 1 to 128 do
  begin
    Plan := SolveHook(Control, RequiredGuide, Seed, False);
    Check((Plan.Status = gnsSolved) and Plan.FigureSelected and
      (Plan.FigureCandidates > 0),
      'Optional exchange omitted all mandatory figure candidates');
    if Plan.ExchangeSelected then ExchangeSeed := Seed;
  end;
  Check(ExchangeSeed > 0, Format('Synthetic retained fixture never exercised optional exchange (candidates=%d)',
    [Plan.ExchangeCandidates]));

  ConflictGuide := RequiredGuide;
  ConflictGuide.Enabled := False;
  Plan := SolveHook(Bank, ConflictGuide, 2026, False);
  Check((Plan.Status = gnsContradiction) and Plan.RequireFigure and
    not Plan.FigureSelected and (Plan.Detail <> ''),
    'Required figure silently enabled a disabled opening');

  ConflictGuide := RequiredGuide;
  ConflictGuide.GuitarFocus.SourceId := StringOfChar('f', 64);
  Plan := SolveHook(Bank, ConflictGuide, 2026, False);
  Check((Plan.Status = gnsContradiction) and Plan.RequireFigure and
    (Plan.FigureCandidates = 0) and (Plan.Detail <> ''),
    'Required figure invented support outside the focus');

  ConflictGuide := RequiredGuide;
  ConflictGuide.PhraseEndStep := 6;
  Plan := SolveHook(Bank, ConflictGuide, 2026, False);
  Check((Plan.Status = gnsContradiction) and Plan.RequireFigure and
    (Plan.FigureCandidates = 0) and (Plan.Detail <> ''),
    'Required figure escaped a too-short opening ending');

  Control := CopyLearnedMotifBank(Bank);
  with Control.Motifs[0].Examples[0].Backing do
  begin
    BassAttack := 0;
    Kit[0] := 0;
  end;
  CheckUnsupported('Figure without shared bass or kit evidence was offered');
  Plan := SolveHook(Control, RequiredGuide, 2026, False);
  Check((Plan.Status = gnsContradiction) and Plan.RequireFigure and
    not Plan.FigureSelected and (Plan.FigureCandidates = 0) and
    (Plan.Detail <> ''), 'Required figure invented missing backing evidence');
  Control := CopyLearnedMotifBank(Bank);
  with Control.Motifs[0].Examples[0].Backing do
  begin
    Kit[0] := 1;
    Kit[1] := $0100;
  end;
  CheckUnsupported('Different drum voices were combined into a false accent');
  Control := CopyLearnedMotifBank(Bank);
  Control.Motifs[0].Examples[0].Backing.Known := $FFFD;
  CheckUnsupported('Unknown second step bridged a gap in the pattern');
  Control := CopyLearnedMotifBank(Bank);
  Control.Motifs[0].Examples[0].Lead.Pitch[9] := 60;
  CheckUnsupported('Changed pitch interval supplied evidence for a repeated figure');
  Control := CopyLearnedMotifBank(Bank);
  for I := 0 to 15 do
    Control.Motifs[0].Examples[0].Lead.Pitch[I] := 60;
  CheckUnsupported('A single held pitch supplied false motion');
  Control := CopyLearnedMotifBank(Bank);
  Control.Motifs[0].Examples[0].Lead.Known := [];
  CheckUnsupported('Figure without measured pitch evidence was offered');
  Control := CopyLearnedMotifBank(Bank);
  Control.Motifs[0].Action[9] := lmsRest;
  Exclude(Control.Motifs[0].Examples[0].Lead.Known, 9);
  CheckUnsupported('Broken common attack was accepted as a repeated figure');
  Control := CopyLearnedMotifBank(Bank);
  for I := 0 to High(Control.Motifs) do
    Control.Motifs[I].Examples[0].Lead.BackingBreaks := [];
  ConflictGuide := RequiredGuide;
  ConflictGuide.RequireBreaks := True;
  Plan := SolveHook(Control, ConflictGuide, 2026, False);
  Check((Plan.Status = gnsContradiction) and Plan.RequireFigure and
    (Plan.FigureCandidates = 0) and not Plan.FigureSelected and
    (Plan.Detail <> ''),
    'Required break and figure succeeded without joint source support');
  WriteLn('PASS focused repeated figure preference, novelty, controls and replay');
end;

procedure TestBackingChoice;
var
  Bank, Saved: TLearnedMotifBank;
  Directions: TCompositionDirections;
  Plan: THookPlan;
  Json, Example: TJSONObject;
  Step, SourceStep, Seed, Selected: Integer;
  Rejected, Through: Boolean;
begin
  Bank := MakeBank('room', RiffHarmony or RiffLead, 0, False, True, False, True);
  Check(Bank.Motifs[0].Examples[0].Lead.BackingBreaks = [2, 4, 8..10],
    'Unknown step produced a joint rest');
  Json := EncodeLearnedMotifBank(Bank);
  try
    Saved := DecodeLearnedMotifBank(Json);
    Check(Saved.Motifs[0].Examples[0].Lead.BackingBreaks = [2, 4, 8..10],
      'Stored breaks lost');
    Example := Json.Arrays['motifs'].Objects[0].Arrays['examples'].Objects[0];
    Example.Arrays['backing_break_steps'].Integers[1] := 3;
    Rejected := False;
    try
      DecodeLearnedMotifBank(Json);
    except
      on EAudio do Rejected := True;
    end;
    Check(Rejected, 'Unobserved break accepted');
    Example.Delete('backing_break_steps');
    Saved := DecodeLearnedMotifBank(Json);
    Check(Saved.Motifs[0].Examples[0].Lead.BackingBreaks = [], 'Invented legacy evidence');
  finally
    Json.Free;
  end;
  Bank := MakeBank('room', RiffHarmony or RiffLead, 0, False, False, False, True);
  Directions := DefaultCompositionDirections;
  Directions.PhraseEndStep := 12;
  Directions.WaitForGuitar := True;
  Selected := 0;
  Through := False;
  for Seed := 1 to 48 do
  begin
    Plan := SolveHook(Bank, Directions, Seed);
    Check(Plan.Status = gnsSolved, 'Optional backing prevented collapse');
    for Step := 0 to 15 do
    begin
      if Step < Plan.Split then SourceStep := Step
      else SourceStep := Plan.AnswerStart + Step - Plan.Split;
      Check((Step in Plan.BreakEvidence) =
        ((Step < Plan.PhraseEnd) and (SourceStep in [2..4, 8..10])),
        'Backing observation projected from the wrong fragment');
      if Step in Plan.BreakSteps then
        Check(Plan.Motif.SharedRiff[Step].Partners = 0, 'Simultaneous doubling and release');
    end;
    if Plan.BreakSteps <> [] then
    begin
      Check(Plan.BreakSteps = Plan.BreakEvidence, 'Invented break');
      Selected := Seed;
    end
    else if Plan.BreakEvidence <> [] then Through := True;
    if (Selected > 0) and Through then Break;
  end;
  Check((Selected > 0) and Through, 'WFC did not explore both readings');
  Directions.FollowBreaks := False;
  Plan := SolveHook(Bank, Directions, Selected);
  Check((Plan.Status = gnsSolved) and (Plan.BreakSteps = []), 'Ignored backing override');
  Directions.FollowBreaks := True;
  Directions.RequireBreaks := True;
  Directions.FollowContour := False;
  Plan := SolveHook(Bank, Directions, Selected);
  Check((Plan.Status = gnsSolved) and (Plan.BreakSteps <> []) and (Plan.Contour.Known = []),
    'Required backing was coupled to pitch');
  Render(Bank, 121, 12, False, True, Selected);
  Bank := MakeBank('continuous', RiffHarmony or RiffLead, 0);
  Plan := SolveHook(Bank, Directions, Selected);
  Check((Plan.Status = gnsContradiction) and (Pos('observed break', Plan.Detail) > 0),
    'Required break invented without evidence');
end;

procedure TestPairChoice;
var
  A, B, Child, LLegacy: TLearnedMotifBank;
  D: TCompositionDirections;
  P, Solo: THookPlan;
  Seed, Chosen, I, J: Integer;
  SawSolo, Rejected: Boolean;
  Json, Example: TJSONObject;
  L, R: TAudioSamples;
begin
  A := MakeBank('pairs', RiffLead or RiffHarmony, 0, False, False, False, True, 0, True, True);
  B := MakeBank('solo', RiffLead or RiffHarmony, 0, False, False, False, True);
  Check((A.Motifs[0].Examples[0].Lead.Pairs[2][0].Lower = 63) and
    (A.Motifs[0].Examples[0].Lead.Pairs[2][0].Upper = 68), 'Missing pair from measured grid');
  A.Motifs[0].Examples[0].Lead.Pairs[2][0].ResolveTo := 63;
  Child := BlendMotifBanks([A, B], [1.0, 1.0]);
  Child := BlendMotifBanks([Child, B], [1.0, 1.0]);
  Check((Length(Child.Motifs) = 2) and
    (Child.Motifs[0].SourceTag <> Child.Motifs[1].SourceTag), 'Lost the two donors in a reblend');
  for I := 0 to 1 do
  begin
    Check(Child.Motifs[I].ExampleCount = 1, 'Duplicate donor evidence');
    with Child.Motifs[I].Examples[0] do
    begin
      Check((SourceId = 'pairs') = (Lead.Pairs[2][0].Lower > 0), 'Pair leaked between donors');
      Check((SourceId = 'pairs') = (ReplyLink.LagFrames = 72345), 'Reply link changed donor');
      Check((SourceId = 'pairs') = (ReplyLowPercent = 30), 'Low-band contrast changed donor');
      Check((SourceId = 'pairs') = (Lead.Pairs[2][0].ResolveTo = 63),
        'Pair resolution changed donor');
      Check((SourceId = 'pairs') = (Lead.Pairs[3][0].Approach <> 0),
        'Incoming pitch changed donor');
    end;
  end;
  Json := EncodeLearnedMotifBank(A);
  try
    A := DecodeLearnedMotifBank(Json);
    Check(A.Motifs[0].Examples[0].Lead.Pairs[2][0].Upper = 68, 'Lost saved pair');
    Example := Json.Arrays['motifs'].Objects[0].Arrays['examples'].Objects[0];
    Check((A.Motifs[0].Examples[0].Lead.Pairs[2][0].ResolveTo = 63) and
      (A.Motifs[0].Examples[0].Lead.Pairs[3][0].ResolveTo = 0), 'Saved and legacy intervals disagree');
    with A.Motifs[0].Examples[0].Lead do
      Check((Pairs[3][0].Approach <> 0) and (Pairs[3][0].Approach = Pairs[3][0].Lower) and
        (Pairs[2][0].Approach = 0), 'Saved and legacy approaches disagree');
    Check(A.Motifs[0].Examples[0].ReplyLink.Similarity1000 = 687, 'Saved link lost similarity');
    Check(A.Motifs[0].Examples[0].ReplyLowPercent = 30, 'Lost reported contrast');
    Example.Floats['reply_low_rms_pct'] := 30.5;
    Rejected := False;
    try
      DecodeLearnedMotifBank(Json);
    except
      on EAudio do Rejected := True;
    end;
    Check(Rejected, 'Fractional low-band contrast accepted');
    Example.Delete('reply_low_rms_pct');
    LLegacy := DecodeLearnedMotifBank(Json);
    Check(LLegacy.Motifs[0].Examples[0].ReplyLowPercent = 0, 'Assumed a legacy kit contrast');
    Example.Objects['reply_link'].Integers['second_step'] := 6;
    Rejected := False;
    try
      DecodeLearnedMotifBank(Json);
    except
      on EAudio do Rejected := True;
    end;
    Check(Rejected, 'Saved link escaped its measured backing break');
    Example.Objects['reply_link'].Integers['second_step'] := 8;
    Example.Objects['reply_link'].Floats['steps'] := 2.5;
    Rejected := False;
    try
      DecodeLearnedMotifBank(Json);
    except
      on EAudio do Rejected := True;
    end;
    Check(Rejected, 'Fractional link span accepted');
    Example.Delete('reply_link');
    LLegacy := DecodeLearnedMotifBank(Json);
    Check(LLegacy.Motifs[0].Examples[0].ReplyLink.Span = 0, 'Legacy example invented a link');
    with Example.Arrays['lead_pairs'].Arrays[1] do
    begin
      Check((Count = 6) and (Integers[4] = 0), 'Empty resolution with an approach');
      Integers[5] := Integers[2] + 1;
      Rejected := False;
      try
        DecodeLearnedMotifBank(Json);
      except
        on EAudio do Rejected := True;
      end;
      Check(Rejected, 'Unrelated incoming pitch was accepted');
      Delete(5);
      Delete(4);
    end;
    LLegacy := DecodeLearnedMotifBank(Json);
    Check(LLegacy.Motifs[0].Examples[0].Lead.Pairs[3][0].Approach = 0,
      'Invented incoming pitch for a four-value pair');
    Example.Arrays['lead_pairs'].Arrays[0].Integers[4] := 65;
    Rejected := False;
    try
      DecodeLearnedMotifBank(Json);
    except
      on EAudio do Rejected := True;
    end;
    Check(Rejected, 'Resolution outside the pair was accepted');
    Example.Arrays['lead_pairs'].Arrays[0].Integers[4] := 63;
    Example.Arrays['lead_pairs'].Arrays[0].Integers[0] := 1;
    Rejected := False;
    try
      DecodeLearnedMotifBank(Json);
    except
      on EAudio do Rejected := True;
    end;
    Check(Rejected, 'Stored pair outside a measured break');
    Example.Arrays['lead_pairs'].Arrays[0].Integers[0] := 2;
    Example.Arrays['lead_pairs'].Arrays[0].Floats[2] := 63.5;
    Rejected := False;
    try
      DecodeLearnedMotifBank(Json);
    except
      on EAudio do Rejected := True;
    end;
    Check(Rejected, 'Noninteger pitch in a stored pair');
  finally
    Json.Free;
  end;
  D := DefaultCompositionDirections;
  D.WaitForGuitar := True;
  D.PhraseEndStep := 12;
  D.RequireBreaks := True;
  SawSolo := False;
  Chosen := 0;
  for Seed := 1 to 48 do
  begin
    P := SolveHook(A, D, Seed);
    Check((P.Status = gnsSolved) and (P.PairSteps <= P.PairEvidence) and
      (P.PairEvidence <= P.BreakSteps), 'Unsupported pair choice');
    for I := 0 to 11 do
      if I in P.PairEvidence then
      begin
        if I < P.Split then J := I else J := P.AnswerStart + I - P.Split;
        Check((P.Contour.Pairs[I][0].Lower = A.Motifs[0].Examples[0].Lead.Pitch[J]) and
          (P.Contour.Pairs[I][0].Upper = P.Contour.Pairs[I][0].Lower + 3 + J mod 3),
          'Wrong source step for a pair');
        if (I > 0) and (I <> P.Split) and (I - 1 in P.PairEvidence) then
          Check((I in P.PairSteps) = (I - 1 in P.PairSteps), 'Changed voicing inside a connected reply');
      end;
    if P.PairSteps <> [] then Chosen := Seed;
    if P.PairSteps <> P.PairEvidence then SawSolo := True;
    if (Chosen > 0) and SawSolo then Break;
  end;
  Check((Chosen > 0) and SawSolo, 'Lead voicing never explored both readings');
  P := SolveHook(A, D, Chosen);
  D.FollowPairs := False;
  Solo := SolveHook(A, D, Chosen);
  Check((Solo.Status = gnsSolved) and (Solo.PairSteps = []) and
    (Solo.PairEvidence = P.PairEvidence) and (Solo.Head = P.Head) and
    (Solo.Answer = P.Answer) and (Solo.Split = P.Split) and (Solo.AnswerStart = P.AnswerStart) and
    (Solo.BreakSteps = P.BreakSteps) and (Solo.KitEligible = P.KitEligible),
    'Voicing switch rerolled the hook');
  D.FollowPairs := True;
  Solo := SolveHook(B, D, Chosen);
  Check((Solo.PairSteps = []) and (Solo.PairEvidence = []), 'Invented unsupported second voice');
  D.FollowContour := False;
  Solo := SolveHook(A, D, Chosen);
  Check((Solo.PairSteps = []) and (Solo.BreakSteps = P.BreakSteps), 'Voiced a disabled contour');
  L := Render(A, 121, 12, False, True, Chosen);
  R := Render(A, 337, 12, False, True, Chosen);
  Check(Length(L) = Length(R), 'Pair replay changed duration');
  for I := 0 to High(L) do Check(L[I] = R[I], 'Pair replay changed samples');
end;

procedure TestMotifReplies;
var
  A: TLearnedMotifBank;
  M: TLearnedMotifItem;
  R, Solo: TMotifReply;
  Plan: THookPlan;
  L, Other: TAudioSamples;
  Seed, I: Integer;
  SawPair, SawThrough, SawFirst, SawSecond, SawKeep, SawSoft: Boolean;
  SawContinuation, SawRelease: Boolean;
  Observation: TKitObservation;
  Before, After: TReplyCapture;
begin
  A := MakeBank('paired', RiffLead or RiffHarmony, 0, False, False, False, True, 0, True);
  M := A.Motifs[0];
  R := SolveMotifReply(M, [3, 8, 10], rmExplore, 1);
  Check((R.Offered = []) and (R.SourceIndex = -1), 'Joined nonadjacent replies');
  R := SolveMotifReply(M, [0..3], rmExplore, 1);
  Check(R.Offered = [2, 3], 'Reply escaped a phrase gate');
  M.SubOffsetQ[3] := 2;
  R := SolveMotifReply(M, [0..7], rmExplore, 1);
  Check(R.Offered = [], 'Delayed pickup created a backing break');

  M := A.Motifs[0];
  M.Examples[1] := M.Examples[0];
  M.ExampleCount := 2;
  M.Examples[1].SourceId := 'other';
  M.Examples[0].Lead.BackingBreaks := [2];
  M.Examples[1].Lead.BackingBreaks := [3];
  R := SolveMotifReply(M, [0..15], rmExplore, 1);
  Check(R.Offered = [], 'Borrowed an adjacent attack from a different example');
  M.Examples[0].Lead.BackingBreaks := [2..4];
  M.Examples[1].Lead.BackingBreaks := [8..10];
  SawPair := False;
  SawThrough := False;
  SawFirst := False;
  SawSecond := False;
  for Seed := 1 to 64 do
  begin
    R := SolveMotifReply(M, [0..15], rmExplore, Seed);
    Solo := SolveMotifReply(M, [0..15], rmSingle, Seed);
    Check((R.Offered = [2..4, 8..10]) and (R.SourceIndex in [0, 1]) and
      (R.SourceIndex = Solo.SourceIndex) and (R.BreakSteps = Solo.BreakSteps) and
      (R.PairEvidence = Solo.PairEvidence) and (Solo.PairSteps = []), 'Voicing rerolled the reply');
    if R.BreakSteps = [] then SawThrough := True
    else
    begin
      Check((R.BreakSteps = M.Examples[R.SourceIndex].Lead.BackingBreaks) and
        (R.PairSteps <= R.PairEvidence) and (R.PairEvidence <= R.BreakSteps),
        'Reply did not belong to the selected example');
      if R.SourceIndex = 0 then SawFirst := True else SawSecond := True;
      if R.PairSteps <> [] then SawPair := True;
    end;
  end;
  Check(SawThrough and SawFirst and SawSecond and SawPair, 'Reply alternatives unreachable');
  Before := TReplyCapture.Create;
  After := TReplyCapture.Create;
  try
    Render(A, 149, 0, False, True, 0, 2028, rmExplore, Before);
    for I := 0 to 15 do
      with A.Motifs[0].Examples[0].Lead.Pairs[I][0] do
        if I mod 2 = 0 then ResolveTo := Lower else ResolveTo := Upper;
    Render(A, 149, 0, False, True, 0, 2028, rmExplore, After);
    Check((Before.Returns = []) and (After.Returns <> []) and
      (Before.Kit.Count > 0) and (Before.Kit.Count = After.Kit.Count),
      'Guitar comparison requires different playing over the same drum score');
    for I := 0 to Before.Kit.Count - 1 do
      with Before.Kit.Hits[I] do
        Check((Frame = After.Kit.Hits[I].Frame) and (Piece = After.Kit.Hits[I].Piece) and
          (Velocity = After.Kit.Hits[I].Velocity) and (Seed = After.Kit.Hits[I].Seed),
          'An extra lead subdivision changed a drum strike');
  finally
    After.Free;
    Before.Free;
  end;
  R := SolveMotifReply(A.Motifs[0], [0..15], rmExplore, 2028);
  Check((R.PairSteps <> []) and (R.Contour.Pairs[2][0].ResolveTo = 63),
    'Missing resolution from chosen reply');
  L := Render(A, 73, 0, False, True, 0, 2028);
  Other := Render(A, 293, 0, False, True, 0, 2028);
  Check(Length(L) = Length(Other), 'Automatic reply length changed on replay');
  for I := 0 to High(L) do Check(L[I] = Other[I], 'Reply changed with block size');
  Render(A, 149, 0, False, True, 0, 2028, rmSingle);
  Render(A, 239, 0, False, True, 0, 2028, rmThrough);

  { A hold after the reply follows the last subdivision. Sweep the final
    pitch through the returning chord, keeping the next attack intact. }
  A := MakeBank('tie', RiffLead or RiffHarmony, 0, False, False, False, True, 0, True);
  with A.Motifs[0] do
  begin
    Action[5] := lmsHold;
    SubCount[5] := 0;
    SharedRiff[5] := Default(TSharedRiffStep);
    SubCount[4] := 2;
  end;
  Before := TReplyCapture.Create;
  try
    SawContinuation := False;
    SawRelease := False;
    for I := -3 to 3 do
    begin
      A.Motifs[0].SubDelta1[4] := I;
      Render(A, 149, 0, False, True, 0, 2028, rmSingle, Before);
      SawContinuation := SawContinuation or Before.Continued;
      SawRelease := SawRelease or Before.Released;
    end;
    Check(SawContinuation and SawRelease, 'Ties must include compatible and clashing returns');
  finally
    Before.Free;
  end;

  { The acoustic link and the pitch reading are separate observations.
    A second reading has a different subdivision and stays available. }
  for Observation := koUnknown to koNoSupport do
  begin
    A := MakeBank('controls', RiffLead or RiffHarmony, 0, False, False, False, True,
      0, True, True, Observation);
    Check((A.Motifs[0].Examples[0].ReplyLink.Span = 3) and
      (A.Motifs[0].Examples[0].ReplyLowPercent = 0), 'Inferred drum contrast without evidence');
  end;
  A := MakeBank('linked', RiffLead or RiffHarmony, 0, False, False, False, True, 0, True, True);
  SawKeep := False;
  SawSoft := False;
  M := A.Motifs[0];
  Check(M.Examples[0].ReplyLink.LagFrames = 72345, 'Lost in-phrase link during mining');
  A.Motifs[0].Examples[0].Lead.Pairs[2][0].ResolveTo := 63;
  Render(A, 181, 0, False, True, 0, 2028, rmExplore, nil, True);
  M.SubCount[8] := 3;
  M.SubDelta1[8] := -7;
  M.SubCount[2] := 1;
  M.Examples[0].Lead.Pairs[2][0].ResolveTo := 63;
  SawFirst := False;
  SawSecond := False;
  SawPair := False;
  for Seed := 1 to 128 do
  begin
    R := SolveMotifReply(M, [0..15], rmExplore, Seed);
    Solo := SolveMotifReply(M, [0..15], rmSingle, Seed);
    Check((Solo.Linked = R.Linked) and (Solo.PairSteps = []), 'Single voice changed the link solve');
    Check((R.KitChoice = R.Linked) and (Solo.KitVelocityPercent = R.KitVelocityPercent),
      'Drum choice escaped linked evidence or depended on lead voicing');
    Solo := SolveMotifReply(M, [0..15], rmExplore, Seed, [], 16, False);
    Check((Solo.Linked = R.Linked) and not Solo.KitChoice and (Solo.KitVelocityPercent = 0),
      'Drum pin changed linked reading or allowed contrast');
    if R.Linked then
    begin
      Check(R.KitVelocityPercent in [30, 100], 'Wrong velocity scale');
      SawKeep := SawKeep or (R.KitVelocityPercent = 100);
      SawSoft := SawSoft or (R.KitVelocityPercent = 30);
    end;
    Check(not SolveMotifReply(M, [0..15], rmThrough, Seed).Linked, 'Forced backing admitted a link');
    Check(not SolveMotifReply(M, [0..9], rmExplore, Seed).LinkOffered, 'Linked across a hard exclusion');
    if not R.LinkOffered then Continue;
    ApplyMotifReply(M, R, Plan);
    if not R.Linked then
    begin
      SawFirst := True;
      Check(Plan.Motif.SubCount[8] = 3, 'Independent reading lost a triplet');
    end
    else
    begin
      SawSecond := True;
      for I := 0 to 2 do
        Check((R.Contour.Pitch[8 + I] = R.Contour.Pitch[2 + I]) and
          ((I + 2 in R.PairSteps) = (I + 8 in R.PairSteps)) and
          (Plan.Motif.SubCount[8 + I] = Plan.Motif.SubCount[2 + I]) and
          (Plan.Motif.Accent[8 + I] = M.Accent[8 + I]), 'Incoherent linked reading');
      if 2 in R.PairSteps then
      begin
        Check((Plan.Motif.SubCount[8] = 2) and (Plan.Motif.SubDelta1[8] = 0),
          'Linked single return did not follow the opening pair');
        SawPair := True;
      end;
    end;
  end;
  Check(SawFirst and SawSecond and SawPair, 'Missing local, linked or paired reading');
  Check(SawKeep and SawSoft, 'Kit dynamics had no alternative');

  { A spare lead group can yield the floor. Coupled riffs, pickups and
    incomplete target ranges cannot be traded for the extra answer. }
  for I := 0 to 15 do
  begin
    M.Action[I] := lmsRest;
    M.SharedRiff[I] := Default(TSharedRiffStep);
    if I in [0,2..4,8..10] then M.Action[I] := lmsAttack;
  end;
  SawSecond := False;
  for Seed := 1 to 32 do
  begin
    R := SolveMotifReply(M, [0..15], rmExplore, Seed, [8..15], 6);
    if R.Linked then
    begin
      SawSecond := True;
      Check((R.LeadRests = [0]) and (R.BreakSteps = [2..4,8..10]), 'Wrong sparse trade');
    end
    else Check((R.LeadRests = []) and (R.BreakSteps <= [2..4]), 'Independent reply spent late steps');
    M.SharedRiff[0].Partners := RiffLead;
    Check(not SolveMotifReply(M, [0..15], rmExplore, Seed, [8..15], 6).LinkOffered,
      'Rest removed a coupled note');
    M.SharedRiff[0].Partners := 0;
    M.SubOffsetQ[0] := 2;
    Check(not SolveMotifReply(M, [0..15], rmExplore, Seed, [8..15], 6).LinkOffered,
      'Rest removed a pickup');
    M.SubOffsetQ[0] := 0;
  end;
  Check(SawSecond, 'Sparse alternative unavailable');
end;

procedure TestSparseBreakProjection;
var
  Items: array[0..3] of TLearnedMotifBank;
  Bank: TLearnedMotifBank;
  D: TCompositionDirections;
  P: THookPlan;
  I, Choices: Integer;
begin
  for I := 0 to 3 do
    Items[I] := MakeBank('sparse' + IntToStr(I), RiffHarmony or RiffLead, 0,
      False, False, False, False, I);
  Items[3].Motifs[0].Examples[0].Lead.BackingBreaks := [12, 13];
  Bank := BlendMotifBanks(Items, [1.0, 1.0, 1.0, 1.0]);
  Check(Length(Bank.Motifs) = 4, 'Sparse break fixture merged');
  D := DefaultCompositionDirections;
  D.PhraseEndStep := 12;
  D.WaitForGuitar := True;
  P := SolveHook(Bank, D, 2026);
  Choices := P.CandidateCount;
  D.RequireBreaks := True;
  for I := 1 to 5 do
  begin
    P := SolveHook(Bank, D, I);
    Check((P.Status = gnsSolved) and (P.CandidateCount < Choices) and
      (P.BreakSteps <> []) and (P.AnswerExample.SourceId = 'sparse3'),
      'Rare observed answer exhausted search or lost its source');
  end;
end;

procedure TestContourGaps;
var
  B: TLearnedMotifBank;
  G: TCompositionDirections;
  P, Q: THookPlan;
  I, J: Integer;
begin
  B := MakeBank('gap', RiffHarmony or RiffLead, 0, False, True);
  Check(B.Motifs[0].Examples[0].Lead.Known = [0..2, 4..15], 'Unknown pitch became evidence');
  G := DefaultCompositionDirections;
  G.PhraseEndStep := 12;
  P := SolveHook(B, G, 2026);
  Check((P.Status = gnsSolved) and (P.Contour.Known <> []), 'Missing measured line');
  for I := 0 to 15 do
    if I in P.Contour.Known then
    begin
      if I < P.Split then J := I else J := P.AnswerStart + I - P.Split;
      Check((J <> 3) and (I < P.PhraseEnd) and
        (P.Contour.Pitch[I] = B.Motifs[0].Examples[0].Lead.Pitch[J]), 'Wrong source fragment');
    end;
  G.FollowContour := False;
  Q := SolveHook(B, G, 2026);
  Check((Q.Status = gnsSolved) and (Q.Contour.Known = []) and (Q.Split = P.Split) and
    (Q.AnswerStart = P.AnswerStart) and (Q.KitEligible = P.KitEligible), 'Contour changed WFC choice');
end;

procedure TestKeptEntrances;
var
  LParent, LChild, LMixed: TLearnedMotifBank;
  LKept: TKeptEntrance;
  LJson: TJSONObject;
  LPlan: THookPlan;
  LGuide: TCompositionDirections;
  I: Integer;
  LFree, LWait: Boolean;
begin
  LParent := MakeBank('A', RiffLead or RiffHarmony, 0);
  LChild := CopyLearnedMotifBank(LParent);
  LKept.JobId := 'take-1';
  LKept.EndStep := 12;
  LKept.Locked := False;
  KeepEntrance(LChild, LKept);
  LJson := EncodeLearnedMotifBank(LChild);
  try
    LChild := DecodeLearnedMotifBank(LJson);
  finally
    LJson.Free;
  end;
  LMixed := BlendMotifBanks([LChild, LChild, LParent], [1.0, 1.0, 1.0]);
  Check((Length(LParent.Entrances) = 0) and (Length(LMixed.Entrances) = 1),
    'Shared discovery duplicated or changed its parent');
  LGuide := Default(TCompositionDirections);
  LFree := False;
  LWait := False;
  for I := 1 to 20 do
  begin
    LPlan := SolveHook(LMixed, LGuide, I);
    Check(LPlan.Status = gnsSolved, 'Inherited soft choice');
    LFree := LFree or (LPlan.KitEligible = 0);
    LWait := LWait or (LPlan.KitEligible > 0);
  end;
  Check(LFree and LWait, 'Kept preference collapsed into a lock');
  LKept.Locked := True;
  KeepEntrance(LMixed, LKept);
  LPlan := SolveHook(LMixed, LGuide, 1);
  Check(LPlan.InheritedLock and (LPlan.KitEligible = 12) and not LChild.Entrances[0].Locked,
    'Failed to lock a kept entrance independently');
  LGuide := DefaultCompositionDirections;
  LGuide.WaitForGuitar := True;
  LGuide.PhraseEndStep := 10;
  LPlan := SolveHook(LMixed, LGuide, 1);
  Check((LPlan.Status = gnsContradiction) and (Pos('take-1', LPlan.Detail) > 0),
    'Dropped an inherited lock');
end;

procedure TestReplay;
var
  LBank: TLearnedMotifBank;
  LFirst: TAudioSamples;
  LSecond: TAudioSamples;
  I: Integer;
  LAudible: Boolean;
begin
  LBank := TestLearningAndStorage;
  LFirst := Render(LBank, 1024);
  LSecond := Render(LBank, 317);
  Check(Length(LFirst) = Length(LSecond), 'Replay length');
  LAudible := False;
  for I := 0 to High(LFirst) do
  begin
    Check(LFirst[I] = LSecond[I], 'Replay sample');
    LAudible := LAudible or (Abs(LFirst[I]) > 0.001);
  end;
  Check(LAudible, 'Silent render');
  LFirst := Render(LBank, 1024, 12);
  LSecond := Render(LBank, 317, 12);
  Check(Length(LFirst) = Length(LSecond), 'Directed replay length');
  for I := 0 to High(LFirst) do
    Check(LFirst[I] = LSecond[I], 'Directed replay sample');
  LBank := MakeBank('chord changes', 0, 0, False, False, True);
  Check(LBank.UnisonRiffRatio01 = 0, 'Stationary bass should not create a shared line');
  LFirst := Render(LBank, 1024, 12, True);
  LSecond := Render(LBank, 317, 12, True);
  Check(Length(LFirst) = Length(LSecond), 'Return replay length');
  for I := 0 to High(LFirst) do
    Check(LFirst[I] = LSecond[I], 'Return replay sample');
  LSecond := Render(LBank, 317, 12, True, False);
  LAudible := False;
  for I := 0 to High(LFirst) do
    if LFirst[I] <> LSecond[I] then LAudible := True;
  Check(LAudible, 'Contour override never reached the instrument');
end;

begin
  TestDirectionSettings;
  TestOpening;
  TestReturns;
  TestMovingRegisters;
  TestBackingMeasurement;
  TestFocusedExchange;
  TestFocusedRepeatedFigure;
  TestHookAnswers;
  TestDevelopedHookAnswer;
  TestBackingChoice;
  TestPairChoice;
  TestMotifReplies;
  TestSparseBreakProjection;
  TestContourGaps;
  TestKeptEntrances;
  TestVariedReturnWeight;
  TestReblendedObservations;
  TestMotifBacking;
  TestPassageTouches;
  TestFullBanks;
  TestMixedPhraseDomains;
  TestBassPocket;
  TestUncertainGroove;
  TestLearnedEntrances;
  TestBassExpression;
  TestChordTiming;
  TestReplay;
  WriteLn('PASS shared riff learning, blending, storage, WFC performance and replay');
end.
