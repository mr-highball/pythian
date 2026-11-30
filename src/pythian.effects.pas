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

  { Warm analog tanh saturation with post-saturation low-pass tone shaping,
    auto output level compensation, and dry/wet mix. }
  TDriveEffect = class(TAudioEffect)
  private
    FDriveGain: Double;
    FOutputTrim: Double;
    FMix: Double;
    FToneCoeff: Double;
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
    Pre-clip tightening HPF + midrange push -> 2x oversampled asymmetric triode/fuzz
    cascaded clipping -> 4-pole (24 dB/oct) speaker cabinet rolloff + cabinet thump
    and cone presence bite. }
  TAmpCabEffect = class(TAudioEffect)
  private
    FPreHpf: TBiquadFilter;
    FPreMid: TBiquadFilter;
    FCabLow: TBiquadFilter;
    FCabPres: TBiquadFilter;
    FCabLp1: TBiquadFilter;
    FCabLp2: TBiquadFilter;
    FDriveGain: Double;
    FFuzz: Double;
    FOutTrim: Double;
    FPrevInL, FPrevInR: Double;
    FStageLpL, FStageLpR: Double;
    FStageCoeff: Double;
    function ClipChannel(const X: Double; var AStageLp: Double): Double; inline;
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

constructor TDriveEffect.Create(const ASampleRate: Integer;
  const ADriveDb, AToneHz, AMix: Double);
var
  LClampedHz: Double;
begin
  inherited Create(ASampleRate);
  RequireFinite(ADriveDb, 'Drive dB');
  RequireFinite(AToneHz, 'Drive tone Hz');
  RequireFinite(AMix, 'Drive mix');
  if (ADriveDb < 0) or (ADriveDb > 30) or (AToneHz < 100) or
    (AToneHz >= ASampleRate * 0.5) or (AMix < 0) or (AMix > 1) then
    raise EAudio.Create('Drive parameters outside bounds');
  FDriveGain := Power(10.0, ADriveDb / 20.0);
  FOutputTrim := 1.0 / Max(1.0, Sqrt(FDriveGain));
  FMix := AMix;
  LClampedHz := Min(AToneHz, ASampleRate * 0.45);
  FToneCoeff := 1.0 - Exp(-2.0 * Pi * LClampedHz / ASampleRate);
  Reset;
end;

procedure TDriveEffect.Reset;
begin
  FStateLeft := 0;
  FStateRight := 0;
end;

procedure TDriveEffect.Process(const ALeft, ARight: Double;
  out AOutputLeft, AOutputRight: Double);
var
  LWetL, LWetR: Double;
begin
  RequireFinite(ALeft, 'Drive input');
  RequireFinite(ARight, 'Drive input');
  LWetL := SoftSatTanh(ALeft * FDriveGain) * FOutputTrim;
  LWetR := SoftSatTanh(ARight * FDriveGain) * FOutputTrim;
  FStateLeft := FStateLeft + FToneCoeff * (LWetL - FStateLeft);
  FStateRight := FStateRight + FToneCoeff * (LWetR - FStateRight);
  if Abs(FStateLeft) < 1e-24 then FStateLeft := 0;
  if Abs(FStateRight) < 1e-24 then FStateRight := 0;
  AOutputLeft := ALeft * (1.0 - FMix) + FStateLeft * FMix;
  AOutputRight := ARight * (1.0 - FMix) + FStateRight * FMix;
end;

function TDriveEffect.FrameCost: Integer;
begin
  Result := 4;
end;

constructor TAmpCabEffect.Create(const ASampleRate: Integer;
  const ADriveDb, AFuzz, ACabHz, APresence: Double);
