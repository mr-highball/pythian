(*
Copyright (c) 2026 mr-highball
SPDX-License-Identifier: LicenseRef-Pythian-NC-1.0
Pythian - noncommercial research and use with attribution.
Commercial use requires written permission. See LICENSE and NOTICE.md.
*)
unit pythian.tools.studio.sounds;

{$mode delphi}{$H+}

interface

uses fpjson, pythian.instrument.recipe, pythian.mix.recipe, pythian.acoustic.profile;

const
  StudioSoundMaximumZones = 16;

{ JSON boundary only. Primary definitions/factories, clocks and effect catalog
  own sound behavior. No source PCM or inference is performed by this codec. }
function EncodeStudioInstrumentRecipe(const ARecipe: TInstrumentRecipe): TJSONObject;
function DecodeStudioInstrumentRecipe(const AValue: TJSONData): TInstrumentRecipe;
function EncodeStudioMixRecipe(const AMix: TStemMixRecipe): TJSONObject;
function DecodeStudioMixRecipe(const AValue: TJSONData;
  const ASampleRate: Integer): TStemMixRecipe;
function CanonicalStudioSoundDesign(const AValue: TJSONData;
  const ASampleRate: Integer): TJSONObject;
function StudioSoundCatalog: TJSONObject;
function StudioSoundMix(const ASettings: TJSONObject;
  const ASampleRate: Integer): TStemMixRecipe;
function StudioSoundTailFrames(const ASettings: TJSONObject;
  const ASampleRate: Integer): Int64;
function StudioFollowupSoundSettings(const AParent, ARequest: TJSONObject;
  const ASampleRate: Integer): TJSONObject;
{ Detached authored style starting mix (instruments + per-stem/master effects)
  for built-in catalog recipes. Returns nil for legacy raw oscillator names.
  Always authored starting points, never claimed as learned source timbre. }
function StudioStyleDefaultSoundDesign(const AStyleHint: String;
  const AInstrument0, AInstrument1, AInstrument2: String;
  const ASampleRate: Integer;
  const AExpressionVersion: Integer = 1): TJSONObject;
{ Adaptive pure-DSP sound design derived from measured TAcousticProfile and
  tempo, mapped onto Pythian's built-in synth recipes and FX rack. Falls back
  cleanly to StudioStyleDefaultSoundDesign when AProfile.Valid is False. }
function StudioCleanCompanionParts(const AProfile: TAcousticProfile;
  const ASampleRate: Integer): TPartMixRecipes;

function StudioAdaptiveSoundDesign(const AStyleHint: String;
  const AProfile: TAcousticProfile; const ATempoMicroseconds: Integer;
  const AInstrument0, AInstrument1, AInstrument2: String;
  const ASampleRate: Integer; const AAutomaticHarmony: Boolean = False;
  const AExpressionVersion: Integer = 1): TJSONObject;
{ Experimental pure-DSP instrument proposal derived from measured TAcousticProfile
  (zero ML; always overridable by explicit operator selection). }
procedure StudioProposeInstrumentsFromAcoustics(const AProfile: TAcousticProfile;
  const AStyleHint: String; out AInst0, AInst1, AInst2: String;
  out ALevel0, ALevel1, ALevel2, ALevel3, ALevel4, ALevel5: Integer;
  out AReason: String);
function EncodeStudioAcousticProfile(const AProfile: TAcousticProfile;
  const AFullPrecision: Boolean = False): TJSONObject;
function DecodeStudioAcousticProfile(const AValue: TJSONData): TAcousticProfile;

procedure StudioKitLevels(const APresence: Double; out AKick, ASnare, AHat: Integer);

implementation

uses pythian.tools.effects.json, SysUtils, Math, pythian.audio, pythian.text,
  pythian.automation, pythian.additive,
  pythian.synth, pythian.svf, pythian.source.wavetable, pythian.source.sample,
  pythian.source.karplus, pythian.source.unison,
  pythian.source.wind, pythian.source.modal, pythian.percussion,
  pythian.instrument.fingerprint, pythian.envelope,
  pythian.oscillator, pythian.biquad, pythian.filter,
  pythian.instrument.catalog, pythian.effects.catalog, pythian.effects.rack, pythian.effects,
  pythian.tools.json, pythian.time;

type
  TSoundNumbers = array of Double;

procedure Need(const ACondition: Boolean; const AMessage: String);
begin
  if not ACondition then
  begin
    raise EAudio.Create(AMessage);
  end;
end;

function ObjectValue(const AValue: TJSONData; const AKeys: String;
  const ACount: Integer): TJSONObject;
var
  I: Integer;
begin
  Need((AValue <> nil) and (AValue.JSONType = jtObject), 'Sound settings need an object');
  Result := TJSONObject(AValue);
  Need(Result.Count = ACount, 'Sound settings have missing or extra fields');
  for I := 0 to Result.Count - 1 do
  begin
    Need((Pos('|' + Result.Names[I] + '|', AKeys) > 0) and
      (Result.IndexOfName(Result.Names[I]) = I), 'Unknown or repeated sound setting');
  end;
end;

function ArrayValue(const AValue: TJSONData; const AMinimum, AMaximum: Integer): TJSONArray;
begin
  Need((AValue <> nil) and (AValue.JSONType = jtArray), 'Sound setting needs a list');
  Result := TJSONArray(AValue);
  Need((Result.Count >= AMinimum) and (Result.Count <= AMaximum), 'Sound list exceeds its bounds');
end;

function NumericValue(const AValue: TJSONData; const AMinimum, AMaximum: Double): Double;
begin
  Need((AValue <> nil) and (AValue.JSONType = jtNumber), 'Sound setting needs a number');
  Result := AValue.AsFloat;
  RequireFinite(Result, 'Sound setting');
  Need((Result >= AMinimum) and (Result <= AMaximum), 'Sound number is outside its limits');
end;

function WholeValue(const AValue: TJSONData; const AMinimum, AMaximum: Integer): Integer;
var
  LNumber: Double;
begin
  LNumber := NumericValue(AValue, AMinimum, AMaximum);
  Need(LNumber = Trunc(LNumber), 'Sound setting needs a whole number');
  Result := Trunc(LNumber);
end;

function BooleanValue(const AValue: TJSONData): Boolean;
begin
  Need((AValue <> nil) and (AValue.JSONType = jtBoolean), 'Sound setting needs an explicit switch');
  Result := AValue.AsBoolean;
end;

function TextValue(const AValue: TJSONData; const AMaximum: Integer): TScalarText;
begin
  Need((AValue <> nil) and (AValue.JSONType = jtString), 'Sound setting needs text');
  Result := AValue.AsString;
  ValidateScalarText(Result, AMaximum, False);
end;

function EncodeNumbers(const AValues: array of Double): TJSONArray;
var
  I: Integer;
begin
  Result := TJSONArray.Create;
  for I := 0 to High(AValues) do
  begin
    Result.Add(AValues[I]);
  end;
end;

function DecodeNumbers(const AValue: TJSONData; const AMaximum: Integer): TSoundNumbers;
var
  LValues: TJSONArray;
  I: Integer;
begin
  Result := nil;
  LValues := ArrayValue(AValue, 0, AMaximum);
  SetLength(Result, LValues.Count);
  for I := 0 to High(Result) do
  begin
    Result[I] := NumericValue(LValues[I], -1E12, 1E12);
  end;
end;

function EncodeCurve(const ACurve: TInstrumentCurveRecipe): TJSONObject;
var
  LPoints: TJSONArray;
  I: Integer;
begin
  Result := TJSONObject.Create(['kind', Ord(ACurve.Kind)]);
  if ACurve.Kind = ickPoints then
  begin
    LPoints := TJSONArray.Create;
    Result.Add('points', LPoints);
    for I := 0 to High(ACurve.Points) do
    begin
      LPoints.Add(TJSONArray.Create([ACurve.Points[I].Seconds,
        ACurve.Points[I].Value, Ord(ACurve.Points[I].Transition)]));
    end;
  end
  else
  begin
    Result.Add('hz', ACurve.LfoHz);
    Result.Add('phase', ACurve.LfoPhaseCycles);
    Result.Add('shape', Ord(ACurve.LfoShape));
    Result.Add('scale', ACurve.Scale);
    Result.Add('offset', ACurve.Offset);
  end;
end;

function DecodeCurve(const AValue: TJSONData): TInstrumentCurveRecipe;
var
  LObject: TJSONObject;
  LPoints: TJSONArray;
  LPoint: TJSONArray;
  I: Integer;
begin
  Need((AValue <> nil) and (AValue.JSONType = jtObject), 'Sound curve needs an object');
  LObject := TJSONObject(AValue);
  Result := DefaultInstrumentCurve;
  Result.Kind := TInstrumentCurveKind(WholeValue(LObject.Find('kind'), 0, 1));
  if Result.Kind = ickPoints then
  begin
    ObjectValue(LObject, '|kind|points|', 2);
    LPoints := ArrayValue(LObject.Find('points'), 1, MaximumAutomationPoints);
    SetLength(Result.Points, LPoints.Count);
    for I := 0 to High(Result.Points) do
    begin
      LPoint := ArrayValue(LPoints[I], 3, 3);
      Result.Points[I].Seconds := NumericValue(LPoint[0], 0, 86400);
      Result.Points[I].Value := NumericValue(LPoint[1], -1E12, 1E12);
      Result.Points[I].Transition := TAutomationTransition(WholeValue(LPoint[2], 0, 2));
    end;
  end
  else
  begin
    ObjectValue(LObject, '|kind|hz|phase|shape|scale|offset|', 6);
    Result.LfoHz := NumericValue(LObject.Find('hz'), 0.0001, 24000);
    Result.LfoPhaseCycles := NumericValue(LObject.Find('phase'), 0, 1);
    Result.LfoShape := TAutomationLfoShape(WholeValue(LObject.Find('shape'), 0, 1));
    Result.Scale := NumericValue(LObject.Find('scale'), -1E12, 1E12);
    Result.Offset := NumericValue(LObject.Find('offset'), -1E12, 1E12);
  end;
end;

function EncodeSource(const ASource: TInstrumentSourceRecipe): TJSONObject;
var
  LRows: TJSONArray;
  I: Integer;
begin
  Result := TJSONObject.Create(['kind', Ord(ASource.Kind)]);
  case ASource.Kind of
    iskOscillator: ;
    iskAdditive:
    begin
      LRows := TJSONArray.Create;
      Result.Add('partials', LRows);
      for I := 0 to High(ASource.Partials) do
      begin
        LRows.Add(TJSONArray.Create([ASource.Partials[I].Ratio,
          ASource.Partials[I].Gain, ASource.Partials[I].PhaseCycles]));
      end;
    end;
    iskWavetable:
    begin
      Result.Add('table_size', ASource.TableSize);
      LRows := TJSONArray.Create;
      Result.Add('tables', LRows);
      for I := 0 to High(ASource.Tables) do
      begin
        LRows.Add(TJSONObject.Create(['sine', EncodeNumbers(ASource.Tables[I].Sine),
          'cosine', EncodeNumbers(ASource.Tables[I].Cosine), 'mean', ASource.Tables[I].Mean]));
      end;
      if Length(ASource.Tables) > 1 then
      begin
        Result.Add('motion', EncodeCurve(ASource.TableMotion));
      end
      else
      begin
        Result.Add('motion', TJSONNull.Create);
      end;
    end;
    iskFm, iskPm:
    begin
      Result.Add('ratio', ASource.ModulatorRatio);
      Result.Add('depth', ASource.ModulationDepth);
    end;
    iskSample:
    begin
      Result.Add('sample_id', NativeJSONText(ASource.SampleId));
      Result.Add('start_frame', ASource.SampleStartFrame);
      Result.Add('end_frame', ASource.SampleEndFrame);
      Result.Add('has_loop', ASource.SampleHasLoop);
      Result.Add('loop_start', ASource.SampleLoopStart);
      Result.Add('loop_end', ASource.SampleLoopEnd);
      Result.Add('root_hz', ASource.SampleRootHz);
      Result.Add('playback', Ord(ASource.SamplePlayback));
      Result.Add('quality', Ord(ASource.SampleQuality));
      Result.Add('maximum_step', ASource.SampleMaximumStep);
    end;
    iskKarplus:
    begin
      Result.Add('decay', ASource.Karplus.Decay);
      Result.Add('brightness', ASource.Karplus.Brightness);
      Result.Add('pluck_position', ASource.Karplus.PluckPosition);
      if (ASource.Karplus.SustainSeconds > 0.0) or
         (ASource.Karplus.BodyDrive > 0.0) or
         (ASource.Karplus.PickAttack > 0.0) then
      begin
        Result.Add('sustain_seconds', ASource.Karplus.SustainSeconds);
        Result.Add('body_drive', ASource.Karplus.BodyDrive);
        Result.Add('pick_attack', ASource.Karplus.PickAttack);
      end;
    end;
    iskUnison:
    begin
      Result.Add('shape', Ord(ASource.Unison.Shape));
      Result.Add('voices', ASource.Unison.Voices);
      Result.Add('detune_cents', ASource.Unison.DetuneCents);
      Result.Add('stereo_spread', ASource.Unison.StereoSpread);
    end;
    iskWind:
    begin
      Result.Add('excitation', Ord(ASource.Wind.Excitation));
      Result.Add('breath_noise', ASource.Wind.BreathNoise);
      Result.Add('chiff_amount', ASource.Wind.ChiffAmount);
      Result.Add('reed_hardness', ASource.Wind.ReedHardness);
      Result.Add('odd_even_balance', ASource.Wind.OddEvenBalance);
      Result.Add('formant1_hz', ASource.Wind.Formant1Hz);
      Result.Add('formant2_hz', ASource.Wind.Formant2Hz);
      Result.Add('formant3_hz', ASource.Wind.Formant3Hz);
      Result.Add('formant_q', ASource.Wind.FormantQ);
      Result.Add('formant_mix', ASource.Wind.FormantMix);
      Result.Add('formant_mod_hz', ASource.Wind.FormantModHz);
      Result.Add('formant_mod_depth', ASource.Wind.FormantModDepth);
      Result.Add('vibrato_hz', ASource.Wind.VibratoHz);
      Result.Add('vibrato_cents', ASource.Wind.VibratoCents);
      Result.Add('vibrato_delay_sec', ASource.Wind.VibratoDelaySec);
    end;
    iskModal:
    begin
      Result.Add('profile', Ord(ASource.Modal.Profile));
      Result.Add('mallet_hardness', ASource.Modal.MalletHardness);
      Result.Add('strike_noise', ASource.Modal.StrikeNoise);
      Result.Add('decay_seconds', ASource.Modal.DecaySeconds);
      Result.Add('high_damping', ASource.Modal.HighDamping);
      Result.Add('inharmonicity', ASource.Modal.Inharmonicity);
      Result.Add('pitch_drop_cents', ASource.Modal.PitchDropCents);
      Result.Add('pitch_drop_sec', ASource.Modal.PitchDropSec);
      Result.Add('tremolo_hz', ASource.Modal.TremoloHz);
      Result.Add('tremolo_depth', ASource.Modal.TremoloDepth);
      Result.Add('stereo_spread', ASource.Modal.StereoSpread);
    end;
  else
    Result.Free;
    raise EAudio.Create('Unsupported sound source');
  end;
end;

function DecodeSource(const AValue: TJSONData): TInstrumentSourceRecipe;
var
  LObject: TJSONObject;
  LRow: TJSONObject;
  LRows: TJSONArray;
  LNumbers: TJSONArray;
  LZone: TInstrumentZoneRecipe;
  I: Integer;
begin
  Need((AValue <> nil) and (AValue.JSONType = jtObject), 'Sound source needs an object');
  LObject := TJSONObject(AValue);
  LZone := DefaultInstrumentZoneRecipe;
  Result := LZone.Source;
  Result.Kind := TInstrumentSourceKind(WholeValue(LObject.Find('kind'), 0, Ord(High(TInstrumentSourceKind))));
  case Result.Kind of
    iskOscillator:
      ObjectValue(LObject, '|kind|', 1);
    iskAdditive:
    begin
      ObjectValue(LObject, '|kind|partials|', 2);
      LRows := ArrayValue(LObject.Find('partials'), 1, MaximumAdditivePartials);
      SetLength(Result.Partials, LRows.Count);
      for I := 0 to High(Result.Partials) do
      begin
        LNumbers := ArrayValue(LRows[I], 3, 3);
        Result.Partials[I].Ratio := NumericValue(LNumbers[0], 0.0001, 128);
        Result.Partials[I].Gain := NumericValue(LNumbers[1], -16, 16);
        Result.Partials[I].PhaseCycles := NumericValue(LNumbers[2], 0, 1);
      end;
    end;
    iskWavetable:
    begin
      ObjectValue(LObject, '|kind|table_size|tables|motion|', 4);
      Result.TableSize := WholeValue(LObject.Find('table_size'), 2, MaximumTableSize);
      LRows := ArrayValue(LObject.Find('tables'), 1, MaximumWavetableTrajectoryRecipes);
      SetLength(Result.Tables, LRows.Count);
      for I := 0 to High(Result.Tables) do
      begin
        LRow := ObjectValue(LRows[I], '|sine|cosine|mean|', 3);
        Result.Tables[I].Sine := DecodeNumbers(LRow.Find('sine'), MaximumTableHarmonics);
        Result.Tables[I].Cosine := DecodeNumbers(LRow.Find('cosine'), MaximumTableHarmonics);
        Result.Tables[I].Mean := NumericValue(LRow.Find('mean'), -1E12, 1E12);
      end;
      if Length(Result.Tables) > 1 then
      begin
        Result.TableMotion := DecodeCurve(LObject.Find('motion'));
      end
      else
      begin
        Need((LObject.Find('motion') <> nil) and
          (LObject.Find('motion').JSONType = jtNull), 'One wavetable has no trajectory');
      end;
    end;
    iskFm, iskPm:
    begin
      ObjectValue(LObject, '|kind|ratio|depth|', 3);
      Result.ModulatorRatio := NumericValue(LObject.Find('ratio'), 0.0001, 128);
      Result.ModulationDepth := NumericValue(LObject.Find('depth'), 0, 24000);
    end;
    iskSample:
    begin
      ObjectValue(LObject,
        '|kind|sample_id|start_frame|end_frame|has_loop|loop_start|loop_end|root_hz|playback|quality|maximum_step|', 11);
      Result.SampleId := TextValue(LObject.Find('sample_id'), 256);
      Result.SampleStartFrame := WholeValue(LObject.Find('start_frame'), 0, High(Integer));
      Result.SampleEndFrame := WholeValue(LObject.Find('end_frame'), -1, High(Integer));
      Result.SampleHasLoop := BooleanValue(LObject.Find('has_loop'));
      Result.SampleLoopStart := WholeValue(LObject.Find('loop_start'), 0, High(Integer));
      Result.SampleLoopEnd := WholeValue(LObject.Find('loop_end'), 0, High(Integer));
      Result.SampleRootHz := NumericValue(LObject.Find('root_hz'), 0.001, 24000);
      Result.SamplePlayback := TSamplePlayback(WholeValue(LObject.Find('playback'), 0, Ord(High(TSamplePlayback))));
      Result.SampleQuality := TSampleQuality(WholeValue(LObject.Find('quality'), 0, Ord(High(TSampleQuality))));
      Result.SampleMaximumStep := NumericValue(LObject.Find('maximum_step'), 0.001, 128);
    end;
    iskKarplus:
    begin
      if LObject.Count = 7 then
      begin
        ObjectValue(LObject, '|kind|decay|brightness|pluck_position|sustain_seconds|body_drive|pick_attack|', 7);
        Result.Karplus.SustainSeconds := NumericValue(LObject.Find('sustain_seconds'), 0, 12);
        Result.Karplus.BodyDrive := NumericValue(LObject.Find('body_drive'), 0, 1);
        Result.Karplus.PickAttack := NumericValue(LObject.Find('pick_attack'), 0, 1);
      end
      else
      begin
        ObjectValue(LObject, '|kind|decay|brightness|pluck_position|', 4);
        Result.Karplus.SustainSeconds := 0.0;
        Result.Karplus.BodyDrive := 0.0;
        Result.Karplus.PickAttack := 0.0;
      end;
      Result.Karplus.Decay := NumericValue(LObject.Find('decay'), 0.85, 0.9998);
      Result.Karplus.Brightness := NumericValue(LObject.Find('brightness'), 0, 1);
      Result.Karplus.PluckPosition := NumericValue(LObject.Find('pluck_position'), 0.05, 0.5);
    end;
    iskUnison:
    begin
      ObjectValue(LObject, '|kind|shape|voices|detune_cents|stereo_spread|', 5);
      Result.Unison.Shape := TWaveShape(WholeValue(LObject.Find('shape'), 0, Ord(wsSquare)));
      Result.Unison.Voices := WholeValue(LObject.Find('voices'), 1, MaximumUnisonVoices);
      Result.Unison.DetuneCents := NumericValue(LObject.Find('detune_cents'), 0, 100);
      Result.Unison.StereoSpread := NumericValue(LObject.Find('stereo_spread'), 0, 1);
    end;
    iskWind:
    begin
      ObjectValue(LObject,
        '|kind|excitation|breath_noise|chiff_amount|reed_hardness|odd_even_balance|' +
        'formant1_hz|formant2_hz|formant3_hz|formant_q|formant_mix|formant_mod_hz|' +
        'formant_mod_depth|vibrato_hz|vibrato_cents|vibrato_delay_sec|', 16);
      Result.Wind.Excitation := TWindExcitationKind(WholeValue(LObject.Find('excitation'), 0, Ord(High(TWindExcitationKind))));
      Result.Wind.BreathNoise := NumericValue(LObject.Find('breath_noise'), 0, 1);
      Result.Wind.ChiffAmount := NumericValue(LObject.Find('chiff_amount'), 0, 1);
      Result.Wind.ReedHardness := NumericValue(LObject.Find('reed_hardness'), 0, 1);
      Result.Wind.OddEvenBalance := NumericValue(LObject.Find('odd_even_balance'), 0, 1);
      Result.Wind.Formant1Hz := NumericValue(LObject.Find('formant1_hz'), 0, 16000);
      Result.Wind.Formant2Hz := NumericValue(LObject.Find('formant2_hz'), 0, 16000);
      Result.Wind.Formant3Hz := NumericValue(LObject.Find('formant3_hz'), 0, 16000);
      Result.Wind.FormantQ := NumericValue(LObject.Find('formant_q'), 0.5, 18.0);
      Result.Wind.FormantMix := NumericValue(LObject.Find('formant_mix'), 0, 1);
      Result.Wind.FormantModHz := NumericValue(LObject.Find('formant_mod_hz'), 0, 16.0);
      Result.Wind.FormantModDepth := NumericValue(LObject.Find('formant_mod_depth'), 0, 0.75);
      Result.Wind.VibratoHz := NumericValue(LObject.Find('vibrato_hz'), 0, 12.0);
      Result.Wind.VibratoCents := NumericValue(LObject.Find('vibrato_cents'), 0, 80.0);
      Result.Wind.VibratoDelaySec := NumericValue(LObject.Find('vibrato_delay_sec'), 0, 1.5);
    end;
    iskModal:
    begin
      ObjectValue(LObject,
        '|kind|profile|mallet_hardness|strike_noise|decay_seconds|high_damping|' +
        'inharmonicity|pitch_drop_cents|pitch_drop_sec|tremolo_hz|tremolo_depth|stereo_spread|', 12);
      Result.Modal.Profile := TModalProfile(WholeValue(LObject.Find('profile'), 0, Ord(High(TModalProfile))));
      Result.Modal.MalletHardness := NumericValue(LObject.Find('mallet_hardness'), 0, 1);
      Result.Modal.StrikeNoise := NumericValue(LObject.Find('strike_noise'), 0, 1);
      Result.Modal.DecaySeconds := NumericValue(LObject.Find('decay_seconds'), 0.05, 12.0);
      Result.Modal.HighDamping := NumericValue(LObject.Find('high_damping'), 0, 1);
      Result.Modal.Inharmonicity := NumericValue(LObject.Find('inharmonicity'), -0.25, 0.50);
      Result.Modal.PitchDropCents := NumericValue(LObject.Find('pitch_drop_cents'), -600, 600);
      Result.Modal.PitchDropSec := NumericValue(LObject.Find('pitch_drop_sec'), 0.005, 0.50);
      Result.Modal.TremoloHz := NumericValue(LObject.Find('tremolo_hz'), 0, 14.0);
      Result.Modal.TremoloDepth := NumericValue(LObject.Find('tremolo_depth'), 0, 0.85);
      Result.Modal.StereoSpread := NumericValue(LObject.Find('stereo_spread'), 0, 1);
    end;
  end;
end;

function EncodeStudioInstrumentRecipe(const ARecipe: TInstrumentRecipe): TJSONObject;
var
  LRecipe: TInstrumentRecipe;
  LZone: TInstrumentZoneRecipe;
  LRows: TJSONArray;
  LControls: TJSONArray;
  LRolesArr: TJSONArray;
  LGate: TJSONObject;
  LRole: TInstrumentRole;
  I: Integer;
  J: Integer;
