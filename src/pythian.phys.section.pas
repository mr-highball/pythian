(*
Copyright (c) 2026 mr-highball
SPDX-License-Identifier: LicenseRef-Pythian-NC-1.0
Pythian - noncommercial research and use with attribution.
Commercial use requires written permission. See LICENSE and NOTICE.md.
*)
unit pythian.phys.section;

{$mode delphi}
{$H+}

interface

uses
  pythian.audio,
  pythian.phys.types,
  pythian.phys.rig,
  pythian.phys.performer.fretted;

type
  { True Multi-Player Physical String Ensemble Section (ZERO Chorus Hacks!).
    Instantiates P distinct TPhysicalStringRig instruments — each with slightly
    varied wood orthotropy, body dimensions, string damping, human timing stagger,
    individual intonation/vibrato micro-variation, and 3D stage stereo panning —
    delivering authentic orchestral string ensemble richness! }
  TStringSectionEnsemble = class
  private
    FProfile: TPhysicalRigProfile;
    FOutputRate: Integer;
    FPlayerCount: Integer;
    FDoubleTrack: Boolean;
    FPlayers: array of TPhysicalStringRig;
    FPanL, FPanR: array of Double;
    FSeed: Cardinal;
    FExpressionVersion: Integer;
    procedure ScheduleGuitars(const ANotes: TMusicalNoteRequests);
  public
    constructor Create(const AProfile: TPhysicalRigProfile;
      const AOutputRate: Integer; const ASeed: Cardinal = 1;
      const AExpressionVersion: Integer = 1);
    destructor Destroy; override;
    procedure Reset;
    procedure ClearScheduledGestures;
    procedure PlanAndScheduleNotes(const ANotes: TMusicalNoteRequests);
    procedure ReadFrame(out ALeft, ARight: Double);
    procedure RenderFrames(const AFrameCount: Integer; out ASamples: TAudioSamples);
    property PlayerCount: Integer read FPlayerCount;
  end;

implementation

uses
  Math;

function SecRand(var AState: Cardinal): Double; inline;
begin
  if AState = 0 then AState := $85EBCA6B;
  AState := AState xor (AState shl 13);
  AState := AState xor (AState shr 17);
  AState := AState xor (AState shl 5);
  Result := (AState / 4294967295.0) * 2.0 - 1.0;
end;

constructor TStringSectionEnsemble.Create(const AProfile: TPhysicalRigProfile;
  const AOutputRate: Integer; const ASeed: Cardinal;
  const AExpressionVersion: Integer);
var
  I, J: Integer;
  LSubProf: TPhysicalRigProfile;
  LRng: Cardinal;
  LPan, LScale, LOffset, LLevel, LWidth: Double;
