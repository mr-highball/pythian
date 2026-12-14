(*
Copyright (c) 2026 mr-highball
SPDX-License-Identifier: LicenseRef-Pythian-NC-1.0
Pythian - noncommercial research and use with attribution.
Commercial use requires written permission. See LICENSE and NOTICE.md.
*)
unit pythian.phys.types;

{$mode delphi}
{$H+}

interface

uses
  pythian.audio, pythian.music.articulation;

const
  PhysicalModelVersion = 1;
  MaxPhysicalStrings = 64;
  MaxPhysicalFrets = 28;
  MaxPhysicalBodyModes = 512;

  { Standard physical engineering constants (SI units) }
  CSpeedOfSoundAir = 343.0;           { m/s at 20 C }
  CAirDensityKgM3 = 1.204;            { kg/m^3 }
  CSteelDensityKgM3 = 7850.0;         { Plain / core music wire }
  CSteelYoungsPa = 2.05e11;           { Pa }
  CSteelShearPa = 7.93e10;            { Pa }
  CNickelWoundDensityKgM3 = 8200.0;   { Nickel-plated steel winding }
  CBronzeWoundDensityKgM3 = 8800.0;   { Phosphor bronze winding }
  CNylonDensityKgM3 = 1140.0;         { Nylon monofilament }
  CNylonYoungsPa = 3.6e9;             { Pa }
  CNylonShearPa = 1.35e9;             { Pa }
  CGutDensityKgM3 = 1320.0;           { Natural / synthetic gut }
  CGutYoungsPa = 4.8e9;               { Pa }
  CGutShearPa = 1.65e9;               { Pa }
  CSilkDensityKgM3 = 1340.0;          { Twisted silk (koto/shamisen/biwa) }
  CSilkYoungsPa = 8.2e9;              { Pa }

