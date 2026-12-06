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
unit pythian.source.modal;

{$mode delphi}
{$H+}

interface

uses
  pythian.source;

const
  ModalSourceVersion = 1;
  MaximumModalModes = 8;

type
  TModalProfile = (
    mpWoodBar,       { Marimba / Balafon hollow wooden bar overtones }
    mpMetalBar,      { Vibraphone / Celesta metallic bar bending modes }
    mpTineLamella,   { Kalimba / Mbira / Jaw Harp plucked lamella modes }
    mpHandpan,       { Handpan / Steelpan harmonic compound-dome tuning }
    mpGamelanBell,   { Gamelan / Tubular Bells paired-detune ombak shimmer }
    mpMembrane,      { Timpani / Tabla / Taiko / Powwow circular Bessel membrane }
    mpJawariBuzz     { Sitar / Biwa / Berimbau shimmering sympathetic bridge buzz }
  );

  TModalSettings = record
    Profile: TModalProfile;
    { Mallet/hammer/finger hardness (0 = soft yarn/felt, 1 = hard wood/metal/thumb). }
    MalletHardness: Double;
    { Initial physical strike click / skin / wood impact burst (0..1). }
    StrikeNoise: Double;
    { Fundamental T60 modal ring time in seconds (0.05..12.0). }
    DecaySeconds: Double;
    { Upper-mode damping bias (0 = bright metallic sustain, 1 = warm rapid woody decay). }
    HighDamping: Double;
    { Fine mode frequency stretch/compression (-0.25..0.50). }
    Inharmonicity: Double;
    { Initial strike tension pitch glide in cents (-600..600; positive drops downward). }
    PitchDropCents: Double;
    { Pitch glide time constant in seconds (0.005..0.50). }
    PitchDropSec: Double;
    { Optional amplitude tremolo (vibraphone motor fan / mouth-cavity shimmer). }
    TremoloHz: Double;
    TremoloDepth: Double;
    { Native stereo panorama spread across resonant modes (0..1). }
    StereoSpread: Double;
  end;

  { Physical mallet / bar / bell / lamellophone / tuned-membrane modal resonator
    bank using unconditionally stable coupled-form damped sinusoidal modes.
    Pure Pascal, native stereo (2 channels), deterministic seeded strike micro-texture. }
  TModalSourceFactory = class(TAudioSourceFactory)
  strict private
    FSettings: TModalSettings;
  public
    constructor Create(const ASettings: TModalSettings);
    function CreateSource(const ASampleRate: Integer; const ASeed: Cardinal): TAudioSource; override;
    procedure ValidateRange(const AMinimumHz, AMaximumHz: Double;
      const ASampleRate: Integer); override;
    function FrameCost(const ASampleRate: Integer): Integer; override;
    function Channels: Integer; override;
    property Settings: TModalSettings read FSettings;
  end;

function DefaultModalSettings: TModalSettings;
procedure ValidateModalSettings(const ASettings: TModalSettings);

implementation

uses
  Math,
  pythian.audio;

type
  TModalResonator = record
    Active: Boolean;
    Ratio: Double;
    BaseHz: Double;
    Weight: Double;
    DecayPerFrame: Double;
    ReleaseDecayPerFrame: Double;
    LeftGain: Double;
    RightGain: Double;
    CosW: Double;
    SinW: Double;
    X: Double;
    Y: Double;
  end;

  TModalSource = class(TAudioSource)
  private
    FSampleRate: Integer;
    FSeed: Cardinal;
    FSettings: TModalSettings;
    FModes: array[0..MaximumModalModes - 1] of TModalResonator;
    FModeCount: Integer;
    FInitialized: Boolean;
    FReleased: Boolean;
    FFrameAge: Integer;
    FStrikeFrames: Integer;
    FNoiseState: Cardinal;
    FNoiseLp: Double;
    FNoiseLpAlpha: Double;
    FPitchEnv: Double;
    FPitchDecay: Double;
    FPitchCounter: Integer;
    FTremPhase: Double;
    FNormGain: Double;
    procedure InitModesForFrequency(const AFrequencyHz: Double);
    procedure UpdateModeFrequencies(const AMult: Double);
  public
    constructor Create(const ASampleRate: Integer; const ASeed: Cardinal;
      const ASettings: TModalSettings);
    procedure Reset; override;
    procedure NoteOff; override;
    function ReadFrame(const AFrequencyHz: Double; out ALeft, ARight: Double): Boolean; override;
  end;

