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
unit pythian.phys.obstacles.world;

{$mode delphi}
{$H+}

interface

uses
  pythian.phys.types;

{ Tunes any sympathetic taraf strings on a sitar/world chordophone profile to
  match the active piece's tonic pitch class (0..11) and modal interval set, so
  bridge-coupled sympathetic resonance shimmers organically in key! }
procedure TuneSympatheticStringsToTonic(var AProfile: TPhysicalRigProfile;
  const ATonicPitchClass: Integer; const AMinorMode: Boolean = False);

{ Configures exact parabolic Jawari (sitar) or Sawari (biwa/shamisen) bridge
  buzz geometry where AIntensity01 in [0..1] controls grazing contact length. }
procedure ConfigureJawariBridge(var AProfile: TPhysicalRigProfile;
  const AIntensity01: Double);

implementation

uses
  Math;

procedure TuneSympatheticStringsToTonic(var AProfile: TPhysicalRigProfile;
  const ATonicPitchClass: Integer; const AMinorMode: Boolean);
const
  CMajorIntervals: array[0..7] of Integer = (0, 2, 4, 5, 7, 9, 11, 12);
  CMinorIntervals: array[0..7] of Integer = (0, 2, 3, 5, 7, 8, 10, 12);
var
  I, LSIdx, LBaseMidi, LTargetMidi: Integer;
  LF0: Double;
begin
  LBaseMidi := 60 + ((ATonicPitchClass mod 12 + 12) mod 12);
  LSIdx := 0;
  for I := 0 to High(AProfile.Strings) do
  begin
    if not AProfile.Strings[I].IsSympathetic then Continue;
    if AMinorMode then
      LTargetMidi := LBaseMidi + CMinorIntervals[LSIdx mod 8] + (LSIdx div 8) * 12
    else
      LTargetMidi := LBaseMidi + CMajorIntervals[LSIdx mod 8] + (LSIdx div 8) * 12;
    AProfile.Strings[I].OpenMidiNote := LTargetMidi;
    LF0 := MidiNoteToHz(LTargetMidi);
    AProfile.Strings[I].TensionN := 4.0 * Sqr(AProfile.Strings[I].LengthM) *
      Sqr(LF0) * AProfile.Strings[I].LinearMassKgPerM;
    Inc(LSIdx);
  end;
end;

procedure ConfigureJawariBridge(var AProfile: TPhysicalRigProfile;
  const AIntensity01: Double);
var
  LT: Double;
begin
  LT := Max(0.0, Min(1.0, AIntensity01));
  if LT <= 0.01 then
  begin
    AProfile.Fretboard.JawariLengthM := 0.0;
    AProfile.Fretboard.JawariSlope := 0.0;
    AProfile.Fretboard.JawariCurvature := 0.0;
    Exit;
  end;
  { Grazing parabolic bone/wood bridge over 10..28 mm from bridge }
  AProfile.Fretboard.JawariLengthM := 0.010 + 0.018 * LT;
  AProfile.Fretboard.JawariSlope := 0.008 + 0.010 * (1.0 - LT);
  AProfile.Fretboard.JawariCurvature := 0.35 + 0.55 * LT;
end;

end.
