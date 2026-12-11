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
unit pythian.openmic.score;

{$mode delphi}
{$H+}

interface

uses
  fpjson,
  pythian.audio,
  pythian.acoustic.profile,
  pythian.percussion,
  pythian.phys.types,
  pythian.phys.performer.fretted,
  pythian.phys.render,
  pythian.phys.drum.types,
  pythian.phys.drum.render,
  pythian.tone.rig,
  pythian.vocal.blueprint;

const
  OpenMicPartScoreFormat = 'pythian.openmic.part.v1';
  MaxOpenMicEventsPerPart = 16384;

type
  TOpenMicTempoChange = record
    Bar: Integer;        { 1-based bar where new tempo takes effect }
    TempoBpm: Double;    { 35..260 BPM }
  end;
  TOpenMicTempoMap = array of TOpenMicTempoChange;

  TOpenMicTimebase = record
    TempoBpm: Double;
    BeatsPerBar: Integer;
    BeatUnit: Integer;
    TotalBars: Integer;
    TailSeconds: Double;
    SampleRate: Integer;
    TonicPitchClass: Integer;
    TempoMap: TOpenMicTempoMap;
  end;

  TOpenMicNoteEvent = record
    Bar: Integer;           { 1-based; ignored when OnsetMs >= 0 }
    Step16: Double;         { 0..15.999 fractional 16th-note step in bar }
    DurationSteps: Double;  { duration in 16th-note steps (default 2.0) }
    OnsetMs: Double;        { <0 = use Bar+Step16; >=0 = explicit ms }
    DurationMs: Double;     { <=0 = use DurationSteps; >0 = explicit ms }
    MidiNote: Integer;      { 12..108 }
    Velocity: Integer;      { 1..127 }
    Staccato01: Double;     { 0..1 palm-mute / crisp damp }
    Expressive01: Double;   { 0..1 bends / vibrato / solo accent }
    ChordGroup: Integer;    { <0 single note; >=0 simultaneous chord strum group }
    StrumMs: Double;        { >0 downstroke ms, <0 upstroke ms, 0 auto }
    InstrumentId: String;   { optional per-note override }
    Lyric: String;          { optional syllable text for vocal role }
  end;
  TOpenMicNoteEvents = array of TOpenMicNoteEvent;

  TOpenMicDrumEvent = record
    Bar: Integer;
    Step16: Double;
    OnsetMs: Double;
    Piece: TPercussionKind;
    Velocity: Integer;      { 1..127 }
    IsFill: Boolean;
    IsPeak: Boolean;
  end;
  TOpenMicDrumEvents = array of TOpenMicDrumEvent;

  TOpenMicVocalFx = record
    Enabled: Boolean;
    PresetId: String;
    HighPassHz: Double;       { 20..400 Hz rumble cut (default 90) }
    PresenceBoostDb: Double;  { -6..+9 dB clarity peak at 2.9 kHz }
    AirBoostDb: Double;       { -4..+6 dB high shelf at 9.5 kHz }
    DeEss01: Double;          { 0..1 sibilance tamer around 6.8 kHz }
    CompAmount01: Double;     { 0..1 smooth optical vocal leveler }
    Drive01: Double;          { 0..1 warm analog tube/tape grit }
    DelayMix01: Double;       { 0..0.75 stereo tape echo mix }
    DelayMs: Double;          { 25..900 ms (overridden when DelaySync <> 'off') }
    DelaySync: String;        { 'off' | '1/16' | '1/8' | '1/8d' | '1/4' }
    DelayFeedback01: Double;  { 0..0.78 }
    DelayPingPong01: Double;  { 0..1 stereo ping-pong width }
    ReverbMix01: Double;      { 0..0.75 ducked FDN vocal plate/hall mix }
    ReverbDecaySec: Double;   { 0.3..6.5 s }
    ReverbPreDelayMs: Double; { 0..120 ms vocal upfront pre-delay }
    ReverbDuck01: Double;     { 0..0.95 real-time key-down reverb ducking }
    ReverbShimmer01: Double;  { 0..0.60 ethereal upper-octave shimmer }
    StereoWidth01: Double;    { 0..1.50 wet stereo image width }
  end;

  TOpenMicPartScore = record
    RoleId: String;
    InstrumentId: String;
    DrumKit: TPercussionCharacter;
    UsePhysicalStrings: Boolean;
    UsePhysicalDrums: Boolean;
    ToneRigPresetId: String;
    HasCustomToneRig: Boolean;
    ToneRig: TRoleToneRig;
    DrumRigPresetId: String;
    HasCustomDrumRig: Boolean;
    DrumRig: TPhysicalDrumRig;
    VocalFxPresetId: String;
    HasVocalFx: Boolean;
    VocalFx: TOpenMicVocalFx;
    ExternalWavPath: String;
    ExternalOffsetMs: Double;
    GainDb: Double;
    Pan: Double;            { -1..+1 }
    LyricsText: String;
    SummaryNote: String;
    Notes: TOpenMicNoteEvents;
    DrumHits: TOpenMicDrumEvents;
  end;
  TOpenMicPartScores = array of TOpenMicPartScore;

  TOpenMicDrumSubStems = array[0..2] of TPhysFloatSamples; { 0=Kick, 1=Snare, 2=Hat+Aux }

  TOpenMicStemRenderResult = record
    Active: Boolean;
    Samples: TPhysFloatSamples;      { Interleaved stereo float32 }
    DrumSubStems: TOpenMicDrumSubStems; { Populated when RoleId = 'drums' }
    HasDrumSubStems: Boolean;
    FrameCount: Int64;
    SampleRate: Integer;
    EventCount: Integer;
    PeakDbFs: Double;
    RmsDbFs: Double;
    EngineUsed: String;
    Summary: String;
  end;

  TOpenMicClashEvent = record
    Bar: Integer;
    Step16: Integer;
    RoleA: String;
    RoleB: String;
    MidiA: Integer;
    MidiB: Integer;
    IntervalSemi: Integer;
    Severity: String;
  end;
  TOpenMicClashEvents = array of TOpenMicClashEvent;

  TOpenMicVocalOffGridEvent = record
    Bar: Integer;
    Step16: Double;
    NearestStep16: Double;
    ErrorMs: Double;
    Lyric: String;
  end;
  TOpenMicVocalOffGridEvents = array of TOpenMicVocalOffGridEvent;

  TOpenMicCrossPartAudit = record
    TotalBars: Integer;
    ActiveRoles: Integer;
    TotalNoteEvents: Integer;
    TotalDrumEvents: Integer;
    HarmonicClashCount: Integer;
    Clashes: TOpenMicClashEvents;
    BassKickLockPct: Double;
    BarCoveragePct: Double;
    DynamicSpanVel: Integer;
    VocalNoteCount: Integer;
    VocalGridLockPct: Double;
    VocalOffGridCount: Integer;
    VocalMeanGridErrorMs: Double;
    VocalMaxGridErrorMs: Double;
    VocalOffGridExamples: TOpenMicVocalOffGridEvents;
    Flags: array of String;
    Summary: String;
  end;

function DefaultOpenMicTimebase: TOpenMicTimebase;
function DefaultOpenMicVocalFx: TOpenMicVocalFx;
function TryFindOpenMicVocalFxPreset(const APresetId: String; out AFx: TOpenMicVocalFx): Boolean;
procedure ApplyVocalFxJsonOverrides(var AFx: TOpenMicVocalFx; const AObj: TJSONObject);
function EncodeOpenMicVocalFxJSON(const AFx: TOpenMicVocalFx): TJSONObject;
function ListOpenMicVocalFxPresetsJSON: TJSONArray;
procedure ApplyOpenMicVocalFxStereo(var ASamples: TPhysFloatSamples;
  const AFrameCount: Int64; const ASampleRate: Integer;
  const ATempoBpm: Double; const AFx: TOpenMicVocalFx);
function DefaultOpenMicPartScore(const ARoleId: String): TOpenMicPartScore;
function NormalizeOpenMicRoleId(const ARoleId: String): String;
function OpenMicRoleToPhysicalIndex(const ARoleId: String): Integer;
function TryParseOpenMicDrumPiece(const AKey: String; out APiece: TPercussionKind): Boolean;
function OpenMicDrumPieceKey(const APiece: TPercussionKind): String;

function OpenMicTempoAtBar(const ATimebase: TOpenMicTimebase; const ABar: Integer): Double;
function OpenMicBarStepToSeconds(const ATimebase: TOpenMicTimebase;
  const ABar: Integer; const AStep16: Double): Double;
function OpenMicBarStepToFrame(const ATimebase: TOpenMicTimebase;
  const ABar: Integer; const AStep16: Double): Int64;
function OpenMicTimebaseDurationSeconds(const ATimebase: TOpenMicTimebase): Double;
function OpenMicTimebaseTotalFrames(const ATimebase: TOpenMicTimebase): Int64;

function ParseOpenMicTimebaseJSON(const AObj: TJSONObject): TOpenMicTimebase;
function EncodeOpenMicTimebaseJSON(const ATimebase: TOpenMicTimebase): TJSONObject;

function ParseOpenMicPartJSON(const AObj: TJSONObject;
  const ADefaultRoleId: String = ''): TOpenMicPartScore;
function EncodeOpenMicPartJSON(const APart: TOpenMicPartScore): TJSONObject;

function BuildOpenMicVocalEvents(const APart: TOpenMicPartScore;
  const ATimebase: TOpenMicTimebase): TVocalScoreEvents;

{ Renders one Open Mic role score through Pythian's full native raw engines
  (48/96/192 kHz Physical Strings + WDF Tube Amp, Physical Coupled Membrane &
  Bronze Cymbal / WDF 808 Drums, ALL 104+ Built-In/World/Synth/Vocal-Guide
  Catalog Recipes + Tone Rig pedalboard, or external resampled vocal WAV). }
procedure RenderOpenMicPartStereo(const APart: TOpenMicPartScore;
  const ATimebase: TOpenMicTimebase; const AQuality: TPhysicalQualityTier;
  const AAcoustic: TAcousticProfile; const ASeed: Cardinal;
  out AResult: TOpenMicStemRenderResult;
  const ACheck: TPhysicalRenderCheck = nil);

{ Pure-Pascal multi-agent cross-part score audit: checks Bass<->Kick rhythmic
  pocket lock, inter-part minor-2nd harmonic clashes, bar coverage, and
  velocity dynamics across all active bandmates. }
function AuditOpenMicCrossPartScores(const AParts: TOpenMicPartScores;
  const ATimebase: TOpenMicTimebase): TOpenMicCrossPartAudit;
function EncodeOpenMicCrossPartAuditJSON(const AAudit: TOpenMicCrossPartAudit): TJSONObject;
{ Pure-Pascal beat-aligned vocal audio sync & 1-4 kHz presence-band SNR audit.
  Measures each scored vocal word's acoustic onset & vowel peak in AVocalSamples
  against both the scored note start and the nearest clean 8th/16th/triplet grid,
  computes systemic external_offset_ms drift, and compares vocal 1-4 kHz energy
  against ABackingSamples during active sung slots. }
function AuditOpenMicVocalAudioSyncJSON(const AVocalPart: TOpenMicPartScore;
  const ATimebase: TOpenMicTimebase;
  const AVocalSamples, ABackingSamples: TPhysFloatSamples;
  const AFrameCount: Int64): TJSONObject;

implementation

uses
  Classes,
  Math,
  SysUtils,
  pythian.biquad,
  pythian.effects.studio,
  pythian.instrument,
  pythian.instrument.catalog,
  pythian.instrument.recipe,
  pythian.resample,
  pythian.synth,
  pythian.wave.read;

function ClampD(const V, AMin, AMax: Double): Double; inline;
begin
  if IsNan(V) or IsInfinite(V) then Exit(AMin);
  if V < AMin then Exit(AMin);
  if V > AMax then Exit(AMax);
  Result := V;
end;

function ClampI(const V, AMin, AMax: Integer): Integer; inline;
begin
  if V < AMin then Exit(AMin);
  if V > AMax then Exit(AMax);
  Result := V;
end;

function Round2(const V: Double): Double; inline;
begin
  if IsNan(V) or IsInfinite(V) then Exit(0.0);
  Result := Round(V * 100.0) / 100.0;
end;

function LinToDbFs(const ALinear: Double): Double;
begin
  if ALinear <= 1E-7 then Exit(-120.0);
  Result := Max(-120.0, 20.0 * Log10(ALinear));
end;

function SoftLimit(const X: Double): Double; inline;
begin
  if X > 0.92 then Result := 0.92 + 0.07 * Tanh((X - 0.92) / 0.07)
  else if X < -0.92 then Result := -0.92 + 0.07 * Tanh((X + 0.92) / 0.07)
  else Result := X;
end;

function DefaultOpenMicTimebase: TOpenMicTimebase;
begin
  Result := Default(TOpenMicTimebase);
  Result.TempoBpm := 96.0;
  Result.BeatsPerBar := 4;
  Result.BeatUnit := 4;
  Result.TotalBars := 16;
  Result.TailSeconds := 3.0;
  Result.SampleRate := 48000;
  Result.TonicPitchClass := 0;
  Result.TempoMap := nil;
end;

function NormalizeOpenMicRoleId(const ARoleId: String): String;
var
  S: String;
begin
  S := LowerCase(Trim(ARoleId));
  if (S = 'rhythm') or (S = 'rhythm_guitar') or (S = 'chords') or (S = 'guitar') then
    Exit('harmony');
  if (S = 'lead_guitar') or (S = 'solo') or (S = 'melody') then
    Exit('lead');
  if (S = 'drum') or (S = 'percussion') or (S = 'kit') then
    Exit('drums');
  if (S = 'vocals') or (S = 'voice') or (S = 'singer') then
    Exit('vocal');
  if (S = 'aux_1') or (S = 'keys') or (S = 'synth') then
    Exit('aux1');
  if (S = 'aux_2') or (S = 'organ') or (S = 'pad') then
    Exit('aux2');
  if (S = 'critic') or (S = 'mix') or (S = 'engineer') then
    Exit('producer');
  Result := S;
end;

function DefaultInstrumentForRole(const ARoleId: String): String;
var
  R: String;
begin
  R := NormalizeOpenMicRoleId(ARoleId);
  if R = 'bass' then Result := 'picked-rock-bass'
  else if R = 'harmony' then Result := 'fuzz-guitar'
  else if R = 'lead' then Result := 'crunch-guitar'
  else if R = 'vocal' then Result := 'vocal-guide-ooh'
  else if R = 'aux1' then Result := 'rock-organ'
  else if R = 'aux2' then Result := 'analog-pad'
  else Result := '';
end;

