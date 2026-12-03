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
unit pythian.percussion;

{$mode delphi}
{$H+}

interface

uses
  pythian.synth,
  pythian.instrument,
  pythian.automation,
  pythian.source;

type
  TPercussionKind = (pkKick, pkSnare, pkClosedHat, pkOpenHat, pkClap,
    pkTom, pkRim, pkRide);
  TPercussionCharacter = (pcStandard, pcRichStudio, pcLiveRock);
  TPercussionSettings = record
    Kind: TPercussionKind;
    Gain: Double;
    Pan: Double;
    GateSeconds: Double;
    ReleaseSeconds: Double;
    ToneHz: Double;
    CutoffHz: Double;
    Character: TPercussionCharacter;
  end;

  { Big Boss: primary percussion recipes. Standard character stays source-free
    on core oscillators/noise; studio and live-rock kits layer acoustic modal,
    membrane and beater physics via core TAudioSourceFactory contracts.
    Owns its curves, factories and instrument. Keep this definition alive
    through planning and player construction; playing tones clone curves and
    envelopes. }
  TPercussionInstrument = class
  private
    FRate: Integer;
    FSettings: TPercussionSettings;
    FInstrument: TInstrument;
    FCurves: array of TAutomationCurve;
    FFactories: array of TAudioSourceFactory;
  public
    constructor Create(const ASampleRate: Integer; const ASettings: TPercussionSettings);
    destructor Destroy; override;
    function PlanHit(const AStartFrame: Int64; const AVelocity: Integer;
      const ASeed: Cardinal): TFrameTones;
    function CopySettings: TPercussionSettings;
    property SampleRate: Integer read FRate;
    { Borrowed primary recipe, including its owned automation curves. Keep this
      percussion instrument alive through every stream using the recipe. }
    property Instrument: TInstrument read FInstrument;
  end;

function DefaultPercussionSettings(const AKind: TPercussionKind;
  const ASampleRate: Integer): TPercussionSettings;
{ Explicit GM channel-10 note keys for export/zone selection, never harmonic
  pitch-class membership. Physical oscillator frequency is independent. }
function PercussionKey(const AKind: TPercussionKind): Integer;

implementation

uses
  Math,
  pythian.audio,
  pythian.time,
  pythian.oscillator,
  pythian.filter,
  pythian.biquad;

function MixSeed32(const ASeed, ASalt: Cardinal): Cardinal; inline;
var
  LX: Cardinal;
begin
  LX := ASeed xor ASalt;
  if LX = 0 then
    LX := $9E3779B9;
  LX := LX xor (LX shl 13);
  LX := LX xor (LX shr 17);
  LX := LX xor (LX shl 5);
  LX := LX xor (LX shl 7);
  LX := LX xor (LX shr 11);
  Result := LX;
end;

function SeedJitterUnit(const ASeed, ASalt: Cardinal): Double; inline;
begin
  Result := (MixSeed32(ASeed, ASalt) / 2147483647.5) - 1.0;
end;

function DrumFastTanh(const X: Double): Double; inline;
var
  LExp: Double;
begin
  if X >= 8.0 then Exit(1.0);
  if X <= -8.0 then Exit(-1.0);
  LExp := Exp(2.0 * X);
  Result := (LExp - 1.0) / (LExp + 1.0);
end;

function ClampVoiceGain(const AGain: Double): Double; inline;
begin
  if AGain < 0.0 then Result := 0.0
  else if AGain > 1.0 then Result := 1.0
  else Result := AGain;
end;

type
  { Deterministic per-hit micro-variation (+/-1.2% frequency & cutoff jitter from
    ASeed) for pcLiveRock / pcRichStudio, applied uniformly across both PlanHit
    and TInstrumentMusicStream (which calls FInstrument.PlanNote directly). }
  TPercussionHitInstrument = class(TInstrument)
  private
    FApplyJitter: Boolean;
  public
    constructor CreateWithJitter(const AZones: TInstrumentZones; const AApplyJitter: Boolean);
    function PlanNote(const AKey, AVelocity, ASampleRate: Integer;
      const AStartFrame, AGateFrames: Int64; const ASeed: Cardinal): TFrameTones; override;
  end;

  { Two-stage exponential pitch-drop kick/shell oscillator with warm drive and
    deterministic per-hit seed micro-variation. }
  TPercussionKickBodySource = class(TAudioSource)
  private
    FSampleRate: Integer;
    FSeed: Cardinal;
    FStartHz: Double;
    FMidHz: Double;
    FEndHz: Double;
    FMidFrames: Integer;
    FEndFrames: Integer;
    FDrive: Double;
    FDriveNorm: Double;
    FPhase: Double;
    FCurrentHz: Double;
    FStep1: Double;
    FStep2: Double;
    FFrame: Integer;
  public
    constructor Create(const ASampleRate: Integer; const ASeed: Cardinal;
      const AStartHz, AMidHz, AEndHz, AMidSec, AEndSec, ADrive: Double);
    procedure Reset; override;
    function ReadFrame(const AFrequencyHz: Double; out ALeft, ARight: Double): Boolean; override;
  end;

  TPercussionKickBodyFactory = class(TAudioSourceFactory)
  private
    FStartHz, FMidHz, FEndHz, FMidSec, FEndSec, FDrive: Double;
  public
    constructor Create(const AStartHz, AMidHz, AEndHz, AMidSec, AEndSec, ADrive: Double);
    function CreateSource(const ASampleRate: Integer; const ASeed: Cardinal): TAudioSource; override;
    procedure ValidateRange(const AMinimumHz, AMaximumHz: Double; const ASampleRate: Integer); override;
    function FrameCost(const ASampleRate: Integer): Integer; override;
    function Channels: Integer; override;
  end;

  { Acoustic snare dual-mode circular membrane (1.0x fundamental + 1.59x Bessel
    overtone) + sharp 2 ms resonant stick/rim attack pop (1.8..2.5 kHz). }
  TPercussionSnareMembraneSource = class(TAudioSource)
  private
    FSampleRate: Integer;
    FSeed: Cardinal;
    FToneHz: Double;
    FStickHz: Double;
    FStickGain: Double;
    FOvertoneGain: Double;
    FPhase0: Double;
    FPhase1: Double;
    FPhaseStick: Double;
    FFreq0: Double;
    FFreq1: Double;
    FEndHz0: Double;
    FEndHz1: Double;
    FStep0: Double;
    FStep1: Double;
    FDropFrames0: Integer;
    FDropFrames1: Integer;
    FOvertoneEnv: Double;
    FOvertoneDecay: Double;
    FStickEnv: Double;
    FStickDecay: Double;
    FFrame: Integer;
  public
    constructor Create(const ASampleRate: Integer; const ASeed: Cardinal;
      const AToneHz, AStickHz, AStickGain, AOvertoneGain: Double);
    procedure Reset; override;
    function ReadFrame(const AFrequencyHz: Double; out ALeft, ARight: Double): Boolean; override;
  end;

  TPercussionSnareMembraneFactory = class(TAudioSourceFactory)
  private
    FToneHz, FStickHz, FStickGain, FOvertoneGain: Double;
  public
    constructor Create(const AToneHz, AStickHz, AStickGain, AOvertoneGain: Double);
    function CreateSource(const ASampleRate: Integer; const ASeed: Cardinal): TAudioSource; override;
    procedure ValidateRange(const AMinimumHz, AMaximumHz: Double; const ASampleRate: Integer); override;
    function FrameCost(const ASampleRate: Integer): Integer; override;
    function Channels: Integer; override;
  end;

  { 6-oscillator inharmonic hammered bronze cymbal modal cluster across
    1.4..11.5 kHz (cleanly band-limited below Nyquist) with bronze shimmer. }
  TPercussionBronzeModalSource = class(TAudioSource)
  private
    FSampleRate: Integer;
    FSeed: Cardinal;
    FBaseHz: Double;
    FPhases: array[0..5] of Double;
    FSteps: array[0..5] of Double;
    FWeights: array[0..5] of Double;
    FActive: array[0..5] of Boolean;
    FNormGain: Double;
    FPrevSum: Double;
  public
    constructor Create(const ASampleRate: Integer; const ASeed: Cardinal;
      const ABaseHz: Double);
    procedure Reset; override;
    function ReadFrame(const AFrequencyHz: Double; out ALeft, ARight: Double): Boolean; override;
  end;

  TPercussionBronzeModalFactory = class(TAudioSourceFactory)
  private
    FBaseHz: Double;
  public
    constructor Create(const ABaseHz: Double);
    function CreateSource(const ASampleRate: Integer; const ASeed: Cardinal): TAudioSource; override;
    procedure ValidateRange(const AMinimumHz, AMaximumHz: Double; const ASampleRate: Integer); override;
    function FrameCost(const ASampleRate: Integer): Integer; override;
    function Channels: Integer; override;
  end;

