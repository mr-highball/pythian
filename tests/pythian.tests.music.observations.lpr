(*
Copyright (c) 2026 mr-highball
SPDX-License-Identifier: LicenseRef-Pythian-NC-1.0
Pythian - noncommercial research and use with attribution.
Commercial use requires written permission. See LICENSE and NOTICE.md.
*)

program pythian_tests_music_observations;
{$mode delphi}
{$H+}
uses SysUtils, Math, pythian.audio, pythian.progress, pythian.music.observations,
  pythian.tonal, pythian.pitch.track, pythian.pitch.regions,
  pythian.music.sound, pythian.music.proposal, pythian.music.proposal.codec,
  pythian.hash, pythian.chord, pythian.music.articulation,
  pythian.synth, pythian.automation, pythian.music.connections;

type
  ECancelled = class(Exception);
  TProbe = class
    Stage: String;
    procedure Observe(const AProgress: TWorkProgress);
  end;

var
  GChecks: Integer;

procedure Check(const ACondition: Boolean; const AMessage: String);
begin
  Inc(GChecks);
  if not ACondition then raise Exception.Create(AMessage);
end;

procedure TProbe.Observe(const AProgress: TWorkProgress);
begin
  if (AProgress.Stage = 'musical_pitch_channel') or (AProgress.Stage = Stage) then
    raise ECancelled.Create('Requested cancellation');
end;

procedure RunProposalCodec(const AGrid: TProposedMusicalGrid);
var
  LBound: TBoundMusicalProposal;
  LLoaded: TBoundMusicalProposal;
  LBytes: TAudioBytes;
  LBroken: TAudioBytes;
  LPrevious: TAudioBytes;
  LFailed: Boolean;
  LProbe: TProbe;
begin
  LBound := Default(TBoundMusicalProposal);
  LBound.SourceSha256 := StringOfChar('a', 64);
  LBound.StartFrame := 4294967419;
  LBound.Grid := AGrid;
  LBytes := EncodeMusicalProposal(LBound);
  LLoaded := DecodeMusicalProposal(LBytes);
  Check((LLoaded.SourceSha256 = LBound.SourceSha256) and
    (LLoaded.StartFrame = LBound.StartFrame), 'Cached proposal retains exact original identity and wide offset');
  Check(Sha256Bytes(EncodeMusicalProposal(LLoaded)) = Sha256Bytes(LBytes),
    'Complete musical proposal codec is canonical and replayable');
  Writeln('Proposal cache SHA256: ', Sha256Bytes(LBytes));
  LLoaded.Grid.Frames[0][0].Tones[0].Pitch := 2;
  Check((AGrid.Frames[0][0].Tones[0].Pitch <> 2) and
    (LBound.Grid.Frames[0][0].Tones[0].Pitch <> 2), 'Decoded proposal has detached musical records');
  LBroken := Copy(LBytes);
  LBroken[12] := LBroken[12] xor 1;
  LFailed := False;
  try LLoaded := DecodeMusicalProposal(LBroken);
  except on E: EAudio do LFailed := True end;
  Check(LFailed and (LLoaded.Grid.Frames[0][0].Tones[0].Pitch = 2),
    'Corrupt cache rejects without replacing accepted evidence');
  LBroken := Copy(LBytes, 0, Length(LBytes) - 1);
  LFailed := False;
  try LLoaded := DecodeMusicalProposal(LBroken);
  except on E: EAudio do LFailed := True end;
  Check(LFailed, 'Truncated cached proposal rejects');
  LProbe := TProbe.Create;
  try
    LPrevious := [1, 2, 3];
    LProbe.Stage := 'musical_proposal_encode';
    LFailed := False;
    try LPrevious := EncodeMusicalProposal(LBound, LProbe.Observe);
    except on E: ECancelled do LFailed := True end;
    Check(LFailed and (Length(LPrevious) = 3) and (LPrevious[0] = 1),
      'Cancelled encoding preserves forwarded caller bytes');
    LProbe.Stage := 'musical_proposal_decode';
    LFailed := False;
    try LLoaded := DecodeMusicalProposal(LBytes, LProbe.Observe);
    except on E: ECancelled do LFailed := True end;
    Check(LFailed and (LLoaded.Grid.Frames[0][0].Tones[0].Pitch = 2),
      'Cancelled decoding preserves forwarded caller proposal');
  finally LProbe.Free end;
end;

function Tone(const ASeconds, AChannels: Integer; const ASilentLeft: Boolean): TAudioClip;
var
  LSamples: TAudioSamples;
  I: Integer;
begin
  SetLength(LSamples, 8000 * ASeconds * AChannels);
  for I := 0 to 8000 * ASeconds - 1 do
  begin
    if not ASilentLeft then LSamples[I * AChannels] := 0.2 * Sin(2 * Pi * 261.625565 * I / 8000);
    if AChannels = 2 then LSamples[I * 2 + 1] := 0.2 * Sin(2 * Pi * 440 * I / 8000);
  end;
  Result := TAudioClip.Create(8000, AChannels, LSamples);
end;

procedure RunSound;
var
  LSound, LReplay: TMusicalSound;
  LVoice, LOriginal, LApplied: TSynthVoice;
  LFailed: Boolean;
  LCurve: TAutomationCurve;
