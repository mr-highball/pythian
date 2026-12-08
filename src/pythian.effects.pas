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
unit pythian.effects;

{$mode delphi}
{$H+}

interface

uses
  pythian.audio,
  pythian.biquad,
  pythian.delay,
  pythian.dynamics;

const
  MaximumEffects = 32;
  MaximumEffectVisits = 200000000;

type
  TEffectChain = class;
  TAudioEffect = class abstract
  private
    FOwner: TEffectChain;
    FSampleRate: Integer;
  public
    constructor Create(const ASampleRate: Integer);
    procedure Reset; virtual; abstract;
    procedure Process(const ALeft, ARight: Double; out AOutputLeft, AOutputRight: Double);
      virtual; abstract;
    function FrameCost: Integer; virtual; abstract;
    property SampleRate: Integer read FSampleRate;
  end;

  TBiquadEffect = class(TAudioEffect)
  private
    FFilter: TBiquadFilter;
  public
    constructor Create(const ASampleRate: Integer; const ASettings: TBiquadSettings);
    destructor Destroy; override;
    procedure Reset; override;
    procedure SetSettings(const ASettings: TBiquadSettings);
    procedure Process(const ALeft, ARight: Double; out AOutputLeft, AOutputRight: Double); override;
    function FrameCost: Integer; override;
  end;

  TCompressorEffect = class(TAudioEffect)
  private
    FCompressor: TStereoCompressor;
  public
    constructor Create(const ASampleRate: Integer; const ASettings: TCompressorSettings);
    destructor Destroy; override;
    procedure Reset; override;
    procedure Process(const ALeft, ARight: Double; out AOutputLeft, AOutputRight: Double); override;
    function FrameCost: Integer; override;
  end;

  TLimiterEffect = class(TAudioEffect)
  private
    FLimiter: TStereoPeakLimiter;
  public
    constructor Create(const ASampleRate: Integer; const ACeilingDb, AReleaseSeconds: Double);
    destructor Destroy; override;
    procedure Reset; override;
    procedure Process(const ALeft, ARight: Double; out AOutputLeft, AOutputRight: Double); override;
    function FrameCost: Integer; override;
  end;

  TGainEffect = class(TAudioEffect)
  private
    FGain: TGainSmoother;
  public
    constructor Create(const ASampleRate: Integer; const AInitialGain, ASmoothingSeconds: Double);
    destructor Destroy; override;
    procedure SetTarget(const AGain: Double);
    procedure Reset; override;
    procedure Process(const ALeft, ARight: Double; out AOutputLeft, AOutputRight: Double); override;
    function FrameCost: Integer; override;
  end;

  { Stereo balance attenuates the opposite channel without folding stereo to
    mono or boosting either side. Zero is exact identity; -1 is left only. }
  TStereoBalanceEffect = class(TAudioEffect)
  private
    FLeft: Double;
    FRight: Double;
  public
    constructor Create(const ASampleRate: Integer; const ABalance: Double);
    procedure Reset; override;
    procedure Process(const ALeft, ARight: Double;
      out AOutputLeft, AOutputRight: Double); override;
    function FrameCost: Integer; override;
  end;

  { 2x oversampled warm asymmetric tube saturation with DC blocking, post-saturation
    low-pass tone shaping, auto output level compensation, and dry/wet mix. }
  TDriveEffect = class(TAudioEffect)
  private
    FDriveGain: Double;
    FOutputTrim: Double;
    FBiasOffset: Double;
    FMix: Double;
    FToneCoeff: Double;
    FDcPole: Double;
    FDcGain: Double;
    FPrevLeft: Double;
    FPrevRight: Double;
    FDcPrevInL: Double;
    FDcPrevInR: Double;
    FDcStateL: Double;
    FDcStateR: Double;
    FStateLeft: Double;
    FStateRight: Double;
  public
    constructor Create(const ASampleRate: Integer; const ADriveDb, AToneHz, AMix: Double);
    procedure Reset; override;
    procedure Process(const ALeft, ARight: Double;
      out AOutputLeft, AOutputRight: Double); override;
    function FrameCost: Integer; override;
  end;

  { Pure-Pascal guitar amplifier & 4x12 speaker cabinet model:
    Pre-clip tightening HPF + midrange push -> 4x oversampled (Catmull-Rom cubic
    interpolation + 4th-order Butterworth anti-aliasing decimation) asymmetric
    triode/fuzz cascaded clipping -> Celestion V30/Greenback 4x12 multi-band EQ
    stack + dual-mic subtle stereo dimension. }
  TAmpCabEffect = class(TAudioEffect)
  private
    FPreHpf: TBiquadFilter;
    FPreMid: TBiquadFilter;
    FCabLow: TBiquadFilter;
    FCabScoop: TBiquadFilter;
    FCabPres: TBiquadFilter;
    FCabFizz: TBiquadFilter;
    FCabLp1: TBiquadFilter;
    FCabLp2: TBiquadFilter;
    FMicL: TBiquadFilter;
    FMicR: TBiquadFilter;
    FMicDelayR: TFractionalDelayLine;
    FMicDelayFrames: Double;
    FDriveGain: Double;
    FFuzz: Double;
    FStage1Bias: Double;
    FStage1BiasOffset: Double;
    FStage2Bias: Double;
    FStage2BiasOffset: Double;
    FOutTrim: Double;
    FStageCoeff: Double;
    FSustainAmt: Double;
    FAmpEnv: Double;
    FAmpAtk: Double;
    FAmpRel: Double;
    FHistL0, FHistL1, FHistL2: Double;
    FHistR0, FHistR1, FHistR2: Double;
    FStageLpL, FStageLpR: Double;
    FDecim1: TBiquadCoefficients;
    FDecim2: TBiquadCoefficients;
    FDecim1StateL, FDecim1StateR: TBiquadState;
    FDecim2StateL, FDecim2StateR: TBiquadState;
    FDcPole: Double;
    FDcGain: Double;
    FDcPrevInL, FDcPrevInR: Double;
    FDcStateL, FDcStateR: Double;
    FMicSidePole: Double;
    FMicSideGain: Double;
    FMicSidePrevIn: Double;
    FMicSideState: Double;
    function ClipChannel(const X: Double; var AStageLp: Double): Double; inline;
    function DecimateStep(const X: Double;
      var AState1, AState2: TBiquadState): Double; inline;
  public
    constructor Create(const ASampleRate: Integer;
      const ADriveDb, AFuzz, ACabHz, APresence: Double);
    destructor Destroy; override;
    procedure Reset; override;
    procedure Process(const ALeft, ARight: Double;
      out AOutputLeft, AOutputRight: Double); override;
    function FrameCost: Integer; override;
  end;

  { Owns effects after successful Add. Processing failure poisons the chain:
    earlier stages may have advanced, so Reset is required before reuse.
    Invalid input rejected before stages does not poison. Calls are not reentrant. }
  TEffectChain = class
  private
    FSampleRate: Integer;
    FEffects: array of TAudioEffect;
    FCost: Integer;
    FFailed: Boolean;
    FBusy: Boolean;
  public
    constructor Create(const ASampleRate: Integer);
    destructor Destroy; override;
    procedure Add(const AEffect: TAudioEffect);
    function EffectCount: Integer;
    function EffectAt(const AIndex: Integer): TAudioEffect;
    procedure Reset;
    procedure Process(const ALeft, ARight: Double; out AOutputLeft, AOutputRight: Double);
    property SampleRate: Integer read FSampleRate;
    property FrameCost: Integer read FCost;
    property Failed: Boolean read FFailed;
  end;