function DefaultOpenMicVocalFx: TOpenMicVocalFx;
begin
  Result := Default(TOpenMicVocalFx);
  Result.Enabled := False;
  Result.PresetId := 'dry';
  Result.HighPassHz := 90.0;
  Result.PresenceBoostDb := 0.0;
  Result.AirBoostDb := 0.0;
  Result.DeEss01 := 0.0;
  Result.CompAmount01 := 0.0;
  Result.Drive01 := 0.0;
  Result.DelayMix01 := 0.0;
  Result.DelayMs := 140.0;
  Result.DelaySync := 'off';
  Result.DelayFeedback01 := 0.22;
  Result.DelayPingPong01 := 0.45;
  Result.ReverbMix01 := 0.0;
  Result.ReverbDecaySec := 1.4;
  Result.ReverbPreDelayMs := 28.0;
  Result.ReverbDuck01 := 0.50;
  Result.ReverbShimmer01 := 0.0;
  Result.StereoWidth01 := 1.0;
end;

function TryFindOpenMicVocalFxPreset(const APresetId: String; out AFx: TOpenMicVocalFx): Boolean;
var
  K: String;
begin
  AFx := DefaultOpenMicVocalFx;
  K := LowerCase(Trim(APresetId));
  if (K = '') or (K = 'dry') or (K = 'off') or (K = 'none') then
  begin
    AFx.PresetId := 'dry';
    AFx.Enabled := False;
    Exit(True);
  end;
  Result := True;
  AFx.Enabled := True;
  AFx.PresetId := K;
  if K = 'intimate_studio' then
  begin
    AFx.HighPassHz := 85.0;
    AFx.PresenceBoostDb := 2.2;
    AFx.AirBoostDb := 1.8;
    AFx.DeEss01 := 0.25;
    AFx.CompAmount01 := 0.45;
    AFx.Drive01 := 0.12;
    AFx.DelayMix01 := 0.06;
    AFx.DelayMs := 95.0;
    AFx.DelaySync := 'off';
    AFx.DelayFeedback01 := 0.12;
    AFx.DelayPingPong01 := 0.35;
    AFx.ReverbMix01 := 0.14;
    AFx.ReverbDecaySec := 0.95;
    AFx.ReverbPreDelayMs := 22.0;
    AFx.ReverbDuck01 := 0.55;
    AFx.StereoWidth01 := 1.0;
  end
  else if K = 'rock_plate' then
  begin
    AFx.HighPassHz := 105.0;
    AFx.PresenceBoostDb := 3.4;
    AFx.AirBoostDb := 1.6;
    AFx.DeEss01 := 0.30;
    AFx.CompAmount01 := 0.62;
    AFx.Drive01 := 0.28;
    AFx.DelayMix01 := 0.14;
    AFx.DelayMs := 125.0;
    AFx.DelaySync := 'off';
    AFx.DelayFeedback01 := 0.16;
    AFx.DelayPingPong01 := 0.40;
    AFx.ReverbMix01 := 0.22;
    AFx.ReverbDecaySec := 1.65;
    AFx.ReverbPreDelayMs := 34.0;
    AFx.ReverbDuck01 := 0.68;
    AFx.StereoWidth01 := 1.12;
  end
  else if K = 'arena_rock' then
  begin
    AFx.HighPassHz := 110.0;
    AFx.PresenceBoostDb := 3.8;
    AFx.AirBoostDb := 2.2;
    AFx.DeEss01 := 0.32;
    AFx.CompAmount01 := 0.68;
    AFx.Drive01 := 0.34;
    AFx.DelayMix01 := 0.22;
    AFx.DelaySync := '1/8d';
    AFx.DelayFeedback01 := 0.32;
    AFx.DelayPingPong01 := 0.65;
    AFx.ReverbMix01 := 0.32;
    AFx.ReverbDecaySec := 2.85;
    AFx.ReverbPreDelayMs := 48.0;
    AFx.ReverbDuck01 := 0.72;
    AFx.StereoWidth01 := 1.25;
  end
  else if K = 'desert_slapback' then
  begin
    AFx.HighPassHz := 115.0;
    AFx.PresenceBoostDb := 3.2;
    AFx.AirBoostDb := 0.8;
    AFx.DeEss01 := 0.22;
    AFx.CompAmount01 := 0.58;
    AFx.Drive01 := 0.42;
    AFx.DelayMix01 := 0.28;
    AFx.DelayMs := 118.0;
    AFx.DelaySync := 'off';
    AFx.DelayFeedback01 := 0.22;
    AFx.DelayPingPong01 := 0.30;
    AFx.ReverbMix01 := 0.16;
    AFx.ReverbDecaySec := 1.35;
    AFx.ReverbPreDelayMs := 26.0;
    AFx.ReverbDuck01 := 0.60;
    AFx.StereoWidth01 := 1.08;
  end
  else if K = 'dreamy_hall' then
  begin
    AFx.HighPassHz := 95.0;
    AFx.PresenceBoostDb := 1.6;
    AFx.AirBoostDb := 2.8;
    AFx.DeEss01 := 0.35;
    AFx.CompAmount01 := 0.48;
    AFx.Drive01 := 0.08;
    AFx.DelayMix01 := 0.24;
    AFx.DelaySync := '1/8';
    AFx.DelayFeedback01 := 0.38;
    AFx.DelayPingPong01 := 0.78;
    AFx.ReverbMix01 := 0.42;
    AFx.ReverbDecaySec := 3.80;
    AFx.ReverbPreDelayMs := 42.0;
    AFx.ReverbDuck01 := 0.62;
    AFx.ReverbShimmer01 := 0.22;
    AFx.StereoWidth01 := 1.32;
  end
  else if K = 'gritty_megaphone' then
  begin
    AFx.HighPassHz := 320.0;
    AFx.PresenceBoostDb := 6.5;
    AFx.AirBoostDb := -3.5;
    AFx.DeEss01 := 0.15;
    AFx.CompAmount01 := 0.82;
    AFx.Drive01 := 0.78;
    AFx.DelayMix01 := 0.18;
    AFx.DelayMs := 92.0;
    AFx.DelaySync := 'off';
    AFx.DelayFeedback01 := 0.20;
    AFx.DelayPingPong01 := 0.20;
    AFx.ReverbMix01 := 0.15;
    AFx.ReverbDecaySec := 0.85;
    AFx.ReverbPreDelayMs := 16.0;
    AFx.ReverbDuck01 := 0.45;
    AFx.StereoWidth01 := 0.85;
  end
  else if K = 'space_echo' then
  begin
    AFx.HighPassHz := 105.0;
    AFx.PresenceBoostDb := 2.8;
    AFx.AirBoostDb := 2.0;
    AFx.DeEss01 := 0.28;
    AFx.CompAmount01 := 0.56;
    AFx.Drive01 := 0.32;
    AFx.DelayMix01 := 0.36;
    AFx.DelaySync := '1/8d';
    AFx.DelayFeedback01 := 0.48;
    AFx.DelayPingPong01 := 0.85;
    AFx.ReverbMix01 := 0.30;
    AFx.ReverbDecaySec := 3.10;
    AFx.ReverbPreDelayMs := 46.0;
    AFx.ReverbDuck01 := 0.70;
    AFx.ReverbShimmer01 := 0.16;
    AFx.StereoWidth01 := 1.30;
  end
  else
  begin
    AFx := DefaultOpenMicVocalFx;
    Result := False;
  end;
end;

procedure ApplyVocalFxJsonOverrides(var AFx: TOpenMicVocalFx; const AObj: TJSONObject);
var
  LSync: String;
begin
  if AObj = nil then Exit;
  if AObj.Find('enabled') <> nil then AFx.Enabled := AObj.Get('enabled', AFx.Enabled)
  else AFx.Enabled := True;
  if AObj.Find('highpass_hz') <> nil then AFx.HighPassHz := ClampD(AObj.Get('highpass_hz', AFx.HighPassHz), 20.0, 400.0);
  if AObj.Find('presence_boost_db') <> nil then AFx.PresenceBoostDb := ClampD(AObj.Get('presence_boost_db', AFx.PresenceBoostDb), -6.0, 9.0);
  if AObj.Find('air_boost_db') <> nil then AFx.AirBoostDb := ClampD(AObj.Get('air_boost_db', AFx.AirBoostDb), -4.0, 6.0);
  if AObj.Find('deess') <> nil then AFx.DeEss01 := ClampD(AObj.Get('deess', AFx.DeEss01), 0.0, 1.0);
  if AObj.Find('comp_amount') <> nil then AFx.CompAmount01 := ClampD(AObj.Get('comp_amount', AFx.CompAmount01), 0.0, 1.0);
  if AObj.Find('drive') <> nil then AFx.Drive01 := ClampD(AObj.Get('drive', AFx.Drive01), 0.0, 1.0);
  if AObj.Find('delay_mix') <> nil then AFx.DelayMix01 := ClampD(AObj.Get('delay_mix', AFx.DelayMix01), 0.0, 0.75);
  if AObj.Find('delay_ms') <> nil then AFx.DelayMs := ClampD(AObj.Get('delay_ms', AFx.DelayMs), 25.0, 900.0);
  if AObj.Find('delay_sync') <> nil then
  begin
    LSync := LowerCase(Trim(AObj.Get('delay_sync', 'off')));
    if (LSync = '1/16') or (LSync = '1/8') or (LSync = '1/8d') or (LSync = '1/4') then
      AFx.DelaySync := LSync
    else
      AFx.DelaySync := 'off';
  end;
  if AObj.Find('delay_feedback') <> nil then AFx.DelayFeedback01 := ClampD(AObj.Get('delay_feedback', AFx.DelayFeedback01), 0.0, 0.78);
  if AObj.Find('delay_ping_pong') <> nil then AFx.DelayPingPong01 := ClampD(AObj.Get('delay_ping_pong', AFx.DelayPingPong01), 0.0, 1.0);
  if AObj.Find('reverb_mix') <> nil then AFx.ReverbMix01 := ClampD(AObj.Get('reverb_mix', AFx.ReverbMix01), 0.0, 0.75);
  if AObj.Find('reverb_decay_sec') <> nil then AFx.ReverbDecaySec := ClampD(AObj.Get('reverb_decay_sec', AFx.ReverbDecaySec), 0.3, 6.5);
  if AObj.Find('reverb_predelay_ms') <> nil then AFx.ReverbPreDelayMs := ClampD(AObj.Get('reverb_predelay_ms', AFx.ReverbPreDelayMs), 0.0, 120.0);
  if AObj.Find('reverb_duck') <> nil then AFx.ReverbDuck01 := ClampD(AObj.Get('reverb_duck', AFx.ReverbDuck01), 0.0, 0.95);
  if AObj.Find('reverb_shimmer') <> nil then AFx.ReverbShimmer01 := ClampD(AObj.Get('reverb_shimmer', AFx.ReverbShimmer01), 0.0, 0.60);
  if AObj.Find('stereo_width') <> nil then AFx.StereoWidth01 := ClampD(AObj.Get('stereo_width', AFx.StereoWidth01), 0.0, 1.50);
end;

function EncodeOpenMicVocalFxJSON(const AFx: TOpenMicVocalFx): TJSONObject;
begin
  Result := TJSONObject.Create;
  Result.Add('enabled', AFx.Enabled);
  Result.Add('preset_id', AFx.PresetId);
  Result.Add('highpass_hz', Round2(AFx.HighPassHz));
  Result.Add('presence_boost_db', Round2(AFx.PresenceBoostDb));
  Result.Add('air_boost_db', Round2(AFx.AirBoostDb));
  Result.Add('deess', Round2(AFx.DeEss01));
  Result.Add('comp_amount', Round2(AFx.CompAmount01));
  Result.Add('drive', Round2(AFx.Drive01));
  Result.Add('delay_mix', Round2(AFx.DelayMix01));
  Result.Add('delay_ms', Round2(AFx.DelayMs));
  Result.Add('delay_sync', AFx.DelaySync);
  Result.Add('delay_feedback', Round2(AFx.DelayFeedback01));
  Result.Add('delay_ping_pong', Round2(AFx.DelayPingPong01));
  Result.Add('reverb_mix', Round2(AFx.ReverbMix01));
  Result.Add('reverb_decay_sec', Round2(AFx.ReverbDecaySec));
  Result.Add('reverb_predelay_ms', Round2(AFx.ReverbPreDelayMs));
  Result.Add('reverb_duck', Round2(AFx.ReverbDuck01));
  Result.Add('reverb_shimmer', Round2(AFx.ReverbShimmer01));
  Result.Add('stereo_width', Round2(AFx.StereoWidth01));
end;

function ListOpenMicVocalFxPresetsJSON: TJSONArray;
const
  CNames: array[0..7] of String = (
    'dry', 'intimate_studio', 'rock_plate', 'arena_rock',
    'desert_slapback', 'dreamy_hall', 'gritty_megaphone', 'space_echo');
  CDescs: array[0..7] of String = (
    'Unprocessed dry vocal stem (bypass all vocal FX)',
    'Clean studio voice: gentle 2.9 kHz presence, optical leveler, tight room reverb',
    'Classic rock vocal plate: upfront compression, warm grit, ducked plate reverb & short slap',
    'Big stadium chorus: strong presence, dotted-8th stereo echo & long ducked hall reverb',
    'Stoner/desert rock tape slapback (118 ms), warm tube saturation & tight dry-forward room',
    'Chillwave/shoegaze dreamy hall: airy top shelf, 8th ping-pong echo & subtle shimmer bloom',
    'Band-limited saturated lo-fi/megaphone rock grit (320 Hz HPF + strong presence & drive)',
    'Psychedelic space rock dotted-8th ping-pong tape echo + wide ducked bloom reverb');
var
  I: Integer;
  LFx: TOpenMicVocalFx;
  LRow: TJSONObject;
begin
  Result := TJSONArray.Create;
  for I := 0 to High(CNames) do
  begin
    TryFindOpenMicVocalFxPreset(CNames[I], LFx);
    LRow := EncodeOpenMicVocalFxJSON(LFx);
    LRow.Add('description', CDescs[I]);
    Result.Add(LRow);
  end;
end;

procedure ApplyOpenMicVocalFxStereo(var ASamples: TPhysFloatSamples;
  const AFrameCount: Int64; const ASampleRate: Integer;
  const ATempoBpm: Double; const AFx: TOpenMicVocalFx);
var
  LHpf, LPres, LAir, LDeEss: TBiquadFilter;
  LS: TBiquadSettings;
  LEcho: TTapeEchoEffect;
  LReverb: TBloomReverbEffect;
  LDelayMs, LBeatMs, LDriveG, LCompAtk, LCompRel, LCompEnv, LThresh, LRatio: Double;
  LMakeup, LPeak, LGainRed, LInL, LInR, LOutL, LOutR, LMid, LSide: Double;
  I: Int64;