type
  TPhysicalQualityTier = (
    pqtDraft,     { 48 kHz internal, N~32, 64 body modes, fast WDF (portable/preview) }
    pqtStudio,    { 96 kHz internal, N~48-64, 192-256 body modes, full SAV/WDF/feedback }
    pqtLuthiery   { 192 kHz internal, N~80-112, 384-512 body modes, maximum precision }
  );

  TPhysicalInstrumentKind = (
    pikElectricGuitarClean,
    pikElectricGuitarCrunch,
    pikElectricGuitarFuzz,
    pikHollowbodyJazzGuitar,
    pikElectricBassPicked,
    pikElectricBassFingered,
    pikElectricBassSlap,
    pikAcousticSteelGuitar,
    pikClassicalNylonGuitar,
    pikUprightBass,
    pikGuitarron,
    pikConcertHarp,
    pikBanjo,
    pikMandolin,
    pikCharango,
    pikCuatro,
    pikAppalachianDulcimer,
    pikSitar,
    pikKoto,
    pikShamisen,
    pikBiwa,
    pikOud,
    pikKora,
    pikBerimbau,
    pikSoloViolin,
    pikFolkFiddle,
    pikBowedViola,
    pikSoloCello,
    pikBowedContrabass,
    pikBowedEnsemble,
    pikPizzicatoEnsemble,
    pikGrandPiano,
    pikUprightPiano,
    pikHarpsichord,
    pikClavinet
  );

  TPhysicalExciterFamily = (
    pefPlucked,
    pefBowed,
    pefHammered
  );

  TStringArticulation = (
    saPickDown,
    saPickUp,
    saFingerPluck,
    saThumbSlap,
    saPopPull,
    saHammerOn,
    saPullOff,
    saSlideLegato,
    saNaturalHarmonic,
    saPalmMute,
    saBowDown,
    saBowUp,
    saBowLegato,
    saSpiccato,
    saPizzicato,
    saHammerStrike,
    saQuillPluck,
    saTangentStrike,
    saDampRest
  );

  TPickupKind = (
    pkNone,
    pkSingleCoil,
    pkHumbuckerPAF,
    pkP90,
    pkSplitPBass,
    pkJazzBassDual,
    pkClavinetDual,
    pkPiezoBridge
  );

  TCabinetKind = (
    ckNone,
    ckClosed4x12Greenback,
    ckClosed4x12V30,
    ckOpen1x12Jensen,
    ckBass8x10Ampeg,
    ckJazz1x12Clean
  );

  TBodyKind = (
    bkNone,
    bkSolidMahogany,
    bkSolidAlder,
    bkDreadnoughtSpruce,
    bkClassicalCedar,
    bkArchtopJazz,
    bkViolinSpruceMaple,
    bkViolaSpruceMaple,
    bkCelloSpruceMaple,
    bkContrabassSpruce,
    bkBanjoMembrane,
    bkSitarGourd,
    bkShamisenSkin,
    bkKotoPaulownia,
    bkHarpSoundboard,
    bkPianoSoundboard,
    bkOudBowl,
    bkCustomMesh
  );

  { Complete physical specification of one vibrating string }
  TStringSpec = record
    OpenMidiNote: Integer;
    LengthM: Double;            { Nut-to-bridge speaking scale length (m) }
    CoreRadiusM: Double;        { Solid core wire radius for bending stiffness EI (m) }
    OuterRadiusM: Double;       { Outer radius including helical winding (m) }
    LinearMassKgPerM: Double;   { rho * A (kg/m) }
    YoungsModulusPa: Double;    { E (Pa) }
    ShearModulusPa: Double;     { G (Pa) for torsional wave speed }
    TensionN: Double;           { Resting tension T0 = 4 * L^2 * f0^2 * rhoA (N) }
    Sigma0: Double;             { Frequency-independent damping (1/s) }
    Sigma1: Double;             { Frequency-dependent viscoelastic damping (m^2/s) }
    WoundPitchM: Double;        { Helical winding pitch (m); 0 = plain/smooth string }
    EnableTorsion: Boolean;     { True for bowed strings (Schelleng bow limits) }
    IsSympathetic: Boolean;     { True for sitar taraf strings (bridge-excited only) }
    CoupledCourseGroup: Integer;{ >= 0 pairs double-course / unison piano strings }
    DetuneCents: Double;        { Natural course/unison micro-detuning in cents }
    MaxFret: Integer;           { Highest reachable fret on this string }
  end;
  TStringSpecs = array of TStringSpec;

  { Distributed unilateral fretboard / fingerboard / jawari obstacle geometry }
  TFretboardSpec = record
    Fretted: Boolean;
    FretCount: Integer;
    ActionNutM: Double;         { String-to-fret clearance at nut (m) }
    Action12thM: Double;        { String-to-fret clearance at 12th fret (m) }
    FretCrownHeightM: Double;   { Fret crown height above wood fingerboard (m) }
    FretStiffness: Double;      { Unilateral contact stiffness K (N/m^alpha) }
    FretExponent: Double;       { Contact power law alpha (typically 1.5..2.5) }
    FretDamping: Double;        { Contact velocity damping coefficient }
    FingerWidthM: Double;       { Left-hand fingertip compliance width (m) }
    FingerStiffness: Double;    { Stopping clamp stiffness }
    FingerDamping: Double;      { Fleshy damping on nut-side of finger }
    JawariLengthM: Double;      { > 0 activates curved sitar/biwa/shamisen bridge ramp }
    JawariSlope: Double;        { Initial ramp angle at bridge (rad) }
    JawariCurvature: Double;    { Parabolic drop curvature (1/m) }
  end;

  { Orthotropic wood / membrane body + coupled Helmholtz air cavity parameters }
  TBodyModalSpec = record
    Enabled: Boolean;
    Kind: TBodyKind;
    LengthM: Double;
    WidthM: Double;
    ThicknessM: Double;
    ELongPa: Double;            { Young's modulus along grain (Pa) }
    ETransPa: Double;           { Young's modulus across grain (Pa) }
    GxyPa: Double;              { In-plane shear modulus (Pa) }
    NuLR: Double;               { Poisson ratio }
    DensityKgM3: Double;        { Wood / membrane density (kg/m^3) }
    BracingAsymmetry: Double;   { X-brace / bass-bar + soundpost mode splitting }
    CavityVolumeM3: Double;     { Enclosed air cavity volume (m^3); 0 = solid body }
    SoundholeRadiusM: Double;   { Soundhole / effective f-hole radius (m) }
    CavityCoupling: Double;     { Plate-to-air FSI coupling strength }
    BridgeXRatio: Double;       { Bridge coordinate along plate length (0..1) }
    BridgeYRatio: Double;       { Bridge coordinate across plate width (0..1) }
    BridgeAdmittanceScale: Double; { Bidirectional energy exchange scaling }
    ModeCount: Integer;         { Target active coupled modes }
    DampingScale: Double;       { Wood internal loss factor multiplier }
    RadiationGain: Double;      { Acoustic radiation output scaling }
    MicStereoSpread: Double;    { Virtual stereo mic pair separation (0..1) }
  end;

  { 2D nonlinear electromagnetic pickup + passive guitar circuit load }
  TPickupSpec = record
    Enabled: Boolean;
    Kind: TPickupKind;
    PositionFromBridgeM: Double;  { Primary pickup center from bridge (m) }
    SecondPositionFromBridgeM: Double; { Optional neck/second pickup position (m) }
    SecondPickupMix: Double;      { 0 = primary only, 0.5 = both parallel, 1 = neck only }
    CoilSpacingM: Double;         { Dual-coil humbucker spacing (typically 0.019 m) }
    ApertureWidthM: Double;       { Magnetic sensing aperture sigma (m) }
    StringHeightM: Double;        { Pole-piece-to-string resting clearance z0 (m) }
    FluxExponent: Double;         { Distance decay power (typically 1.8..2.4) }
    MagneticPullGain: Double;     { Attractive magnet back-force on string PDE }
    InductanceH: Double;          { Coil inductance (H) }
    CapacitanceF: Double;         { Coil winding capacitance (F) }
    ResistanceOhm: Double;        { Coil DC resistance (Ohm) }
    LoadResistanceOhm: Double;    { Volume/tone pot parallel load (Ohm) }
    CableCapacitanceF: Double;    { Guitar cable capacitance (F) }
    ToneRollOff01: Double;        { Guitar onboard tone knob (0 = open, 1 = rolled dark) }
    OutputGain: Double;           { Calibrated pickup-to-amp sensitivity }
  end;

  { Wave Digital Filter / Nodal DK-Method vacuum tube amp + fuzz pedal rig }
  TTubeAmpSpec = record
    Enabled: Boolean;
    PreampStages: Integer;        { 1..4 cascaded 12AX7 Koren triode stages }
    InputGainDb: Double;          { Preamp drive (dB) }
    BrightBypassGain: Double;     { Additional treble feed around the input pad }
    PickDynamics: Double;         { 0..1 pickup envelope in the physical fuzz rig }
    FuzzInputOhm: Double;        { Full-wet pedal input resistance. Zero selects a buffered input. }
    FuzzPedalAmount: Double;      { 0..1 Big Muff / Fuzz Face front-end }
    FuzzAsymmetry: Double;        { Even vs odd transistor/diode clip bias }
    CathodeBiasShift: Double;     { Dynamic cathode bypass bias-shift depth (0..1) }
    CathodeTimeMs: Double;        { Cathode RC recovery time constant (ms) }
    ToneBass: Double;             { 0..1 passive tone stack bass }
    ToneMid: Double;              { 0..1 passive tone stack mid }
    ToneTreble: Double;           { 0..1 passive tone stack treble }
    PowerAmpDrive: Double;        { Push-pull EL34/6L6 drive (0..1) }
    SupplySagAmount: Double;      { Rectifier B+ rail voltage sag depth (0..1) }
    TransformerHysteresis: Double;{ Jiles-Atherton output transformer core warmth (0..1) }
    PresenceAmount: Double;       { Power-amp negative feedback presence (0..1) }
    MasterLevel: Double;          { Calibrated output trim }
  end;

  { Electro-mechanical speaker + 2D cone breakup + cabinet + acoustic SPL feedback }
  TSpeakerSpec = record
    Enabled: Boolean;
    Kind: TCabinetKind;
    MotorNonlinearity: Double;    { Bl(x) & Kms(x) excursion distortion (0..1) }
    ConeBreakupMix: Double;       { 2D paper cone modal breakup weight (0..1) }
    CabinetCutoffHz: Double;      { Physical radiation low-pass rolloff ceiling (Hz) }
    MicOnAxisMix: Double;         { SM57 on-axis dynamic mic weight }
    MicOffAxisMix: Double;        { R121 off-axis ribbon mic weight }
    MicStereoWidth: Double;       { Stereo dual-mic decorrelation (0..1) }
    AcousticFeedbackGain: Double; { Closed-loop cabinet SPL -> guitar string PDE (0..1) }
    AcousticFeedbackDelayMs: Double; { Physical amp-to-guitar air propagation time (ms) }
  end;

  { Thermal elasto-plastic bowed string exciter specification }
  TBowSpec = record
    Enabled: Boolean;
    BristleStiffness: Double;     { Micro-elastic pre-sliding stiffness sigma0 }
    BristleDamping: Double;       { Micro-damping sigma1 }
    MuStatic: Double;             { Static rosin friction coefficient }
    MuDynamic: Double;            { High-slip dynamic friction coefficient }
    StribeckVelocity: Double;     { Reference slip velocity (m/s) }
    ThermalSensitivity: Double;   { Flash rosin heating softening rate }
    ThermalCoolingRate: Double;   { Contact zone thermal dissipation (1/s) }
    RibbonWidthM: Double;         { Finite bow-hair contact width (m) }
    DefaultBeta: Double;          { Default bow-bridge distance ratio (0.06..0.20) }
    DefaultForceN: Double;        { Default normal bow force (N) }
    DefaultVelocityMs: Double;    { Default bow speed (m/s) }
    RosinNoiseGain: Double;       { Microscopic rosin grain micro-roughness }
  end;

  { Nonlinear Hunt-Crossley felt hammer / harpsichord quill / clavinet tangent }
  THammerSpec = record
    Enabled: Boolean;
    IsQuill: Boolean;             { Harpsichord plectrum snap }
    IsTangent: Boolean;           { Clavinet brass tangent strike+stop }
    MassKg: Double;               { Hammer effective mass (kg) }
    Stiffness: Double;            { Felt contact stiffness K }
    Exponent: Double;             { Felt power law alpha (2.2..3.2) }
    HysteresisDamping: Double;    { Felt loss factor R }
    StrikeRatio: Double;          { Contact position ratio from bridge (typically 0.125) }
    SustainPedal: Boolean;        { Lifts all dampers for full sympathetic soundboard ring }
  end;

  { Physical gesture command scheduled by offline performer planner }
  TStringGestureEvent = record
    StartFrame: Int64;            { Exact mix-rate start sample }
    EndFrame: Int64;              { Exact mix-rate logical release/damp sample }
    StringIndex: Integer;         { Target physical string 0..S-1 }
    MidiNote: Integer;            { Musical target pitch }
    FretIndex: Double;            { Continuous fret coordinate (0 = open) }
    SlideFromFret: Double;        { < 0 none; >= 0 smooth physical finger slide from fret }
    SlideDurationSec: Double;     { Slide travel time in seconds }
    HasPitchMotion: Boolean;
    PitchCents: TMusicPitchCurve;
    BendSemitones: Double;        { Initial bend offset in semitones }
    TargetBendSemitones: Double;  { Peak bend target in semitones }
    BendStartFrac: Double;        { Fraction of note duration when bend begins }
    BendPeakFrac: Double;         { Fraction of note duration when bend peaks }
    VibratoRateHz: Double;        { Expressive left-hand vibrato speed }
    VibratoDepthCents: Double;    { Left-hand vibrato amplitude (cents) }
    VibratoDelaySec: Double;      { Delay before vibrato blooms }
    Velocity01: Double;           { Normalized expressive force 0..1 }
    Articulation: TStringArticulation;
    ExcitePosRatio: Double;       { Pluck/bow contact distance ratio from bridge }
    PickAngleRad: Double;         { Plectrum angle controlling normal/parallel energy split }
    PalmMuteAmount: Double;       { 0 = open ring, 1 = tight chug mute }
    BowForceN: Double;            { Bowed normal force (N) }
    BowVelocityMs: Double;        { Bowed speed (+ down-bow, - up-bow, m/s) }
    PreparePickFrames: Integer;   { Contact before the next same-string pick, in output frames }
    MuteAtEnd: Boolean;           { Release into an adjacent pick on another string }
    PhraseFinal: Boolean;         { [v54-SYN-01] Allow natural ring-out at the end of the part }
  end;
  TStringGestureEvents = array of TStringGestureEvent;

  { Complete physical luthiery + signal-chain blueprint for one instrument rig }
  { Relative note times in a cropped performance still refer to the
    original take. A zero-initialized clock preserves sequential noise. }
  TPhysicalPickClock = record
    ByFrame: Boolean;
    Origin: Int64;
  end;

  TPhysicalRigProfile = record
    Kind: TPhysicalInstrumentKind;
    ExciterFamily: TPhysicalExciterFamily;
    Quality: TPhysicalQualityTier;
    Caption: String;
    Strings: TStringSpecs;
    Fretboard: TFretboardSpec;
    Body: TBodyModalSpec;
    Pickup: TPickupSpec;
    Amp: TTubeAmpSpec;
    Speaker: TSpeakerSpec;
    Bow: TBowSpec;
    Hammer: THammerSpec;
    SectionPlayerCount: Integer;  { 1 = solo instrument; 2..8 = distinct multi-player section }
    SectionSpread: Double;        { 3D stereo stage spread for multi-player sections }
    PickSeparation: Double;       { 0..1 preparation on repeated fretted picks }
    PickClock: TPhysicalPickClock;
    DoubleTrack: Double;          { Second electric guitar relative to the first, 0..1 }
    DirectLowMix: Double;         { 0..1 parallel low-passed pickup feed after the cabinet }
    OutputTrimGain: Double;       { Calibrated nominal level into Pythian TBusGraph }
  end;

  { Optional compact physics snapshot for Phase 5 telemetry & CGE visual inspector }
  TPhysicalTelemetryFrame = record
    TimeSeconds: Double;
    StringCount: Integer;
    GridPointsPerString: Integer;
    StringDisplacementU: array of Double; { Flattened [StringIdx * N + GridIdx] }
    StringDisplacementV: array of Double;
    FretContactForceMax: Double;
    TotalEnergyJ: Double;
    BridgeVelocityU: Double;
    BridgeVelocityV: Double;
    PickupVoltage: Double;
    AmpRailVoltageFrac: Double;
    SpeakerExcursionM: Double;
  end;

function PhysicalInternalSampleRate(const AOutputRate: Integer;
  const AQuality: TPhysicalQualityTier): Integer;
function PhysicalOversampleFactor(const AQuality: TPhysicalQualityTier): Integer;
function PhysicalGridPoints(const AQuality: TPhysicalQualityTier;
  const AIsBass: Boolean = False): Integer;
function MidiNoteToHz(const AMidiNote: Double): Double;
function MakeStringSpec(const AOpenMidi: Integer; const ALengthM,
  ACoreDiamMm, AOuterDiamMm, ADensityKgM3, AYoungsPa, AShearPa,
  ASigma0, ASigma1: Double; const AWoundPitchMm: Double = 0.0;
  const AEnableTorsion: Boolean = False; const AIsSympathetic: Boolean = False;
  const ACourseGroup: Integer = -1; const ADetuneCents: Double = 0.0;
  const AMaxFret: Integer = 22): TStringSpec;
function IsPhysicalPickSeparationKind(const AKind: TPhysicalInstrumentKind): Boolean;
function IsPhysicalElectricGuitar(const AKind: TPhysicalInstrumentKind): Boolean;
function TryMapRecipeIdToPhysicalKind(const ARecipeId: String;
  out AKind: TPhysicalInstrumentKind): Boolean;
function DefaultPhysicalRigProfile(const AKind: TPhysicalInstrumentKind;
  const AQuality: TPhysicalQualityTier = pqtStudio): TPhysicalRigProfile;
function PhysicalDirectLowMix(const AProfile: TPhysicalRigProfile): Double;
function PhysicalPedalLoadOhm(const AAmp: TTubeAmpSpec): Double;
procedure AdaptPhysicalRigProfile(var AProfile: TPhysicalRigProfile;
  const ABrightness01, AGuitarFuzz01, AHarmonicGrit01, ASubWeight01,
  AAttackSharp01, ASpaceTail01, AStereoWidth01, ADynamicRange01: Double);
function PhysicalQualityTierKey(const AQuality: TPhysicalQualityTier): String;
function TryParsePhysicalQualityTier(const AKey: String;
  out AQuality: TPhysicalQualityTier): Boolean;

implementation

uses
  SysUtils, Math;

function Clamp01(const X: Double): Double; inline;
begin
  if X < 0.0 then Result := 0.0
  else if X > 1.0 then Result := 1.0
  else Result := X;
end;

function PhysicalPedalLoadOhm(const AAmp: TTubeAmpSpec): Double;
begin
  { The dry branch is buffered. Fade the parallel input conductance
    with the engaged portion of the fuzz path, matching its bypass. }
  Result := 0.0;
  if AAmp.Enabled and (AAmp.FuzzPedalAmount > 0.002) and (AAmp.FuzzInputOhm > 0.0) then
    Result := AAmp.FuzzInputOhm / Min(1.0, AAmp.FuzzPedalAmount);
end;

function PhysicalDirectLowMix(const AProfile: TPhysicalRigProfile): Double;
begin
  Result := 0.0;
  if AProfile.Pickup.Enabled and (AProfile.Pickup.Kind <> pkNone) and
    AProfile.Amp.Enabled and AProfile.Speaker.Enabled and
    (AProfile.Speaker.Kind <> ckNone) and
    (AProfile.Speaker.MicOnAxisMix + AProfile.Speaker.MicOffAxisMix > 0) then
    Result := Clamp01(AProfile.DirectLowMix);
end;

function LerpD(const A, B, T: Double): Double; inline;
begin
  Result := A + (B - A) * Clamp01(T);
end;

function PhysicalOversampleFactor(const AQuality: TPhysicalQualityTier): Integer;
begin
  case AQuality of
    pqtDraft:    Result := 1;
    pqtStudio:   Result := 2;
    pqtLuthiery: Result := 4;
  else
    Result := 2;
  end;
end;

function PhysicalInternalSampleRate(const AOutputRate: Integer;
  const AQuality: TPhysicalQualityTier): Integer;
begin
  Result := Max(24000, AOutputRate) * PhysicalOversampleFactor(AQuality);
end;

function PhysicalGridPoints(const AQuality: TPhysicalQualityTier;
  const AIsBass: Boolean): Integer;
begin
  case AQuality of
    pqtDraft:
      if AIsBass then Result := 44 else Result := 40;
    pqtStudio:
      if AIsBass then Result := 72 else Result := 64;
    pqtLuthiery:
      if AIsBass then Result := 108 else Result := 96;
  else
    Result := 64;
  end;
end;

function MidiNoteToHz(const AMidiNote: Double): Double;
begin
  Result := 440.0 * Power(2.0, (AMidiNote - 69.0) / 12.0);
end;

function MakeStringSpec(const AOpenMidi: Integer; const ALengthM,
  ACoreDiamMm, AOuterDiamMm, ADensityKgM3, AYoungsPa, AShearPa,
  ASigma0, ASigma1: Double; const AWoundPitchMm: Double;
  const AEnableTorsion: Boolean; const AIsSympathetic: Boolean;
  const ACourseGroup: Integer; const ADetuneCents: Double;
  const AMaxFret: Integer): TStringSpec;
var
  LCoreR, LOuterR, LAreaCore, LAreaWrap, LF0: Double;
begin
  Result := Default(TStringSpec);
  Result.OpenMidiNote := AOpenMidi;
  Result.LengthM := Max(0.05, ALengthM);
  LCoreR := Max(0.00004, (ACoreDiamMm * 0.5) * 0.001);
  LOuterR := Max(LCoreR, (AOuterDiamMm * 0.5) * 0.001);
  Result.CoreRadiusM := LCoreR;
  Result.OuterRadiusM := LOuterR;
  LAreaCore := Pi * LCoreR * LCoreR;
  LAreaWrap := Max(0.0, Pi * (LOuterR * LOuterR - LCoreR * LCoreR)) * 0.78; { helical packing factor }
  Result.LinearMassKgPerM := (LAreaCore + LAreaWrap) * ADensityKgM3;
  Result.YoungsModulusPa := AYoungsPa;
  Result.ShearModulusPa := AShearPa;
  LF0 := MidiNoteToHz(AOpenMidi + ADetuneCents / 100.0);
  Result.TensionN := 4.0 * Sqr(Result.LengthM) * Sqr(LF0) * Result.LinearMassKgPerM;
  Result.Sigma0 := ASigma0;
  Result.Sigma1 := ASigma1;
  Result.WoundPitchM := Max(0.0, AWoundPitchMm * 0.001);
  Result.EnableTorsion := AEnableTorsion;
  Result.IsSympathetic := AIsSympathetic;
  Result.CoupledCourseGroup := ACourseGroup;
  Result.DetuneCents := ADetuneCents;
  Result.MaxFret := AMaxFret;
end;

function IsPhysicalPickSeparationKind(const AKind: TPhysicalInstrumentKind): Boolean;
begin
  { Resonant bodies need a different contact model. For now use only
    the solid-body players with repeated picked articulations. }
  Result := AKind in [pikElectricGuitarClean, pikElectricGuitarCrunch,
    pikElectricGuitarFuzz, pikElectricBassPicked];
end;

function IsPhysicalElectricGuitar(const AKind: TPhysicalInstrumentKind): Boolean;
begin
  Result := AKind in [pikElectricGuitarClean, pikElectricGuitarCrunch,
    pikElectricGuitarFuzz, pikHollowbodyJazzGuitar];
end;

function TryMapRecipeIdToPhysicalKind(const ARecipeId: String;
  out AKind: TPhysicalInstrumentKind): Boolean;
var
  LId: String;
begin
  LId := LowerCase(Trim(ARecipeId));
  Result := True;
  if LId = 'clean-guitar' then AKind := pikElectricGuitarClean
  else if LId = 'crunch-guitar' then AKind := pikElectricGuitarCrunch
  else if LId = 'fuzz-guitar' then AKind := pikElectricGuitarFuzz
  else if LId = 'jazz-guitar' then AKind := pikHollowbodyJazzGuitar
  else if LId = 'picked-rock-bass' then AKind := pikElectricBassPicked
  else if LId = 'fingered-ebass' then AKind := pikElectricBassFingered
  else if LId = 'slap-bass' then AKind := pikElectricBassSlap
  else if (LId = 'acoustic-guitar') or (LId = 'plucked-string') then AKind := pikAcousticSteelGuitar
  else if LId = 'nylon-guitar' then AKind := pikClassicalNylonGuitar
  else if LId = 'upright-bass' then AKind := pikUprightBass
  else if LId = 'guitarron' then AKind := pikGuitarron
  else if LId = 'concert-harp' then AKind := pikConcertHarp
  else if LId = 'banjo' then AKind := pikBanjo
  else if LId = 'mandolin' then AKind := pikMandolin
  else if LId = 'charango' then AKind := pikCharango
  else if LId = 'cuatro' then AKind := pikCuatro
  else if LId = 'appalachian-dulcimer' then AKind := pikAppalachianDulcimer
  else if LId = 'sitar' then AKind := pikSitar
  else if LId = 'koto' then AKind := pikKoto
  else if LId = 'shamisen' then AKind := pikShamisen
  else if LId = 'biwa' then AKind := pikBiwa
  else if LId = 'oud' then AKind := pikOud
  else if LId = 'kora' then AKind := pikKora
  else if LId = 'berimbau' then AKind := pikBerimbau
  else if LId = 'solo-violin' then AKind := pikSoloViolin
  else if LId = 'folk-fiddle' then AKind := pikFolkFiddle
  else if LId = 'bowed-viola' then AKind := pikBowedViola
  else if LId = 'solo-cello' then AKind := pikSoloCello
  else if LId = 'cello-bass' then AKind := pikSoloCello
  else if LId = 'bowed-strings' then AKind := pikBowedEnsemble
  else if LId = 'pizzicato-strings' then AKind := pikPizzicatoEnsemble
  else if LId = 'grand-piano' then AKind := pikGrandPiano
  else if LId = 'upright-piano' then AKind := pikUprightPiano
  else if LId = 'harpsichord' then AKind := pikHarpsichord
  else if LId = 'clavinet' then AKind := pikClavinet
  else
  begin
    AKind := pikElectricGuitarClean;
    Result := False;
  end;
end;

function ModeCountForQuality(const AQuality: TPhysicalQualityTier;
  const AStudioCount: Integer): Integer;
begin
  case AQuality of
    pqtDraft:    Result := Max(32, AStudioCount div 4);
    pqtStudio:   Result := Max(48, Min(128, (AStudioCount * 6) div 10));
    pqtLuthiery: Result := Min(MaxPhysicalBodyModes, Round(AStudioCount * 1.4));
  else
    Result := Max(48, Min(128, (AStudioCount * 6) div 10));
  end;
end;

procedure InitElectricGuitarStrings(var AStrings: TStringSpecs;
  const AScaleM, ASigma0, ASigma1: Double);
begin
  { Classic 10-46 nickel-wound set: E2(40), A2(45), D3(50), G3(55), B3(59), E4(64) }
  SetLength(AStrings, 6);
  AStrings[0] := MakeStringSpec(40, AScaleM, 0.43, 1.17, CNickelWoundDensityKgM3,
    CSteelYoungsPa, CSteelShearPa, ASigma0 * 0.92, ASigma1 * 1.15, 0.37, False, False, -1, 0.0, 22);
  AStrings[1] := MakeStringSpec(45, AScaleM, 0.38, 0.91, CNickelWoundDensityKgM3,
    CSteelYoungsPa, CSteelShearPa, ASigma0 * 0.96, ASigma1 * 1.08, 0.27, False, False, -1, 0.0, 22);
  AStrings[2] := MakeStringSpec(50, AScaleM, 0.36, 0.66, CNickelWoundDensityKgM3,
    CSteelYoungsPa, CSteelShearPa, ASigma0, ASigma1, 0.17, False, False, -1, 0.0, 22);
  AStrings[3] := MakeStringSpec(55, AScaleM, 0.43, 0.43, CSteelDensityKgM3,
    CSteelYoungsPa, CSteelShearPa, ASigma0 * 1.04, ASigma1 * 0.90, 0.0, False, False, -1, 0.0, 22);
  AStrings[4] := MakeStringSpec(59, AScaleM, 0.33, 0.33, CSteelDensityKgM3,
    CSteelYoungsPa, CSteelShearPa, ASigma0 * 1.08, ASigma1 * 0.85, 0.0, False, False, -1, 0.0, 22);
  AStrings[5] := MakeStringSpec(64, AScaleM, 0.254, 0.254, CSteelDensityKgM3,
    CSteelYoungsPa, CSteelShearPa, ASigma0 * 1.12, ASigma1 * 0.82, 0.0, False, False, -1, 0.0, 22);
end;

procedure InitElectricBassStrings(var AStrings: TStringSpecs;
  const AScaleM, ASigma0, ASigma1: Double);
begin
  { Classic 45-105 roundwound 4-string bass: E1(28), A1(33), D2(38), G2(43) }
  SetLength(AStrings, 4);
  AStrings[0] := MakeStringSpec(28, AScaleM, 0.72, 2.67, CNickelWoundDensityKgM3,
    CSteelYoungsPa, CSteelShearPa, ASigma0 * 0.90, ASigma1 * 1.25, 0.62, False, False, -1, 0.0, 21);
  AStrings[1] := MakeStringSpec(33, AScaleM, 0.64, 2.16, CNickelWoundDensityKgM3,
    CSteelYoungsPa, CSteelShearPa, ASigma0 * 0.96, ASigma1 * 1.12, 0.50, False, False, -1, 0.0, 21);
  AStrings[2] := MakeStringSpec(38, AScaleM, 0.56, 1.65, CNickelWoundDensityKgM3,
    CSteelYoungsPa, CSteelShearPa, ASigma0, ASigma1, 0.38, False, False, -1, 0.0, 21);
  AStrings[3] := MakeStringSpec(43, AScaleM, 0.48, 1.14, CNickelWoundDensityKgM3,
    CSteelYoungsPa, CSteelShearPa, ASigma0 * 1.06, ASigma1 * 0.92, 0.28, False, False, -1, 0.0, 21);
end;

function DefaultFretboard(const AFretted: Boolean; const AFretCount: Integer;
  const ANutMm, A12thMm: Double): TFretboardSpec;
begin
  Result := Default(TFretboardSpec);
  Result.Fretted := AFretted;
  Result.FretCount := AFretCount;
  Result.ActionNutM := ANutMm * 0.001;
  Result.Action12thM := A12thMm * 0.001;
  Result.FretCrownHeightM := 0.0011;
  Result.FretStiffness := 1.2e7;
  Result.FretExponent := 1.85;
  Result.FretDamping := 12.0;
  Result.FingerWidthM := 0.011;
  Result.FingerStiffness := 4.5e5;
  Result.FingerDamping := 45.0;
  Result.JawariLengthM := 0.0;
  Result.JawariSlope := 0.0;
  Result.JawariCurvature := 0.0;
end;

function DefaultPhysicalRigProfile(const AKind: TPhysicalInstrumentKind;
  const AQuality: TPhysicalQualityTier): TPhysicalRigProfile;
var
  I, LMidi: Integer;
  LLen: Double;
begin
  Result := Default(TPhysicalRigProfile);
  Result.Kind := AKind;
  Result.Quality := AQuality;
  Result.ExciterFamily := pefPlucked;
  Result.SectionPlayerCount := 1;
  if IsPhysicalElectricGuitar(AKind) then
    Result.SectionSpread := 0.60
  else
    Result.SectionSpread := 0.0;
  Result.OutputTrimGain := 1.0;

  case AKind of
    pikElectricGuitarClean:
      begin
        Result.Caption := 'Physical Stratocaster Clean Electric Guitar';
        InitElectricGuitarStrings(Result.Strings, 0.6477, 0.34, 0.00010);
        Result.Fretboard := DefaultFretboard(True, 22, 0.50, 1.75);
        Result.Body.Enabled := True;
        Result.Body.Kind := bkSolidAlder;
        Result.Body.LengthM := 0.45; Result.Body.WidthM := 0.32; Result.Body.ThicknessM := 0.044;
        Result.Body.ELongPa := 9.8e9; Result.Body.ETransPa := 1.1e9; Result.Body.GxyPa := 0.85e9;
        Result.Body.NuLR := 0.36; Result.Body.DensityKgM3 := 460.0;
        Result.Body.BracingAsymmetry := 0.14;
        Result.Body.BridgeXRatio := 0.24; Result.Body.BridgeYRatio := 0.50;
        Result.Body.BridgeAdmittanceScale := 0.045;
        Result.Body.ModeCount := ModeCountForQuality(AQuality, 96);
        Result.Body.DampingScale := 1.45;
        Result.Body.RadiationGain := 0.0004;
        Result.Body.MicStereoSpread := 0.35;

        Result.Pickup.Enabled := True;
        Result.Pickup.Kind := pkSingleCoil;
        Result.Pickup.PositionFromBridgeM := 0.155; { Warm neck single-coil }
        Result.Pickup.SecondPositionFromBridgeM := 0.098; { Middle pickup blend }
        Result.Pickup.SecondPickupMix := 0.35;
        Result.Pickup.CoilSpacingM := 0.0;
        Result.Pickup.ApertureWidthM := 0.0058;
        Result.Pickup.StringHeightM := 0.0026;
        Result.Pickup.FluxExponent := 2.05;
        Result.Pickup.MagneticPullGain := 0.18;
        Result.Pickup.InductanceH := 2.45;
        Result.Pickup.CapacitanceF := 115e-12;
        Result.Pickup.ResistanceOhm := 6200.0;
        Result.Pickup.LoadResistanceOhm := 250000.0;
        Result.Pickup.CableCapacitanceF := 480e-12;
        Result.Pickup.ToneRollOff01 := 0.05;
        Result.Pickup.OutputGain := 1.05;

        Result.Amp.Enabled := True;
        Result.Amp.PreampStages := 2;
        Result.Amp.InputGainDb := 5.5;
        Result.Amp.FuzzPedalAmount := 0.0;
        Result.Amp.FuzzAsymmetry := 0.18;
        Result.Amp.CathodeBiasShift := 0.24;
        Result.Amp.CathodeTimeMs := 42.0;
        Result.Amp.ToneBass := 0.54; Result.Amp.ToneMid := 0.52; Result.Amp.ToneTreble := 0.64;
        Result.Amp.PowerAmpDrive := 0.22;
        Result.Amp.SupplySagAmount := 0.18;
        Result.Amp.TransformerHysteresis := 0.20;
        Result.Amp.PresenceAmount := 0.52;
        Result.Amp.MasterLevel := 0.92;

        Result.Speaker.Enabled := True;
        Result.Speaker.Kind := ckOpen1x12Jensen;
        Result.Speaker.MotorNonlinearity := 0.18;
        Result.Speaker.ConeBreakupMix := 0.35;
        Result.Speaker.CabinetCutoffHz := 4650.0;
        Result.Speaker.MicOnAxisMix := 0.62;
        Result.Speaker.MicOffAxisMix := 0.38;
        Result.Speaker.MicStereoWidth := 0.42;
        Result.Speaker.AcousticFeedbackGain := 0.04;
        Result.Speaker.AcousticFeedbackDelayMs := 3.4;
      end;

    pikElectricGuitarCrunch:
      begin
        Result.Caption := 'Physical Les Paul Crunch Rhythm Guitar';
        { A low wound string already loses treble faster than a plain
          string at the same frequency. Keep the upper partials alive
          during a hold. The left hand damps the actual gaps. }
        InitElectricGuitarStrings(Result.Strings, 0.62865, 1.12, 0.00029);
        Result.Fretboard := DefaultFretboard(True, 22, 0.52, 1.80);
        Result.Body.Enabled := True;
        Result.Body.Kind := bkSolidMahogany;
        Result.Body.LengthM := 0.44; Result.Body.WidthM := 0.33; Result.Body.ThicknessM := 0.052;
        Result.Body.ELongPa := 11.2e9; Result.Body.ETransPa := 1.35e9; Result.Body.GxyPa := 1.05e9;
        Result.Body.NuLR := 0.34; Result.Body.DensityKgM3 := 580.0;
        Result.Body.BracingAsymmetry := 0.12;
        Result.Body.BridgeXRatio := 0.25; Result.Body.BridgeYRatio := 0.50;
        Result.Body.BridgeAdmittanceScale := 0.036;
        Result.Body.ModeCount := ModeCountForQuality(AQuality, 96);
        Result.Body.DampingScale := 1.35;
        Result.Body.RadiationGain := 0.0003;
        Result.Body.MicStereoSpread := 0.35;

        Result.Pickup.Enabled := True;
        Result.Pickup.Kind := pkHumbuckerPAF;
        Result.Pickup.PositionFromBridgeM := 0.046; { Bridge PAF humbucker }
        Result.Pickup.SecondPositionFromBridgeM := 0.152;
        Result.Pickup.SecondPickupMix := 0.06;
        Result.Pickup.CoilSpacingM := 0.0190;
        Result.Pickup.ApertureWidthM := 0.0068;
        Result.Pickup.StringHeightM := 0.0022;
        Result.Pickup.FluxExponent := 2.15;
        Result.Pickup.MagneticPullGain := 0.22;
        Result.Pickup.InductanceH := 4.85;
        Result.Pickup.CapacitanceF := 130e-12;
        Result.Pickup.ResistanceOhm := 8600.0;
        Result.Pickup.LoadResistanceOhm := 500000.0;
        Result.Pickup.CableCapacitanceF := 520e-12;
        Result.Pickup.ToneRollOff01 := 0.05;
        Result.Pickup.OutputGain := 1.24;

        Result.Amp.Enabled := True;
        Result.Amp.PreampStages := 3;
        Result.Amp.InputGainDb := 6.0;
        Result.Amp.BrightBypassGain := 1.85;
        Result.Amp.FuzzPedalAmount := 0.06;
        Result.Amp.FuzzAsymmetry := 0.32;
        Result.Amp.CathodeBiasShift := 0.52;
        Result.Amp.CathodeTimeMs := 52.0;
        Result.Amp.ToneBass := 0.52; Result.Amp.ToneMid := 0.20; Result.Amp.ToneTreble := 0.74;
        Result.Amp.PowerAmpDrive := 0.34;
        Result.Amp.SupplySagAmount := 0.36;
        Result.Amp.TransformerHysteresis := 0.38;
        Result.Amp.PresenceAmount := 0.58;
        Result.Amp.MasterLevel := 0.90;

        Result.Speaker.Enabled := True;
        Result.Speaker.Kind := ckClosed4x12Greenback;
        Result.Speaker.MotorNonlinearity := 0.36;
        Result.Speaker.ConeBreakupMix := 0.60;
        Result.Speaker.CabinetCutoffHz := 3100.0;
        Result.Speaker.MicOnAxisMix := 0.58;
        Result.Speaker.MicOffAxisMix := 0.42;
        Result.Speaker.MicStereoWidth := 0.52;
        Result.Speaker.AcousticFeedbackGain := 0.06;
        Result.Speaker.AcousticFeedbackDelayMs := 2.8;
      end;

    pikElectricGuitarFuzz:
      begin
        Result.Caption := 'Physical Neck-Humbucker Stoner/Tube Fuzz Lead Guitar';
        InitElectricGuitarStrings(Result.Strings, 0.62865, 0.90, 0.00022);
        Result.Fretboard := DefaultFretboard(True, 22, 0.55, 1.85);
        Result.Body.Enabled := True;
        Result.Body.Kind := bkSolidMahogany;
        Result.Body.LengthM := 0.44; Result.Body.WidthM := 0.33; Result.Body.ThicknessM := 0.055;
        Result.Body.ELongPa := 11.2e9; Result.Body.ETransPa := 1.35e9; Result.Body.GxyPa := 1.05e9;
        Result.Body.NuLR := 0.34; Result.Body.DensityKgM3 := 600.0;
        Result.Body.BracingAsymmetry := 0.12;
        Result.Body.BridgeXRatio := 0.25; Result.Body.BridgeYRatio := 0.50;
        Result.Body.BridgeAdmittanceScale := 0.032;
        Result.Body.ModeCount := ModeCountForQuality(AQuality, 96);
        Result.Body.DampingScale := 1.25;
        Result.Body.RadiationGain := 0.0002;
        Result.Body.MicStereoSpread := 0.35;

        Result.Pickup.Enabled := True;
        Result.Pickup.Kind := pkHumbuckerPAF;
        Result.Pickup.PositionFromBridgeM := 0.148; { Warm singing neck humbucker }
        Result.Pickup.SecondPositionFromBridgeM := 0.048;
        Result.Pickup.SecondPickupMix := 0.68;
        Result.Pickup.CoilSpacingM := 0.0195;
        Result.Pickup.ApertureWidthM := 0.0072;
        Result.Pickup.StringHeightM := 0.0020;
        Result.Pickup.FluxExponent := 2.20;
        Result.Pickup.MagneticPullGain := 0.24;
        Result.Pickup.InductanceH := 5.65;
        Result.Pickup.CapacitanceF := 145e-12;
        Result.Pickup.ResistanceOhm := 9400.0;
        Result.Pickup.LoadResistanceOhm := 500000.0;
        Result.Pickup.CableCapacitanceF := 580e-12;
        Result.Pickup.ToneRollOff01 := 0.08; { Open humbucker harmonic clarity }
        Result.Pickup.OutputGain := 1.28;

        Result.Amp.Enabled := True;
        Result.Amp.PreampStages := 3;
        Result.Amp.InputGainDb := 7.0;
        Result.Amp.BrightBypassGain := 1.55;
        Result.OutputTrimGain := 1.18;
        Result.Amp.FuzzInputOhm := 56000.0;
        Result.Amp.FuzzPedalAmount := 0.32;
        Result.Amp.PickDynamics := 1.0;
        Result.Amp.FuzzAsymmetry := 0.40;
        Result.Amp.CathodeBiasShift := 0.60;
        Result.Amp.CathodeTimeMs := 58.0;
        Result.Amp.ToneBass := 0.54; Result.Amp.ToneMid := 0.32; Result.Amp.ToneTreble := 0.76;
        Result.Amp.PowerAmpDrive := 0.38;
        Result.Amp.SupplySagAmount := 0.42;
        Result.Amp.TransformerHysteresis := 0.40;
        Result.Amp.PresenceAmount := 0.60;
        Result.Amp.MasterLevel := 0.88;

        Result.Speaker.Enabled := True;
        Result.Speaker.Kind := ckClosed4x12Greenback;
        Result.Speaker.MotorNonlinearity := 0.38;
        Result.Speaker.ConeBreakupMix := 0.62;
        Result.Speaker.CabinetCutoffHz := 2900.0;
        Result.Speaker.MicOnAxisMix := 0.54;
        Result.Speaker.MicOffAxisMix := 0.46;
        Result.Speaker.MicStereoWidth := 0.56;
        Result.Speaker.AcousticFeedbackGain := 0.12; { Subtle warm sustain bloom, zero comb-wobble }
        Result.Speaker.AcousticFeedbackDelayMs := 2.4;
      end;

    pikHollowbodyJazzGuitar:
      begin
        Result.Caption := 'Physical Archtop Hollowbody Jazz Guitar';
        InitElectricGuitarStrings(Result.Strings, 0.62865, 0.48, 0.00024);
        Result.Fretboard := DefaultFretboard(True, 20, 0.55, 1.90);
        Result.Body.Enabled := True;
        Result.Body.Kind := bkArchtopJazz;
        Result.Body.LengthM := 0.51; Result.Body.WidthM := 0.41; Result.Body.ThicknessM := 0.0042;
        Result.Body.ELongPa := 11.5e9; Result.Body.ETransPa := 0.85e9; Result.Body.GxyPa := 0.75e9;
        Result.Body.NuLR := 0.37; Result.Body.DensityKgM3 := 430.0;
        Result.Body.BracingAsymmetry := 0.22;
        Result.Body.CavityVolumeM3 := 0.014; Result.Body.SoundholeRadiusM := 0.042;
        Result.Body.CavityCoupling := 0.42;
        Result.Body.BridgeXRatio := 0.32; Result.Body.BridgeYRatio := 0.50;
        Result.Body.BridgeAdmittanceScale := 0.22;
        Result.Body.ModeCount := ModeCountForQuality(AQuality, 160);
        Result.Body.DampingScale := 1.15;
        Result.Body.RadiationGain := 0.008;
        Result.Body.MicStereoSpread := 0.45;

        Result.Pickup.Enabled := True;
        Result.Pickup.Kind := pkHumbuckerPAF;
        Result.Pickup.PositionFromBridgeM := 0.165;
        Result.Pickup.CoilSpacingM := 0.019;
        Result.Pickup.ApertureWidthM := 0.0074;
        Result.Pickup.StringHeightM := 0.0028;
        Result.Pickup.FluxExponent := 2.0;
        Result.Pickup.MagneticPullGain := 0.14;
        Result.Pickup.InductanceH := 5.2;
        Result.Pickup.CapacitanceF := 140e-12;
        Result.Pickup.ResistanceOhm := 8200.0;
        Result.Pickup.LoadResistanceOhm := 300000.0;
        Result.Pickup.CableCapacitanceF := 560e-12;
        Result.Pickup.ToneRollOff01 := 0.42;
        Result.Pickup.OutputGain := 1.05;

        Result.Amp.Enabled := True;
        Result.Amp.PreampStages := 2;
        Result.Amp.InputGainDb := 4.0;
        Result.Amp.CathodeBiasShift := 0.20;
        Result.Amp.CathodeTimeMs := 48.0;
        Result.Amp.ToneBass := 0.58; Result.Amp.ToneMid := 0.56; Result.Amp.ToneTreble := 0.44;
        Result.Amp.PowerAmpDrive := 0.18;
        Result.Amp.SupplySagAmount := 0.14;
        Result.Amp.TransformerHysteresis := 0.22;
        Result.Amp.PresenceAmount := 0.30;
        Result.Amp.MasterLevel := 0.94;

        Result.Speaker.Enabled := True;
        Result.Speaker.Kind := ckJazz1x12Clean;
        Result.Speaker.MotorNonlinearity := 0.14;
        Result.Speaker.ConeBreakupMix := 0.22;
        Result.Speaker.CabinetCutoffHz := 3400.0;
        Result.Speaker.MicOnAxisMix := 0.45;
        Result.Speaker.MicOffAxisMix := 0.55;
        Result.Speaker.MicStereoWidth := 0.45;
        Result.Speaker.AcousticFeedbackGain := 0.06;
        Result.Speaker.AcousticFeedbackDelayMs := 3.6;
      end;

    pikElectricBassPicked, pikElectricBassFingered, pikElectricBassSlap:
      begin
        if AKind = pikElectricBassPicked then
          Result.Caption := 'Physical Picked Rock Electric Bass'
        else if AKind = pikElectricBassSlap then
          Result.Caption := 'Physical Slap & Pop Electric Bass'
        else
          Result.Caption := 'Physical Fingered P-Bass Electric Bass';
        if AKind = pikElectricBassFingered then
          InitElectricBassStrings(Result.Strings, 0.8636, 0.44, 0.00022)
        else if AKind = pikElectricBassPicked then
          InitElectricBassStrings(Result.Strings, 0.8636, 0.94, 0.0016)
        else
          InitElectricBassStrings(Result.Strings, 0.8636, 0.38, 0.00013);
        if AKind = pikElectricBassSlap then
          Result.Fretboard := DefaultFretboard(True, 21, 0.65, 2.05) { Lower action for authentic fret clank! }
        else
          Result.Fretboard := DefaultFretboard(True, 21, 0.80, 2.45);
        Result.Body.Enabled := True;
        Result.Body.Kind := bkSolidAlder;
        Result.Body.LengthM := 0.50; Result.Body.WidthM := 0.35; Result.Body.ThicknessM := 0.046;
        Result.Body.ELongPa := 10.2e9; Result.Body.ETransPa := 1.2e9; Result.Body.GxyPa := 0.9e9;
        Result.Body.NuLR := 0.35; Result.Body.DensityKgM3 := 490.0;
        Result.Body.BracingAsymmetry := 0.10;
        Result.Body.BridgeXRatio := 0.22; Result.Body.BridgeYRatio := 0.50;
        Result.Body.BridgeAdmittanceScale := 0.038;
        Result.Body.ModeCount := ModeCountForQuality(AQuality, 72);
        Result.Body.DampingScale := 1.40;
        Result.Body.RadiationGain := 0.0002;
        Result.Body.MicStereoSpread := 0.20;

        Result.Pickup.Enabled := True;
        if AKind = pikElectricBassSlap then
        begin
          Result.Pickup.Kind := pkJazzBassDual;
          Result.Pickup.PositionFromBridgeM := 0.068;
          Result.Pickup.SecondPositionFromBridgeM := 0.155;
          Result.Pickup.SecondPickupMix := 0.52;
        end
        else
        begin
          Result.Pickup.Kind := pkSplitPBass;
          Result.Pickup.PositionFromBridgeM := 0.145;
          Result.Pickup.SecondPositionFromBridgeM := 0.068;
          if AKind = pikElectricBassPicked then
            Result.Pickup.SecondPickupMix := 0.30
          else
            Result.Pickup.SecondPickupMix := 0.10;
        end;
        Result.Pickup.CoilSpacingM := 0.016;
        Result.Pickup.ApertureWidthM := 0.0085;
        Result.Pickup.StringHeightM := 0.0032;
        Result.Pickup.FluxExponent := 2.05;
        Result.Pickup.MagneticPullGain := 0.18;
        Result.Pickup.InductanceH := 6.4;
        Result.Pickup.CapacitanceF := 135e-12;
        Result.Pickup.ResistanceOhm := 10800.0;
        Result.Pickup.LoadResistanceOhm := 250000.0;
        Result.Pickup.CableCapacitanceF := 520e-12;
        if AKind = pikElectricBassFingered then Result.Pickup.ToneRollOff01 := 0.24
        else if AKind = pikElectricBassPicked then Result.Pickup.ToneRollOff01 := 0.08
        else Result.Pickup.ToneRollOff01 := 0.03;
        Result.Pickup.OutputGain := 1.25;

        Result.Amp.Enabled := True;
        Result.Amp.PreampStages := 2;
        if AKind = pikElectricBassPicked then
        begin
          Result.DirectLowMix := 0.46;
          Result.Amp.InputGainDb := 8.5;
          Result.Amp.FuzzPedalAmount := 0.16;
          Result.Amp.PowerAmpDrive := 0.48;
          Result.Amp.SupplySagAmount := 0.34;
          Result.Amp.TransformerHysteresis := 0.44;
        end
        else if AKind = pikElectricBassFingered then
        begin
          { Clean silky Motown / warm studio fingered P-Bass (zero unintended grit!) }
          Result.Amp.InputGainDb := 2.0;
          Result.Amp.FuzzPedalAmount := 0.0;
          Result.Amp.PowerAmpDrive := 0.10;
          Result.Amp.SupplySagAmount := 0.12;
          Result.Amp.TransformerHysteresis := 0.16;
        end
        else
        begin
          Result.Amp.InputGainDb := 6.0;
          Result.Amp.FuzzPedalAmount := 0.0;
          Result.Amp.PowerAmpDrive := 0.22;
          Result.Amp.SupplySagAmount := 0.18;
          Result.Amp.TransformerHysteresis := 0.24;
        end;
        Result.Amp.FuzzAsymmetry := 0.26;
        Result.Amp.CathodeBiasShift := 0.36;
        Result.Amp.CathodeTimeMs := 65.0;
        Result.Amp.ToneBass := 0.60; Result.Amp.ToneMid := 0.58; Result.Amp.ToneTreble := 0.62;
        Result.Amp.PresenceAmount := 0.52;
        Result.Amp.MasterLevel := 1.05;

        Result.Speaker.Enabled := True;
        Result.Speaker.Kind := ckBass8x10Ampeg;
        Result.Speaker.MotorNonlinearity := 0.28;
        Result.Speaker.ConeBreakupMix := 0.48;
        if AKind = pikElectricBassSlap then Result.Speaker.CabinetCutoffHz := 4500.0
        else if AKind = pikElectricBassPicked then Result.Speaker.CabinetCutoffHz := 3400.0
        else Result.Speaker.CabinetCutoffHz := 2600.0;
        Result.Speaker.MicOnAxisMix := 0.68;
        Result.Speaker.MicOffAxisMix := 0.32;
        Result.Speaker.MicStereoWidth := 0.18;
        Result.Speaker.AcousticFeedbackGain := 0.04;
        Result.Speaker.AcousticFeedbackDelayMs := 3.2;
      end;

    pikAcousticSteelGuitar:
      begin
        Result.Caption := 'Physical Dreadnought Steel-String Acoustic Guitar';
        { Phosphor bronze 12-53 acoustic set }
        SetLength(Result.Strings, 6);
        Result.Strings[0] := MakeStringSpec(40, 0.648, 0.46, 1.35, CBronzeWoundDensityKgM3,
          CSteelYoungsPa, CSteelShearPa, 0.48, 0.00018, 0.44, False, False, -1, 0.0, 20);
        Result.Strings[1] := MakeStringSpec(45, 0.648, 0.41, 1.07, CBronzeWoundDensityKgM3,
          CSteelYoungsPa, CSteelShearPa, 0.50, 0.00017, 0.34, False, False, -1, 0.0, 20);
        Result.Strings[2] := MakeStringSpec(50, 0.648, 0.38, 0.81, CBronzeWoundDensityKgM3,
          CSteelYoungsPa, CSteelShearPa, 0.52, 0.00016, 0.24, False, False, -1, 0.0, 20);
        Result.Strings[3] := MakeStringSpec(55, 0.648, 0.33, 0.61, CBronzeWoundDensityKgM3,
          CSteelYoungsPa, CSteelShearPa, 0.56, 0.00015, 0.16, False, False, -1, 0.0, 20);
        Result.Strings[4] := MakeStringSpec(59, 0.648, 0.41, 0.41, CSteelDensityKgM3,
          CSteelYoungsPa, CSteelShearPa, 0.60, 0.00013, 0.0, False, False, -1, 0.0, 20);
        Result.Strings[5] := MakeStringSpec(64, 0.648, 0.305, 0.305, CSteelDensityKgM3,
          CSteelYoungsPa, CSteelShearPa, 0.64, 0.00012, 0.0, False, False, -1, 0.0, 20);
        Result.Fretboard := DefaultFretboard(True, 20, 0.55, 2.15);

        Result.Body.Enabled := True;
        Result.Body.Kind := bkDreadnoughtSpruce;
        Result.Body.LengthM := 0.505; Result.Body.WidthM := 0.398; Result.Body.ThicknessM := 0.0029;
        Result.Body.ELongPa := 13.5e9; Result.Body.ETransPa := 0.88e9; Result.Body.GxyPa := 0.78e9;
        Result.Body.NuLR := 0.38; Result.Body.DensityKgM3 := 415.0;
        Result.Body.BracingAsymmetry := 0.24; { X-bracing }
        Result.Body.CavityVolumeM3 := 0.0178; { ~17.8 L dreadnought -> A0 ~98 Hz }
        Result.Body.SoundholeRadiusM := 0.050;
        Result.Body.CavityCoupling := 0.62;
        Result.Body.BridgeXRatio := 0.30; Result.Body.BridgeYRatio := 0.50;
        Result.Body.BridgeAdmittanceScale := 0.46;
        Result.Body.ModeCount := ModeCountForQuality(AQuality, 224);
        Result.Body.DampingScale := 1.00;
        Result.Body.RadiationGain := 1.35;
        Result.Body.MicStereoSpread := 0.62;
      end;

    pikClassicalNylonGuitar:
      begin
        Result.Caption := 'Physical Concert Classical Nylon Guitar';
        SetLength(Result.Strings, 6);
        Result.Strings[0] := MakeStringSpec(40, 0.650, 0.62, 1.12, 3950.0,
          CNylonYoungsPa, CNylonShearPa, 0.68, 0.00145, 0.32, False, False, -1, 0.0, 19);
        Result.Strings[1] := MakeStringSpec(45, 0.650, 0.58, 0.91, 3750.0,
          CNylonYoungsPa, CNylonShearPa, 0.72, 0.00138, 0.25, False, False, -1, 0.0, 19);
        Result.Strings[2] := MakeStringSpec(50, 0.650, 0.54, 0.76, 3550.0,
          CNylonYoungsPa, CNylonShearPa, 0.76, 0.00130, 0.19, False, False, -1, 0.0, 19);
        Result.Strings[3] := MakeStringSpec(55, 0.650, 1.02, 1.02, CNylonDensityKgM3,
          CNylonYoungsPa, CNylonShearPa, 0.82, 0.00155, 0.0, False, False, -1, 0.0, 19);
        Result.Strings[4] := MakeStringSpec(59, 0.650, 0.82, 0.82, CNylonDensityKgM3,
          CNylonYoungsPa, CNylonShearPa, 0.86, 0.00145, 0.0, False, False, -1, 0.0, 19);
        Result.Strings[5] := MakeStringSpec(64, 0.650, 0.71, 0.71, CNylonDensityKgM3,
          CNylonYoungsPa, CNylonShearPa, 0.92, 0.00135, 0.0, False, False, -1, 0.0, 19);
        Result.Fretboard := DefaultFretboard(True, 19, 0.75, 2.85);

        Result.Body.Enabled := True;
        Result.Body.Kind := bkClassicalCedar;
        Result.Body.LengthM := 0.485; Result.Body.WidthM := 0.368; Result.Body.ThicknessM := 0.0024;
        Result.Body.ELongPa := 10.6e9; Result.Body.ETransPa := 0.74e9; Result.Body.GxyPa := 0.68e9;
        Result.Body.NuLR := 0.38; Result.Body.DensityKgM3 := 370.0;
        Result.Body.BracingAsymmetry := 0.18; { Torres fan bracing }
        Result.Body.CavityVolumeM3 := 0.0148;
        Result.Body.SoundholeRadiusM := 0.043;
        Result.Body.CavityCoupling := 0.66;
        Result.Body.BridgeXRatio := 0.29; Result.Body.BridgeYRatio := 0.50;
        Result.Body.BridgeAdmittanceScale := 0.52;
        Result.Body.ModeCount := ModeCountForQuality(AQuality, 224);
        Result.Body.DampingScale := 1.08;
        Result.Body.RadiationGain := 1.40;
        Result.Body.MicStereoSpread := 0.58;
      end;

    pikUprightBass, pikGuitarron:
      begin
        if AKind = pikGuitarron then
          Result.Caption := 'Physical Mariachi Guitarron Acoustic Bass'
        else
          Result.Caption := 'Physical Acoustic Upright Double Bass';
        SetLength(Result.Strings, 4);
        LLen := 1.05;
        if AKind = pikGuitarron then LLen := 0.72;
        Result.Strings[0] := MakeStringSpec(28, LLen, 1.35, 2.85, 3400.0,
          CGutYoungsPa, CGutShearPa, 0.72, 0.00165, 0.48, True, False, -1, 0.0, 19);
        Result.Strings[1] := MakeStringSpec(33, LLen, 1.18, 2.35, 3100.0,
          CGutYoungsPa, CGutShearPa, 0.76, 0.00155, 0.38, True, False, -1, 0.0, 19);
        Result.Strings[2] := MakeStringSpec(38, LLen, 1.05, 1.95, 2800.0,
          CGutYoungsPa, CGutShearPa, 0.80, 0.00145, 0.30, True, False, -1, 0.0, 19);
        Result.Strings[3] := MakeStringSpec(43, LLen, 0.92, 1.60, 2600.0,
          CGutYoungsPa, CGutShearPa, 0.86, 0.00138, 0.24, True, False, -1, 0.0, 19);
        Result.Fretboard := DefaultFretboard(False, 0, 1.80, 6.20);

        Result.Body.Enabled := True;
        Result.Body.Kind := bkContrabassSpruce;
        Result.Body.LengthM := 1.10; Result.Body.WidthM := 0.66; Result.Body.ThicknessM := 0.0062;
        Result.Body.ELongPa := 13.0e9; Result.Body.ETransPa := 0.85e9; Result.Body.GxyPa := 0.75e9;
        Result.Body.NuLR := 0.38; Result.Body.DensityKgM3 := 420.0;
        Result.Body.BracingAsymmetry := 0.28;
        Result.Body.CavityVolumeM3 := 0.105; { Large contrabass air box -> A0 ~62 Hz }
        Result.Body.SoundholeRadiusM := 0.072;
        Result.Body.CavityCoupling := 0.68;
        Result.Body.BridgeXRatio := 0.44; Result.Body.BridgeYRatio := 0.50;
        Result.Body.BridgeAdmittanceScale := 0.54;
        Result.Body.ModeCount := ModeCountForQuality(AQuality, 192);
        Result.Body.DampingScale := 1.12;
        Result.Body.RadiationGain := 1.48;
        Result.Body.MicStereoSpread := 0.40;
      end;

    pikConcertHarp, pikKora:
      begin
        if AKind = pikKora then
          Result.Caption := 'Physical West African Kora Harp-Lute'
        else
          Result.Caption := 'Physical Orchestral Concert Harp';
        { 16 resonant open-string bank covering wide harmonic span }
        SetLength(Result.Strings, 16);
        for I := 0 to 15 do
        begin
          LMidi := 36 + I * 3;
          LLen := 1.45 * Power(0.89, I);
          if AKind = pikKora then LLen := 0.72 * Power(0.92, I);
          Result.Strings[I] := MakeStringSpec(LMidi, LLen, 0.72 - 0.025 * I, 0.78 - 0.025 * I,
            CGutDensityKgM3, CGutYoungsPa, CGutShearPa,
            0.34 + 0.03 * I, 0.00095, 0.0, False, False, -1, 0.0, 2);
        end;
        Result.Fretboard := DefaultFretboard(False, 0, 5.0, 8.0);
        Result.Body.Enabled := True;
        Result.Body.Kind := bkHarpSoundboard;
        Result.Body.LengthM := 1.15; Result.Body.WidthM := 0.34; Result.Body.ThicknessM := 0.0036;
        Result.Body.ELongPa := 13.2e9; Result.Body.ETransPa := 0.85e9; Result.Body.GxyPa := 0.74e9;
        Result.Body.NuLR := 0.38; Result.Body.DensityKgM3 := 410.0;
        Result.Body.BracingAsymmetry := 0.20;
        Result.Body.CavityVolumeM3 := 0.028; Result.Body.SoundholeRadiusM := 0.065;
        Result.Body.CavityCoupling := 0.48;
        Result.Body.BridgeXRatio := 0.50; Result.Body.BridgeYRatio := 0.50;
        Result.Body.BridgeAdmittanceScale := 0.36;
        Result.Body.ModeCount := ModeCountForQuality(AQuality, 192);
        Result.Body.DampingScale := 0.92;
        Result.Body.RadiationGain := 1.32;
        Result.Body.MicStereoSpread := 0.72;
      end;

    pikBanjo:
      begin
        Result.Caption := 'Physical 5-String Resonator Bluegrass Banjo';
        SetLength(Result.Strings, 5);
        Result.Strings[0] := MakeStringSpec(67, 0.502, 0.24, 0.24, CSteelDensityKgM3, CSteelYoungsPa, CSteelShearPa, 0.85, 0.00050, 0.0, False, False, -1, 0.0, 17);
        Result.Strings[1] := MakeStringSpec(50, 0.667, 0.30, 0.56, CNickelWoundDensityKgM3, CSteelYoungsPa, CSteelShearPa, 0.78, 0.00055, 0.16, False, False, -1, 0.0, 22);
        Result.Strings[2] := MakeStringSpec(55, 0.667, 0.33, 0.33, CSteelDensityKgM3, CSteelYoungsPa, CSteelShearPa, 0.82, 0.00048, 0.0, False, False, -1, 0.0, 22);
        Result.Strings[3] := MakeStringSpec(59, 0.667, 0.28, 0.28, CSteelDensityKgM3, CSteelYoungsPa, CSteelShearPa, 0.86, 0.00045, 0.0, False, False, -1, 0.0, 22);
        Result.Strings[4] := MakeStringSpec(62, 0.667, 0.24, 0.24, CSteelDensityKgM3, CSteelYoungsPa, CSteelShearPa, 0.90, 0.00042, 0.0, False, False, -1, 0.0, 22);
        Result.Fretboard := DefaultFretboard(True, 22, 0.50, 1.85);
        Result.Body.Enabled := True;
        Result.Body.Kind := bkBanjoMembrane; { Tensioned mylar drum-head membrane bridge! }
        Result.Body.LengthM := 0.28; Result.Body.WidthM := 0.28; Result.Body.ThicknessM := 0.00035;
        Result.Body.ELongPa := 3.8e9; Result.Body.ETransPa := 3.8e9; Result.Body.GxyPa := 1.4e9;
        Result.Body.NuLR := 0.32; Result.Body.DensityKgM3 := 1380.0;
        Result.Body.BracingAsymmetry := 0.08;
        Result.Body.CavityVolumeM3 := 0.0055; Result.Body.SoundholeRadiusM := 0.048;
        Result.Body.CavityCoupling := 0.55;
        Result.Body.BridgeXRatio := 0.36; Result.Body.BridgeYRatio := 0.50;
        Result.Body.BridgeAdmittanceScale := 0.72; { Fast crisp energy transfer into head! }
        Result.Body.ModeCount := ModeCountForQuality(AQuality, 160);
        Result.Body.DampingScale := 1.35;
        Result.Body.RadiationGain := 1.45;
        Result.Body.MicStereoSpread := 0.44;
      end;

    pikMandolin, pikCharango, pikCuatro, pikAppalachianDulcimer:
      begin
        { Double-course detuned steel/nylon folk chordophones }
        if AKind = pikMandolin then Result.Caption := 'Physical Double-Course Mandolin'
        else if AKind = pikCharango then Result.Caption := 'Physical Andean Charango'
        else if AKind = pikCuatro then Result.Caption := 'Physical Latin Folk Cuatro'
        else Result.Caption := 'Physical Appalachian Mountain Dulcimer';
        SetLength(Result.Strings, 8);
        { 4 double courses: G3(55), D4(62), A4(69), E5(76) with authentic +/-2.8 cent shimmer }
        Result.Strings[0] := MakeStringSpec(55, 0.352, 0.34, 0.96, CBronzeWoundDensityKgM3, CSteelYoungsPa, CSteelShearPa, 0.78, 0.00062, 0.22, False, False, 0, -2.5, 20);
        Result.Strings[1] := MakeStringSpec(55, 0.352, 0.34, 0.96, CBronzeWoundDensityKgM3, CSteelYoungsPa, CSteelShearPa, 0.79, 0.00062, 0.22, False, False, 0,  2.5, 20);
        Result.Strings[2] := MakeStringSpec(62, 0.352, 0.30, 0.64, CBronzeWoundDensityKgM3, CSteelYoungsPa, CSteelShearPa, 0.82, 0.00056, 0.15, False, False, 1, -2.8, 20);
        Result.Strings[3] := MakeStringSpec(62, 0.352, 0.30, 0.64, CBronzeWoundDensityKgM3, CSteelYoungsPa, CSteelShearPa, 0.83, 0.00056, 0.15, False, False, 1,  2.8, 20);
        Result.Strings[4] := MakeStringSpec(69, 0.352, 0.38, 0.38, CSteelDensityKgM3, CSteelYoungsPa, CSteelShearPa, 0.86, 0.00048, 0.0, False, False, 2, -3.0, 20);
        Result.Strings[5] := MakeStringSpec(69, 0.352, 0.38, 0.38, CSteelDensityKgM3, CSteelYoungsPa, CSteelShearPa, 0.87, 0.00048, 0.0, False, False, 2,  3.0, 20);
        Result.Strings[6] := MakeStringSpec(76, 0.352, 0.28, 0.28, CSteelDensityKgM3, CSteelYoungsPa, CSteelShearPa, 0.92, 0.00045, 0.0, False, False, 3, -3.2, 20);
        Result.Strings[7] := MakeStringSpec(76, 0.352, 0.28, 0.28, CSteelDensityKgM3, CSteelYoungsPa, CSteelShearPa, 0.93, 0.00045, 0.0, False, False, 3,  3.2, 20);
        Result.Fretboard := DefaultFretboard(True, 20, 0.45, 1.50);
        Result.Body.Enabled := True;
        Result.Body.Kind := bkDreadnoughtSpruce;
        Result.Body.LengthM := 0.32; Result.Body.WidthM := 0.25; Result.Body.ThicknessM := 0.0026;
        Result.Body.ELongPa := 13.0e9; Result.Body.ETransPa := 0.90e9; Result.Body.GxyPa := 0.80e9;
        Result.Body.NuLR := 0.37; Result.Body.DensityKgM3 := 430.0;
        Result.Body.BracingAsymmetry := 0.22;
        Result.Body.CavityVolumeM3 := 0.0042; Result.Body.SoundholeRadiusM := 0.028;
        Result.Body.CavityCoupling := 0.56;
        Result.Body.BridgeXRatio := 0.34; Result.Body.BridgeYRatio := 0.50;
        Result.Body.BridgeAdmittanceScale := 0.48;
        Result.Body.ModeCount := ModeCountForQuality(AQuality, 160);
        Result.Body.DampingScale := 1.05;
        Result.Body.RadiationGain := 1.38;
        Result.Body.MicStereoSpread := 0.52;
      end;

    pikSitar, pikBiwa, pikShamisen, pikKoto, pikOud, pikBerimbau:
      begin
        if AKind = pikSitar then
        begin
          Result.Caption := 'Physical Indian Sitar (Jawari Bridge + Sympathetic Taraf)';
          { 4 main playing strings + 8 sympathetic taraf strings coupled via shared jawari bridge! }
          SetLength(Result.Strings, 12);
          Result.Strings[0] := MakeStringSpec(48, 0.89, 0.42, 0.42, CSteelDensityKgM3, CSteelYoungsPa, CSteelShearPa, 0.34, 0.00045, 0.0, False, False, -1, 0.0, 20);
          Result.Strings[1] := MakeStringSpec(55, 0.89, 0.34, 0.34, CSteelDensityKgM3, CSteelYoungsPa, CSteelShearPa, 0.36, 0.00042, 0.0, False, False, -1, 0.0, 20);
          Result.Strings[2] := MakeStringSpec(60, 0.89, 0.28, 0.28, CSteelDensityKgM3, CSteelYoungsPa, CSteelShearPa, 0.38, 0.00040, 0.0, False, False, -1, 0.0, 20);
          Result.Strings[3] := MakeStringSpec(67, 0.89, 0.24, 0.24, CSteelDensityKgM3, CSteelYoungsPa, CSteelShearPa, 0.40, 0.00038, 0.0, False, False, -1, 0.0, 20);
          { 8 sympathetic taraf strings tuned to resonant modal scale degrees }
          for I := 0 to 7 do
            Result.Strings[4 + I] := MakeStringSpec(60 + I * 2, 0.62 - 0.03 * I, 0.21, 0.21,
              CSteelDensityKgM3, CSteelYoungsPa, CSteelShearPa, 0.24, 0.00032, 0.0, False, True, -1, 0.0, 0);
          Result.Fretboard := DefaultFretboard(True, 20, 1.20, 3.20);
          { Authentic parabolic Jawari curved bone bridge causing shimmering harmonic cascade! }
          Result.Fretboard.JawariLengthM := 0.022;
          Result.Fretboard.JawariSlope := 0.012;
          Result.Fretboard.JawariCurvature := 0.55;
          Result.Body.Kind := bkSitarGourd;
          Result.Body.LengthM := 0.42; Result.Body.WidthM := 0.38; Result.Body.ThicknessM := 0.0038;
          Result.Body.CavityVolumeM3 := 0.018; Result.Body.SoundholeRadiusM := 0.044;
        end
        else if (AKind = pikBiwa) or (AKind = pikShamisen) then
        begin
          if AKind = pikBiwa then Result.Caption := 'Physical Japanese Biwa (Sawari Bridge)'
          else Result.Caption := 'Physical Japanese Shamisen (Cat-Skin Membrane + Sawari)';
          SetLength(Result.Strings, 4);
          Result.Strings[0] := MakeStringSpec(48, 0.76, 0.95, 0.95, CSilkDensityKgM3, CSilkYoungsPa, 2.8e9, 0.55, 0.00110, 0.0, False, False, -1, 0.0, 14);
          Result.Strings[1] := MakeStringSpec(55, 0.76, 0.80, 0.80, CSilkDensityKgM3, CSilkYoungsPa, 2.8e9, 0.58, 0.00105, 0.0, False, False, -1, 0.0, 14);
          Result.Strings[2] := MakeStringSpec(60, 0.76, 0.68, 0.68, CSilkDensityKgM3, CSilkYoungsPa, 2.8e9, 0.62, 0.00098, 0.0, False, False, -1, 0.0, 14);
          Result.Strings[3] := MakeStringSpec(65, 0.76, 0.58, 0.58, CSilkDensityKgM3, CSilkYoungsPa, 2.8e9, 0.65, 0.00095, 0.0, False, False, -1, 0.0, 14);
          Result.Fretboard := DefaultFretboard(AKind = pikBiwa, 12, 1.40, 3.00);
          Result.Fretboard.JawariLengthM := 0.016; { Authentic Japanese sawari nut/bridge buzz }
          Result.Fretboard.JawariSlope := 0.015;
          Result.Fretboard.JawariCurvature := 0.70;
          Result.Body.Kind := bkShamisenSkin;
          Result.Body.LengthM := 0.24; Result.Body.WidthM := 0.22; Result.Body.ThicknessM := 0.00045;
          Result.Body.CavityVolumeM3 := 0.0048; Result.Body.SoundholeRadiusM := 0.030;
        end
        else if AKind = pikKoto then
        begin
          Result.Caption := 'Physical Japanese 13-String Koto';
          SetLength(Result.Strings, 13);
          for I := 0 to 12 do
            Result.Strings[I] := MakeStringSpec(50 + I * 2, 1.42, 0.88, 0.88,
              CSilkDensityKgM3, CSilkYoungsPa, 2.9e9, 0.36 + 0.02 * I, 0.00095, 0.0, False, False, -1, 0.0, 4);
          Result.Fretboard := DefaultFretboard(False, 0, 5.0, 8.0);
          Result.Body.Kind := bkKotoPaulownia;
          Result.Body.LengthM := 1.65; Result.Body.WidthM := 0.25; Result.Body.ThicknessM := 0.0080;
          Result.Body.CavityVolumeM3 := 0.022; Result.Body.SoundholeRadiusM := 0.055;
        end
        else
        begin
          if AKind = pikBerimbau then Result.Caption := 'Physical Afro-Brazilian Berimbau'
          else Result.Caption := 'Physical Arabic/Persian Fretless Oud';
          SetLength(Result.Strings, 5);
          Result.Strings[0] := MakeStringSpec(41, 0.60, 0.65, 1.05, 3400.0, CNylonYoungsPa, CNylonShearPa, 0.64, 0.00128, 0.28, False, False, -1, 0.0, 18);
          Result.Strings[1] := MakeStringSpec(45, 0.60, 0.58, 0.90, 3200.0, CNylonYoungsPa, CNylonShearPa, 0.68, 0.00120, 0.22, False, False, -1, 0.0, 18);
          Result.Strings[2] := MakeStringSpec(50, 0.60, 0.54, 0.78, 3000.0, CNylonYoungsPa, CNylonShearPa, 0.72, 0.00115, 0.18, False, False, -1, 0.0, 18);
          Result.Strings[3] := MakeStringSpec(55, 0.60, 0.92, 0.92, CNylonDensityKgM3, CNylonYoungsPa, CNylonShearPa, 0.76, 0.00135, 0.0, False, False, -1, 0.0, 18);
          Result.Strings[4] := MakeStringSpec(60, 0.60, 0.74, 0.74, CNylonDensityKgM3, CNylonYoungsPa, CNylonShearPa, 0.80, 0.00125, 0.0, False, False, -1, 0.0, 18);
          Result.Fretboard := DefaultFretboard(False, 0, 0.85, 2.40);
          Result.Body.Kind := bkOudBowl;
          Result.Body.LengthM := 0.49; Result.Body.WidthM := 0.36; Result.Body.ThicknessM := 0.0024;
          Result.Body.CavityVolumeM3 := 0.015; Result.Body.SoundholeRadiusM := 0.042;
        end;
        Result.Body.Enabled := True;
        Result.Body.ELongPa := 11.2e9; Result.Body.ETransPa := 0.82e9; Result.Body.GxyPa := 0.74e9;
        Result.Body.NuLR := 0.37; Result.Body.DensityKgM3 := 400.0;
        Result.Body.BracingAsymmetry := 0.24;
        Result.Body.CavityCoupling := 0.60;
        Result.Body.BridgeXRatio := 0.30; Result.Body.BridgeYRatio := 0.50;
        Result.Body.BridgeAdmittanceScale := 0.52;
        Result.Body.ModeCount := ModeCountForQuality(AQuality, 192);
        Result.Body.DampingScale := 1.02;
        Result.Body.RadiationGain := 3.20;
        Result.Body.MicStereoSpread := 0.56;
      end;

    pikSoloViolin, pikFolkFiddle, pikBowedViola, pikSoloCello,
    pikBowedContrabass, pikBowedEnsemble, pikPizzicatoEnsemble:
      begin
        if AKind = pikPizzicatoEnsemble then
          Result.ExciterFamily := pefPlucked
        else
          Result.ExciterFamily := pefBowed;

        if AKind in [pikSoloCello, pikBowedContrabass] then
        begin
          if AKind = pikBowedContrabass then
          begin
            Result.Caption := 'Physical Bowed Orchestral Contrabass';
            LLen := 1.05;
            SetLength(Result.Strings, 4);
            Result.Strings[0] := MakeStringSpec(28, LLen, 1.30, 2.75, 4200.0, CSteelYoungsPa * 0.45, CSteelShearPa * 0.40, 0.48, 0.00092, 0.45, True, False, -1, 0.0, 24);
            Result.Strings[1] := MakeStringSpec(33, LLen, 1.12, 2.25, 3900.0, CSteelYoungsPa * 0.45, CSteelShearPa * 0.40, 0.52, 0.00086, 0.36, True, False, -1, 0.0, 24);
            Result.Strings[2] := MakeStringSpec(38, LLen, 0.96, 1.85, 3600.0, CSteelYoungsPa * 0.45, CSteelShearPa * 0.40, 0.56, 0.00082, 0.28, True, False, -1, 0.0, 24);
            Result.Strings[3] := MakeStringSpec(43, LLen, 0.84, 1.50, 3400.0, CSteelYoungsPa * 0.45, CSteelShearPa * 0.40, 0.60, 0.00078, 0.22, True, False, -1, 0.0, 24);
            Result.Body.Kind := bkContrabassSpruce;
            Result.Body.LengthM := 1.10; Result.Body.WidthM := 0.65; Result.Body.ThicknessM := 0.0060;
            Result.Body.CavityVolumeM3 := 0.100; Result.Body.SoundholeRadiusM := 0.068;
          end
          else
          begin
            Result.Caption := 'Physical Bowed Concert Cello';
            LLen := 0.695;
            SetLength(Result.Strings, 4);
            Result.Strings[0] := MakeStringSpec(36, LLen, 0.68, 1.72, 4600.0, CSteelYoungsPa * 0.65, CSteelShearPa * 0.55, 0.46, 0.00082, 0.34, True, False, -1, 0.0, 24);
            Result.Strings[1] := MakeStringSpec(43, LLen, 0.56, 1.38, 4300.0, CSteelYoungsPa * 0.65, CSteelShearPa * 0.55, 0.50, 0.00076, 0.26, True, False, -1, 0.0, 24);
            Result.Strings[2] := MakeStringSpec(50, LLen, 0.46, 1.05, 4100.0, CSteelYoungsPa * 0.65, CSteelShearPa * 0.55, 0.54, 0.00070, 0.19, True, False, -1, 0.0, 24);
            Result.Strings[3] := MakeStringSpec(57, LLen, 0.38, 0.78, 3900.0, CSteelYoungsPa * 0.70, CSteelShearPa * 0.60, 0.58, 0.00065, 0.14, True, False, -1, 0.0, 24);
            Result.Body.Kind := bkCelloSpruceMaple;
            Result.Body.LengthM := 0.755; Result.Body.WidthM := 0.440; Result.Body.ThicknessM := 0.0044;
            Result.Body.CavityVolumeM3 := 0.0295; Result.Body.SoundholeRadiusM := 0.044;
          end;
          Result.Bow.DefaultForceN := 1.45;
          Result.Bow.DefaultVelocityMs := 0.24;
        end
        else
        begin
          if AKind = pikBowedViola then
          begin
            Result.Caption := 'Physical Bowed Concert Viola';
            LLen := 0.375;
            SetLength(Result.Strings, 4);
            Result.Strings[0] := MakeStringSpec(48, LLen, 0.46, 0.96, 4200.0, CSteelYoungsPa * 0.65, CSteelShearPa * 0.55, 0.54, 0.00070, 0.18, True, False, -1, 0.0, 24);
            Result.Strings[1] := MakeStringSpec(55, LLen, 0.38, 0.78, 3900.0, CSteelYoungsPa * 0.65, CSteelShearPa * 0.55, 0.58, 0.00066, 0.14, True, False, -1, 0.0, 24);
            Result.Strings[2] := MakeStringSpec(62, LLen, 0.32, 0.62, 3700.0, CSteelYoungsPa * 0.68, CSteelShearPa * 0.58, 0.62, 0.00062, 0.11, True, False, -1, 0.0, 24);
            Result.Strings[3] := MakeStringSpec(69, LLen, 0.26, 0.44, 5200.0, CSteelYoungsPa * 0.85, CSteelShearPa * 0.75, 0.66, 0.00058, 0.0, True, False, -1, 0.0, 24);
            Result.Body.Kind := bkViolaSpruceMaple;
            Result.Body.LengthM := 0.415; Result.Body.WidthM := 0.245; Result.Body.ThicknessM := 0.0030;
            Result.Body.CavityVolumeM3 := 0.0036; Result.Body.SoundholeRadiusM := 0.025;
          end
          else
          begin
            if AKind = pikFolkFiddle then Result.Caption := 'Physical Folk Fiddle'
            else if AKind = pikBowedEnsemble then Result.Caption := 'Physical Bowed Chamber String Section'
            else if AKind = pikPizzicatoEnsemble then Result.Caption := 'Physical Orchestral Pizzicato String Section'
            else Result.Caption := 'Physical Classical Solo Violin';
            LLen := 0.328;
            SetLength(Result.Strings, 4);
            { G3(55), D4(62), A4(69), E5(76) }
            Result.Strings[0] := MakeStringSpec(55, LLen, 0.36, 0.78, 4400.0, CSteelYoungsPa * 0.65, CSteelShearPa * 0.55, 0.58, 0.00068, 0.15, True, False, -1, 0.0, 24);
            Result.Strings[1] := MakeStringSpec(62, LLen, 0.31, 0.64, 3900.0, CSteelYoungsPa * 0.65, CSteelShearPa * 0.55, 0.62, 0.00064, 0.12, True, False, -1, 0.0, 24);
            Result.Strings[2] := MakeStringSpec(69, LLen, 0.27, 0.50, 3600.0, CSteelYoungsPa * 0.70, CSteelShearPa * 0.60, 0.66, 0.00060, 0.09, True, False, -1, 0.0, 24);
            Result.Strings[3] := MakeStringSpec(76, LLen, 0.26, 0.26, CSteelDensityKgM3, CSteelYoungsPa, CSteelShearPa, 0.72, 0.00054, 0.0, True, False, -1, 0.0, 24);
            Result.Body.Kind := bkViolinSpruceMaple;
            Result.Body.LengthM := 0.356; Result.Body.WidthM := 0.208; Result.Body.ThicknessM := 0.0027;
            Result.Body.CavityVolumeM3 := 0.00215; { Classic Stradivari A0 ~278 Hz }
            Result.Body.SoundholeRadiusM := 0.021;
          end;
          Result.Bow.DefaultForceN := 0.65;
          Result.Bow.DefaultVelocityMs := 0.28;
        end;

        if AKind in [pikBowedEnsemble, pikPizzicatoEnsemble] then
        begin
          Result.SectionPlayerCount := 4; { 4 distinct physically modeled instruments! }
          Result.SectionSpread := 0.74;
        end;

        Result.Fretboard := DefaultFretboard(False, 0, 1.20, 4.20);
        Result.Body.Enabled := True;
        Result.Body.ELongPa := 14.2e9; Result.Body.ETransPa := 0.92e9; Result.Body.GxyPa := 0.84e9;
        Result.Body.NuLR := 0.37; Result.Body.DensityKgM3 := 410.0;
        Result.Body.BracingAsymmetry := 0.34; { Bass-bar + soundpost strong asymmetry! }
        Result.Body.CavityCoupling := 0.70;
        Result.Body.BridgeXRatio := 0.45; Result.Body.BridgeYRatio := 0.50;
        Result.Body.BridgeAdmittanceScale := 0.50;
        Result.Body.ModeCount := ModeCountForQuality(AQuality, 224);
        Result.Body.DampingScale := 0.95;
        Result.Body.RadiationGain := 1.45;
        Result.Body.MicStereoSpread := 0.56;

        Result.Bow.Enabled := (Result.ExciterFamily = pefBowed);
        Result.Bow.BristleStiffness := 1.6e4;
        Result.Bow.BristleDamping := 1.2;
        Result.Bow.MuStatic := 1.20;
        Result.Bow.MuDynamic := 0.30;
        Result.Bow.StribeckVelocity := 0.24;
        Result.Bow.ThermalSensitivity := 0.34;
        Result.Bow.ThermalCoolingRate := 55.0;
        Result.Bow.RibbonWidthM := 0.0095;
        Result.Bow.DefaultBeta := 0.13;
        Result.Bow.DefaultForceN := 2.40;
        Result.Bow.DefaultVelocityMs := 0.34;
        if AKind = pikFolkFiddle then
        begin
          Result.Bow.DefaultBeta := 0.095;
          Result.Bow.RosinNoiseGain := 0.32;
        end
        else
          Result.Bow.RosinNoiseGain := 0.16;
      end;

    pikGrandPiano, pikUprightPiano, pikHarpsichord, pikClavinet:
      begin
        Result.ExciterFamily := pefHammered;
        if AKind = pikGrandPiano then Result.Caption := 'Physical Concert Grand Piano (Bi-Cord Soundboard)'
        else if AKind = pikUprightPiano then Result.Caption := 'Physical Felt Upright Piano'
        else if AKind = pikHarpsichord then Result.Caption := 'Physical Baroque Harpsichord (Quill)'
        else Result.Caption := 'Physical Hohner D6 Clavinet (Tangent + Dual Pickup)';

        { 16 pooled physical string pairs spanning bass-to-treble, retuned cleanly per voice
          or dedicated multi-course choirs coupled to a shared spruce soundboard! }
        SetLength(Result.Strings, 16);
        for I := 0 to 15 do
        begin
          LMidi := 36 + (I div 2) * 6;
          LLen := 1.75 * Power(0.84, I div 2);
          if AKind = pikUprightPiano then LLen := LLen * 0.78
          else if AKind = pikClavinet then LLen := 0.82 * Power(0.88, I div 2);
          Result.Strings[I] := MakeStringSpec(
            LMidi, LLen,
            0.62 - 0.032 * (I div 2),
            IfThen(I < 4, 1.35 - 0.12 * I, 0.62 - 0.032 * (I div 2)),
            IfThen(I < 4, CBronzeWoundDensityKgM3, CSteelDensityKgM3),
            CSteelYoungsPa, CSteelShearPa,
            0.26 + 0.025 * (I div 2), 0.00042,
            IfThen(I < 4, 0.32, 0.0), False, False, I div 2,
            IfThen((I mod 2) = 0, -1.6, 1.6), 12);
        end;
        Result.Fretboard := DefaultFretboard(False, 0, 5.0, 8.0);

        Result.Body.Enabled := True;
        Result.Body.Kind := bkPianoSoundboard;
        Result.Body.LengthM := 1.85; Result.Body.WidthM := 1.32; Result.Body.ThicknessM := 0.0085;
        Result.Body.ELongPa := 14.0e9; Result.Body.ETransPa := 0.95e9; Result.Body.GxyPa := 0.82e9;
        Result.Body.NuLR := 0.37; Result.Body.DensityKgM3 := 415.0;
        Result.Body.BracingAsymmetry := 0.26;
        Result.Body.CavityVolumeM3 := 0.0;
        Result.Body.BridgeXRatio := 0.42; Result.Body.BridgeYRatio := 0.48;
        Result.Body.BridgeAdmittanceScale := 0.34;
        Result.Body.ModeCount := ModeCountForQuality(AQuality, 240);
        Result.Body.DampingScale := 0.88;
        Result.Body.RadiationGain := 26.0; { Scaled to full 8.6 kg spruce concert grand soundboard mass }
        Result.Body.MicStereoSpread := 0.68;

        Result.Hammer.Enabled := True;
        Result.Hammer.IsQuill := (AKind = pikHarpsichord);
        Result.Hammer.IsTangent := (AKind = pikClavinet);
        Result.Hammer.MassKg := 0.011;
        if AKind = pikUprightPiano then
        begin
          Result.Hammer.Stiffness := 8.5e7;
          Result.Hammer.Exponent := 2.4;
          Result.Hammer.HysteresisDamping := 0.26;
        end
        else if AKind = pikHarpsichord then
        begin
          Result.Hammer.Stiffness := 1.2e8;
          Result.Hammer.Exponent := 1.8;
          Result.Hammer.HysteresisDamping := 0.10;
        end
        else
        begin
          Result.Hammer.Stiffness := 1.6e8;
          Result.Hammer.Exponent := 2.65;
          Result.Hammer.HysteresisDamping := 0.22;
        end;
        Result.Hammer.StrikeRatio := 0.125; { 1/8 strike point suppressing 7th/8th discordant partials }
        Result.Hammer.SustainPedal := (AKind in [pikGrandPiano, pikUprightPiano]);

        if AKind = pikClavinet then
        begin
          Result.Pickup.Enabled := True;
          Result.Pickup.Kind := pkClavinetDual;
          Result.Pickup.PositionFromBridgeM := 0.065;
          Result.Pickup.SecondPositionFromBridgeM := 0.135;
          Result.Pickup.SecondPickupMix := 0.45;
          Result.Pickup.ApertureWidthM := 0.0052;
          Result.Pickup.StringHeightM := 0.0022;
          Result.Pickup.FluxExponent := 2.1;
          Result.Pickup.MagneticPullGain := 0.14;
          Result.Pickup.InductanceH := 3.2;
          Result.Pickup.CapacitanceF := 120e-12;
          Result.Pickup.ResistanceOhm := 7200.0;
          Result.Pickup.LoadResistanceOhm := 330000.0;
          Result.Pickup.CableCapacitanceF := 460e-12;
          Result.Pickup.OutputGain := 1.15;
          Result.Body.RadiationGain := 0.003;
        end;
      end;
  end;
end;

procedure AdaptPhysicalRigProfile(var AProfile: TPhysicalRigProfile;
  const ABrightness01, AGuitarFuzz01, AHarmonicGrit01, ASubWeight01,
  AAttackSharp01, ASpaceTail01, AStereoWidth01, ADynamicRange01: Double);
var
  LB, LFuzz, LGrit, LSub, LAtt, LSpace, LWidth, LDyn: Double;
  I: Integer;
begin
  { Universal continuous acoustic-to-physical adaptation (ZERO genre branches).
    Smoothly tunes physical damping, pickup tone/height, tube amp bias/drive,
    speaker cutoff/feedback, and acoustic wood damping from measured audio physics. }
  LB := Clamp01(ABrightness01);
  LFuzz := Clamp01(AGuitarFuzz01);
  LGrit := Clamp01(AHarmonicGrit01);
  LSub := Clamp01(ASubWeight01);
  LAtt := Clamp01(AAttackSharp01);
  LSpace := Clamp01(ASpaceTail01);
  LWidth := Clamp01(AStereoWidth01);
  { The mix describes the space available. Player count is an explicit choice. }
  if IsPhysicalElectricGuitar(AProfile.Kind) then
    AProfile.SectionSpread := LWidth;
  LDyn := Clamp01(ADynamicRange01);

  { String viscoelastic damping scales inversely with measured brightness & space tail }
  for I := 0 to High(AProfile.Strings) do
  begin
    AProfile.Strings[I].Sigma1 := AProfile.Strings[I].Sigma1 * LerpD(1.38, 0.72, LB);
    AProfile.Strings[I].Sigma0 := AProfile.Strings[I].Sigma0 * LerpD(1.18, 0.80, LSpace);
  end;

  if AProfile.Pickup.Enabled then
  begin
    { Keep pickup resonance open and articulate; never smother rock pickups just because
      the full-band recording has heavy bass/kick weight! }
    AProfile.Pickup.ToneRollOff01 := Clamp01(LerpD(0.22, 0.02, LB) + 0.04 * LFuzz);
    AProfile.Pickup.StringHeightM := LerpD(0.0028, 0.0020, Max(LFuzz, LGrit));
  end;

  if AProfile.Amp.Enabled then
  begin
    if AProfile.Kind in [pikElectricBassFingered, pikElectricGuitarClean, pikHollowbodyJazzGuitar] then
      AProfile.Amp.InputGainDb := AProfile.Amp.InputGainDb + LerpD(-1.5, 1.5, LGrit)
    else
      AProfile.Amp.InputGainDb := AProfile.Amp.InputGainDb + LerpD(-2.5, 3.0, Max(LFuzz, LGrit));
    if AProfile.Kind = pikElectricGuitarCrunch then
    begin
      { Crunch guitar stays tube-amp crunch (light fuzz only), never wooly Big Muff mud! }
      AProfile.Amp.FuzzPedalAmount := Clamp01(LerpD(0.03, 0.18, Max(LFuzz * 0.7, LGrit * 0.85)));
      AProfile.Amp.SupplySagAmount := Clamp01(LerpD(0.24, 0.52, Max(LFuzz, 1.0 - LDyn)));
      AProfile.Amp.CathodeBiasShift := Clamp01(LerpD(0.38, 0.68, Max(LFuzz, LGrit)));
    end
    else if AProfile.Kind = pikElectricGuitarFuzz then
    begin
      AProfile.Amp.FuzzPedalAmount := Clamp01(LerpD(0.22, 0.50, Max(LFuzz, LGrit * 0.85)));
      AProfile.Amp.SupplySagAmount := Clamp01(LerpD(0.28, 0.60, Max(LFuzz, 1.0 - LDyn)));
      AProfile.Amp.CathodeBiasShift := Clamp01(LerpD(0.44, 0.74, Max(LFuzz, LGrit)));
    end;
    AProfile.Amp.ToneBass := Clamp01(LerpD(0.42, 0.64, LSub));
    AProfile.Amp.ToneTreble := Clamp01(LerpD(0.52, 0.78, LB));
    AProfile.Amp.PresenceAmount := Clamp01(LerpD(0.48, 0.76, LB));
  end;

  if AProfile.Speaker.Enabled then
  begin
    AProfile.Speaker.CabinetCutoffHz := Max(2350.0, Min(5200.0,
      AProfile.Speaker.CabinetCutoffHz * LerpD(0.90, 1.14, LB)));
    AProfile.Speaker.MicStereoWidth := Clamp01(LerpD(0.24, 0.66, LWidth));
    if AProfile.Kind in [pikElectricGuitarCrunch, pikElectricGuitarFuzz] then
      AProfile.Speaker.AcousticFeedbackGain := Clamp01(LerpD(0.03, 0.12, Max(LFuzz, LSpace * 0.5)));
  end;

  if AProfile.Body.Enabled then
  begin
    AProfile.Body.DampingScale := AProfile.Body.DampingScale * LerpD(1.18, 0.84, LSpace);
    AProfile.Body.MicStereoSpread := Clamp01(LerpD(0.28, 0.78, LWidth));
  end;

  if AProfile.Bow.Enabled then
  begin
    AProfile.Bow.DefaultForceN := AProfile.Bow.DefaultForceN * LerpD(0.84, 1.24, Max(LAtt, LGrit));
    AProfile.Bow.DefaultBeta := LerpD(0.14, 0.085, LB); { Brighter sound -> closer to bridge (sul ponticello) }
  end;
end;

function PhysicalQualityTierKey(const AQuality: TPhysicalQualityTier): String;
begin
  case AQuality of
    pqtDraft:    Result := 'draft';
    pqtStudio:   Result := 'studio';
    pqtLuthiery: Result := 'luthiery';
  else
    Result := 'studio';
  end;
end;

function TryParsePhysicalQualityTier(const AKey: String;
  out AQuality: TPhysicalQualityTier): Boolean;
var
  LKey: String;
begin
  LKey := LowerCase(Trim(AKey));
  Result := True;
  if (LKey = 'draft') or (LKey = 'fast') or (LKey = 'preview') then AQuality := pqtDraft
  else if (LKey = 'studio') or (LKey = 'reference') or (LKey = 'default') then AQuality := pqtStudio
  else if (LKey = 'luthiery') or (LKey = 'ultra') or (LKey = 'max') then AQuality := pqtLuthiery
  else
  begin
    AQuality := pqtStudio;
    Result := False;
  end;
end;

end.