begin
  Check(ProposeMusicalSound(1200, 0.05, 0.2, LSound), 'Nonsilent sound suggestion available');
  Check((LSound.CutoffHz = 2400) and (LSound.SustainPercent = 25), 'Explicit brightness and dynamics mapping');
  Check(ProposeMusicalSound(1200, 0.05, 0.2, LReplay) and
    (LSound.CutoffHz = LReplay.CutoffHz) and (LSound.SustainPercent = LReplay.SustainPercent), 'Sound mapping deterministic');
  LVoice := DefaultSynthVoice;
  LOriginal := LVoice;
  LApplied := ApplyMusicalSound(LVoice, LSound, 24000);
  Check((LApplied.CutoffHz = 2400) and (LApplied.Envelope.SustainLevel = 0.25), 'Actual shared voice controls changed');
  Check((LVoice.CutoffHz = LOriginal.CutoffHz) and
    (LVoice.Envelope.SustainLevel = LOriginal.Envelope.SustainLevel), 'Source voice remains unchanged');
  Check((LApplied.Gain = LVoice.Gain) and (LApplied.Shape = LVoice.Shape) and
    (LApplied.Envelope.AttackSeconds = LVoice.Envelope.AttackSeconds), 'Other sound choices remain explicit');
  Check(not ProposeMusicalSound(0, 0, 0, LReplay), 'Silence does not invent a sound suggestion');
  Check((LReplay.CutoffHz = 0) and (LReplay.SustainPercent = 0), 'Unavailable proposal is empty');
  Check(ProposeMusicalSound(1E100, 0, 0.2, LReplay) and
    (LReplay.CutoffHz = 10000) and (LReplay.SustainPercent = 0), 'Extreme finite observations remain bounded');
  Check(ProposeMusicalSound(0, 0.2, 0.2, LReplay) and
    (LReplay.CutoffHz = 100) and (LReplay.SustainPercent = 100), 'Low brightness and steady dynamics endpoints');
  LFailed := False;
  try ProposeMusicalSound(100, 0.3, 0.2, LReplay);
  except on E: EAudio do LFailed := True end;
  Check(LFailed, 'Inverted observed dynamics rejected');
  LFailed := False;
  try ProposeMusicalSound(NaN, 0.1, 0.2, LReplay);
  except on E: EAudio do LFailed := True end;
  Check(LFailed, 'Nonfinite observations rejected');
  LFailed := False;
  LSound.CutoffHz := 6000;
  try LApplied := ApplyMusicalSound(LVoice, LSound, 8000);
  except on E: EAudio do LFailed := True end;
  Check(LFailed and (LApplied.CutoffHz = 2400), 'Rate-incompatible control preserves accepted voice');
  LSound.CutoffHz := 2400;
  LSound.SustainPercent := 101;
  LFailed := False;
  try LApplied := ApplyMusicalSound(LVoice, LSound, 24000);
  except on E: EAudio do LFailed := True end;
  Check(LFailed and (LApplied.Envelope.SustainLevel = 0.25), 'Invalid controls preserve previous result');
  LSound.SustainPercent := 25;
  LCurve := TAutomationCurve.CreateLfo(100, alsSine);
  try
    LVoice.Automation.CutoffHz := LCurve;
    LFailed := False;
    try LApplied := ApplyMusicalSound(LVoice, LSound, 24000);
    except on E: EAudio do LFailed := True end;
    Check(LFailed, 'Existing automation is not silently overridden');
  finally LCurve.Free end;
end;

procedure RunLeadConnections;
const
  CStep = 2400;
  CRate = 8000;
var
  LGrid, LCopy: TProposedMusicalGrid;
  LSamples: TAudioSamples;
  LClip: TAudioClip;
  LPhase: Double;
  I, J, LNote: Integer;

  function Measure: TLeadConnections;
  begin
    LClip := TAudioClip.Create(CRate, 2, LSamples);
    try
      Result := MeasureLeadConnections(LClip, LGrid);
    finally
      LClip.Free;
    end;
  end;