constructor TPercussionHitInstrument.CreateWithJitter(const AZones: TInstrumentZones;
  const AApplyJitter: Boolean);
begin
  inherited Create(AZones);
  FApplyJitter := AApplyJitter;
end;

function TPercussionHitInstrument.PlanNote(const AKey, AVelocity, ASampleRate: Integer;
  const AStartFrame, AGateFrames: Int64; const ASeed: Cardinal): TFrameTones;
var
  I: Integer;
  LFreqMult, LCutMult, LMaxHz: Double;
begin
  Result := inherited PlanNote(AKey, AVelocity, ASampleRate, AStartFrame, AGateFrames, ASeed);
  if FApplyJitter then
  begin
    { Deterministic +/-1.2% per-hit frequency and filter cutoff micro-variation }
    LFreqMult := 1.0 + 0.012 * SeedJitterUnit(ASeed, $9E3779B9);
    LCutMult := 1.0 + 0.012 * SeedJitterUnit(ASeed, $85EBCA6B);
    LMaxHz := ASampleRate * 0.44;
    for I := 0 to High(Result) do
    begin
      if Result[I].FrequencyHz > 0 then
        Result[I].FrequencyHz := Min(LMaxHz, Result[I].FrequencyHz * LFreqMult);
      Result[I].Voice.CutoffHz := Min(LMaxHz,
        Max(20.0, Result[I].Voice.CutoffHz * LCutMult));
      ValidateFrameTone(Result[I], ASampleRate);
    end;
  end;
end;

constructor TPercussionKickBodySource.Create(const ASampleRate: Integer;
  const ASeed: Cardinal; const AStartHz, AMidHz, AEndHz, AMidSec, AEndSec, ADrive: Double);
begin
  inherited Create;
  FSampleRate := ASampleRate;
  FSeed := ASeed;
  FStartHz := AStartHz;
  FMidHz := AMidHz;
  FEndHz := AEndHz;
  FMidFrames := Max(1, Round(ASampleRate * AMidSec));
  FEndFrames := Max(FMidFrames + 1, Round(ASampleRate * AEndSec));
  FDrive := Max(1.0, ADrive);
  FDriveNorm := DrumFastTanh(FDrive);
  if FDriveNorm < 0.1 then FDriveNorm := 1.0;
  Reset;
end;

procedure TPercussionKickBodySource.Reset;
var
  LJitter, LMaxHz, LStart, LMid, LEnd: Double;
begin
  LJitter := 1.0 + 0.012 * SeedJitterUnit(FSeed, $1B873593);
  LMaxHz := FSampleRate * 0.42;
  LStart := Min(LMaxHz, Max(20.0, FStartHz * LJitter));
  LMid := Min(LMaxHz, Max(20.0, FMidHz * LJitter));
  LEnd := Min(LMaxHz, Max(20.0, FEndHz * LJitter));
  FCurrentHz := LStart;
  FStep1 := Power(LMid / LStart, 1.0 / FMidFrames);
  FStep2 := Power(LEnd / LMid, 1.0 / (FEndFrames - FMidFrames));
  FPhase := 0.0;
  FFrame := 0;
end;

function TPercussionKickBodySource.ReadFrame(const AFrequencyHz: Double;
  out ALeft, ARight: Double): Boolean;
var
  LSin: Double;
begin
  RequireFinite(AFrequencyHz, 'Kick body frequency');
  LSin := Sin(2.0 * Pi * FPhase);
  if FDrive > 1.0 then
    ALeft := DrumFastTanh(LSin * FDrive) / FDriveNorm
  else
    ALeft := LSin;
  ARight := ALeft;
  FPhase := FPhase + FCurrentHz / FSampleRate;
  if FPhase >= 1.0 then
    FPhase := FPhase - Trunc(FPhase);
  if FFrame < FMidFrames then
    FCurrentHz := FCurrentHz * FStep1
  else if FFrame < FEndFrames then
    FCurrentHz := FCurrentHz * FStep2;
  if FFrame < 1000000 then
    Inc(FFrame);
  Result := True;
end;

constructor TPercussionKickBodyFactory.Create(const AStartHz, AMidHz, AEndHz,
  AMidSec, AEndSec, ADrive: Double);
begin
  inherited Create;
  FStartHz := AStartHz;
  FMidHz := AMidHz;
  FEndHz := AEndHz;
  FMidSec := AMidSec;
  FEndSec := AEndSec;
  FDrive := ADrive;
end;

function TPercussionKickBodyFactory.CreateSource(const ASampleRate: Integer;
  const ASeed: Cardinal): TAudioSource;
begin
  ValidateAudioFormat(ASampleRate, 1);
  Result := TPercussionKickBodySource.Create(ASampleRate, ASeed,
    FStartHz, FMidHz, FEndHz, FMidSec, FEndSec, FDrive);
end;

procedure TPercussionKickBodyFactory.ValidateRange(const AMinimumHz, AMaximumHz: Double;
  const ASampleRate: Integer);
begin
  ValidateAudioFormat(ASampleRate, 1);
end;

function TPercussionKickBodyFactory.FrameCost(const ASampleRate: Integer): Integer;
begin
  ValidateAudioFormat(ASampleRate, 1);
  Result := 3;
end;

function TPercussionKickBodyFactory.Channels: Integer;
begin
  Result := 1;
end;

constructor TPercussionSnareMembraneSource.Create(const ASampleRate: Integer;
  const ASeed: Cardinal; const AToneHz, AStickHz, AStickGain, AOvertoneGain: Double);
begin
  inherited Create;
  FSampleRate := ASampleRate;
  FSeed := ASeed;
  FToneHz := AToneHz;
  FStickHz := AStickHz;
  FStickGain := AStickGain;
  FOvertoneGain := AOvertoneGain;
  FDropFrames0 := Max(1, Round(ASampleRate * 0.018));
  FDropFrames1 := Max(1, Round(ASampleRate * 0.014));
  FOvertoneDecay := Exp(-1.0 / (0.042 * ASampleRate));
  FStickDecay := Exp(-1.0 / (0.0019 * ASampleRate));
  Reset;
end;

procedure TPercussionSnareMembraneSource.Reset;
var
  LJitter, LMaxHz, LStart0, LStart1: Double;