begin
  LRecipe := CopyInstrumentRecipe(ARecipe);
  Result := TJSONObject.Create(['format', 'pythian.instrument.recipe.v1']);
  Result.Add('id', NativeJSONText(LRecipe.Id));
  Result.Add('caption', NativeJSONText(LRecipe.Caption));
  Result.Add('origin', NativeJSONText(LRecipe.Origin));
  if LRecipe.Category <> icElectronicSynth then
    Result.Add('category', InstrumentCategoryKey(LRecipe.Category));
  if LRecipe.MixClass <> imcElectronicSynth then
    Result.Add('mix_class', InstrumentMixClassKey(LRecipe.MixClass));
  if LRecipe.Roles <> [] then
  begin
    LRolesArr := TJSONArray.Create;
    for LRole := Low(TInstrumentRole) to High(TInstrumentRole) do
      if LRole in LRecipe.Roles then
        LRolesArr.Add(Ord(LRole));
    Result.Add('roles', LRolesArr);
  end;
  LRows := TJSONArray.Create;
  Result.Add('zones', LRows);
  try
    for I := 0 to High(LRecipe.Zones) do
    begin
      LZone := LRecipe.Zones[I];
      LControls := TJSONArray.Create;
      LGate := TJSONObject.Create(['enabled', LZone.Gate.Enabled]);
      LRows.Add(TJSONObject.Create(['keys', TJSONArray.Create([LZone.MinimumKey, LZone.MaximumKey]),
        'velocity', TJSONArray.Create([LZone.MinimumVelocity, LZone.MaximumVelocity]),
        'voice', TJSONObject.Create(['shape', Ord(LZone.Voice.Shape),
          'quality', Ord(LZone.Voice.OscillatorQuality), 'gain', LZone.Voice.Gain,
          'pan', LZone.Voice.Pan, 'cutoff_hz', LZone.Voice.CutoffHz,
          'filter_model', Ord(LZone.Voice.FilterModel), 'filter_kind', Ord(LZone.Voice.FilterKind),
          'biquad_kind', Ord(LZone.Voice.BiquadKind), 'q', LZone.Voice.BiquadQ,
          'gain_db', LZone.Voice.BiquadGainDb,
          'envelope', TJSONArray.Create([LZone.Voice.Envelope.AttackSeconds,
            LZone.Voice.Envelope.DecaySeconds, LZone.Voice.Envelope.SustainLevel,
            LZone.Voice.Envelope.ReleaseSeconds])]),
        'controls', LControls, 'gate', LGate]));
      LRows.Objects[I].Add('source', EncodeSource(LZone.Source));
      if LZone.Voice.FilterModel in [vfmSvf, vfmLadder] then
      begin
        LRows.Objects[I].Objects['voice'].Add('svf_kind', Ord(LZone.Voice.SvfKind));
        LRows.Objects[I].Objects['voice'].Add('ladder_drive', LZone.Voice.LadderDrive);
      end;
      if (LZone.Voice.VelocityCutoffAmount <> 0) or (LZone.Voice.KeyTrackAmount <> 0) then
      begin
        LRows.Objects[I].Objects['voice'].Add('velocity_cutoff_amount', LZone.Voice.VelocityCutoffAmount);
        LRows.Objects[I].Objects['voice'].Add('key_track_amount', LZone.Voice.KeyTrackAmount);
      end;
      for J := 0 to High(LZone.Controls) do
      begin
        LControls.Add(TJSONObject.Create(['target', Ord(LZone.Controls[J].Target),
          'curve', EncodeCurve(LZone.Controls[J].Curve)]));
      end;
      if LZone.Gate.Enabled then
      begin
        LGate.Add('held', EncodeCurve(LZone.Gate.Held));
        LGate.Add('release_seconds', LZone.Gate.ReleaseSeconds);
        if (LZone.Gate.ReleaseSeconds > 0) or (Length(LZone.Gate.Release.Points) > 0) or
          (LZone.Gate.Release.Kind = ickLfo) then
        begin
          LGate.Add('release', EncodeCurve(LZone.Gate.Release));
        end
        else
        begin
          LGate.Add('release', TJSONNull.Create);
        end;
      end;
    end;
  except
    Result.Free;
    raise;
  end;
end;

function DecodeStudioInstrumentRecipe(const AValue: TJSONData): TInstrumentRecipe;
var
  LObject: TJSONObject;
  LZone: TJSONObject;
  LVoice: TJSONObject;
  LControl: TJSONObject;
  LGate: TJSONObject;
  LZones: TJSONArray;
  LArray: TJSONArray;
  LControls: TJSONArray;
  LVoiceKeys: String;
  LVoiceCount: Integer;
  LRootKeys: String;
  LRootCount: Integer;
  LHasCat, LHasMix, LHasRoles: Boolean;
  LHasSvf, LHasVelCut, LHasKeyTrk: Boolean;
  I: Integer;
  J: Integer;
begin
  Result := Default(TInstrumentRecipe);
  Need((AValue <> nil) and (AValue.JSONType = jtObject), 'Sound settings need an object');
  LObject := TJSONObject(AValue);
  LHasCat := LObject.Find('category') <> nil;
  LHasMix := LObject.Find('mix_class') <> nil;
  LHasRoles := LObject.Find('roles') <> nil;
  LRootKeys := '|format|id|caption|origin|zones|';
  LRootCount := 5;
  if LHasCat then begin LRootKeys := LRootKeys + 'category|'; Inc(LRootCount); end;
  if LHasMix then begin LRootKeys := LRootKeys + 'mix_class|'; Inc(LRootCount); end;
  if LHasRoles then begin LRootKeys := LRootKeys + 'roles|'; Inc(LRootCount); end;
  LObject := ObjectValue(LObject, LRootKeys, LRootCount);
  Need(TextValue(LObject.Find('format'), 64) = 'pythian.instrument.recipe.v1', 'Unknown instrument recipe format');
  Result.Id := TextValue(LObject.Find('id'), 128);
  Result.Caption := TextValue(LObject.Find('caption'), 128);
  Result.Origin := TextValue(LObject.Find('origin'), 512);
  if LHasCat then
    Need(TryParseInstrumentCategory(String(TextValue(LObject.Find('category'), 64)), Result.Category),
      'Unknown instrument category');
  if LHasMix then
    Need(TryParseInstrumentMixClass(String(TextValue(LObject.Find('mix_class'), 64)), Result.MixClass),
      'Unknown instrument mix_class');
  if LHasRoles then
  begin
    LArray := ArrayValue(LObject.Find('roles'), 0, 4);
    for I := 0 to LArray.Count - 1 do
      Include(Result.Roles, TInstrumentRole(WholeValue(LArray[I], 0, Ord(High(TInstrumentRole)))));
  end;
  LZones := ArrayValue(LObject.Find('zones'), 1, StudioSoundMaximumZones);
  SetLength(Result.Zones, LZones.Count);
  for I := 0 to High(Result.Zones) do
  begin
    Result.Zones[I] := DefaultInstrumentZoneRecipe;
    LZone := ObjectValue(LZones[I], '|keys|velocity|voice|source|controls|gate|', 6);
    LArray := ArrayValue(LZone.Find('keys'), 2, 2);
    Result.Zones[I].MinimumKey := WholeValue(LArray[0], 0, 127);
    Result.Zones[I].MaximumKey := WholeValue(LArray[1], Result.Zones[I].MinimumKey, 127);
    LArray := ArrayValue(LZone.Find('velocity'), 2, 2);
    Result.Zones[I].MinimumVelocity := WholeValue(LArray[0], 1, 127);
    Result.Zones[I].MaximumVelocity := WholeValue(LArray[1], Result.Zones[I].MinimumVelocity, 127);
    Need((LZone.Find('voice') <> nil) and (LZone.Find('voice').JSONType = jtObject), 'Voice settings need an object');
    LVoice := TJSONObject(LZone.Find('voice'));
    LHasSvf := (LVoice.Find('svf_kind') <> nil) or (LVoice.Find('ladder_drive') <> nil);
    LHasVelCut := LVoice.Find('velocity_cutoff_amount') <> nil;
    LHasKeyTrk := LVoice.Find('key_track_amount') <> nil;
    LVoiceKeys := '|shape|quality|gain|pan|cutoff_hz|filter_model|filter_kind|biquad_kind|q|gain_db|envelope|';
    LVoiceCount := 11;
    if LHasSvf then
    begin
      LVoiceKeys := LVoiceKeys + 'svf_kind|ladder_drive|';
      Inc(LVoiceCount, 2);
    end;
    if LHasVelCut then
    begin
      LVoiceKeys := LVoiceKeys + 'velocity_cutoff_amount|';
      Inc(LVoiceCount);
    end;
    if LHasKeyTrk then
    begin
      LVoiceKeys := LVoiceKeys + 'key_track_amount|';
      Inc(LVoiceCount);
    end;
    LVoice := ObjectValue(LVoice, LVoiceKeys, LVoiceCount);
    if LHasSvf then
    begin
      Result.Zones[I].Voice.SvfKind := TSvfKind(WholeValue(LVoice.Find('svf_kind'), 0, Ord(High(TSvfKind))));
      Result.Zones[I].Voice.LadderDrive := NumericValue(LVoice.Find('ladder_drive'), MinimumLadderDrive, MaximumLadderDrive);
    end;
    if LHasVelCut then
      Result.Zones[I].Voice.VelocityCutoffAmount := NumericValue(LVoice.Find('velocity_cutoff_amount'), 0, 1)
    else
      Result.Zones[I].Voice.VelocityCutoffAmount := 0;
    if LHasKeyTrk then
      Result.Zones[I].Voice.KeyTrackAmount := NumericValue(LVoice.Find('key_track_amount'), 0, 1)
    else
      Result.Zones[I].Voice.KeyTrackAmount := 0;
    Result.Zones[I].Voice.Shape := TWaveShape(WholeValue(LVoice.Find('shape'), 0, Ord(High(TWaveShape))));
    Result.Zones[I].Voice.OscillatorQuality := TOscillatorQuality(WholeValue(LVoice.Find('quality'), 0, Ord(High(TOscillatorQuality))));
    Result.Zones[I].Voice.Gain := NumericValue(LVoice.Find('gain'), 0, 1);
    Result.Zones[I].Voice.Pan := NumericValue(LVoice.Find('pan'), -1, 1);
    Result.Zones[I].Voice.CutoffHz := NumericValue(LVoice.Find('cutoff_hz'), 0.001, 192000);
    Result.Zones[I].Voice.FilterModel := TVoiceFilterModel(WholeValue(LVoice.Find('filter_model'), 0, Ord(High(TVoiceFilterModel))));
    Result.Zones[I].Voice.FilterKind := TFilterKind(WholeValue(LVoice.Find('filter_kind'), 0, Ord(High(TFilterKind))));
    Result.Zones[I].Voice.BiquadKind := TBiquadKind(WholeValue(LVoice.Find('biquad_kind'), 0, Ord(High(TBiquadKind))));
    Result.Zones[I].Voice.BiquadQ := NumericValue(LVoice.Find('q'), 0.001, 1000);
    Result.Zones[I].Voice.BiquadGainDb := NumericValue(LVoice.Find('gain_db'), -120, 120);
    LArray := ArrayValue(LVoice.Find('envelope'), 4, 4);
    Result.Zones[I].Voice.Envelope.AttackSeconds := NumericValue(LArray[0], 0, 30);
    Result.Zones[I].Voice.Envelope.DecaySeconds := NumericValue(LArray[1], 0, 30);
    Result.Zones[I].Voice.Envelope.SustainLevel := NumericValue(LArray[2], 0, 1);
    Result.Zones[I].Voice.Envelope.ReleaseSeconds := NumericValue(LArray[3], 0, 30);
    Result.Zones[I].Source := DecodeSource(LZone.Find('source'));
    LControls := ArrayValue(LZone.Find('controls'), 0, 5);
    SetLength(Result.Zones[I].Controls, LControls.Count);
    for J := 0 to High(Result.Zones[I].Controls) do
    begin
      LControl := ObjectValue(LControls[J], '|target|curve|', 2);
      Result.Zones[I].Controls[J].Target := TInstrumentControlTarget(WholeValue(LControl.Find('target'), 0, 4));
      Result.Zones[I].Controls[J].Curve := DecodeCurve(LControl.Find('curve'));
    end;
    Need((LZone.Find('gate') <> nil) and (LZone.Find('gate').JSONType = jtObject), 'Gate needs an object');
    LGate := LZone.Objects['gate'];
    Result.Zones[I].Gate.Enabled := BooleanValue(LGate.Find('enabled'));
    if Result.Zones[I].Gate.Enabled then
    begin
      ObjectValue(LGate, '|enabled|held|release|release_seconds|', 4);
      Result.Zones[I].Gate.Held := DecodeCurve(LGate.Find('held'));
      Result.Zones[I].Gate.ReleaseSeconds := NumericValue(LGate.Find('release_seconds'), 0, 30);
      Need(LGate.Find('release') <> nil, 'Gate release is missing');
      if LGate.Find('release').JSONType <> jtNull then
      begin
        Result.Zones[I].Gate.Release := DecodeCurve(LGate.Find('release'));
      end
      else
      begin
        Need(Result.Zones[I].Gate.ReleaseSeconds = 0, 'Positive gate release needs a curve');
      end;
    end
    else
    begin
      ObjectValue(LGate, '|enabled|', 1);
    end;
  end;
end;

function EncodeStudioMixRecipe(const AMix: TStemMixRecipe): TJSONObject;
var
  LParts: TJSONArray;
  I: Integer;
begin
  Result := TJSONObject.Create(['tail_seconds', AMix.TailSeconds,
    'bypass', AMix.BypassEffects, 'master', EncodeEffectRecipes(AMix.MasterEffects)]);
  LParts := TJSONArray.Create;
  Result.Add('parts', LParts);
  for I := 0 to High(AMix.Parts) do
  begin
    LParts.Add(TJSONObject.Create(['gain', AMix.Parts[I].Gain,
      'pan', AMix.Parts[I].Pan, 'bypass', AMix.Parts[I].BypassEffects,
      'effects', EncodeEffectRecipes(AMix.Parts[I].Effects)]));
  end;
end;

function DecodeStudioMixRecipe(const AValue: TJSONData;
  const ASampleRate: Integer): TStemMixRecipe;
var
  LObject: TJSONObject;
  LRow: TJSONObject;
  LParts: TJSONArray;
  I: Integer;
begin
  LObject := ObjectValue(AValue, '|tail_seconds|bypass|master|parts|', 4);
  Result := DefaultStemMixRecipe(6);
  Result.TailSeconds := NumericValue(LObject.Find('tail_seconds'), 0, 30);
  Result.BypassEffects := BooleanValue(LObject.Find('bypass'));
  Result.MasterEffects := DecodeEffectRecipes(LObject.Find('master'), MaximumEffects - 1, ASampleRate);
  LParts := ArrayValue(LObject.Find('parts'), 6, 6);
  for I := 0 to 5 do
  begin
    LRow := ObjectValue(LParts[I], '|gain|pan|bypass|effects|', 4);
    Result.Parts[I].Gain := NumericValue(LRow.Find('gain'), 0, 1);
    Result.Parts[I].Pan := NumericValue(LRow.Find('pan'), -1, 1);
    Result.Parts[I].BypassEffects := BooleanValue(LRow.Find('bypass'));
    Result.Parts[I].Effects := DecodeEffectRecipes(LRow.Find('effects'), MaximumEffects, ASampleRate);
  end;
  ValidateStemMixRecipe(Result, ASampleRate);
end;

function CanonicalStudioSoundDesign(const AValue: TJSONData;
  const ASampleRate: Integer): TJSONObject;
var
  LObject: TJSONObject;
  LRecipes: TJSONArray;
  LCanonical: TJSONArray;
  LRecipe: TInstrumentRecipe;
  I: Integer;
begin
  LObject := ObjectValue(AValue, '|version|instruments|mix|', 3);
  Need(WholeValue(LObject.Find('version'), 1, 1) = 1, 'Unsupported sound design version');
  LRecipes := ArrayValue(LObject.Find('instruments'), 3, 3);
  Result := TJSONObject.Create(['version', 1]);
  try
    LCanonical := TJSONArray.Create;
    Result.Add('instruments', LCanonical);
    for I := 0 to 2 do
    begin
      LRecipe := DecodeStudioInstrumentRecipe(LRecipes[I]);
      LCanonical.Add(EncodeStudioInstrumentRecipe(LRecipe));
    end;
    Result.Add('mix', EncodeStudioMixRecipe(DecodeStudioMixRecipe(LObject.Find('mix'), ASampleRate)));
  except
    Result.Free;
    raise;
  end;
end;

function StudioSoundCatalog: TJSONObject;
var
  LRecipes: TInstrumentRecipes;
  LRows, LCats, LKits: TJSONArray;
  LCat: TInstrumentCategory;
  LKit: TPercussionCharacter;
  I: Integer;
begin
  LRecipes := BuiltInInstrumentRecipes;
  Result := TJSONObject.Create(['format', 'pythian.studio.sound-catalog.v1',
    'maximum_zones', StudioSoundMaximumZones, 'sampler_connected', False,
    'maximum_partials', MaximumAdditivePartials,
    'maximum_tables', MaximumWavetableTrajectoryRecipes,
    'maximum_table_harmonics', MaximumTableHarmonics,
    'maximum_curve_points', MaximumAutomationPoints]);
  Result.Add('default_mix', EncodeStudioMixRecipe(DefaultStemMixRecipe(6)));
  LCats := TJSONArray.Create;
  for LCat := Low(TInstrumentCategory) to High(TInstrumentCategory) do
    LCats.Add(TJSONObject.Create(['key', InstrumentCategoryKey(LCat),
      'label', InstrumentCategoryLabel(LCat)]));
  Result.Add('categories', LCats);
  LKits := TJSONArray.Create;
  for LKit := Low(TPercussionCharacter) to High(TPercussionCharacter) do
    LKits.Add(TJSONObject.Create(['key', PercussionCharacterKey(LKit),
      'label', PercussionCharacterLabel(LKit)]));
  Result.Add('percussion_kits', LKits);
  LRows := TJSONArray.Create;
  Result.Add('instruments', LRows);
  try
    for I := 0 to High(LRecipes) do
    begin
      LRows.Add(EncodeStudioInstrumentRecipe(LRecipes[I]));
    end;
  except
    Result.Free;
    raise;
  end;
end;

function StudioSoundMix(const ASettings: TJSONObject;
  const ASampleRate: Integer): TStemMixRecipe;
begin
  if (ASettings <> nil) and (ASettings.Find('sound_design') <> nil) then
  begin
    Result := DecodeStudioMixRecipe(ASettings.Objects['sound_design'].Find('mix'), ASampleRate);
  end
  else
  begin
    Result := DefaultStemMixRecipe(6);
  end;
end;

function StudioSoundTailFrames(const ASettings: TJSONObject;
  const ASampleRate: Integer): Int64;
var
  LMix: TStemMixRecipe;
  LRecipe: TInstrumentRecipe;
  LFrames: Int64;
  I: Integer;
  J: Integer;
begin
  LMix := StudioSoundMix(ASettings, ASampleRate);
  Result := SampleFramesFromSeconds(LMix.TailSeconds, ASampleRate, frCeiling);
  if (ASettings = nil) or (ASettings.Find('sound_design') = nil) then
  begin
    Exit;
  end;
  for I := 0 to 2 do
  begin
    LRecipe := DecodeStudioInstrumentRecipe(ASettings.Objects['sound_design'].Arrays['instruments'][I]);
    for J := 0 to High(LRecipe.Zones) do
    begin
      if LRecipe.Zones[J].Gate.Enabled then
      begin
        LFrames := SampleFramesFromSeconds(LRecipe.Zones[J].Gate.ReleaseSeconds,
          ASampleRate, frFloor);
      end
      else
      begin
        LFrames := SampleFramesFromSeconds(LRecipe.Zones[J].Voice.Envelope.ReleaseSeconds,
          ASampleRate, frCeiling);
      end;
      if LFrames > Result then
      begin
        Result := LFrames;
      end;
    end;
  end;
end;

function StudioFollowupSoundSettings(const AParent, ARequest: TJSONObject;
  const ASampleRate: Integer): TJSONObject;
var
  LInstChanged: Boolean;
  I: Integer;
  LMg: TJSONObject;
begin
  Need((AParent <> nil) and (ARequest <> nil), 'Sound changes need the saved settings');
  Result := TJSONObject(AParent.Clone);
  try
    if ARequest.Strings['kind'] = 'instrumental_reperform' then
    begin
      if ARequest.Find('sound_design') <> nil then
      begin
        if Result.Find('sound_design') <> nil then Result.Delete('sound_design');
        Result.Add('sound_design', CanonicalStudioSoundDesign(ARequest.Find('sound_design'), ASampleRate));
      end
      else if ARequest.Find('instruments') <> nil then
      begin
        ArrayValue(ARequest.Find('instruments'), 3, 3);
        LInstChanged := False;
        if (Result.Find('instruments') <> nil) and (Result.Find('instruments').JSONType = jtArray) and
           (Result.Arrays['instruments'].Count = 3) then
        begin
          for I := 0 to 2 do
            if ARequest.Arrays['instruments'].Strings[I] <> Result.Arrays['instruments'].Strings[I] then
              LInstChanged := True;
        end
        else
          LInstChanged := True;
        if LInstChanged then
        begin
          if Result.Find('sound_design') <> nil then Result.Delete('sound_design');
          if Result.Find('instruments') <> nil then Result.Delete('instruments');
          Result.Add('instruments', ARequest.Arrays['instruments'].Clone);
        end;
      end;

      if (ARequest.Find('levels') <> nil) and (ARequest.Find('levels').JSONType = jtArray) and
         (ARequest.Arrays['levels'].Count = 6) then
      begin
        if Result.Find('levels') <> nil then Result.Delete('levels');
        Result.Add('levels', ARequest.Arrays['levels'].Clone);
      end;

      if (ARequest.Find('physical_strings') <> nil) or (ARequest.Find('physical_quality') <> nil) or
         (ARequest.Find('adaptive_timbre_enabled') <> nil) or (ARequest.Find('adaptive_timbre_pct') <> nil) or
         (ARequest.Find('harmonic_clash_guard') <> nil) or (ARequest.Find('enabled_parts') <> nil) or
         (ARequest.Find('expression_version') <> nil) then
      begin
        if (Result.Find('multi_graph') <> nil) and (Result.Find('multi_graph').JSONType = jtObject) then
          LMg := Result.Objects['multi_graph']
        else
        begin
          if Result.Find('multi_graph') <> nil then Result.Delete('multi_graph');
          LMg := TJSONObject.Create;
          Result.Add('multi_graph', LMg);
        end;
        if ARequest.Find('expression_version') <> nil then
        begin
          if LMg.Find('expression_version') <> nil then LMg.Delete('expression_version');
          LMg.Add('expression_version', Max(0, Min(1, ARequest.Integers['expression_version'])));
        end;
        if ARequest.Find('physical_strings') <> nil then
        begin
          if LMg.Find('physical_strings') <> nil then LMg.Delete('physical_strings');
          LMg.Add('physical_strings', ARequest.Booleans['physical_strings']);
        end;
        if ARequest.Find('physical_quality') <> nil then
        begin
          if LMg.Find('physical_quality') <> nil then LMg.Delete('physical_quality');
          LMg.Add('physical_quality', LowerCase(Trim(ARequest.Strings['physical_quality'])));
        end;
        if ARequest.Find('adaptive_timbre_enabled') <> nil then
        begin
          if LMg.Find('adaptive_timbre_enabled') <> nil then LMg.Delete('adaptive_timbre_enabled');
          LMg.Add('adaptive_timbre_enabled', ARequest.Booleans['adaptive_timbre_enabled']);
        end;
        if ARequest.Find('adaptive_timbre_pct') <> nil then
        begin
          if LMg.Find('adaptive_timbre_pct') <> nil then LMg.Delete('adaptive_timbre_pct');
          LMg.Add('adaptive_timbre_pct', ARequest.Integers['adaptive_timbre_pct']);
        end;
        if ARequest.Find('harmonic_clash_guard') <> nil then
        begin
          if LMg.Find('harmonic_clash_guard') <> nil then LMg.Delete('harmonic_clash_guard');
          LMg.Add('harmonic_clash_guard', ARequest.Booleans['harmonic_clash_guard']);
        end;
        if (ARequest.Find('enabled_parts') <> nil) and (ARequest.Find('enabled_parts').JSONType = jtArray) then
        begin
          if LMg.Find('enabled_parts') <> nil then LMg.Delete('enabled_parts');
          LMg.Add('enabled_parts', ARequest.Arrays['enabled_parts'].Clone);
        end;
      end;
    end
    else
    begin
      Need(ARequest.Strings['kind'] = 'instrumental_regenerate', 'Unsupported sound follow-up');
    end;
  except
    Result.Free;
    raise;
  end;
end;

function StudioStyleDefaultSoundDesign(const AStyleHint: String;
  const AInstrument0, AInstrument1, AInstrument2: String;
  const ASampleRate: Integer;
  const AExpressionVersion: Integer): TJSONObject;
