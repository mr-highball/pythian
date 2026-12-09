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
unit pythian.effects.studio;

{$mode delphi}
{$H+}

interface

uses
  pythian.biquad,
  pythian.delay,
  pythian.effects,
  pythian.reverb;

type
  { Pre-delayed 8-line FDN reverb with optional stable octave-up harmonic
    shimmer and dual-envelope real-time key-down ducking bloom. }
  TBloomReverbEffect = class(TAudioEffect)
  strict private
    FPreDelayL: TFractionalDelayLine;
    FPreDelayR: TFractionalDelayLine;
    FFdn: TFdnReverbEffect;
    FShimLineL: TFractionalDelayLine;
    FShimLineR: TFractionalDelayLine;
    FPreDelayFrames: Double;
    FShimWindowFrames: Integer;
    FShimPhase: Double;
    FShimPhaseInc: Double;
    FShimHpPole: Double;
    FShimHpGain: Double;
    FShimLpCoeff: Double;
    FShimHpPrevInL: Double;
    FShimHpPrevInR: Double;
    FShimHpStateL: Double;
    FShimHpStateR: Double;
    FShimLpStateL: Double;
    FShimLpStateR: Double;
    FShimFeedL: Double;
    FShimFeedR: Double;
    FFastAtkCoeff: Double;
    FFastRelCoeff: Double;
    FSlowCoeff: Double;
    FDuckAtkCoeff: Double;
    FDuckRelCoeff: Double;
    FSmoothCoeff: Double;
    FFastEnv: Double;
    FSlowEnv: Double;
    FDuckEnv: Double;
    FInitMix: Double;
    FInitDuckDepth: Double;
    FInitShimmer: Double;
    FCurMix: Double;
    FTargetMix: Double;
    FCurDuckDepth: Double;
    FTargetDuckDepth: Double;
    FCurShimmer: Double;
    FTargetShimmer: Double;
    FMaxSilenceFrames: Integer;
    FQuietFrames: Integer;
    FActive: Boolean;
    FShimmerActive: Boolean;
  public
    constructor Create(const ASampleRate: Integer;
      const ADecaySeconds, APreDelayMs, ADamping, ALowCutHz,
      ADuckDepth, ADuckReleaseMs, AShimmer, AWidth, AMix: Double);
    destructor Destroy; override;
    procedure Reset; override;
    procedure SetMix(const AMix: Double);
    procedure SetDuckDepth(const ADepth: Double);
    procedure SetShimmer(const AShimmer: Double);
    procedure Process(const ALeft, ARight: Double;
      out AOutputLeft, AOutputRight: Double); override;
    function FrameCost: Integer; override;
    function IsSilent: Boolean; override;
  end;

  { True cross-coupled stereo ping-pong analog tape echo with smooth delay slew,
    feedback LP/HP tone filters, wow/flutter modulation, and soft tape drive. }
  TTapeEchoEffect = class(TAudioEffect)
  strict private
    FLineL: TFractionalDelayLine;
    FLineR: TFractionalDelayLine;
    FMaxDelayFrames: Integer;
    FInitDelayFrames: Double;
    FInitFeedback: Double;
    FInitMix: Double;
    FCurDelayFrames: Double;
    FTargetDelayFrames: Double;
    FCurFeedback: Double;
    FTargetFeedback: Double;
    FCurMix: Double;
    FTargetMix: Double;
    FSlewCoeff: Double;
    FPingPong: Double;
    FWowDepth: Double;
    FDrive: Double;
    FSatDrive: Double;
    FLpCoeff: Double;
    FHpPole: Double;
    FHpGain: Double;
    FLpStateL: Double;
    FLpStateR: Double;
    FHpPrevInL: Double;
    FHpPrevInR: Double;
    FHpStateL: Double;
    FHpStateR: Double;
    FWowPhase: Double;
    FWowPhaseInc: Double;
    FFlutterPhase: Double;
    FFlutterPhaseInc: Double;
    FWowCos: Double;
    FWowSin: Double;
    FWowCosInc: Double;
    FWowSinInc: Double;
    FFlutCos: Double;
    FFlutSin: Double;
    FFlutCosInc: Double;
    FFlutSinInc: Double;
    FMsToFrames: Double;
    FModRenormCounter: Integer;
    FQuietFrames: Integer;
    FActive: Boolean;
  public
    constructor Create(const ASampleRate: Integer;
      const ADelayMs, AFeedback, APingPong, AToneHz, ALowCutHz,
      AWowDepth, ADrive, AMix: Double);
    destructor Destroy; override;
    procedure Reset; override;
    procedure SetDelayMsAndFeedback(const ADelayMs, AFeedback: Double);
    procedure SetMix(const AMix: Double);
    procedure Process(const ALeft, ARight: Double;
      out AOutputLeft, AOutputRight: Double); override;
    function FrameCost: Integer; override;
    function IsSilent: Boolean; override;
  end;

  { Dense studio plate/hall FDN reverb with input-triggered hold/release gate. }
  TGatedReverbEffect = class(TAudioEffect)
  strict private
    FFdn: TFdnReverbEffect;
    FHoldFrames: Integer;
    FHoldRemaining: Integer;
    FAttackStep: Double;
    FReleaseStep: Double;
    FEnvAtkCoeff: Double;
    FEnvRelCoeff: Double;
    FEnv: Double;
    FGateOpen: Double;
    FSmoothCoeff: Double;
    FInitGateAmount: Double;
    FInitMix: Double;
    FCurGateAmount: Double;
    FTargetGateAmount: Double;
    FCurMix: Double;
    FTargetMix: Double;
  public
    constructor Create(const ASampleRate: Integer;
      const ADecaySeconds, ADamping, AHoldMs, AReleaseMs,
      AGateAmount, AMix: Double);
    destructor Destroy; override;
    procedure Reset; override;
    procedure SetGateAmount(const AAmount: Double);
    procedure SetMix(const AMix: Double);
    procedure Process(const ALeft, ARight: Double;
      out AOutputLeft, AOutputRight: Double); override;
    function FrameCost: Integer; override;
    function IsSilent: Boolean; override;
  end;

  { Multi-stage (4/6/8) cascaded 1st-order all-pass notch phaser with
    mono-safe bounded stereo LFO spread and bounded feedback. }
  TPhaserEffect = class(TAudioEffect)
  strict private
    FStages: Integer;
    FPhase: Double;
    FPhaseInc: Double;
    FLfoCos: Double;
    FLfoSin: Double;
    FLfoCosInc: Double;
    FLfoSinInc: Double;
    FLfoRenormCounter: Integer;
    FPiOverRate: Double;
    FMaxFreqHz: Double;
    FDepth: Double;
    FStereoOctSpread: Double;
    FCenterHz: Double;
    FFeedback: Double;
    FMix: Double;
    FStateL: array[0..7] of Double;
    FStateR: array[0..7] of Double;
    FFbL: Double;
    FFbR: Double;
    FCachedAL: Double;
    FCachedAR: Double;
    FCoefCountdown: Integer;
    FQuietFrames: Integer;
    FActive: Boolean;
  public
    constructor Create(const ASampleRate: Integer;
      const AStages, ARateHz, ADepth, ACenterHz, AFeedback, AMix: Double);
    procedure Reset; override;
    procedure Process(const ALeft, ARight: Double;
      out AOutputLeft, AOutputRight: Double); override;
    function FrameCost: Integer; override;
    function IsSilent: Boolean; override;
  end;

  { Short modulated feedback comb stereo flanger with adjustable L/R phase. }
  TFlangerEffect = class(TAudioEffect)
  strict private
    FLineL: TFractionalDelayLine;
    FLineR: TFractionalDelayLine;
    FMaxDelayFrames: Integer;
    FMinDelayFrames: Double;
    FDepthFrames: Double;
    FPhase: Double;
    FPhaseInc: Double;
    FStereoPhaseRad: Double;
    FFeedback: Double;
    FMix: Double;
    FQuietFrames: Integer;
    FActive: Boolean;
  public
    constructor Create(const ASampleRate: Integer;
      const ARateHz, ADepthMs, AFeedback, AStereoPhaseDeg, AMix: Double);
    destructor Destroy; override;
    procedure Reset; override;
    procedure Process(const ALeft, ARight: Double;
      out AOutputLeft, AOutputRight: Double); override;
    function FrameCost: Integer; override;
    function IsSilent: Boolean; override;
  end;

  { Stereo tremolo & auto-panner with sine/triangle/soft-square morphing. }
  TTremoloEffect = class(TAudioEffect)
  strict private
    FPhase: Double;
    FPhaseInc: Double;
    FDepth: Double;
    FStereoPhaseCycles: Double;
    FShape: Double;
  public
    constructor Create(const ASampleRate: Integer;
      const ARateHz, ADepth, AStereoPhaseDeg, AShape: Double);
    procedure Reset; override;
    procedure Process(const ALeft, ARight: Double;
      out AOutputLeft, AOutputRight: Double); override;
    function FrameCost: Integer; override;
    function IsSilent: Boolean; override;
  end;

  { Envelope and LFO modulated resonant 2-pole TPT state-variable low-pass filter. }
  TAutoFilterEffect = class(TAudioEffect)
  strict private
    FCutoffHz: Double;
    FResonance: Double;
    FEnvDepth: Double;
    FLfoDepth: Double;
    FMix: Double;
    FPhase: Double;
    FPhaseInc: Double;
    FEnvAtkCoeff: Double;
    FEnvRelCoeff: Double;
    FEnv: Double;
    FIc1L: Double;
    FIc2L: Double;
    FIc1R: Double;
    FIc2R: Double;
    FQuietFrames: Integer;
    FActive: Boolean;
  public
    constructor Create(const ASampleRate: Integer;
      const ACutoffHz, AResonance, AEnvDepth, ALfoHz, ALfoDepth, AMix: Double);
    procedure Reset; override;
    procedure Process(const ALeft, ARight: Double;
      out AOutputLeft, AOutputRight: Double); override;
    function FrameCost: Integer; override;
    function IsSilent: Boolean; override;
  end;

  { Phase-matched frequency-split Mid-Side stereo imager: forces sub-bass below
    mono_below_hz to pure mono while scaling high-band stereo width cleanly.
    Optional MonoSafeMaxSideRatio (> 0) smoothly bounds Side/Mid RMS ratio when
    widening (> 1.0) so already-wide stereo stems stay mono-safe (> +0.15 corr). }
  TStereoWidthEffect = class(TAudioEffect)
  strict private
    FMidApCoef: TBiquadCoefficients;
    FSideHpCoef: TBiquadCoefficients;
    FMidApState: array[0..1] of TBiquadState;
    FSideHpState: array[0..3] of TBiquadState;
    FSmoothCoeff: Double;
    FPowEnvCoeff: Double;
    FGuardAtkCoeff: Double;
    FGuardRelCoeff: Double;
    FInitWidth: Double;
    FCurWidth: Double;
    FTargetWidth: Double;
    FMaxSideRatioSq: Double;
    FMidPow: Double;
    FSidePow: Double;
    FSafeWidth: Double;
    FQuietFrames: Integer;
    FActive: Boolean;
  public
    constructor Create(const ASampleRate: Integer;
      const AMonoBelowHz, AWidth: Double;
      const AMaxSideRatio: Double = 0.0);
    procedure Reset; override;
    procedure SetWidth(const AWidth: Double);
    procedure SetMaxSideRatio(const AMaxSideRatio: Double);
    procedure Process(const ALeft, ARight: Double;
      out AOutputLeft, AOutputRight: Double); override;
    function FrameCost: Integer; override;
    function IsSilent: Boolean; override;
  end;

  { Dual-envelope fast/slow studio transient designer with smooth peak ceiling. }
  TTransientShaperEffect = class(TAudioEffect)
  strict private
    FAttackDb: Double;
    FSustainDb: Double;
    FAtkFastAtk: Double;
    FAtkFastRel: Double;
    FAtkSlowAtk: Double;
    FAtkSlowRel: Double;
    FSustFastAtk: Double;
    FSustFastRel: Double;
    FSustSlowAtk: Double;
    FSustSlowRel: Double;
    FGainSmooth: Double;
    FAtkFastEnv: Double;
    FAtkSlowEnv: Double;
    FSustFastEnv: Double;
    FSustSlowEnv: Double;
    FGainDb: Double;
  public
    constructor Create(const ASampleRate: Integer;
      const AAttackDb, ASustainDb: Double);
    procedure Reset; override;
    procedure Process(const ALeft, ARight: Double;
      out AOutputLeft, AOutputRight: Double); override;
    function FrameCost: Integer; override;
    function IsSilent: Boolean; override;
  end;

  { Analog tape hysteresis warmth, gentle wow/flutter transport drift, and
    smooth 12 dB/oct magnetic head high-frequency rolloff. }
  TTapeWarmthEffect = class(TAudioEffect)
  strict private
    FLineL: TFractionalDelayLine;
    FLineR: TFractionalDelayLine;
    FMaxDelayFrames: Integer;
    FBaseDelayFrames: Double;
    FWarmth: Double;
    FWowFlutter: Double;
    FMix: Double;
    FDrive: Double;
    FBias: Double;
    FBiasOffset: Double;
    FGainComp: Double;
    FBumpCoeff: Double;
    FHystCoeff: Double;
    FHfCoeff: Double;
    FDcPole: Double;
    FDcGain: Double;
    FBumpL: Double;
    FBumpR: Double;
    FHystL: Double;
    FHystR: Double;
    FDcPrevInL: Double;
    FDcPrevInR: Double;
    FDcStateL: Double;
    FDcStateR: Double;
    FHf1L: Double;
    FHf1R: Double;
    FHf2L: Double;
    FHf2R: Double;
    FWowPhase: Double;
    FWowPhaseInc: Double;
    FFlutterPhase: Double;
    FFlutterPhaseInc: Double;
    FWowCos: Double;
    FWowSin: Double;
    FWowCosInc: Double;
    FWowSinInc: Double;
    FFlutCos: Double;
    FFlutSin: Double;
    FFlutCosInc: Double;
    FFlutSinInc: Double;
    FMsToFrames: Double;
    FModRenormCounter: Integer;
    FQuietFrames: Integer;
    FActive: Boolean;
  public
    constructor Create(const ASampleRate: Integer;
      const AWarmth, AWowFlutter, AHfRolloffHz, AMix: Double);
    destructor Destroy; override;
    procedure Reset; override;
    procedure Process(const ALeft, ARight: Double;
      out AOutputLeft, AOutputRight: Double); override;
    function FrameCost: Integer; override;
    function IsSilent: Boolean; override;
  end;

  TAdaptTimbreBank = record
    Alignment: Double;
    LowTiltDb: Double;
    Formant1Hz: Double;
    Formant1Db: Double;
    Formant2Hz: Double;
    Formant2Db: Double;
    HighRollHz: Double;
    OddDrive: Double;
    EvenDrive: Double;
    NoiseFuzz: Double;
    NoiseToneHz: Double;
    TransientPunch: Double;
    ModQuirk: Double;
    ModPhaseInc: Double;
    ModCosInc: Double;
    ModSinInc: Double;
    GainTrim: Double;
    HasLowTilt: Boolean;
    HasFormant1: Boolean;
    HasFormant2: Boolean;
    HasHighRoll: Boolean;
    HasDrive: Boolean;
    MonoLocked: Boolean;
    LowTiltCoef: TBiquadCoefficients;
    Formant1Coef: TBiquadCoefficients;
    Formant2Coef: TBiquadCoefficients;
    HighRollCoef: TBiquadCoefficients;
    NoiseBpCoef: TBiquadCoefficients;
    LowTiltL, LowTiltR: TBiquadState;
    Formant1L, Formant1R: TBiquadState;
    Formant2L, Formant2R: TBiquadState;
    HighRollL, HighRollR: TBiquadState;
    NoiseBpL, NoiseBpR: TBiquadState;
    PrevL, PrevR: Double;
    AaStateL, AaStateR: Double;
    DcPrevInL, DcPrevInR: Double;
    DcStateL, DcStateR: Double;
  end;

  { Experimental Adaptive Timbre Alignment operator (A * X + beta):
    Transforms a clean catalog instrument waveform toward a measured source
    recording band using linear formant/tilt transfer (A * X), 2x-oversampled
    odd/even harmonic shaping, signal-coupled envelope-following fuzz/air/noise
    micro-texture (beta, dead-silent at x = 0), dual-envelope transient contour,
    and subtle organic stereo modulation quirks — scaled continuously by
    Alignment (0 = exact dry unity bypass, 1 = full solved transfer).
    Supports click-free live per-instrument class morphing (35 ms dual-bank
    crossfade) via ApplyTransfer when WFC switches voices between sections. }
  TAdaptiveTimbreEffect = class(TAudioEffect)
  strict private
    FInitAlignment: Double;
    FInitLowTiltDb: Double;
    FInitFormant1Hz: Double;
    FInitFormant1Db: Double;
    FInitFormant2Hz: Double;
    FInitFormant2Db: Double;
    FInitHighRollHz: Double;
    FInitOddDrive: Double;
    FInitEvenDrive: Double;
    FInitNoiseFuzz: Double;
    FInitNoiseToneHz: Double;
    FInitTransientPunch: Double;
    FInitModQuirk: Double;
    FBanks: array[0..1] of TAdaptTimbreBank;
    FActiveBank: Integer;
    FPrevBank: Integer;
    FXfadePos: Integer;
    FXfadeLen: Integer;
    FAaCoeff: Double;
    FDcPole: Double;
    FDcGain: Double;
    FFastAtk: Double;
    FFastRel: Double;
    FSlowAtk: Double;
    FSlowRel: Double;
    FFastEnv: Double;
    FSlowEnv: Double;
    FNoiseStateL: Cardinal;
    FNoiseStateR: Cardinal;
    FModPhase: Double;
    FModCos: Double;
    FModSin: Double;
    FModRenormCounter: Integer;
    FQuietFrames: Integer;
    FActive: Boolean;
    procedure ConfigureBank(var ABank: TAdaptTimbreBank;
      const AAlignment, ALowTiltDb, AFormant1Hz, AFormant1Db,
      AFormant2Hz, AFormant2Db, AHighRollHz, AOddDrive, AEvenDrive,
      ANoiseFuzz, ANoiseToneHz, ATransientPunch, AModQuirk: Double);
    procedure ResetBankState(var ABank: TAdaptTimbreBank);
    function ShapeSample(const X, AOddDrive, AEvenDrive: Double): Double; inline;
    procedure ProcessBank(var ABank: TAdaptTimbreBank;
      const AInL, AInR, AFastEnv, ASlowEnv, ARandL, ARandR, AModSin, AModCos: Double;
      out AOutL, AOutR: Double);
  public
    constructor Create(const ASampleRate: Integer;
      const AAlignment, ALowTiltDb, AFormant1Hz, AFormant1Db,
      AFormant2Hz, AFormant2Db, AHighRollHz, AOddDrive, AEvenDrive,
      ANoiseFuzz, ANoiseToneHz, ATransientPunch, AModQuirk: Double);
    destructor Destroy; override;
    procedure ApplyTransfer(
      const AAlignment, ALowTiltDb, AFormant1Hz, AFormant1Db,
      AFormant2Hz, AFormant2Db, AHighRollHz, AOddDrive, AEvenDrive,
      ANoiseFuzz, ANoiseToneHz, ATransientPunch, AModQuirk: Double);
    procedure Reset; override;
    procedure Process(const ALeft, ARight: Double;
      out AOutputLeft, AOutputRight: Double); override;
    function FrameCost: Integer; override;
    function IsSilent: Boolean; override;
  end;

