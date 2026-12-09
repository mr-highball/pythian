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

unit pythian.reverb;

{$mode delphi}
{$H+}

interface

uses
  pythian.delay,
  pythian.effects;

const
  ReverbCombCount = 4;
  ReverbDiffuserCount = 2;
  FdnReverbLineCount = 8;
  FdnEarlyTapCount = 6;

type
  TReverbSettings = record
    CombFrames: array[0..1, 0..ReverbCombCount - 1] of Integer;
    DiffuserFrames: array[0..1, 0..ReverbDiffuserCount - 1] of Integer;
    DecaySeconds: Double;
    Damping: Double;
    Diffusion: Double;
    DryGain: Double;
    WetGain: Double;
    Width: Double;
  end;

  { Four parallel damped combs and two true allpasses per channel. Owns all
    histories and copies settings. Process allocates no memory; both channels
    commit together. Reset clears the tail. Feed zeros to continue a tail.
    Independent stereo excitation; Width affects only the final wet mix. }
  TReverbEffect = class(TAudioEffect)
  strict private
    FSettings: TReverbSettings;
    FComb: array[0..1, 0..ReverbCombCount - 1] of TFractionalDelayLine;
    FDiffuser: array[0..1, 0..ReverbDiffuserCount - 1] of TFractionalDelayLine;
    FFeedback: array[0..1, 0..ReverbCombCount - 1] of Double;
    FDamped: array[0..1, 0..ReverbCombCount - 1] of Double;
  public
    constructor Create(const ASampleRate: Integer; const ASettings: TReverbSettings);
    destructor Destroy; override;
    procedure Reset; override;
    procedure Process(const ALeft, ARight: Double;
      out AOutputLeft, AOutputRight: Double); override;
    function FrameCost: Integer; override;
  end;

{ Authored starting delays scaled to sample rate; no measured room model.
  DecaySeconds controls low-frequency comb feedback, not exact network RT60. }
function DefaultReverbSettings(const ASampleRate: Integer): TReverbSettings;

type
  TFdnReverbSettings = record
    LineFrames: array[0..FdnReverbLineCount - 1] of Integer;
    EarlyTapFrames: array[0..FdnEarlyTapCount - 1] of Integer;
    DecaySeconds: Double;
    Damping: Double;
    Diffusion: Double;
    LowCutHz: Double;
    ModDepthMs: Double;
    DryGain: Double;
    WetGain: Double;
    Width: Double;
  end;

  { 8-channel modulated Feedback Delay Network (FDN) studio reverb with 6-tap
    stereo early reflections, orthogonal 8x8 Fast Walsh-Hadamard Transform
    mixing, per-line RT60 feedback, one-pole high-frequency damping, internal
    DC/low-cut HPF, and subtle quadrature LFO delay modulation. Owns all
    histories and copies settings. Process allocates no memory and commits
    atomically after validation. }
  TFdnReverbEffect = class(TAudioEffect)
  strict private
    FSettings: TFdnReverbSettings;
    FEarlyBufL: array of Double;
    FEarlyBufR: array of Double;
    FEarlyLen: Integer;
    FEarlyPos: Integer;
    FLineBuf: array[0..FdnReverbLineCount - 1] of array of Double;
    FLineLen: array[0..FdnReverbLineCount - 1] of Integer;
    FLinePos: array[0..FdnReverbLineCount - 1] of Integer;
    FFeedback: array[0..FdnReverbLineCount - 1] of Double;
    FDampState: array[0..FdnReverbLineCount - 1] of Double;
    FHpPrevIn: array[0..FdnReverbLineCount - 1] of Double;
    FHpState: array[0..FdnReverbLineCount - 1] of Double;
    FModDepthFrames: array[0..FdnReverbLineCount - 1] of Double;
    FModRateHz: array[0..FdnReverbLineCount - 1] of Double;
    FModInitCycle: array[0..FdnReverbLineCount - 1] of Double;
    FModCos: array[0..FdnReverbLineCount - 1] of Double;
    FModSin: array[0..FdnReverbLineCount - 1] of Double;
    FModCosInc: array[0..FdnReverbLineCount - 1] of Double;
    FModSinInc: array[0..FdnReverbLineCount - 1] of Double;
    FModRenormCounter: Integer;
    FModPhasorsSynced: Boolean;
    FOneMinusDamping: Double;
    FDirect: Double;
    FCross: Double;
    FHpEnabled: Boolean;
    FHpPole: Double;
    FHpGain: Double;
    FEarlyAirCoeff: Double;
    FEarlyLpL: Double;
    FEarlyLpR: Double;
    FEarlyHpPrevInL: Double;
    FEarlyHpPrevInR: Double;
    FEarlyHpStateL: Double;
    FEarlyHpStateR: Double;
    FErOutGain: Double;
    FErFeedGain: Double;
    FMaxDelaySpan: Integer;
    FActive: Boolean;
    FQuietFrames: Integer;
    FFrame: Int64;
    procedure SyncModPhasors;
  public
    constructor Create(const ASampleRate: Integer; const ASettings: TFdnReverbSettings);
    destructor Destroy; override;
    procedure Reset; override;
    procedure Process(const ALeft, ARight: Double;
      out AOutputLeft, AOutputRight: Double); override;
    function FrameCost: Integer; override;
    function IsSilent: Boolean; override;
  end;

