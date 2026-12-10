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
unit pythian.fx.sends;

{$mode delphi}
{$H+}

interface

uses
  pythian.effects,
  pythian.effects.studio,
  pythian.reverb;

type
  { Per-bar dynamic send target contract (WFC-free, portable native/pas2js). }
  TDynamicFxBarTarget = record
    HarmonyBloomSend: Double;   { 0..1 }
    LeadBloomSend: Double;      { 0..1 }
    BloomDuckDepth: Double;     { 0..1 }
    BloomShimmer: Double;       { 0..1 }
    HarmonyEchoSend: Double;    { 0..1 }
    LeadEchoSend: Double;       { 0..1 }
    EchoFeedback: Double;       { 0..0.75 }
    EchoDelaySeconds: Double;   { 0.06..1.50 }
    HarmonyChorusSend: Double;  { 0..1 }
    LeadChorusSend: Double;     { 0..1 }
    HarmonyPhaserSend: Double;  { 0..1 }
    LeadPhaserSend: Double;     { 0..1 }
    StereoWidth: Double;        { 0.5..1.6 }
    SnareHallSend: Double;      { 0..1 }
    HatAirSend: Double;         { 0..1 }
    SnareGateAmount: Double;    { 0..1 }
    WetMasterGain: Double;      { 0..1.25 }
    SidechainPumpDepth: Double; { 0..1 universal kick-driven harmony pump depth }
  end;

  { Per-stem isolated parallel dynamic FX send rack.
    - Part 0 (Bass) and Part 3 (Kick): bit-exact dry passthrough (0 bleed).
    - Part 1 (Harmony): isolated 100%-wet Bloom + TapeEcho + Chorus + Phaser.
    - Part 2 (Lead): isolated 100%-wet Bloom + TapeEcho + Chorus + Phaser.
    - Part 4 (Snare): isolated 100%-wet GatedReverb.
    - Part 5 (Hat): isolated compact 100%-wet FDN air hall (0 bleed into Snare).
    ProcessStemPair allocates zero memory and returns Dry + SmoothWet cleanly so
    Sum(Part 0..5) matches the pre-master mix bit-for-bit. }
  TDynamicFxSendRack = class
  strict private
    FSampleRate: Integer;
    FSmoothCoeff: Double;
    FTarget: TDynamicFxBarTarget;

    { Isolated Part 1 (Harmony) send processors }
    FHarmonyBloom: TBloomReverbEffect;
    FHarmonyEcho: TTapeEchoEffect;
    FHarmonyChorus: TAudioEffect;
    FHarmonyPhaser: TPhaserEffect;

    { Isolated Part 2 (Lead) send processors }
    FLeadBloom: TBloomReverbEffect;
    FLeadEcho: TTapeEchoEffect;
    FLeadChorus: TAudioEffect;
    FLeadPhaser: TPhaserEffect;

    { Isolated Part 4 (Snare) and Part 5 (Hat) send processors }
    FSnareHall: TGatedReverbEffect;
    FHatAir: TFdnReverbEffect;

    { Per-stem 1-pole smoothers (~45 ms) so each part slews at true real time }
    FCurHarmonyBloom: Double;
    FCurHarmonyEcho: Double;
    FCurHarmonyChorus: Double;
    FCurHarmonyPhaser: Double;
    FCurHarmonyWidth: Double;
    FCurHarmonyMaster: Double;

    FCurLeadBloom: Double;
    FCurLeadEcho: Double;
    FCurLeadChorus: Double;
    FCurLeadPhaser: Double;
    FCurLeadWidth: Double;
    FCurLeadMaster: Double;

    FCurSnareHall: Double;
    FCurSnareMaster: Double;

    FCurHatAir: Double;
    FCurHatMaster: Double;

    { Universal kick-driven rhythmic sidechain envelope follower (Part 3 -> Part 1) }
    FKickEnv: Double;
    FKickAtkCoeff: Double;
    FKickRelCoeff: Double;
    FCurSidechainPump: Double;

    { Lazy activation guards skip untouched sends until enabled, then stay active }
    FHarmonyBloomActive: Boolean;
    FHarmonyEchoActive: Boolean;
    FHarmonyChorusActive: Boolean;
    FHarmonyPhaserActive: Boolean;
    FLeadBloomActive: Boolean;
    FLeadEchoActive: Boolean;
    FLeadChorusActive: Boolean;
    FLeadPhaserActive: Boolean;
    FSnareHallActive: Boolean;
    FHatAirActive: Boolean;
  public
    constructor Create(const ASampleRate: Integer);
    destructor Destroy; override;
    procedure Reset;
    procedure SetBarTarget(const ATarget: TDynamicFxBarTarget);
    procedure ProcessStemPair(const APartIndex: Integer;
      const AInL, AInR: Double; out AOutL, AOutR: Double);
    property SampleRate: Integer read FSampleRate;
    property Target: TDynamicFxBarTarget read FTarget;
  end;