implementation

uses
  Math,
  pythian.audio,
  pythian.dynamics;

const
  CStudioLn2 = 0.69314718055994530942;
  CStudioLn10Over20 = 0.11512925464970228420;
  { Precomputed stereo wow/flutter phase offsets:
    TapeEcho flutter +0.31 cycles; TapeWarmth wow +0.17, flutter +0.29 cycles }
  CEchoFlutOffCos = -0.36812455268467796;  { Cos(2*Pi*0.31) }
  CEchoFlutOffSin =  0.92977648588825146;  { Sin(2*Pi*0.31) }
  CWarmWowOffCos  =  0.48175367410171532;  { Cos(2*Pi*0.17) }
  CWarmWowOffSin  =  0.87630668004386358;  { Sin(2*Pi*0.17) }
  CWarmFlutOffCos = -0.24868988716485479;  { Cos(2*Pi*0.29) }
  CWarmFlutOffSin =  0.96858316112863112;  { Sin(2*Pi*0.29) }

procedure RaiseStudioMagnitudeError(const AValue: Double;
  const AName: {$ifdef pas2js}String{$else}PChar{$endif});
begin
  RequireFinite(AValue, String(AName));
  raise EAudio.Create(String(AName) + ' exceeds magnitude bound');
end;

procedure CheckStudioMagnitude(const AValue: Double;
  const AName: {$ifdef pas2js}String{$else}PChar{$endif}); inline;
begin
  if not IsWithinDynamicsMagnitude(AValue) then
    RaiseStudioMagnitudeError(AValue, AName);
end;

function FlushStudioTiny(const AValue: Double): Double; inline;
begin
  if Abs(AValue) < 1e-24 then
    Result := 0.0
  else
    Result := AValue;
end;

function StudioClamp(const AValue, AMin, AMax: Double): Double; inline;
begin
  if AValue < AMin then
    Result := AMin
  else if AValue > AMax then
    Result := AMax
  else
    Result := AValue;
end;

function StudioSoftTanh(const X: Double): Double; inline;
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

function StudioPortableTan(const X: Double): Double; inline;
begin
  Result := Sin(X) / Cos(X);
end;

function StudioTimeCoeff(const ASampleRate: Integer; const ASeconds: Double): Double;
begin
  if ASeconds <= 0.0 then
    Exit(0.0);
  if ASeconds * ASampleRate > 1e-6 then
    Result := Exp(-1.0 / (ASeconds * ASampleRate))
  else
    Result := 0.0;
end;

function StudioOnePoleLpCoeff(const ASampleRate: Integer; const ACutoffHz: Double): Double;
var
  LHz: Double;
begin
  LHz := StudioClamp(ACutoffHz, 1.0, ASampleRate * 0.45);
  Result := 1.0 - Exp(-2.0 * Pi * LHz / ASampleRate);
end;

procedure StudioOnePoleHpCoeffs(const ASampleRate: Integer; const ACutoffHz: Double;
  out APole, AGain: Double);
var
  LHz: Double;
begin
  LHz := StudioClamp(ACutoffHz, 1.0, ASampleRate * 0.45);
  APole := Exp(-2.0 * Pi * LHz / ASampleRate);
  AGain := 0.5 * (1.0 + APole);
end;

function StepBiquadDirect(const AInput: Double; const AState: TBiquadState;
  const ACoef: TBiquadCoefficients; out ANext: TBiquadState): Double; inline;
begin
  Result := ACoef.B0 * AInput + ACoef.B1 * AState.X1 + ACoef.B2 * AState.X2 -
    ACoef.A1 * AState.Y1 - ACoef.A2 * AState.Y2;
  Result := FlushStudioTiny(Result);
  ANext.X1 := FlushStudioTiny(AInput);
  ANext.X2 := AState.X1;
  ANext.Y1 := Result;
  ANext.Y2 := AState.Y1;
end;

function StepBiquadInPlace(const AInput: Double; var AState: TBiquadState;
  const ACoef: TBiquadCoefficients): Double; inline;
begin
  Result := ACoef.B0 * AInput + ACoef.B1 * AState.X1 + ACoef.B2 * AState.X2 -
    ACoef.A1 * AState.Y1 - ACoef.A2 * AState.Y2;
  if Abs(Result) < 1e-24 then Result := 0.0;
  AState.X2 := AState.X1;
  if Abs(AInput) < 1e-24 then AState.X1 := 0.0 else AState.X1 := AInput;
  AState.Y2 := AState.Y1;
  AState.Y1 := Result;
end;

function WrapUnitPhase(const APhase: Double): Double; inline;
begin
  if (APhase >= 0.0) and (APhase < 1.0) then
    Result := APhase
  else if (APhase >= 1.0) and (APhase < 2.0) then
    Result := APhase - 1.0
  else
    Result := APhase - Floor(APhase);
end;

function EvaluateTremoloWave(const APhaseCycles, AShape: Double): Double; inline;
var
  LP: Double;
  LSine: Double;
  LTri: Double;
  LSoftSq: Double;
  LT: Double;
begin
  LP := WrapUnitPhase(APhaseCycles);
  LSine := Sin(2.0 * Pi * LP);
  if LP < 0.25 then
    LTri := 4.0 * LP
  else if LP < 0.75 then
    LTri := 2.0 - 4.0 * LP
  else
    LTri := 4.0 * LP - 4.0;
  LSoftSq := StudioSoftTanh(4.5 * LSine) / 0.999753210848027;
  if AShape <= 0.5 then
  begin
    LT := AShape * 2.0;
    Result := (1.0 - LT) * LSine + LT * LTri;
  end
  else
  begin
    LT := (AShape - 0.5) * 2.0;
    Result := (1.0 - LT) * LTri + LT * LSoftSq;
  end;
end;

{ TBloomReverbEffect }

constructor TBloomReverbEffect.Create(const ASampleRate: Integer;
  const ADecaySeconds, APreDelayMs, ADamping, ALowCutHz,
  ADuckDepth, ADuckReleaseMs, AShimmer, AWidth, AMix: Double);
var
  LFdnSettings: TFdnReverbSettings;
  LPreCap: Integer;
begin
  inherited Create(ASampleRate);
  RequireFinite(ADecaySeconds, 'Bloom decay');
  RequireFinite(APreDelayMs, 'Bloom pre-delay');
  RequireFinite(ADamping, 'Bloom damping');
  RequireFinite(ALowCutHz, 'Bloom low-cut Hz');
  RequireFinite(ADuckDepth, 'Bloom duck depth');
  RequireFinite(ADuckReleaseMs, 'Bloom duck release');
  RequireFinite(AShimmer, 'Bloom shimmer');
  RequireFinite(AWidth, 'Bloom width');
  RequireFinite(AMix, 'Bloom mix');
  if (ADecaySeconds < 0.2) or (ADecaySeconds > 12.0) or
     (APreDelayMs < 0.0) or (APreDelayMs > 120.0) or
     (ADamping < 0.0) or (ADamping > 0.95) or
     (ALowCutHz < 40.0) or (ALowCutHz > 600.0) or (ALowCutHz >= ASampleRate * 0.5) or
     (ADuckDepth < 0.0) or (ADuckDepth > 0.85) or
     (ADuckReleaseMs < 40.0) or (ADuckReleaseMs > 800.0) or
     (AShimmer < 0.0) or (AShimmer > 1.0) or
     (AWidth < 0.0) or (AWidth > 1.0) or
     (AMix < 0.0) or (AMix > 1.0) then
  begin
    raise EAudio.Create('Bloom reverb parameters outside bounds');
  end;

  FPreDelayFrames := APreDelayMs * ASampleRate / 1000.0;
  LPreCap := Max(2, Ceil(0.120 * ASampleRate) + 2);
  FShimWindowFrames := Max(16, Round(0.048 * ASampleRate));
  FMaxSilenceFrames := Max(64, Ceil(FPreDelayFrames) + FShimWindowFrames + 16);
  FShimPhaseInc := 1.0 / FShimWindowFrames;
  StudioOnePoleHpCoeffs(ASampleRate, Max(ALowCutHz, 420.0), FShimHpPole, FShimHpGain);
  FShimLpCoeff := StudioOnePoleLpCoeff(ASampleRate, 5600.0);

  FFastAtkCoeff := StudioTimeCoeff(ASampleRate, 0.002);
  FFastRelCoeff := StudioTimeCoeff(ASampleRate, 0.035);
  FSlowCoeff := StudioTimeCoeff(ASampleRate, 0.140);
  FDuckAtkCoeff := StudioTimeCoeff(ASampleRate, 0.008);
  FDuckRelCoeff := StudioTimeCoeff(ASampleRate, ADuckReleaseMs / 1000.0);
  FSmoothCoeff := StudioTimeCoeff(ASampleRate, 0.025);

  FInitMix := AMix;
  FInitDuckDepth := ADuckDepth;
  FInitShimmer := AShimmer;

  LFdnSettings := DefaultFdnReverbSettings(ASampleRate);
  LFdnSettings.DecaySeconds := ADecaySeconds;
  LFdnSettings.Damping := ADamping;
  LFdnSettings.Diffusion := 0.78;
  LFdnSettings.LowCutHz := Min(ALowCutHz, ASampleRate * 0.40);
  LFdnSettings.ModDepthMs := 0.55;
  LFdnSettings.DryGain := 0.0;
  LFdnSettings.WetGain := 1.0;
  LFdnSettings.Width := AWidth;

  try
    FPreDelayL := TFractionalDelayLine.Create(LPreCap);
    FPreDelayR := TFractionalDelayLine.Create(LPreCap);
    FFdn := TFdnReverbEffect.Create(ASampleRate, LFdnSettings);
    FShimLineL := TFractionalDelayLine.Create(FShimWindowFrames + 4);
    FShimLineR := TFractionalDelayLine.Create(FShimWindowFrames + 4);
  except
    FShimLineR.Free;
    FShimLineL.Free;
    FFdn.Free;
    FPreDelayR.Free;
    FPreDelayL.Free;
    raise;
  end;
  Reset;
end;

destructor TBloomReverbEffect.Destroy;
begin
  FShimLineR.Free;
  FShimLineL.Free;
  FFdn.Free;
  FPreDelayR.Free;
  FPreDelayL.Free;
  inherited Destroy;
end;

procedure TBloomReverbEffect.Reset;
begin
  FPreDelayL.Reset;
  FPreDelayR.Reset;
  FFdn.Reset;
  FShimLineL.Reset;
  FShimLineR.Reset;
  FShimPhase := 0.0;
  FShimHpPrevInL := 0.0;
  FShimHpPrevInR := 0.0;
  FShimHpStateL := 0.0;
  FShimHpStateR := 0.0;
  FShimLpStateL := 0.0;
  FShimLpStateR := 0.0;
  FShimFeedL := 0.0;
  FShimFeedR := 0.0;
  FFastEnv := 0.0;
  FSlowEnv := 0.0;
  FDuckEnv := 0.0;
  FCurMix := FInitMix;
  FTargetMix := FInitMix;
  FCurDuckDepth := FInitDuckDepth;
  FTargetDuckDepth := FInitDuckDepth;
  FCurShimmer := FInitShimmer;
  FTargetShimmer := FInitShimmer;
  FShimmerActive := FInitShimmer > 1e-9;
  FActive := False;
  FQuietFrames := 0;
end;

procedure TBloomReverbEffect.SetMix(const AMix: Double);
begin
  RequireFinite(AMix, 'Bloom mix');
  if (AMix < 0.0) or (AMix > 1.0) then
    raise EAudio.Create('Bloom mix must be 0..1');
  FTargetMix := AMix;
end;

procedure TBloomReverbEffect.SetDuckDepth(const ADepth: Double);
begin
  RequireFinite(ADepth, 'Bloom duck depth');
  if (ADepth < 0.0) or (ADepth > 0.85) then
    raise EAudio.Create('Bloom duck depth must be 0..0.85');
  FTargetDuckDepth := ADepth;
end;

procedure TBloomReverbEffect.SetShimmer(const AShimmer: Double);
begin
  RequireFinite(AShimmer, 'Bloom shimmer');
  if (AShimmer < 0.0) or (AShimmer > 1.0) then
    raise EAudio.Create('Bloom shimmer must be 0..1');
  FTargetShimmer := AShimmer;
  if AShimmer > 1e-9 then
    FShimmerActive := True;
end;

procedure TBloomReverbEffect.Process(const ALeft, ARight: Double;
  out AOutputLeft, AOutputRight: Double);
var
  LInL, LInR: Double;
  LInMag: Double;
  LNextFast, LNextSlow, LTransient: Double;
  LFeedBoost: Double;
  LDrive, LTargetDuck, LNextDuckEnv: Double;
  LNextMix, LNextDuckDepth, LNextShimmer: Double;
  LFeedL, LFeedR: Double;
  LPreOutL, LPreOutR: Double;
  LTankInL, LTankInR: Double;
  LWetL, LWetR: Double;
  LPhaseA, LPhaseB, LDelayA, LDelayB: Double;
  LWinA, LWinB: Double;
  LShiftL, LShiftR: Double;
  LNextHpL, LNextHpR, LNextLpL, LNextLpR: Double;
  LShimCleanL, LShimCleanR: Double;
  LDuckGain: Double;
  LFinalWetL, LFinalWetR: Double;
  LOutL, LOutR: Double;