begin
  LGrid := Default(TProposedMusicalGrid);
  LGrid.SampleRate := CRate;
  SetLength(LGrid.Frames, 3);
  SetLength(LGrid.CellOffsets, 4);
  SetLength(LGrid.Known, 3);
  SetLength(LGrid.LeadGestures, 3);
  for I := 0 to 2 do
  begin
    LGrid.Known[I] := True;
    LGrid.CellOffsets[I+1] := (I+1) * CStep;
    SetLength(LGrid.Frames[I], 3);
    LGrid.Frames[I][2].Action := caAttack;
    SetLength(LGrid.Frames[I][2].Tones, 1);
    LGrid.Frames[I][2].Tones[0].Pitch := 57 + I * 2;
    with LGrid.LeadGestures[I] do
    begin
      SubCount := 1;
      ExprFlags := CLgfMoving;
      for J := 0 to 2 do Touches[J].ToneHz[1] := 450;
    end;
  end;
  with LGrid.LeadGestures[1] do
  begin
    SubCount := 3;
    SubDelta1 := 2;
    SubDelta2 := 1;
    Touches[1].EntryPermille := 250;
  end;
  SetLength(LSamples, 6 * CStep);
  LPhase := 0;
  for I := 0 to 3 * CStep - 1 do
  begin
    if I < CStep then LNote := 0
    else if I < CStep + 600 then LNote := 2
    else if I < CStep + 1600 then LNote := 4
    else if I < 2 * CStep then LNote := 3
    else LNote := 4;
    LPhase := LPhase + 2 * Pi * 220 * Power(2, LNote / 12) / CRate;
    LSamples[2*I] := 0.1 * Sin(LPhase);
    LSamples[2*I+1] := -LSamples[2*I];
  end;
  LGrid.LeadConnections := Measure;
  Check((LGrid.LeadConnections[0] = 0) and
    (LGrid.LeadConnections[1] = CLgfConnectionMask) and
    (LGrid.LeadConnections[2] = CLgfJoinFirst), 'Opposed channels lost a smooth transition');
  LCopy := CopyProposedMusicalGrid(LGrid);
  LCopy.LeadConnections[1] := 0;
  Check(LGrid.LeadConnections[1] = CLgfConnectionMask, 'Connection evidence was aliased');
  LGrid.Known[0] := False;
  Check(Measure[1] = (CLgfJoinSecond or CLgfJoinThird), 'Connected through an unknown step');
  LGrid.Known[0] := True;
  LGrid.Frames[0][2].Action := caRest;
  Check(Measure[1] = (CLgfJoinSecond or CLgfJoinThird), 'Connected over a rest');
  LGrid.Frames[0][2].Action := caAttack;
  LGrid.Frames[0][2].Tones[0].Pitch := 54;
  Check(Measure[1] = (CLgfJoinSecond or CLgfJoinThird), 'Joined a wide leap');
  LGrid.Frames[0][2].Tones[0].Pitch := 59;
  Check(Measure[1] = (CLgfJoinSecond or CLgfJoinThird), 'Joined a repeated pitch');
  LGrid.Frames[0][2].Tones[0].Pitch := 57;
  LGrid.LeadGestures[1].Touches[1].ToneHz[1] := 0;
  Check(Measure[1] = CLgfJoinFirst, 'Missing pitched support was ignored');
  LGrid.LeadGestures[1].Touches[1].ToneHz[1] := 450;
  LGrid.LeadGestures[1].SubOffsetQ := 1;
  Check((Measure[1] = 0) and (Measure[2] = 0), 'Connected over a delayed entry');
  LGrid.LeadGestures[1].SubOffsetQ := 0;
  for I := CStep + 600 to CStep + 639 do
    LSamples[2*I] := LSamples[2*I] + 0.12 * Sin(2 * Pi * 3200 * I / CRate);
  Check(Measure[1] = (CLgfJoinFirst or CLgfJoinThird), 'Missed a pick at the measured inner entry');
  for I := 2 * (2*CStep - 90) to 4*CStep - 1 do LSamples[I] := 0;
  Check(Measure[2] = 0, 'Connected through a silent gap');
end;

procedure RunLeadJoins;
const
  CRate = 24000;
  CStep = CRate * 32 div 100;