function DefaultDynamicFxBarTarget: TDynamicFxBarTarget;

implementation

uses
  Math,
  pythian.audio,
  pythian.dynamics,
  pythian.effects.catalog,
  pythian.effects.rack;

function ClampRange(const AValue, AMin, AMax: Double): Double; inline;
begin
  if AValue < AMin then
    Result := AMin
  else if AValue > AMax then
    Result := AMax
  else
    Result := AValue;
end;

function CreateWetChorus(const ASampleRate: Integer;
  const ARateHz, ADepthMs: Double): TAudioEffect;
var
  LSettings: TCatalogEffectSettings;
  LDef: TEffectDefinition;
  I: Integer;
begin
  LSettings := DefaultCatalogEffect(ceChorus);
  LDef := EffectDefinition(ceChorus);
  for I := 0 to High(LDef.Parameters) do
  begin
    if LDef.Parameters[I].Key = 'rate_hz' then
      LSettings.Values[I] := ARateHz
    else if LDef.Parameters[I].Key = 'depth_ms' then
      LSettings.Values[I] := ADepthMs
    else if LDef.Parameters[I].Key = 'mix' then
      LSettings.Values[I] := 1.0;
  end;
  Result := CreateCatalogEffect(ASampleRate, LSettings);
end;

function DefaultDynamicFxBarTarget: TDynamicFxBarTarget;
begin
  Result := Default(TDynamicFxBarTarget);
  Result.HarmonyBloomSend := 0.0;
  Result.LeadBloomSend := 0.0;
  Result.BloomDuckDepth := 0.45;
  Result.BloomShimmer := 0.15;
  Result.HarmonyEchoSend := 0.0;
  Result.LeadEchoSend := 0.0;
  Result.EchoFeedback := 0.38;
  Result.EchoDelaySeconds := 0.375;
  Result.HarmonyChorusSend := 0.0;
  Result.LeadChorusSend := 0.0;
  Result.HarmonyPhaserSend := 0.0;
  Result.LeadPhaserSend := 0.0;
  Result.StereoWidth := 1.0;
  Result.SnareHallSend := 0.0;
  Result.HatAirSend := 0.0;
  Result.SnareGateAmount := 0.75;
  Result.WetMasterGain := 1.0;
  Result.SidechainPumpDepth := 0.0;
end;

{ TDynamicFxSendRack }

constructor TDynamicFxSendRack.Create(const ASampleRate: Integer);
var
  LHatSettings: TFdnReverbSettings;
  LEchoToneHz: Double;
  LLowCutHz: Double;
  LPhaserHarmHz: Double;
  LPhaserLeadHz: Double;