begin
  if (not AFx.Enabled) or (AFrameCount <= 0) or (Length(ASamples) < SizeInt(AFrameCount) * 2) then
    Exit;

  LHpf := nil; LPres := nil; LAir := nil; LDeEss := nil;
  LEcho := nil; LReverb := nil;
  try
    if AFx.HighPassHz > 25.0 then
    begin
      LS := DefaultBiquadSettings;
      LS.Kind := bkHighPass;
      LS.FrequencyHz := ClampD(AFx.HighPassHz, 25.0, 400.0);
      LS.Q := 0.707;
      LHpf := TBiquadFilter.Create(ASampleRate, LS, 2);
    end;
    if Abs(AFx.PresenceBoostDb) > 0.05 then
    begin
      LS := DefaultBiquadSettings;
      LS.Kind := bkPeak;
      LS.FrequencyHz := 2900.0;
      LS.Q := 1.15;
      LS.GainDb := ClampD(AFx.PresenceBoostDb, -6.0, 9.0);
      LPres := TBiquadFilter.Create(ASampleRate, LS, 2);
    end;
    if Abs(AFx.AirBoostDb) > 0.05 then
    begin
      LS := DefaultBiquadSettings;
      LS.Kind := bkHighShelf;
      LS.FrequencyHz := 9500.0;
      LS.Q := 0.707;
      LS.GainDb := ClampD(AFx.AirBoostDb, -4.0, 6.0);
      LAir := TBiquadFilter.Create(ASampleRate, LS, 2);
    end;
    if AFx.DeEss01 > 0.02 then
    begin
      LS := DefaultBiquadSettings;
      LS.Kind := bkPeak;
      LS.FrequencyHz := 6800.0;
      LS.Q := 2.4;
      LS.GainDb := -5.5 * ClampD(AFx.DeEss01, 0.0, 1.0);
      LDeEss := TBiquadFilter.Create(ASampleRate, LS, 2);
    end;

    if AFx.DelayMix01 > 0.005 then
    begin
      LBeatMs := 60000.0 / ClampD(ATempoBpm, 35.0, 260.0);
      if AFx.DelaySync = '1/16' then LDelayMs := LBeatMs * 0.25
      else if AFx.DelaySync = '1/8' then LDelayMs := LBeatMs * 0.5
      else if AFx.DelaySync = '1/8d' then LDelayMs := LBeatMs * 0.75
      else if AFx.DelaySync = '1/4' then LDelayMs := LBeatMs
      else LDelayMs := AFx.DelayMs;
      LDelayMs := ClampD(LDelayMs, 25.0, 950.0);
      LEcho := TTapeEchoEffect.Create(ASampleRate, LDelayMs,
        ClampD(AFx.DelayFeedback01, 0.0, 0.78),
        ClampD(AFx.DelayPingPong01, 0.0, 1.0),
        4600.0, 240.0, 0.15, ClampD(0.15 + AFx.Drive01 * 0.35, 0.0, 0.8),
        ClampD(AFx.DelayMix01, 0.0, 0.75));
    end;

    if AFx.ReverbMix01 > 0.005 then
    begin
      LReverb := TBloomReverbEffect.Create(ASampleRate,
        ClampD(AFx.ReverbDecaySec, 0.3, 6.5),
        ClampD(AFx.ReverbPreDelayMs, 0.0, 120.0),
        0.38, 220.0,
        ClampD(AFx.ReverbDuck01, 0.0, 0.85),
        160.0,
        ClampD(AFx.ReverbShimmer01, 0.0, 0.60),
        ClampD(AFx.StereoWidth01, 0.2, 1.0),
        ClampD(AFx.ReverbMix01, 0.0, 0.75));
    end;

    LCompAtk := Exp(-1.0 / Max(1.0, ASampleRate * 0.008));
    LCompRel := Exp(-1.0 / Max(1.0, ASampleRate * 0.140));
    LCompEnv := 0.0;
    LThresh := 0.28 - 0.18 * ClampD(AFx.CompAmount01, 0.0, 1.0);
    LRatio := 1.0 + 4.5 * ClampD(AFx.CompAmount01, 0.0, 1.0);
    LMakeup := 1.0 + 0.65 * ClampD(AFx.CompAmount01, 0.0, 1.0);
    LDriveG := 1.0 + 3.2 * ClampD(AFx.Drive01, 0.0, 1.0);

    for I := 0 to AFrameCount - 1 do
    begin
      LInL := Double(ASamples[SizeInt(I) * 2]);
      LInR := Double(ASamples[SizeInt(I) * 2 + 1]);

      if LHpf <> nil then begin LHpf.ProcessStereo(LInL, LInR, LOutL, LOutR); LInL := LOutL; LInR := LOutR; end;
      if LPres <> nil then begin LPres.ProcessStereo(LInL, LInR, LOutL, LOutR); LInL := LOutL; LInR := LOutR; end;
      if LAir <> nil then begin LAir.ProcessStereo(LInL, LInR, LOutL, LOutR); LInL := LOutL; LInR := LOutR; end;
      if LDeEss <> nil then begin LDeEss.ProcessStereo(LInL, LInR, LOutL, LOutR); LInL := LOutL; LInR := LOutR; end;

      { Smooth optical vocal compressor }
      if AFx.CompAmount01 > 0.01 then
      begin
        LPeak := Max(Abs(LInL), Abs(LInR));
        if LPeak > LCompEnv then LCompEnv := LCompAtk * LCompEnv + (1.0 - LCompAtk) * LPeak
        else LCompEnv := LCompRel * LCompEnv + (1.0 - LCompRel) * LPeak;
        if LCompEnv > LThresh then
          LGainRed := (LThresh + (LCompEnv - LThresh) / LRatio) / Max(1E-6, LCompEnv)
        else
          LGainRed := 1.0;
        LInL := LInL * LGainRed * LMakeup;
        LInR := LInR * LGainRed * LMakeup;
      end;

      { Warm analog tube/tape vocal saturation }
      if AFx.Drive01 > 0.01 then
      begin
        LInL := Tanh(LInL * LDriveG) / Tanh(LDriveG);
        LInR := Tanh(LInR * LDriveG) / Tanh(LDriveG);
      end;

      { Stereo tape delay -> ducked studio FDN bloom reverb }
      if LEcho <> nil then begin LEcho.Process(LInL, LInR, LOutL, LOutR); LInL := LOutL; LInR := LOutR; end;
      if LReverb <> nil then begin LReverb.Process(LInL, LInR, LOutL, LOutR); LInL := LOutL; LInR := LOutR; end;

      { Mid/Side stereo width adjustment }
      if Abs(AFx.StereoWidth01 - 1.0) > 0.01 then
      begin
        LMid := 0.5 * (LInL + LInR);
        LSide := 0.5 * (LInL - LInR) * ClampD(AFx.StereoWidth01, 0.0, 1.5);
        LInL := LMid + LSide;
        LInR := LMid - LSide;
      end;

      ASamples[SizeInt(I) * 2] := Single(SoftLimit(LInL));
      ASamples[SizeInt(I) * 2 + 1] := Single(SoftLimit(LInR));
    end;
  finally
    LReverb.Free;
    LEcho.Free;
    LDeEss.Free;
    LAir.Free;
    LPres.Free;
    LHpf.Free;
  end;
end;

function DefaultOpenMicPartScore(const ARoleId: String): TOpenMicPartScore;
begin
  Result := Default(TOpenMicPartScore);
  Result.RoleId := NormalizeOpenMicRoleId(ARoleId);
  Result.InstrumentId := DefaultInstrumentForRole(Result.RoleId);
  Result.DrumKit := pcLiveRock;
  Result.UsePhysicalStrings := True;
  Result.UsePhysicalDrums := True;
  Result.ToneRig := DefaultRoleToneRig;
  Result.DrumRig := DefaultPhysicalDrumRig;
  Result.VocalFx := DefaultOpenMicVocalFx;
  Result.GainDb := 0.0;
  Result.Pan := 0.0;
  if Result.RoleId = 'harmony' then Result.Pan := -0.35
  else if Result.RoleId = 'lead' then Result.Pan := 0.30
  else if Result.RoleId = 'aux1' then Result.Pan := -0.25
  else if Result.RoleId = 'aux2' then Result.Pan := 0.25;
end;

function OpenMicRoleToPhysicalIndex(const ARoleId: String): Integer;
var
  R: String;
begin
  R := NormalizeOpenMicRoleId(ARoleId);
  if R = 'bass' then Result := 0
  else if (R = 'harmony') or (R = 'aux1') then Result := 1
  else Result := 2;
end;

function TryParseOpenMicDrumPiece(const AKey: String; out APiece: TPercussionKind): Boolean;
var
  S: String;
begin
  S := LowerCase(Trim(AKey));
  Result := True;
  if (S = 'kick') or (S = 'bd') or (S = 'bass_drum') then APiece := pkKick
  else if (S = 'snare') or (S = 'sd') then APiece := pkSnare
  else if (S = 'closed_hat') or (S = 'hat') or (S = 'chh') or (S = 'hihat') then APiece := pkClosedHat
  else if (S = 'open_hat') or (S = 'ohh') or (S = 'crash') then APiece := pkOpenHat
  else if (S = 'clap') or (S = 'handclap') then APiece := pkClap
  else if (S = 'tom') or (S = 'floor_tom') or (S = 'rack_tom') then APiece := pkTom
  else if (S = 'rim') or (S = 'rimshot') or (S = 'sidestick') then APiece := pkRim
  else if (S = 'ride') or (S = 'ride_bell') then APiece := pkRide
  else if (S = 'cowbell') or (S = 'bell') then APiece := pkCowbell
  else
  begin
    APiece := pkKick;
    Result := False;
  end;
end;

function OpenMicDrumPieceKey(const APiece: TPercussionKind): String;
begin
  case APiece of
    pkKick: Result := 'kick';
    pkSnare: Result := 'snare';
    pkClosedHat: Result := 'closed_hat';
    pkOpenHat: Result := 'open_hat';
    pkClap: Result := 'clap';
    pkTom: Result := 'tom';
    pkRim: Result := 'rim';
    pkRide: Result := 'ride';
    pkCowbell: Result := 'cowbell';
  else
    Result := 'kick';
  end;
end;

function OpenMicTempoAtBar(const ATimebase: TOpenMicTimebase; const ABar: Integer): Double;
var
  I: Integer;
begin
  Result := ClampD(ATimebase.TempoBpm, 35.0, 260.0);
  for I := 0 to High(ATimebase.TempoMap) do
    if (ATimebase.TempoMap[I].Bar <= ABar) and (ATimebase.TempoMap[I].TempoBpm >= 35.0) then
      Result := ClampD(ATimebase.TempoMap[I].TempoBpm, 35.0, 260.0);
end;

function OpenMicBarStepToSeconds(const ATimebase: TOpenMicTimebase;
  const ABar: Integer; const AStep16: Double): Double;
var
  LBeatsPerBar, LTargetBar, B: Integer;
  LBarBpm, LBeatSec, LStepSec, LStepsPerBar: Double;
begin
  LBeatsPerBar := ClampI(ATimebase.BeatsPerBar, 1, 12);
  LStepsPerBar := LBeatsPerBar * 4.0;
  LTargetBar := Max(1, ABar);
  Result := 0.0;
  for B := 1 to LTargetBar - 1 do
  begin
    LBarBpm := OpenMicTempoAtBar(ATimebase, B);
    Result := Result + (60.0 / LBarBpm) * LBeatsPerBar;
  end;
  LBarBpm := OpenMicTempoAtBar(ATimebase, LTargetBar);
  LBeatSec := 60.0 / LBarBpm;
  LStepSec := LBeatSec * 0.25;
  Result := Result + ClampD(AStep16, 0.0, LStepsPerBar * 4.0) * LStepSec;
end;

function OpenMicBarStepToFrame(const ATimebase: TOpenMicTimebase;
  const ABar: Integer; const AStep16: Double): Int64;
var
  LRate: Integer;
begin
  LRate := Max(8000, ATimebase.SampleRate);
  Result := Round(OpenMicBarStepToSeconds(ATimebase, ABar, AStep16) * LRate);
end;

function OpenMicTimebaseDurationSeconds(const ATimebase: TOpenMicTimebase): Double;
var
  LBars: Integer;
begin
  LBars := ClampI(ATimebase.TotalBars, 1, 512);
  Result := OpenMicBarStepToSeconds(ATimebase, LBars + 1, 0.0) +
    ClampD(ATimebase.TailSeconds, 0.5, 12.0);
end;

function OpenMicTimebaseTotalFrames(const ATimebase: TOpenMicTimebase): Int64;
var
  LRate: Integer;
begin
  LRate := Max(8000, ATimebase.SampleRate);
  Result := Max(Int64(LRate), Round(OpenMicTimebaseDurationSeconds(ATimebase) * LRate));
end;

function ParseOpenMicTimebaseJSON(const AObj: TJSONObject): TOpenMicTimebase;
var
  LArr: TJSONArray;
  LItem: TJSONObject;
  I, N: Integer;
  LSig: String;
  LSlash: SizeInt;
begin
  Result := DefaultOpenMicTimebase;
  if AObj = nil then Exit;
  Result.TempoBpm := ClampD(AObj.Get('tempo_bpm', Result.TempoBpm), 35.0, 260.0);
  Result.BeatsPerBar := ClampI(AObj.Get('beats_per_bar', Result.BeatsPerBar), 1, 12);
  Result.BeatUnit := ClampI(AObj.Get('beat_unit', Result.BeatUnit), 2, 16);
  LSig := Trim(AObj.Get('time_signature', ''));
  if LSig <> '' then
  begin
    LSlash := Pos('/', LSig);
    if LSlash > 1 then
    begin
      Result.BeatsPerBar := ClampI(StrToIntDef(Copy(LSig, 1, LSlash - 1), Result.BeatsPerBar), 1, 12);
      Result.BeatUnit := ClampI(StrToIntDef(Copy(LSig, LSlash + 1, Length(LSig)), Result.BeatUnit), 2, 16);
    end;
  end;
  Result.TotalBars := ClampI(AObj.Get('total_bars', Result.TotalBars), 1, 512);
  Result.TailSeconds := ClampD(AObj.Get('tail_seconds', Result.TailSeconds), 0.5, 12.0);
  Result.SampleRate := ClampI(AObj.Get('sample_rate', Result.SampleRate), 24000, 96000);
  Result.TonicPitchClass := ((AObj.Get('tonic_pc', 0) mod 12) + 12) mod 12;

  if (AObj.Find('tempo_map') <> nil) and (AObj.Find('tempo_map').JSONType = jtArray) then
  begin
    LArr := AObj.Arrays['tempo_map'];
    N := Min(64, LArr.Count);
    SetLength(Result.TempoMap, N);
    for I := 0 to N - 1 do
      if LArr.Items[I].JSONType = jtObject then
      begin
        LItem := LArr.Objects[I];
        Result.TempoMap[I].Bar := ClampI(LItem.Get('bar', 1), 1, Result.TotalBars);
        Result.TempoMap[I].TempoBpm := ClampD(LItem.Get('tempo_bpm', Result.TempoBpm), 35.0, 260.0);
      end;
  end;
end;

function EncodeOpenMicTimebaseJSON(const ATimebase: TOpenMicTimebase): TJSONObject;
var
  LArr: TJSONArray;
  LItem: TJSONObject;
  I: Integer;
