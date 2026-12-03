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
unit pythian.source.unison;

{$mode delphi}
{$H+}

interface

uses
  pythian.source,
  pythian.oscillator;

const
  UnisonSourceVersion = 1;
  MaximumUnisonVoices = 7;

type
  TUnisonSettings = record
    Shape: TWaveShape;
    { Number of stacked PolyBLEP oscillator voices (1..7). }
    Voices: Integer;
    { Total detune span in cents across the voice stack (0..100). }
    DetuneCents: Double;
    { Stereo panorama spread across detuned voices (0 = mono, 1 = wide stereo). }
    StereoSpread: Double;
  end;

  { Multi-voice detuned stereo PolyBLEP unison oscillator (Supersaw / thick
    analog pad & lead engine). Produces native 2-channel stereo with
    deterministic seeded per-voice phase randomization and RMS normalization. }
  TUnisonSourceFactory = class(TAudioSourceFactory)
  strict private
    FSettings: TUnisonSettings;
  public
    constructor Create(const ASettings: TUnisonSettings);
    function CreateSource(const ASampleRate: Integer; const ASeed: Cardinal): TAudioSource; override;
    procedure ValidateRange(const AMinimumHz, AMaximumHz: Double;
      const ASampleRate: Integer); override;
    function FrameCost(const ASampleRate: Integer): Integer; override;
    function Channels: Integer; override;
    property Settings: TUnisonSettings read FSettings;
  end;

function DefaultUnisonSettings: TUnisonSettings;
procedure ValidateUnisonSettings(const ASettings: TUnisonSettings);

implementation

uses
  Math,
  pythian.audio;

type
  TUnisonSource = class(TAudioSource)
  private
    FSampleRate: Integer;
    FSeed: Cardinal;
    FSettings: TUnisonSettings;
    FPhases: array of Double;
    FRatios: array of Double;
    FLeftGains: array of Double;
    FRightGains: array of Double;
    FDriftPhases: array of Double;
    FDriftSteps: array of Double;
    FUseDrift: Boolean;
    FNormGain: Double;
    procedure InitVoices;
  public
    constructor Create(const ASampleRate: Integer; const ASeed: Cardinal;
      const ASettings: TUnisonSettings);
    procedure Reset; override;
    function ReadFrame(const AFrequencyHz: Double; out ALeft, ARight: Double): Boolean; override;
  end;

function DefaultUnisonSettings: TUnisonSettings;
begin
  Result.Shape := wsSaw;
  Result.Voices := 5;
  Result.DetuneCents := 18.0;
  Result.StereoSpread := 0.75;
end;

procedure ValidateUnisonSettings(const ASettings: TUnisonSettings);
begin
  if not (ASettings.Shape in [wsSine, wsTriangle, wsSaw, wsSquare]) then
    raise EAudio.Create('Unison oscillator requires sine, triangle, saw, or square shape');
  RequireFinite(ASettings.DetuneCents, 'Unison detune cents');
  RequireFinite(ASettings.StereoSpread, 'Unison stereo spread');
  if (ASettings.Voices < 1) or (ASettings.Voices > MaximumUnisonVoices) then
    raise EAudio.Create('Unison voice count must be 1..7');
  if (ASettings.DetuneCents < 0) or (ASettings.DetuneCents > 100) then
    raise EAudio.Create('Unison detune cents must be 0..100');
  if (ASettings.StereoSpread < 0) or (ASettings.StereoSpread > 1) then
    raise EAudio.Create('Unison stereo spread must be 0..1');
end;

function PolyBlep(const APhase, AStep: Double): Double; inline;
var
  T: Double;
begin
  if AStep <= 0 then
    Exit(0);
  if APhase < AStep then
  begin
    T := APhase / AStep;
    Exit(T + T - T * T - 1.0);
  end;
  if APhase > 1.0 - AStep then
  begin
    T := (APhase - 1.0) / AStep;
    Exit(T * T + T + T + 1.0);
  end;
  Result := 0;
end;

{ Two-sample polynomial ramp residual (PolyBLAMP) for triangle corners,
  matching pythian.oscillator.RampResidual. }
