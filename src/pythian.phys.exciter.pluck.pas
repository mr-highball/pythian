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
unit pythian.phys.exciter.pluck;

{$mode delphi}
{$H+}

interface

uses
  pythian.phys.types, pythian.phys.strings.sav;

type
  { Physical flexible plectrum / fingertip / slap-thumb / pop-pull exciter.
    Couples dynamically to a live TSavPhysicalString: sweeps across the string
    over 2.5..6.5 ms, deflects it with real flexural stiffness until restoring
    tension exceeds the slip-release threshold, injects helical wound-string
    pick-scrape micro-impulses, and preserves directional down/up-stroke
    normal-vs-parallel polarization angles. }
  TPluckExciter = class
  private
    FSimRate: Integer;
    FK: Double;
    FActive: Boolean;
    FArticulation: TStringArticulation;
    FPosRatio: Double;
    FVelocity01: Double;
    FElapsedSec: Double;
    FContactDurationSec: Double;
    FPeakForceN: Double;
    FStiffness: Double;
    FDamping: Double;
    FDirU: Double;              { Normal polarization unit component }
    FDirV: Double;              { Parallel polarization unit component }
    FPickDisp: Double;
    FScrapePhase: Double;
    FRng: Cardinal;
  public
    constructor Create(const ASimRate: Integer; const ASeed: Cardinal = 1);
    procedure Reset;
    procedure Trigger(const AArticulation: TStringArticulation;
      const APosRatio, AVelocity01, APickAngleRad: Double;
      const AStringTensionN: Double);
    { Steps exciter and applies exact force onto AString (returns True while active) }
    function Step(const AString: TSavPhysicalString): Boolean;
    property Active: Boolean read FActive;
  end;

implementation

uses
  Math;

function PluckRand(var AState: Cardinal): Double; inline;
begin
  if AState = 0 then AState := $9E3779B9;
  AState := AState xor (AState shl 13);
  AState := AState xor (AState shr 17);
  AState := AState xor (AState shl 5);
  Result := (AState / 4294967295.0) * 2.0 - 1.0;
end;

constructor TPluckExciter.Create(const ASimRate: Integer; const ASeed: Cardinal);
begin
  inherited Create;
  FSimRate := Max(24000, ASimRate);
  FK := 1.0 / Double(FSimRate);
  FRng := ASeed xor $A5A55A5A;
  Reset;
end;

procedure TPluckExciter.Reset;
begin
  FActive := False;
  FElapsedSec := 0.0;
  FContactDurationSec := 0.004;
  FPeakForceN := 0.0;
  FPickDisp := 0.0;
  FScrapePhase := 0.0;
end;

procedure TPluckExciter.Trigger(const AArticulation: TStringArticulation;
  const APosRatio, AVelocity01, APickAngleRad, AStringTensionN: Double);
var
  LVel, LBaseForce, LAng: Double;