{ Borrows source/chain; continues chain history. Returns owned stereo output.
  TailFrames explicitly process zeros after input. Bounds checked before processing. }
function RenderEffectClip(const ASource: TAudioClip; const AChain: TEffectChain;
  const ATailFrames: Integer = 0): TAudioClip;

implementation

uses
  Math,
  pythian.ieee754;

constructor TAudioEffect.Create(const ASampleRate: Integer);
begin
  inherited Create;
  ValidateAudioFormat(ASampleRate, 2);
  FSampleRate := ASampleRate;
end;

constructor TBiquadEffect.Create(const ASampleRate: Integer; const ASettings: TBiquadSettings);
begin
  inherited Create(ASampleRate);
  FFilter := TBiquadFilter.Create(ASampleRate, ASettings, 2);
end;

destructor TBiquadEffect.Destroy;
begin
  FFilter.Free;
  inherited;
end;

procedure TBiquadEffect.Reset;
begin
  FFilter.Reset;
end;

procedure TBiquadEffect.SetSettings(const ASettings: TBiquadSettings);
begin
  FFilter.SetSettings(ASettings);
end;

procedure TBiquadEffect.Process(const ALeft, ARight: Double;
  out AOutputLeft, AOutputRight: Double);
begin
  FFilter.ProcessStereo(ALeft, ARight, AOutputLeft, AOutputRight);
end;

function TBiquadEffect.FrameCost: Integer;
begin
  Result := 2;
end;

constructor TCompressorEffect.Create(const ASampleRate: Integer;
  const ASettings: TCompressorSettings);
begin
  inherited Create(ASampleRate);
  FCompressor := TStereoCompressor.Create(ASampleRate, ASettings);
end;

destructor TCompressorEffect.Destroy;
begin
  FCompressor.Free;
  inherited;
end;

procedure TCompressorEffect.Reset;
begin
  FCompressor.Reset;
end;

procedure TCompressorEffect.Process(const ALeft, ARight: Double;
  out AOutputLeft, AOutputRight: Double);
begin
  FCompressor.Process(ALeft, ARight, AOutputLeft, AOutputRight);
end;

function TCompressorEffect.FrameCost: Integer;
begin
  Result := 2;
end;

constructor TLimiterEffect.Create(const ASampleRate: Integer;
  const ACeilingDb, AReleaseSeconds: Double);
begin
  inherited Create(ASampleRate);
  FLimiter := TStereoPeakLimiter.Create(ASampleRate, ACeilingDb, AReleaseSeconds);
end;

destructor TLimiterEffect.Destroy;
begin
  FLimiter.Free;
  inherited;
end;

procedure TLimiterEffect.Reset;
begin
  FLimiter.Reset;
end;

procedure TLimiterEffect.Process(const ALeft, ARight: Double;
  out AOutputLeft, AOutputRight: Double);
begin
  FLimiter.Process(ALeft, ARight, AOutputLeft, AOutputRight);
end;

function TLimiterEffect.FrameCost: Integer;
begin
  Result := 2;
end;