begin
  Result := TJSONObject.Create;
  Result.Add('tempo_bpm', Round2(ATimebase.TempoBpm));
  Result.Add('beats_per_bar', ATimebase.BeatsPerBar);
  Result.Add('beat_unit', ATimebase.BeatUnit);
  Result.Add('time_signature', Format('%d/%d', [ATimebase.BeatsPerBar, ATimebase.BeatUnit]));
  Result.Add('total_bars', ATimebase.TotalBars);
  Result.Add('tail_seconds', Round2(ATimebase.TailSeconds));
  Result.Add('sample_rate', ATimebase.SampleRate);
  Result.Add('tonic_pc', ATimebase.TonicPitchClass);
  Result.Add('duration_seconds', Round2(OpenMicTimebaseDurationSeconds(ATimebase)));
  LArr := TJSONArray.Create;
  for I := 0 to High(ATimebase.TempoMap) do
  begin
    LItem := TJSONObject.Create;
    LItem.Add('bar', ATimebase.TempoMap[I].Bar);
    LItem.Add('tempo_bpm', Round2(ATimebase.TempoMap[I].TempoBpm));
    LArr.Add(LItem);
  end;
  Result.Add('tempo_map', LArr);
end;

function TryFindAnyToneRigPreset(const APresetId: String;
  const AInstrumentId: String; out ARig: TRoleToneRig): Boolean;
var
  LPreset: TToneRigPreset;
  LFam, F: TToneRigFamily;
  LKey: String;
begin
  Result := False;
  LKey := LowerCase(Trim(APresetId));
  if LKey = '' then Exit;
  LFam := ClassifyInstrumentToneFamily(AInstrumentId);
  if FindToneRigPreset(LFam, LKey, LPreset) then
  begin
    ARig := LPreset.Rig;
    ARig.Enabled := True;
    Exit(True);
  end;
  for F := Low(TToneRigFamily) to High(TToneRigFamily) do
    if (F <> LFam) and FindToneRigPreset(F, LKey, LPreset) then
    begin
      ARig := LPreset.Rig;
      ARig.Enabled := True;
      Exit(True);
    end;
end;

procedure ApplyToneRigJsonOverrides(var ARig: TRoleToneRig; const AObj: TJSONObject);
var
  LModKey: String;
  LMod: TToneModKind;
begin
  if AObj = nil then Exit;
  ARig.Enabled := AObj.Get('enabled', True);
  if AObj.Find('drive_enabled') <> nil then ARig.DriveEnabled := AObj.Get('drive_enabled', ARig.DriveEnabled);
  if AObj.Find('drive_amount') <> nil then ARig.DriveAmount := AObj.Get('drive_amount', ARig.DriveAmount);
  if AObj.Find('fuzz_amount') <> nil then ARig.FuzzAmount := AObj.Get('fuzz_amount', ARig.FuzzAmount);
  if AObj.Find('drive_tone') <> nil then ARig.DriveTone := AObj.Get('drive_tone', ARig.DriveTone);
  if AObj.Find('tone_enabled') <> nil then ARig.ToneEnabled := AObj.Get('tone_enabled', ARig.ToneEnabled);
  if AObj.Find('bass') <> nil then ARig.Bass := AObj.Get('bass', ARig.Bass);
  if AObj.Find('mid') <> nil then ARig.Mid := AObj.Get('mid', ARig.Mid);
  if AObj.Find('treble') <> nil then ARig.Treble := AObj.Get('treble', ARig.Treble);
  if AObj.Find('presence') <> nil then ARig.Presence := AObj.Get('presence', ARig.Presence);
  if AObj.Find('cabinet_index') <> nil then ARig.CabinetIndex := AObj.Get('cabinet_index', ARig.CabinetIndex);
  if AObj.Find('pickup_index') <> nil then ARig.PickupIndex := AObj.Get('pickup_index', ARig.PickupIndex);
  if AObj.Find('mod_enabled') <> nil then ARig.ModEnabled := AObj.Get('mod_enabled', ARig.ModEnabled);
  LModKey := Trim(AObj.Get('mod_kind', ''));
  if (LModKey <> '') and TryParseToneModKind(LModKey, LMod) then
    ARig.ModKind := LMod;
  if AObj.Find('mod_rate') <> nil then ARig.ModRate := AObj.Get('mod_rate', ARig.ModRate);
  if AObj.Find('mod_depth') <> nil then ARig.ModDepth := AObj.Get('mod_depth', ARig.ModDepth);
  if AObj.Find('mod_mix') <> nil then ARig.ModMix := AObj.Get('mod_mix', ARig.ModMix);
  if AObj.Find('delay_enabled') <> nil then ARig.DelayEnabled := AObj.Get('delay_enabled', ARig.DelayEnabled);
  if AObj.Find('delay_time') <> nil then ARig.DelayTime := AObj.Get('delay_time', ARig.DelayTime);
  if AObj.Find('delay_feedback') <> nil then ARig.DelayFeedback := AObj.Get('delay_feedback', ARig.DelayFeedback);
  if AObj.Find('delay_mix') <> nil then ARig.DelayMix := AObj.Get('delay_mix', ARig.DelayMix);
  if AObj.Find('reverb_enabled') <> nil then ARig.ReverbEnabled := AObj.Get('reverb_enabled', ARig.ReverbEnabled);
  if AObj.Find('reverb_decay') <> nil then ARig.ReverbDecay := AObj.Get('reverb_decay', ARig.ReverbDecay);
  if AObj.Find('reverb_shimmer') <> nil then ARig.ReverbShimmer := AObj.Get('reverb_shimmer', ARig.ReverbShimmer);
  if AObj.Find('reverb_mix') <> nil then ARig.ReverbMix := AObj.Get('reverb_mix', ARig.ReverbMix);
  if AObj.Find('warmth_enabled') <> nil then ARig.WarmthEnabled := AObj.Get('warmth_enabled', ARig.WarmthEnabled);
  if AObj.Find('comp_punch') <> nil then ARig.CompPunch := AObj.Get('comp_punch', ARig.CompPunch);
  if AObj.Find('tape_warmth') <> nil then ARig.TapeWarmth := AObj.Get('tape_warmth', ARig.TapeWarmth);
  if AObj.Find('stereo_width') <> nil then ARig.StereoWidth := AObj.Get('stereo_width', ARig.StereoWidth);
  NormalizeRoleToneRig(ARig);
end;

procedure ApplyDrumRigJsonOverrides(var ARig: TPhysicalDrumRig; const AObj: TJSONObject);
var
  LB: TDrumBeaterMaterial;
  LS: String;
begin
  if AObj = nil then Exit;
  ARig.Enabled := AObj.Get('enabled', True);
  if AObj.Find('kick_tune_semi') <> nil then ARig.KickTuneSemi := AObj.Get('kick_tune_semi', ARig.KickTuneSemi);
  if AObj.Find('kick_punch') <> nil then ARig.KickPunch01 := AObj.Get('kick_punch', ARig.KickPunch01);
  if AObj.Find('kick_damp') <> nil then ARig.KickDamp01 := AObj.Get('kick_damp', ARig.KickDamp01);
  LS := Trim(AObj.Get('kick_beater', ''));
  if (LS <> '') and TryParseDrumBeater(LS, LB) then ARig.KickBeater := LB;
  if AObj.Find('snare_tune_semi') <> nil then ARig.SnareTuneSemi := AObj.Get('snare_tune_semi', ARig.SnareTuneSemi);
  if AObj.Find('snare_wire_tension') <> nil then ARig.SnareWireTension01 := AObj.Get('snare_wire_tension', ARig.SnareWireTension01);
  if AObj.Find('snare_wire_mix') <> nil then ARig.SnareWireMix01 := AObj.Get('snare_wire_mix', ARig.SnareWireMix01);
  if AObj.Find('snare_damp') <> nil then ARig.SnareDamp01 := AObj.Get('snare_damp', ARig.SnareDamp01);
  if AObj.Find('snare_bleed') <> nil then ARig.SnareBleed01 := AObj.Get('snare_bleed', ARig.SnareBleed01);
  LS := Trim(AObj.Get('snare_stick', ''));
  if (LS <> '') and TryParseDrumBeater(LS, LB) then ARig.SnareStick := LB;
  if AObj.Find('hat_brightness') <> nil then ARig.HatBrightness01 := AObj.Get('hat_brightness', ARig.HatBrightness01);
  if AObj.Find('hat_wash') <> nil then ARig.HatWash01 := AObj.Get('hat_wash', ARig.HatWash01);
  if AObj.Find('hat_tightness') <> nil then ARig.HatTightness01 := AObj.Get('hat_tightness', ARig.HatTightness01);
  if AObj.Find('cymbal_size') <> nil then ARig.CymbalSize01 := AObj.Get('cymbal_size', ARig.CymbalSize01);
  if AObj.Find('overhead_mix') <> nil then ARig.OverheadMix01 := AObj.Get('overhead_mix', ARig.OverheadMix01);
  if AObj.Find('room_size') <> nil then ARig.RoomSize01 := AObj.Get('room_size', ARig.RoomSize01);
  if AObj.Find('bus_glue') <> nil then ARig.BusGlue01 := AObj.Get('bus_glue', ARig.BusGlue01);
  if AObj.Find('human_feel') <> nil then ARig.Performer.HumanFeel01 := AObj.Get('human_feel', ARig.Performer.HumanFeel01);
  SanitizePhysicalDrumRig(ARig);
end;

function ParseOpenMicPartJSON(const AObj: TJSONObject;
  const ADefaultRoleId: String): TOpenMicPartScore;
var
  LRole, LKitStr, LPreset: String;
  LKit: TPercussionCharacter;
  LData: TJSONData;
  LRigObj: TJSONObject;
  LArr: TJSONArray;
  LItem: TJSONObject;
  I, N: Integer;
  LPiece: TPercussionKind;
begin
  LRole := ADefaultRoleId;
  if (AObj <> nil) and (Trim(AObj.Get('role_id', '')) <> '') then
    LRole := AObj.Get('role_id', LRole);
  if (AObj <> nil) and (Trim(AObj.Get('role', '')) <> '') and (LRole = '') then
    LRole := AObj.Get('role', LRole);
  Result := DefaultOpenMicPartScore(LRole);
  if AObj = nil then Exit;

  if Trim(AObj.Get('instrument_id', '')) <> '' then
    Result.InstrumentId := LowerCase(Trim(AObj.Get('instrument_id', Result.InstrumentId)));
  LKitStr := Trim(AObj.Get('drum_kit', ''));
  if (LKitStr <> '') and TryParsePercussionCharacter(LKitStr, LKit) then
    Result.DrumKit := LKit;

  Result.UsePhysicalStrings := AObj.Get('physical_strings', True);
  Result.UsePhysicalDrums := AObj.Get('physical_drums', True);
  Result.ExternalWavPath := Trim(AObj.Get('external_wav_path', ''));
  Result.ExternalOffsetMs := ClampD(AObj.Get('external_offset_ms', 0.0), -60000.0, 60000.0);
  Result.GainDb := ClampD(AObj.Get('gain_db', Result.GainDb), -36.0, 12.0);
  Result.Pan := ClampD(AObj.Get('pan', Result.Pan), -1.0, 1.0);
  Result.LyricsText := AObj.Get('lyrics', '');
  Result.SummaryNote := Trim(AObj.Get('note', AObj.Get('summary_note', '')));

  { Tone Rig: accepts preset string OR full custom JSON object }
  LPreset := Trim(AObj.Get('tone_rig_preset', ''));
  LData := AObj.Find('tone_rig');
  if LData <> nil then
  begin
    if LData.JSONType = jtString then
      LPreset := Trim(LData.AsString)
    else if LData.JSONType = jtObject then
    begin
      LRigObj := TJSONObject(LData);
      if Trim(LRigObj.Get('preset_id', '')) <> '' then
        LPreset := Trim(LRigObj.Get('preset_id', ''));
      if (LPreset <> '') and TryFindAnyToneRigPreset(LPreset, Result.InstrumentId, Result.ToneRig) then
        Result.ToneRigPresetId := LPreset;
      ApplyToneRigJsonOverrides(Result.ToneRig, LRigObj);
      Result.HasCustomToneRig := True;
    end;
  end;
  if (LPreset <> '') and (not Result.HasCustomToneRig) then
  begin
    if TryFindAnyToneRigPreset(LPreset, Result.InstrumentId, Result.ToneRig) then
    begin
      Result.ToneRigPresetId := LPreset;
      Result.HasCustomToneRig := True;
    end;
  end;

  { Drum Rig: accepts preset string OR full custom JSON object }
  LPreset := Trim(AObj.Get('drum_rig_preset', ''));
  LData := AObj.Find('drum_rig');
  if LData <> nil then
  begin
    if LData.JSONType = jtString then
      LPreset := Trim(LData.AsString)
    else if LData.JSONType = jtObject then
    begin
      LRigObj := TJSONObject(LData);
      if Trim(LRigObj.Get('preset_id', '')) <> '' then
        LPreset := Trim(LRigObj.Get('preset_id', ''));
      if (LPreset <> '') and FindPhysicalDrumPreset(LPreset, Result.DrumRig) then
        Result.DrumRigPresetId := LPreset;
      ApplyDrumRigJsonOverrides(Result.DrumRig, LRigObj);
      Result.HasCustomDrumRig := True;
    end;
  end;
  if (LPreset <> '') and (not Result.HasCustomDrumRig) then
  begin
    if FindPhysicalDrumPreset(LPreset, Result.DrumRig) then
    begin
      Result.DrumRigPresetId := LPreset;
      Result.HasCustomDrumRig := True;
    end;
  end;

  { Vocal Post-Processing FX: accepts vocal_fx_preset string OR vocal_fx JSON object }
  LPreset := Trim(AObj.Get('vocal_fx_preset', ''));
  LData := AObj.Find('vocal_fx');
  if LData <> nil then
  begin
    if LData.JSONType = jtString then
      LPreset := Trim(LData.AsString)
    else if LData.JSONType = jtObject then
    begin
      LRigObj := TJSONObject(LData);
      if Trim(LRigObj.Get('preset_id', '')) <> '' then
        LPreset := Trim(LRigObj.Get('preset_id', ''));
      if (LPreset <> '') and TryFindOpenMicVocalFxPreset(LPreset, Result.VocalFx) then
        Result.VocalFxPresetId := LPreset;
      ApplyVocalFxJsonOverrides(Result.VocalFx, LRigObj);
      Result.HasVocalFx := Result.VocalFx.Enabled;
    end;
  end;
  if (LPreset <> '') and (not Result.HasVocalFx) then
  begin
    if TryFindOpenMicVocalFxPreset(LPreset, Result.VocalFx) then
    begin
      Result.VocalFxPresetId := LPreset;
      Result.HasVocalFx := Result.VocalFx.Enabled;
    end;
  end;

  { Pitched Note Events }
  LData := AObj.Find('notes');
  if (LData <> nil) and (LData.JSONType = jtArray) then
  begin
    LArr := TJSONArray(LData);
    N := Min(MaxOpenMicEventsPerPart, LArr.Count);
    SetLength(Result.Notes, N);
    for I := 0 to N - 1 do
    begin
      Result.Notes[I] := Default(TOpenMicNoteEvent);
      Result.Notes[I].Bar := 1;
      Result.Notes[I].DurationSteps := 2.0;
      Result.Notes[I].OnsetMs := -1.0;
      Result.Notes[I].DurationMs := 0.0;
      Result.Notes[I].MidiNote := 48;
      Result.Notes[I].Velocity := 96;
      Result.Notes[I].ChordGroup := -1;
      if LArr.Items[I].JSONType = jtObject then
      begin
        LItem := LArr.Objects[I];
        Result.Notes[I].Bar := ClampI(LItem.Get('bar', 1), 1, 512);
        Result.Notes[I].Step16 := ClampD(LItem.Get('step16', LItem.Get('step', 0.0)), 0.0, 64.0);
        Result.Notes[I].DurationSteps := ClampD(LItem.Get('duration_steps', LItem.Get('dur', 2.0)), 0.125, 128.0);
        if LItem.Find('onset_ms') <> nil then
          Result.Notes[I].OnsetMs := Max(0.0, LItem.Get('onset_ms', 0.0));
        if LItem.Find('duration_ms') <> nil then
          Result.Notes[I].DurationMs := Max(0.0, LItem.Get('duration_ms', 0.0));
        Result.Notes[I].MidiNote := ClampI(LItem.Get('midi', LItem.Get('pitch', 48)), 12, 108);
        Result.Notes[I].Velocity := ClampI(LItem.Get('vel', LItem.Get('velocity', 96)), 1, 127);
        Result.Notes[I].Staccato01 := ClampD(LItem.Get('staccato', 0.0), 0.0, 1.0);
        Result.Notes[I].Expressive01 := ClampD(LItem.Get('expressive', 0.0), 0.0, 1.0);
        Result.Notes[I].ChordGroup := LItem.Get('chord_group', -1);
        Result.Notes[I].StrumMs := ClampD(LItem.Get('strum_ms', 0.0), -80.0, 80.0);
        Result.Notes[I].InstrumentId := LowerCase(Trim(LItem.Get('instrument_id', '')));
        Result.Notes[I].Lyric := Trim(LItem.Get('lyric', ''));
      end;
    end;
  end;

  { Drum Hit Events }
  LData := AObj.Find('drum_hits');
  if (LData = nil) then LData := AObj.Find('hits');
  if (LData <> nil) and (LData.JSONType = jtArray) then
  begin
    LArr := TJSONArray(LData);
    N := Min(MaxOpenMicEventsPerPart, LArr.Count);
    SetLength(Result.DrumHits, N);
    for I := 0 to N - 1 do
    begin
      Result.DrumHits[I] := Default(TOpenMicDrumEvent);
      Result.DrumHits[I].Bar := 1;
      Result.DrumHits[I].OnsetMs := -1.0;
      Result.DrumHits[I].Piece := pkKick;
      Result.DrumHits[I].Velocity := 100;
      if LArr.Items[I].JSONType = jtObject then
      begin
        LItem := LArr.Objects[I];
        Result.DrumHits[I].Bar := ClampI(LItem.Get('bar', 1), 1, 512);
        Result.DrumHits[I].Step16 := ClampD(LItem.Get('step16', LItem.Get('step', 0.0)), 0.0, 64.0);
        if LItem.Find('onset_ms') <> nil then
          Result.DrumHits[I].OnsetMs := Max(0.0, LItem.Get('onset_ms', 0.0));
        if TryParseOpenMicDrumPiece(LItem.Get('piece', 'kick'), LPiece) then
          Result.DrumHits[I].Piece := LPiece;
        Result.DrumHits[I].Velocity := ClampI(LItem.Get('vel', LItem.Get('velocity', 100)), 1, 127);
        Result.DrumHits[I].IsFill := LItem.Get('is_fill', False);
        Result.DrumHits[I].IsPeak := LItem.Get('is_peak', False);
      end;
    end;
  end;