{ Mutually prime FDN tank and early reflection delays scaled to sample rate. }
function DefaultFdnReverbSettings(const ASampleRate: Integer): TFdnReverbSettings;

implementation

uses
  Math,
  pythian.audio,
  pythian.dynamics;

procedure RaiseReverbMagnitudeError(const AValue: Double);
begin
  RequireFinite(AValue, 'Reverb sample');
  raise EAudio.Create('Reverb sample exceeds magnitude bound');
end;

procedure CheckMagnitude(const AValue: Double); inline;
begin
  if not IsWithinDynamicsMagnitude(AValue) then
    RaiseReverbMagnitudeError(AValue);
end;

function DefaultReverbSettings(const ASampleRate: Integer): TReverbSettings;
const
  CCombMilliseconds: array[0..3] of Double = (29.7, 37.1, 41.1, 43.7);
  CDiffuserMilliseconds: array[0..1] of Double = (5.1, 1.7);
var
  LChannel: Integer;
  LIndex: Integer;
begin
  ValidateAudioFormat(ASampleRate, 2);
  Result := Default(TReverbSettings);
  for LChannel := 0 to 1 do
  begin
    for LIndex := 0 to ReverbCombCount - 1 do
    begin
      Result.CombFrames[LChannel, LIndex] :=
        Max(1, Floor(ASampleRate * (CCombMilliseconds[LIndex] + 1.3 * LChannel) / 1000 + 0.5));
    end;
    for LIndex := 0 to ReverbDiffuserCount - 1 do
    begin
      Result.DiffuserFrames[LChannel, LIndex] :=
        Max(1, Floor(ASampleRate * (CDiffuserMilliseconds[LIndex] + 0.4 * LChannel) / 1000 + 0.5));
    end;
  end;
  Result.DecaySeconds := 1.5;
  Result.Damping := 0.35;
  Result.Diffusion := 0.6;
  Result.DryGain := 1;
  Result.WetGain := 0.3;
  Result.Width := 1;
end;

constructor TReverbEffect.Create(const ASampleRate: Integer; const ASettings: TReverbSettings);
var
  LChannel: Integer;
  LIndex: Integer;
  LMaximum: Integer;
begin
  inherited Create(ASampleRate);
  RequireFinite(ASettings.DecaySeconds, 'Reverb decay');
  RequireFinite(ASettings.Damping, 'Reverb damping');
  RequireFinite(ASettings.Diffusion, 'Reverb diffusion');
  RequireFinite(ASettings.DryGain, 'Reverb dry gain');
  RequireFinite(ASettings.WetGain, 'Reverb wet gain');
  RequireFinite(ASettings.Width, 'Reverb width');
  if (ASettings.DecaySeconds < 0.05) or (ASettings.DecaySeconds > 30) or
    (ASettings.Damping < 0) or (ASettings.Damping > 0.99) or
    (Abs(ASettings.Diffusion) > 0.9) or
    (ASettings.DryGain < 0) or (ASettings.DryGain > 16) or
    (ASettings.WetGain < 0) or (ASettings.WetGain > 16) or
    (ASettings.Width < 0) or (ASettings.Width > 1) then
  begin
    raise EAudio.Create('Invalid reverb decay, damping, diffusion, mix or width');
  end;
  LMaximum := Max(1, ASampleRate div 2);
  for LChannel := 0 to 1 do
  begin
    for LIndex := 0 to ReverbCombCount - 1 do
    begin
      if (ASettings.CombFrames[LChannel, LIndex] < 1) or
        (ASettings.CombFrames[LChannel, LIndex] > LMaximum) then
      begin
        raise EAudio.Create('Reverb comb delay exceeds half-second capacity');
      end;
    end;
    for LIndex := 0 to ReverbDiffuserCount - 1 do
    begin
      if (ASettings.DiffuserFrames[LChannel, LIndex] < 1) or
        (ASettings.DiffuserFrames[LChannel, LIndex] > LMaximum) then
      begin
        raise EAudio.Create('Reverb diffuser delay exceeds half-second capacity');
      end;
    end;
  end;
  FSettings := ASettings;
  for LChannel := 0 to 1 do
  begin
    for LIndex := 0 to ReverbCombCount - 1 do
    begin
      FFeedback[LChannel, LIndex] := Power(10,
        -3 * (ASettings.CombFrames[LChannel, LIndex] / ASampleRate) / ASettings.DecaySeconds);
      FComb[LChannel, LIndex] :=
        TFractionalDelayLine.Create(ASettings.CombFrames[LChannel, LIndex]);
    end;
    for LIndex := 0 to ReverbDiffuserCount - 1 do
    begin
      FDiffuser[LChannel, LIndex] :=
        TFractionalDelayLine.Create(ASettings.DiffuserFrames[LChannel, LIndex]);
    end;
  end;
