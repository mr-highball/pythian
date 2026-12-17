(*
Copyright (c) 2026 mr-highball
SPDX-License-Identifier: LicenseRef-Pythian-NC-1.0
Pythian - noncommercial research and use with attribution.
Commercial use requires written permission. See LICENSE and NOTICE.md.
*)
unit pythian.phys.drum.render;

{$mode delphi}
{$H+}

interface

uses
  pythian.audio,
  pythian.mix.recipe,
  pythian.percussion,
  pythian.acoustic.profile,
  pythian.progress,
  pythian.phys.types,
  pythian.phys.render,
  pythian.phys.drum.types;

type
  { Full-track percussion strike ledger recorded during Stage 1 streaming }
  TPhysicalDrumLedger = record
    EarliestFrame: Int64;
    Hits: TPhysicalDrumHitInputs;
    Count: Integer;
    DefaultKit: TPercussionCharacter;
    HasCustomRig: Boolean;
    Rig: TPhysicalDrumRig;
  end;

  { Rendered physical percussion output (stereo float32 buffers for Parts 3..5) }
  TPhysicalDrumRenderResult = record
    Active: Boolean;
    EngineMode: String;           { 'coupled_acoustic_membrane' | 'wdf_analog_circuit' }
    KitCharacter: TPercussionCharacter;
    HitCount: Integer;
    SimRateHz: Integer;
    HumanFeelPct: Integer;
    Stems: array[0..2] of TPhysFloatSamples; { 0=kick, 1=snare and toms, 2=hat and aux }
    PeakLevels: array[0..2] of Double;
    RmsLevels: array[0..2] of Double;
    Summary: String;
  end;

procedure InitPhysicalDrumLedger(var ALedger: TPhysicalDrumLedger;
  const ADefaultKit: TPercussionCharacter = pcRichStudio);
procedure AppendPhysicalDrumHit(var ALedger: TPhysicalDrumLedger;
  const AHit: TPhysicalDrumHitInput);
function CopyPhysicalDrumLedger(const ASource: TPhysicalDrumLedger): TPhysicalDrumLedger;

{ Resolves the effective physical drum rig from AcousticProfile + Kit + optional
  operator/MCP overrides, runs offline biomechanical drummer lookahead, and
  simulates coupled acoustic membranes/bronze cymbals (or WDF analog 808 circuits)
  with 3D stereo overheads across ATotalFrames at the requested quality tier! }
procedure RenderPhysicalDrumStems(const ALedger: TPhysicalDrumLedger;
  const ASampleRate: Integer; const ATotalFrames: Int64;
  const AQuality: TPhysicalQualityTier; const AAcoustic: TAcousticProfile;
  const ASeed: Cardinal; out AResult: TPhysicalDrumRenderResult;
  const ACheck: TPhysicalRenderCheck = nil;
  const AProgress: TWorkProgressCallback = nil;
  const AExpressionVersion: Integer = 1);

{ Fresh physical kit only. AMix includes the six scaled part faders.
  Apply once before arc and spatial sends, never to reused post-mix audio. }
procedure MixPhysicalDrumStems(var AResult: TPhysicalDrumRenderResult;
  const AMix: TStemMixRecipe; const ASampleRate: Integer;
  const ACheck: TPhysicalRenderCheck = nil; const AProgress: TWorkProgressCallback = nil);

implementation

uses
  SysUtils, Math, pythian.bus,
  pythian.phys.performer.percussion,
  pythian.phys.drum.membrane,
  pythian.phys.drum.cymbal,
  pythian.phys.drum.analog,
  pythian.phys.drum.room;

procedure InitPhysicalDrumLedger(var ALedger: TPhysicalDrumLedger;
  const ADefaultKit: TPercussionCharacter);
begin
  ALedger := Default(TPhysicalDrumLedger);
  ALedger.DefaultKit := ADefaultKit;
  ALedger.Rig := DefaultPhysicalDrumRig;
end;

procedure AppendPhysicalDrumHit(var ALedger: TPhysicalDrumLedger;
  const AHit: TPhysicalDrumHitInput);
var
  LCap: Integer;
begin
  if ALedger.Count >= Length(ALedger.Hits) then
  begin
    LCap := Max(128, Length(ALedger.Hits) * 2);
    SetLength(ALedger.Hits, LCap);
  end;
  ALedger.Hits[ALedger.Count] := AHit;
  Inc(ALedger.Count);
