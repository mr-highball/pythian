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
unit pythian.phys.exciter.hammer;

{$mode delphi}
{$H+}

interface

uses
  pythian.phys.types, pythian.phys.strings.sav;

type
  { Hunt-Crossley Nonlinear Hysteretic Felt Piano Hammer + Harpsichord Quill
    + Clavinet Brass Tangent Exciter.
    - Tracks physical hammer position y_h(t) and velocity v_h(t) with mass m_h
    - Nonlinear power-law felt compression F = K * delta^alpha * (1 + R * d(delta)/dt)_+
      automatically produces velocity-dependent brilliance (harder strikes yield
      stiffer felt -> shorter contact time -> brighter singing upper partials!)
    - Automatically rebounds off the string after 1.2..3.5 ms with zero canned curves! }
  THuntCrossleyHammer = class
  private
    FSpec: THammerSpec;
    FSimRate: Integer;
    FK: Double;
    FActive: Boolean;
    FStrikeRatio: Double;
    FPosY: Double;
    FVelY: Double;
    FElapsedSec: Double;
    FLastForceN: Double;
  public
    constructor Create(const ASpec: THammerSpec; const ASimRate: Integer);
    procedure Reset;
    procedure TriggerStrike(const AVelocity01, AStrikeRatio: Double);
    { Steps hammer against primary (and optional coupled unison choir) string(s). }
    function Step(const AStringA: TSavPhysicalString;
      const AStringB: TSavPhysicalString = nil): Boolean;
    property Active: Boolean read FActive;
    property LastForceN: Double read FLastForceN;
  end;

implementation

uses
  Math;

constructor THuntCrossleyHammer.Create(const ASpec: THammerSpec;
  const ASimRate: Integer);
begin
  inherited Create;
  FSpec := ASpec;
  FSimRate := Max(24000, ASimRate);
  FK := 1.0 / Double(FSimRate);
  Reset;
end;

procedure THuntCrossleyHammer.Reset;
begin
  FActive := False;
  FStrikeRatio := FSpec.StrikeRatio;
  FPosY := -0.002;
  FVelY := 0.0;
  FElapsedSec := 0.0;
  FLastForceN := 0.0;
end;

procedure THuntCrossleyHammer.TriggerStrike(const AVelocity01, AStrikeRatio: Double);
var
  LVel01: Double;
begin
  LVel01 := Max(0.05, Min(1.0, AVelocity01));
  if AStrikeRatio > 0.02 then
    FStrikeRatio := Max(0.06, Min(0.45, AStrikeRatio))
  else
    FStrikeRatio := Max(0.06, Min(0.45, FSpec.StrikeRatio));
  { Start hammer right at grazing contact with physical strike speed 0.35..3.8 m/s }
  FPosY := 0.0;
  FVelY := 0.35 + 3.45 * Power(LVel01, 1.45);
  FElapsedSec := 0.0;
  FLastForceN := 0.0;
  FActive := True;
end;

function THuntCrossleyHammer.Step(const AStringA: TSavPhysicalString;
  const AStringB: TSavPhysicalString): Boolean;
var
  LDispUA, LDispVA, LVelUA, LVelVA: Double;
  LDispUB, LDispVB, LVelUB, LVelVB: Double;
  LStrU, LStrV, LDelta, LDeltaDot, LForce, LMass, LAlpha, LScale: Double;
  LXRatio: Double;
begin
  if (not FActive) or (not FSpec.Enabled) or (AStringA = nil) then
  begin
    FLastForceN := 0.0;
    Exit(False);
  end;

  FElapsedSec := FElapsedSec + FK;
  { Strike coordinate measured from nut = 1 - StrikeRatio (typically 7/8 from nut = 1/8 from bridge) }
  LXRatio := Max(0.55, Min(0.94, 1.0 - FStrikeRatio));

  AStringA.SampleStateAtRatio(LXRatio, LDispUA, LDispVA, LVelUA, LVelVA);
  if AStringB <> nil then
  begin
    AStringB.SampleStateAtRatio(LXRatio, LDispUB, LDispVB, LVelUB, LVelVB);
    LStrU := 0.5 * (LDispUA + LDispUB);
    LStrV := 0.5 * (LVelUA + LVelUB);
  end
  else
  begin
    LStrU := LDispUA;
    LStrV := LVelUA;
  end;

  if FSpec.IsQuill then
  begin
    { Harpsichord plectrum quill: rapid crisp elastic snap-off over ~2.2 ms }
    if FElapsedSec > 0.0024 then
    begin
      FActive := False;
      FLastForceN := 0.0;
      Exit(False);
    end;
    LForce := FVelY * 3.8 * (1.0 - FElapsedSec / 0.0024);
    AStringA.AddForceAtRatio(LXRatio, LForce * 0.85, LForce * 0.52, 0.0);
    if AStringB <> nil then
      AStringB.AddForceAtRatio(LXRatio, LForce * 0.82, LForce * 0.50, 0.0);
    FLastForceN := LForce;
    Exit(True);
  end;

  { Hunt-Crossley nonlinear felt compression: F = K * delta^alpha * (1 + R * delta_dot)_+ }
  LDelta := FPosY - LStrU;
  LDeltaDot := FVelY - LStrV;
  if LDelta > 0.0 then
  begin
    LAlpha := Max(1.5, Min(3.5, FSpec.Exponent));
    LScale := Max(0.0, 1.0 + FSpec.HysteresisDamping * LDeltaDot);
    LForce := FSpec.Stiffness * Power(Min(0.012, LDelta), LAlpha) * LScale;
    { Clavinet brass tangent strikes harder & crisper than wool piano felt }
    if FSpec.IsTangent then
      LForce := LForce * 1.45;
    { Strict physical safety cap }
    if LForce > 280.0 then LForce := 280.0;
  end
  else
    LForce := 0.0;

  LMass := Max(0.001, FSpec.MassKg);
  { Semi-implicit symplectic Euler update of hammer kinematics }
  FVelY := FVelY - (LForce / LMass) * FK;
  FPosY := FPosY + FVelY * FK;

  if LForce > 0.0 then
  begin
    if AStringB <> nil then
    begin
      AStringA.AddForceAtRatio(LXRatio, LForce * 0.52, LForce * 0.06, 0.0);
      AStringB.AddForceAtRatio(LXRatio, LForce * 0.48, -LForce * 0.05, 0.0);
    end
    else
      AStringA.AddForceAtRatio(LXRatio, LForce, LForce * 0.08, 0.0);
  end;

  FLastForceN := LForce;

  { Hammer escapes cleanly once it rebounds below the string and moves away }
  if ((FPosY < LStrU - 0.0004) and (FVelY < 0.0)) or (FElapsedSec > 0.014) then
  begin
    FActive := False;
    Exit(False);
  end;
  Result := True;
end;

end.