end;

destructor TReverbEffect.Destroy;
var
  LChannel: Integer;
  LIndex: Integer;
begin
  for LChannel := 0 to 1 do
  begin
    for LIndex := 0 to ReverbCombCount - 1 do
    begin
      FComb[LChannel, LIndex].Free;
    end;
    for LIndex := 0 to ReverbDiffuserCount - 1 do
    begin
      FDiffuser[LChannel, LIndex].Free;
    end;
  end;
  inherited Destroy;
end;

procedure TReverbEffect.Reset;
var
  LChannel: Integer;
  LIndex: Integer;
begin
  for LChannel := 0 to 1 do
  begin
    for LIndex := 0 to ReverbCombCount - 1 do
    begin
      FComb[LChannel, LIndex].Reset;
      FDamped[LChannel, LIndex] := 0;
    end;
    for LIndex := 0 to ReverbDiffuserCount - 1 do
    begin
      FDiffuser[LChannel, LIndex].Reset;
    end;
  end;
end;

procedure TReverbEffect.Process(const ALeft, ARight: Double;
  out AOutputLeft, AOutputRight: Double);
var
  LInput: array[0..1] of Double;
  LWet: array[0..1] of Double;
  LOutput: array[0..1] of Double;
  LNextComb: array[0..1, 0..ReverbCombCount - 1] of Double;
  LNextDamped: array[0..1, 0..ReverbCombCount - 1] of Double;
  LNextDiffuser: array[0..1, 0..ReverbDiffuserCount - 1] of Double;
  LDelayed: Double;
  LDirect: Double;
  LCross: Double;
  LChannel: Integer;
  LIndex: Integer;
begin
  CheckMagnitude(ALeft);
  CheckMagnitude(ARight);
  LInput[0] := ALeft;
  LInput[1] := ARight;
  for LChannel := 0 to 1 do
  begin
    LWet[LChannel] := 0;
    for LIndex := 0 to ReverbCombCount - 1 do
    begin
      LDelayed := FComb[LChannel, LIndex].Read(FSettings.CombFrames[LChannel, LIndex]);
      LNextDamped[LChannel, LIndex] := (1 - FSettings.Damping) * LDelayed +
        FSettings.Damping * FDamped[LChannel, LIndex];
      LNextComb[LChannel, LIndex] := LInput[LChannel] +
        FFeedback[LChannel, LIndex] * LNextDamped[LChannel, LIndex];
      CheckMagnitude(LNextDamped[LChannel, LIndex]);
      CheckMagnitude(LNextComb[LChannel, LIndex]);
      LWet[LChannel] := LWet[LChannel] + LDelayed / ReverbCombCount;
    end;
    for LIndex := 0 to ReverbDiffuserCount - 1 do
    begin
      LDelayed := FDiffuser[LChannel, LIndex].Read(FSettings.DiffuserFrames[LChannel, LIndex]);
      LNextDiffuser[LChannel, LIndex] := LWet[LChannel] + FSettings.Diffusion * LDelayed;
      LWet[LChannel] := LDelayed - FSettings.Diffusion * LNextDiffuser[LChannel, LIndex];
      CheckMagnitude(LNextDiffuser[LChannel, LIndex]);
      CheckMagnitude(LWet[LChannel]);
    end;
  end;
  LDirect := (1 + FSettings.Width) / 2;
  LCross := (1 - FSettings.Width) / 2;
  for LChannel := 0 to 1 do
  begin
    LOutput[LChannel] := FSettings.DryGain * LInput[LChannel] +
      FSettings.WetGain * (LDirect * LWet[LChannel] + LCross * LWet[1 - LChannel]);
    CheckMagnitude(LOutput[LChannel]);
  end;
  { Every value to be pushed has passed validation. No allocation or callbacks
    occur during this commit, so a rejected frame leaves all histories intact. }
  for LChannel := 0 to 1 do
  begin
    for LIndex := 0 to ReverbCombCount - 1 do
    begin
      FComb[LChannel, LIndex].Push(LNextComb[LChannel, LIndex]);
      FDamped[LChannel, LIndex] := LNextDamped[LChannel, LIndex];
    end;
    for LIndex := 0 to ReverbDiffuserCount - 1 do
    begin
      FDiffuser[LChannel, LIndex].Push(LNextDiffuser[LChannel, LIndex]);
    end;
  end;
  AOutputLeft := LOutput[0];
  AOutputRight := LOutput[1];
end;

function TReverbEffect.FrameCost: Integer;
begin
  Result := 40;
end;

function IsPrimeInt(const AValue: Integer): Boolean;
var
  LDivisor: Integer;
