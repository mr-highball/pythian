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
unit pythian.source.wind;

{$mode delphi}
{$H+}

interface

uses
  pythian.source;

const
  WindSourceVersion = 1;

type
  TWindExcitationKind = (
    wekAirJet,
    wekSingleReed,
    wekDoubleReed,
    wekLipBrass,
    wekVocalFormant
  );

  TWindSettings = record
    Excitation: TWindExcitationKind;
    { Continuous breath/rosin/air turbulence (0..1). }
    BreathNoise: Double;
    { Initial attack chiff / tongue / embouchure puff burst (0..1). }
    ChiffAmount: Double;
    { Reed stiffness / lip bite / harmonic brightness (0..1). }
    ReedHardness: Double;
    { Harmonic symmetry: 0 = full conical/saw harmonics, 1 = hollow cylindrical odd-dominant
      (or mirliton buzz intensity for wekVocalFormant). }
    OddEvenBalance: Double;
    { Three parallel acoustic bore/vowel/horn/body resonant formants (Hz; 0 disables band). }
    Formant1Hz: Double;
    Formant2Hz: Double;
    Formant3Hz: Double;
    { Resonance Q factor for active formant bands (0.5..18.0). }
    FormantQ: Double;
    { Blend between dry bore wave and 3-band formant bank (0..1). }
    FormantMix: Double;
    { Optional dynamic modulation of Formant2Hz: if FormantModHz > 0, periodic LFO
      (e.g. didgeridoo throat resonance); if FormantModHz = 0 and FormantModDepth > 0,
      one-shot decaying sweep (e.g. jaw-harp / gourd resonance). }
    FormantModHz: Double;
    FormantModDepth: Double;
    { Organic delayed vibrato parameters. }
    VibratoHz: Double;
    VibratoCents: Double;
    VibratoDelaySec: Double;
  end;

  { Physical breath / reed / brass-lip / vocal-formant wind and bowed-formant
    audio source factory. Pure Pascal, deterministic seeded noise, native + pas2js. }
  TWindSourceFactory = class(TAudioSourceFactory)
  strict private
    FSettings: TWindSettings;
  public
    constructor Create(const ASettings: TWindSettings);
    function CreateSource(const ASampleRate: Integer; const ASeed: Cardinal): TAudioSource; override;
    procedure ValidateRange(const AMinimumHz, AMaximumHz: Double;
      const ASampleRate: Integer); override;
    function FrameCost(const ASampleRate: Integer): Integer; override;
    function Channels: Integer; override;
    property Settings: TWindSettings read FSettings;
  end;

function DefaultWindSettings: TWindSettings;
procedure ValidateWindSettings(const ASettings: TWindSettings);

implementation

uses
  Math,
  pythian.audio;

type
  TFormantBand = record
    Active: Boolean;
    B0, B1, B2, A1, A2: Double;
    Z1, Z2: Double;
  end;

  TWindSource = class(TAudioSource)
  private
    FSampleRate: Integer;
    FSeed: Cardinal;
    FSettings: TWindSettings;
    FPhase: Double;
    FVibPhase: Double;
    FFModPhase: Double;
    FNoiseState: Cardinal;
    FNoiseHpPrev: Double;
    FNoiseHpOut: Double;
    FNoiseLpOut: Double;
    FNoiseHpAlpha: Double;
    FNoiseLpAlpha: Double;
    FFormants: array[0..2] of TFormantBand;
    FActiveFormants: Integer;
    FFrameAge: Integer;
    FChiffDecay: Double;
    FChiffEnv: Double;
    FSettleEnv: Double;
    FSettleDecay: Double;
    FBloomEnv: Double;
    FBloomRate: Double;
    FModControlCounter: Integer;
    procedure ConfigureBandPass(var ABand: TFormantBand; const AHz, AQ: Double);
    procedure InitFilters;
  public
    constructor Create(const ASampleRate: Integer; const ASeed: Cardinal;
      const ASettings: TWindSettings);
    procedure Reset; override;
    function ReadFrame(const AFrequencyHz: Double; out ALeft, ARight: Double): Boolean; override;
  end;