constructor TGainEffect.Create(const ASampleRate: Integer;
  const AInitialGain, ASmoothingSeconds: Double);
begin
  inherited Create(ASampleRate);
  FGain := TGainSmoother.Create(ASampleRate, AInitialGain, ASmoothingSeconds);
end;

destructor TGainEffect.Destroy;
begin
  FGain.Free;
  inherited;
end;

procedure TGainEffect.Reset;
begin
  FGain.Reset;
end;

procedure TGainEffect.SetTarget(const AGain: Double);
begin
  FGain.SetTarget(AGain);
end;

procedure TGainEffect.Process(const ALeft, ARight: Double;
  out AOutputLeft, AOutputRight: Double);
var
  LGain: Double;
  LLeft: Double;
  LRight: Double;
begin
  RequireFinite(ALeft, 'Gain input');
  RequireFinite(ARight, 'Gain input');
  LGain := FGain.Next;
  LLeft := ALeft * LGain;
  LRight := ARight * LGain;
  AOutputLeft := LLeft;
  AOutputRight := LRight;
end;

function TGainEffect.FrameCost: Integer;
begin
  Result := 2;
end;

constructor TStereoBalanceEffect.Create(const ASampleRate: Integer;
  const ABalance: Double);
begin
  inherited Create(ASampleRate);
  RequireFinite(ABalance, 'Stereo balance');
  if (ABalance < -1) or (ABalance > 1) then
  begin
    raise EAudio.Create('Stereo balance must be-1..1');
  end;
  FLeft := Min(1, 1 - ABalance);
  FRight := Min(1, 1 + ABalance);
end;

procedure TStereoBalanceEffect.Reset;
begin
  { A constant balance has no signal history. }
end;

procedure TStereoBalanceEffect.Process(const ALeft, ARight: Double;
  out AOutputLeft, AOutputRight: Double);
begin
  RequireFinite(ALeft, 'Balance input');
  RequireFinite(ARight, 'Balance input');
  AOutputLeft := ALeft * FLeft;
  AOutputRight := ARight * FRight;
end;

function TStereoBalanceEffect.FrameCost: Integer;
begin
  Result := 2;
end;

function SoftSatTanh(const X: Double): Double; inline;
var
  LExp: Double;
begin
  if X >= 10.0 then Exit(1.0);
  if X <= -10.0 then Exit(-1.0);
  LExp := Exp(2.0 * X);
  Result := (LExp - 1.0) / (LExp + 1.0);
end;

const
  CDriveAsymBias = 0.12;

constructor TDriveEffect.Create(const ASampleRate: Integer;
  const ADriveDb, AToneHz, AMix: Double);
var
  LClampedHz: Double;
  LDcHz: Double;
begin
  inherited Create(ASampleRate);
  RequireFinite(ADriveDb, 'Drive dB');
  RequireFinite(AToneHz, 'Drive tone Hz');
  RequireFinite(AMix, 'Drive mix');
  if (ADriveDb < 0) or (ADriveDb > 30) or (AToneHz < 100) or
    (AToneHz >= ASampleRate * 0.5) or (AMix < 0) or (AMix > 1) then
    raise EAudio.Create('Drive parameters outside bounds');
  FDriveGain := Power(10.0, ADriveDb / 20.0);
  FOutputTrim := 1.0 / Max(1.0, Power(FDriveGain, 0.38));
  FBiasOffset := SoftSatTanh(CDriveAsymBias);
  FMix := AMix;
  LClampedHz := Min(AToneHz, ASampleRate * 0.45);
  FToneCoeff := 1.0 - Exp(-2.0 * Pi * LClampedHz / ASampleRate);
  { Gentle 10 Hz one-pole DC blocker strips asymmetric saturation DC shift }
  LDcHz := Min(10.0, ASampleRate * 0.05);
  FDcPole := Exp(-2.0 * Pi * LDcHz / ASampleRate);
  FDcGain := 0.5 * (1.0 + FDcPole);
  Reset;
end;

procedure TDriveEffect.Reset;
begin
  FPrevLeft := 0;
  FPrevRight := 0;
  FDcPrevInL := 0;
  FDcPrevInR := 0;
  FDcStateL := 0;
  FDcStateR := 0;
  FStateLeft := 0;
  FStateRight := 0;
end;

procedure TDriveEffect.Process(const ALeft, ARight: Double;
  out AOutputLeft, AOutputRight: Double);
var
  LMidL, LMidR: Double;
  LOs1L, LOs2L, LOs1R, LOs2R: Double;
  LWetL, LWetR: Double;
  LDcL, LDcR: Double;