begin
  LJitter := 1.0 + 0.012 * SeedJitterUnit(FSeed, $27D4EB2D);
  LMaxHz := FSampleRate * 0.42;
  { Mode 0: 1.0x circular drumhead fundamental (~190 Hz) }
  FEndHz0 := Min(LMaxHz, Max(60.0, FToneHz * LJitter));
  LStart0 := Min(LMaxHz, FEndHz0 * 1.85);
  FFreq0 := LStart0;
  FStep0 := Power(FEndHz0 / LStart0, 1.0 / FDropFrames0);
  { Mode 1: 1.59x circular Bessel (1,1) drumhead overtone (~302 Hz) }
  FEndHz1 := Min(LMaxHz, Max(95.0, FToneHz * 1.59 * LJitter));
  LStart1 := Min(LMaxHz, FEndHz1 * 1.62);
  FFreq1 := LStart1;
  FStep1 := Power(FEndHz1 / LStart1, 1.0 / FDropFrames1);
  FPhase0 := 0.0;
  FPhase1 := 0.17;
  FPhaseStick := 0.0;
  FOvertoneEnv := 1.0;
  FStickEnv := 1.0;
  FFrame := 0;
end;

function TPercussionSnareMembraneSource.ReadFrame(const AFrequencyHz: Double;
  out ALeft, ARight: Double): Boolean;
var
  LBody, LStickHz, LStick, LSum: Double;
begin
  RequireFinite(AFrequencyHz, 'Snare membrane frequency');
  LBody := 0.72 * Sin(2.0 * Pi * FPhase0) +
    FOvertoneGain * FOvertoneEnv * Sin(2.0 * Pi * FPhase1);
  { Sharp 2 ms wooden stick/rim resonant attack pop (1.8..2.5 kHz) }
  LStick := 0.0;
  if FStickEnv > 1e-4 then
  begin
    LStickHz := Min(FSampleRate * 0.40, FStickHz * (0.88 + 0.24 * FStickEnv));
    LStick := FStickGain * FStickEnv * Sin(2.0 * Pi * FPhaseStick);
    FPhaseStick := FPhaseStick + LStickHz / FSampleRate;
    if FPhaseStick >= 1.0 then
      FPhaseStick := FPhaseStick - Trunc(FPhaseStick);
    FStickEnv := FStickEnv * FStickDecay;
  end;
  LSum := DrumFastTanh((LBody + LStick) * 1.35) / DrumFastTanh(1.35);
  ALeft := LSum;
  ARight := LSum;
  FPhase0 := FPhase0 + FFreq0 / FSampleRate;
  if FPhase0 >= 1.0 then FPhase0 := FPhase0 - Trunc(FPhase0);
  FPhase1 := FPhase1 + FFreq1 / FSampleRate;
  if FPhase1 >= 1.0 then FPhase1 := FPhase1 - Trunc(FPhase1);
  if FFrame < FDropFrames0 then FFreq0 := FFreq0 * FStep0
  else FFreq0 := FEndHz0;
  if FFrame < FDropFrames1 then FFreq1 := FFreq1 * FStep1
  else FFreq1 := FEndHz1;
  FOvertoneEnv := FOvertoneEnv * FOvertoneDecay;
  if FOvertoneEnv < 1e-24 then FOvertoneEnv := 0;
  if FFrame < 1000000 then Inc(FFrame);
  Result := True;
end;

constructor TPercussionSnareMembraneFactory.Create(const AToneHz, AStickHz,
  AStickGain, AOvertoneGain: Double);
begin
  inherited Create;
  FToneHz := AToneHz;
  FStickHz := AStickHz;
  FStickGain := AStickGain;
  FOvertoneGain := AOvertoneGain;
end;

function TPercussionSnareMembraneFactory.CreateSource(const ASampleRate: Integer;
  const ASeed: Cardinal): TAudioSource;
begin
  ValidateAudioFormat(ASampleRate, 1);
  Result := TPercussionSnareMembraneSource.Create(ASampleRate, ASeed,
    FToneHz, FStickHz, FStickGain, FOvertoneGain);
end;

procedure TPercussionSnareMembraneFactory.ValidateRange(const AMinimumHz, AMaximumHz: Double;
  const ASampleRate: Integer);
begin
  ValidateAudioFormat(ASampleRate, 1);
end;

function TPercussionSnareMembraneFactory.FrameCost(const ASampleRate: Integer): Integer;
begin
  ValidateAudioFormat(ASampleRate, 1);
  Result := 5;
end;

function TPercussionSnareMembraneFactory.Channels: Integer;
begin
  Result := 1;
end;

constructor TPercussionBronzeModalSource.Create(const ASampleRate: Integer;
  const ASeed: Cardinal; const ABaseHz: Double);
begin
  inherited Create;
  FSampleRate := ASampleRate;
  FSeed := ASeed;
  FBaseHz := ABaseHz;
  Reset;
end;

procedure TPercussionBronzeModalSource.Reset;
const
  { Classic 6-oscillator inharmonic B20 bronze modal ratios across 1.4..11.5 kHz }
  CRatios: array[0..5] of Double = (1.000, 1.483, 1.932, 2.546, 3.317, 4.491);
  CWeights: array[0..5] of Double = (0.92, 1.00, 0.96, 0.88, 0.78, 0.68);
var
  I, LActiveCount: Integer;
  LJitter, LMaxHz, LFreq: Double;
begin
  LJitter := 1.0 + 0.012 * SeedJitterUnit(FSeed, $C2B2AE35);
  LMaxHz := FSampleRate * 0.445;
  LActiveCount := 0;
  for I := 0 to 5 do
  begin
    LFreq := FBaseHz * CRatios[I] * LJitter;
    FPhases[I] := (MixSeed32(FSeed, Cardinal(I + 1) * $45D9F3B) / 4294967296.0);
    FWeights[I] := CWeights[I];
    if LFreq < LMaxHz then
    begin
      FSteps[I] := LFreq / FSampleRate;
      FActive[I] := True;
      Inc(LActiveCount);
    end
    else
    begin
      FSteps[I] := 0.0;
      FActive[I] := False;
    end;
  end;
  if LActiveCount = 0 then
  begin
    { Guarantee audible shimmer even at 8 kHz minimum sample rate }
    FSteps[0] := Min(0.42, (FBaseHz * 0.5) / FSampleRate);
    FActive[0] := True;
    LActiveCount := 1;
  end;
  FNormGain := 1.0 / Sqrt(Double(LActiveCount));
  FPrevSum := 0.0;
end;

function TPercussionBronzeModalSource.ReadFrame(const AFrequencyHz: Double;
  out ALeft, ARight: Double): Boolean;
var
  I: Integer;
  LSum, LOut, LPhase: Double;
begin
  RequireFinite(AFrequencyHz, 'Bronze modal frequency');
  LSum := 0.0;
  for I := 0 to 5 do
  begin
    if FActive[I] then
    begin
      LPhase := FPhases[I];
      LSum := LSum + FWeights[I] * Sin(2.0 * Pi * LPhase);
      LPhase := LPhase + FSteps[I];
      if LPhase >= 1.0 then
        LPhase := LPhase - 1.0;
      FPhases[I] := LPhase;
    end;
  end;
  { Mild bronze intermodulation saturation + airy high-frequency emphasis }
  LSum := DrumFastTanh(LSum * FNormGain * 1.48);
  LOut := (LSum - 0.52 * FPrevSum) * 0.88;
  FPrevSum := LSum;
  ALeft := LOut;
  ARight := LOut;
  Result := True;
end;

constructor TPercussionBronzeModalFactory.Create(const ABaseHz: Double);
begin
  inherited Create;
  FBaseHz := ABaseHz;
end;

function TPercussionBronzeModalFactory.CreateSource(const ASampleRate: Integer;
  const ASeed: Cardinal): TAudioSource;
begin
  ValidateAudioFormat(ASampleRate, 1);
  Result := TPercussionBronzeModalSource.Create(ASampleRate, ASeed, FBaseHz);
end;

procedure TPercussionBronzeModalFactory.ValidateRange(const AMinimumHz, AMaximumHz: Double;
  const ASampleRate: Integer);
begin
  ValidateAudioFormat(ASampleRate, 1);
end;