end;

function EncodeToneRigCompactJSON(const ARig: TRoleToneRig): TJSONObject;
begin
  Result := TJSONObject.Create;
  Result.Add('enabled', ARig.Enabled);
  Result.Add('preset_id', ARig.PresetId);
  Result.Add('drive_enabled', ARig.DriveEnabled);
  Result.Add('drive_amount', Round2(ARig.DriveAmount));
  Result.Add('fuzz_amount', Round2(ARig.FuzzAmount));
  Result.Add('drive_tone', Round2(ARig.DriveTone));
  Result.Add('tone_enabled', ARig.ToneEnabled);
  Result.Add('bass', Round2(ARig.Bass));
  Result.Add('mid', Round2(ARig.Mid));
  Result.Add('treble', Round2(ARig.Treble));
  Result.Add('presence', Round2(ARig.Presence));
  Result.Add('cabinet_index', ARig.CabinetIndex);
  Result.Add('pickup_index', ARig.PickupIndex);
  Result.Add('mod_enabled', ARig.ModEnabled);
  Result.Add('mod_kind', ToneModKindToKey(ARig.ModKind));
  Result.Add('mod_rate', Round2(ARig.ModRate));
  Result.Add('mod_depth', Round2(ARig.ModDepth));
  Result.Add('mod_mix', Round2(ARig.ModMix));
  Result.Add('delay_enabled', ARig.DelayEnabled);
  Result.Add('delay_time', Round2(ARig.DelayTime));
  Result.Add('delay_feedback', Round2(ARig.DelayFeedback));
  Result.Add('delay_mix', Round2(ARig.DelayMix));
  Result.Add('reverb_enabled', ARig.ReverbEnabled);
  Result.Add('reverb_decay', Round2(ARig.ReverbDecay));
  Result.Add('reverb_shimmer', Round2(ARig.ReverbShimmer));
  Result.Add('reverb_mix', Round2(ARig.ReverbMix));
  Result.Add('warmth_enabled', ARig.WarmthEnabled);
  Result.Add('comp_punch', Round2(ARig.CompPunch));
  Result.Add('tape_warmth', Round2(ARig.TapeWarmth));
  Result.Add('stereo_width', Round2(ARig.StereoWidth));
end;

function EncodeDrumRigCompactJSON(const ARig: TPhysicalDrumRig): TJSONObject;
begin
  Result := TJSONObject.Create;
  Result.Add('enabled', ARig.Enabled);
  Result.Add('preset_id', ARig.PresetId);
  Result.Add('kick_tune_semi', Round2(ARig.KickTuneSemi));
  Result.Add('kick_punch', Round2(ARig.KickPunch01));
  Result.Add('kick_damp', Round2(ARig.KickDamp01));
  Result.Add('kick_beater', DrumBeaterKey(ARig.KickBeater));
  Result.Add('snare_tune_semi', Round2(ARig.SnareTuneSemi));
  Result.Add('snare_wire_tension', Round2(ARig.SnareWireTension01));
  Result.Add('snare_wire_mix', Round2(ARig.SnareWireMix01));
  Result.Add('snare_damp', Round2(ARig.SnareDamp01));
  Result.Add('snare_bleed', Round2(ARig.SnareBleed01));
  Result.Add('snare_stick', DrumBeaterKey(ARig.SnareStick));
  Result.Add('hat_brightness', Round2(ARig.HatBrightness01));
  Result.Add('hat_wash', Round2(ARig.HatWash01));
  Result.Add('hat_tightness', Round2(ARig.HatTightness01));
  Result.Add('cymbal_size', Round2(ARig.CymbalSize01));
  Result.Add('overhead_mix', Round2(ARig.OverheadMix01));
  Result.Add('room_size', Round2(ARig.RoomSize01));
  Result.Add('bus_glue', Round2(ARig.BusGlue01));
  Result.Add('human_feel', Round2(ARig.Performer.HumanFeel01));
end;

function EncodeOpenMicPartJSON(const APart: TOpenMicPartScore): TJSONObject;
var
  LNotes, LHits: TJSONArray;
  LObj: TJSONObject;
  I: Integer;
begin
  Result := TJSONObject.Create;
  Result.Add('format', OpenMicPartScoreFormat);
  Result.Add('role_id', APart.RoleId);
  Result.Add('instrument_id', APart.InstrumentId);
  Result.Add('drum_kit', PercussionCharacterKey(APart.DrumKit));
  Result.Add('physical_strings', APart.UsePhysicalStrings);
  Result.Add('physical_drums', APart.UsePhysicalDrums);
  Result.Add('tone_rig_preset', APart.ToneRigPresetId);
  if APart.HasCustomToneRig then
    Result.Add('tone_rig', EncodeToneRigCompactJSON(APart.ToneRig));
  Result.Add('drum_rig_preset', APart.DrumRigPresetId);
  if APart.HasCustomDrumRig then
    Result.Add('drum_rig', EncodeDrumRigCompactJSON(APart.DrumRig));
  Result.Add('vocal_fx_preset', APart.VocalFxPresetId);
  if APart.HasVocalFx then
    Result.Add('vocal_fx', EncodeOpenMicVocalFxJSON(APart.VocalFx));
  if APart.ExternalWavPath <> '' then
  begin
    Result.Add('external_wav_path', APart.ExternalWavPath);
    Result.Add('external_offset_ms', Round2(APart.ExternalOffsetMs));
  end;
  Result.Add('gain_db', Round2(APart.GainDb));
  Result.Add('pan', Round2(APart.Pan));
  if APart.LyricsText <> '' then
    Result.Add('lyrics', APart.LyricsText);
  if APart.SummaryNote <> '' then
    Result.Add('note', APart.SummaryNote);

  LNotes := TJSONArray.Create;
  for I := 0 to High(APart.Notes) do
  begin
    LObj := TJSONObject.Create;
    LObj.Add('bar', APart.Notes[I].Bar);
    LObj.Add('step16', Round2(APart.Notes[I].Step16));
    LObj.Add('duration_steps', Round2(APart.Notes[I].DurationSteps));
    if APart.Notes[I].OnsetMs >= 0.0 then
      LObj.Add('onset_ms', Round2(APart.Notes[I].OnsetMs));
    if APart.Notes[I].DurationMs > 0.0 then
      LObj.Add('duration_ms', Round2(APart.Notes[I].DurationMs));
    LObj.Add('midi', APart.Notes[I].MidiNote);
    LObj.Add('vel', APart.Notes[I].Velocity);
    if APart.Notes[I].Staccato01 > 0.001 then
      LObj.Add('staccato', Round2(APart.Notes[I].Staccato01));
    if APart.Notes[I].Expressive01 > 0.001 then
      LObj.Add('expressive', Round2(APart.Notes[I].Expressive01));
    if APart.Notes[I].ChordGroup >= 0 then
      LObj.Add('chord_group', APart.Notes[I].ChordGroup);
    if Abs(APart.Notes[I].StrumMs) > 0.01 then
      LObj.Add('strum_ms', Round2(APart.Notes[I].StrumMs));
    if APart.Notes[I].InstrumentId <> '' then
      LObj.Add('instrument_id', APart.Notes[I].InstrumentId);
    if APart.Notes[I].Lyric <> '' then
      LObj.Add('lyric', APart.Notes[I].Lyric);
    LNotes.Add(LObj);
  end;
  Result.Add('notes', LNotes);

  LHits := TJSONArray.Create;
  for I := 0 to High(APart.DrumHits) do
  begin
    LObj := TJSONObject.Create;
    LObj.Add('bar', APart.DrumHits[I].Bar);
    LObj.Add('step16', Round2(APart.DrumHits[I].Step16));
    if APart.DrumHits[I].OnsetMs >= 0.0 then
      LObj.Add('onset_ms', Round2(APart.DrumHits[I].OnsetMs));
    LObj.Add('piece', OpenMicDrumPieceKey(APart.DrumHits[I].Piece));
    LObj.Add('vel', APart.DrumHits[I].Velocity);
    if APart.DrumHits[I].IsFill then LObj.Add('is_fill', True);
    if APart.DrumHits[I].IsPeak then LObj.Add('is_peak', True);
    LHits.Add(LObj);
  end;
  Result.Add('drum_hits', LHits);
end;

function BuildOpenMicVocalEvents(const APart: TOpenMicPartScore;
  const ATimebase: TOpenMicTimebase): TVocalScoreEvents;
var
  I, LRate: Integer;
  LStartFrame, LEndFrame, LDurFrames: Int64;
  LBarBpm, LStepSec: Double;
begin
  Result := nil;
  if Length(APart.Notes) = 0 then Exit;
  LRate := Max(8000, ATimebase.SampleRate);
  SetLength(Result, Length(APart.Notes));
  for I := 0 to High(APart.Notes) do
  begin
    if APart.Notes[I].OnsetMs >= 0.0 then
      LStartFrame := Round((APart.Notes[I].OnsetMs / 1000.0) * LRate)
    else
      LStartFrame := OpenMicBarStepToFrame(ATimebase, APart.Notes[I].Bar, APart.Notes[I].Step16);
    if APart.Notes[I].DurationMs > 0.0 then
      LDurFrames := Max(Int64(Round(LRate * 0.04)), Round((APart.Notes[I].DurationMs / 1000.0) * LRate))
    else
    begin
      LBarBpm := OpenMicTempoAtBar(ATimebase, APart.Notes[I].Bar);
      LStepSec := (60.0 / LBarBpm) * 0.25;
      LDurFrames := Max(Int64(Round(LRate * 0.04)),
        Round(APart.Notes[I].DurationSteps * LStepSec * LRate));
    end;
    LEndFrame := LStartFrame + LDurFrames;
    Result[I] := Default(TVocalScoreEvent);
    Result[I].StartFrame := LStartFrame;
    Result[I].DurationFrames := Max(1, LEndFrame - LStartFrame);
    Result[I].MidiPitch := ClampI(APart.Notes[I].MidiNote, 36, 96);
    Result[I].Velocity := ClampI(APart.Notes[I].Velocity, 16, 127);
    Result[I].PhraseId := Max(0, (APart.Notes[I].Bar - 1) div 4);
    Result[I].BarIndex := Max(0, APart.Notes[I].Bar - 1);
    Result[I].BeatInBar := APart.Notes[I].Step16 * 0.25;
    if APart.Notes[I].Velocity >= 104 then Result[I].Stress := 2
    else if APart.Notes[I].Velocity >= 78 then Result[I].Stress := 1
    else Result[I].Stress := 0;
    Result[I].SectionRole := 'verse';
    Result[I].IsLegato := APart.Notes[I].Staccato01 < 0.25;
    Result[I].IsBend := APart.Notes[I].Expressive01 >= 0.60;
  end;
end;

function FindAnyCatalogRecipe(const AId: String; out ARecipe: TInstrumentRecipe): Boolean;
var
  LCatalog: TInstrumentRecipes;
  LTarget: String;
  I: Integer;
