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
    pkTom, pkRim, pkRide, pkCowbell);
  TPercussionCharacter = (
    pcStandard,
    pcRichStudio,
    pcLiveRock,
    pcBrushedJazz,
    pcWorldHand,
    pcOrchestral,
    pcAnalog808
  );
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
function PercussionCharacterKey(const ACharacter: TPercussionCharacter): String;
function PercussionCharacterLabel(const ACharacter: TPercussionCharacter): String;
function TryParsePercussionCharacter(const AKey: String;
  out ACharacter: TPercussionCharacter): Boolean;

implementation

uses
  SysUtils,
  Math,
  pythian.audio,
  pythian.time,
  pythian.oscillator,
  pythian.filter,
  pythian.biquad,
  pythian.source.modal;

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
    FKind: TPercussionKind;
  public
    constructor CreateWithJitter(const AZones: TInstrumentZones;
      const AApplyJitter: Boolean; const AKind: TPercussionKind);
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
  const AApplyJitter: Boolean; const AKind: TPercussionKind);
begin
  inherited Create(AZones);
  FApplyJitter := AApplyJitter;
  FKind := AKind;
end;

function TPercussionHitInstrument.PlanNote(const AKey, AVelocity, ASampleRate: Integer;
  const AStartFrame, AGateFrames: Int64; const ASeed: Cardinal): TFrameTones;
var
  I: Integer;
  LFreqMult, LCutMult, LDecayMult, LCutVel, LMaxHz: Double;
  LTierGate: Int64;
begin
  Result := inherited PlanNote(AKey, AVelocity, ASampleRate, AStartFrame, AGateFrames, ASeed);
  if FApplyJitter then
  begin
    { Deterministic per-hit organic round-robin variation (+/-1.8% modal detune,
      +/-4.8% stick-position cutoff shift, +/-3.5% decay variance) plus smooth
      velocity-to-brightness mapping so soft hits are genuinely warmer/tighter. }
    LFreqMult := 1.0 + 0.018 * SeedJitterUnit(ASeed, $9E3779B9);
    LCutVel := 0.80 + 0.28 * (Max(1, Min(127, AVelocity)) / 127.0);
    LCutMult := LCutVel * (1.0 + 0.048 * SeedJitterUnit(ASeed, $85EBCA6B));
    LDecayMult := 1.0 + 0.035 * SeedJitterUnit(ASeed, $C2B2AE35);
    LMaxHz := ASampleRate * 0.44;
    LTierGate := 0;
    if FKind in [pkClosedHat, pkOpenHat, pkRide] then
    begin
      if AVelocity <= 78 then
        LTierGate := SampleFramesFromSeconds(0.040 + 0.016 * (AVelocity / 78.0), ASampleRate)
      else if AVelocity <= 96 then
        LTierGate := SampleFramesFromSeconds(0.185, ASampleRate)
      else if AVelocity <= 114 then
        LTierGate := SampleFramesFromSeconds(0.310, ASampleRate)
      else
        LTierGate := SampleFramesFromSeconds(0.500, ASampleRate);
    end
    else if (FKind = pkSnare) and (AKey in [48, 45, 41]) then
    begin
      if AKey = 48 then LTierGate := SampleFramesFromSeconds(0.19, ASampleRate)
      else if AKey = 45 then LTierGate := SampleFramesFromSeconds(0.24, ASampleRate)
      else LTierGate := SampleFramesFromSeconds(0.32, ASampleRate);
    end;
    for I := 0 to High(Result) do
    begin
      if Result[I].FrequencyHz > 0 then
        Result[I].FrequencyHz := Min(LMaxHz, Result[I].FrequencyHz * LFreqMult);
      Result[I].Voice.CutoffHz := Min(LMaxHz,
        Max(20.0, Result[I].Voice.CutoffHz * LCutMult));
      if Result[I].Voice.Envelope.DecaySeconds > 0.010 then
        Result[I].Voice.Envelope.DecaySeconds := Min(4.0,
          Max(0.004, Result[I].Voice.Envelope.DecaySeconds * LDecayMult));
      if LTierGate > 0 then
        Result[I].GateFrames := LTierGate;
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
    pkCowbell: Result := 56;
  else
    raise EAudio.Create('Unsupported percussion kind');
  end;
end;

function PercussionCharacterKey(const ACharacter: TPercussionCharacter): String;
begin
  case ACharacter of
    pcStandard:    Result := 'standard';
    pcRichStudio:  Result := 'rich_studio';
    pcLiveRock:    Result := 'live_rock';
    pcBrushedJazz: Result := 'brushed_jazz';
    pcWorldHand:   Result := 'world_hand';
    pcOrchestral:  Result := 'orchestral';
    pcAnalog808:   Result := 'analog_808';
  else
    Result := 'standard';
  end;
end;

function PercussionCharacterLabel(const ACharacter: TPercussionCharacter): String;
begin
  case ACharacter of
    pcStandard:    Result := 'Standard Clean Kit';
    pcRichStudio:  Result := 'Studio Hybrid Kit';
    pcLiveRock:    Result := 'Live Acoustic Rock Kit';
    pcBrushedJazz: Result := 'Brushed Acoustic Jazz Kit';
    pcWorldHand:   Result := 'World & Indigenous Hand Drums';
    pcOrchestral:  Result := 'Orchestral Timpani & Concert Kit';
    pcAnalog808:   Result := 'Analog 808 / 909 Drum Machine';
  else
    Result := 'Standard Clean Kit';
  end;
end;

function TryParsePercussionCharacter(const AKey: String;
  out ACharacter: TPercussionCharacter): Boolean;
var
  LKey: String;
  C: TPercussionCharacter;
