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
unit pythian.sound.recipe.codec;

{$mode delphi}{$H+}

interface

uses pythian.audio, pythian.instrument.recipe, pythian.mix.recipe,
  pythian.progress;

const MaximumSoundRecipeBytes = 4 * 1024 * 1024;

{ Big Boss: detached primary recipes, never runtime pointers or source PCM.
  Fixed little-endian numbers and canonical scalar UTF-8 on native and pas2js.
  Decode validates structure; primary realization validates playable settings
  against the selected rate/sample bindings. These bytes are not a signature.
  Cancellation publishes no result and does not mutate caller definitions. }
function EncodeInstrumentRecipe(const ARecipe: TInstrumentRecipe;
  const AProgress: TWorkProgressCallback = nil): TAudioBytes;
function DecodeInstrumentRecipe(const ABytes: TAudioBytes;
  const AProgress: TWorkProgressCallback = nil): TInstrumentRecipe;
function EncodeStemMixRecipe(const ARecipe: TStemMixRecipe;
  const ASampleRate: Integer;
  const AProgress: TWorkProgressCallback = nil): TAudioBytes;
function DecodeStemMixRecipe(const ABytes: TAudioBytes;
  const ASampleRate: Integer;
  const AProgress: TWorkProgressCallback = nil): TStemMixRecipe;

implementation

uses SysUtils, pythian.binary, pythian.text, pythian.stream.bytes,
  pythian.automation, pythian.additive, pythian.source.wavetable,
  pythian.source.sample, pythian.source.karplus, pythian.source.unison,
  pythian.source.wind, pythian.source.modal,
  pythian.oscillator, pythian.synth, pythian.svf,
  pythian.filter, pythian.biquad, pythian.effects.catalog, pythian.effects.rack;

type
  TRecipeIO = class
  private
    FStream: TAudioBytesStream;
    FWord: TAudioBytes;
    FReading: Boolean;
    FFields: Integer;
    FProgress: TWorkProgressCallback;
    procedure Transfer(const ASize: Integer);
  public
    constructor Create(const ABytes: TAudioBytes; const AReading: Boolean;
      const AProgress: TWorkProgressCallback);
    destructor Destroy; override;
    function N(const AValue: Integer): Integer;
    function Count(const AValue, AMaximum: Integer): Integer;
    function R(const AValue: Double): Double;
    function B(const AValue: Boolean): Boolean;
    function Text(const AValue: TScalarText; const AMaximum: Integer): TScalarText;
    function Finish: TAudioBytes;
  end;

constructor TRecipeIO.Create(const ABytes: TAudioBytes; const AReading: Boolean;
  const AProgress: TWorkProgressCallback);
var LOffset: Integer;
  LBlock: Integer;
begin
  inherited Create;
  FReading := AReading;
  FProgress := AProgress;
  FStream := TAudioBytesStream.Create(MaximumSoundRecipeBytes);
  SetLength(FWord, 8);
  if Length(ABytes) > MaximumSoundRecipeBytes then
  begin
    raise EAudio.Create('Sound recipe exceeds its byte budget');
  end;
  LOffset := 0;
  while AReading and (LOffset < Length(ABytes)) do
  begin
    LBlock := Length(ABytes) - LOffset;
    if LBlock > 65536 then LBlock := 65536;
    WriteStreamBytesExact(FStream, ABytes, LOffset, LBlock);
    Inc(LOffset, LBlock);
    ReportWork(FProgress, 'sound_recipe_input', wuBytes, LOffset, Length(ABytes));
  end;
  FStream.Position := 0;
end;

destructor TRecipeIO.Destroy;
begin
  FStream.Free;
  inherited Destroy;
end;

procedure TRecipeIO.Transfer(const ASize: Integer);
begin
  Inc(FFields);
  if FFields mod 256 = 0 then
  begin
    ReportWork(FProgress, 'sound_recipe_fields', wuItems, FFields, 0);
  end;
  if FReading then
  begin
    ReadStreamBytesExact(FStream, FWord, 0, ASize);
  end
  else
  begin
    WriteStreamBytesExact(FStream, FWord, 0, ASize);
  end;
end;

function TRecipeIO.N(const AValue: Integer): Integer;
begin
  if not FReading then WriteInt32LE(FWord, 0, AValue);
  Transfer(4);
  Result := ReadInt32LE(FWord, 0);
end;