begin
  Result := False;
  LTarget := LowerCase(Trim(AId));
  LCatalog := BuiltInInstrumentRecipes;
  for I := 0 to High(LCatalog) do
    if LowerCase(LCatalog[I].Id) = LTarget then
    begin
      ARecipe := LCatalog[I];
      Exit(True);
    end;
  if Length(LCatalog) > 0 then
  begin
    ARecipe := LCatalog[0];
    Result := True;
  end;
end;

procedure ComputeStemStatsAndGainPan(var ASamples: TPhysFloatSamples;
  const AFrameCount: Int64; const AGainDb, APan: Double;
  out APeakDbFs, ARmsDbFs: Double);
var
  I: Int64;
  LGain, LPan01, LGainL, LGainR, LValL, LValR, LPeak, LSumSq: Double;
begin
  APeakDbFs := -120.0;
  ARmsDbFs := -120.0;
  if (AFrameCount <= 0) or (Length(ASamples) < SizeInt(AFrameCount) * 2) then Exit;
  LGain := Power(10.0, ClampD(AGainDb, -36.0, 12.0) / 20.0);
  LPan01 := (ClampD(APan, -1.0, 1.0) + 1.0) * 0.5;
  LGainL := LGain * Cos(LPan01 * Pi * 0.5) * 1.41421356;
  LGainR := LGain * Sin(LPan01 * Pi * 0.5) * 1.41421356;
  LPeak := 0.0;
  LSumSq := 0.0;
  for I := 0 to AFrameCount - 1 do
  begin
    LValL := SoftLimit(Double(ASamples[SizeInt(I) * 2]) * LGainL);
    LValR := SoftLimit(Double(ASamples[SizeInt(I) * 2 + 1]) * LGainR);
    ASamples[SizeInt(I) * 2] := Single(LValL);
    ASamples[SizeInt(I) * 2 + 1] := Single(LValR);
    if Abs(LValL) > LPeak then LPeak := Abs(LValL);
    if Abs(LValR) > LPeak then LPeak := Abs(LValR);
    LSumSq := LSumSq + 0.5 * (LValL * LValL + LValR * LValR);
  end;
  APeakDbFs := Round2(LinToDbFs(LPeak));
  ARmsDbFs := Round2(LinToDbFs(Sqrt(LSumSq / Max(1, AFrameCount))));
end;

procedure RenderOpenMicExternalWav(const APart: TOpenMicPartScore;
  const ATimebase: TOpenMicTimebase; const ATotalFrames: Int64;
  out AResult: TOpenMicStemRenderResult);
var
  LFs: TFileStream;
  LReader: TWaveFrameReader;
  LRawClip, LResamp: TAudioClip;
  LRate, LOffsetFrames, I, LSrcIdx: Integer;
begin
  LRate := Max(8000, ATimebase.SampleRate);
  SetLength(AResult.Samples, SizeInt(ATotalFrames) * 2);
  LFs := TFileStream.Create(APart.ExternalWavPath, fmOpenRead or fmShareDenyWrite);
  LReader := nil;
  LRawClip := nil;
  LResamp := nil;
  try
    LReader := TWaveFrameReader.Create(LFs);
    LRawClip := LReader.ReadClip(0, Integer(Min(LReader.FrameCount, Int64(High(Integer) div 4))));
    if LRawClip.SampleRate <> LRate then
      LResamp := ResampleClip(LRawClip, LRate)
    else
      LResamp := TAudioClip.Create(LRawClip.SampleRate, LRawClip.Channels, LRawClip.CopySamples);
    LOffsetFrames := Round((APart.ExternalOffsetMs / 1000.0) * LRate);
    for I := 0 to Integer(ATotalFrames) - 1 do
    begin
      LSrcIdx := I - LOffsetFrames;
      if (LSrcIdx >= 0) and (LSrcIdx < LResamp.FrameCount) then
      begin
        AResult.Samples[SizeInt(I) * 2] := LResamp.SampleAt(LSrcIdx, 0);
        if LResamp.Channels >= 2 then
          AResult.Samples[SizeInt(I) * 2 + 1] := LResamp.SampleAt(LSrcIdx, 1)
        else
          AResult.Samples[SizeInt(I) * 2 + 1] := LResamp.SampleAt(LSrcIdx, 0);
      end;
    end;
    AResult.Active := True;
    AResult.EventCount := 1;
    if APart.HasVocalFx and APart.VocalFx.Enabled then
    begin
      ApplyOpenMicVocalFxStereo(AResult.Samples, ATotalFrames, LRate, ATimebase.TempoBpm, APart.VocalFx);
      AResult.EngineUsed := 'external_wav+vocal_fx:' + APart.VocalFx.PresetId;
    end
    else
      AResult.EngineUsed := 'external_wav';
    ComputeStemStatsAndGainPan(AResult.Samples, ATotalFrames, APart.GainDb, APart.Pan,
      AResult.PeakDbFs, AResult.RmsDbFs);
    if APart.HasVocalFx and APart.VocalFx.Enabled then
      AResult.Summary := Format('External WAV stem (%s + Vocal FX "%s", %.1f dBFS peak)',
        [ExtractFileName(APart.ExternalWavPath), APart.VocalFx.PresetId, AResult.PeakDbFs])
    else
      AResult.Summary := Format('External WAV stem (%s, %.1f dBFS peak)',
        [ExtractFileName(APart.ExternalWavPath), AResult.PeakDbFs]);
  finally
    LResamp.Free;
    LRawClip.Free;
    LReader.Free;
    LFs.Free;
  end;
end;

procedure RenderOpenMicPartStereo(const APart: TOpenMicPartScore;
  const ATimebase: TOpenMicTimebase; const AQuality: TPhysicalQualityTier;
  const AAcoustic: TAcousticProfile; const ASeed: Cardinal;
  out AResult: TOpenMicStemRenderResult;
  const ACheck: TPhysicalRenderCheck);
var
  LRate, I, J, K, LCopyFrames: Integer;
  LTotalFrames, LStartFrame, LEndFrame, LDurFrames: Int64;
  LBarBpm, LStepSec: Double;
  LPhysKind: TPhysicalInstrumentKind;
  LLedger: TPhysicalRoleLedger;
  LNoteReq: TMusicalNoteRequest;
  LPhysRes: TPhysicalRoleRenderResult;
  LDrumLedger: TPhysicalDrumLedger;
  LDrumHit: TPhysicalDrumHitInput;
  LDrumRes: TPhysicalDrumRenderResult;
  LRecipe: TInstrumentRecipe;
  LComp: TRecipeInstrument;
  LAllTones, LNoteTones: TFrameTones;
  LClip: TAudioClip;
  LInstId: String;
  LF: Int64;
  S: Integer;
begin
  AResult := Default(TOpenMicStemRenderResult);
  LRate := Max(8000, ATimebase.SampleRate);
  LTotalFrames := OpenMicTimebaseTotalFrames(ATimebase);
  AResult.SampleRate := LRate;
  AResult.FrameCount := LTotalFrames;

  { Path 1: External WAV stem (e.g. OpenUtau/DiffSinger vocal stem!) }
  if (APart.ExternalWavPath <> '') and FileExists(APart.ExternalWavPath) then
  begin
    RenderOpenMicExternalWav(APart, ATimebase, LTotalFrames, AResult);
    Exit;
  end;

  { Path 2: Physical Percussion Engine (Kick + Snare + Hat/Cymbals/Aux) }
  if (NormalizeOpenMicRoleId(APart.RoleId) = 'drums') or (Length(APart.DrumHits) > 0) then
  begin
    if Length(APart.DrumHits) = 0 then
    begin
      SetLength(AResult.Samples, SizeInt(LTotalFrames) * 2);
      AResult.EngineUsed := 'silent';
      AResult.Summary := 'No drum hits submitted';
      Exit;
    end;
    InitPhysicalDrumLedger(LDrumLedger, APart.DrumKit);
    if APart.HasCustomDrumRig then
    begin
      LDrumLedger.HasCustomRig := True;
      LDrumLedger.Rig := APart.DrumRig;
      LDrumLedger.Rig.Enabled := True;
    end;
    for I := 0 to High(APart.DrumHits) do
    begin
      if APart.DrumHits[I].OnsetMs >= 0.0 then
        LStartFrame := Round((APart.DrumHits[I].OnsetMs / 1000.0) * LRate)
      else
        LStartFrame := OpenMicBarStepToFrame(ATimebase, APart.DrumHits[I].Bar, APart.DrumHits[I].Step16);
      if (LStartFrame < 0) or (LStartFrame >= LTotalFrames) then Continue;
      LDrumHit := Default(TPhysicalDrumHitInput);
      LDrumHit.Frame := LStartFrame;
      LDrumHit.Piece := APart.DrumHits[I].Piece;
      LDrumHit.Velocity := ClampI(APart.DrumHits[I].Velocity, 1, 127);
      LDrumHit.Kit := APart.DrumKit;
      LDrumHit.BarIndex := Max(0, APart.DrumHits[I].Bar - 1);
      LDrumHit.StepInBar := ClampI(Round(APart.DrumHits[I].Step16), 0, 15);
      LDrumHit.IsFillBar := APart.DrumHits[I].IsFill;
      LDrumHit.IsPeakBar := APart.DrumHits[I].IsPeak;
      LDrumHit.Seed := ASeed xor Cardinal((I + 1) * 2654435761);
      AppendPhysicalDrumHit(LDrumLedger, LDrumHit);
    end;
    RenderPhysicalDrumStems(LDrumLedger, LRate, LTotalFrames, AQuality, AAcoustic,
      ASeed, LDrumRes, ACheck);
    SetLength(AResult.Samples, SizeInt(LTotalFrames) * 2);
    for S := 0 to 2 do
    begin
      SetLength(AResult.DrumSubStems[S], SizeInt(LTotalFrames) * 2);
      if Length(LDrumRes.Stems[S]) >= SizeInt(LTotalFrames) * 2 then
      begin
        for LF := 0 to LTotalFrames - 1 do
        begin
          AResult.DrumSubStems[S][SizeInt(LF) * 2] := LDrumRes.Stems[S][SizeInt(LF) * 2];
          AResult.DrumSubStems[S][SizeInt(LF) * 2 + 1] := LDrumRes.Stems[S][SizeInt(LF) * 2 + 1];
          AResult.Samples[SizeInt(LF) * 2] := AResult.Samples[SizeInt(LF) * 2] + LDrumRes.Stems[S][SizeInt(LF) * 2];
          AResult.Samples[SizeInt(LF) * 2 + 1] := AResult.Samples[SizeInt(LF) * 2 + 1] + LDrumRes.Stems[S][SizeInt(LF) * 2 + 1];
        end;
      end;
    end;
    AResult.HasDrumSubStems := True;
    AResult.Active := LDrumRes.Active;
    AResult.EventCount := LDrumLedger.Count;
    AResult.EngineUsed := 'physical_drums:' + LDrumRes.EngineMode;
    ComputeStemStatsAndGainPan(AResult.Samples, LTotalFrames, APart.GainDb, APart.Pan,
      AResult.PeakDbFs, AResult.RmsDbFs);
    AResult.Summary := Format('Physical Drums (%s, %d hits, %.1f dBFS peak)',
      [PercussionCharacterKey(APart.DrumKit), LDrumLedger.Count, AResult.PeakDbFs]);
    Exit;
  end;

  if Length(APart.Notes) = 0 then
  begin
    SetLength(AResult.Samples, SizeInt(LTotalFrames) * 2);
    AResult.EngineUsed := 'silent';
    AResult.Summary := 'No notes submitted';
    Exit;
  end;

  LInstId := LowerCase(Trim(APart.InstrumentId));
  if LInstId = '' then LInstId := DefaultInstrumentForRole(APart.RoleId);

  { Path 3: Physical String & Acoustic Resonator Engine (48/96/192 kHz + WDF Tube Amp/Cab) }
  if APart.UsePhysicalStrings and TryMapRecipeIdToPhysicalKind(LInstId, LPhysKind) then
  begin
    LLedger := Default(TPhysicalRoleLedger);
    LLedger.RoleIndex := OpenMicRoleToPhysicalIndex(APart.RoleId);
    LLedger.DefaultInstrumentId := LInstId;
    if APart.HasCustomToneRig then
      LLedger.ToneRig := APart.ToneRig
    else
      LLedger.ToneRig := DefaultRoleToneRig;

    for I := 0 to High(APart.Notes) do
    begin
      if APart.Notes[I].OnsetMs >= 0.0 then
        LStartFrame := Round((APart.Notes[I].OnsetMs / 1000.0) * LRate)
      else
        LStartFrame := OpenMicBarStepToFrame(ATimebase, APart.Notes[I].Bar, APart.Notes[I].Step16);
      if (LStartFrame < 0) or (LStartFrame >= LTotalFrames) then Continue;
      if APart.Notes[I].DurationMs > 0.0 then
        LDurFrames := Max(Int64(Round(LRate * 0.03)), Round((APart.Notes[I].DurationMs / 1000.0) * LRate))
      else
      begin
        LBarBpm := OpenMicTempoAtBar(ATimebase, APart.Notes[I].Bar);
        LStepSec := (60.0 / LBarBpm) * 0.25;
        LDurFrames := Max(Int64(Round(LRate * 0.03)),
          Round(APart.Notes[I].DurationSteps * LStepSec * LRate));
      end;
      LEndFrame := Min(LTotalFrames, LStartFrame + LDurFrames);
      LNoteReq := Default(TMusicalNoteRequest);
      LNoteReq.StartFrame := LStartFrame;
      LNoteReq.EndFrame := LEndFrame;
      LNoteReq.MidiNote := ClampI(APart.Notes[I].MidiNote, 12, 108);
      LNoteReq.Velocity01 := ClampD(APart.Notes[I].Velocity / 127.0, 0.08, 1.0);
      LNoteReq.Staccato01 := ClampD(APart.Notes[I].Staccato01, 0.0, 1.0);
      LNoteReq.Expressive01 := ClampD(APart.Notes[I].Expressive01, 0.0, 1.0);
      LNoteReq.ChordGroupId := APart.Notes[I].ChordGroup;
      LNoteReq.StrumStepFrames := Round((APart.Notes[I].StrumMs / 1000.0) * LRate);
      if APart.Notes[I].InstrumentId <> '' then
        AppendPhysicalLedgerNote(LLedger, LNoteReq, APart.Notes[I].InstrumentId)
      else
        AppendPhysicalLedgerNote(LLedger, LNoteReq, LInstId);
    end;

    RenderPhysicalRoleStem(LLedger, LRate, LTotalFrames, AQuality, AAcoustic,
      ATimebase.TonicPitchClass, ASeed, LPhysRes, ACheck);
    AResult.Samples := LPhysRes.Samples;
    if Length(AResult.Samples) < SizeInt(LTotalFrames) * 2 then
      SetLength(AResult.Samples, SizeInt(LTotalFrames) * 2);
    AResult.Active := LPhysRes.Active;
    AResult.EventCount := LLedger.Count;
    AResult.EngineUsed := 'physical_strings:' + PhysicalQualityTierKey(AQuality);
    ComputeStemStatsAndGainPan(AResult.Samples, LTotalFrames, APart.GainDb, APart.Pan,
      AResult.PeakDbFs, AResult.RmsDbFs);
    AResult.Summary := Format('Physical %s (%s, %d notes, %.1f dBFS peak)',
      [LInstId, PhysicalQualityTierKey(AQuality), LLedger.Count, AResult.PeakDbFs]);
    Exit;
  end;

  { Path 4: Universal Built-In / World / Synth / Vocal-Guide Catalog Recipe + Pedalboard }
  SetLength(AResult.Samples, SizeInt(LTotalFrames) * 2);
  if not FindAnyCatalogRecipe(LInstId, LRecipe) then
  begin
    AResult.EngineUsed := 'silent';
    AResult.Summary := 'Instrument recipe not found: ' + LInstId;
    Exit;
  end;
  LComp := TRecipeInstrument.Create(LRecipe, LRate);
  LClip := nil;
  try
    LAllTones := nil;
    for I := 0 to High(APart.Notes) do
    begin
      if APart.Notes[I].OnsetMs >= 0.0 then
        LStartFrame := Round((APart.Notes[I].OnsetMs / 1000.0) * LRate)
      else
        LStartFrame := OpenMicBarStepToFrame(ATimebase, APart.Notes[I].Bar, APart.Notes[I].Step16);
      if (LStartFrame < 0) or (LStartFrame >= LTotalFrames) then Continue;
      if APart.Notes[I].DurationMs > 0.0 then
        LDurFrames := Max(Int64(Round(LRate * 0.03)), Round((APart.Notes[I].DurationMs / 1000.0) * LRate))
      else
      begin
        LBarBpm := OpenMicTempoAtBar(ATimebase, APart.Notes[I].Bar);
        LStepSec := (60.0 / LBarBpm) * 0.25;
        LDurFrames := Max(Int64(Round(LRate * 0.03)),
          Round(APart.Notes[I].DurationSteps * LStepSec * LRate));
      end;
      if APart.Notes[I].Staccato01 > 0.3 then
        LDurFrames := Max(Int64(Round(LRate * 0.03)), Round(LDurFrames * (1.0 - 0.55 * APart.Notes[I].Staccato01)));
      LNoteTones := LComp.Instrument.PlanNote(
        ClampI(APart.Notes[I].MidiNote, 12, 108),
        ClampI(APart.Notes[I].Velocity, 1, 127),
        LRate, LStartFrame, Min(LDurFrames, LTotalFrames - LStartFrame),
        ASeed xor Cardinal((I + 1) * 2654435761));
      if Length(LNoteTones) > 0 then
      begin
        K := Length(LAllTones);
        SetLength(LAllTones, K + Length(LNoteTones));
        for J := 0 to High(LNoteTones) do
          LAllTones[K + J] := LNoteTones[J];
      end;
    end;
    if Length(LAllTones) > 0 then
    begin
      LClip := RenderFrameTones(LAllTones, LRate, LTotalFrames);
      LCopyFrames := Min(Integer(LTotalFrames), LClip.FrameCount);
      for I := 0 to LCopyFrames - 1 do
      begin
        AResult.Samples[SizeInt(I) * 2] := LClip.SampleAt(I, 0);
        if LClip.Channels >= 2 then
          AResult.Samples[SizeInt(I) * 2 + 1] := LClip.SampleAt(I, 1)
        else
          AResult.Samples[SizeInt(I) * 2 + 1] := LClip.SampleAt(I, 0);
      end;
      if APart.HasCustomToneRig and IsRoleToneRigActive(APart.ToneRig) then
        ApplyToneRigPostChainToStereoSamples(AResult.Samples, Integer(LTotalFrames),
          LRate, APart.ToneRig, False);
      if APart.HasVocalFx and APart.VocalFx.Enabled then
        ApplyOpenMicVocalFxStereo(AResult.Samples, LTotalFrames, LRate, ATimebase.TempoBpm, APart.VocalFx);
      AResult.Active := True;
    end;
    AResult.EventCount := Length(APart.Notes);
    if NormalizeOpenMicRoleId(APart.RoleId) = 'vocal' then
      AResult.EngineUsed := 'vocal_guide:' + LRecipe.Id
    else
      AResult.EngineUsed := 'recipe_synth:' + LRecipe.Id;
    ComputeStemStatsAndGainPan(AResult.Samples, LTotalFrames, APart.GainDb, APart.Pan,
      AResult.PeakDbFs, AResult.RmsDbFs);
    AResult.Summary := Format('Synth/Catalog %s (%d notes, %.1f dBFS peak)',
      [LRecipe.Id, Length(APart.Notes), AResult.PeakDbFs]);
  finally
    LClip.Free;
    LComp.Free;
  end;
