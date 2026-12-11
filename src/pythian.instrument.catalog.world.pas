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
unit pythian.instrument.catalog.world;

{$mode delphi}
{$H+}

interface

uses
  pythian.instrument.recipe;

{ Appends curated Indigenous, Americas, Japanese, Asian, Middle Eastern,
  African, Vocal/Choir, and extra Synth recipes to ARecipes. }
procedure AppendWorldCatalogRecipes(var ARecipes: TInstrumentRecipes);

implementation

uses
  pythian.text,
  pythian.oscillator,
  pythian.synth,
  pythian.svf,
  pythian.biquad,
  pythian.automation,
  pythian.source.karplus,
  pythian.source.unison,
  pythian.source.wind,
  pythian.source.modal;

const
  CWorldOrigin = 'Authored Pythian world & vocal recipe; pure-Pascal physical/hybrid DSP';

procedure AddRecipe(var ARecipes: TInstrumentRecipes; const ARecipe: TInstrumentRecipe);
var
  LAt: Integer;
begin
  LAt := Length(ARecipes);
  SetLength(ARecipes, LAt + 1);
  ARecipes[LAt] := ARecipe;
end;

function InitRecipe(const AId, ACaption: TScalarText;
  const ACategory: TInstrumentCategory; const AMixClass: TInstrumentMixClass;
  const ARoles: TInstrumentRoles; const AZoneCount: Integer = 1): TInstrumentRecipe;
var
  I: Integer;
begin
  Result := Default(TInstrumentRecipe);
  Result.Id := AId;
  Result.Caption := ACaption;
  Result.Origin := CWorldOrigin;
  Result.Category := ACategory;
  Result.MixClass := AMixClass;
  Result.Roles := ARoles;
  SetLength(Result.Zones, AZoneCount);
  for I := 0 to AZoneCount - 1 do
  begin
    Result.Zones[I] := DefaultInstrumentZoneRecipe;
    Result.Zones[I].MinimumKey := 0;
    Result.Zones[I].MaximumKey := 127;
    Result.Zones[I].MinimumVelocity := 1;
    Result.Zones[I].MaximumVelocity := 127;
  end;
end;

procedure SetPt(var APoints: TInstrumentCurvePoints; const AIdx: Integer;
  const ASec, AVal: Double; const ATrans: TAutomationTransition);
begin
  APoints[AIdx].Seconds := ASec;
  APoints[AIdx].Value := AVal;
  APoints[AIdx].Transition := ATrans;
end;

function MakeWorldWind(const AId, ACaption: TScalarText;
  const ACategory: TInstrumentCategory; const ARoles: TInstrumentRoles;
  const AExc: TWindExcitationKind;
  const ABreath, AChiff, AHard, AOddEven: Double;
  const AF1, AF2, AF3, AFQ, AFMix: Double;
  const AVibHz, AVibCents, AVibDelay: Double;
  const AGain, ACutoffHz, AQ, AAtt, ADec, ASus, ARel: Double;
  const AFModHz: Double = 0.0; const AFModDepth: Double = 0.0): TInstrumentRecipe;
begin
  Result := InitRecipe(AId, ACaption, ACategory, imcAcousticNatural, ARoles, 1);
  with Result.Zones[0] do
  begin
    Source.Kind := iskWind;
    Source.Wind.Excitation := AExc;
    Source.Wind.BreathNoise := ABreath;
    Source.Wind.ChiffAmount := AChiff;
    Source.Wind.ReedHardness := AHard;
    Source.Wind.OddEvenBalance := AOddEven;
    Source.Wind.Formant1Hz := AF1;
    Source.Wind.Formant2Hz := AF2;
    Source.Wind.Formant3Hz := AF3;
    Source.Wind.FormantQ := AFQ;
    Source.Wind.FormantMix := AFMix;
    Source.Wind.FormantModHz := AFModHz;
    Source.Wind.FormantModDepth := AFModDepth;
    Source.Wind.VibratoHz := AVibHz;
    Source.Wind.VibratoCents := AVibCents;
    Source.Wind.VibratoDelaySec := AVibDelay;
    Voice.Gain := AGain;
    Voice.FilterModel := vfmSvf;
    Voice.SvfKind := svfLowPass;
    Voice.CutoffHz := ACutoffHz;
    Voice.BiquadQ := AQ;
    Voice.VelocityCutoffAmount := 0.42;
    Voice.KeyTrackAmount := 0.42;
    Voice.Envelope.AttackSeconds := AAtt;
    Voice.Envelope.DecaySeconds := ADec;
    Voice.Envelope.SustainLevel := ASus;
    Voice.Envelope.ReleaseSeconds := ARel;
  end;
end;

function MakeWorldModal(const AId, ACaption: TScalarText;
  const ARoles: TInstrumentRoles; const AProfile: TModalProfile;
  const AHard, AStrike, ADecaySec, AHighDamp, AInharm: Double;
  const ADropCents, ADropSec, ATremHz, ATremDepth, ASpread: Double;
  const AGain, ACutoffHz, ARelSec: Double): TInstrumentRecipe;
begin
  Result := InitRecipe(AId, ACaption, icWorldIndigenous, imcAcousticNatural, ARoles, 1);
  with Result.Zones[0] do
  begin
    Source.Kind := iskModal;
    Source.Modal.Profile := AProfile;
    Source.Modal.MalletHardness := AHard;
    Source.Modal.StrikeNoise := AStrike;
    Source.Modal.DecaySeconds := ADecaySec;
    Source.Modal.HighDamping := AHighDamp;
    Source.Modal.Inharmonicity := AInharm;
    Source.Modal.PitchDropCents := ADropCents;
    Source.Modal.PitchDropSec := ADropSec;
    Source.Modal.TremoloHz := ATremHz;
    Source.Modal.TremoloDepth := ATremDepth;
    Source.Modal.StereoSpread := ASpread;
    Voice.Gain := AGain;
    Voice.FilterModel := vfmSvf;
    Voice.SvfKind := svfLowPass;
    Voice.CutoffHz := ACutoffHz;
    Voice.BiquadQ := 0.85;
    Voice.VelocityCutoffAmount := 0.40;
    Voice.KeyTrackAmount := 0.35;
    Voice.Envelope.AttackSeconds := 0.001;
    Voice.Envelope.DecaySeconds := ADecaySec;
    Voice.Envelope.SustainLevel := 0.72;
    Voice.Envelope.ReleaseSeconds := ARelSec;
  end;
