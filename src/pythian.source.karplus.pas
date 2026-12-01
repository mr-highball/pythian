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
unit pythian.source.karplus;

{$mode delphi}
{$H+}

interface

uses
  pythian.source;

const
  KarplusSourceVersion = 1;
  MinimumKarplusDecay = 0.85;
  MaximumKarplusDecay = 0.9998;

type
  TKarplusSettings = record
    { Loop feedback decay factor (0.85..0.9998). Higher values sustain longer. }
    Decay: Double;
    { Low-pass string damping brightness (0..1). 1 = bright steel, 0.2 = warm nylon. }
    Brightness: Double;
    { Pluck position along the string (0.05..0.5). 0.5 = warm center, 0.1 = nasal bridge. }
    PluckPosition: Double;
    { Optional frequency-compensated sustain time in seconds (0 = legacy per-cycle Decay;
      0.1..12.0 = consistent sustain across bass and high lead registers). }
    SustainSeconds: Double;
    { Optional magnetic pickup / tube harmonic drive & held feedback sustain (0..1). }
    BodyDrive: Double;
    { Optional crisp plectrum / pick attack transient intensity (0..1). }
    PickAttack: Double;
  end;

  { Extended Karplus-Strong plucked string physical model. Deterministic seeded
    excitation with pluck-position comb filtering, fractional-delay interpolation
    for accurate tuning across registers, and NoteOff accelerated damping. }
  TKarplusSourceFactory = class(TAudioSourceFactory)
  strict private
    FSettings: TKarplusSettings;
  public
    constructor Create(const ASettings: TKarplusSettings);
    function CreateSource(const ASampleRate: Integer; const ASeed: Cardinal): TAudioSource; override;
    function FrameCost(const ASampleRate: Integer): Integer; override;
    function Channels: Integer; override;
    property Settings: TKarplusSettings read FSettings;
  end;

function DefaultKarplusSettings: TKarplusSettings;
procedure ValidateKarplusSettings(const ASettings: TKarplusSettings);

implementation

uses
  Math,
  pythian.audio;

type
  TKarplusSource = class(TAudioSource)
  private
    FSampleRate: Integer;
    FSeed: Cardinal;
    FSettings: TKarplusSettings;
    FBuffer: array of Double;
    FWritePos: Integer;
    FLastSample: Double;
    FPickPrev: Double;
    FPickLp: Double;
    FPickState: Cardinal;
    FPickupLp1: Double;
    FPickupLp2: Double;
    FBodyLp: Double;
    FFrameAge: Integer;
    FRmsEnv: Double;
    FInitialized: Boolean;
    FLastFrequency: Double;
    FReleased: Boolean;
    procedure ExciteString(const AFrequencyHz: Double);
  public
    constructor Create(const ASampleRate: Integer; const ASeed: Cardinal;
      const ASettings: TKarplusSettings);
    procedure Reset; override;
    procedure NoteOff; override;
    function ReadFrame(const AFrequencyHz: Double; out ALeft, ARight: Double): Boolean; override;
  end;

function DefaultKarplusSettings: TKarplusSettings;
begin
  Result := Default(TKarplusSettings);
  Result.Decay := 0.994;
  Result.Brightness := 0.65;
  Result.PluckPosition := 0.28;
  Result.SustainSeconds := 0.0;
  Result.BodyDrive := 0.0;
  Result.PickAttack := 0.0;
end;