function DefaultModalSettings: TModalSettings;
begin
  Result := Default(TModalSettings);
  Result.Profile := mpWoodBar;
  Result.MalletHardness := 0.45;
  Result.StrikeNoise := 0.25;
  Result.DecaySeconds := 1.4;
  Result.HighDamping := 0.65;
  Result.Inharmonicity := 0.0;
  Result.PitchDropCents := 0.0;
  Result.PitchDropSec := 0.045;
  Result.TremoloHz := 0.0;
  Result.TremoloDepth := 0.0;
  Result.StereoSpread := 0.38;
end;

procedure ValidateModalSettings(const ASettings: TModalSettings);
begin
  if not (ASettings.Profile in [Low(TModalProfile)..High(TModalProfile)]) then
    raise EAudio.Create('Unsupported modal profile');
  RequireFinite(ASettings.MalletHardness, 'Modal mallet hardness');
  RequireFinite(ASettings.StrikeNoise, 'Modal strike noise');
  RequireFinite(ASettings.DecaySeconds, 'Modal decay seconds');
  RequireFinite(ASettings.HighDamping, 'Modal high damping');
  RequireFinite(ASettings.Inharmonicity, 'Modal inharmonicity');
  RequireFinite(ASettings.PitchDropCents, 'Modal pitch drop cents');
  RequireFinite(ASettings.PitchDropSec, 'Modal pitch drop seconds');
  RequireFinite(ASettings.TremoloHz, 'Modal tremolo Hz');
  RequireFinite(ASettings.TremoloDepth, 'Modal tremolo depth');
  RequireFinite(ASettings.StereoSpread, 'Modal stereo spread');
  if (ASettings.MalletHardness < 0) or (ASettings.MalletHardness > 1) then
    raise EAudio.Create('Modal mallet hardness must be 0..1');
  if (ASettings.StrikeNoise < 0) or (ASettings.StrikeNoise > 1) then
    raise EAudio.Create('Modal strike noise must be 0..1');
  if (ASettings.DecaySeconds < 0.05) or (ASettings.DecaySeconds > 12.0) then
    raise EAudio.Create('Modal decay seconds must be 0.05..12');
  if (ASettings.HighDamping < 0) or (ASettings.HighDamping > 1) then
    raise EAudio.Create('Modal high damping must be 0..1');
  if (ASettings.Inharmonicity < -0.25) or (ASettings.Inharmonicity > 0.50) then
    raise EAudio.Create('Modal inharmonicity must be -0.25..0.50');
  if (ASettings.PitchDropCents < -600.0) or (ASettings.PitchDropCents > 600.0) then
    raise EAudio.Create('Modal pitch drop cents must be -600..600');
  if (ASettings.PitchDropSec < 0.005) or (ASettings.PitchDropSec > 0.50) then
    raise EAudio.Create('Modal pitch drop seconds must be 0.005..0.50');
  if (ASettings.TremoloHz < 0) or (ASettings.TremoloHz > 14.0) then
    raise EAudio.Create('Modal tremolo Hz must be 0..14');
  if (ASettings.TremoloDepth < 0) or (ASettings.TremoloDepth > 0.85) then
    raise EAudio.Create('Modal tremolo depth must be 0..0.85');
  if (ASettings.StereoSpread < 0) or (ASettings.StereoSpread > 1) then
    raise EAudio.Create('Modal stereo spread must be 0..1');
