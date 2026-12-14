(*
Copyright (c) 2026 mr-highball
SPDX-License-Identifier: LicenseRef-Pythian-NC-1.0
Pythian - noncommercial research and use with attribution.
Commercial use requires written permission. See LICENSE and NOTICE.md.
*)
unit pythian.tone.rig;

{$mode delphi}
{$H+}

interface

uses
  pythian.audio,
  pythian.effects,
  pythian.effects.catalog,
  pythian.effects.rack,
  pythian.phys.types;

type
  TToneRigFamily = (
    trfElectricGuitar,
    trfBass,
    trfSynthElectronic,
    trfAcousticStrings
  );

  TToneModKind = (
    tmkNone,
    tmkChorus,
    tmkPhaser,
    tmkFlanger,
    tmkTremolo,
    tmkAutoFilter
  );

  { Portable per-role hardware pedalboard / amp / studio rack tone rig.
    All continuous knob parameters are normalized 0.0..1.0 (0.5 = neutral for EQ).
    Zero JSON, DOM, or WFC dependencies so native and pas2js share one exact model. }
  TRoleToneRig = record
    Enabled: Boolean;
    PresetId: String;
    PresetLabel: String;

    { Pedal 1: Overdrive / Fuzz front-end }
    DriveEnabled: Boolean;
    DriveAmount: Double;      { 0..1 tube / overdrive gain }
    PickDynamics: Double;     { 0..1 attack and decay of the physical fuzz guitar }
    PickSeparation: Double;   { 0..1 touch before a repeated physical pick }
    DoubleTrack: Double;      { 0..1 relative level of a second physical guitar }
    FuzzAmount: Double;       { 0..1 fuzz diode/transistor saturation }
    DriveTone: Double;        { 0..1 post-drive tone filter }

    { Pedal 2: Amp Tone Stack / Filter + Hardware Pickup & Cab selector }
    ToneEnabled: Boolean;
    AttackDynamics: Double;   { 0..1 played lead velocities around MIDI 80 }
    PitchMotion: Double;      { 0..1 measured pitch movement on fretted leads }
    ToneMotion: Double;       { 0..1 measured harmonic movement on amplified leads }
    Bass: Double;             { 0..1 (0.5 = flat) }
    Mid: Double;              { 0..1 (0.5 = flat) }
    Treble: Double;           { 0..1 (0.5 = flat) }
    Presence: Double;         { 0..1 (0.5 = neutral; doubles as synth filter openness) }
    CabinetIndex: Integer;    { -1 = stock/auto, 0..4 = explicit TCabinetKind offset }
    PickupIndex: Integer;     { -1 = stock/auto, 0..6 = explicit TPickupKind offset }

    { Pedal 3: Modulation stompbox }
    ModEnabled: Boolean;
    ModKind: TToneModKind;
    ModRate: Double;          { 0..1 LFO rate }
    ModDepth: Double;         { 0..1 sweep / modulation depth }
    ModMix: Double;           { 0..1 wet blend }

    { Pedal 4: Analog Tape Echo / Delay }
    DelayEnabled: Boolean;
    DelayTime: Double;        { 0..1 (60..720 ms) }
    DelayFeedback: Double;    { 0..1 (0.05..0.78) }
    DelayMix: Double;         { 0..1 wet blend }

    { Pedal 5: Bloom / Shimmer Hall Reverb }
    ReverbEnabled: Boolean;
    ReverbDecay: Double;      { 0..1 (0.4..7.5 s) }
    ReverbShimmer: Double;    { 0..1 harmonic octave shimmer }
    ReverbMix: Double;        { 0..1 wet blend }

    { Pedal 6: Dynamics / Analog Tape Warmth / Stereo Width }
    WarmthEnabled: Boolean;
    CompPunch: Double;        { 0..1 studio compressor squash & punch }
    TapeWarmth: Double;       { 0..1 analog tape hysteresis & wow }
    StereoWidth: Double;      { 0..1 (0.5 = normal 1.0x, 1.0 = wide 1.75x) }
  end;

  TRoleToneRigs = array[0..2] of TRoleToneRig;

  TToneRigPreset = record
    Id: String;
    Caption: String;
    Tagline: String;
    Family: TToneRigFamily;
    Rig: TRoleToneRig;
  end;
  TToneRigPresets = array of TToneRigPreset;

function DefaultRoleToneRig: TRoleToneRig;
procedure InitRoleToneRigs(out ARigs: TRoleToneRigs);
procedure NormalizeRoleToneRig(var ARig: TRoleToneRig);
function IsRoleToneRigActive(const ARig: TRoleToneRig): Boolean;

function ToneModKindToKey(const AKind: TToneModKind): String;
function TryParseToneModKind(const AKey: String; out AKind: TToneModKind): Boolean;

function CanDoubleTrackGuitar(const AInstrumentId: String): Boolean;
function ClassifyInstrumentToneFamily(const AInstrumentId: String): TToneRigFamily;
function ToneRigFamilyLabel(const AFamily: TToneRigFamily): String;
function ToneRigButtonLabel(const AFamily: TToneRigFamily): String;
function ToneRigPresetsForFamily(const AFamily: TToneRigFamily): TToneRigPresets;
function FindToneRigPreset(const AFamily: TToneRigFamily; const APresetId: String;
  out APreset: TToneRigPreset): Boolean;