begin
  RequireFinite(ALeft, 'Drive input');
  RequireFinite(ARight, 'Drive input');
  if (Abs(ALeft) > MaximumDynamicsMagnitude) or (Abs(ARight) > MaximumDynamicsMagnitude) then
    raise EAudio.Create('Drive input exceeds magnitude bound');

  { 2x oversampled warm asymmetric tube saturation (linear midpoint + averaged decimation) }
  LMidL := 0.5 * (FPrevLeft + ALeft);
  LMidR := 0.5 * (FPrevRight + ARight);
  FPrevLeft := ALeft;
  FPrevRight := ARight;

  LOs1L := SoftSatTanh(LMidL * FDriveGain + CDriveAsymBias) - FBiasOffset;
  LOs2L := SoftSatTanh(ALeft * FDriveGain + CDriveAsymBias) - FBiasOffset;
  LOs1R := SoftSatTanh(LMidR * FDriveGain + CDriveAsymBias) - FBiasOffset;
  LOs2R := SoftSatTanh(ARight * FDriveGain + CDriveAsymBias) - FBiasOffset;

  LWetL := 0.5 * (LOs1L + LOs2L) * FOutputTrim;
  LWetR := 0.5 * (LOs1R + LOs2R) * FOutputTrim;

  LDcL := FDcGain * (LWetL - FDcPrevInL) + FDcPole * FDcStateL;
  LDcR := FDcGain * (LWetR - FDcPrevInR) + FDcPole * FDcStateR;
  FDcPrevInL := LWetL;
  FDcPrevInR := LWetR;
  if Abs(LDcL) < 1e-24 then LDcL := 0;
  if Abs(LDcR) < 1e-24 then LDcR := 0;
  FDcStateL := LDcL;
  FDcStateR := LDcR;

  FStateLeft := FStateLeft + FToneCoeff * (LDcL - FStateLeft);
  FStateRight := FStateRight + FToneCoeff * (LDcR - FStateRight);
  if Abs(FStateLeft) < 1e-24 then FStateLeft := 0;
  if Abs(FStateRight) < 1e-24 then FStateRight := 0;
  AOutputLeft := ALeft * (1.0 - FMix) + FStateLeft * FMix;
  AOutputRight := ARight * (1.0 - FMix) + FStateRight * FMix;
end;

function TDriveEffect.FrameCost: Integer;
begin
  Result := 6;
end;

constructor TAmpCabEffect.Create(const ASampleRate: Integer;
  const ADriveDb, AFuzz, ACabHz, APresence: Double);
var
  LS: TBiquadSettings;
  LMaxHz, LClampedCab, LDcHz: Double;