function DefaultWindSettings: TWindSettings;
begin
  Result := Default(TWindSettings);
  Result.Excitation := wekAirJet;
  Result.BreathNoise := 0.14;
  Result.ChiffAmount := 0.28;
  Result.ReedHardness := 0.35;
  Result.OddEvenBalance := 0.25;
  Result.Formant1Hz := 750.0;
  Result.Formant2Hz := 1850.0;
  Result.Formant3Hz := 3200.0;
  Result.FormantQ := 2.4;
  Result.FormantMix := 0.35;
  Result.FormantModHz := 0.0;
  Result.FormantModDepth := 0.0;
  Result.VibratoHz := 5.2;
  Result.VibratoCents := 14.0;
  Result.VibratoDelaySec := 0.22;
end;

procedure ValidateWindSettings(const ASettings: TWindSettings);
begin
  if not (ASettings.Excitation in [Low(TWindExcitationKind)..High(TWindExcitationKind)]) then
    raise EAudio.Create('Unsupported wind excitation kind');
  RequireFinite(ASettings.BreathNoise, 'Wind breath noise');
  RequireFinite(ASettings.ChiffAmount, 'Wind chiff amount');
  RequireFinite(ASettings.ReedHardness, 'Wind reed hardness');
  RequireFinite(ASettings.OddEvenBalance, 'Wind odd/even balance');
  RequireFinite(ASettings.Formant1Hz, 'Wind formant 1 Hz');
  RequireFinite(ASettings.Formant2Hz, 'Wind formant 2 Hz');
  RequireFinite(ASettings.Formant3Hz, 'Wind formant 3 Hz');
  RequireFinite(ASettings.FormantQ, 'Wind formant Q');
  RequireFinite(ASettings.FormantMix, 'Wind formant mix');
  RequireFinite(ASettings.FormantModHz, 'Wind formant mod Hz');
  RequireFinite(ASettings.FormantModDepth, 'Wind formant mod depth');
  RequireFinite(ASettings.VibratoHz, 'Wind vibrato Hz');
  RequireFinite(ASettings.VibratoCents, 'Wind vibrato cents');
  RequireFinite(ASettings.VibratoDelaySec, 'Wind vibrato delay');
  if (ASettings.BreathNoise < 0) or (ASettings.BreathNoise > 1) then
    raise EAudio.Create('Wind breath noise must be 0..1');
  if (ASettings.ChiffAmount < 0) or (ASettings.ChiffAmount > 1) then
    raise EAudio.Create('Wind chiff amount must be 0..1');
  if (ASettings.ReedHardness < 0) or (ASettings.ReedHardness > 1) then
    raise EAudio.Create('Wind reed hardness must be 0..1');
  if (ASettings.OddEvenBalance < 0) or (ASettings.OddEvenBalance > 1) then
    raise EAudio.Create('Wind odd/even balance must be 0..1');
  if (ASettings.Formant1Hz < 0) or (ASettings.Formant1Hz > 16000) or
     (ASettings.Formant2Hz < 0) or (ASettings.Formant2Hz > 16000) or
     (ASettings.Formant3Hz < 0) or (ASettings.Formant3Hz > 16000) then
    raise EAudio.Create('Wind formant frequency must be 0..16000 Hz');
  if (ASettings.FormantQ < 0.5) or (ASettings.FormantQ > 18.0) then
    raise EAudio.Create('Wind formant Q must be 0.5..18');
  if (ASettings.FormantMix < 0) or (ASettings.FormantMix > 1) then
    raise EAudio.Create('Wind formant mix must be 0..1');
  if (ASettings.FormantModHz < 0) or (ASettings.FormantModHz > 16.0) then
    raise EAudio.Create('Wind formant mod Hz must be 0..16');
  if (ASettings.FormantModDepth < 0) or (ASettings.FormantModDepth > 0.75) then
    raise EAudio.Create('Wind formant mod depth must be 0..0.75');
  if (ASettings.VibratoHz < 0) or (ASettings.VibratoHz > 12.0) then
    raise EAudio.Create('Wind vibrato Hz must be 0..12');
  if (ASettings.VibratoCents < 0) or (ASettings.VibratoCents > 80.0) then
    raise EAudio.Create('Wind vibrato cents must be 0..80');
  if (ASettings.VibratoDelaySec < 0) or (ASettings.VibratoDelaySec > 1.5) then
    raise EAudio.Create('Wind vibrato delay must be 0..1.5 s');