end;

function CopyPhysicalDrumLedger(const ASource: TPhysicalDrumLedger): TPhysicalDrumLedger;
begin
  Result := ASource;
  if ASource.Count > 0 then
    Result.Hits := Copy(ASource.Hits, 0, ASource.Count)
  else
    Result.Hits := nil;
end;

procedure RenderPhysicalDrumStems(const ALedger: TPhysicalDrumLedger;
  const ASampleRate: Integer; const ATotalFrames: Int64;
  const AQuality: TPhysicalQualityTier; const AAcoustic: TAcousticProfile;
  const ASeed: Cardinal; out AResult: TPhysicalDrumRenderResult;
  const ACheck: TPhysicalRenderCheck; const AProgress: TWorkProgressCallback;
  const AExpressionVersion: Integer);
type
  TFreePlate = (fpRide, fpCrash);
var
  LRig: TPhysicalDrumRig;
  LKit: TPercussionCharacter;
  LHits: TPhysicalDrumHitInputs;
  LEvents: TDrumStrikeEvents;
  LOversample, LSimRate, S, I, LEventCursor, LSub: Integer;
  LFrame: Int64;
  LIsAnalog: Boolean;
  LKickDrum, LSnareDrum: TPhysicalMembraneDrum;
  LToms: array[TPhysicalTom] of TPhysicalMembraneDrum;
  LTomEnd: array[TPhysicalTom] of Int64;
  LActiveToms: set of TPhysicalTom;
  LTom: TPhysicalTom;
  LTomOh: Double;
  LCymbal: TPhysicalBronzeCymbal;
  LPlates: array[TFreePlate] of TPhysicalBronzeCymbal;
  LPlateEnd: array[TFreePlate] of Int64;
  LActivePlates: set of TFreePlate;
  LPlate: TFreePlate;
  LPlateOh: Double;
  LAnalog: TWdfAnalogDrumKit;
  LRoom: TPhysicalDrumRoomBus;
  LKClose, LKOh, LSClose, LSOh, LHClose, LHOh: Double;
  LKAccC, LKAccO, LSAccC, LSAccO, LHAccC, LHAccO, LInvOs: Double;
  LOutL, LOutR: Double;
  LSumSq: array[0..2] of Double;
  LPeak: array[0..2] of Double;
  LKitVotes: array[TPercussionCharacter] of Integer;
  LKItIter: TPercussionCharacter;
  LBestVotes: Integer;