begin
  inherited Create(ASampleRate);
  RequireFinite(ADriveDb, 'AmpCab drive dB');
  RequireFinite(AFuzz, 'AmpCab fuzz');
  RequireFinite(ACabHz, 'AmpCab cabinet Hz');
  RequireFinite(APresence, 'AmpCab presence');
  if (ADriveDb < 0) or (ADriveDb > 36) or (AFuzz < 0) or (AFuzz > 1) or
     (ACabHz < 1200) or (ACabHz >= ASampleRate * 0.5) or
     (APresence < 0) or (APresence > 1) then
    raise EAudio.Create('AmpCab parameters outside bounds');
  FDriveGain := Power(10.0, ADriveDb / 20.0);
  FFuzz := AFuzz;
  FStage1Bias := 0.20 + 0.16 * FFuzz;
  FStage1BiasOffset := SoftSatTanh(FStage1Bias);
  FStage2Bias := 0.08 + 0.10 * FFuzz;
  FStage2BiasOffset := SoftSatTanh(FStage2Bias);
  FOutTrim := 0.60 / Max(1.0, Power(FDriveGain, 0.22));
  { Smooth guitar-amp sustain compression engages strictly for driven stacks
    (ADriveDb > 10 dB) so decaying plucked strings sing inside tube saturation
    instead of dropping back into thin linear decay after 120 ms. }
  FSustainAmt := Max(0.0, Min(1.0, (ADriveDb - 10.0) / 14.0)) *
    Max(0.0, Min(1.0, 0.35 + 0.85 * FFuzz));
  FAmpAtk := 1.0 - Exp(-1.0 / Max(1.0, 0.004 * ASampleRate));
  FAmpRel := 1.0 - Exp(-1.0 / Max(1.0, 0.180 * ASampleRate));
  LMaxHz := ASampleRate * 0.44;
  LClampedCab := Min(ACabHz, LMaxHz);
  FStageCoeff := 1.0 - Exp(-2.0 * Pi * Min(5000.0 - 1800.0 * FFuzz, LMaxHz) / (ASampleRate * 4.0));

  { 4th-order Butterworth anti-aliasing decimation filter at 0.42 * SampleRate
    (normalized to 4x rate -> fc / Fs4 = 0.105, identical across all sample rates). }
  LS := DefaultBiquadSettings;
  LS.Kind := bkLowPass;
  LS.FrequencyHz := 4200.0;
  LS.Q := 0.5411961001461970;
  FDecim1 := DesignBiquad(40000, LS);
  LS.Q := 1.3065629648763766;
  FDecim2 := DesignBiquad(40000, LS);

  { Gentle post-clip DC blocker (20 Hz) prevents asymmetric bias DC shift }
  LDcHz := Min(20.0, ASampleRate * 0.05);
  FDcPole := Exp(-2.0 * Pi * LDcHz / ASampleRate);
  FDcGain := 0.5 * (1.0 + FDcPole);

  { 280 Hz one-pole HPF on the 2.40 ms dual-mic side reflection keeps bass dead-center
    while opening rhythm & lead cabs into a wide double-tracked stereo wall (100% mono-safe). }
  FMicDelayFrames := Max(1.0, 2.40 * ASampleRate / 1000.0);
  FMicSidePole := Exp(-2.0 * Pi * Min(280.0, LMaxHz) / ASampleRate);
  FMicSideGain := 0.5 * (1.0 + FMicSidePole);

  try
    { 1. Tighten sub-bass rumble below 72 Hz so low-tuned power chords keep massive root weight }
    LS := DefaultBiquadSettings;
    LS.Kind := bkHighPass;
    LS.FrequencyHz := Min(72.0, LMaxHz);
    LS.Q := 0.72;
    FPreHpf := TBiquadFilter.Create(ASampleRate, LS, 2);

    { 2. Pre-clip warm lower-mid tube push (480 Hz, +1.8..+3.2 dB) }
    LS := DefaultBiquadSettings;
    LS.Kind := bkPeak;
    LS.FrequencyHz := Min(480.0, LMaxHz);
    LS.Q := 0.80;
    LS.GainDb := 1.8 + 1.4 * (ADriveDb / 36.0);
    FPreMid := TBiquadFilter.Create(ASampleRate, LS, 2);

    { 3. Warm closed-back 4x12 cabinet chest resonance (135 Hz, Q=0.95, +2.8..+4.6 dB) }
    LS := DefaultBiquadSettings;
    LS.Kind := bkPeak;
    LS.FrequencyHz := Min(135.0, LMaxHz);
    LS.Q := 0.95;
    LS.GainDb := 2.8 + 1.8 * AFuzz;
    FCabLow := TBiquadFilter.Create(ASampleRate, LS, 2);

    { 4. Gentle woody box-mud tidy (460 Hz) without hollowing out wooly fuzz low-mids }
    LS := DefaultBiquadSettings;
    LS.Kind := bkPeak;
    LS.FrequencyHz := Min(460.0, LMaxHz);
    LS.Q := 1.05;
    LS.GainDb := -1.1 - 0.6 * (1.0 - AFuzz);
    FCabScoop := TBiquadFilter.Create(ASampleRate, LS, 2);

    { 5. Smooth Celestion Greenback/V30 cone presence (2250 Hz, Q=0.95);
      natural cone breakup rolls back upper-mid nasal glare as fuzz rises. }
    LS := DefaultBiquadSettings;
    LS.Kind := bkPeak;
    LS.FrequencyHz := Min(2250.0, LMaxHz);
    LS.Q := 0.95;
    LS.GainDb := -2.8 + 5.2 * APresence - 1.8 * FFuzz;
    FCabPres := TBiquadFilter.Create(ASampleRate, LS, 2);

    { 6. Speaker-cone upper fizz trap (4600 Hz, Q=1.65, -5.5 dB when SampleRate >= 24000) }
    if ASampleRate >= 24000 then
    begin
      LS := DefaultBiquadSettings;
      LS.Kind := bkPeak;
      LS.FrequencyHz := Min(4600.0, LMaxHz);
      LS.Q := 1.65;
      LS.GainDb := -5.5;
      FCabFizz := TBiquadFilter.Create(ASampleRate, LS, 2);
    end;

    { 7. Authentic steep 24 dB/oct dual-biquad speaker cabinet rolloff }
    LS := DefaultBiquadSettings;
    LS.Kind := bkLowPass;
    LS.FrequencyHz := LClampedCab;
    LS.Q := 0.78;
    FCabLp1 := TBiquadFilter.Create(ASampleRate, LS, 2);
    LS := DefaultBiquadSettings;
    LS.Kind := bkLowPass;
    LS.FrequencyHz := Min(LClampedCab * 1.05, LMaxHz);
    LS.Q := 0.70;
    FCabLp2 := TBiquadFilter.Create(ASampleRate, LS, 2);

    { 8. Dual-mic stereo voicing: L on-axis dynamic (+1.1 dB @ 2.4 kHz),
         R off-axis ribbon (-1.1 dB @ 2.4 kHz) + 1.15 ms micro-decorrelation blend }
    LS := DefaultBiquadSettings;
    LS.Kind := bkPeak;
    LS.FrequencyHz := Min(2400.0, LMaxHz);
    LS.Q := 1.05;
    LS.GainDb := 1.1;
    FMicL := TBiquadFilter.Create(ASampleRate, LS, 1);
    LS.GainDb := -1.1;
    FMicR := TBiquadFilter.Create(ASampleRate, LS, 1);
    FMicDelayR := TFractionalDelayLine.Create(Ceil(FMicDelayFrames) + 1);
  except
    FMicDelayR.Free;
    FMicR.Free;
    FMicL.Free;
    FCabLp2.Free;
    FCabLp1.Free;
    FCabFizz.Free;
    FCabPres.Free;
    FCabScoop.Free;
    FCabLow.Free;
    FPreMid.Free;
    FPreHpf.Free;
    raise;
  end;
  Reset;
end;

destructor TAmpCabEffect.Destroy;
begin
  FMicDelayR.Free;
  FMicR.Free;
  FMicL.Free;
  FCabLp2.Free;
  FCabLp1.Free;
  FCabFizz.Free;
  FCabPres.Free;
  FCabScoop.Free;
  FCabLow.Free;
  FPreMid.Free;
  FPreHpf.Free;
  inherited Destroy;
end;