var
  LSamples: TAudioSamples;
  LClip: TAudioClip;
  LObs: TMusicalObservations;
  I: Integer;

  procedure CheckJoin(const ACount: Integer;
    const AMixA, AMixB, AHarmA, AHarmB: Double;
    const AFlags: Byte; const ALabel: String);
  var
    J, LOffset: Integer;
    LGrid: TProposedMusicalGrid;
  begin
    { Control the pitch and attack evidence independently. Keep the
      measured analysis windows, energy and feature alignment. }
    for J := 0 to High(LObs.Features) do
    begin
      LOffset := (LObs.Features[J].StartFrame +
        LObs.AnalysisOptions.HopFrames div 2) mod CStep;
      LObs.MovingMidi[J] := 52 + 2 * ((ACount * LOffset) div CStep);
      if LOffset < CStep div 2 then
      begin
        LObs.Features[J].Flux := AMixA;
        LObs.HarmonicFeatures[J].Flux := AHarmA;
      end
      else
      begin
        LObs.Features[J].Flux := AMixB;
        LObs.HarmonicFeatures[J].Flux := AHarmB;
      end;
    end;
    LGrid := ProposeMusicalGrid(LObs, CRate, LClip.FrameCount, 640000);
    with LGrid.LeadGestures[1] do
    begin
      Check((SubCount = ACount) and (SubDelta1 = 2), ALabel + ' lost its interval');
      Check((ExprFlags and (CLgfBend or CLgfLegato)) = AFlags,
        ALabel + ' unexpected expression ' + IntToStr(ExprFlags));
    end;
  end;

  procedure CheckPitchShape(const AShift: Integer; const AGap, AFlat: Boolean);
  var
    J, B, D, LAt: Integer;
    LGrid: TProposedMusicalGrid;
  begin
    for J := 0 to High(LObs.Features) do
    begin
      LAt := LObs.Features[J].StartFrame + LObs.Features[J].ValidFrames div 2;
      B := (LAt mod CStep) * 5 div CStep;
      D := AShift;
      if not AFlat then Inc(D, (2 - Abs(2 - B)) * 20);
      LObs.MovingMidi[J] := 52;
      with LObs.MovingSpectra[J] do
      begin
        CenterFrame := LAt;
        CenterHz := 460;
        Power := 1;
        PitchHz := 440 * Math.Power(2, (52 - 69 + D * 0.01) / 12);
        if AGap and (B = 2) then PitchHz := 0;
      end;
    end;
    LGrid := ProposeMusicalGrid(LObs, CRate, LClip.FrameCount, 640000);
    with LGrid.LeadGestures[1] do
    begin
      Check(SubCount = 1, 'Small pitch motion created an extra note');
      if AGap or AFlat then
        Check(not HasMusicPitchMotion(Touches[0].PitchCents), 'Gap or tuning invented a bend')
      else
        Check((Touches[0].PitchCents[0] = -16) and (Touches[0].PitchCents[1] = 4) and
          (Touches[0].PitchCents[2] = 24) and (Touches[0].PitchCents[3] = 4) and
          (Touches[0].PitchCents[4] = -16), 'Pitch shape changed with tuning');
    end;
  end;

  procedure CheckTiming(const ACount: Integer; const ACompeting: Boolean);
  var
    J, LOffset: Integer;
    LGrid: TProposedMusicalGrid;
  begin
    for J := 0 to High(LObs.Features) do
    begin
      LOffset := (LObs.Features[J].StartFrame + LObs.Features[J].ValidFrames div 2) mod CStep;
      if ACount = 2 then
      begin
        if LOffset < CStep * 3 div 5 then LObs.MovingMidi[J] := 52
        else LObs.MovingMidi[J] := 54;
      end
      else if LOffset < CStep div 4 then LObs.MovingMidi[J] := 52
      else if LOffset < CStep * 7 div 10 then LObs.MovingMidi[J] := 54
      else LObs.MovingMidi[J] := 52;
      if ACompeting and (LOffset >= CStep div 4) and
        (LOffset < CStep div 4 + LObs.AnalysisOptions.HopFrames) then
        LObs.MovingMidi[J] := 59;
    end;
    LGrid := ProposeMusicalGrid(LObs, CRate, LClip.FrameCount, 640000);
    with LGrid.LeadGestures[1] do
    begin
      Check(SubCount = ACount, 'Shifted entry changed the note count');
      Check(Touches[0].EntryPermille = 0, 'Moved the downbeat');
      if ACount = 2 then Check(Abs(Integer(Touches[1].EntryPermille) - 600) <= 17,
        'Pair did not keep its late second attack')
      else
      begin
        if ACompeting then
          Check(Touches[1].EntryPermille = 0, 'Guessed through a competing pitch')
        else
          Check(Abs(Integer(Touches[1].EntryPermille) - 250) <= 17, 'Lost early second attack');
        Check((SubDelta2 = 0) and (Abs(Integer(Touches[2].EntryPermille) - 700) <= 17),
          'Returning pitch lost its own timing');
      end;
    end;
  end;

  procedure CheckEarlyAccent(const ARepeatOnly: Boolean);
  var
    J, LCenter, LOffset, LInner: Integer;
    LGrid: TProposedMusicalGrid;
  begin
    CheckTiming(3, False);
    { The second note starts a quarter of the way through the cell.
      Its bright onset lies before an evenly divided triplet would play it.
      Two feature hops may point at the same measured FFT. }
    LInner := 0;
    for J := 0 to High(LObs.Features) do
    begin
      LCenter := LObs.Features[J].StartFrame + LObs.Features[J].ValidFrames div 2;
      LOffset := LCenter - CStep;
      with LObs.MovingSpectra[J] do
      begin
        Power := 0;
        if (LOffset < 0) or (LOffset >= CStep) then Continue;
        CenterFrame := LCenter;
        CenterHz := 360;
        Power := 4;
        if LObs.MovingMidi[J] <> 54 then Continue;
        Inc(LInner);
        case LInner of
          1, 2:
            begin
              CenterFrame := CStep + 29 * CStep div 100;
              CenterHz := 940;
              Power := 16;
            end;
          3:
            begin
              CenterFrame := CStep + 39 * CStep div 100;
              CenterHz := 440;
              if ARepeatOnly then Power := 0;
            end;
        else
          Power := 0;
        end;
      end;
    end;
    Check(LInner >= 3, 'Missing middle feature hops');
    LGrid := ProposeMusicalGrid(LObs, CRate, LClip.FrameCount, 640000);
    with LGrid.LeadGestures[1] do
    begin
      Check((SubCount = 3) and (Touches[1].EntryPermille > 0), 'Lost shifted triplet');
      if ARepeatOnly then
        Check((Touches[0].AccentPercent = 0) and (Touches[1].AccentPercent = 0) and
          (Touches[2].AccentPercent = 0), 'Repeated spectrum invented a measured accent')
      else
      begin
        Check((Touches[1].ToneHz[0] = 840) and (Touches[1].ToneHz[1] = 0),
          'A shifted attack used the grid clock or counted a spectrum twice');
        Check((Touches[0].AccentPercent = 84) and (Touches[1].AccentPercent = 132) and
          (Touches[2].AccentPercent = 84), 'Accent depends on repeated feature hops');
      end;
    end;
  end;

  procedure CheckTriplet(const AFirst, ASecond, AThird: Double;
    const AFlags: Byte; const AGap: Boolean = False);
  var
    J, K, LOffset, LThird: Integer;
    LGrid: TProposedMusicalGrid;
  begin
    for J := 0 to High(LObs.Features) do
    begin
      LOffset := (LObs.Features[J].StartFrame +
        LObs.AnalysisOptions.HopFrames div 2) mod CStep;
      LThird := (3 * LOffset) div CStep;
      LObs.MovingMidi[J] := 52 + 2 * LThird;
      LObs.MovingSpectra[J].CenterFrame := LObs.Features[J].StartFrame +
        LObs.AnalysisOptions.HopFrames div 2;
      LObs.MovingSpectra[J].CenterHz := 320 + 240 * LThird;
      LObs.MovingSpectra[J].Power := Sqr(2 + LThird);
      if AGap and (LThird = 1) then LObs.MovingSpectra[J].Power := 0;
      case LThird of
        0: LObs.Features[J].Flux := AFirst;
        1: LObs.Features[J].Flux := ASecond;
        2: LObs.Features[J].Flux := AThird;
      end;
      if AGap and (LThird = 1) then
      begin
        LObs.Features[J].Rms := 0;
        LObs.Features[J].Silent := True;
        for K := 0 to 11 do LObs.Features[J].Chroma[K] := 0;
      end;
    end;
    LGrid := ProposeMusicalGrid(LObs, CRate, LClip.FrameCount, 640000);
    with LGrid.LeadGestures[1] do
    begin
      Check((SubCount = 3) and (SubDelta1 = 2) and (SubDelta2 = 4), 'Triplet notes changed');
      if AGap then
        Check((Touches[1].EntryPermille = 0) and (Touches[2].EntryPermille = 0) and
          (Touches[0].AccentPercent = 0) and (Touches[1].ToneHz[1] = 0) and
          (Touches[2].AccentPercent = 0), 'Gap invented an accent or a tone')
      else
        Check((Touches[0].ToneHz[1] = 320) and (Touches[1].ToneHz[1] = 560) and
          (Touches[2].ToneHz[1] = 800) and (Touches[0].AccentPercent = 67) and
          (Touches[1].AccentPercent = 100) and (Touches[2].AccentPercent = 133),
          'Measured harmonic energy should govern the triplet');
      Check((ExprFlags and (CLgfLegato or CLgfJoinSecond or CLgfJoinThird)) = AFlags,
        'Unexpected triplet joins ' + IntToStr(ExprFlags) + ', expected ' + IntToStr(AFlags));
    end;
  end;