begin
  AResult := Default(TPhysicalDrumRenderResult);
  if (ALedger.Count <= 0) or (ATotalFrames <= 0) or (ASampleRate <= 0) then Exit;

  { Determine dominant kit from ledger hits unless explicitly overridden }
  LKit := ALedger.DefaultKit;
  if ALedger.HasCustomRig and (ALedger.Rig.KitOverride >= 0) then
    LKit := TPercussionCharacter(ALedger.Rig.KitOverride)
  else
  begin
    for LKItIter := Low(TPercussionCharacter) to High(TPercussionCharacter) do
      LKitVotes[LKItIter] := 0;
    for I := 0 to ALedger.Count - 1 do
      Inc(LKitVotes[ALedger.Hits[I].Kit]);
    LBestVotes := 0;
    for LKItIter := Low(TPercussionCharacter) to High(TPercussionCharacter) do
      if LKitVotes[LKItIter] > LBestVotes then
      begin
        LBestVotes := LKitVotes[LKItIter];
        LKit := LKItIter;
      end;
  end;

  if ALedger.HasCustomRig then
  begin
    LRig := ALedger.Rig;
    if (LRig.PresetId = 'auto') or (LRig.PresetId = '') then
      LRig := DerivePhysicalDrumRigFromAcoustic(AAcoustic, LKit);
  end
  else
    LRig := DerivePhysicalDrumRigFromAcoustic(AAcoustic, LKit);
  SanitizePhysicalDrumRig(LRig);

  LIsAnalog := (LKit = pcAnalog808);
  case AQuality of
    pqtDraft:    LOversample := 1;
    pqtLuthiery: LOversample := 4;
  else           LOversample := 2;
  end;
  LSimRate := ASampleRate * LOversample;
  LInvOs := 1.0 / ToFloat64(LOversample);

  { 1) Offline biomechanical drummer kinematics pass }
  LHits := Copy(ALedger.Hits, 0, ALedger.Count);
  LEvents := PlanBiomechanicalPercussion(LHits, LRig, ASampleRate, ATotalFrames, ASeed,
    ALedger.EarliestFrame, AExpressionVersion);

  for S := 0 to 2 do
  begin
    SetLength(AResult.Stems[S], SizeInt(ATotalFrames) * 2);
    LSumSq[S] := 0.0;
    LPeak[S] := 0.0;
  end;

  LKickDrum := nil;
  LSnareDrum := nil;
  LActiveToms := [];
  for LTom := Low(TPhysicalTom) to High(TPhysicalTom) do
    LToms[LTom] := nil;
  LCymbal := nil;
  LActivePlates := [];
  for LPlate := Low(TFreePlate) to High(TFreePlate) do
    LPlates[LPlate] := nil;
  LAnalog := nil;
  LRoom := TPhysicalDrumRoomBus.Create(ASampleRate, LRig, LIsAnalog);
  try
    if LIsAnalog then
      LAnalog := TWdfAnalogDrumKit.Create(LSimRate, LRig, ASeed xor $808, AExpressionVersion)
    else
    begin
      LKickDrum := TPhysicalMembraneDrum.Create(pkKick, LSimRate, AQuality, LRig, LKit, ASeed xor $101);
      LSnareDrum := TPhysicalMembraneDrum.Create(pkSnare, LSimRate, AQuality, LRig, LKit, ASeed xor $202);
      LCymbal := TPhysicalBronzeCymbal.Create(LSimRate, AQuality, LRig, LKit, ASeed xor $303);
    end;

    LEventCursor := 0;
    { Keep the 64-bit strike clock on targets with 32-bit for-loop counters. }
    LFrame := 0;
    while LFrame < ATotalFrames do
    begin
      if ((LFrame and 4095) = 0) then
      begin
        if Assigned(ACheck) then ACheck;
        ReportWork(AProgress, 'physical_drums_render', wuFrames, LFrame, ATotalFrames);
      end;

      while (LEventCursor <= High(LEvents)) and (LEvents[LEventCursor].Frame <= LFrame) do
      begin
        if LIsAnalog then
          LAnalog.TriggerStrike(LEvents[LEventCursor])
        else
        begin
          case LEvents[LEventCursor].Piece of
            pkKick:
              LKickDrum.TriggerStrike(LEvents[LEventCursor], LRig);
            pkSnare:
              LSnareDrum.TriggerStrike(LEvents[LEventCursor], LRig);
            pkTom:
            begin
              LTom := PhysicalTomForNote(LEvents[LEventCursor].MidiNote);
              if LToms[LTom] = nil then
                LToms[LTom] := TPhysicalMembraneDrum.Create(pkTom, LSimRate, AQuality,
                  LRig, LKit, ASeed xor Cardinal($404 + Ord(LTom)), LTom);
              LToms[LTom].TriggerStrike(LEvents[LEventCursor], LRig);
              Include(LActiveToms, LTom);
              { Even the slowest shell mode decays by exp(-19) in two seconds. }
              LTomEnd[LTom] := LFrame + Int64(ASampleRate) * 2;
            end;
            pkRide:
            begin
              { Neither the hi-hat pedal nor a strike on a different plate
                clamps a free cymbal. Allocate only the plates in the score. }
              if LEvents[LEventCursor].MidiNote = PhysicalCrashNote then
                LPlate := fpCrash
              else
                LPlate := fpRide;
              if LPlates[LPlate] = nil then
                LPlates[LPlate] := TPhysicalBronzeCymbal.Create(LSimRate, AQuality,
                  LRig, LKit, ASeed xor Cardinal($505 + Ord(LPlate)));
              LPlates[LPlate].TriggerStrike(LEvents[LEventCursor], LRig);
              Include(LActivePlates, LPlate);
              LPlateEnd[LPlate] := LFrame + Int64(Max(24000, LSimRate)) * 6 div LOversample;
            end;
          else
            LCymbal.TriggerStrike(LEvents[LEventCursor], LRig);
          end;
        end;
        Inc(LEventCursor);
      end;

      LKAccC := 0.0; LKAccO := 0.0;
      LSAccC := 0.0; LSAccO := 0.0;
      LHAccC := 0.0; LHAccO := 0.0;

      for LSub := 0 to LOversample - 1 do
      begin
        if LIsAnalog then
        begin
          LAnalog.StepSamples(LKClose, LSClose, LHClose);
          LKAccC := LKAccC + LKClose; LKAccO := LKAccO + LKClose;
          LSAccC := LSAccC + LSClose; LSAccO := LSAccO + LSClose;
          LHAccC := LHAccC + LHClose; LHAccO := LHAccO + LHClose;
        end
        else
        begin
          LKClose := LKickDrum.StepSample(LKOh);
          if LRig.SnareBleed01 > 0.005 then
            LSnareDrum.InjectSympatheticAir(LKClose, LRig.SnareBleed01);
          LSClose := LSnareDrum.StepSample(LSOh);
          { Independent heads can overlap. Share only the Part 4 microphones. }
          if LActiveToms <> [] then
            for LTom := Low(TPhysicalTom) to High(TPhysicalTom) do
              if LTom in LActiveToms then
              begin
                if LFrame >= LTomEnd[LTom] then
                begin
                  LToms[LTom].Reset;
                  Exclude(LActiveToms, LTom);
                  Continue;
                end;
                LSClose := LSClose + LToms[LTom].StepSample(LTomOh);
                LSOh := LSOh + LTomOh;
              end;
          LHClose := LCymbal.StepSample(LHOh);
          if LActivePlates <> [] then
            for LPlate := Low(TFreePlate) to High(TFreePlate) do
              if LPlate in LActivePlates then
              begin
                if LFrame >= LPlateEnd[LPlate] then
                begin
                  LPlates[LPlate].Reset;
                  Exclude(LActivePlates, LPlate);
                  Continue;
                end;
                LHClose := LHClose + LPlates[LPlate].StepSample(LPlateOh);
                LHOh := LHOh + LPlateOh;
              end;
          LKAccC := LKAccC + LKClose; LKAccO := LKAccO + LKOh;
          LSAccC := LSAccC + LSClose; LSAccO := LSAccO + LSOh;
          LHAccC := LHAccC + LHClose; LHAccO := LHAccO + LHOh;
        end;
      end;

      LKAccC := LKAccC * LInvOs; LKAccO := LKAccO * LInvOs;
      LSAccC := LSAccC * LInvOs; LSAccO := LSAccO * LInvOs;
      LHAccC := LHAccC * LInvOs; LHAccO := LHAccO * LInvOs;

      { Stem 0: Kick }
      LRoom.ProcessPiece(0, LKAccC, LKAccO, LOutL, LOutR);
      AResult.Stems[0][SizeInt(LFrame) * 2]     := ToFloat32(LOutL);
      AResult.Stems[0][SizeInt(LFrame) * 2 + 1] := ToFloat32(LOutR);
      LSumSq[0] := LSumSq[0] + 0.5 * (LOutL * LOutL + LOutR * LOutR);
      if Abs(LOutL) > LPeak[0] then LPeak[0] := Abs(LOutL);
      if Abs(LOutR) > LPeak[0] then LPeak[0] := Abs(LOutR);

      { Stem 1: Snare }
      LRoom.ProcessPiece(1, LSAccC, LSAccO, LOutL, LOutR);
      AResult.Stems[1][SizeInt(LFrame) * 2]     := ToFloat32(LOutL);
      AResult.Stems[1][SizeInt(LFrame) * 2 + 1] := ToFloat32(LOutR);
      LSumSq[1] := LSumSq[1] + 0.5 * (LOutL * LOutL + LOutR * LOutR);
      if Abs(LOutL) > LPeak[1] then LPeak[1] := Abs(LOutL);
      if Abs(LOutR) > LPeak[1] then LPeak[1] := Abs(LOutR);

      { Stem 2: Hat + Cymbal + Modal Aux }
      LRoom.ProcessPiece(2, LHAccC, LHAccO, LOutL, LOutR);
      AResult.Stems[2][SizeInt(LFrame) * 2]     := ToFloat32(LOutL);
      AResult.Stems[2][SizeInt(LFrame) * 2 + 1] := ToFloat32(LOutR);
      LSumSq[2] := LSumSq[2] + 0.5 * (LOutL * LOutL + LOutR * LOutR);
      if Abs(LOutL) > LPeak[2] then LPeak[2] := Abs(LOutL);
      if Abs(LOutR) > LPeak[2] then LPeak[2] := Abs(LOutR);
      Inc(LFrame);
    end;

    AResult.Active := True;
    AResult.EngineMode := PhysicalDrumEngineModeForKit(LKit);
    AResult.KitCharacter := LKit;
    AResult.HitCount := Length(LEvents);
    AResult.SimRateHz := LSimRate;
    AResult.HumanFeelPct := Round(LRig.Performer.HumanFeel01 * 100.0);
    for S := 0 to 2 do
    begin
      AResult.PeakLevels[S] := LPeak[S];
      AResult.RmsLevels[S] := Sqrt(LSumSq[S] / Max(1.0, ToFloat64(ATotalFrames)));
    end;
    AResult.Summary := Format('%s (%s, %d hits, feel %d%%)',
      [PercussionCharacterKey(LKit), AResult.EngineMode, AResult.HitCount, AResult.HumanFeelPct]);
  finally
    LRoom.Free;
    LAnalog.Free;
    LCymbal.Free;
    for LPlate := Low(TFreePlate) to High(TFreePlate) do
      LPlates[LPlate].Free;
    for LTom := Low(TPhysicalTom) to High(TPhysicalTom) do
      LToms[LTom].Free;
    LSnareDrum.Free;
    LKickDrum.Free;
  end;