procedure TAmpCabEffect.Reset;
begin
  FPreHpf.Reset;
  FPreMid.Reset;
  FCabLow.Reset;
  FCabScoop.Reset;
  FCabPres.Reset;
  if FCabFizz <> nil then
    FCabFizz.Reset;
  FCabLp1.Reset;
  FCabLp2.Reset;
  FMicL.Reset;
  FMicR.Reset;
  FMicDelayR.Reset;
  FHistL0 := 0;
  FHistL1 := 0;
  FHistL2 := 0;
  FHistR0 := 0;
  FHistR1 := 0;
  FHistR2 := 0;
  FStageLpL := 0;
  FStageLpR := 0;
  FDecim1StateL := Default(TBiquadState);
  FDecim1StateR := Default(TBiquadState);
  FDecim2StateL := Default(TBiquadState);
  FDecim2StateR := Default(TBiquadState);
  FDcPrevInL := 0;
  FDcPrevInR := 0;
  FDcStateL := 0;
  FDcStateR := 0;
  FMicSidePrevIn := 0;
  FMicSideState := 0;
  FAmpEnv := 0;
end;

function TAmpCabEffect.ClipChannel(const X: Double; var AStageLp: Double): Double;
var
  LStage1, LStage2, LFuzzDrive, LHard, LBlend: Double;
begin
  { Stage 1: Asymmetric triode preamp (adds warm even-order 2nd harmonics) }
  LStage1 := SoftSatTanh(X * FDriveGain + FStage1Bias) - FStage1BiasOffset;
  { Interstage coupling lowpass keeps stacked fuzz wooly rather than fizzy }
  AStageLp := AStageLp + FStageCoeff * (LStage1 - AStageLp);
  if Abs(AStageLp) < 1e-24 then AStageLp := 0;
  { Stage 2: High-gain asymmetric fuzz/overdrive stack (Big-Muff / Orange warmth) }
  LFuzzDrive := 1.45 + 3.8 * FFuzz;
  LStage2 := SoftSatTanh(AStageLp * LFuzzDrive - FStage2Bias) + FStage2BiasOffset;
  { Stage 3: Creamy power-amp soft compression wall (smooth knee avoids single-note square-wave buzz) }
  LHard := SoftSatTanh(LStage2 * (1.55 + 2.6 * FFuzz)) * 0.90;
  LBlend := 0.22 + 0.20 * FFuzz;
  Result := LStage2 * (1.0 - LBlend) + LHard * LBlend;
end;

function TAmpCabEffect.DecimateStep(const X: Double;
  var AState1, AState2: TBiquadState): Double;
var
  LY1, LY2: Double;
begin
  LY1 := FDecim1.B0 * X + FDecim1.B1 * AState1.X1 + FDecim1.B2 * AState1.X2 -
    FDecim1.A1 * AState1.Y1 - FDecim1.A2 * AState1.Y2;
  if Abs(LY1) < 1e-24 then LY1 := 0;
  AState1.X2 := AState1.X1;
  AState1.X1 := X;
  AState1.Y2 := AState1.Y1;
  AState1.Y1 := LY1;

  LY2 := FDecim2.B0 * LY1 + FDecim2.B1 * AState2.X1 + FDecim2.B2 * AState2.X2 -
    FDecim2.A1 * AState2.Y1 - FDecim2.A2 * AState2.Y2;
  if Abs(LY2) < 1e-24 then LY2 := 0;
  AState2.X2 := AState2.X1;
  AState2.X1 := LY1;
  AState2.Y2 := AState2.Y1;
  AState2.Y1 := LY2;

  Result := LY2;
end;

procedure TAmpCabEffect.Process(const ALeft, ARight: Double;
  out AOutputLeft, AOutputRight: Double);
var
  LPreL, LPreR, LPeak, LSusGate, LSusGain: Double;
  LSub1, LSub2, LSub3, LSub4: Double;
  LDecL, LDecR: Double;
  LDcL, LDcR: Double;
  LSatL, LSatR, LCabL, LCabR: Double;
  LMicOutL, LMicOutR, LDelayR, LSideHp: Double;