end;

function ModalFastTanh(const X: Double): Double; inline;
var
  LExp: Double;
begin
  if X >= 8.0 then Exit(1.0);
  if X <= -8.0 then Exit(-1.0);
  LExp := Exp(2.0 * X);
  Result := (LExp - 1.0) / (LExp + 1.0);
end;

function ModalNextNoise(var AState: Cardinal): Double; inline;
begin
  if AState = 0 then
    AState := $85EBCA6B;
  AState := AState xor (AState shl 13);
  AState := AState xor (AState shr 17);
  AState := AState xor (AState shl 5);
  Result := (AState / 4294967295.0) * 2.0 - 1.0;
end;

constructor TModalSource.Create(const ASampleRate: Integer; const ASeed: Cardinal;
  const ASettings: TModalSettings);
var
  LLpHz: Double;
begin
  inherited Create;
  FSampleRate := ASampleRate;
  FSeed := ASeed;
  FSettings := ASettings;
  LLpHz := Min(FSampleRate * 0.43, 950.0 + 6200.0 * FSettings.MalletHardness);
  FNoiseLpAlpha := 1.0 - Exp(-2.0 * Pi * LLpHz / FSampleRate);
  FStrikeFrames := Max(8, Round(FSampleRate * (0.0055 - 0.0040 * FSettings.MalletHardness)));
  FPitchDecay := Exp(-1.0 / (Max(0.005, FSettings.PitchDropSec) * FSampleRate));
  Reset;
end;

procedure TModalSource.Reset;
var
  I: Integer;
begin
  for I := 0 to MaximumModalModes - 1 do
  begin
    FModes[I] := Default(TModalResonator);
  end;
  FModeCount := 0;
  FInitialized := False;
  FReleased := False;
  FFrameAge := 0;
  FNoiseState := FSeed xor $C2B2AE35;
  FNoiseLp := 0.0;
  FPitchEnv := 1.0;
  FPitchCounter := 0;
  FTremPhase := 0.0;
  FNormGain := 1.0;
end;

procedure TModalSource.NoteOff;
begin
  FReleased := True;
end;

procedure TModalSource.UpdateModeFrequencies(const AMult: Double);
var
  I: Integer;
  LHz, LW: Double;
begin
  for I := 0 to FModeCount - 1 do
  begin
    if not FModes[I].Active then Continue;
    LHz := Min(FSampleRate * 0.44, Max(16.0, FModes[I].BaseHz * AMult));
    LW := 2.0 * Pi * LHz / FSampleRate;
    FModes[I].CosW := Cos(LW);
    FModes[I].SinW := Sin(LW);
  end;
end;

procedure TModalSource.InitModesForFrequency(const AFrequencyHz: Double);
const
  CWoodRatios: array[0..4] of Double    = (1.000, 3.980, 9.200, 15.60, 2.000);
  CWoodWeights: array[0..4] of Double   = (1.000, 0.340, 0.140, 0.060, 0.090);

  CMetalRatios: array[0..4] of Double   = (1.000, 2.756, 5.404, 8.933, 13.34);
  CMetalWeights: array[0..4] of Double  = (1.000, 0.460, 0.240, 0.120, 0.060);

  CTineRatios: array[0..5] of Double    = (1.000, 2.000, 2.920, 4.180, 6.250, 9.850);
  CTineWeights: array[0..5] of Double   = (1.000, 0.360, 0.480, 0.280, 0.200, 0.120);

  CHandpanRatios: array[0..5] of Double = (1.000, 2.000, 3.000, 4.020, 5.140, 6.420);
  CHandpanWeights: array[0..5] of Double= (1.000, 0.620, 0.440, 0.240, 0.140, 0.080);

  CGamelanRatios: array[0..7] of Double = (1.000, 1.0055, 2.000, 2.011, 2.760, 3.820, 4.910, 6.180);
  CGamelanWeights: array[0..7] of Double= (0.880, 0.840, 0.520, 0.480, 0.360, 0.250, 0.170, 0.110);

  CMembRatios: array[0..5] of Double    = (1.000, 1.594, 2.136, 2.296, 2.653, 2.918);
  CMembWeights: array[0..5] of Double   = (1.000, 0.520, 0.340, 0.240, 0.180, 0.120);

  CJawariRatios: array[0..7] of Double  = (1.000, 2.000, 3.003, 4.008, 5.015, 6.024, 7.036, 8.050);
  CJawariWeights: array[0..7] of Double = (0.720, 0.820, 0.760, 0.640, 0.520, 0.400, 0.300, 0.220);
