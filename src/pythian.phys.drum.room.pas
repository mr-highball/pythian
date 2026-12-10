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
unit pythian.phys.drum.room;

{$mode delphi}
{$H+}

interface

uses
  pythian.phys.drum.types;

type
  { Zero-allocation 3D stereo drum kit mic placement & early-reflection
    overhead/room processor:
      - Keeps Kick sub dead-center while placing Snare slightly off-center and
        Hi-Hats/Cymbals cleanly across the stereo overhead field via physical
        inter-mic arrival delays (0.2..1.4 ms)
      - 6-tap early room reflection diffuser scaled by RoomSize01 & OverheadMix01
      - Preserves clean stem separation (each stem gets its own stereo overhead
        image so Kick + Snare + Hat sum into a cohesive 3D kit AND solo cleanly!) }
  TPhysicalDrumRoomBus = class
  private
    FRate: Integer;
    FOverheadMix01: Double;
    FRoomSize01: Double;
    FBusGlue01: Double;
    FBufSize: Integer;
    FBufMask: Integer;
    FWriteIdx: Integer;
    { Separate circular buffers per drum stem (0=Kick, 1=Snare, 2=Hat) so stems stay isolated }
    FBuf: array[0..2] of array of Double;
    FLpL, FLpR: array[0..2] of Double;
    FTapDelaysL: array[0..5] of Integer;
    FTapDelaysR: array[0..5] of Integer;
    FTapGains: array[0..5] of Double;
    FClosePanL, FClosePanR: array[0..2] of Double;
    FOhDelayL, FOhDelayR: array[0..2] of Integer;
    function ReadTap(const AStem, ADelaySamples: Integer): Double; inline;
  public
    constructor Create(const ASampleRate: Integer; const ARig: TPhysicalDrumRig;
      const AIsAnalog: Boolean);
    procedure Reset;
    procedure ProcessPiece(const AStemIdx: Integer; const ACloseSample, AOverheadSample: Double;
      out AOutL, AOutR: Double); inline;
  end;

implementation

uses
  Math;

function FastSat(const X: Double): Double; inline;
var
  E: Double;
begin
  if X >= 6.0 then Exit(1.0);
  if X <= -6.0 then Exit(-1.0);
  E := Exp(2.0 * X);
  Result := (E - 1.0) / (E + 1.0);
end;

function TPhysicalDrumRoomBus.ReadTap(const AStem, ADelaySamples: Integer): Double;
var
  LIdx: Integer;
begin
  LIdx := (FWriteIdx - ADelaySamples) and FBufMask;
  Result := FBuf[AStem][LIdx];
end;

constructor TPhysicalDrumRoomBus.Create(const ASampleRate: Integer;
  const ARig: TPhysicalDrumRig; const AIsAnalog: Boolean);
const
  CRoomMsL: array[0..5] of Double = (6.8, 12.3, 19.7, 27.4, 36.1, 47.8);
  CRoomMsR: array[0..5] of Double = (8.1, 14.6, 21.9, 30.2, 39.8, 51.5);
  CRoomG:   array[0..5] of Double = (0.36, 0.28, -0.22, 0.17, -0.13, 0.09);
var
  I: Integer;
  LScale, LMs: Double;