begin
  inherited Create;
  ValidateAudioFormat(ASampleRate, 2);
  FSampleRate := ASampleRate;
  if 0.045 * ASampleRate > 1e-6 then
    FSmoothCoeff := Exp(-1.0 / (0.045 * ASampleRate))
  else
    FSmoothCoeff := 0.0;
  FKickAtkCoeff := Exp(-1.0 / Max(1.0, 0.004 * ASampleRate));
  FKickRelCoeff := Exp(-1.0 / Max(1.0, 0.165 * ASampleRate));

  LEchoToneHz := ClampRange(4200.0, 600.0, ASampleRate * 0.42);
  LLowCutHz := ClampRange(190.0, 40.0, ASampleRate * 0.25);
  LPhaserHarmHz := ClampRange(900.0, 150.0, ASampleRate * 0.35);
  LPhaserLeadHz := ClampRange(1150.0, 150.0, ASampleRate * 0.35);

  LHatSettings := DefaultFdnReverbSettings(ASampleRate);
  LHatSettings.DecaySeconds := 0.65;
  LHatSettings.Damping := 0.20;
  LHatSettings.Diffusion := 0.75;
  LHatSettings.LowCutHz := Min(750.0, ASampleRate * 0.35);
  LHatSettings.ModDepthMs := 0.20;
  LHatSettings.DryGain := 0.0;
  LHatSettings.WetGain := 1.0;
  LHatSettings.Width := 0.90;

  try
    { Part 1: Harmony isolated 100%-wet sends }
    FHarmonyBloom := TBloomReverbEffect.Create(ASampleRate,
      3.2, 28.0, 0.36, LLowCutHz, 0.45, 220.0, 0.15, 1.0, 1.0);
    FHarmonyEcho := TTapeEchoEffect.Create(ASampleRate,
      375.0, 0.38, 0.85, LEchoToneHz, LLowCutHz, 0.22, 0.22, 1.0);
    FHarmonyChorus := CreateWetChorus(ASampleRate, 0.48, 3.4);
    FHarmonyPhaser := TPhaserEffect.Create(ASampleRate,
      6.0, 0.42, 0.65, LPhaserHarmHz, 0.35, 1.0);

    { Part 2: Lead isolated 100%-wet sends }
    FLeadBloom := TBloomReverbEffect.Create(ASampleRate,
      2.6, 22.0, 0.30, LLowCutHz, 0.45, 190.0, 0.15, 1.0, 1.0);
    FLeadEcho := TTapeEchoEffect.Create(ASampleRate,
      375.0, 0.38, 0.90, LEchoToneHz, LLowCutHz, 0.20, 0.20, 1.0);
    FLeadChorus := CreateWetChorus(ASampleRate, 0.62, 2.8);
    FLeadPhaser := TPhaserEffect.Create(ASampleRate,
      6.0, 0.55, 0.60, LPhaserLeadHz, 0.30, 1.0);

    { Part 4 (Snare) & Part 5 (Hat) isolated 100%-wet sends }
    FSnareHall := TGatedReverbEffect.Create(ASampleRate,
      1.6, 0.30, 155.0, 110.0, 0.75, 1.0);
    FHatAir := TFdnReverbEffect.Create(ASampleRate, LHatSettings);
  except
    FHatAir.Free;
    FSnareHall.Free;
    FLeadPhaser.Free;
    FLeadChorus.Free;
    FLeadEcho.Free;
    FLeadBloom.Free;
    FHarmonyPhaser.Free;
    FHarmonyChorus.Free;
    FHarmonyEcho.Free;
    FHarmonyBloom.Free;
    raise;
  end;
  Reset;
end;

destructor TDynamicFxSendRack.Destroy;
begin
  FHatAir.Free;
  FSnareHall.Free;
  FLeadPhaser.Free;
  FLeadChorus.Free;
  FLeadEcho.Free;
  FLeadBloom.Free;
  FHarmonyPhaser.Free;
  FHarmonyChorus.Free;
  FHarmonyEcho.Free;
  FHarmonyBloom.Free;
  inherited Destroy;
end;