begin
  SetLength(LSamples, CStep * 5);
  for I := 0 to High(LSamples) do
    LSamples[I] := 0.22 * Sin(2 * Pi * 165 * I / CRate);
  LClip := TAudioClip.Create(CRate, 1, LSamples);
  try
    LObs := MeasureMusicalObservations(LClip);
    Check(LObs.HasSeparatedFeatures and (Length(LObs.MovingMidi) > 0),
      'Missing separated lead measurements');
    LObs.PercussiveRatio := 0.3;  { Exercise the separated feature path. }
    CheckJoin(2, 0.40, 0.18, 0.12, 0.12, CLgfLegato, 'Soft continuation');
    CheckJoin(2, 0.40, 0.18, 0.22, 0.08, CLgfLegato or CLgfBend, 'Rising candidate');
    CheckJoin(2, 0.24, 0.24, 0.73, 0.12, 0, 'Second pick');
    CheckJoin(2, 0.00, 0.00, 0.73, 0.12, 0, 'No attack evidence');
    CheckTriplet(0.40, 0.18, 0.18, CLgfLegato);
    CheckTriplet(0.40, 0.18, 0.40, CLgfJoinSecond);
    CheckTriplet(0.18, 0.40, 0.18, CLgfJoinThird);
    CheckTriplet(0.00, 0.00, 0.00, 0);
    CheckJoin(3, 0.40, 0.18, 0.12, 0.12, 0, 'Middle note still picked');
    CheckJoin(3, 0.24, 0.24, 0.73, 0.12, 0, 'Picked triplet');
    LObs.PercussiveRatio := 0.0;
    CheckJoin(2, 0.40, 0.18, 0.12, 0.12, CLgfLegato or CLgfBend, 'Full-band fallback');
    CheckJoin(2, 0.24, 0.24, 0.73, 0.12, 0, 'Full-band re-attack');
    CheckPitchShape(0, False, False);
    CheckPitchShape(-23, False, False);
    CheckPitchShape(-23, True, False);
    CheckPitchShape(17, False, True);
    CheckTiming(2, False);
    CheckTiming(3, False);
    CheckTiming(3, True);
    CheckEarlyAccent(False);
    CheckEarlyAccent(True);
    CheckTriplet(0.40, 0.18, 0.18, 0, True);
  finally
    LClip.Free;
  end;
end;

procedure RunUpperAttacks;
const
  CRate = 32000;
  CStep = CRate div 4;
var
  LSamples: TAudioSamples;
  LClip: TAudioClip;
  LObs: TMusicalObservations;
  LBase, LGrid: TProposedMusicalGrid;
  LStrength: TEnvelopeSeries;
  LRejected: Boolean;
  I, K, LState, LFound: Integer;
  LTime, LAge, LSignal, LNoise, LPrev, LGain: Double;