begin
  inherited Create;
  FProfile := AProfile;
  FOutputRate := Max(24000, AOutputRate);
  FSeed := ASeed xor $6A09E667;
  FExpressionVersion := AExpressionVersion;
  LRng := FSeed;

  { Cap ensemble player count thoughtfully per quality tier }
  case FProfile.Quality of
    pqtDraft:    FPlayerCount := Max(1, Min(2, FProfile.SectionPlayerCount));
    pqtStudio:   FPlayerCount := Max(1, Min(4, FProfile.SectionPlayerCount));
    pqtLuthiery: FPlayerCount := Max(1, Min(6, FProfile.SectionPlayerCount));
  else
    FPlayerCount := Max(1, Min(4, FProfile.SectionPlayerCount));
  end;

  FDoubleTrack := (FPlayerCount = 2) and (FProfile.DoubleTrack > 0) and
    IsPhysicalElectricGuitar(FProfile.Kind);
  SetLength(FPlayers, FPlayerCount);
  SetLength(FPanL, FPlayerCount);
  SetLength(FPanR, FPlayerCount);

  LScale := 1.0 / Sqrt(ToFloat64(FPlayerCount));
  for I := 0 to FPlayerCount - 1 do
  begin
    LSubProf := FProfile;
    LSubProf.Strings := Copy(FProfile.Strings);
    LSubProf.SectionPlayerCount := 1;

    if (FPlayerCount > 1) and ((not FDoubleTrack) or (I > 0)) then
    begin
      { Distinct instrument luthiery per section player: +/- 3% wood & plate variation! }
      LSubProf.Body.LengthM := FProfile.Body.LengthM * (1.0 + 0.03 * SecRand(LRng));
      LSubProf.Body.WidthM := FProfile.Body.WidthM * (1.0 + 0.03 * SecRand(LRng));
      LSubProf.Body.ELongPa := FProfile.Body.ELongPa * (1.0 + 0.06 * SecRand(LRng));
      LSubProf.Body.BracingAsymmetry := Max(0.05, FProfile.Body.BracingAsymmetry + 0.06 * SecRand(LRng));
      for J := 0 to High(LSubProf.Strings) do
      begin
        { The solver takes its initial pitch from tension. Apply just
          this player's offset so an existing course tuning stays intact. }
        LOffset := 3.2 * SecRand(LRng);
        LSubProf.Strings[J].DetuneCents := FProfile.Strings[J].DetuneCents + LOffset;
        LSubProf.Strings[J].TensionN := FProfile.Strings[J].TensionN * Power(2.0, LOffset / 600.0);
        LSubProf.Strings[J].Sigma0 := FProfile.Strings[J].Sigma0 * (1.0 + 0.08 * SecRand(LRng));
      end;
      LPan := ((ToFloat64(I) / ToFloat64(FPlayerCount - 1)) * 2.0 - 1.0) * FProfile.SectionSpread;
    end
    else
      LPan := 0.0;

    FPanL[I] := Cos((LPan + 1.0) * Pi * 0.25) * LScale;
    FPanR[I] := Sin((LPan + 1.0) * Pi * 0.25) * LScale;
    if FDoubleTrack and (I = 1) then
      FPlayers[I] := TPhysicalStringRig.Create(LSubProf, FOutputRate, FSeed xor $79B9A79D, FExpressionVersion)
    else
      FPlayers[I] := TPhysicalStringRig.Create(LSubProf, FOutputRate, FSeed + Cardinal(I * 104729), FExpressionVersion);
  end;

  if FDoubleTrack then
  begin
    { Keep the original rig centred at zero and balance the expected
      power of the two channels as the second player comes up. }
    LLevel := Min(1.0, FProfile.DoubleTrack);
    LWidth := Max(0.0, Min(1.0, FProfile.SectionSpread));
    LScale := 1.0 / Sqrt(1.0 + Sqr(LLevel));
    FPanL[0] := LScale * Sqrt(1.0 + Sqr(LLevel) * LWidth);
    FPanR[0] := LScale * Sqrt(1.0 - Sqr(LLevel) * LWidth);
    FPanL[1] := LScale * LLevel * Sqrt(1.0 - LWidth);
    FPanR[1] := LScale * LLevel * Sqrt(1.0 + LWidth);
  end;
end;

destructor TStringSectionEnsemble.Destroy;
var
  I: Integer;
begin
  for I := 0 to High(FPlayers) do
    FPlayers[I].Free;
  inherited Destroy;
end;

procedure TStringSectionEnsemble.Reset;
var
  I: Integer;
begin
  for I := 0 to High(FPlayers) do
    FPlayers[I].Reset;
end;

procedure TStringSectionEnsemble.ClearScheduledGestures;
var
  I: Integer;
begin
  for I := 0 to High(FPlayers) do
    FPlayers[I].ClearScheduledGestures;
end;

procedure TStringSectionEnsemble.ScheduleGuitars(const ANotes: TMusicalNoteRequests);
var
  LEvents: TStringGestureEvents;
  LRng: Cardinal;
  I: Integer;
  LDelay, LEnd: Int64;
begin
  { Plan once so changes of hand, bends, slides and strums agree.
    ScheduleGestures copies the events before the second hand varies them. }
  LEvents := FPlayers[0].PlanFrettedGestures(ANotes);
  FPlayers[0].ScheduleGestures(LEvents);
  LRng := FSeed xor $BB67AE85;
  LEnd := 0;
  LDelay := 0;
  for I := 0 to High(LEvents) do
    with LEvents[I] do
    begin
      { One entrance per connected phrase. Varying adjacent notes
        separately would open gaps in a slide or reverse a strum. }
      if (I = 0) or (StartFrame - LEnd > FOutputRate div 50) then
        LDelay := Round(FOutputRate * (0.009 + 0.005 * SecRand(LRng)));
      LEnd := Max(LEnd, EndFrame);
      Inc(StartFrame, LDelay);
      Inc(EndFrame, LDelay);
      if Articulation in [saPickDown, saPickUp, saPalmMute] then
      begin
        Velocity01 := Min(1.0, Velocity01 * (1.0 + 0.08 * SecRand(LRng)));
        ExcitePosRatio := Max(0.06, ExcitePosRatio * (0.82 + 0.10 * SecRand(LRng)));
        PickAngleRad := PickAngleRad + 0.08 * SecRand(LRng);
      end;
    end;
  FPlayers[1].ScheduleGestures(LEvents);
end;

procedure TStringSectionEnsemble.PlanAndScheduleNotes(const ANotes: TMusicalNoteRequests);
var
  I, J: Integer;
  LPlayerNotes: TMusicalNoteRequests;
  LRng: Cardinal;
  LJitterFrames: Int64;
begin
  if Length(ANotes) = 0 then Exit;
  if FPlayerCount = 1 then
  begin
    FPlayers[0].PlanAndScheduleNotes(ANotes);
    Exit;
  end;

  if FDoubleTrack then
  begin
    ScheduleGuitars(ANotes);
    Exit;
  end;

  LRng := FSeed xor $BB67AE85;
  SetLength(LPlayerNotes, Length(ANotes));
  for I := 0 to FPlayerCount - 1 do
  begin
    for J := 0 to High(ANotes) do
    begin
      LPlayerNotes[J] := ANotes[J];
      { Natural human ensemble onset micro-spread (+/- 14 ms) }
      if I > 0 then
      begin
        LJitterFrames := Round(ToFloat64(FOutputRate) * 0.014 * Abs(SecRand(LRng)));
        LPlayerNotes[J].StartFrame := ANotes[J].StartFrame + LJitterFrames;
        LPlayerNotes[J].EndFrame := Max(LPlayerNotes[J].StartFrame + FOutputRate div 30,
          ANotes[J].EndFrame + Round(ToFloat64(FOutputRate) * 0.010 * SecRand(LRng)));
        LPlayerNotes[J].Velocity01 := Max(0.10, Min(1.0, ANotes[J].Velocity01 * (1.0 + 0.08 * SecRand(LRng))));
      end;
    end;
    FPlayers[I].PlanAndScheduleNotes(LPlayerNotes);
  end;
end;

procedure TStringSectionEnsemble.ReadFrame(out ALeft, ARight: Double);
var
  I: Integer;
  LL, LR, LMono: Double;
begin
  if FPlayerCount = 1 then
  begin
    FPlayers[0].ReadFrame(ALeft, ARight);
    Exit;
  end;
  if FDoubleTrack then
  begin
    FPlayers[0].ReadFrame(ALeft, ARight);
    FPlayers[1].ReadFrame(LL, LR);
    ALeft := ALeft * FPanL[0] + LL * FPanL[1];
    ARight := ARight * FPanR[0] + LR * FPanR[1];
    Exit;
  end;
  ALeft := 0.0;
  ARight := 0.0;
  for I := 0 to FPlayerCount - 1 do
  begin
    FPlayers[I].ReadFrame(LL, LR);
    LMono := 0.5 * (LL + LR);
    ALeft := ALeft + LMono * FPanL[I] + 0.25 * (LL - LR) * FPanL[I];
    ARight := ARight + LMono * FPanR[I] - 0.25 * (LL - LR) * FPanR[I];
  end;
end;

procedure TStringSectionEnsemble.RenderFrames(const AFrameCount: Integer;
  out ASamples: TAudioSamples);
var
  I: Integer;
  LL, LR: Double;
begin
  SetLength(ASamples, Max(0, AFrameCount) * 2);
  for I := 0 to AFrameCount - 1 do
  begin
    ReadFrame(LL, LR);
    ASamples[I * 2] := LL;
    ASamples[I * 2 + 1] := LR;
  end;
end;

end.