procedure TDynamicFxSendRack.Reset;
begin
  FTarget := DefaultDynamicFxBarTarget;

  FHarmonyBloom.Reset;
  FHarmonyEcho.Reset;
  FHarmonyChorus.Reset;
  FHarmonyPhaser.Reset;
  FLeadBloom.Reset;
  FLeadEcho.Reset;
  FLeadChorus.Reset;
  FLeadPhaser.Reset;
  FSnareHall.Reset;
  FHatAir.Reset;

  FCurHarmonyBloom := FTarget.HarmonyBloomSend;
  FCurHarmonyEcho := FTarget.HarmonyEchoSend;
  FCurHarmonyChorus := FTarget.HarmonyChorusSend;
  FCurHarmonyPhaser := FTarget.HarmonyPhaserSend;
  FCurHarmonyWidth := FTarget.StereoWidth;
  FCurHarmonyMaster := FTarget.WetMasterGain;

  FCurLeadBloom := FTarget.LeadBloomSend;
  FCurLeadEcho := FTarget.LeadEchoSend;
  FCurLeadChorus := FTarget.LeadChorusSend;
  FCurLeadPhaser := FTarget.LeadPhaserSend;
  FCurLeadWidth := FTarget.StereoWidth;
  FCurLeadMaster := FTarget.WetMasterGain;

  FCurSnareHall := FTarget.SnareHallSend;
  FCurSnareMaster := FTarget.WetMasterGain;

  FCurHatAir := FTarget.HatAirSend;
  FCurHatMaster := FTarget.WetMasterGain;
  FKickEnv := 0.0;
  FCurSidechainPump := FTarget.SidechainPumpDepth;

  FHarmonyBloomActive := False;
  FHarmonyEchoActive := False;
  FHarmonyChorusActive := False;
  FHarmonyPhaserActive := False;
  FLeadBloomActive := False;
  FLeadEchoActive := False;
  FLeadChorusActive := False;
  FLeadPhaserActive := False;
  FSnareHallActive := False;
  FHatAirActive := False;
end;

procedure TDynamicFxSendRack.SetBarTarget(const ATarget: TDynamicFxBarTarget);
var
  LSafe: TDynamicFxBarTarget;
  LDelayMs: Double;
  LDuckDepth: Double;