begin
  CheckStudioMagnitude(ALeft, 'Bloom reverb input');
  CheckStudioMagnitude(ARight, 'Bloom reverb input');
  LInL := ALeft;
  LInR := ARight;

  { Exact silent bypass when completely quiescent and steady }
  if (not FActive) and (LInL = 0.0) and (LInR = 0.0) and FFdn.IsSilent and
     (FCurMix = FTargetMix) and (FCurDuckDepth = FTargetDuckDepth) and
     (FCurShimmer = FTargetShimmer) then
  begin
    FShimPhase := WrapUnitPhase(FShimPhase + FShimPhaseInc);
    AOutputLeft := 0.0;
    AOutputRight := 0.0;
    Exit;
  end;

  { 1. Dual fast/slow key-down transient and real-time ducking follower }
  LInMag := Abs(LInL);
  if Abs(LInR) > LInMag then LInMag := Abs(LInR);
  if LInMag > FFastEnv then
    LNextFast := FFastAtkCoeff * FFastEnv + (1.0 - FFastAtkCoeff) * LInMag
  else
    LNextFast := FFastRelCoeff * FFastEnv + (1.0 - FFastRelCoeff) * LInMag;
  LNextSlow := FSlowCoeff * FSlowEnv + (1.0 - FSlowCoeff) * LInMag;
  LTransient := LNextFast - LNextSlow;
  if LTransient < 0.0 then LTransient := 0.0;
  LFeedBoost := LTransient * 1.4;
  if LFeedBoost > 0.35 then LFeedBoost := 0.35;
  LFeedBoost := 1.0 + LFeedBoost;

  LDrive := LInMag + 1.5 * LTransient;
  LTargetDuck := LDrive / (LDrive + 0.08);
  if LTargetDuck > FDuckEnv then
    LNextDuckEnv := FDuckAtkCoeff * FDuckEnv + (1.0 - FDuckAtkCoeff) * LTargetDuck
  else
    LNextDuckEnv := FDuckRelCoeff * FDuckEnv + (1.0 - FDuckRelCoeff) * LTargetDuck;

  if FCurMix <> FTargetMix then
    LNextMix := FTargetMix + FSmoothCoeff * (FCurMix - FTargetMix)
  else
    LNextMix := FCurMix;
  if FCurDuckDepth <> FTargetDuckDepth then
    LNextDuckDepth := FTargetDuckDepth + FSmoothCoeff * (FCurDuckDepth - FTargetDuckDepth)
  else
    LNextDuckDepth := FCurDuckDepth;
  if FCurShimmer <> FTargetShimmer then
    LNextShimmer := FTargetShimmer + FSmoothCoeff * (FCurShimmer - FTargetShimmer)
  else
    LNextShimmer := FCurShimmer;

  { 2. Pre-delay + cross-fed shimmer injection into the 8-line FDN tank }
  LFeedL := LInL * LFeedBoost;
  LFeedR := LInR * LFeedBoost;
  if FPreDelayFrames >= 1.0 then
  begin
    LPreOutL := FPreDelayL.Read(FPreDelayFrames);
    LPreOutR := FPreDelayR.Read(FPreDelayFrames);
  end
  else
  begin
    LPreOutL := LFeedL;
    LPreOutR := LFeedR;
  end;

  if FShimmerActive then
  begin
    LTankInL := LPreOutL + 0.22 * LNextShimmer * FShimFeedR;
    LTankInR := LPreOutR + 0.22 * LNextShimmer * FShimFeedL;
  end
  else
  begin
    LTankInL := LPreOutL;
    LTankInR := LPreOutR;
  end;
  CheckStudioMagnitude(LTankInL, 'Bloom reverb tank input');
  CheckStudioMagnitude(LTankInR, 'Bloom reverb tank input');

  { 3. Octave-up dual-tap Hann-windowed shimmer (bypassed cleanly when shimmer = 0) }
  if FShimmerActive then
  begin
    LPhaseA := FShimPhase;
    LPhaseB := WrapUnitPhase(LPhaseA + 0.5);
    LDelayA := 1.0 + (1.0 - LPhaseA) * (FShimWindowFrames - 2);
    LDelayB := 1.0 + (1.0 - LPhaseB) * (FShimWindowFrames - 2);
    LWinA := Sqr(Sin(Pi * LPhaseA));
    LWinB := 1.0 - LWinA;
    LShiftL := LWinA * FShimLineL.Read(LDelayA) + LWinB * FShimLineL.Read(LDelayB);
    LShiftR := LWinA * FShimLineR.Read(LDelayA) + LWinB * FShimLineR.Read(LDelayB);

    LNextHpL := FShimHpGain * (LShiftL - FShimHpPrevInL) + FShimHpPole * FShimHpStateL;
    LNextHpR := FShimHpGain * (LShiftR - FShimHpPrevInR) + FShimHpPole * FShimHpStateR;
    LNextLpL := FShimLpStateL + FShimLpCoeff * (LNextHpL - FShimLpStateL);
    LNextLpR := FShimLpStateR + FShimLpCoeff * (LNextHpR - FShimLpStateR);
    LShimCleanL := 0.85 * StudioSoftTanh(LNextLpL / 0.85);
    LShimCleanR := 0.85 * StudioSoftTanh(LNextLpR / 0.85);
  end
  else
  begin
    LShiftL := 0.0;
    LShiftR := 0.0;
    LNextHpL := 0.0;
    LNextHpR := 0.0;
    LNextLpL := 0.0;
    LNextLpR := 0.0;
    LShimCleanL := 0.0;
    LShimCleanR := 0.0;
  end;

  { 4. Run 8-line FDN (atomic internally) and apply ducked bloom envelope }
  FFdn.Process(LTankInL, LTankInR, LWetL, LWetR);

  LDuckGain := 1.0 - LNextDuckDepth * LNextDuckEnv;
  if FShimmerActive then
  begin
    LFinalWetL := (LWetL + 0.35 * LNextShimmer * LShimCleanL) * LDuckGain;
    LFinalWetR := (LWetR + 0.35 * LNextShimmer * LShimCleanR) * LDuckGain;
  end
  else
  begin
    LFinalWetL := LWetL * LDuckGain;
    LFinalWetR := LWetR * LDuckGain;
  end;
  LOutL := (1.0 - LNextMix) * LInL + LNextMix * LFinalWetL;
  LOutR := (1.0 - LNextMix) * LInR + LNextMix * LFinalWetR;
  CheckStudioMagnitude(LOutL, 'Bloom reverb output');
  CheckStudioMagnitude(LOutR, 'Bloom reverb output');

  { 5. Commit all state after all validation succeeded }
  if FPreDelayFrames >= 1.0 then
  begin
    FPreDelayL.Push(FlushStudioTiny(LFeedL));
    FPreDelayR.Push(FlushStudioTiny(LFeedR));
  end;
  if FShimmerActive then
  begin
    FShimLineL.Push(FlushStudioTiny(LWetL));
    FShimLineR.Push(FlushStudioTiny(LWetR));
    FShimHpPrevInL := FlushStudioTiny(LShiftL);
    FShimHpPrevInR := FlushStudioTiny(LShiftR);
    FShimHpStateL := FlushStudioTiny(LNextHpL);
    FShimHpStateR := FlushStudioTiny(LNextHpR);
    FShimLpStateL := FlushStudioTiny(LNextLpL);
    FShimLpStateR := FlushStudioTiny(LNextLpR);
    FShimFeedL := FlushStudioTiny(LShimCleanL);
    FShimFeedR := FlushStudioTiny(LShimCleanR);
  end;
  FShimPhase := WrapUnitPhase(FShimPhase + FShimPhaseInc);
  FFastEnv := FlushStudioTiny(LNextFast);
  FSlowEnv := FlushStudioTiny(LNextSlow);
  FDuckEnv := FlushStudioTiny(LNextDuckEnv);
  FCurMix := LNextMix;
  FCurDuckDepth := LNextDuckDepth;
  FCurShimmer := LNextShimmer;

  if (LInL <> 0.0) or (LInR <> 0.0) or (Abs(LOutL) > 1e-22) or (Abs(LOutR) > 1e-22) or
     (not FFdn.IsSilent) or (FFastEnv > 1e-20) or (FSlowEnv > 1e-20) or (FDuckEnv > 1e-20) then
  begin
    FActive := True;
    FQuietFrames := 0;
  end
  else
  begin
    Inc(FQuietFrames);
    if FQuietFrames > FMaxSilenceFrames then
    begin
      if FPreDelayFrames >= 1.0 then
      begin
        FPreDelayL.Reset;
        FPreDelayR.Reset;
      end;
      if FShimmerActive then
      begin
        FShimLineL.Reset;
        FShimLineR.Reset;
        FShimHpPrevInL := 0.0; FShimHpPrevInR := 0.0;
        FShimHpStateL := 0.0; FShimHpStateR := 0.0;
        FShimLpStateL := 0.0; FShimLpStateR := 0.0;
        FShimFeedL := 0.0; FShimFeedR := 0.0;
      end;
      FFastEnv := 0.0;
      FSlowEnv := 0.0;
      FDuckEnv := 0.0;
      FActive := False;
      FQuietFrames := 0;
    end;
  end;

  AOutputLeft := LOutL;
  AOutputRight := LOutR;
end;

function TBloomReverbEffect.FrameCost: Integer;
begin
  Result := 64;
end;

function TBloomReverbEffect.IsSilent: Boolean;
begin
  Result := (not FActive) and FFdn.IsSilent and
    (FCurMix = FTargetMix) and (FCurDuckDepth = FTargetDuckDepth) and
    (FCurShimmer = FTargetShimmer);
end;

{ TTapeEchoEffect }

constructor TTapeEchoEffect.Create(const ASampleRate: Integer;
  const ADelayMs, AFeedback, APingPong, AToneHz, ALowCutHz,
  AWowDepth, ADrive, AMix: Double);
begin
  inherited Create(ASampleRate);
  RequireFinite(ADelayMs, 'Tape echo delay ms');
  RequireFinite(AFeedback, 'Tape echo feedback');
  RequireFinite(APingPong, 'Tape echo ping-pong');
  RequireFinite(AToneHz, 'Tape echo tone Hz');
  RequireFinite(ALowCutHz, 'Tape echo low-cut Hz');
  RequireFinite(AWowDepth, 'Tape echo wow depth');
  RequireFinite(ADrive, 'Tape echo drive');
  RequireFinite(AMix, 'Tape echo mix');
  if (ADelayMs < 20.0) or (ADelayMs > 2000.0) or
     (AFeedback < 0.0) or (AFeedback > 0.90) or
     (APingPong < 0.0) or (APingPong > 1.0) or
     (AToneHz < 600.0) or (AToneHz > 16000.0) or (AToneHz >= ASampleRate * 0.5) or
     (ALowCutHz < 40.0) or (ALowCutHz > 800.0) or (ALowCutHz >= ASampleRate * 0.5) or
     (AWowDepth < 0.0) or (AWowDepth > 1.0) or
     (ADrive < 0.0) or (ADrive > 1.0) or
     (AMix < 0.0) or (AMix > 1.0) then
  begin
    raise EAudio.Create('Tape echo parameters outside bounds');
  end;

  FMaxDelayFrames := Max(4, Ceil(2.005 * ASampleRate) + 4);
  FInitDelayFrames := StudioClamp(ADelayMs * ASampleRate / 1000.0, 1.0, FMaxDelayFrames - 2);
  FInitFeedback := AFeedback;
  FInitMix := AMix;
  FSlewCoeff := StudioTimeCoeff(ASampleRate, 0.035);
  FPingPong := APingPong;
  FWowDepth := AWowDepth;
  FDrive := ADrive;
  FSatDrive := 1.0 + 1.6 * FDrive;
  FLpCoeff := StudioOnePoleLpCoeff(ASampleRate, AToneHz);
  StudioOnePoleHpCoeffs(ASampleRate, ALowCutHz, FHpPole, FHpGain);
  FWowPhaseInc := 0.55 / ASampleRate;
  FFlutterPhaseInc := 5.7 / ASampleRate;
  FWowCosInc := Cos(2.0 * Pi * FWowPhaseInc);
  FWowSinInc := Sin(2.0 * Pi * FWowPhaseInc);
  FFlutCosInc := Cos(2.0 * Pi * FFlutterPhaseInc);
  FFlutSinInc := Sin(2.0 * Pi * FFlutterPhaseInc);
  FMsToFrames := ASampleRate / 1000.0;

  try
    FLineL := TFractionalDelayLine.Create(FMaxDelayFrames);
    FLineR := TFractionalDelayLine.Create(FMaxDelayFrames);
  except
    FLineR.Free;
    FLineL.Free;
    raise;
  end;
  Reset;
end;

destructor TTapeEchoEffect.Destroy;
begin
  FLineR.Free;
  FLineL.Free;
  inherited Destroy;
end;

procedure TTapeEchoEffect.Reset;
begin
  FLineL.Reset;
  FLineR.Reset;
  FCurDelayFrames := FInitDelayFrames;
  FTargetDelayFrames := FInitDelayFrames;
  FCurFeedback := FInitFeedback;
  FTargetFeedback := FInitFeedback;
  FCurMix := FInitMix;
  FTargetMix := FInitMix;
  FLpStateL := 0.0;
  FLpStateR := 0.0;
  FHpPrevInL := 0.0;
  FHpPrevInR := 0.0;
  FHpStateL := 0.0;
  FHpStateR := 0.0;
  FWowPhase := 0.0;
  FFlutterPhase := 0.0;
  FWowCos := 1.0;
  FWowSin := 0.0;
  FFlutCos := 1.0;
  FFlutSin := 0.0;
  FModRenormCounter := 0;
  FActive := False;
  FQuietFrames := 0;
end;

procedure TTapeEchoEffect.SetDelayMsAndFeedback(const ADelayMs, AFeedback: Double);
begin
  RequireFinite(ADelayMs, 'Tape echo delay ms');
  RequireFinite(AFeedback, 'Tape echo feedback');
  if (ADelayMs < 20.0) or (ADelayMs > 2000.0) or
     (AFeedback < 0.0) or (AFeedback > 0.90) then
    raise EAudio.Create('Tape echo runtime delay/feedback outside bounds');
  FTargetDelayFrames := StudioClamp(ADelayMs * SampleRate / 1000.0, 1.0, FMaxDelayFrames - 2);
  FTargetFeedback := AFeedback;
end;

procedure TTapeEchoEffect.SetMix(const AMix: Double);
begin
  RequireFinite(AMix, 'Tape echo mix');
  if (AMix < 0.0) or (AMix > 1.0) then
    raise EAudio.Create('Tape echo mix must be 0..1');
  FTargetMix := AMix;
end;

procedure TTapeEchoEffect.Process(const ALeft, ARight: Double;
  out AOutputLeft, AOutputRight: Double);
var
  LInL, LInR: Double;
  LNextDelay, LNextFb, LNextMix: Double;
  LModMsL, LModMsR, LDelayL, LDelayR: Double;
  LReadL, LReadR: Double;
  LNextLpL, LNextLpR: Double;
  LNextHpL, LNextHpR: Double;
  LSatL, LSatR: Double;
  LInjectL, LInjectR: Double;
  LPushL, LPushR: Double;
  LOutL, LOutR: Double;
  LNextCos, LNextSin, LInvMag, LFlutR: Double;
begin
  CheckStudioMagnitude(ALeft, 'Tape echo input');
  CheckStudioMagnitude(ARight, 'Tape echo input');
  LInL := ALeft;
  LInR := ARight;

  if (not FActive) and (LInL = 0.0) and (LInR = 0.0) and
     (FCurDelayFrames = FTargetDelayFrames) and
     (FCurFeedback = FTargetFeedback) and (FCurMix = FTargetMix) then
  begin
    AOutputLeft := 0.0;
    AOutputRight := 0.0;
    Exit;
  end;

  if FCurDelayFrames <> FTargetDelayFrames then
    LNextDelay := FTargetDelayFrames + FSlewCoeff * (FCurDelayFrames - FTargetDelayFrames)
  else
    LNextDelay := FCurDelayFrames;
  if FCurFeedback <> FTargetFeedback then
    LNextFb := FTargetFeedback + FSlewCoeff * (FCurFeedback - FTargetFeedback)
  else
    LNextFb := FCurFeedback;
  if FCurMix <> FTargetMix then
    LNextMix := FTargetMix + FSlewCoeff * (FCurMix - FTargetMix)
  else
    LNextMix := FCurMix;

  if FWowDepth > 0.0 then
  begin
    LModMsL := FWowDepth * (1.25 * FWowSin + 0.20 * FFlutSin);
    LFlutR := FFlutSin * CEchoFlutOffCos + FFlutCos * CEchoFlutOffSin;
    LModMsR := FWowDepth * (1.25 * FWowCos + 0.20 * LFlutR);
    LDelayL := StudioClamp(LNextDelay + LModMsL * FMsToFrames, 1.0, FMaxDelayFrames);
    LDelayR := StudioClamp(LNextDelay + LModMsR * FMsToFrames, 1.0, FMaxDelayFrames);
  end
  else
  begin
    LDelayL := StudioClamp(LNextDelay, 1.0, FMaxDelayFrames);
    LDelayR := LDelayL;
  end;

  LReadL := FLineL.Read(LDelayL);
  LReadR := FLineR.Read(LDelayR);

  { Feedback loop 1-pole LP tone + 1-pole HP low-cut + strictly passive tanh drive }
  LNextLpL := FLpStateL + FLpCoeff * (LReadL - FLpStateL);
  LNextLpR := FLpStateR + FLpCoeff * (LReadR - FLpStateR);
  LNextHpL := FHpGain * (LNextLpL - FHpPrevInL) + FHpPole * FHpStateL;
  LNextHpR := FHpGain * (LNextLpR - FHpPrevInR) + FHpPole * FHpStateR;

  if FDrive > 0.0 then
  begin
    LSatL := StudioSoftTanh(LNextHpL * FSatDrive) / FSatDrive;
    LSatR := StudioSoftTanh(LNextHpR * FSatDrive) / FSatDrive;
  end
  else
  begin
    LSatL := LNextHpL;
    LSatR := LNextHpR;
  end;

  { True cross-coupled stereo ping-pong injection & feedback matrix }
  LInjectL := (1.0 - 0.5 * FPingPong) * LInL + 0.5 * FPingPong * LInR;
  LInjectR := (1.0 - FPingPong) * LInR;
  LPushL := LInjectL + LNextFb * ((1.0 - FPingPong) * LSatL + FPingPong * LSatR);
  LPushR := LInjectR + LNextFb * ((1.0 - FPingPong) * LSatR + FPingPong * LSatL);

  LOutL := (1.0 - LNextMix) * LInL + LNextMix * LSatL;
  LOutR := (1.0 - LNextMix) * LInR + LNextMix * LSatR;

  CheckStudioMagnitude(LPushL, 'Tape echo feedback');
  CheckStudioMagnitude(LPushR, 'Tape echo feedback');
  CheckStudioMagnitude(LOutL, 'Tape echo output');
  CheckStudioMagnitude(LOutR, 'Tape echo output');

  FLineL.Push(FlushStudioTiny(LPushL));
  FLineR.Push(FlushStudioTiny(LPushR));
  FLpStateL := FlushStudioTiny(LNextLpL);
  FLpStateR := FlushStudioTiny(LNextLpR);
  FHpPrevInL := FLpStateL;
  FHpPrevInR := FLpStateR;
  FHpStateL := FlushStudioTiny(LNextHpL);
  FHpStateR := FlushStudioTiny(LNextHpR);
  FCurDelayFrames := LNextDelay;
  FCurFeedback := LNextFb;
  FCurMix := LNextMix;
  if FWowDepth > 0.0 then
  begin
    LNextCos := FWowCos * FWowCosInc - FWowSin * FWowSinInc;
    LNextSin := FWowSin * FWowCosInc + FWowCos * FWowSinInc;
    FWowCos := LNextCos;
    FWowSin := LNextSin;
    LNextCos := FFlutCos * FFlutCosInc - FFlutSin * FFlutSinInc;
    LNextSin := FFlutSin * FFlutCosInc + FFlutCos * FFlutSinInc;
    FFlutCos := LNextCos;
    FFlutSin := LNextSin;
    Inc(FModRenormCounter);
    if FModRenormCounter >= 1024 then
    begin
      FModRenormCounter := 0;
      LInvMag := 1.0 / Sqrt(Max(1e-18, FWowCos * FWowCos + FWowSin * FWowSin));
      FWowCos := FWowCos * LInvMag; FWowSin := FWowSin * LInvMag;
      LInvMag := 1.0 / Sqrt(Max(1e-18, FFlutCos * FFlutCos + FFlutSin * FFlutSin));
      FFlutCos := FFlutCos * LInvMag; FFlutSin := FFlutSin * LInvMag;
    end;
  end;

  if (LInL <> 0.0) or (LInR <> 0.0) or (Abs(LPushL) > 1e-22) or (Abs(LPushR) > 1e-22) or
     (Abs(LSatL) > 1e-22) or (Abs(LSatR) > 1e-22) then
  begin
    FActive := True;
    FQuietFrames := 0;
  end
  else
  begin
    Inc(FQuietFrames);
    if FQuietFrames > Ceil(LNextDelay) + 128 then
    begin
      FLineL.Reset;
      FLineR.Reset;
      FLpStateL := 0.0; FLpStateR := 0.0;
      FHpPrevInL := 0.0; FHpPrevInR := 0.0;
      FHpStateL := 0.0; FHpStateR := 0.0;
      FActive := False;
      FQuietFrames := 0;
    end;
  end;

  AOutputLeft := LOutL;
  AOutputRight := LOutR;