function TRecipeIO.Count(const AValue, AMaximum: Integer): Integer;
begin
  Result := N(AValue);
  if (Result < 0) or (Result > AMaximum) then
  begin
    raise EAudio.Create('Sound recipe count or enum exceeds its contract');
  end;
end;

function TRecipeIO.R(const AValue: Double): Double;
begin
  if not FReading then WriteFloat64LE(FWord, 0, AValue);
  Transfer(8);
  Result := ReadFloat64LE(FWord, 0);
  RequireFinite(Result, 'Sound recipe number');
end;

function TRecipeIO.B(const AValue: Boolean): Boolean;
begin
  Result := Count(Ord(AValue), 1) <> 0;
end;

function TRecipeIO.Text(const AValue: TScalarText; const AMaximum: Integer): TScalarText;
var LBytes: TAudioBytes;
  LCount: Integer;
begin
  LBytes := nil;
  if not FReading then LBytes := EncodeUTF8Text(AValue, AMaximum, True, True);
  LCount := Count(Length(LBytes), AMaximum);
  if FReading then
  begin
    if LCount > FStream.Size - FStream.Position then
    begin
      raise EAudio.Create('Truncated sound recipe text');
    end;
    SetLength(LBytes, LCount);
    ReadStreamBytesExact(FStream, LBytes, 0, LCount);
  end
  else
  begin
    WriteStreamBytesExact(FStream, LBytes, 0, LCount);
  end;
  Result := DecodeUTF8Text(LBytes, AMaximum, True, True);
end;

function TRecipeIO.Finish: TAudioBytes;
begin
  Result := nil;
  if FReading and (FStream.Position <> FStream.Size) then
  begin
    raise EAudio.Create('Trailing sound recipe payload');
  end;
  if not FReading then Result := FStream.Snapshot;
  ReportWork(FProgress, 'sound_recipe_ready', wuItems, 1, 1);
end;

procedure CurveIO(const AIO: TRecipeIO; var ACurve: TInstrumentCurveRecipe);
var I: Integer;
begin
  ACurve.Kind := TInstrumentCurveKind(AIO.Count(Ord(ACurve.Kind), Ord(High(TInstrumentCurveKind))));
  SetLength(ACurve.Points, AIO.Count(Length(ACurve.Points), MaximumAutomationPoints));
  for I := 0 to High(ACurve.Points) do
  begin
    ACurve.Points[I].Seconds := AIO.R(ACurve.Points[I].Seconds);
    ACurve.Points[I].Value := AIO.R(ACurve.Points[I].Value);
    ACurve.Points[I].Transition := TAutomationTransition(AIO.Count(
      Ord(ACurve.Points[I].Transition), Ord(High(TAutomationTransition))));
  end;
  ACurve.LfoHz := AIO.R(ACurve.LfoHz);
  ACurve.LfoPhaseCycles := AIO.R(ACurve.LfoPhaseCycles);
  ACurve.LfoShape := TAutomationLfoShape(AIO.Count(Ord(ACurve.LfoShape), Ord(High(TAutomationLfoShape))));
  ACurve.Scale := AIO.R(ACurve.Scale);
  ACurve.Offset := AIO.R(ACurve.Offset);
end;

procedure SourceIO(const AIO: TRecipeIO; var ASource: TInstrumentSourceRecipe;
  const AVersion: Integer);
var I: Integer;
  J: Integer;
