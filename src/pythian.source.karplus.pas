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
    FApX1: Double;
    FApY1: Double;
    FPickState: Cardinal;
    FPickHpPrev: Double;
    FPickHpOut: Double;
    FPickLpOut: Double;
    FPickChirpPhase: Double;
    { 2nd-order resonant pickup RLC inductance filter coefficients and state }
    FPickupB0, FPickupB1, FPickupB2, FPickupA1, FPickupA2: Double;
    FPickupZ1, FPickupZ2: Double;
    { 2nd-order warm wooden body resonance bandpass filter coefficients and state }
    FBodyB0, FBodyB1, FBodyB2, FBodyA1, FBodyA2: Double;
    FBodyZ1, FBodyZ2: Double;
    FPickHpAlpha: Double;
    FPickLpAlpha: Double;
    FFrameAge: Integer;
    FRmsEnv: Double;
    FInitialized: Boolean;
    FLastFrequency: Double;
    FReleased: Boolean;
    procedure InitFilters;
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
  InitFilters;
  Reset;
end;

procedure TKarplusSource.InitFilters;
var
  LPickupHz, LPickupQ, LW0, LCosW0, LSinW0, LAlpha, LA0: Double;
  LBodyHz, LBodyQ: Double;
begin
  { 2nd-order resonant pickup RLC inductance filter: flat bass/mids + natural
    2.15..3.9 kHz humbucker/single-coil resonance scaled by Brightness. }
  LPickupHz := Min(FSampleRate * 0.42, 2150.0 + 1750.0 * FSettings.Brightness);
  LPickupQ := 1.08 + 0.42 * FSettings.Brightness;
  LW0 := 2.0 * Pi * LPickupHz / FSampleRate;
  LCosW0 := Cos(LW0);
  LSinW0 := Sin(LW0);
  LAlpha := LSinW0 / (2.0 * LPickupQ);
  LA0 := 1.0 + LAlpha;
  FPickupB0 := ((1.0 - LCosW0) * 0.5) / LA0;
  FPickupB1 := (1.0 - LCosW0) / LA0;
  FPickupB2 := FPickupB0;
  FPickupA1 := (-2.0 * LCosW0) / LA0;
  FPickupA2 := (1.0 - LAlpha) / LA0;

  { Warm wooden body resonance (178..212 Hz constant-peak bandpass). }
  LBodyHz := Min(FSampleRate * 0.38, 178.0 + 34.0 * FSettings.PluckPosition);
  LBodyQ := 1.45;
  LW0 := 2.0 * Pi * LBodyHz / FSampleRate;
  LCosW0 := Cos(LW0);
  LSinW0 := Sin(LW0);
  LAlpha := LSinW0 / (2.0 * LBodyQ);
  LA0 := 1.0 + LAlpha;
  FBodyB0 := LAlpha / LA0;
  FBodyB1 := 0.0;
  FBodyB2 := -LAlpha / LA0;
  FBodyA1 := (-2.0 * LCosW0) / LA0;
  FBodyA2 := (1.0 - LAlpha) / LA0;

  { Sample-rate-scaled pick scrape bandpass alphas (1.8..5.5 kHz). }
  FPickHpAlpha := Exp(-2.0 * Pi * Min(FSampleRate * 0.35, 1800.0) / FSampleRate);
  FPickLpAlpha := 1.0 - Exp(-2.0 * Pi * Min(FSampleRate * 0.42, 5500.0) / FSampleRate);
end;

procedure TKarplusSource.Reset;
var
  I: Integer;
