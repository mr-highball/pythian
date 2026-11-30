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
unit pythian.percussion;

{$mode delphi}
{$H+}

interface

uses
  pythian.synth,
  pythian.instrument,
  pythian.automation;

type
  TPercussionKind = (pkKick, pkSnare, pkClosedHat, pkOpenHat, pkClap,
    pkTom, pkRim, pkRide);
  TPercussionCharacter = (pcStandard, pcRichStudio, pcLiveRock);
  TPercussionSettings = record
    Kind: TPercussionKind;
    Gain: Double;
    Pan: Double;
    GateSeconds: Double;
    ReleaseSeconds: Double;
    ToneHz: Double;
    CutoffHz: Double;
    Character: TPercussionCharacter;
  end;

  { Big Boss: primary source-free percussion recipes. Noise/oscillators, curves,
    envelopes, filtering and layered note planning use existing core classes.
    Owns its curves/instrument. Keep this definition alive through planning and
    player construction; playing tones clone the curves and envelopes. }
  TPercussionInstrument = class
  private
    FRate: Integer;
    FSettings: TPercussionSettings;
    FInstrument: TInstrument;
    FCurves: array of TAutomationCurve;
  public
    constructor Create(const ASampleRate: Integer; const ASettings: TPercussionSettings);
    destructor Destroy; override;
    function PlanHit(const AStartFrame: Int64; const AVelocity: Integer;
      const ASeed: Cardinal): TFrameTones;
    function CopySettings: TPercussionSettings;
    property SampleRate: Integer read FRate;
    { Borrowed primary recipe, including its owned automation curves. Keep this
      percussion instrument alive through every stream using the recipe. }
    property Instrument: TInstrument read FInstrument;
  end;

function DefaultPercussionSettings(const AKind: TPercussionKind;
  const ASampleRate: Integer): TPercussionSettings;
{ Explicit GM channel-10 note keys for export/zone selection, never harmonic
  pitch-class membership. Physical oscillator frequency is independent. }
function PercussionKey(const AKind: TPercussionKind): Integer;

implementation

uses
  Math,
  pythian.audio,
  pythian.time,
  pythian.oscillator,
  pythian.filter,
  pythian.biquad;

function PercussionKey(const AKind: TPercussionKind): Integer;
begin
  case AKind of
    pkKick: Result := 36;
    pkSnare: Result := 38;
    pkClosedHat: Result := 42;
    pkOpenHat: Result := 46;
    pkClap: Result := 39;
    pkTom: Result := 45;
    pkRim: Result := 37;
    pkRide: Result := 51;
  else
    raise EAudio.Create('Unsupported percussion kind');
  end;
end;

function DefaultPercussionSettings(const AKind: TPercussionKind;
  const ASampleRate: Integer): TPercussionSettings;
begin
  ValidateAudioFormat(ASampleRate, 2);
  PercussionKey(AKind);
  if ASampleRate < 8000 then
  begin
    raise EAudio.Create('Percussion recipes require at least 8000 Hz');
  end;
  Result := Default(TPercussionSettings);
  Result.Kind := AKind;
  Result.Gain := 0.45;
  Result.GateSeconds := 0.14;
  Result.ReleaseSeconds := 0.04;
  Result.ToneHz := 48;
  Result.CutoffHz := Min(1800, ASampleRate * 0.4);
  case AKind of
    pkSnare:
    begin
      Result.Gain := 0.34;
      Result.GateSeconds := 0.10;
      Result.ToneHz := 180;
      Result.Pan := 0.08;
    end;
    pkClosedHat:
    begin
      Result.Gain := 0.18;
      Result.GateSeconds := 0.045;
      Result.ReleaseSeconds := 0.02;
      Result.ToneHz := 120;
      Result.CutoffHz := Min(7000, ASampleRate * 0.4);
      Result.Pan := -0.15;
    end;
    pkOpenHat:
    begin
      Result.Gain := 0.22;
      Result.GateSeconds := 0.24;
      Result.ReleaseSeconds := 0.14;
      Result.ToneHz := 180;
      Result.CutoffHz := Min(6200, ASampleRate * 0.4);
      Result.Pan := -0.18;
    end;
    pkClap:
    begin
      Result.Gain := 0.34;
      Result.GateSeconds := 0.12;
      Result.ReleaseSeconds := 0.08;
      Result.ToneHz := 340;
      Result.CutoffHz := Min(1550, ASampleRate * 0.4);
      Result.Pan := 0.14;
    end;
    pkTom:
    begin
      Result.Gain := 0.42;
      Result.GateSeconds := 0.18;
      Result.ReleaseSeconds := 0.08;
      Result.ToneHz := 115;
      Result.CutoffHz := Min(1400, ASampleRate * 0.4);
      Result.Pan := -0.22;
    end;
    pkRim:
    begin
      Result.Gain := 0.30;
      Result.GateSeconds := 0.032;
      Result.ReleaseSeconds := 0.015;
      Result.ToneHz := 480;
      Result.CutoffHz := Min(2400, ASampleRate * 0.4);
      Result.Pan := 0.20;
    end;
    pkRide:
    begin
      Result.Gain := 0.20;
      Result.GateSeconds := 0.42;
      Result.ReleaseSeconds := 0.28;
      Result.ToneHz := 320;
      Result.CutoffHz := Min(5200, ASampleRate * 0.4);
      Result.Pan := 0.24;
    end;
  end;