begin
  ASource.Kind := TInstrumentSourceKind(AIO.Count(Ord(ASource.Kind), Ord(High(TInstrumentSourceKind))));
  SetLength(ASource.Partials, AIO.Count(Length(ASource.Partials), MaximumAdditivePartials));
  for I := 0 to High(ASource.Partials) do
  begin
    ASource.Partials[I].Ratio := AIO.R(ASource.Partials[I].Ratio);
    ASource.Partials[I].Gain := AIO.R(ASource.Partials[I].Gain);
    ASource.Partials[I].PhaseCycles := AIO.R(ASource.Partials[I].PhaseCycles);
  end;
  SetLength(ASource.Tables, AIO.Count(Length(ASource.Tables), MaximumWavetableTrajectoryRecipes));
  for I := 0 to High(ASource.Tables) do
  begin
    SetLength(ASource.Tables[I].Sine, AIO.Count(Length(ASource.Tables[I].Sine), MaximumTableHarmonics));
    for J := 0 to High(ASource.Tables[I].Sine) do
    begin
      ASource.Tables[I].Sine[J] := AIO.R(ASource.Tables[I].Sine[J]);
    end;
    SetLength(ASource.Tables[I].Cosine, AIO.Count(Length(ASource.Tables[I].Cosine), MaximumTableHarmonics));
    for J := 0 to High(ASource.Tables[I].Cosine) do
    begin
      ASource.Tables[I].Cosine[J] := AIO.R(ASource.Tables[I].Cosine[J]);
    end;
    ASource.Tables[I].Mean := AIO.R(ASource.Tables[I].Mean);
  end;
  ASource.TableSize := AIO.Count(ASource.TableSize, MaximumTableSize);
  CurveIO(AIO, ASource.TableMotion);
  ASource.ModulatorRatio := AIO.R(ASource.ModulatorRatio);
  ASource.ModulationDepth := AIO.R(ASource.ModulationDepth);
  ASource.SampleId := AIO.Text(ASource.SampleId, 1024);
  ASource.SampleStartFrame := AIO.N(ASource.SampleStartFrame);
  ASource.SampleEndFrame := AIO.N(ASource.SampleEndFrame);
  ASource.SampleLoopStart := AIO.N(ASource.SampleLoopStart);
  ASource.SampleLoopEnd := AIO.N(ASource.SampleLoopEnd);
  ASource.SampleHasLoop := AIO.B(ASource.SampleHasLoop);
  ASource.SampleRootHz := AIO.R(ASource.SampleRootHz);
  ASource.SamplePlayback := TSamplePlayback(AIO.Count(Ord(ASource.SamplePlayback), Ord(High(TSamplePlayback))));
  ASource.SampleQuality := TSampleQuality(AIO.Count(Ord(ASource.SampleQuality), Ord(High(TSampleQuality))));
  ASource.SampleMaximumStep := AIO.R(ASource.SampleMaximumStep);
  if AVersion >= 2 then
  begin
    ASource.Karplus.Decay := AIO.R(ASource.Karplus.Decay);
    ASource.Karplus.Brightness := AIO.R(ASource.Karplus.Brightness);
    ASource.Karplus.PluckPosition := AIO.R(ASource.Karplus.PluckPosition);
    if AVersion >= 3 then
    begin
      ASource.Karplus.SustainSeconds := AIO.R(ASource.Karplus.SustainSeconds);
      ASource.Karplus.BodyDrive := AIO.R(ASource.Karplus.BodyDrive);
      ASource.Karplus.PickAttack := AIO.R(ASource.Karplus.PickAttack);
    end
    else
    begin
      ASource.Karplus.SustainSeconds := 0.0;
      ASource.Karplus.BodyDrive := 0.0;
      ASource.Karplus.PickAttack := 0.0;
    end;
    ASource.Unison.Shape := TWaveShape(AIO.Count(Ord(ASource.Unison.Shape), Ord(High(TWaveShape))));
    ASource.Unison.Voices := AIO.Count(ASource.Unison.Voices, MaximumUnisonVoices);
    ASource.Unison.DetuneCents := AIO.R(ASource.Unison.DetuneCents);
    ASource.Unison.StereoSpread := AIO.R(ASource.Unison.StereoSpread);
  end
  else
  begin
    ASource.Karplus := DefaultKarplusSettings;
    ASource.Unison := DefaultUnisonSettings;
  end;
  if AVersion >= 5 then
  begin
    ASource.Wind.Excitation := TWindExcitationKind(AIO.Count(
      Ord(ASource.Wind.Excitation), Ord(High(TWindExcitationKind))));
    ASource.Wind.BreathNoise := AIO.R(ASource.Wind.BreathNoise);
    ASource.Wind.ChiffAmount := AIO.R(ASource.Wind.ChiffAmount);
    ASource.Wind.ReedHardness := AIO.R(ASource.Wind.ReedHardness);
    ASource.Wind.OddEvenBalance := AIO.R(ASource.Wind.OddEvenBalance);
    ASource.Wind.Formant1Hz := AIO.R(ASource.Wind.Formant1Hz);
    ASource.Wind.Formant2Hz := AIO.R(ASource.Wind.Formant2Hz);
    ASource.Wind.Formant3Hz := AIO.R(ASource.Wind.Formant3Hz);
    ASource.Wind.FormantQ := AIO.R(ASource.Wind.FormantQ);
    ASource.Wind.FormantMix := AIO.R(ASource.Wind.FormantMix);
    ASource.Wind.FormantModHz := AIO.R(ASource.Wind.FormantModHz);
    ASource.Wind.FormantModDepth := AIO.R(ASource.Wind.FormantModDepth);
    ASource.Wind.VibratoHz := AIO.R(ASource.Wind.VibratoHz);
    ASource.Wind.VibratoCents := AIO.R(ASource.Wind.VibratoCents);
    ASource.Wind.VibratoDelaySec := AIO.R(ASource.Wind.VibratoDelaySec);
    ASource.Modal.Profile := TModalProfile(AIO.Count(
      Ord(ASource.Modal.Profile), Ord(High(TModalProfile))));
    ASource.Modal.MalletHardness := AIO.R(ASource.Modal.MalletHardness);
    ASource.Modal.StrikeNoise := AIO.R(ASource.Modal.StrikeNoise);
    ASource.Modal.DecaySeconds := AIO.R(ASource.Modal.DecaySeconds);
    ASource.Modal.HighDamping := AIO.R(ASource.Modal.HighDamping);
    ASource.Modal.Inharmonicity := AIO.R(ASource.Modal.Inharmonicity);
    ASource.Modal.PitchDropCents := AIO.R(ASource.Modal.PitchDropCents);
    ASource.Modal.PitchDropSec := AIO.R(ASource.Modal.PitchDropSec);
    ASource.Modal.TremoloHz := AIO.R(ASource.Modal.TremoloHz);
    ASource.Modal.TremoloDepth := AIO.R(ASource.Modal.TremoloDepth);
    ASource.Modal.StereoSpread := AIO.R(ASource.Modal.StereoSpread);
  end
  else
  begin
    ASource.Wind := DefaultWindSettings;
    ASource.Modal := DefaultModalSettings;
  end;