function TPercussionBronzeModalFactory.FrameCost(const ASampleRate: Integer): Integer;
begin
  ValidateAudioFormat(ASampleRate, 1);
  Result := 6;
end;

function TPercussionBronzeModalFactory.Channels: Integer;
begin
  Result := 1;
end;

function PercussionKey(const AKind: TPercussionKind): Integer;
begin
  case AKind of
    pkKick: Result := 36;
    pkSnare: Result := 38;
    pkClosedHat: Result := 42;
    pkOpenHat: Result := 46;
    pkClap: Result := 39;
    pkTom: Result := 45;
    pkRim: Result := 37;
    pkRide: Result := 51;
  else
    raise EAudio.Create('Unsupported percussion kind');
  end;
end;

function DefaultPercussionSettings(const AKind: TPercussionKind;
  const ASampleRate: Integer): TPercussionSettings;
begin
  ValidateAudioFormat(ASampleRate, 2);
  PercussionKey(AKind);
  if ASampleRate < 8000 then
  begin
    raise EAudio.Create('Percussion recipes require at least 8000 Hz');
  end;
  Result := Default(TPercussionSettings);
  Result.Kind := AKind;
  Result.Gain := 0.45;
  Result.GateSeconds := 0.14;
  Result.ReleaseSeconds := 0.04;
  Result.ToneHz := 48;
  Result.CutoffHz := Min(1800, ASampleRate * 0.4);
  case AKind of
    pkSnare:
    begin
      Result.Gain := 0.34;
      Result.GateSeconds := 0.10;
      Result.ToneHz := 180;
      Result.Pan := 0.08;
    end;
    pkClosedHat:
    begin
      Result.Gain := 0.18;
      Result.GateSeconds := 0.045;
      Result.ReleaseSeconds := 0.02;
      Result.ToneHz := 120;
      Result.CutoffHz := Min(7000, ASampleRate * 0.4);
      Result.Pan := -0.15;
    end;
    pkOpenHat:
    begin
      Result.Gain := 0.22;
      Result.GateSeconds := 0.24;
      Result.ReleaseSeconds := 0.14;
      Result.ToneHz := 180;
      Result.CutoffHz := Min(6200, ASampleRate * 0.4);
      Result.Pan := -0.18;
    end;
    pkClap:
    begin
      Result.Gain := 0.34;
      Result.GateSeconds := 0.12;
      Result.ReleaseSeconds := 0.08;
      Result.ToneHz := 340;
      Result.CutoffHz := Min(1550, ASampleRate * 0.4);
      Result.Pan := 0.14;
    end;
    pkTom:
    begin
      Result.Gain := 0.42;
      Result.GateSeconds := 0.18;
      Result.ReleaseSeconds := 0.08;
      Result.ToneHz := 115;
      Result.CutoffHz := Min(1400, ASampleRate * 0.4);
      Result.Pan := -0.22;
    end;
    pkRim:
    begin
      Result.Gain := 0.30;
      Result.GateSeconds := 0.032;
      Result.ReleaseSeconds := 0.015;
      Result.ToneHz := 480;
      Result.CutoffHz := Min(2400, ASampleRate * 0.4);
      Result.Pan := 0.20;
    end;
    pkRide:
    begin
      Result.Gain := 0.20;
      Result.GateSeconds := 0.42;
      Result.ReleaseSeconds := 0.28;
      Result.ToneHz := 320;
      Result.CutoffHz := Min(5200, ASampleRate * 0.4);
      Result.Pan := 0.24;
    end;
  end;
end;

constructor TPercussionInstrument.Create(const ASampleRate: Integer;
  const ASettings: TPercussionSettings);
var
  LZones: TInstrumentZones;
  LPoints: TAutomationPoints;
  LIndex: Integer;
  LKey: Integer;
  LVoice: TSynthVoice;