var
  I, LCount: Integer;
  LRatio, LWeight, LBaseHz, LMaxHz, LModeT60, LRelT60, LHardTilt, LPan, LSumSq: Double;
  LJitter, LInitMult, LW: Double;
  LSt: Cardinal;
begin
  LMaxHz := FSampleRate * 0.44;
  LSt := FSeed xor $1B873593;
  case FSettings.Profile of
    mpWoodBar:      LCount := 5;
    mpMetalBar:     LCount := 5;
    mpTineLamella:  LCount := 6;
    mpHandpan:      LCount := 6;
    mpGamelanBell:  LCount := 8;
    mpMembrane:     LCount := 6;
    mpJawariBuzz:   LCount := 8;
  else
    LCount := 5;
  end;
  FModeCount := LCount;
  LSumSq := 0.0;

  for I := 0 to LCount - 1 do
  begin
    case FSettings.Profile of
      mpWoodBar:     begin LRatio := CWoodRatios[I];    LWeight := CWoodWeights[I]; end;
      mpMetalBar:    begin LRatio := CMetalRatios[I];   LWeight := CMetalWeights[I]; end;
      mpTineLamella: begin LRatio := CTineRatios[I];    LWeight := CTineWeights[I]; end;
      mpHandpan:     begin LRatio := CHandpanRatios[I]; LWeight := CHandpanWeights[I]; end;
      mpGamelanBell: begin LRatio := CGamelanRatios[I]; LWeight := CGamelanWeights[I]; end;
      mpMembrane:    begin LRatio := CMembRatios[I];    LWeight := CMembWeights[I]; end;
    else
      begin LRatio := CJawariRatios[I]; LWeight := CJawariWeights[I]; end;
    end;

    { Apply smooth inharmonicity stretch to overtones (keeping mode 0 pinned at 1.0) }
    if (I > 0) and (LRatio > 1.02) then
      LRatio := 1.0 + (LRatio - 1.0) * (1.0 + FSettings.Inharmonicity);

    { Subtle deterministic per-strike modal micro-detune (+/-0.25%) for realism }
    LJitter := 1.0 + 0.0025 * ModalNextNoise(LSt);
    if I = 0 then
      LBaseHz := AFrequencyHz
    else
      LBaseHz := AFrequencyHz * LRatio * LJitter;

    if LBaseHz >= LMaxHz then
    begin
      FModes[I].Active := False;
      Continue;
    end;

    { Mallet hardness emphasizes upper modes smoothly }
    if I = 0 then
      LHardTilt := 1.0
    else
      LHardTilt := Power(Max(0.18, 0.24 + 0.92 * FSettings.MalletHardness), Min(2.4, Sqrt(LRatio) * 0.65));

    FModes[I].Active := True;
    FModes[I].Ratio := LRatio;
    FModes[I].BaseHz := LBaseHz;
    FModes[I].Weight := LWeight * LHardTilt;
    LSumSq := LSumSq + Sqr(FModes[I].Weight);

    { Upper modes decay exponentially faster based on HighDamping (0..1) }
    LModeT60 := FSettings.DecaySeconds /
      Power(Max(1.0, LRatio), 0.35 + 1.55 * FSettings.HighDamping);
    if LModeT60 < 0.015 then LModeT60 := 0.015;
    { T60 decay -> exp(-6.9078 / (T60 * SR)) }
    FModes[I].DecayPerFrame := Exp(-6.907755 / (LModeT60 * FSampleRate));
    LRelT60 := Min(LModeT60, Max(0.04, FSettings.DecaySeconds * 0.22));
    FModes[I].ReleaseDecayPerFrame := Exp(-6.907755 / (LRelT60 * FSampleRate));

    { Alternate stereo mode panning while keeping fundamental centered }
    if I = 0 then
      LPan := 0.0
    else
    begin
      LPan := (Double(I) / Double(Max(1, LCount - 1))) * FSettings.StereoSpread;
      if (I mod 2) = 1 then
        LPan := -LPan;
    end;
    FModes[I].LeftGain := Cos((LPan + 1.0) * Pi * 0.25);
    FModes[I].RightGain := Sin((LPan + 1.0) * Pi * 0.25);

    LInitMult := Power(2.0, FSettings.PitchDropCents / 1200.0);
    LW := 2.0 * Pi * Min(LMaxHz, Max(16.0, LBaseHz * LInitMult)) / FSampleRate;
    FModes[I].CosW := Cos(LW);
    FModes[I].SinW := Sin(LW);
    FModes[I].X := 0.0;
    FModes[I].Y := 0.0;
  end;

  if LSumSq < 0.01 then
  begin
    { Guarantee mode 0 even at very high MIDI notes / 8 kHz sample rates }
    FModes[0].Active := True;
    FModes[0].BaseHz := Min(LMaxHz, Max(20.0, AFrequencyHz));
    FModes[0].Weight := 1.0;
    FModes[0].DecayPerFrame := Exp(-6.907755 / (Max(0.05, FSettings.DecaySeconds) * FSampleRate));
    FModes[0].ReleaseDecayPerFrame := FModes[0].DecayPerFrame;
    FModes[0].LeftGain := 0.7071;
    FModes[0].RightGain := 0.7071;
    LW := 2.0 * Pi * FModes[0].BaseHz / FSampleRate;
    FModes[0].CosW := Cos(LW);
    FModes[0].SinW := Sin(LW);
    LSumSq := 1.0;
  end;
  FNormGain := 1.18 / Sqrt(LSumSq);
  FInitialized := True;