end;

function TTapeEchoEffect.FrameCost: Integer;
begin
  Result := 16;
end;

function TTapeEchoEffect.IsSilent: Boolean;
begin
  Result := (not FActive) and
    (FCurDelayFrames = FTargetDelayFrames) and
    (FCurFeedback = FTargetFeedback) and (FCurMix = FTargetMix);
end;

{ TGatedReverbEffect }

constructor TGatedReverbEffect.Create(const ASampleRate: Integer;
  const ADecaySeconds, ADamping, AHoldMs, AReleaseMs,
  AGateAmount, AMix: Double);
var
  LFdnSettings: TFdnReverbSettings;
begin
  inherited Create(ASampleRate);
  RequireFinite(ADecaySeconds, 'Gated reverb decay');
  RequireFinite(ADamping, 'Gated reverb damping');
  RequireFinite(AHoldMs, 'Gated reverb hold ms');
  RequireFinite(AReleaseMs, 'Gated reverb release ms');
  RequireFinite(AGateAmount, 'Gated reverb gate amount');
  RequireFinite(AMix, 'Gated reverb mix');
  if (ADecaySeconds < 0.3) or (ADecaySeconds > 4.0) or
     (ADamping < 0.0) or (ADamping > 0.95) or
     (AHoldMs < 20.0) or (AHoldMs > 500.0) or
     (AReleaseMs < 15.0) or (AReleaseMs > 400.0) or
     (AGateAmount < 0.0) or (AGateAmount > 1.0) or
     (AMix < 0.0) or (AMix > 1.0) then
  begin
    raise EAudio.Create('Gated reverb parameters outside bounds');
  end;

  FHoldFrames := Max(1, Round(AHoldMs * ASampleRate / 1000.0));
  FAttackStep := 1.0 / Max(1, Round(0.0015 * ASampleRate));
  FReleaseStep := 1.0 / Max(1, Round(AReleaseMs * ASampleRate / 1000.0));
  FEnvAtkCoeff := StudioTimeCoeff(ASampleRate, 0.001);
  FEnvRelCoeff := StudioTimeCoeff(ASampleRate, 0.012);
  FSmoothCoeff := StudioTimeCoeff(ASampleRate, 0.025);
  FInitGateAmount := AGateAmount;
  FInitMix := AMix;

  LFdnSettings := DefaultFdnReverbSettings(ASampleRate);
  LFdnSettings.DecaySeconds := ADecaySeconds;
  LFdnSettings.Damping := ADamping;
  LFdnSettings.Diffusion := 0.85;
  LFdnSettings.LowCutHz := Min(180.0, ASampleRate * 0.35);
  LFdnSettings.ModDepthMs := 0.25;
  LFdnSettings.DryGain := 0.0;
  LFdnSettings.WetGain := 1.0;
  LFdnSettings.Width := 1.0;

  FFdn := TFdnReverbEffect.Create(ASampleRate, LFdnSettings);
  Reset;
end;

destructor TGatedReverbEffect.Destroy;
begin
  FFdn.Free;
  inherited Destroy;
end;

procedure TGatedReverbEffect.Reset;
begin
  FFdn.Reset;
  FHoldRemaining := 0;
  FEnv := 0.0;
  FGateOpen := 0.0;
  FCurGateAmount := FInitGateAmount;
  FTargetGateAmount := FInitGateAmount;
  FCurMix := FInitMix;
  FTargetMix := FInitMix;
end;

procedure TGatedReverbEffect.SetGateAmount(const AAmount: Double);
begin
  RequireFinite(AAmount, 'Gated reverb gate amount');
  if (AAmount < 0.0) or (AAmount > 1.0) then
    raise EAudio.Create('Gated reverb gate amount must be 0..1');
  FTargetGateAmount := AAmount;
end;

procedure TGatedReverbEffect.SetMix(const AMix: Double);
begin
  RequireFinite(AMix, 'Gated reverb mix');
  if (AMix < 0.0) or (AMix > 1.0) then
    raise EAudio.Create('Gated reverb mix must be 0..1');
  FTargetMix := AMix;
end;

procedure TGatedReverbEffect.Process(const ALeft, ARight: Double;
  out AOutputLeft, AOutputRight: Double);
const
  CTriggerThreshold = 0.015;
var
  LInL, LInR: Double;
  LPeak, LNextEnv: Double;
  LNextHold: Integer;
  LNextOpen: Double;
  LNextGateAmount, LNextMix: Double;
  LWetL, LWetR: Double;
  LEffectiveGate: Double;
  LOutL, LOutR: Double;
begin
  CheckStudioMagnitude(ALeft, 'Gated reverb input');
  CheckStudioMagnitude(ARight, 'Gated reverb input');
  LInL := ALeft;
  LInR := ARight;

  if (LInL = 0.0) and (LInR = 0.0) and IsSilent then
  begin
    AOutputLeft := 0.0;
    AOutputRight := 0.0;
    Exit;
  end;

  LPeak := Max(Abs(LInL), Abs(LInR));
  if LPeak > FEnv then
    LNextEnv := FEnvAtkCoeff * FEnv + (1.0 - FEnvAtkCoeff) * LPeak
  else
    LNextEnv := FEnvRelCoeff * FEnv + (1.0 - FEnvRelCoeff) * LPeak;

  LNextHold := FHoldRemaining;
  LNextOpen := FGateOpen;
  if (LPeak >= CTriggerThreshold) or (LNextEnv >= CTriggerThreshold) then
  begin
    LNextHold := FHoldFrames;
    LNextOpen := Min(1.0, LNextOpen + FAttackStep);
  end
  else if LNextHold > 0 then
  begin
    Dec(LNextHold);
    LNextOpen := Min(1.0, LNextOpen + FAttackStep);
  end
  else
  begin
    LNextOpen := Max(0.0, LNextOpen - FReleaseStep);
  end;

  LNextGateAmount := FTargetGateAmount + FSmoothCoeff * (FCurGateAmount - FTargetGateAmount);
  LNextMix := FTargetMix + FSmoothCoeff * (FCurMix - FTargetMix);

  FFdn.Process(LInL, LInR, LWetL, LWetR);

  LEffectiveGate := (1.0 - LNextGateAmount) + LNextGateAmount * Sqr(LNextOpen);
  LOutL := (1.0 - LNextMix) * LInL + LNextMix * (LWetL * LEffectiveGate);
  LOutR := (1.0 - LNextMix) * LInR + LNextMix * (LWetR * LEffectiveGate);
  CheckStudioMagnitude(LOutL, 'Gated reverb output');
  CheckStudioMagnitude(LOutR, 'Gated reverb output');

  FEnv := FlushStudioTiny(LNextEnv);
  FHoldRemaining := LNextHold;
  FGateOpen := LNextOpen;
  FCurGateAmount := LNextGateAmount;
  FCurMix := LNextMix;

  AOutputLeft := LOutL;
  AOutputRight := LOutR;
end;

function TGatedReverbEffect.FrameCost: Integer;
begin
  Result := 54;
end;

function TGatedReverbEffect.IsSilent: Boolean;
begin
  Result := FFdn.IsSilent and (FEnv = 0.0) and (FHoldRemaining = 0) and
    (FGateOpen = 0.0) and (FCurGateAmount = FTargetGateAmount) and
    (FCurMix = FTargetMix);
end;

{ TPhaserEffect }

constructor TPhaserEffect.Create(const ASampleRate: Integer;
  const AStages, ARateHz, ADepth, ACenterHz, AFeedback, AMix: Double);
begin
  inherited Create(ASampleRate);
  RequireFinite(AStages, 'Phaser stages');
  RequireFinite(ARateHz, 'Phaser rate Hz');
  RequireFinite(ADepth, 'Phaser depth');
  RequireFinite(ACenterHz, 'Phaser center Hz');
  RequireFinite(AFeedback, 'Phaser feedback');
  RequireFinite(AMix, 'Phaser mix');
  if (AStages < 4.0) or (AStages > 8.0) or
     (ARateHz < 0.05) or (ARateHz > 6.0) or
     (ADepth < 0.0) or (ADepth > 1.0) or
     (ACenterHz < 150.0) or (ACenterHz > 4500.0) or (ACenterHz >= ASampleRate * 0.5) or
     (AFeedback < -0.85) or (AFeedback > 0.85) or
     (AMix < 0.0) or (AMix > 1.0) then
  begin
    raise EAudio.Create('Phaser parameters outside bounds');
  end;

  if AStages < 5.0 then
    FStages := 4
  else if AStages < 7.0 then
    FStages := 6
  else
    FStages := 8;
  FPhaseInc := ARateHz / ASampleRate;
  FLfoCosInc := Cos(2.0 * Pi * FPhaseInc);
  FLfoSinInc := Sin(2.0 * Pi * FPhaseInc);
  FPiOverRate := Pi / ASampleRate;
  FMaxFreqHz := ASampleRate * 0.42;
  FDepth := ADepth;
  FCenterHz := ACenterHz;
  FFeedback := AFeedback;
  FMix := AMix;
  { Stage- and feedback-bounded complementary stereo LFO spread (in octaves):
    preserves full dramatic ±2*Depth octave notch sweep on both channels while
    bounding worst-case inter-channel all-pass phase divergence so L/R never
    invert anti-phase even on 6-8 stage high-feedback sweeps. }
  FStereoOctSpread := (0.24 * (4.0 / FStages)) * FDepth / (1.0 + 0.65 * Abs(FFeedback));
  Reset;
end;

procedure TPhaserEffect.Reset;
var
  I: Integer;
begin
  FPhase := 0.0;
  FLfoCos := 1.0;
  FLfoSin := 0.0;
  FLfoRenormCounter := 0;
  for I := 0 to 7 do
  begin
    FStateL[I] := 0.0;
    FStateR[I] := 0.0;
  end;
  FFbL := 0.0;
  FFbR := 0.0;
  FCachedAL := 0.0;
  FCachedAR := 0.0;
  FCoefCountdown := 0;
  FActive := False;
  FQuietFrames := 0;
end;

procedure TPhaserEffect.Process(const ALeft, ARight: Double;
  out AOutputLeft, AOutputRight: Double);
var
  LInL, LInR: Double;
  LLfoCore, LLfoDelta: Double;
  LOctL, LOctR: Double;
  LFreqL, LFreqR: Double;
  LTanL, LTanR, LAL, LAR: Double;
  LXL, LXR, LYL, LYR: Double;
  LNextStateL: array[0..7] of Double;
  LNextStateR: array[0..7] of Double;
  LOutL, LOutR: Double;
  LNextCos, LNextSin, LInvMag: Double;
  I: Integer;
begin
  CheckStudioMagnitude(ALeft, 'Phaser input');
  CheckStudioMagnitude(ARight, 'Phaser input');
  LInL := ALeft;
  LInR := ARight;

  if (not FActive) and (LInL = 0.0) and (LInR = 0.0) then
  begin
    AOutputLeft := 0.0;
    AOutputRight := 0.0;
    Exit;
  end;

  { Update all-pass LFO coefficients every 4 samples (0.08 ms at 48 kHz;
    LFO <= 6 Hz shifts < 0.18 deg over 4 frames — inaudible, 4x fewer Exp/Tan). }
  if FCoefCountdown <= 0 then
  begin
    LLfoCore := FLfoSin;
    LLfoDelta := FStereoOctSpread * FLfoCos;
    LOctL := 2.0 * FDepth * LLfoCore + LLfoDelta;
    LOctR := 2.0 * FDepth * LLfoCore - LLfoDelta;

    LFreqL := StudioClamp(FCenterHz * Exp(CStudioLn2 * LOctL), 40.0, FMaxFreqHz);
    LFreqR := StudioClamp(FCenterHz * Exp(CStudioLn2 * LOctR), 40.0, FMaxFreqHz);

    LTanL := StudioPortableTan(FPiOverRate * LFreqL);
    LTanR := StudioPortableTan(FPiOverRate * LFreqR);
    FCachedAL := (1.0 - LTanL) / (1.0 + LTanL);
    FCachedAR := (1.0 - LTanR) / (1.0 + LTanR);
    FCoefCountdown := 4;
  end;
  Dec(FCoefCountdown);
  LAL := FCachedAL;
  LAR := FCachedAR;

  LXL := LInL + FFeedback * FFbL;
  LXR := LInR + FFeedback * FFbR;
  for I := 0 to FStages - 1 do
  begin
    LYL := -LAL * LXL + FStateL[I];
    LNextStateL[I] := FlushStudioTiny(LXL + LAL * LYL);
    LXL := LYL;

    LYR := -LAR * LXR + FStateR[I];
    LNextStateR[I] := FlushStudioTiny(LXR + LAR * LYR);
    LXR := LYR;
  end;

  LOutL := (1.0 - FMix) * LInL + FMix * LXL;
  LOutR := (1.0 - FMix) * LInR + FMix * LXR;
  CheckStudioMagnitude(LXL, 'Phaser state');
  CheckStudioMagnitude(LXR, 'Phaser state');
  CheckStudioMagnitude(LOutL, 'Phaser output');
  CheckStudioMagnitude(LOutR, 'Phaser output');

  for I := 0 to FStages - 1 do
  begin
    FStateL[I] := LNextStateL[I];
    FStateR[I] := LNextStateR[I];
  end;
  FFbL := FlushStudioTiny(LXL);
  FFbR := FlushStudioTiny(LXR);
  LNextCos := FLfoCos * FLfoCosInc - FLfoSin * FLfoSinInc;
  LNextSin := FLfoSin * FLfoCosInc + FLfoCos * FLfoSinInc;
  Inc(FLfoRenormCounter);
  if FLfoRenormCounter >= 1024 then
  begin
    FLfoRenormCounter := 0;
    LInvMag := 1.0 / Sqrt(Max(1e-18, LNextCos * LNextCos + LNextSin * LNextSin));
    LNextCos := LNextCos * LInvMag;
    LNextSin := LNextSin * LInvMag;
  end;
  FLfoCos := LNextCos;
  FLfoSin := LNextSin;

  if (LInL <> 0.0) or (LInR <> 0.0) or (Abs(LXL) > 1e-22) or (Abs(LXR) > 1e-22) then
  begin
    FActive := True;
    FQuietFrames := 0;
  end
  else
  begin
    Inc(FQuietFrames);
    if FQuietFrames > 256 then
    begin
      for I := 0 to FStages - 1 do
      begin
        FStateL[I] := 0.0;
        FStateR[I] := 0.0;
      end;
      FFbL := 0.0;
      FFbR := 0.0;
      FCoefCountdown := 0;
      FActive := False;
      FQuietFrames := 0;
    end;
  end;

  AOutputLeft := LOutL;
  AOutputRight := LOutR;
end;

function TPhaserEffect.FrameCost: Integer;
begin
  Result := 4 + FStages * 2;
end;

function TPhaserEffect.IsSilent: Boolean;
begin
  Result := not FActive;
end;

{ TFlangerEffect }

constructor TFlangerEffect.Create(const ASampleRate: Integer;
  const ARateHz, ADepthMs, AFeedback, AStereoPhaseDeg, AMix: Double);