begin
  if AValue < 2 then
  begin
    Exit(False);
  end;
  if AValue = 2 then
  begin
    Exit(True);
  end;
  if (AValue mod 2) = 0 then
  begin
    Exit(False);
  end;
  LDivisor := 3;
  while Int64(LDivisor) * LDivisor <= AValue do
  begin
    if (AValue mod LDivisor) = 0 then
    begin
      Exit(False);
    end;
    Inc(LDivisor, 2);
  end;
  Result := True;
end;

function NextDistinctPrime(const ATarget, AMinValue, AMaximum: Integer): Integer;
var
  LCandidate: Integer;
begin
  LCandidate := Max(2, Max(ATarget, AMinValue));
  while LCandidate <= AMaximum do
  begin
    if IsPrimeInt(LCandidate) then
    begin
      Exit(LCandidate);
    end;
    Inc(LCandidate);
  end;
  LCandidate := Min(AMaximum, Max(2, ATarget));
  while LCandidate >= Max(2, AMinValue) do
  begin
    if IsPrimeInt(LCandidate) then
    begin
      Exit(LCandidate);
    end;
    Dec(LCandidate);
  end;
  Result := Min(AMaximum, Max(1, ATarget));
end;

function FlushTiny(const AValue: Double): Double; inline;
begin
  if Abs(AValue) < 1e-24 then
    Result := 0
  else
    Result := AValue;
end;

function DefaultFdnReverbSettings(const ASampleRate: Integer): TFdnReverbSettings;
const
  CLineMilliseconds: array[0..FdnReverbLineCount - 1] of Double =
    (29.3, 33.7, 38.9, 44.3, 50.9, 57.7, 65.3, 73.9);
  CEarlyMilliseconds: array[0..FdnEarlyTapCount - 1] of Double =
    (6.3, 11.7, 16.9, 22.1, 27.8, 34.2);
var
  LIndex: Integer;
  LMaximum: Integer;
  LTarget: Integer;
  LPrev: Integer;
begin
  ValidateAudioFormat(ASampleRate, 2);
  Result := Default(TFdnReverbSettings);
  LMaximum := Max(1, ASampleRate div 2);
  LPrev := 0;
  for LIndex := 0 to FdnReverbLineCount - 1 do
  begin
    LTarget := Max(1, Floor(ASampleRate * CLineMilliseconds[LIndex] / 1000.0 + 0.5));
    Result.LineFrames[LIndex] := NextDistinctPrime(LTarget, LPrev + 1, LMaximum);
    LPrev := Result.LineFrames[LIndex];
  end;
  LPrev := 0;
  for LIndex := 0 to FdnEarlyTapCount - 1 do
  begin
    LTarget := Max(1, Floor(ASampleRate * CEarlyMilliseconds[LIndex] / 1000.0 + 0.5));
    Result.EarlyTapFrames[LIndex] := NextDistinctPrime(LTarget, LPrev + 1, LMaximum);
    LPrev := Result.EarlyTapFrames[LIndex];
  end;
  Result.DecaySeconds := 1.5;
  Result.Damping := 0.35;
  Result.Diffusion := 0.6;
  Result.LowCutHz := 160.0;
  Result.ModDepthMs := 0.35;
  Result.DryGain := 1.0;
  Result.WetGain := 0.3;
  Result.Width := 1.0;
end;

constructor TFdnReverbEffect.Create(const ASampleRate: Integer;
  const ASettings: TFdnReverbSettings);
const
  CModActive: array[0..FdnReverbLineCount - 1] of Boolean =
    (True, False, True, False, False, True, False, True);
  CModRatesHz: array[0..FdnReverbLineCount - 1] of Double =
    (0.43, 0.0, 0.57, 0.0, 0.0, 0.67, 0.0, 0.77);
  CModPhases: array[0..FdnReverbLineCount - 1] of Double =
    (0.0, 0.0, 0.25, 0.0, 0.0, 0.50, 0.0, 0.75);
var
  LIndex: Integer;
  LMaximum: Integer;
  LMaxEarly: Integer;
  LCapacity: Integer;
  LCutHz: Double;
  LRequestedMod: Double;