var
  LS: TBiquadSettings;
  LMaxHz, LClampedCab: Double;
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
  FOutTrim := 0.56 / Max(1.0, Power(FDriveGain, 0.42));
  LMaxHz := ASampleRate * 0.44;
  LClampedCab := Min(ACabHz, LMaxHz);
  FStageCoeff := 1.0 - Exp(-2.0 * Pi * Min(4600.0, LMaxHz) / (ASampleRate * 2.0));

  try
    { 1. Tighten sub-bass flub before distortion so power chords chunk cleanly }
    LS := DefaultBiquadSettings;
    LS.Kind := bkHighPass;
    LS.FrequencyHz := Min(92.0, LMaxHz);
    LS.Q := 0.72;
    FPreHpf := TBiquadFilter.Create(ASampleRate, LS, 2);

    { 2. Pre-clip woody lower-mid push (Orange / Marshall tube growl, zero nasal honk) }
    LS := DefaultBiquadSettings;
    LS.Kind := bkPeak;
    LS.FrequencyHz := Min(580.0, LMaxHz);
    LS.Q := 0.85;
    LS.GainDb := 1.8 + 2.2 * (ADriveDb / 36.0);
    FPreMid := TBiquadFilter.Create(ASampleRate, LS, 2);

    { 3. 4x12 Cabinet resonant low chest thump }
    LS := DefaultBiquadSettings;
    LS.Kind := bkPeak;
    LS.FrequencyHz := Min(128.0, LMaxHz);
    LS.Q := 1.05;
    LS.GainDb := 2.8 + 1.8 * AFuzz;
    FCabLow := TBiquadFilter.Create(ASampleRate, LS, 2);

    { 4. Celestion 4x12 speaker cone warm presence bark }
    LS := DefaultBiquadSettings;
    LS.Kind := bkPeak;
    LS.FrequencyHz := Min(1550.0, LMaxHz);
    LS.Q := 1.00;
    LS.GainDb := -2.2 + 4.8 * APresence;
    FCabPres := TBiquadFilter.Create(ASampleRate, LS, 2);

    { 5. Steep 24 dB/oct (dual 2-pole Butterworth) speaker cabinet rolloff }
    LS := DefaultBiquadSettings;
    LS.Kind := bkLowPass;
    LS.FrequencyHz := LClampedCab;
    LS.Q := 0.76;
    FCabLp1 := TBiquadFilter.Create(ASampleRate, LS, 2);
    LS := DefaultBiquadSettings;
    LS.Kind := bkLowPass;
    LS.FrequencyHz := Min(LClampedCab * 1.12, LMaxHz);
    LS.Q := 0.68;
    FCabLp2 := TBiquadFilter.Create(ASampleRate, LS, 2);
  except
    FPreHpf.Free;
    FPreMid.Free;
    FCabLow.Free;
    FCabPres.Free;
    FCabLp1.Free;
    FCabLp2.Free;
    raise;
  end;
  Reset;
end;

destructor TAmpCabEffect.Destroy;
begin
  FCabLp2.Free;
  FCabLp1.Free;
  FCabPres.Free;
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
  FCabPres.Reset;
  FCabLp1.Reset;
  FCabLp2.Reset;
  FPrevInL := 0;
  FPrevInR := 0;
  FStageLpL := 0;
  FStageLpR := 0;
end;

function TAmpCabEffect.ClipChannel(const X: Double; var AStageLp: Double): Double;
var
  LStage1, LStage2, LBias, LFuzzDrive, LHard: Double;
begin
  { Stage 1: Asymmetric triode preamp (adds warm even-order 2nd harmonics) }
  LBias := 0.16 + 0.14 * FFuzz;
  LStage1 := SoftSatTanh(X * FDriveGain + LBias) - SoftSatTanh(LBias);
  { Interstage coupling lowpass prevents harsh digital aliasing }
  AStageLp := AStageLp + FStageCoeff * (LStage1 - AStageLp);
  if Abs(AStageLp) < 1e-24 then AStageLp := 0;
  { Stage 2: Velvety power-amp tube saturation blended with warm soft-knee fuzz }
  LFuzzDrive := 1.12 + 2.6 * FFuzz;
  LStage2 := SoftSatTanh(AStageLp * LFuzzDrive);
  LHard := SoftSatTanh(AStageLp * (1.8 + 4.2 * FFuzz)) * 0.88;
  Result := LStage2 * (1.0 - 0.22 * FFuzz) + LHard * (0.22 * FFuzz);
end;

procedure TAmpCabEffect.Process(const ALeft, ARight: Double;
  out AOutputLeft, AOutputRight: Double);
var
  LPreL, LPreR, LMidInL, LMidInR: Double;
  LOs1L, LOs2L, LOs1R, LOs2R: Double;
  LSatL, LSatR, LCabL, LCabR: Double;
begin
  RequireFinite(ALeft, 'AmpCab input');
  RequireFinite(ARight, 'AmpCab input');

  FPreHpf.ProcessStereo(ALeft, ARight, LPreL, LPreR);
  FPreMid.ProcessStereo(LPreL, LPreR, LPreL, LPreR);

  { 2x oversampled waveshaping (linear midpoint + boxcar decimation) }
  LMidInL := 0.5 * (FPrevInL + LPreL);
  LMidInR := 0.5 * (FPrevInR + LPreR);
  FPrevInL := LPreL;
  FPrevInR := LPreR;

  LOs1L := ClipChannel(LMidInL, FStageLpL);
  LOs2L := ClipChannel(LPreL, FStageLpL);
  LOs1R := ClipChannel(LMidInR, FStageLpR);
  LOs2R := ClipChannel(LPreR, FStageLpR);

  LSatL := 0.5 * (LOs1L + LOs2L) * FOutTrim;
  LSatR := 0.5 * (LOs1R + LOs2R) * FOutTrim;

  { 4x12 Speaker Cabinet Tone Stack }
  FCabLow.ProcessStereo(LSatL, LSatR, LCabL, LCabR);
  FCabPres.ProcessStereo(LCabL, LCabR, LCabL, LCabR);
  FCabLp1.ProcessStereo(LCabL, LCabR, LCabL, LCabR);
  FCabLp2.ProcessStereo(LCabL, LCabR, AOutputLeft, AOutputRight);
end;

function TAmpCabEffect.FrameCost: Integer;
begin
  Result := 10;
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
