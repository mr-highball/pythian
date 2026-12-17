(*
Copyright (c) 2026 mr-highball
SPDX-License-Identifier: LicenseRef-Pythian-NC-1.0
Pythian - noncommercial research and use with attribution.
Commercial use requires written permission. See LICENSE and NOTICE.md.
*)
unit pythian.instrument.catalog;

{$mode delphi}{$H+}

interface

uses pythian.instrument.recipe, pythian.instrument, pythian.text;

const
  { Versioned switchable electronic instrument expression overlays:
    0 = exact historical v0 recipes (preserved for deterministic replay & A/B);
    1 = Phase E expressive electronic bass, pads & lead articulation/shaping. }
  DefaultInstrumentExpressionVersion = 1;

type
  { Live orchestration and journal replay must keep the same instruments
    alive until every pending release has drained. The caller owns the
    original instrument and borrows all replacements from this bank. }
  TCatalogVoiceBank = class
  private
    FSampleRate: Integer;
    FExpressionVersion: Integer;
    FVoices: array of record
      Id: String;
      Clean: Boolean;
      Voice: TRecipeInstrument;
    end;
  public
    constructor Create(const ASampleRate: Integer;
      const AExpressionVersion: Integer = DefaultInstrumentExpressionVersion);
    destructor Destroy; override;
    function Resolve(const AId, ADefaultId: String; AOriginal: TInstrument;
      const ARole, AOriginalBus, ACleanOffset: Integer; out ABus: Integer): TInstrument;
  end;

{ Detached authored starting points, not learned instrument identifications.
  Callers may edit, append or replace recipes; no global registry owns them.
  Realization validates the requested rate and complete declared key range. }
function BuiltInInstrumentRecipesForVersion(const AVersion: Integer): TInstrumentRecipes;
function BuiltInInstrumentRecipes: TInstrumentRecipes;
function BuiltInInstrumentRecipesByCategory(const ACategory: TInstrumentCategory): TInstrumentRecipes;
function FindInstrumentRecipe(const ARecipes: TInstrumentRecipes;
  const AId: TScalarText): TInstrumentRecipe;

implementation

uses pythian.audio, pythian.oscillator, pythian.synth, pythian.svf,
  pythian.biquad, pythian.automation, pythian.additive,
  pythian.instrument.catalog.acoustic, pythian.instrument.catalog.world;

constructor TCatalogVoiceBank.Create(const ASampleRate: Integer;
  const AExpressionVersion: Integer);
begin
  inherited Create;
  FSampleRate := ASampleRate;
  FExpressionVersion := AExpressionVersion;
end;

destructor TCatalogVoiceBank.Destroy;
var
  I: Integer;
begin
  for I := 0 to High(FVoices) do FVoices[I].Voice.Free;
  inherited Destroy;
end;

function TCatalogVoiceBank.Resolve(const AId, ADefaultId: String;
  AOriginal: TInstrument; const ARole, AOriginalBus, ACleanOffset: Integer;
  out ABus: Integer): TInstrument;
var
  I: Integer;
  LRecipe: TInstrumentRecipe;
begin
  ABus := AOriginalBus;
  if (AId = ADefaultId) and (AOriginal <> nil) then Exit(AOriginal);
  I := 0;
  while (I < Length(FVoices)) and (FVoices[I].Id <> AId) do Inc(I);
  if I = Length(FVoices) then
  begin
    LRecipe := FindInstrumentRecipe(BuiltInInstrumentRecipesForVersion(FExpressionVersion), AId);
    SetLength(FVoices, I + 1);
    FVoices[I].Voice := TRecipeInstrument.Create(LRecipe, FSampleRate);
    FVoices[I].Id := AId;
    FVoices[I].Clean := LRecipe.MixClass in [imcAcousticNatural, imcElectricClean, imcAmbientPad];
  end;
  if FVoices[I].Clean and (ACleanOffset >= 0) then ABus := ACleanOffset + ARole;
  Result := FVoices[I].Voice.Instrument;
end;

function NewRecipe(const AId, ACaption: String): TInstrumentRecipe;
begin
  Result := Default(TInstrumentRecipe);
  Result.Id := AId;
  Result.Caption := ACaption;
  Result.Origin := 'Pythian authored';
  SetLength(Result.Zones, 1);
  Result.Zones[0] := DefaultInstrumentZoneRecipe;
  Result.Zones[0].Voice.Gain := 0.28;
end;

procedure SetPoint(var APoints: TInstrumentCurvePoints; const AIndex: Integer;
  const ASeconds, AValue: Double; const ATransition: TAutomationTransition);
begin
  APoints[AIndex].Seconds := ASeconds;
  APoints[AIndex].Value := AValue;
  APoints[AIndex].Transition := ATransition;
end;

procedure SetPartial(var APartials: TAdditivePartials; const AIndex: Integer;
  const ARatio, AGain, APhase: Double);
begin
  APartials[AIndex].Ratio := ARatio;
  APartials[AIndex].Gain := AGain;
  APartials[AIndex].PhaseCycles := APhase;
end;

procedure ApplyExpressiveSynthRecipesV1(var ARecipes: TInstrumentRecipes);
var
  I: Integer;