begin
  inherited Create(ASampleRate);
  RequireFinite(ASettings.DecaySeconds, 'FDN reverb decay');
  RequireFinite(ASettings.Damping, 'FDN reverb damping');
  RequireFinite(ASettings.Diffusion, 'FDN reverb diffusion');
  RequireFinite(ASettings.LowCutHz, 'FDN reverb low-cut Hz');
  RequireFinite(ASettings.ModDepthMs, 'FDN reverb modulation depth');
  RequireFinite(ASettings.DryGain, 'FDN reverb dry gain');
  RequireFinite(ASettings.WetGain, 'FDN reverb wet gain');
  RequireFinite(ASettings.Width, 'FDN reverb width');
  if (ASettings.DecaySeconds < 0.05) or (ASettings.DecaySeconds > 30.0) or
    (ASettings.Damping < 0.0) or (ASettings.Damping > 0.99) or
    (ASettings.Diffusion < 0.0) or (ASettings.Diffusion > 1.0) or
    (ASettings.LowCutHz < 0.0) or (ASettings.LowCutHz > 1000.0) or
    (ASettings.ModDepthMs < 0.0) or (ASettings.ModDepthMs > 5.0) or
    (ASettings.DryGain < 0.0) or (ASettings.DryGain > 16.0) or
    (ASettings.WetGain < 0.0) or (ASettings.WetGain > 16.0) or
    (ASettings.Width < 0.0) or (ASettings.Width > 1.0) then
  begin
    raise EAudio.Create('Invalid FDN reverb decay, damping, diffusion, low-cut, modulation, mix or width');
  end;
  LMaximum := Max(1, ASampleRate div 2);
  for LIndex := 0 to FdnReverbLineCount - 1 do
  begin
    if (ASettings.LineFrames[LIndex] < 1) or
      (ASettings.LineFrames[LIndex] > LMaximum) then
    begin
      raise EAudio.Create('FDN reverb tank delay exceeds half-second capacity');
    end;
  end;
  LMaxEarly := 1;
  for LIndex := 0 to FdnEarlyTapCount - 1 do
  begin
    if (ASettings.EarlyTapFrames[LIndex] < 1) or
      (ASettings.EarlyTapFrames[LIndex] > LMaximum) then
    begin
      raise EAudio.Create('FDN reverb early reflection delay exceeds half-second capacity');
    end;
    if ASettings.EarlyTapFrames[LIndex] > LMaxEarly then
    begin
      LMaxEarly := ASettings.EarlyTapFrames[LIndex];
    end;
  end;
  FSettings := ASettings;
  FHpEnabled := FSettings.LowCutHz > 0.0;
  if FHpEnabled then
  begin
    LCutHz := Min(FSettings.LowCutHz, ASampleRate * 0.40);
    FHpPole := Exp(-2.0 * Pi * LCutHz / ASampleRate);
    FHpGain := 0.5 * (1.0 + FHpPole);
  end
  else
  begin
    FHpPole := 0.0;
    FHpGain := 1.0;
  end;
  FOneMinusDamping := 1.0 - FSettings.Damping;
  FDirect := (1.0 + FSettings.Width) * 0.5;
  FCross := (1.0 - FSettings.Width) * 0.5;
  FEarlyAirCoeff := 1.0 - Exp(-2.0 * Pi * Min(6200.0, ASampleRate * 0.40) / ASampleRate);
  FErOutGain := 0.28 + 0.30 * FSettings.Diffusion;
  FErFeedGain := 0.35 * FSettings.Diffusion;
  LRequestedMod := FSettings.ModDepthMs * ASampleRate / 1000.0;
  FEarlyLen := LMaxEarly + 1;
  SetLength(FEarlyBufL, FEarlyLen);
  SetLength(FEarlyBufR, FEarlyLen);
  FMaxDelaySpan := LMaxEarly;
  for LIndex := 0 to FdnReverbLineCount - 1 do
  begin
    FFeedback[LIndex] := Power(10.0,
      -3.0 * (FSettings.LineFrames[LIndex] / ASampleRate) / FSettings.DecaySeconds);
    if CModActive[LIndex] and (LRequestedMod > 0.0) then
    begin
      FModDepthFrames[LIndex] := Min(LRequestedMod,
        Max(0.0, (FSettings.LineFrames[LIndex] - 1.5) * 0.5));
      FModRateHz[LIndex] := CModRatesHz[LIndex];
      FModInitCycle[LIndex] := CModPhases[LIndex];
      FModCosInc[LIndex] := Cos(2.0 * Pi * FModRateHz[LIndex] / ASampleRate);
      FModSinInc[LIndex] := Sin(2.0 * Pi * FModRateHz[LIndex] / ASampleRate);
    end
    else
    begin
      FModDepthFrames[LIndex] := 0.0;
      FModRateHz[LIndex] := 0.0;
      FModInitCycle[LIndex] := 0.0;
      FModCosInc[LIndex] := 1.0;
      FModSinInc[LIndex] := 0.0;
    end;
    LCapacity := FSettings.LineFrames[LIndex] + Ceil(FModDepthFrames[LIndex]) + 2;
    FLineLen[LIndex] := LCapacity + 1;
    SetLength(FLineBuf[LIndex], FLineLen[LIndex]);
    if LCapacity > FMaxDelaySpan then
      FMaxDelaySpan := LCapacity;
  end;
  Reset;
end;

destructor TFdnReverbEffect.Destroy;
begin
  inherited Destroy;
end;

procedure TFdnReverbEffect.SyncModPhasors;
var
  LIndex: Integer;
  LCycle, LRad: Double;
begin
  for LIndex := 0 to FdnReverbLineCount - 1 do
  begin
    if FModDepthFrames[LIndex] > 0.0 then
    begin
      LCycle := FFrame * FModRateHz[LIndex] / SampleRate + FModInitCycle[LIndex];
      LCycle := LCycle - Floor(LCycle);
      LRad := 2.0 * Pi * LCycle;
      FModCos[LIndex] := Cos(LRad);
      FModSin[LIndex] := Sin(LRad);
    end
    else
    begin
      FModCos[LIndex] := 1.0;
      FModSin[LIndex] := 0.0;
    end;
  end;
  FModRenormCounter := 0;
  FModPhasorsSynced := True;