begin
  for I := 0 to High(FBuffer) do
    FBuffer[I] := 0;
  FWritePos := 0;
  FLastSample := 0;
  FApX1 := 0;
  FApY1 := 0;
  FPickState := FSeed xor $A5A55A5A;
  FPickHpPrev := 0;
  FPickHpOut := 0;
  FPickLpOut := 0;
  FPickChirpPhase := 0;
  FPickupZ1 := 0;
  FPickupZ2 := 0;
  FBodyZ1 := 0;
  FBodyZ2 := 0;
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
  LMean, LVal, LSmooth, LPreAlpha, LElecAlpha: Double;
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
  // Remove DC and apply sample-rate-scaled brightness pre-shape to pluck burst
  LPreAlpha := 1.0 - Exp(-2.0 * Pi * Min(FSampleRate * 0.44,
    2200.0 + 8800.0 * FSettings.Brightness) / FSampleRate);
  if LPreAlpha < 0.18 then LPreAlpha := 0.18
  else if LPreAlpha > 0.98 then LPreAlpha := 0.98;
  LSmooth := 0;
  for I := 0 to LCount - 1 do
  begin
    LVal := LNoise[I] - LMean;
    LSmooth := LSmooth + LPreAlpha * (LVal - LSmooth);
    LNoise[I] := LSmooth;
  end;
  // Electric string model: add warm string displacement while preserving crisp harmonics
  if (FSettings.BodyDrive > 0.0) or (FSettings.PickAttack > 0.0) or (FSettings.SustainSeconds > 0.0) then
  begin
    LElecAlpha := 1.0 - Exp(-2.0 * Pi * Min(FSampleRate * 0.44,
      3600.0 + 7200.0 * FSettings.Brightness) / FSampleRate);
    if LElecAlpha < 0.25 then LElecAlpha := 0.25
    else if LElecAlpha > 0.98 then LElecAlpha := 0.98;
    LSmooth := 0;
    for I := 0 to LCount - 1 do
    begin
      LSmooth := LSmooth + LElecAlpha * (LNoise[I] - LSmooth);
      LVal := 0.28 * Sin(2.0 * Pi * I / LCount) + 0.14 * Sin(4.0 * Pi * I / LCount) +
        0.06 * Sin(6.0 * Pi * I / LCount);
      LNoise[I] := LSmooth * 0.76 + LVal;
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
  FApX1 := 0;
  FApY1 := 0;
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
  LBufLen, LPickFrames, LIntDelay, LReadIdx, LPickupTap, LCombIdx: Integer;
  LPeriod, LBlend, LDampDelay, LTotalDelay, LFracDelay, LApCoeff, LRaw: Double;
  LSample, LFiltered, LDecay, LOut, LCombK: Double;
  LPickTime, LPickEnv, LChirpEnv, LChirpHz, LChirp, LPickNoise: Double;
  LPickupOut, LBodyOut, LGain, LBias, LTargetRms, LFeedBoost: Double;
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
  // Brightness controls blend between bright steel and warm nylon loop damping
  LBlend := 0.50 + 0.48 * FSettings.Brightness;
  // Exact low-frequency phase delay of the two-point loop damping filter
  LDampDelay := 1.0 - LBlend;
  LPeriod := FSampleRate / Max(20.0, AFrequencyHz);
  LTotalDelay := LPeriod - LDampDelay;
  if LTotalDelay < 2.15 then
    LTotalDelay := 2.15
  else if LTotalDelay > LBufLen - 4.0 then
    LTotalDelay := LBufLen - 4.0;

  LIntDelay := Trunc(LTotalDelay);
  LFracDelay := LTotalDelay - LIntDelay;
  // Keep Thiran allpass fractional delay in [0.15..1.15] for crisp stability
  if (LFracDelay < 0.15) and (LIntDelay > 2) then
  begin
    Dec(LIntDelay);
    LFracDelay := LFracDelay + 1.0;
  end;
  if LFracDelay < 0.15 then LFracDelay := 0.15
  else if LFracDelay > 1.15 then LFracDelay := 1.15;

  LReadIdx := FWritePos - LIntDelay;
  while LReadIdx < 0 do
    Inc(LReadIdx, LBufLen);
  LReadIdx := LReadIdx mod LBufLen;

  LRaw := FBuffer[LReadIdx];
  // 1st-order Thiran Allpass fractional delay: unity loop magnitude at all harmonics
  LApCoeff := (1.0 - LFracDelay) / (1.0 + LFracDelay);
  LSample := LApCoeff * (LRaw - FApY1) + FApX1;
  FApX1 := LRaw;
  FApY1 := LSample;
  if Abs(FApY1) < 1e-24 then
    FApY1 := 0;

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
  else if (FSettings.BodyDrive >= 0.50) and (AFrequencyHz >= 220.0) and
          (FFrameAge > Round(FSampleRate * 0.12)) then
  begin
    { Gentle amp-to-string acoustic sustain bloom strictly for held high singing
      lead notes after pick decay — never flat self-oscillation on rhythm chords! }
    FRmsEnv := FRmsEnv + 0.004 * (Abs(LSample) - FRmsEnv);
    LTargetRms := 0.10 + 0.10 * FSettings.BodyDrive;
    if (FRmsEnv > 0.002) and (FRmsEnv < LTargetRms) then
    begin
      LFeedBoost := 1.0 + (FSettings.BodyDrive - 0.45) * 0.0022 * (1.0 - FRmsEnv / LTargetRms);
      LDecay := Min(0.99990, LDecay * LFeedBoost);
    end;
  end;

  LFiltered := LFiltered * LDecay;
  if Abs(LFiltered) < 1e-24 then
    LFiltered := 0;

  FBuffer[FWritePos] := LFiltered;
  FWritePos := (FWritePos + 1) mod LBufLen;

  LOut := LSample;

  { Magnetic pickup comb tap + multi-stage pick transient + resonant RLC peak + wood body }
  if (FSettings.BodyDrive > 0.0) or (FSettings.PickAttack > 0.0) or (FSettings.SustainSeconds > 0.0) then
  begin
    if LIntDelay >= 4 then
    begin
      LPickupTap := Max(1, Min(LIntDelay - 1,
        Round(LPeriod * (0.11 + 0.34 * FSettings.PluckPosition))));
      LCombIdx := (LReadIdx + LPickupTap) mod LBufLen;
      LCombK := 0.38 + 0.14 * (1.0 - FSettings.PluckPosition);
      LOut := (LSample - LCombK * FBuffer[LCombIdx]) * 0.94;
    end;

    { Multi-stage plectrum / pick attack transient over opening 7.5 ms }
    if FSettings.PickAttack > 0.0 then
    begin
      LPickFrames := Max(12, Round(FSampleRate * 0.0075));
      if FFrameAge < LPickFrames then
      begin
        LPickTime := FFrameAge / Double(FSampleRate);
        LPickEnv := 1.0 - (FFrameAge / Double(LPickFrames));
        LPickEnv := LPickEnv * LPickEnv;
        // Stage 1: fast downward plectrum chirp (4.8..5.5 kHz -> 1.9..2.2 kHz)
        LChirpEnv := Exp(-LPickTime / 0.00095);
        LChirpHz := Min(FSampleRate * 0.40,
          (1900.0 + 300.0 * FSettings.Brightness) +
          (2900.0 + 400.0 * FSettings.Brightness) * LChirpEnv);
        FPickChirpPhase := FPickChirpPhase + LChirpHz / FSampleRate;
        if FPickChirpPhase >= 1.0 then
          FPickChirpPhase := FPickChirpPhase - Trunc(FPickChirpPhase);
        LChirp := Sin(2.0 * Pi * FPickChirpPhase) * LChirpEnv;
        // Stage 2: sample-rate-scaled 1.8..5.5 kHz wound-string scrape burst
        LPickNoise := NextXorShift(FPickState);
        FPickHpOut := FPickHpAlpha * (FPickHpOut + LPickNoise - FPickHpPrev);
        FPickHpPrev := LPickNoise;
        FPickLpOut := FPickLpOut + FPickLpAlpha * (FPickHpOut - FPickLpOut);
        LOut := LOut + (0.42 * LChirp + 0.58 * FPickLpOut * LPickEnv) * (0.30 * FSettings.PickAttack);
      end;
    end;

    // 2nd-order resonant magnetic pickup RLC inductance peak (DF-II Transposed)
    LPickupOut := FPickupB0 * LOut + FPickupZ1;
    FPickupZ1 := FPickupB1 * LOut - FPickupA1 * LPickupOut + FPickupZ2;
    FPickupZ2 := FPickupB2 * LOut - FPickupA2 * LPickupOut;
    if Abs(FPickupZ1) < 1e-24 then FPickupZ1 := 0;
    if Abs(FPickupZ2) < 1e-24 then FPickupZ2 := 0;

    // Warm wooden body resonance (~198..213 Hz bandpass)
    LBodyOut := FBodyB0 * LOut + FBodyZ1;
    FBodyZ1 := FBodyB1 * LOut - FBodyA1 * LBodyOut + FBodyZ2;
    FBodyZ2 := FBodyB2 * LOut - FBodyA2 * LBodyOut;
    if Abs(FBodyZ1) < 1e-24 then FBodyZ1 := 0;
    if Abs(FBodyZ2) < 1e-24 then FBodyZ2 := 0;

    LOut := LPickupOut * 0.88 + LBodyOut * (0.24 + 0.14 * FSettings.BodyDrive);
  end;

  if FSettings.BodyDrive > 0.0 then
  begin
    { Subtle warm magnetic-pickup saturation per voice so polyphonic power chords
      sum cleanly BEFORE entering the shared 4x-oversampled TAmpCabEffect, creating
      real intermodulation growl instead of per-string organ buzz. }
    LGain := 1.0 + 0.75 * FSettings.BodyDrive;
    LBias := 0.06 * FSettings.BodyDrive;
    LOut := (FastTanh(LOut * LGain + LBias) - FastTanh(LBias)) / Max(1.0, Power(LGain, 0.35) * 0.95);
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
  Result := 6;
end;

function TKarplusSourceFactory.Channels: Integer;
begin
  Result := 1;
end;

end.
