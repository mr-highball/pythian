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
unit pythian.phys.drum.render;

{$mode delphi}
{$H+}

interface

uses
  pythian.audio,
  pythian.percussion,
  pythian.acoustic.profile,
  pythian.progress,
  pythian.phys.types,
  pythian.phys.render,
  pythian.phys.drum.types;

type
  { Full-track percussion strike ledger recorded during Stage 1 streaming }
  TPhysicalDrumLedger = record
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
    Stems: array[0..2] of TPhysFloatSamples; { 0=Kick(Part3), 1=Snare(Part4), 2=Hat+Aux(Part5) }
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
  const AProgress: TWorkProgressCallback = nil);

implementation

uses
  SysUtils, Math,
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
  const ACheck: TPhysicalRenderCheck; const AProgress: TWorkProgressCallback);
var
  LRig: TPhysicalDrumRig;
  LKit: TPercussionCharacter;
  LHits: TPhysicalDrumHitInputs;
  LEvents: TDrumStrikeEvents;
  LOversample, LSimRate, S, I, LEventCursor, LSub: Integer;
  LFrame: Int64;
  LIsAnalog: Boolean;
  LKickDrum, LSnareDrum: TPhysicalMembraneDrum;
  LCymbal: TPhysicalBronzeCymbal;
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
  LInvOs := 1.0 / Double(LOversample);

  { 1) Offline biomechanical drummer kinematics pass }
  LHits := Copy(ALedger.Hits, 0, ALedger.Count);
  LEvents := PlanBiomechanicalPercussion(LHits, LRig, ASampleRate, ATotalFrames, ASeed);

  for S := 0 to 2 do
  begin
    SetLength(AResult.Stems[S], SizeInt(ATotalFrames) * 2);
    LSumSq[S] := 0.0;
    LPeak[S] := 0.0;
  end;

  LKickDrum := nil;
  LSnareDrum := nil;
  LCymbal := nil;
  LAnalog := nil;
  LRoom := TPhysicalDrumRoomBus.Create(ASampleRate, LRig, LIsAnalog);
  try
    if LIsAnalog then
      LAnalog := TWdfAnalogDrumKit.Create(LSimRate, LRig, ASeed xor $808)
    else
    begin
      LKickDrum := TPhysicalMembraneDrum.Create(pkKick, LSimRate, AQuality, LRig, LKit, ASeed xor $101);
      LSnareDrum := TPhysicalMembraneDrum.Create(pkSnare, LSimRate, AQuality, LRig, LKit, ASeed xor $202);
      LCymbal := TPhysicalBronzeCymbal.Create(LSimRate, AQuality, LRig, LKit, ASeed xor $303);
    end;

    LEventCursor := 0;
    for LFrame := 0 to ATotalFrames - 1 do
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
            pkSnare, pkTom:
              LSnareDrum.TriggerStrike(LEvents[LEventCursor], LRig);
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
          LHClose := LCymbal.StepSample(LHOh);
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
      AResult.Stems[0][SizeInt(LFrame) * 2]     := Single(LOutL);
      AResult.Stems[0][SizeInt(LFrame) * 2 + 1] := Single(LOutR);
      LSumSq[0] := LSumSq[0] + 0.5 * (LOutL * LOutL + LOutR * LOutR);
      if Abs(LOutL) > LPeak[0] then LPeak[0] := Abs(LOutL);
      if Abs(LOutR) > LPeak[0] then LPeak[0] := Abs(LOutR);

      { Stem 1: Snare }
      LRoom.ProcessPiece(1, LSAccC, LSAccO, LOutL, LOutR);
      AResult.Stems[1][SizeInt(LFrame) * 2]     := Single(LOutL);
      AResult.Stems[1][SizeInt(LFrame) * 2 + 1] := Single(LOutR);
      LSumSq[1] := LSumSq[1] + 0.5 * (LOutL * LOutL + LOutR * LOutR);
      if Abs(LOutL) > LPeak[1] then LPeak[1] := Abs(LOutL);
      if Abs(LOutR) > LPeak[1] then LPeak[1] := Abs(LOutR);

      { Stem 2: Hat + Cymbal + Modal Aux }
      LRoom.ProcessPiece(2, LHAccC, LHAccO, LOutL, LOutR);
      AResult.Stems[2][SizeInt(LFrame) * 2]     := Single(LOutL);
      AResult.Stems[2][SizeInt(LFrame) * 2 + 1] := Single(LOutR);
      LSumSq[2] := LSumSq[2] + 0.5 * (LOutL * LOutL + LOutR * LOutR);
      if Abs(LOutL) > LPeak[2] then LPeak[2] := Abs(LOutL);
      if Abs(LOutR) > LPeak[2] then LPeak[2] := Abs(LOutR);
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
      AResult.RmsLevels[S] := Sqrt(LSumSq[S] / Max(1.0, Double(ATotalFrames)));
    end;
    AResult.Summary := Format('%s (%s, %d hits, feel %d%%)',
      [PercussionCharacterKey(LKit), AResult.EngineMode, AResult.HitCount, AResult.HumanFeelPct]);
  finally
    LRoom.Free;
    LAnalog.Free;
    LCymbal.Free;
    LSnareDrum.Free;
    LKickDrum.Free;
  end;
end;

end.