{ Maps hardware pedalboard amp/fuzz/pickup/cab knobs directly into the physical
  string rig's WDF tube amp, magnetic pickup, and speaker cabinet profile. }
procedure ApplyToneRigToPhysicalProfile(var AProfile: TPhysicalRigProfile;
  const ARig: TRoleToneRig);

{ Builds the ordered Pythian studio effect chain for a role's pedalboard.
  When AIsPhysicalStem = True, Drive/Amp/Cab/EQ are already applied inside the
  WDF tube amp (unless amp is disabled on an acoustic rig), so only post-amp
  stompboxes (and optional subtle EQ trim) are appended. When False (synths or
  legacy synth stems), the full 6-stage pedalboard runs through the effect rack. }
function BuildToneRigPostEffects(const ARig: TRoleToneRig;
  const AIsPhysicalStem: Boolean; const ASampleRate: Integer): TCatalogEffectRecipes;

{ Appends the role's pedalboard effects onto an existing stem effect recipe array
  while respecting MaximumEffects. }
procedure AppendToneRigEffects(var AEffects: TCatalogEffectRecipes;
  const ARig: TRoleToneRig; const AIsPhysicalStem: Boolean;
  const ASampleRate: Integer);

{ Applies the role's post-amp pedalboard chain directly onto interleaved stereo
  float32 samples (used by both parallel physical stems and live tone preview). }
procedure ApplyToneRigPostChainToStereoSamples(var ASamples: array of Single;
  const AFrameCount, ASampleRate: Integer; const ARig: TRoleToneRig;
  const AIsPhysicalStem: Boolean);

{ Estimates safe extra tail seconds needed when delay/reverb stompboxes are on. }
function ToneRigExtraTailSeconds(const ARig: TRoleToneRig): Double;

implementation

uses
  SysUtils, Math, pythian.effects.studio;

function Clamp01(const V: Double): Double; inline;
begin
  if V < 0.0 then Result := 0.0
  else if V > 1.0 then Result := 1.0
  else Result := V;
end;

function SetParam(var AEffect: TCatalogEffectSettings; const AKey: String;
  const AValue: Double; const ASampleRate: Integer): Boolean;
var
  LDef: TEffectDefinition;
  I: Integer;
  LMax: Double;
begin
  Result := False;
  LDef := EffectDefinition(AEffect.Kind);
  for I := 0 to High(LDef.Parameters) do
    if LDef.Parameters[I].Key = AKey then
    begin
      LMax := EffectParameterMaximum(LDef.Parameters[I], ASampleRate);
      if AValue < LDef.Parameters[I].Minimum then
        AEffect.Values[I] := LDef.Parameters[I].Minimum
      else if AValue > LMax then
        AEffect.Values[I] := LMax
      else
        AEffect.Values[I] := AValue;
      Result := True;
      Exit;
    end;
end;

function DefaultRoleToneRig: TRoleToneRig;
begin
  Result := Default(TRoleToneRig);
  Result.Enabled := False;
  Result.PresetId := 'stock';
  Result.PresetLabel := 'Stock';
  Result.DriveEnabled := False;
  Result.DriveAmount := 0.35;
  Result.FuzzAmount := 0.0;
  Result.DriveTone := 0.58;
  Result.ToneEnabled := False;
  Result.AttackDynamics := 1.0;
  Result.ToneMotion := 1.0;
  Result.PitchMotion := 1.0;
  Result.PickDynamics := 1.0;
  Result.Bass := 0.50;
  Result.Mid := 0.50;
  Result.Treble := 0.50;
  Result.Presence := 0.50;
  Result.CabinetIndex := -1;
  Result.PickupIndex := -1;
  Result.ModEnabled := False;
  Result.ModKind := tmkChorus;
  Result.ModRate := 0.35;
  Result.ModDepth := 0.45;
  Result.ModMix := 0.42;
  Result.DelayEnabled := False;
  Result.DelayTime := 0.44;
  Result.DelayFeedback := 0.38;
  Result.DelayMix := 0.28;
  Result.ReverbEnabled := False;
  Result.ReverbDecay := 0.42;
  Result.ReverbShimmer := 0.08;
  Result.ReverbMix := 0.30;
  Result.WarmthEnabled := False;
  Result.CompPunch := 0.35;
  Result.TapeWarmth := 0.28;
  Result.StereoWidth := 0.55;
end;

procedure InitRoleToneRigs(out ARigs: TRoleToneRigs);
var
  I: Integer;
begin
  for I := 0 to 2 do
    ARigs[I] := DefaultRoleToneRig;
end;

procedure NormalizeRoleToneRig(var ARig: TRoleToneRig);
begin
  ARig.PresetId := LowerCase(Trim(ARig.PresetId));
  ARig.PresetLabel := Trim(ARig.PresetLabel);
  if Length(ARig.PresetId) > 48 then ARig.PresetId := Copy(ARig.PresetId, 1, 48);
  if Length(ARig.PresetLabel) > 48 then ARig.PresetLabel := Copy(ARig.PresetLabel, 1, 48);
  ARig.DriveAmount := Clamp01(ARig.DriveAmount);
  ARig.FuzzAmount := Clamp01(ARig.FuzzAmount);
  ARig.DriveTone := Clamp01(ARig.DriveTone);
  ARig.Bass := Clamp01(ARig.Bass);
  ARig.Mid := Clamp01(ARig.Mid);
  ARig.Treble := Clamp01(ARig.Treble);
  ARig.Presence := Clamp01(ARig.Presence);
  if (ARig.CabinetIndex < -1) or (ARig.CabinetIndex > 4) then ARig.CabinetIndex := -1;
  if (ARig.PickupIndex < -1) or (ARig.PickupIndex > 6) then ARig.PickupIndex := -1;
  if not (ARig.ModKind in [Low(TToneModKind)..High(TToneModKind)]) then ARig.ModKind := tmkChorus;
  ARig.ModRate := Clamp01(ARig.ModRate);
  ARig.ModDepth := Clamp01(ARig.ModDepth);
  ARig.ModMix := Clamp01(ARig.ModMix);
  ARig.AttackDynamics := Clamp01(ARig.AttackDynamics);
  ARig.ToneMotion := Clamp01(ARig.ToneMotion);
  ARig.PitchMotion := Clamp01(ARig.PitchMotion);
  ARig.PickDynamics := Clamp01(ARig.PickDynamics);
  ARig.PickSeparation := Clamp01(ARig.PickSeparation);
  ARig.DoubleTrack := Clamp01(ARig.DoubleTrack);
  ARig.DelayTime := Clamp01(ARig.DelayTime);
  ARig.DelayFeedback := Clamp01(ARig.DelayFeedback);
  ARig.DelayMix := Clamp01(ARig.DelayMix);
  ARig.ReverbDecay := Clamp01(ARig.ReverbDecay);
  ARig.ReverbShimmer := Clamp01(ARig.ReverbShimmer);
  ARig.ReverbMix := Clamp01(ARig.ReverbMix);
  ARig.CompPunch := Clamp01(ARig.CompPunch);
  ARig.TapeWarmth := Clamp01(ARig.TapeWarmth);
  ARig.StereoWidth := Clamp01(ARig.StereoWidth);
  ARig.Enabled := IsRoleToneRigActive(ARig);
end;

function IsRoleToneRigActive(const ARig: TRoleToneRig): Boolean;
begin
  Result := ARig.Enabled and
    (ARig.DriveEnabled or ARig.ToneEnabled or ARig.ModEnabled or
     ARig.DelayEnabled or ARig.ReverbEnabled or ARig.WarmthEnabled or
     (ARig.AttackDynamics < 1.0) or
     (ARig.ToneMotion < 1.0) or (ARig.PitchMotion < 1.0) or (ARig.PickDynamics < 1.0) or
     (ARig.PickSeparation > 0.0) or (ARig.DoubleTrack > 0.0) or
     (ARig.CabinetIndex >= 0) or (ARig.PickupIndex >= 0));
end;

function ToneModKindToKey(const AKind: TToneModKind): String;
begin
  case AKind of
    tmkNone:       Result := 'none';
    tmkChorus:     Result := 'chorus';
    tmkPhaser:     Result := 'phaser';
    tmkFlanger:    Result := 'flanger';
    tmkTremolo:    Result := 'tremolo';
    tmkAutoFilter: Result := 'auto_filter';
  else
    Result := 'chorus';
  end;
end;

function TryParseToneModKind(const AKey: String; out AKind: TToneModKind): Boolean;
var
  K: String;
begin
  K := LowerCase(Trim(AKey));
  Result := True;
  if (K = '') or (K = 'none') then AKind := tmkNone
  else if K = 'chorus' then AKind := tmkChorus
  else if K = 'phaser' then AKind := tmkPhaser
  else if K = 'flanger' then AKind := tmkFlanger
  else if K = 'tremolo' then AKind := tmkTremolo
  else if (K = 'auto_filter') or (K = 'autowah') or (K = 'auto-filter') then AKind := tmkAutoFilter
  else
  begin
    AKind := tmkChorus;
    Result := False;
  end;
end;

function CanDoubleTrackGuitar(const AInstrumentId: String): Boolean;
var
  LKind: TPhysicalInstrumentKind;
begin
  Result := TryMapRecipeIdToPhysicalKind(AInstrumentId, LKind) and IsPhysicalElectricGuitar(LKind);
end;

function ClassifyInstrumentToneFamily(const AInstrumentId: String): TToneRigFamily;
var
  LId: String;
begin
  LId := LowerCase(Trim(AInstrumentId));
  if (LId = 'fuzz-guitar') or (LId = 'crunch-guitar') or (LId = 'clean-guitar') or
     (LId = 'jazz-guitar') or (LId = 'hollowbody-guitar') or (LId = 'electric-guitar') then
    Result := trfElectricGuitar
  else if (Pos('bass', LId) > 0) or (LId = 'guitarron') or (LId = 'contrabass') then
    Result := trfBass
  else if (Pos('acoustic', LId) > 0) or (Pos('nylon', LId) > 0) or (Pos('classical', LId) > 0) or
          (Pos('violin', LId) > 0) or (Pos('viola', LId) > 0) or (Pos('cello', LId) > 0) or
          (Pos('fiddle', LId) > 0) or (Pos('strings', LId) > 0) or (Pos('pizzicato', LId) > 0) or
          (Pos('harp', LId) > 0) or (Pos('sitar', LId) > 0) or (Pos('banjo', LId) > 0) or
          (Pos('mandolin', LId) > 0) or (Pos('koto', LId) > 0) or (Pos('oud', LId) > 0) or
          (Pos('piano', LId) > 0) or (Pos('harpsichord', LId) > 0) or (Pos('shamisen', LId) > 0) or
          (Pos('biwa', LId) > 0) or (Pos('kora', LId) > 0) or (Pos('dulcimer', LId) > 0) or
          (Pos('charango', LId) > 0) or (Pos('cuatro', LId) > 0) or (Pos('berimbau', LId) > 0) or
          (Pos('flute', LId) > 0) or (Pos('sax', LId) > 0) or (Pos('trumpet', LId) > 0) or
          (Pos('clarinet', LId) > 0) or (Pos('oboe', LId) > 0) or (Pos('marimba', LId) > 0) or
          (Pos('vibraphone', LId) > 0) then
    Result := trfAcousticStrings
  else
    Result := trfSynthElectronic;
end;

function ToneRigFamilyLabel(const AFamily: TToneRigFamily): String;
begin
  case AFamily of
    trfElectricGuitar:  Result := 'Electric Guitar Pedalboard & Amp';
    trfBass:            Result := 'Bass Rig & Pedalboard';
    trfSynthElectronic: Result := 'Synth & Electronic FX Rack';
    trfAcousticStrings: Result := 'Acoustic & Ensemble Tone Rack';
  else
    Result := 'Pedalboard & Tone Rig';
  end;
end;

function ToneRigButtonLabel(const AFamily: TToneRigFamily): String;
begin
  case AFamily of
    trfElectricGuitar:  Result := 'Pedals & Amp';
    trfBass:            Result := 'Bass Rig & Pedals';
    trfSynthElectronic: Result := 'FX & Tone Rack';
    trfAcousticStrings: Result := 'Tone & Space';
  else
    Result := 'Pedalboard';
  end;
end;

function ToneRigPresetsForFamily(const AFamily: TToneRigFamily): TToneRigPresets;
var
  LCount: Integer;
  procedure AddPreset(const AId, ACaption, ATagline: String; const ARig: TRoleToneRig);
  var
    R: TRoleToneRig;
  begin
    R := ARig;
    R.PresetId := AId;
    R.PresetLabel := ACaption;
    NormalizeRoleToneRig(R);
    SetLength(Result, LCount + 1);
    Result[LCount].Id := AId;
    Result[LCount].Caption := ACaption;
    Result[LCount].Tagline := ATagline;
    Result[LCount].Family := AFamily;
    Result[LCount].Rig := R;
    Inc(LCount);
  end;
var
  R: TRoleToneRig;
begin
  Result := nil;
  LCount := 0;

  { Preset 0 is always Stock / Unmodified }
  R := DefaultRoleToneRig;
  AddPreset('stock', 'Stock', 'Unmodified instrument patch', R);

  case AFamily of
    trfElectricGuitar:
    begin
      R := DefaultRoleToneRig;
      R.Enabled := True;
      R.DriveEnabled := True; R.DriveAmount := 0.82; R.FuzzAmount := 0.88; R.DriveTone := 0.44;
      R.ToneEnabled := True; R.Bass := 0.72; R.Mid := 0.56; R.Treble := 0.48; R.Presence := 0.45;
      R.CabinetIndex := 0; R.PickupIndex := 1; { 4x12 Greenback + Humbucker PAF }
      R.ReverbEnabled := True; R.ReverbDecay := 0.36; R.ReverbShimmer := 0.0; R.ReverbMix := 0.18;
      R.WarmthEnabled := True; R.CompPunch := 0.42; R.TapeWarmth := 0.45; R.StereoWidth := 0.62;
      AddPreset('desert_fuzz', 'Desert Fuzz Wall', 'Heavy Big-Muff fuzz into dark 4x12 Greenback stack', R);

      R := DefaultRoleToneRig;
      R.Enabled := True;
      R.DriveEnabled := True; R.DriveAmount := 0.68; R.FuzzAmount := 0.18; R.DriveTone := 0.64;
      R.ToneEnabled := True; R.Bass := 0.56; R.Mid := 0.70; R.Treble := 0.66; R.Presence := 0.65;
      R.CabinetIndex := 1; R.PickupIndex := 1; { 4x12 V30 + Humbucker }
      R.DelayEnabled := True; R.DelayTime := 0.36; R.DelayFeedback := 0.24; R.DelayMix := 0.16;
      R.WarmthEnabled := True; R.CompPunch := 0.38; R.TapeWarmth := 0.22; R.StereoWidth := 0.58;
      AddPreset('british_crunch', 'British Crunch', 'Punchy EL34 overdrive, tight mids & 4x12 V30 bite', R);

      R := DefaultRoleToneRig;
      R.Enabled := True;
      R.DriveEnabled := False;
      R.ToneEnabled := True; R.Bass := 0.48; R.Mid := 0.46; R.Treble := 0.74; R.Presence := 0.68;
      R.CabinetIndex := 2; R.PickupIndex := 0; { Open 1x12 Jensen + Single-Coil }
      R.ModEnabled := True; R.ModKind := tmkChorus; R.ModRate := 0.32; R.ModDepth := 0.58; R.ModMix := 0.52;
      R.ReverbEnabled := True; R.ReverbDecay := 0.44; R.ReverbShimmer := 0.05; R.ReverbMix := 0.28;
      R.WarmthEnabled := True; R.CompPunch := 0.45; R.TapeWarmth := 0.14; R.StereoWidth := 0.72;
      AddPreset('glass_chorus', 'Glassy Clean Chorus', 'Sparkling single-coil chime, lush stereo chorus & spring air', R);

      R := DefaultRoleToneRig;
      R.Enabled := True;
      R.DriveEnabled := True; R.DriveAmount := 0.55; R.FuzzAmount := 0.42; R.DriveTone := 0.54;
      R.ToneEnabled := True; R.Bass := 0.52; R.Mid := 0.50; R.Treble := 0.62; R.Presence := 0.58;
      R.CabinetIndex := 2; R.PickupIndex := 2; { P90 into Open 1x12 }
      R.DelayEnabled := True; R.DelayTime := 0.56; R.DelayFeedback := 0.54; R.DelayMix := 0.36;
      R.ReverbEnabled := True; R.ReverbDecay := 0.76; R.ReverbShimmer := 0.34; R.ReverbMix := 0.48;
      R.WarmthEnabled := True; R.CompPunch := 0.25; R.TapeWarmth := 0.36; R.StereoWidth := 0.85;
      AddPreset('shoegaze_shimmer', 'Shoegaze Shimmer', 'Velvet fuzz wash into ping-pong tape echo & octave bloom', R);

      R := DefaultRoleToneRig;
      R.Enabled := True;
      R.DriveEnabled := True; R.DriveAmount := 0.34; R.FuzzAmount := 0.06; R.DriveTone := 0.70;
      R.ToneEnabled := True; R.Bass := 0.44; R.Mid := 0.54; R.Treble := 0.78; R.Presence := 0.72;
      R.CabinetIndex := 2; R.PickupIndex := 0; { Single-Coil + Jensen 1x12 }
      R.ModEnabled := True; R.ModKind := tmkTremolo; R.ModRate := 0.48; R.ModDepth := 0.64; R.ModMix := 0.85;
      R.ReverbEnabled := True; R.ReverbDecay := 0.58; R.ReverbShimmer := 0.0; R.ReverbMix := 0.42;
      AddPreset('surf_tremolo', 'Surf Spring & Trem', 'Edge-of-breakup twang, pulsing stereo tremolo & drenched reverb', R);

      R := DefaultRoleToneRig;
      R.Enabled := True;
      R.DriveEnabled := True; R.DriveAmount := 0.62; R.FuzzAmount := 0.55; R.DriveTone := 0.56;
      R.ToneEnabled := True; R.Bass := 0.58; R.Mid := 0.62; R.Treble := 0.58; R.Presence := 0.55;
      R.CabinetIndex := 0; R.PickupIndex := 2;
      R.ModEnabled := True; R.ModKind := tmkPhaser; R.ModRate := 0.28; R.ModDepth := 0.76; R.ModMix := 0.62;
      R.DelayEnabled := True; R.DelayTime := 0.48; R.DelayFeedback := 0.45; R.DelayMix := 0.30;
      AddPreset('psych_phaser', 'Psychedelic Phaser', 'Swirling 6-stage phaser, vintage fuzz & hypnotic tape echo', R);

      R := DefaultRoleToneRig;
      R.Enabled := True;
      R.DriveEnabled := True; R.DriveAmount := 0.16; R.FuzzAmount := 0.0; R.DriveTone := 0.34;
      R.ToneEnabled := True; R.Bass := 0.62; R.Mid := 0.60; R.Treble := 0.32; R.Presence := 0.28;
      R.CabinetIndex := 4; R.PickupIndex := 1; { Jazz 1x12 Clean + warm Humbucker }
      R.ReverbEnabled := True; R.ReverbDecay := 0.32; R.ReverbShimmer := 0.0; R.ReverbMix := 0.22;
      R.WarmthEnabled := True; R.CompPunch := 0.30; R.TapeWarmth := 0.38; R.StereoWidth := 0.48;
      AddPreset('warm_jazz', 'Warm Jazz Archtop', 'Rolled-off neck humbucker, silky jazz combo & velvet room', R);
    end;

    trfBass:
    begin
      R := DefaultRoleToneRig;
      R.Enabled := True;
      R.DriveEnabled := True; R.DriveAmount := 0.54; R.FuzzAmount := 0.14; R.DriveTone := 0.52;
      R.ToneEnabled := True; R.Bass := 0.68; R.Mid := 0.62; R.Treble := 0.56; R.Presence := 0.52;
      R.CabinetIndex := 3; R.PickupIndex := 3; { Bass 8x10 Ampeg + Split P-Bass }
      R.WarmthEnabled := True; R.CompPunch := 0.58; R.TapeWarmth := 0.32; R.StereoWidth := 0.35;
      AddPreset('ampeg_growl', '8x10 Tube Growl', 'Warm SVT tube grit, authoritative low-mids & tight compression', R);

      R := DefaultRoleToneRig;
      R.Enabled := True;
      R.DriveEnabled := True; R.DriveAmount := 0.78; R.FuzzAmount := 0.78; R.DriveTone := 0.42;
      R.ToneEnabled := True; R.Bass := 0.80; R.Mid := 0.52; R.Treble := 0.46; R.Presence := 0.42;
      R.CabinetIndex := 3; R.PickupIndex := 3;
      R.WarmthEnabled := True; R.CompPunch := 0.50; R.TapeWarmth := 0.42; R.StereoWidth := 0.30;
      AddPreset('doom_fuzz_bass', 'Fuzz Doom Sub', 'Massive wooly bass fuzz with chest-shaking sub weight', R);

      R := DefaultRoleToneRig;
      R.Enabled := True;
      R.DriveEnabled := True; R.DriveAmount := 0.22; R.FuzzAmount := 0.0; R.DriveTone := 0.68;
      R.ToneEnabled := True; R.Bass := 0.64; R.Mid := 0.44; R.Treble := 0.72; R.Presence := 0.68;
      R.CabinetIndex := 3; R.PickupIndex := 4; { Dual J-Bass }
      R.ModEnabled := True; R.ModKind := tmkAutoFilter; R.ModRate := 0.22; R.ModDepth := 0.65; R.ModMix := 0.58;
      R.WarmthEnabled := True; R.CompPunch := 0.72; R.TapeWarmth := 0.16; R.StereoWidth := 0.40;
      AddPreset('funk_env_bass', 'Funk Envelope Punch', 'Snappy J-bass compression with resonant auto-wah envelope bite', R);

      R := DefaultRoleToneRig;
      R.Enabled := True;
      R.DriveEnabled := True; R.DriveAmount := 0.34; R.FuzzAmount := 0.06; R.DriveTone := 0.62;
      R.ToneEnabled := True; R.Bass := 0.56; R.Mid := 0.64; R.Treble := 0.68; R.Presence := 0.62;
      R.CabinetIndex := 3; R.PickupIndex := 4;
      R.ModEnabled := True; R.ModKind := tmkChorus; R.ModRate := 0.38; R.ModDepth := 0.56; R.ModMix := 0.48;
      R.WarmthEnabled := True; R.CompPunch := 0.44; R.TapeWarmth := 0.24; R.StereoWidth := 0.68;
      AddPreset('postpunk_chorus_bass', 'Post-Punk Chorus', 'Picked mid-forward bass wrapped in glossy 80s chorus', R);

      R := DefaultRoleToneRig;
      R.Enabled := True;
      R.DriveEnabled := False;
      R.ToneEnabled := True; R.Bass := 0.72; R.Mid := 0.58; R.Treble := 0.28; R.Presence := 0.25;
      R.CabinetIndex := 3; R.PickupIndex := 3;
      R.WarmthEnabled := True; R.CompPunch := 0.62; R.TapeWarmth := 0.58; R.StereoWidth := 0.25;
      AddPreset('vintage_motown', 'Vintage Tape Sub', 'Deep flatwound warmth, smooth tube leveling & analog tape', R);
    end;

    trfSynthElectronic:
    begin
      R := DefaultRoleToneRig;
      R.Enabled := True;
      R.ToneEnabled := True; R.Bass := 0.58; R.Mid := 0.48; R.Treble := 0.46; R.Presence := 0.58;
      R.ModEnabled := True; R.ModKind := tmkChorus; R.ModRate := 0.26; R.ModDepth := 0.62; R.ModMix := 0.54;
      R.DelayEnabled := True; R.DelayTime := 0.52; R.DelayFeedback := 0.42; R.DelayMix := 0.28;
      R.ReverbEnabled := True; R.ReverbDecay := 0.54; R.ReverbShimmer := 0.16; R.ReverbMix := 0.34;
      R.WarmthEnabled := True; R.CompPunch := 0.24; R.TapeWarmth := 0.68; R.StereoWidth := 0.78;
      AddPreset('analog_tape_dream', 'Analog Tape Dream', 'Lush Juno-style chorus, warm cassette flutter & dreamy echo', R);

      R := DefaultRoleToneRig;
      R.Enabled := True;
      R.ToneEnabled := True; R.Bass := 0.52; R.Mid := 0.52; R.Treble := 0.64; R.Presence := 0.72;
      R.ModEnabled := True; R.ModKind := tmkChorus; R.ModRate := 0.34; R.ModDepth := 0.68; R.ModMix := 0.62;
      R.ReverbEnabled := True; R.ReverbDecay := 0.62; R.ReverbShimmer := 0.22; R.ReverbMix := 0.40;
      R.WarmthEnabled := True; R.CompPunch := 0.20; R.TapeWarmth := 0.30; R.StereoWidth := 0.88;
      AddPreset('lush_chorus_wash', 'Lush Chorus Wash', 'Ultra-wide stereo modulation with silky ducking bloom', R);

      R := DefaultRoleToneRig;
      R.Enabled := True;
      R.DriveEnabled := True; R.DriveAmount := 0.48; R.FuzzAmount := 0.22; R.DriveTone := 0.66;
      R.ToneEnabled := True; R.Bass := 0.60; R.Mid := 0.56; R.Treble := 0.64; R.Presence := 0.62;
      R.ModEnabled := True; R.ModKind := tmkAutoFilter; R.ModRate := 0.42; R.ModDepth := 0.82; R.ModMix := 0.84;
      R.DelayEnabled := True; R.DelayTime := 0.34; R.DelayFeedback := 0.46; R.DelayMix := 0.28;
      AddPreset('acid_autofilter', 'Acid Auto-Filter', 'Resonant squelchy envelope filter sweep with warm overdrive', R);

      R := DefaultRoleToneRig;
      R.Enabled := True;
      R.ToneEnabled := True; R.Bass := 0.46; R.Mid := 0.50; R.Treble := 0.70; R.Presence := 0.78;
      R.DelayEnabled := True; R.DelayTime := 0.60; R.DelayFeedback := 0.52; R.DelayMix := 0.34;
      R.ReverbEnabled := True; R.ReverbDecay := 0.84; R.ReverbShimmer := 0.56; R.ReverbMix := 0.56;
      R.WarmthEnabled := True; R.CompPunch := 0.18; R.TapeWarmth := 0.24; R.StereoWidth := 0.92;
      AddPreset('shimmer_cathedral', 'Shimmer Cathedral', 'Crystalline octave shimmer hall & ping-pong stereo echoes', R);

      R := DefaultRoleToneRig;
      R.Enabled := True;
      R.DriveEnabled := True; R.DriveAmount := 0.74; R.FuzzAmount := 0.52; R.DriveTone := 0.58;
      R.ToneEnabled := True; R.Bass := 0.62; R.Mid := 0.68; R.Treble := 0.58; R.Presence := 0.65;
      R.WarmthEnabled := True; R.CompPunch := 0.62; R.TapeWarmth := 0.42; R.StereoWidth := 0.64;
      AddPreset('synth_overdrive', 'Overdriven Synth Grit', 'Saturated analog tube bite & aggressive punchy compression', R);

      R := DefaultRoleToneRig;
      R.Enabled := True;
      R.ToneEnabled := True; R.Bass := 0.50; R.Mid := 0.58; R.Treble := 0.64; R.Presence := 0.68;
      R.ModEnabled := True; R.ModKind := tmkPhaser; R.ModRate := 0.24; R.ModDepth := 0.78; R.ModMix := 0.65;
      R.DelayEnabled := True; R.DelayTime := 0.46; R.DelayFeedback := 0.48; R.DelayMix := 0.32;
      R.ReverbEnabled := True; R.ReverbDecay := 0.50; R.ReverbShimmer := 0.12; R.ReverbMix := 0.26;
      AddPreset('cosmic_phaser', 'Cosmic Phaser', 'Deep swirling 6-stage phaser notches with stereo tape echoes', R);

      R := DefaultRoleToneRig;
      R.Enabled := True;
      R.DriveEnabled := True; R.DriveAmount := 0.28; R.FuzzAmount := 0.10; R.DriveTone := 0.36;
      R.ToneEnabled := True; R.Bass := 0.56; R.Mid := 0.60; R.Treble := 0.30; R.Presence := 0.32;
      R.ReverbEnabled := True; R.ReverbDecay := 0.42; R.ReverbShimmer := 0.0; R.ReverbMix := 0.28;
      R.WarmthEnabled := True; R.CompPunch := 0.40; R.TapeWarmth := 0.88; R.StereoWidth := 0.66;
      AddPreset('lofi_cassette', 'Lo-Fi Cassette', 'Heavy tape wow/flutter, mellow rolled highs & cozy dust', R);
    end;

    trfAcousticStrings:
    begin
      R := DefaultRoleToneRig;
      R.Enabled := True;
      R.ToneEnabled := True; R.Bass := 0.52; R.Mid := 0.54; R.Treble := 0.58; R.Presence := 0.58;
      R.ReverbEnabled := True; R.ReverbDecay := 0.32; R.ReverbShimmer := 0.0; R.ReverbMix := 0.24;
      R.WarmthEnabled := True; R.CompPunch := 0.28; R.TapeWarmth := 0.22; R.StereoWidth := 0.60;
      AddPreset('intimate_room', 'Intimate Studio Room', 'Natural wood body presence & warm close studio ambience', R);

      R := DefaultRoleToneRig;
      R.Enabled := True;
      R.ToneEnabled := True; R.Bass := 0.48; R.Mid := 0.52; R.Treble := 0.64; R.Presence := 0.64;
      R.ReverbEnabled := True; R.ReverbDecay := 0.74; R.ReverbShimmer := 0.28; R.ReverbMix := 0.44;
      R.WarmthEnabled := True; R.CompPunch := 0.20; R.TapeWarmth := 0.20; R.StereoWidth := 0.82;
      AddPreset('cinematic_hall', 'Cinematic Shimmer Hall', 'Expansive concert hall decay with delicate octave bloom', R);

      R := DefaultRoleToneRig;
      R.Enabled := True;
      R.ToneEnabled := True; R.Bass := 0.58; R.Mid := 0.56; R.Treble := 0.40; R.Presence := 0.42;
      R.ReverbEnabled := True; R.ReverbDecay := 0.44; R.ReverbShimmer := 0.0; R.ReverbMix := 0.28;
      R.WarmthEnabled := True; R.CompPunch := 0.36; R.TapeWarmth := 0.64; R.StereoWidth := 0.58;
      AddPreset('warm_tape_chamber', 'Warm Tape Chamber', 'Vintage ribbon-mic warmth, analog tape saturation & chamber air', R);

      R := DefaultRoleToneRig;
      R.Enabled := True;
      R.ToneEnabled := True; R.Bass := 0.44; R.Mid := 0.56; R.Treble := 0.74; R.Presence := 0.74;
      R.WarmthEnabled := True; R.CompPunch := 0.46; R.TapeWarmth := 0.12; R.StereoWidth := 0.66;
      AddPreset('crisp_presence', 'Crisp Mic Presence', 'Sparkling attack definition, tight lows & articulate detail', R);

      R := DefaultRoleToneRig;
      R.Enabled := True;
      R.ModEnabled := True; R.ModKind := tmkChorus; R.ModRate := 0.24; R.ModDepth := 0.40; R.ModMix := 0.34;
      R.DelayEnabled := True; R.DelayTime := 0.50; R.DelayFeedback := 0.42; R.DelayMix := 0.28;
      R.ReverbEnabled := True; R.ReverbDecay := 0.60; R.ReverbShimmer := 0.18; R.ReverbMix := 0.36;
      AddPreset('ethereal_echo', 'Ethereal Echo', 'Dreamy stereo tape repeats & shimmering acoustic space', R);
    end;
  end;
end;

function FindToneRigPreset(const AFamily: TToneRigFamily; const APresetId: String;
  out APreset: TToneRigPreset): Boolean;
var
  LAll: TToneRigPresets;
  I: Integer;
  LKey: String;
begin
  Result := False;
  APreset := Default(TToneRigPreset);
  LKey := LowerCase(Trim(APresetId));
  LAll := ToneRigPresetsForFamily(AFamily);
  for I := 0 to High(LAll) do
    if LAll[I].Id = LKey then
    begin
      APreset := LAll[I];
      Result := True;
      Exit;
    end;
end;

procedure ApplyToneRigToPhysicalProfile(var AProfile: TPhysicalRigProfile;
  const ARig: TRoleToneRig);
var
  LRig: TRoleToneRig;
  LCabMap: TCabinetKind;
  LPickupMap: TPickupKind;
begin
  LRig := ARig;
  NormalizeRoleToneRig(LRig);
  if not IsRoleToneRigActive(LRig) then Exit;

  if IsPhysicalPickSeparationKind(AProfile.Kind) and
     (AProfile.ExciterFamily = pefPlucked) and AProfile.Fretboard.Fretted then
    AProfile.PickSeparation := LRig.PickSeparation;

  { 1. Pickup selector & tone control (only for pickup-equipped electric strings) }
  if AProfile.Pickup.Enabled then
  begin
    if (LRig.PickupIndex >= 0) and (LRig.PickupIndex <= 6) then
    begin
      case LRig.PickupIndex of
        0: LPickupMap := pkSingleCoil;
        1: LPickupMap := pkHumbuckerPAF;
        2: LPickupMap := pkP90;
        3: LPickupMap := pkSplitPBass;
        4: LPickupMap := pkJazzBassDual;
        5: LPickupMap := pkClavinetDual;
      else LPickupMap := pkPiezoBridge;
      end;
      AProfile.Pickup.Kind := LPickupMap;
    end;
    if LRig.ToneEnabled then
      AProfile.Pickup.ToneRollOff01 := Clamp01(0.65 - LRig.Treble * 0.65);
  end;

  { 2. Drive / Fuzz stompbox -> WDF Tube Amp + Fuzz front-end }
  if AProfile.Amp.Enabled then
  begin
    if AProfile.Kind = pikElectricGuitarFuzz then AProfile.Amp.PickDynamics := LRig.PickDynamics;
    if (LRig.DoubleTrack > 0) and IsPhysicalElectricGuitar(AProfile.Kind) then
    begin
      AProfile.SectionPlayerCount := 2;
      AProfile.DoubleTrack := LRig.DoubleTrack;
    end;
    if LRig.DriveEnabled then
    begin
      AProfile.Amp.InputGainDb := 4.0 + LRig.DriveAmount * 28.0;
      AProfile.Amp.FuzzPedalAmount := LRig.FuzzAmount;
      AProfile.Amp.PowerAmpDrive := Clamp01(0.22 + LRig.DriveAmount * 0.68);
      AProfile.Amp.SupplySagAmount := Clamp01(0.15 + LRig.DriveAmount * 0.55);
      if LRig.DriveAmount > 0.55 then
        AProfile.Amp.PreampStages := Max(AProfile.Amp.PreampStages, 3)
      else
        AProfile.Amp.PreampStages := Max(2, AProfile.Amp.PreampStages);
      if AProfile.Speaker.Enabled then
        AProfile.Speaker.CabinetCutoffHz := 2600.0 + LRig.DriveTone * 3800.0;
    end
    else if (LRig.PresetId <> '') and (LRig.PresetId <> 'stock') and LRig.ToneEnabled then
    begin
      { Explicitly bypassed Drive pedal on a clean preset cools down a fuzz/crunch rig! }
      AProfile.Amp.InputGainDb := Min(AProfile.Amp.InputGainDb, 8.0);
      AProfile.Amp.FuzzPedalAmount := 0.0;
      AProfile.Amp.PowerAmpDrive := Min(AProfile.Amp.PowerAmpDrive, 0.28);
    end;

    { 3. Amp Passive Tone Stack (Bass / Mid / Treble / Presence) }
    if LRig.ToneEnabled then
    begin
      AProfile.Amp.ToneBass := LRig.Bass;
      AProfile.Amp.ToneMid := LRig.Mid;
      AProfile.Amp.ToneTreble := LRig.Treble;
      AProfile.Amp.PresenceAmount := LRig.Presence;
    end;
  end;

  { 4. Speaker Cabinet selector }
  if AProfile.Speaker.Enabled and (LRig.CabinetIndex >= 0) and (LRig.CabinetIndex <= 4) then
  begin
    case LRig.CabinetIndex of
      0: LCabMap := ckClosed4x12Greenback;
      1: LCabMap := ckClosed4x12V30;
      2: LCabMap := ckOpen1x12Jensen;
      3: LCabMap := ckBass8x10Ampeg;
    else LCabMap := ckJazz1x12Clean;
    end;
    AProfile.Speaker.Kind := LCabMap;
  end;
end;

function BuildToneRigPostEffects(const ARig: TRoleToneRig;
  const AIsPhysicalStem: Boolean; const ASampleRate: Integer): TCatalogEffectRecipes;
var
  LRig: TRoleToneRig;
  LCount: Integer;

  procedure PushEffect(const ASettings: TCatalogEffectSettings);
  begin
    if LCount >= MaximumEffects then Exit;
    SetLength(Result, LCount + 1);
    Result[LCount].Settings := ASettings;
    Result[LCount].Bypass := False;
    Inc(LCount);
  end;

var
  LEfx: TCatalogEffectSettings;
  LValDb: Double;
begin
  Result := nil;
  LCount := 0;
  LRig := ARig;
  NormalizeRoleToneRig(LRig);
  if not IsRoleToneRigActive(LRig) then Exit;

  { 1. Drive / Fuzz Pedal (runs in FX rack on synth/non-physical stems; on physical electric
       strings it already drove the real WDF tube amp + fuzz circuit!) }
  if (not AIsPhysicalStem) and LRig.DriveEnabled then
  begin
    if LRig.FuzzAmount >= 0.32 then
    begin
      LEfx := DefaultCatalogEffect(ceAmpCab);
      SetParam(LEfx, 'drive_db', 6.0 + LRig.DriveAmount * 26.0, ASampleRate);
      SetParam(LEfx, 'fuzz', LRig.FuzzAmount, ASampleRate);
      SetParam(LEfx, 'cab_hz', 2000.0 + LRig.DriveTone * 4800.0, ASampleRate);
      SetParam(LEfx, 'presence', 0.25 + LRig.Presence * 0.65, ASampleRate);
      PushEffect(LEfx);
    end
    else
    begin
      LEfx := DefaultCatalogEffect(ceDrive);
      SetParam(LEfx, 'drive_db', 3.0 + LRig.DriveAmount * 22.0, ASampleRate);
      SetParam(LEfx, 'tone_hz', 1200.0 + LRig.DriveTone * 11000.0, ASampleRate);
      SetParam(LEfx, 'mix', 0.35 + LRig.DriveAmount * 0.60, ASampleRate);
      PushEffect(LEfx);
    end;
  end;

  { 2. Tone Stack / Filter Shaping (full 3-band EQ + presence/filter on synths & acoustic;
       gentle polish shelf on physical stems when user pushes EQ far from neutral) }
  if LRig.ToneEnabled then
  begin
    LValDb := (LRig.Bass - 0.50) * IfThen(AIsPhysicalStem, 5.0, 12.0);
    if Abs(LValDb) >= 0.35 then
    begin
      LEfx := DefaultCatalogEffect(ceLowShelf);
      SetParam(LEfx, 'frequency_hz', 125.0, ASampleRate);
      SetParam(LEfx, 'gain_db', LValDb, ASampleRate);
      PushEffect(LEfx);
    end;

    LValDb := (LRig.Mid - 0.50) * IfThen(AIsPhysicalStem, 4.0, 10.0);
    if Abs(LValDb) >= 0.35 then
    begin
      LEfx := DefaultCatalogEffect(cePeak);
      SetParam(LEfx, 'frequency_hz', 820.0, ASampleRate);
      SetParam(LEfx, 'q', 1.05, ASampleRate);
      SetParam(LEfx, 'gain_db', LValDb, ASampleRate);
      PushEffect(LEfx);
    end;

    LValDb := (LRig.Treble - 0.50) * IfThen(AIsPhysicalStem, 5.0, 12.0);
    if Abs(LValDb) >= 0.35 then
    begin
      LEfx := DefaultCatalogEffect(ceHighShelf);
      SetParam(LEfx, 'frequency_hz', 3200.0, ASampleRate);
      SetParam(LEfx, 'gain_db', LValDb, ASampleRate);
      PushEffect(LEfx);
    end;

    if (not AIsPhysicalStem) and (LRig.Presence < 0.42) then
    begin
      LEfx := DefaultCatalogEffect(ceLowPass);
      SetParam(LEfx, 'frequency_hz', 900.0 + LRig.Presence * 14000.0, ASampleRate);
      SetParam(LEfx, 'q', 0.75, ASampleRate);
      PushEffect(LEfx);
    end;
  end;

  { 3. Modulation Stompbox (Chorus / Phaser / Flanger / Tremolo / Auto-Filter) }
  if LRig.ModEnabled and (LRig.ModKind <> tmkNone) and (LRig.ModMix > 0.01) then
  begin
    case LRig.ModKind of
      tmkChorus:
      begin
        LEfx := DefaultCatalogEffect(ceChorus);
        SetParam(LEfx, 'rate_hz', 0.12 + LRig.ModRate * 2.8, ASampleRate);
        SetParam(LEfx, 'depth_ms', 0.8 + LRig.ModDepth * 5.2, ASampleRate);
        SetParam(LEfx, 'mix', Min(0.48, LRig.ModMix * 0.82), ASampleRate);
        PushEffect(LEfx);
      end;
      tmkPhaser:
      begin
        LEfx := DefaultCatalogEffect(cePhaser);
        SetParam(LEfx, 'stages', 6.0, ASampleRate);
        SetParam(LEfx, 'rate_hz', 0.08 + LRig.ModRate * 2.4, ASampleRate);
        SetParam(LEfx, 'depth', 0.25 + LRig.ModDepth * 0.72, ASampleRate);
        SetParam(LEfx, 'center_hz', 550.0 + LRig.ModDepth * 900.0, ASampleRate);
        SetParam(LEfx, 'feedback', 0.15 + LRig.ModDepth * 0.52, ASampleRate);
        SetParam(LEfx, 'mix', Min(0.52, LRig.ModMix * 0.86), ASampleRate);
        PushEffect(LEfx);
      end;
      tmkFlanger:
      begin
        LEfx := DefaultCatalogEffect(ceFlanger);
        SetParam(LEfx, 'rate_hz', 0.08 + LRig.ModRate * 2.0, ASampleRate);
        SetParam(LEfx, 'depth_ms', 0.5 + LRig.ModDepth * 4.0, ASampleRate);
        SetParam(LEfx, 'feedback', 0.15 + LRig.ModDepth * 0.50, ASampleRate);
        SetParam(LEfx, 'stereo_phase', 55.0, ASampleRate);
        SetParam(LEfx, 'mix', Min(0.48, LRig.ModMix * 0.82), ASampleRate);
        PushEffect(LEfx);
      end;
      tmkTremolo:
      begin
        LEfx := DefaultCatalogEffect(ceTremolo);
        SetParam(LEfx, 'rate_hz', 1.2 + LRig.ModRate * 8.5, ASampleRate);
        SetParam(LEfx, 'depth', Clamp01(LRig.ModDepth * LRig.ModMix), ASampleRate);
        SetParam(LEfx, 'stereo_phase', 110.0, ASampleRate);
        SetParam(LEfx, 'shape', 0.22, ASampleRate);
        PushEffect(LEfx);
      end;
      tmkAutoFilter:
      begin
        LEfx := DefaultCatalogEffect(ceAutoFilter);
        SetParam(LEfx, 'cutoff_hz', 320.0 + (1.0 - LRig.ModDepth) * 1400.0, ASampleRate);
        SetParam(LEfx, 'resonance', 1.2 + LRig.ModDepth * 2.8, ASampleRate);
        SetParam(LEfx, 'env_depth', 0.25 + LRig.ModDepth * 0.65, ASampleRate);
        SetParam(LEfx, 'lfo_hz', 0.15 + LRig.ModRate * 3.5, ASampleRate);
        SetParam(LEfx, 'lfo_depth', 0.15 + LRig.ModDepth * 0.45, ASampleRate);
        SetParam(LEfx, 'mix', LRig.ModMix, ASampleRate);
        PushEffect(LEfx);
      end;
    end;
  end;

  { 4. Tape Echo / Delay Stompbox }
  if LRig.DelayEnabled and (LRig.DelayMix > 0.01) then
  begin
    LEfx := DefaultCatalogEffect(ceTapeEcho);
    SetParam(LEfx, 'delay_ms', 75.0 + LRig.DelayTime * 625.0, ASampleRate);
    SetParam(LEfx, 'feedback', 0.08 + LRig.DelayFeedback * 0.68, ASampleRate);
    SetParam(LEfx, 'ping_pong', 0.66, ASampleRate);
    SetParam(LEfx, 'tone_hz', 2600.0 + LRig.DriveTone * 4600.0, ASampleRate);
    SetParam(LEfx, 'low_cut_hz', 180.0, ASampleRate);
    SetParam(LEfx, 'wow_depth', 0.16 + LRig.TapeWarmth * 0.35, ASampleRate);
    SetParam(LEfx, 'drive', 0.18 + LRig.TapeWarmth * 0.28, ASampleRate);
    SetParam(LEfx, 'mix', LRig.DelayMix * 0.72, ASampleRate);
    PushEffect(LEfx);
  end;

  { 5. Bloom / Shimmer Hall Reverb Stompbox }
  if LRig.ReverbEnabled and (LRig.ReverbMix > 0.01) then
  begin
    LEfx := DefaultCatalogEffect(ceBloomReverb);
    SetParam(LEfx, 'decay_seconds', 0.55 + LRig.ReverbDecay * 6.2, ASampleRate);
    SetParam(LEfx, 'pre_delay_ms', 14.0 + LRig.ReverbDecay * 32.0, ASampleRate);
    SetParam(LEfx, 'damping', 0.48 - LRig.ReverbShimmer * 0.25, ASampleRate);
    SetParam(LEfx, 'low_cut_hz', 180.0, ASampleRate);
    SetParam(LEfx, 'duck_depth', 0.24, ASampleRate);
    SetParam(LEfx, 'duck_release_ms', 180.0, ASampleRate);
    SetParam(LEfx, 'shimmer', LRig.ReverbShimmer, ASampleRate);
    SetParam(LEfx, 'width', 0.80, ASampleRate);
    SetParam(LEfx, 'mix', LRig.ReverbMix * 0.76, ASampleRate);
    PushEffect(LEfx);
  end;

  { 6. Dynamics / Analog Tape Warmth / Stereo Width }
  if LRig.WarmthEnabled then
  begin
    if LRig.CompPunch >= 0.12 then
    begin
      LEfx := DefaultCatalogEffect(ceCompressor);
      SetParam(LEfx, 'threshold_db', -10.0 - LRig.CompPunch * 18.0, ASampleRate);
      SetParam(LEfx, 'ratio', 1.8 + LRig.CompPunch * 4.5, ASampleRate);
      SetParam(LEfx, 'attack_ms', 18.0 - LRig.CompPunch * 11.0, ASampleRate);
      SetParam(LEfx, 'release_ms', 95.0 + LRig.CompPunch * 75.0, ASampleRate);
      SetParam(LEfx, 'makeup_db', LRig.CompPunch * 3.5, ASampleRate);
      PushEffect(LEfx);
    end;
    if LRig.TapeWarmth >= 0.10 then
    begin
      LEfx := DefaultCatalogEffect(ceTapeWarmth);
      SetParam(LEfx, 'warmth', LRig.TapeWarmth * 0.85, ASampleRate);
      SetParam(LEfx, 'wow_flutter', LRig.TapeWarmth * 0.42, ASampleRate);
      SetParam(LEfx, 'hf_rolloff_hz', 15000.0 - LRig.TapeWarmth * 7500.0, ASampleRate);
      SetParam(LEfx, 'mix', 0.35 + LRig.TapeWarmth * 0.55, ASampleRate);
      PushEffect(LEfx);
    end;
    if Abs(LRig.StereoWidth - 0.50) >= 0.06 then
    begin
      LEfx := DefaultCatalogEffect(ceStereoWidth);
      { Anchor low fundamentals (<165 Hz) mono and apply a smooth mono-safe
        width curve (0.50 -> 1.00, 1.00 -> 1.45, guarded by TStereoWidthEffect). }
      SetParam(LEfx, 'mono_below_hz', 165.0, ASampleRate);
      if LRig.StereoWidth <= 0.50 then
        LValDb := 0.30 + LRig.StereoWidth * 1.40
      else
        LValDb := 1.00 + (LRig.StereoWidth - 0.50) * 0.90;
      SetParam(LEfx, 'width', LValDb, ASampleRate);
      PushEffect(LEfx);
    end;
  end;
end;

procedure AppendToneRigEffects(var AEffects: TCatalogEffectRecipes;
  const ARig: TRoleToneRig; const AIsPhysicalStem: Boolean;
  const ASampleRate: Integer);
var
  LAdded: TCatalogEffectRecipes;
  I, LBase: Integer;
  LHasDrive, LHasReverb, LHasDelay, LHasWidth: Boolean;
begin
  LAdded := BuildToneRigPostEffects(ARig, AIsPhysicalStem, ASampleRate);
  if Length(LAdded) = 0 then Exit;
  if not AIsPhysicalStem then
  begin
    LHasDrive := False;
    LHasReverb := False;
    LHasDelay := False;
    LHasWidth := False;
    for I := 0 to High(LAdded) do
      case LAdded[I].Settings.Kind of
        ceAmpCab, ceDrive: LHasDrive := True;
        ceBloomReverb, ceReverb: LHasReverb := True;
        ceTapeEcho, ceDelay: LHasDelay := True;
        ceStereoWidth: LHasWidth := True;
      end;
    { Avoid double-stacking a second amp/cab, reverb, delay, or widener on top of
      default mix-bus stages (which caused reverb-into-fuzz mud, stereo phase
      cancellation, and wasted 2x AmpCab/FDN CPU) while keeping AdaptiveTimbre/EQ. }
    for I := 0 to High(AEffects) do
    begin
      if LHasDrive and (AEffects[I].Settings.Kind = ceAmpCab) then
        AEffects[I].Bypass := True
      else if LHasReverb and (AEffects[I].Settings.Kind in [ceReverb, ceBloomReverb]) then
        AEffects[I].Bypass := True
      else if LHasDelay and (AEffects[I].Settings.Kind in [ceDelay, ceTapeEcho]) then
        AEffects[I].Bypass := True
      else if LHasWidth and (AEffects[I].Settings.Kind = ceStereoWidth) then
        AEffects[I].Bypass := True;
    end;
  end;
  LBase := Length(AEffects);
  for I := 0 to High(LAdded) do
  begin
    if LBase >= MaximumEffects then Break;
    SetLength(AEffects, LBase + 1);
    AEffects[LBase] := LAdded[I];
    Inc(LBase);
  end;
end;

procedure ApplyToneRigPostChainToStereoSamples(var ASamples: array of Single;
  const AFrameCount, ASampleRate: Integer; const ARig: TRoleToneRig;
  const AIsPhysicalStem: Boolean);
var
  LRecipes: TCatalogEffectRecipes;
  LChain: TEffectChain;
  F: Integer;
  LOutL, LOutR: Double;
begin
  if (AFrameCount <= 0) or (Length(ASamples) < AFrameCount * 2) then Exit;
  LRecipes := BuildToneRigPostEffects(ARig, AIsPhysicalStem, ASampleRate);
  if Length(LRecipes) = 0 then Exit;
  LChain := CreateCatalogEffectChain(ASampleRate, LRecipes);
  try
    { Guard stereo width dynamically against negative mono correlation even on
      already-wide physical or stereo-FX-processed stems. }
    for F := 0 to LChain.EffectCount - 1 do
      if LChain.EffectAt(F) is TStereoWidthEffect then
        TStereoWidthEffect(LChain.EffectAt(F)).SetMaxSideRatio(0.72);
    for F := 0 to AFrameCount - 1 do
    begin
      LChain.Process(ToFloat64(ASamples[F * 2]), ToFloat64(ASamples[F * 2 + 1]), LOutL, LOutR);
      ASamples[F * 2]     := ToFloat32(LOutL);
      ASamples[F * 2 + 1] := ToFloat32(LOutR);
    end;
  finally
    LChain.Free;
  end;
end;

function ToneRigExtraTailSeconds(const ARig: TRoleToneRig): Double;
begin
  Result := 0.0;
  if not IsRoleToneRigActive(ARig) then Exit;
  if ARig.DelayEnabled and (ARig.DelayMix > 0.02) then
    Result := Max(Result, 0.8 + ARig.DelayFeedback * 1.4);
  if ARig.ReverbEnabled and (ARig.ReverbMix > 0.02) then
    Result := Max(Result, 1.0 + ARig.ReverbDecay * 2.5);
end;

end.