begin
  { Phase E1 (versioned & switchable): refine electronic bass, pads, and leads
    for cleaner rhythmic note separation, responsive velocity-to-timbre motion,
    and reduced cross-chord/lead smearing while keeping v0 recipes intact. }
  for I := 0 to High(ARecipes) do
  begin
    if ARecipes[I].Id = 'analog-bass' then
    begin
      if Length(ARecipes[I].Zones) >= 1 then
      begin
        with ARecipes[I].Zones[0] do
        begin
          Voice.Gain := 0.34;
          Voice.CutoffHz := 1180;
          Voice.BiquadQ := 3.05;
          Voice.LadderDrive := 1.72;
          Voice.VelocityCutoffAmount := 0.64;
          Voice.KeyTrackAmount := 0.38;
          Voice.Envelope.AttackSeconds := 0.004;
          Voice.Envelope.DecaySeconds := 0.22;
          Voice.Envelope.SustainLevel := 0.64;
          Voice.Envelope.ReleaseSeconds := 0.072;
          if (Length(Controls) >= 1) and (Controls[0].Target = ictCutoffHz) and
             (Length(Controls[0].Curve.Points) >= 3) then
          begin
            Controls[0].Curve.Points[0].Value := 2850;
            Controls[0].Curve.Points[1].Seconds := 0.14;
            Controls[0].Curve.Points[1].Value := 880;
            Controls[0].Curve.Points[2].Seconds := 0.70;
            Controls[0].Curve.Points[2].Value := 600;
          end;
        end;
        { Add phase-aligned warm sub-sine anchor companion zone (-sin matches
          rising wsSaw fundamental -(2/pi)*sin so sub reinforces cleanly) }
        SetLength(ARecipes[I].Zones, 2);
        ARecipes[I].Zones[1] := DefaultInstrumentZoneRecipe;
        with ARecipes[I].Zones[1] do
        begin
          Source.Kind := iskAdditive;
          SetLength(Source.Partials, 1);
          SetPartial(Source.Partials, 0, 1.0, 1.0, 0.5);
          Voice.Gain := 0.06;
          Voice.FilterModel := vfmOnePole;
          Voice.CutoffHz := 260;
          Voice.VelocityCutoffAmount := 0.25;
          Voice.KeyTrackAmount := 0.15;
          Voice.Envelope.AttackSeconds := 0.004;
          Voice.Envelope.DecaySeconds := 0.22;
          Voice.Envelope.SustainLevel := 0.72;
          Voice.Envelope.ReleaseSeconds := 0.064;
        end;
      end;
    end
    else if ARecipes[I].Id = 'moving-pad' then
    begin
      if Length(ARecipes[I].Zones) >= 2 then
      begin
        with ARecipes[I].Zones[0] do
        begin
          Voice.FilterModel := vfmSvf;
          Voice.SvfKind := svfLowPass;
          Voice.CutoffHz := 2650;
          Voice.BiquadQ := 0.95;
          Voice.VelocityCutoffAmount := 0.54;
          Voice.KeyTrackAmount := 0.42;
          Voice.Envelope.AttackSeconds := 0.11;
          Voice.Envelope.ReleaseSeconds := 0.38;
          SetLength(Controls, 1);
          Controls[0].Target := ictCutoffHz;
          Controls[0].Curve := DefaultInstrumentCurve;
          Controls[0].Curve.Kind := ickLfo;
          Controls[0].Curve.LfoHz := 0.28;
          Controls[0].Curve.Scale := 480;
          Controls[0].Curve.Offset := 2650;
        end;
        with ARecipes[I].Zones[1] do
        begin
          Voice.FilterModel := vfmSvf;
          Voice.SvfKind := svfLowPass;
          Voice.CutoffHz := 2400;
          Voice.BiquadQ := 0.85;
          Voice.VelocityCutoffAmount := 0.48;
          Voice.KeyTrackAmount := 0.40;
          Voice.Envelope.AttackSeconds := 0.13;
          Voice.Envelope.ReleaseSeconds := 0.42;
        end;
      end;
    end
    else if ARecipes[I].Id = 'unison-pad' then
    begin
      if Length(ARecipes[I].Zones) >= 1 then
      begin
        with ARecipes[I].Zones[0] do
        begin
          Voice.VelocityCutoffAmount := 0.56;
          Voice.Envelope.ReleaseSeconds := 0.36;
        end;
      end;
    end
    else if ARecipes[I].Id = 'glass-pad' then
    begin
      if Length(ARecipes[I].Zones) >= 2 then
      begin
        with ARecipes[I].Zones[0] do
        begin
          Voice.CutoffHz := 3800;
          Voice.VelocityCutoffAmount := 0.58;
          Voice.KeyTrackAmount := 0.46;
          Voice.Envelope.AttackSeconds := 0.115;
          Voice.Envelope.DecaySeconds := 0.40;
          Voice.Envelope.SustainLevel := 0.72;
          Voice.Envelope.ReleaseSeconds := 0.42;
          SetLength(Controls, 1);
          Controls[0].Target := ictPitchCents;
          Controls[0].Curve := DefaultInstrumentCurve;
          Controls[0].Curve.Kind := ickLfo;
          Controls[0].Curve.LfoHz := 0.45;
          Controls[0].Curve.Scale := 5.5;
          Controls[0].Curve.Offset := 0.0;
        end;
        with ARecipes[I].Zones[1] do
        begin
          Source.Modal.DecaySeconds := 1.65;
          Voice.Gain := 0.12;
          Voice.VelocityCutoffAmount := 0.62;
          Voice.KeyTrackAmount := 0.42;
          Voice.Envelope.AttackSeconds := 0.085;
          Voice.Envelope.DecaySeconds := 0.45;
          Voice.Envelope.SustainLevel := 0.28;
          Voice.Envelope.ReleaseSeconds := 0.36;
        end;
      end;
    end
    else if ARecipes[I].Id = 'soft-lead' then
    begin
      if Length(ARecipes[I].Zones) >= 1 then
      begin
        with ARecipes[I].Zones[0] do
        begin
          Voice.Gain := 0.32;
          Voice.FilterModel := vfmSvf;
          Voice.SvfKind := svfLowPass;
          Voice.CutoffHz := 3200;
          Voice.BiquadQ := 1.08;
          Voice.VelocityCutoffAmount := 0.58;
          Voice.KeyTrackAmount := 0.48;
          Voice.Envelope.AttackSeconds := 0.028;
          Voice.Envelope.DecaySeconds := 0.32;
          Voice.Envelope.SustainLevel := 0.84;
          Voice.Envelope.ReleaseSeconds := 0.24;
        end;
      end;
    end;
  end;
end;