procedure ValidateKarplusSettings(const ASettings: TKarplusSettings);
begin
  RequireFinite(ASettings.Decay, 'Karplus decay');
  RequireFinite(ASettings.Brightness, 'Karplus brightness');
  RequireFinite(ASettings.PluckPosition, 'Karplus pluck position');
  RequireFinite(ASettings.SustainSeconds, 'Karplus sustain seconds');
  RequireFinite(ASettings.BodyDrive, 'Karplus body drive');
  RequireFinite(ASettings.PickAttack, 'Karplus pick attack');
  if (ASettings.Decay < MinimumKarplusDecay) or (ASettings.Decay > MaximumKarplusDecay) then
    raise EAudio.Create('Karplus decay must be between 0.85 and 0.9998');
  if (ASettings.Brightness < 0) or (ASettings.Brightness > 1) then
    raise EAudio.Create('Karplus brightness must be between 0 and 1');
  if (ASettings.PluckPosition < 0.05) or (ASettings.PluckPosition > 0.5) then
    raise EAudio.Create('Karplus pluck position must be between 0.05 and 0.5');
  if (ASettings.SustainSeconds < 0) or (ASettings.SustainSeconds > 12.0) then
    raise EAudio.Create('Karplus sustain seconds must be between 0 and 12');
  if (ASettings.BodyDrive < 0) or (ASettings.BodyDrive > 1) then
    raise EAudio.Create('Karplus body drive must be between 0 and 1');
  if (ASettings.PickAttack < 0) or (ASettings.PickAttack > 1) then
    raise EAudio.Create('Karplus pick attack must be between 0 and 1');
end;

function NextXorShift(var AState: Cardinal): Double; inline;
begin
  if AState = 0 then
    AState := $9E3779B9;
  AState := AState xor (AState shl 13);
  AState := AState xor (AState shr 17);
  AState := AState xor (AState shl 5);
  Result := (AState / 4294967295.0) * 2.0 - 1.0;
end;

constructor TKarplusSource.Create(const ASampleRate: Integer; const ASeed: Cardinal;
  const ASettings: TKarplusSettings);
var
  LMaxLen: Integer;
begin
  inherited Create;
  FSampleRate := ASampleRate;
  FSeed := ASeed;
  FSettings := ASettings;
  // Support fundamentals down to ~16 Hz (MIDI 12) cleanly with bounded buffer
  LMaxLen := Max(64, Min(32768, Round(ASampleRate / 15.0) + 16));
  SetLength(FBuffer, LMaxLen);
  Reset;
end;

procedure TKarplusSource.Reset;
var
  I: Integer;
begin
  for I := 0 to High(FBuffer) do
    FBuffer[I] := 0;
  FWritePos := 0;
  FLastSample := 0;
  FPickPrev := 0;
  FPickLp := 0;
  FPickState := FSeed xor $A5A55A5A;
  FPickupLp1 := 0;
  FPickupLp2 := 0;
  FBodyLp := 0;
  FFrameAge := 0;
  FRmsEnv := 0;
  FInitialized := False;
  FLastFrequency := 0;
  FReleased := False;
end;

procedure TKarplusSource.NoteOff;
begin
  FReleased := True;
end;

procedure TKarplusSource.ExciteString(const AFrequencyHz: Double);
var
  LPeriod: Double;
  LCount, LPickDelay, I: Integer;
  LState: Cardinal;
  LNoise: array of Double;
  LMean, LVal, LSmooth: Double;
begin
  LPeriod := FSampleRate / Max(20.0, AFrequencyHz);
  LCount := Max(4, Min(Length(FBuffer) - 4, Round(LPeriod)));
  SetLength(LNoise, LCount);
  LState := FSeed xor Cardinal((QWord(Cardinal(LCount)) * QWord(2654435761)) and $FFFFFFFF);
  LMean := 0;
  for I := 0 to LCount - 1 do
  begin
    LNoise[I] := NextXorShift(LState);
    LMean := LMean + LNoise[I];
  end;
  LMean := LMean / LCount;
  // Remove DC and apply gentle one-pole brightness pre-shape to pluck burst
  LSmooth := 0;
  for I := 0 to LCount - 1 do
  begin
    LVal := LNoise[I] - LMean;
    LSmooth := LSmooth + (0.25 + 0.75 * FSettings.Brightness) * (LVal - LSmooth);
    LNoise[I] := LSmooth;
  end;
  // Electric string model: round out harpsichordy white-noise grit and add warm string displacement
  if (FSettings.BodyDrive > 0.0) or (FSettings.PickAttack > 0.0) or (FSettings.SustainSeconds > 0.0) then
  begin
    LSmooth := 0;
    for I := 0 to LCount - 1 do
    begin
      LSmooth := LSmooth + (0.22 + 0.42 * FSettings.Brightness) * (LNoise[I] - LSmooth);
      LVal := 0.36 * Sin(2.0 * Pi * I / LCount) + 0.14 * Sin(4.0 * Pi * I / LCount);
      LNoise[I] := LSmooth * 0.68 + LVal;
    end;
  end;
  // Pluck-position comb filter simulates plucking point along string
  LPickDelay := Max(1, Min(LCount - 1, Round(LCount * FSettings.PluckPosition)));
  for I := 0 to High(FBuffer) do
    FBuffer[I] := 0;
  for I := 0 to LCount - 1 do
  begin
    LVal := LNoise[I];
    if I >= LPickDelay then
      LVal := LVal - 0.65 * LNoise[I - LPickDelay];
    FBuffer[I] := LVal * 0.85;
  end;
  FWritePos := LCount mod Length(FBuffer);
  FLastSample := 0;
  FInitialized := True;
  FLastFrequency := AFrequencyHz;