begin
  RequireFinite(ATarget.HarmonyBloomSend, 'HarmonyBloomSend');
  RequireFinite(ATarget.LeadBloomSend, 'LeadBloomSend');
  RequireFinite(ATarget.BloomDuckDepth, 'BloomDuckDepth');
  RequireFinite(ATarget.BloomShimmer, 'BloomShimmer');
  RequireFinite(ATarget.HarmonyEchoSend, 'HarmonyEchoSend');
  RequireFinite(ATarget.LeadEchoSend, 'LeadEchoSend');
  RequireFinite(ATarget.EchoFeedback, 'EchoFeedback');
  RequireFinite(ATarget.EchoDelaySeconds, 'EchoDelaySeconds');
  RequireFinite(ATarget.HarmonyChorusSend, 'HarmonyChorusSend');
  RequireFinite(ATarget.LeadChorusSend, 'LeadChorusSend');
  RequireFinite(ATarget.HarmonyPhaserSend, 'HarmonyPhaserSend');
  RequireFinite(ATarget.LeadPhaserSend, 'LeadPhaserSend');
  RequireFinite(ATarget.StereoWidth, 'StereoWidth');
  RequireFinite(ATarget.SnareHallSend, 'SnareHallSend');
  RequireFinite(ATarget.HatAirSend, 'HatAirSend');
  RequireFinite(ATarget.SnareGateAmount, 'SnareGateAmount');
  RequireFinite(ATarget.WetMasterGain, 'WetMasterGain');

  LSafe.HarmonyBloomSend := ClampRange(ATarget.HarmonyBloomSend, 0.0, 1.0);
  LSafe.LeadBloomSend := ClampRange(ATarget.LeadBloomSend, 0.0, 1.0);
  LSafe.BloomDuckDepth := ClampRange(ATarget.BloomDuckDepth, 0.0, 1.0);
  LSafe.BloomShimmer := ClampRange(ATarget.BloomShimmer, 0.0, 1.0);
  LSafe.HarmonyEchoSend := ClampRange(ATarget.HarmonyEchoSend, 0.0, 1.0);
  LSafe.LeadEchoSend := ClampRange(ATarget.LeadEchoSend, 0.0, 1.0);
  LSafe.EchoFeedback := ClampRange(ATarget.EchoFeedback, 0.0, 0.75);
  LSafe.EchoDelaySeconds := ClampRange(ATarget.EchoDelaySeconds, 0.06, 1.50);
  LSafe.HarmonyChorusSend := ClampRange(ATarget.HarmonyChorusSend, 0.0, 1.0);
  LSafe.LeadChorusSend := ClampRange(ATarget.LeadChorusSend, 0.0, 1.0);
  LSafe.HarmonyPhaserSend := ClampRange(ATarget.HarmonyPhaserSend, 0.0, 1.0);
  LSafe.LeadPhaserSend := ClampRange(ATarget.LeadPhaserSend, 0.0, 1.0);
  LSafe.StereoWidth := ClampRange(ATarget.StereoWidth, 0.5, 1.6);
  LSafe.SnareHallSend := ClampRange(ATarget.SnareHallSend, 0.0, 1.0);
  LSafe.HatAirSend := ClampRange(ATarget.HatAirSend, 0.0, 1.0);
  LSafe.SnareGateAmount := ClampRange(ATarget.SnareGateAmount, 0.0, 1.0);
  LSafe.WetMasterGain := ClampRange(ATarget.WetMasterGain, 0.0, 1.25);
  if IsNan(ATarget.SidechainPumpDepth) or IsInfinite(ATarget.SidechainPumpDepth) then
    LSafe.SidechainPumpDepth := 0.0
  else
    LSafe.SidechainPumpDepth := ClampRange(ATarget.SidechainPumpDepth, 0.0, 1.0);

  FTarget := LSafe;

  LDuckDepth := ClampRange(LSafe.BloomDuckDepth, 0.0, 0.85);
  FHarmonyBloom.SetDuckDepth(LDuckDepth);
  FHarmonyBloom.SetShimmer(LSafe.BloomShimmer);
  FLeadBloom.SetDuckDepth(LDuckDepth);
  FLeadBloom.SetShimmer(LSafe.BloomShimmer);

  LDelayMs := LSafe.EchoDelaySeconds * 1000.0;
  FHarmonyEcho.SetDelayMsAndFeedback(LDelayMs, LSafe.EchoFeedback);
  FLeadEcho.SetDelayMsAndFeedback(LDelayMs, LSafe.EchoFeedback);

  FSnareHall.SetGateAmount(LSafe.SnareGateAmount);

  if LSafe.HarmonyBloomSend > 0.0 then FHarmonyBloomActive := True;
  if LSafe.HarmonyEchoSend > 0.0 then FHarmonyEchoActive := True;
  if LSafe.HarmonyChorusSend > 0.0 then FHarmonyChorusActive := True;
  if LSafe.HarmonyPhaserSend > 0.0 then FHarmonyPhaserActive := True;
  if LSafe.LeadBloomSend > 0.0 then FLeadBloomActive := True;
  if LSafe.LeadEchoSend > 0.0 then FLeadEchoActive := True;
  if LSafe.LeadChorusSend > 0.0 then FLeadChorusActive := True;
  if LSafe.LeadPhaserSend > 0.0 then FLeadPhaserActive := True;
  if LSafe.SnareHallSend > 0.0 then FSnareHallActive := True;
  if LSafe.HatAirSend > 0.0 then FHatAirActive := True;
end;

procedure TDynamicFxSendRack.ProcessStemPair(const APartIndex: Integer;
  const AInL, AInR: Double; out AOutL, AOutR: Double);
var
  LInL, LInR: Double;
  LWetL, LWetR: Double;
  LSumWetL, LSumWetR: Double;
  LMid, LSide, LKickPeak, LPumpGain: Double;