begin
  inherited Create;
  FRate := Max(24000, ASampleRate);
  FOverheadMix01 := ARig.OverheadMix01;
  FRoomSize01 := ARig.RoomSize01;
  FBusGlue01 := ARig.BusGlue01;

  { Power-of-two ring buffer >= 120 ms for fast bitmask indexing }
  FBufSize := 1;
  while FBufSize < Round(Double(FRate) * 0.14) do
    FBufSize := FBufSize shl 1;
  FBufMask := FBufSize - 1;
  for I := 0 to 2 do
    SetLength(FBuf[I], FBufSize);

  LScale := 0.55 + 0.95 * FRoomSize01;
  for I := 0 to 5 do
  begin
    LMs := CRoomMsL[I] * LScale;
    FTapDelaysL[I] := Max(4, Min(FBufMask - 2, Round(LMs * 0.001 * Double(FRate))));
    LMs := CRoomMsR[I] * LScale;
    FTapDelaysR[I] := Max(4, Min(FBufMask - 2, Round(LMs * 0.001 * Double(FRate))));
    FTapGains[I] := CRoomG[I] * (0.45 + 0.65 * FRoomSize01);
  end;

  { Physical kit stereo positions:
    Stem 0 (Kick):  dead center (0.00) -> tight solid mono low-end
    Stem 1 (Snare): slight center-left (-0.06) + wide stereo overheads
    Stem 2 (Hat):   clean drummer-perspective right (+0.26) + lively overhead width }
  FClosePanL[0] := 0.7071; FClosePanR[0] := 0.7071;
  FClosePanL[1] := 0.7400; FClosePanR[1] := 0.6720;
  FClosePanL[2] := 0.5600; FClosePanR[2] := 0.8280;

  if AIsAnalog then
  begin
    FClosePanL[1] := 0.7200; FClosePanR[1] := 0.6940;
    FClosePanL[2] := 0.6200; FClosePanR[2] := 0.7850;
  end;

  { Physical inter-mic arrival delays to Left/Right stereo overheads (ms) }
  FOhDelayL[0] := Max(1, Round(0.0028 * Double(FRate))); FOhDelayR[0] := Max(1, Round(0.0029 * Double(FRate)));
  FOhDelayL[1] := Max(1, Round(0.0021 * Double(FRate))); FOhDelayR[1] := Max(1, Round(0.0029 * Double(FRate)));
  FOhDelayL[2] := Max(1, Round(0.0031 * Double(FRate))); FOhDelayR[2] := Max(1, Round(0.0016 * Double(FRate)));

  Reset;
end;

procedure TPhysicalDrumRoomBus.Reset;
var
  S, I: Integer;
begin
  FWriteIdx := 0;
  for S := 0 to 2 do
  begin
    FLpL[S] := 0.0;
    FLpR[S] := 0.0;
    for I := 0 to FBufSize - 1 do
      FBuf[S][I] := 0.0;
  end;
end;

procedure TPhysicalDrumRoomBus.ProcessPiece(const AStemIdx: Integer;
  const ACloseSample, AOverheadSample: Double; out AOutL, AOutR: Double);
var
  I: Integer;
  LOhL, LOhR, LRoomL, LRoomR, LOhAmt, LRoomAmt, LGlue: Double;
begin
  FBuf[AStemIdx][FWriteIdx] := AOverheadSample;

  LOhAmt := FOverheadMix01;
  if AStemIdx = 0 then
    { Keep Kick sub super tight & centered (< 4% side width) }
    LOhAmt := LOhAmt * 0.16;

  LOhL := ReadTap(AStemIdx, FOhDelayL[AStemIdx]);
  LOhR := ReadTap(AStemIdx, FOhDelayR[AStemIdx]);

  LRoomL := 0.0;
  LRoomR := 0.0;
  LRoomAmt := LOhAmt * (0.35 + 0.55 * FRoomSize01);
  if LRoomAmt > 0.005 then
  begin
    for I := 0 to 5 do
    begin
      LRoomL := LRoomL + ReadTap(AStemIdx, FTapDelaysL[I]) * FTapGains[I];
      LRoomR := LRoomR + ReadTap(AStemIdx, FTapDelaysR[I]) * FTapGains[I];
    end;
    { Warm room air absorption LPF (~4.2 kHz) so room bloom never sounds metallic }
    FLpL[AStemIdx] := 0.58 * FLpL[AStemIdx] + 0.42 * LRoomL;
    FLpR[AStemIdx] := 0.58 * FLpR[AStemIdx] + 0.42 * LRoomR;
    LRoomL := FLpL[AStemIdx];
    LRoomR := FLpR[AStemIdx];
  end;

  AOutL := ACloseSample * FClosePanL[AStemIdx] + (LOhL * 0.55 + LRoomL * LRoomAmt) * LOhAmt;
  AOutR := ACloseSample * FClosePanR[AStemIdx] + (LOhR * 0.55 + LRoomR * LRoomAmt) * LOhAmt;

  if FBusGlue01 > 0.01 then
  begin
    LGlue := 1.0 + 0.42 * FBusGlue01;
    AOutL := (1.0 - 0.35 * FBusGlue01) * AOutL + (0.35 * FBusGlue01) * FastSat(AOutL * LGlue);
    AOutR := (1.0 - 0.35 * FBusGlue01) * AOutR + (0.35 * FBusGlue01) * FastSat(AOutR * LGlue);
  end;

  { Advance shared write cursor once per frame on final stem (2 = Hat) }
  if AStemIdx = 2 then
    FWriteIdx := (FWriteIdx + 1) and FBufMask;
end;

end.