end;

procedure AppendWorldCatalogRecipes(var ARecipes: TInstrumentRecipes);
var
  R: TInstrumentRecipe;
  I: Integer;
begin
  { ====================== AMERICAS & CULTURAL GEMS (+6) ====================== }
  { Native American Cedar Courtyard Flute }
  AddRecipe(ARecipes, MakeWorldWind(
    'cedar-flute', 'Native American cedar flute',
    icWorldIndigenous, [irLead, irHarmony],
    wekAirJet, 0.28, 0.44, 0.24, 0.48,
    580, 1420, 2650, 3.0, 0.46,
    4.8, 16.0, 0.22,
    0.36, 4600, 0.85, 0.042, 0.26, 0.88, 0.28));

  { Andean Notched Quena Flute }
  AddRecipe(ARecipes, MakeWorldWind(
    'quena', 'Andean notched quena flute',
    icWorldIndigenous, [irLead],
    wekAirJet, 0.34, 0.54, 0.36, 0.34,
    720, 1780, 3400, 3.2, 0.48,
    5.4, 20.0, 0.18,
    0.34, 5800, 0.90, 0.030, 0.22, 0.86, 0.24));

  { Andean Siku / Zampoña Panpipes }
  AddRecipe(ARecipes, MakeWorldWind(
    'panpipes', 'Andean panpipes (zampona)',
    icWorldIndigenous, [irLead, irHarmony],
    wekAirJet, 0.44, 0.68, 0.20, 0.62,
    680, 1650, 3100, 2.8, 0.42,
    4.6, 10.0, 0.24,
    0.35, 5200, 0.85, 0.026, 0.24, 0.84, 0.26));

  { Afro-Brazilian Berimbau (struck single-string bow + sweeping cabaca gourd) }
  R := InitRecipe('berimbau', 'Afro-Brazilian berimbau',
    icWorldIndigenous, imcAcousticNatural, [irBass, irHarmony, irPercussive], 2);
  with R.Zones[0] do
  begin
    Source.Kind := iskKarplus;
    Source.Karplus.Decay := 0.994;
    Source.Karplus.Brightness := 0.74;
    Source.Karplus.PluckPosition := 0.13;
    Source.Karplus.SustainSeconds := 1.35;
    Source.Karplus.PickAttack := 0.68;
    Voice.Gain := 0.28;
    Voice.FilterModel := vfmSvf;
    Voice.SvfKind := svfLowPass;
    Voice.CutoffHz := 5200;
    Voice.BiquadQ := 1.25;
    Voice.Envelope.AttackSeconds := 0.002;
    Voice.Envelope.DecaySeconds := 0.48;
    Voice.Envelope.SustainLevel := 0.52;
    Voice.Envelope.ReleaseSeconds := 0.24;
  end;
  with R.Zones[1] do
  begin
    { Open/closed gourd cabaca sweeping wah formant + metallic caxixi shimmer }
    Source.Kind := iskWind;
    Source.Wind.Excitation := wekDoubleReed;
    Source.Wind.BreathNoise := 0.16;
    Source.Wind.ChiffAmount := 0.24;
    Source.Wind.ReedHardness := 0.62;
    Source.Wind.OddEvenBalance := 0.52;
    Source.Wind.Formant1Hz := 460;
    Source.Wind.Formant2Hz := 1420;
    Source.Wind.Formant3Hz := 2850;
    Source.Wind.FormantQ := 6.8;
    Source.Wind.FormantMix := 0.90;
    Source.Wind.FormantModHz := 0.0;
    Source.Wind.FormantModDepth := 0.56;
    Source.Wind.VibratoHz := 0.0;
    Source.Wind.VibratoCents := 0.0;
    Voice.Gain := 0.22;
    Voice.FilterModel := vfmSvf;
    Voice.SvfKind := svfLowPass;
    Voice.CutoffHz := 4400;
    Voice.Envelope.AttackSeconds := 0.004;
    Voice.Envelope.DecaySeconds := 0.42;
    Voice.Envelope.SustainLevel := 0.28;
    Voice.Envelope.ReleaseSeconds := 0.22;
  end;
  AddRecipe(ARecipes, R);

  { Jaw Harp / Mouth Harp / Guimbarde (twanging metallic tongue + sweeping mouth vowel!) }
  R := InitRecipe('jaw-harp', 'Jaw harp (mouth harp)',
    icWorldIndigenous, imcAcousticNatural, [irBass, irLead, irPercussive], 2);
  with R.Zones[0] do
  begin
    Source.Kind := iskModal;
    Source.Modal.Profile := mpTineLamella;
    Source.Modal.MalletHardness := 0.88;
    Source.Modal.StrikeNoise := 0.36;
    Source.Modal.DecaySeconds := 1.15;
    Source.Modal.HighDamping := 0.22;
    Source.Modal.Inharmonicity := 0.04;
    Source.Modal.TremoloHz := 7.2;
    Source.Modal.TremoloDepth := 0.24;
    Source.Modal.StereoSpread := 0.26;
    Voice.Gain := 0.24;
    Voice.FilterModel := vfmSvf;
    Voice.SvfKind := svfLowPass;
    Voice.CutoffHz := 5800;
    Voice.BiquadQ := 1.30;
    Voice.Envelope.AttackSeconds := 0.001;
    Voice.Envelope.DecaySeconds := 0.65;
    Voice.Envelope.SustainLevel := 0.45;
    Voice.Envelope.ReleaseSeconds := 0.18;
  end;
  with R.Zones[1] do
  begin
    { Mouth-cavity high-Q sweeping vowel formant ("boiiing-wah!") }
    Source.Kind := iskWind;
    Source.Wind.Excitation := wekDoubleReed;
    Source.Wind.BreathNoise := 0.10;
    Source.Wind.ChiffAmount := 0.28;
    Source.Wind.ReedHardness := 0.82;
    Source.Wind.OddEvenBalance := 0.42;
    Source.Wind.Formant1Hz := 420;
    Source.Wind.Formant2Hz := 1680;
    Source.Wind.Formant3Hz := 3150;
    Source.Wind.FormantQ := 9.8;
    Source.Wind.FormantMix := 0.94;
    Source.Wind.FormantModHz := 0.0;
    Source.Wind.FormantModDepth := 0.64;
    Source.Wind.VibratoHz := 0.0;
    Source.Wind.VibratoCents := 0.0;
    Voice.Gain := 0.28;
    Voice.FilterModel := vfmSvf;
    Voice.SvfKind := svfLowPass;
    Voice.CutoffHz := 6200;
    Voice.Envelope.AttackSeconds := 0.002;
    Voice.Envelope.DecaySeconds := 0.55;
    Voice.Envelope.SustainLevel := 0.30;
    Voice.Envelope.ReleaseSeconds := 0.16;
  end;
  AddRecipe(ARecipes, R);

  { Kazoo (Hummed buzzing wax-paper mirliton membrane!) }
  AddRecipe(ARecipes, MakeWorldWind(
    'kazoo', 'Kazoo (mirliton buzz)',
    icWorldIndigenous, [irLead, irHarmony],
    wekVocalFormant, 0.18, 0.24, 0.84, 0.90,
    780, 1920, 3450, 5.4, 0.88,
    5.8, 24.0, 0.08,
    0.34, 5800, 1.15, 0.016, 0.18, 0.88, 0.14,
    4.2, 0.15));

  { ====================== OCEANIA (+1) ====================== }
  { Australian Eucalyptus Didgeridoo (deep lip-buzz drone + rhythmic throat formant sweep) }
  R := InitRecipe('didgeridoo', 'Australian didgeridoo',
    icWorldIndigenous, imcAcousticNatural, [irBass, irHarmony], 2);
  with R.Zones[0] do
  begin
    Source.Kind := iskWind;
    Source.Wind.Excitation := wekLipBrass;
    Source.Wind.BreathNoise := 0.24;
    Source.Wind.ChiffAmount := 0.22;
    Source.Wind.ReedHardness := 0.78;
    Source.Wind.OddEvenBalance := 0.62;
    Source.Wind.Formant1Hz := 240;
    Source.Wind.Formant2Hz := 1120;
    Source.Wind.Formant3Hz := 2480;
    Source.Wind.FormantQ := 7.2;
    Source.Wind.FormantMix := 0.86;
    Source.Wind.FormantModHz := 2.3;
    Source.Wind.FormantModDepth := 0.56;
    Source.Wind.VibratoHz := 0.0;
    Source.Wind.VibratoCents := 0.0;
    Voice.Gain := 0.34;
    Voice.FilterModel := vfmSvf;
    Voice.SvfKind := svfLowPass;
    Voice.CutoffHz := 3400;
    Voice.BiquadQ := 1.25;
    Voice.Envelope.AttackSeconds := 0.045;
    Voice.Envelope.DecaySeconds := 0.28;
    Voice.Envelope.SustainLevel := 0.92;
    Voice.Envelope.ReleaseSeconds := 0.32;
  end;
  with R.Zones[1] do
  begin
    { Warm hollow eucalyptus fundamental body reinforcement }
    Source.Kind := iskAdditive;
    SetLength(Source.Partials, 3);
    Source.Partials[0].Ratio := 1.0; Source.Partials[0].Gain := 0.82;
    Source.Partials[1].Ratio := 2.0; Source.Partials[1].Gain := 0.28;
    Source.Partials[2].Ratio := 3.0; Source.Partials[2].Gain := 0.16;
    Voice.Gain := 0.16;
    Voice.FilterModel := vfmSvf;
    Voice.SvfKind := svfLowPass;
    Voice.CutoffHz := 640;
    Voice.BiquadQ := 1.15;
    Voice.Envelope.AttackSeconds := 0.050;
    Voice.Envelope.DecaySeconds := 0.28;
    Voice.Envelope.SustainLevel := 0.90;
    Voice.Envelope.ReleaseSeconds := 0.30;
  end;
  AddRecipe(ARecipes, R);

  { ====================== JAPANESE TRADITIONAL (+7) ====================== }
  { Zen Bamboo Shakuhachi }
  AddRecipe(ARecipes, MakeWorldWind(
    'shakuhachi', 'Japanese shakuhachi bamboo flute',
    icWorldIndigenous, [irLead],
    wekAirJet, 0.46, 0.74, 0.38, 0.42,
    640, 1720, 3350, 3.4, 0.50,
    4.2, 26.0, 0.22,
    0.36, 5600, 0.90, 0.055, 0.30, 0.86, 0.32));

  { Japanese Bright Festival Shinobue Bamboo Flute }
  AddRecipe(ARecipes, MakeWorldWind(
    'shinobue', 'Japanese shinobue festival flute',
    icWorldIndigenous, [irLead],
    wekAirJet, 0.24, 0.56, 0.54, 0.26,
    1050, 2550, 4800, 3.2, 0.44,
    5.8, 18.0, 0.16,
    0.33, 7800, 0.95, 0.024, 0.18, 0.88, 0.20));

  { Japanese Gagaku Sho (Ethreal Free-Reed Bamboo Mouth Organ Cluster) }
  R := InitRecipe('sho', 'Japanese gagaku sho mouth organ',
    icWorldIndigenous, imcAmbientPad, [irHarmony, irLead], 2);
  with R.Zones[0] do
  begin
    Source.Kind := iskAdditive;
    { Iconic shimmering aitake fifth/octave free-reed partial aura }
    SetLength(Source.Partials, 7);
    Source.Partials[0].Ratio := 1.000; Source.Partials[0].Gain := 0.72;
    Source.Partials[1].Ratio := 1.498; Source.Partials[1].Gain := 0.52; { Fifth }
    Source.Partials[2].Ratio := 2.000; Source.Partials[2].Gain := 0.48; { Octave }
    Source.Partials[3].Ratio := 2.245; Source.Partials[3].Gain := 0.26; { 9th shimmer }
    Source.Partials[4].Ratio := 3.000; Source.Partials[4].Gain := 0.28;
    Source.Partials[5].Ratio := 4.000; Source.Partials[5].Gain := 0.18;
    Source.Partials[6].Ratio := 5.000; Source.Partials[6].Gain := 0.10;
    Voice.Gain := 0.22;
    Voice.Pan := -0.18;
    Voice.FilterModel := vfmSvf;
    Voice.SvfKind := svfLowPass;
    Voice.CutoffHz := 5400;
    Voice.BiquadQ := 0.90;
    Voice.Envelope.AttackSeconds := 0.36;
    Voice.Envelope.DecaySeconds := 0.45;
    Voice.Envelope.SustainLevel := 0.94;
    Voice.Envelope.ReleaseSeconds := 0.68;
  end;
  with R.Zones[1] do
  begin
    { Silky free-reed bamboo pipe breath layer }
    Source.Kind := iskWind;
    Source.Wind.Excitation := wekSingleReed;
    Source.Wind.BreathNoise := 0.24;
    Source.Wind.ChiffAmount := 0.18;
    Source.Wind.ReedHardness := 0.48;
    Source.Wind.OddEvenBalance := 0.44;
    Source.Wind.Formant1Hz := 820;
    Source.Wind.Formant2Hz := 2150;
    Source.Wind.Formant3Hz := 3900;
    Source.Wind.FormantQ := 3.8;
    Source.Wind.FormantMix := 0.66;
    Source.Wind.VibratoHz := 0.0;
    Source.Wind.VibratoCents := 0.0;
    Voice.Gain := 0.18;
    Voice.Pan := 0.18;
    Voice.FilterModel := vfmSvf;
    Voice.SvfKind := svfLowPass;
    Voice.CutoffHz := 4800;
    Voice.Envelope.AttackSeconds := 0.38;
    Voice.Envelope.DecaySeconds := 0.45;
    Voice.Envelope.SustainLevel := 0.90;
    Voice.Envelope.ReleaseSeconds := 0.65;
  end;
  AddRecipe(ARecipes, R);

  { Japanese Gagaku Hichiriki (Intense Expressive Double-Reed Bamboo Oboe) }
  R := MakeWorldWind(
    'hichiriki', 'Japanese gagaku hichiriki reed',
    icWorldIndigenous, [irLead],
    wekDoubleReed, 0.16, 0.36, 0.82, 0.58,
    920, 2180, 3700, 4.8, 0.78,
    5.0, 28.0, 0.20,
    0.34, 5400, 1.05, 0.048, 0.24, 0.88, 0.26);
  { Expressive enbai downward-to-center microtonal pitch scoop at attack }
  SetLength(R.Zones[0].Controls, 1);
  R.Zones[0].Controls[0].Target := ictPitchCents;
  R.Zones[0].Controls[0].Curve := DefaultInstrumentCurve;
  R.Zones[0].Controls[0].Curve.Kind := ickPoints;
  SetLength(R.Zones[0].Controls[0].Curve.Points, 2);
  SetPt(R.Zones[0].Controls[0].Curve.Points, 0, 0.00, -65.0, atLinear);
  SetPt(R.Zones[0].Controls[0].Curve.Points, 1, 0.11, 0.0, atHold);
  AddRecipe(ARecipes, R);

  { Japanese 13-String Koto Zither }
  R := InitRecipe('koto', 'Japanese 13-string koto',
    icWorldIndigenous, imcAcousticNatural, [irHarmony, irLead], 2);
  with R.Zones[0] do
  begin
    Source.Kind := iskKarplus;
    Source.Karplus.Decay := 0.996;
    Source.Karplus.Brightness := 0.76;
    Source.Karplus.PluckPosition := 0.20;
    Source.Karplus.SustainSeconds := 3.20;
    Source.Karplus.PickAttack := 0.56;
    Voice.Gain := 0.32;
    Voice.FilterModel := vfmSvf;
    Voice.SvfKind := svfLowPass;
    Voice.CutoffHz := 6200;
    Voice.BiquadQ := 0.95;
    Voice.Envelope.AttackSeconds := 0.002;
    Voice.Envelope.DecaySeconds := 0.72;
    Voice.Envelope.SustainLevel := 0.76;
    Voice.Envelope.ReleaseSeconds := 0.44;
    { Subtle silk-bridge pluck settle }
    SetLength(Controls, 1);
    Controls[0].Target := ictPitchCents;
    Controls[0].Curve := DefaultInstrumentCurve;
    Controls[0].Curve.Kind := ickPoints;
    SetLength(Controls[0].Curve.Points, 2);
    SetPt(Controls[0].Curve.Points, 0, 0.00, 18.0, atLinear);
    SetPt(Controls[0].Curve.Points, 1, 0.045, 0.0, atHold);
  end;
  with R.Zones[1] do
  begin
    { Hollow paulownia-wood 380 Hz soundbox body }
    Source.Kind := iskKarplus;
    Source.Karplus.Decay := 0.994;
    Source.Karplus.Brightness := 0.54;
    Source.Karplus.PluckPosition := 0.26;
    Source.Karplus.SustainSeconds := 2.20;
    Voice.Gain := 0.14;
    Voice.FilterModel := vfmBiquad;
    Voice.BiquadKind := bkBandPass;
    Voice.CutoffHz := 380;
    Voice.BiquadQ := 2.2;
    Voice.Envelope.AttackSeconds := 0.003;
    Voice.Envelope.DecaySeconds := 0.55;
    Voice.Envelope.SustainLevel := 0.72;
    Voice.Envelope.ReleaseSeconds := 0.36;
  end;
  AddRecipe(ARecipes, R);

  { Japanese Percussive Skin-Body Shamisen }
  R := InitRecipe('shamisen', 'Japanese shamisen lute',
    icWorldIndigenous, imcAcousticNatural, [irHarmony, irLead], 2);
  with R.Zones[0] do
  begin
    Source.Kind := iskKarplus;
    Source.Karplus.Decay := 0.993;
    Source.Karplus.Brightness := 0.84;
    Source.Karplus.PluckPosition := 0.12;
    Source.Karplus.SustainSeconds := 1.35;
    Source.Karplus.PickAttack := 0.86;
    Voice.Gain := 0.30;
    Voice.FilterModel := vfmSvf;
    Voice.SvfKind := svfLowPass;
    Voice.CutoffHz := 6800;
    Voice.BiquadQ := 1.05;
    Voice.Envelope.AttackSeconds := 0.001;
    Voice.Envelope.DecaySeconds := 0.42;
    Voice.Envelope.SustainLevel := 0.65;
    Voice.Envelope.ReleaseSeconds := 0.20;
  end;
  with R.Zones[1] do
  begin
    { Taut skin-head bachi slap + subtle sawari buzz }
    Source.Kind := iskModal;
    Source.Modal.Profile := mpMembrane;
    Source.Modal.MalletHardness := 0.72;
    Source.Modal.StrikeNoise := 0.52;
    Source.Modal.DecaySeconds := 0.24;
    Source.Modal.HighDamping := 0.58;
    Source.Modal.PitchDropCents := 85.0;
    Source.Modal.PitchDropSec := 0.025;
    Voice.Gain := 0.15;
    Voice.FilterModel := vfmSvf;
    Voice.SvfKind := svfLowPass;
    Voice.CutoffHz := 4200;
    Voice.Envelope.AttackSeconds := 0.001;
    Voice.Envelope.DecaySeconds := 0.18;
    Voice.Envelope.SustainLevel := 0.0;
    Voice.Envelope.ReleaseSeconds := 0.08;
  end;
  AddRecipe(ARecipes, R);

  { Japanese Biwa (Short-Necked Lute with pronounced buzzing Sawari overtones) }
  R := InitRecipe('biwa', 'Japanese biwa (sawari lute)',
    icWorldIndigenous, imcAcousticNatural, [irHarmony, irLead], 2);
  with R.Zones[0] do
  begin
    Source.Kind := iskKarplus;
    Source.Karplus.Decay := 0.995;
    Source.Karplus.Brightness := 0.68;
    Source.Karplus.PluckPosition := 0.14;
    Source.Karplus.SustainSeconds := 2.40;
    Source.Karplus.PickAttack := 0.72;
    Voice.Gain := 0.28;
    Voice.FilterModel := vfmSvf;
    Voice.SvfKind := svfLowPass;
    Voice.CutoffHz := 5400;
    Voice.BiquadQ := 1.05;
    Voice.Envelope.AttackSeconds := 0.002;
    Voice.Envelope.DecaySeconds := 0.65;
    Voice.Envelope.SustainLevel := 0.72;
    Voice.Envelope.ReleaseSeconds := 0.32;
  end;
  with R.Zones[1] do
  begin
    { Buzzing sawari fret sympathetic shimmer }
    Source.Kind := iskModal;
    Source.Modal.Profile := mpJawariBuzz;
    Source.Modal.MalletHardness := 0.76;
    Source.Modal.StrikeNoise := 0.22;
    Source.Modal.DecaySeconds := 1.95;
    Source.Modal.HighDamping := 0.34;
    Source.Modal.Inharmonicity := 0.03;
    Source.Modal.StereoSpread := 0.38;
    Voice.Gain := 0.18;
    Voice.FilterModel := vfmBiquad;
    Voice.BiquadKind := bkBandPass;
    Voice.CutoffHz := 1650;
    Voice.BiquadQ := 1.45;
    Voice.Envelope.AttackSeconds := 0.006;
    Voice.Envelope.DecaySeconds := 0.85;
    Voice.Envelope.SustainLevel := 0.58;
    Voice.Envelope.ReleaseSeconds := 0.34;
  end;
  AddRecipe(ARecipes, R);

  { ====================== CHINA, SOUTH ASIA, MIDDLE EAST, AFRICA & SE ASIA (+11) ====================== }
  { Chinese Expressive Bowed Erhu }
  R := MakeWorldWind(
    'erhu', 'Chinese bowed erhu fiddle',
    icWorldIndigenous, [irLead],
    wekVocalFormant, 0.20, 0.22, 0.58, 0.26,
    620, 1780, 3450, 4.4, 0.78,
    5.6, 32.0, 0.16,
    0.34, 6200, 1.00, 0.055, 0.26, 0.88, 0.26);
  SetLength(R.Zones[0].Controls, 1);
  R.Zones[0].Controls[0].Target := ictPitchCents;
  R.Zones[0].Controls[0].Curve := DefaultInstrumentCurve;
  R.Zones[0].Controls[0].Curve.Kind := ickPoints;
  SetLength(R.Zones[0].Controls[0].Curve.Points, 2);
  SetPt(R.Zones[0].Controls[0].Curve.Points, 0, 0.00, -45.0, atLinear);
  SetPt(R.Zones[0].Controls[0].Curve.Points, 1, 0.09, 0.0, atHold);
  AddRecipe(ARecipes, R);

  { Indian Sitar with Sympathetic Jawari Bridge Shimmer }
  R := InitRecipe('sitar', 'Indian sitar (jawari)',
    icWorldIndigenous, imcAcousticNatural, [irLead, irHarmony], 2);
  with R.Zones[0] do
  begin
    Source.Kind := iskKarplus;
    Source.Karplus.Decay := 0.996;
    Source.Karplus.Brightness := 0.82;
    Source.Karplus.PluckPosition := 0.11;
    Source.Karplus.SustainSeconds := 3.10;
    Source.Karplus.PickAttack := 0.52;
    Voice.Gain := 0.26;
    Voice.FilterModel := vfmSvf;
    Voice.SvfKind := svfLowPass;
    Voice.CutoffHz := 6800;
    Voice.BiquadQ := 1.15;
    Voice.Envelope.AttackSeconds := 0.002;
    Voice.Envelope.DecaySeconds := 0.82;
    Voice.Envelope.SustainLevel := 0.78;
    Voice.Envelope.ReleaseSeconds := 0.48;
  end;
  with R.Zones[1] do
  begin
    Source.Kind := iskModal;
    Source.Modal.Profile := mpJawariBuzz;
    Source.Modal.MalletHardness := 0.82;
    Source.Modal.StrikeNoise := 0.16;
    Source.Modal.DecaySeconds := 2.85;
    Source.Modal.HighDamping := 0.26;
    Source.Modal.Inharmonicity := 0.02;
    Source.Modal.StereoSpread := 0.54;
    Voice.Gain := 0.20;
    Voice.FilterModel := vfmBiquad;
    Voice.BiquadKind := bkBandPass;
    Voice.CutoffHz := 2250;
    Voice.BiquadQ := 1.35;
    Voice.Envelope.AttackSeconds := 0.012;
    Voice.Envelope.DecaySeconds := 1.20;
    Voice.Envelope.SustainLevel := 0.65;
    Voice.Envelope.ReleaseSeconds := 0.52;
  end;
  AddRecipe(ARecipes, R);

  { Indian Mellow Bamboo Bansuri Flute }
  AddRecipe(ARecipes, MakeWorldWind(
    'bansuri', 'Indian bamboo bansuri flute',
    icWorldIndigenous, [irLead],
    wekAirJet, 0.32, 0.40, 0.24, 0.38,
    540, 1380, 2600, 2.8, 0.44,
    4.6, 18.0, 0.24,
    0.35, 4400, 0.85, 0.048, 0.28, 0.88, 0.30));

  { Tuned Indian Tabla Dayan/Bayan }
  AddRecipe(ARecipes, MakeWorldModal(
    'tabla-pitched', 'Indian tuned tabla',
    [irBass, irPercussive],
    mpMembrane, 0.68, 0.38, 1.15, 0.45, -0.02,
    190.0, 0.085, 0.0, 0.0, 0.28,
    0.40, 4200, 0.28));

  { Arabic / Persian Fretless Oud Lute }
  R := InitRecipe('oud', 'Arabic / Persian oud lute',
    icWorldIndigenous, imcAcousticNatural, [irHarmony, irLead], 2);
  with R.Zones[0] do
  begin
    Source.Kind := iskKarplus;
    Source.Karplus.Decay := 0.995;
    Source.Karplus.Brightness := 0.46;
    Source.Karplus.PluckPosition := 0.26;
    Source.Karplus.SustainSeconds := 2.15;
    Source.Karplus.PickAttack := 0.36;
    Voice.Gain := 0.32;
    Voice.FilterModel := vfmSvf;
    Voice.SvfKind := svfLowPass;
    Voice.CutoffHz := 4100;
    Voice.BiquadQ := 0.90;
    Voice.Envelope.AttackSeconds := 0.002;
    Voice.Envelope.DecaySeconds := 0.55;
    Voice.Envelope.SustainLevel := 0.78;
    Voice.Envelope.ReleaseSeconds := 0.32;
  end;
  with R.Zones[1] do
  begin
    Source.Kind := iskKarplus;
    Source.Karplus.Decay := 0.994;
    Source.Karplus.Brightness := 0.38;
    Source.Karplus.PluckPosition := 0.30;
    Source.Karplus.SustainSeconds := 1.60;
    Voice.Gain := 0.15;
    Voice.FilterModel := vfmBiquad;
    Voice.BiquadKind := bkBandPass;
    Voice.CutoffHz := 255;
    Voice.BiquadQ := 1.95;
    Voice.Envelope.AttackSeconds := 0.003;
    Voice.Envelope.DecaySeconds := 0.45;
    Voice.Envelope.SustainLevel := 0.74;
    Voice.Envelope.ReleaseSeconds := 0.28;
  end;
  AddRecipe(ARecipes, R);

  { Armenian Warm Apricot-Wood Duduk }
  AddRecipe(ARecipes, MakeWorldWind(
    'duduk', 'Armenian apricot-wood duduk',
    icWorldIndigenous, [irLead, irHarmony],
    wekDoubleReed, 0.22, 0.22, 0.36, 0.62,
    520, 1320, 2450, 3.8, 0.72,
    4.8, 22.0, 0.24,
    0.36, 3200, 0.90, 0.068, 0.30, 0.88, 0.34));

  { African Thumb Piano / Kalimba / Mbira }
  AddRecipe(ARecipes, MakeWorldModal(
    'kalimba', 'African kalimba (mbira)',
    [irHarmony, irLead],
    mpTineLamella, 0.52, 0.34, 1.65, 0.58, 0.0,
    0.0, 0.04, 0.0, 0.0, 0.42,
    0.36, 5400, 0.38));

  { West African 21-String Kora Bridge-Harp }
  R := InitRecipe('kora', 'West African kora harp-lute',
    icWorldIndigenous, imcAcousticNatural, [irHarmony, irLead], 2);
  with R.Zones[0] do
  begin
    Source.Kind := iskKarplus;
    Source.Karplus.Decay := 0.996;
    Source.Karplus.Brightness := 0.62;
    Source.Karplus.PluckPosition := 0.30;
    Source.Karplus.SustainSeconds := 2.65;
    Source.Karplus.PickAttack := 0.34;
    Voice.Gain := 0.32;
    Voice.FilterModel := vfmSvf;
    Voice.SvfKind := svfLowPass;
    Voice.CutoffHz := 5200;
    Voice.BiquadQ := 0.85;
    Voice.Envelope.AttackSeconds := 0.002;
    Voice.Envelope.DecaySeconds := 0.62;
    Voice.Envelope.SustainLevel := 0.78;
    Voice.Envelope.ReleaseSeconds := 0.38;
  end;
  with R.Zones[1] do
  begin
    { Warm calabash gourd resonator body }
    Source.Kind := iskKarplus;
    Source.Karplus.Decay := 0.994;
    Source.Karplus.Brightness := 0.46;
    Source.Karplus.PluckPosition := 0.34;
    Source.Karplus.SustainSeconds := 1.85;
    Voice.Gain := 0.14;
    Voice.FilterModel := vfmBiquad;
    Voice.BiquadKind := bkBandPass;
    Voice.CutoffHz := 295;
    Voice.BiquadQ := 2.1;
    Voice.Envelope.AttackSeconds := 0.003;
    Voice.Envelope.DecaySeconds := 0.48;
    Voice.Envelope.SustainLevel := 0.72;
    Voice.Envelope.ReleaseSeconds := 0.32;
  end;
  AddRecipe(ARecipes, R);

  { West African Gourd-Resonated Balafon }
  AddRecipe(ARecipes, MakeWorldModal(
    'balafon', 'West African balafon',
    [irHarmony, irLead],
    mpWoodBar, 0.62, 0.36, 1.10, 0.60, 0.05,
    0.0, 0.04, 0.0, 0.0, 0.46,
    0.38, 5400, 0.28));

  { Indonesian Paired-Detune Bronze Gamelan Metallophone }
  AddRecipe(ARecipes, MakeWorldModal(
    'gamelan-metallophone', 'Indonesian gamelan bronze',
    [irHarmony, irLead],
    mpGamelanBell, 0.72, 0.26, 3.60, 0.24, 0.04,
    0.0, 0.04, 0.0, 0.0, 0.75,
    0.34, 7800, 0.72));

  { Acoustic Hang / Handpan Drum }
  AddRecipe(ARecipes, MakeWorldModal(
    'handpan', 'Acoustic handpan (hang)',
    [irHarmony, irLead],
    mpHandpan, 0.38, 0.24, 3.40, 0.36, 0.0,
    0.0, 0.04, 0.0, 0.0, 0.62,
    0.36, 5200, 0.68));

  { ====================== VOCAL & CHOIR (+3) ====================== }
  { Mixed Concert Choir "Aah" }
  R := InitRecipe('choir-aah', 'Mixed concert choir (Aah)',
    icVocalChoir, imcAmbientPad, [irHarmony, irLead], 2);
  for I := 0 to 1 do
  begin
    with R.Zones[I] do
    begin
      Source.Kind := iskWind;
      Source.Wind.Excitation := wekVocalFormant;
      Source.Wind.BreathNoise := 0.22;
      Source.Wind.ChiffAmount := 0.14;
      Source.Wind.ReedHardness := 0.38;
      Source.Wind.OddEvenBalance := 0.18;
      Source.Wind.Formant1Hz := 720;
      Source.Wind.Formant2Hz := 1180;
      Source.Wind.Formant3Hz := 2650;
      Source.Wind.FormantQ := 5.6;
      Source.Wind.FormantMix := 0.90;
      Source.Wind.VibratoHz := 4.9 + 0.5 * I;
      Source.Wind.VibratoCents := 16.0;
      Source.Wind.VibratoDelaySec := 0.24;
      Voice.Gain := 0.22;
      Voice.Pan := -0.34 + 0.68 * I;
      Voice.FilterModel := vfmSvf;
      Voice.SvfKind := svfLowPass;
      Voice.CutoffHz := 4600;
      Voice.BiquadQ := 0.80;
      Voice.Envelope.AttackSeconds := 0.20;
      Voice.Envelope.DecaySeconds := 0.35;
      Voice.Envelope.SustainLevel := 0.90;
      Voice.Envelope.ReleaseSeconds := 0.55;
      if I = 1 then
      begin
        SetLength(Controls, 1);
        Controls[0].Target := ictPitchCents;
        Controls[0].Curve := DefaultInstrumentCurve;
        Controls[0].Curve.Kind := ickPoints;
        SetLength(Controls[0].Curve.Points, 1);
        SetPt(Controls[0].Curve.Points, 0, 0.0, 11.0, atHold);
      end;
    end;
  end;
  AddRecipe(ARecipes, R);

  { Ethereal Soft Vocal Pad "Ooh" }
  R := InitRecipe('choir-ooh', 'Ethereal soft choir (Ooh)',
    icVocalChoir, imcAmbientPad, [irHarmony, irLead], 2);
  for I := 0 to 1 do
  begin
    with R.Zones[I] do
    begin
      Source.Kind := iskWind;
      Source.Wind.Excitation := wekVocalFormant;
      Source.Wind.BreathNoise := 0.26;
      Source.Wind.ChiffAmount := 0.12;
      Source.Wind.ReedHardness := 0.24;
      Source.Wind.OddEvenBalance := 0.16;
      Source.Wind.Formant1Hz := 340;
      Source.Wind.Formant2Hz := 760;
      Source.Wind.Formant3Hz := 2350;
      Source.Wind.FormantQ := 5.8;
      Source.Wind.FormantMix := 0.92;
      Source.Wind.VibratoHz := 4.6 + 0.4 * I;
      Source.Wind.VibratoCents := 14.0;
      Source.Wind.VibratoDelaySec := 0.28;
      Voice.Gain := 0.23;
      Voice.Pan := -0.38 + 0.76 * I;
      Voice.FilterModel := vfmSvf;
      Voice.SvfKind := svfLowPass;
      Voice.CutoffHz := 3400;
      Voice.BiquadQ := 0.80;
      Voice.Envelope.AttackSeconds := 0.28;
      Voice.Envelope.DecaySeconds := 0.42;
      Voice.Envelope.SustainLevel := 0.90;
      Voice.Envelope.ReleaseSeconds := 0.68;
      if I = 1 then
      begin
        SetLength(Controls, 1);
        Controls[0].Target := ictPitchCents;
        Controls[0].Curve := DefaultInstrumentCurve;
        Controls[0].Curve.Kind := ickPoints;
        SetLength(Controls[0].Curve.Points, 1);
        SetPt(Controls[0].Curve.Points, 0, 0.0, -10.0, atHold);
      end;
    end;
  end;
  AddRecipe(ARecipes, R);

  { Resonant Harmonic Overtone / Throat Singing Chant }
  AddRecipe(ARecipes, MakeWorldWind(
    'overtone-chant', 'Harmonic throat-singing chant',
    icVocalChoir, [irBass, irHarmony],
    wekVocalFormant, 0.14, 0.10, 0.74, 0.34,
    260, 1420, 2850, 12.5, 0.92,
    0.0, 0.0, 0.0,
    0.36, 4600, 1.05, 0.18, 0.35, 0.94, 0.52,
    0.45, 0.48));

  { Warm Singing Guide Vocal ("Ooh" formant) for dedicated Vocal Track auditioning }
  AddRecipe(ARecipes, MakeWorldWind(
    'vocal-guide-ooh', 'Guide vocal (warm Ooh)',
    icVocalChoir, [irLead, irHarmony],
    wekVocalFormant, 0.18, 0.14, 0.52, 0.24,
    380, 920, 2600, 4.2, 0.84,
    5.3, 14.0, 0.22,
    0.38, 4200, 0.95, 0.055, 0.24, 0.88, 0.32,
    0.35, 0.30));

  { Expressive Open Guide Vocal ("Aah" formant) for clear lyric/melody phrasing }
  AddRecipe(ARecipes, MakeWorldWind(
    'vocal-guide-aah', 'Guide vocal (open Aah)',
    icVocalChoir, [irLead, irHarmony],
    wekVocalFormant, 0.22, 0.16, 0.62, 0.28,
    690, 1280, 2750, 3.8, 0.80,
    5.5, 16.0, 0.20,
    0.36, 4800, 0.92, 0.048, 0.22, 0.86, 0.30,
    0.38, 0.32));

  { ====================== ELECTRONIC & SYNTH (+2) ====================== }
  { Classic 80s Polysynth Brass }
  R := InitRecipe('synth-brass', 'Classic analog synth brass',
    icElectronicSynth, imcElectronicSynth, [irHarmony, irLead], 1);
  with R.Zones[0] do
  begin
    Source.Kind := iskUnison;
    Source.Unison.Shape := wsSaw;
    Source.Unison.Voices := 5;
    Source.Unison.DetuneCents := 16.0;
    Source.Unison.StereoSpread := 0.64;
    Voice.Gain := 0.30;
    Voice.FilterModel := vfmLadder;
    Voice.CutoffHz := 2200;
    Voice.BiquadQ := 1.65;
    Voice.LadderDrive := 1.45;
    Voice.VelocityCutoffAmount := 0.55;
    Voice.Envelope.AttackSeconds := 0.035;
    Voice.Envelope.DecaySeconds := 0.38;
    Voice.Envelope.SustainLevel := 0.76;
    Voice.Envelope.ReleaseSeconds := 0.28;
    SetLength(Controls, 1);
    Controls[0].Target := ictCutoffHz;
    Controls[0].Curve := DefaultInstrumentCurve;
    Controls[0].Curve.Kind := ickPoints;
    SetLength(Controls[0].Curve.Points, 3);
    SetPt(Controls[0].Curve.Points, 0, 0.00, 720, atExponential);
    SetPt(Controls[0].Curve.Points, 1, 0.14, 4200, atExponential);
    SetPt(Controls[0].Curve.Points, 2, 0.48, 2100, atHold);
  end;
  AddRecipe(ARecipes, R);

  { Shimmering Crystalline Ambient Glass Pad }
  R := InitRecipe('glass-pad', 'Crystalline glass ambient pad',
    icElectronicSynth, imcAmbientPad, [irHarmony, irLead], 2);
  with R.Zones[0] do
  begin
    Source.Kind := iskUnison;
    Source.Unison.Shape := wsTriangle;
    Source.Unison.Voices := 5;
    Source.Unison.DetuneCents := 14.0;
    Source.Unison.StereoSpread := 0.85;
    Voice.Gain := 0.22;
    Voice.FilterModel := vfmSvf;
    Voice.SvfKind := svfLowPass;
    Voice.CutoffHz := 4200;
    Voice.BiquadQ := 0.85;
    Voice.Envelope.AttackSeconds := 0.28;
    Voice.Envelope.DecaySeconds := 0.55;
    Voice.Envelope.SustainLevel := 0.84;
    Voice.Envelope.ReleaseSeconds := 0.85;
  end;
  with R.Zones[1] do
  begin
    Source.Kind := iskModal;
    Source.Modal.Profile := mpHandpan;
    Source.Modal.MalletHardness := 0.48;
    Source.Modal.StrikeNoise := 0.08;
    Source.Modal.DecaySeconds := 3.60;
    Source.Modal.HighDamping := 0.25;
    Source.Modal.StereoSpread := 0.82;
    Voice.Gain := 0.18;
    Voice.FilterModel := vfmSvf;
    Voice.SvfKind := svfLowPass;
    Voice.CutoffHz := 6800;
    Voice.Envelope.AttackSeconds := 0.060;
    Voice.Envelope.DecaySeconds := 1.40;
    Voice.Envelope.SustainLevel := 0.62;
    Voice.Envelope.ReleaseSeconds := 0.90;
  end;
  AddRecipe(ARecipes, R);

  { Bright Analog Synth Pluck (2-zone: detuned PolyBLEP saw pluck + crisp PM Presence shimmer)
    [OBS-CW-06] Gain & sustain calibrated to match synth-brass / soft-lead mix levels cleanly. }
  R := InitRecipe('synth-pluck', 'Bright analog synth pluck',
    icElectronicSynth, imcElectronicSynth, [irLead, irHarmony], 2);
  with R.Zones[0] do
  begin
    Source.Kind := iskUnison;
    Source.Unison.Shape := wsSaw;
    Source.Unison.Voices := 3;
    Source.Unison.DetuneCents := 11.0;
    Source.Unison.StereoSpread := 0.58;
    Voice.Gain := 0.46;
    Voice.FilterModel := vfmLadder;
    Voice.CutoffHz := 2900;
    Voice.BiquadQ := 1.35;
    Voice.LadderDrive := 1.20;
    Voice.VelocityCutoffAmount := 0.58;
    Voice.KeyTrackAmount := 0.48;
    Voice.Envelope.AttackSeconds := 0.004;
    Voice.Envelope.DecaySeconds := 0.28;
    Voice.Envelope.SustainLevel := 0.44;
    Voice.Envelope.ReleaseSeconds := 0.34;
    SetLength(Controls, 1);
    Controls[0].Target := ictCutoffHz;
    Controls[0].Curve := DefaultInstrumentCurve;
    Controls[0].Curve.Kind := ickPoints;
    SetLength(Controls[0].Curve.Points, 2);
    SetPt(Controls[0].Curve.Points, 0, 0.00, 5600, atExponential);
    SetPt(Controls[0].Curve.Points, 1, 0.20, 1950, atHold);
  end;
  with R.Zones[1] do
  begin
    Source.Kind := iskPm;
    Source.ModulatorRatio := 2.0;
    Source.ModulationDepth := 1.05;
    Voice.Gain := 0.28;
    Voice.FilterModel := vfmSvf;
    Voice.SvfKind := svfLowPass;
    Voice.CutoffHz := 5800;
    Voice.BiquadQ := 0.90;
    Voice.VelocityCutoffAmount := 0.48;
    Voice.KeyTrackAmount := 0.40;
    Voice.Envelope.AttackSeconds := 0.002;
    Voice.Envelope.DecaySeconds := 0.14;
    Voice.Envelope.SustainLevel := 0.08;
    Voice.Envelope.ReleaseSeconds := 0.14;
  end;
  AddRecipe(ARecipes, R);
end;

end.