begin
  SetLength(LSamples, CStep * 10);
  LState := 39;
  LPrev := 0.0;
  for I := 0 to High(LSamples) do
  begin
    LTime := I / CRate;
    K := I div CStep;
    LAge := (I mod CStep) / CRate;
    { Sustained clipped harmonics and a continuous bright floor. }
    LSignal := 0.14 * (2.0 / (1.0 + Exp(-6.0 * Sin(2 * Pi * 220 * LTime))) - 1.0) +
      0.04 * Sin(2 * Pi * 330 * LTime);
    LState := (LState * 16807) mod 65537;
    LNoise := LState / 32768.0 - 1.0;
    LGain := 0.016;
    if K in [2, 4, 9] then
      LGain := LGain + 0.19 * Exp(-LAge * 17.0);
    LSamples[I] := LSignal + LGain * (LNoise - LPrev);
    LPrev := LNoise;
  end;
  LClip := TAudioClip.Create(CRate, 1, LSamples);
  try
    LObs := MeasureMusicalObservations(LClip);
    Check((Length(LObs.UpperAttacks) = Length(LObs.Features)) and
      LObs.HasSeparatedFeatures, 'Missing full-rate percussion measurements');
    LFound := 0;
    for I := 0 to High(LObs.UpperAttacks) do
      if LObs.UpperAttacks[I] > 0 then
      begin
        Inc(LFound);
        K := Round((LObs.Features[I].StartFrame +
          LObs.AnalysisOptions.WindowFrames div 2) / CStep);
        Check(K in [2, 4, 9], 'Sustained sound created an upper attack');
      end;
    Check(LFound = 3, 'Expected two early rises and a separate late one');

    { Remove the separated high-band cue to isolate the second path.
      The isolated rise at step 9 lacks local support. }
    for I := 0 to High(LObs.Features) do
      LObs.PercussiveBands[2].PositiveFlux[I] := 0.0;
    LStrength := LObs.UpperAttacks;
    LObs.UpperAttacks := nil;
    LBase := ProposeMusicalGrid(LObs, CRate, LClip.FrameCount, 500000);
    LObs.UpperAttacks := LStrength;
    LGrid := ProposeMusicalGrid(LObs, CRate, LClip.FrameCount, 500000);
    Check(Length(LGrid.Drums) = 10, 'Upper attack fixture clock');
    Check((Length(LGrid.BarDiagnostics) = 1) and
      LGrid.BarDiagnostics[0].UpperAttacks[2].ProposedHat and
      (Abs(LGrid.BarDiagnostics[0].UpperAttacks[2].Frame - 2 * CStep) < CRate div 40),
      'Diagnostic points to the recorded rise, relative to the measured window');
    Check((LGrid.BarDiagnostics[0].UpperAttacks[3].Frame = 0) and
      (LBase.BarDiagnostics[0].UpperAttacks[2].Frame = 0),
      'No diagnostic without a measured rise');
    for I := 0 to High(LGrid.Drums) do
    begin
      Check(LBase.Drums[I][2] = 0, 'Invented high stroke without evidence');
      Check((LGrid.Drums[I][2] > 0) = (I in [2, 4]),
        'Wrong supported stroke at step ' + IntToStr(I));
      Check((LBase.Drums[I][0] = LGrid.Drums[I][0]) and
        (LBase.Drums[I][1] = LGrid.Drums[I][1]), 'Changed kick or snare');
    end;
    LObs.UpperAttacks[0] := 1.1;
    LRejected := False;
    try
      LGrid := ProposeMusicalGrid(LObs, CRate, LClip.FrameCount, 500000);
    except on E: EAudio do LRejected := True end;
    Check(LRejected, 'Out-of-range rise was accepted');
    SetLength(LObs.UpperAttacks, 1);
    LObs.UpperAttacks[0] := 0.0;
    LRejected := False;
    try
      LGrid := ProposeMusicalGrid(LObs, CRate, LClip.FrameCount, 500000);
    except on E: EAudio do LRejected := True end;
    Check(LRejected, 'Truncated upper attack timeline was accepted');
  finally
    LClip.Free;
  end;
end;

procedure Run;
var
  LClip: TAudioClip;
  LMeasured, LReplay: TMusicalObservations;
  LSpan: TPitchSpan;
  LProbe: TProbe;
  LTrack: TPitchTrack;
  LRegions: TPitchRegions;
  LSummaries: TPitchRegionSummaries;
  LGrid, LCopyGrid: TProposedMusicalGrid;
  LBlock: TProposedMusicalBlock;
  LExcluded: TMusicalProposalFlags;
  LFailed: Boolean;
  LPitched: Integer;
  LEnd: Integer;
  I: Integer;