begin
  FArticulation := AArticulation;
  FPosRatio := Max(0.05, Min(0.90, APosRatio));
  LVel := Max(0.05, Min(1.0, AVelocity01));
  FVelocity01 := LVel;
  FElapsedSec := 0.0;
  FPickDisp := 0.0;
  FScrapePhase := 0.0;

  { Physical contact force scales naturally with string tension and velocity^1.35 }
  LBaseForce := (0.018 + 0.042 * Power(LVel, 1.35)) * Max(18.0, AStringTensionN);

  case AArticulation of
    saPickDown:
      begin
        { Crisp tortoise/delrin plectrum downstroke: fast deflection + razor snap-off! }
        FContactDurationSec := 0.0032 - 0.0014 * LVel;
        FPeakForceN := LBaseForce * 1.18;
        FStiffness := 2200.0;
        FDamping := 0.22;
        LAng := APickAngleRad;
        FDirU := -Sin(LAng);
        FDirV :=  Cos(LAng);
      end;
    saPickUp:
      begin
        { Upstroke slightly brighter, reversed parallel polarity, crisp edge release }
        FContactDurationSec := 0.0029 - 0.0012 * LVel;
        FPeakForceN := LBaseForce * 1.10;
        FStiffness := 2450.0;
        FDamping := 0.20;
        LAng := APickAngleRad + 0.14;
        FDirU :=  Sin(LAng);
        FDirV := -Cos(LAng);
      end;
    saPalmMute:
      begin
        { Heavy tight downstroke pick attack against palm-damped bridge }
        FContactDurationSec := 0.0028 - 0.0012 * LVel;
        FPeakForceN := LBaseForce * 1.32;
        FStiffness := 2600.0;
        FDamping := 0.26;
        FDirU := -0.46;
        FDirV :=  0.89;
      end;
    saFingerPluck, saPizzicato:
      begin
        { Compliant fleshy fingertip: longer warm contact + gentle rolloff }
        FContactDurationSec := 0.0078 - 0.0026 * LVel;
        FPeakForceN := LBaseForce * 0.94;
        FStiffness := 620.0;
        FDamping := 0.95;
        FDirU :=  0.34;
        FDirV :=  0.94;
      end;
    saThumbSlap:
      begin
        { High-momentum normal strike (-u) driving string straight into steel frets! }
        FContactDurationSec := 0.0026 - 0.0009 * LVel;
        FPeakForceN := LBaseForce * 2.15;
        FStiffness := 2600.0;
        FDamping := 0.40;
        FDirU := -0.94;
        FDirV :=  0.34;
      end;
    saPopPull:
      begin
        { Upward finger snap-pull (+u) letting string rebound violently into frets! }
        FContactDurationSec := 0.0052 - 0.0018 * LVel;
        FPeakForceN := LBaseForce * 1.85;
        FStiffness := 1450.0;
        FDamping := 0.32;
        FDirU :=  0.92;
        FDirV :=  0.39;
      end;
    saHammerOn:
      begin
        { Crisp fret-impact pulse directly at the newly fretted location }
        FContactDurationSec := 0.0022;
        FPeakForceN := LBaseForce * 0.46;
        FStiffness := 2200.0;
        FDamping := 0.55;
        FDirU := -0.88;
        FDirV :=  0.47;
      end;
    saPullOff:
      begin
        { Gentle lateral flick as left fingertip pulls off the string }
        FContactDurationSec := 0.0038;
        FPeakForceN := LBaseForce * 0.42;
        FStiffness := 750.0;
        FDamping := 0.70;
        FDirU :=  0.28;
        FDirV := -0.96;
      end;
    saNaturalHarmonic:
      begin
        { Clean crisp pluck to excite nodal bell harmonic }
        FContactDurationSec := 0.0044 - 0.0015 * LVel;
        FPeakForceN := LBaseForce * 0.98;
        FStiffness := 1600.0;
        FDamping := 0.24;
        FDirU := -0.35;
        FDirV :=  0.93;
      end;
  else
    begin
      FContactDurationSec := 0.0045;
      FPeakForceN := LBaseForce;
      FStiffness := 1400.0;
      FDamping := 0.35;
      FDirU := -0.36;
      FDirV :=  0.93;
    end;
  end;

  FActive := True;
end;

function TPluckExciter.Step(const AString: TSavPhysicalString): Boolean;
var
  LPhase, LEnv, LDispU, LDispV, LVelU, LVelV, LStrAlong, LStrVelAlong: Double;
  LTargetDisp, LForce, LReleaseDrop, LScrapeHz, LScrape, LFu, LFv: Double;
  LWoundPitch: Double;