end;

function InstrumentCodecVersion(const ARecipe: TInstrumentRecipe): Integer;
var
  I: Integer;
begin
  if (ARecipe.Category <> icElectronicSynth) or
     (ARecipe.MixClass <> imcElectronicSynth) or
     (ARecipe.Roles <> []) then
    Exit(5);
  Result := 1;
  for I := 0 to High(ARecipe.Zones) do
  begin
    if ARecipe.Zones[I].Source.Kind in [iskWind, iskModal] then
      Exit(5);
    if (ARecipe.Zones[I].Voice.VelocityCutoffAmount <> 0.0) or
       (ARecipe.Zones[I].Voice.KeyTrackAmount <> 0.0) then
      Result := 4
    else if (Result < 3) and (ARecipe.Zones[I].Source.Kind = iskKarplus) and
       ((ARecipe.Zones[I].Source.Karplus.SustainSeconds > 0.0) or
        (ARecipe.Zones[I].Source.Karplus.BodyDrive > 0.0) or
        (ARecipe.Zones[I].Source.Karplus.PickAttack > 0.0)) then
      Result := 3
    else if (Result < 2) and
      ((ARecipe.Zones[I].Voice.FilterModel in [vfmSvf, vfmLadder]) or
       (ARecipe.Zones[I].Source.Kind in [iskKarplus, iskUnison])) then
      Result := 2;
  end;
end;

procedure InstrumentIO(const AIO: TRecipeIO; var ARecipe: TInstrumentRecipe);
var I: Integer;
  J: Integer;
  LMagic: Integer;
  LVersion: Integer;
  LRolesMask: Integer;
  LRole: TInstrumentRole;
