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
unit pythian.svf;

{$mode delphi}
{$H+}

interface

uses
  pythian.audio;

const
  SvfContractVersion = 1;
  MinimumSvfQ = 0.5;
  MaximumSvfQ = 20.0;
  MinimumLadderDrive = 0.2;
  MaximumLadderDrive = 8.0;

type
  TSvfKind = (svfLowPass, svfHighPass, svfBandPass, svfNotch, svfPeak, svfAllPass);

  TSvfSettings = record
    Kind: TSvfKind;
    CutoffHz: Double;
    ResonanceQ: Double;
  end;

  { Zero-Delay Feedback Topology-Preserving Transform State-Variable Filter
    (Cytomic / trapezoidal integrator form). Unconditionally stable under
    audio-rate cutoff and resonance modulation across FPC and pas2js. }
  TSvfFilter = class
  private
    FSampleRate: Integer;
    FChannels: Integer;
    FSettings: TSvfSettings;
    FG: Double;
    FK: Double;
    FA1: Double;
    FA2: Double;
    FA3: Double;
    FIc1: array[0..1] of Double;
    FIc2: array[0..1] of Double;
    procedure UpdateCoefficients;
    function ProcessChannel(const AChannel: Integer; const AInput: Double): Double;
  public
    constructor Create(const ASampleRate: Integer; const ASettings: TSvfSettings;
      const AChannels: Integer = 1);
    procedure Reset;
    procedure SetSettings(const ASettings: TSvfSettings);
    procedure SetCutoff(const ACutoffHz: Double);
    procedure SetResonanceQ(const AResonanceQ: Double);
    function Process(const AInput: Double): Double;
    procedure ProcessStereo(const ALeft, ARight: Double;
      out AOutputLeft, AOutputRight: Double);
    property SampleRate: Integer read FSampleRate;
    property Channels: Integer read FChannels;
    property Settings: TSvfSettings read FSettings;
  end;

  TLadderSettings = record
    CutoffHz: Double;
    { Normalized resonance 0..0.98 (approaches self-oscillation near 0.98). }
    Resonance: Double;
    { Soft saturation drive 0.2..8.0 (1.0 is clean unity drive). }
    Drive: Double;
  end;

  { 4-pole (24 dB/oct) resonant low-pass ladder filter with soft tanh
    saturation and 2x internal oversampling for crisp high-frequency tracking
    and guaranteed stability under fast envelope/LFO sweeps. }
  TLadderFilter = class
  private
    FSampleRate: Integer;
    FChannels: Integer;
    FSettings: TLadderSettings;
    FG: Double;
    FResonanceGain: Double;
    FStage: array[0..1, 0..3] of Double;
    procedure UpdateCoefficients;
    function ProcessSubSample(const AChannel: Integer; const AInput: Double): Double;
    function ProcessChannel(const AChannel: Integer; const AInput: Double): Double;
  public
    constructor Create(const ASampleRate: Integer; const ASettings: TLadderSettings;
      const AChannels: Integer = 1);
    procedure Reset;
    procedure SetSettings(const ASettings: TLadderSettings);
    procedure SetCutoff(const ACutoffHz: Double);
    procedure SetResonance(const AResonance: Double);
    procedure SetDrive(const ADrive: Double);
    function Process(const AInput: Double): Double;
    procedure ProcessStereo(const ALeft, ARight: Double;
      out AOutputLeft, AOutputRight: Double);
    property SampleRate: Integer read FSampleRate;
    property Channels: Integer read FChannels;
    property Settings: TLadderSettings read FSettings;
  end;

function DefaultSvfSettings: TSvfSettings;
function DefaultLadderSettings: TLadderSettings;
procedure ValidateSvfSettings(const ASampleRate: Integer; const ASettings: TSvfSettings);
procedure ValidateLadderSettings(const ASampleRate: Integer; const ASettings: TLadderSettings);

implementation

uses
  Math;

function PortableTan(const X: Double): Double; inline;
begin
  Result := Sin(X) / Cos(X);
end;

function FastTanh(const X: Double): Double; inline;
var
  LExp: Double;
begin
  if X >= 10.0 then
    Exit(1.0);
  if X <= -10.0 then
    Exit(-1.0);
  LExp := Exp(2.0 * X);
  Result := (LExp - 1.0) / (LExp + 1.0);
end;

function DefaultSvfSettings: TSvfSettings;
begin
  Result.Kind := svfLowPass;
  Result.CutoffHz := 1800.0;
  Result.ResonanceQ := Sqrt(0.5);
end;

function DefaultLadderSettings: TLadderSettings;
begin
  Result.CutoffHz := 1600.0;
  Result.Resonance := 0.25;
  Result.Drive := 1.25;
end;