begin
  RequireFinite(AInL, 'Dynamic FX stem input');
  RequireFinite(AInR, 'Dynamic FX stem input');
  if (Abs(AInL) > MaximumDynamicsMagnitude) or (Abs(AInR) > MaximumDynamicsMagnitude) then
    raise EAudio.Create('Dynamic FX stem input exceeds magnitude bound');

  LInL := AInL;
  LInR := AInR;

  { Part 0 (Bass) and Part 3 (Kick): exact bit-for-bit dry isolation;
    Part 3 also feeds the zero-alloc kick envelope follower for optional sidechain breathing. }
  if (APartIndex = 0) or (APartIndex = 3) or (APartIndex < 0) or (APartIndex > 5) then
  begin
    if APartIndex = 3 then
    begin
      LKickPeak := Max(Abs(LInL), Abs(LInR));
      if LKickPeak > FKickEnv then
        FKickEnv := LKickPeak + FKickAtkCoeff * (FKickEnv - LKickPeak)
      else
        FKickEnv := LKickPeak + FKickRelCoeff * (FKickEnv - LKickPeak);
    end;
    AOutL := LInL;
    AOutR := LInR;
    Exit;
  end;

  case APartIndex of
    1: { Harmony: Bloom + TapeEcho + Chorus + Phaser }
      begin
        FCurHarmonyBloom := FTarget.HarmonyBloomSend +
          FSmoothCoeff * (FCurHarmonyBloom - FTarget.HarmonyBloomSend);
        FCurHarmonyEcho := FTarget.HarmonyEchoSend +
          FSmoothCoeff * (FCurHarmonyEcho - FTarget.HarmonyEchoSend);
        FCurHarmonyChorus := FTarget.HarmonyChorusSend +
          FSmoothCoeff * (FCurHarmonyChorus - FTarget.HarmonyChorusSend);
        FCurHarmonyPhaser := FTarget.HarmonyPhaserSend +
          FSmoothCoeff * (FCurHarmonyPhaser - FTarget.HarmonyPhaserSend);
        FCurHarmonyWidth := FTarget.StereoWidth +
          FSmoothCoeff * (FCurHarmonyWidth - FTarget.StereoWidth);
        FCurHarmonyMaster := FTarget.WetMasterGain +
          FSmoothCoeff * (FCurHarmonyMaster - FTarget.WetMasterGain);
        FCurSidechainPump := FTarget.SidechainPumpDepth +
          FSmoothCoeff * (FCurSidechainPump - FTarget.SidechainPumpDepth);

        LSumWetL := 0.0;
        LSumWetR := 0.0;
        if FHarmonyBloomActive then
        begin
          FHarmonyBloom.Process(LInL, LInR, LWetL, LWetR);
          LSumWetL := LSumWetL + LWetL * FCurHarmonyBloom;
          LSumWetR := LSumWetR + LWetR * FCurHarmonyBloom;
        end;
        if FHarmonyEchoActive then
        begin
          FHarmonyEcho.Process(LInL, LInR, LWetL, LWetR);
          LSumWetL := LSumWetL + LWetL * FCurHarmonyEcho;
          LSumWetR := LSumWetR + LWetR * FCurHarmonyEcho;
        end;
        if FHarmonyChorusActive then
        begin
          FHarmonyChorus.Process(LInL, LInR, LWetL, LWetR);
          LSumWetL := LSumWetL + LWetL * FCurHarmonyChorus;
          LSumWetR := LSumWetR + LWetR * FCurHarmonyChorus;
        end;
        if FHarmonyPhaserActive then
        begin
          FHarmonyPhaser.Process(LInL, LInR, LWetL, LWetR);
          LSumWetL := LSumWetL + LWetL * FCurHarmonyPhaser;
          LSumWetR := LSumWetR + LWetR * FCurHarmonyPhaser;
        end;

        if (LSumWetL <> 0.0) or (LSumWetR <> 0.0) then
        begin
          LMid := 0.5 * (LSumWetL + LSumWetR);
          LSide := 0.5 * (LSumWetL - LSumWetR);
          LSumWetL := (LMid + FCurHarmonyWidth * LSide) * FCurHarmonyMaster;
          LSumWetR := (LMid - FCurHarmonyWidth * LSide) * FCurHarmonyMaster;
        end;
        if FCurSidechainPump > 0.01 then
          LPumpGain := 1.0 - Min(0.45, FCurSidechainPump * Min(1.0, FKickEnv * 3.4) * 0.45)
        else
          LPumpGain := 1.0;
        AOutL := (LInL + LSumWetL) * LPumpGain;
        AOutR := (LInR + LSumWetR) * LPumpGain;
      end;

    2: { Lead: Bloom + TapeEcho + Chorus + Phaser }
      begin
        FCurLeadBloom := FTarget.LeadBloomSend +
          FSmoothCoeff * (FCurLeadBloom - FTarget.LeadBloomSend);
        FCurLeadEcho := FTarget.LeadEchoSend +
          FSmoothCoeff * (FCurLeadEcho - FTarget.LeadEchoSend);
        FCurLeadChorus := FTarget.LeadChorusSend +
          FSmoothCoeff * (FCurLeadChorus - FTarget.LeadChorusSend);
        FCurLeadPhaser := FTarget.LeadPhaserSend +
          FSmoothCoeff * (FCurLeadPhaser - FTarget.LeadPhaserSend);
        FCurLeadWidth := FTarget.StereoWidth +
          FSmoothCoeff * (FCurLeadWidth - FTarget.StereoWidth);
        FCurLeadMaster := FTarget.WetMasterGain +
          FSmoothCoeff * (FCurLeadMaster - FTarget.WetMasterGain);

        LSumWetL := 0.0;
        LSumWetR := 0.0;
        if FLeadBloomActive then
        begin
          FLeadBloom.Process(LInL, LInR, LWetL, LWetR);
          LSumWetL := LSumWetL + LWetL * FCurLeadBloom;
          LSumWetR := LSumWetR + LWetR * FCurLeadBloom;
        end;
        if FLeadEchoActive then
        begin
          FLeadEcho.Process(LInL, LInR, LWetL, LWetR);
          LSumWetL := LSumWetL + LWetL * FCurLeadEcho;
          LSumWetR := LSumWetR + LWetR * FCurLeadEcho;
        end;
        if FLeadChorusActive then
        begin
          FLeadChorus.Process(LInL, LInR, LWetL, LWetR);
          LSumWetL := LSumWetL + LWetL * FCurLeadChorus;
          LSumWetR := LSumWetR + LWetR * FCurLeadChorus;
        end;
        if FLeadPhaserActive then
        begin
          FLeadPhaser.Process(LInL, LInR, LWetL, LWetR);
          LSumWetL := LSumWetL + LWetL * FCurLeadPhaser;
          LSumWetR := LSumWetR + LWetR * FCurLeadPhaser;
        end;

        if (LSumWetL <> 0.0) or (LSumWetR <> 0.0) then
        begin
          LMid := 0.5 * (LSumWetL + LSumWetR);
          LSide := 0.5 * (LSumWetL - LSumWetR);
          LSumWetL := (LMid + FCurLeadWidth * LSide) * FCurLeadMaster;
          LSumWetR := (LMid - FCurLeadWidth * LSide) * FCurLeadMaster;
        end;
        if FCurSidechainPump > 0.01 then
          LPumpGain := 1.0 - Min(0.45, FCurSidechainPump * Min(1.0, FKickEnv * 3.4) * 0.45)
        else
          LPumpGain := 1.0;
        AOutL := (LInL + LSumWetL) * LPumpGain;
        AOutR := (LInR + LSumWetR) * LPumpGain;
      end;

    4: { Snare: Gated studio plate/hall }
      begin
        FCurSnareHall := FTarget.SnareHallSend +
          FSmoothCoeff * (FCurSnareHall - FTarget.SnareHallSend);
        FCurSnareMaster := FTarget.WetMasterGain +
          FSmoothCoeff * (FCurSnareMaster - FTarget.WetMasterGain);
        if FSnareHallActive then
        begin
          FSnareHall.Process(LInL, LInR, LWetL, LWetR);
          AOutL := LInL + LWetL * FCurSnareHall * FCurSnareMaster;
          AOutR := LInR + LWetR * FCurSnareHall * FCurSnareMaster;
        end
        else
        begin
          AOutL := LInL;
          AOutR := LInR;
        end;
      end;

    5: { Hat: Isolated compact bright air tail }
      begin
        FCurHatAir := FTarget.HatAirSend +
          FSmoothCoeff * (FCurHatAir - FTarget.HatAirSend);
        FCurHatMaster := FTarget.WetMasterGain +
          FSmoothCoeff * (FCurHatMaster - FTarget.WetMasterGain);
        if FHatAirActive then
        begin
          FHatAir.Process(LInL, LInR, LWetL, LWetR);
          AOutL := LInL + LWetL * FCurHatAir * FCurHatMaster;
          AOutR := LInR + LWetR * FCurHatAir * FCurHatMaster;
        end
        else
        begin
          AOutL := LInL;
          AOutR := LInR;
        end;
      end;
  else
    begin
      AOutL := LInL;
      AOutR := LInR;
    end;
  end;
end;

end.