end;

procedure TFdnReverbEffect.Reset;
var
  LIndex: Integer;
  {$ifdef pas2js}
  J: Integer;
  {$endif}
begin
  if FEarlyLen > 0 then
  begin
    {$ifndef pas2js}
    FillChar(FEarlyBufL[0], FEarlyLen * SizeOf(Double), 0);
    FillChar(FEarlyBufR[0], FEarlyLen * SizeOf(Double), 0);
    {$else}
    for J := 0 to FEarlyLen - 1 do
    begin
      FEarlyBufL[J] := 0.0;
      FEarlyBufR[J] := 0.0;
    end;
    {$endif}
  end;
  FEarlyPos := 0;
  for LIndex := 0 to FdnReverbLineCount - 1 do
  begin
    if FLineLen[LIndex] > 0 then
    begin
      {$ifndef pas2js}
      FillChar(FLineBuf[LIndex][0], FLineLen[LIndex] * SizeOf(Double), 0);
      {$else}
      for J := 0 to FLineLen[LIndex] - 1 do
        FLineBuf[LIndex][J] := 0.0;
      {$endif}
    end;
    FLinePos[LIndex] := 0;
    FDampState[LIndex] := 0.0;
    FHpPrevIn[LIndex] := 0.0;
    FHpState[LIndex] := 0.0;
  end;
  FEarlyLpL := 0.0;
  FEarlyLpR := 0.0;
  FEarlyHpPrevInL := 0.0;
  FEarlyHpPrevInR := 0.0;
  FEarlyHpStateL := 0.0;
  FEarlyHpStateR := 0.0;
  FFrame := 0;
  FActive := False;
  FQuietFrames := 0;
  SyncModPhasors;
end;

function TFdnReverbEffect.IsSilent: Boolean;
begin
  Result := not FActive;
end;

procedure TFdnReverbEffect.Process(const ALeft, ARight: Double;
  out AOutputLeft, AOutputRight: Double);
const
  CInvSqrt8 = 0.3535533905932737622;
  CEarlyGainL: array[0..FdnEarlyTapCount - 1] of Double =
    (0.38 * 0.85, 0.32 * -0.25, 0.27 * 0.80, 0.22 * 0.35, 0.18 * -0.75, 0.14 * -0.40);
  CEarlyGainR: array[0..FdnEarlyTapCount - 1] of Double =
    (0.38 * 0.25, 0.32 * 0.85, 0.27 * -0.35, 0.22 * -0.80, 0.18 * 0.40, 0.14 * -0.75);
  CEarlySourceRWeight: array[0..FdnEarlyTapCount - 1] of Double =
    (0.25, 0.75, 0.25, 0.75, 0.25, 0.75);
  CInSign: array[0..FdnReverbLineCount - 1] of Double =
    (0.5, 0.5, -0.5, 0.5, 0.5, -0.5, -0.5, -0.5);
var
  LIndex, LReadIdx, LOlderIdx, LWhole, LLen: Integer;
  LTapL, LTapR, LSrc, LFrac: Double;
  LEarlyRawL, LEarlyRawR: Double;
  LNextEarlyLpL, LNextEarlyLpR: Double;
  LNextEarlyHpL, LNextEarlyHpR: Double;
  LTankInL, LTankInR: Double;
  LDelay, LNextCos, LNextSin, LInvMag, LMaxAbs: Double;
  LDelayed: array[0..FdnReverbLineCount - 1] of Double;
  LNextDamp: array[0..FdnReverbLineCount - 1] of Double;
  LNextHp: array[0..FdnReverbLineCount - 1] of Double;
  LPost: array[0..FdnReverbLineCount - 1] of Double;
  LMix: array[0..FdnReverbLineCount - 1] of Double;
  LNextLine: array[0..FdnReverbLineCount - 1] of Double;
  LA0, LA1, LA2, LA3, LA4, LA5, LA6, LA7: Double;
  LB0, LB1, LB2, LB3, LB4, LB5, LB6, LB7: Double;
  LTankOutL, LTankOutR: Double;
  LWetL, LWetR: Double;
  LOutL, LOutR: Double;