procedure ValidateSvfSettings(const ASampleRate: Integer; const ASettings: TSvfSettings);
begin
  ValidateAudioFormat(ASampleRate, 1);
  if not (ASettings.Kind in [Low(TSvfKind)..High(TSvfKind)]) then
    raise EAudio.Create('Unsupported SVF filter kind');
  RequireFinite(ASettings.CutoffHz, 'SVF cutoff');
  RequireFinite(ASettings.ResonanceQ, 'SVF resonance Q');
  if (ASettings.CutoffHz <= 0) or (ASettings.CutoffHz >= ASampleRate * 0.49) then
    raise EAudio.Create('SVF cutoff must be positive and below 0.49 * SampleRate');
  if (ASettings.ResonanceQ < MinimumSvfQ) or (ASettings.ResonanceQ > MaximumSvfQ) then
    raise EAudio.Create('SVF resonance Q must be between 0.5 and 20');
end;

procedure ValidateLadderSettings(const ASampleRate: Integer; const ASettings: TLadderSettings);
begin
  ValidateAudioFormat(ASampleRate, 1);
  RequireFinite(ASettings.CutoffHz, 'Ladder cutoff');
  RequireFinite(ASettings.Resonance, 'Ladder resonance');
  RequireFinite(ASettings.Drive, 'Ladder drive');
  if (ASettings.CutoffHz <= 0) or (ASettings.CutoffHz >= ASampleRate * 0.49) then
    raise EAudio.Create('Ladder cutoff must be positive and below 0.49 * SampleRate');
  if (ASettings.Resonance < 0) or (ASettings.Resonance > 0.98) then
    raise EAudio.Create('Ladder resonance must be between 0 and 0.98');
  if (ASettings.Drive < MinimumLadderDrive) or (ASettings.Drive > MaximumLadderDrive) then
    raise EAudio.Create('Ladder drive must be between 0.2 and 8.0');
end;

constructor TSvfFilter.Create(const ASampleRate: Integer; const ASettings: TSvfSettings;
  const AChannels: Integer);
begin
  inherited Create;
  ValidateAudioFormat(ASampleRate, AChannels);
  if not (AChannels in [1, 2]) then
    raise EAudio.Create('SVF supports mono or stereo');
  ValidateSvfSettings(ASampleRate, ASettings);
  FSampleRate := ASampleRate;
  FChannels := AChannels;
  FSettings := ASettings;
  UpdateCoefficients;
  Reset;
end;

procedure TSvfFilter.Reset;
begin
  FIc1[0] := 0;
  FIc1[1] := 0;
  FIc2[0] := 0;
  FIc2[1] := 0;
end;

procedure TSvfFilter.UpdateCoefficients;
var
  LClamped: Double;
begin
  LClamped := Min(FSettings.CutoffHz, FSampleRate * 0.485);
  FG := PortableTan(Pi * LClamped / FSampleRate);
  FK := 1.0 / FSettings.ResonanceQ;
  FA1 := 1.0 / (1.0 + FG * (FG + FK));
  FA2 := FG * FA1;
  FA3 := FG * FA2;
end;

procedure TSvfFilter.SetSettings(const ASettings: TSvfSettings);
begin
  ValidateSvfSettings(FSampleRate, ASettings);
  FSettings := ASettings;
  UpdateCoefficients;
end;

procedure TSvfFilter.SetCutoff(const ACutoffHz: Double);
var
  LNext: TSvfSettings;
begin
  LNext := FSettings;
  LNext.CutoffHz := ACutoffHz;
  SetSettings(LNext);
end;

procedure TSvfFilter.SetResonanceQ(const AResonanceQ: Double);
var
  LNext: TSvfSettings;
begin
  LNext := FSettings;
  LNext.ResonanceQ := AResonanceQ;
  SetSettings(LNext);
end;

function TSvfFilter.ProcessChannel(const AChannel: Integer; const AInput: Double): Double;
var
  LV3, LV1, LV2: Double;
begin
  RequireFinite(AInput, 'SVF input');
  LV3 := AInput - FIc2[AChannel];
  LV1 := FA1 * FIc1[AChannel] + FA2 * LV3;
  LV2 := FIc2[AChannel] + FA2 * FIc1[AChannel] + FA3 * LV3;
  FIc1[AChannel] := 2.0 * LV1 - FIc1[AChannel];
  FIc2[AChannel] := 2.0 * LV2 - FIc2[AChannel];
  // Flush subnormals to zero for predictable native/JS behavior
  if Abs(FIc1[AChannel]) < 1e-24 then FIc1[AChannel] := 0;
  if Abs(FIc2[AChannel]) < 1e-24 then FIc2[AChannel] := 0;
  case FSettings.Kind of
    svfLowPass: Result := LV2;
    svfBandPass: Result := LV1;
    svfHighPass: Result := AInput - FK * LV1 - LV2;
    svfNotch: Result := AInput - FK * LV1;
    svfPeak: Result := AInput - FK * LV1 - 2.0 * LV2;
    svfAllPass: Result := AInput - 2.0 * FK * LV1;
  else
    Result := LV2;
  end;
end;

function TSvfFilter.Process(const AInput: Double): Double;
begin
  Result := ProcessChannel(0, AInput);
end;

procedure TSvfFilter.ProcessStereo(const ALeft, ARight: Double;
  out AOutputLeft, AOutputRight: Double);