begin
  if not FActive then Exit(False);

  FElapsedSec := FElapsedSec + FK;
  if FElapsedSec >= FContactDurationSec then
  begin
    FActive := False;
    Exit(False);
  end;

  LPhase := FElapsedSec / FContactDurationSec;
  AString.SampleStateAtRatio(FPosRatio, LDispU, LDispV, LVelU, LVelV);
  LStrAlong := LDispU * FDirU + LDispV * FDirV;
  LStrVelAlong := LVelU * FDirU + LVelV * FDirV;

  { Physical catch -> ramp deflection -> crisp snap-off release envelope }
  if FArticulation = saThumbSlap then
  begin
    { Symmetric raised-cosine percussive thumb impact }
    LEnv := 0.5 - 0.5 * Cos(2.0 * Pi * LPhase);
    LForce := FPeakForceN * LEnv - FDamping * LStrVelAlong;
  end
  else
  begin
    { Hard plectrum has a razor-sharp ~0.18 ms snap-off release (launches rich 1/n steel harmonics
      all the way to 6..10 kHz!), whereas fleshy fingers release smoothly over ~24% of contact. }
    if FArticulation in [saFingerPluck, saPizzicato, saPullOff] then
    begin
      if LPhase < 0.76 then
        LEnv := Power(LPhase / 0.76, 0.78)
      else
      begin
        LReleaseDrop := (LPhase - 0.76) / 0.24;
        LEnv := Sqr(1.0 - LReleaseDrop);
      end;
    end
    else
    begin
      if LPhase < 0.92 then
        LEnv := Power(LPhase / 0.92, 0.65)
      else
      begin
        LReleaseDrop := (LPhase - 0.92) / 0.08;
        LEnv := Max(0.0, 1.0 - LReleaseDrop);
      end;
    end;

    { Flexible plectrum / finger deflection against live vibrating string! }
    LTargetDisp := (FPeakForceN / Max(100.0, FStiffness)) * LEnv;
    FPickDisp := LTargetDisp;
    LForce := FStiffness * (FPickDisp - LStrAlong) - FDamping * LStrVelAlong;

    { Crisp initial plectrum-on-steel impact click (~0.25 ms) + snap-off edge impulse }
    if FArticulation in [saPickDown, saPickUp, saPalmMute, saNaturalHarmonic] then
    begin
      if LPhase < 0.12 then
        LForce := LForce + FPeakForceN * 0.42 * Sin(Pi * (LPhase / 0.12))
      else if LPhase > 0.89 then
        LForce := LForce + FPeakForceN * 0.35 * (1.0 - Abs((LPhase - 0.945) / 0.055));
    end;

    { Clamp unilaterally during contact so pick cannot stick backwards on release }
    if LForce < 0.0 then LForce := 0.0;
    if LForce > FPeakForceN * 1.85 then LForce := FPeakForceN * 1.85;
  end;

  { Physical pick/finger contact damping on an already-ringing string:
    When strumming rapidly (e.g. 16th/8th-note rock riffs), the plectrum or finger
    momentarily damps residual vibration during the initial catch phase before
    releasing cleanly — preventing unphysical amplitude & Kirchhoff stretch pileup! }
  if (LPhase < 0.65) and (FArticulation in [saPickDown, saPickUp, saPalmMute, saFingerPluck, saPizzicato]) then
  begin
    LFu := -Max(0.45, FDamping * 3.5) * LVelU;
    LFv := -Max(0.45, FDamping * 3.5) * LVelV;
    { Clamp contact damping force safely }
    if LFu >  FPeakForceN * 1.2 then LFu :=  FPeakForceN * 1.2
    else if LFu < -FPeakForceN * 1.2 then LFu := -FPeakForceN * 1.2;
    if LFv >  FPeakForceN * 1.2 then LFv :=  FPeakForceN * 1.2
    else if LFv < -FPeakForceN * 1.2 then LFv := -FPeakForceN * 1.2;
    AString.AddForceAtRatio(FPosRatio, LFu, LFv, 0.0);
  end;

  { Helical wound-string pick-scrape & plain-string pick-click micro-impulses }
  LWoundPitch := AString.Spec.WoundPitchM;
  LScrape := 0.0;
  if FArticulation in [saPickDown, saPickUp, saPalmMute] then
  begin
    if LWoundPitch > 0.0 then
    begin
      LScrapeHz := Min(FSimRate * 0.30, (0.75 + 1.45 * FVelocity01) / LWoundPitch);
      FScrapePhase := FScrapePhase + LScrapeHz * FK;
      if FScrapePhase >= 1.0 then FScrapePhase := FScrapePhase - Trunc(FScrapePhase);
      LScrape := FPeakForceN * 0.24 * LEnv *
        (0.55 * Sin(2.0 * Pi * FScrapePhase) + 0.45 * PluckRand(FRng));
    end
    else if (LPhase < 0.18) or (LPhase > 0.86) then
      LScrape := FPeakForceN * 0.16 * PluckRand(FRng);
  end;

  LFu := LForce * FDirU + LScrape * 0.55;
  LFv := LForce * FDirV + LScrape * 0.85;
  AString.AddForceAtRatio(FPosRatio, LFu, LFv, 0.0);

  Result := True;
end;

end.