begin
  LClip := Tone(1, 1, False);
  try
    LMeasured := MeasureMusicalObservations(LClip);
    LReplay := MeasureMusicalObservations(LClip);
    Check(LMeasured.Tonal.CandidateCount = 24, 'Tonal alternatives available');
    Check(LMeasured.Tonal.Fits[0].Root = LReplay.Tonal.Fits[0].Root, 'Tonal replay');
    Check(LMeasured.Tonal.ScoreGap = LReplay.Tonal.ScoreGap, 'Fit score replay');
    Check((LMeasured.MeanCentroidHz > 200) and (LMeasured.MeanCentroidHz < 350), 'Tone centroid');
    Check(Length(LMeasured.ChannelPitches) = 1, 'Mono channel count');
    LPitched := 0;
    for LSpan in LMeasured.ChannelPitches[0] do
    begin
      if LSpan.Kind = pskPitch then
      begin
        Inc(LPitched);
        Check(LSpan.Note = 60, 'Controlled tone suggests middle C');
      end;
      Check((LSpan.StartFrame >= 0) and (LSpan.EndFrame <= 8000), 'Pitch extent bounded');
    end;
    Check(LPitched > 0, 'Controlled tone has pitches');
    Check(LMeasured.MaximumRms >= LMeasured.MinimumRms, 'RMS extent ordered');
    LGrid := ProposeMusicalGrid(LMeasured, 8000, 8000, 500000);
    RunProposalCodec(LGrid);
    SetLength(LExcluded, Length(LGrid.Frames));
    LBlock := ChooseProposedMusicalBlock(LGrid, 2, 2, LExcluded);
    Check(LBlock.CellCount = 2, 'Representative learning selects a contiguous known musical block');
    for I := LBlock.FirstCell to LBlock.FirstCell + LBlock.CellCount - 1 do LExcluded[I] := True;
    LBlock := ChooseProposedMusicalBlock(LGrid, 2, 2, LExcluded);
    Check((LBlock.CellCount = 1) and not LExcluded[LBlock.FirstCell],
      'Representative selection neither repeats excluded cells nor joins disjoint time');
    Check((Length(LGrid.Frames) = 4) and (Length(LGrid.RoleNames) = 3),
      'Portable complete eighth-note grid with three explicit proposed roles');
    Check(LGrid.Known[1] and (LGrid.Frames[1][0].Tones[0].Pitch in [36..47]) and
      (LGrid.PitchOrigins[1] = mppPeriodic) and (LGrid.Frames[1][2].Tones[0].Pitch = 60),
      'Measured C supplies periodic lead and an explicitly arranged spectral bass');
    LCopyGrid := CopyProposedMusicalGrid(LGrid);
    LCopyGrid.Frames[0][0].Tones[0].Pitch := 1;
    LCopyGrid.RoleOrigins[0] := 'changed';
    Check((LGrid.Frames[0][0].Tones[0].Pitch <> 1) and
      (LGrid.RoleOrigins[0] <> 'changed'), 'Portable nested proposal copies detach');
    LCopyGrid := ProposeMusicalGrid(LMeasured, 8000, 8000, 500001);
    Check(Length(LCopyGrid.Frames) = 3, 'Incomplete fractional final cell is omitted, never rounded into the source');
    LCopyGrid := CopyProposedMusicalGrid(LGrid);
    LCopyGrid.Frames[0][0].Action := caHold;
    LFailed := False;
    try ValidateProposedMusicalGrid(LCopyGrid);
    except on E: EAudio do LFailed := True end;
    Check(LFailed, 'Proposal cannot begin with an invented held note');
    Check(Length(LMeasured.ChannelPitches[0]) = Length(LReplay.ChannelPitches[0]), 'Span count replay');
    LTrack := TPitchTrack.Create(LClip, 0, DefaultPitchTrackOptions(8000));
    try
      SetLength(LRegions, 2);
      LRegions[0].StartFrame := 0;
      LRegions[0].EndFrame := 4000;
      LRegions[1].StartFrame := 4000;
      LRegions[1].EndFrame := 8000;
      LSummaries := SummarizePitchRegions(LTrack, LRegions, DefaultPitchRegionOptions);
      Check((Length(LSummaries) = 2) and (LSummaries[0].Note = 60) and
        (LSummaries[1].Note = 60), 'Portable primary pitch-region summaries retain controlled pitches');
      Check((Length(LSummaries[0].Votes) = 1) and (Length(LSummaries[1].Votes) = 1),
        'Region vote buffers reset independently');
      Check(LSummaries[1].Votes[0].WindowCount = LSummaries[1].PeriodicWindows,
        'Region votes do not accumulate previous regions');
    finally
      LTrack.Free;
    end;
    LProbe := TProbe.Create;
    try
      LFailed := False;
      try
        LReplay := MeasureMusicalObservations(LClip, LProbe.Observe);
      except
        on E: ECancelled do LFailed := True;
      end;
      Check(LFailed, 'Cancellation propagates');
      Check(LReplay.Tonal.ScoreGap = LMeasured.Tonal.ScoreGap, 'Failed call preserves previous result');
    finally
      LProbe.Free;
    end;
  finally
    LClip.Free;
  end;
  LClip := Tone(1, 1, True);
  try
    LMeasured := MeasureMusicalObservations(LClip);
    Check(LMeasured.Tonal.CandidateCount = 0, 'Silence invents no key');
    Check(LMeasured.MeanCentroidHz = 0, 'Silence has zero brightness');
    LGrid := ProposeMusicalGrid(LMeasured, 8000, 8000, 500000);
    Check(not LGrid.HasSound, 'Silence invents no sound recipe');
    for I := 0 to High(LGrid.Frames) do
      Check(LGrid.Known[I] and (LGrid.PitchOrigins[I] = mppSilence) and
        (LGrid.Frames[I][0].Action = caRest) and (LGrid.Drums[I][0] = 0),
        'Measured silence remains known rest with no invented pitched/drum events');
    for LSpan in LMeasured.ChannelPitches[0] do
      Check(LSpan.Kind = pskSilence, 'Silence distinguished from unknown');
  finally
    LClip.Free;
  end;
  LClip := Tone(9, 2, True);
  try
    LMeasured := MeasureMusicalObservations(LClip);
    Check(LMeasured.PitchFrames = 64000, 'Pitch limited to eight seconds');
    Check(Length(LMeasured.ChannelPitches) = 2, 'Stereo channels kept separate');
    Check(LMeasured.Features[High(LMeasured.Features)].StartFrame > 64000, 'Spectrum covers beyond pitch bound');
    LGrid := ProposeMusicalGrid(LMeasured, 8000, 72000, 500000, 1);
    Check((Length(LGrid.Frames) = 36) and (LGrid.PitchOrigins[34] = mppSpectral),
      'Beyond eight seconds remains explicit spectral proposal, never claimed periodic transcription');
    for I := 0 to 1 do
    begin
      LPitched := 0;
      LEnd := 0;
      for LSpan in LMeasured.ChannelPitches[I] do
      begin
        Check(LSpan.StartFrame >= LEnd, 'Pitch spans ordered without fabricated edge coverage');
        Check(LSpan.EndFrame <= 64000, 'Stereo pitch extent bounded');
        LEnd := LSpan.EndFrame;
        if LSpan.Kind = pskPitch then
        begin
          Inc(LPitched);
          Check((I = 1) and (LSpan.Note = 69), 'Right-channel A kept separate from silent left');
        end;
      end;
      if I = 0 then Check(LPitched = 0, 'Silent left is not downmixed')
      else Check(LPitched > 0, 'Right-channel evidence available');
    end;
  finally
    LClip.Free;
  end;
  LClip := TAudioClip.Create(8000, 1, [0.1, -0.1]);
  try
    LMeasured := MeasureMusicalObservations(LClip);
    Check((Length(LMeasured.ChannelPitches) = 1) and
      (Length(LMeasured.ChannelPitches[0]) = 0), 'Very short audio keeps spectral evidence without inventing pitches');
    Check(Length(LMeasured.Features) = 1, 'Very short spectral window retained');
    Check(Length(LMeasured.UpperAttacks) = 0, 'Low-rate source has no measured upper range');
  finally
    LClip.Free;
  end;
  LClip := Tone(31, 1, True);
  try
    LFailed := False;
    try
      LMeasured := MeasureMusicalObservations(LClip);
    except
      on E: EAudio do LFailed := True;
    end;
    Check(LFailed, 'Oversize observation rejected before analysis');
  finally
    LClip.Free;
  end;
  LFailed := False;
  try
    LMeasured := MeasureMusicalObservations(nil);
  except
    on E: EAudio do LFailed := True;
  end;
  Check(LFailed, 'Nil source rejected');
