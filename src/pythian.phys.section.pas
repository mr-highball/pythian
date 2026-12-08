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
    FPlayers: array of TPhysicalStringRig;
    FPanL, FPanR: array of Double;
    FSeed: Cardinal;
  public
    constructor Create(const AProfile: TPhysicalRigProfile;
      const AOutputRate: Integer; const ASeed: Cardinal = 1);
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
  const AOutputRate: Integer; const ASeed: Cardinal);
var
  I, J: Integer;
  LSubProf: TPhysicalRigProfile;
  LRng: Cardinal;
  LPan, LScale: Double;
begin
  inherited Create;
  FProfile := AProfile;
  FOutputRate := Max(24000, AOutputRate);
  FSeed := ASeed xor $6A09E667;
  LRng := FSeed;

  { Cap ensemble player count thoughtfully per quality tier }
  case FProfile.Quality of
    pqtDraft:    FPlayerCount := Max(1, Min(2, FProfile.SectionPlayerCount));
    pqtStudio:   FPlayerCount := Max(1, Min(4, FProfile.SectionPlayerCount));
    pqtLuthiery: FPlayerCount := Max(1, Min(6, FProfile.SectionPlayerCount));
  else
    FPlayerCount := Max(1, Min(4, FProfile.SectionPlayerCount));
  end;

  SetLength(FPlayers, FPlayerCount);
  SetLength(FPanL, FPlayerCount);
  SetLength(FPanR, FPlayerCount);

  LScale := 1.0 / Sqrt(Double(FPlayerCount));
  for I := 0 to FPlayerCount - 1 do
  begin
    LSubProf := FProfile;
    LSubProf.Strings := Copy(FProfile.Strings);
    LSubProf.SectionPlayerCount := 1;

    if FPlayerCount > 1 then
    begin
      { Distinct instrument luthiery per section player: +/- 3% wood & plate variation! }
      LSubProf.Body.LengthM := FProfile.Body.LengthM * (1.0 + 0.03 * SecRand(LRng));
      LSubProf.Body.WidthM := FProfile.Body.WidthM * (1.0 + 0.03 * SecRand(LRng));
      LSubProf.Body.ELongPa := FProfile.Body.ELongPa * (1.0 + 0.06 * SecRand(LRng));
      LSubProf.Body.BracingAsymmetry := Max(0.05, FProfile.Body.BracingAsymmetry + 0.06 * SecRand(LRng));
      for J := 0 to High(LSubProf.Strings) do
      begin
        LSubProf.Strings[J].DetuneCents := FProfile.Strings[J].DetuneCents + 3.2 * SecRand(LRng);
        LSubProf.Strings[J].Sigma0 := FProfile.Strings[J].Sigma0 * (1.0 + 0.08 * SecRand(LRng));
      end;
      LPan := ((Double(I) / Double(FPlayerCount - 1)) * 2.0 - 1.0) * FProfile.SectionSpread;
    end
    else
      LPan := 0.0;

    FPanL[I] := Cos((LPan + 1.0) * Pi * 0.25) * LScale;
    FPanR[I] := Sin((LPan + 1.0) * Pi * 0.25) * LScale;
    FPlayers[I] := TPhysicalStringRig.Create(LSubProf, FOutputRate, FSeed + Cardinal(I * 104729));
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
        LJitterFrames := Round(Double(FOutputRate) * 0.014 * Abs(SecRand(LRng)));
        LPlayerNotes[J].StartFrame := ANotes[J].StartFrame + LJitterFrames;
        LPlayerNotes[J].EndFrame := Max(LPlayerNotes[J].StartFrame + FOutputRate div 30,
          ANotes[J].EndFrame + Round(Double(FOutputRate) * 0.010 * SecRand(LRng)));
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