begin
  if AIO.FReading then
  begin
    LMagic := AIO.N(0);
    if LMagic = $31524950 then LVersion := 1
    else if LMagic = $32524950 then LVersion := 2
    else if LMagic = $33524950 then LVersion := 3
    else if LMagic = $34524950 then LVersion := 4
    else if LMagic = $35524950 then LVersion := 5
    else raise EAudio.Create('Unsupported instrument recipe format');
  end
  else
  begin
    LVersion := InstrumentCodecVersion(ARecipe);
    case LVersion of
      5: LMagic := $35524950;
      4: LMagic := $34524950;
      3: LMagic := $33524950;
      2: LMagic := $32524950;
    else
      LMagic := $31524950;
    end;
    AIO.N(LMagic);
  end;
  ARecipe.Id := AIO.Text(ARecipe.Id, 1024);
  ARecipe.Caption := AIO.Text(ARecipe.Caption, 4096);
  ARecipe.Origin := AIO.Text(ARecipe.Origin, 65536);
  if LVersion >= 5 then
  begin
    ARecipe.Category := TInstrumentCategory(AIO.Count(
      Ord(ARecipe.Category), Ord(High(TInstrumentCategory))));
    ARecipe.MixClass := TInstrumentMixClass(AIO.Count(
      Ord(ARecipe.MixClass), Ord(High(TInstrumentMixClass))));
    LRolesMask := 0;
    if not AIO.FReading then
      for LRole := Low(TInstrumentRole) to High(TInstrumentRole) do
        if LRole in ARecipe.Roles then
          LRolesMask := LRolesMask or (1 shl Ord(LRole));
    LRolesMask := AIO.Count(LRolesMask, 15);
    if AIO.FReading then
    begin
      ARecipe.Roles := [];
      for LRole := Low(TInstrumentRole) to High(TInstrumentRole) do
        if (LRolesMask and (1 shl Ord(LRole))) <> 0 then
          Include(ARecipe.Roles, LRole);
    end;
  end
  else
  begin
    ARecipe.Category := icElectronicSynth;
    ARecipe.MixClass := imcElectronicSynth;
    ARecipe.Roles := [];
  end;
  SetLength(ARecipe.Zones, AIO.Count(Length(ARecipe.Zones), 256));
  for I := 0 to High(ARecipe.Zones) do
  begin
    with ARecipe.Zones[I] do
    begin
      MinimumKey := AIO.N(MinimumKey);
      MaximumKey := AIO.N(MaximumKey);
      MinimumVelocity := AIO.N(MinimumVelocity);
      MaximumVelocity := AIO.N(MaximumVelocity);
      Voice.Shape := TWaveShape(AIO.Count(Ord(Voice.Shape), Ord(High(TWaveShape))));
      Voice.OscillatorQuality := TOscillatorQuality(AIO.Count(
        Ord(Voice.OscillatorQuality), Ord(High(TOscillatorQuality))));
      Voice.Envelope.AttackSeconds := AIO.R(Voice.Envelope.AttackSeconds);
      Voice.Envelope.DecaySeconds := AIO.R(Voice.Envelope.DecaySeconds);
      Voice.Envelope.SustainLevel := AIO.R(Voice.Envelope.SustainLevel);
      Voice.Envelope.ReleaseSeconds := AIO.R(Voice.Envelope.ReleaseSeconds);
      Voice.CutoffHz := AIO.R(Voice.CutoffHz);
      Voice.FilterKind := TFilterKind(AIO.Count(Ord(Voice.FilterKind), Ord(High(TFilterKind))));
      Voice.FilterModel := TVoiceFilterModel(AIO.Count(Ord(Voice.FilterModel), Ord(High(TVoiceFilterModel))));
      Voice.BiquadKind := TBiquadKind(AIO.Count(Ord(Voice.BiquadKind), Ord(High(TBiquadKind))));
      Voice.BiquadQ := AIO.R(Voice.BiquadQ);
      Voice.BiquadGainDb := AIO.R(Voice.BiquadGainDb);
      if LVersion >= 2 then
      begin
        Voice.SvfKind := TSvfKind(AIO.Count(Ord(Voice.SvfKind), Ord(High(TSvfKind))));
        Voice.LadderDrive := AIO.R(Voice.LadderDrive);
      end
      else
      begin
        Voice.SvfKind := svfLowPass;
        Voice.LadderDrive := 1.25;
      end;
      Voice.Pan := AIO.R(Voice.Pan);
      Voice.Gain := AIO.R(Voice.Gain);
      if LVersion >= 4 then
      begin
        Voice.VelocityCutoffAmount := AIO.R(Voice.VelocityCutoffAmount);
        Voice.KeyTrackAmount := AIO.R(Voice.KeyTrackAmount);
      end
      else
      begin
        Voice.VelocityCutoffAmount := 0.0;
        Voice.KeyTrackAmount := 0.0;
      end;
      SourceIO(AIO, Source, LVersion);
      SetLength(Controls, AIO.Count(Length(Controls), 64));
      for J := 0 to High(Controls) do
      begin
        Controls[J].Target := TInstrumentControlTarget(AIO.Count(
          Ord(Controls[J].Target), Ord(High(TInstrumentControlTarget))));
        CurveIO(AIO, Controls[J].Curve);
      end;
      Gate.Enabled := AIO.B(Gate.Enabled);
      CurveIO(AIO, Gate.Held);
      CurveIO(AIO, Gate.Release);
      Gate.ReleaseSeconds := AIO.R(Gate.ReleaseSeconds);
    end;
  end;
end;

procedure EffectsIO(const AIO: TRecipeIO; var AEffects: TEffectRecipes);
var I: Integer;
  J: Integer;