end;

constructor TPercussionInstrument.Create(const ASampleRate: Integer;
  const ASettings: TPercussionSettings);
var
  LZones: TInstrumentZones;
  LPoints: TAutomationPoints;
  LIndex: Integer;
  LKey: Integer;
  LVoice: TSynthVoice;
begin
  inherited Create;
  ValidateAudioFormat(ASampleRate, 2);
  LKey := PercussionKey(ASettings.Kind);
  if ASampleRate < 8000 then
  begin
    raise EAudio.Create('Percussion recipes require at least 8000 Hz');
  end;
  RequireFinite(ASettings.Gain, 'Percussion gain');
  RequireFinite(ASettings.Pan, 'Percussion pan');
  RequireFinite(ASettings.GateSeconds, 'Percussion gate');
  RequireFinite(ASettings.ReleaseSeconds, 'Percussion release');
  RequireFinite(ASettings.ToneHz, 'Percussion physical frequency');
  RequireFinite(ASettings.CutoffHz, 'Percussion cutoff');
  if (ASettings.Gain < 0) or (ASettings.Gain > 4) or
    (ASettings.Pan < -1) or (ASettings.Pan > 1) or
    (ASettings.GateSeconds <= 0) or (ASettings.GateSeconds > 4) or
    (ASettings.ReleaseSeconds < 0) or (ASettings.ReleaseSeconds > 4) or
    (ASettings.ToneHz <= 0) or (ASettings.ToneHz > ASampleRate * 0.1) or
    (ASettings.CutoffHz <= 0) or (ASettings.CutoffHz >= ASampleRate * 0.5) then
  begin
    raise EAudio.Create('Percussion gain/pan/gate/release/frequency/cutoff is outside recipe bounds');
  end;
  FRate := ASampleRate;
  FSettings := ASettings;
  SetLength(LZones, 1);
  if ASettings.Character = pcRichStudio then
  begin
    case ASettings.Kind of
      pkKick: SetLength(LZones, 2);
      pkSnare: SetLength(LZones, 3);
      pkClosedHat, pkOpenHat: SetLength(LZones, 4);
      pkClap, pkRim, pkRide: SetLength(LZones, 2);
    else
      SetLength(LZones, 1);
    end;
  end
  else if ASettings.Character = pcLiveRock then
  begin
    case ASettings.Kind of
      pkKick: SetLength(LZones, 2);
      { Snare: 2 ghost wire-brush zones (vel 1..64) + 3 cracking maple backbeat zones (vel 65..127) }
      pkSnare: SetLength(LZones, 5);
      { Cymbals/Hat: 3 tight closed-hat zones (vel 1..78) + 4 sloshy half-open/ride zones (79..114)
        + 5 hammered bronze crash zones (vel 115..127) }
      pkClosedHat, pkOpenHat, pkRide: SetLength(LZones, 12);
      pkClap, pkRim: SetLength(LZones, 2);
    else
      SetLength(LZones, 1);
    end;
  end
  else if ASettings.Kind in [pkSnare, pkClap, pkRim, pkRide] then
  begin
    SetLength(LZones, 2);
  end;
  SetLength(FCurves, Length(LZones));
  for LIndex := 0 to High(LZones) do
  begin
    LVoice := DefaultSynthVoice;
    LVoice.Shape := wsNoise;
    LVoice.Gain := ASettings.Gain;
    LVoice.Pan := ASettings.Pan;
    LVoice.CutoffHz := ASettings.CutoffHz;
    LVoice.Envelope.AttackSeconds := 0.001;
    LVoice.Envelope.DecaySeconds := ASettings.GateSeconds * 0.8;
    LVoice.Envelope.SustainLevel := 0.01;
    LVoice.Envelope.ReleaseSeconds := ASettings.ReleaseSeconds;
    LZones[LIndex] := Default(TInstrumentZone);
    LZones[LIndex].MinimumKey := LKey;
    LZones[LIndex].MaximumKey := LKey;
    LZones[LIndex].MinimumVelocity := 1;
    LZones[LIndex].MaximumVelocity := 127;
    if (ASettings.Character = pcLiveRock) and (ASettings.Kind = pkSnare) then
    begin
      case LIndex of
        0: begin
          { Tier A (vel 1..64): Soft left-hand ghost wire brush tap }
          LZones[LIndex].MinimumVelocity := 1;
          LZones[LIndex].MaximumVelocity := 64;
          LVoice.Shape := wsNoise;
          LVoice.FilterModel := vfmBiquad;
          LVoice.BiquadKind := bkBandPass;
          LVoice.BiquadQ := 0.90;
          LVoice.CutoffHz := Min(2100.0, ASampleRate * 0.35);
          LVoice.Gain := ASettings.Gain * 0.56;
          LVoice.Envelope.AttackSeconds := 0.0012;
          LVoice.Envelope.DecaySeconds := 0.052;
          LVoice.Envelope.SustainLevel := 0.0;
          LVoice.Envelope.ReleaseSeconds := 0.036;
        end;
        1: begin
          { Tier A (vel 1..64): Soft warm maple shell ghost body }
          LZones[LIndex].MinimumVelocity := 1;
          LZones[LIndex].MaximumVelocity := 64;
          LVoice.Shape := wsSine;
          LVoice.Gain := ASettings.Gain * 0.30;
          LVoice.Envelope.AttackSeconds := 0.001;
          LVoice.Envelope.DecaySeconds := 0.044;
          LVoice.Envelope.SustainLevel := 0.0;
          LVoice.Envelope.ReleaseSeconds := 0.025;
          SetLength(LPoints, 2);
          LPoints[0] := Default(TAutomationPoint);
          LPoints[0].Value := Min(ASampleRate * 0.25, ASettings.ToneHz * 1.38);
          LPoints[0].Transition := atExponential;
          LPoints[1] := Default(TAutomationPoint);
          LPoints[1].Frame := Max(1, Round(ASampleRate * 0.013));
          LPoints[1].Value := ASettings.ToneHz;
          FCurves[LIndex] := TAutomationCurve.Create(LPoints);
          LVoice.Automation.FrequencyHz := FCurves[LIndex];
        end;
        2: begin
          { Tier B (vel 65..127): Full cracking live rock snare body }
          LZones[LIndex].MinimumVelocity := 65;
          LZones[LIndex].MaximumVelocity := 127;
          LVoice.Shape := wsNoise;
          LVoice.FilterModel := vfmBiquad;
          LVoice.BiquadKind := bkBandPass;
          LVoice.BiquadQ := 0.72;
          LVoice.CutoffHz := ASettings.CutoffHz;
          LVoice.Gain := ASettings.Gain * 0.96;
          LVoice.Envelope.AttackSeconds := 0.0008;
          LVoice.Envelope.DecaySeconds := ASettings.GateSeconds * 0.85;
          LVoice.Envelope.SustainLevel := 0.06;
          LVoice.Envelope.ReleaseSeconds := Min(2.0, ASettings.ReleaseSeconds * 1.15);
        end;
        3: begin
          { Tier B (vel 65..127): Tuned maple shell pitch-drop backbeat punch }
          LZones[LIndex].MinimumVelocity := 65;
          LZones[LIndex].MaximumVelocity := 127;
          LVoice.Shape := wsSine;
          LVoice.Gain := ASettings.Gain * 0.60;
          LVoice.Envelope.AttackSeconds := 0.0006;
          LVoice.Envelope.DecaySeconds := Min(ASettings.GateSeconds * 0.76, 0.084);
          LVoice.Envelope.SustainLevel := 0.0;
          LVoice.Envelope.ReleaseSeconds := ASettings.ReleaseSeconds * 0.75;
          SetLength(LPoints, 2);
          LPoints[0] := Default(TAutomationPoint);
          LPoints[0].Value := Min(ASampleRate * 0.25, ASettings.ToneHz * 1.85);
          LPoints[0].Transition := atExponential;
          LPoints[1] := Default(TAutomationPoint);
          LPoints[1].Frame := Max(1, Round(ASampleRate * 0.019));
          LPoints[1].Value := ASettings.ToneHz;
          FCurves[LIndex] := TAutomationCurve.Create(LPoints);
          LVoice.Automation.FrequencyHz := FCurves[LIndex];
        end;
      else
        begin
          { Tier B (vel 65..127): Crisp high snare wire crack/rattle }
          LZones[LIndex].MinimumVelocity := 65;
          LZones[LIndex].MaximumVelocity := 127;
          LVoice.Shape := wsNoise;
          LVoice.FilterModel := vfmBiquad;
          LVoice.BiquadKind := bkHighPass;
          LVoice.BiquadQ := 0.85;
          LVoice.CutoffHz := Min(3450.0, ASampleRate * 0.38);
          LVoice.Gain := ASettings.Gain * 0.48;
          LVoice.Envelope.AttackSeconds := 0.0006;
          LVoice.Envelope.DecaySeconds := ASettings.GateSeconds * 0.74;
          LVoice.Envelope.SustainLevel := 0.04;
          LVoice.Envelope.ReleaseSeconds := Min(2.0, ASettings.ReleaseSeconds * 0.90);
        end;
      end;
      LZones[LIndex].Voice := LVoice;
      Continue;
    end
    else if (ASettings.Character = pcLiveRock) and (ASettings.Kind in [pkClosedHat, pkOpenHat, pkRide]) then
    begin
      if LIndex <= 2 then
      begin
        { Tier A (vel 1..78): Tight closed hi-hat chick / crisp ride stick tip }
        LZones[LIndex].MinimumVelocity := 1;
        LZones[LIndex].MaximumVelocity := 78;
        if LIndex = 0 then
        begin
          LVoice.Shape := wsNoise;
          LVoice.FilterModel := vfmBiquad;
          LVoice.BiquadKind := bkHighPass;
          LVoice.BiquadQ := 0.92;
          LVoice.CutoffHz := Min(Max(ASettings.CutoffHz * 0.90, 5200.0), ASampleRate * 0.41);
          LVoice.Gain := ASettings.Gain * 0.70;
          LVoice.Envelope.AttackSeconds := 0.0007;
          LVoice.Envelope.DecaySeconds := 0.052;
          LVoice.Envelope.SustainLevel := 0.0;
          LVoice.Envelope.ReleaseSeconds := 0.024;
        end
        else
        begin
          LVoice.Shape := wsSquare;
          LVoice.OscillatorQuality := oqPolynomial;
          LVoice.FilterModel := vfmBiquad;
          LVoice.BiquadKind := bkHighPass;
          LVoice.BiquadQ := 0.90;
          LVoice.CutoffHz := Min(4600.0, ASampleRate * 0.40);
          LVoice.Gain := ASettings.Gain * 0.034;
          LVoice.Envelope.AttackSeconds := 0.0006;
          LVoice.Envelope.DecaySeconds := 0.036;
          LVoice.Envelope.SustainLevel := 0.0;
          LVoice.Envelope.ReleaseSeconds := 0.020;
          SetLength(LPoints, 1);
          LPoints[0] := Default(TAutomationPoint);
          if LIndex = 1 then
            LPoints[0].Value := Min(ASampleRate * 0.34, 3120.0)
          else
            LPoints[0].Value := Min(ASampleRate * 0.39, 5140.0);
          FCurves[LIndex] := TAutomationCurve.Create(LPoints);
          LVoice.Automation.FrequencyHz := FCurves[LIndex];
        end;
      end
      else if LIndex <= 6 then
      begin
        { Tier B (vel 79..114): Sloshy half-open rock hi-hat / warm bronze ride wash }
        LZones[LIndex].MinimumVelocity := 79;
        LZones[LIndex].MaximumVelocity := 114;
        if LIndex = 3 then
        begin
          LVoice.Shape := wsNoise;
          LVoice.FilterModel := vfmBiquad;
          LVoice.BiquadKind := bkHighPass;
          LVoice.BiquadQ := 0.68;
          LVoice.CutoffHz := Min(Max(ASettings.CutoffHz * 0.64, 3450.0), ASampleRate * 0.40);
          LVoice.Gain := ASettings.Gain * 0.80;
          LVoice.Envelope.AttackSeconds := 0.0014;
          LVoice.Envelope.DecaySeconds := Max(0.18, ASettings.GateSeconds * 1.40);
          LVoice.Envelope.SustainLevel := 0.22;
          LVoice.Envelope.ReleaseSeconds := Min(2.0, Max(0.22, ASettings.ReleaseSeconds * 2.2));
        end
        else
        begin
          LVoice.Shape := wsSquare;
          LVoice.OscillatorQuality := oqPolynomial;
          LVoice.FilterModel := vfmBiquad;
          LVoice.BiquadKind := bkHighPass;
          LVoice.BiquadQ := 0.85;
          LVoice.CutoffHz := Min(3600.0, ASampleRate * 0.38);
          LVoice.Gain := ASettings.Gain * 0.038;
          LVoice.Envelope.AttackSeconds := 0.0015;
          LVoice.Envelope.DecaySeconds := 0.16;
          LVoice.Envelope.SustainLevel := 0.14;
          LVoice.Envelope.ReleaseSeconds := 0.18;
          SetLength(LPoints, 1);
          LPoints[0] := Default(TAutomationPoint);
          case LIndex of
            4: LPoints[0].Value := Min(ASampleRate * 0.30, 1620.0);
            5: LPoints[0].Value := Min(ASampleRate * 0.34, 2485.0);
          else
            LPoints[0].Value := Min(ASampleRate * 0.38, 3890.0);
          end;
          FCurves[LIndex] := TAutomationCurve.Create(LPoints);
          LVoice.Automation.FrequencyHz := FCurves[LIndex];
        end;
      end
      else
      begin
        { Tier C (vel 115..127): Massive hammered bronze crash cymbal with shimmering tail }
        LZones[LIndex].MinimumVelocity := 115;
        LZones[LIndex].MaximumVelocity := 127;
        if LIndex = 7 then
        begin
          LVoice.Shape := wsNoise;
          LVoice.FilterModel := vfmBiquad;
          LVoice.BiquadKind := bkHighPass;
          LVoice.BiquadQ := 0.58;
          LVoice.CutoffHz := Min(Max(ASettings.CutoffHz * 0.46, 2450.0), ASampleRate * 0.38);
          LVoice.Gain := ASettings.Gain * 1.04;
          LVoice.Envelope.AttackSeconds := 0.003;
          LVoice.Envelope.DecaySeconds := 0.28;
          LVoice.Envelope.SustainLevel := 0.54;
          LVoice.Envelope.ReleaseSeconds := 0.88;
        end
        else
        begin
          LVoice.Shape := wsSquare;
          LVoice.OscillatorQuality := oqPolynomial;
          LVoice.FilterModel := vfmBiquad;
          LVoice.BiquadKind := bkHighPass;
          LVoice.BiquadQ := 0.78;
          LVoice.CutoffHz := Min(2600.0, ASampleRate * 0.36);
          LVoice.Gain := ASettings.Gain * 0.044;
          LVoice.Envelope.AttackSeconds := 0.003;
          LVoice.Envelope.DecaySeconds := 0.24;
          LVoice.Envelope.SustainLevel := 0.42;
          LVoice.Envelope.ReleaseSeconds := 0.68;
          SetLength(LPoints, 1);
          LPoints[0] := Default(TAutomationPoint);
          case LIndex of
            8:  LPoints[0].Value := Min(ASampleRate * 0.26, 1185.0);
            9:  LPoints[0].Value := Min(ASampleRate * 0.31, 1892.0);
            10: LPoints[0].Value := Min(ASampleRate * 0.35, 2974.0);
          else
            LPoints[0].Value := Min(ASampleRate * 0.39, 4682.0);
          end;
          FCurves[LIndex] := TAutomationCurve.Create(LPoints);
          LVoice.Automation.FrequencyHz := FCurves[LIndex];
        end;
      end;
      LZones[LIndex].Voice := LVoice;
      Continue;
    end;
    if (ASettings.Character in [pcRichStudio, pcLiveRock]) and (ASettings.Kind = pkKick) and (LIndex = 1) then
    begin
      { Beater transient: tight click for studio, punchy wooden felt slap for live rock kit }
      LVoice.Shape := wsNoise;
      LVoice.FilterModel := vfmBiquad;
      LVoice.BiquadKind := bkBandPass;
      if ASettings.Character = pcLiveRock then
      begin
        LVoice.BiquadQ := 1.05;
        LVoice.CutoffHz := Min(2150, ASampleRate * 0.36);
        LVoice.Gain := ASettings.Gain * 0.36;
        LVoice.Envelope.AttackSeconds := 0.0005;
        LVoice.Envelope.DecaySeconds := 0.016;
        LVoice.Envelope.SustainLevel := 0.0;
        LVoice.Envelope.ReleaseSeconds := 0.009;
      end
      else
      begin
        LVoice.BiquadQ := 1.2;
        LVoice.CutoffHz := Min(2400, ASampleRate * 0.36);
        LVoice.Gain := ASettings.Gain * 0.24;
        LVoice.Envelope.AttackSeconds := 0.0005;
        LVoice.Envelope.DecaySeconds := 0.011;
        LVoice.Envelope.SustainLevel := 0.0;
        LVoice.Envelope.ReleaseSeconds := 0.006;
      end;
    end
    else if (ASettings.Character in [pcRichStudio, pcLiveRock]) and (ASettings.Kind = pkSnare) and (LIndex = 2) then
    begin
      { Crisp high-band snare wire crack/rattle layer }
      LVoice.Shape := wsNoise;
      LVoice.FilterModel := vfmBiquad;
      LVoice.BiquadKind := bkHighPass;
      LVoice.BiquadQ := 0.85;
      if ASettings.Character = pcLiveRock then
      begin
        LVoice.CutoffHz := Min(3450, ASampleRate * 0.38);
        LVoice.Gain := ASettings.Gain * 0.44;
        LVoice.Envelope.AttackSeconds := 0.0006;
        LVoice.Envelope.DecaySeconds := ASettings.GateSeconds * 0.72;
        LVoice.Envelope.SustainLevel := 0.0;
        LVoice.Envelope.ReleaseSeconds := ASettings.ReleaseSeconds * 0.75;
      end
      else
      begin
        LVoice.CutoffHz := Min(4200, ASampleRate * 0.38);
        LVoice.Gain := ASettings.Gain * 0.34;
        LVoice.Envelope.AttackSeconds := 0.0006;
        LVoice.Envelope.DecaySeconds := ASettings.GateSeconds * 0.58;
        LVoice.Envelope.SustainLevel := 0.0;
        LVoice.Envelope.ReleaseSeconds := ASettings.ReleaseSeconds * 0.6;
      end;
    end
    else if (ASettings.Character = pcLiveRock) and
            (ASettings.Kind in [pkClosedHat, pkOpenHat, pkRide]) and (LIndex >= 1) then
    begin
      { Subtle hammered bronze cymbal overtone undertone (avoids ringing cowbell resonance) }
      LVoice.Shape := wsSquare;
      LVoice.OscillatorQuality := oqPolynomial;
      LVoice.FilterModel := vfmBiquad;
      LVoice.BiquadKind := bkHighPass;
      LVoice.BiquadQ := 0.85;
      LVoice.CutoffHz := Min(3800.0, ASampleRate * 0.38);
      LVoice.Gain := ASettings.Gain * 0.042;
      LVoice.Envelope.AttackSeconds := 0.0015;
      LVoice.Envelope.DecaySeconds := Max(0.18, ASettings.GateSeconds * 1.25);
      LVoice.Envelope.SustainLevel := 0.0;
      LVoice.Envelope.ReleaseSeconds := Max(0.10, ASettings.ReleaseSeconds * 1.45);
      SetLength(LPoints, 1);
      LPoints[0] := Default(TAutomationPoint);
      case LIndex of
        1: LPoints[0].Value := Min(ASampleRate * 0.30, 1485.0);
        2: LPoints[0].Value := Min(ASampleRate * 0.33, 2218.0);
        3: LPoints[0].Value := Min(ASampleRate * 0.36, 3384.0);
      else
        LPoints[0].Value := Min(ASampleRate * 0.39, 5042.0);
      end;
      FCurves[LIndex] := TAutomationCurve.Create(LPoints);
      LVoice.Automation.FrequencyHz := FCurves[LIndex];
    end
    else if (ASettings.Character = pcRichStudio) and (ASettings.Kind in [pkClosedHat, pkOpenHat]) and (LIndex >= 1) then
    begin
      { Classic TR-808/909 metallic inharmonic oscillator cluster for authentic cymbal shimmer }
      LVoice.Shape := wsSquare;
      LVoice.OscillatorQuality := oqPolynomial;
      LVoice.FilterModel := vfmBiquad;
      LVoice.BiquadKind := bkHighPass;
      LVoice.BiquadQ := 1.4;
      LVoice.CutoffHz := Min(Max(ASettings.CutoffHz * 0.92, 4200), ASampleRate * 0.42);
      LVoice.Gain := ASettings.Gain * 0.14;
      LVoice.Envelope.AttackSeconds := 0.0005;
      LVoice.Envelope.DecaySeconds := ASettings.GateSeconds * 0.72;
      LVoice.Envelope.SustainLevel := 0.0;
      LVoice.Envelope.ReleaseSeconds := ASettings.ReleaseSeconds * 0.85;
      SetLength(LPoints, 1);
      LPoints[0] := Default(TAutomationPoint);
      case LIndex of
        1: LPoints[0].Value := Min(ASampleRate * 0.34, 2940.0);
        2: LPoints[0].Value := Min(ASampleRate * 0.36, 4255.0);
      else
        LPoints[0].Value := Min(ASampleRate * 0.38, 6124.0);
      end;
      FCurves[LIndex] := TAutomationCurve.Create(LPoints);
      LVoice.Automation.FrequencyHz := FCurves[LIndex];
    end
    else if (ASettings.Kind in [pkKick, pkTom]) or
      ((ASettings.Kind in [pkSnare, pkRim]) and (LIndex = 1)) then
    begin
      LVoice.Shape := wsSine;
      SetLength(LPoints, 1);
      LPoints[0] := Default(TAutomationPoint);
      LPoints[0].Value := ASettings.ToneHz;
      if ASettings.Kind = pkKick then
      begin
        SetLength(LPoints, 3);
        if ASettings.Character = pcLiveRock then
        begin
          { Woody acoustic kick head thump (tighter decay, natural drum pitch drop) }
          LPoints[0].Value := ASettings.ToneHz * 2.95;
          LPoints[0].Transition := atExponential;
          LPoints[1].Frame := Max(1, Round(ASampleRate * 0.015));
          LPoints[1].Value := ASettings.ToneHz * 1.28;
          LPoints[1].Transition := atExponential;
          LPoints[2].Frame := Max(LPoints[1].Frame + 1, Round(ASampleRate * 0.068));
          LPoints[2].Value := ASettings.ToneHz;
          LVoice.Envelope.DecaySeconds := Min(ASettings.GateSeconds * 0.72, 0.115);
          LVoice.Envelope.SustainLevel := 0.0;
        end
        else
        begin
          if ASettings.Character = pcRichStudio then
            LPoints[0].Value := ASettings.ToneHz * 3.4
          else
            LPoints[0].Value := ASettings.ToneHz * 3;
          LPoints[0].Transition := atExponential;
          LPoints[1].Frame := Max(1, Round(ASampleRate * 0.012));
          LPoints[1].Value := ASettings.ToneHz * 1.35;
          LPoints[1].Transition := atExponential;
          LPoints[2].Frame := Max(LPoints[1].Frame + 1, Round(ASampleRate * 0.075));
          LPoints[2].Value := ASettings.ToneHz;
        end;
      end
      else if (ASettings.Kind = pkSnare) and (ASettings.Character in [pcRichStudio, pcLiveRock]) then
      begin
        { Tuned snare shell pitch-drop transient (stronger maple/brass body on live rock) }
        SetLength(LPoints, 2);
        if ASettings.Character = pcLiveRock then
        begin
          LPoints[0].Value := Min(ASampleRate * 0.25, ASettings.ToneHz * 1.82);
          LPoints[0].Transition := atExponential;
          LPoints[1].Frame := Max(1, Round(ASampleRate * 0.019));
          LPoints[1].Value := ASettings.ToneHz;
          LVoice.Gain := ASettings.Gain * 0.56;
          LVoice.Envelope.DecaySeconds := Min(ASettings.GateSeconds * 0.72, 0.078);
        end
        else
        begin
          LPoints[0].Value := Min(ASampleRate * 0.25, ASettings.ToneHz * 1.68);
          LPoints[0].Transition := atExponential;
          LPoints[1].Frame := Max(1, Round(ASampleRate * 0.024));
          LPoints[1].Value := ASettings.ToneHz;
          LVoice.Gain := ASettings.Gain * 0.42;
          LVoice.Envelope.DecaySeconds := Min(ASettings.GateSeconds * 0.62, 0.065);
        end;
        LVoice.Envelope.SustainLevel := 0.0;
      end
      else if ASettings.Kind = pkTom then
      begin
        SetLength(LPoints, 2);
        LPoints[0].Value := ASettings.ToneHz * 1.75;
        LPoints[0].Transition := atExponential;
        LPoints[1].Frame := Max(1, Round(ASampleRate * 0.06));
        LPoints[1].Value := ASettings.ToneHz;
      end
      else if ASettings.Kind = pkRim then
      begin
        LVoice.Shape := wsTriangle;
        LVoice.Gain := ASettings.Gain * 0.55;
        LVoice.Envelope.DecaySeconds := ASettings.GateSeconds * 0.55;
      end
      else
      begin
        LVoice.Gain := ASettings.Gain * 0.3;
      end;
      FCurves[LIndex] := TAutomationCurve.Create(LPoints);
      LVoice.Automation.FrequencyHz := FCurves[LIndex];
    end
    else if ASettings.Kind in [pkClosedHat, pkOpenHat] then
    begin
      LVoice.FilterKind := fkHighPass;
      LVoice.FilterModel := vfmBiquad;
      LVoice.BiquadKind := bkHighPass;
      if ASettings.Character = pcLiveRock then
      begin
        { Warm acoustic hammered bronze crash / ride / sloshy open-hat wash }
        LVoice.BiquadQ := 0.65;
        LVoice.CutoffHz := Min(Max(ASettings.CutoffHz * 0.62, 3400.0), ASampleRate * 0.40);
        LVoice.Gain := ASettings.Gain * 0.82;
        LVoice.Envelope.AttackSeconds := 0.0015;
        LVoice.Envelope.DecaySeconds := Max(0.24, ASettings.GateSeconds * 1.65);
        LVoice.Envelope.SustainLevel := 0.0;
        LVoice.Envelope.ReleaseSeconds := Max(0.14, ASettings.ReleaseSeconds * 1.90);
      end
      else
      begin
        if ASettings.Kind = pkOpenHat then
          LVoice.BiquadQ := 1.1;
        if ASettings.Character = pcRichStudio then
          LVoice.Gain := ASettings.Gain * 0.62;
      end;
    end
    else if ASettings.Kind = pkClap then
    begin
      LVoice.FilterModel := vfmBiquad;
      LVoice.BiquadKind := bkBandPass;
      if LIndex = 0 then
      begin
        LVoice.BiquadQ := 1.4;
        LVoice.Envelope.DecaySeconds := 0.028;
        LVoice.Gain := ASettings.Gain * 0.85;
      end
      else
      begin
        LVoice.BiquadQ := 0.85;
        LVoice.Envelope.AttackSeconds := 0.012;
        LVoice.Envelope.DecaySeconds := ASettings.GateSeconds;
        LVoice.Gain := ASettings.Gain * 0.72;
      end;
    end
    else if ASettings.Kind = pkRide then
    begin
      LVoice.FilterModel := vfmBiquad;
      if LIndex = 0 then
      begin
        LVoice.BiquadKind := bkHighPass;
        LVoice.BiquadQ := 0.9;
        LVoice.Gain := ASettings.Gain * 0.78;
      end
      else
      begin
        LVoice.Shape := wsSquare;
        LVoice.OscillatorQuality := oqPolynomial;
        LVoice.BiquadKind := bkBandPass;
        LVoice.BiquadQ := 3.2;
        LVoice.Gain := ASettings.Gain * 0.28;
        LVoice.Envelope.DecaySeconds := ASettings.GateSeconds * 0.65;
        SetLength(LPoints, 1);
        LPoints[0] := Default(TAutomationPoint);
        LPoints[0].Value := Min(ASampleRate * 0.2, ASettings.ToneHz * 2.41);
        FCurves[LIndex] := TAutomationCurve.Create(LPoints);
        LVoice.Automation.FrequencyHz := FCurves[LIndex];
      end;
    end
    else
    begin
      LVoice.FilterModel := vfmBiquad;
      LVoice.BiquadKind := bkBandPass;
      LVoice.BiquadQ := 0.7;
      if ASettings.Kind = pkRim then
        LVoice.BiquadQ := 2.4;
    end;
    LZones[LIndex].Voice := LVoice;
  end;
  FInstrument := TInstrument.Create(LZones);
end;

destructor TPercussionInstrument.Destroy;
var
  LCurve: TAutomationCurve;
begin
  FInstrument.Free;
  for LCurve in FCurves do
  begin
    LCurve.Free;
  end;
  inherited Destroy;
end;

function TPercussionInstrument.PlanHit(const AStartFrame: Int64;
  const AVelocity: Integer; const ASeed: Cardinal): TFrameTones;
begin
  Result := FInstrument.PlanNote(PercussionKey(FSettings.Kind), AVelocity,
    FRate, AStartFrame, SampleFramesFromSeconds(FSettings.GateSeconds, FRate), ASeed);
end;

function TPercussionInstrument.CopySettings: TPercussionSettings;
begin
  Result := FSettings;
end;

end.