end;

function AuditOpenMicCrossPartScores(const AParts: TOpenMicPartScores;
  const ATimebase: TOpenMicTimebase): TOpenMicCrossPartAudit;
type
  TGridNoteRec = record
    RoleId: String;
    Midi: Integer;
  end;
var
  LBars, LStepsPerBar, LTotalSteps, P, I, J, S, B, LDurSteps, LMinVel, LMaxVel: Integer;
  LSlotNotes: array of array of TGridNoteRec;
  LBarActive: array of Boolean;
  LBassStepOnset: array of Boolean;
  LKickTotal, LKickLocked, LActiveBars, LIdx, LDiff, LPcDiff, LClashCap: Integer;
  LStepIdx, LVocLocked, LVocExCap: Integer;
  LStepSec, LBestGrid, LGridErrSteps, LGridErrMs, LVocErrSum: Double;

  function NearestCleanStep16(const AStep: Double): Double;
  var
    LN16, LNTrip, D16, DTrip: Double;
  begin
    { Clean 16th-note grid (0, 1, 2, ..., 15) OR clean 8th-note triplet grid (k * 4/3) }
    LN16 := Round(AStep);
    LNTrip := Round(AStep * 0.75) * (4.0 / 3.0);
    D16 := Abs(AStep - LN16);
    DTrip := Abs(AStep - LNTrip);
    if (DTrip + 0.05) < D16 then Result := LNTrip
    else Result := LN16;
  end;

  procedure AddFlag(const AFlag: String);
  var
    K: Integer;
  begin
    for K := 0 to High(Result.Flags) do
      if Result.Flags[K] = AFlag then Exit;
    SetLength(Result.Flags, Length(Result.Flags) + 1);
    Result.Flags[High(Result.Flags)] := AFlag;
  end;

  procedure AddClash(const ABar, AStep: Integer; const ARoleA, ARoleB: String;
    const AMidiA, AMidiB, AInterval: Integer; const ASeverity: String);
  begin
    Inc(Result.HarmonicClashCount);
    if Length(Result.Clashes) >= 32 then Exit;
    LClashCap := Length(Result.Clashes);
    SetLength(Result.Clashes, LClashCap + 1);
    Result.Clashes[LClashCap].Bar := ABar;
    Result.Clashes[LClashCap].Step16 := AStep;
    Result.Clashes[LClashCap].RoleA := ARoleA;
    Result.Clashes[LClashCap].RoleB := ARoleB;
    Result.Clashes[LClashCap].MidiA := AMidiA;
    Result.Clashes[LClashCap].MidiB := AMidiB;
    Result.Clashes[LClashCap].IntervalSemi := AInterval;
    Result.Clashes[LClashCap].Severity := ASeverity;
  end;

begin
  Result := Default(TOpenMicCrossPartAudit);
  LBars := ClampI(ATimebase.TotalBars, 1, 512);
  LStepsPerBar := ClampI(ATimebase.BeatsPerBar, 1, 12) * 4;
  LTotalSteps := LBars * LStepsPerBar;
  Result.TotalBars := LBars;
  SetLength(LSlotNotes, LTotalSteps);
  SetLength(LBarActive, LBars);
  SetLength(LBassStepOnset, LTotalSteps);
  LMinVel := 127;
  LMaxVel := 0;
  LKickTotal := 0;
  LKickLocked := 0;
  LVocLocked := 0;
  LVocErrSum := 0.0;

  for P := 0 to High(AParts) do
  begin
    if (Length(AParts[P].Notes) > 0) or (Length(AParts[P].DrumHits) > 0) or
       (AParts[P].ExternalWavPath <> '') then
      Inc(Result.ActiveRoles);
    Inc(Result.TotalNoteEvents, Length(AParts[P].Notes));
    Inc(Result.TotalDrumEvents, Length(AParts[P].DrumHits));

    for I := 0 to High(AParts[P].Notes) do
    begin
      if AParts[P].Notes[I].Velocity < LMinVel then LMinVel := AParts[P].Notes[I].Velocity;
      if AParts[P].Notes[I].Velocity > LMaxVel then LMaxVel := AParts[P].Notes[I].Velocity;
      B := ClampI(AParts[P].Notes[I].Bar - 1, 0, LBars - 1);
      LBarActive[B] := True;
      if NormalizeOpenMicRoleId(AParts[P].RoleId) = 'vocal' then
      begin
        Inc(Result.VocalNoteCount);
        LStepSec := (60.0 / OpenMicTempoAtBar(ATimebase, AParts[P].Notes[I].Bar)) * 0.25;
        LBestGrid := NearestCleanStep16(AParts[P].Notes[I].Step16);
        LGridErrSteps := Abs(AParts[P].Notes[I].Step16 - LBestGrid);
        LGridErrMs := LGridErrSteps * LStepSec * 1000.0;
        LVocErrSum := LVocErrSum + LGridErrMs;
        if LGridErrMs > Result.VocalMaxGridErrorMs then Result.VocalMaxGridErrorMs := LGridErrMs;
        if LGridErrMs <= 25.0 then
          Inc(LVocLocked)
        else
        begin
          Inc(Result.VocalOffGridCount);
          if Length(Result.VocalOffGridExamples) < 8 then
          begin
            LVocExCap := Length(Result.VocalOffGridExamples);
            SetLength(Result.VocalOffGridExamples, LVocExCap + 1);
            Result.VocalOffGridExamples[LVocExCap].Bar := AParts[P].Notes[I].Bar;
            Result.VocalOffGridExamples[LVocExCap].Step16 := Round2(AParts[P].Notes[I].Step16);
            Result.VocalOffGridExamples[LVocExCap].NearestStep16 := Round2(LBestGrid);
            Result.VocalOffGridExamples[LVocExCap].ErrorMs := Round2(LGridErrMs);
            Result.VocalOffGridExamples[LVocExCap].Lyric := AParts[P].Notes[I].Lyric;
          end;
        end;
      end;
      LStepIdx := B * LStepsPerBar + ClampI(Round(AParts[P].Notes[I].Step16), 0, LStepsPerBar - 1);
      if (LStepIdx >= 0) and (LStepIdx < LTotalSteps) then
      begin
        if NormalizeOpenMicRoleId(AParts[P].RoleId) = 'bass' then
          LBassStepOnset[LStepIdx] := True;
        LDurSteps := ClampI(Round(Max(1.0, AParts[P].Notes[I].DurationSteps)), 1, 16);
        for S := LStepIdx to Min(LTotalSteps - 1, LStepIdx + LDurSteps - 1) do
        begin
          LIdx := Length(LSlotNotes[S]);
          if LIdx < 16 then
          begin
            SetLength(LSlotNotes[S], LIdx + 1);
            LSlotNotes[S][LIdx].RoleId := NormalizeOpenMicRoleId(AParts[P].RoleId);
            LSlotNotes[S][LIdx].Midi := AParts[P].Notes[I].MidiNote;
          end;
        end;
      end;
    end;

    for I := 0 to High(AParts[P].DrumHits) do
    begin
      B := ClampI(AParts[P].DrumHits[I].Bar - 1, 0, LBars - 1);
      LBarActive[B] := True;
    end;
  end;

  { Measure Bass<->Kick rhythmic pocket lock (+-1 16th tolerance) }
  for P := 0 to High(AParts) do
    for I := 0 to High(AParts[P].DrumHits) do
      if AParts[P].DrumHits[I].Piece = pkKick then
      begin
        Inc(LKickTotal);
        B := ClampI(AParts[P].DrumHits[I].Bar - 1, 0, LBars - 1);
        LStepIdx := B * LStepsPerBar + ClampI(Round(AParts[P].DrumHits[I].Step16), 0, LStepsPerBar - 1);
        if ((LStepIdx >= 0) and (LStepIdx < LTotalSteps) and LBassStepOnset[LStepIdx]) or
           ((LStepIdx > 0) and LBassStepOnset[LStepIdx - 1]) or
           ((LStepIdx + 1 < LTotalSteps) and LBassStepOnset[LStepIdx + 1]) then
          Inc(LKickLocked);
      end;
  if LKickTotal > 0 then
    Result.BassKickLockPct := Round2(100.0 * LKickLocked / LKickTotal)
  else
    Result.BassKickLockPct := 0.0;

  { Detect inter-role minor-2nd clashes (semitone/major-7th rub across distinct roles) }
  for S := 0 to LTotalSteps - 1 do
  begin
    if Length(LSlotNotes[S]) < 2 then Continue;
    for I := 0 to High(LSlotNotes[S]) - 1 do
      for J := I + 1 to High(LSlotNotes[S]) do
      begin
        if LSlotNotes[S][I].RoleId = LSlotNotes[S][J].RoleId then Continue;
        LDiff := Abs(LSlotNotes[S][I].Midi - LSlotNotes[S][J].Midi);
        LPcDiff := LDiff mod 12;
        if (LPcDiff = 1) or (LPcDiff = 11) then
        begin
          if LDiff <= 13 then
            AddClash((S div LStepsPerBar) + 1, S mod LStepsPerBar,
              LSlotNotes[S][I].RoleId, LSlotNotes[S][J].RoleId,
              LSlotNotes[S][I].Midi, LSlotNotes[S][J].Midi, LDiff, 'minor2nd_clash');
        end;
      end;
  end;

  LActiveBars := 0;
  for B := 0 to LBars - 1 do
    if LBarActive[B] then Inc(LActiveBars);
  Result.BarCoveragePct := Round2(100.0 * LActiveBars / Max(1, LBars));
  if LMaxVel >= LMinVel then
    Result.DynamicSpanVel := LMaxVel - LMinVel
  else
    Result.DynamicSpanVel := 0;

  if Result.VocalNoteCount > 0 then
  begin
    Result.VocalGridLockPct := Round2(100.0 * LVocLocked / Result.VocalNoteCount);
    Result.VocalMeanGridErrorMs := Round2(LVocErrSum / Result.VocalNoteCount);
    Result.VocalMaxGridErrorMs := Round2(Result.VocalMaxGridErrorMs);
  end;

  if Result.HarmonicClashCount > 4 then AddFlag('cross_part_minor2nd_clashes');
  if (LKickTotal >= 4) and (Result.BassKickLockPct < 35.0) then AddFlag('low_bass_kick_pocket_lock');
  if Result.BarCoveragePct < 60.0 then AddFlag('incomplete_bar_coverage');
  if (Result.TotalNoteEvents >= 16) and (Result.DynamicSpanVel < 12) then AddFlag('flat_velocity_dynamics');
  if (Result.VocalNoteCount >= 4) and ((Result.VocalGridLockPct < 70.0) or (Result.VocalMeanGridErrorMs > 25.0)) then
    AddFlag('vocal_off_grid_phrasing');

  Result.Summary := Format(
    '%d active role(s), %d notes, %d drum hits | bar coverage %.0f%% | bass-kick lock %.0f%% | %d harmonic clash(es) | vel span %d',
    [Result.ActiveRoles, Result.TotalNoteEvents, Result.TotalDrumEvents,
     Result.BarCoveragePct, Result.BassKickLockPct, Result.HarmonicClashCount,
     Result.DynamicSpanVel]);
  if Result.VocalNoteCount > 0 then
    Result.Summary := Result.Summary + Format(' | vocal grid lock %.0f%% (mean err %.0f ms, %d off-grid)',
      [Result.VocalGridLockPct, Result.VocalMeanGridErrorMs, Result.VocalOffGridCount]);