begin
  SetLength(AEffects, AIO.Count(Length(AEffects), 256));
  for I := 0 to High(AEffects) do
  begin
    AEffects[I].Bypass := AIO.B(AEffects[I].Bypass);
    AEffects[I].Settings.Kind := TCatalogEffect(AIO.Count(
      Ord(AEffects[I].Settings.Kind), Ord(High(TCatalogEffect))));
    SetLength(AEffects[I].Settings.Values, AIO.Count(Length(AEffects[I].Settings.Values), 64));
    for J := 0 to High(AEffects[I].Settings.Values) do
    begin
      AEffects[I].Settings.Values[J] := AIO.R(AEffects[I].Settings.Values[J]);
    end;
  end;
end;

procedure MixIO(const AIO: TRecipeIO; var ARecipe: TStemMixRecipe);
var I: Integer;
begin
  if AIO.N($31524D50) <> $31524D50 then
  begin
    raise EAudio.Create('Unsupported stem mix recipe format');
  end;
  SetLength(ARecipe.Parts, AIO.Count(Length(ARecipe.Parts), 15));
  for I := 0 to High(ARecipe.Parts) do
  begin
    ARecipe.Parts[I].Gain := AIO.R(ARecipe.Parts[I].Gain);
    ARecipe.Parts[I].Pan := AIO.R(ARecipe.Parts[I].Pan);
    ARecipe.Parts[I].BypassEffects := AIO.B(ARecipe.Parts[I].BypassEffects);
    EffectsIO(AIO, ARecipe.Parts[I].Effects);
  end;
  ARecipe.StemGain := AIO.R(ARecipe.StemGain);
  ARecipe.MasterGain := AIO.R(ARecipe.MasterGain);
  EffectsIO(AIO, ARecipe.MasterEffects);
  ARecipe.BypassEffects := AIO.B(ARecipe.BypassEffects);
  ARecipe.LimitOutputs := AIO.B(ARecipe.LimitOutputs);
  ARecipe.CeilingDb := AIO.R(ARecipe.CeilingDb);
  ARecipe.LimiterReleaseSeconds := AIO.R(ARecipe.LimiterReleaseSeconds);
  ARecipe.TailSeconds := AIO.R(ARecipe.TailSeconds);
end;

function EncodeInstrumentRecipe(const ARecipe: TInstrumentRecipe;
  const AProgress: TWorkProgressCallback): TAudioBytes;
var LIO: TRecipeIO;
  LRecipe: TInstrumentRecipe;
begin
  LRecipe := CopyInstrumentRecipe(ARecipe);
  LIO := TRecipeIO.Create(nil, False, AProgress);
  try
    InstrumentIO(LIO, LRecipe);
    Result := LIO.Finish;
  finally
    LIO.Free;
  end;
end;

function DecodeInstrumentRecipe(const ABytes: TAudioBytes;
  const AProgress: TWorkProgressCallback): TInstrumentRecipe;
var LIO: TRecipeIO;
  LRecipe: TInstrumentRecipe;
begin
  LRecipe := Default(TInstrumentRecipe);
  LIO := TRecipeIO.Create(ABytes, True, AProgress);
  try
    InstrumentIO(LIO, LRecipe);
    LIO.Finish;
    Result := LRecipe;
  finally
    LIO.Free;
  end;
end;

function EncodeStemMixRecipe(const ARecipe: TStemMixRecipe;
  const ASampleRate: Integer; const AProgress: TWorkProgressCallback): TAudioBytes;
var LIO: TRecipeIO;
  LRecipe: TStemMixRecipe;
begin
  ValidateStemMixRecipe(ARecipe, ASampleRate);
  LRecipe := CopyStemMixRecipe(ARecipe);
  LIO := TRecipeIO.Create(nil, False, AProgress);
  try
    MixIO(LIO, LRecipe);
    Result := LIO.Finish;
  finally
    LIO.Free;
  end;
end;

function DecodeStemMixRecipe(const ABytes: TAudioBytes;
  const ASampleRate: Integer; const AProgress: TWorkProgressCallback): TStemMixRecipe;
var LIO: TRecipeIO;
  LRecipe: TStemMixRecipe;
begin
  LRecipe := Default(TStemMixRecipe);
  LIO := TRecipeIO.Create(ABytes, True, AProgress);
  try
    MixIO(LIO, LRecipe);
    ValidateStemMixRecipe(LRecipe, ASampleRate);
    LIO.Finish;
    Result := LRecipe;
  finally
    LIO.Free;
  end;
end;

end.