end;

function TModalSource.ReadFrame(const AFrequencyHz: Double;
  out ALeft, ARight: Double): Boolean;
var
  I: Integer;
  LImpulse, LStrikePos, LNoise, LDecay, LNewX, LNewY, LVal: Double;
  LLeft, LRight, LTremGain, LMult: Double;
begin
  RequireFinite(AFrequencyHz, 'Modal frequency');
  if AFrequencyHz <= 0.0 then
  begin
    ALeft := 0.0;
    ARight := 0.0;
    Exit(True);
  end;

  if not FInitialized then
    InitModesForFrequency(AFrequencyHz);

  { Optional membrane pitch-drop tension glide (control-rate every 16 frames) }
  if (FSettings.PitchDropCents <> 0.0) and (FPitchEnv > 1e-4) then
  begin
    if FPitchCounter = 0 then
    begin
      LMult := Power(2.0, (FSettings.PitchDropCents * FPitchEnv) / 1200.0);
      UpdateModeFrequencies(LMult);
    end;
    Inc(FPitchCounter);
    if FPitchCounter >= 16 then
      FPitchCounter := 0;
    FPitchEnv := FPitchEnv * FPitchDecay;
  end;

  { Smooth raised-cosine mallet strike pulse + filtered wood/metal/skin click }
  LImpulse := 0.0;
  LNoise := 0.0;
  if FFrameAge < FStrikeFrames then
  begin
    LStrikePos := FFrameAge / Double(FStrikeFrames);
    LImpulse := (0.5 - 0.5 * Cos(2.0 * Pi * LStrikePos)) * (2.6 / Double(FStrikeFrames));
    if FSettings.StrikeNoise > 0.0 then
    begin
      FNoiseLp := FNoiseLp + FNoiseLpAlpha * (ModalNextNoise(FNoiseState) - FNoiseLp);
      LNoise := FNoiseLp * (1.0 - LStrikePos) * FSettings.StrikeNoise * 0.42;
    end;
  end;

  LLeft := LNoise * 0.7071;
  LRight := LNoise * 0.7071;

  for I := 0 to FModeCount - 1 do
  begin
    if not FModes[I].Active then Continue;
    if FReleased then
      LDecay := FModes[I].ReleaseDecayPerFrame
    else
      LDecay := FModes[I].DecayPerFrame;

    { Excite coupled-form oscillator on the strike window }
    if LImpulse > 0.0 then
      FModes[I].X := FModes[I].X + LImpulse * FModes[I].Weight;

    { Unconditionally stable damped rotation }
    LNewX := LDecay * (FModes[I].CosW * FModes[I].X - FModes[I].SinW * FModes[I].Y);
    LNewY := LDecay * (FModes[I].SinW * FModes[I].X + FModes[I].CosW * FModes[I].Y);
    if Abs(LNewX) < 1e-24 then LNewX := 0.0;
    if Abs(LNewY) < 1e-24 then LNewY := 0.0;
    FModes[I].X := LNewX;
    FModes[I].Y := LNewY;

    LVal := LNewY * FNormGain;
    LLeft := LLeft + LVal * FModes[I].LeftGain;
    LRight := LRight + LVal * FModes[I].RightGain;
  end;

  { Optional vibraphone motor fan / mouth-cavity amplitude tremolo }
  if (FSettings.TremoloHz > 0.0) and (FSettings.TremoloDepth > 0.0) then
  begin
    LTremGain := 1.0 - FSettings.TremoloDepth * (0.5 - 0.5 * Cos(2.0 * Pi * FTremPhase));
    LLeft := LLeft * LTremGain;
    LRight := LRight * LTremGain;
    FTremPhase := FTremPhase + FSettings.TremoloHz / FSampleRate;
    if FTremPhase >= 1.0 then
      FTremPhase := FTremPhase - 1.0;
  end;

  if FFrameAge < 10000000 then Inc(FFrameAge);

  ALeft := ModalFastTanh(LLeft * 1.15) * 0.90;
  ARight := ModalFastTanh(LRight * 1.15) * 0.90;
  Result := True;
end;

constructor TModalSourceFactory.Create(const ASettings: TModalSettings);
begin
  inherited Create;
  ValidateModalSettings(ASettings);
  FSettings := ASettings;
end;

function TModalSourceFactory.CreateSource(const ASampleRate: Integer;
  const ASeed: Cardinal): TAudioSource;
begin
  ValidateAudioFormat(ASampleRate, 2);
  Result := TModalSource.Create(ASampleRate, ASeed, FSettings);
end;

procedure TModalSourceFactory.ValidateRange(const AMinimumHz, AMaximumHz: Double;
  const ASampleRate: Integer);
begin
  ValidateAudioFormat(ASampleRate, 2);
  RequireFinite(AMinimumHz, 'Modal minimum Hz');
  RequireFinite(AMaximumHz, 'Modal maximum Hz');
  if (AMinimumHz <= 0) or (AMaximumHz < AMinimumHz) then
    raise EAudio.Create('Modal frequency range must be positive and ordered');
end;

function TModalSourceFactory.FrameCost(const ASampleRate: Integer): Integer;
begin
  ValidateAudioFormat(ASampleRate, 2);
  Result := 12;
end;

function TModalSourceFactory.Channels: Integer;
begin
  Result := 2;
end;

end.