end;

function EncodeOpenMicCrossPartAuditJSON(const AAudit: TOpenMicCrossPartAudit): TJSONObject;
var
  LClashes, LFlags, LVocOff: TJSONArray;
  LItem: TJSONObject;
  I: Integer;
begin
  Result := TJSONObject.Create;
  Result.Add('total_bars', AAudit.TotalBars);
  Result.Add('active_roles', AAudit.ActiveRoles);
  Result.Add('total_note_events', AAudit.TotalNoteEvents);
  Result.Add('total_drum_events', AAudit.TotalDrumEvents);
  Result.Add('harmonic_clash_count', AAudit.HarmonicClashCount);
  Result.Add('bass_kick_lock_pct', Round2(AAudit.BassKickLockPct));
  Result.Add('bar_coverage_pct', Round2(AAudit.BarCoveragePct));
  Result.Add('dynamic_span_vel', AAudit.DynamicSpanVel);
  Result.Add('vocal_note_count', AAudit.VocalNoteCount);
  Result.Add('vocal_grid_lock_pct', Round2(AAudit.VocalGridLockPct));
  Result.Add('vocal_off_grid_count', AAudit.VocalOffGridCount);
  Result.Add('vocal_mean_grid_error_ms', Round2(AAudit.VocalMeanGridErrorMs));
  Result.Add('vocal_max_grid_error_ms', Round2(AAudit.VocalMaxGridErrorMs));
  Result.Add('summary', AAudit.Summary);

  LVocOff := TJSONArray.Create;
  for I := 0 to High(AAudit.VocalOffGridExamples) do
  begin
    LItem := TJSONObject.Create;
    LItem.Add('bar', AAudit.VocalOffGridExamples[I].Bar);
    LItem.Add('step16', Round2(AAudit.VocalOffGridExamples[I].Step16));
    LItem.Add('nearest_clean_step16', Round2(AAudit.VocalOffGridExamples[I].NearestStep16));
    LItem.Add('error_ms', Round2(AAudit.VocalOffGridExamples[I].ErrorMs));
    LItem.Add('lyric', AAudit.VocalOffGridExamples[I].Lyric);
    LVocOff.Add(LItem);
  end;
  Result.Add('vocal_off_grid_examples', LVocOff);

  LClashes := TJSONArray.Create;
  for I := 0 to High(AAudit.Clashes) do
  begin
    LItem := TJSONObject.Create;
    LItem.Add('bar', AAudit.Clashes[I].Bar);
    LItem.Add('step16', AAudit.Clashes[I].Step16);
    LItem.Add('role_a', AAudit.Clashes[I].RoleA);
    LItem.Add('role_b', AAudit.Clashes[I].RoleB);
    LItem.Add('midi_a', AAudit.Clashes[I].MidiA);
    LItem.Add('midi_b', AAudit.Clashes[I].MidiB);
    LItem.Add('interval_semi', AAudit.Clashes[I].IntervalSemi);
    LItem.Add('severity', AAudit.Clashes[I].Severity);
    LClashes.Add(LItem);
  end;
  Result.Add('clashes', LClashes);

  LFlags := TJSONArray.Create;
  for I := 0 to High(AAudit.Flags) do
    LFlags.Add(AAudit.Flags[I]);
  Result.Add('flags', LFlags);
end;

function AuditOpenMicVocalAudioSyncJSON(const AVocalPart: TOpenMicPartScore;
  const ATimebase: TOpenMicTimebase;
  const AVocalSamples, ABackingSamples: TPhysFloatSamples;
  const AFrameCount: Int64): TJSONObject;
var
  LRate, LHopFrames, LHops, H, I, J, W0, W1, LBestPeakH, LOnsetH: Integer;
  LActiveSlots, LSilentSlots, LAudioGridLocked, LMeasuredCnt, LPresSamples: Integer;
  LRms: array of Double;
  LDeltas: array of Double;
  LScoredMs, LDurMs, LPeakVal, LThresh, LMeasuredOnsetMs, LMeasuredPeakMs: Double;
  LDeltaMs, LGridStepMs, LNearestGridMs, LAudioGridErrMs, LGridErrSum, LMedianDelta: Double;
  LSumSq, LVal, LTmp, LVocPresSum, LBackPresSum, LPresSnrDb, LSuggestOffset: Double;
  LSlotsArr, LFlagsArr: TJSONArray;
  LSlotObj: TJSONObject;
  LBpVoc, LBpBack: TBiquadFilter;
  LBpSet: TBiquadSettings;
  LHasBacking: Boolean;
  F, F0, F1: Int64;
begin
  Result := TJSONObject.Create;
  LRate := Max(8000, ATimebase.SampleRate);
  LHopFrames := Max(64, Round(LRate * 0.010)); { 10 ms hop }
  if (AFrameCount <= 0) or (Length(AVocalSamples) < SizeInt(AFrameCount) * 2) then
  begin
    Result.Add('available', False);
    Exit;
  end;

  LHops := Integer(AFrameCount div LHopFrames);
  SetLength(LRms, LHops);
  for H := 0 to LHops - 1 do
  begin
    LSumSq := 0.0;
    F0 := Int64(H) * LHopFrames;
    for I := 0 to LHopFrames - 1 do
    begin
      LVal := 0.5 * (Double(AVocalSamples[SizeInt(F0 + I) * 2]) +
                     Double(AVocalSamples[SizeInt(F0 + I) * 2 + 1]));
      LSumSq := LSumSq + LVal * LVal;
    end;
    LRms[H] := Sqrt(LSumSq / LHopFrames);
  end;

  LHasBacking := (Length(ABackingSamples) >= SizeInt(AFrameCount) * 2);
  LBpSet := DefaultBiquadSettings;
  LBpSet.Kind := bkBandPass;
  LBpSet.FrequencyHz := 2200.0; { 1-4 kHz vocal intelligibility presence band }
  LBpSet.Q := 0.85;
  LBpVoc := TBiquadFilter.Create(LRate, LBpSet, 1);
  LBpBack := TBiquadFilter.Create(LRate, LBpSet, 1);
  LSlotsArr := TJSONArray.Create;
  LFlagsArr := TJSONArray.Create;
  try
    LActiveSlots := 0;
    LSilentSlots := 0;
    LAudioGridLocked := 0;
    LMeasuredCnt := 0;
    LGridErrSum := 0.0;
    LVocPresSum := 0.0;
    LBackPresSum := 0.0;
    LPresSamples := 0;
    SetLength(LDeltas, Length(AVocalPart.Notes));

    for I := 0 to High(AVocalPart.Notes) do
    begin
      if AVocalPart.Notes[I].OnsetMs >= 0.0 then
        LScoredMs := AVocalPart.Notes[I].OnsetMs
      else
        LScoredMs := OpenMicBarStepToSeconds(ATimebase, AVocalPart.Notes[I].Bar,
          AVocalPart.Notes[I].Step16) * 1000.0;
      LGridStepMs := (60000.0 / OpenMicTempoAtBar(ATimebase, AVocalPart.Notes[I].Bar)) * 0.25;
      if AVocalPart.Notes[I].DurationMs > 0.0 then
        LDurMs := AVocalPart.Notes[I].DurationMs
      else
        LDurMs := Max(80.0, AVocalPart.Notes[I].DurationSteps * LGridStepMs);

      W0 := ClampI(Round((LScoredMs - 220.0) / 10.0), 0, LHops - 1);
      W1 := ClampI(Round((LScoredMs + Min(LDurMs, 700.0) + 120.0) / 10.0), W0, LHops - 1);
      LPeakVal := 0.0;
      LBestPeakH := W0;
      for H := W0 to W1 do
        if LRms[H] > LPeakVal then
        begin
          LPeakVal := LRms[H];
          LBestPeakH := H;
        end;

      LSlotObj := TJSONObject.Create;
      LSlotObj.Add('bar', AVocalPart.Notes[I].Bar);
      LSlotObj.Add('step16', Round2(AVocalPart.Notes[I].Step16));
      LSlotObj.Add('lyric', AVocalPart.Notes[I].Lyric);
      LSlotObj.Add('scored_ms', Round2(LScoredMs));

      if LPeakVal < 0.012 then
      begin
        Inc(LSilentSlots);
        LSlotObj.Add('silent', True);
        LSlotObj.Add('peak_dbfs', Round2(LinToDbFs(LPeakVal)));
      end
      else
      begin
        Inc(LActiveSlots);
        { Walk backward from peak to locate acoustic consonant/vowel onset (28% of slot peak) }
        LThresh := Max(0.012, LPeakVal * 0.28);
        LOnsetH := LBestPeakH;
        while (LOnsetH > W0) and (LRms[LOnsetH - 1] >= LThresh) do
          Dec(LOnsetH);
        LMeasuredOnsetMs := LOnsetH * 10.0;
        LMeasuredPeakMs := LBestPeakH * 10.0;
        LDeltaMs := LMeasuredOnsetMs - LScoredMs;
        LNearestGridMs := Round(LMeasuredOnsetMs / Max(10.0, LGridStepMs)) * LGridStepMs;
        LAudioGridErrMs := Abs(LMeasuredOnsetMs - LNearestGridMs);

        LDeltas[LMeasuredCnt] := LDeltaMs;
        Inc(LMeasuredCnt);
        LGridErrSum := LGridErrSum + LAudioGridErrMs;
        if LAudioGridErrMs <= 28.0 then Inc(LAudioGridLocked);

        LSlotObj.Add('silent', False);
        LSlotObj.Add('measured_onset_ms', Round2(LMeasuredOnsetMs));
        LSlotObj.Add('measured_peak_ms', Round2(LMeasuredPeakMs));
        LSlotObj.Add('onset_delta_ms', Round2(LDeltaMs));
        LSlotObj.Add('audio_grid_error_ms', Round2(LAudioGridErrMs));
        LSlotObj.Add('peak_dbfs', Round2(LinToDbFs(LPeakVal)));

        { Measure 1-4 kHz vocal presence energy vs backing band during active sung slot }
        F0 := ClampI(Round((LMeasuredOnsetMs / 1000.0) * LRate), 0, Integer(AFrameCount) - 1);
        F1 := ClampI(Round(((LMeasuredOnsetMs + Min(LDurMs, 600.0)) / 1000.0) * LRate), F0, Integer(AFrameCount) - 1);
        LBpVoc.Reset;
        LBpBack.Reset;
        for F := F0 to F1 do
        begin
          LVal := LBpVoc.Process(0.5 * (Double(AVocalSamples[SizeInt(F) * 2]) +
                                        Double(AVocalSamples[SizeInt(F) * 2 + 1])));
          LVocPresSum := LVocPresSum + LVal * LVal;
          if LHasBacking then
          begin
            LVal := LBpBack.Process(0.5 * (Double(ABackingSamples[SizeInt(F) * 2]) +
                                           Double(ABackingSamples[SizeInt(F) * 2 + 1])));
            LBackPresSum := LBackPresSum + LVal * LVal;
          end;
          Inc(LPresSamples);
        end;
      end;

      if LSlotsArr.Count < 32 then
        LSlotsArr.Add(LSlotObj)
      else
        LSlotObj.Free;
    end;

    { Sort deltas for median systemic onset offset }
    LMedianDelta := 0.0;
    if LMeasuredCnt > 0 then
    begin
      for I := 0 to LMeasuredCnt - 2 do
        for J := I + 1 to LMeasuredCnt - 1 do
          if LDeltas[J] < LDeltas[I] then
          begin
            LTmp := LDeltas[I]; LDeltas[I] := LDeltas[J]; LDeltas[J] := LTmp;
          end;
      LMedianDelta := LDeltas[LMeasuredCnt div 2];
    end;

    LSuggestOffset := 0.0;
    if Abs(LMedianDelta) >= 25.0 then
      LSuggestOffset := Round((-LMedianDelta) / 5.0) * 5.0;

    if (LPresSamples > 0) and LHasBacking and (LBackPresSum > 1E-12) then
      LPresSnrDb := 10.0 * Log10(Max(1E-12, LVocPresSum) / LBackPresSum)
    else
      LPresSnrDb := 0.0;

    if (LMeasuredCnt >= 4) and ((100.0 * LAudioGridLocked / LMeasuredCnt) < 70.0) then
      LFlagsArr.Add('vocal_audio_off_grid');
    if Abs(LMedianDelta) >= 35.0 then
      LFlagsArr.Add('vocal_systemic_offset_detected');
    if LSilentSlots > 0 then
      LFlagsArr.Add('vocal_silent_slots');
    if LHasBacking and (LPresSamples > 0) and (LPresSnrDb < -2.0) then
      LFlagsArr.Add('vocal_masked_by_backing');

    Result.Add('available', True);
    Result.Add('scored_notes', Length(AVocalPart.Notes));
    Result.Add('measured_active_slots', LActiveSlots);
    Result.Add('silent_slots', LSilentSlots);
    Result.Add('median_onset_delta_ms', Round2(LMedianDelta));
    if LMeasuredCnt > 0 then
    begin
      Result.Add('mean_abs_audio_grid_error_ms', Round2(LGridErrSum / LMeasuredCnt));
      Result.Add('audio_grid_lock_pct', Round2(100.0 * LAudioGridLocked / LMeasuredCnt));
    end
    else
    begin
      Result.Add('mean_abs_audio_grid_error_ms', 0.0);
      Result.Add('audio_grid_lock_pct', 0.0);
    end;
    Result.Add('suggested_external_offset_ms', Round2(LSuggestOffset));
    Result.Add('presence_snr_1k_4k_db', Round2(LPresSnrDb));
    Result.Add('vocal_fx_preset', AVocalPart.VocalFx.PresetId);
    Result.Add('vocal_fx_enabled', AVocalPart.HasVocalFx and AVocalPart.VocalFx.Enabled);
    Result.Add('flags', LFlagsArr);
    Result.Add('slots', LSlotsArr);
  finally
    LBpBack.Free;
    LBpVoc.Free;
  end;
end;

end.