begin
  inherited Create(ASampleRate);
  RequireFinite(ARateHz, 'Flanger rate Hz');
  RequireFinite(ADepthMs, 'Flanger depth ms');
  RequireFinite(AFeedback, 'Flanger feedback');
  RequireFinite(AStereoPhaseDeg, 'Flanger stereo phase');
  RequireFinite(AMix, 'Flanger mix');
  if (ARateHz < 0.05) or (ARateHz > 5.0) or
     (ADepthMs < 0.2) or (ADepthMs > 8.0) or
     (AFeedback < -0.88) or (AFeedback > 0.88) or
     (AStereoPhaseDeg < 0.0) or (AStereoPhaseDeg > 180.0) or
     (AMix < 0.0) or (AMix > 1.0) then
  begin
    raise EAudio.Create('Flanger parameters outside bounds');
  end;

  FMinDelayFrames := Max(1.0, 0.5 * ASampleRate / 1000.0);
  FDepthFrames := ADepthMs * ASampleRate / 1000.0;
  FMaxDelayFrames := Max(4, Ceil(FMinDelayFrames + FDepthFrames) + 4);
  FPhaseInc := ARateHz / ASampleRate;
  FStereoPhaseRad := AStereoPhaseDeg * Pi / 180.0;
  FFeedback := AFeedback;
  FMix := AMix;

  try
    FLineL := TFractionalDelayLine.Create(FMaxDelayFrames);
    FLineR := TFractionalDelayLine.Create(FMaxDelayFrames);
  except
    FLineR.Free;
    FLineL.Free;
    raise;
  end;
  Reset;
end;

destructor TFlangerEffect.Destroy;
begin
  FLineR.Free;
  FLineL.Free;
  inherited Destroy;
end;

procedure TFlangerEffect.Reset;
begin
  FLineL.Reset;
  FLineR.Reset;
  FPhase := 0.0;
  FActive := False;
  FQuietFrames := 0;
end;

procedure TFlangerEffect.Process(const ALeft, ARight: Double;
  out AOutputLeft, AOutputRight: Double);
var
  LInL, LInR: Double;
  LModL, LModR: Double;
  LDelayL, LDelayR: Double;
  LDelayedL, LDelayedR: Double;
  LPushL, LPushR: Double;
  LOutL, LOutR: Double;
begin
  CheckStudioMagnitude(ALeft, 'Flanger input');
  CheckStudioMagnitude(ARight, 'Flanger input');
  LInL := ALeft;
  LInR := ARight;

  if (not FActive) and (LInL = 0.0) and (LInR = 0.0) then
  begin
    AOutputLeft := 0.0;
    AOutputRight := 0.0;
    Exit;
  end;

  LModL := 0.5 * (1.0 + Sin(2.0 * Pi * FPhase));
  LModR := 0.5 * (1.0 + Sin(2.0 * Pi * FPhase + FStereoPhaseRad));
  LDelayL := StudioClamp(FMinDelayFrames + FDepthFrames * LModL, 1.0, FMaxDelayFrames);
  LDelayR := StudioClamp(FMinDelayFrames + FDepthFrames * LModR, 1.0, FMaxDelayFrames);

  LDelayedL := FLineL.Read(LDelayL);
  LDelayedR := FLineR.Read(LDelayR);
  LPushL := LInL + FFeedback * LDelayedL;
  LPushR := LInR + FFeedback * LDelayedR;
  LOutL := (1.0 - FMix) * LInL + FMix * LDelayedL;
  LOutR := (1.0 - FMix) * LInR + FMix * LDelayedR;

  CheckStudioMagnitude(LPushL, 'Flanger feedback');
  CheckStudioMagnitude(LPushR, 'Flanger feedback');
  CheckStudioMagnitude(LOutL, 'Flanger output');
  CheckStudioMagnitude(LOutR, 'Flanger output');

  FLineL.Push(FlushStudioTiny(LPushL));
  FLineR.Push(FlushStudioTiny(LPushR));
  FPhase := WrapUnitPhase(FPhase + FPhaseInc);

  if (LInL <> 0.0) or (LInR <> 0.0) or (Abs(LPushL) > 1e-22) or (Abs(LPushR) > 1e-22) then
  begin
    FActive := True;
    FQuietFrames := 0;
  end
  else
  begin
    Inc(FQuietFrames);
    if FQuietFrames > FMaxDelayFrames + 64 then
    begin
      FLineL.Reset;
      FLineR.Reset;
      FActive := False;
      FQuietFrames := 0;
    end;
  end;

  AOutputLeft := LOutL;
  AOutputRight := LOutR;
end;

function TFlangerEffect.FrameCost: Integer;
begin
  Result := 12;
end;

function TFlangerEffect.IsSilent: Boolean;
begin
  Result := not FActive;
end;

{ TTremoloEffect }

constructor TTremoloEffect.Create(const ASampleRate: Integer;
  const ARateHz, ADepth, AStereoPhaseDeg, AShape: Double);
begin
  inherited Create(ASampleRate);
  RequireFinite(ARateHz, 'Tremolo rate Hz');
  RequireFinite(ADepth, 'Tremolo depth');
  RequireFinite(AStereoPhaseDeg, 'Tremolo stereo phase');
  RequireFinite(AShape, 'Tremolo shape');
  if (ARateHz < 0.1) or (ARateHz > 16.0) or
     (ADepth < 0.0) or (ADepth > 1.0) or
     (AStereoPhaseDeg < 0.0) or (AStereoPhaseDeg > 180.0) or
     (AShape < 0.0) or (AShape > 1.0) then
  begin
    raise EAudio.Create('Tremolo parameters outside bounds');
  end;

  FPhaseInc := ARateHz / ASampleRate;
  FDepth := ADepth;
  FStereoPhaseCycles := AStereoPhaseDeg / 360.0;
  FShape := AShape;
  Reset;
end;

procedure TTremoloEffect.Reset;
begin
  FPhase := 0.0;
end;

procedure TTremoloEffect.Process(const ALeft, ARight: Double;
  out AOutputLeft, AOutputRight: Double);
var
  LInL, LInR: Double;
  LWaveL, LWaveR: Double;
  LGainL, LGainR: Double;
  LOutL, LOutR: Double;
begin
  CheckStudioMagnitude(ALeft, 'Tremolo input');
  CheckStudioMagnitude(ARight, 'Tremolo input');
  LInL := ALeft;
  LInR := ARight;

  if (LInL = 0.0) and (LInR = 0.0) then
  begin
    FPhase := WrapUnitPhase(FPhase + FPhaseInc);
    AOutputLeft := 0.0;
    AOutputRight := 0.0;
    Exit;
  end;

  LWaveL := EvaluateTremoloWave(FPhase, FShape);
  LWaveR := EvaluateTremoloWave(FPhase + FStereoPhaseCycles, FShape);
  LGainL := 1.0 - FDepth * 0.5 * (1.0 - LWaveL);
  LGainR := 1.0 - FDepth * 0.5 * (1.0 - LWaveR);

  LOutL := LInL * LGainL;
  LOutR := LInR * LGainR;
  CheckStudioMagnitude(LOutL, 'Tremolo output');
  CheckStudioMagnitude(LOutR, 'Tremolo output');

  FPhase := WrapUnitPhase(FPhase + FPhaseInc);
  AOutputLeft := LOutL;
  AOutputRight := LOutR;
end;

function TTremoloEffect.FrameCost: Integer;
begin
  Result := 6;
end;

function TTremoloEffect.IsSilent: Boolean;
begin
  Result := True;
end;

{ TAutoFilterEffect }

constructor TAutoFilterEffect.Create(const ASampleRate: Integer;
  const ACutoffHz, AResonance, AEnvDepth, ALfoHz, ALfoDepth, AMix: Double);
begin
  inherited Create(ASampleRate);
  RequireFinite(ACutoffHz, 'Auto filter cutoff Hz');
  RequireFinite(AResonance, 'Auto filter resonance');
  RequireFinite(AEnvDepth, 'Auto filter envelope depth');
  RequireFinite(ALfoHz, 'Auto filter LFO Hz');
  RequireFinite(ALfoDepth, 'Auto filter LFO depth');
  RequireFinite(AMix, 'Auto filter mix');
  if (ACutoffHz < 120.0) or (ACutoffHz > 12000.0) or (ACutoffHz >= ASampleRate * 0.5) or
     (AResonance < 0.5) or (AResonance > 6.0) or
     (AEnvDepth < -1.0) or (AEnvDepth > 1.0) or
     (ALfoHz < 0.05) or (ALfoHz > 8.0) or
     (ALfoDepth < 0.0) or (ALfoDepth > 1.0) or
     (AMix < 0.0) or (AMix > 1.0) then
  begin
    raise EAudio.Create('Auto filter parameters outside bounds');
  end;

  FCutoffHz := ACutoffHz;
  FResonance := AResonance;
  FEnvDepth := AEnvDepth;
  FLfoDepth := ALfoDepth;
  FMix := AMix;
  FPhaseInc := ALfoHz / ASampleRate;
  FEnvAtkCoeff := StudioTimeCoeff(ASampleRate, 0.008);
  FEnvRelCoeff := StudioTimeCoeff(ASampleRate, 0.120);
  Reset;
end;

procedure TAutoFilterEffect.Reset;
begin
  FPhase := 0.0;
  FEnv := 0.0;
  FIc1L := 0.0;
  FIc2L := 0.0;
  FIc1R := 0.0;
  FIc2R := 0.0;
  FActive := False;
  FQuietFrames := 0;
end;

procedure TAutoFilterEffect.Process(const ALeft, ARight: Double;
  out AOutputLeft, AOutputRight: Double);
var
  LInL, LInR: Double;
  LPeak, LNextEnv, LEnvNorm: Double;
  LLfo, LOctaves, LModCutoff: Double;
  LG, LK, LA1, LA2, LA3: Double;
  LV3L, LV1L, LV2L, LNextIc1L, LNextIc2L: Double;
  LV3R, LV1R, LV2R, LNextIc1R, LNextIc2R: Double;
  LOutL, LOutR: Double;
begin
  CheckStudioMagnitude(ALeft, 'Auto filter input');
  CheckStudioMagnitude(ARight, 'Auto filter input');
  LInL := ALeft;
  LInR := ARight;

  if (not FActive) and (LInL = 0.0) and (LInR = 0.0) then
  begin
    FPhase := WrapUnitPhase(FPhase + FPhaseInc);
    AOutputLeft := 0.0;
    AOutputRight := 0.0;
    Exit;
  end;

  LPeak := Max(Abs(LInL), Abs(LInR));
  if LPeak > FEnv then
    LNextEnv := FEnvAtkCoeff * FEnv + (1.0 - FEnvAtkCoeff) * LPeak
  else
    LNextEnv := FEnvRelCoeff * FEnv + (1.0 - FEnvRelCoeff) * LPeak;
  LEnvNorm := (2.0 * LNextEnv) / (0.5 + LNextEnv);

  LLfo := Sin(2.0 * Pi * FPhase);
  LOctaves := StudioClamp(FEnvDepth * 2.5 * LEnvNorm + FLfoDepth * 1.8 * LLfo, -5.0, 5.0);
  LModCutoff := StudioClamp(FCutoffHz * Exp(CStudioLn2 * LOctaves), 25.0, SampleRate * 0.45);

  LG := StudioPortableTan(Pi * LModCutoff / SampleRate);
  LK := 1.0 / FResonance;
  LA1 := 1.0 / (1.0 + LG * (LG + LK));
  LA2 := LG * LA1;
  LA3 := LG * LA2;

  LV3L := LInL - FIc2L;
  LV1L := LA1 * FIc1L + LA2 * LV3L;
  LV2L := FIc2L + LA2 * FIc1L + LA3 * LV3L;
  LNextIc1L := FlushStudioTiny(2.0 * LV1L - FIc1L);
  LNextIc2L := FlushStudioTiny(2.0 * LV2L - FIc2L);

  LV3R := LInR - FIc2R;
  LV1R := LA1 * FIc1R + LA2 * LV3R;
  LV2R := FIc2R + LA2 * FIc1R + LA3 * LV3R;
  LNextIc1R := FlushStudioTiny(2.0 * LV1R - FIc1R);
  LNextIc2R := FlushStudioTiny(2.0 * LV2R - FIc2R);

  LOutL := (1.0 - FMix) * LInL + FMix * LV2L;
  LOutR := (1.0 - FMix) * LInR + FMix * LV2R;
  CheckStudioMagnitude(LNextIc1L, 'Auto filter state');
  CheckStudioMagnitude(LNextIc2L, 'Auto filter state');
  CheckStudioMagnitude(LNextIc1R, 'Auto filter state');
  CheckStudioMagnitude(LNextIc2R, 'Auto filter state');
  CheckStudioMagnitude(LOutL, 'Auto filter output');
  CheckStudioMagnitude(LOutR, 'Auto filter output');

  FEnv := FlushStudioTiny(LNextEnv);
  FIc1L := LNextIc1L;
  FIc2L := LNextIc2L;
  FIc1R := LNextIc1R;
  FIc2R := LNextIc2R;
  FPhase := WrapUnitPhase(FPhase + FPhaseInc);

  if (LInL <> 0.0) or (LInR <> 0.0) or (Abs(LOutL) > 1e-22) or (Abs(LOutR) > 1e-22) or
     (FEnv > 1e-20) then
  begin
    FActive := True;
    FQuietFrames := 0;
  end
  else
  begin
    Inc(FQuietFrames);
    if FQuietFrames > 256 then
    begin
      FEnv := 0.0;
      FIc1L := 0.0; FIc2L := 0.0;
      FIc1R := 0.0; FIc2R := 0.0;
      FActive := False;
      FQuietFrames := 0;
    end;
  end;

  AOutputLeft := LOutL;
  AOutputRight := LOutR;
end;

function TAutoFilterEffect.FrameCost: Integer;
begin
  Result := 10;
end;

function TAutoFilterEffect.IsSilent: Boolean;
begin
  Result := not FActive;
end;

{ TStereoWidthEffect }

constructor TStereoWidthEffect.Create(const ASampleRate: Integer;
  const AMonoBelowHz, AWidth: Double; const AMaxSideRatio: Double);
var
  LSettings: TBiquadSettings;
  LMinHz, LMaxHz: Double;
  LCrossHz: Double;
begin
  inherited Create(ASampleRate);
  RequireFinite(AMonoBelowHz, 'Stereo width mono-below Hz');
  RequireFinite(AWidth, 'Stereo width');
  RequireFinite(AMaxSideRatio, 'Stereo width max side ratio');
  if (AMonoBelowHz < 20.0) or (AMonoBelowHz > 400.0) or
     (AMonoBelowHz >= ASampleRate * 0.5) or
     (AWidth < 0.0) or (AWidth > 2.0) or
     (AMaxSideRatio < 0.0) or (AMaxSideRatio > 2.0) then
  begin
    raise EAudio.Create('Stereo width parameters outside bounds');
  end;

  BiquadFrequencyBounds(ASampleRate, LMinHz, LMaxHz);
  LCrossHz := StudioClamp(AMonoBelowHz, LMinHz, Min(LMaxHz, ASampleRate * 0.42));

  { 4x cascaded 2nd-order Butterworth HPF on Side (-48 dB/oct sub-bass mono collapse)
    paired with 2x exact phase-matched 2nd-order Butterworth All-Pass on Mid (exact 0 dB flat). }
  LSettings := DefaultBiquadSettings;
  LSettings.Kind := bkAllPass;
  LSettings.FrequencyHz := LCrossHz;
  LSettings.Q := Sqrt(0.5);
  FMidApCoef := DesignBiquad(ASampleRate, LSettings);

  LSettings.Kind := bkHighPass;
  FSideHpCoef := DesignBiquad(ASampleRate, LSettings);

  FSmoothCoeff := StudioTimeCoeff(ASampleRate, 0.025);
  FPowEnvCoeff := StudioTimeCoeff(ASampleRate, 0.020);
  FGuardAtkCoeff := StudioTimeCoeff(ASampleRate, 0.003);
  FGuardRelCoeff := StudioTimeCoeff(ASampleRate, 0.035);
  FInitWidth := AWidth;
  FMaxSideRatioSq := AMaxSideRatio * AMaxSideRatio;
  Reset;
end;

procedure TStereoWidthEffect.Reset;
var
  I: Integer;
begin
  for I := 0 to 1 do
    FMidApState[I] := Default(TBiquadState);
  for I := 0 to 3 do
    FSideHpState[I] := Default(TBiquadState);
  FCurWidth := FInitWidth;
  FTargetWidth := FInitWidth;
  FMidPow := 0.0;
  FSidePow := 0.0;
  FSafeWidth := FInitWidth;
  FActive := False;
  FQuietFrames := 0;
end;

procedure TStereoWidthEffect.SetWidth(const AWidth: Double);
begin
  RequireFinite(AWidth, 'Stereo width');
  if (AWidth < 0.0) or (AWidth > 2.0) then
    raise EAudio.Create('Stereo width must be 0..2');
  FTargetWidth := AWidth;
end;

procedure TStereoWidthEffect.SetMaxSideRatio(const AMaxSideRatio: Double);
begin
  RequireFinite(AMaxSideRatio, 'Stereo width max side ratio');
  if (AMaxSideRatio < 0.0) or (AMaxSideRatio > 2.0) then
    raise EAudio.Create('Stereo width max side ratio must be 0..2');
  FMaxSideRatioSq := AMaxSideRatio * AMaxSideRatio;
end;

procedure TStereoWidthEffect.Process(const ALeft, ARight: Double;
  out AOutputLeft, AOutputRight: Double);
var
  LInL, LInR: Double;
  LMid, LSide: Double;
  LNextMidAp: array[0..1] of TBiquadState;
  LNextSideHp: array[0..3] of TBiquadState;
  LNextWidth, LNextMidPow, LNextSidePow: Double;
  LMaxWidthSq, LTargetSafe, LNextSafeWidth: Double;
  LOutL, LOutR: Double;
  I: Integer;