begin
  if FChannels <> 2 then
    raise EAudio.Create('Stereo SVF processing requires a two-channel instance');
  AOutputLeft := ProcessChannel(0, ALeft);
  AOutputRight := ProcessChannel(1, ARight);
end;

constructor TLadderFilter.Create(const ASampleRate: Integer; const ASettings: TLadderSettings;
  const AChannels: Integer);
begin
  inherited Create;
  ValidateAudioFormat(ASampleRate, AChannels);
  if not (AChannels in [1, 2]) then
    raise EAudio.Create('Ladder filter supports mono or stereo');
  ValidateLadderSettings(ASampleRate, ASettings);
  FSampleRate := ASampleRate;
  FChannels := AChannels;
  FSettings := ASettings;
  UpdateCoefficients;
  Reset;
end;

procedure TLadderFilter.Reset;
var
  C, S: Integer;
begin
  for C := 0 to 1 do
    for S := 0 to 3 do
      FStage[C, S] := 0;
end;

procedure TLadderFilter.UpdateCoefficients;
var
  LClamped: Double;
  LW: Double;
begin
  // 2x oversampled rate for accurate cutoff tracking & unconditional stability
  LClamped := Min(FSettings.CutoffHz, FSampleRate * 0.45);
  LW := PortableTan(Pi * LClamped / (FSampleRate * 2.0));
  FG := LW / (1.0 + LW);
  // Classical 4-pole feedback limit is 4.0; cap at 3.88 for musical self-oscillation
  FResonanceGain := FSettings.Resonance * 3.88;
end;

procedure TLadderFilter.SetSettings(const ASettings: TLadderSettings);
begin
  ValidateLadderSettings(FSampleRate, ASettings);
  FSettings := ASettings;
  UpdateCoefficients;
end;

procedure TLadderFilter.SetCutoff(const ACutoffHz: Double);
var
  LNext: TLadderSettings;
begin
  LNext := FSettings;
  LNext.CutoffHz := ACutoffHz;
  SetSettings(LNext);
end;

procedure TLadderFilter.SetResonance(const AResonance: Double);
var
  LNext: TLadderSettings;
begin
  LNext := FSettings;
  LNext.Resonance := AResonance;
  SetSettings(LNext);
end;

procedure TLadderFilter.SetDrive(const ADrive: Double);
var
  LNext: TLadderSettings;
begin
  LNext := FSettings;
  LNext.Drive := ADrive;
  SetSettings(LNext);
end;

function TLadderFilter.ProcessSubSample(const AChannel: Integer; const AInput: Double): Double;
var
  LFeedback, LX, LY0, LY1, LY2, LY3: Double;
  LComp: Double;
begin
  // Mild bass-loss compensation so resonant bass stays thick and punchy
  LComp := 1.0 + 0.45 * FSettings.Resonance;
  LFeedback := FStage[AChannel, 3];
  LX := FastTanh(FSettings.Drive * (AInput * LComp - FResonanceGain * LFeedback));

  // Four cascaded one-pole TPT nonlinear stages
  LY0 := FStage[AChannel, 0] + FG * (LX - FastTanh(FStage[AChannel, 0]));
  FStage[AChannel, 0] := LY0;
  LY1 := FStage[AChannel, 1] + FG * (FastTanh(LY0) - FastTanh(FStage[AChannel, 1]));
  FStage[AChannel, 1] := LY1;
  LY2 := FStage[AChannel, 2] + FG * (FastTanh(LY1) - FastTanh(FStage[AChannel, 2]));
  FStage[AChannel, 2] := LY2;
  LY3 := FStage[AChannel, 3] + FG * (FastTanh(LY2) - FastTanh(FStage[AChannel, 3]));
  FStage[AChannel, 3] := LY3;

  if Abs(FStage[AChannel, 0]) < 1e-24 then FStage[AChannel, 0] := 0;
  if Abs(FStage[AChannel, 1]) < 1e-24 then FStage[AChannel, 1] := 0;
  if Abs(FStage[AChannel, 2]) < 1e-24 then FStage[AChannel, 2] := 0;
  if Abs(FStage[AChannel, 3]) < 1e-24 then FStage[AChannel, 3] := 0;

  Result := LY3 / Max(0.75, FastTanh(FSettings.Drive));
end;

function TLadderFilter.ProcessChannel(const AChannel: Integer; const AInput: Double): Double;
var
  LA, LB: Double;
begin
  RequireFinite(AInput, 'Ladder input');
  LA := ProcessSubSample(AChannel, AInput);
  LB := ProcessSubSample(AChannel, AInput);
  Result := 0.5 * (LA + LB);
end;

function TLadderFilter.Process(const AInput: Double): Double;
begin
  Result := ProcessChannel(0, AInput);
end;

procedure TLadderFilter.ProcessStereo(const ALeft, ARight: Double;
  out AOutputLeft, AOutputRight: Double);
begin
  if FChannels <> 2 then
    raise EAudio.Create('Stereo ladder processing requires a two-channel instance');
  AOutputLeft := ProcessChannel(0, ALeft);
  AOutputRight := ProcessChannel(1, ARight);
end;

end.