function BuiltInInstrumentRecipesForVersion(const AVersion: Integer): TInstrumentRecipes;
var I: Integer;
begin
  Result := nil;
  SetLength(Result, 22);
  Result[0] := NewRecipe('sub-bass', 'Sub bass');
  with Result[0].Zones[0] do
  begin
    Voice.Shape := wsSine;
    Voice.Gain := 0.34;
    Voice.CutoffHz := 750;
    Voice.VelocityCutoffAmount := 0.25;
    Voice.KeyTrackAmount := 0.20;
    Voice.Envelope.AttackSeconds := 0.008;
    Voice.Envelope.ReleaseSeconds := 0.08;
  end;
  Result[1] := NewRecipe('soft-lead', 'Soft triangle lead');
  with Result[1].Zones[0] do
  begin
    Source.Kind := iskUnison;
    Source.Unison.Shape := wsTriangle;
    Source.Unison.Voices := 2;
    Source.Unison.DetuneCents := 6.5;
    Source.Unison.StereoSpread := 0.44;
    Voice.Shape := wsTriangle;
    Voice.OscillatorQuality := oqPolynomial;
    Voice.Gain := 0.30;
    Voice.CutoffHz := 2800;
    Voice.VelocityCutoffAmount := 0.50;
    Voice.KeyTrackAmount := 0.45;
    Voice.Envelope.AttackSeconds := 0.022;
    Voice.Envelope.ReleaseSeconds := 0.24;
    SetLength(Controls, 1);
    Controls[0].Target := ictPitchCents;
    Controls[0].Curve := DefaultInstrumentCurve;
    Controls[0].Curve.Kind := ickLfo;
    Controls[0].Curve.LfoHz := 4.8;
    Controls[0].Curve.Scale := 9;
  end;
  Result[2] := NewRecipe('noise-hat', 'Noise hi-hat');
  with Result[2].Zones[0] do
  begin
    Voice.Shape := wsNoise;
    Voice.Gain := 0.24;
    Voice.CutoffHz := 4200;
    Voice.VelocityCutoffAmount := 0.35;
    Voice.Envelope.AttackSeconds := 0.001;
    Voice.Envelope.DecaySeconds := 0.055;
    Voice.Envelope.SustainLevel := 0;
    Voice.Envelope.ReleaseSeconds := 0.01;
  end;
  Result[3] := NewRecipe('additive-keys', 'Additive keys');
  with Result[3].Zones[0] do
  begin
    Source.Kind := iskAdditive;
    SetLength(Source.Partials, 4);
    for I := 0 to 3 do
    begin
      Source.Partials[I].Ratio := I + 1;
      Source.Partials[I].Gain := 0.65 / (I + 1);
    end;
    Voice.Gain := 0.28;
    Voice.CutoffHz := 3600;
    Voice.VelocityCutoffAmount := 0.50;
    Voice.KeyTrackAmount := 0.45;
    Voice.Envelope.DecaySeconds := 0.25;
    Voice.Envelope.SustainLevel := 0.25;
    Voice.Envelope.ReleaseSeconds := 0.25;
  end;
  Result[4] := NewRecipe('moving-pad', 'Moving wavetable pad');
  SetLength(Result[4].Zones, 2);
  Result[4].Zones[1] := Result[4].Zones[0];
  with Result[4].Zones[0] do
  begin
    Source.Kind := iskWavetable;
    SetLength(Source.Tables, 2);
    SetLength(Source.Tables[0].Sine, 1);
    Source.Tables[0].Sine[0] := 0.8;
    SetLength(Source.Tables[1].Sine, 3);
    Source.Tables[1].Sine[0] := 0.5;
    Source.Tables[1].Sine[1] := 0.2;
    Source.Tables[1].Sine[2] := 0.1;
    Source.TableMotion.Kind := ickLfo;
    Source.TableMotion.LfoHz := 0.4;
    Source.TableMotion.Scale := 0.5;
    Source.TableMotion.Offset := 0.5;
    Voice.Gain := 0.20;
    Voice.CutoffHz := 3000;
    Voice.VelocityCutoffAmount := 0.45;
    Voice.KeyTrackAmount := 0.40;
    Voice.Envelope.AttackSeconds := 0.14;
    Voice.Envelope.ReleaseSeconds := 0.55;
  end;
  { [OBS-CW-07] Stereo detuned companion zone gives moving-pad genuine stereo width
    and eliminates mono collapse (2.6% width) under chorus washes! }
  with Result[4].Zones[1] do
  begin
    Source.Kind := iskUnison;
    Source.Unison.Shape := wsTriangle;
    Source.Unison.Voices := 3;
    Source.Unison.DetuneCents := 10.5;
    Source.Unison.StereoSpread := 0.78;
    Voice.Gain := 0.15;
    Voice.CutoffHz := 2600;
    Voice.VelocityCutoffAmount := 0.40;
    Voice.KeyTrackAmount := 0.38;
    Voice.Envelope.AttackSeconds := 0.16;
    Voice.Envelope.ReleaseSeconds := 0.62;
  end;
  Result[5] := NewRecipe('fm-bell', 'FM bell');
  with Result[5].Zones[0] do
  begin
    Source.Kind := iskFm;
    Source.ModulatorRatio := 2;
    Source.ModulationDepth := 120;
    Voice.Gain := 0.28;
    Voice.CutoffHz := 4800;
    Voice.VelocityCutoffAmount := 0.50;
    Voice.KeyTrackAmount := 0.45;
    Voice.Envelope.AttackSeconds := 0.002;
    Voice.Envelope.DecaySeconds := 0.4;
    Voice.Envelope.SustainLevel := 0.12;
    Voice.Envelope.ReleaseSeconds := 0.3;
  end;
  Result[6] := NewRecipe('pm-tine', 'PM tine');
  with Result[6].Zones[0] do
  begin
    Source.Kind := iskPm;
    Source.ModulatorRatio := 2;
    Source.ModulationDepth := 1.4;
    Voice.Gain := 0.28;
    Voice.CutoffHz := 4200;
    Voice.VelocityCutoffAmount := 0.55;
    Voice.KeyTrackAmount := 0.45;
    Voice.Envelope.AttackSeconds := 0.002;
    Voice.Envelope.DecaySeconds := 0.3;
    Voice.Envelope.SustainLevel := 0.2;
    Voice.Envelope.ReleaseSeconds := 0.2;
  end;
  Result[7] := NewRecipe('layered-pad', 'Layered key and velocity pad');
  with Result[7] do
  begin
    SetLength(Zones, 3);
    for I := 0 to 2 do
    begin
      Zones[I] := DefaultInstrumentZoneRecipe;
      Zones[I].Voice.Gain := 0.16;
      Zones[I].Voice.CutoffHz := 2800;
      Zones[I].Voice.VelocityCutoffAmount := 0.45;
      Zones[I].Voice.KeyTrackAmount := 0.40;
      Zones[I].Voice.Envelope.AttackSeconds := 0.08;
      Zones[I].Voice.Envelope.ReleaseSeconds := 0.3;
    end;
    Zones[0].MaximumKey := 59;
    Zones[0].Voice.Shape := wsTriangle;
    Zones[0].Voice.Pan := -0.2;
    Zones[1].MinimumKey := 60;
    Zones[1].Voice.Shape := wsSaw;
    Zones[1].Voice.Pan := -0.2;
    Zones[2].MinimumKey := 48;
    Zones[2].MinimumVelocity := 96;
    Zones[2].Voice.Shape := wsSine;
    Zones[2].Voice.Pan := 0.2;
  end;
  // 8: Analog Bass (PolyBLEP Saw + 4-Pole Resonant Ladder + Filter Pluck Envelope)
  Result[8] := NewRecipe('analog-bass', 'Warm analog bass');
  with Result[8].Zones[0] do
  begin
    Voice.Shape := wsSaw;
    Voice.OscillatorQuality := oqPolynomial;
    Voice.Gain := 0.34;
    Voice.FilterModel := vfmLadder;
    Voice.CutoffHz := 1150;
    Voice.BiquadQ := 3.4;
    Voice.LadderDrive := 1.85;
    Voice.VelocityCutoffAmount := 0.55;
    Voice.KeyTrackAmount := 0.35;
    Voice.Envelope.AttackSeconds := 0.005;
    Voice.Envelope.DecaySeconds := 0.24;
    Voice.Envelope.SustainLevel := 0.58;
    Voice.Envelope.ReleaseSeconds := 0.11;
    SetLength(Controls, 1);
    Controls[0].Target := ictCutoffHz;
    Controls[0].Curve := DefaultInstrumentCurve;
    Controls[0].Curve.Kind := ickPoints;
    SetLength(Controls[0].Curve.Points, 3);
    Controls[0].Curve.Points[0].Seconds := 0.0;
    Controls[0].Curve.Points[0].Value := 2900;
    Controls[0].Curve.Points[0].Transition := atExponential;
    Controls[0].Curve.Points[1].Seconds := 0.16;
    Controls[0].Curve.Points[1].Value := 820;
    Controls[0].Curve.Points[1].Transition := atLinear;
    Controls[0].Curve.Points[2].Seconds := 0.80;
    Controls[0].Curve.Points[2].Value := 560;
    Controls[0].Curve.Points[2].Transition := atHold;
  end;
  // 9: Warm Unison Pad (5-voice stereo PolyBLEP supersaw + SVF LP + slow filter LFO)
  Result[9] := NewRecipe('unison-pad', 'Warm unison pad');
  with Result[9].Zones[0] do
  begin
    Source.Kind := iskUnison;
    Source.Unison.Shape := wsSaw;
    Source.Unison.Voices := 5;
    Source.Unison.DetuneCents := 20;
    Source.Unison.StereoSpread := 0.82;
    Voice.Gain := 0.28;
    Voice.FilterModel := vfmSvf;
    Voice.SvfKind := svfLowPass;
    Voice.CutoffHz := 2600;
    Voice.BiquadQ := 1.15;
    Voice.VelocityCutoffAmount := 0.50;
    Voice.KeyTrackAmount := 0.45;
    Voice.Envelope.AttackSeconds := 0.14;
    Voice.Envelope.DecaySeconds := 0.40;
    Voice.Envelope.SustainLevel := 0.72;
    Voice.Envelope.ReleaseSeconds := 0.45;
    SetLength(Controls, 1);
    Controls[0].Target := ictCutoffHz;
    Controls[0].Curve := DefaultInstrumentCurve;
    Controls[0].Curve.Kind := ickLfo;
    Controls[0].Curve.LfoHz := 0.35;
    Controls[0].Curve.Scale := 850;
    Controls[0].Curve.Offset := 2600;
  end;
  // 10: Plucked String (Karplus-Strong physical model + open SVF clarity)
  Result[10] := NewRecipe('plucked-string', 'Acoustic plucked string');
  with Result[10].Zones[0] do
  begin
    Source.Kind := iskKarplus;
    Source.Karplus.Decay := 0.995;
    Source.Karplus.Brightness := 0.72;
    Source.Karplus.PluckPosition := 0.26;
    Voice.Gain := 0.38;
    Voice.FilterModel := vfmSvf;
    Voice.SvfKind := svfLowPass;
    Voice.CutoffHz := 6600;
    Voice.BiquadQ := 0.75;
    Voice.VelocityCutoffAmount := 0.60;
    Voice.KeyTrackAmount := 0.45;
    Voice.Envelope.AttackSeconds := 0.002;
    Voice.Envelope.DecaySeconds := 0.45;
    Voice.Envelope.SustainLevel := 0.65;
    Voice.Envelope.ReleaseSeconds := 0.22;
  end;
  // 11: Electric Piano (Decaying-index PM bell tine + stereo tremolo + open SVF)
  Result[11] := NewRecipe('electric-piano', 'Electric piano');
  with Result[11].Zones[0] do
  begin
    Source.Kind := iskPm;
    Source.ModulatorRatio := 1.0;
    Source.ModulationDepth := 1.45;
    Voice.Gain := 0.32;
    Voice.FilterModel := vfmSvf;
    Voice.SvfKind := svfLowPass;
    Voice.CutoffHz := 3800;
    Voice.BiquadQ := 0.85;
    Voice.VelocityCutoffAmount := 0.60;
    Voice.KeyTrackAmount := 0.45;
    Voice.Envelope.AttackSeconds := 0.004;
    Voice.Envelope.DecaySeconds := 0.45;
    Voice.Envelope.SustainLevel := 0.36;
    Voice.Envelope.ReleaseSeconds := 0.28;
    SetLength(Controls, 1);
    Controls[0].Target := ictPan;
    Controls[0].Curve := DefaultInstrumentCurve;
    Controls[0].Curve.Kind := ickLfo;
    Controls[0].Curve.LfoHz := 3.2;
    Controls[0].Curve.Scale := 0.28;
    Controls[0].Curve.Offset := 0;
  end;
  // 12: Acid Lead (3-voice PolyBLEP unison saw + resonant Ladder sweep)
  Result[12] := NewRecipe('acid-lead', 'Resonant analog lead');
  with Result[12].Zones[0] do
  begin
    Source.Kind := iskUnison;
    Source.Unison.Shape := wsSaw;
    Source.Unison.Voices := 3;
    Source.Unison.DetuneCents := 11;
    Source.Unison.StereoSpread := 0.55;
    Voice.Gain := 0.30;
    Voice.FilterModel := vfmLadder;
    Voice.CutoffHz := 2200;
    Voice.BiquadQ := 5.2;
    Voice.LadderDrive := 1.65;
    Voice.VelocityCutoffAmount := 0.55;
    Voice.KeyTrackAmount := 0.45;
    Voice.Envelope.AttackSeconds := 0.008;
    Voice.Envelope.DecaySeconds := 0.22;
    Voice.Envelope.SustainLevel := 0.58;
    Voice.Envelope.ReleaseSeconds := 0.16;
    SetLength(Controls, 1);
    Controls[0].Target := ictCutoffHz;
    Controls[0].Curve := DefaultInstrumentCurve;
    Controls[0].Curve.Kind := ickPoints;
    SetLength(Controls[0].Curve.Points, 2);
    Controls[0].Curve.Points[0].Seconds := 0.0;
    Controls[0].Curve.Points[0].Value := 4800;
    Controls[0].Curve.Points[0].Transition := atExponential;
    Controls[0].Curve.Points[1].Seconds := 0.24;
    Controls[0].Curve.Points[1].Value := 1450;
    Controls[0].Curve.Points[1].Transition := atHold;
  end;
  // 13: Lo-Fi Keys (2-zone warm electric tape-keys: PolyBLAMP triangle unison body + PM bell tine attack)
  Result[13] := NewRecipe('lofi-keys', 'Lo-fi tape keys');
  SetLength(Result[13].Zones, 2);
  Result[13].Zones[0] := DefaultInstrumentZoneRecipe;
  with Result[13].Zones[0] do
  begin
    Source.Kind := iskUnison;
    Source.Unison.Shape := wsTriangle;
    Source.Unison.Voices := 3;
    Source.Unison.DetuneCents := 8.5;
    Source.Unison.StereoSpread := 0.58;
    Voice.Gain := 0.34;
    Voice.FilterModel := vfmSvf;
    Voice.SvfKind := svfLowPass;
    Voice.CutoffHz := 2100;
    Voice.BiquadQ := 0.82;
    Voice.VelocityCutoffAmount := 0.55;
    Voice.KeyTrackAmount := 0.45;
    Voice.Envelope.AttackSeconds := 0.008;
    Voice.Envelope.DecaySeconds := 0.46;
    Voice.Envelope.SustainLevel := 0.30;
    Voice.Envelope.ReleaseSeconds := 0.36;
    SetLength(Controls, 1);
    Controls[0].Target := ictPitchCents;
    Controls[0].Curve := DefaultInstrumentCurve;
    Controls[0].Curve.Kind := ickLfo;
    Controls[0].Curve.LfoHz := 0.85;
    Controls[0].Curve.Scale := 6.5;
    Controls[0].Curve.Offset := 0;
  end;
  Result[13].Zones[1] := DefaultInstrumentZoneRecipe;
  with Result[13].Zones[1] do
  begin
    { Tactile Rhodes/felt bell tine transient layer }
    Source.Kind := iskPm;
    Source.ModulatorRatio := 2.0;
    Source.ModulationDepth := 0.85;
    Voice.Gain := 0.13;
    Voice.FilterModel := vfmSvf;
    Voice.SvfKind := svfLowPass;
    Voice.CutoffHz := 2800;
    Voice.BiquadQ := 0.78;
    Voice.VelocityCutoffAmount := 0.60;
    Voice.KeyTrackAmount := 0.45;
    Voice.Envelope.AttackSeconds := 0.003;
    Voice.Envelope.DecaySeconds := 0.14;
    Voice.Envelope.SustainLevel := 0.0;
    Voice.Envelope.ReleaseSeconds := 0.08;
  end;
  // 14: Picked Rock Bass (Allpass Karplus string + warm wooly tube body & controlled pick)
  Result[14] := NewRecipe('picked-rock-bass', 'Picked rock bass');
  with Result[14].Zones[0] do
  begin
    Source.Kind := iskKarplus;
    Source.Karplus.Decay := 0.9965;
    Source.Karplus.Brightness := 0.46;
    Source.Karplus.PluckPosition := 0.28;
    Source.Karplus.SustainSeconds := 2.4;
    Source.Karplus.BodyDrive := 0.44;
    Source.Karplus.PickAttack := 0.38;
    Voice.Gain := 0.46;
    Voice.FilterModel := vfmSvf;
    Voice.SvfKind := svfLowPass;
    Voice.CutoffHz := 2050;
    Voice.BiquadQ := 0.86;
    Voice.VelocityCutoffAmount := 0.48;
    Voice.KeyTrackAmount := 0.32;
    Voice.Envelope.AttackSeconds := 0.003;
    Voice.Envelope.DecaySeconds := 0.52;
    Voice.Envelope.SustainLevel := 0.78;
    Voice.Envelope.ReleaseSeconds := 0.18;
  end;
  // 15: Crunch Rhythm Guitar (Bridge humbucker Karplus string + thick sustaining mid crunch)
  Result[15] := NewRecipe('crunch-guitar', 'Crunch rhythm guitar');
  with Result[15].Zones[0] do
  begin
    Source.Kind := iskKarplus;
    Source.Karplus.Decay := 0.997;
    Source.Karplus.Brightness := 0.52;
    Source.Karplus.PluckPosition := 0.24;
    Source.Karplus.SustainSeconds := 3.2;
    Source.Karplus.BodyDrive := 0.54;
    Source.Karplus.PickAttack := 0.46;
    Voice.Gain := 0.48;
    Voice.FilterModel := vfmSvf;
    Voice.SvfKind := svfLowPass;
    Voice.CutoffHz := 3400;
    Voice.BiquadQ := 0.80;
    Voice.VelocityCutoffAmount := 0.38;
    Voice.KeyTrackAmount := 0.34;
    Voice.Envelope.AttackSeconds := 0.004;
    Voice.Envelope.DecaySeconds := 0.52;
    Voice.Envelope.SustainLevel := 0.82;
    Voice.Envelope.ReleaseSeconds := 0.24;
  end;
  // 16: Fuzz Lead Guitar (2 velocity zones: 1..111 warm wooly humbucker sustain + delayed vibrato;
  //     112..127 smooth singing vocal blues bend + blooming vibrato)
  Result[16] := NewRecipe('fuzz-guitar', 'Fuzz lead guitar');
  SetLength(Result[16].Zones, 2);
  Result[16].Zones[0] := DefaultInstrumentZoneRecipe;
  with Result[16].Zones[0] do
  begin
    MinimumVelocity := 1;
    MaximumVelocity := 111;
    Source.Kind := iskKarplus;
    Source.Karplus.Decay := 0.9975;
    Source.Karplus.Brightness := 0.45;
    Source.Karplus.PluckPosition := 0.33;
    Source.Karplus.SustainSeconds := 4.0;
    Source.Karplus.BodyDrive := 0.52;
    Source.Karplus.PickAttack := 0.40;
    Voice.Gain := 0.48;
    Voice.FilterModel := vfmSvf;
    Voice.SvfKind := svfLowPass;
    Voice.CutoffHz := 2550;
    Voice.BiquadQ := 0.80;
    Voice.VelocityCutoffAmount := 0.34;
    Voice.KeyTrackAmount := 0.30;
    Voice.Envelope.AttackSeconds := 0.007;
    Voice.Envelope.DecaySeconds := 0.48;
    Voice.Envelope.SustainLevel := 0.82;
    Voice.Envelope.ReleaseSeconds := 0.32;
    SetLength(Controls, 2);
    Controls[0].Target := ictPitchCents;
    Controls[0].Curve := DefaultInstrumentCurve;
    Controls[0].Curve.Kind := ickPoints;
    SetLength(Controls[0].Curve.Points, 10);
    SetPoint(Controls[0].Curve.Points, 0, 0.00,  0.0, atHold);
    SetPoint(Controls[0].Curve.Points, 1, 0.32,  0.0, atLinear);
    SetPoint(Controls[0].Curve.Points, 2, 0.46,  8.5, atLinear);
    SetPoint(Controls[0].Curve.Points, 3, 0.60, -7.0, atLinear);
    SetPoint(Controls[0].Curve.Points, 4, 0.74,  9.0, atLinear);
    SetPoint(Controls[0].Curve.Points, 5, 0.88, -7.0, atLinear);
    SetPoint(Controls[0].Curve.Points, 6, 1.02,  8.0, atLinear);
    SetPoint(Controls[0].Curve.Points, 7, 1.16, -6.5, atLinear);
    SetPoint(Controls[0].Curve.Points, 8, 1.32,  6.0, atLinear);
    SetPoint(Controls[0].Curve.Points, 9, 1.48,  0.0, atHold);
    Controls[1].Target := ictCutoffHz;
    Controls[1].Curve := DefaultInstrumentCurve;
    Controls[1].Curve.Kind := ickPoints;
    SetLength(Controls[1].Curve.Points, 2);
    SetPoint(Controls[1].Curve.Points, 0, 0.00, 2950.0, atExponential);
    SetPoint(Controls[1].Curve.Points, 1, 0.42, 1950.0, atHold);
  end;
  Result[16].Zones[1] := DefaultInstrumentZoneRecipe;
  with Result[16].Zones[1] do
  begin
    MinimumVelocity := 112;
    MaximumVelocity := 127;
    Source.Kind := iskKarplus;
    Source.Karplus.Decay := 0.9975;
    Source.Karplus.Brightness := 0.49;
    Source.Karplus.PluckPosition := 0.30;
    Source.Karplus.SustainSeconds := 4.6;
    Source.Karplus.BodyDrive := 0.58;
    Source.Karplus.PickAttack := 0.44;
    Voice.Gain := 0.52;
    Voice.FilterModel := vfmSvf;
    Voice.SvfKind := svfLowPass;
    Voice.CutoffHz := 2850;
    Voice.BiquadQ := 0.84;
    Voice.VelocityCutoffAmount := 0.36;
    Voice.KeyTrackAmount := 0.30;
    Voice.Envelope.AttackSeconds := 0.009;
    Voice.Envelope.DecaySeconds := 0.50;
    Voice.Envelope.SustainLevel := 0.85;
    Voice.Envelope.ReleaseSeconds := 0.36;
    SetLength(Controls, 2);
    Controls[0].Target := ictPitchCents;
    Controls[0].Curve := DefaultInstrumentCurve;
    Controls[0].Curve.Kind := ickPoints;
    SetLength(Controls[0].Curve.Points, 14);
    SetPoint(Controls[0].Curve.Points,  0, 0.000, -110.0, atLinear);
    SetPoint(Controls[0].Curve.Points,  1, 0.048,  -82.0, atLinear);
    SetPoint(Controls[0].Curve.Points,  2, 0.100,  -42.0, atLinear);
    SetPoint(Controls[0].Curve.Points,  3, 0.150,  -12.0, atLinear);
    SetPoint(Controls[0].Curve.Points,  4, 0.195,    0.0, atHold);
    SetPoint(Controls[0].Curve.Points,  5, 0.360,    0.0, atLinear);
    SetPoint(Controls[0].Curve.Points,  6, 0.490,   10.5, atLinear);
    SetPoint(Controls[0].Curve.Points,  7, 0.620,   -8.0, atLinear);
    SetPoint(Controls[0].Curve.Points,  8, 0.750,   10.0, atLinear);
    SetPoint(Controls[0].Curve.Points,  9, 0.880,   -7.5, atLinear);
    SetPoint(Controls[0].Curve.Points, 10, 1.010,    8.5, atLinear);
    SetPoint(Controls[0].Curve.Points, 11, 1.140,   -6.5, atLinear);
    SetPoint(Controls[0].Curve.Points, 12, 1.280,    7.0, atLinear);
    SetPoint(Controls[0].Curve.Points, 13, 1.440,    0.0, atHold);
    Controls[1].Target := ictCutoffHz;
    Controls[1].Curve := DefaultInstrumentCurve;
    Controls[1].Curve.Kind := ickPoints;
    SetLength(Controls[1].Curve.Points, 2);
    SetPoint(Controls[1].Curve.Points, 0, 0.00, 3250.0, atExponential);
    SetPoint(Controls[1].Curve.Points, 1, 0.46, 2150.0, atHold);
  end;
  // 17: Clean Electric Guitar (2 velocity zones: 1..111 sparkling neck-pickup comping;
  //     112..127 expressive bluesy slide/bend + bright shimmer)
  Result[17] := NewRecipe('clean-guitar', 'Clean electric guitar');
  SetLength(Result[17].Zones, 2);
  Result[17].Zones[0] := DefaultInstrumentZoneRecipe;
  with Result[17].Zones[0] do
  begin
    MinimumVelocity := 1;
    MaximumVelocity := 111;
    Source.Kind := iskKarplus;
    Source.Karplus.Decay := 0.995;
    Source.Karplus.Brightness := 0.68;
    Source.Karplus.PluckPosition := 0.34;
    Source.Karplus.SustainSeconds := 2.9;
    Source.Karplus.BodyDrive := 0.16;
    Source.Karplus.PickAttack := 0.52;
    Voice.Gain := 0.38;
    Voice.FilterModel := vfmSvf;
    Voice.SvfKind := svfLowPass;
    Voice.CutoffHz := 5800;
    Voice.BiquadQ := 0.85;
    Voice.VelocityCutoffAmount := 0.60;
    Voice.KeyTrackAmount := 0.45;
    Voice.Envelope.AttackSeconds := 0.002;
    Voice.Envelope.DecaySeconds := 0.55;
    Voice.Envelope.SustainLevel := 0.70;
    Voice.Envelope.ReleaseSeconds := 0.26;
  end;
  Result[17].Zones[1] := DefaultInstrumentZoneRecipe;
  with Result[17].Zones[1] do
  begin
    MinimumVelocity := 112;
    MaximumVelocity := 127;
    Source.Kind := iskKarplus;
    Source.Karplus.Decay := 0.996;
    Source.Karplus.Brightness := 0.74;
    Source.Karplus.PluckPosition := 0.30;
    Source.Karplus.SustainSeconds := 3.3;
    Source.Karplus.BodyDrive := 0.22;
    Source.Karplus.PickAttack := 0.60;
    Voice.Gain := 0.40;
    Voice.FilterModel := vfmSvf;
    Voice.SvfKind := svfLowPass;
    Voice.CutoffHz := 6400;
    Voice.BiquadQ := 0.92;
    Voice.VelocityCutoffAmount := 0.60;
    Voice.KeyTrackAmount := 0.45;
    Voice.Envelope.AttackSeconds := 0.003;
    Voice.Envelope.DecaySeconds := 0.52;
    Voice.Envelope.SustainLevel := 0.76;
    Voice.Envelope.ReleaseSeconds := 0.28;
    SetLength(Controls, 1);
    Controls[0].Target := ictPitchCents;
    Controls[0].Curve := DefaultInstrumentCurve;
    Controls[0].Curve.Kind := ickPoints;
    SetLength(Controls[0].Curve.Points, 10);
    SetPoint(Controls[0].Curve.Points, 0, 0.000, -135.0, atLinear);
    SetPoint(Controls[0].Curve.Points, 1, 0.036,  -95.0, atLinear);
    SetPoint(Controls[0].Curve.Points, 2, 0.082,  -40.0, atLinear);
    SetPoint(Controls[0].Curve.Points, 3, 0.132,    0.0, atHold);
    SetPoint(Controls[0].Curve.Points, 4, 0.260,    0.0, atLinear);
    SetPoint(Controls[0].Curve.Points, 5, 0.400,    9.0, atLinear);
    SetPoint(Controls[0].Curve.Points, 6, 0.540,   -7.0, atLinear);
    SetPoint(Controls[0].Curve.Points, 7, 0.680,    8.0, atLinear);
    SetPoint(Controls[0].Curve.Points, 8, 0.840,   -6.0, atLinear);
    SetPoint(Controls[0].Curve.Points, 9, 1.020,    0.0, atHold);
  end;
  // 18: Concert Grand Piano (Bi-cord inharmonic additive strings with frequency-dependent
  //     upper-partial decay + physical felt-hammer impact noise/thump zone + stereo width.
  //     2 velocity tiers: 1..88 warm felt mp, 89..127 open concert forte + hammer strike)
  Result[18] := NewRecipe('grand-piano', 'Concert grand piano');
  SetLength(Result[18].Zones, 5);
  Result[18].Zones[0] := DefaultInstrumentZoneRecipe;
  with Result[18].Zones[0] do
  begin
    MinimumVelocity := 1;
    MaximumVelocity := 88;
    Source.Kind := iskAdditive;
    SetLength(Source.Partials, 9);
    SetPartial(Source.Partials, 0, 1.0000, 0.72, 0.00);
    SetPartial(Source.Partials, 1, 2.0007, 0.46, 0.13);
    SetPartial(Source.Partials, 2, 3.0024, 0.26, 0.29);
    SetPartial(Source.Partials, 3, 4.0056, 0.15, 0.47);
    SetPartial(Source.Partials, 4, 5.0110, 0.085, 0.61);
    SetPartial(Source.Partials, 5, 6.0190, 0.048, 0.77);
    SetPartial(Source.Partials, 6, 7.0305, 0.018, 0.89); // 1/7 hammer strike node
    SetPartial(Source.Partials, 7, 8.0460, 0.016, 0.19);
    SetPartial(Source.Partials, 8, 9.0660, 0.009, 0.41);
    Voice.Gain := 0.28;
    Voice.Pan := -0.10;
    Voice.FilterModel := vfmSvf;
    Voice.SvfKind := svfLowPass;
    Voice.CutoffHz := 2600;
    Voice.BiquadQ := 0.72;
    Voice.VelocityCutoffAmount := 0.65;
    Voice.KeyTrackAmount := 0.55;
    Voice.Envelope.AttackSeconds := 0.005;
    Voice.Envelope.DecaySeconds := 2.05;
    Voice.Envelope.SustainLevel := 0.18;
    Voice.Envelope.ReleaseSeconds := 0.64;
    SetLength(Controls, 2);
    Controls[0].Target := ictPitchCents;
    Controls[0].Curve := DefaultInstrumentCurve;
    Controls[0].Curve.Kind := ickPoints;
    SetLength(Controls[0].Curve.Points, 1);
    SetPoint(Controls[0].Curve.Points, 0, 0.0, -2.0, atHold);
    Controls[1].Target := ictCutoffHz;
    Controls[1].Curve := DefaultInstrumentCurve;
    Controls[1].Curve.Kind := ickPoints;
    SetLength(Controls[1].Curve.Points, 3);
    SetPoint(Controls[1].Curve.Points, 0, 0.00, 3800.0, atExponential);
    SetPoint(Controls[1].Curve.Points, 1, 0.20, 1850.0, atExponential);
    SetPoint(Controls[1].Curve.Points, 2, 0.95,  960.0, atHold);
  end;
  Result[18].Zones[1] := DefaultInstrumentZoneRecipe;
  with Result[18].Zones[1] do
  begin
    MinimumVelocity := 1;
    MaximumVelocity := 88;
    Source.Kind := iskAdditive;
    SetLength(Source.Partials, 8);
    SetPartial(Source.Partials, 0, 1.0000, 0.70, 0.07);
    SetPartial(Source.Partials, 1, 2.0008, 0.43, 0.21);
    SetPartial(Source.Partials, 2, 3.0026, 0.23, 0.37);
    SetPartial(Source.Partials, 3, 4.0060, 0.13, 0.53);
    SetPartial(Source.Partials, 4, 5.0116, 0.072, 0.69);
    SetPartial(Source.Partials, 5, 6.0198, 0.040, 0.83);
    SetPartial(Source.Partials, 6, 7.0314, 0.015, 0.11);
    SetPartial(Source.Partials, 7, 8.0472, 0.012, 0.31);
    Voice.Gain := 0.26;
    Voice.Pan := 0.10;
    Voice.FilterModel := vfmSvf;
    Voice.SvfKind := svfLowPass;
    Voice.CutoffHz := 2400;
    Voice.BiquadQ := 0.72;
    Voice.VelocityCutoffAmount := 0.65;
    Voice.KeyTrackAmount := 0.55;
    Voice.Envelope.AttackSeconds := 0.006;
    Voice.Envelope.DecaySeconds := 2.25;
    Voice.Envelope.SustainLevel := 0.16;
    Voice.Envelope.ReleaseSeconds := 0.70;
    SetLength(Controls, 2);
    Controls[0].Target := ictPitchCents;
    Controls[0].Curve := DefaultInstrumentCurve;
    Controls[0].Curve.Kind := ickPoints;
    SetLength(Controls[0].Curve.Points, 1);
    SetPoint(Controls[0].Curve.Points, 0, 0.0, 2.2, atHold);
    Controls[1].Target := ictCutoffHz;
    Controls[1].Curve := DefaultInstrumentCurve;
    Controls[1].Curve.Kind := ickPoints;
    SetLength(Controls[1].Curve.Points, 3);
    SetPoint(Controls[1].Curve.Points, 0, 0.00, 3450.0, atExponential);
    SetPoint(Controls[1].Curve.Points, 1, 0.21, 1680.0, atExponential);
    SetPoint(Controls[1].Curve.Points, 2, 1.00,  860.0, atHold);
  end;
  Result[18].Zones[2] := DefaultInstrumentZoneRecipe;
  with Result[18].Zones[2] do
  begin
    MinimumVelocity := 89;
    MaximumVelocity := 127;
    Source.Kind := iskAdditive;
    SetLength(Source.Partials, 11);
    SetPartial(Source.Partials, 0,  1.0000, 0.74, 0.00);
    SetPartial(Source.Partials, 1,  2.0007, 0.54, 0.11);
    SetPartial(Source.Partials, 2,  3.0024, 0.35, 0.27);
    SetPartial(Source.Partials, 3,  4.0056, 0.22, 0.43);
    SetPartial(Source.Partials, 4,  5.0110, 0.14, 0.59);
    SetPartial(Source.Partials, 5,  6.0190, 0.088, 0.73);
    SetPartial(Source.Partials, 6,  7.0305, 0.036, 0.87);
    SetPartial(Source.Partials, 7,  8.0460, 0.034, 0.17);
    SetPartial(Source.Partials, 8,  9.0660, 0.022, 0.37);
    SetPartial(Source.Partials, 9, 10.0900, 0.014, 0.51);
    SetPartial(Source.Partials, 10, 11.1180, 0.009, 0.67);
    Voice.Gain := 0.31;
    Voice.Pan := -0.12;
    Voice.FilterModel := vfmSvf;
    Voice.SvfKind := svfLowPass;
    Voice.CutoffHz := 5400;
    Voice.BiquadQ := 0.74;
    Voice.VelocityCutoffAmount := 0.65;
    Voice.KeyTrackAmount := 0.55;
    Voice.Envelope.AttackSeconds := 0.003;
    Voice.Envelope.DecaySeconds := 1.95;
    Voice.Envelope.SustainLevel := 0.22;
    Voice.Envelope.ReleaseSeconds := 0.66;
    SetLength(Controls, 2);
    Controls[0].Target := ictPitchCents;
    Controls[0].Curve := DefaultInstrumentCurve;
    Controls[0].Curve.Kind := ickPoints;
    SetLength(Controls[0].Curve.Points, 1);
    SetPoint(Controls[0].Curve.Points, 0, 0.0, -2.4, atHold);
    Controls[1].Target := ictCutoffHz;
    Controls[1].Curve := DefaultInstrumentCurve;
    Controls[1].Curve.Kind := ickPoints;
    SetLength(Controls[1].Curve.Points, 3);
    SetPoint(Controls[1].Curve.Points, 0, 0.00, 6400.0, atExponential);
    SetPoint(Controls[1].Curve.Points, 1, 0.18, 2900.0, atExponential);
    SetPoint(Controls[1].Curve.Points, 2, 0.98, 1250.0, atHold);
  end;
  Result[18].Zones[3] := DefaultInstrumentZoneRecipe;
  with Result[18].Zones[3] do
  begin
    MinimumVelocity := 89;
    MaximumVelocity := 127;
    Source.Kind := iskAdditive;
    SetLength(Source.Partials, 10);
    SetPartial(Source.Partials, 0,  1.0000, 0.72, 0.05);
    SetPartial(Source.Partials, 1,  2.0008, 0.50, 0.19);
    SetPartial(Source.Partials, 2,  3.0026, 0.32, 0.35);
    SetPartial(Source.Partials, 3,  4.0060, 0.20, 0.51);
    SetPartial(Source.Partials, 4,  5.0116, 0.12, 0.65);
    SetPartial(Source.Partials, 5,  6.0198, 0.076, 0.81);
    SetPartial(Source.Partials, 6,  7.0314, 0.030, 0.09);
    SetPartial(Source.Partials, 7,  8.0472, 0.028, 0.29);
    SetPartial(Source.Partials, 8,  9.0675, 0.018, 0.45);
    SetPartial(Source.Partials, 9, 10.0920, 0.011, 0.63);
    Voice.Gain := 0.29;
    Voice.Pan := 0.12;
    Voice.FilterModel := vfmSvf;
    Voice.SvfKind := svfLowPass;
    Voice.CutoffHz := 4900;
    Voice.BiquadQ := 0.74;
    Voice.VelocityCutoffAmount := 0.65;
    Voice.KeyTrackAmount := 0.55;
    Voice.Envelope.AttackSeconds := 0.004;
    Voice.Envelope.DecaySeconds := 2.15;
    Voice.Envelope.SustainLevel := 0.20;
    Voice.Envelope.ReleaseSeconds := 0.72;
    SetLength(Controls, 2);
    Controls[0].Target := ictPitchCents;
    Controls[0].Curve := DefaultInstrumentCurve;
    Controls[0].Curve.Kind := ickPoints;
    SetLength(Controls[0].Curve.Points, 1);
    SetPoint(Controls[0].Curve.Points, 0, 0.0, 2.6, atHold);
    Controls[1].Target := ictCutoffHz;
    Controls[1].Curve := DefaultInstrumentCurve;
    Controls[1].Curve.Kind := ickPoints;
    SetLength(Controls[1].Curve.Points, 3);
    SetPoint(Controls[1].Curve.Points, 0, 0.00, 5900.0, atExponential);
    SetPoint(Controls[1].Curve.Points, 1, 0.19, 2650.0, atExponential);
    SetPoint(Controls[1].Curve.Points, 2, 1.00, 1120.0, atHold);
  end;
  Result[18].Zones[4] := DefaultInstrumentZoneRecipe;
  with Result[18].Zones[4] do
  begin
    { Subtle felt-hammer impact noise/thump burst on keystroke }
    MinimumVelocity := 1;
    MaximumVelocity := 127;
    Source.Kind := iskOscillator;
    Voice.Shape := wsNoise;
    Voice.Gain := 0.15;
    Voice.FilterModel := vfmBiquad;
    Voice.BiquadKind := bkBandPass;
    Voice.CutoffHz := 950;
    Voice.BiquadQ := 0.95;
    Voice.VelocityCutoffAmount := 0.60;
    Voice.KeyTrackAmount := 0.35;
    Voice.Envelope.AttackSeconds := 0.0008;
    Voice.Envelope.DecaySeconds := 0.016;
    Voice.Envelope.SustainLevel := 0.0;
    Voice.Envelope.ReleaseSeconds := 0.012;
  end;
  // 19: Bowed Strings Ensemble (5-voice bowed violin/viola section + woody body formant + vibrato)
  Result[19] := NewRecipe('bowed-strings', 'Bowed chamber strings');
  SetLength(Result[19].Zones, 3);
  Result[19].Zones[0] := DefaultInstrumentZoneRecipe;
  with Result[19].Zones[0] do
  begin
    MinimumVelocity := 1;
    MaximumVelocity := 94;
    Source.Kind := iskUnison;
    Source.Unison.Shape := wsSaw;
    Source.Unison.Voices := 5;
    Source.Unison.DetuneCents := 11.5;
    Source.Unison.StereoSpread := 0.76;
    Voice.Gain := 0.26;
    Voice.FilterModel := vfmSvf;
    Voice.SvfKind := svfLowPass;
    Voice.CutoffHz := 3400;
    Voice.BiquadQ := 1.42;
    Voice.VelocityCutoffAmount := 0.55;
    Voice.KeyTrackAmount := 0.45;
    Voice.Envelope.AttackSeconds := 0.11;
    Voice.Envelope.DecaySeconds := 0.35;
    Voice.Envelope.SustainLevel := 0.86;
    Voice.Envelope.ReleaseSeconds := 0.36;
    SetLength(Controls, 1);
    Controls[0].Target := ictPitchCents;
    Controls[0].Curve := DefaultInstrumentCurve;
    Controls[0].Curve.Kind := ickPoints;
    SetLength(Controls[0].Curve.Points, 9);
    SetPoint(Controls[0].Curve.Points, 0, 0.00,   0.0, atHold);
    SetPoint(Controls[0].Curve.Points, 1, 0.22,   0.0, atLinear);
    SetPoint(Controls[0].Curve.Points, 2, 0.36,  10.0, atLinear);
    SetPoint(Controls[0].Curve.Points, 3, 0.50,  -9.0, atLinear);
    SetPoint(Controls[0].Curve.Points, 4, 0.64,  11.0, atLinear);
    SetPoint(Controls[0].Curve.Points, 5, 0.78,  -9.0, atLinear);
    SetPoint(Controls[0].Curve.Points, 6, 0.92,  10.0, atLinear);
    SetPoint(Controls[0].Curve.Points, 7, 1.08,  -8.0, atLinear);
    SetPoint(Controls[0].Curve.Points, 8, 1.26,   0.0, atHold);
  end;
  Result[19].Zones[1] := DefaultInstrumentZoneRecipe;
  with Result[19].Zones[1] do
  begin
    MinimumVelocity := 95;
    MaximumVelocity := 127;
    Source.Kind := iskUnison;
    Source.Unison.Shape := wsSaw;
    Source.Unison.Voices := 5;
    Source.Unison.DetuneCents := 13.0;
    Source.Unison.StereoSpread := 0.80;
    Voice.Gain := 0.28;
    Voice.FilterModel := vfmSvf;
    Voice.SvfKind := svfLowPass;
    Voice.CutoffHz := 4400;
    Voice.BiquadQ := 1.52;
    Voice.VelocityCutoffAmount := 0.55;
    Voice.KeyTrackAmount := 0.45;
    Voice.Envelope.AttackSeconds := 0.048;
    Voice.Envelope.DecaySeconds := 0.30;
    Voice.Envelope.SustainLevel := 0.88;
    Voice.Envelope.ReleaseSeconds := 0.34;
    SetLength(Controls, 1);
    Controls[0].Target := ictPitchCents;
    Controls[0].Curve := DefaultInstrumentCurve;
    Controls[0].Curve.Kind := ickPoints;
    SetLength(Controls[0].Curve.Points, 9);
    SetPoint(Controls[0].Curve.Points, 0, 0.00,   0.0, atHold);
    SetPoint(Controls[0].Curve.Points, 1, 0.16,   0.0, atLinear);
    SetPoint(Controls[0].Curve.Points, 2, 0.30,  12.0, atLinear);
    SetPoint(Controls[0].Curve.Points, 3, 0.44, -10.0, atLinear);
    SetPoint(Controls[0].Curve.Points, 4, 0.58,  12.0, atLinear);
    SetPoint(Controls[0].Curve.Points, 5, 0.72, -10.0, atLinear);
    SetPoint(Controls[0].Curve.Points, 6, 0.86,  11.0, atLinear);
    SetPoint(Controls[0].Curve.Points, 7, 1.02,  -9.0, atLinear);
    SetPoint(Controls[0].Curve.Points, 8, 1.20,   0.0, atHold);
  end;
  Result[19].Zones[2] := DefaultInstrumentZoneRecipe;
  with Result[19].Zones[2] do
  begin
    { Warm woody violin/viola soundbox body formant resonance (~460 Hz) }
    MinimumVelocity := 1;
    MaximumVelocity := 127;
    Source.Kind := iskUnison;
    Source.Unison.Shape := wsSaw;
    Source.Unison.Voices := 2;
    Source.Unison.DetuneCents := 9.0;
    Source.Unison.StereoSpread := 0.45;
    Voice.Gain := 0.12;
    Voice.FilterModel := vfmBiquad;
    Voice.BiquadKind := bkBandPass;
    Voice.CutoffHz := 460;
    Voice.BiquadQ := 2.0;
    Voice.VelocityCutoffAmount := 0.25;
    Voice.KeyTrackAmount := 0.15;
    Voice.Envelope.AttackSeconds := 0.085;
    Voice.Envelope.DecaySeconds := 0.35;
    Voice.Envelope.SustainLevel := 0.85;
    Voice.Envelope.ReleaseSeconds := 0.34;
  end;
  // 20: Bowed Cello / Contrabass (Warm woody low-register acoustic string bass + body box)
  Result[20] := NewRecipe('cello-bass', 'Bowed cello bass');
  SetLength(Result[20].Zones, 2);
  Result[20].Zones[0] := DefaultInstrumentZoneRecipe;
  with Result[20].Zones[0] do
  begin
    Source.Kind := iskUnison;
    Source.Unison.Shape := wsSaw;
    Source.Unison.Voices := 3;
    Source.Unison.DetuneCents := 8.5;
    Source.Unison.StereoSpread := 0.38;
    Voice.Gain := 0.34;
    Voice.FilterModel := vfmSvf;
    Voice.SvfKind := svfLowPass;
    Voice.CutoffHz := 1400;
    Voice.BiquadQ := 1.32;
    Voice.VelocityCutoffAmount := 0.55;
    Voice.KeyTrackAmount := 0.45;
    Voice.Envelope.AttackSeconds := 0.055;
    Voice.Envelope.DecaySeconds := 0.40;
    Voice.Envelope.SustainLevel := 0.84;
    Voice.Envelope.ReleaseSeconds := 0.30;
  end;
  Result[20].Zones[1] := DefaultInstrumentZoneRecipe;
  with Result[20].Zones[1] do
  begin
    { Warm woody cello soundbox formant resonance (~210 Hz) }
    Source.Kind := iskUnison;
    Source.Unison.Shape := wsSaw;
    Source.Unison.Voices := 2;
    Source.Unison.DetuneCents := 7.0;
    Source.Unison.StereoSpread := 0.28;
    Voice.Gain := 0.14;
    Voice.FilterModel := vfmBiquad;
    Voice.BiquadKind := bkBandPass;
    Voice.CutoffHz := 210;
    Voice.BiquadQ := 1.85;
    Voice.VelocityCutoffAmount := 0.25;
    Voice.KeyTrackAmount := 0.15;
    Voice.Envelope.AttackSeconds := 0.060;
    Voice.Envelope.DecaySeconds := 0.40;
    Voice.Envelope.SustainLevel := 0.82;
    Voice.Envelope.ReleaseSeconds := 0.30;
  end;
  // 21: Warm Orchestral Horn / Brass (Lip-swell resonant ladder brass/woodwind voice)
  Result[21] := NewRecipe('warm-brass', 'Warm orchestral brass');
  with Result[21].Zones[0] do
  begin
    Source.Kind := iskUnison;
    Source.Unison.Shape := wsSaw;
    Source.Unison.Voices := 3;
    Source.Unison.DetuneCents := 7.0;
    Source.Unison.StereoSpread := 0.44;
    Voice.Gain := 0.32;
    Voice.FilterModel := vfmLadder;
    Voice.CutoffHz := 2600;
    Voice.BiquadQ := 1.75;
    Voice.LadderDrive := 1.45;
    Voice.VelocityCutoffAmount := 0.60;
    Voice.KeyTrackAmount := 0.45;
    Voice.Envelope.AttackSeconds := 0.042;
    Voice.Envelope.DecaySeconds := 0.35;
    Voice.Envelope.SustainLevel := 0.80;
    Voice.Envelope.ReleaseSeconds := 0.24;
    SetLength(Controls, 1);
    Controls[0].Target := ictCutoffHz;
    Controls[0].Curve := DefaultInstrumentCurve;
    Controls[0].Curve.Kind := ickPoints;
    SetLength(Controls[0].Curve.Points, 3);
    SetPoint(Controls[0].Curve.Points, 0, 0.00,  950.0, atExponential);
    SetPoint(Controls[0].Curve.Points, 1, 0.11, 3800.0, atExponential);
    SetPoint(Controls[0].Curve.Points, 2, 0.42, 2400.0, atHold);
  end;

  { Assign canonical Category, MixClass, and Roles metadata for preserved 0..21 recipes }
  Result[0].Category  := icBass;            Result[0].MixClass  := imcElectronicSynth; Result[0].Roles  := [irBass];
  Result[1].Category  := icElectronicSynth; Result[1].MixClass  := imcElectronicSynth; Result[1].Roles  := [irLead];
  Result[2].Category  := icElectronicSynth; Result[2].MixClass  := imcElectronicSynth; Result[2].Roles  := [irPercussive];
  Result[3].Category  := icKeysOrgan;       Result[3].MixClass  := imcElectricClean;   Result[3].Roles  := [irHarmony, irLead];
  Result[4].Category  := icElectronicSynth; Result[4].MixClass  := imcAmbientPad;      Result[4].Roles  := [irHarmony];
  Result[5].Category  := icMalletTunedPerc; Result[5].MixClass  := imcElectronicSynth; Result[5].Roles  := [irHarmony, irLead];
  Result[6].Category  := icKeysOrgan;       Result[6].MixClass  := imcElectricClean;   Result[6].Roles  := [irHarmony, irLead];
  Result[7].Category  := icElectronicSynth; Result[7].MixClass  := imcAmbientPad;      Result[7].Roles  := [irHarmony];
  Result[8].Category  := icBass;            Result[8].MixClass  := imcElectronicSynth; Result[8].Roles  := [irBass];
  Result[9].Category  := icElectronicSynth; Result[9].MixClass  := imcAmbientPad;      Result[9].Roles  := [irHarmony];
  Result[10].Category := icGuitarPlucked;   Result[10].MixClass := imcAcousticNatural; Result[10].Roles := [irHarmony, irLead];
  Result[11].Category := icKeysOrgan;       Result[11].MixClass := imcElectricClean;   Result[11].Roles := [irHarmony, irLead];
  Result[12].Category := icElectronicSynth; Result[12].MixClass := imcElectronicSynth; Result[12].Roles := [irBass, irLead];
  Result[13].Category := icKeysOrgan;       Result[13].MixClass := imcElectricClean;   Result[13].Roles := [irHarmony, irLead];
  Result[14].Category := icBass;            Result[14].MixClass := imcElectricDriven;  Result[14].Roles := [irBass];
  Result[15].Category := icGuitarPlucked;   Result[15].MixClass := imcElectricDriven;  Result[15].Roles := [irHarmony, irLead];
  Result[16].Category := icGuitarPlucked;   Result[16].MixClass := imcElectricDriven;  Result[16].Roles := [irLead, irHarmony];
  Result[17].Category := icGuitarPlucked;   Result[17].MixClass := imcElectricClean;   Result[17].Roles := [irHarmony, irLead];
  Result[18].Category := icKeysOrgan;       Result[18].MixClass := imcAcousticNatural; Result[18].Roles := [irBass, irHarmony, irLead];
  Result[19].Category := icBowedStrings;    Result[19].MixClass := imcAcousticNatural; Result[19].Roles := [irHarmony, irLead];
  Result[20].Category := icBass;            Result[20].MixClass := imcAcousticNatural; Result[20].Roles := [irBass];
  Result[21].Category := icBrass;           Result[21].MixClass := imcAcousticNatural; Result[21].Roles := [irHarmony, irLead];

  { Append comprehensive acoustic, orchestral, jazz, folk, woodwind, brass, mallet,
    world/indigenous, Japanese, Americas/cultural, vocal/choir, and synth catalog }
  AppendAcousticCatalogRecipes(Result);
  AppendWorldCatalogRecipes(Result);
  if AVersion >= 1 then
    ApplyExpressiveSynthRecipesV1(Result);