begin
  CheckMagnitude(ALeft);
  CheckMagnitude(ARight);
  if FFrame = High(Int64) then
    raise EAudio.Create('FDN reverb modulation clock exhausted');

  { Exact quiescence fast path: skips all 6 ER taps + 8 FDN lines when idle }
  if (not FActive) and (ALeft = 0.0) and (ARight = 0.0) then
  begin
    Inc(FFrame);
    FModPhasorsSynced := False;
    AOutputLeft := 0.0;
    AOutputRight := 0.0;
    Exit;
  end;
  if not FModPhasorsSynced then
    SyncModPhasors;

  { 1. 6-tap mutually-prime stereo early reflections with direct integer ring reads }
  LEarlyRawL := 0.0;
  LEarlyRawR := 0.0;
  for LIndex := 0 to FdnEarlyTapCount - 1 do
  begin
    LReadIdx := FEarlyPos - FSettings.EarlyTapFrames[LIndex];
    if LReadIdx < 0 then Inc(LReadIdx, FEarlyLen);
    LTapL := FEarlyBufL[LReadIdx];
    LTapR := FEarlyBufR[LReadIdx];
    LSrc := LTapL + CEarlySourceRWeight[LIndex] * (LTapR - LTapL);
    LEarlyRawL := LEarlyRawL + CEarlyGainL[LIndex] * LSrc;
    LEarlyRawR := LEarlyRawR + CEarlyGainR[LIndex] * LSrc;
  end;
  LNextEarlyLpL := FEarlyLpL + FEarlyAirCoeff * (LEarlyRawL - FEarlyLpL);
  LNextEarlyLpR := FEarlyLpR + FEarlyAirCoeff * (LEarlyRawR - FEarlyLpR);
  if FHpEnabled then
  begin
    LNextEarlyHpL := FHpGain * (LNextEarlyLpL - FEarlyHpPrevInL) + FHpPole * FEarlyHpStateL;
    LNextEarlyHpR := FHpGain * (LNextEarlyLpR - FEarlyHpPrevInR) + FHpPole * FEarlyHpStateR;
  end
  else
  begin
    LNextEarlyHpL := LNextEarlyLpL;
    LNextEarlyHpR := LNextEarlyLpR;
  end;

  LTankInL := ALeft + FErFeedGain * LNextEarlyHpL;
  LTankInR := ARight + FErFeedGain * LNextEarlyHpR;
  CheckMagnitude(LTankInL);
  CheckMagnitude(LTankInR);

  { 2. Read 8 modulated FDN lines (direct ring buffers + phasor LFO, zero Sin/Floor!) }
  LMaxAbs := Abs(LNextEarlyHpL);
  if Abs(LNextEarlyHpR) > LMaxAbs then LMaxAbs := Abs(LNextEarlyHpR);
  for LIndex := 0 to FdnReverbLineCount - 1 do
  begin
    LLen := FLineLen[LIndex];
    if FModDepthFrames[LIndex] > 0.0 then
    begin
      LDelay := FSettings.LineFrames[LIndex] + FModDepthFrames[LIndex] * FModSin[LIndex];
      LWhole := Trunc(LDelay);
      LFrac := LDelay - LWhole;
      LReadIdx := FLinePos[LIndex] - LWhole;
      if LReadIdx < 0 then Inc(LReadIdx, LLen);
      LOlderIdx := LReadIdx - 1;
      if LOlderIdx < 0 then Inc(LOlderIdx, LLen);
      LDelayed[LIndex] := FLineBuf[LIndex][LReadIdx] +
        LFrac * (FLineBuf[LIndex][LOlderIdx] - FLineBuf[LIndex][LReadIdx]);
    end
    else
    begin
      LReadIdx := FLinePos[LIndex] - FSettings.LineFrames[LIndex];
      if LReadIdx < 0 then Inc(LReadIdx, LLen);
      LDelayed[LIndex] := FLineBuf[LIndex][LReadIdx];
    end;
    LNextDamp[LIndex] := FOneMinusDamping * LDelayed[LIndex] + FSettings.Damping * FDampState[LIndex];
    if FHpEnabled then
      LNextHp[LIndex] := FHpGain * (LNextDamp[LIndex] - FHpPrevIn[LIndex]) + FHpPole * FHpState[LIndex]
    else
      LNextHp[LIndex] := LNextDamp[LIndex];
    LPost[LIndex] := FFeedback[LIndex] * LNextHp[LIndex];
    if Abs(LNextHp[LIndex]) > LMaxAbs then LMaxAbs := Abs(LNextHp[LIndex]);
  end;

  { 3. Orthogonal 8x8 Fast Walsh-Hadamard Transform (* 1/sqrt(8), strictly energy-preserving) }
  LA0 := LPost[0] + LPost[1];
  LA1 := LPost[0] - LPost[1];
  LA2 := LPost[2] + LPost[3];
  LA3 := LPost[2] - LPost[3];
  LA4 := LPost[4] + LPost[5];
  LA5 := LPost[4] - LPost[5];
  LA6 := LPost[6] + LPost[7];
  LA7 := LPost[6] - LPost[7];

  LB0 := LA0 + LA2;
  LB1 := LA1 + LA3;
  LB2 := LA0 - LA2;
  LB3 := LA1 - LA3;
  LB4 := LA4 + LA6;
  LB5 := LA5 + LA7;
  LB6 := LA4 - LA6;
  LB7 := LA5 - LA7;

  LMix[0] := (LB0 + LB4) * CInvSqrt8;
  LMix[1] := (LB1 + LB5) * CInvSqrt8;
  LMix[2] := (LB2 + LB6) * CInvSqrt8;
  LMix[3] := (LB3 + LB7) * CInvSqrt8;
  LMix[4] := (LB0 - LB4) * CInvSqrt8;
  LMix[5] := (LB1 - LB5) * CInvSqrt8;
  LMix[6] := (LB2 - LB6) * CInvSqrt8;
  LMix[7] := (LB3 - LB7) * CInvSqrt8;

  LNextLine[0] := LMix[0] + CInSign[0] * LTankInL;
  LNextLine[1] := LMix[1] + CInSign[1] * LTankInR;
  LNextLine[2] := LMix[2] + CInSign[2] * LTankInL;
  LNextLine[3] := LMix[3] + CInSign[3] * LTankInR;
  LNextLine[4] := LMix[4] + CInSign[4] * LTankInL;
  LNextLine[5] := LMix[5] + CInSign[5] * LTankInR;
  LNextLine[6] := LMix[6] + CInSign[6] * LTankInL;
  LNextLine[7] := LMix[7] + CInSign[7] * LTankInR;

  { 4. Stereo output tapping (even -> L, odd -> R) + early reflections + width }
  LTankOutL := 0.5 * (LNextHp[0] - LNextHp[2] + LNextHp[4] - LNextHp[6]);
  LTankOutR := 0.5 * (LNextHp[1] + LNextHp[3] - LNextHp[5] - LNextHp[7]);
  LWetL := FErOutGain * LNextEarlyHpL + 0.85 * LTankOutL;
  LWetR := FErOutGain * LNextEarlyHpR + 0.85 * LTankOutR;

  LOutL := FSettings.DryGain * ALeft + FSettings.WetGain * (FDirect * LWetL + FCross * LWetR);
  LOutR := FSettings.DryGain * ARight + FSettings.WetGain * (FDirect * LWetR + FCross * LWetL);
  CheckMagnitude(LOutL);
  CheckMagnitude(LOutR);

  { 5. Atomic commit: every value passed validation; no allocation or callbacks follow }
  FEarlyBufL[FEarlyPos] := ALeft;
  FEarlyBufR[FEarlyPos] := ARight;
  Inc(FEarlyPos);
  if FEarlyPos = FEarlyLen then FEarlyPos := 0;

  FEarlyLpL := FlushTiny(LNextEarlyLpL);
  FEarlyLpR := FlushTiny(LNextEarlyLpR);
  FEarlyHpPrevInL := FEarlyLpL;
  FEarlyHpPrevInR := FEarlyLpR;
  FEarlyHpStateL := FlushTiny(LNextEarlyHpL);
  FEarlyHpStateR := FlushTiny(LNextEarlyHpR);

  for LIndex := 0 to FdnReverbLineCount - 1 do
  begin
    FLineBuf[LIndex][FLinePos[LIndex]] := FlushTiny(LNextLine[LIndex]);
    Inc(FLinePos[LIndex]);
    if FLinePos[LIndex] = FLineLen[LIndex] then FLinePos[LIndex] := 0;
    FDampState[LIndex] := FlushTiny(LNextDamp[LIndex]);
    FHpPrevIn[LIndex] := FDampState[LIndex];
    FHpState[LIndex] := FlushTiny(LNextHp[LIndex]);
    if FModDepthFrames[LIndex] > 0.0 then
    begin
      LNextCos := FModCos[LIndex] * FModCosInc[LIndex] - FModSin[LIndex] * FModSinInc[LIndex];
      LNextSin := FModSin[LIndex] * FModCosInc[LIndex] + FModCos[LIndex] * FModSinInc[LIndex];
      FModCos[LIndex] := LNextCos;
      FModSin[LIndex] := LNextSin;
    end;
  end;
  Inc(FModRenormCounter);
  if FModRenormCounter >= 1024 then
  begin
    FModRenormCounter := 0;
    for LIndex := 0 to FdnReverbLineCount - 1 do
      if FModDepthFrames[LIndex] > 0.0 then
      begin
        LInvMag := 1.0 / Sqrt(Max(1e-18, FModCos[LIndex] * FModCos[LIndex] + FModSin[LIndex] * FModSin[LIndex]));
        FModCos[LIndex] := FModCos[LIndex] * LInvMag;
        FModSin[LIndex] := FModSin[LIndex] * LInvMag;
      end;
  end;
  Inc(FFrame);

  if (ALeft <> 0.0) or (ARight <> 0.0) or (LMaxAbs > 1e-22) or (Abs(LOutL) > 1e-22) or (Abs(LOutR) > 1e-22) then
  begin
    FActive := True;
    FQuietFrames := 0;
  end
  else
  begin
    Inc(FQuietFrames);
    if FQuietFrames > FMaxDelaySpan + 128 then
    begin
      FActive := False;
      FQuietFrames := 0;
    end;
  end;

  AOutputLeft := LOutL;
  AOutputRight := LOutR;
end;

function TFdnReverbEffect.FrameCost: Integer;
begin
  Result := 48;
end;

end.