end;

procedure MixPhysicalDrumStems(var AResult: TPhysicalDrumRenderResult;
  const AMix: TStemMixRecipe; const ASampleRate: Integer;
  const ACheck: TPhysicalRenderCheck; const AProgress: TWorkProgressCallback);
const
  CParts = 3;
var
  LRecipe: TStemMixRecipe;
  LGraph: TBusGraph;
  LInputs: TBusFrames;
  LOut: TStereoFrame;
  LPeak, LPower: array[0..CParts - 1] of Double;
  I, LFrames, S: Integer;
  LLeft, LRight: Double;
begin
  if not AResult.Active then Exit;
  if Length(AMix.Parts) <> 2 * CParts then
    raise EAudio.Create('Physical kit needs a six-part mix');
  LFrames := Length(AResult.Stems[0]) div 2;
  for S := 0 to CParts - 1 do
  begin
    if (LFrames <= 0) or (Length(AResult.Stems[S]) <> 2 * LFrames) then
      raise EAudio.Create('Physical kit channels need the same stereo clock');
    LPeak[S] := 0;
    LPower[S] := 0;
  end;

  { The first pass fed silence into these channels. Reuse the same bus
    topology for the deferred inputs, taking the three post-fader taps.
    Studio already has a master. Never apply its effects to a kit alone. }
  LRecipe := AMix;
  LRecipe.Parts := Copy(AMix.Parts, CParts, CParts);
  LRecipe.MasterEffects := nil;
  LGraph := CreateStemMixGraph(LRecipe, ASampleRate);
  try
    SetLength(LInputs, LGraph.BusCount);
    for I := 0 to LFrames - 1 do
    begin
      if (I and 4095) = 0 then
      begin
        if Assigned(ACheck) then ACheck;
        ReportWork(AProgress, 'physical_drums_mix', wuFrames, I, LFrames);
      end;
      for S := 0 to CParts - 1 do
      begin
        LInputs[S].Left := AResult.Stems[S][I * 2];
        LInputs[S].Right := AResult.Stems[S][I * 2 + 1];
      end;
      LGraph.Process(LInputs, LLeft, LRight);
      for S := 0 to CParts - 1 do
      begin
        LOut := LGraph.LastOutput(CParts + S);
        AResult.Stems[S][I * 2] := ToFloat32(LOut.Left);
        AResult.Stems[S][I * 2 + 1] := ToFloat32(LOut.Right);
        LPeak[S] := Max(LPeak[S], Max(Abs(LOut.Left), Abs(LOut.Right)));
        LPower[S] := LPower[S] + Sqr(LOut.Left) + Sqr(LOut.Right);
      end;
    end;
    for S := 0 to CParts - 1 do
    begin
      AResult.PeakLevels[S] := LPeak[S];
      AResult.RmsLevels[S] := Sqrt(LPower[S] / (2.0 * LFrames));
    end;
    ReportWork(AProgress, 'physical_drums_mix', wuFrames, LFrames, LFrames);
  finally
    LGraph.Free;
  end;
end;

end.