var
  LCatalog: TInstrumentRecipes;
  LNames: array[0..2] of String;
  LRecipes: array[0..2] of TInstrumentRecipe;
  LMix: TStemMixRecipe;
  LHint: String;
  LKind: String;
  I, J: Integer;
  LFound: Boolean;
  LInstArr: TJSONArray;
  LNyquistSafe: Double;

  function SafeHz(const AHz: Double): Double;
  begin
    Result := Max(40.0, Min(LNyquistSafe, AHz));
  end;

  procedure AddFx(var AList: TEffectRecipes; const AEffect: TCatalogEffect;
    const AKeys: array of String; const AVals: array of Double);
  var
    LRec: TCatalogEffectRecipe;
    LDef: TEffectDefinition;
    K, P, LAt: Integer;
  begin
    LRec := DefaultEffectRecipe(AEffect);
    LDef := EffectDefinition(AEffect);
    for K := 0 to High(AKeys) do
      for P := 0 to High(LDef.Parameters) do
        if LDef.Parameters[P].Key = AKeys[K] then
          LRec.Settings.Values[P] := AVals[K];
    LAt := Length(AList);
    SetLength(AList, LAt + 1);
    AList[LAt] := LRec;
  end;
begin
  Result := nil;
  LNyquistSafe := ASampleRate * 0.44;
  LCatalog := BuiltInInstrumentRecipesForVersion(AExpressionVersion);
  LNames[0] := AInstrument0;
  LNames[1] := AInstrument1;
  LNames[2] := AInstrument2;
  for I := 0 to 2 do
  begin
    LFound := False;
    for J := 0 to High(LCatalog) do
      if LCatalog[J].Id = LNames[I] then
      begin
        LRecipes[I] := CopyInstrumentRecipe(LCatalog[J]);
        LFound := True;
        Break;
      end;
    if not LFound then Exit(nil); // Keep legacy raw oscillator recipes untouched
  end;

  LHint := LowerCase(Trim(AStyleHint));
  if (Pos('stoner', LHint) > 0) or (Pos('rock', LHint) > 0) or
     (Pos('metal', LHint) > 0) or (Pos('fuzz', LHint) > 0) or
     (Pos('doom', LHint) > 0) then
    LKind := 'stoner'
  else if (Pos('classic', LHint) > 0) or (Pos('piano', LHint) > 0) or
          (Pos('chamber', LHint) > 0) or (Pos('string', LHint) > 0) or
          (Pos('orchestr', LHint) > 0) or (Pos('sonata', LHint) > 0) or
          (Pos('world', LHint) > 0) or (Pos('indigenous', LHint) > 0) or
          (Pos('folk', LHint) > 0) or (Pos('japan', LHint) > 0) or
          (Pos('jazz', LHint) > 0) or
          (LRecipes[0].MixClass = imcAcousticNatural) or
          (LRecipes[1].MixClass = imcAcousticNatural) or
          (LRecipes[2].MixClass = imcAcousticNatural) then
    LKind := 'acoustic'
  else if (Pos('lofi', LHint) > 0) or (Pos('lo-fi', LHint) > 0) or
          (Pos('chillhop', LHint) > 0) or (Pos('jazz', LHint) > 0) or
          (LNames[1] = 'lofi-keys') then
    LKind := 'lofi'
  else if (Pos('ambient', LHint) > 0) or (Pos('drone', LHint) > 0) or
          (Pos('space', LHint) > 0) or
          ((LNames[1] = 'moving-pad') and ((AExpressionVersion <= 0) or (LNames[0] = 'sub-bass'))) then
    LKind := 'ambient'
  else
    LKind := 'chillwave';

  LMix := DefaultStemMixRecipe(6);
  LMix.MasterGain := 1.0;
  LMix.StemGain := 1.0;
  LMix.Parts[0].Pan := 0.0;
  LMix.Parts[3].Pan := 0.0;
  LMix.Parts[4].Pan := 0.10;
  LMix.Parts[5].Pan := -0.32;
  if LKind = 'chillwave' then
  begin
    LMix.TailSeconds := 2.5;
    LMix.Parts[1].Pan := -0.10;
    LMix.Parts[2].Pan := 0.16;
    // Open chillwave / synthwave voice tuning with lush stereo width
    if (LRecipes[0].Id = 'analog-bass') and (Length(LRecipes[0].Zones) > 0) then
    begin
      LRecipes[0].Zones[0].Voice.CutoffHz := SafeHz(1050);
      LRecipes[0].Zones[0].Voice.BiquadQ := 2.4;
      LRecipes[0].Zones[0].Voice.LadderDrive := 1.45;
      LRecipes[0].Zones[0].Voice.Envelope.SustainLevel := 0.65;
    end;
    if (LRecipes[1].Id = 'unison-pad') and (Length(LRecipes[1].Zones) > 0) then
    begin
      LRecipes[1].Zones[0].Voice.CutoffHz := SafeHz(2800);
      LRecipes[1].Zones[0].Voice.Envelope.AttackSeconds := 0.14;
      LRecipes[1].Zones[0].Voice.Envelope.ReleaseSeconds := 0.50;
    end;
    // Part 0: Bass
    AddFx(LMix.Parts[0].Effects, ceGain, ['gain_db'], [6.0]);
    AddFx(LMix.Parts[0].Effects, ceLowShelf, ['frequency_hz', 'gain_db'], [85, 2.6]);
    AddFx(LMix.Parts[0].Effects, ceLowPass, ['frequency_hz', 'q'], [SafeHz(1950), 0.78]);
    AddFx(LMix.Parts[0].Effects, ceChorus, ['rate_hz', 'depth_ms', 'mix'], [0.35, 1.8, 0.14]);
    // Part 1: Harmony / Pads (wide dreamy stereo chorus + silky FDN hall reverb)
    AddFx(LMix.Parts[1].Effects, ceGain, ['gain_db'], [9.0]);
    AddFx(LMix.Parts[1].Effects, ceHighPass, ['frequency_hz', 'q'], [135, 0.707]);
    AddFx(LMix.Parts[1].Effects, ceHighShelf, ['frequency_hz', 'gain_db'], [SafeHz(2200), 3.0]);
    AddFx(LMix.Parts[1].Effects, ceChorus, ['rate_hz', 'depth_ms', 'mix'], [0.42, 3.8, 0.42]);
    AddFx(LMix.Parts[1].Effects, ceReverb, ['decay_seconds', 'damping', 'diffusion', 'width', 'mix'],
      [2.6, 0.40, 0.78, 1.0, 0.34]);
    // Part 2: Lead (dreamy stereo echo + hall reverb)
    AddFx(LMix.Parts[2].Effects, ceGain, ['gain_db'], [10.5]);
    AddFx(LMix.Parts[2].Effects, ceHighPass, ['frequency_hz', 'q'], [220, 0.707]);
    AddFx(LMix.Parts[2].Effects, ceHighShelf, ['frequency_hz', 'gain_db'], [SafeHz(3000), 2.8]);
    AddFx(LMix.Parts[2].Effects, ceDelay, ['delay_ms', 'depth_ms', 'rate_hz', 'feedback', 'mix'],
      [326, 2.0, 0.45, 0.36, 0.32]);
    AddFx(LMix.Parts[2].Effects, ceReverb, ['decay_seconds', 'damping', 'diffusion', 'width', 'mix'],
      [2.5, 0.38, 0.75, 1.0, 0.34]);
    // Part 3: Kick (warm round punch)
    AddFx(LMix.Parts[3].Effects, ceLowShelf, ['frequency_hz', 'gain_db'], [70, 1.8]);
    AddFx(LMix.Parts[3].Effects, ceLowPass, ['frequency_hz', 'q'], [SafeHz(2800), 0.707]);
    AddFx(LMix.Parts[3].Effects, ceDrive, ['drive_db', 'tone_hz', 'mix'], [4.0, Min(18000.0, SafeHz(2600)), 0.26]);
    // Part 4: Snare (crisp wire air + lush FDN hall)
    AddFx(LMix.Parts[4].Effects, ceGain, ['gain_db'], [4.5]);
    AddFx(LMix.Parts[4].Effects, ceLowPass, ['frequency_hz', 'q'], [SafeHz(9600), 0.707]);
    AddFx(LMix.Parts[4].Effects, ceDrive, ['drive_db', 'tone_hz', 'mix'], [4.8, Min(18000.0, SafeHz(7200)), 0.32]);
    AddFx(LMix.Parts[4].Effects, ceReverb, ['decay_seconds', 'damping', 'diffusion', 'width', 'mix'],
      [1.65, 0.34, 0.80, 0.95, 0.42]);
    // Part 5: Hat (open airy shimmer)
    AddFx(LMix.Parts[5].Effects, ceGain, ['gain_db'], [10.0]);
    AddFx(LMix.Parts[5].Effects, ceLowPass, ['frequency_hz', 'q'], [SafeHz(13500), 0.707]);
    AddFx(LMix.Parts[5].Effects, ceReverb, ['decay_seconds', 'damping', 'diffusion', 'width', 'mix'],
      [0.95, 0.42, 0.65, 0.90, 0.20]);
    // Master glue (CreateStemMixGraph appends the single output limiter at -1.0 dB)
    AddFx(LMix.MasterEffects, ceLowShelf, ['frequency_hz', 'gain_db'], [86, 0.8]);
    AddFx(LMix.MasterEffects, ceCompressor, ['threshold_db', 'ratio', 'attack_ms', 'release_ms', 'makeup_db'],
      [-15.5, 2.5, 20, 150, 7.8]);
  end
  else if LKind = 'lofi' then
  begin
    LMix.TailSeconds := 2.0;
    LMix.Parts[1].Pan := -0.08;
    LMix.Parts[2].Pan := 0.14;
    if LNames[0] = 'sub-bass' then
    begin
      AddFx(LMix.Parts[0].Effects, ceGain, ['gain_db'], [1.2]);
      AddFx(LMix.Parts[0].Effects, ceLowShelf, ['frequency_hz', 'gain_db'], [78, 0.7]);
      AddFx(LMix.Parts[0].Effects, ceLowPass, ['frequency_hz', 'q'], [SafeHz(1100), 0.76]);
      AddFx(LMix.Parts[0].Effects, ceDrive, ['drive_db', 'tone_hz', 'mix'],
        [3.2, Max(300.0, Min(18000.0, SafeHz(800))), 0.20]);
    end
    else
    begin
      AddFx(LMix.Parts[0].Effects, ceGain, ['gain_db'], [5.5]);
      AddFx(LMix.Parts[0].Effects, ceLowPass, ['frequency_hz', 'q'], [SafeHz(1100), 0.707]);
      AddFx(LMix.Parts[0].Effects, ceDrive, ['drive_db', 'tone_hz', 'mix'],
        [4.8, Min(18000.0, SafeHz(1500)), 0.32]);
    end;
    AddFx(LMix.Parts[1].Effects, ceGain, ['gain_db'], [10.5]);
    AddFx(LMix.Parts[1].Effects, ceHighPass, ['frequency_hz', 'q'], [110, 0.707]);
    AddFx(LMix.Parts[1].Effects, cePeak, ['frequency_hz', 'q', 'gain_db'], [380, 0.85, 2.0]);
    AddFx(LMix.Parts[1].Effects, ceLowPass, ['frequency_hz', 'q'], [SafeHz(4200), 0.707]);
    AddFx(LMix.Parts[1].Effects, ceChorus, ['rate_hz', 'depth_ms', 'mix'], [0.30, 2.2, 0.22]);
    AddFx(LMix.Parts[1].Effects, ceReverb, ['decay_seconds', 'damping', 'diffusion', 'width', 'mix'],
      [1.45, 0.52, 0.76, 0.92, 0.20]);
    AddFx(LMix.Parts[2].Effects, ceGain, ['gain_db'], [7.8]);
    AddFx(LMix.Parts[2].Effects, ceHighPass, ['frequency_hz', 'q'], [220, 0.707]);
    AddFx(LMix.Parts[2].Effects, ceLowPass, ['frequency_hz', 'q'], [SafeHz(4600), 0.707]);
    AddFx(LMix.Parts[2].Effects, ceDelay, ['delay_ms', 'depth_ms', 'rate_hz', 'feedback', 'mix'],
      [360, 2.0, 0.35, 0.24, 0.18]);
    AddFx(LMix.Parts[2].Effects, ceReverb, ['decay_seconds', 'damping', 'diffusion', 'width', 'mix'],
      [1.55, 0.50, 0.74, 0.92, 0.22]);
    AddFx(LMix.Parts[3].Effects, ceGain, ['gain_db'], [3.8]);
    AddFx(LMix.Parts[3].Effects, ceLowShelf, ['frequency_hz', 'gain_db'], [66, 1.2]);
    AddFx(LMix.Parts[3].Effects, cePeak, ['frequency_hz', 'q', 'gain_db'], [1800, 1.1, 1.6]);
    AddFx(LMix.Parts[3].Effects, ceLowPass, ['frequency_hz', 'q'], [SafeHz(2800), 0.707]);
    AddFx(LMix.Parts[3].Effects, ceDrive, ['drive_db', 'tone_hz', 'mix'],
      [3.4, Min(18000.0, SafeHz(2600)), 0.24]);
    AddFx(LMix.Parts[4].Effects, ceGain, ['gain_db'], [7.6]);
    AddFx(LMix.Parts[4].Effects, cePeak, ['frequency_hz', 'q', 'gain_db'], [220, 1.2, 2.0]);
    AddFx(LMix.Parts[4].Effects, ceLowPass, ['frequency_hz', 'q'], [SafeHz(6200), 0.707]);
    AddFx(LMix.Parts[4].Effects, ceDrive, ['drive_db', 'tone_hz', 'mix'],
      [5.0, Min(18000.0, SafeHz(5800)), 0.30]);
    AddFx(LMix.Parts[4].Effects, ceReverb, ['decay_seconds', 'damping', 'diffusion', 'width', 'mix'],
      [1.05, 0.50, 0.78, 0.90, 0.22]);
    AddFx(LMix.Parts[5].Effects, ceGain, ['gain_db'], [8.8]);
    AddFx(LMix.Parts[5].Effects, ceHighPass, ['frequency_hz', 'q'], [1100, 0.707]);
    AddFx(LMix.Parts[5].Effects, ceLowPass, ['frequency_hz', 'q'], [SafeHz(7200), 0.707]);
    AddFx(LMix.Parts[5].Effects, ceReverb, ['decay_seconds', 'damping', 'diffusion', 'width', 'mix'],
      [0.75, 0.46, 0.68, 0.90, 0.16]);
    AddFx(LMix.MasterEffects, ceDrive, ['drive_db', 'tone_hz', 'mix'],
      [2.4, Min(18000.0, SafeHz(8400)), 0.16]);
    AddFx(LMix.MasterEffects, ceCompressor, ['threshold_db', 'ratio', 'attack_ms', 'release_ms', 'makeup_db'],
      [-14.3, 1.85, 26, 185, 3.0]);
  end
  else if LKind = 'stoner' then
  begin
    LMix.TailSeconds := 1.4;
    LMix.Parts[1].Pan := -0.38;
    LMix.Parts[2].Pan := 0.36;
    if (LRecipes[1].Id = 'unison-pad') and (Length(LRecipes[1].Zones) > 0) then
    begin
      LRecipes[1].Zones[0].Voice.Envelope.AttackSeconds := 0.020;
      LRecipes[1].Zones[0].Voice.Envelope.ReleaseSeconds := 0.20;
    end;
    AddFx(LMix.Parts[0].Effects, ceLowShelf, ['frequency_hz', 'gain_db'], [76, 3.2]);
    AddFx(LMix.Parts[0].Effects, ceAmpCab, ['drive_db', 'fuzz', 'cab_hz', 'presence'],
      [13.0, 0.34, Min(7500.0, SafeHz(3200)), 0.52]);
    AddFx(LMix.Parts[1].Effects, ceHighPass, ['frequency_hz', 'q'], [142, 0.72]);
    AddFx(LMix.Parts[1].Effects, ceAmpCab, ['drive_db', 'fuzz', 'cab_hz', 'presence'],
      [21.0, 0.52, Min(7500.0, SafeHz(5000)), 0.60]);
    AddFx(LMix.Parts[1].Effects, ceGain, ['gain_db'], [6.0]);
    AddFx(LMix.Parts[1].Effects, ceChorus, ['rate_hz', 'depth_ms', 'mix'], [0.38, 3.0, 0.40]);
    AddFx(LMix.Parts[1].Effects, ceReverb, ['decay_seconds', 'damping', 'diffusion', 'width', 'mix'],
      [0.75, 0.46, 0.68, 0.94, 0.18]);
    AddFx(LMix.Parts[2].Effects, ceHighPass, ['frequency_hz', 'q'], [175, 0.72]);
    AddFx(LMix.Parts[2].Effects, ceAmpCab, ['drive_db', 'fuzz', 'cab_hz', 'presence'],
      [25.0, 0.70, Min(7500.0, SafeHz(5400)), 0.68]);
    AddFx(LMix.Parts[2].Effects, ceGain, ['gain_db'], [2.5]);
    AddFx(LMix.Parts[2].Effects, ceDelay, ['delay_ms', 'depth_ms', 'rate_hz', 'feedback', 'mix'],
      [255, 1.6, 0.38, 0.24, 0.20]);
    AddFx(LMix.Parts[2].Effects, ceReverb, ['decay_seconds', 'damping', 'diffusion', 'width', 'mix'],
      [1.15, 0.44, 0.70, 0.94, 0.22]);
    AddFx(LMix.Parts[3].Effects, ceLowShelf, ['frequency_hz', 'gain_db'], [64, 2.6]);
    AddFx(LMix.Parts[3].Effects, cePeak, ['frequency_hz', 'q', 'gain_db'], [2350, 1.2, 3.0]);
    AddFx(LMix.Parts[3].Effects, ceDrive, ['drive_db', 'tone_hz', 'mix'], [4.0, Min(18000.0, SafeHz(3200)), 0.28]);
    AddFx(LMix.Parts[4].Effects, ceGain, ['gain_db'], [9.0]);
    AddFx(LMix.Parts[4].Effects, cePeak, ['frequency_hz', 'q', 'gain_db'], [205, 1.35, 3.6]);
    AddFx(LMix.Parts[4].Effects, ceDrive, ['drive_db', 'tone_hz', 'mix'], [17.0, Min(18000.0, SafeHz(9500)), 1.0]);
    AddFx(LMix.Parts[4].Effects, ceReverb, ['decay_seconds', 'damping', 'diffusion', 'width', 'mix'],
      [1.65, 0.30, 0.80, 0.94, 0.46]);
    AddFx(LMix.Parts[4].Effects, ceGain, ['gain_db'], [5.5]);
    AddFx(LMix.Parts[5].Effects, ceGain, ['gain_db'], [2.5]);
    AddFx(LMix.Parts[5].Effects, ceHighPass, ['frequency_hz', 'q'], [1150, 0.707]);
    AddFx(LMix.Parts[5].Effects, ceLowPass, ['frequency_hz', 'q'], [SafeHz(14000), 0.707]);
    AddFx(LMix.Parts[5].Effects, ceReverb, ['decay_seconds', 'damping', 'diffusion', 'width', 'mix'],
      [0.92, 0.38, 0.68, 0.92, 0.22]);
    AddFx(LMix.MasterEffects, ceReverb, ['decay_seconds', 'damping', 'diffusion', 'width', 'mix'],
      [0.72, 0.50, 0.74, 0.95, 0.12]);
    AddFx(LMix.MasterEffects, ceCompressor, ['threshold_db', 'ratio', 'attack_ms', 'release_ms', 'makeup_db'],
      [-15.5, 2.6, 18, 140, 6.0]);
  end
  else if LKind = 'acoustic' then
  begin
    // Transparent concert-hall acoustic ensemble (piano / strings / cello / brass)
    LMix.TailSeconds := 2.6;
    if LNames[0] = 'grand-piano' then LMix.Parts[0].Pan := -0.34 else LMix.Parts[0].Pan := -0.14;
    LMix.Parts[1].Pan := 0.08;
    if LNames[2] = 'grand-piano' then LMix.Parts[2].Pan := 0.36 else LMix.Parts[2].Pan := 0.16;
    AddFx(LMix.Parts[0].Effects, ceHighPass, ['frequency_hz', 'q'], [38, 0.707]);
    if LNames[0] = 'cello-bass' then
    begin
      AddFx(LMix.Parts[0].Effects, cePeak, ['frequency_hz', 'q', 'gain_db'], [440, 1.35, 2.2]);
      AddFx(LMix.Parts[0].Effects, cePeak, ['frequency_hz', 'q', 'gain_db'], [2400, 1.25, 1.8]);
      AddFx(LMix.Parts[0].Effects, ceGain, ['gain_db'], [8.0]);
    end
    else
      AddFx(LMix.Parts[0].Effects, ceGain, ['gain_db'], [5.5]);
    AddFx(LMix.Parts[0].Effects, ceReverb, ['decay_seconds', 'damping', 'diffusion', 'width', 'mix'],
      [1.85, 0.42, 0.76, 0.94, 0.22]);
    AddFx(LMix.Parts[1].Effects, ceHighPass, ['frequency_hz', 'q'], [95, 0.707]);
    if LNames[1] = 'bowed-strings' then
    begin
      AddFx(LMix.Parts[1].Effects, cePeak, ['frequency_hz', 'q', 'gain_db'], [440, 1.35, 2.2]);
      AddFx(LMix.Parts[1].Effects, cePeak, ['frequency_hz', 'q', 'gain_db'], [2400, 1.25, 1.8]);
      AddFx(LMix.Parts[1].Effects, ceGain, ['gain_db'], [8.5]);
    end
    else
    begin
      AddFx(LMix.Parts[1].Effects, ceHighShelf, ['frequency_hz', 'gain_db'], [SafeHz(2600), 4.5]);
      AddFx(LMix.Parts[1].Effects, ceGain, ['gain_db'], [6.5]);
    end;
    AddFx(LMix.Parts[1].Effects, ceReverb, ['decay_seconds', 'damping', 'diffusion', 'width', 'mix'],
      [2.15, 0.36, 0.78, 0.98, 0.30]);
    AddFx(LMix.Parts[2].Effects, ceHighPass, ['frequency_hz', 'q'], [140, 0.707]);
    if LNames[2] = 'bowed-strings' then
    begin
      AddFx(LMix.Parts[2].Effects, cePeak, ['frequency_hz', 'q', 'gain_db'], [440, 1.35, 2.2]);
      AddFx(LMix.Parts[2].Effects, cePeak, ['frequency_hz', 'q', 'gain_db'], [2400, 1.25, 1.8]);
      AddFx(LMix.Parts[2].Effects, ceGain, ['gain_db'], [9.0]);
    end
    else
    begin
      AddFx(LMix.Parts[2].Effects, ceHighShelf, ['frequency_hz', 'gain_db'], [SafeHz(2600), 5.0]);
      AddFx(LMix.Parts[2].Effects, ceGain, ['gain_db'], [7.0]);
    end;
    AddFx(LMix.Parts[2].Effects, ceReverb, ['decay_seconds', 'damping', 'diffusion', 'width', 'mix'],
      [2.20, 0.34, 0.78, 0.98, 0.32]);
    AddFx(LMix.MasterEffects, ceReverb, ['decay_seconds', 'damping', 'diffusion', 'width', 'mix'],
      [1.65, 0.42, 0.76, 0.96, 0.10]);
    AddFx(LMix.MasterEffects, ceCompressor, ['threshold_db', 'ratio', 'attack_ms', 'release_ms', 'makeup_db'],
      [-16.5, 1.7, 24, 195, 5.2]);
  end
  else
  begin
    // Ambient / Space
    LMix.TailSeconds := 3.0;
    AddFx(LMix.Parts[0].Effects, ceGain, ['gain_db'], [6.5]);
    AddFx(LMix.Parts[0].Effects, ceLowPass, ['frequency_hz', 'q'], [SafeHz(1100), 0.707]);
    AddFx(LMix.Parts[1].Effects, ceGain, ['gain_db'], [9.0]);
    AddFx(LMix.Parts[1].Effects, ceHighPass, ['frequency_hz', 'q'], [120, 0.707]);
    AddFx(LMix.Parts[1].Effects, ceChorus, ['rate_hz', 'depth_ms', 'mix'], [0.30, 4.2, 0.48]);
    AddFx(LMix.Parts[1].Effects, ceReverb, ['decay_seconds', 'damping', 'diffusion', 'width', 'mix'],
      [3.8, 0.36, 0.82, 1.0, 0.48]);
    AddFx(LMix.Parts[2].Effects, ceGain, ['gain_db'], [9.5]);
    AddFx(LMix.Parts[2].Effects, ceDelay, ['delay_ms', 'depth_ms', 'rate_hz', 'feedback', 'mix'],
      [420, 2.5, 0.30, 0.40, 0.34]);
    AddFx(LMix.Parts[2].Effects, ceReverb, ['decay_seconds', 'damping', 'diffusion', 'width', 'mix'],
      [3.5, 0.36, 0.80, 1.0, 0.44]);
    AddFx(LMix.Parts[4].Effects, ceGain, ['gain_db'], [4.0]);
    AddFx(LMix.Parts[4].Effects, ceReverb, ['decay_seconds', 'damping', 'diffusion', 'width', 'mix'],
      [2.2, 0.42, 0.78, 0.95, 0.42]);
    AddFx(LMix.Parts[5].Effects, ceGain, ['gain_db'], [9.5]);
    AddFx(LMix.Parts[5].Effects, ceLowPass, ['frequency_hz', 'q'], [SafeHz(11000), 0.707]);
    AddFx(LMix.MasterEffects, ceCompressor, ['threshold_db', 'ratio', 'attack_ms', 'release_ms', 'makeup_db'],
      [-15.5, 2.2, 24, 175, 7.2]);
  end;

  ValidateStemMixRecipe(LMix, ASampleRate);
  Result := TJSONObject.Create(['version', 1]);
  try
    LInstArr := TJSONArray.Create;
    Result.Add('instruments', LInstArr);
    for I := 0 to 2 do
      LInstArr.Add(EncodeStudioInstrumentRecipe(LRecipes[I]));
    Result.Add('mix', EncodeStudioMixRecipe(LMix));
  except
    Result.Free;
    raise;
  end;