begin
  CheckStudioMagnitude(ALeft, 'Stereo width input');
  CheckStudioMagnitude(ARight, 'Stereo width input');
  LInL := ALeft;
  LInR := ARight;

  if (not FActive) and (LInL = 0.0) and (LInR = 0.0) and (FCurWidth = FTargetWidth) then
  begin
    AOutputLeft := 0.0;
    AOutputRight := 0.0;
    Exit;
  end;

  LMid := 0.5 * (LInL + LInR);
  LSide := 0.5 * (LInL - LInR);

  for I := 0 to 1 do
    LMid := StepBiquadDirect(LMid, FMidApState[I], FMidApCoef, LNextMidAp[I]);
  for I := 0 to 3 do
    LSide := StepBiquadDirect(LSide, FSideHpState[I], FSideHpCoef, LNextSideHp[I]);

  if FCurWidth <> FTargetWidth then
    LNextWidth := FTargetWidth + FSmoothCoeff * (FCurWidth - FTargetWidth)
  else
    LNextWidth := FCurWidth;
  if FMaxSideRatioSq > 0.0 then
  begin
    LNextMidPow := FPowEnvCoeff * FMidPow + (1.0 - FPowEnvCoeff) * (LMid * LMid);
    LNextSidePow := FPowEnvCoeff * FSidePow + (1.0 - FPowEnvCoeff) * (LSide * LSide);
    if (LNextWidth > 1.0) and (LNextSidePow > 1e-12) then
    begin
      if LNextMidPow > 1e-12 then
      begin
        LMaxWidthSq := FMaxSideRatioSq * LNextMidPow / LNextSidePow;
        if LNextWidth * LNextWidth > LMaxWidthSq then
          LTargetSafe := Sqrt(LMaxWidthSq)
        else
          LTargetSafe := LNextWidth;
      end
      else
        LTargetSafe := 1.0;
    end
    else
      LTargetSafe := LNextWidth;

    if LTargetSafe < FSafeWidth then
      LNextSafeWidth := LTargetSafe + FGuardAtkCoeff * (FSafeWidth - LTargetSafe)
    else
      LNextSafeWidth := LTargetSafe + FGuardRelCoeff * (FSafeWidth - LTargetSafe);
  end
  else
  begin
    LNextMidPow := FMidPow;
    LNextSidePow := FSidePow;
    LNextSafeWidth := LNextWidth;
  end;

  LOutL := LMid + LNextSafeWidth * LSide;
  LOutR := LMid - LNextSafeWidth * LSide;

  CheckStudioMagnitude(LMid, 'Stereo width mid');
  CheckStudioMagnitude(LSide, 'Stereo width side');
  CheckStudioMagnitude(LOutL, 'Stereo width output');
  CheckStudioMagnitude(LOutR, 'Stereo width output');

  for I := 0 to 1 do
    FMidApState[I] := LNextMidAp[I];
  for I := 0 to 3 do
    FSideHpState[I] := LNextSideHp[I];
  FCurWidth := LNextWidth;
  FMidPow := FlushStudioTiny(LNextMidPow);
  FSidePow := FlushStudioTiny(LNextSidePow);
  FSafeWidth := LNextSafeWidth;

  if (LInL <> 0.0) or (LInR <> 0.0) or (Abs(LOutL) > 1e-22) or (Abs(LOutR) > 1e-22) then
  begin
    FActive := True;
    FQuietFrames := 0;
  end
  else
  begin
    Inc(FQuietFrames);
    if FQuietFrames > 256 then
    begin
      for I := 0 to 1 do FMidApState[I] := Default(TBiquadState);
      for I := 0 to 3 do FSideHpState[I] := Default(TBiquadState);
      FMidPow := 0.0;
      FSidePow := 0.0;
      FSafeWidth := FCurWidth;
      FActive := False;
      FQuietFrames := 0;
    end;
  end;

  AOutputLeft := LOutL;
  AOutputRight := LOutR;
end;

function TStereoWidthEffect.FrameCost: Integer;
begin
  Result := 12;
end;

function TStereoWidthEffect.IsSilent: Boolean;
begin
  Result := (not FActive) and (FCurWidth = FTargetWidth);
end;

{ TTransientShaperEffect }

constructor TTransientShaperEffect.Create(const ASampleRate: Integer;
  const AAttackDb, ASustainDb: Double);
begin
  inherited Create(ASampleRate);
  RequireFinite(AAttackDb, 'Transient attack dB');
  RequireFinite(ASustainDb, 'Transient sustain dB');
  if (AAttackDb < -12.0) or (AAttackDb > 12.0) or
     (ASustainDb < -12.0) or (ASustainDb > 12.0) then
  begin
    raise EAudio.Create('Transient shaper parameters outside bounds');
  end;

  FAttackDb := AAttackDb;
  FSustainDb := ASustainDb;
  FAtkFastAtk := StudioTimeCoeff(ASampleRate, 0.0008);
  FAtkFastRel := StudioTimeCoeff(ASampleRate, 0.025);
  FAtkSlowAtk := StudioTimeCoeff(ASampleRate, 0.022);
  FAtkSlowRel := StudioTimeCoeff(ASampleRate, 0.060);
  FSustFastAtk := StudioTimeCoeff(ASampleRate, 0.005);
  FSustFastRel := StudioTimeCoeff(ASampleRate, 0.040);
  FSustSlowAtk := StudioTimeCoeff(ASampleRate, 0.015);
  FSustSlowRel := StudioTimeCoeff(ASampleRate, 0.260);
  FGainSmooth := StudioTimeCoeff(ASampleRate, 0.002);
  Reset;
end;

procedure TTransientShaperEffect.Reset;
begin
  FAtkFastEnv := 0.0;
  FAtkSlowEnv := 0.0;
  FSustFastEnv := 0.0;
  FSustSlowEnv := 0.0;
  FGainDb := 0.0;
end;

procedure TTransientShaperEffect.Process(const ALeft, ARight: Double;
  out AOutputLeft, AOutputRight: Double);
var
  LInL, LInR: Double;
  LPeak: Double;
  LNextAtkFast, LNextAtkSlow: Double;
  LNextSustFast, LNextSustSlow: Double;
  LAtkDiff, LSustDiff: Double;
  LAtkMask, LSustMask: Double;
  LTargetDb, LNextGainDb, LGain: Double;
  LOutL, LOutR, LOutPeak, LCeilPeak, LScale: Double;
begin
  CheckStudioMagnitude(ALeft, 'Transient shaper input');
  CheckStudioMagnitude(ARight, 'Transient shaper input');
  LInL := ALeft;
  LInR := ARight;

  if (LInL = 0.0) and (LInR = 0.0) and IsSilent then
  begin
    AOutputLeft := 0.0;
    AOutputRight := 0.0;
    Exit;
  end;

  LPeak := Max(Abs(LInL), Abs(LInR));

  if LPeak > FAtkFastEnv then
    LNextAtkFast := FAtkFastAtk * FAtkFastEnv + (1.0 - FAtkFastAtk) * LPeak
  else
    LNextAtkFast := FAtkFastRel * FAtkFastEnv + (1.0 - FAtkFastRel) * LPeak;

  if LPeak > FAtkSlowEnv then
    LNextAtkSlow := FAtkSlowAtk * FAtkSlowEnv + (1.0 - FAtkSlowAtk) * LPeak
  else
    LNextAtkSlow := FAtkSlowRel * FAtkSlowEnv + (1.0 - FAtkSlowRel) * LPeak;

  if LPeak > FSustFastEnv then
    LNextSustFast := FSustFastAtk * FSustFastEnv + (1.0 - FSustFastAtk) * LPeak
  else
    LNextSustFast := FSustFastRel * FSustFastEnv + (1.0 - FSustFastRel) * LPeak;

  if LPeak > FSustSlowEnv then
    LNextSustSlow := FSustSlowAtk * FSustSlowEnv + (1.0 - FSustSlowAtk) * LPeak
  else
    LNextSustSlow := FSustSlowRel * FSustSlowEnv + (1.0 - FSustSlowRel) * LPeak;

  LAtkDiff := Max(0.0, LNextAtkFast - LNextAtkSlow);
  LAtkMask := LAtkDiff / (LAtkDiff + 0.5 * LNextAtkSlow + 0.015);
  LSustDiff := Max(0.0, LNextSustSlow - LNextSustFast);
  LSustMask := LSustDiff / (LSustDiff + 0.5 * LNextSustFast + 0.015);

  LTargetDb := StudioClamp(FAttackDb * LAtkMask + FSustainDb * LSustMask, -18.0, 18.0);
  LNextGainDb := FGainSmooth * FGainDb + (1.0 - FGainSmooth) * LTargetDb;
  if Abs(LNextGainDb) < 1e-12 then
    LGain := 1.0
  else
    LGain := Exp(LNextGainDb * CStudioLn10Over20);

  LOutL := LInL * LGain;
  LOutR := LInR * LGain;

  { Smooth linked peak ceiling keeps extreme attack boosts clean and bounded }
  LOutPeak := Max(Abs(LOutL), Abs(LOutR));
  if LOutPeak > 1.5 then
  begin
    LCeilPeak := 1.5 + 0.5 * StudioSoftTanh((LOutPeak - 1.5) / 0.5);
    LScale := LCeilPeak / LOutPeak;
    LOutL := LOutL * LScale;
    LOutR := LOutR * LScale;
  end;

  CheckStudioMagnitude(LOutL, 'Transient shaper output');
  CheckStudioMagnitude(LOutR, 'Transient shaper output');

  FAtkFastEnv := FlushStudioTiny(LNextAtkFast);
  FAtkSlowEnv := FlushStudioTiny(LNextAtkSlow);
  FSustFastEnv := FlushStudioTiny(LNextSustFast);
  FSustSlowEnv := FlushStudioTiny(LNextSustSlow);
  FGainDb := FlushStudioTiny(LNextGainDb);

  AOutputLeft := LOutL;
  AOutputRight := LOutR;
end;

function TTransientShaperEffect.FrameCost: Integer;
begin
  Result := 10;
end;

function TTransientShaperEffect.IsSilent: Boolean;
begin
  Result := (FAtkFastEnv = 0.0) and (FAtkSlowEnv = 0.0) and
    (FSustFastEnv = 0.0) and (FSustSlowEnv = 0.0) and (FGainDb = 0.0);
end;

{ TTapeWarmthEffect }

constructor TTapeWarmthEffect.Create(const ASampleRate: Integer;
  const AWarmth, AWowFlutter, AHfRolloffHz, AMix: Double);
begin
  inherited Create(ASampleRate);
  RequireFinite(AWarmth, 'Tape warmth');
  RequireFinite(AWowFlutter, 'Tape warmth wow/flutter');
  RequireFinite(AHfRolloffHz, 'Tape warmth HF rolloff Hz');
  RequireFinite(AMix, 'Tape warmth mix');
  if (AWarmth < 0.0) or (AWarmth > 1.0) or
     (AWowFlutter < 0.0) or (AWowFlutter > 1.0) or
     (AHfRolloffHz < 3000.0) or (AHfRolloffHz > 18000.0) or (AHfRolloffHz >= ASampleRate * 0.5) or
     (AMix < 0.0) or (AMix > 1.0) then
  begin
    raise EAudio.Create('Tape warmth parameters outside bounds');
  end;

  FWarmth := AWarmth;
  FWowFlutter := AWowFlutter;
  FMix := AMix;
  FDrive := 1.0 + 2.2 * FWarmth;
  FBias := 0.08 * FWarmth;
  FBiasOffset := StudioSoftTanh(FBias);
  FGainComp := 1.0 + 0.22 * FWarmth;
  FBumpCoeff := StudioOnePoleLpCoeff(ASampleRate, 115.0);
  FHystCoeff := StudioOnePoleLpCoeff(ASampleRate, 3200.0);
  FHfCoeff := StudioOnePoleLpCoeff(ASampleRate, AHfRolloffHz);
  StudioOnePoleHpCoeffs(ASampleRate, Min(15.0, ASampleRate * 0.05), FDcPole, FDcGain);

  FBaseDelayFrames := Max(2.0, 2.5 * ASampleRate / 1000.0);
  FMaxDelayFrames := Max(8, Ceil(FBaseDelayFrames + 2.0 * ASampleRate / 1000.0) + 4);
  FWowPhaseInc := 0.62 / ASampleRate;
  FFlutterPhaseInc := 6.3 / ASampleRate;
  FWowCosInc := Cos(2.0 * Pi * FWowPhaseInc);
  FWowSinInc := Sin(2.0 * Pi * FWowPhaseInc);
  FFlutCosInc := Cos(2.0 * Pi * FFlutterPhaseInc);
  FFlutSinInc := Sin(2.0 * Pi * FFlutterPhaseInc);
  FMsToFrames := ASampleRate / 1000.0;

  try
    FLineL := TFractionalDelayLine.Create(FMaxDelayFrames);
    FLineR := TFractionalDelayLine.Create(FMaxDelayFrames);
  except
    FLineR.Free;
    FLineL.Free;
    raise;
  end;
  Reset;
end;

destructor TTapeWarmthEffect.Destroy;
begin
  FLineR.Free;
  FLineL.Free;
  inherited Destroy;
end;

procedure TTapeWarmthEffect.Reset;
begin
  FLineL.Reset;
  FLineR.Reset;
  FBumpL := 0.0;
  FBumpR := 0.0;
  FHystL := 0.0;
  FHystR := 0.0;
  FDcPrevInL := 0.0;
  FDcPrevInR := 0.0;
  FDcStateL := 0.0;
  FDcStateR := 0.0;
  FHf1L := 0.0;
  FHf1R := 0.0;
  FHf2L := 0.0;
  FHf2R := 0.0;
  FWowPhase := 0.0;
  FFlutterPhase := 0.0;
  FWowCos := 1.0;
  FWowSin := 0.0;
  FFlutCos := 1.0;
  FFlutSin := 0.0;
  FModRenormCounter := 0;
  FActive := False;
  FQuietFrames := 0;
end;

procedure TTapeWarmthEffect.Process(const ALeft, ARight: Double;
  out AOutputLeft, AOutputRight: Double);
var
  LInL, LInR: Double;
  LModMsL, LModMsR, LDelayL, LDelayR: Double;
  LTransL, LTransR: Double;
  LNextBumpL, LNextBumpR: Double;
  LHeadL, LHeadR: Double;
  LSatL, LSatR: Double;
  LNextHystL, LNextHystR: Double;
  LNextDcL, LNextDcR: Double;
  LNextHf1L, LNextHf1R, LNextHf2L, LNextHf2R: Double;
  LOutL, LOutR: Double;
  LNextCos, LNextSin, LInvMag, LWowR, LFlutR: Double;
