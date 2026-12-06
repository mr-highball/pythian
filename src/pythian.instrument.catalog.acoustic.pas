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
unit pythian.instrument.catalog.acoustic;

{$mode delphi}
{$H+}

interface

uses
  pythian.instrument.recipe;

{ Appends curated acoustic, orchestral, jazz, folk, woodwind, brass, and
  mallet/tuned-percussion recipes to ARecipes. }
procedure AppendAcousticCatalogRecipes(var ARecipes: TInstrumentRecipes);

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
  CAcousticOrigin = 'Authored Pythian core instrument recipe; pure-Pascal physical/hybrid DSP';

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
  Result.Origin := CAcousticOrigin;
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

function MakeWindRecipe(const AId, ACaption: TScalarText;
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
    Voice.VelocityCutoffAmount := 0.45;
    Voice.KeyTrackAmount := 0.45;
    Voice.Envelope.AttackSeconds := AAtt;
    Voice.Envelope.DecaySeconds := ADec;
    Voice.Envelope.SustainLevel := ASus;
    Voice.Envelope.ReleaseSeconds := ARel;
  end;
end;

function MakeModalRecipe(const AId, ACaption: TScalarText;
  const ACategory: TInstrumentCategory; const ARoles: TInstrumentRoles;
  const AProfile: TModalProfile;
  const AHard, AStrike, ADecaySec, AHighDamp, AInharm: Double;
  const ADropCents, ADropSec, ATremHz, ATremDepth, ASpread: Double;
  const AGain, ACutoffHz, ARelSec: Double): TInstrumentRecipe;
begin
  Result := InitRecipe(AId, ACaption, ACategory, imcAcousticNatural, ARoles, 1);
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
    Voice.BiquadQ := 0.80;
    Voice.VelocityCutoffAmount := 0.42;
    Voice.KeyTrackAmount := 0.35;
    Voice.Envelope.AttackSeconds := 0.001;
    Voice.Envelope.DecaySeconds := ADecaySec;
    Voice.Envelope.SustainLevel := 0.72;
    Voice.Envelope.ReleaseSeconds := ARelSec;
  end;
end;

procedure AddBodyPluckRecipe(var ARecipes: TInstrumentRecipes;
  const AId, ACaption: TScalarText;
  const ACategory: TInstrumentCategory; const AMixClass: TInstrumentMixClass;
  const ARoles: TInstrumentRoles;
  const ADecay, ABright, APluck, ASusSec, ADrive, APick: Double;
  const AGain, ACutoffHz, ARelSec: Double;
  const ABodyHz: Double = 0.0; const ABodyGain: Double = 0.0; const ABodyQ: Double = 2.0);
var
  R: TInstrumentRecipe;
begin
  if (ABodyHz > 20.0) and (ABodyGain > 0.0) then
    R := InitRecipe(AId, ACaption, ACategory, AMixClass, ARoles, 2)
  else
    R := InitRecipe(AId, ACaption, ACategory, AMixClass, ARoles, 1);

  with R.Zones[0] do
  begin
    Source.Kind := iskKarplus;
    Source.Karplus.Decay := ADecay;
    Source.Karplus.Brightness := ABright;
    Source.Karplus.PluckPosition := APluck;
    Source.Karplus.SustainSeconds := ASusSec;
    Source.Karplus.BodyDrive := ADrive;
    Source.Karplus.PickAttack := APick;
    Voice.Gain := AGain;
    Voice.FilterModel := vfmSvf;
    Voice.SvfKind := svfLowPass;
    Voice.CutoffHz := ACutoffHz;
    Voice.BiquadQ := 0.85;
    Voice.VelocityCutoffAmount := 0.48;
    Voice.KeyTrackAmount := 0.35;
    Voice.Envelope.AttackSeconds := 0.002;
    Voice.Envelope.DecaySeconds := 0.45;
    Voice.Envelope.SustainLevel := 0.86;
    Voice.Envelope.ReleaseSeconds := ARelSec;
  end;

  if Length(R.Zones) > 1 then
  begin
    with R.Zones[1] do
    begin
      Source.Kind := iskKarplus;
      Source.Karplus.Decay := ADecay;
      Source.Karplus.Brightness := ABright * 0.75;
      Source.Karplus.PluckPosition := APluck;
      Source.Karplus.SustainSeconds := ASusSec * 0.72;
      Source.Karplus.BodyDrive := 0.0;
      Source.Karplus.PickAttack := APick * 0.4;
      Voice.Gain := ABodyGain;
      Voice.FilterModel := vfmBiquad;
      Voice.BiquadKind := bkBandPass;
      Voice.CutoffHz := ABodyHz;
      Voice.BiquadQ := ABodyQ;
      Voice.Envelope.AttackSeconds := 0.003;
      Voice.Envelope.DecaySeconds := 0.35;
      Voice.Envelope.SustainLevel := 0.78;
      Voice.Envelope.ReleaseSeconds := ARelSec * 0.85;
    end;
  end;
  AddRecipe(ARecipes, R);
end;

procedure AppendAcousticCatalogRecipes(var ARecipes: TInstrumentRecipes);
var
  R: TInstrumentRecipe;
  I: Integer;
begin
  { ====================== BASS (+5) ====================== }
  AddBodyPluckRecipe(ARecipes, 'upright-bass', 'Upright acoustic double bass',
    icBass, imcAcousticNatural, [irBass],
    0.995, 0.22, 0.44, 1.35, 0.0, 0.16,
    0.34, 920, 0.26, 185, 0.14, 1.9);

  AddBodyPluckRecipe(ARecipes, 'fingered-ebass', 'Fingered electric bass',
    icBass, imcElectricClean, [irBass],
    0.996, 0.38, 0.36, 2.10, 0.16, 0.12,
    0.38, 1550, 0.24, 120, 0.10, 1.4);

  { Slap & pop funk electric bass with transient cutoff snap }
  R := InitRecipe('slap-bass', 'Funk slap & pop bass',
    icBass, imcElectricClean, [irBass], 1);
  with R.Zones[0] do
  begin
    Source.Kind := iskKarplus;
    Source.Karplus.Decay := 0.995;
    Source.Karplus.Brightness := 0.78;
    Source.Karplus.PluckPosition := 0.15;
    Source.Karplus.SustainSeconds := 1.45;
    Source.Karplus.BodyDrive := 0.26;
    Source.Karplus.PickAttack := 0.82;
    Voice.Gain := 0.38;
    Voice.FilterModel := vfmSvf;
    Voice.SvfKind := svfLowPass;
    Voice.CutoffHz := 3400;
    Voice.BiquadQ := 1.35;
    Voice.VelocityCutoffAmount := 0.55;
    Voice.Envelope.AttackSeconds := 0.001;
    Voice.Envelope.DecaySeconds := 0.32;
    Voice.Envelope.SustainLevel := 0.76;
    Voice.Envelope.ReleaseSeconds := 0.18;
    SetLength(Controls, 1);
    Controls[0].Target := ictCutoffHz;
    Controls[0].Curve := DefaultInstrumentCurve;
    Controls[0].Curve.Kind := ickPoints;
    SetLength(Controls[0].Curve.Points, 3);
    SetPt(Controls[0].Curve.Points, 0, 0.00, 5200, atExponential);
    SetPt(Controls[0].Curve.Points, 1, 0.09, 1850, atExponential);
    SetPt(Controls[0].Curve.Points, 2, 0.38, 1200, atHold);
  end;
  AddRecipe(ARecipes, R);

  { Punchy 80s / electronic FM bass }
  R := InitRecipe('fm-bass', 'Punchy FM synth bass',
    icBass, imcElectronicSynth, [irBass], 1);
  with R.Zones[0] do
  begin
    Source.Kind := iskFm;
    Source.ModulatorRatio := 1.0;
    Source.ModulationDepth := 195.0;
    Voice.Gain := 0.34;
    Voice.FilterModel := vfmLadder;
    Voice.CutoffHz := 1400;
    Voice.BiquadQ := 1.80;
    Voice.LadderDrive := 1.65;
    Voice.VelocityCutoffAmount := 0.55;
    Voice.Envelope.AttackSeconds := 0.002;
    Voice.Envelope.DecaySeconds := 0.24;
    Voice.Envelope.SustainLevel := 0.58;
    Voice.Envelope.ReleaseSeconds := 0.14;
    SetLength(Controls, 1);
    Controls[0].Target := ictCutoffHz;
    Controls[0].Curve := DefaultInstrumentCurve;
    Controls[0].Curve.Kind := ickPoints;
    SetLength(Controls[0].Curve.Points, 3);
    SetPt(Controls[0].Curve.Points, 0, 0.00, 3400, atExponential);
    SetPt(Controls[0].Curve.Points, 1, 0.10, 950, atExponential);
    SetPt(Controls[0].Curve.Points, 2, 0.35, 620, atHold);
  end;
  AddRecipe(ARecipes, R);

  { Mexican Mariachi Guitarrón (deep vaulted-back acoustic bass) }
  AddBodyPluckRecipe(ARecipes, 'guitarron', 'Mariachi guitarron bass',
    icBass, imcAcousticNatural, [irBass],
    0.995, 0.30, 0.42, 1.60, 0.0, 0.40,
    0.34, 1180, 0.28, 148, 0.16, 1.85);

  { ====================== KEYS & ORGANS (+6) ====================== }
  { Intimate felt upright piano }
  R := InitRecipe('upright-piano', 'Felt upright piano',
    icKeysOrgan, imcAcousticNatural, [irBass, irHarmony, irLead], 2);
  with R.Zones[0] do
  begin
    Source.Kind := iskAdditive;
    SetLength(Source.Partials, 8);
    Source.Partials[0].Ratio := 1.000; Source.Partials[0].Gain := 0.92;
    Source.Partials[1].Ratio := 2.001; Source.Partials[1].Gain := 0.52;
    Source.Partials[2].Ratio := 3.004; Source.Partials[2].Gain := 0.28;
    Source.Partials[3].Ratio := 4.009; Source.Partials[3].Gain := 0.16;
    Source.Partials[4].Ratio := 5.018; Source.Partials[4].Gain := 0.09;
    Source.Partials[5].Ratio := 6.030; Source.Partials[5].Gain := 0.05;
    Source.Partials[6].Ratio := 7.046; Source.Partials[6].Gain := 0.03;
    Source.Partials[7].Ratio := 8.064; Source.Partials[7].Gain := 0.02;
    Voice.Gain := 0.32;
    Voice.FilterModel := vfmSvf;
    Voice.SvfKind := svfLowPass;
    Voice.CutoffHz := 2200;
    Voice.BiquadQ := 0.85;
    Voice.VelocityCutoffAmount := 0.52;
    Voice.KeyTrackAmount := 0.48;
    Voice.Envelope.AttackSeconds := 0.005;
    Voice.Envelope.DecaySeconds := 1.20;
    Voice.Envelope.SustainLevel := 0.22;
    Voice.Envelope.ReleaseSeconds := 0.38;
    SetLength(Controls, 1);
    Controls[0].Target := ictCutoffHz;
    Controls[0].Curve := DefaultInstrumentCurve;
    Controls[0].Curve.Kind := ickPoints;
    SetLength(Controls[0].Curve.Points, 3);
    SetPt(Controls[0].Curve.Points, 0, 0.00, 3200, atExponential);
    SetPt(Controls[0].Curve.Points, 1, 0.18, 1650, atExponential);
    SetPt(Controls[0].Curve.Points, 2, 1.10, 920, atHold);
  end;
  with R.Zones[1] do
  begin
    { Soft felt hammer knock }
    Source.Kind := iskModal;
    Source.Modal.Profile := mpWoodBar;
    Source.Modal.MalletHardness := 0.20;
    Source.Modal.StrikeNoise := 0.45;
    Source.Modal.DecaySeconds := 0.14;
    Source.Modal.HighDamping := 0.88;
    Voice.Gain := 0.10;
    Voice.FilterModel := vfmSvf;
    Voice.SvfKind := svfLowPass;
    Voice.CutoffHz := 1450;
    Voice.Envelope.AttackSeconds := 0.001;
    Voice.Envelope.DecaySeconds := 0.09;
    Voice.Envelope.SustainLevel := 0.0;
    Voice.Envelope.ReleaseSeconds := 0.06;
  end;
  AddRecipe(ARecipes, R);

  { Baroque plucked harpsichord }
  R := InitRecipe('harpsichord', 'Baroque harpsichord',
    icKeysOrgan, imcAcousticNatural, [irHarmony, irLead], 2);
  with R.Zones[0] do
  begin
    Source.Kind := iskKarplus;
    Source.Karplus.Decay := 0.996;
    Source.Karplus.Brightness := 0.90;
    Source.Karplus.PluckPosition := 0.09;
    Source.Karplus.SustainSeconds := 2.0;
    Source.Karplus.PickAttack := 0.68;
    Voice.Gain := 0.30;
    Voice.FilterModel := vfmSvf;
    Voice.SvfKind := svfLowPass;
    Voice.CutoffHz := 7600;
    Voice.BiquadQ := 1.05;
    Voice.Envelope.AttackSeconds := 0.001;
    Voice.Envelope.DecaySeconds := 0.55;
    Voice.Envelope.SustainLevel := 0.72;
    Voice.Envelope.ReleaseSeconds := 0.16;
  end;
  with R.Zones[1] do
  begin
    { 4-foot octave choir quill sparkle }
    Source.Kind := iskAdditive;
    SetLength(Source.Partials, 5);
    Source.Partials[0].Ratio := 2.0; Source.Partials[0].Gain := 0.45;
    Source.Partials[1].Ratio := 4.0; Source.Partials[1].Gain := 0.32;
    Source.Partials[2].Ratio := 6.0; Source.Partials[2].Gain := 0.22;
    Source.Partials[3].Ratio := 8.0; Source.Partials[3].Gain := 0.14;
    Source.Partials[4].Ratio := 10.0; Source.Partials[4].Gain := 0.09;
    Voice.Gain := 0.11;
    Voice.FilterModel := vfmSvf;
    Voice.SvfKind := svfLowPass;
    Voice.CutoffHz := 8400;
    Voice.Envelope.AttackSeconds := 0.001;
    Voice.Envelope.DecaySeconds := 0.42;
    Voice.Envelope.SustainLevel := 0.18;
    Voice.Envelope.ReleaseSeconds := 0.12;
  end;
  AddRecipe(ARecipes, R);

  { Hammond B3 drawbar tonewheel organ with key-click percussion }
  R := InitRecipe('hammond-organ', 'Hammond B3 tonewheel organ',
    icKeysOrgan, imcElectricClean, [irBass, irHarmony, irLead], 2);
  with R.Zones[0] do
  begin
    Source.Kind := iskAdditive;
    SetLength(Source.Partials, 8);
    Source.Partials[0].Ratio := 0.5; Source.Partials[0].Gain := 0.42; { 16' }
    Source.Partials[1].Ratio := 1.0; Source.Partials[1].Gain := 0.85; { 8' }
    Source.Partials[2].Ratio := 1.5; Source.Partials[2].Gain := 0.48; { 5-1/3' }
    Source.Partials[3].Ratio := 2.0; Source.Partials[3].Gain := 0.62; { 4' }
    Source.Partials[4].Ratio := 3.0; Source.Partials[4].Gain := 0.36; { 2-2/3' }
    Source.Partials[5].Ratio := 4.0; Source.Partials[5].Gain := 0.28; { 2' }
    Source.Partials[6].Ratio := 6.0; Source.Partials[6].Gain := 0.14; { 1-1/3' }
    Source.Partials[7].Ratio := 8.0; Source.Partials[7].Gain := 0.16; { 1' }
    Voice.Gain := 0.30;
    Voice.FilterModel := vfmSvf;
    Voice.SvfKind := svfLowPass;
    Voice.CutoffHz := 4200;
    Voice.BiquadQ := 0.90;
    Voice.Envelope.AttackSeconds := 0.006;
    Voice.Envelope.DecaySeconds := 0.12;
    Voice.Envelope.SustainLevel := 0.94;
    Voice.Envelope.ReleaseSeconds := 0.12;
    { Subtle Leslie rotary pitch/pan motion }
    SetLength(Controls, 2);
    Controls[0].Target := ictPitchCents;
    Controls[0].Curve := DefaultInstrumentCurve;
    Controls[0].Curve.Kind := ickLfo;
    Controls[0].Curve.LfoHz := 5.6;
    Controls[0].Curve.Scale := 9.0;
    Controls[0].Curve.Offset := 0.0;
    Controls[1].Target := ictPan;
    Controls[1].Curve := DefaultInstrumentCurve;
    Controls[1].Curve.Kind := ickLfo;
    Controls[1].Curve.LfoHz := 5.6;
    Controls[1].Curve.LfoPhaseCycles := 0.25;
    Controls[1].Curve.Scale := 0.32;
    Controls[1].Curve.Offset := 0.0;
  end;
  with R.Zones[1] do
  begin
    { Signature B3 3rd-harmonic percussive key-click }
    Source.Kind := iskAdditive;
    SetLength(Source.Partials, 2);
    Source.Partials[0].Ratio := 3.0; Source.Partials[0].Gain := 0.72;
    Source.Partials[1].Ratio := 4.0; Source.Partials[1].Gain := 0.25;
    Voice.Gain := 0.12;
    Voice.FilterModel := vfmSvf;
    Voice.SvfKind := svfLowPass;
    Voice.CutoffHz := 5600;
    Voice.Envelope.AttackSeconds := 0.001;
    Voice.Envelope.DecaySeconds := 0.055;
    Voice.Envelope.SustainLevel := 0.0;
    Voice.Envelope.ReleaseSeconds := 0.05;
  end;
  AddRecipe(ARecipes, R);

  { Cathedral classical pipe organ }
  R := InitRecipe('pipe-organ', 'Cathedral pipe organ',
    icKeysOrgan, imcAcousticNatural, [irBass, irHarmony, irLead], 2);
  with R.Zones[0] do
  begin
    Source.Kind := iskAdditive;
    SetLength(Source.Partials, 9);
    Source.Partials[0].Ratio := 0.5; Source.Partials[0].Gain := 0.50;
    Source.Partials[1].Ratio := 1.0; Source.Partials[1].Gain := 0.86;
    Source.Partials[2].Ratio := 2.0; Source.Partials[2].Gain := 0.68;
    Source.Partials[3].Ratio := 3.0; Source.Partials[3].Gain := 0.44;
    Source.Partials[4].Ratio := 4.0; Source.Partials[4].Gain := 0.38;
    Source.Partials[5].Ratio := 5.0; Source.Partials[5].Gain := 0.20;
    Source.Partials[6].Ratio := 6.0; Source.Partials[6].Gain := 0.22;
    Source.Partials[7].Ratio := 8.0; Source.Partials[7].Gain := 0.18;
    Source.Partials[8].Ratio := 12.0; Source.Partials[8].Gain := 0.09;
    Voice.Gain := 0.28;
    Voice.FilterModel := vfmSvf;
    Voice.SvfKind := svfLowPass;
    Voice.CutoffHz := 5400;
    Voice.BiquadQ := 0.78;
    Voice.Envelope.AttackSeconds := 0.045;
    Voice.Envelope.DecaySeconds := 0.20;
    Voice.Envelope.SustainLevel := 0.96;
    Voice.Envelope.ReleaseSeconds := 0.42;
  end;
  with R.Zones[1] do
  begin
    { Subtle flue pipe wind chiff & reed shimmer }
    Source.Kind := iskWind;
    Source.Wind.Excitation := wekAirJet;
    Source.Wind.BreathNoise := 0.18;
    Source.Wind.ChiffAmount := 0.32;
    Source.Wind.ReedHardness := 0.42;
    Source.Wind.OddEvenBalance := 0.35;
    Source.Wind.Formant1Hz := 620;
    Source.Wind.Formant2Hz := 1850;
    Source.Wind.Formant3Hz := 3400;
    Source.Wind.FormantQ := 2.2;
    Source.Wind.FormantMix := 0.38;
    Source.Wind.VibratoHz := 0.0;
    Source.Wind.VibratoCents := 0.0;
    Voice.Gain := 0.12;
    Voice.FilterModel := vfmSvf;
    Voice.SvfKind := svfLowPass;
    Voice.CutoffHz := 4600;
    Voice.Envelope.AttackSeconds := 0.032;
    Voice.Envelope.DecaySeconds := 0.20;
    Voice.Envelope.SustainLevel := 0.82;
    Voice.Envelope.ReleaseSeconds := 0.36;
  end;
  AddRecipe(ARecipes, R);

  { Funky D6 Clavinet }
  R := InitRecipe('clavinet', 'Funky D6 clavinet',
    icKeysOrgan, imcElectricClean, [irHarmony, irLead], 1);
  with R.Zones[0] do
  begin
    Source.Kind := iskKarplus;
    Source.Karplus.Decay := 0.994;
    Source.Karplus.Brightness := 0.84;
    Source.Karplus.PluckPosition := 0.08;
    Source.Karplus.SustainSeconds := 1.15;
    Source.Karplus.BodyDrive := 0.30;
    Source.Karplus.PickAttack := 0.76;
    Voice.Gain := 0.36;
    Voice.FilterModel := vfmSvf;
    Voice.SvfKind := svfLowPass;
    Voice.CutoffHz := 4800;
    Voice.BiquadQ := 1.45;
    Voice.VelocityCutoffAmount := 0.58;
    Voice.Envelope.AttackSeconds := 0.001;
    Voice.Envelope.DecaySeconds := 0.32;
    Voice.Envelope.SustainLevel := 0.65;
    Voice.Envelope.ReleaseSeconds := 0.10;
  end;
  AddRecipe(ARecipes, R);

  { Folk / Tango / Cajun free-reed musette accordion (dual slightly detuned reeds) }
  R := InitRecipe('accordion', 'Musette folk accordion',
    icKeysOrgan, imcAcousticNatural, [irHarmony, irLead], 2);
  for I := 0 to 1 do
  begin
    with R.Zones[I] do
    begin
      Source.Kind := iskWind;
      Source.Wind.Excitation := wekSingleReed;
      Source.Wind.BreathNoise := 0.12;
      Source.Wind.ChiffAmount := 0.14;
      Source.Wind.ReedHardness := 0.64;
      Source.Wind.OddEvenBalance := 0.36;
      Source.Wind.Formant1Hz := 620;
      Source.Wind.Formant2Hz := 1780;
      Source.Wind.Formant3Hz := 3450;
      Source.Wind.FormantQ := 3.2;
      Source.Wind.FormantMix := 0.58;
      Source.Wind.VibratoHz := 0.0;
      Source.Wind.VibratoCents := 0.0;
      Voice.Gain := 0.21;
      Voice.Pan := -0.18 + 0.36 * I;
      Voice.FilterModel := vfmSvf;
      Voice.SvfKind := svfLowPass;
      Voice.CutoffHz := 4800;
      Voice.BiquadQ := 0.90;
      Voice.VelocityCutoffAmount := 0.42;
      Voice.Envelope.AttackSeconds := 0.036;
      Voice.Envelope.DecaySeconds := 0.18;
      Voice.Envelope.SustainLevel := 0.90;
      Voice.Envelope.ReleaseSeconds := 0.18;
      if I = 1 then
      begin
        { Classic French/folk musette +14 cent wet reed beat }
        SetLength(Controls, 1);
        Controls[0].Target := ictPitchCents;
        Controls[0].Curve := DefaultInstrumentCurve;
        Controls[0].Curve.Kind := ickPoints;
        SetLength(Controls[0].Curve.Points, 1);
        SetPt(Controls[0].Curve.Points, 0, 0.0, 14.0, atHold);
      end;
    end;
  end;
  AddRecipe(ARecipes, R);

  { ====================== GUITARS & PLUCKED (+9) ====================== }
  AddBodyPluckRecipe(ARecipes, 'acoustic-guitar', 'Steel-string acoustic guitar',
    icGuitarPlucked, imcAcousticNatural, [irHarmony, irLead],
    0.996, 0.68, 0.24, 2.75, 0.0, 0.48,
    0.34, 5800, 0.34, 215, 0.13, 1.85);

  AddBodyPluckRecipe(ARecipes, 'nylon-guitar', 'Classical nylon guitar',
    icGuitarPlucked, imcAcousticNatural, [irHarmony, irLead],
    0.996, 0.34, 0.38, 2.25, 0.0, 0.18,
    0.34, 3400, 0.32, 195, 0.15, 1.95);

  AddBodyPluckRecipe(ARecipes, 'jazz-guitar', 'Hollowbody jazz guitar',
    icGuitarPlucked, imcElectricClean, [irHarmony, irLead],
    0.996, 0.32, 0.44, 2.45, 0.14, 0.22,
    0.36, 2050, 0.28, 230, 0.12, 1.6);

  { Orchestral concert pedal harp }
  R := InitRecipe('concert-harp', 'Orchestral concert harp',
    icGuitarPlucked, imcAcousticNatural, [irHarmony, irLead], 2);
  with R.Zones[0] do
  begin
    Source.Kind := iskKarplus;
    Source.Karplus.Decay := 0.997;
    Source.Karplus.Brightness := 0.52;
    Source.Karplus.PluckPosition := 0.40;
    Source.Karplus.SustainSeconds := 4.20;
    Source.Karplus.PickAttack := 0.12;
    Voice.Gain := 0.32;
    Voice.FilterModel := vfmSvf;
    Voice.SvfKind := svfLowPass;
    Voice.CutoffHz := 5200;
    Voice.BiquadQ := 0.80;
    Voice.Envelope.AttackSeconds := 0.004;
    Voice.Envelope.DecaySeconds := 0.90;
    Voice.Envelope.SustainLevel := 0.78;
    Voice.Envelope.ReleaseSeconds := 0.85;
  end;
  with R.Zones[1] do
  begin
    Source.Kind := iskAdditive;
    SetLength(Source.Partials, 3);
    Source.Partials[0].Ratio := 1.0; Source.Partials[0].Gain := 0.55;
    Source.Partials[1].Ratio := 2.0; Source.Partials[1].Gain := 0.38;
    Source.Partials[2].Ratio := 3.0; Source.Partials[2].Gain := 0.16;
    Voice.Gain := 0.10;
    Voice.FilterModel := vfmSvf;
    Voice.SvfKind := svfLowPass;
    Voice.CutoffHz := 4200;
    Voice.Envelope.AttackSeconds := 0.008;
    Voice.Envelope.DecaySeconds := 0.85;
    Voice.Envelope.SustainLevel := 0.16;
    Voice.Envelope.ReleaseSeconds := 0.70;
  end;
  AddRecipe(ARecipes, R);

  { Bluegrass / Appalachian crisp resonator banjo }
  AddBodyPluckRecipe(ARecipes, 'banjo', 'Resonator bluegrass banjo',
    icGuitarPlucked, imcAcousticNatural, [irHarmony, irLead],
    0.991, 0.86, 0.11, 0.88, 0.0, 0.76,
    0.32, 6800, 0.18, 680, 0.15, 2.8);

  { Double-course folk / bluegrass mandolin }
  R := InitRecipe('mandolin', 'Double-course mandolin',
    icGuitarPlucked, imcAcousticNatural, [irHarmony, irLead], 2);
  for I := 0 to 1 do
  begin
    with R.Zones[I] do
    begin
      Source.Kind := iskKarplus;
      Source.Karplus.Decay := 0.994;
      Source.Karplus.Brightness := 0.82;
      Source.Karplus.PluckPosition := 0.15 + 0.03 * I;
      Source.Karplus.SustainSeconds := 1.35;
      Source.Karplus.PickAttack := 0.68;
      Voice.Gain := 0.21;
      Voice.Pan := -0.16 + 0.32 * I;
      Voice.FilterModel := vfmSvf;
      Voice.SvfKind := svfLowPass;
      Voice.CutoffHz := 6600;
      Voice.BiquadQ := 0.95;
      Voice.Envelope.AttackSeconds := 0.001;
      Voice.Envelope.DecaySeconds := 0.40;
      Voice.Envelope.SustainLevel := 0.74;
      Voice.Envelope.ReleaseSeconds := 0.22;
      if I = 1 then
      begin
        SetLength(Controls, 1);
        Controls[0].Target := ictPitchCents;
        Controls[0].Curve := DefaultInstrumentCurve;
        Controls[0].Curve.Kind := ickPoints;
        SetLength(Controls[0].Curve.Points, 1);
        SetPt(Controls[0].Curve.Points, 0, 0.0, 6.5, atHold);
      end;
    end;
  end;
  AddRecipe(ARecipes, R);

  { Andean Charango (sparkling high-register double-course 10-string lute) }
  R := InitRecipe('charango', 'Andean charango',
    icGuitarPlucked, imcAcousticNatural, [irHarmony, irLead], 2);
  with R.Zones[0] do
  begin
    Source.Kind := iskKarplus;
    Source.Karplus.Decay := 0.993;
    Source.Karplus.Brightness := 0.86;
    Source.Karplus.PluckPosition := 0.17;
    Source.Karplus.SustainSeconds := 1.25;
    Source.Karplus.PickAttack := 0.60;
    Voice.Gain := 0.28;
    Voice.Pan := -0.12;
    Voice.FilterModel := vfmSvf;
    Voice.SvfKind := svfLowPass;
    Voice.CutoffHz := 7400;
    Voice.BiquadQ := 1.05;
    Voice.Envelope.AttackSeconds := 0.001;
    Voice.Envelope.DecaySeconds := 0.36;
    Voice.Envelope.SustainLevel := 0.74;
    Voice.Envelope.ReleaseSeconds := 0.22;
  end;
  with R.Zones[1] do
  begin
    Source.Kind := iskKarplus;
    Source.Karplus.Decay := 0.992;
    Source.Karplus.Brightness := 0.78;
    Source.Karplus.PluckPosition := 0.22;
    Source.Karplus.SustainSeconds := 1.05;
    Source.Karplus.PickAttack := 0.42;
    Voice.Gain := 0.16;
    Voice.Pan := 0.14;
    Voice.FilterModel := vfmBiquad;
    Voice.BiquadKind := bkBandPass;
    Voice.CutoffHz := 860;
    Voice.BiquadQ := 2.4;
    Voice.Envelope.AttackSeconds := 0.002;
    Voice.Envelope.DecaySeconds := 0.30;
    Voice.Envelope.SustainLevel := 0.70;
    Voice.Envelope.ReleaseSeconds := 0.18;
    SetLength(Controls, 1);
    Controls[0].Target := ictPitchCents;
    Controls[0].Curve := DefaultInstrumentCurve;
    Controls[0].Curve.Kind := ickPoints;
    SetLength(Controls[0].Curve.Points, 1);
    SetPt(Controls[0].Curve.Points, 0, 0.0, 8.0, atHold);
  end;
  AddRecipe(ARecipes, R);

  { Venezuelan / Puerto Rican Cuatro (lively Latin folk plucked lute) }
  AddBodyPluckRecipe(ARecipes, 'cuatro', 'Latin folk cuatro',
    icGuitarPlucked, imcAcousticNatural, [irHarmony, irLead],
    0.994, 0.58, 0.22, 1.48, 0.0, 0.54,
    0.33, 5200, 0.24, 430, 0.14, 2.1);

  { Appalachian Mountain Dulcimer (sweet shimmering fretted drone zither) }
  R := InitRecipe('appalachian-dulcimer', 'Appalachian mountain dulcimer',
    icGuitarPlucked, imcAcousticNatural, [irHarmony, irLead], 2);
  with R.Zones[0] do
  begin
    Source.Kind := iskKarplus;
    Source.Karplus.Decay := 0.996;
    Source.Karplus.Brightness := 0.74;
    Source.Karplus.PluckPosition := 0.20;
    Source.Karplus.SustainSeconds := 2.85;
    Source.Karplus.PickAttack := 0.44;
    Voice.Gain := 0.30;
    Voice.FilterModel := vfmSvf;
    Voice.SvfKind := svfLowPass;
    Voice.CutoffHz := 5900;
    Voice.BiquadQ := 0.95;
    Voice.Envelope.AttackSeconds := 0.002;
    Voice.Envelope.DecaySeconds := 0.65;
    Voice.Envelope.SustainLevel := 0.80;
    Voice.Envelope.ReleaseSeconds := 0.36;
  end;
  with R.Zones[1] do
  begin
    { Resonant thin-spruce hourglass soundboard resonance }
    Source.Kind := iskKarplus;
    Source.Karplus.Decay := 0.995;
    Source.Karplus.Brightness := 0.58;
    Source.Karplus.PluckPosition := 0.28;
    Source.Karplus.SustainSeconds := 2.10;
    Voice.Gain := 0.14;
    Voice.FilterModel := vfmBiquad;
    Voice.BiquadKind := bkBandPass;
    Voice.CutoffHz := 510;
    Voice.BiquadQ := 2.3;
    Voice.Envelope.AttackSeconds := 0.004;
    Voice.Envelope.DecaySeconds := 0.55;
    Voice.Envelope.SustainLevel := 0.74;
    Voice.Envelope.ReleaseSeconds := 0.30;
    SetLength(Controls, 1);
    Controls[0].Target := ictPitchCents;
    Controls[0].Curve := DefaultInstrumentCurve;
    Controls[0].Curve.Kind := ickPoints;
    SetLength(Controls[0].Curve.Points, 1);
    SetPt(Controls[0].Curve.Points, 0, 0.0, 5.0, atHold);
  end;
  AddRecipe(ARecipes, R);

  { ====================== BOWED STRINGS (+3) ====================== }
  AddRecipe(ARecipes, MakeWindRecipe(
    'solo-violin', 'Classical solo violin',
    icBowedStrings, [irLead, irHarmony],
    wekVocalFormant, 0.15, 0.18, 0.46, 0.22,
    475, 1280, 2820, 3.8, 0.72,
    5.8, 22.0, 0.18,
    0.34, 6200, 0.95, 0.065, 0.28, 0.86, 0.28));

  AddRecipe(ARecipes, MakeWindRecipe(
    'folk-fiddle', 'Celtic / Appalachian folk fiddle',
    icBowedStrings, [irLead],
    wekVocalFormant, 0.26, 0.40, 0.62, 0.28,
    520, 1480, 3250, 3.4, 0.66,
    6.2, 16.0, 0.14,
    0.34, 7200, 1.05, 0.028, 0.22, 0.84, 0.20));

  { Orchestral pizzicato string section }
  R := InitRecipe('pizzicato-strings', 'Orchestral pizzicato strings',
    icBowedStrings, imcAcousticNatural, [irBass, irHarmony, irLead], 2);
  for I := 0 to 1 do
  begin
    with R.Zones[I] do
    begin
      Source.Kind := iskKarplus;
      Source.Karplus.Decay := 0.988;
      Source.Karplus.Brightness := 0.26;
      Source.Karplus.PluckPosition := 0.40 + 0.04 * I;
      Source.Karplus.SustainSeconds := 0.52;
      Source.Karplus.PickAttack := 0.22;
      Voice.Gain := 0.22;
      Voice.Pan := -0.22 + 0.44 * I;
      Voice.FilterModel := vfmSvf;
      Voice.SvfKind := svfLowPass;
      Voice.CutoffHz := 2200;
      Voice.BiquadQ := 0.90;
      Voice.Envelope.AttackSeconds := 0.003;
      Voice.Envelope.DecaySeconds := 0.22;
      Voice.Envelope.SustainLevel := 0.35;
      Voice.Envelope.ReleaseSeconds := 0.16;
      if I = 1 then
      begin
        SetLength(Controls, 1);
        Controls[0].Target := ictPitchCents;
        Controls[0].Curve := DefaultInstrumentCurve;
        Controls[0].Curve.Kind := ickPoints;
        SetLength(Controls[0].Curve.Points, 1);
        SetPt(Controls[0].Curve.Points, 0, 0.0, 9.0, atHold);
      end;
    end;
  end;
  AddRecipe(ARecipes, R);

  { ====================== WOODWINDS & FLUTES (+15) ====================== }
  AddRecipe(ARecipes, MakeWindRecipe(
    'concert-flute', 'Silver concert flute',
    icWoodwindFlute, [irLead, irHarmony],
    wekAirJet, 0.20, 0.38, 0.30, 0.28,
    780, 1950, 3400, 2.6, 0.34,
    5.4, 16.0, 0.20,
    0.34, 6800, 0.85, 0.032, 0.22, 0.88, 0.22));

  AddRecipe(ARecipes, MakeWindRecipe(
    'piccolo', 'Orchestral piccolo',
    icWoodwindFlute, [irLead],
    wekAirJet, 0.24, 0.48, 0.52, 0.20,
    1450, 3100, 5600, 3.0, 0.42,
    6.0, 15.0, 0.16,
    0.30, 9600, 0.90, 0.022, 0.18, 0.86, 0.18));

  AddRecipe(ARecipes, MakeWindRecipe(
    'recorder', 'Baroque wooden recorder',
    icWoodwindFlute, [irLead, irHarmony],
    wekAirJet, 0.14, 0.24, 0.16, 0.56,
    680, 1650, 0, 2.2, 0.30,
    4.6, 8.0, 0.28,
    0.34, 4800, 0.80, 0.024, 0.18, 0.90, 0.16));

  AddRecipe(ARecipes, MakeWindRecipe(
    'ocarina', 'Ceramic vessel ocarina',
    icWoodwindFlute, [irLead],
    wekAirJet, 0.22, 0.30, 0.06, 0.18,
    720, 1420, 0, 3.2, 0.44,
    5.0, 12.0, 0.22,
    0.34, 3400, 0.80, 0.028, 0.20, 0.90, 0.20));

  AddRecipe(ARecipes, MakeWindRecipe(
    'clarinet', 'Woody concert clarinet',
    icWoodwindFlute, [irLead, irHarmony],
    wekSingleReed, 0.10, 0.16, 0.38, 0.88,
    440, 1550, 2900, 3.2, 0.52,
    5.0, 10.0, 0.26,
    0.34, 3800, 0.90, 0.026, 0.20, 0.88, 0.20));

  AddRecipe(ARecipes, MakeWindRecipe(
    'bass-clarinet', 'Velvety bass clarinet',
    icWoodwindFlute, [irBass, irHarmony],
    wekSingleReed, 0.12, 0.18, 0.32, 0.92,
    280, 980, 2100, 3.4, 0.56,
    4.4, 8.0, 0.30,
    0.36, 2200, 0.95, 0.036, 0.24, 0.88, 0.24));

  AddRecipe(ARecipes, MakeWindRecipe(
    'oboe', 'Orchestral double-reed oboe',
    icWoodwindFlute, [irLead, irHarmony],
    wekDoubleReed, 0.10, 0.18, 0.62, 0.65,
    1050, 2750, 4200, 4.4, 0.74,
    5.6, 18.0, 0.22,
    0.34, 5400, 0.95, 0.032, 0.20, 0.88, 0.20));

  AddRecipe(ARecipes, MakeWindRecipe(
    'english-horn', 'English horn (cor anglais)',
    icWoodwindFlute, [irLead, irHarmony],
    wekDoubleReed, 0.12, 0.16, 0.48, 0.58,
    760, 1980, 3150, 3.8, 0.72,
    5.2, 18.0, 0.24,
    0.34, 4200, 0.90, 0.042, 0.24, 0.88, 0.24));

  AddRecipe(ARecipes, MakeWindRecipe(
    'bassoon', 'Orchestral double-reed bassoon',
    icWoodwindFlute, [irBass, irHarmony],
    wekDoubleReed, 0.12, 0.16, 0.54, 0.35,
    450, 1220, 2450, 3.6, 0.68,
    4.8, 12.0, 0.28,
    0.36, 2800, 0.95, 0.038, 0.24, 0.88, 0.24));

  AddRecipe(ARecipes, MakeWindRecipe(
    'soprano-sax', 'Jazz soprano saxophone',
    icWoodwindFlute, [irLead],
    wekSingleReed, 0.14, 0.20, 0.62, 0.24,
    760, 2150, 3800, 3.6, 0.60,
    5.5, 22.0, 0.18,
    0.34, 5600, 1.00, 0.026, 0.22, 0.86, 0.20));

  AddRecipe(ARecipes, MakeWindRecipe(
    'alto-sax', 'Expressive alto saxophone',
    icWoodwindFlute, [irLead, irHarmony],
    wekSingleReed, 0.16, 0.22, 0.56, 0.28,
    560, 1620, 3100, 3.4, 0.58,
    5.3, 20.0, 0.20,
    0.35, 4600, 1.00, 0.028, 0.24, 0.86, 0.22));

  AddRecipe(ARecipes, MakeWindRecipe(
    'tenor-sax', 'Smoky jazz tenor saxophone',
    icWoodwindFlute, [irLead, irHarmony],
    wekSingleReed, 0.26, 0.26, 0.46, 0.34,
    420, 1280, 2550, 3.2, 0.56,
    5.0, 22.0, 0.22,
    0.36, 3600, 0.95, 0.034, 0.26, 0.86, 0.24));

  AddRecipe(ARecipes, MakeWindRecipe(
    'baritone-sax', 'Deep funk baritone saxophone',
    icWoodwindFlute, [irBass, irHarmony],
    wekSingleReed, 0.16, 0.22, 0.72, 0.20,
    310, 960, 2150, 3.4, 0.60,
    4.6, 14.0, 0.24,
    0.38, 2900, 1.05, 0.030, 0.24, 0.88, 0.22));

  AddRecipe(ARecipes, MakeWindRecipe(
    'harmonica', 'Blues diatonic harmonica',
    icWoodwindFlute, [irLead, irHarmony],
    wekDoubleReed, 0.18, 0.24, 0.68, 0.44,
    880, 2350, 4100, 4.0, 0.68,
    5.6, 18.0, 0.14,
    0.34, 5800, 1.05, 0.018, 0.20, 0.88, 0.16,
    3.2, 0.18));

  AddRecipe(ARecipes, MakeWindRecipe(
    'bagpipe-chanter', 'Highland bagpipe chanter',
    icWoodwindFlute, [irLead],
    wekDoubleReed, 0.08, 0.10, 0.84, 0.72,
    1150, 2650, 4400, 4.8, 0.78,
    0.0, 0.0, 0.0,
    0.32, 6200, 1.05, 0.014, 0.10, 0.96, 0.14));

  { ====================== BRASS (+5) ====================== }
  AddRecipe(ARecipes, MakeWindRecipe(
    'french-horn', 'Orchestral French horn',
    icBrass, [irHarmony, irLead],
    wekLipBrass, 0.08, 0.12, 0.34, 0.22,
    380, 1050, 2200, 2.8, 0.56,
    4.6, 10.0, 0.30,
    0.36, 2350, 1.10, 0.052, 0.28, 0.86, 0.28));

  AddRecipe(ARecipes, MakeWindRecipe(
    'jazz-trumpet', 'Bright jazz trumpet',
    icBrass, [irLead],
    wekLipBrass, 0.10, 0.22, 0.74, 0.36,
    760, 1880, 3600, 3.4, 0.58,
    5.4, 18.0, 0.20,
    0.34, 5800, 1.10, 0.022, 0.22, 0.86, 0.18));

  AddRecipe(ARecipes, MakeWindRecipe(
    'muted-trumpet', 'Harmon muted jazz trumpet',
    icBrass, [irLead],
    wekLipBrass, 0.12, 0.18, 0.68, 0.48,
    1180, 2480, 4200, 5.8, 0.86,
    5.2, 16.0, 0.18,
    0.36, 6200, 1.15, 0.020, 0.22, 0.84, 0.18));

  AddRecipe(ARecipes, MakeWindRecipe(
    'trombone', 'Warm brass trombone',
    icBrass, [irBass, irHarmony, irLead],
    wekLipBrass, 0.10, 0.16, 0.56, 0.30,
    460, 1260, 2500, 3.0, 0.56,
    4.8, 12.0, 0.26,
    0.36, 3600, 1.05, 0.036, 0.26, 0.86, 0.22));

  AddRecipe(ARecipes, MakeWindRecipe(
    'tuba', 'Deep orchestral tuba',
    icBrass, [irBass],
    wekLipBrass, 0.08, 0.14, 0.40, 0.20,
    210, 580, 1250, 2.8, 0.54,
    0.0, 0.0, 0.0,
    0.40, 1250, 1.05, 0.048, 0.30, 0.88, 0.26));

  { ====================== MALLETS & TUNED DRUMS (+8) ====================== }
  AddRecipe(ARecipes, MakeModalRecipe(
    'marimba', 'Rosewood concert marimba',
    icMalletTunedPerc, [irHarmony, irLead],
    mpWoodBar, 0.28, 0.22, 1.35, 0.78, 0.0,
    0.0, 0.04, 0.0, 0.0, 0.36,
    0.38, 4200, 0.32));

  AddRecipe(ARecipes, MakeModalRecipe(
    'vibraphone', 'Jazz motor vibraphone',
    icMalletTunedPerc, [irHarmony, irLead],
    mpMetalBar, 0.38, 0.18, 3.40, 0.42, 0.0,
    0.0, 0.04, 5.6, 0.36, 0.52,
    0.36, 5600, 0.65));

  AddRecipe(ARecipes, MakeModalRecipe(
    'celesta', 'Orchestral celesta',
    icMalletTunedPerc, [irHarmony, irLead],
    mpMetalBar, 0.58, 0.24, 1.85, 0.52, 0.04,
    0.0, 0.04, 0.0, 0.0, 0.44,
    0.34, 7200, 0.48));

  AddRecipe(ARecipes, MakeModalRecipe(
    'tubular-bells', 'Orchestral tubular bells',
    icMalletTunedPerc, [irHarmony, irLead],
    mpGamelanBell, 0.78, 0.30, 5.20, 0.28, 0.14,
    0.0, 0.04, 0.0, 0.0, 0.62,
    0.34, 8400, 1.10));

  AddRecipe(ARecipes, MakeModalRecipe(
    'steelpan', 'Caribbean steelpan',
    icMalletTunedPerc, [irHarmony, irLead],
    mpHandpan, 0.76, 0.34, 1.25, 0.30, 0.06,
    0.0, 0.04, 0.0, 0.0, 0.48,
    0.36, 7800, 0.34));

  AddRecipe(ARecipes, MakeModalRecipe(
    'timpani', 'Orchestral timpani',
    icMalletTunedPerc, [irBass, irPercussive],
    mpMembrane, 0.24, 0.20, 2.40, 0.76, -0.04,
    95.0, 0.065, 0.0, 0.0, 0.26,
    0.42, 1800, 0.55));

  AddRecipe(ARecipes, MakeModalRecipe(
    'taiko-pitched', 'Japanese o-daiko pitched drum',
    icMalletTunedPerc, [irBass, irPercussive],
    mpMembrane, 0.46, 0.44, 1.65, 0.62, -0.06,
    165.0, 0.055, 0.0, 0.0, 0.32,
    0.42, 2400, 0.42));

  AddRecipe(ARecipes, MakeModalRecipe(
    'powwow-drum', 'Ceremonial hide frame drum',
    icMalletTunedPerc, [irBass, irPercussive],
    mpMembrane, 0.22, 0.28, 1.45, 0.72, -0.05,
    115.0, 0.075, 0.0, 0.0, 0.24,
    0.42, 1650, 0.38));

  AddRecipe(ARecipes, MakeModalRecipe(
    'cowbell', 'Metallic rock & Latin cowbell',
    icMalletTunedPerc, [irPercussive],
    mpGamelanBell, 0.88, 0.56, 0.42, 0.36, 0.12,
    0.0, 0.02, 0.0, 0.0, 0.28,
    0.38, 3600, 0.16));
end;

end.