end;

function EncodeStudioAcousticProfile(const AProfile: TAcousticProfile;
  const AFullPrecision: Boolean): TJSONObject;
var
  LScores: TAcousticFamilyScores;
  LScoreObj: TJSONObject;
  F: TAcousticTimbreFamily;
  function R3(const V: Double): Double;
  begin
    if AFullPrecision then Exit(V);
    Result := Round(V * 1000.0) / 1000.0;
  end;
  function R1(const V: Double): Double;
  begin
    if AFullPrecision then Exit(V);
    Result := Round(V * 10.0) / 10.0;
  end;
  function EncodeTimbreVec(const AVec: TTimbreVector): TJSONArray;
  begin
    Result := TJSONArray.Create;
    if not AVec.Valid then Exit;
    Result.Add(R3(AVec.Centroid01));
    Result.Add(R3(AVec.Spread01));
    Result.Add(R3(AVec.Flatness01));
    Result.Add(R3(AVec.OddHarmonic01));
    Result.Add(R3(AVec.HighHarmRoll01));
    Result.Add(R3(AVec.FormantF101));
    Result.Add(R3(AVec.FormantF201));
    Result.Add(R3(AVec.Inharmonicity01));
    Result.Add(R3(AVec.AttackSharp01));
    Result.Add(R3(AVec.SustainRatio01));
    Result.Add(R3(AVec.ModDepth01));
    Result.Add(R3(AVec.Grit01));
    Result.Add(R3(AVec.EnergyRms));
  end;
var
  LBandObj, LAuxObj: TJSONObject;
begin
  Result := TJSONObject.Create;
  Result.Add('format', 'pythian.acoustic.profile.v1');
  case AProfile.BandMeasurement of
    abmNativeRate: Result.Add('policy', AcousticProfilePolicy);
    abmLegacyStride: Result.Add('policy', PreviousAcousticProfilePolicy);
    abmMixed: Result.Add('policy', MixedAcousticProfilePolicy);
    abmUnknown: Result.Add('policy', 'unknown');
  end;
  Result.Add('experimental', True);
  Result.Add('valid', AProfile.Valid);
  Result.Add('version', AProfile.Version);
  Result.Add('brightness', R3(AProfile.Brightness01));
  Result.Add('sub_weight', R3(AProfile.SubWeight01));
  Result.Add('space_tail', R3(AProfile.SpaceTail01));
  Result.Add('stereo_width', R3(AProfile.StereoWidth01));
  Result.Add('grit', R3(AProfile.Grit01));
  Result.Add('punch', R3(AProfile.Punch01));
  Result.Add('sub_beat_drive', R3(AProfile.SubBeatDrive01));
  Result.Add('bass_pulse', R3(AProfile.BassPulse01));
  Result.Add('pluckiness', R3(AProfile.Pluckiness01));
  Result.Add('guitar_fuzz', R3(AProfile.GuitarFuzz01));
  Result.Add('cymbal_wash', R3(AProfile.CymbalWash01));
  Result.Add('harmonic_purity', R3(AProfile.HarmonicPurity01));
  Result.Add('attack_softness', R3(AProfile.AttackSoftness01));
  Result.Add('drum_presence', R3(AProfile.DrumPresence01));
  Result.Add('dynamic_range', R3(AProfile.DynamicRange01));
  Result.Add('swing_ratio', R3(AProfile.SwingRatio01));
  Result.Add('pulse_subdivision', AProfile.PulseSubdivision);
  Result.Add('triplet_feel', R3(AProfile.TripletFeel01));
  Result.Add('syncopation', R3(AProfile.Syncopation01));
  Result.Add('gallop_feel', R3(AProfile.GallopFeel01));
  Result.Add('rhythmic_rest', R3(AProfile.RhythmicRest01));
  Result.Add('meter_numerator', AProfile.MeterNumerator);
  Result.Add('meter_confidence', R3(AProfile.MeterConfidence01));
  Result.Add('coherence_triplet', R3(AProfile.TripletCoherence));
  Result.Add('coherence_sextuplet', R3(AProfile.SextupletCoherence));
  Result.Add('timbre_family', AcousticTimbreFamilyKey(AProfile.TimbreFamily));
  Result.Add('timbre_family_label', AcousticTimbreFamilyLabel(AProfile.TimbreFamily));
  LScoreObj := TJSONObject.Create;
  ScoreAcousticTimbreFamilies(AProfile, LScores);
  for F := Low(TAcousticTimbreFamily) to High(TAcousticTimbreFamily) do
    LScoreObj.Add(AcousticTimbreFamilyKey(F), R1(LScores[F]));
  Result.Add('family_scores', LScoreObj);
  if AFullPrecision then
  begin
    Result.Add('spectral_centroid_hz', AProfile.SpectralCentroidHz);
    Result.Add('rolloff85_hz', AProfile.Rolloff85Hz);
  end
  else
  begin
    Result.Add('spectral_centroid_hz', Round(AProfile.SpectralCentroidHz));
    Result.Add('rolloff85_hz', Round(AProfile.Rolloff85Hz));
  end;
  Result.Add('coherence_8th', R3(AProfile.EighthCoherence));
  Result.Add('coherence_16th', R3(AProfile.SixteenthCoherence));
  Result.Add('coherence_bass_8th', R3(AProfile.BassEighthCoherence));
  Result.Add('low_width', R3(AProfile.LowWidth01));
  Result.Add('mid_stereo_width', R3(AProfile.MidStereoWidth01));
  Result.Add('high_air_width', R3(AProfile.HighAirWidth01));
  Result.Add('mid_space_tail', R3(AProfile.MidSpaceTail01));
  Result.Add('key_down_bloom', R3(AProfile.KeyDownBloom01));
  Result.Add('echo_strength', R3(AProfile.EchoStrength01));
  Result.Add('echo_delay_beat_ratio', R3(AProfile.EchoDelayBeatRatio));
  Result.Add('modulation_depth', R3(AProfile.ModulationDepth01));
  Result.Add('sidechain_pump', R3(AProfile.SidechainPump01));
  Result.Add('drum_micro_jitter', R3(AProfile.DrumMicroJitter01));
  Result.Add('snare_layback', R3(AProfile.SnareLayback01));
  Result.Add('hat_subdiv_16th', R3(AProfile.HatSubdiv16th01));
  Result.Add('drum_dyn_contrast', R3(AProfile.DrumDynContrast01));
  if AProfile.HasBandTimbres then
  begin
    LBandObj := TJSONObject.Create;
    if AProfile.LowBand.Valid then LBandObj.Add('low', EncodeTimbreVec(AProfile.LowBand));
    if AProfile.MidBand.Valid then LBandObj.Add('mid', EncodeTimbreVec(AProfile.MidBand));
    if AProfile.HighBand.Valid then LBandObj.Add('high', EncodeTimbreVec(AProfile.HighBand));
    if AProfile.PercBand.Valid then LBandObj.Add('perc', EncodeTimbreVec(AProfile.PercBand));
    if AProfile.PercAux.Valid then
    begin
      LAuxObj := TJSONObject.Create;
      LAuxObj.Add('metallic', R3(AProfile.PercAux.Metallic01));
      LAuxObj.Add('metallic_hz', Round(AProfile.PercAux.MetallicHz));
      LAuxObj.Add('wood_click', R3(AProfile.PercAux.WoodClick01));
      LAuxObj.Add('shaker', R3(AProfile.PercAux.Shaker01));
      LAuxObj.Add('jingle', R3(AProfile.PercAux.Jingle01));
      LAuxObj.Add('low_punch', R3(AProfile.PercAux.LowPunch01));
      LAuxObj.Add('brush_air', R3(AProfile.PercAux.BrushAir01));
      LBandObj.Add('perc_aux', LAuxObj);
    end;
    Result.Add('band_timbres', LBandObj);
  end;
  if AProfile.HasBeatPhase then
  begin
    LBandObj := TJSONObject.Create;
    LBandObj.Add('all', TJSONArray.Create([
      R3(AProfile.BeatPhaseProfile[0]), R3(AProfile.BeatPhaseProfile[1]),
      R3(AProfile.BeatPhaseProfile[2]), R3(AProfile.BeatPhaseProfile[3]),
      R3(AProfile.BeatPhaseProfile[4]), R3(AProfile.BeatPhaseProfile[5]),
      R3(AProfile.BeatPhaseProfile[6]), R3(AProfile.BeatPhaseProfile[7]),
      R3(AProfile.BeatPhaseProfile[8]), R3(AProfile.BeatPhaseProfile[9]),
      R3(AProfile.BeatPhaseProfile[10]), R3(AProfile.BeatPhaseProfile[11])]));
    LBandObj.Add('low', TJSONArray.Create([
      R3(AProfile.BandBeatPhase[0, 0]), R3(AProfile.BandBeatPhase[0, 1]),
      R3(AProfile.BandBeatPhase[0, 2]), R3(AProfile.BandBeatPhase[0, 3]),
      R3(AProfile.BandBeatPhase[0, 4]), R3(AProfile.BandBeatPhase[0, 5]),
      R3(AProfile.BandBeatPhase[0, 6]), R3(AProfile.BandBeatPhase[0, 7]),
      R3(AProfile.BandBeatPhase[0, 8]), R3(AProfile.BandBeatPhase[0, 9]),
      R3(AProfile.BandBeatPhase[0, 10]), R3(AProfile.BandBeatPhase[0, 11])]));
    LBandObj.Add('mid', TJSONArray.Create([
      R3(AProfile.BandBeatPhase[1, 0]), R3(AProfile.BandBeatPhase[1, 1]),
      R3(AProfile.BandBeatPhase[1, 2]), R3(AProfile.BandBeatPhase[1, 3]),
      R3(AProfile.BandBeatPhase[1, 4]), R3(AProfile.BandBeatPhase[1, 5]),
      R3(AProfile.BandBeatPhase[1, 6]), R3(AProfile.BandBeatPhase[1, 7]),
      R3(AProfile.BandBeatPhase[1, 8]), R3(AProfile.BandBeatPhase[1, 9]),
      R3(AProfile.BandBeatPhase[1, 10]), R3(AProfile.BandBeatPhase[1, 11])]));
    LBandObj.Add('high', TJSONArray.Create([
      R3(AProfile.BandBeatPhase[2, 0]), R3(AProfile.BandBeatPhase[2, 1]),
      R3(AProfile.BandBeatPhase[2, 2]), R3(AProfile.BandBeatPhase[2, 3]),
      R3(AProfile.BandBeatPhase[2, 4]), R3(AProfile.BandBeatPhase[2, 5]),
      R3(AProfile.BandBeatPhase[2, 6]), R3(AProfile.BandBeatPhase[2, 7]),
      R3(AProfile.BandBeatPhase[2, 8]), R3(AProfile.BandBeatPhase[2, 9]),
      R3(AProfile.BandBeatPhase[2, 10]), R3(AProfile.BandBeatPhase[2, 11])]));
    Result.Add('beat_phase_profile', LBandObj);
  end;
  Result.Add('summary', AcousticProfileSummary(AProfile));
end;

function DecodeStudioAcousticProfile(const AValue: TJSONData): TAcousticProfile;
var
  LObj, LBandObj, LAuxObj: TJSONObject;
  LPolicy: String;
  LEchoRatio: Double;
  LPIdx: Integer;
  function Clamp01(const V: Double): Double;
  begin
    if V < 0.0 then Result := 0.0
    else if V > 1.0 then Result := 1.0
    else Result := V;
  end;
  function DecodeTimbreVec(const AData: TJSONData): TTimbreVector;
  var
    LA: TJSONArray;
  begin
    Result := DefaultTimbreVector;
    if (AData = nil) or (AData.JSONType <> jtArray) then Exit;
    LA := TJSONArray(AData);
    if LA.Count < 12 then Exit;
    Result.Valid := True;
    Result.Centroid01 := Clamp01(LA[0].AsFloat);
    Result.Spread01 := Clamp01(LA[1].AsFloat);
    Result.Flatness01 := Clamp01(LA[2].AsFloat);
    Result.OddHarmonic01 := Clamp01(LA[3].AsFloat);
    Result.HighHarmRoll01 := Clamp01(LA[4].AsFloat);
    Result.FormantF101 := Clamp01(LA[5].AsFloat);
    Result.FormantF201 := Clamp01(LA[6].AsFloat);
    Result.Inharmonicity01 := Clamp01(LA[7].AsFloat);
    Result.AttackSharp01 := Clamp01(LA[8].AsFloat);
    Result.SustainRatio01 := Clamp01(LA[9].AsFloat);
    Result.ModDepth01 := Clamp01(LA[10].AsFloat);
    Result.Grit01 := Clamp01(LA[11].AsFloat);
    if LA.Count >= 13 then Result.EnergyRms := Max(0.0, LA[12].AsFloat);
    ValidateTimbreVector(Result);
  end;
begin
  Result := DefaultAcousticProfile;
  if (AValue = nil) or (AValue.JSONType <> jtObject) then Exit;
  LObj := TJSONObject(AValue);
  if not LObj.Get('valid', False) then Exit;
  Result.Valid := True;
  Result.Version := LObj.Get('version', AcousticProfileVersion);
  Result.Brightness01 := Clamp01(LObj.Get('brightness', 0.50));
  Result.SubWeight01 := Clamp01(LObj.Get('sub_weight', 0.45));
  Result.SpaceTail01 := Clamp01(LObj.Get('space_tail', 0.45));
  Result.StereoWidth01 := Clamp01(LObj.Get('stereo_width', 0.50));
  Result.Grit01 := Clamp01(LObj.Get('grit', 0.30));
  Result.Punch01 := Clamp01(LObj.Get('punch', 0.50));
  Result.SubBeatDrive01 := Clamp01(LObj.Get('sub_beat_drive', 0.25));
  Result.BassPulse01 := Clamp01(LObj.Get('bass_pulse', 0.35));
  Result.Pluckiness01 := Clamp01(LObj.Get('pluckiness', 0.35));
  Result.GuitarFuzz01 := Clamp01(LObj.Get('guitar_fuzz', 0.20));
  Result.CymbalWash01 := Clamp01(LObj.Get('cymbal_wash', 0.20));
  Result.HarmonicPurity01 := Clamp01(LObj.Get('harmonic_purity', 0.55));
  Result.AttackSoftness01 := Clamp01(LObj.Get('attack_softness', 0.45));
  Result.DrumPresence01 := Clamp01(LObj.Get('drum_presence', 0.40));
  Result.DynamicRange01 := Clamp01(LObj.Get('dynamic_range', 0.35));
  Result.SwingRatio01 := Clamp01(LObj.Get('swing_ratio', 0.0));
  Result.PulseSubdivision := LObj.Get('pulse_subdivision', 2);
  if not (Result.PulseSubdivision in [1, 2, 3, 4, 6]) then Result.PulseSubdivision := 2;
  Result.TripletFeel01 := Clamp01(LObj.Get('triplet_feel', 0.0));
  Result.Syncopation01 := Clamp01(LObj.Get('syncopation', 0.25));
  Result.GallopFeel01 := Clamp01(LObj.Get('gallop_feel', 0.0));
  Result.RhythmicRest01 := Clamp01(LObj.Get('rhythmic_rest', 0.15));
  Result.MeterNumerator := LObj.Get('meter_numerator', 4);
  if not (Result.MeterNumerator in [2, 3, 4, 5, 6, 7]) then Result.MeterNumerator := 4;
  Result.MeterConfidence01 := Clamp01(LObj.Get('meter_confidence', 0.0));
  Result.TripletCoherence := Max(0.0, LObj.Get('coherence_triplet', 0.0));
  Result.SextupletCoherence := Max(0.0, LObj.Get('coherence_sextuplet', 0.0));
  { v16 changed how new windows are measured. A saved v15 family is
    still a valid decision. Only the analysis cache requires v16. }
  LPolicy := LObj.Get('policy', '');
  if LPolicy = AcousticProfilePolicy then Result.BandMeasurement := abmNativeRate
  else if LPolicy = PreviousAcousticProfilePolicy then Result.BandMeasurement := abmLegacyStride
  else if LPolicy = MixedAcousticProfilePolicy then Result.BandMeasurement := abmMixed
  else Result.BandMeasurement := abmUnknown;
  if (Result.BandMeasurement = abmUnknown) or
     (not TryParseAcousticTimbreFamily(LObj.Get('timbre_family', ''), Result.TimbreFamily)) then
    Result.TimbreFamily := ClassifyAcousticTimbreFamily(Result);
  Result.SpectralCentroidHz := Max(0.0, LObj.Get('spectral_centroid_hz', 1400.0));
  Result.Rolloff85Hz := Max(0.0, LObj.Get('rolloff85_hz', 2800.0));
  Result.EighthCoherence := Max(0.0, LObj.Get('coherence_8th', 0.0));
  Result.SixteenthCoherence := Max(0.0, LObj.Get('coherence_16th', 0.0));
  Result.BassEighthCoherence := Max(0.0, LObj.Get('coherence_bass_8th', 0.0));
  Result.LowWidth01 := Clamp01(LObj.Get('low_width', 0.0));
  Result.MidStereoWidth01 := Clamp01(LObj.Get('mid_stereo_width', 0.0));
  Result.HighAirWidth01 := Clamp01(LObj.Get('high_air_width', 0.0));
  Result.MidSpaceTail01 := Clamp01(LObj.Get('mid_space_tail', 0.0));
  Result.KeyDownBloom01 := Clamp01(LObj.Get('key_down_bloom', 0.0));
  Result.EchoStrength01 := Clamp01(LObj.Get('echo_strength', 0.0));
  Result.ModulationDepth01 := Clamp01(LObj.Get('modulation_depth', 0.0));
  Result.SidechainPump01 := Clamp01(LObj.Get('sidechain_pump', 0.0));
  Result.DrumMicroJitter01 := Clamp01(LObj.Get('drum_micro_jitter', 0.25));
  Result.SnareLayback01 := Clamp01(LObj.Get('snare_layback', 0.25));
  Result.HatSubdiv16th01 := Clamp01(LObj.Get('hat_subdiv_16th', 0.15));
  Result.DrumDynContrast01 := Clamp01(LObj.Get('drum_dyn_contrast', 0.50));
  LEchoRatio := LObj.Get('echo_delay_beat_ratio', 0.75);
  if IsNan(LEchoRatio) or IsInfinite(LEchoRatio) or (LEchoRatio <= 0.0) then
    Result.EchoDelayBeatRatio := 0.75
  else if LEchoRatio < 0.625 then
    Result.EchoDelayBeatRatio := 0.50
  else if LEchoRatio < 0.875 then
    Result.EchoDelayBeatRatio := 0.75
  else if LEchoRatio < 1.25 then
    Result.EchoDelayBeatRatio := 1.00
  else
    Result.EchoDelayBeatRatio := 1.50;
  if (LObj.Find('band_timbres') <> nil) and (LObj.Find('band_timbres').JSONType = jtObject) then
  begin
    LBandObj := LObj.Objects['band_timbres'];
    Result.LowBand := DecodeTimbreVec(LBandObj.Find('low'));
    Result.MidBand := DecodeTimbreVec(LBandObj.Find('mid'));
    Result.HighBand := DecodeTimbreVec(LBandObj.Find('high'));
    Result.PercBand := DecodeTimbreVec(LBandObj.Find('perc'));
    if (LBandObj.Find('perc_aux') <> nil) and (LBandObj.Find('perc_aux').JSONType = jtObject) then
    begin
      LAuxObj := LBandObj.Objects['perc_aux'];
      Result.PercAux.Valid := True;
      Result.PercAux.Metallic01 := Clamp01(LAuxObj.Get('metallic', 0.0));
      Result.PercAux.MetallicHz := Max(200.0, Min(6000.0, LAuxObj.Get('metallic_hz', 720.0)));
      Result.PercAux.WoodClick01 := Clamp01(LAuxObj.Get('wood_click', 0.0));
      Result.PercAux.Shaker01 := Clamp01(LAuxObj.Get('shaker', 0.0));
      Result.PercAux.Jingle01 := Clamp01(LAuxObj.Get('jingle', 0.0));
      Result.PercAux.LowPunch01 := Clamp01(LAuxObj.Get('low_punch', 0.0));
      Result.PercAux.BrushAir01 := Clamp01(LAuxObj.Get('brush_air', 0.0));
      ValidatePercussionAuxSignature(Result.PercAux);
    end;
    Result.HasBandTimbres := Result.LowBand.Valid or Result.MidBand.Valid or
      Result.HighBand.Valid or Result.PercBand.Valid;
  end;
  if (LObj.Find('beat_phase_profile') <> nil) and (LObj.Find('beat_phase_profile').JSONType = jtObject) then
  begin
    LBandObj := LObj.Objects['beat_phase_profile'];
    if (LBandObj.Find('all') <> nil) and (LBandObj.Find('all').JSONType = jtArray) and
       (LBandObj.Arrays['all'].Count >= 12) then
    begin
      Result.HasBeatPhase := True;
      for LPIdx := 0 to 11 do
        Result.BeatPhaseProfile[LPIdx] := Clamp01(LBandObj.Arrays['all'][LPIdx].AsFloat);
      if (LBandObj.Find('low') <> nil) and (LBandObj.Find('low').JSONType = jtArray) and (LBandObj.Arrays['low'].Count >= 12) then
        for LPIdx := 0 to 11 do
          Result.BandBeatPhase[0, LPIdx] := Clamp01(LBandObj.Arrays['low'][LPIdx].AsFloat);
      if (LBandObj.Find('mid') <> nil) and (LBandObj.Find('mid').JSONType = jtArray) and (LBandObj.Arrays['mid'].Count >= 12) then
        for LPIdx := 0 to 11 do
          Result.BandBeatPhase[1, LPIdx] := Clamp01(LBandObj.Arrays['mid'][LPIdx].AsFloat);
      if (LBandObj.Find('high') <> nil) and (LBandObj.Find('high').JSONType = jtArray) and (LBandObj.Arrays['high'].Count >= 12) then
        for LPIdx := 0 to 11 do
          Result.BandBeatPhase[2, LPIdx] := Clamp01(LBandObj.Arrays['high'][LPIdx].AsFloat);
    end;
  end;
  ValidateAcousticProfile(Result);
end;

procedure StudioKitLevels(const APresence: Double; out AKick, ASnare, AHat: Integer);
var
  Strength: Double;
begin
  Strength := Min(1.0, APresence * 1.35);
  AKick := Round(62.0 + 26.0 * Strength);
  ASnare := Round(58.0 + 30.0 * Strength);
  AHat := Round(44.0 + 28.0 * Strength);
end;

procedure StudioProposeInstrumentsFromAcoustics(const AProfile: TAcousticProfile;
  const AStyleHint: String; out AInst0, AInst1, AInst2: String;
  out ALevel0, ALevel1, ALevel2, ALevel3, ALevel4, ALevel5: Integer;
  out AReason: String);
var
  LHint: String;
  LFamily, LSecond, LF: TAcousticTimbreFamily;
  LScores: TAcousticFamilyScores;
  LIsSpaciousBlues, LHasHybrid: Boolean;
  LDr, LDrv: Double;
  LBassM, LHarmM, LLeadM: TInstrumentMatches;
  LKitM: TPercussionKitMatches;
  LMixCtx: TFullMixAcousticContext;
  LHarmProb, LBassActivity, LLowPulse: Double;