begin
  CheckStudioMagnitude(ALeft, 'Tape warmth input');
  CheckStudioMagnitude(ARight, 'Tape warmth input');
  LInL := ALeft;
  LInR := ARight;

  if (not FActive) and (LInL = 0.0) and (LInR = 0.0) then
  begin
    AOutputLeft := 0.0;
    AOutputRight := 0.0;
    Exit;
  end;

  if FWowFlutter > 0.0 then
  begin
    LModMsL := FWowFlutter * (0.65 * FWowSin + 0.12 * FFlutSin);
    LWowR := FWowSin * CWarmWowOffCos + FWowCos * CWarmWowOffSin;
    LFlutR := FFlutSin * CWarmFlutOffCos + FFlutCos * CWarmFlutOffSin;
    LModMsR := FWowFlutter * (0.65 * LWowR + 0.12 * LFlutR);
    LDelayL := StudioClamp(FBaseDelayFrames + LModMsL * FMsToFrames,
      1.0, FMaxDelayFrames);
    LDelayR := StudioClamp(FBaseDelayFrames + LModMsR * FMsToFrames,
      1.0, FMaxDelayFrames);
    LTransL := FLineL.Read(LDelayL);
    LTransR := FLineR.Read(LDelayR);
  end
  else
  begin
    LTransL := LInL;
    LTransR := LInR;
  end;

  { Gentle low-end tape head bump + asymmetric magnetic hysteresis saturation }
  LNextBumpL := FBumpL + FBumpCoeff * (LTransL - FBumpL);
  LNextBumpR := FBumpR + FBumpCoeff * (LTransR - FBumpR);
  LHeadL := LTransL + 0.16 * FWarmth * LNextBumpL;
  LHeadR := LTransR + 0.16 * FWarmth * LNextBumpR;

  LSatL := ((StudioSoftTanh((LHeadL + 0.10 * FWarmth * FHystL) * FDrive + FBias) -
    FBiasOffset) / FDrive) * FGainComp;
  LSatR := ((StudioSoftTanh((LHeadR + 0.10 * FWarmth * FHystR) * FDrive + FBias) -
    FBiasOffset) / FDrive) * FGainComp;

  LNextHystL := FHystL + FHystCoeff * (LSatL - FHystL);
  LNextHystR := FHystR + FHystCoeff * (LSatR - FHystR);

  { Strip tiny asymmetric bias DC shift }
  LNextDcL := FDcGain * (LSatL - FDcPrevInL) + FDcPole * FDcStateL;
  LNextDcR := FDcGain * (LSatR - FDcPrevInR) + FDcPole * FDcStateR;

  { Smooth 12 dB/oct head gap HF rolloff }
  LNextHf1L := FHf1L + FHfCoeff * (LNextDcL - FHf1L);
  LNextHf1R := FHf1R + FHfCoeff * (LNextDcR - FHf1R);
  LNextHf2L := FHf2L + FHfCoeff * (LNextHf1L - FHf2L);
  LNextHf2R := FHf2R + FHfCoeff * (LNextHf1R - FHf2R);

  LOutL := (1.0 - FMix) * LInL + FMix * LNextHf2L;
  LOutR := (1.0 - FMix) * LInR + FMix * LNextHf2R;
  CheckStudioMagnitude(LOutL, 'Tape warmth output');
  CheckStudioMagnitude(LOutR, 'Tape warmth output');

  if FWowFlutter > 0.0 then
  begin
    FLineL.Push(FlushStudioTiny(LInL));
    FLineR.Push(FlushStudioTiny(LInR));
    LNextCos := FWowCos * FWowCosInc - FWowSin * FWowSinInc;
    LNextSin := FWowSin * FWowCosInc + FWowCos * FWowSinInc;
    FWowCos := LNextCos; FWowSin := LNextSin;
    LNextCos := FFlutCos * FFlutCosInc - FFlutSin * FFlutSinInc;
    LNextSin := FFlutSin * FFlutCosInc + FFlutCos * FFlutSinInc;
    FFlutCos := LNextCos; FFlutSin := LNextSin;
    Inc(FModRenormCounter);
    if FModRenormCounter >= 1024 then
    begin
      FModRenormCounter := 0;
      LInvMag := 1.0 / Sqrt(Max(1e-18, FWowCos * FWowCos + FWowSin * FWowSin));
      FWowCos := FWowCos * LInvMag; FWowSin := FWowSin * LInvMag;
      LInvMag := 1.0 / Sqrt(Max(1e-18, FFlutCos * FFlutCos + FFlutSin * FFlutSin));
      FFlutCos := FFlutCos * LInvMag; FFlutSin := FFlutSin * LInvMag;
    end;
  end;
  FBumpL := FlushStudioTiny(LNextBumpL);
  FBumpR := FlushStudioTiny(LNextBumpR);
  FHystL := FlushStudioTiny(LNextHystL);
  FHystR := FlushStudioTiny(LNextHystR);
  FDcPrevInL := FlushStudioTiny(LSatL);
  FDcPrevInR := FlushStudioTiny(LSatR);
  FDcStateL := FlushStudioTiny(LNextDcL);
  FDcStateR := FlushStudioTiny(LNextDcR);
  FHf1L := FlushStudioTiny(LNextHf1L);
  FHf1R := FlushStudioTiny(LNextHf1R);
  FHf2L := FlushStudioTiny(LNextHf2L);
  FHf2R := FlushStudioTiny(LNextHf2R);

  if (LInL <> 0.0) or (LInR <> 0.0) or (Abs(LOutL) > 1e-22) or (Abs(LOutR) > 1e-22) then
  begin
    FActive := True;
    FQuietFrames := 0;
  end
  else
  begin
    Inc(FQuietFrames);
    if FQuietFrames > FMaxDelayFrames + 256 then
    begin
      if FWowFlutter > 0.0 then
      begin
        FLineL.Reset;
        FLineR.Reset;
      end;
      FBumpL := 0.0; FBumpR := 0.0;
      FHystL := 0.0; FHystR := 0.0;
      FDcPrevInL := 0.0; FDcPrevInR := 0.0;
      FDcStateL := 0.0; FDcStateR := 0.0;
      FHf1L := 0.0; FHf1R := 0.0;
      FHf2L := 0.0; FHf2R := 0.0;
      FActive := False;
      FQuietFrames := 0;
    end;
  end;

  AOutputLeft := LOutL;
  AOutputRight := LOutR;
end;

function TTapeWarmthEffect.FrameCost: Integer;
begin
  Result := 14;
end;

function TTapeWarmthEffect.IsSilent: Boolean;
begin
  Result := not FActive;
end;

{ TAdaptiveTimbreEffect }

function AdaptiveXorShift(var AState: Cardinal): Double;
begin
  if AState = 0 then
    AState := $9E3779B9;
  AState := AState xor (AState shl 13);
  AState := AState xor (AState shr 17);
  AState := AState xor (AState shl 5);
  Result := (AState / 4294967295.0) * 2.0 - 1.0;
end;

constructor TAdaptiveTimbreEffect.Create(const ASampleRate: Integer;
  const AAlignment, ALowTiltDb, AFormant1Hz, AFormant1Db,
  AFormant2Hz, AFormant2Db, AHighRollHz, AOddDrive, AEvenDrive,
  ANoiseFuzz, ANoiseToneHz, ATransientPunch, AModQuirk: Double);
begin
  inherited Create(ASampleRate);
  RequireFinite(AAlignment, 'Adaptive timbre alignment');
  RequireFinite(ALowTiltDb, 'Adaptive timbre low tilt');
  RequireFinite(AFormant1Hz, 'Adaptive timbre formant 1 Hz');
  RequireFinite(AFormant1Db, 'Adaptive timbre formant 1 dB');
  RequireFinite(AFormant2Hz, 'Adaptive timbre formant 2 Hz');
  RequireFinite(AFormant2Db, 'Adaptive timbre formant 2 dB');
  RequireFinite(AHighRollHz, 'Adaptive timbre high rolloff Hz');
  RequireFinite(AOddDrive, 'Adaptive timbre odd drive');
  RequireFinite(AEvenDrive, 'Adaptive timbre even drive');
  RequireFinite(ANoiseFuzz, 'Adaptive timbre noise fuzz');
  RequireFinite(ANoiseToneHz, 'Adaptive timbre noise tone Hz');
  RequireFinite(ATransientPunch, 'Adaptive timbre transient punch');
  RequireFinite(AModQuirk, 'Adaptive timbre mod quirk');

  FInitAlignment := AAlignment;
  FInitLowTiltDb := ALowTiltDb;
  FInitFormant1Hz := AFormant1Hz;
  FInitFormant1Db := AFormant1Db;
  FInitFormant2Hz := AFormant2Hz;
  FInitFormant2Db := AFormant2Db;
  FInitHighRollHz := AHighRollHz;
  FInitOddDrive := AOddDrive;
  FInitEvenDrive := AEvenDrive;
  FInitNoiseFuzz := ANoiseFuzz;
  FInitNoiseToneHz := ANoiseToneHz;
  FInitTransientPunch := ATransientPunch;
  FInitModQuirk := AModQuirk;

  { 2x oversampling anti-aliasing pole (~0.40 * Fs at 2x rate) & 18 Hz DC blocker }
  FAaCoeff := 1.0 - Exp(-2.0 * Pi * Min(ASampleRate * 0.40, 16500.0) / (2.0 * ASampleRate));
  FDcPole := Exp(-2.0 * Pi * 18.0 / ASampleRate);
  FDcGain := 0.5 * (1.0 + FDcPole);

  { Fast (4 ms / 45 ms) & slow (35 ms / 180 ms) dual-envelope followers for both
    signal-coupled noise gating and transient/sustain alignment }
  FFastAtk := 1.0 - Exp(-1.0 / Max(1.0, 0.004 * ASampleRate));
  FFastRel := 1.0 - Exp(-1.0 / Max(1.0, 0.045 * ASampleRate));
  FSlowAtk := 1.0 - Exp(-1.0 / Max(1.0, 0.035 * ASampleRate));
  FSlowRel := 1.0 - Exp(-1.0 / Max(1.0, 0.180 * ASampleRate));
  { Click-free 35 ms dual-bank crossfade length for live per-voice handoffs }
  FXfadeLen := Max(32, Round(0.035 * ASampleRate));

  Reset;
end;

destructor TAdaptiveTimbreEffect.Destroy;
begin
  inherited Destroy;
end;

procedure TAdaptiveTimbreEffect.ConfigureBank(var ABank: TAdaptTimbreBank;
  const AAlignment, ALowTiltDb, AFormant1Hz, AFormant1Db,
  AFormant2Hz, AFormant2Db, AHighRollHz, AOddDrive, AEvenDrive,
  ANoiseFuzz, ANoiseToneHz, ATransientPunch, AModQuirk: Double);
var
  LS: TBiquadSettings;
  LMaxHz, LBoostDb: Double;
begin
  LMaxHz := SampleRate * 0.44;
  ABank.Alignment := StudioClamp(AAlignment, 0.0, 1.0);
  ABank.LowTiltDb := StudioClamp(ALowTiltDb, -6.0, 6.0);
  ABank.Formant1Hz := StudioClamp(AFormant1Hz, 120.0, Min(1200.0, LMaxHz));
  ABank.Formant1Db := StudioClamp(AFormant1Db, -6.0, 6.0);
  ABank.Formant2Hz := StudioClamp(AFormant2Hz, 800.0, Min(4800.0, LMaxHz));
  ABank.Formant2Db := StudioClamp(AFormant2Db, -6.0, 6.0);
  ABank.HighRollHz := StudioClamp(AHighRollHz, 1800.0, LMaxHz);
  ABank.OddDrive := StudioClamp(AOddDrive, 0.0, 1.0);
  ABank.EvenDrive := StudioClamp(AEvenDrive, 0.0, 1.0);
  ABank.NoiseFuzz := StudioClamp(ANoiseFuzz, 0.0, 1.0);
  ABank.NoiseToneHz := StudioClamp(ANoiseToneHz, 500.0, Min(8500.0, LMaxHz));
  ABank.TransientPunch := StudioClamp(ATransientPunch, -1.0, 1.0);
  ABank.ModQuirk := StudioClamp(AModQuirk, 0.0, 1.0);
  ABank.ModPhaseInc := (0.75 + 1.45 * ABank.ModQuirk) / SampleRate;
  ABank.ModCosInc := Cos(2.0 * Pi * ABank.ModPhaseInc);
  ABank.ModSinInc := Sin(2.0 * Pi * ABank.ModPhaseInc);
  ABank.HasLowTilt := Abs(ABank.LowTiltDb) > 1e-4;
  ABank.HasFormant1 := Abs(ABank.Formant1Db) > 1e-4;
  ABank.HasFormant2 := Abs(ABank.Formant2Db) > 1e-4;
  ABank.HasHighRoll := ABank.HighRollHz < 19500.0;
  ABank.HasDrive := (ABank.OddDrive > 1e-6) or (ABank.EvenDrive > 1e-6);
  { Analytical broadband loudness-neutral trim: prevents low-shelf / formant EQ
    boosts on dark references from inflating Bass/Chords RMS above dry drums & lead. }
  LBoostDb := 0.45 * Max(0.0, ABank.LowTiltDb) +
    0.35 * Max(0.0, ABank.Formant1Db) +
    0.25 * Max(0.0, ABank.Formant2Db);
  if LBoostDb > 1e-4 then
    ABank.GainTrim := Power(10.0, -StudioClamp(LBoostDb, 0.0, 4.5) / 20.0)
  else
    ABank.GainTrim := 1.0;

  LS := DefaultBiquadSettings;
  LS.Kind := bkLowShelf;
  LS.FrequencyHz := Min(125.0, LMaxHz);
  LS.Q := 0.707;
  LS.GainDb := ABank.LowTiltDb;
  ABank.LowTiltCoef := DesignBiquad(SampleRate, LS);

  LS := DefaultBiquadSettings;
  LS.Kind := bkPeak;
  LS.FrequencyHz := ABank.Formant1Hz;
  LS.Q := 1.10;
  LS.GainDb := ABank.Formant1Db;
  ABank.Formant1Coef := DesignBiquad(SampleRate, LS);

  LS := DefaultBiquadSettings;
  LS.Kind := bkPeak;
  LS.FrequencyHz := ABank.Formant2Hz;
  LS.Q := 1.20;
  LS.GainDb := ABank.Formant2Db;
  ABank.Formant2Coef := DesignBiquad(SampleRate, LS);

  LS := DefaultBiquadSettings;
  LS.Kind := bkLowPass;
  LS.FrequencyHz := ABank.HighRollHz;
  LS.Q := 0.68;
  ABank.HighRollCoef := DesignBiquad(SampleRate, LS);

  LS := DefaultBiquadSettings;
  LS.Kind := bkBandPass;
  LS.FrequencyHz := ABank.NoiseToneHz;
  LS.Q := 0.90;
  ABank.NoiseBpCoef := DesignBiquad(SampleRate, LS);
end;

procedure TAdaptiveTimbreEffect.ResetBankState(var ABank: TAdaptTimbreBank);
begin
  ABank.LowTiltL := Default(TBiquadState);
  ABank.LowTiltR := Default(TBiquadState);
  ABank.Formant1L := Default(TBiquadState);
  ABank.Formant1R := Default(TBiquadState);
  ABank.Formant2L := Default(TBiquadState);
  ABank.Formant2R := Default(TBiquadState);
  ABank.HighRollL := Default(TBiquadState);
  ABank.HighRollR := Default(TBiquadState);
  ABank.NoiseBpL := Default(TBiquadState);
  ABank.NoiseBpR := Default(TBiquadState);
  ABank.PrevL := 0.0;
  ABank.PrevR := 0.0;
  ABank.AaStateL := 0.0;
  ABank.AaStateR := 0.0;
  ABank.DcPrevInL := 0.0;
  ABank.DcPrevInR := 0.0;
  ABank.DcStateL := 0.0;
  ABank.DcStateR := 0.0;
  ABank.MonoLocked := True;
end;

procedure TAdaptiveTimbreEffect.Reset;
begin
  ConfigureBank(FBanks[0],
    FInitAlignment, FInitLowTiltDb, FInitFormant1Hz, FInitFormant1Db,
    FInitFormant2Hz, FInitFormant2Db, FInitHighRollHz, FInitOddDrive, FInitEvenDrive,
    FInitNoiseFuzz, FInitNoiseToneHz, FInitTransientPunch, FInitModQuirk);
  ResetBankState(FBanks[0]);
  FBanks[1] := FBanks[0];
  ResetBankState(FBanks[1]);
  FActiveBank := 0;
  FPrevBank := 0;
  FXfadePos := FXfadeLen;
  FFastEnv := 0.0;
  FSlowEnv := 0.0;
  FNoiseStateL := $243F6A88;
  FNoiseStateR := $85A308D3;
  FModPhase := 0.0;
  FModCos := 1.0;
  FModSin := 0.0;
  FModRenormCounter := 0;
  FActive := False;
  FQuietFrames := 0;
end;

procedure TAdaptiveTimbreEffect.ApplyTransfer(
  const AAlignment, ALowTiltDb, AFormant1Hz, AFormant1Db,
  AFormant2Hz, AFormant2Db, AHighRollHz, AOddDrive, AEvenDrive,
  ANoiseFuzz, ANoiseToneHz, ATransientPunch, AModQuirk: Double);
var
  LNext: Integer;
  LMaxHz: Double;
  LCurAlign, LCurTilt, LCurF1Hz, LCurF1Db, LCurF2Hz, LCurF2Db: Double;
  LCurRoll, LCurOdd, LCurEven, LCurNoise, LCurNH, LCurTrans, LCurMod: Double;
begin
  RequireFinite(AAlignment, 'Adaptive timbre alignment');
  RequireFinite(ALowTiltDb, 'Adaptive timbre low tilt');
  RequireFinite(AFormant1Hz, 'Adaptive timbre formant 1 Hz');
  RequireFinite(AFormant1Db, 'Adaptive timbre formant 1 dB');
  RequireFinite(AFormant2Hz, 'Adaptive timbre formant 2 Hz');
  RequireFinite(AFormant2Db, 'Adaptive timbre formant 2 dB');
  RequireFinite(AHighRollHz, 'Adaptive timbre high rolloff Hz');
  RequireFinite(AOddDrive, 'Adaptive timbre odd drive');
  RequireFinite(AEvenDrive, 'Adaptive timbre even drive');
  RequireFinite(ANoiseFuzz, 'Adaptive timbre noise fuzz');
  RequireFinite(ANoiseToneHz, 'Adaptive timbre noise tone Hz');
  RequireFinite(ATransientPunch, 'Adaptive timbre transient punch');
  RequireFinite(AModQuirk, 'Adaptive timbre mod quirk');

  LMaxHz := SampleRate * 0.44;
  LCurAlign := StudioClamp(AAlignment, 0.0, 1.0);
  LCurTilt := StudioClamp(ALowTiltDb, -6.0, 6.0);
  LCurF1Hz := StudioClamp(AFormant1Hz, 120.0, Min(1200.0, LMaxHz));
  LCurF1Db := StudioClamp(AFormant1Db, -6.0, 6.0);
  LCurF2Hz := StudioClamp(AFormant2Hz, 800.0, Min(4800.0, LMaxHz));
  LCurF2Db := StudioClamp(AFormant2Db, -6.0, 6.0);
  LCurRoll := StudioClamp(AHighRollHz, 1800.0, LMaxHz);
  LCurOdd := StudioClamp(AOddDrive, 0.0, 1.0);
  LCurEven := StudioClamp(AEvenDrive, 0.0, 1.0);
  LCurNoise := StudioClamp(ANoiseFuzz, 0.0, 1.0);
  LCurNH := StudioClamp(ANoiseToneHz, 500.0, Min(8500.0, LMaxHz));
  LCurTrans := StudioClamp(ATransientPunch, -1.0, 1.0);
  LCurMod := StudioClamp(AModQuirk, 0.0, 1.0);

  if (Abs(FBanks[FActiveBank].Alignment - LCurAlign) <= 1e-6) and
     (Abs(FBanks[FActiveBank].LowTiltDb - LCurTilt) <= 1e-4) and
     (Abs(FBanks[FActiveBank].Formant1Hz - LCurF1Hz) <= 0.5) and
     (Abs(FBanks[FActiveBank].Formant1Db - LCurF1Db) <= 1e-4) and
     (Abs(FBanks[FActiveBank].Formant2Hz - LCurF2Hz) <= 0.5) and
     (Abs(FBanks[FActiveBank].Formant2Db - LCurF2Db) <= 1e-4) and
     (Abs(FBanks[FActiveBank].HighRollHz - LCurRoll) <= 1.0) and
     (Abs(FBanks[FActiveBank].OddDrive - LCurOdd) <= 1e-4) and
     (Abs(FBanks[FActiveBank].EvenDrive - LCurEven) <= 1e-4) and
     (Abs(FBanks[FActiveBank].NoiseFuzz - LCurNoise) <= 1e-4) and
     (Abs(FBanks[FActiveBank].NoiseToneHz - LCurNH) <= 1.0) and
     (Abs(FBanks[FActiveBank].TransientPunch - LCurTrans) <= 1e-4) and
     (Abs(FBanks[FActiveBank].ModQuirk - LCurMod) <= 1e-4) then
    Exit;

  LNext := 1 - FActiveBank;
  ConfigureBank(FBanks[LNext],
    LCurAlign, LCurTilt, LCurF1Hz, LCurF1Db, LCurF2Hz, LCurF2Db,
    LCurRoll, LCurOdd, LCurEven, LCurNoise, LCurNH, LCurTrans, LCurMod);
  ResetBankState(FBanks[LNext]);
  FPrevBank := FActiveBank;
  FActiveBank := LNext;
  FXfadePos := 0;