begin
  LKey := LowerCase(Trim(AKey));
  for C := Low(TPercussionCharacter) to High(TPercussionCharacter) do
    if PercussionCharacterKey(C) = LKey then
    begin
      ACharacter := C;
      Exit(True);
    end;
  ACharacter := pcStandard;
  Result := False;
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
    pkCowbell:
    begin
      Result.Gain := 0.28;
      Result.GateSeconds := 0.19;
      Result.ReleaseSeconds := 0.14;
      Result.ToneHz := 560;
      Result.CutoffHz := Min(2400, ASampleRate * 0.4);
      Result.Pan := 0.18;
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
  LModal: TModalSettings;
  procedure SetConstFreq(const AIdx: Integer; const AHz: Double);
  var
    LPts: TAutomationPoints;
  begin
    SetLength(LPts, 1);
    LPts[0] := Default(TAutomationPoint);
    LPts[0].Value := Min(ASampleRate * 0.42, Max(24.0, AHz));
    FCurves[AIdx] := TAutomationCurve.Create(LPts);
    LVoice.Automation.FrequencyHz := FCurves[AIdx];
  end;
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
  if ASettings.Character <> pcStandard then
  begin
    case ASettings.Kind of
      { Kick: 3 layers (body + shell/membrane + beater/palm) }
      pkKick: SetLength(LZones, 3);
      { Snare + Toms:
          0..1: vel 1..64 ghost / soft brush / soft palm (key 38)
          2..4: vel 65..112 main backbeat / brush swish / hand slap (key 38)
          5..7: vel 113..127 accent / rimshot / cross-stick / high slap (key 38)
          8..9: key 48 High Tom / High Conga / Bongo
         10..11: key 45 Mid Tom / Mid Conga
         12..13: key 41 Floor Tom / Low Surdo / Taiko }
      pkSnare: SetLength(LZones, 14);
      { Hats / Cymbals / Shakers / Orchestral Top (4 velocity tiers):
          0..2: vel 1..78 tight closed hat / shaker / woodblock (3 layers)
          3..6: vel 79..96 ride bow / clave / triangle / 808 cowbell (4 layers)
          7..10: vel 97..114 half-open hat / cabasa / suspended roll (4 layers)
         11..15: vel 115..127 crash cymbal / gong / piatti (5 layers) }
      pkClosedHat, pkOpenHat, pkRide: SetLength(LZones, 16);
      pkClap, pkRim: SetLength(LZones, 2);
      pkCowbell: SetLength(LZones, 3);
    else
      SetLength(LZones, 1);
    end;
  end
  else if ASettings.Kind = pkSnare then
  begin
    { Preserved 2-zone pcStandard Snare (key 38) + 3 physical Tom pairs (keys 48/45/41) }
    SetLength(LZones, 8);
  end
  else if ASettings.Kind = pkCowbell then
  begin
    SetLength(LZones, 3);
  end
  else if ASettings.Kind in [pkClap, pkRim, pkRide] then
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

    { === Extended Multi-Tradition Kits: BrushedJazz, WorldHand, Orchestral, Analog808 === }
    if (ASettings.Character in [pcBrushedJazz, pcWorldHand, pcOrchestral, pcAnalog808]) and
       (ASettings.Kind = pkKick) then
    begin
      case ASettings.Character of
        pcBrushedJazz:
          case LIndex of
            0: begin
              { Warm resonant higher-tuned bebop jazz kick (~62 Hz) }
              FFactories[LIndex] := TPercussionKickBodyFactory.Create(
                ASettings.ToneHz * 2.45, ASettings.ToneHz * 1.38, ASettings.ToneHz * 1.24,
                0.018, 0.115, 1.12);
              LVoice.SourceFactory := FFactories[LIndex];
              LVoice.CutoffHz := Min(ASampleRate * 0.40, 1450.0);
              LVoice.Gain := ClampVoiceGain(ASettings.Gain * 1.55);
              LVoice.Envelope.AttackSeconds := 0.0015;
              LVoice.Envelope.DecaySeconds := 0.195;
              LVoice.Envelope.SustainLevel := 0.0;
              LVoice.Envelope.ReleaseSeconds := 0.085;
            end;
            1: begin
              FFactories[LIndex] := TPercussionKickBodyFactory.Create(
                185.0, 152.0, 132.0, 0.010, 0.036, 1.08);
              LVoice.SourceFactory := FFactories[LIndex];
              LVoice.FilterModel := vfmBiquad;
              LVoice.BiquadKind := bkBandPass;
              LVoice.BiquadQ := 1.25;
              LVoice.CutoffHz := Min(155.0, ASampleRate * 0.35);
              LVoice.Gain := ClampVoiceGain(ASettings.Gain * 0.85);
              LVoice.Envelope.AttackSeconds := 0.0012;
              LVoice.Envelope.DecaySeconds := 0.036;
              LVoice.Envelope.SustainLevel := 0.0;
              LVoice.Envelope.ReleaseSeconds := 0.020;
            end;
          else
            begin
              { Soft wool jazz felt beater puff }
              LVoice.Shape := wsNoise;
              LVoice.FilterModel := vfmBiquad;
              LVoice.BiquadKind := bkBandPass;
              LVoice.BiquadQ := 1.05;
              LVoice.CutoffHz := Min(1450.0, ASampleRate * 0.36);
              LVoice.Gain := ClampVoiceGain(ASettings.Gain * 0.65);
              LVoice.Envelope.AttackSeconds := 0.0012;
              LVoice.Envelope.DecaySeconds := 0.016;
              LVoice.Envelope.SustainLevel := 0.0;
              LVoice.Envelope.ReleaseSeconds := 0.010;
            end;
          end;
        pcWorldHand:
          case LIndex of
            0: begin
              { Deep open djembe / taiko / frame-drum bass membrane }
              LModal := DefaultModalSettings;
              LModal.Profile := mpMembrane;
              LModal.MalletHardness := 0.24;
              LModal.StrikeNoise := 0.32;
              LModal.DecaySeconds := 0.42;
              LModal.HighDamping := 0.72;
              LModal.PitchDropCents := 125.0;
              LModal.PitchDropSec := 0.045;
              LModal.StereoSpread := 0.18;
              FFactories[LIndex] := TModalSourceFactory.Create(LModal);
              LVoice.SourceFactory := FFactories[LIndex];
              SetConstFreq(LIndex, Max(68.0, ASettings.ToneHz * 1.55));
              LVoice.CutoffHz := Min(ASampleRate * 0.40, 1800.0);
              LVoice.Gain := ClampVoiceGain(ASettings.Gain * 1.65);
              LVoice.Envelope.AttackSeconds := 0.0010;
              LVoice.Envelope.DecaySeconds := 0.32;
              LVoice.Envelope.SustainLevel := 0.0;
              LVoice.Envelope.ReleaseSeconds := 0.12;
            end;
            1: begin
              FFactories[LIndex] := TPercussionKickBodyFactory.Create(
                148.0, 96.0, 78.0, 0.014, 0.080, 1.15);
              LVoice.SourceFactory := FFactories[LIndex];
              LVoice.CutoffHz := Min(950.0, ASampleRate * 0.36);
              LVoice.Gain := ClampVoiceGain(ASettings.Gain * 1.05);
              LVoice.Envelope.AttackSeconds := 0.0010;
              LVoice.Envelope.DecaySeconds := 0.14;
              LVoice.Envelope.SustainLevel := 0.0;
              LVoice.Envelope.ReleaseSeconds := 0.06;
            end;
          else
            begin
              { Warm bare-palm skin impact }
              LVoice.Shape := wsNoise;
              LVoice.FilterModel := vfmBiquad;
              LVoice.BiquadKind := bkBandPass;
              LVoice.BiquadQ := 1.15;
              LVoice.CutoffHz := Min(820.0, ASampleRate * 0.36);
              LVoice.Gain := ClampVoiceGain(ASettings.Gain * 0.92);
              LVoice.Envelope.AttackSeconds := 0.0008;
              LVoice.Envelope.DecaySeconds := 0.020;
              LVoice.Envelope.SustainLevel := 0.0;
              LVoice.Envelope.ReleaseSeconds := 0.012;
            end;
          end;
        pcOrchestral:
          case LIndex of
            0: begin
              { Concert Gran Cassa / Timpani resonant low boom }
              LModal := DefaultModalSettings;
              LModal.Profile := mpMembrane;
              LModal.MalletHardness := 0.20;
              LModal.StrikeNoise := 0.22;
              LModal.DecaySeconds := 0.78;
              LModal.HighDamping := 0.78;
              LModal.PitchDropCents := 65.0;
              LModal.PitchDropSec := 0.065;
              LModal.StereoSpread := 0.28;
              FFactories[LIndex] := TModalSourceFactory.Create(LModal);
              LVoice.SourceFactory := FFactories[LIndex];
              SetConstFreq(LIndex, Max(44.0, ASettings.ToneHz * 1.12));
              LVoice.CutoffHz := Min(ASampleRate * 0.40, 1150.0);
              LVoice.Gain := ClampVoiceGain(ASettings.Gain * 1.72);
              LVoice.Envelope.AttackSeconds := 0.003;
              LVoice.Envelope.DecaySeconds := 0.56;
              LVoice.Envelope.SustainLevel := 0.0;
              LVoice.Envelope.ReleaseSeconds := 0.26;
            end;
            1: begin
              FFactories[LIndex] := TPercussionKickBodyFactory.Create(
                ASettings.ToneHz * 1.9, ASettings.ToneHz * 1.15, ASettings.ToneHz * 0.96,
                0.026, 0.140, 1.08);
              LVoice.SourceFactory := FFactories[LIndex];
              LVoice.CutoffHz := Min(760.0, ASampleRate * 0.35);
              LVoice.Gain := ClampVoiceGain(ASettings.Gain * 1.00);
              LVoice.Envelope.AttackSeconds := 0.003;
              LVoice.Envelope.DecaySeconds := 0.36;
              LVoice.Envelope.SustainLevel := 0.0;
              LVoice.Envelope.ReleaseSeconds := 0.18;
            end;
          else
            begin
              { Soft lamb's-wool bass drum beater thump }
              LVoice.Shape := wsNoise;
              LVoice.FilterModel := vfmBiquad;
              LVoice.BiquadKind := bkBandPass;
              LVoice.BiquadQ := 0.95;
              LVoice.CutoffHz := Min(540.0, ASampleRate * 0.34);
              LVoice.Gain := ClampVoiceGain(ASettings.Gain * 0.68);
              LVoice.Envelope.AttackSeconds := 0.0025;
              LVoice.Envelope.DecaySeconds := 0.028;
              LVoice.Envelope.SustainLevel := 0.0;
              LVoice.Envelope.ReleaseSeconds := 0.018;
            end;
          end;
      else
        begin
          { pcAnalog808: Classic long-tail sub-sine 808 boom + crisp trigger click }
          case LIndex of
            0: begin
              FFactories[LIndex] := TPercussionKickBodyFactory.Create(
                ASettings.ToneHz * 2.85, ASettings.ToneHz * 1.12, Max(32.0, ASettings.ToneHz * 0.92),
                0.010, 0.055, 1.24);
              LVoice.SourceFactory := FFactories[LIndex];
              LVoice.CutoffHz := Min(ASampleRate * 0.40, 1200.0);
              LVoice.Gain := ClampVoiceGain(ASettings.Gain * 1.85);
              LVoice.Envelope.AttackSeconds := 0.0003;
              LVoice.Envelope.DecaySeconds := 0.34;
              LVoice.Envelope.SustainLevel := 0.02;
              LVoice.Envelope.ReleaseSeconds := 0.16;
            end;
            1: begin
              FFactories[LIndex] := TPercussionKickBodyFactory.Create(
                140.0, 72.0, 48.0, 0.008, 0.032, 1.38);
              LVoice.SourceFactory := FFactories[LIndex];
              LVoice.CutoffHz := Min(620.0, ASampleRate * 0.35);
              LVoice.Gain := ClampVoiceGain(ASettings.Gain * 0.90);
              LVoice.Envelope.AttackSeconds := 0.0003;
              LVoice.Envelope.DecaySeconds := 0.048;
              LVoice.Envelope.SustainLevel := 0.0;
              LVoice.Envelope.ReleaseSeconds := 0.022;
            end;
          else
            begin
              LVoice.Shape := wsNoise;
              LVoice.FilterModel := vfmBiquad;
              LVoice.BiquadKind := bkBandPass;
              LVoice.BiquadQ := 1.40;
              LVoice.CutoffHz := Min(2400.0, ASampleRate * 0.38);
              LVoice.Gain := ClampVoiceGain(ASettings.Gain * 0.85);
              LVoice.Envelope.AttackSeconds := 0.0002;
              LVoice.Envelope.DecaySeconds := 0.004;
              LVoice.Envelope.SustainLevel := 0.0;
              LVoice.Envelope.ReleaseSeconds := 0.003;
            end;
          end;
        end;
      end;
      LZones[LIndex].Voice := LVoice;
      Continue;
    end;

    { === Extended Multi-Tradition Snare / Brush / Hand-Slap / Concert / 808 + Toms === }
    if (ASettings.Character in [pcBrushedJazz, pcWorldHand, pcOrchestral, pcAnalog808]) and
       (ASettings.Kind = pkSnare) then
    begin
      if LIndex <= 7 then
      begin
        if LIndex <= 1 then
        begin
          LZones[LIndex].MinimumVelocity := 1;
          LZones[LIndex].MaximumVelocity := 64;
        end
        else if LIndex <= 4 then
        begin
          LZones[LIndex].MinimumVelocity := 65;
          LZones[LIndex].MaximumVelocity := 112;
        end
        else
        begin
          LZones[LIndex].MinimumVelocity := 113;
          LZones[LIndex].MaximumVelocity := 127;
        end;
        case ASettings.Character of
          pcBrushedJazz:
            if LIndex in [0, 2, 5] then
            begin
              { Silky wire-brush sweep on coated jazz snare head }
              LVoice.Shape := wsNoise;
              LVoice.FilterModel := vfmBiquad;
              LVoice.BiquadKind := bkBandPass;
              LVoice.BiquadQ := 0.65;
              LVoice.CutoffHz := Min(IfThen(LIndex = 5, 3400.0, 2450.0), ASampleRate * 0.38);
              LVoice.Gain := ClampVoiceGain(ASettings.Gain * IfThen(LIndex = 0, 1.35, 1.95));
              LVoice.Envelope.AttackSeconds := IfThen(LIndex = 5, 0.002, 0.011);
              LVoice.Envelope.DecaySeconds := IfThen(LIndex = 0, 0.095, 0.165);
              LVoice.Envelope.SustainLevel := 0.04;
              LVoice.Envelope.ReleaseSeconds := 0.085;
            end
            else if LIndex in [1, 3, 6] then
            begin
              { Subtle resonant coated head / wooden cross-stick accent }
              FFactories[LIndex] := TPercussionSnareMembraneFactory.Create(
                ASettings.ToneHz * 1.15, IfThen(LIndex = 6, 1950.0, 1650.0),
                IfThen(LIndex = 6, 0.92, 0.18), 0.32);
              LVoice.SourceFactory := FFactories[LIndex];
              LVoice.CutoffHz := Min(4200.0, ASampleRate * 0.40);
              LVoice.Gain := ClampVoiceGain(ASettings.Gain * IfThen(LIndex = 6, 1.85, 0.82));
              LVoice.Envelope.AttackSeconds := IfThen(LIndex = 6, 0.0005, 0.004);
              LVoice.Envelope.DecaySeconds := IfThen(LIndex = 6, 0.045, 0.068);
              LVoice.Envelope.SustainLevel := 0.0;
              LVoice.Envelope.ReleaseSeconds := 0.032;
            end
            else
            begin
              { High whisper brush air sheen }
              LVoice.Shape := wsNoise;
              LVoice.FilterModel := vfmBiquad;
              LVoice.BiquadKind := bkHighPass;
              LVoice.BiquadQ := 0.72;
              LVoice.CutoffHz := Min(4800.0, ASampleRate * 0.39);
              LVoice.Gain := ClampVoiceGain(ASettings.Gain * 1.35);
              LVoice.Envelope.AttackSeconds := 0.009;
              LVoice.Envelope.DecaySeconds := 0.145;
              LVoice.Envelope.SustainLevel := 0.03;
              LVoice.Envelope.ReleaseSeconds := 0.075;
            end;
          pcWorldHand:
            if LIndex in [0, 2, 5] then
            begin
              { Djembe open tone / high slap / tabla Na resonant hand-drum membrane }
              LModal := DefaultModalSettings;
              LModal.Profile := mpMembrane;
              LModal.MalletHardness := IfThen(LIndex = 5, 0.84, IfThen(LIndex = 2, 0.66, 0.36));
              LModal.StrikeNoise := IfThen(LIndex = 5, 0.56, 0.36);
              LModal.DecaySeconds := IfThen(LIndex = 5, 0.32, 0.28);
              LModal.HighDamping := IfThen(LIndex = 5, 0.38, 0.52);
              LModal.PitchDropCents := IfThen(LIndex = 5, 165.0, 120.0);
              LModal.PitchDropSec := 0.032;
              LModal.StereoSpread := 0.24;
              FFactories[LIndex] := TModalSourceFactory.Create(LModal);
              LVoice.SourceFactory := FFactories[LIndex];
              SetConstFreq(LIndex, IfThen(LIndex = 5, 345.0, IfThen(LIndex = 2, 268.0, 225.0)));
              LVoice.CutoffHz := Min(5200.0, ASampleRate * 0.42);
              LVoice.Gain := ClampVoiceGain(ASettings.Gain * IfThen(LIndex = 0, 1.35, 2.05));
              LVoice.Envelope.AttackSeconds := 0.0006;
              LVoice.Envelope.DecaySeconds := 0.22;
              LVoice.Envelope.SustainLevel := 0.0;
              LVoice.Envelope.ReleaseSeconds := 0.085;
            end
            else
            begin
              { Dry bare-hand slap / wooden cajon snap (zero snare wire buzz) }
              LVoice.Shape := wsNoise;
              LVoice.FilterModel := vfmBiquad;
              LVoice.BiquadKind := bkBandPass;
              LVoice.BiquadQ := 1.45;
              LVoice.CutoffHz := Min(IfThen(LIndex >= 5, 2350.0, 1520.0), ASampleRate * 0.38);
              LVoice.Gain := ClampVoiceGain(ASettings.Gain * IfThen(LIndex <= 1, 0.95, 1.55));
              LVoice.Envelope.AttackSeconds := 0.0005;
              LVoice.Envelope.DecaySeconds := 0.026;
              LVoice.Envelope.SustainLevel := 0.0;
              LVoice.Envelope.ReleaseSeconds := 0.015;
            end;
          pcOrchestral:
            if LIndex in [1, 3, 5] then
            begin
              { Crisp taut concert snare shell }
              FFactories[LIndex] := TPercussionSnareMembraneFactory.Create(
                ASettings.ToneHz * 1.18, 2550.0, IfThen(LIndex = 5, 0.96, 0.64), 0.48);
              LVoice.SourceFactory := FFactories[LIndex];
              LVoice.CutoffHz := Min(9800.0, ASampleRate * 0.42);
              LVoice.Gain := ClampVoiceGain(ASettings.Gain * IfThen(LIndex = 1, 0.85, 1.18));
              LVoice.Envelope.AttackSeconds := 0.0004;
              LVoice.Envelope.DecaySeconds := 0.056;
              LVoice.Envelope.SustainLevel := 0.0;
              LVoice.Envelope.ReleaseSeconds := 0.036;
            end
            else
            begin
              { Fine concert gut/wire snare clarity }
              LVoice.Shape := wsNoise;
              LVoice.FilterModel := vfmBiquad;
              LVoice.BiquadKind := bkHighPass;
              LVoice.BiquadQ := 0.85;
              LVoice.CutoffHz := Min(IfThen(LIndex >= 5, 2600.0, 3100.0), ASampleRate * 0.38);
              LVoice.Gain := ClampVoiceGain(ASettings.Gain * IfThen(LIndex = 0, 0.80, 1.02));
              LVoice.Envelope.AttackSeconds := 0.0004;
              LVoice.Envelope.DecaySeconds := IfThen(LIndex = 0, 0.045, 0.088);
              LVoice.Envelope.SustainLevel := 0.01;
              LVoice.Envelope.ReleaseSeconds := 0.048;
            end;
        else
          begin
            { pcAnalog808: Bridged-T dual-tone 808 snare + crisp analog white-noise snap }
            if LIndex in [1, 3, 5] then
            begin
              FFactories[LIndex] := TPercussionSnareMembraneFactory.Create(
                182.0, 340.0, 0.65, 0.72);
              LVoice.SourceFactory := FFactories[LIndex];
              LVoice.CutoffHz := Min(4200.0, ASampleRate * 0.40);
              LVoice.Gain := ClampVoiceGain(ASettings.Gain * IfThen(LIndex = 1, 0.90, 1.15));
              LVoice.Envelope.AttackSeconds := 0.0003;
              LVoice.Envelope.DecaySeconds := 0.068;
              LVoice.Envelope.SustainLevel := 0.0;
              LVoice.Envelope.ReleaseSeconds := 0.025;
            end
            else
            begin
              LVoice.Shape := wsNoise;
              LVoice.FilterModel := vfmBiquad;
              LVoice.BiquadKind := bkHighPass;
              LVoice.BiquadQ := 0.78;
              LVoice.CutoffHz := Min(2400.0, ASampleRate * 0.38);
              LVoice.Gain := ClampVoiceGain(ASettings.Gain * IfThen(LIndex = 0, 0.80, 0.96));
              LVoice.Envelope.AttackSeconds := 0.0003;
              LVoice.Envelope.DecaySeconds := IfThen(LIndex >= 5, 0.145, 0.115);
              LVoice.Envelope.SustainLevel := 0.0;
              LVoice.Envelope.ReleaseSeconds := 0.038;
            end;
          end;
        end;
      end
      else
      begin
        { Multi-Pitch Toms / Congas / Bongos / Orchestral Tenors / 808 Toms (keys 48/45/41) }
        LZones[LIndex].MinimumVelocity := 1;
        LZones[LIndex].MaximumVelocity := 127;
        if LIndex <= 9 then
        begin
          LZones[LIndex].MinimumKey := 48; LZones[LIndex].MaximumKey := 48; LVoice.Pan := -0.22;
        end
        else if LIndex <= 11 then
        begin
          LZones[LIndex].MinimumKey := 45; LZones[LIndex].MaximumKey := 45; LVoice.Pan := -0.04;
        end
        else
        begin
          LZones[LIndex].MinimumKey := 41; LZones[LIndex].MaximumKey := 41; LVoice.Pan := 0.24;
        end;
        if (LIndex mod 2) = 0 then
        begin
          if ASettings.Character = pcWorldHand then
          begin
            { Conga / Bongo / Surdo modal hand drums }
            LModal := DefaultModalSettings;
            LModal.Profile := mpMembrane;
            LModal.MalletHardness := 0.56;
            LModal.StrikeNoise := 0.34;
            LModal.DecaySeconds := IfThen(LIndex = 12, 0.45, 0.28);
            LModal.HighDamping := 0.56;
            LModal.PitchDropCents := 110.0;
            LModal.PitchDropSec := 0.038;
            FFactories[LIndex] := TModalSourceFactory.Create(LModal);
            LVoice.SourceFactory := FFactories[LIndex];
            SetConstFreq(LIndex, IfThen(LIndex = 8, 285.0, IfThen(LIndex = 10, 195.0, 115.0)));
          end
          else if ASettings.Character = pcBrushedJazz then
            FFactories[LIndex] := TPercussionKickBodyFactory.Create(
              IfThen(LIndex = 8, 255.0, IfThen(LIndex = 10, 195.0, 138.0)),
              IfThen(LIndex = 8, 192.0, IfThen(LIndex = 10, 146.0, 102.0)),
              IfThen(LIndex = 8, 168.0, IfThen(LIndex = 10, 126.0, 86.0)),
              0.020, 0.110, 1.15)
          else if ASettings.Character = pcAnalog808 then
            FFactories[LIndex] := TPercussionKickBodyFactory.Create(
              IfThen(LIndex = 8, 215.0, IfThen(LIndex = 10, 152.0, 96.0)),
              IfThen(LIndex = 8, 165.0, IfThen(LIndex = 10, 116.0, 74.0)),
              IfThen(LIndex = 8, 148.0, IfThen(LIndex = 10, 102.0, 64.0)),
              0.014, 0.080, 1.18)
          else
            FFactories[LIndex] := TPercussionKickBodyFactory.Create(
              IfThen(LIndex = 8, 232.0, IfThen(LIndex = 10, 178.0, 122.0)),
              IfThen(LIndex = 8, 156.0, IfThen(LIndex = 10, 118.0, 82.0)),
              IfThen(LIndex = 8, 134.0, IfThen(LIndex = 10, 98.0, 66.0)),
              0.022, 0.120, 1.20);
          LVoice.SourceFactory := FFactories[LIndex];
          LVoice.CutoffHz := Min(3200.0, ASampleRate * 0.40);
          LVoice.Gain := ClampVoiceGain(ASettings.Gain * 2.10);
          LVoice.Envelope.AttackSeconds := 0.0006;
          LVoice.Envelope.DecaySeconds := IfThen(LIndex = 12, 0.30, 0.20);
          LVoice.Envelope.SustainLevel := 0.0;
          LVoice.Envelope.ReleaseSeconds := 0.11;
        end
        else
        begin
          LVoice.Shape := wsNoise;
          LVoice.FilterModel := vfmBiquad;
          LVoice.BiquadKind := bkBandPass;
          LVoice.BiquadQ := 1.15;
          LVoice.CutoffHz := Min(IfThen(ASettings.Character = pcWorldHand, 1650.0, 2200.0), ASampleRate * 0.38);
          LVoice.Gain := ClampVoiceGain(ASettings.Gain * 1.15);
          LVoice.Envelope.AttackSeconds := 0.0005;
          LVoice.Envelope.DecaySeconds := 0.012;
          LVoice.Envelope.SustainLevel := 0.0;
          LVoice.Envelope.ReleaseSeconds := 0.008;
        end;
      end;
      LZones[LIndex].Voice := LVoice;
      Continue;
    end;

    { === Extended Multi-Tradition Hats / Ride / Shakers / Triangle / 808 Hats === }
    if (ASettings.Character in [pcBrushedJazz, pcWorldHand, pcOrchestral, pcAnalog808]) and
       (ASettings.Kind in [pkClosedHat, pkOpenHat, pkRide]) then
    begin
      if LIndex <= 2 then
      begin
        LZones[LIndex].MinimumVelocity := 1; LZones[LIndex].MaximumVelocity := 78;
      end
      else if LIndex <= 6 then
      begin
        LZones[LIndex].MinimumVelocity := 79; LZones[LIndex].MaximumVelocity := 96;
      end
      else if LIndex <= 10 then
      begin
        LZones[LIndex].MinimumVelocity := 97; LZones[LIndex].MaximumVelocity := 114;
      end
      else
      begin
        LZones[LIndex].MinimumVelocity := 115; LZones[LIndex].MaximumVelocity := 127;
      end;

      case ASettings.Character of
        pcWorldHand:
          if LIndex <= 2 then
          begin
            { Organic sand/seed shaker / maraca (soft rising grain, zero cymbal hiss) }
            LVoice.Shape := wsNoise;
            LVoice.FilterModel := vfmBiquad;
            LVoice.BiquadKind := bkBandPass;
            LVoice.BiquadQ := IfThen(LIndex = 0, 0.95, 1.65);
            LVoice.CutoffHz := Min(IfThen(LIndex = 0, 4600.0, IfThen(LIndex = 1, 6800.0, 3200.0)), ASampleRate * 0.40);
            LVoice.Gain := ClampVoiceGain(ASettings.Gain * IfThen(LIndex = 0, 2.35, 1.45));
            LVoice.Envelope.AttackSeconds := 0.0085;
            LVoice.Envelope.DecaySeconds := 0.048;
            LVoice.Envelope.SustainLevel := 0.0;
            LVoice.Envelope.ReleaseSeconds := 0.024;
          end
          else if LIndex <= 6 then
          begin
            { Wooden clave / agogo + shaker accent }
            if LIndex in [3, 4] then
            begin
              LModal := DefaultModalSettings;
              LModal.Profile := mpWoodBar;
              LModal.MalletHardness := 0.88;
              LModal.StrikeNoise := 0.25;
              LModal.DecaySeconds := 0.14;
              LModal.HighDamping := 0.55;
              FFactories[LIndex] := TModalSourceFactory.Create(LModal);
              LVoice.SourceFactory := FFactories[LIndex];
              SetConstFreq(LIndex, IfThen(LIndex = 3, 1950.0, 2480.0));
              LVoice.CutoffHz := Min(6800.0, ASampleRate * 0.42);
              LVoice.Gain := ClampVoiceGain(ASettings.Gain * 1.65);
              LVoice.Envelope.AttackSeconds := 0.0005;
              LVoice.Envelope.DecaySeconds := 0.068;
              LVoice.Envelope.SustainLevel := 0.0;
              LVoice.Envelope.ReleaseSeconds := 0.026;
            end
            else
            begin
              LVoice.Shape := wsNoise;
              LVoice.FilterModel := vfmBiquad;
              LVoice.BiquadKind := bkBandPass;
              LVoice.BiquadQ := 1.05;
              LVoice.CutoffHz := Min(5400.0, ASampleRate * 0.40);
              LVoice.Gain := ClampVoiceGain(ASettings.Gain * 1.25);
              LVoice.Envelope.AttackSeconds := 0.006;
              LVoice.Envelope.DecaySeconds := 0.075;
              LVoice.Envelope.SustainLevel := 0.0;
              LVoice.Envelope.ReleaseSeconds := 0.032;
            end;
          end
          else if LIndex <= 10 then
          begin
            { Cabasa / shekere rhythmic bead sweep }
            LVoice.Shape := wsNoise;
            LVoice.FilterModel := vfmBiquad;
            LVoice.BiquadKind := bkBandPass;
            LVoice.BiquadQ := 0.80;
            LVoice.CutoffHz := Min(IfThen((LIndex mod 2) = 0, 5200.0, 7400.0), ASampleRate * 0.41);
            LVoice.Gain := ClampVoiceGain(ASettings.Gain * 1.32);
            LVoice.Envelope.AttackSeconds := 0.012;
            LVoice.Envelope.DecaySeconds := 0.155;
            LVoice.Envelope.SustainLevel := 0.04;
            LVoice.Envelope.ReleaseSeconds := 0.055;
          end
          else
          begin
            { Resonant hand-bell / small bronze gong accent }
            if LIndex in [11, 12, 13] then
            begin
              LModal := DefaultModalSettings;
              LModal.Profile := mpGamelanBell;
              LModal.MalletHardness := 0.74;
              LModal.StrikeNoise := 0.22;
              LModal.DecaySeconds := 0.85;
              LModal.HighDamping := 0.30;
              FFactories[LIndex] := TModalSourceFactory.Create(LModal);
              LVoice.SourceFactory := FFactories[LIndex];
              SetConstFreq(LIndex, IfThen(LIndex = 11, 920.0, IfThen(LIndex = 12, 1480.0, 2150.0)));
              LVoice.CutoffHz := Min(8200.0, ASampleRate * 0.42);
              LVoice.Gain := ClampVoiceGain(ASettings.Gain * 1.08);
              LVoice.Envelope.AttackSeconds := 0.001;
              LVoice.Envelope.DecaySeconds := 0.42;
              LVoice.Envelope.SustainLevel := 0.12;
              LVoice.Envelope.ReleaseSeconds := 0.32;
            end
            else
            begin
              LVoice.Shape := wsNoise;
              LVoice.FilterModel := vfmBiquad;
              LVoice.BiquadKind := bkHighPass;
              LVoice.BiquadQ := 0.75;
              LVoice.CutoffHz := Min(4200.0, ASampleRate * 0.40);
              LVoice.Gain := ClampVoiceGain(ASettings.Gain * 1.05);
              LVoice.Envelope.AttackSeconds := 0.004;
              LVoice.Envelope.DecaySeconds := 0.22;
              LVoice.Envelope.SustainLevel := 0.06;
              LVoice.Envelope.ReleaseSeconds := 0.14;
            end;
          end;
        pcOrchestral:
          if LIndex <= 2 then
          begin
            { Orchestral woodblock / delicate metallic tick }
            if LIndex = 0 then
            begin
              LModal := DefaultModalSettings;
              LModal.Profile := mpWoodBar;
              LModal.MalletHardness := 0.82;
              LModal.StrikeNoise := 0.28;
              LModal.DecaySeconds := 0.12;
              LModal.HighDamping := 0.62;
              FFactories[LIndex] := TModalSourceFactory.Create(LModal);
              LVoice.SourceFactory := FFactories[LIndex];
              SetConstFreq(LIndex, 1180.0);
              LVoice.CutoffHz := Min(5400.0, ASampleRate * 0.42);
              LVoice.Gain := ClampVoiceGain(ASettings.Gain * 1.85);
              LVoice.Envelope.AttackSeconds := 0.0005;
              LVoice.Envelope.DecaySeconds := 0.055;
              LVoice.Envelope.SustainLevel := 0.0;
              LVoice.Envelope.ReleaseSeconds := 0.025;
            end
            else
            begin
              LVoice.Shape := wsNoise;
              LVoice.FilterModel := vfmBiquad;
              LVoice.BiquadKind := bkHighPass;
              LVoice.BiquadQ := 0.90;
              LVoice.CutoffHz := Min(5800.0, ASampleRate * 0.40);
              LVoice.Gain := ClampVoiceGain(ASettings.Gain * 1.25);
              LVoice.Envelope.AttackSeconds := 0.0008;
              LVoice.Envelope.DecaySeconds := 0.042;
              LVoice.Envelope.SustainLevel := 0.0;
              LVoice.Envelope.ReleaseSeconds := 0.022;
            end;
          end
          else if LIndex <= 6 then
          begin
            { Shimmering orchestral triangle }
            if LIndex in [3, 4] then
            begin
              LModal := DefaultModalSettings;
              LModal.Profile := mpGamelanBell;
              LModal.MalletHardness := 0.85;
              LModal.StrikeNoise := 0.18;
              LModal.DecaySeconds := 0.72;
              LModal.HighDamping := 0.18;
              LModal.Inharmonicity := 0.16;
              FFactories[LIndex] := TModalSourceFactory.Create(LModal);
              LVoice.SourceFactory := FFactories[LIndex];
              SetConstFreq(LIndex, IfThen(LIndex = 3, 2450.0, 3680.0));
              LVoice.CutoffHz := Min(11000.0, ASampleRate * 0.43);
              LVoice.Gain := ClampVoiceGain(ASettings.Gain * 1.45);
              LVoice.Envelope.AttackSeconds := 0.0005;
              LVoice.Envelope.DecaySeconds := 0.36;
              LVoice.Envelope.SustainLevel := 0.12;
              LVoice.Envelope.ReleaseSeconds := 0.24;
            end
            else
            begin
              LVoice.Shape := wsNoise;
              LVoice.FilterModel := vfmBiquad;
              LVoice.BiquadKind := bkHighPass;
              LVoice.BiquadQ := 0.85;
              LVoice.CutoffHz := Min(7400.0, ASampleRate * 0.41);
              LVoice.Gain := ClampVoiceGain(ASettings.Gain * 1.25);
              LVoice.Envelope.AttackSeconds := 0.0006;
              LVoice.Envelope.DecaySeconds := 0.12;
              LVoice.Envelope.SustainLevel := 0.04;
              LVoice.Envelope.ReleaseSeconds := 0.08;
            end;
          end
          else
          begin
            { Suspended orchestral cymbal swell / piatti crash }
            if (LIndex mod 2) = 0 then
            begin
              FFactories[LIndex] := TPercussionBronzeModalFactory.Create(IfThen(LIndex >= 11, 1520.0, 2120.0));
              LVoice.SourceFactory := FFactories[LIndex];
            end
            else
              LVoice.Shape := wsNoise;
            LVoice.FilterModel := vfmBiquad;
            LVoice.BiquadKind := bkHighPass;
            LVoice.BiquadQ := 0.65;
            LVoice.CutoffHz := Min(IfThen(LIndex >= 11, 2400.0, 3600.0), ASampleRate * 0.40);
            LVoice.Gain := ClampVoiceGain(ASettings.Gain * IfThen(LIndex >= 11, 1.45, 1.25));
            LVoice.Envelope.AttackSeconds := IfThen(LIndex >= 11, 0.004, 0.018);
            LVoice.Envelope.DecaySeconds := IfThen(LIndex >= 11, 0.48, 0.34);
            LVoice.Envelope.SustainLevel := IfThen(LIndex >= 11, 0.42, 0.24);
            LVoice.Envelope.ReleaseSeconds := IfThen(LIndex >= 11, 0.95, 0.45);
          end;
        pcBrushedJazz:
          begin
            { Dry Turkish bronze jazz ride & feathered hi-hat }
            if (LIndex mod 2) = 1 then
            begin
              FFactories[LIndex] := TPercussionBronzeModalFactory.Create(
                IfThen(LIndex <= 2, 2240.0, IfThen(LIndex <= 6, 1860.0, 1620.0)));
              LVoice.SourceFactory := FFactories[LIndex];
            end
            else
              LVoice.Shape := wsNoise;
            LVoice.FilterModel := vfmBiquad;
            LVoice.BiquadKind := bkHighPass;
            LVoice.BiquadQ := 0.78;
            LVoice.CutoffHz := Min(IfThen(LIndex <= 2, 4800.0, IfThen(LIndex <= 6, 3600.0, 2900.0)), ASampleRate * 0.40);
            LVoice.Gain := ClampVoiceGain(ASettings.Gain * IfThen(LIndex <= 2, 1.32, 1.38));
            LVoice.Envelope.AttackSeconds := 0.0008;
            LVoice.Envelope.DecaySeconds := IfThen(LIndex <= 2, 0.044, IfThen(LIndex <= 6, 0.21, IfThen(LIndex <= 10, 0.30, 0.42)));
            LVoice.Envelope.SustainLevel := IfThen(LIndex <= 2, 0.0, IfThen(LIndex <= 6, 0.12, 0.32));
            LVoice.Envelope.ReleaseSeconds := IfThen(LIndex <= 2, 0.022, IfThen(LIndex <= 6, 0.16, IfThen(LIndex <= 10, 0.045, 0.75)));
          end;
      else
        begin
          { pcAnalog808: Metallic 6-oscillator 808 hi-hats & electronic cymbal }
          if (LIndex mod 2) = 1 then
          begin
            FFactories[LIndex] := TPercussionBronzeModalFactory.Create(
              IfThen(LIndex <= 2, 3150.0, IfThen(LIndex <= 6, 2650.0, 2250.0)));
            LVoice.SourceFactory := FFactories[LIndex];
          end
          else
            LVoice.Shape := wsNoise;
          LVoice.FilterModel := vfmBiquad;
          LVoice.BiquadKind := bkHighPass;
          LVoice.BiquadQ := 0.92;
          LVoice.CutoffHz := Min(IfThen(LIndex <= 2, 6800.0, IfThen(LIndex <= 6, 5200.0, 4400.0)), ASampleRate * 0.41);
          LVoice.Gain := ClampVoiceGain(ASettings.Gain * 1.35);
          LVoice.Envelope.AttackSeconds := 0.0002;
          LVoice.Envelope.DecaySeconds := IfThen(LIndex <= 2, 0.028, IfThen(LIndex <= 6, 0.11, IfThen(LIndex <= 10, 0.24, 0.38)));
          LVoice.Envelope.SustainLevel := IfThen(LIndex <= 2, 0.0, IfThen(LIndex <= 6, 0.04, 0.22));
          LVoice.Envelope.ReleaseSeconds := IfThen(LIndex <= 2, 0.012, IfThen(LIndex <= 6, 0.045, IfThen(LIndex <= 10, 0.016, 0.42)));
        end;
      end;
      LZones[LIndex].Voice := LVoice;
      Continue;
    end;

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
              0.012, 0.068, 1.42);
            LVoice.Envelope.DecaySeconds := Min(ASettings.GateSeconds * 0.80, 0.126);
          end;
          LVoice.SourceFactory := FFactories[LIndex];
          LVoice.CutoffHz := Min(ASampleRate * 0.42, Max(ASettings.CutoffHz, 2600.0));
          { [OBS-CW-05] Headroom-calibrated kick body avoids raw stem clipping while preserving punch }
          LVoice.Gain := ClampVoiceGain(ASettings.Gain * IfThen(ASettings.Character = pcLiveRock, 1.62, 1.48));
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
          LVoice.Gain := ClampVoiceGain(ASettings.Gain * IfThen(ASettings.Character = pcLiveRock, 1.12, 1.00));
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

    { === Multi-Tier Studio & Live-Rock Snare (Ghost / Backbeat / Rimshot) + Multi-Pitch Toms === }
    if (ASettings.Character in [pcLiveRock, pcRichStudio]) and (ASettings.Kind = pkSnare) then
    begin
      if LIndex <= 1 then
      begin
        { Tier A (vel 1..64): Soft left-hand ghost wire brush tap }
        LZones[LIndex].MinimumVelocity := 1;
        LZones[LIndex].MaximumVelocity := 64;
        if LIndex = 0 then
        begin
          LVoice.Shape := wsNoise;
          LVoice.FilterModel := vfmBiquad;
          LVoice.BiquadKind := bkBandPass;
          LVoice.BiquadQ := 0.88;
          LVoice.CutoffHz := Min(IfThen(ASettings.Character = pcLiveRock, 2250.0, 2550.0), ASampleRate * 0.36);
          LVoice.Gain := ClampVoiceGain(ASettings.Gain * 1.44);
          LVoice.Envelope.AttackSeconds := 0.0010;
          LVoice.Envelope.DecaySeconds := IfThen(ASettings.Character = pcLiveRock, 0.052, 0.044);
          LVoice.Envelope.SustainLevel := 0.0;
          LVoice.Envelope.ReleaseSeconds := 0.032;
        end
        else
        begin
          FFactories[LIndex] := TPercussionSnareMembraneFactory.Create(
            ASettings.ToneHz, 2050.0, 0.26, 0.34);
          LVoice.SourceFactory := FFactories[LIndex];
          LVoice.CutoffHz := Min(7200.0, ASampleRate * 0.42);
          LVoice.Gain := ClampVoiceGain(ASettings.Gain * 1.10);
          LVoice.Envelope.AttackSeconds := 0.0008;
          LVoice.Envelope.DecaySeconds := 0.046;
          LVoice.Envelope.SustainLevel := 0.0;
          LVoice.Envelope.ReleaseSeconds := 0.024;
        end;
      end
      else if LIndex <= 4 then
      begin
        { Tier B (vel 65..112): Core cracking snare backbeat }
        LZones[LIndex].MinimumVelocity := 65;
        LZones[LIndex].MaximumVelocity := 112;
        case LIndex of
          2: begin
            LVoice.Shape := wsNoise;
            LVoice.FilterModel := vfmBiquad;
            LVoice.BiquadKind := bkBandPass;
            LVoice.BiquadQ := IfThen(ASettings.Character = pcLiveRock, 0.62, 0.66);
            LVoice.CutoffHz := Min(ASampleRate * 0.36,
              Max(580.0, Min(1260.0, ASettings.CutoffHz * 0.49)));
            LVoice.Gain := ClampVoiceGain(ASettings.Gain * IfThen(ASettings.Character = pcLiveRock, 2.55, 2.10));
            LVoice.Envelope.AttackSeconds := 0.0005;
            LVoice.Envelope.DecaySeconds := ASettings.GateSeconds * IfThen(ASettings.Character = pcLiveRock, 0.86, 0.64);
            LVoice.Envelope.SustainLevel := IfThen(ASettings.Character = pcLiveRock, 0.05, 0.01);
            LVoice.Envelope.ReleaseSeconds := Min(2.0, ASettings.ReleaseSeconds * IfThen(ASettings.Character = pcLiveRock, 1.15, 0.74));
          end;
          3: begin
            FFactories[LIndex] := TPercussionSnareMembraneFactory.Create(
              ASettings.ToneHz, IfThen(ASettings.Character = pcLiveRock, 2180.0, 2280.0),
              IfThen(ASettings.Character = pcLiveRock, 0.82, 0.84),
              IfThen(ASettings.Character = pcLiveRock, 0.54, 0.52));
            LVoice.SourceFactory := FFactories[LIndex];
            LVoice.CutoffHz := Min(IfThen(ASettings.Character = pcLiveRock, 8800.0, 6200.0), ASampleRate * 0.43);
            LVoice.Gain := ClampVoiceGain(ASettings.Gain * IfThen(ASettings.Character = pcLiveRock, 2.35, 2.15));
            LVoice.Envelope.AttackSeconds := 0.0004;
            LVoice.Envelope.DecaySeconds := Min(ASettings.GateSeconds * 0.74, IfThen(ASettings.Character = pcLiveRock, 0.094, 0.070));
            LVoice.Envelope.SustainLevel := 0.0;
            LVoice.Envelope.ReleaseSeconds := ASettings.ReleaseSeconds * IfThen(ASettings.Character = pcLiveRock, 0.75, 0.62);
          end;
        else
          begin
            { [OBS-CW-08] Tame pcRichStudio high-pass snare wire sizzle (was 7.45 kHz bright_or_harsh_top) }
            LVoice.Shape := wsNoise;
            LVoice.FilterModel := vfmBiquad;
            LVoice.BiquadKind := bkBandPass;
            LVoice.BiquadQ := IfThen(ASettings.Character = pcLiveRock, 0.68, 0.82);
            LVoice.CutoffHz := Min(IfThen(ASettings.Character = pcLiveRock, 3400.0, 2850.0), ASampleRate * 0.37);
            LVoice.Gain := ClampVoiceGain(ASettings.Gain * IfThen(ASettings.Character = pcLiveRock, 1.78, 1.18));
            LVoice.Envelope.AttackSeconds := 0.0004;
            LVoice.Envelope.DecaySeconds := ASettings.GateSeconds * IfThen(ASettings.Character = pcLiveRock, 0.76, 0.54);
            LVoice.Envelope.SustainLevel := IfThen(ASettings.Character = pcLiveRock, 0.03, 0.01);
            LVoice.Envelope.ReleaseSeconds := Min(2.0, ASettings.ReleaseSeconds * IfThen(ASettings.Character = pcLiveRock, 0.92, 0.62));
          end;
        end;
      end
      else if LIndex <= 7 then
      begin
        { Tier C (vel 113..127): Explosive studio/rock rimshot accent }
        LZones[LIndex].MinimumVelocity := 113;
        LZones[LIndex].MaximumVelocity := 127;
        case LIndex of
          5: begin
            { Rimshot dual-mode shell with sharpened woody rim ring & fierce stick bite }
            FFactories[LIndex] := TPercussionSnareMembraneFactory.Create(
              ASettings.ToneHz * 1.05, 2680.0, 1.08, 0.74);
            LVoice.SourceFactory := FFactories[LIndex];
            LVoice.CutoffHz := Min(IfThen(ASettings.Character = pcLiveRock, 9600.0, 6800.0), ASampleRate * 0.44);
            LVoice.Gain := ClampVoiceGain(ASettings.Gain * IfThen(ASettings.Character = pcLiveRock, 2.55, 2.25));
            LVoice.Envelope.AttackSeconds := 0.0003;
            LVoice.Envelope.DecaySeconds := Min(ASettings.GateSeconds * 0.88, 0.112);
            LVoice.Envelope.SustainLevel := 0.0;
            LVoice.Envelope.ReleaseSeconds := ASettings.ReleaseSeconds * 0.85;
          end;
          6: begin
            { Focused woody hoop/rim ping (1.95 kHz Q=2.4) }
            LVoice.Shape := wsNoise;
            LVoice.FilterModel := vfmBiquad;
            LVoice.BiquadKind := bkBandPass;
            LVoice.BiquadQ := 2.20;
            LVoice.CutoffHz := Min(1950.0, ASampleRate * 0.36);
            LVoice.Gain := ClampVoiceGain(ASettings.Gain * 2.75);
            LVoice.Envelope.AttackSeconds := 0.0003;
            LVoice.Envelope.DecaySeconds := 0.038;
            LVoice.Envelope.SustainLevel := 0.0;
            LVoice.Envelope.ReleaseSeconds := 0.025;
          end;
        else
          begin
            { Wide snare-wire sizzle balanced to avoid >7 kHz harsh top }
            LVoice.Shape := wsNoise;
            LVoice.FilterModel := vfmBiquad;
            LVoice.BiquadKind := bkBandPass;
            LVoice.BiquadQ := 0.75;
            LVoice.CutoffHz := Min(IfThen(ASettings.Character = pcLiveRock, 3100.0, 2750.0), ASampleRate * 0.36);
            LVoice.Gain := ClampVoiceGain(ASettings.Gain * IfThen(ASettings.Character = pcLiveRock, 1.95, 1.48));
            LVoice.Envelope.AttackSeconds := 0.0004;
            LVoice.Envelope.DecaySeconds := ASettings.GateSeconds * 0.90;
            LVoice.Envelope.SustainLevel := 0.06;
            LVoice.Envelope.ReleaseSeconds := Min(2.0, ASettings.ReleaseSeconds * 1.15);
          end;
        end;
      end
      else
      begin
        { Multi-Pitch Physical Tom-Toms routed cleanly on Part 4 (GM keys 48, 45, 41):
            8..9: High Rack Tom (key 48, 132 Hz shell, pan -0.22)
           10..11: Mid Rack Tom (key 45, 98 Hz shell, pan -0.04)
           12..13: Deep Floor Tom (key 41, 68 Hz shell, pan +0.24) }
        LZones[LIndex].MinimumVelocity := 1;
        LZones[LIndex].MaximumVelocity := 127;
        case LIndex of
          8: begin
            LZones[LIndex].MinimumKey := 48; LZones[LIndex].MaximumKey := 48;
            FFactories[LIndex] := TPercussionKickBodyFactory.Create(228.0, 154.0, 130.0, 0.018, 0.095, 1.28);
            LVoice.SourceFactory := FFactories[LIndex];
            LVoice.CutoffHz := Min(3600.0, ASampleRate * 0.40);
            LVoice.Pan := -0.22;
            LVoice.Gain := ClampVoiceGain(ASettings.Gain * 2.15);
            LVoice.Envelope.AttackSeconds := 0.0005;
            LVoice.Envelope.DecaySeconds := 0.165;
            LVoice.Envelope.SustainLevel := 0.0;
            LVoice.Envelope.ReleaseSeconds := 0.075;
          end;
          9: begin
            LZones[LIndex].MinimumKey := 48; LZones[LIndex].MaximumKey := 48;
            LVoice.Shape := wsNoise;
            LVoice.FilterModel := vfmBiquad;
            LVoice.BiquadKind := bkBandPass;
            LVoice.BiquadQ := 1.15;
            LVoice.CutoffHz := Min(2550.0, ASampleRate * 0.38);
            LVoice.Pan := -0.22;
            LVoice.Gain := ClampVoiceGain(ASettings.Gain * 1.65);
            LVoice.Envelope.AttackSeconds := 0.0004;
            LVoice.Envelope.DecaySeconds := 0.009;
            LVoice.Envelope.SustainLevel := 0.0;
            LVoice.Envelope.ReleaseSeconds := 0.008;
          end;
          10: begin
            LZones[LIndex].MinimumKey := 45; LZones[LIndex].MaximumKey := 45;
            FFactories[LIndex] := TPercussionKickBodyFactory.Create(176.0, 118.0, 98.0, 0.022, 0.115, 1.30);
            LVoice.SourceFactory := FFactories[LIndex];
            LVoice.CutoffHz := Min(3000.0, ASampleRate * 0.40);
            LVoice.Pan := -0.04;
            LVoice.Gain := ClampVoiceGain(ASettings.Gain * 2.25);
            LVoice.Envelope.AttackSeconds := 0.0005;
            LVoice.Envelope.DecaySeconds := 0.205;
            LVoice.Envelope.SustainLevel := 0.0;
            LVoice.Envelope.ReleaseSeconds := 0.095;
          end;
          11: begin
            LZones[LIndex].MinimumKey := 45; LZones[LIndex].MaximumKey := 45;
            LVoice.Shape := wsNoise;
            LVoice.FilterModel := vfmBiquad;
            LVoice.BiquadKind := bkBandPass;
            LVoice.BiquadQ := 1.10;
            LVoice.CutoffHz := Min(2150.0, ASampleRate * 0.38);
            LVoice.Pan := -0.04;
            LVoice.Gain := ClampVoiceGain(ASettings.Gain * 1.60);
            LVoice.Envelope.AttackSeconds := 0.0004;
            LVoice.Envelope.DecaySeconds := 0.010;
            LVoice.Envelope.SustainLevel := 0.0;
            LVoice.Envelope.ReleaseSeconds := 0.009;
          end;
          12: begin
            LZones[LIndex].MinimumKey := 41; LZones[LIndex].MaximumKey := 41;
            FFactories[LIndex] := TPercussionKickBodyFactory.Create(126.0, 84.0, 68.0, 0.028, 0.145, 1.34);
            LVoice.SourceFactory := FFactories[LIndex];
            LVoice.CutoffHz := Min(2400.0, ASampleRate * 0.38);
            LVoice.Pan := 0.24;
            LVoice.Gain := ClampVoiceGain(ASettings.Gain * 2.38);
            LVoice.Envelope.AttackSeconds := 0.0006;
            LVoice.Envelope.DecaySeconds := 0.285;
            LVoice.Envelope.SustainLevel := 0.0;
            LVoice.Envelope.ReleaseSeconds := 0.135;
          end;
        else
          begin
            LZones[LIndex].MinimumKey := 41; LZones[LIndex].MaximumKey := 41;
            LVoice.Shape := wsNoise;
            LVoice.FilterModel := vfmBiquad;
            LVoice.BiquadKind := bkBandPass;
            LVoice.BiquadQ := 1.00;
            LVoice.CutoffHz := Min(1650.0, ASampleRate * 0.36);
            LVoice.Pan := 0.24;
            LVoice.Gain := ClampVoiceGain(ASettings.Gain * 1.55);
            LVoice.Envelope.AttackSeconds := 0.0005;
            LVoice.Envelope.DecaySeconds := 0.012;
            LVoice.Envelope.SustainLevel := 0.0;
            LVoice.Envelope.ReleaseSeconds := 0.010;
          end;
        end;
      end;
      LZones[LIndex].Voice := LVoice;
      Continue;
    end;

    { === 4-Tier Studio & Live-Rock Hats / Ride / Open Hat (Chokeable) / Bronze Crash === }
    if (ASettings.Character in [pcLiveRock, pcRichStudio]) and (ASettings.Kind in [pkClosedHat, pkOpenHat, pkRide]) then
    begin
      if LIndex <= 2 then
      begin
        { Tier A (vel 1..78): Tight crisp closed hi-hat chick (32..52 ms, zero wash!) }
        LZones[LIndex].MinimumVelocity := 1;
        LZones[LIndex].MaximumVelocity := 78;
        case LIndex of
          0: begin
            LVoice.Shape := wsNoise;
            LVoice.FilterModel := vfmBiquad;
            LVoice.BiquadKind := bkHighPass;
            LVoice.BiquadQ := 0.88;
            LVoice.CutoffHz := Min(Max(ASettings.CutoffHz * 0.94, 5800.0), ASampleRate * 0.41);
            LVoice.Gain := ClampVoiceGain(ASettings.Gain * 2.80);
            LVoice.Envelope.AttackSeconds := 0.0004;
            LVoice.Envelope.DecaySeconds := IfThen(ASettings.Character = pcLiveRock, 0.044, 0.036);
            LVoice.Envelope.SustainLevel := 0.0;
            LVoice.Envelope.ReleaseSeconds := 0.020;
          end;
          1: begin
            FFactories[LIndex] := TPercussionBronzeModalFactory.Create(IfThen(ASettings.Character = pcLiveRock, 2380.0, 2320.0));
            LVoice.SourceFactory := FFactories[LIndex];
            LVoice.FilterModel := vfmBiquad;
            LVoice.BiquadKind := bkHighPass;
            LVoice.BiquadQ := 0.80;
            LVoice.CutoffHz := Min(4400.0, ASampleRate * 0.39);
            LVoice.Gain := ClampVoiceGain(ASettings.Gain * 2.25);
            LVoice.Envelope.AttackSeconds := 0.0004;
            LVoice.Envelope.DecaySeconds := IfThen(ASettings.Character = pcLiveRock, 0.036, 0.030);
            LVoice.Envelope.SustainLevel := 0.0;
            LVoice.Envelope.ReleaseSeconds := 0.018;
          end;
        else
          begin
            { Crisp 2.8 ms wooden stick-tip transient (4.8..7.5 kHz) }
            LVoice.Shape := wsNoise;
            LVoice.FilterModel := vfmBiquad;
            LVoice.BiquadKind := bkBandPass;
            LVoice.BiquadQ := 1.28;
            LVoice.CutoffHz := Min(6000.0, ASampleRate * 0.39);
            LVoice.Gain := ClampVoiceGain(ASettings.Gain * 3.10);
            LVoice.Envelope.AttackSeconds := 0.0003;
            LVoice.Envelope.DecaySeconds := 0.0030;
            LVoice.Envelope.SustainLevel := 0.0;
            LVoice.Envelope.ReleaseSeconds := 0.0024;
          end;
        end;
      end
      else if LIndex <= 6 then
      begin
        { Tier B1 (vel 79..96): Controlled studio ride bow / tight hat accent (no cymbal splash!) }
        LZones[LIndex].MinimumVelocity := 79;
        LZones[LIndex].MaximumVelocity := 96;
        case LIndex of
          3: begin
            LVoice.Shape := wsNoise;
            LVoice.FilterModel := vfmBiquad;
            LVoice.BiquadKind := bkHighPass;
            LVoice.BiquadQ := 0.76;
            LVoice.CutoffHz := Min(Max(ASettings.CutoffHz * 0.76, 4400.0), ASampleRate * 0.40);
            LVoice.Gain := ClampVoiceGain(ASettings.Gain * 2.55);
            LVoice.Envelope.AttackSeconds := 0.0008;
            LVoice.Envelope.DecaySeconds := 0.165;
            LVoice.Envelope.SustainLevel := 0.08;
            LVoice.Envelope.ReleaseSeconds := 0.095;
          end;
          4, 5: begin
            if LIndex = 4 then
            begin
              FFactories[LIndex] := TPercussionBronzeModalFactory.Create(1740.0);
              LVoice.CutoffHz := Min(3200.0, ASampleRate * 0.36);
              LVoice.Gain := ClampVoiceGain(ASettings.Gain * 1.85);
              LVoice.Envelope.DecaySeconds := 0.155;
              LVoice.Envelope.ReleaseSeconds := 0.090;
            end
            else
            begin
              FFactories[LIndex] := TPercussionBronzeModalFactory.Create(2680.0);
              LVoice.CutoffHz := Min(4500.0, ASampleRate * 0.38);
              LVoice.Gain := ClampVoiceGain(ASettings.Gain * 1.70);
              LVoice.Envelope.DecaySeconds := 0.125;
              LVoice.Envelope.ReleaseSeconds := 0.075;
            end;
            LVoice.SourceFactory := FFactories[LIndex];
            LVoice.FilterModel := vfmBiquad;
            LVoice.BiquadKind := bkHighPass;
            LVoice.BiquadQ := 0.78;
            LVoice.Envelope.AttackSeconds := 0.0008;
            LVoice.Envelope.SustainLevel := 0.06;
          end;
        else
          begin
            { Focused woody ride-bow stick ping (3.4 kHz Q=1.55) }
            LVoice.Shape := wsNoise;
            LVoice.FilterModel := vfmBiquad;
            LVoice.BiquadKind := bkBandPass;
            LVoice.BiquadQ := 1.55;
            LVoice.CutoffHz := Min(3450.0, ASampleRate * 0.38);
            LVoice.Gain := ClampVoiceGain(ASettings.Gain * 3.15);
            LVoice.Envelope.AttackSeconds := 0.0003;
            LVoice.Envelope.DecaySeconds := 0.0085;
            LVoice.Envelope.SustainLevel := 0.0;
            LVoice.Envelope.ReleaseSeconds := 0.006;
          end;
        end;
      end
      else if LIndex <= 10 then
      begin
        { Tier B2 (vel 97..114): Half-open hi-hat sizzle with fast 18 ms pedal-choke release! }
        LZones[LIndex].MinimumVelocity := 97;
        LZones[LIndex].MaximumVelocity := 114;
        case LIndex of
          7: begin
            LVoice.Shape := wsNoise;
            LVoice.FilterModel := vfmBiquad;
            LVoice.BiquadKind := bkHighPass;
            LVoice.BiquadQ := 0.68;
            LVoice.CutoffHz := Min(Max(ASettings.CutoffHz * 0.68, 3750.0), ASampleRate * 0.40);
            LVoice.Gain := ClampVoiceGain(ASettings.Gain * 2.95);
            LVoice.Envelope.AttackSeconds := 0.0010;
            LVoice.Envelope.DecaySeconds := 0.285;
            LVoice.Envelope.SustainLevel := 0.30;
            LVoice.Envelope.ReleaseSeconds := 0.018;
          end;
          8, 9: begin
            if LIndex = 8 then
            begin
              FFactories[LIndex] := TPercussionBronzeModalFactory.Create(1650.0);
              LVoice.CutoffHz := Min(3000.0, ASampleRate * 0.36);
              LVoice.Gain := ClampVoiceGain(ASettings.Gain * 2.00);
              LVoice.Envelope.DecaySeconds := 0.240;
            end
            else
            begin
              FFactories[LIndex] := TPercussionBronzeModalFactory.Create(2500.0);
              LVoice.CutoffHz := Min(4200.0, ASampleRate * 0.38);
              LVoice.Gain := ClampVoiceGain(ASettings.Gain * 1.85);
              LVoice.Envelope.DecaySeconds := 0.205;
            end;
            LVoice.SourceFactory := FFactories[LIndex];
            LVoice.FilterModel := vfmBiquad;
            LVoice.BiquadKind := bkHighPass;
            LVoice.BiquadQ := 0.74;
            LVoice.Envelope.AttackSeconds := 0.0010;
            LVoice.Envelope.SustainLevel := 0.22;
            LVoice.Envelope.ReleaseSeconds := 0.018;
          end;
        else
          begin
            LVoice.Shape := wsNoise;
            LVoice.FilterModel := vfmBiquad;
            LVoice.BiquadKind := bkBandPass;
            LVoice.BiquadQ := 1.20;
            LVoice.CutoffHz := Min(5600.0, ASampleRate * 0.39);
            LVoice.Gain := ClampVoiceGain(ASettings.Gain * 3.05);
            LVoice.Envelope.AttackSeconds := 0.0003;
            LVoice.Envelope.DecaySeconds := 0.0035;
            LVoice.Envelope.SustainLevel := 0.0;
            LVoice.Envelope.ReleaseSeconds := 0.003;
          end;
        end;
      end
      else
      begin
        { Tier C (vel 115..127): Hammered bronze crash cymbal with shimmering tail }
        LZones[LIndex].MinimumVelocity := 115;
        LZones[LIndex].MaximumVelocity := 127;
        case LIndex of
          11: begin
            LVoice.Shape := wsNoise;
            LVoice.FilterModel := vfmBiquad;
            LVoice.BiquadKind := bkHighPass;
            LVoice.BiquadQ := 0.58;
            LVoice.CutoffHz := Min(Max(ASettings.CutoffHz * 0.48, 2550.0), ASampleRate * 0.38);
            LVoice.Gain := ClampVoiceGain(ASettings.Gain * 3.45);
            LVoice.Envelope.AttackSeconds := 0.0025;
            LVoice.Envelope.DecaySeconds := 0.30;
            LVoice.Envelope.SustainLevel := 0.52;
            LVoice.Envelope.ReleaseSeconds := 0.85;
          end;
          12, 13, 14: begin
            case LIndex of
              12: begin
                FFactories[LIndex] := TPercussionBronzeModalFactory.Create(1420.0);
                LVoice.CutoffHz := Min(2200.0, ASampleRate * 0.34);
                LVoice.Gain := ClampVoiceGain(ASettings.Gain * 2.00);
                LVoice.Envelope.DecaySeconds := 0.28;
                LVoice.Envelope.SustainLevel := 0.40;
                LVoice.Envelope.ReleaseSeconds := 0.70;
              end;
              13: begin
                FFactories[LIndex] := TPercussionBronzeModalFactory.Create(2050.0);
                LVoice.CutoffHz := Min(3200.0, ASampleRate * 0.36);
                LVoice.Gain := ClampVoiceGain(ASettings.Gain * 1.90);
                LVoice.Envelope.DecaySeconds := 0.25;
                LVoice.Envelope.SustainLevel := 0.36;
                LVoice.Envelope.ReleaseSeconds := 0.64;
              end;
            else
              begin
                FFactories[LIndex] := TPercussionBronzeModalFactory.Create(2560.0);
                LVoice.CutoffHz := Min(4400.0, ASampleRate * 0.38);
                LVoice.Gain := ClampVoiceGain(ASettings.Gain * 1.72);
                LVoice.Envelope.DecaySeconds := 0.22;
                LVoice.Envelope.SustainLevel := 0.32;
                LVoice.Envelope.ReleaseSeconds := 0.56;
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
            LVoice.Shape := wsNoise;
            LVoice.FilterModel := vfmBiquad;
            LVoice.BiquadKind := bkBandPass;
            LVoice.BiquadQ := 1.05;
            LVoice.CutoffHz := Min(5200.0, ASampleRate * 0.39);
            LVoice.Gain := ClampVoiceGain(ASettings.Gain * 3.15);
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

    { === Preserved pcStandard Snare Tom-Tom key zones (keys 48/45/41 on Part 4) === }
    if (ASettings.Character = pcStandard) and (ASettings.Kind = pkSnare) and (LIndex >= 2) then
    begin
      case LIndex of
        2, 3: begin
          LZones[LIndex].MinimumKey := 48;
          LZones[LIndex].MaximumKey := 48;
          LVoice.Pan := -0.18;
          if LIndex = 2 then
          begin
            FFactories[LIndex] := TPercussionKickBodyFactory.Create(166.0, 128.0, 112.0, 0.012, 0.095, 1.12);
            LVoice.SourceFactory := FFactories[LIndex];
            LVoice.CutoffHz := Min(ASampleRate * 0.42, 2400.0);
            LVoice.Gain := ClampVoiceGain(ASettings.Gain * 1.45);
            LVoice.Envelope.AttackSeconds := 0.0005;
            LVoice.Envelope.DecaySeconds := 0.165;
            LVoice.Envelope.SustainLevel := 0.0;
            LVoice.Envelope.ReleaseSeconds := 0.085;
          end
          else
          begin
            LVoice.Shape := wsNoise;
            LVoice.FilterModel := vfmBiquad;
            LVoice.BiquadKind := bkBandPass;
            LVoice.BiquadQ := 1.65;
            LVoice.CutoffHz := Min(ASampleRate * 0.42, 2900.0);
            LVoice.Gain := ClampVoiceGain(ASettings.Gain * 0.85);
            LVoice.Envelope.AttackSeconds := 0.0004;
            LVoice.Envelope.DecaySeconds := 0.007;
            LVoice.Envelope.SustainLevel := 0.0;
            LVoice.Envelope.ReleaseSeconds := 0.006;
          end;
        end;
        4, 5: begin
          LZones[LIndex].MinimumKey := 45;
          LZones[LIndex].MaximumKey := 45;
          LVoice.Pan := -0.04;
          if LIndex = 4 then
          begin
            FFactories[LIndex] := TPercussionKickBodyFactory.Create(128.0, 98.0, 86.0, 0.014, 0.125, 1.15);
            LVoice.SourceFactory := FFactories[LIndex];
            LVoice.CutoffHz := Min(ASampleRate * 0.42, 2000.0);
            LVoice.Gain := ClampVoiceGain(ASettings.Gain * 1.50);
            LVoice.Envelope.AttackSeconds := 0.0005;
            LVoice.Envelope.DecaySeconds := 0.210;
            LVoice.Envelope.SustainLevel := 0.0;
            LVoice.Envelope.ReleaseSeconds := 0.105;
          end
          else
          begin
            LVoice.Shape := wsNoise;
            LVoice.FilterModel := vfmBiquad;
            LVoice.BiquadKind := bkBandPass;
            LVoice.BiquadQ := 1.55;
            LVoice.CutoffHz := Min(ASampleRate * 0.42, 2400.0);
            LVoice.Gain := ClampVoiceGain(ASettings.Gain * 0.82);
            LVoice.Envelope.AttackSeconds := 0.0004;
            LVoice.Envelope.DecaySeconds := 0.008;
            LVoice.Envelope.SustainLevel := 0.0;
            LVoice.Envelope.ReleaseSeconds := 0.007;
          end;
        end;
      else
        begin
          LZones[LIndex].MinimumKey := 41;
          LZones[LIndex].MaximumKey := 41;
          LVoice.Pan := 0.22;
          if LIndex = 6 then
          begin
            FFactories[LIndex] := TPercussionKickBodyFactory.Create(94.0, 70.0, 60.0, 0.016, 0.165, 1.18);
            LVoice.SourceFactory := FFactories[LIndex];
            LVoice.CutoffHz := Min(ASampleRate * 0.42, 1600.0);
            LVoice.Gain := ClampVoiceGain(ASettings.Gain * 1.60);
            LVoice.Envelope.AttackSeconds := 0.0006;
            LVoice.Envelope.DecaySeconds := 0.285;
            LVoice.Envelope.SustainLevel := 0.0;
            LVoice.Envelope.ReleaseSeconds := 0.135;
          end
          else
          begin
            LVoice.Shape := wsNoise;
            LVoice.FilterModel := vfmBiquad;
            LVoice.BiquadKind := bkBandPass;
            LVoice.BiquadQ := 1.45;
            LVoice.CutoffHz := Min(ASampleRate * 0.42, 1950.0);
            LVoice.Gain := ClampVoiceGain(ASettings.Gain * 0.80);
            LVoice.Envelope.AttackSeconds := 0.0005;
            LVoice.Envelope.DecaySeconds := 0.009;
            LVoice.Envelope.SustainLevel := 0.0;
            LVoice.Envelope.ReleaseSeconds := 0.008;
          end;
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
    else if ASettings.Kind = pkCowbell then
    begin
      { Metallic bell / cowbell / agogo / orchestral triangle tailored across all 7 kits }
      LVoice.FilterModel := vfmBiquad;
      LVoice.BiquadKind := bkBandPass;
      if LIndex = 0 then
      begin
        LVoice.Shape := wsSquare;
        LVoice.OscillatorQuality := oqPolynomial;
        case ASettings.Character of
          pcAnalog808:
          begin
            SetConstFreq(LIndex, 540.0);
            LVoice.CutoffHz := Min(ASampleRate * 0.42, 1180.0);
            LVoice.BiquadQ := 2.4;
            LVoice.Gain := ClampVoiceGain(ASettings.Gain * 0.52);
            LVoice.Envelope.DecaySeconds := 0.16;
            LVoice.Envelope.ReleaseSeconds := 0.11;
          end;
          pcWorldHand:
          begin
            SetConstFreq(LIndex, 640.0);
            LVoice.CutoffHz := Min(ASampleRate * 0.42, 1650.0);
            LVoice.BiquadQ := 2.2;
            LVoice.Gain := ClampVoiceGain(ASettings.Gain * 0.50);
            LVoice.Envelope.DecaySeconds := 0.22;
            LVoice.Envelope.ReleaseSeconds := 0.16;
          end;
          pcBrushedJazz:
          begin
            SetConstFreq(LIndex, 590.0);
            LVoice.CutoffHz := Min(ASampleRate * 0.42, 1380.0);
            LVoice.BiquadQ := 2.0;
            LVoice.Gain := ClampVoiceGain(ASettings.Gain * 0.44);
            LVoice.Envelope.DecaySeconds := 0.24;
            LVoice.Envelope.ReleaseSeconds := 0.18;
          end;
          pcOrchestral:
          begin
            SetConstFreq(LIndex, 1480.0);
            LVoice.CutoffHz := Min(ASampleRate * 0.42, 3400.0);
            LVoice.BiquadQ := 2.8;
            LVoice.Gain := ClampVoiceGain(ASettings.Gain * 0.42);
            LVoice.Envelope.DecaySeconds := 0.34;
            LVoice.Envelope.ReleaseSeconds := 0.26;
          end;
        else
          begin
            SetConstFreq(LIndex, 560.0);
            LVoice.CutoffHz := Min(ASampleRate * 0.42, 1420.0);
            LVoice.BiquadQ := 2.1;
            LVoice.Gain := ClampVoiceGain(ASettings.Gain * 0.56);
            LVoice.Envelope.DecaySeconds := 0.17;
            LVoice.Envelope.ReleaseSeconds := 0.12;
          end;
        end;
        LVoice.Envelope.AttackSeconds := 0.0008;
        LVoice.Envelope.SustainLevel := 0.0;
      end
      else if LIndex = 1 then
      begin
        LVoice.Shape := wsSquare;
        LVoice.OscillatorQuality := oqPolynomial;
        case ASettings.Character of
          pcAnalog808:
          begin
            SetConstFreq(LIndex, 800.0);
            LVoice.CutoffHz := Min(ASampleRate * 0.42, 1520.0);
            LVoice.BiquadQ := 2.6;
            LVoice.Gain := ClampVoiceGain(ASettings.Gain * 0.48);
            LVoice.Envelope.DecaySeconds := 0.14;
            LVoice.Envelope.ReleaseSeconds := 0.09;
          end;
          pcWorldHand:
          begin
            SetConstFreq(LIndex, 985.0);
            LVoice.CutoffHz := Min(ASampleRate * 0.42, 2280.0);
            LVoice.BiquadQ := 2.4;
            LVoice.Gain := ClampVoiceGain(ASettings.Gain * 0.44);
            LVoice.Envelope.DecaySeconds := 0.18;
            LVoice.Envelope.ReleaseSeconds := 0.13;
          end;
          pcBrushedJazz:
          begin
            SetConstFreq(LIndex, 915.0);
            LVoice.CutoffHz := Min(ASampleRate * 0.42, 1980.0);
            LVoice.BiquadQ := 2.2;
            LVoice.Gain := ClampVoiceGain(ASettings.Gain * 0.38);
            LVoice.Envelope.DecaySeconds := 0.19;
            LVoice.Envelope.ReleaseSeconds := 0.14;
          end;
          pcOrchestral:
          begin
            SetConstFreq(LIndex, 2310.0);
            LVoice.CutoffHz := Min(ASampleRate * 0.42, 4600.0);
            LVoice.BiquadQ := 3.1;
            LVoice.Gain := ClampVoiceGain(ASettings.Gain * 0.38);
            LVoice.Envelope.DecaySeconds := 0.28;
            LVoice.Envelope.ReleaseSeconds := 0.22;
          end;
        else
          begin
            SetConstFreq(LIndex, 845.0);
            LVoice.CutoffHz := Min(ASampleRate * 0.42, 1960.0);
            LVoice.BiquadQ := 2.2;
            LVoice.Gain := ClampVoiceGain(ASettings.Gain * 0.50);
            LVoice.Envelope.DecaySeconds := 0.15;
            LVoice.Envelope.ReleaseSeconds := 0.10;
          end;
        end;
        LVoice.Envelope.AttackSeconds := 0.0008;
        LVoice.Envelope.SustainLevel := 0.0;
      end
      else
      begin
        { Crisp wooden stick / beater transient }
        LVoice.Shape := wsNoise;
        LVoice.BiquadQ := 1.6;
        LVoice.CutoffHz := Min(ASampleRate * 0.42, 2900.0);
        LVoice.Gain := ClampVoiceGain(ASettings.Gain * 0.36);
        LVoice.Envelope.AttackSeconds := 0.0004;
        LVoice.Envelope.DecaySeconds := 0.011;
        LVoice.Envelope.SustainLevel := 0.0;
        LVoice.Envelope.ReleaseSeconds := 0.008;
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
    ASettings.Character in [pcRichStudio, pcLiveRock, pcBrushedJazz, pcWorldHand, pcOrchestral],
    ASettings.Kind);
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