end;

function WindFastTanh(const X: Double): Double; inline;
var
  LExp: Double;
begin
  if X >= 8.0 then Exit(1.0);
  if X <= -8.0 then Exit(-1.0);
  LExp := Exp(2.0 * X);
  Result := (LExp - 1.0) / (LExp + 1.0);
end;

function WindPolyBlep(const APhase, AStep: Double): Double; inline;
var
  T: Double;
begin
  if AStep <= 0 then Exit(0.0);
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
  Result := 0.0;
end;

function WindNextNoise(var AState: Cardinal): Double; inline;
begin
  if AState = 0 then
    AState := $9E3779B9;
  AState := AState xor (AState shl 13);
  AState := AState xor (AState shr 17);
  AState := AState xor (AState shl 5);
  Result := (AState / 4294967295.0) * 2.0 - 1.0;
end;

constructor TWindSource.Create(const ASampleRate: Integer; const ASeed: Cardinal;
  const ASettings: TWindSettings);
begin
  inherited Create;
  FSampleRate := ASampleRate;
  FSeed := ASeed;
  FSettings := ASettings;
  InitFilters;
  Reset;
end;

procedure TWindSource.ConfigureBandPass(var ABand: TFormantBand; const AHz, AQ: Double);
var
  LSafeHz, LW0, LCosW0, LSinW0, LAlpha, LA0: Double;
begin
  if AHz <= 20.0 then
  begin
    ABand.Active := False;
    ABand.B0 := 0; ABand.B1 := 0; ABand.B2 := 0;
    ABand.A1 := 0; ABand.A2 := 0;
    Exit;
  end;
  LSafeHz := Max(40.0, Min(FSampleRate * 0.43, AHz));
  LW0 := 2.0 * Pi * LSafeHz / FSampleRate;
  LCosW0 := Cos(LW0);
  LSinW0 := Sin(LW0);
  LAlpha := LSinW0 / (2.0 * Max(0.5, AQ));
  LA0 := 1.0 + LAlpha;
  { Constant 0 dB peak gain bandpass (b0 = alpha / a0) }
  ABand.Active := True;
  ABand.B0 := LAlpha / LA0;
  ABand.B1 := 0.0;
  ABand.B2 := -LAlpha / LA0;
  ABand.A1 := (-2.0 * LCosW0) / LA0;
  ABand.A2 := (1.0 - LAlpha) / LA0;
end;

procedure TWindSource.InitFilters;
var
  LHpHz, LLpHz: Double;
  I: Integer;