begin
  LSecond := atfElectronicSynth;
  LHasHybrid := False;
  if AProfile.Valid and AProfile.HasBandTimbres then
  begin
    { Universal full-catalog 12D pure-DSP acoustic-space classification across
      all 104 curated instruments (Bass=LowBand, Harmony=MidBand, Lead=HighBand)
      with continuous physical full-mix acoustic context (zero genre labels).
      Always marked Experimental and overridable by the operator. }
    LMixCtx := AcousticProfileToMixContext(AProfile);
    LBassM := ScoreCatalogInstrumentsForContext(AProfile.LowBand, LMixCtx, irBass, 3, 0.22);
    LHarmM := ScoreCatalogInstrumentsForContext(AProfile.MidBand, LMixCtx, irHarmony, 3, 0.22);
    LLeadM := ScoreCatalogInstrumentsForContext(AProfile.HighBand, LMixCtx, irLead, 3, 0.22);
    LKitM := ScorePercussionKitsForContext(AProfile.PercBand, AProfile.PercAux, LMixCtx, 0.26);
    if (Length(LBassM) > 0) and (Length(LHarmM) > 0) and (Length(LLeadM) > 0) then
    begin
      AInst0 := LBassM[0].InstrumentId;
      AInst1 := LHarmM[0].InstrumentId;
      LHarmProb := LHarmM[0].Probability;
      AInst2 := LLeadM[0].InstrumentId;
      { In a full-band mix with drums, when Harmony and Lead top-1 tie on the
        same instrument while Harmony #2 is acoustically near-tied (<= 0.035),
        pair the close #2 Harmony voice for natural two-part timbre separation
        (e.g. crunch-guitar rhythm + fuzz-guitar lead, or lofi-keys + jazz-guitar). }
      if (AProfile.DrumPresence01 >= 0.25) and (AInst1 = AInst2) and
         (Length(LHarmM) >= 2) and (LHarmM[1].InstrumentId <> AInst2) and
         (LHarmM[1].Distance <= LHarmM[0].Distance + 0.08) then
      begin
        AInst1 := LHarmM[1].InstrumentId;
        LHarmProb := LHarmM[1].Probability;
      end;
      LDrv := AProfile.DrumPresence01;
      { A low part inferred from sustained key harmonics needs less space
        than an independent pulsing bass. Leave room for repeated low
        attacks by backing off the sustained accompaniment. }
      LBassActivity := Min(1.0, Max(AProfile.BassPulse01, Max(AProfile.SubBeatDrive01, LDrv)) * 2.0);
      LLowPulse := AProfile.SubWeight01 * AProfile.SubBeatDrive01;
      ALevel0 := Round(20 + 60 * LBassActivity + 12 * LLowPulse);
      ALevel1 := Round(82 - 46 * LLowPulse);
      ALevel2 := Round(100 - 16 * LBassActivity - 16 * LLowPulse);
      if LDrv < 0.18 then
      begin
        ALevel3 := 0; ALevel4 := 0; ALevel5 := 0;
      end
      else
        StudioKitLevels(LDrv, ALevel3, ALevel4, ALevel5);
      if Length(LKitM) > 0 then
        AReason := Format('Experimental pure-DSP catalog match (Bass %s %d%%, Harm %s %d%%, Lead %s %d%%, Kit %s %d%%).',
          [AInst0, Round(LBassM[0].Probability * 100),
           AInst1, Round(LHarmProb * 100),
           AInst2, Round(LLeadM[0].Probability * 100),
           LKitM[0].Key, Round(LKitM[0].Probability * 100)])
      else
        AReason := Format('Experimental pure-DSP catalog match (Bass %s %d%%, Harm %s %d%%, Lead %s %d%%).',
          [AInst0, Round(LBassM[0].Probability * 100),
           AInst1, Round(LHarmProb * 100),
           AInst2, Round(LLeadM[0].Probability * 100)]);
      Exit;
    end;
  end;
  if AProfile.Valid then
  begin
    LFamily := AProfile.TimbreFamily;
    ScoreAcousticTimbreFamilies(AProfile, LScores);
    for LF := Low(TAcousticTimbreFamily) to High(TAcousticTimbreFamily) do
      if (LF <> LFamily) and ((not LHasHybrid) or (LScores[LF] > LScores[LSecond])) then
      begin
        LSecond := LF;
        LHasHybrid := True;
      end;
    { Detect genuinely multi-family acoustic blends (e.g. Lo-Fi + Stoner Rock,
      Piano + Rock, Strings + Synth) so weighted cross-song blends form true
      hybrid ensembles rather than jumping over a binary cliff! }
    LHasHybrid := LHasHybrid and (LScores[LSecond] >= 28.0) and
      (LScores[LSecond] >= LScores[LFamily] * 0.58);
  end
  else
  begin
    LHint := LowerCase(Trim(AStyleHint));
    if (Pos('stoner', LHint) > 0) or (Pos('rock', LHint) > 0) or
       (Pos('metal', LHint) > 0) or (Pos('fuzz', LHint) > 0) or
       (Pos('doom', LHint) > 0) or (Pos('blues', LHint) > 0) or
       (Pos('guitar', LHint) > 0) then
      LFamily := atfRockGuitar
    else if (Pos('piano', LHint) > 0) or (Pos('sonata', LHint) > 0) or
            (Pos('chopin', LHint) > 0) or (Pos('debussy', LHint) > 0) or
            (Pos('classical', LHint) > 0) then
      LFamily := atfAcousticPiano
    else if (Pos('string', LHint) > 0) or (Pos('chamber', LHint) > 0) or
            (Pos('orchestr', LHint) > 0) or (Pos('cello', LHint) > 0) or
            (Pos('symphon', LHint) > 0) then
      LFamily := atfChamberStrings
    else if (Pos('lofi', LHint) > 0) or (Pos('lo-fi', LHint) > 0) or
            (Pos('jazz', LHint) > 0) or (Pos('indie', LHint) > 0) or
            (Pos('acoustic', LHint) > 0) or (Pos('folk', LHint) > 0) then
      LFamily := atfCleanPlucked
    else if (Pos('ambient', LHint) > 0) or (Pos('drone', LHint) > 0) then
      LFamily := atfAmbientWash
    else
      LFamily := atfElectronicSynth;
  end;

  LDr := 0.50;
  if AProfile.Valid then LDr := AProfile.DrumPresence01;

  case LFamily of
    atfAcousticPiano:
    begin
      AInst0 := 'grand-piano';
      AInst1 := 'grand-piano';
      AInst2 := 'grand-piano';
      ALevel0 := 82; ALevel1 := 80; ALevel2 := 86;
      if (not AProfile.Valid) or (LDr < 0.22) then
      begin
        ALevel3 := 0; ALevel4 := 0; ALevel5 := 0;
        AReason := Format('Experimental pure-DSP proposal (%s): high harmonic purity (Pur %d%%, Dyn %d%%, Dr %d%%) -> hammered grand piano ensemble with zero synthetic drums.',
          [AcousticTimbreFamilyLabel(LFamily),
           Round(AProfile.HarmonicPurity01 * 100), Round(AProfile.DynamicRange01 * 100), Round(LDr * 100)]);
      end
      else
      begin
        ALevel3 := Round(66.0 * Min(1.0, LDr * 1.45));
        ALevel4 := Round(62.0 * Min(1.0, LDr * 1.45));
        ALevel5 := Round(48.0 * Min(1.0, LDr * 1.45));
        AReason := Format('Experimental pure-DSP proposal (%s): hammered acoustic piano with measured percussion (Pur %d%%, Dyn %d%%, Dr %d%%) -> grand piano + proportional acoustic rhythm.',
          [AcousticTimbreFamilyLabel(LFamily),
           Round(AProfile.HarmonicPurity01 * 100), Round(AProfile.DynamicRange01 * 100), Round(LDr * 100)]);
      end;
    end;
    atfChamberStrings:
    begin
      AInst0 := 'cello-bass';
      AInst1 := 'bowed-strings';
      if AProfile.Valid and (AProfile.Brightness01 >= 0.42) and (AProfile.AttackSoftness01 < 0.72) then
        AInst2 := 'warm-brass'
      else
        AInst2 := 'bowed-strings';
      ALevel0 := 80; ALevel1 := 82; ALevel2 := 84;
      if (not AProfile.Valid) or (LDr < 0.22) then
      begin
        ALevel3 := 0; ALevel4 := 0; ALevel5 := 0;
        AReason := Format('Experimental pure-DSP proposal (%s): soft bowed sustain & high purity (Pur %d%%, Soft %d%%, Dr %d%%) -> cello bass + bowed strings chamber ensemble (drumless).',
          [AcousticTimbreFamilyLabel(LFamily),
           Round(AProfile.HarmonicPurity01 * 100), Round(AProfile.AttackSoftness01 * 100), Round(LDr * 100)]);
      end
      else
      begin
        ALevel3 := Round(64.0 * Min(1.0, LDr * 1.4));
        ALevel4 := Round(58.0 * Min(1.0, LDr * 1.4));
        ALevel5 := Round(44.0 * Min(1.0, LDr * 1.4));
        AReason := Format('Experimental pure-DSP proposal (%s): orchestral sustain with percussion (Pur %d%%, Soft %d%%, Dr %d%%) -> cello bass + bowed strings + subtle percussion.',
          [AcousticTimbreFamilyLabel(LFamily),
           Round(AProfile.HarmonicPurity01 * 100), Round(AProfile.AttackSoftness01 * 100), Round(LDr * 100)]);
      end;
    end;
    atfRockGuitar:
    begin
      LIsSpaciousBlues := AProfile.Valid and
        (AProfile.Grit01 < 0.40) and
        (AProfile.SpaceTail01 >= 0.50) and
        (AProfile.SubBeatDrive01 < 0.25) and
        (AProfile.Punch01 < 0.42);
      if LIsSpaciousBlues then
      begin
        AInst0 := 'picked-rock-bass';
        AInst1 := 'clean-guitar';
        AInst2 := 'fuzz-guitar';
        ALevel0 := 76; ALevel1 := 82; ALevel2 := 82;
        ALevel3 := 82; ALevel4 := 88; ALevel5 := 70;
        AReason := Format('Experimental pure-DSP proposal (%s - Spacious Blues-Psych): atmospheric guitar space (Sp %d%%, Grit %d%%, Gtr %d%%, Dr %d%%) -> edge-of-breakup tube rhythm guitar + expressive bending lead guitar + picked bass + live acoustic kit.',
          [AcousticTimbreFamilyLabel(LFamily),
           Round(AProfile.SpaceTail01 * 100), Round(AProfile.Grit01 * 100), Round(AProfile.GuitarFuzz01 * 100), Round(LDr * 100)]);
      end
      else
      begin
        AInst0 := 'picked-rock-bass';
        AInst1 := 'crunch-guitar';
        AInst2 := 'fuzz-guitar';
        ALevel0 := 78; ALevel1 := 84; ALevel2 := 82;
        ALevel3 := 84; ALevel4 := 92; ALevel5 := 74;
        AReason := Format('Experimental pure-DSP proposal (%s): saturated guitar wall (Gtr %d%%, Grit %d%%, Cym %d%%, Dr %d%%) -> crunch 4x12 rhythm guitar + expressive bending fuzz lead + picked rock bass + live acoustic kit.',
          [AcousticTimbreFamilyLabel(LFamily),
           Round(AProfile.GuitarFuzz01 * 100), Round(AProfile.Grit01 * 100), Round(AProfile.CymbalWash01 * 100), Round(LDr * 100)]);
      end;
    end;
    atfCleanPlucked:
    begin
      if AProfile.Valid and (AProfile.Brightness01 <= 0.28) then
      begin
        AInst0 := 'sub-bass';
        AInst1 := 'lofi-keys';
        AInst2 := 'clean-guitar';
        ALevel0 := 78; ALevel1 := 82; ALevel2 := 74;
        if LDr < 0.18 then
        begin
          ALevel3 := 0; ALevel4 := 0; ALevel5 := 0;
        end
        else
        begin
          ALevel3 := 76; ALevel4 := 72; ALevel5 := 54;
        end;
        AReason := Format('Experimental pure-DSP proposal (%s): dark warm tone (B %d%%, Plk %d%%, Dr %d%%) -> lo-fi keys + clean electric guitar + sub bass.',
          [AcousticTimbreFamilyLabel(LFamily),
           Round(AProfile.Brightness01 * 100), Round(AProfile.Pluckiness01 * 100), Round(LDr * 100)]);
      end
      else
      begin
        AInst0 := 'picked-rock-bass';
        AInst1 := 'clean-guitar';
        AInst2 := 'plucked-string';
        ALevel0 := 80; ALevel1 := 80; ALevel2 := 78;
        if LDr < 0.18 then
        begin
          ALevel3 := 0; ALevel4 := 0; ALevel5 := 0;
        end
        else
        begin
          ALevel3 := 80; ALevel4 := 78; ALevel5 := 62;
        end;
        AReason := Format('Experimental pure-DSP proposal (%s): bright clean plucks (B %d%%, Plk %d%%, Dr %d%%) -> clean electric guitar + plucked lead + picked bass.',
          [AcousticTimbreFamilyLabel(LFamily),
           Round(AProfile.Brightness01 * 100), Round(AProfile.Pluckiness01 * 100), Round(LDr * 100)]);
      end;
    end;
    atfAmbientWash:
    begin
      AInst0 := 'sub-bass';
      AInst1 := 'moving-pad';
      AInst2 := 'soft-lead';
      ALevel0 := 76; ALevel1 := 84; ALevel2 := 68;
      if AProfile.Valid and (LDr < 0.18) then
      begin
        ALevel3 := 0; ALevel4 := 0; ALevel5 := 0;
      end
      else
      begin
        ALevel3 := 54; ALevel4 := 48; ALevel5 := 36;
      end;
      AReason := Format('Experimental pure-DSP proposal (%s): spacious low-grit wash (Sp %d%%, Grit %d%%, Dr %d%%) -> moving wavetable pad + soft unison lead.',
        [AcousticTimbreFamilyLabel(LFamily),
         Round(AProfile.SpaceTail01 * 100), Round(AProfile.Grit01 * 100), Round(LDr * 100)]);
    end;
  else
    begin
      if AProfile.Valid and (AProfile.Brightness01 <= 0.14) and
         (AProfile.PulseSubdivision < 4) and (AProfile.Grit01 <= 0.28) and
         (AProfile.SubWeight01 >= 0.38) and
         ((AProfile.SubBeatDrive01 <= 0.50) or (AProfile.AttackSoftness01 >= 0.62)) then
      begin
        AInst0 := 'sub-bass';
        AInst1 := 'lofi-keys';
        AInst2 := 'soft-lead';
        ALevel0 := 80; ALevel1 := 82; ALevel2 := 72;
        ALevel3 := 78; ALevel4 := 74; ALevel5 := 54;
        AReason := Format('Experimental pure-DSP proposal (%s - Warm Dark Lo-Fi Beat): dark mellow sub-weighted groove (B %d%%, Sub %d%%, Soft %d%%, Dr %d%%) -> sub bass + warm lo-fi keys + soft lead.',
          [AcousticTimbreFamilyLabel(LFamily),
           Round(AProfile.Brightness01 * 100), Round(AProfile.SubWeight01 * 100),
           Round(AProfile.AttackSoftness01 * 100), Round(LDr * 100)]);
      end
      else
      begin
        AInst0 := 'analog-bass';
        AInst1 := 'unison-pad';
        AInst2 := 'soft-lead';
        ALevel0 := 84; ALevel1 := 86; ALevel2 := 86;
        ALevel3 := 74; ALevel4 := 80; ALevel5 := 74;
        AReason := Format('Experimental pure-DSP proposal (%s): sub-heavy/pulsing synth profile (Sub %d%%, Drive %d%%, Sp %d%%) -> analog bass + unison pad + stereo unison lead.',
          [AcousticTimbreFamilyLabel(LFamily),
           Round(AProfile.SubWeight01 * 100), Round(AProfile.SubBeatDrive01 * 100), Round(AProfile.SpaceTail01 * 100)]);
      end;
    end;
  end;

  { Continuous Hybrid Multi-Family Ensemble: when two distinct acoustic worlds
    score strongly together (e.g. Lo-Fi + Stoner Rock, Piano + Rock, Strings + Synth),
    weave the secondary family's signature timbre into the ensemble! }
  if LHasHybrid then
  begin
    if ((LFamily in [atfElectronicSynth, atfCleanPlucked, atfAmbientWash]) and (LSecond = atfRockGuitar)) or
       ((LFamily = atfRockGuitar) and (LSecond in [atfElectronicSynth, atfCleanPlucked, atfAmbientWash])) then
    begin
      if LFamily = atfRockGuitar then
      begin
        AInst0 := 'sub-bass';
        if (AProfile.Brightness01 <= 0.18) then
          AInst1 := 'lofi-keys'
        else
          AInst1 := 'crunch-guitar';
        AInst2 := 'fuzz-guitar';
      end
      else
      begin
        if AInst1 = 'moving-pad' then AInst1 := 'lofi-keys';
        AInst2 := 'fuzz-guitar';
      end;
      ALevel0 := 78; ALevel1 := 78; ALevel2 := 78;
      if LDr >= 0.18 then
      begin
        ALevel3 := 84; ALevel4 := 82; ALevel5 := 64;
      end;
      AReason := Format('Experimental pure-DSP hybrid blend (%s %.0f%% + %s %.0f%%, Dr %d%%) -> %s + %s + %s.',
        [AcousticTimbreFamilyLabel(LFamily), LScores[LFamily],
         AcousticTimbreFamilyLabel(LSecond), LScores[LSecond],
         Round(LDr * 100), AInst0, AInst1, AInst2]);
    end
    else if ((LFamily = atfAcousticPiano) and (LSecond = atfRockGuitar)) or
            ((LFamily = atfRockGuitar) and (LSecond = atfAcousticPiano)) then
    begin
      AInst0 := 'picked-rock-bass';
      AInst1 := 'grand-piano';
      AInst2 := 'fuzz-guitar';
      ALevel0 := 78; ALevel1 := 76; ALevel2 := 80;
      AReason := Format('Experimental pure-DSP hybrid blend (%s %.0f%% + %s %.0f%%) -> %s + %s + %s.',
        [AcousticTimbreFamilyLabel(LFamily), LScores[LFamily],
         AcousticTimbreFamilyLabel(LSecond), LScores[LSecond],
         AInst0, AInst1, AInst2]);
    end
    else if ((LFamily = atfAcousticPiano) and (LSecond in [atfElectronicSynth, atfAmbientWash])) or
            ((LFamily in [atfElectronicSynth, atfAmbientWash]) and (LSecond = atfAcousticPiano)) then
    begin
      AInst0 := 'analog-bass';
      AInst1 := 'unison-pad';
      AInst2 := 'grand-piano';
      ALevel0 := 78; ALevel1 := 74; ALevel2 := 84;
      AReason := Format('Experimental pure-DSP hybrid blend (%s %.0f%% + %s %.0f%%) -> %s + %s + %s.',
        [AcousticTimbreFamilyLabel(LFamily), LScores[LFamily],
         AcousticTimbreFamilyLabel(LSecond), LScores[LSecond],
         AInst0, AInst1, AInst2]);
    end
    else if ((LFamily = atfChamberStrings) and (LSecond = atfRockGuitar)) or
            ((LFamily = atfRockGuitar) and (LSecond = atfChamberStrings)) then
    begin
      AInst0 := 'picked-rock-bass';
      AInst1 := 'bowed-strings';
      AInst2 := 'fuzz-guitar';
      ALevel0 := 78; ALevel1 := 76; ALevel2 := 80;
      AReason := Format('Experimental pure-DSP hybrid blend (%s %.0f%% + %s %.0f%%) -> %s + %s + %s.',
        [AcousticTimbreFamilyLabel(LFamily), LScores[LFamily],
         AcousticTimbreFamilyLabel(LSecond), LScores[LSecond],
         AInst0, AInst1, AInst2]);
    end
    else if (((LFamily = atfAcousticPiano) and (LSecond = atfChamberStrings)) or
             ((LFamily = atfChamberStrings) and (LSecond = atfAcousticPiano))) and
            (AProfile.AttackSoftness01 >= 0.58) then
    begin
      AInst0 := 'cello-bass';
      AInst1 := 'bowed-strings';
      AInst2 := 'grand-piano';
      ALevel0 := 78; ALevel1 := 78; ALevel2 := 84;
      AReason := Format('Experimental pure-DSP hybrid blend (%s %.0f%% + %s %.0f%%) -> %s + %s + %s.',
        [AcousticTimbreFamilyLabel(LFamily), LScores[LFamily],
         AcousticTimbreFamilyLabel(LSecond), LScores[LSecond],
         AInst0, AInst1, AInst2]);
    end;
  end;
end;

function StudioCleanCompanionParts(const AProfile: TAcousticProfile;
  const ASampleRate: Integer): TPartMixRecipes;
var
  LB, LSpace, LWidth: Double;
  function SafeHz(const AHz: Double): Double;
  begin
    Result := Max(40.0, Min(ToFloat64(ASampleRate) * 0.42, AHz));
  end;
  function Lerp(const A, B, T: Double): Double;
  begin
    Result := A + (B - A) * Max(0.0, Min(1.0, T));
  end;
  procedure AddFx(var AList: TEffectRecipes; const AKind: TCatalogEffect;
    const AKeys: array of String; const AValues: array of Double);
  var
    LAt, I, J: Integer;
    LDef: TEffectDefinition;
    LRec: TCatalogEffectRecipe;
  begin
    LRec := DefaultEffectRecipe(AKind);
    LDef := EffectDefinition(AKind);
    for I := 0 to High(AKeys) do
      for J := 0 to High(LDef.Parameters) do
        if LDef.Parameters[J].Key = AKeys[I] then
          LRec.Settings.Values[J] := AValues[I];
    LAt := Length(AList);
    SetLength(AList, LAt + 1);
    AList[LAt] := LRec;
  end;
begin
  Result := nil;
  SetLength(Result, 3);
  if AProfile.Valid then
  begin
    LB := AProfile.Brightness01;
    LSpace := Max(AProfile.SpaceTail01, AProfile.MidSpaceTail01);
    LWidth := AProfile.StereoWidth01;
  end
  else
  begin
    LB := 0.50;
    LSpace := 0.42;
    LWidth := 0.50;
  end;
  { Clean Bass companion bus: parity with driven bass bus so fingered/clean bass
    holds solid sub & low-mid foundation alongside driven rhythm guitars }
  Result[0] := Default(TPartMixRecipe);
  Result[0].Gain := 1.0;
  Result[0].Pan := -0.06;
  AddFx(Result[0].Effects, ceHighPass, ['frequency_hz', 'q'], [34.0, 0.707]);
  AddFx(Result[0].Effects, ceLowShelf, ['frequency_hz', 'gain_db'], [78.0, Lerp(2.4, 4.2, Max(AProfile.SubWeight01, 0.35))]);
  AddFx(Result[0].Effects, ceLowPass, ['frequency_hz', 'q'], [SafeHz(Lerp(2200.0, 3600.0, LB)), 0.72]);
  AddFx(Result[0].Effects, ceGain, ['gain_db'], [Lerp(7.8, 9.2, Max(AProfile.SubWeight01, 0.35))]);
  AddFx(Result[0].Effects, ceReverb, ['decay_seconds', 'damping', 'diffusion', 'width', 'mix'],
    [Lerp(0.85, 1.55, LSpace), Lerp(0.52, 0.36, LB), 0.72, Lerp(0.80, 0.92, LWidth), Lerp(0.08, 0.16, LSpace)]);

  { Clean Harmony companion bus: warm body & studio loudness parity so clean dynamic
    verses sit naturally -2..-3 dB under driven walls rather than plunging -10 dB }
  Result[1] := Default(TPartMixRecipe);
  Result[1].Gain := 1.0;
  Result[1].Pan := 0.08;
  AddFx(Result[1].Effects, ceHighPass, ['frequency_hz', 'q'], [88.0, 0.707]);
  AddFx(Result[1].Effects, ceLowShelf, ['frequency_hz', 'gain_db'], [185.0, 1.8]);
  AddFx(Result[1].Effects, ceHighShelf, ['frequency_hz', 'gain_db'], [SafeHz(2800.0), Lerp(1.2, 3.0, LB)]);
  AddFx(Result[1].Effects, ceGain, ['gain_db'], [9.5]);
  AddFx(Result[1].Effects, ceReverb, ['decay_seconds', 'damping', 'diffusion', 'width', 'mix'],
    [Lerp(1.35, 2.35, LSpace), Lerp(0.44, 0.30, LB), 0.78, Lerp(0.90, 1.0, LWidth), Lerp(0.20, 0.32, LSpace)]);

  { Clean Lead companion bus (flutes, winds, acoustic strings, clean electric guitar) }
  Result[2] := Default(TPartMixRecipe);
  Result[2].Gain := 1.0;
  Result[2].Pan := 0.14;
  AddFx(Result[2].Effects, ceHighPass, ['frequency_hz', 'q'], [115.0, 0.707]);
  AddFx(Result[2].Effects, ceLowShelf, ['frequency_hz', 'gain_db'], [220.0, 1.4]);
  AddFx(Result[2].Effects, ceHighShelf, ['frequency_hz', 'gain_db'], [SafeHz(3400.0), Lerp(1.4, 3.2, LB)]);
  AddFx(Result[2].Effects, ceGain, ['gain_db'], [9.2]);
  AddFx(Result[2].Effects, ceReverb, ['decay_seconds', 'damping', 'diffusion', 'width', 'mix'],
    [Lerp(1.45, 2.45, LSpace), Lerp(0.42, 0.28, LB), 0.78, Lerp(0.92, 1.0, LWidth), Lerp(0.22, 0.34, LSpace)]);
end;

function StudioAdaptiveSoundDesign(const AStyleHint: String;
  const AProfile: TAcousticProfile; const ATempoMicroseconds: Integer;
  const AInstrument0, AInstrument1, AInstrument2: String;
  const ASampleRate: Integer; const AAutomaticHarmony: Boolean;
  const AExpressionVersion: Integer): TJSONObject;
var
  LFingerprints: TInstrumentFingerprints;
  LFitted: TAdsr;
  LCatalog: TInstrumentRecipes;
  LNames: array[0..2] of String;
  LRecipes: array[0..2] of TInstrumentRecipe;
  LMix: TStemMixRecipe;
  LIsRockBand, LIsSpaciousBlues, LIsGuitarRhythm, LIsGuitarLead, LIsCleanGuitarRhythm, LIsCleanGuitarLead, LFound: Boolean;
  LIsPiano0, LIsPiano1, LIsPiano2, LIsAcoustic0, LIsAcoustic1, LIsAcoustic2, LIsAcousticEnsemble, LIsKeysHarmony: Boolean;
  I, J, Z: Integer;
  LInstArr: TJSONArray;
  LB, LSub, LSpace, LWidth, LGrit, LPunch, LDrive, LBassP, LGFuzz, LCym, LDyn: Double;
  LEffectiveSynthGrit, LEchoRatio: Double;
  LBeatMs, LDelayMs, LNyquistSafe, LIntensity, LSmoothInt, LLeadPresence: Double;
  LPadRevDecay, LPadRevMix, LSnareRevDecay, LSnareRevMix: Double;

  function Clamp01(const V: Double): Double;
  begin
    Result := Max(0.0, Min(1.0, V));
  end;

  function Lerp(const AMin, AMax, T: Double): Double;
  begin
    Result := AMin + (AMax - AMin) * Clamp01(T);
  end;

  function SafeHz(const AHz: Double): Double;
  begin
    Result := Max(40.0, Min(LNyquistSafe, AHz));
  end;

  procedure AddFx(var AList: TEffectRecipes; const AEffect: TCatalogEffect;
    const AKeys: array of String; const AVals: array of Double);
  var
    LRec: TCatalogEffectRecipe;
    LDef: TEffectDefinition;
    K, P, LAt: Integer;
  begin
    LRec := DefaultEffectRecipe(AEffect);
    LDef := EffectDefinition(AEffect);
    for K := 0 to High(AKeys) do
      for P := 0 to High(LDef.Parameters) do
        if LDef.Parameters[P].Key = AKeys[K] then
          LRec.Settings.Values[P] := AVals[K];
    LAt := Length(AList);
    SetLength(AList, LAt + 1);
    AList[LAt] := LRec;
  end;
begin
  if not AProfile.Valid then
    Exit(StudioStyleDefaultSoundDesign(AStyleHint, AInstrument0, AInstrument1, AInstrument2,
      ASampleRate, AExpressionVersion));

  Result := nil;
  LCatalog := BuiltInInstrumentRecipesForVersion(AExpressionVersion);
  LNames[0] := AInstrument0;
  LNames[1] := AInstrument1;
  LNames[2] := AInstrument2;
  for I := 0 to 2 do
  begin
    LFound := False;
    for J := 0 to High(LCatalog) do
      if LCatalog[J].Id = LNames[I] then
      begin
        LRecipes[I] := CopyInstrumentRecipe(LCatalog[J]);
        LFound := True;
        Break;
      end;
    if not LFound then Exit(nil);
  end;

  LNyquistSafe := ASampleRate * 0.44;
  LB := AProfile.Brightness01;
  LSub := AProfile.SubWeight01;
  LSpace := AProfile.SpaceTail01;
  LWidth := AProfile.StereoWidth01;
  LGrit := AProfile.Grit01;
  LPunch := AProfile.Punch01;
  LDrive := AProfile.SubBeatDrive01;
  LBassP := AProfile.BassPulse01;
  LGFuzz := AProfile.GuitarFuzz01;
  LCym := AProfile.CymbalWash01;
  LDyn := AProfile.DynamicRange01;
  LEffectiveSynthGrit := LGrit * (0.30 + 0.70 * Clamp01(LGFuzz / 0.30 + (1.0 - LSpace) * 0.40));

  LIsPiano0 := (LNames[0] = 'grand-piano') or (LNames[0] = 'upright-piano');
  LIsPiano1 := (LNames[1] = 'grand-piano') or (LNames[1] = 'upright-piano');
  LIsPiano2 := (LNames[2] = 'grand-piano') or (LNames[2] = 'upright-piano');
  LIsAcoustic0 := LIsPiano0 or (LRecipes[0].MixClass = imcAcousticNatural);
  LIsAcoustic1 := LIsPiano1 or (LRecipes[1].MixClass = imcAcousticNatural) or
    ((LRecipes[1].MixClass = imcAmbientPad) and (LRecipes[1].Category in [icVocalChoir, icWorldIndigenous]));
  LIsAcoustic2 := LIsPiano2 or (LRecipes[2].MixClass = imcAcousticNatural) or
    ((LRecipes[2].MixClass = imcAmbientPad) and (LRecipes[2].Category in [icVocalChoir, icWorldIndigenous]));
  LIsKeysHarmony := (LRecipes[1].MixClass = imcElectricClean) and (LRecipes[1].Category = icKeysOrgan);

  LIsGuitarRhythm := (LRecipes[1].MixClass = imcElectricDriven) and (LRecipes[1].Category = icGuitarPlucked);
  LIsGuitarLead := (LRecipes[2].MixClass = imcElectricDriven) and (LRecipes[2].Category = icGuitarPlucked);
  LIsCleanGuitarRhythm := (LRecipes[1].MixClass = imcElectricClean) and (LRecipes[1].Category = icGuitarPlucked);
  LIsCleanGuitarLead := (LRecipes[2].MixClass = imcElectricClean) and (LRecipes[2].Category = icGuitarPlucked);
  LIsAcousticEnsemble := (AProfile.TimbreFamily in [atfAcousticPiano, atfChamberStrings]) or
    ((LIsAcoustic0 or LIsAcoustic1 or LIsAcoustic2) and
     (not LIsGuitarRhythm) and (not LIsGuitarLead) and
     (LRecipes[0].MixClass <> imcElectricDriven));
  LIsRockBand := (not LIsAcousticEnsemble) and
    ((AProfile.TimbreFamily = atfRockGuitar) or LIsGuitarRhythm or LIsGuitarLead);
  LIsSpaciousBlues := LIsRockBand and (LGrit < 0.40) and (LSpace >= 0.50) and (LDrive < 0.25) and (LPunch < 0.42);

  if ATempoMicroseconds > 0 then
    LBeatMs := ATempoMicroseconds / 1000.0
  else
    LBeatMs := 500.0;
  LEchoRatio := AProfile.EchoDelayBeatRatio;
  if IsNan(LEchoRatio) or IsInfinite(LEchoRatio) or (LEchoRatio < 0.25) or (LEchoRatio > 2.0) then
    LEchoRatio := 0.75;
  { Tempo-locked stereo tape echo locked to measured EchoDelayBeatRatio }
  LDelayMs := Max(95.0, Min(750.0, LBeatMs * LEchoRatio));

  { ---- Adapt Instrument Recipes directly to source acoustics ---- }
  if Length(LRecipes[0].Zones) > 0 then
  begin
    if LRecipes[0].Id = 'grand-piano' then
    begin
      for Z := 0 to High(LRecipes[0].Zones) do
      begin
        if LRecipes[0].Zones[Z].Source.Kind <> iskAdditive then Continue;
        LRecipes[0].Zones[Z].Voice.CutoffHz := SafeHz(Lerp(2600.0, 4400.0, LB) + 1800.0 * Ord(Z >= 2));
        LRecipes[0].Zones[Z].Voice.Envelope.ReleaseSeconds := Lerp(0.54, 0.86, LSpace);
        if (Length(LRecipes[0].Zones[Z].Controls) > 1) and
           (LRecipes[0].Zones[Z].Controls[1].Target = ictCutoffHz) and
           (Length(LRecipes[0].Zones[Z].Controls[1].Curve.Points) >= 3) then
        begin
          LRecipes[0].Zones[Z].Controls[1].Curve.Points[0].Value := SafeHz(Lerp(3800.0, 5800.0, LB) + 2200.0 * Ord(Z >= 2));
          LRecipes[0].Zones[Z].Controls[1].Curve.Points[1].Value := SafeHz(Lerp(1800.0, 2900.0, LB) + 1000.0 * Ord(Z >= 2));
          LRecipes[0].Zones[Z].Controls[1].Curve.Points[2].Value := SafeHz(Lerp(920.0, 1550.0, LB) + 360.0 * Ord(Z >= 2));
        end;
      end;
    end
    else if LRecipes[0].Id = 'cello-bass' then
    begin
      LRecipes[0].Zones[0].Voice.CutoffHz := SafeHz(Lerp(1600.0, 3200.0, LB));
      LRecipes[0].Zones[0].Voice.Envelope.AttackSeconds := Lerp(0.032, 0.085, AProfile.AttackSoftness01);
      LRecipes[0].Zones[0].Voice.Envelope.ReleaseSeconds := Lerp(0.28, 0.52, LSpace);
    end
    else if LRecipes[0].Id = 'picked-rock-bass' then
    begin
      LRecipes[0].Zones[0].Source.Karplus.Brightness := Lerp(0.50, 0.74, 0.55 * LB + 0.45 * LGrit);
      LRecipes[0].Zones[0].Source.Karplus.BodyDrive := Lerp(0.24, 0.54, Max(LGrit, LGFuzz));
      LRecipes[0].Zones[0].Source.Karplus.PickAttack := Lerp(0.50, 0.80, Max(LPunch, LGrit));
      LRecipes[0].Zones[0].Voice.CutoffHz := SafeHz(Lerp(1800.0, 3400.0, 0.5 * LB + 0.5 * LGrit));
    end
    else if LIsAcoustic0 or (LRecipes[0].Zones[0].Source.Kind in [iskWind, iskModal, iskKarplus]) then
    begin
      { Preserve physical acoustic/wind/modal/plucked bass character: gentle room-tail scale only }
      LRecipes[0].Zones[0].Voice.Envelope.ReleaseSeconds :=
        Max(0.10, Min(1.5, LRecipes[0].Zones[0].Voice.Envelope.ReleaseSeconds * Lerp(0.88, 1.18, LSpace)));
    end
    else
    begin
      LRecipes[0].Zones[0].Voice.CutoffHz := SafeHz(Lerp(680.0, 2000.0, 0.55 * LB + 0.45 * LGrit));
      if LRecipes[0].Zones[0].Voice.FilterModel = vfmLadder then
        LRecipes[0].Zones[0].Voice.LadderDrive := Lerp(1.25, 2.4, LGrit);
      if (LRecipes[0].Id = 'analog-bass') and (Length(LRecipes[0].Zones[0].Controls) > 0) and
         (LRecipes[0].Zones[0].Controls[0].Target = ictCutoffHz) and
         (Length(LRecipes[0].Zones[0].Controls[0].Curve.Points) >= 3) then
      begin
        LRecipes[0].Zones[0].Controls[0].Curve.Points[0].Value := SafeHz(Lerp(2200.0, 4400.0, 0.5 * LB + 0.5 * LGrit));
        LRecipes[0].Zones[0].Controls[0].Curve.Points[1].Value := SafeHz(Lerp(720.0, 1650.0, 0.55 * LB + 0.45 * LGrit));
        LRecipes[0].Zones[0].Controls[0].Curve.Points[2].Value := SafeHz(Lerp(480.0, 1100.0, 0.55 * LB + 0.45 * LGrit));
      end;
      if AExpressionVersion >= 1 then
      begin
        if (LBassP >= 0.35) or (LDrive >= 0.40) then
        begin
          LRecipes[0].Zones[0].Voice.Envelope.AttackSeconds := 0.004;
          LRecipes[0].Zones[0].Voice.Envelope.DecaySeconds := 0.16;
          LRecipes[0].Zones[0].Voice.Envelope.SustainLevel := 0.56;
          LRecipes[0].Zones[0].Voice.Envelope.ReleaseSeconds := 0.068;
        end
        else
        begin
          LRecipes[0].Zones[0].Voice.Envelope.AttackSeconds := 0.009;
          LRecipes[0].Zones[0].Voice.Envelope.SustainLevel := 0.68;
          LRecipes[0].Zones[0].Voice.Envelope.ReleaseSeconds := 0.135;
        end;
        for Z := 1 to High(LRecipes[0].Zones) do
        begin
          LRecipes[0].Zones[Z].Voice.Envelope.AttackSeconds := LRecipes[0].Zones[0].Voice.Envelope.AttackSeconds;
          LRecipes[0].Zones[Z].Voice.Envelope.ReleaseSeconds :=
            Max(0.045, LRecipes[0].Zones[0].Voice.Envelope.ReleaseSeconds * 0.90);
        end;
      end
      else if (LBassP >= 0.40) or (LDrive >= 0.45) then
      begin
        LRecipes[0].Zones[0].Voice.Envelope.AttackSeconds := 0.006;
        LRecipes[0].Zones[0].Voice.Envelope.DecaySeconds := 0.16;
        LRecipes[0].Zones[0].Voice.Envelope.SustainLevel := 0.52;
        LRecipes[0].Zones[0].Voice.Envelope.ReleaseSeconds := 0.11;
      end
      else
      begin
        LRecipes[0].Zones[0].Voice.Envelope.AttackSeconds := 0.014;
        LRecipes[0].Zones[0].Voice.Envelope.SustainLevel := 0.72;
        LRecipes[0].Zones[0].Voice.Envelope.ReleaseSeconds := 0.22;
      end;
    end;
  end;

  if Length(LRecipes[1].Zones) > 0 then
  begin
    if LRecipes[1].Id = 'grand-piano' then
    begin
      for Z := 0 to High(LRecipes[1].Zones) do
      begin
        if LRecipes[1].Zones[Z].Source.Kind <> iskAdditive then Continue;
        LRecipes[1].Zones[Z].Voice.CutoffHz := SafeHz(Lerp(3200.0, 5200.0, LB) + 2200.0 * Ord(Z >= 2));
        LRecipes[1].Zones[Z].Voice.Envelope.ReleaseSeconds := Lerp(0.56, 0.88, LSpace);
        if (Length(LRecipes[1].Zones[Z].Controls) > 1) and
           (LRecipes[1].Zones[Z].Controls[1].Target = ictCutoffHz) and
           (Length(LRecipes[1].Zones[Z].Controls[1].Curve.Points) >= 3) then
        begin
          LRecipes[1].Zones[Z].Controls[1].Curve.Points[0].Value := SafeHz(Lerp(4400.0, 6800.0, LB) + 2400.0 * Ord(Z >= 2));
          LRecipes[1].Zones[Z].Controls[1].Curve.Points[1].Value := SafeHz(Lerp(2100.0, 3400.0, LB) + 1100.0 * Ord(Z >= 2));
          LRecipes[1].Zones[Z].Controls[1].Curve.Points[2].Value := SafeHz(Lerp(1050.0, 1750.0, LB) + 420.0 * Ord(Z >= 2));
        end;
      end;
    end
    else if LRecipes[1].Id = 'bowed-strings' then
    begin
      for Z := 0 to High(LRecipes[1].Zones) do
      begin
        if LRecipes[1].Zones[Z].Voice.FilterModel = vfmBiquad then Continue;
        LRecipes[1].Zones[Z].Voice.CutoffHz := SafeHz(Lerp(4600.0, 8200.0, LB) + 1200.0 * Ord(Z > 0));
        LRecipes[1].Zones[Z].Voice.Envelope.AttackSeconds := Lerp(0.055, 0.14, AProfile.AttackSoftness01) * (1.0 - 0.35 * Ord(Z > 0));
        LRecipes[1].Zones[Z].Voice.Envelope.ReleaseSeconds := Lerp(0.32, 0.70, LSpace);
      end;
    end
    else if LRecipes[1].Id = 'warm-brass' then
    begin
      LRecipes[1].Zones[0].Voice.CutoffHz := SafeHz(Lerp(2400.0, 4800.0, LB));
      LRecipes[1].Zones[0].Voice.Envelope.ReleaseSeconds := Lerp(0.24, 0.48, LSpace);
    end
    else if LIsAcoustic1 or (LRecipes[1].Zones[0].Source.Kind in [iskWind, iskModal]) then
    begin
      { Preserve authored acoustic/world/wind/modal/vocal harmony character cleanly }
      for Z := 0 to High(LRecipes[1].Zones) do
        LRecipes[1].Zones[Z].Voice.Envelope.ReleaseSeconds :=
          Max(0.08, Min(2.0, LRecipes[1].Zones[Z].Voice.Envelope.ReleaseSeconds * Lerp(0.90, 1.22, LSpace)));
    end
    else if LRecipes[1].Zones[0].Source.Kind = iskKarplus then
    begin
      { Physical rhythm guitar: adapt ALL velocity zones consistently with open upper-mid clarity }
      for Z := 0 to High(LRecipes[1].Zones) do
      begin
        if LRecipes[1].Zones[Z].Source.Kind <> iskKarplus then Continue;
        if LIsGuitarRhythm then
        begin
          LRecipes[1].Zones[Z].Source.Karplus.Brightness := Min(0.88, Lerp(0.46, 0.68, 0.6 * LB + 0.4 * Max(LGrit, LGFuzz)) + 0.03 * Ord(Z > 0));
          LRecipes[1].Zones[Z].Source.Karplus.BodyDrive := Min(0.95, Lerp(0.32, 0.50, Max(LGrit, LGFuzz)) + 0.04 * Ord(Z > 0));
          LRecipes[1].Zones[Z].Source.Karplus.PickAttack := Min(0.90, Lerp(0.52, 0.70, Max(LPunch, LGrit)) + 0.04 * Ord(Z > 0));
          if LNames[1] = 'fuzz-guitar' then
            LRecipes[1].Zones[Z].Voice.CutoffHz := SafeHz(Lerp(2900.0, 4500.0, LB) + 200.0 * Ord(Z > 0))
          else
            LRecipes[1].Zones[Z].Voice.CutoffHz := SafeHz(Lerp(2800.0, 4400.0, LB) + 200.0 * Ord(Z > 0));
        end
        else if LIsSpaciousBlues and (LNames[1] = 'clean-guitar') then
        begin
          LRecipes[1].Zones[Z].Source.Karplus.Brightness := Min(0.95, Lerp(0.56, 0.76, LB) + 0.05 * Ord(Z > 0));
          LRecipes[1].Zones[Z].Source.Karplus.BodyDrive := Min(0.95, Lerp(0.18, 0.30, Max(LGrit, LGFuzz)) + 0.05 * Ord(Z > 0));
          LRecipes[1].Zones[Z].Source.Karplus.PickAttack := Min(0.95, Lerp(0.42, 0.60, Max(LPunch, LGrit)) + 0.05 * Ord(Z > 0));
          LRecipes[1].Zones[Z].Source.Karplus.SustainSeconds := Lerp(2.8, 3.6, LSpace) + 0.3 * Ord(Z > 0);
          LRecipes[1].Zones[Z].Voice.CutoffHz := SafeHz(Lerp(4200.0, 6200.0, LB) + 250.0 * Ord(Z > 0));
        end
        else
        begin
          LRecipes[1].Zones[Z].Source.Karplus.Brightness := Min(0.95, Lerp(0.58, 0.80, 0.6 * LB + 0.4 * Max(LGrit, LGFuzz)) + 0.04 * Ord(Z > 0));
          LRecipes[1].Zones[Z].Voice.CutoffHz := SafeHz(Lerp(4400.0, 6800.0, LB) + 250.0 * Ord(Z > 0));
        end;
      end;
    end
    else if LIsKeysHarmony then
    begin
      { Electric/tape keys: preserve crisp percussive keystroke attack while
        tracking source brightness & room tail across all zones (body + tine). }
      LRecipes[1].Zones[0].Voice.CutoffHz := SafeHz(Lerp(1800.0, 4400.0, LB));
      LRecipes[1].Zones[0].Voice.Envelope.AttackSeconds := Lerp(0.008, 0.014, AProfile.AttackSoftness01);
      LRecipes[1].Zones[0].Voice.Envelope.ReleaseSeconds := Lerp(0.26, 0.48, LSpace);
      if (LRecipes[1].Id = 'lofi-keys') and (LRecipes[1].Zones[0].Source.Kind = iskUnison) then
      begin
        LRecipes[1].Zones[0].Source.Unison.DetuneCents := Lerp(7.5, 10.5, LSpace);
        LRecipes[1].Zones[0].Source.Unison.StereoSpread := Lerp(0.48, 0.68, LWidth);
      end;
      for Z := 1 to High(LRecipes[1].Zones) do
      begin
        LRecipes[1].Zones[Z].Voice.CutoffHz := SafeHz(Lerp(2400.0, 5200.0, LB));
        if LRecipes[1].Id = 'lofi-keys' then
        begin
          LRecipes[1].Zones[Z].Voice.Envelope.AttackSeconds := 0.003;
          LRecipes[1].Zones[Z].Voice.Envelope.ReleaseSeconds := Lerp(0.06, 0.12, LSpace);
        end;
      end;
    end
    else
    begin
      LRecipes[1].Zones[0].Voice.CutoffHz := SafeHz(Lerp(1800.0, 4800.0, 0.70 * LB + 0.30 * LDrive));
      if (LRecipes[1].Id = 'unison-pad') and (LRecipes[1].Zones[0].Source.Kind = iskUnison) then
      begin
        LRecipes[1].Zones[0].Source.Unison.DetuneCents := Lerp(15.0, 25.0, LSpace);
        LRecipes[1].Zones[0].Source.Unison.StereoSpread := Lerp(0.68, 0.96, LWidth);
        if (Length(LRecipes[1].Zones[0].Controls) > 0) and
           (LRecipes[1].Zones[0].Controls[0].Target = ictCutoffHz) and
           (LRecipes[1].Zones[0].Controls[0].Curve.Kind = ickLfo) then
        begin
          LRecipes[1].Zones[0].Controls[0].Curve.LfoHz := Max(0.18, Min(0.65, 1000.0 / Max(1600.0, LBeatMs * 8.0)));
          LRecipes[1].Zones[0].Controls[0].Curve.Offset := SafeHz(Lerp(2000.0, 4800.0, 0.65 * LB + 0.35 * LDrive));
          LRecipes[1].Zones[0].Controls[0].Curve.Scale := Min(
            LRecipes[1].Zones[0].Controls[0].Curve.Offset * 0.40,
            Lerp(520.0, 1450.0, 0.5 * LSpace + 0.5 * LB));
        end;
      end;
      if (AExpressionVersion >= 1) and (LRecipes[1].Id = 'moving-pad') and
         (Length(LRecipes[1].Zones[0].Controls) > 0) and
         (LRecipes[1].Zones[0].Controls[0].Target = ictCutoffHz) and
         (LRecipes[1].Zones[0].Controls[0].Curve.Kind = ickLfo) then
      begin
        LRecipes[1].Zones[0].Controls[0].Curve.LfoHz := Max(0.18, Min(0.55, 1000.0 / Max(1800.0, LBeatMs * 8.0)));
        LRecipes[1].Zones[0].Controls[0].Curve.Offset := SafeHz(Lerp(2100.0, 3800.0, 0.70 * LB + 0.30 * LDrive));
        LRecipes[1].Zones[0].Controls[0].Curve.Scale := Min(
          LRecipes[1].Zones[0].Controls[0].Curve.Offset * 0.28,
          Lerp(380.0, 880.0, 0.5 * LSpace + 0.5 * LB));
      end;
      if LEffectiveSynthGrit >= 0.48 then
      begin
        LRecipes[1].Zones[0].Voice.Envelope.AttackSeconds := 0.025;
        LRecipes[1].Zones[0].Voice.Envelope.ReleaseSeconds := 0.22;
      end
      else if AExpressionVersion >= 1 then
      begin
        LRecipes[1].Zones[0].Voice.Envelope.AttackSeconds := Lerp(0.048, 0.13, LSpace * (1.0 - 0.5 * LDrive));
        LRecipes[1].Zones[0].Voice.Envelope.ReleaseSeconds := Lerp(0.24, 0.42, LSpace);
      end
      else
      begin
        LRecipes[1].Zones[0].Voice.Envelope.AttackSeconds := Lerp(0.055, 0.16, LSpace * (1.0 - 0.5 * LDrive));
        LRecipes[1].Zones[0].Voice.Envelope.ReleaseSeconds := Lerp(0.28, 0.62, LSpace);
      end;
      if AExpressionVersion >= 1 then
        for Z := 1 to High(LRecipes[1].Zones) do
        begin
          LRecipes[1].Zones[Z].Voice.CutoffHz := SafeHz(Lerp(1750.0, 4200.0, 0.70 * LB + 0.30 * LDrive));
          LRecipes[1].Zones[Z].Voice.Envelope.AttackSeconds :=
            Min(0.18, LRecipes[1].Zones[0].Voice.Envelope.AttackSeconds * 1.15);
          LRecipes[1].Zones[Z].Voice.Envelope.ReleaseSeconds :=
            Min(0.46, LRecipes[1].Zones[0].Voice.Envelope.ReleaseSeconds * 1.08);
        end;
    end;
  end;

  { Shape the proposed voice before it is archived. A saved sound, a
    layered voice and an explicit envelope retain their own articulation. }
  if AAutomaticHarmony and AProfile.Valid and AProfile.HasBandTimbres and
     (AProfile.BandMeasurement = abmNativeRate) and
     not LIsAcoustic1 and not LIsGuitarRhythm and not LIsCleanGuitarRhythm and
     (Length(LRecipes[1].Zones) = 1) and not LRecipes[1].Zones[0].Gate.Enabled then
  begin
    LFingerprints := BuiltInInstrumentFingerprints;
    for I := 0 to High(LFingerprints) do
      if LFingerprints[I].Id = LRecipes[1].Id then
      begin
        if FitInstrumentEnvelope(AProfile.MidBand, LFingerprints[I].Vector,
          LRecipes[1].Zones[0].Voice.Envelope, LFitted) then
          LRecipes[1].Zones[0].Voice.Envelope := LFitted;
        Break;
      end;
  end;

  if Length(LRecipes[2].Zones) > 0 then
  begin
    if LRecipes[2].Id = 'grand-piano' then
    begin
      for Z := 0 to High(LRecipes[2].Zones) do
      begin
        if LRecipes[2].Zones[Z].Source.Kind <> iskAdditive then Continue;
        LRecipes[2].Zones[Z].Voice.CutoffHz := SafeHz(Lerp(3800.0, 6200.0, LB) + 2600.0 * Ord(Z >= 2));
        LRecipes[2].Zones[Z].Voice.Envelope.ReleaseSeconds := Lerp(0.58, 0.90, LSpace);
        if (Length(LRecipes[2].Zones[Z].Controls) > 1) and
           (LRecipes[2].Zones[Z].Controls[1].Target = ictCutoffHz) and
           (Length(LRecipes[2].Zones[Z].Controls[1].Curve.Points) >= 3) then
        begin
          LRecipes[2].Zones[Z].Controls[1].Curve.Points[0].Value := SafeHz(Lerp(5200.0, 7600.0, LB) + 2400.0 * Ord(Z >= 2));
          LRecipes[2].Zones[Z].Controls[1].Curve.Points[1].Value := SafeHz(Lerp(2500.0, 4000.0, LB) + 1200.0 * Ord(Z >= 2));
          LRecipes[2].Zones[Z].Controls[1].Curve.Points[2].Value := SafeHz(Lerp(1200.0, 2000.0, LB) + 480.0 * Ord(Z >= 2));
        end;
      end;
    end
    else if LRecipes[2].Id = 'bowed-strings' then
    begin
      for Z := 0 to High(LRecipes[2].Zones) do
      begin
        if LRecipes[2].Zones[Z].Voice.FilterModel = vfmBiquad then Continue;
        LRecipes[2].Zones[Z].Voice.CutoffHz := SafeHz(Lerp(5200.0, 8800.0, LB) + 1000.0 * Ord(Z > 0));
        LRecipes[2].Zones[Z].Voice.Envelope.AttackSeconds := Lerp(0.045, 0.12, AProfile.AttackSoftness01) * (1.0 - 0.35 * Ord(Z > 0));
        LRecipes[2].Zones[Z].Voice.Envelope.ReleaseSeconds := Lerp(0.32, 0.70, LSpace);
      end;
    end
    else if LRecipes[2].Id = 'warm-brass' then
    begin
      LRecipes[2].Zones[0].Voice.CutoffHz := SafeHz(Lerp(2800.0, 5600.0, LB));
      LRecipes[2].Zones[0].Voice.Envelope.ReleaseSeconds := Lerp(0.24, 0.48, LSpace);
    end
    else if LIsAcoustic2 or (LRecipes[2].Zones[0].Source.Kind in [iskWind, iskModal]) then
    begin
      { Preserve authored acoustic/world/wind/modal/vocal lead character cleanly }
      for Z := 0 to High(LRecipes[2].Zones) do
        LRecipes[2].Zones[Z].Voice.Envelope.ReleaseSeconds :=
          Max(0.08, Min(2.0, LRecipes[2].Zones[Z].Voice.Envelope.ReleaseSeconds * Lerp(0.90, 1.22, LSpace)));
    end
    else if LRecipes[2].Zones[0].Source.Kind = iskKarplus then
    begin
      { Expressive lead guitar: adapt ALL velocity zones (normal + whole-step vocal bend zone) }
      for Z := 0 to High(LRecipes[2].Zones) do
      begin
        if LRecipes[2].Zones[Z].Source.Kind <> iskKarplus then Continue;
        LRecipes[2].Zones[Z].Source.Karplus.Brightness := Min(0.88, Lerp(0.48, 0.68, 0.6 * LB + 0.4 * Max(LGrit, LGFuzz)) + 0.03 * Ord(Z > 0));
        if LIsGuitarLead then
        begin
          if LIsSpaciousBlues then
          begin
            LRecipes[2].Zones[Z].Source.Karplus.BodyDrive := Min(0.95, Lerp(0.40, 0.58, Max(LGrit, LGFuzz)) + 0.05 * Ord(Z > 0));
            LRecipes[2].Zones[Z].Source.Karplus.SustainSeconds := Lerp(3.4, 4.6, LSpace) + 0.5 * Ord(Z > 0);
            LRecipes[2].Zones[Z].Voice.CutoffHz := SafeHz(Lerp(2800.0, 4200.0, LB) + 250.0 * Ord(Z > 0));
          end
          else
          begin
            LRecipes[2].Zones[Z].Source.Karplus.BodyDrive := Min(0.95, Lerp(0.46, 0.66, Max(LGrit, LGFuzz)) + 0.05 * Ord(Z > 0));
            LRecipes[2].Zones[Z].Source.Karplus.SustainSeconds := Lerp(3.0, 4.4, Max(LSpace, LGrit)) + 0.5 * Ord(Z > 0);
            LRecipes[2].Zones[Z].Voice.CutoffHz := SafeHz(Lerp(2600.0, 4100.0, LB) + 250.0 * Ord(Z > 0));
          end;
          if (Length(LRecipes[2].Zones[Z].Controls) > 1) and
             (LRecipes[2].Zones[Z].Controls[1].Target = ictCutoffHz) and
             (Length(LRecipes[2].Zones[Z].Controls[1].Curve.Points) >= 2) then
          begin
            LRecipes[2].Zones[Z].Controls[1].Curve.Points[0].Value := SafeHz(Lerp(3200.0, 4800.0, LB) + 300.0 * Ord(Z > 0));
            LRecipes[2].Zones[Z].Controls[1].Curve.Points[1].Value := SafeHz(Lerp(2100.0, 3300.0, LB) + 200.0 * Ord(Z > 0));
          end;
        end
        else
          LRecipes[2].Zones[Z].Voice.CutoffHz := SafeHz(Lerp(3600.0, 5400.0, LB) + 250.0 * Ord(Z > 0));
      end;
    end
    else
    begin
      if LRecipes[2].Id = 'soft-lead' then
      begin
        LRecipes[2].Zones[0].Source.Kind := iskUnison;
        if LGrit >= 0.42 then
          LRecipes[2].Zones[0].Source.Unison.Shape := wsSaw
        else
          LRecipes[2].Zones[0].Source.Unison.Shape := wsTriangle;
        LRecipes[2].Zones[0].Source.Unison.Voices := 3;
        LRecipes[2].Zones[0].Source.Unison.DetuneCents := Lerp(8.0, 14.5, LSpace);
        LRecipes[2].Zones[0].Source.Unison.StereoSpread := Lerp(0.42, 0.72, LWidth);
        LRecipes[2].Zones[0].Voice.FilterModel := vfmSvf;
        LRecipes[2].Zones[0].Voice.SvfKind := svfLowPass;
        LRecipes[2].Zones[0].Voice.BiquadQ := Lerp(0.95, 1.80, 0.5 * LB + 0.5 * LGrit);
        LRecipes[2].Zones[0].Voice.Gain := 0.36;
        SetLength(LRecipes[2].Zones[0].Controls, 2);
        LRecipes[2].Zones[0].Controls[0].Target := ictPitchCents;
        LRecipes[2].Zones[0].Controls[0].Curve := DefaultInstrumentCurve;
        LRecipes[2].Zones[0].Controls[0].Curve.Kind := ickLfo;
        LRecipes[2].Zones[0].Controls[0].Curve.LfoHz := Lerp(4.4, 5.4, LB);
        LRecipes[2].Zones[0].Controls[0].Curve.Offset := 0.0;
        LRecipes[2].Zones[0].Controls[1].Target := ictCutoffHz;
        LRecipes[2].Zones[0].Controls[1].Curve := DefaultInstrumentCurve;
        LRecipes[2].Zones[0].Controls[1].Curve.Kind := ickPoints;
        SetLength(LRecipes[2].Zones[0].Controls[1].Curve.Points, 2);
        LRecipes[2].Zones[0].Controls[1].Curve.Points[0].Seconds := 0.0;
        LRecipes[2].Zones[0].Controls[1].Curve.Points[0].Transition := atExponential;
        LRecipes[2].Zones[0].Controls[1].Curve.Points[1].Seconds := 0.28;
        LRecipes[2].Zones[0].Controls[1].Curve.Points[1].Transition := atHold;
        if (LB < 0.25) and (LDrive < 0.30) then
        begin
          LRecipes[2].Zones[0].Controls[0].Curve.Scale := Lerp(6.0, 9.5, 0.5 * LSpace + 0.5 * Max(LB * 4.0, LGrit));
          LRecipes[2].Zones[0].Controls[1].Curve.Points[0].Value := SafeHz(Lerp(1800.0, 3200.0, LB));
          LRecipes[2].Zones[0].Controls[1].Curve.Points[1].Value := SafeHz(Lerp(1200.0, 2200.0, LB));
        end
        else
        begin
          LRecipes[2].Zones[0].Controls[0].Curve.Scale := Lerp(9.0, 14.5, 0.6 * LSpace + 0.4 * Max(LB, LGrit));
          LRecipes[2].Zones[0].Controls[1].Curve.Points[0].Value := SafeHz(Lerp(3600.0, 7600.0, Max(LB, 0.35 * Max(LDrive, LGrit))));
          LRecipes[2].Zones[0].Controls[1].Curve.Points[1].Value := SafeHz(Lerp(2200.0, 5200.0, LB));
        end;
      end;
      if LDrive >= 0.40 then
      begin
        LRecipes[2].Zones[0].Voice.CutoffHz := SafeHz(Lerp(3000.0, 6400.0, Max(LB, 0.45)));
        LRecipes[2].Zones[0].Voice.Envelope.AttackSeconds := 0.008;
        LRecipes[2].Zones[0].Voice.Envelope.DecaySeconds := 0.16;
        LRecipes[2].Zones[0].Voice.Envelope.SustainLevel := 0.48;
        LRecipes[2].Zones[0].Voice.Envelope.ReleaseSeconds := 0.18;
      end
      else if (LRecipes[2].Id = 'soft-lead') and (LB < 0.25) and (LDrive < 0.30) then
      begin
        LRecipes[2].Zones[0].Voice.CutoffHz := SafeHz(Lerp(1600.0, 2800.0, LB));
        LRecipes[2].Zones[0].Voice.Envelope.AttackSeconds := Lerp(0.018, 0.032, LSpace);
        LRecipes[2].Zones[0].Voice.Envelope.DecaySeconds := 0.30;
        LRecipes[2].Zones[0].Voice.Envelope.SustainLevel := 0.60;
        LRecipes[2].Zones[0].Voice.Envelope.ReleaseSeconds := Lerp(0.22, 0.42, LSpace);
      end
      else
      begin
        LRecipes[2].Zones[0].Voice.CutoffHz := SafeHz(Lerp(2400.0, 5600.0, LB));
        LRecipes[2].Zones[0].Voice.Envelope.AttackSeconds := Lerp(0.016, 0.045, LSpace);
        LRecipes[2].Zones[0].Voice.Envelope.DecaySeconds := 0.30;
        LRecipes[2].Zones[0].Voice.Envelope.SustainLevel := 0.62;
        if AExpressionVersion >= 1 then
        begin
          LRecipes[2].Zones[0].Voice.Envelope.ReleaseSeconds := Lerp(0.20, 0.36, LSpace);
          for Z := 1 to High(LRecipes[2].Zones) do
          begin
            LRecipes[2].Zones[Z].Voice.Envelope.AttackSeconds :=
              Min(0.045, LRecipes[2].Zones[Z].Voice.Envelope.AttackSeconds);
            LRecipes[2].Zones[Z].Voice.Envelope.ReleaseSeconds :=
              Min(0.36, Max(0.14, LRecipes[2].Zones[0].Voice.Envelope.ReleaseSeconds * 0.92));
          end;
        end
        else
          LRecipes[2].Zones[0].Voice.Envelope.ReleaseSeconds := Lerp(0.22, 0.46, LSpace);
      end;
    end;
  end;

  { ---- Build Adaptive Per-Stem & Master Pure-DSP Effects Rack ---- }
  LMix := DefaultStemMixRecipe(6);
  LMix.MasterGain := 1.0;
  LMix.StemGain := 1.0;
  { Natural Studio Stereo Soundstage: anchor Bass & Kick dead center, seat Snare
    slightly right, Hat/Cymbals studio left, and rhythm/lead asymmetrically. }
  LMix.Parts[0].Pan := 0.0;
  LMix.Parts[1].Pan := 0.0;
  LMix.Parts[2].Pan := 0.0;
  LMix.Parts[3].Pan := 0.0;
  LMix.Parts[4].Pan := 0.10;
  LMix.Parts[5].Pan := -0.32;
  LMix.TailSeconds := Lerp(2.8, 3.6, Max(LSpace, AProfile.KeyDownBloom01));
  if (LSpace >= 0.50) or (AProfile.KeyDownBloom01 >= 0.35) then
    LMix.TailSeconds := Max(LMix.TailSeconds, Lerp(3.1, 3.6, Max(LSpace, AProfile.KeyDownBloom01)));
  if LMix.TailSeconds < 2.8 then
    LMix.TailSeconds := 2.8;

  { Part 0: Bass Bus }
  if LIsAcoustic0 then
  begin
    { Pure concert-hall low register (grand piano left hand or cello bass): zero fuzz/drive }
    if LIsPiano0 then
      LMix.Parts[0].Pan := -0.34
    else
      LMix.Parts[0].Pan := -0.14;
    AddFx(LMix.Parts[0].Effects, ceHighPass, ['frequency_hz', 'q'], [36.0, 0.707]);
    if LNames[0] = 'cello-bass' then
    begin
      AddFx(LMix.Parts[0].Effects, cePeak, ['frequency_hz', 'q', 'gain_db'], [440.0, 1.35, 2.2]);
      AddFx(LMix.Parts[0].Effects, cePeak, ['frequency_hz', 'q', 'gain_db'], [2400.0, 1.25, 1.8]);
      AddFx(LMix.Parts[0].Effects, ceGain, ['gain_db'], [8.0]);
    end
    else
    begin
      AddFx(LMix.Parts[0].Effects, ceHighShelf, ['frequency_hz', 'gain_db'], [SafeHz(2200.0), Lerp(2.0, 3.6, LB)]);
      AddFx(LMix.Parts[0].Effects, ceGain, ['gain_db'], [5.5]);
    end;
    AddFx(LMix.Parts[0].Effects, ceReverb, ['decay_seconds', 'damping', 'diffusion', 'width', 'mix'],
      [Lerp(1.35, 2.35, LSpace), Lerp(0.46, 0.32, LB), 0.76, Lerp(0.88, 0.98, LWidth), Lerp(0.20, 0.30, LSpace)]);
  end
  else if ((LIsRockBand and (LNames[0] <> 'sub-bass') and (LNames[0] <> 'analog-bass')) or (LNames[0] = 'picked-rock-bass')) then
  begin
    AddFx(LMix.Parts[0].Effects, ceLowShelf, ['frequency_hz', 'gain_db'],
      [74.0, Lerp(3.2, 5.0, Max(LSub, 0.42))]);
    AddFx(LMix.Parts[0].Effects, ceGain, ['gain_db'], [2.5]);
    AddFx(LMix.Parts[0].Effects, ceAmpCab, ['drive_db', 'fuzz', 'cab_hz', 'presence'],
      [Lerp(10.5, 16.5, Max(LGrit, LGFuzz)),
       Lerp(0.14, 0.32, Max(LGrit, LGFuzz)),
       Max(1800.0, Min(7500.0, SafeHz(Lerp(1800.0, 2450.0, LB)))),
       Lerp(0.20, 0.38, LB)]);
    AddFx(LMix.Parts[0].Effects, ceGain, ['gain_db'], [0.6]);
  end
  else if LNames[0] = 'sub-bass' then
  begin
    { Pure sine sub-bass carries ~7 dB higher RMS per peak than saw/plucked bass;
      calibrate gain staging and add warm low-mid harmonic translation so sub
      stays rich on small speakers without hogging <250 Hz energy. }
    AddFx(LMix.Parts[0].Effects, ceGain, ['gain_db'], [Lerp(0.5, 2.0, LSub)]);
    AddFx(LMix.Parts[0].Effects, ceLowShelf, ['frequency_hz', 'gain_db'],
      [78.0, Lerp(0.0, 1.4, LSub)]);
    AddFx(LMix.Parts[0].Effects, ceLowPass, ['frequency_hz', 'q'],
      [SafeHz(Lerp(900.0, 1800.0, 0.55 * LB + 0.45 * LGrit)), 0.76]);
    AddFx(LMix.Parts[0].Effects, ceDrive, ['drive_db', 'tone_hz', 'mix'],
      [Lerp(2.6, 4.5, Max(LGrit, 0.25)),
       Max(300.0, Min(18000.0, SafeHz(Lerp(680.0, 1200.0, LB)))),
       0.20]);
  end
  else
  begin
    AddFx(LMix.Parts[0].Effects, ceGain, ['gain_db'], [9.4]);
    AddFx(LMix.Parts[0].Effects, ceLowShelf, ['frequency_hz', 'gain_db'],
      [82.0, Lerp(0.8, 3.0, LSub)]);
    AddFx(LMix.Parts[0].Effects, ceLowPass, ['frequency_hz', 'q'],
      [SafeHz(Lerp(1400.0, 3200.0, 0.55 * LB + 0.45 * LGrit)), 0.76]);
    if LGrit >= 0.32 then
      AddFx(LMix.Parts[0].Effects, ceDrive, ['drive_db', 'tone_hz', 'mix'],
        [Lerp(4.0, 13.5, LGrit), Min(18000.0, SafeHz(Lerp(1800.0, 3600.0, LB))), Lerp(0.28, 0.66, LGrit)])
    else
    begin
      { Gentle warm analog 2nd-harmonic translation so pure sine sub-bass sections
        stay audible and musically pitched on small headphones/phone speakers. }
      AddFx(LMix.Parts[0].Effects, ceDrive, ['drive_db', 'tone_hz', 'mix'],
        [Lerp(2.4, 4.2, Max(LGrit, 0.22)),
         Max(320.0, Min(18000.0, SafeHz(Lerp(760.0, 1300.0, LB)))),
         0.20]);
      AddFx(LMix.Parts[0].Effects, ceChorus, ['rate_hz', 'depth_ms', 'mix'],
        [0.32, 1.6, Lerp(0.06, 0.16, LWidth)]);
    end;
  end;

  { Remove DC introduced by asymmetric low-frequency waveforms and drive
    before the bass is mixed with the kick or exported as a stem. }
  AddFx(LMix.Parts[0].Effects, ceHighPass, ['frequency_hz', 'q'], [20.0, 0.707]);

  { Part 1: Harmony / Rhythm Guitar Bus }
  if LIsAcoustic1 then
  begin
    { Pure concert-hall acoustic harmony (grand piano / bowed strings / warm brass): zero distortion }
    if LIsPiano1 then
      LMix.Parts[1].Pan := 0.08
    else
      LMix.Parts[1].Pan := 0.06;
    AddFx(LMix.Parts[1].Effects, ceHighPass, ['frequency_hz', 'q'], [92.0, 0.707]);
    if LNames[1] = 'bowed-strings' then
    begin
      AddFx(LMix.Parts[1].Effects, cePeak, ['frequency_hz', 'q', 'gain_db'], [440.0, 1.35, 2.2]);
      AddFx(LMix.Parts[1].Effects, cePeak, ['frequency_hz', 'q', 'gain_db'], [2400.0, 1.25, 1.8]);
      AddFx(LMix.Parts[1].Effects, ceHighShelf, ['frequency_hz', 'gain_db'], [SafeHz(5200.0), 1.8]);
      AddFx(LMix.Parts[1].Effects, ceGain, ['gain_db'], [8.5]);
    end
    else if LIsPiano1 then
    begin
      AddFx(LMix.Parts[1].Effects, cePeak, ['frequency_hz', 'q', 'gain_db'], [1800.0, 1.1, 2.8]);
      AddFx(LMix.Parts[1].Effects, ceHighShelf, ['frequency_hz', 'gain_db'], [SafeHz(2600.0), Lerp(4.0, 6.0, LB)]);
      AddFx(LMix.Parts[1].Effects, ceGain, ['gain_db'], [6.5]);
    end
    else
      AddFx(LMix.Parts[1].Effects, ceGain, ['gain_db'], [6.5]);
    AddFx(LMix.Parts[1].Effects, ceReverb, ['decay_seconds', 'damping', 'diffusion', 'width', 'mix'],
      [Lerp(1.70, 2.80, LSpace), Lerp(0.40, 0.26, LB), 0.78, Lerp(0.94, 1.0, LWidth), Lerp(0.28, 0.40, LSpace)]);
  end
  else if LIsSpaciousBlues and LIsCleanGuitarRhythm then
  begin
    { Spacious blues-psych edge-of-breakup tube amp + quadrature stereo chorus + lush FDN room }
    LMix.Parts[1].Pan := -0.34;
    AddFx(LMix.Parts[1].Effects, ceHighPass, ['frequency_hz', 'q'], [142.0, 0.72]);
    AddFx(LMix.Parts[1].Effects, ceAmpCab, ['drive_db', 'fuzz', 'cab_hz', 'presence'],
      [Lerp(6.5, 10.5, Max(LGrit, LGFuzz)),
       Lerp(0.06, 0.14, Max(LGrit, LGFuzz)),
       Min(7500.0, SafeHz(Lerp(4400.0, 6000.0, LB))),
       Lerp(0.50, 0.70, LB)]);
    AddFx(LMix.Parts[1].Effects, ceGain, ['gain_db'], [6.0]);
    AddFx(LMix.Parts[1].Effects, ceChorus, ['rate_hz', 'depth_ms', 'mix'],
      [0.36, 2.6, 0.36]);
    AddFx(LMix.Parts[1].Effects, ceReverb, ['decay_seconds', 'damping', 'diffusion', 'width', 'mix'],
      [Lerp(1.30, 2.10, LSpace), 0.44, 0.72, Lerp(0.86, 0.98, LWidth), Lerp(0.11, 0.17, LSpace)]);
  end
  else if LIsGuitarRhythm or (LIsRockBand and (LNames[1] <> 'unison-pad') and (LNames[1] <> 'moving-pad') and (LNames[1] <> 'lofi-keys') and (LNames[1] <> 'electric-piano') and (LNames[1] <> 'additive-keys')) then
  begin
    { Authentic Celestion/Orange 4x12 rhythm stack: pre-amp input push (+4 dB) so
      power chords hit warm cascaded tube/fuzz sustain, deep chest body, true
      2.25-3.65 kHz speaker rolloff, and width scaled to measured MidStereoWidth. }
    LMix.Parts[1].Pan := -Lerp(0.38, 0.56, Max(LWidth, AProfile.MidStereoWidth01));
    AddFx(LMix.Parts[1].Effects, ceHighPass, ['frequency_hz', 'q'], [80.0, 0.72]);
    AddFx(LMix.Parts[1].Effects, cePeak, ['frequency_hz', 'q', 'gain_db'], [210.0, 0.85, Lerp(3.6, 1.0, LB)]);
    AddFx(LMix.Parts[1].Effects, ceGain, ['gain_db'], [4.0]);
    AddFx(LMix.Parts[1].Effects, ceAmpCab, ['drive_db', 'fuzz', 'cab_hz', 'presence'],
      [Lerp(18.0, 25.0, Max(LGrit, LGFuzz)),
       Lerp(0.38, 0.72, Max(LGrit, LGFuzz)),
       Min(4800.0, SafeHz(Lerp(2450.0, 3850.0, LB))),
       Lerp(0.22, 0.50, LB)]);
    AddFx(LMix.Parts[1].Effects, ceGain, ['gain_db'], [0.4]);
    if (AProfile.ModulationDepth01 >= 0.42) and (LGFuzz < 0.22) then
      AddFx(LMix.Parts[1].Effects, ceChorus, ['rate_hz', 'depth_ms', 'mix'],
        [0.36, 2.2, Lerp(0.12, 0.22, AProfile.ModulationDepth01)]);
    AddFx(LMix.Parts[1].Effects, ceReverb, ['decay_seconds', 'damping', 'diffusion', 'width', 'mix'],
      [Lerp(0.85, 1.50, LSpace), 0.54, 0.72, Lerp(0.92, 1.0, LWidth), Lerp(0.12, 0.19, LSpace)]);
  end
  else if LIsCleanGuitarRhythm then
  begin
    { Clean tube breakup cabinet + quadrature stereo width + warm FDN room reverb }
    LMix.Parts[1].Pan := -0.32;
    AddFx(LMix.Parts[1].Effects, ceHighPass, ['frequency_hz', 'q'], [138.0, 0.72]);
    AddFx(LMix.Parts[1].Effects, ceAmpCab, ['drive_db', 'fuzz', 'cab_hz', 'presence'],
      [Lerp(4.0, 10.5, LGrit), Lerp(0.06, 0.20, LGrit),
       Min(7500.0, SafeHz(Lerp(4600.0, 6400.0, LB))), Lerp(0.48, 0.70, LB)]);
    AddFx(LMix.Parts[1].Effects, ceGain, ['gain_db'], [6.0]);
    AddFx(LMix.Parts[1].Effects, ceChorus, ['rate_hz', 'depth_ms', 'mix'],
      [0.36, 2.6, 0.32]);
    AddFx(LMix.Parts[1].Effects, ceReverb, ['decay_seconds', 'damping', 'diffusion', 'width', 'mix'],
      [Lerp(0.85, 1.85, LSpace), 0.46, 0.70, Lerp(0.84, 0.96, LWidth), Lerp(0.08, 0.14, LSpace)]);
  end
  else if LIsKeysHarmony then
  begin
    { Electric/tape keys harmony: seat warm chords upfront, protect 150-400 Hz
      body warmth, track Brightness01 smoothly without artificially brightening
      dark sources, and keep stereo width/room clear rather than washed out. }
    LMix.Parts[1].Pan := -0.08;
    AddFx(LMix.Parts[1].Effects, ceGain, ['gain_db'], [10.5]);
    AddFx(LMix.Parts[1].Effects, ceHighPass, ['frequency_hz', 'q'],
      [Lerp(95.0, 130.0, LSub), 0.707]);
    AddFx(LMix.Parts[1].Effects, cePeak, ['frequency_hz', 'q', 'gain_db'],
      [380.0, 0.85, Lerp(2.4, 0.0, LB)]);
    AddFx(LMix.Parts[1].Effects, ceLowPass, ['frequency_hz', 'q'],
      [SafeHz(Lerp(3400.0, 11000.0, Max(LB, 0.25 * LDrive))), 0.707]);
    AddFx(LMix.Parts[1].Effects, ceHighShelf, ['frequency_hz', 'gain_db'],
      [SafeHz(2400.0), Lerp(-1.2, 3.4, LB)]);
    if (LB < 0.34) and (LGFuzz < 0.18) then
      AddFx(LMix.Parts[1].Effects, ceTapeWarmth, ['warmth', 'wow_flutter', 'hf_rolloff_hz', 'mix'],
        [Lerp(0.18, 0.34, Max(LGrit, LSpace * 0.5)),
         Lerp(0.10, 0.24, Max(AProfile.ModulationDepth01, LSpace * 0.35)),
         Max(3000.0, Min(18000.0, SafeHz(Lerp(7600.0, 11800.0, LB / 0.34)))),
         Lerp(0.24, 0.38, Max(LSpace * 0.55, LGrit))]);
    AddFx(LMix.Parts[1].Effects, ceChorus, ['rate_hz', 'depth_ms', 'mix'],
      [Lerp(0.24, 0.42, LSpace), Lerp(1.6, 3.0, LWidth), Lerp(0.14, 0.30, 0.5 * LWidth + 0.5 * LSpace)]);
    LPadRevDecay := Lerp(0.95, 2.10, LSpace);
    LPadRevMix := Lerp(0.08, 0.14, LSpace);
    AddFx(LMix.Parts[1].Effects, ceReverb, ['decay_seconds', 'damping', 'diffusion', 'width', 'mix'],
      [LPadRevDecay, Lerp(0.58, 0.30, LB), 0.76, Lerp(0.86, 0.98, LWidth), LPadRevMix]);
  end
  else
  begin
    LMix.Parts[1].Pan := -0.10;
    AddFx(LMix.Parts[1].Effects, ceGain, ['gain_db'], [9.6]);
    AddFx(LMix.Parts[1].Effects, ceHighPass, ['frequency_hz', 'q'],
      [Lerp(140.0, 175.0, LSub), 0.707]);
    AddFx(LMix.Parts[1].Effects, cePeak, ['frequency_hz', 'q', 'gain_db'],
      [360.0, 0.90, -2.5]);
    AddFx(LMix.Parts[1].Effects, ceLowPass, ['frequency_hz', 'q'],
      [SafeHz(Lerp(4600.0, 11500.0, Max(LB, 0.35 * LDrive))), 0.707]);
    AddFx(LMix.Parts[1].Effects, ceHighShelf, ['frequency_hz', 'gain_db'],
      [SafeHz(2200.0), Lerp(0.0, 4.2, LB)]);
    if LEffectiveSynthGrit >= 0.48 then
      AddFx(LMix.Parts[1].Effects, ceDrive, ['drive_db', 'tone_hz', 'mix'],
        [Lerp(7.5, 15.0, LEffectiveSynthGrit), Min(18000.0, SafeHz(Lerp(3600.0, 6200.0, LB))), Lerp(0.40, 0.72, LEffectiveSynthGrit)])
    else if (LB < 0.34) and (LGFuzz < 0.18) then
      AddFx(LMix.Parts[1].Effects, ceTapeWarmth, ['warmth', 'wow_flutter', 'hf_rolloff_hz', 'mix'],
        [Lerp(0.16, 0.32, Max(LGrit, LSpace * 0.45)),
         Lerp(0.08, 0.22, Max(AProfile.ModulationDepth01, LSpace * 0.35)),
         Max(3000.0, Min(18000.0, SafeHz(Lerp(7800.0, 12000.0, LB / 0.34)))),
         Lerp(0.22, 0.36, Max(LSpace * 0.55, LGrit))]);
    AddFx(LMix.Parts[1].Effects, ceChorus, ['rate_hz', 'depth_ms', 'mix'],
      [Lerp(0.28, 0.50, LSpace), Lerp(2.2, 4.4, LWidth), Lerp(0.26, 0.48, 0.5 * LWidth + 0.5 * LSpace)]);
    LPadRevDecay := Lerp(1.05, 3.2, LSpace);
    LPadRevMix := Lerp(0.09, 0.17, LSpace);
    AddFx(LMix.Parts[1].Effects, ceReverb, ['decay_seconds', 'damping', 'diffusion', 'width', 'mix'],
      [LPadRevDecay, Lerp(0.48, 0.28, LB), 0.78, Lerp(0.86, 1.0, LWidth), LPadRevMix]);
  end;

  { Part 2: Lead Guitar / Lead Synth Bus }
  if LIsAcoustic2 then
  begin
    { Pure concert-hall acoustic upper voice (grand piano melody / strings / brass): clean natural hall }
    if LIsPiano2 then
      LMix.Parts[2].Pan := 0.36
    else
      LMix.Parts[2].Pan := 0.16;
    AddFx(LMix.Parts[2].Effects, ceHighPass, ['frequency_hz', 'q'], [135.0, 0.707]);
    if LNames[2] = 'bowed-strings' then
    begin
      AddFx(LMix.Parts[2].Effects, cePeak, ['frequency_hz', 'q', 'gain_db'], [440.0, 1.35, 2.2]);
      AddFx(LMix.Parts[2].Effects, cePeak, ['frequency_hz', 'q', 'gain_db'], [2400.0, 1.25, 1.8]);
      AddFx(LMix.Parts[2].Effects, ceHighShelf, ['frequency_hz', 'gain_db'], [SafeHz(5200.0), 2.0]);
      AddFx(LMix.Parts[2].Effects, ceGain, ['gain_db'], [9.0]);
    end
    else if LIsPiano2 then
    begin
      AddFx(LMix.Parts[2].Effects, cePeak, ['frequency_hz', 'q', 'gain_db'], [1800.0, 1.1, 3.0]);
      AddFx(LMix.Parts[2].Effects, ceHighShelf, ['frequency_hz', 'gain_db'], [SafeHz(2600.0), Lerp(4.5, 6.5, LB)]);
      AddFx(LMix.Parts[2].Effects, ceGain, ['gain_db'], [7.0]);
    end
    else
      AddFx(LMix.Parts[2].Effects, ceGain, ['gain_db'], [7.5]);
    AddFx(LMix.Parts[2].Effects, ceReverb, ['decay_seconds', 'damping', 'diffusion', 'width', 'mix'],
      [Lerp(1.70, 2.85, LSpace), Lerp(0.38, 0.24, LB), 0.78, Lerp(0.94, 1.0, LWidth), Lerp(0.28, 0.40, LSpace)]);
  end
  else if LIsGuitarLead then
  begin
    LMix.Parts[2].Pan := Lerp(0.36, 0.54, Max(LWidth, AProfile.MidStereoWidth01));
    AddFx(LMix.Parts[2].Effects, ceHighPass, ['frequency_hz', 'q'], [120.0, 0.72]);
    AddFx(LMix.Parts[2].Effects, cePeak, ['frequency_hz', 'q', 'gain_db'], [280.0, 0.85, Lerp(3.2, 1.4, LB)]);
    { Balanced pre-amp push (+3.6 dB) drives tube sustain without flattening
      monophonic strings into nasal square-wave reed buzz }
    AddFx(LMix.Parts[2].Effects, ceGain, ['gain_db'], [3.6]);
    if LIsSpaciousBlues then
    begin
      { Singing warm blues-psych tube overdrive + true 4x12 cone rolloff + stereo tape echo & FDN hall }
      AddFx(LMix.Parts[2].Effects, ceAmpCab, ['drive_db', 'fuzz', 'cab_hz', 'presence'],
        [Lerp(16.0, 21.5, Max(LGrit, LGFuzz)),
         Lerp(0.30, 0.50, Max(LGrit, LGFuzz)),
         Min(4800.0, SafeHz(Lerp(2100.0, 3450.0, LB))),
         Lerp(0.16, 0.40, LB)]);
      AddFx(LMix.Parts[2].Effects, cePeak, ['frequency_hz', 'q', 'gain_db'],
        [1480.0, 1.05, Lerp(-3.0, -1.0, LB)]);
      AddFx(LMix.Parts[2].Effects, ceGain, ['gain_db'], [-2.0]);
      AddFx(LMix.Parts[2].Effects, ceTapeEcho,
        ['delay_ms', 'feedback', 'ping_pong', 'tone_hz', 'low_cut_hz', 'wow_depth', 'drive', 'mix'],
        [LDelayMs, Lerp(0.24, 0.36, LSpace), Lerp(0.72, 0.92, LWidth),
         Max(600.0, Min(16000.0, SafeHz(Lerp(2000.0, 3600.0, LB)))), 180.0,
         Lerp(0.14, 0.26, LSpace), 0.22, Lerp(0.10, 0.16, LSpace)]);
      AddFx(LMix.Parts[2].Effects, ceReverb, ['decay_seconds', 'damping', 'diffusion', 'width', 'mix'],
        [Lerp(1.45, 2.35, LSpace), 0.52, 0.74, Lerp(0.90, 0.99, LWidth), Lerp(0.14, 0.21, LSpace)]);
    end
    else
    begin
      { Thick wooly tube-fuzz lead stack: authentic 2.05-3.25 kHz speaker rolloff
        and gentle 1.48 kHz horn-honk tame for singing humbucker sustain }
      AddFx(LMix.Parts[2].Effects, ceAmpCab, ['drive_db', 'fuzz', 'cab_hz', 'presence'],
        [Lerp(17.0, 23.0, Max(LGrit, LGFuzz)),
         Lerp(0.40, 0.66, Max(LGrit, LGFuzz)),
         Min(4800.0, SafeHz(Lerp(2050.0, 3250.0, LB))),
         Lerp(0.16, 0.38, LB)]);
      AddFx(LMix.Parts[2].Effects, cePeak, ['frequency_hz', 'q', 'gain_db'],
        [1480.0, 1.05, Lerp(-3.4, -1.2, LB)]);
      AddFx(LMix.Parts[2].Effects, ceGain, ['gain_db'], [-2.4]);
      AddFx(LMix.Parts[2].Effects, ceTapeEcho,
        ['delay_ms', 'feedback', 'ping_pong', 'tone_hz', 'low_cut_hz', 'wow_depth', 'drive', 'mix'],
        [LDelayMs, Lerp(0.22, 0.32, LSpace), Lerp(0.68, 0.90, LWidth),
         Max(600.0, Min(16000.0, SafeHz(Lerp(1850.0, 3300.0, LB)))), 180.0,
         Lerp(0.12, 0.22, LSpace), 0.24, Lerp(0.10, 0.17, LSpace)]);
      AddFx(LMix.Parts[2].Effects, ceReverb, ['decay_seconds', 'damping', 'diffusion', 'width', 'mix'],
        [Lerp(1.10, 1.95, LSpace), 0.54, 0.74, Lerp(0.90, 0.99, LWidth), Lerp(0.13, 0.21, LSpace)]);
    end;
  end
  else if LIsCleanGuitarLead then
  begin
    LMix.Parts[2].Pan := 0.26;
    AddFx(LMix.Parts[2].Effects, ceAmpCab, ['drive_db', 'fuzz', 'cab_hz', 'presence'],
      [Lerp(5.0, 12.0, LGrit), Lerp(0.08, 0.22, LGrit),
       Min(7500.0, SafeHz(Lerp(4800.0, 6800.0, LB))), Lerp(0.52, 0.74, LB)]);
    AddFx(LMix.Parts[2].Effects, ceTapeEcho,
      ['delay_ms', 'feedback', 'ping_pong', 'tone_hz', 'low_cut_hz', 'wow_depth', 'drive', 'mix'],
      [LDelayMs, Lerp(0.20, 0.32, LSpace), Lerp(0.68, 0.90, LWidth),
       Max(600.0, Min(16000.0, SafeHz(Lerp(3000.0, 5800.0, LB)))), 180.0,
       Lerp(0.12, 0.24, LSpace), 0.16, Lerp(0.08, 0.14, LSpace)]);
    AddFx(LMix.Parts[2].Effects, ceReverb, ['decay_seconds', 'damping', 'diffusion', 'width', 'mix'],
      [Lerp(0.95, 2.0, LSpace), 0.46, 0.72, Lerp(0.86, 0.96, LWidth), Lerp(0.09, 0.15, LSpace)]);
  end
  else
  begin
    LMix.Parts[2].Pan := 0.16;
    LMix.Parts[2].Gain := 0.96;
    LLeadPresence := Clamp01(0.55 * LB + 0.45 * Max(LDrive, LGrit));
    AddFx(LMix.Parts[2].Effects, ceGain, ['gain_db'], [Lerp(9.2, 11.8, LLeadPresence)]);
    AddFx(LMix.Parts[2].Effects, ceHighPass, ['frequency_hz', 'q'], [220.0, 0.707]);
    AddFx(LMix.Parts[2].Effects, cePeak, ['frequency_hz', 'q', 'gain_db'],
      [SafeHz(2350.0), 0.85, Lerp(2.2, 4.4, LB)]);
    AddFx(LMix.Parts[2].Effects, ceHighShelf, ['frequency_hz', 'gain_db'],
      [SafeHz(3400.0), Lerp(1.8, 4.8, LB)]);
    if LEffectiveSynthGrit >= 0.48 then
      AddFx(LMix.Parts[2].Effects, ceDrive, ['drive_db', 'tone_hz', 'mix'],
        [Lerp(7.0, 14.0, LEffectiveSynthGrit), Min(18000.0, SafeHz(Lerp(4200.0, 7200.0, LB))), Lerp(0.36, 0.68, LEffectiveSynthGrit)])
    else if (LB < 0.34) and (LGFuzz < 0.18) then
      AddFx(LMix.Parts[2].Effects, ceTapeWarmth, ['warmth', 'wow_flutter', 'hf_rolloff_hz', 'mix'],
        [Lerp(0.16, 0.30, Max(LGrit, LSpace * 0.45)),
         Lerp(0.08, 0.20, Max(AProfile.ModulationDepth01, LSpace * 0.35)),
         Max(3000.0, Min(18000.0, SafeHz(Lerp(8200.0, 12500.0, LB / 0.34)))),
         Lerp(0.20, 0.34, Max(LSpace * 0.50, LGrit))]);
    AddFx(LMix.Parts[2].Effects, ceTapeEcho,
      ['delay_ms', 'feedback', 'ping_pong', 'tone_hz', 'low_cut_hz', 'wow_depth', 'drive', 'mix'],
      [LDelayMs,
       Lerp(0.18, 0.36, Max(LSpace * 0.7, Max(LDrive * 0.85, AProfile.EchoStrength01))),
       Lerp(0.72, 0.94, LWidth),
       Max(600.0, Min(16000.0, SafeHz(Lerp(2800.0, 6000.0, LB)))),
       180.0,
       Lerp(0.12, 0.26, Max(LSpace, AProfile.ModulationDepth01)),
       Lerp(0.12, 0.24, Max(LGrit * 0.6, 0.15)),
       Lerp(0.08, 0.15, Max(LSpace * 0.7, Max(LDrive, AProfile.EchoStrength01)))]);
    AddFx(LMix.Parts[2].Effects, ceReverb, ['decay_seconds', 'damping', 'diffusion', 'width', 'mix'],
      [Lerp(1.0, 2.7, LSpace), Lerp(0.48, 0.26, LB), 0.76, Lerp(0.88, 1.0, LWidth),
       Lerp(0.09, 0.17, LSpace)]);
  end;

  { Part 3: Kick Bus }
  if LIsRockBand then
  begin
    { Solid chest-level live-room rock kick seated in the same studio air as guitars }
    AddFx(LMix.Parts[3].Effects, ceGain, ['gain_db'], [Lerp(2.8, 3.8, LPunch)]);
    AddFx(LMix.Parts[3].Effects, ceLowShelf, ['frequency_hz', 'gain_db'], [62.0, Lerp(2.4, 3.8, LSub)]);
    AddFx(LMix.Parts[3].Effects, cePeak, ['frequency_hz', 'q', 'gain_db'], [2400.0, 1.20, 2.8]);
    AddFx(LMix.Parts[3].Effects, ceDrive, ['drive_db', 'tone_hz', 'mix'], [4.6, Min(18000.0, SafeHz(3200.0)), 0.28]);
    if LSpace >= 0.35 then
      AddFx(LMix.Parts[3].Effects, ceReverb, ['decay_seconds', 'damping', 'diffusion', 'width', 'mix'],
        [Lerp(0.55, 0.95, LSpace), 0.62, 0.72, 0.76, Lerp(0.05, 0.10, LSpace)]);
  end
  else
  begin
    AddFx(LMix.Parts[3].Effects, ceGain, ['gain_db'],
      [Lerp(0.8, 2.4, LPunch)]);
    AddFx(LMix.Parts[3].Effects, ceLowShelf, ['frequency_hz', 'gain_db'],
      [66.0, Lerp(0.6, 2.0, LSub)]);
    AddFx(LMix.Parts[3].Effects, cePeak, ['frequency_hz', 'q', 'gain_db'],
      [1800.0, 1.1, Lerp(1.0, 2.4, LPunch)]);
    AddFx(LMix.Parts[3].Effects, ceLowPass, ['frequency_hz', 'q'],
      [SafeHz(Lerp(2600.0, 4600.0, LB)), 0.707]);
    AddFx(LMix.Parts[3].Effects, ceDrive, ['drive_db', 'tone_hz', 'mix'],
      [Lerp(2.8, 5.5, 0.5 * LPunch + 0.5 * LGrit), Min(18000.0, SafeHz(Lerp(2400.0, 3800.0, LB))),
       Lerp(0.20, 0.36, 0.5 * LPunch + 0.5 * LGrit)]);
  end;

  { Use the measured transient, brightness and space for the snare bus.
    A driven guitar elsewhere in the mix is no evidence of a louder kit. }
  AddFx(LMix.Parts[4].Effects, ceGain, ['gain_db'],
    [Lerp(0.0, 3.0, LPunch)]);
  AddFx(LMix.Parts[4].Effects, cePeak, ['frequency_hz', 'q', 'gain_db'],
    [220.0, 1.2, 2.0]);
  AddFx(LMix.Parts[4].Effects, ceLowPass, ['frequency_hz', 'q'],
    [SafeHz(Lerp(3600.0, 9600.0, LB)), 0.707]);
  AddFx(LMix.Parts[4].Effects, ceDrive, ['drive_db', 'tone_hz', 'mix'],
    [Lerp(4.2, 7.2, 0.5 * LPunch + 0.5 * LGrit),
     Min(18000.0, SafeHz(Lerp(4500.0, 9500.0, LB))),
     Lerp(0.26, 0.44, 0.5 * LPunch + 0.5 * LGrit)]);
  LSnareRevDecay := Lerp(0.65, 1.65, LSpace);
  LSnareRevMix := Lerp(0.10, 0.18, LSpace);
  AddFx(LMix.Parts[4].Effects, ceReverb, ['decay_seconds', 'damping', 'diffusion', 'width', 'mix'],
    [LSnareRevDecay, Lerp(0.52, 0.28, LB), 0.78, Lerp(0.84, 0.96, LWidth), LSnareRevMix]);

  { Part 5: Hat / Bronze Cymbal Bus }
  if LIsRockBand or (LCym >= 0.30) then
  begin
    AddFx(LMix.Parts[5].Effects, ceGain, ['gain_db'], [4.8]);
    AddFx(LMix.Parts[5].Effects, ceHighPass, ['frequency_hz', 'q'], [650.0, 0.707]);
    AddFx(LMix.Parts[5].Effects, ceLowPass, ['frequency_hz', 'q'], [SafeHz(Lerp(7200.0, 13800.0, LB)), 0.707]);
    AddFx(LMix.Parts[5].Effects, ceReverb, ['decay_seconds', 'damping', 'diffusion', 'width', 'mix'],
      [Lerp(0.75, 1.35, Max(LSpace, LCym)), 0.44, 0.70, 0.94, Lerp(0.18, 0.30, Max(LSpace, LCym))]);
  end
  else
  begin
    AddFx(LMix.Parts[5].Effects, ceGain, ['gain_db'],
      [Lerp(8.5, 10.5, LB)]);
    AddFx(LMix.Parts[5].Effects, ceHighPass, ['frequency_hz', 'q'], [1100.0, 0.707]);
    AddFx(LMix.Parts[5].Effects, ceLowPass, ['frequency_hz', 'q'],
      [SafeHz(Lerp(5800.0, 14800.0, LB)), 0.707]);
    AddFx(LMix.Parts[5].Effects, ceReverb, ['decay_seconds', 'damping', 'diffusion', 'width', 'mix'],
      [Lerp(0.50, 1.25, LSpace), Lerp(0.50, 0.32, LB), 0.68, 0.90, Lerp(0.12, 0.24, LSpace)]);
  end;

  { Master Bus: gentle tonal glue + optional shared live-room glue + bus compression
    (CreateStemMixGraph already appends the single -1.0 dB master safety limiter). }
  if LIsAcousticEnsemble then
  begin
    { Preserve expressive pp..ff acoustic dynamic range at full studio loudness }
    AddFx(LMix.MasterEffects, ceReverb, ['decay_seconds', 'damping', 'diffusion', 'width', 'mix'],
      [Lerp(1.30, 2.10, LSpace), 0.42, 0.76, 0.96, Lerp(0.08, 0.14, LSpace)]);
    AddFx(LMix.MasterEffects, ceCompressor, ['threshold_db', 'ratio', 'attack_ms', 'release_ms', 'makeup_db'],
      [Lerp(-15.5, -17.5, LDyn), Lerp(1.9, 1.55, LDyn), 24.0, 195.0, Lerp(5.8, 4.8, LDyn)]);
  end
  else
  begin
    if LIsRockBand or (LNames[0] <> 'sub-bass') then
      AddFx(LMix.MasterEffects, ceLowShelf, ['frequency_hz', 'gain_db'],
        [84.0, Lerp(0.0, 1.0, LSub)]);
    if LIsRockBand then
    begin
      LIntensity := Clamp01(0.42 * LGrit + 0.32 * LGFuzz + 0.26 * (1.0 - LDyn));
      AddFx(LMix.MasterEffects, ceReverb, ['decay_seconds', 'damping', 'diffusion', 'width', 'mix'],
        [Lerp(0.62, 1.05, LSpace), 0.50, 0.76, 0.96, Lerp(0.11, 0.18, LSpace)]);
      AddFx(LMix.MasterEffects, ceStereoWidth, ['mono_below_hz', 'width'],
        [128.0, Lerp(1.12, 1.34, Max(LWidth, AProfile.MidStereoWidth01))]);
      AddFx(LMix.MasterEffects, ceCompressor, ['threshold_db', 'ratio', 'attack_ms', 'release_ms', 'makeup_db'],
        [Lerp(-17.5, -19.8, LIntensity),
         Lerp(1.95, 2.65, LIntensity),
         Lerp(24.0, 16.0, Max(LPunch, LIntensity)),
         Lerp(165.0, 120.0, Max(LPunch, LIntensity)),
         Lerp(1.4, 3.0, LIntensity)]);
    end
    else
    begin
      if AProfile.TimbreFamily = atfCleanPlucked then
        AddFx(LMix.MasterEffects, ceReverb, ['decay_seconds', 'damping', 'diffusion', 'width', 'mix'],
          [Lerp(0.56, 0.92, LSpace), 0.50, 0.74, 0.95, Lerp(0.10, 0.16, LSpace)]);
      AddFx(LMix.MasterEffects, ceStereoWidth, ['mono_below_hz', 'width'],
        [135.0, Lerp(1.02, 1.18, LWidth)]);
      LIntensity := Clamp01(0.40 * LGrit + 0.35 * LDrive + 0.25 * (1.0 - LDyn));
      LSmoothInt := LIntensity * LIntensity * (3.0 - 2.0 * LIntensity);
      AddFx(LMix.MasterEffects, ceCompressor, ['threshold_db', 'ratio', 'attack_ms', 'release_ms', 'makeup_db'],
        [Lerp(-13.8, -16.2, LSmoothInt),
         Lerp(1.60, 2.70, LSmoothInt),
         Lerp(28.0, 15.0, LSmoothInt),
         Lerp(200.0, 125.0, LSmoothInt),
         Lerp(1.4, 9.2, LSmoothInt)]);
    end;
  end;

  ValidateStemMixRecipe(LMix, ASampleRate);
  Result := TJSONObject.Create(['version', 1]);
  try
    LInstArr := TJSONArray.Create;
    Result.Add('instruments', LInstArr);
    for I := 0 to 2 do
      LInstArr.Add(EncodeStudioInstrumentRecipe(LRecipes[I]));
    Result.Add('mix', EncodeStudioMixRecipe(LMix));
  except
    Result.Free;
    raise;
  end;
end;

end.