end;

procedure RunSubKickShare01;
const
  CRate = 48000;
var
  LSamples: TAudioSamples;
  LClip: TAudioClip;
  LObs: TMusicalObservations;
  I, H: Integer;
  LT, LHitT, LVal, LKickNum, LKickDen, LPluckNum, LPluckDen, LMag, LKickMean, LPluckMean: Double;
begin
  SetLength(LSamples, CRate * 2);
  for I := 0 to High(LSamples) do
  begin
    LT := I / CRate;
    LVal := 0.0;
    { Sub-105 Hz kick bursts in first half }
    for H := 0 to 2 do
    begin
      LHitT := LT - (0.10 + H * 0.20);
      if (LHitT >= 0.0) and (LHitT < 0.14) then
        LVal := LVal + 0.45 * Exp(-LHitT * 20.0) * Sin(2.0 * Pi * 65.0 * LHitT);
    end;
    { 150 Hz plucked low-mid string bursts (zero sub-105 Hz fundamental) in second half }
    for H := 0 to 2 do
    begin
      LHitT := LT - (1.10 + H * 0.20);
      if (LHitT >= 0.0) and (LHitT < 0.16) then
        LVal := LVal + 0.32 * Exp(-LHitT * 18.0) * (
          Sin(2.0 * Pi * 150.0 * LHitT) +
          0.55 * Sin(2.0 * Pi * 300.0 * LHitT) +
          0.30 * Sin(2.0 * Pi * 450.0 * LHitT));
    end;
    LSamples[I] := LVal;
  end;
  LClip := TAudioClip.Create(CRate, 1, LSamples);
  try
    LObs := MeasureMusicalObservations(LClip);
    Check(LObs.HasSeparatedFeatures and (Length(LObs.SubKickShare01) = Length(LObs.Features)),
      'SubKickShare01 timeline matches separated feature hops');
    LKickNum := 0.0; LKickDen := 0.0;
    LPluckNum := 0.0; LPluckDen := 0.0;
    for I := 0 to High(LObs.SubKickShare01) do
    begin
      Check((not IsNan(LObs.SubKickShare01[I])) and
            (LObs.SubKickShare01[I] >= 0.0) and (LObs.SubKickShare01[I] <= 1.0),
        'SubKickShare01 stays bounded in [0..1]');
      LT := (LObs.Features[I].StartFrame + LObs.Features[I].ValidFrames div 2) / CRate;
      LMag := LObs.PercussiveBands[0].Magnitude[I];
      if (LT >= 0.08) and (LT <= 0.62) and (LMag > 0.0) then
      begin
        LKickNum := LKickNum + LObs.SubKickShare01[I] * LMag;
        LKickDen := LKickDen + LMag;
      end;
      if (LT >= 1.08) and (LT <= 1.62) and (LMag > 0.0) then
      begin
        LPluckNum := LPluckNum + LObs.SubKickShare01[I] * LMag;
        LPluckDen := LPluckDen + LMag;
      end;
    end;
    Check((LKickDen > 0.0) and (LPluckDen > 0.0), 'Both kick and pluck windows have measured low-band energy');
    LKickMean := LKickNum / LKickDen;
    LPluckMean := LPluckNum / LPluckDen;
    Check(LKickMean >= 0.55, Format('65 Hz kick burst has high weighted SubKickShare01 (%.3f >= 0.55)', [LKickMean]));
    Check(LPluckMean <= 0.30, Format('150 Hz low-mid pluck burst has low weighted SubKickShare01 (%.3f <= 0.30)', [LPluckMean]));
  finally
    LClip.Free;
  end;
end;

begin
  RunSound;
  RunLeadJoins;
  RunLeadConnections;
  RunUpperAttacks;
  RunSubKickShare01;
  Run;
  WriteLn('PASS musical observations: ', GChecks, ' checks');
end.