begin
  case FSettings.Excitation of
    wekAirJet:
      begin
        LHpHz := 950.0;
        LLpHz := 4800.0;
        FChiffDecay := Exp(-1.0 / (0.028 * FSampleRate));
        FSettleDecay := Exp(-1.0 / (0.018 * FSampleRate));
        FBloomRate := 1.0 - Exp(-1.0 / (0.045 * FSampleRate));
      end;
    wekSingleReed:
      begin
        LHpHz := 1200.0;
        LLpHz := 4200.0;
        FChiffDecay := Exp(-1.0 / (0.016 * FSampleRate));
        FSettleDecay := Exp(-1.0 / (0.014 * FSampleRate));
        FBloomRate := 1.0 - Exp(-1.0 / (0.038 * FSampleRate));
      end;
    wekDoubleReed:
      begin
        LHpHz := 1400.0;
        LLpHz := 5400.0;
        FChiffDecay := Exp(-1.0 / (0.014 * FSampleRate));
        FSettleDecay := Exp(-1.0 / (0.022 * FSampleRate));
        FBloomRate := 1.0 - Exp(-1.0 / (0.042 * FSampleRate));
      end;
    wekLipBrass:
      begin
        LHpHz := 700.0;
        LLpHz := 3400.0;
        FChiffDecay := Exp(-1.0 / (0.022 * FSampleRate));
        FSettleDecay := Exp(-1.0 / (0.020 * FSampleRate));
        FBloomRate := 1.0 - Exp(-1.0 / (0.068 * FSampleRate));
      end;
  else
    begin
      LHpHz := 1500.0;
      LLpHz := 6200.0;
      FChiffDecay := Exp(-1.0 / (0.020 * FSampleRate));
      FSettleDecay := Exp(-1.0 / (0.024 * FSampleRate));
      FBloomRate := 1.0 - Exp(-1.0 / (0.055 * FSampleRate));
    end;
  end;
  FNoiseHpAlpha := Exp(-2.0 * Pi * Min(FSampleRate * 0.36, LHpHz) / FSampleRate);
  FNoiseLpAlpha := 1.0 - Exp(-2.0 * Pi * Min(FSampleRate * 0.43, LLpHz) / FSampleRate);

  ConfigureBandPass(FFormants[0], FSettings.Formant1Hz, FSettings.FormantQ * 0.88);
  ConfigureBandPass(FFormants[1], FSettings.Formant2Hz, FSettings.FormantQ);
  ConfigureBandPass(FFormants[2], FSettings.Formant3Hz, FSettings.FormantQ * 1.15);
  FActiveFormants := 0;
  for I := 0 to 2 do
    if FFormants[I].Active then
      Inc(FActiveFormants);
end;

procedure TWindSource.Reset;
var
  I: Integer;
  LSt: Cardinal;
begin
  LSt := FSeed xor $517CC1B7;
  FPhase := (WindNextNoise(LSt) + 1.0) * 0.08;
  FVibPhase := (WindNextNoise(LSt) + 1.0) * 0.5;
  FFModPhase := 0.0;
  FNoiseState := FSeed xor $A5A53C3C;
  FNoiseHpPrev := 0.0;
  FNoiseHpOut := 0.0;
  FNoiseLpOut := 0.0;
  for I := 0 to 2 do
  begin
    FFormants[I].Z1 := 0.0;
    FFormants[I].Z2 := 0.0;
  end;
  if (FSettings.Formant2Hz > 20.0) and (FSettings.FormantModDepth > 0.0) then
    ConfigureBandPass(FFormants[1], FSettings.Formant2Hz, FSettings.FormantQ);
  FFrameAge := 0;
  FChiffEnv := 1.0;
  FSettleEnv := 1.0;
  FBloomEnv := 0.15;
  FModControlCounter := 0;
end;

function TWindSource.ReadFrame(const AFrequencyHz: Double;
  out ALeft, ARight: Double): Boolean;
const
  CCentsToLn = 0.0005776226504666211; // Ln(2) / 1200
var
  LFreq, LTimeSec, LVibRamp, LVibCents, LSettleCents, LPitchRad: Double;
  LStep, LPhase, LSaw, LPulse, LHalf, LPw, LPh2, LSaw2: Double;
  LExc, LNoiseRaw, LBreath, LDrive, LNorm, LFormantSum, LBandOut, LOut: Double;
  LF2Hz, LFModVal: Double;
  I: Integer;