end;

function TAdaptiveTimbreEffect.ShapeSample(const X, AOddDrive, AEvenDrive: Double): Double; inline;
var
  LOddGain, LOddOut, LEvenAmt, LEvenOut, LTrim: Double;
begin
  if (AOddDrive <= 1e-6) and (AEvenDrive <= 1e-6) then
    Exit(X);
  { Symmetric odd-harmonic soft clip (3rd/5th grit & fuzz edge) }
  LOddGain := 1.0 + 2.8 * AOddDrive;
  LOddOut := StudioSoftTanh(X * LOddGain) / (1.0 + 0.52 * (LOddGain - 1.0));
  { Asymmetric even-harmonic quadratic warmth (2nd-harmonic tube/wood body) }
  LEvenAmt := 0.42 * AEvenDrive;
  LEvenOut := LOddOut + LEvenAmt * (LOddOut * LOddOut) / (1.0 + Abs(LOddOut));
  LTrim := 1.0 / (1.0 + 0.14 * AEvenDrive);
  Result := LEvenOut * LTrim;
end;

procedure TAdaptiveTimbreEffect.ProcessBank(var ABank: TAdaptTimbreBank;
  const AInL, AInR, AFastEnv, ASlowEnv, ARandL, ARandR, AModSin, AModCos: Double;
  out AOutL, AOutR: Double);
var
  LEqL, LEqR, LMidL, LMidR, LSatL, LSatR, LDcL, LDcR: Double;
  LEnvGate, LNoiseL, LNoiseR, LNoiseScale, LRatio, LTransGain, LModL, LModR: Double;
  LWetL, LWetR: Double;
  LMonoPath: Boolean;
begin
  if ABank.Alignment <= 1e-6 then
  begin
    AOutL := AInL;
    AOutR := AInR;
    Exit;
  end;

  { Exact bit-identical mono shortcut when input & bank states are L=R and no
    stereo noise/mod quirk separates channels: halves all EQ & 2x-OS tanh cost! }
  LMonoPath := ABank.MonoLocked and (AInL = AInR) and
    ((ABank.NoiseFuzz <= 1e-6) or (AFastEnv <= 1e-4));
  if (not LMonoPath) and ABank.MonoLocked then
  begin
    ABank.LowTiltR := ABank.LowTiltL;
    ABank.Formant1R := ABank.Formant1L;
    ABank.Formant2R := ABank.Formant2L;
    ABank.HighRollR := ABank.HighRollL;
    ABank.PrevR := ABank.PrevL;
    ABank.AaStateR := ABank.AaStateL;
    ABank.DcPrevInR := ABank.DcPrevInL;
    ABank.DcStateR := ABank.DcStateL;
    ABank.MonoLocked := False;
  end;

  if LMonoPath then
  begin
    LEqL := AInL;
    if ABank.HasLowTilt then
      LEqL := StepBiquadInPlace(LEqL, ABank.LowTiltL, ABank.LowTiltCoef);
    if ABank.HasFormant1 then
      LEqL := StepBiquadInPlace(LEqL, ABank.Formant1L, ABank.Formant1Coef);
    if ABank.HasFormant2 then
      LEqL := StepBiquadInPlace(LEqL, ABank.Formant2L, ABank.Formant2Coef);

    if ABank.HasDrive then
    begin
      LMidL := 0.5 * (ABank.PrevL + LEqL);
      ABank.PrevL := LEqL;
      ABank.AaStateL := ABank.AaStateL + FAaCoeff * (ShapeSample(LMidL, ABank.OddDrive, ABank.EvenDrive) - ABank.AaStateL);
      ABank.AaStateL := ABank.AaStateL + FAaCoeff * (ShapeSample(LEqL, ABank.OddDrive, ABank.EvenDrive) - ABank.AaStateL);
      ABank.AaStateL := FlushStudioTiny(ABank.AaStateL);
      LDcL := FDcGain * (ABank.AaStateL - ABank.DcPrevInL) + FDcPole * ABank.DcStateL;
      ABank.DcPrevInL := ABank.AaStateL;
      ABank.DcStateL := FlushStudioTiny(LDcL);
      LSatL := LDcL;
    end
    else
      LSatL := LEqL;

    if ABank.HasHighRoll then
      LWetL := StepBiquadInPlace(LSatL, ABank.HighRollL, ABank.HighRollCoef)
    else
      LWetL := LSatL;

    if Abs(ABank.TransientPunch) > 1e-4 then
    begin
      LRatio := StudioClamp((AFastEnv - ASlowEnv) / Max(0.004, ASlowEnv + 0.004), -1.0, 1.5);
      LTransGain := Exp(StudioClamp(LRatio * ABank.TransientPunch * 3.8, -4.5, 4.5) * CStudioLn10Over20);
      LWetL := LWetL * LTransGain;
    end;

    LWetL := LWetL * ABank.GainTrim;
    if ABank.ModQuirk > 1e-4 then
    begin
      LModL := 1.0 + 0.045 * ABank.ModQuirk * AModSin;
      LModR := 1.0 + 0.045 * ABank.ModQuirk * AModCos;
      LWetR := LWetL * LModR;
      LWetL := LWetL * LModL;
    end
    else
      LWetR := LWetL;

    AOutL := (1.0 - ABank.Alignment) * AInL + ABank.Alignment * LWetL;
    AOutR := (1.0 - ABank.Alignment) * AInR + ABank.Alignment * LWetR;
    Exit;
  end;

  { Stage 1: Linear spectral & formant transfer (A * X) }
  LEqL := AInL;
  LEqR := AInR;
  if ABank.HasLowTilt then
  begin
    LEqL := StepBiquadInPlace(LEqL, ABank.LowTiltL, ABank.LowTiltCoef);
    LEqR := StepBiquadInPlace(LEqR, ABank.LowTiltR, ABank.LowTiltCoef);
  end;
  if ABank.HasFormant1 then
  begin
    LEqL := StepBiquadInPlace(LEqL, ABank.Formant1L, ABank.Formant1Coef);
    LEqR := StepBiquadInPlace(LEqR, ABank.Formant1R, ABank.Formant1Coef);
  end;
  if ABank.HasFormant2 then
  begin
    LEqL := StepBiquadInPlace(LEqL, ABank.Formant2L, ABank.Formant2Coef);
    LEqR := StepBiquadInPlace(LEqR, ABank.Formant2R, ABank.Formant2Coef);
  end;

  { Stage 2: 2x-oversampled odd/even harmonic quirk transfer }
  if ABank.HasDrive then
  begin
    LMidL := 0.5 * (ABank.PrevL + LEqL);
    LMidR := 0.5 * (ABank.PrevR + LEqR);
    ABank.PrevL := LEqL;
    ABank.PrevR := LEqR;

    ABank.AaStateL := ABank.AaStateL + FAaCoeff * (ShapeSample(LMidL, ABank.OddDrive, ABank.EvenDrive) - ABank.AaStateL);
    ABank.AaStateL := ABank.AaStateL + FAaCoeff * (ShapeSample(LEqL, ABank.OddDrive, ABank.EvenDrive) - ABank.AaStateL);
    ABank.AaStateR := ABank.AaStateR + FAaCoeff * (ShapeSample(LMidR, ABank.OddDrive, ABank.EvenDrive) - ABank.AaStateR);
    ABank.AaStateR := ABank.AaStateR + FAaCoeff * (ShapeSample(LEqR, ABank.OddDrive, ABank.EvenDrive) - ABank.AaStateR);
    ABank.AaStateL := FlushStudioTiny(ABank.AaStateL);
    ABank.AaStateR := FlushStudioTiny(ABank.AaStateR);

    LDcL := FDcGain * (ABank.AaStateL - ABank.DcPrevInL) + FDcPole * ABank.DcStateL;
    LDcR := FDcGain * (ABank.AaStateR - ABank.DcPrevInR) + FDcPole * ABank.DcStateR;
    ABank.DcPrevInL := ABank.AaStateL;
    ABank.DcPrevInR := ABank.AaStateR;
    ABank.DcStateL := FlushStudioTiny(LDcL);
    ABank.DcStateR := FlushStudioTiny(LDcR);
    LSatL := LDcL;
    LSatR := LDcR;
  end
  else
  begin
    LSatL := LEqL;
    LSatR := LEqR;
  end;

  { Stage 3: Signal-coupled envelope-following fuzz/air/noise texture (beta).
    Strictly gated to 0.0 during silence so it NEVER adds static background hiss. }
  if (ABank.NoiseFuzz > 1e-6) and (AFastEnv > 1e-4) then
  begin
    LEnvGate := StudioClamp((AFastEnv - 1e-4) / 0.008, 0.0, 1.0);
    LNoiseL := StepBiquadInPlace(ARandL, ABank.NoiseBpL, ABank.NoiseBpCoef);
    LNoiseR := StepBiquadInPlace(ARandR, ABank.NoiseBpR, ABank.NoiseBpCoef);
    LNoiseScale := (0.042 + 0.145 * ABank.NoiseFuzz) * ABank.NoiseFuzz * AFastEnv * LEnvGate;
    LSatL := LSatL + LNoiseL * LNoiseScale;
    LSatR := LSatR + LNoiseR * LNoiseScale;
  end;

  { Smooth upper-harmonic ceiling rolloff after nonlinear & noise stages }
  if ABank.HasHighRoll then
  begin
    LWetL := StepBiquadInPlace(LSatL, ABank.HighRollL, ABank.HighRollCoef);
    LWetR := StepBiquadInPlace(LSatR, ABank.HighRollR, ABank.HighRollCoef);
  end
  else
  begin
    LWetL := LSatL;
    LWetR := LSatR;
  end;

  { Stage 4: Dual-envelope transient contour + subtle organic stereo micro-mod }
  if Abs(ABank.TransientPunch) > 1e-4 then
  begin
    LRatio := StudioClamp((AFastEnv - ASlowEnv) / Max(0.004, ASlowEnv + 0.004), -1.0, 1.5);
    LTransGain := Exp(StudioClamp(LRatio * ABank.TransientPunch * 3.8, -4.5, 4.5) * CStudioLn10Over20);
    LWetL := LWetL * LTransGain;
    LWetR := LWetR * LTransGain;
  end;

  if ABank.ModQuirk > 1e-4 then
  begin
    LModL := 1.0 + 0.045 * ABank.ModQuirk * AModSin;
    LModR := 1.0 + 0.045 * ABank.ModQuirk * AModCos;
    LWetL := LWetL * LModL;
    LWetR := LWetR * LModR;
  end;

  LWetL := LWetL * ABank.GainTrim;
  LWetR := LWetR * ABank.GainTrim;

  AOutL := (1.0 - ABank.Alignment) * AInL + ABank.Alignment * LWetL;
  AOutR := (1.0 - ABank.Alignment) * AInR + ABank.Alignment * LWetR;
end;

procedure TAdaptiveTimbreEffect.Process(const ALeft, ARight: Double;
  out AOutputLeft, AOutputRight: Double);
var
  LInL, LInR, LPeak, LRandL, LRandR: Double;
  LOutL, LOutR, LOldL, LOldR, LBlend: Double;
  LNextCos, LNextSin, LInvMag: Double;
begin
  CheckStudioMagnitude(ALeft, 'Adaptive timbre input');
  CheckStudioMagnitude(ARight, 'Adaptive timbre input');
  LInL := ALeft;
  LInR := ARight;

  { Exact unity dry bypass when steady and Alignment = 0 }
  if (FXfadePos >= FXfadeLen) and (FBanks[FActiveBank].Alignment <= 1e-6) then
  begin
    AOutputLeft := LInL;
    AOutputRight := LInR;
    Exit;
  end;

  { Exact silent bypass when completely quiescent and steady }
  if (not FActive) and (LInL = 0.0) and (LInR = 0.0) and (FXfadePos >= FXfadeLen) then
  begin
    AOutputLeft := 0.0;
    AOutputRight := 0.0;
    Exit;
  end;

  { Shared dual-envelope follower & deterministic noise/mod oscillators }
  LPeak := Abs(LInL);
  if Abs(LInR) > LPeak then LPeak := Abs(LInR);
  if LPeak > FFastEnv then
    FFastEnv := FFastEnv + FFastAtk * (LPeak - FFastEnv)
  else
    FFastEnv := FFastEnv + FFastRel * (LPeak - FFastEnv);
  if LPeak > FSlowEnv then
    FSlowEnv := FSlowEnv + FSlowAtk * (LPeak - FSlowEnv)
  else
    FSlowEnv := FSlowEnv + FSlowRel * (LPeak - FSlowEnv);
  FFastEnv := FlushStudioTiny(FFastEnv);
  FSlowEnv := FlushStudioTiny(FSlowEnv);

  LRandL := 0.0;
  LRandR := 0.0;
  if (FFastEnv > 1e-4) and
     ((FBanks[FActiveBank].NoiseFuzz > 1e-6) or
      ((FXfadePos < FXfadeLen) and (FBanks[FPrevBank].NoiseFuzz > 1e-6))) then
  begin
    LRandL := AdaptiveXorShift(FNoiseStateL);
    LRandR := AdaptiveXorShift(FNoiseStateR);
  end;

  ProcessBank(FBanks[FActiveBank], LInL, LInR, FFastEnv, FSlowEnv, LRandL, LRandR, FModSin, FModCos,
    LOutL, LOutR);

  if FXfadePos < FXfadeLen then
  begin
    ProcessBank(FBanks[FPrevBank], LInL, LInR, FFastEnv, FSlowEnv, LRandL, LRandR, FModSin, FModCos,
      LOldL, LOldR);
    LBlend := (FXfadePos + 1) / Double(FXfadeLen);
    LOutL := (1.0 - LBlend) * LOldL + LBlend * LOutL;
    LOutR := (1.0 - LBlend) * LOldR + LBlend * LOutR;
    Inc(FXfadePos);
  end;

  if FBanks[FActiveBank].ModQuirk > 1e-4 then
  begin
    LNextCos := FModCos * FBanks[FActiveBank].ModCosInc - FModSin * FBanks[FActiveBank].ModSinInc;
    LNextSin := FModSin * FBanks[FActiveBank].ModCosInc + FModCos * FBanks[FActiveBank].ModSinInc;
    Inc(FModRenormCounter);
    if FModRenormCounter >= 1024 then
    begin
      FModRenormCounter := 0;
      LInvMag := 1.0 / Sqrt(Max(1e-18, LNextCos * LNextCos + LNextSin * LNextSin));
      LNextCos := LNextCos * LInvMag;
      LNextSin := LNextSin * LInvMag;
    end;
    FModCos := LNextCos;
    FModSin := LNextSin;
  end;

  CheckStudioMagnitude(LOutL, 'Adaptive timbre output');
  CheckStudioMagnitude(LOutR, 'Adaptive timbre output');

  if (LInL <> 0.0) or (LInR <> 0.0) or (Abs(LOutL) > 1e-22) or (Abs(LOutR) > 1e-22) or
     (FFastEnv > 1e-20) or (FSlowEnv > 1e-20) or (FXfadePos < FXfadeLen) then
  begin
    FActive := True;
    FQuietFrames := 0;
  end
  else
  begin
    Inc(FQuietFrames);
    if FQuietFrames > 256 then
    begin
      ResetBankState(FBanks[FActiveBank]);
      FFastEnv := 0.0;
      FSlowEnv := 0.0;
      FActive := False;
      FQuietFrames := 0;
    end;
  end;

  AOutputLeft := LOutL;
  AOutputRight := LOutR;
end;

function TAdaptiveTimbreEffect.FrameCost: Integer;
begin
  Result := 18;
end;

function TAdaptiveTimbreEffect.IsSilent: Boolean;
begin
  if (FXfadePos >= FXfadeLen) and (FBanks[FActiveBank].Alignment <= 1e-6) then
    Exit(True);
  Result := (not FActive) and (FXfadePos >= FXfadeLen);
end;

end.