function PolyBlamp(const APhase, AStep: Double): Double; inline;
var
  LX: Double;
begin
  if AStep <= 0 then
    Exit(0);
  if APhase < AStep then
  begin
    LX := 1.0 - APhase / AStep;
    Exit(AStep * LX * LX * LX / 3.0);
  end;
  if APhase > 1.0 - AStep then
  begin
    LX := 1.0 + (APhase - 1.0) / AStep;
    Exit(AStep * LX * LX * LX / 3.0);
  end;
  Result := 0;
end;

function NextSeedUnit(var AState: Cardinal): Double; inline;
begin
  if AState = 0 then
    AState := $85EBCA6B;
  AState := AState xor (AState shl 13);
  AState := AState xor (AState shr 17);
  AState := AState xor (AState shl 5);
  Result := AState / 4294967296.0;
end;

constructor TUnisonSource.Create(const ASampleRate: Integer; const ASeed: Cardinal;
  const ASettings: TUnisonSettings);
begin
  inherited Create;
  FSampleRate := ASampleRate;
  FSeed := ASeed;
  FSettings := ASettings;
  SetLength(FPhases, FSettings.Voices);
  SetLength(FRatios, FSettings.Voices);
  SetLength(FLeftGains, FSettings.Voices);
  SetLength(FRightGains, FSettings.Voices);
  SetLength(FDriftPhases, FSettings.Voices);
  SetLength(FDriftSteps, FSettings.Voices);
  FUseDrift := (FSettings.Voices >= 2) and (FSettings.DetuneCents > 0);
  FNormGain := 1.0 / Sqrt(FSettings.Voices);
  InitVoices;
end;

procedure TUnisonSource.InitVoices;
var
  I, N: Integer;
  LPos, LDetunePos, LCents, LPan, LDriftHz: Double;
  LState: Cardinal;
begin
  N := FSettings.Voices;
  LState := FSeed xor $27D4EB2D;
  for I := 0 to N - 1 do
  begin
    if N = 1 then
      LPos := 0
    else
      LPos := (2.0 * I / (N - 1)) - 1.0; // -1..+1 symmetric spread
    // Non-linear JP-8000-style detune distribution: clustered warm core + wider outer wings
    if LPos < 0 then
      LDetunePos := -(0.55 * Abs(LPos) + 0.45 * Sqr(LPos))
    else
      LDetunePos := 0.55 * LPos + 0.45 * Sqr(LPos);
    LCents := LDetunePos * (FSettings.DetuneCents * 0.5);
    FRatios[I] := Power(2.0, LCents / 1200.0);
    // Alternate left/right pan polarity so inner and outer voices balance in stereo
    if (I mod 2) = 0 then
      LPan := LPos * FSettings.StereoSpread
    else
      LPan := -LPos * FSettings.StereoSpread;
    FLeftGains[I] := Cos((LPan + 1.0) * Pi * 0.25) * FNormGain;
    FRightGains[I] := Sin((LPan + 1.0) * Pi * 0.25) * FNormGain;
    // Deterministic phase spread avoids harsh transient phase stacking on chords
    if N = 1 then
      FPhases[I] := 0
    else
      FPhases[I] := NextSeedUnit(LState);
    // Subtle deterministic seeded per-voice slow analog VCO drift (0.25..0.85 Hz)
    LDriftHz := 0.25 + 0.60 * NextSeedUnit(LState);
    FDriftSteps[I] := LDriftHz / FSampleRate;
    FDriftPhases[I] := NextSeedUnit(LState);
  end;
end;

procedure TUnisonSource.Reset;
begin
  InitVoices;
end;

function TUnisonSource.ReadFrame(const AFrequencyHz: Double; out ALeft, ARight: Double): Boolean;
const
  CCentsToLn = 0.0005776226504666211; // Ln(2) / 1200
var
  I: Integer;
  LFreq, LStep, LPhase, LSample, LHalf, LPeakPhase, LTroughPhase: Double;
  LDriftRad, LDriftPhase: Double;