begin
  RequireFinite(AFrequencyHz, 'Wind frequency');
  if AFrequencyHz <= 0.0 then
  begin
    ALeft := 0.0;
    ARight := 0.0;
    Exit(True);
  end;

  LTimeSec := FFrameAge / Double(FSampleRate);

  { Organic delayed vibrato + subtle initial breath pitch-settle }
  LVibCents := 0.0;
  if (FSettings.VibratoHz > 0.0) and (FSettings.VibratoCents > 0.0) then
  begin
    if LTimeSec > FSettings.VibratoDelaySec then
    begin
      LVibRamp := Min(1.0, (LTimeSec - FSettings.VibratoDelaySec) / 0.25);
      LVibCents := FSettings.VibratoCents * LVibRamp * Sin(2.0 * Pi * FVibPhase);
    end;
    FVibPhase := FVibPhase + FSettings.VibratoHz / FSampleRate;
    if FVibPhase >= 1.0 then
      FVibPhase := FVibPhase - 1.0;
  end;

  if FSettings.Excitation in [wekAirJet, wekDoubleReed] then
    LSettleCents := -20.0 * FSettings.ChiffAmount * FSettleEnv
  else
    LSettleCents := -10.0 * FSettings.ChiffAmount * FSettleEnv;

  LPitchRad := (LVibCents + LSettleCents) * CCentsToLn;
  LFreq := AFrequencyHz * (1.0 + LPitchRad + 0.5 * LPitchRad * LPitchRad);
  LStep := LFreq / FSampleRate;
  if LStep >= 0.485 then
    LStep := 0.485;

  { Band-shaped deterministic breath / chiff / rosin noise }
  LNoiseRaw := WindNextNoise(FNoiseState);
  FNoiseHpOut := FNoiseHpAlpha * (FNoiseHpOut + LNoiseRaw - FNoiseHpPrev);
  FNoiseHpPrev := LNoiseRaw;
  FNoiseLpOut := FNoiseLpOut + FNoiseLpAlpha * (FNoiseHpOut - FNoiseLpOut);
  LBreath := FNoiseLpOut * (FSettings.BreathNoise * 0.42 +
    FSettings.ChiffAmount * 0.92 * FChiffEnv);

  LPhase := FPhase;
  case FSettings.Excitation of
    wekAirJet:
      begin
        { Air-jet flute edge wave: smooth fundamental + jet-overblow harmonics + breath }
        LExc := Sin(2.0 * Pi * LPhase) +
          (0.14 + 0.28 * FSettings.ReedHardness) * (1.0 - 0.65 * FSettings.OddEvenBalance) *
            Sin(4.0 * Pi * LPhase) +
          (0.06 + 0.16 * FSettings.ReedHardness) * Sin(6.0 * Pi * LPhase) +
          (0.04 * FSettings.ReedHardness) * Sin(8.0 * Pi * LPhase);
        LExc := WindFastTanh((LExc * 0.78 + LBreath * 0.65) * (1.0 + 0.55 * FSettings.ReedHardness));
        LExc := LExc * 0.82 + LBreath * 0.55;
      end;
    wekSingleReed:
      begin
        { Single-reed: blend conical saw (saxophone) and hollow cylindrical square (clarinet) }
        LSaw := (2.0 * LPhase - 1.0) - WindPolyBlep(LPhase, LStep);
        if LPhase < 0.5 then LPulse := 1.0 else LPulse := -1.0;
        LHalf := LPhase + 0.5;
        if LHalf >= 1.0 then LHalf := LHalf - 1.0;
        LPulse := LPulse + WindPolyBlep(LPhase, LStep) - WindPolyBlep(LHalf, LStep);
        LExc := (1.0 - FSettings.OddEvenBalance) * LSaw + FSettings.OddEvenBalance * LPulse;
        LDrive := 1.0 + 2.4 * FSettings.ReedHardness * (0.45 + 0.55 * FBloomEnv);
        LNorm := WindFastTanh(LDrive);
        if LNorm < 0.2 then LNorm := 1.0;
        LExc := WindFastTanh((LExc + LBreath * 0.22) * LDrive) / LNorm * 0.85 + LBreath * 0.28;
      end;
    wekDoubleReed:
      begin
        { Narrow asymmetric pulse wave: nasal upper-harmonic double-reed buzz }
        LPw := 0.14 + 0.24 * (1.0 - FSettings.OddEvenBalance);
        LSaw := (2.0 * LPhase - 1.0) - WindPolyBlep(LPhase, LStep);
        LPh2 := LPhase + LPw;
        if LPh2 >= 1.0 then LPh2 := LPh2 - 1.0;
        LSaw2 := (2.0 * LPh2 - 1.0) - WindPolyBlep(LPh2, LStep);
        LExc := (LSaw - LSaw2) * 0.72 + 0.24 * Sin(2.0 * Pi * LPhase);
        LDrive := 1.2 + 2.2 * FSettings.ReedHardness * (0.55 + 0.45 * FBloomEnv);
        LNorm := WindFastTanh(LDrive);
        if LNorm < 0.2 then LNorm := 1.0;
        LExc := WindFastTanh((LExc + LBreath * 0.18) * LDrive) / LNorm * 0.86 + LBreath * 0.22;
      end;
    wekLipBrass:
      begin
        { Brass lip-valve: blooming saw + mellow fundamental + lip saturation }
        LSaw := (2.0 * LPhase - 1.0) - WindPolyBlep(LPhase, LStep);
        LExc := (0.42 + 0.58 * FBloomEnv) * LSaw +
          (0.45 - 0.25 * FSettings.ReedHardness) * Sin(2.0 * Pi * LPhase);
        LDrive := 1.15 + 2.5 * FSettings.ReedHardness * FBloomEnv;
        LNorm := WindFastTanh(LDrive);
        if LNorm < 0.2 then LNorm := 1.0;
        LExc := WindFastTanh((LExc + 0.14 * FSettings.OddEvenBalance + LBreath * 0.16) * LDrive) / LNorm;
        LExc := LExc * 0.84 + LBreath * 0.20;
      end;
  else
    begin
      { Vocal glottal / bowed string / mirliton kazoo excitation }
      LSaw := (2.0 * LPhase - 1.0) - WindPolyBlep(LPhase, LStep);
      if FSettings.OddEvenBalance > 0.65 then
      begin
        { Mirliton wax-paper membrane buzz (Kazoo): asymmetric resonant buzz clip }
        LPw := 0.22;
        LPh2 := LPhase + LPw;
        if LPh2 >= 1.0 then LPh2 := LPh2 - 1.0;
        LSaw2 := (2.0 * LPh2 - 1.0) - WindPolyBlep(LPh2, LStep);
        LExc := (LSaw - LSaw2 * 0.85) * 0.90 + 0.35 * Sin(4.0 * Pi * LPhase);
        LExc := WindFastTanh((LExc + 0.22) * (2.2 + 2.4 * FSettings.ReedHardness)) -
          WindFastTanh(0.22 * (2.2 + 2.4 * FSettings.ReedHardness));
        LExc := LExc * 0.76 + LBreath * 0.32;
      end
      else
      begin
        { Smooth glottal pulse / bowed string + subtle air/rosin bed }
        LExc := 0.68 * LSaw + 0.34 * Sin(2.0 * Pi * LPhase) +
          (0.16 * FSettings.ReedHardness) * Sin(4.0 * Pi * LPhase);
        LExc := WindFastTanh(LExc * (1.0 + 1.1 * FSettings.ReedHardness)) * 0.85 +
          LBreath * 0.30;
      end;
    end;
  end;

  { Optional dynamic modulation of Formant 2 (every 16 samples for smooth low-CPU sweep) }
  if (FSettings.Formant2Hz > 20.0) and (FSettings.FormantModDepth > 0.0) then
  begin
    if FModControlCounter = 0 then
    begin
      if FSettings.FormantModHz > 0.0 then
      begin
        LFModVal := Sin(2.0 * Pi * FFModPhase);
        FFModPhase := FFModPhase + (FSettings.FormantModHz * 16.0) / FSampleRate;
        if FFModPhase >= 1.0 then
          FFModPhase := FFModPhase - Trunc(FFModPhase);
        LF2Hz := FSettings.Formant2Hz * (1.0 + FSettings.FormantModDepth * LFModVal);
      end
      else
      begin
        { One-shot decaying mouth/gourd vowel sweep }
        LFModVal := Exp(-LTimeSec / 0.22);
        LF2Hz := FSettings.Formant2Hz * (0.62 + 0.85 * FSettings.FormantModDepth * LFModVal);
      end;
      ConfigureBandPass(FFormants[1], LF2Hz, FSettings.FormantQ);
    end;
    Inc(FModControlCounter);
    if FModControlCounter >= 16 then
      FModControlCounter := 0;
  end;

  { 3-band parallel resonant formant / bore filter bank (DF-II Transposed) }
  if (FActiveFormants > 0) and (FSettings.FormantMix > 0.0) then
  begin
    LFormantSum := 0.0;
    for I := 0 to 2 do
    begin
      if not FFormants[I].Active then Continue;
      LBandOut := FFormants[I].B0 * LExc + FFormants[I].Z1;
      FFormants[I].Z1 := FFormants[I].B1 * LExc - FFormants[I].A1 * LBandOut + FFormants[I].Z2;
      FFormants[I].Z2 := FFormants[I].B2 * LExc - FFormants[I].A2 * LBandOut;
      if Abs(FFormants[I].Z1) < 1e-24 then FFormants[I].Z1 := 0.0;
      if Abs(FFormants[I].Z2) < 1e-24 then FFormants[I].Z2 := 0.0;
      if I = 0 then LFormantSum := LFormantSum + LBandOut * 1.15
      else if I = 1 then LFormantSum := LFormantSum + LBandOut * 0.95
      else LFormantSum := LFormantSum + LBandOut * 0.65;
    end;
    LFormantSum := LFormantSum *
      (1.35 * Sqrt(Max(1.0, FSettings.FormantQ * 0.45)) / Sqrt(Double(FActiveFormants)));
    LOut := LExc * (1.0 - FSettings.FormantMix) + LFormantSum * FSettings.FormantMix;
  end
  else
    LOut := LExc;

  { Soft safety ceiling keeping output well within [-0.92, +0.92] }
  LOut := WindFastTanh(LOut * 1.15) * 0.88;

  FPhase := LPhase + LStep;
  if FPhase >= 1.0 then
    FPhase := FPhase - Trunc(FPhase);
  FChiffEnv := FChiffEnv * FChiffDecay;
  if FChiffEnv < 1e-20 then FChiffEnv := 0.0;
  FSettleEnv := FSettleEnv * FSettleDecay;
  if FSettleEnv < 1e-20 then FSettleEnv := 0.0;
  FBloomEnv := FBloomEnv + FBloomRate * (1.0 - FBloomEnv);
  if FFrameAge < 10000000 then Inc(FFrameAge);

  ALeft := LOut;
  ARight := LOut;
  Result := True;
end;

constructor TWindSourceFactory.Create(const ASettings: TWindSettings);
begin
  inherited Create;
  ValidateWindSettings(ASettings);
  FSettings := ASettings;
end;

function TWindSourceFactory.CreateSource(const ASampleRate: Integer;
  const ASeed: Cardinal): TAudioSource;
begin
  ValidateAudioFormat(ASampleRate, 1);
  Result := TWindSource.Create(ASampleRate, ASeed, FSettings);
end;

procedure TWindSourceFactory.ValidateRange(const AMinimumHz, AMaximumHz: Double;
  const ASampleRate: Integer);
begin
  ValidateAudioFormat(ASampleRate, 1);
  RequireFinite(AMinimumHz, 'Wind minimum Hz');
  RequireFinite(AMaximumHz, 'Wind maximum Hz');
  if (AMinimumHz <= 0) or (AMaximumHz < AMinimumHz) then
    raise EAudio.Create('Wind frequency range must be positive and ordered');
end;

function TWindSourceFactory.FrameCost(const ASampleRate: Integer): Integer;
begin
  ValidateAudioFormat(ASampleRate, 1);
  Result := 10;
end;

function TWindSourceFactory.Channels: Integer;
begin
  Result := 1;
end;

end.