end;

function BuiltInInstrumentRecipes: TInstrumentRecipes;
begin
  Result := BuiltInInstrumentRecipesForVersion(DefaultInstrumentExpressionVersion);
end;

function BuiltInInstrumentRecipesByCategory(const ACategory: TInstrumentCategory): TInstrumentRecipes;
var
  LAll: TInstrumentRecipes;
  I, LCount: Integer;
begin
  Result := nil;
  LAll := BuiltInInstrumentRecipes;
  LCount := 0;
  for I := 0 to High(LAll) do
    if LAll[I].Category = ACategory then
      Inc(LCount);
  SetLength(Result, LCount);
  LCount := 0;
  for I := 0 to High(LAll) do
    if LAll[I].Category = ACategory then
    begin
      Result[LCount] := CopyInstrumentRecipe(LAll[I]);
      Inc(LCount);
    end;
end;

function FindInstrumentRecipe(const ARecipes: TInstrumentRecipes;
  const AId: TScalarText): TInstrumentRecipe;
var I, LFound: Integer;
begin
  LFound := -1;
  for I := 0 to High(ARecipes) do
    if CompareScalarText(ARecipes[I].Id, AId, 256) = 0 then
    begin
      if LFound >= 0 then raise EAudio.Create('Instrument recipe identity is ambiguous');
      LFound := I;
    end;
  if LFound < 0 then raise EAudio.Create('Instrument recipe is not in this catalog');
  Result := CopyInstrumentRecipe(ARecipes[LFound]);
end;

end.