begin
  RequireFinite(AFrequencyHz, 'Unison frequency');
  ALeft := 0;
  ARight := 0;
  if AFrequencyHz <= 0 then
    Exit(True);

  for I := 0 to High(FPhases) do
  begin
    LFreq := AFrequencyHz * FRatios[I];
    if FUseDrift then
    begin
      LDriftPhase := FDriftPhases[I];
      // ±1.8 cents smooth organic analog VCO drift per voice
      LDriftRad := (1.8 * Sin(2.0 * Pi * LDriftPhase)) * CCentsToLn;
      LFreq := LFreq * (1.0 + LDriftRad + 0.5 * LDriftRad * LDriftRad);
      LDriftPhase := LDriftPhase + FDriftSteps[I];
      if LDriftPhase >= 1.0 then
        LDriftPhase := LDriftPhase - 1.0;
      FDriftPhases[I] := LDriftPhase;
    end;
    LStep := LFreq / FSampleRate;
    if LStep >= 0.495 then
      LStep := 0.495;
    LPhase := FPhases[I];
    case FSettings.Shape of
      wsSine:
        LSample := Sin(2.0 * Pi * LPhase);
      wsTriangle:
        begin
          if LPhase < 0.25 then
            LSample := 4.0 * LPhase
          else if LPhase < 0.75 then
            LSample := 2.0 - 4.0 * LPhase
          else
            LSample := -4.0 + 4.0 * LPhase;
          // PolyBLAMP corner anti-aliasing at peak (0.25) and trough (0.75)
          LPeakPhase := LPhase - 0.25;
          if LPeakPhase < 0 then
            LPeakPhase := LPeakPhase + 1.0;
          LTroughPhase := LPhase + 0.25;
          if LTroughPhase >= 1.0 then
            LTroughPhase := LTroughPhase - 1.0;
          LSample := LSample + 4.0 * (PolyBlamp(LTroughPhase, LStep) -
            PolyBlamp(LPeakPhase, LStep));
        end;
      wsSaw:
        LSample := (2.0 * LPhase - 1.0) - PolyBlep(LPhase, LStep);
      wsSquare:
        begin
          if LPhase < 0.5 then
            LSample := 1.0
          else
            LSample := -1.0;
          LHalf := LPhase + 0.5;
          if LHalf >= 1.0 then
            LHalf := LHalf - 1.0;
          LSample := LSample + PolyBlep(LPhase, LStep) - PolyBlep(LHalf, LStep);
        end;
    else
      LSample := 0;
    end;
    ALeft := ALeft + LSample * FLeftGains[I];
    ARight := ARight + LSample * FRightGains[I];
    LPhase := LPhase + LStep;
    if LPhase >= 1.0 then
      LPhase := LPhase - 1.0;
    FPhases[I] := LPhase;
  end;
  Result := True;
end;

constructor TUnisonSourceFactory.Create(const ASettings: TUnisonSettings);
begin
  inherited Create;
  ValidateUnisonSettings(ASettings);
  FSettings := ASettings;
end;

procedure TUnisonSourceFactory.ValidateRange(const AMinimumHz, AMaximumHz: Double;
  const ASampleRate: Integer);
var
  LMaxRatio: Double;
begin
  inherited ValidateRange(AMinimumHz, AMaximumHz, ASampleRate);
  LMaxRatio := Power(2.0, (FSettings.DetuneCents * 0.5) / 1200.0);
  if AMaximumHz * LMaxRatio >= ASampleRate * 0.5 then
    raise EAudio.Create('Detuned unison upper voice reaches Nyquist');
end;

function TUnisonSourceFactory.CreateSource(const ASampleRate: Integer;
  const ASeed: Cardinal): TAudioSource;
begin
  ValidateAudioFormat(ASampleRate, 2);
  Result := TUnisonSource.Create(ASampleRate, ASeed, FSettings);
end;

function TUnisonSourceFactory.FrameCost(const ASampleRate: Integer): Integer;
begin
  ValidateAudioFormat(ASampleRate, 2);
  Result := FSettings.Voices * 2;
end;

function TUnisonSourceFactory.Channels: Integer;
begin
  Result := 2;
end;

end.