end;

function FastTanh(const X: Double): Double; inline;
var
  LExp: Double;
begin
  if X >= 8.0 then Exit(1.0);
  if X <= -8.0 then Exit(-1.0);
  LExp := Exp(2.0 * X);
  Result := (LExp - 1.0) / (LExp + 1.0);
end;

function TKarplusSource.ReadFrame(const AFrequencyHz: Double; out ALeft, ARight: Double): Boolean;
var
  LBufLen, LPickFrames: Integer;
  LDelay, LFrac, LReadF: Double;
  LIdx0, LIdx1: Integer;
  LSample, LFiltered, LDecay, LBlend, LOut, LPickEnv, LPickNoise, LPickHp: Double;
  LGain, LBias, LTargetRms, LFeedBoost, LPickupAlpha, LBodyAlpha, LPickupPeak: Double;
begin
  RequireFinite(AFrequencyHz, 'Karplus frequency');
  if AFrequencyHz <= 0 then
  begin
    ALeft := 0;
    ARight := 0;
    Exit(True);
  end;
  if not FInitialized then
    ExciteString(AFrequencyHz);

  LBufLen := Length(FBuffer);
  // Compensate ~0.5-sample phase delay from the two-point averaging damping filter
  LDelay := (FSampleRate / Max(20.0, AFrequencyHz)) - 0.5;
  if LDelay < 2.0 then
    LDelay := 2.0
  else if LDelay > LBufLen - 3 then
    LDelay := LBufLen - 3;

  LReadF := FWritePos - LDelay;
  while LReadF < 0 do
    LReadF := LReadF + LBufLen;
  LIdx0 := Trunc(LReadF) mod LBufLen;
  LIdx1 := (LIdx0 + 1) mod LBufLen;
  LFrac := LReadF - Trunc(LReadF);

  LSample := FBuffer[LIdx0] * (1.0 - LFrac) + FBuffer[LIdx1] * LFrac;

  // Brightness controls blend between bright (mostly raw) and warm (two-point average)
  LBlend := 0.5 + 0.45 * FSettings.Brightness;
  LFiltered := LBlend * LSample + (1.0 - LBlend) * FLastSample;
  FLastSample := LSample;

  if FSettings.SustainSeconds > 0.0 then
  begin
    { Frequency-compensated physical decay: high solo notes sustain as naturally as low riffs }
    LDecay := Power(0.001, 1.0 / Max(4.0, Max(20.0, AFrequencyHz) * FSettings.SustainSeconds));
    if LDecay > 0.99985 then LDecay := 0.99985;
  end
  else
    LDecay := FSettings.Decay;

  if FReleased then
    LDecay := LDecay * 0.94
  else if FSettings.BodyDrive >= 0.40 then
  begin
    { Amp-to-string acoustic feedback sustain for howling held electric lead notes }
    FRmsEnv := FRmsEnv + 0.006 * (Abs(LSample) - FRmsEnv);
    LTargetRms := 0.14 + 0.18 * FSettings.BodyDrive;
    if (FRmsEnv > 0.002) and (FRmsEnv < LTargetRms) then
    begin
      LFeedBoost := 1.0 + (FSettings.BodyDrive - 0.35) * 0.009 * (1.0 - FRmsEnv / LTargetRms);
      LDecay := Min(1.0003, LDecay * LFeedBoost);
    end;
  end;

  LFiltered := LFiltered * LDecay;
  { Gentle internal loop limiter prevents runaway under feedback sustain }
  if FSettings.BodyDrive >= 0.40 then
  begin
    if LFiltered > 0.92 then LFiltered := 0.92 + 0.08 * FastTanh((LFiltered - 0.92) * 4.0)
    else if LFiltered < -0.92 then LFiltered := -0.92 + 0.08 * FastTanh((LFiltered + 0.92) * 4.0);
  end;
  if Abs(LFiltered) < 1e-24 then
    LFiltered := 0;

  FBuffer[FWritePos] := LFiltered;
  FWritePos := (FWritePos + 1) mod LBufLen;

  LOut := LSample;

  { Band-shaped plectrum / pick attack transient on the opening 5 ms of the note }
  if FSettings.PickAttack > 0.0 then
  begin
    LPickFrames := Max(8, Round(FSampleRate * 0.005));
    if FFrameAge < LPickFrames then
    begin
      LPickEnv := 1.0 - (FFrameAge / LPickFrames);
      LPickEnv := LPickEnv * LPickEnv;
      LPickNoise := NextXorShift(FPickState);
      LPickHp := LPickNoise - 0.76 * FPickPrev;
      FPickPrev := LPickNoise;
      FPickLp := FPickLp + 0.34 * (LPickHp - FPickLp);
      LOut := LOut + FPickLp * LPickEnv * (0.26 * FSettings.PickAttack);
    end;
  end;

  { Magnetic pickup inductive resonance + warm wood body + pre-amp asymmetric saturation }
  if (FSettings.BodyDrive > 0.0) or (FSettings.PickAttack > 0.0) or (FSettings.SustainSeconds > 0.0) then
  begin
    LPickupAlpha := Min(0.78, Max(0.10,
      2.0 * Pi * (2100.0 + 1850.0 * FSettings.Brightness) / Max(8000.0, Double(FSampleRate))));
    FPickupLp1 := FPickupLp1 + LPickupAlpha * (LOut - FPickupLp1);
    FPickupLp2 := FPickupLp2 + LPickupAlpha * (FPickupLp1 - FPickupLp2);
    LPickupPeak := (FPickupLp1 - FPickupLp2) * (0.30 + 0.25 * FSettings.BodyDrive);
    LBodyAlpha := Min(0.25, Max(0.005, 2.0 * Pi * 230.0 / Max(8000.0, Double(FSampleRate))));
    FBodyLp := FBodyLp + LBodyAlpha * (LOut - FBodyLp);
    LOut := FPickupLp2 + LPickupPeak + FBodyLp * (0.18 + 0.14 * FSettings.BodyDrive);
  end;

  if FSettings.BodyDrive > 0.0 then
  begin
    LGain := 1.0 + 3.4 * FSettings.BodyDrive;
    LBias := 0.16 * FSettings.BodyDrive;
    LOut := (FastTanh(LOut * LGain + LBias) - FastTanh(LBias)) / Max(1.0, Sqrt(LGain) * 0.88);
  end;

  if FFrameAge < 1000000 then Inc(FFrameAge);
  ALeft := LOut;
  ARight := LOut;
  Result := True;
end;

constructor TKarplusSourceFactory.Create(const ASettings: TKarplusSettings);
begin
  inherited Create;
  ValidateKarplusSettings(ASettings);
  FSettings := ASettings;
end;

function TKarplusSourceFactory.CreateSource(const ASampleRate: Integer;
  const ASeed: Cardinal): TAudioSource;
begin
  ValidateAudioFormat(ASampleRate, 1);
  Result := TKarplusSource.Create(ASampleRate, ASeed, FSettings);
end;

function TKarplusSourceFactory.FrameCost(const ASampleRate: Integer): Integer;
begin
  ValidateAudioFormat(ASampleRate, 1);
  Result := 4;
end;

function TKarplusSourceFactory.Channels: Integer;
begin
  Result := 1;
end;

end.