begin
  inherited Create;
  ValidateAudioFormat(ASampleRate, 2);
  LKey := PercussionKey(ASettings.Kind);
  if ASampleRate < 8000 then
  begin
    raise EAudio.Create('Percussion recipes require at least 8000 Hz');
  end;
  RequireFinite(ASettings.Gain, 'Percussion gain');
  RequireFinite(ASettings.Pan, 'Percussion pan');
  RequireFinite(ASettings.GateSeconds, 'Percussion gate');
  RequireFinite(ASettings.ReleaseSeconds, 'Percussion release');
  RequireFinite(ASettings.ToneHz, 'Percussion physical frequency');
  RequireFinite(ASettings.CutoffHz, 'Percussion cutoff');
  if (ASettings.Gain < 0) or (ASettings.Gain > 4) or
    (ASettings.Pan < -1) or (ASettings.Pan > 1) or
    (ASettings.GateSeconds <= 0) or (ASettings.GateSeconds > 4) or
    (ASettings.ReleaseSeconds < 0) or (ASettings.ReleaseSeconds > 4) or
    (ASettings.ToneHz <= 0) or (ASettings.ToneHz > ASampleRate * 0.1) or
    (ASettings.CutoffHz <= 0) or (ASettings.CutoffHz >= ASampleRate * 0.5) then
  begin
    raise EAudio.Create('Percussion gain/pan/gate/release/frequency/cutoff is outside recipe bounds');
  end;
  FRate := ASampleRate;
  FSettings := ASettings;
  SetLength(LZones, 1);
  if ASettings.Character = pcRichStudio then
  begin
    case ASettings.Kind of
      { Kick: 3 layers (sub body + woody 115..165 Hz knock + crisp 3.8 kHz beater) }
      pkKick: SetLength(LZones, 3);
      { Snare: 3 layers (mid body + dual-mode drumhead & 2 ms stick crack + wire sizzle) }
      pkSnare: SetLength(LZones, 3);
      { Hats/Ride: 3 layers (HPF air shimmer + 6-osc bronze modal cluster + 3 ms stick-tip) }
      pkClosedHat, pkOpenHat, pkRide: SetLength(LZones, 3);
      pkClap, pkRim: SetLength(LZones, 2);
    else
      SetLength(LZones, 1);
    end;
  end
  else if ASettings.Character = pcLiveRock then
  begin
    case ASettings.Kind of
      { Kick: 3 layers (sub body + woody 115..165 Hz knock + felt/wood beater slap) }
      pkKick: SetLength(LZones, 3);
      { Snare: 2 ghost wire-brush zones (vel 1..64) + 3 cracking maple backbeat zones (vel 65..127) }
      pkSnare: SetLength(LZones, 5);
      { Cymbals/Hat: 3 tight closed-hat zones (vel 1..78) + 4 sloshy half-open/ride zones (79..114)
        + 5 hammered bronze crash zones (vel 115..127) }
      pkClosedHat, pkOpenHat, pkRide: SetLength(LZones, 12);
      pkClap, pkRim: SetLength(LZones, 2);
    else
      SetLength(LZones, 1);
    end;
  end
  else if ASettings.Kind in [pkSnare, pkClap, pkRim, pkRide] then
  begin
    SetLength(LZones, 2);
  end;
  SetLength(FCurves, Length(LZones));
  SetLength(FFactories, Length(LZones));
  for LIndex := 0 to High(LZones) do
  begin
    LVoice := DefaultSynthVoice;
    LVoice.Shape := wsNoise;
    LVoice.Gain := ASettings.Gain;
    LVoice.Pan := ASettings.Pan;
    LVoice.CutoffHz := ASettings.CutoffHz;
    LVoice.Envelope.AttackSeconds := 0.001;
    LVoice.Envelope.DecaySeconds := ASettings.GateSeconds * 0.8;
    LVoice.Envelope.SustainLevel := 0.01;
    LVoice.Envelope.ReleaseSeconds := ASettings.ReleaseSeconds;
    LZones[LIndex] := Default(TInstrumentZone);
    LZones[LIndex].MinimumKey := LKey;
    LZones[LIndex].MaximumKey := LKey;
    LZones[LIndex].MinimumVelocity := 1;
    LZones[LIndex].MaximumVelocity := 127;

    { === Upgraded pcLiveRock & pcRichStudio Kick (3 layers, ~+5 dB) === }
    if (ASettings.Character in [pcRichStudio, pcLiveRock]) and (ASettings.Kind = pkKick) then
    begin
      case LIndex of
        0: begin
          { Layer 0: Punchy sub pitch-drop body (+5 dB authority) }
          if ASettings.Character = pcLiveRock then
          begin
            FFactories[LIndex] := TPercussionKickBodyFactory.Create(
              ASettings.ToneHz * 3.10, ASettings.ToneHz * 1.28, ASettings.ToneHz,
              0.015, 0.072, 1.45);
            LVoice.Envelope.DecaySeconds := Min(ASettings.GateSeconds * 0.82, 0.132);
          end
          else
          begin
            FFactories[LIndex] := TPercussionKickBodyFactory.Create(
              ASettings.ToneHz * 3.45, ASettings.ToneHz * 1.32, ASettings.ToneHz,
              0.013, 0.078, 1.38);
            LVoice.Envelope.DecaySeconds := Min(ASettings.GateSeconds * 0.88, 0.150);
          end;
          LVoice.SourceFactory := FFactories[LIndex];
          LVoice.CutoffHz := Min(ASampleRate * 0.42, Max(ASettings.CutoffHz, 2600.0));
          LVoice.Gain := ClampVoiceGain(ASettings.Gain * 1.78);
          LVoice.Envelope.AttackSeconds := 0.0005;
          LVoice.Envelope.SustainLevel := 0.0;
          LVoice.Envelope.ReleaseSeconds := Max(0.032, ASettings.ReleaseSeconds);
        end;
        1: begin
          { Layer 1: Woody low-mid shell knock (115..165 Hz, fast 28 ms decay —
            gives unmistakable kick punch on phone and laptop speakers) }
          if ASettings.Character = pcLiveRock then
            FFactories[LIndex] := TPercussionKickBodyFactory.Create(
              164.0, 134.0, 118.0, 0.009, 0.026, 1.30)
          else
            FFactories[LIndex] := TPercussionKickBodyFactory.Create(
              158.0, 128.0, 115.0, 0.008, 0.025, 1.25);
          LVoice.SourceFactory := FFactories[LIndex];
          LVoice.FilterModel := vfmBiquad;
          LVoice.BiquadKind := bkBandPass;
          LVoice.BiquadQ := 1.15;
          LVoice.CutoffHz := Min(142.0, ASampleRate * 0.35);
          LVoice.Gain := ClampVoiceGain(ASettings.Gain * 1.18);
          LVoice.Envelope.AttackSeconds := 0.0005;
          LVoice.Envelope.DecaySeconds := 0.028;
          LVoice.Envelope.SustainLevel := 0.0;
          LVoice.Envelope.ReleaseSeconds := 0.015;
        end;
      else
        begin
          { Layer 2: Crisp felt/wood beater slap (2.8..4.5 kHz, 8..12 ms decay) }
          LVoice.Shape := wsNoise;
          LVoice.FilterModel := vfmBiquad;
          LVoice.BiquadKind := bkBandPass;
          if ASettings.Character = pcLiveRock then
          begin
            LVoice.BiquadQ := 0.92;
            LVoice.CutoffHz := Min(3350.0, ASampleRate * 0.38);
            LVoice.Gain := ClampVoiceGain(ASettings.Gain * 1.15);
            LVoice.Envelope.DecaySeconds := 0.011;
          end
          else
          begin
            LVoice.BiquadQ := 1.05;
            LVoice.CutoffHz := Min(3900.0, ASampleRate * 0.39);
            LVoice.Gain := ClampVoiceGain(ASettings.Gain * 1.05);
            LVoice.Envelope.DecaySeconds := 0.009;
          end;
          LVoice.Envelope.AttackSeconds := 0.0004;
          LVoice.Envelope.SustainLevel := 0.0;
          LVoice.Envelope.ReleaseSeconds := 0.006;
        end;
      end;
      LZones[LIndex].Voice := LVoice;
      Continue;
    end;

    { === Upgraded pcLiveRock Snare (2 ghost + 3 full backbeat layers, ~+9 dB) === }
    if (ASettings.Character = pcLiveRock) and (ASettings.Kind = pkSnare) then
    begin
      case LIndex of
        0: begin
          { Tier A (vel 1..64): Soft left-hand ghost wire brush tap }
          LZones[LIndex].MinimumVelocity := 1;
          LZones[LIndex].MaximumVelocity := 64;
          LVoice.Shape := wsNoise;
          LVoice.FilterModel := vfmBiquad;
          LVoice.BiquadKind := bkBandPass;
          LVoice.BiquadQ := 0.85;
          LVoice.CutoffHz := Min(2250.0, ASampleRate * 0.36);
          LVoice.Gain := ClampVoiceGain(ASettings.Gain * 1.48);
          LVoice.Envelope.AttackSeconds := 0.0010;
          LVoice.Envelope.DecaySeconds := 0.055;
          LVoice.Envelope.SustainLevel := 0.0;
          LVoice.Envelope.ReleaseSeconds := 0.036;
        end;
        1: begin
          { Tier A (vel 1..64): Soft warm dual-mode maple shell ghost body }
          LZones[LIndex].MinimumVelocity := 1;
          LZones[LIndex].MaximumVelocity := 64;
          FFactories[LIndex] := TPercussionSnareMembraneFactory.Create(
            ASettings.ToneHz, 2050.0, 0.28, 0.36);
          LVoice.SourceFactory := FFactories[LIndex];
          LVoice.CutoffHz := Min(7500.0, ASampleRate * 0.42);
          LVoice.Gain := ClampVoiceGain(ASettings.Gain * 1.15);
          LVoice.Envelope.AttackSeconds := 0.0008;
          LVoice.Envelope.DecaySeconds := 0.048;
          LVoice.Envelope.SustainLevel := 0.0;
          LVoice.Envelope.ReleaseSeconds := 0.026;
        end;
        2: begin
          { Tier B (vel 65..127): Full mid-snare acoustic body (550..1300 Hz) }
          LZones[LIndex].MinimumVelocity := 65;
          LZones[LIndex].MaximumVelocity := 127;
          LVoice.Shape := wsNoise;
          LVoice.FilterModel := vfmBiquad;
          LVoice.BiquadKind := bkBandPass;
          LVoice.BiquadQ := 0.62;
          LVoice.CutoffHz := Min(ASampleRate * 0.36,
            Max(580.0, Min(1260.0, ASettings.CutoffHz * 0.48)));
          LVoice.Gain := ClampVoiceGain(ASettings.Gain * 2.55);
          LVoice.Envelope.AttackSeconds := 0.0006;
          LVoice.Envelope.DecaySeconds := ASettings.GateSeconds * 0.88;
          LVoice.Envelope.SustainLevel := 0.06;
          LVoice.Envelope.ReleaseSeconds := Min(2.0, ASettings.ReleaseSeconds * 1.18);
        end;
        3: begin
          { Tier B (vel 65..127): Dual-mode drumhead (1.0x + 1.59x) + 2 ms stick crack }
          LZones[LIndex].MinimumVelocity := 65;
          LZones[LIndex].MaximumVelocity := 127;
          FFactories[LIndex] := TPercussionSnareMembraneFactory.Create(
            ASettings.ToneHz, 2180.0, 0.82, 0.54);
          LVoice.SourceFactory := FFactories[LIndex];
          LVoice.CutoffHz := Min(9200.0, ASampleRate * 0.43);
          LVoice.Gain := ClampVoiceGain(ASettings.Gain * 2.40);
          LVoice.Envelope.AttackSeconds := 0.0004;
          LVoice.Envelope.DecaySeconds := Min(ASettings.GateSeconds * 0.84, 0.096);
          LVoice.Envelope.SustainLevel := 0.0;
          LVoice.Envelope.ReleaseSeconds := ASettings.ReleaseSeconds * 0.78;
        end;
      else
        begin
          { Tier B (vel 65..127): Airy snare-wire sizzle (3.5..12+ kHz at 48 kHz) }
          LZones[LIndex].MinimumVelocity := 65;
          LZones[LIndex].MaximumVelocity := 127;
          LVoice.Shape := wsNoise;
          LVoice.FilterModel := vfmBiquad;
          LVoice.BiquadKind := bkHighPass;
          LVoice.BiquadQ := 0.72;
          LVoice.CutoffHz := Min(3600.0, ASampleRate * 0.36);
          LVoice.Gain := ClampVoiceGain(ASettings.Gain * 1.88);
          LVoice.Envelope.AttackSeconds := 0.0005;
          LVoice.Envelope.DecaySeconds := ASettings.GateSeconds * 0.78;
          LVoice.Envelope.SustainLevel := 0.04;
          LVoice.Envelope.ReleaseSeconds := Min(2.0, ASettings.ReleaseSeconds * 0.95);
        end;
      end;
      LZones[LIndex].Voice := LVoice;
      Continue;
    end;

    { === Upgraded pcRichStudio Snare (3 layers, ~+9 dB) === }
    if (ASettings.Character = pcRichStudio) and (ASettings.Kind = pkSnare) then
    begin
      case LIndex of
        0: begin
          { Fuller mid-snare body (550..1250 Hz) }
          LVoice.Shape := wsNoise;
          LVoice.FilterModel := vfmBiquad;
          LVoice.BiquadKind := bkBandPass;
          LVoice.BiquadQ := 0.65;
          LVoice.CutoffHz := Min(ASampleRate * 0.36,
            Max(580.0, Min(1220.0, ASettings.CutoffHz * 0.50)));
          LVoice.Gain := ClampVoiceGain(ASettings.Gain * 2.35);
          LVoice.Envelope.AttackSeconds := 0.0006;
          LVoice.Envelope.DecaySeconds := ASettings.GateSeconds * 0.82;
          LVoice.Envelope.SustainLevel := 0.03;
          LVoice.Envelope.ReleaseSeconds := ASettings.ReleaseSeconds;
        end;
        1: begin
          { Dual-mode drumhead (1.0x + 1.59x) + crisp 2 ms stick pop (2.25 kHz) }
          FFactories[LIndex] := TPercussionSnareMembraneFactory.Create(
            ASettings.ToneHz, 2260.0, 0.74, 0.48);
          LVoice.SourceFactory := FFactories[LIndex];
          LVoice.CutoffHz := Min(9200.0, ASampleRate * 0.43);
          LVoice.Gain := ClampVoiceGain(ASettings.Gain * 2.25);
          LVoice.Envelope.AttackSeconds := 0.0004;
          LVoice.Envelope.DecaySeconds := Min(ASettings.GateSeconds * 0.72, 0.082);
          LVoice.Envelope.SustainLevel := 0.0;
          LVoice.Envelope.ReleaseSeconds := ASettings.ReleaseSeconds * 0.72;
        end;
      else
        begin
          { Airy snare-wire sizzle (3.8..12+ kHz at 48 kHz) }
          LVoice.Shape := wsNoise;
          LVoice.FilterModel := vfmBiquad;
          LVoice.BiquadKind := bkHighPass;
          LVoice.BiquadQ := 0.76;
          LVoice.CutoffHz := Min(3800.0, ASampleRate * 0.37);
          LVoice.Gain := ClampVoiceGain(ASettings.Gain * 1.72);
          LVoice.Envelope.AttackSeconds := 0.0005;
          LVoice.Envelope.DecaySeconds := ASettings.GateSeconds * 0.66;
          LVoice.Envelope.SustainLevel := 0.02;
          LVoice.Envelope.ReleaseSeconds := ASettings.ReleaseSeconds * 0.75;
        end;
      end;
      LZones[LIndex].Voice := LVoice;
      Continue;
    end;

    { === Upgraded pcLiveRock Hats & Bronze Cymbals (3+4+5 velocity tiers, ~+10..12 dB) === }
    if (ASettings.Character = pcLiveRock) and (ASettings.Kind in [pkClosedHat, pkOpenHat, pkRide]) then
    begin
      if LIndex <= 2 then
      begin
        { Tier A (vel 1..78): Tight closed hi-hat chick / crisp ride stick tip }
        LZones[LIndex].MinimumVelocity := 1;
        LZones[LIndex].MaximumVelocity := 78;
        case LIndex of
          0: begin
            { High-passed air shimmer }
            LVoice.Shape := wsNoise;
            LVoice.FilterModel := vfmBiquad;
            LVoice.BiquadKind := bkHighPass;
            LVoice.BiquadQ := 0.85;
            LVoice.CutoffHz := Min(Max(ASettings.CutoffHz * 0.92, 5600.0), ASampleRate * 0.40);
            LVoice.Gain := ClampVoiceGain(ASettings.Gain * 2.85);
            LVoice.Envelope.AttackSeconds := 0.0005;
            LVoice.Envelope.DecaySeconds := 0.050;
            LVoice.Envelope.SustainLevel := 0.0;
            LVoice.Envelope.ReleaseSeconds := 0.024;
          end;
          1: begin
            { 6-oscillator inharmonic bronze modal cluster (2.35..10.5 kHz) }
            FFactories[LIndex] := TPercussionBronzeModalFactory.Create(2350.0);
            LVoice.SourceFactory := FFactories[LIndex];
            LVoice.FilterModel := vfmBiquad;
            LVoice.BiquadKind := bkHighPass;
            LVoice.BiquadQ := 0.78;
            LVoice.CutoffHz := Min(4200.0, ASampleRate * 0.38);
            LVoice.Gain := ClampVoiceGain(ASettings.Gain * 2.35);
            LVoice.Envelope.AttackSeconds := 0.0005;
            LVoice.Envelope.DecaySeconds := 0.040;
            LVoice.Envelope.SustainLevel := 0.0;
            LVoice.Envelope.ReleaseSeconds := 0.020;
          end;
        else
          begin
            { Crisp 3 ms wooden stick-tip transient (4.5..7.5 kHz) }
            LVoice.Shape := wsNoise;
            LVoice.FilterModel := vfmBiquad;
            LVoice.BiquadKind := bkBandPass;
            LVoice.BiquadQ := 1.25;
            LVoice.CutoffHz := Min(5900.0, ASampleRate * 0.39);
            LVoice.Gain := ClampVoiceGain(ASettings.Gain * 3.15);
            LVoice.Envelope.AttackSeconds := 0.0003;
            LVoice.Envelope.DecaySeconds := 0.0032;
            LVoice.Envelope.SustainLevel := 0.0;
            LVoice.Envelope.ReleaseSeconds := 0.0025;
          end;
        end;
      end
      else if LIndex <= 6 then
      begin
        { Tier B (vel 79..114): Sloshy half-open rock hi-hat / warm bronze ride wash }
        LZones[LIndex].MinimumVelocity := 79;
        LZones[LIndex].MaximumVelocity := 114;
        case LIndex of
          3: begin
            { High-passed air shimmer wash }
            LVoice.Shape := wsNoise;
            LVoice.FilterModel := vfmBiquad;
            LVoice.BiquadKind := bkHighPass;
            LVoice.BiquadQ := 0.68;
            LVoice.CutoffHz := Min(Max(ASettings.CutoffHz * 0.66, 3650.0), ASampleRate * 0.40);
            LVoice.Gain := ClampVoiceGain(ASettings.Gain * 3.05);
            LVoice.Envelope.AttackSeconds := 0.0012;
            LVoice.Envelope.DecaySeconds := Max(0.20, ASettings.GateSeconds * 1.40);
            LVoice.Envelope.SustainLevel := 0.22;
            LVoice.Envelope.ReleaseSeconds := Min(2.0, Max(0.22, ASettings.ReleaseSeconds * 2.2));
          end;
          4, 5: begin
            { Dual 6-oscillator bronze modal clusters (warm lower + shimmering upper) }
            if LIndex = 4 then
            begin
              FFactories[LIndex] := TPercussionBronzeModalFactory.Create(1650.0);
              LVoice.CutoffHz := Min(3000.0, ASampleRate * 0.36);
              LVoice.Gain := ClampVoiceGain(ASettings.Gain * 2.05);
              LVoice.Envelope.DecaySeconds := 0.17;
              LVoice.Envelope.ReleaseSeconds := 0.18;
            end
            else
            begin
              FFactories[LIndex] := TPercussionBronzeModalFactory.Create(2500.0);
              LVoice.CutoffHz := Min(4200.0, ASampleRate * 0.38);
              LVoice.Gain := ClampVoiceGain(ASettings.Gain * 1.90);
              LVoice.Envelope.DecaySeconds := 0.14;
              LVoice.Envelope.ReleaseSeconds := 0.15;
            end;
            LVoice.SourceFactory := FFactories[LIndex];
            LVoice.FilterModel := vfmBiquad;
            LVoice.BiquadKind := bkHighPass;
            LVoice.BiquadQ := 0.74;
            LVoice.Envelope.AttackSeconds := 0.0012;
            LVoice.Envelope.SustainLevel := 0.14;
          end;
        else
          begin
            { Crisp 3 ms wooden stick-tip transient (4.5..7.5 kHz) }
            LVoice.Shape := wsNoise;
            LVoice.FilterModel := vfmBiquad;
            LVoice.BiquadKind := bkBandPass;
            LVoice.BiquadQ := 1.20;
            LVoice.CutoffHz := Min(5600.0, ASampleRate * 0.39);
            LVoice.Gain := ClampVoiceGain(ASettings.Gain * 3.15);
            LVoice.Envelope.AttackSeconds := 0.0003;
            LVoice.Envelope.DecaySeconds := 0.0035;
            LVoice.Envelope.SustainLevel := 0.0;
            LVoice.Envelope.ReleaseSeconds := 0.003;
          end;
        end;
      end
      else
      begin
        { Tier C (vel 115..127): Massive hammered bronze crash cymbal with shimmering tail }
        LZones[LIndex].MinimumVelocity := 115;
        LZones[LIndex].MaximumVelocity := 127;
        case LIndex of
          7: begin
            { Wide crash bronze air shimmer wash }
            LVoice.Shape := wsNoise;
            LVoice.FilterModel := vfmBiquad;
            LVoice.BiquadKind := bkHighPass;
            LVoice.BiquadQ := 0.58;
            LVoice.CutoffHz := Min(Max(ASettings.CutoffHz * 0.48, 2550.0), ASampleRate * 0.38);
            LVoice.Gain := ClampVoiceGain(ASettings.Gain * 3.55);
            LVoice.Envelope.AttackSeconds := 0.0025;
            LVoice.Envelope.DecaySeconds := 0.30;
            LVoice.Envelope.SustainLevel := 0.54;
            LVoice.Envelope.ReleaseSeconds := 0.88;
          end;
          8, 9, 10: begin
            { Triple stacked 6-oscillator hammered bronze modal clusters (1.4..11.5 kHz) }
            case LIndex of
              8: begin
                FFactories[LIndex] := TPercussionBronzeModalFactory.Create(1420.0);
                LVoice.CutoffHz := Min(2200.0, ASampleRate * 0.34);
                LVoice.Gain := ClampVoiceGain(ASettings.Gain * 2.05);
                LVoice.Envelope.DecaySeconds := 0.28;
                LVoice.Envelope.SustainLevel := 0.42;
                LVoice.Envelope.ReleaseSeconds := 0.72;
              end;
              9: begin
                FFactories[LIndex] := TPercussionBronzeModalFactory.Create(2050.0);
                LVoice.CutoffHz := Min(3200.0, ASampleRate * 0.36);
                LVoice.Gain := ClampVoiceGain(ASettings.Gain * 1.95);
                LVoice.Envelope.DecaySeconds := 0.25;
                LVoice.Envelope.SustainLevel := 0.38;
                LVoice.Envelope.ReleaseSeconds := 0.66;
              end;
            else
              begin
                FFactories[LIndex] := TPercussionBronzeModalFactory.Create(2560.0);
                LVoice.CutoffHz := Min(4400.0, ASampleRate * 0.38);
                LVoice.Gain := ClampVoiceGain(ASettings.Gain * 1.75);
                LVoice.Envelope.DecaySeconds := 0.22;
                LVoice.Envelope.SustainLevel := 0.34;
                LVoice.Envelope.ReleaseSeconds := 0.58;
              end;
            end;
            LVoice.SourceFactory := FFactories[LIndex];
            LVoice.FilterModel := vfmBiquad;
            LVoice.BiquadKind := bkHighPass;
            LVoice.BiquadQ := 0.70;
            LVoice.Envelope.AttackSeconds := 0.0025;
          end;
        else
          begin
            { Fierce 3.5 ms crash edge/stick impact transient }
            LVoice.Shape := wsNoise;
            LVoice.FilterModel := vfmBiquad;
            LVoice.BiquadKind := bkBandPass;
            LVoice.BiquadQ := 1.05;
            LVoice.CutoffHz := Min(5200.0, ASampleRate * 0.39);
            LVoice.Gain := ClampVoiceGain(ASettings.Gain * 3.25);
            LVoice.Envelope.AttackSeconds := 0.0004;
            LVoice.Envelope.DecaySeconds := 0.0040;
            LVoice.Envelope.SustainLevel := 0.0;
            LVoice.Envelope.ReleaseSeconds := 0.003;
          end;
        end;
      end;
      LZones[LIndex].Voice := LVoice;
      Continue;
    end;

    { === Upgraded pcRichStudio Hats & Ride (3 layers, ~+10..12 dB) === }
    if (ASettings.Character = pcRichStudio) and (ASettings.Kind in [pkClosedHat, pkOpenHat, pkRide]) then
    begin
      case LIndex of
        0: begin
          { High-passed air shimmer }
          LVoice.Shape := wsNoise;
          LVoice.FilterModel := vfmBiquad;
          LVoice.BiquadKind := bkHighPass;
          if ASettings.Kind = pkClosedHat then
            LVoice.BiquadQ := 0.90
          else
            LVoice.BiquadQ := 0.75;
          LVoice.CutoffHz := Min(Max(ASettings.CutoffHz * 0.90, 5200.0), ASampleRate * 0.41);
          LVoice.Gain := ClampVoiceGain(ASettings.Gain * 2.85);
          LVoice.Envelope.AttackSeconds := 0.0005;
          LVoice.Envelope.DecaySeconds := ASettings.GateSeconds * 0.85;
          LVoice.Envelope.SustainLevel := 0.02;
          LVoice.Envelope.ReleaseSeconds := ASettings.ReleaseSeconds;
        end;
        1: begin
          { 6-oscillator inharmonic bronze/metallic modal cluster }
          case ASettings.Kind of
            pkClosedHat: FFactories[LIndex] := TPercussionBronzeModalFactory.Create(2320.0);
            pkOpenHat:   FFactories[LIndex] := TPercussionBronzeModalFactory.Create(1960.0);
          else
            FFactories[LIndex] := TPercussionBronzeModalFactory.Create(1740.0);
          end;
          LVoice.SourceFactory := FFactories[LIndex];
          LVoice.FilterModel := vfmBiquad;
          LVoice.BiquadKind := bkHighPass;
          LVoice.BiquadQ := 0.82;
          LVoice.CutoffHz := Min(Max(ASettings.CutoffHz * 0.78, 3800.0), ASampleRate * 0.40);
          LVoice.Gain := ClampVoiceGain(ASettings.Gain * 2.30);
          LVoice.Envelope.AttackSeconds := 0.0005;
          LVoice.Envelope.DecaySeconds := ASettings.GateSeconds * 0.78;
          LVoice.Envelope.SustainLevel := 0.0;
          LVoice.Envelope.ReleaseSeconds := ASettings.ReleaseSeconds * 0.90;
        end;
      else
        begin
          { Crisp 3 ms wooden stick-tip transient (4.5..7.5 kHz) }
          LVoice.Shape := wsNoise;
          LVoice.FilterModel := vfmBiquad;
          LVoice.BiquadKind := bkBandPass;
          LVoice.BiquadQ := 1.28;
          LVoice.CutoffHz := Min(6000.0, ASampleRate * 0.39);
          LVoice.Gain := ClampVoiceGain(ASettings.Gain * 3.00);
          LVoice.Envelope.AttackSeconds := 0.0003;
          LVoice.Envelope.DecaySeconds := 0.0032;
          LVoice.Envelope.SustainLevel := 0.0;
          LVoice.Envelope.ReleaseSeconds := 0.0025;
        end;
      end;
      LZones[LIndex].Voice := LVoice;
      Continue;
    end;

    { === Preserved pcStandard recipes (plus Tom/Clap/Rim across characters) === }
    if (ASettings.Kind in [pkKick, pkTom]) or
      ((ASettings.Kind in [pkSnare, pkRim]) and (LIndex = 1)) then
    begin
      LVoice.Shape := wsSine;
      SetLength(LPoints, 1);
      LPoints[0] := Default(TAutomationPoint);
      LPoints[0].Value := ASettings.ToneHz;
      if ASettings.Kind = pkKick then
      begin
        SetLength(LPoints, 3);
        LPoints[0].Value := ASettings.ToneHz * 3;
        LPoints[0].Transition := atExponential;
        LPoints[1].Frame := Max(1, Round(ASampleRate * 0.012));
        LPoints[1].Value := ASettings.ToneHz * 1.35;
        LPoints[1].Transition := atExponential;
        LPoints[2].Frame := Max(LPoints[1].Frame + 1, Round(ASampleRate * 0.075));
        LPoints[2].Value := ASettings.ToneHz;
      end
      else if ASettings.Kind = pkTom then
      begin
        SetLength(LPoints, 2);
        LPoints[0].Value := ASettings.ToneHz * 1.75;
        LPoints[0].Transition := atExponential;
        LPoints[1].Frame := Max(1, Round(ASampleRate * 0.06));
        LPoints[1].Value := ASettings.ToneHz;
        if ASettings.Character in [pcRichStudio, pcLiveRock] then
          LVoice.Gain := ClampVoiceGain(ASettings.Gain * 1.35);
      end
      else if ASettings.Kind = pkRim then
      begin
        LVoice.Shape := wsTriangle;
        if ASettings.Character in [pcRichStudio, pcLiveRock] then
          LVoice.Gain := ClampVoiceGain(ASettings.Gain * 0.85)
        else
          LVoice.Gain := ASettings.Gain * 0.55;
        LVoice.Envelope.DecaySeconds := ASettings.GateSeconds * 0.55;
      end
      else
      begin
        LVoice.Gain := ASettings.Gain * 0.3;
      end;
      FCurves[LIndex] := TAutomationCurve.Create(LPoints);
      LVoice.Automation.FrequencyHz := FCurves[LIndex];
    end
    else if ASettings.Kind in [pkClosedHat, pkOpenHat] then
    begin
      LVoice.FilterKind := fkHighPass;
      LVoice.FilterModel := vfmBiquad;
      LVoice.BiquadKind := bkHighPass;
      if ASettings.Kind = pkOpenHat then
        LVoice.BiquadQ := 1.1;
    end
    else if ASettings.Kind = pkClap then
    begin
      LVoice.FilterModel := vfmBiquad;
      LVoice.BiquadKind := bkBandPass;
      if LIndex = 0 then
      begin
        LVoice.BiquadQ := 1.4;
        LVoice.Envelope.DecaySeconds := 0.028;
        if ASettings.Character in [pcRichStudio, pcLiveRock] then
          LVoice.Gain := ClampVoiceGain(ASettings.Gain * 1.35)
        else
          LVoice.Gain := ASettings.Gain * 0.85;
      end
      else
      begin
        LVoice.BiquadQ := 0.85;
        LVoice.Envelope.AttackSeconds := 0.012;
        LVoice.Envelope.DecaySeconds := ASettings.GateSeconds;
        if ASettings.Character in [pcRichStudio, pcLiveRock] then
          LVoice.Gain := ClampVoiceGain(ASettings.Gain * 1.15)
        else
          LVoice.Gain := ASettings.Gain * 0.72;
      end;
    end
    else if ASettings.Kind = pkRide then
    begin
      LVoice.FilterModel := vfmBiquad;
      if LIndex = 0 then
      begin
        LVoice.BiquadKind := bkHighPass;
        LVoice.BiquadQ := 0.9;
        LVoice.Gain := ASettings.Gain * 0.78;
      end
      else
      begin
        LVoice.Shape := wsSquare;
        LVoice.OscillatorQuality := oqPolynomial;
        LVoice.BiquadKind := bkBandPass;
        LVoice.BiquadQ := 3.2;
        LVoice.Gain := ASettings.Gain * 0.28;
        LVoice.Envelope.DecaySeconds := ASettings.GateSeconds * 0.65;
        SetLength(LPoints, 1);
        LPoints[0] := Default(TAutomationPoint);
        LPoints[0].Value := Min(ASampleRate * 0.2, ASettings.ToneHz * 2.41);
        FCurves[LIndex] := TAutomationCurve.Create(LPoints);
        LVoice.Automation.FrequencyHz := FCurves[LIndex];
      end;
    end
    else
    begin
      LVoice.FilterModel := vfmBiquad;
      LVoice.BiquadKind := bkBandPass;
      LVoice.BiquadQ := 0.7;
      if ASettings.Kind = pkRim then
      begin
        LVoice.BiquadQ := 2.4;
        if ASettings.Character in [pcRichStudio, pcLiveRock] then
          LVoice.Gain := ClampVoiceGain(ASettings.Gain * 1.35);
      end;
    end;
    LZones[LIndex].Voice := LVoice;
  end;
  FInstrument := TPercussionHitInstrument.CreateWithJitter(LZones,
    ASettings.Character in [pcRichStudio, pcLiveRock]);
end;

destructor TPercussionInstrument.Destroy;
var
  LCurve: TAutomationCurve;
  LFactory: TAudioSourceFactory;
begin
  FInstrument.Free;
  for LCurve in FCurves do
  begin
    LCurve.Free;
  end;
  for LFactory in FFactories do
  begin
    LFactory.Free;
  end;
  inherited Destroy;
end;

function TPercussionInstrument.PlanHit(const AStartFrame: Int64;
  const AVelocity: Integer; const ASeed: Cardinal): TFrameTones;
begin
  Result := FInstrument.PlanNote(PercussionKey(FSettings.Kind), AVelocity,
    FRate, AStartFrame, SampleFramesFromSeconds(FSettings.GateSeconds, FRate), ASeed);
end;

function TPercussionInstrument.CopySettings: TPercussionSettings;
begin
  Result := FSettings;
end;

end.