begin
  RequireFinite(ALeft, 'AmpCab input');
  RequireFinite(ARight, 'AmpCab input');
  if (Abs(ALeft) > MaximumDynamicsMagnitude) or (Abs(ARight) > MaximumDynamicsMagnitude) then
    raise EAudio.Create('AmpCab input exceeds magnitude bound');

  FPreHpf.ProcessStereo(ALeft, ARight, LPreL, LPreR);
  FPreMid.ProcessStereo(LPreL, LPreR, LPreL, LPreR);

  { Smooth driven-amp sustain leveller: keeps decaying guitar strings inside warm
    tube/fuzz saturation without amplifying silence (gated below 0.0025). }
  if FSustainAmt > 1e-4 then
  begin
    LPeak := Max(Abs(LPreL), Abs(LPreR));
    if LPeak > FAmpEnv then
      FAmpEnv := FAmpEnv + FAmpAtk * (LPeak - FAmpEnv)
    else
      FAmpEnv := FAmpEnv + FAmpRel * (LPeak - FAmpEnv);
    if Abs(FAmpEnv) < 1e-24 then FAmpEnv := 0;
    if FAmpEnv > 0.0025 then
    begin
      LSusGate := Min(1.0, (FAmpEnv - 0.0025) / 0.0150);
      LSusGain := 1.0 + FSustainAmt * LSusGate * (Min(2.10, 0.11 / Max(0.048, FAmpEnv)) - 1.0);
      if LSusGain > 1.0 then
      begin
        LPreL := LPreL * LSusGain;
        LPreR := LPreR * LSusGain;
      end;
    end;
  end;

  { 4x oversampled waveshaping (Catmull-Rom cubic interpolation + 4th-order
    Butterworth anti-aliasing decimation at 0.42 * SampleRate) }
  LSub1 := -0.0703125 * FHistL0 + 0.8671875 * FHistL1 + 0.2265625 * FHistL2 - 0.0234375 * LPreL;
  LSub2 := -0.0625 * FHistL0 + 0.5625 * FHistL1 + 0.5625 * FHistL2 - 0.0625 * LPreL;
  LSub3 := -0.0234375 * FHistL0 + 0.2265625 * FHistL1 + 0.8671875 * FHistL2 - 0.0703125 * LPreL;
  LSub4 := FHistL2;
  FHistL0 := FHistL1;
  FHistL1 := FHistL2;
  FHistL2 := LPreL;

  DecimateStep(ClipChannel(LSub1, FStageLpL), FDecim1StateL, FDecim2StateL);
  DecimateStep(ClipChannel(LSub2, FStageLpL), FDecim1StateL, FDecim2StateL);
  DecimateStep(ClipChannel(LSub3, FStageLpL), FDecim1StateL, FDecim2StateL);
  LDecL := DecimateStep(ClipChannel(LSub4, FStageLpL), FDecim1StateL, FDecim2StateL);

  LSub1 := -0.0703125 * FHistR0 + 0.8671875 * FHistR1 + 0.2265625 * FHistR2 - 0.0234375 * LPreR;
  LSub2 := -0.0625 * FHistR0 + 0.5625 * FHistR1 + 0.5625 * FHistR2 - 0.0625 * LPreR;
  LSub3 := -0.0234375 * FHistR0 + 0.2265625 * FHistR1 + 0.8671875 * FHistR2 - 0.0703125 * LPreR;
  LSub4 := FHistR2;
  FHistR0 := FHistR1;
  FHistR1 := FHistR2;
  FHistR2 := LPreR;

  DecimateStep(ClipChannel(LSub1, FStageLpR), FDecim1StateR, FDecim2StateR);
  DecimateStep(ClipChannel(LSub2, FStageLpR), FDecim1StateR, FDecim2StateR);
  DecimateStep(ClipChannel(LSub3, FStageLpR), FDecim1StateR, FDecim2StateR);
  LDecR := DecimateStep(ClipChannel(LSub4, FStageLpR), FDecim1StateR, FDecim2StateR);

  { Strip asymmetric preamp DC shift before cabinet EQ }
  LDcL := FDcGain * (LDecL - FDcPrevInL) + FDcPole * FDcStateL;
  LDcR := FDcGain * (LDecR - FDcPrevInR) + FDcPole * FDcStateR;
  FDcPrevInL := LDecL;
  FDcPrevInR := LDecR;
  if Abs(LDcL) < 1e-24 then LDcL := 0;
  if Abs(LDcR) < 1e-24 then LDcR := 0;
  FDcStateL := LDcL;
  FDcStateR := LDcR;

  LSatL := LDcL * FOutTrim;
  LSatR := LDcR * FOutTrim;

  { Celestion V30/Greenback 4x12 Speaker Cabinet Tone Stack }
  FCabLow.ProcessStereo(LSatL, LSatR, LCabL, LCabR);
  FCabScoop.ProcessStereo(LCabL, LCabR, LCabL, LCabR);
  FCabPres.ProcessStereo(LCabL, LCabR, LCabL, LCabR);
  if FCabFizz <> nil then
    FCabFizz.ProcessStereo(LCabL, LCabR, LCabL, LCabR);
  FCabLp1.ProcessStereo(LCabL, LCabR, LCabL, LCabR);
  FCabLp2.ProcessStereo(LCabL, LCabR, LCabL, LCabR);

  { Dual-mic double-tracked stereo dimension: complementary Lauridsen +/-0.62
    high-passed 2.40 ms reflection cancels identically in mono (zero comb filtering),
    keeps <280 Hz bass dead-center, and opens guitars into a wide stereo wall. }
  LMicOutL := FMicL.Process(LCabL);
  LMicOutR := FMicR.Process(LCabR);
  LDelayR := FMicDelayR.Read(FMicDelayFrames);
  FMicDelayR.Push(LMicOutR);
  LSideHp := FMicSideGain * (LDelayR - FMicSidePrevIn) + FMicSidePole * FMicSideState;
  FMicSidePrevIn := LDelayR;
  if Abs(LSideHp) < 1e-24 then LSideHp := 0;
  FMicSideState := LSideHp;
  AOutputLeft := (LMicOutL + 0.62 * LSideHp) * 0.86;
  AOutputRight := (LMicOutR - 0.62 * LSideHp) * 0.86;
end;

function TAmpCabEffect.FrameCost: Integer;
begin
  Result := 16;
end;

constructor TEffectChain.Create(const ASampleRate: Integer);
begin
  inherited Create;
  ValidateAudioFormat(ASampleRate, 2);
  FSampleRate := ASampleRate;
  FCost := 1;
end;

destructor TEffectChain.Destroy;
var
  LIndex: Integer;
begin
  for LIndex := 0 to High(FEffects) do
  begin
    FEffects[LIndex].FOwner := nil;
    FEffects[LIndex].Free;
  end;
  inherited;
end;

procedure TEffectChain.Add(const AEffect: TAudioEffect);
var
  LCost: Integer;
begin
  if FBusy or FFailed then
  begin
    raise EAudio.Create('Effect chain must be idle and healthy before adding effects');
  end;
  if AEffect = nil then
  begin
    raise EAudio.Create('Effect is required');
  end;
  if (AEffect.FOwner <> nil) or (AEffect.SampleRate <> FSampleRate) or
    (Length(FEffects) >= MaximumEffects) then
  begin
    raise EAudio.Create('Effect is already owned, mismatched, or exceeds chain capacity');
  end;
  LCost := AEffect.FrameCost;
  if (LCost < 1) or (LCost > 1000000) then
  begin
    raise EAudio.Create('Invalid effect frame cost');
  end;
  SetLength(FEffects, Length(FEffects) + 1);
  FEffects[High(FEffects)] := AEffect;
  AEffect.FOwner := Self;
  Inc(FCost, LCost);
end;

function TEffectChain.EffectCount: Integer;
begin
  Result := Length(FEffects);
end;

function TEffectChain.EffectAt(const AIndex: Integer): TAudioEffect;
begin
  if (AIndex < 0) or (AIndex >= Length(FEffects)) then
    raise EAudio.Create('Effect index outside chain');
  Result := FEffects[AIndex];
end;

procedure TEffectChain.Reset;
var
  LIndex: Integer;
begin
  if FBusy then
  begin
    raise EAudio.Create('Cannot reset an active effect chain');
  end;
  FFailed := True;
  FBusy := True;
  try
    for LIndex := 0 to High(FEffects) do
    begin
      FEffects[LIndex].Reset;
    end;
    FFailed := False;
  finally
    FBusy := False;
  end;
end;

procedure TEffectChain.Process(const ALeft, ARight: Double;
  out AOutputLeft, AOutputRight: Double);
var
  LLeft: Double;
  LRight: Double;
  LNextLeft: Double;
  LNextRight: Double;
  LIndex: Integer;
begin
  if FBusy or FFailed then
  begin
    raise EAudio.Create('Effect chain is active or requires Reset after failure');
  end;
  RequireFinite(ALeft, 'Effect input');
  RequireFinite(ARight, 'Effect input');
  if (Abs(ALeft) > MaximumDynamicsMagnitude) or (Abs(ARight) > MaximumDynamicsMagnitude) then
  begin
    raise EAudio.Create('Effect input exceeds magnitude bound');
  end;
  LLeft := ALeft;
  LRight := ARight;
  FBusy := True;
  try
    try
      for LIndex := 0 to High(FEffects) do
      begin
        FEffects[LIndex].Process(LLeft, LRight, LNextLeft, LNextRight);
        RequireFinite(LNextLeft, 'Effect output');
        RequireFinite(LNextRight, 'Effect output');
        if (Abs(LNextLeft) > MaximumDynamicsMagnitude) or
          (Abs(LNextRight) > MaximumDynamicsMagnitude) then
        begin
          raise EAudio.Create('Effect output exceeds magnitude bound');
        end;
        LLeft := LNextLeft;
        LRight := LNextRight;
      end;
      AOutputLeft := LLeft;
      AOutputRight := LRight;
    except
      FFailed := True;
      raise;
    end;
  finally
    FBusy := False;
  end;
end;

function RenderEffectClip(const ASource: TAudioClip; const AChain: TEffectChain;
  const ATailFrames: Integer): TAudioClip;
var
  LFrames: Int64;
  LFrame: Integer;
  LInputLeft: Double;
  LInputRight: Double;
  LLeft: Double;
  LRight: Double;
  LSamples: TAudioSamples;
begin
  if (ASource = nil) or (AChain = nil) then
  begin
    raise EAudio.Create('Effect rendering requires source and chain');
  end;
  LFrames := Int64(ASource.FrameCount) + ATailFrames;
  if (ASource.SampleRate <> AChain.SampleRate) or (ATailFrames < 0) or
    (LFrames > MaximumClipSamples div 2) or
    (LFrames * AChain.FrameCost > MaximumEffectVisits) or AChain.Failed or AChain.FBusy then
  begin
    raise EAudio.Create('Effect render format, size, work, or chain state is invalid');
  end;
  SetLength(LSamples, LFrames * 2);
  try
    for LFrame := 0 to LFrames - 1 do
    begin
      LInputLeft := 0;
      LInputRight := 0;
      if LFrame < ASource.FrameCount then
      begin
        LInputLeft := ASource.SampleAt(LFrame, 0);
        LInputRight := LInputLeft;
        if ASource.Channels = 2 then
        begin
          LInputRight := ASource.SampleAt(LFrame, 1);
        end;
      end;
      AChain.Process(LInputLeft, LInputRight, LLeft, LRight);
      if (Abs(LLeft) > MaximumFiniteFloat32) or (Abs(LRight) > MaximumFiniteFloat32) then
      begin
        { Processing consumed the frame; a failed render requires an explicit reset. }
        AChain.FFailed := True;
        raise EAudio.Create('Effect render output exceeds Single range');
      end;
      LSamples[LFrame * 2] := LLeft;
      LSamples[LFrame * 2 + 1] := LRight;
    end;
    Result := TAudioClip.Create(ASource.SampleRate, 2, LSamples);
  except
    AChain.FFailed := True;
    raise;
  end;
end;

end.
