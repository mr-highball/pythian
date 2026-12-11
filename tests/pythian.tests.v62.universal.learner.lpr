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
program PythianV62UniversalLearnerTests;

{$mode delphi}
{$H+}

uses
  SysUtils, Math,
  pythian.audio,
  pythian.acoustic.profile,
  pythian.chord.stream,
  pythian.music,
  pythian.music.observations,
  pythian.music.proposal,
  pythian.wfc.style.learner,
  pythian.wfc.production,
  pythian.wfc.phrase,
  pythian.wfc.evolution;

var
  GPassed, GFailed: Integer;

procedure Check(const ACond: Boolean; const AMsg: String);
begin
  if ACond then
    Inc(GPassed)
  else
  begin
    Inc(GFailed);
    WriteLn('  [FAIL] ', AMsg);
  end;
end;

{ 1. Compressed continuous fuzz rock clip must NOT hallucinate 99% cavernous space or 88% soft attacks,
     AND 168 BPM double-time alias of an 84 BPM 16th-chug groove must fold cleanly back to 84 BPM! }
procedure TestCompressedFuzzAndTempoFold;
const
  CSr = 48000;
  CDurSec = 10;
var
  LFrames, I: Integer;
  LSamples: TAudioSamples;
  LClip: TAudioClip;
  T, LBeatPhase16, LEnv16, LEnvKick, LEnvSnare, LGtr, LSig, LNoise: Double;
  LSeed: Cardinal;
  LTempoUs: Integer;
  LProf: TAcousticProfile;
  LFolded: Boolean;
begin
  LFrames := CSr * CDurSec;
  SetLength(LSamples, LFrames * 2);
  LSeed := $62C0DE;
  for I := 0 to LFrames - 1 do
  begin
    T := Double(I) / Double(CSr);
    { True 84 BPM (1.4 Hz beat = 5.6 Hz 16th groove with sinusoidal envelope modulation
      so 16th energy lives at 5.6 Hz without fake 11.2 Hz sawtooth harmonics!) }
    LBeatPhase16 := Frac(T * (84.0 / 60.0) * 4.0);
    LEnv16 := 0.52 + 0.48 * Power(0.5 + 0.5 * Cos(2.0 * Pi * LBeatPhase16), 2.0);
    LEnvKick := Exp(-Frac(T * (84.0 / 60.0)) * 16.0);
    LEnvSnare := Exp(-Frac(T * (84.0 / 60.0) * 0.5 + 0.5) * 20.0);
    LSeed := LSeed * 1664525 + 1013904223;
    LNoise := (Double(Integer(LSeed shr 16) and $FFFF) / 32768.0 - 1.0);
    { Heavy saturated fuzz guitar wall (continuous floor, crisp 16th chug + high-band snare crack) }
    LGtr := Tanh((Sin(2.0 * Pi * 174.61 * T) + 0.65 * Sin(2.0 * Pi * 261.63 * T) +
                  0.45 * Sin(2.0 * Pi * 349.23 * T) + 0.14 * LNoise) * 5.2 * LEnv16);
    LSig := 0.58 * LGtr + 0.36 * LEnvKick * Sin(2.0 * Pi * 62.0 * T) + 0.24 * LEnvSnare * LNoise;
    { Brickwall limiter simulation }
    LSig := Tanh(LSig * 1.8) * 0.88;
    LSamples[I * 2] := LSig;
    LSamples[I * 2 + 1] := LSig * 0.96 + 0.04 * LGtr;
  end;
  LClip := TAudioClip.Create(CSr, 2, LSamples);
  try
    { Feed double-time 168 BPM alias (357143 us) into ResolveHarmonicTempoFold }
    LTempoUs := Round(60000000.0 / 168.0);
    LProf := MeasureAcousticProfile(LClip, LTempoUs);
    WriteLn(Format('  [DIAG synth] Grit=%.3f Fuzz=%.3f Dyn=%.3f Bloom=%.3f Sp=%.3f MidSp=%.3f Soft=%.3f Coh8=%.2f Coh16=%.2f BBP0=%.2f',
      [LProf.Grit01, LProf.GuitarFuzz01, LProf.DynamicRange01, LProf.KeyDownBloom01,
       LProf.SpaceTail01, LProf.MidSpaceTail01, LProf.AttackSoftness01,
       LProf.EighthCoherence, LProf.SixteenthCoherence, LProf.BandBeatPhase[0, 0]]));
    Check(LProf.Valid, 'Compressed fuzz profile valid');
    Check(LProf.MidSpaceTail01 < 0.72, Format('Compressed fuzz MidSpaceTail01 discounted (<0.72, got %.3f)', [LProf.MidSpaceTail01]));
    Check(LProf.SpaceTail01 < 0.58, Format('Compressed fuzz SpaceTail01 discounted (<0.58, got %.3f)', [LProf.SpaceTail01]));
    Check(LProf.AttackSoftness01 < 0.72, Format('Compressed fuzz AttackSoftness01 not soft pad (<0.72, got %.3f)', [LProf.AttackSoftness01]));

    LFolded := ResolveHarmonicTempoFold(LClip, nil, nil, LTempoUs, LProf);
    Check(LFolded, 'Rule 1C folds 168 BPM double-time alias of 84 BPM 16th groove back to 84 BPM');
    Check(Abs((60000000.0 / LTempoUs) - 84.0) < 2.0,
      Format('Folded tempo ~= 84 BPM (got %.1f)', [60000000.0 / LTempoUs]));
  finally
    LClip.Free;
  end;
  LSamples := nil;
end;

{ 2. Unison Riff Ratio measurement + Phrase WFC corpus gating (no unlearned arps / no 90% tacet on solos) }
procedure TestUnisonRiffAndPhraseGating;
const
  CRiff: array[0..7] of Integer = (41, 41, 44, 46, 47, 46, 44, 41);
var
  LGrid: TProposedMusicalGrid;
  LProf: TAcousticProfile;
  LBank: TLearnedMotifBank;
  LProd: TProductionPlan;
  LPhrOpts: TPhraseGraphOptions;
  LPhr: TPhrasePlan;
  I, P: Integer;
  LAnyArp, LAnySoloTacet: Boolean;
begin
  LGrid := Default(TProposedMusicalGrid);
  SetLength(LGrid.Frames, 64);
  for I := 0 to 63 do
  begin
    SetLength(LGrid.Frames[I], 6);
    { Synchronized moving Bass + Harmony + Lead unison riff }
    LGrid.Frames[I][0].Action := caAttack;
    SetLength(LGrid.Frames[I][0].Tones, 1);
    LGrid.Frames[I][0].Tones[0].Pitch := CRiff[I mod 8] - 12;
    LGrid.Frames[I][0].Tones[0].Velocity := 102;

    LGrid.Frames[I][1].Action := caAttack;
    SetLength(LGrid.Frames[I][1].Tones, 2);
    LGrid.Frames[I][1].Tones[0].Pitch := CRiff[I mod 8];
    LGrid.Frames[I][1].Tones[0].Velocity := 98;
    LGrid.Frames[I][1].Tones[1].Pitch := CRiff[I mod 8] + 7;
    LGrid.Frames[I][1].Tones[1].Velocity := 92;

    LGrid.Frames[I][2].Action := caAttack;
    SetLength(LGrid.Frames[I][2].Tones, 1);
    LGrid.Frames[I][2].Tones[0].Pitch := CRiff[I mod 8] + 12;
    LGrid.Frames[I][2].Tones[0].Velocity := 104;
  end;

  LProf := DefaultAcousticProfile;
  LProf.Valid := True;
  LProf.TimbreFamily := atfRockGuitar;
  LProf.Grit01 := 0.65;
  LProf.GuitarFuzz01 := 0.55;
  LProf.Pluckiness01 := 0.12;
  LProf.RhythmicRest01 := 0.0;
  LProf.SubBeatDrive01 := 0.28;
  LProf.DrumPresence01 := 0.60;

  LBank := LearnMotifBankFromGrid(LGrid, LProf, 'unison-riff-test');
  Check(LBank.Valid, 'Learned motif bank valid on unison riff grid');
  Check(LBank.UnisonRiffRatio01 >= 0.85,
    Format('UnisonRiffRatio01 detects moving Bass<->Harmony/Lead unison (>=0.85, got %.3f)', [LBank.UnisonRiffRatio01]));

  LProd := Default(TProductionPlan);
  LPhrOpts := DefaultPhraseGraphOptions(16, 42, LProf, LProd);
  LPhrOpts.LearnedMotifs := LBank;
  LPhrOpts.HasVocalTrack := True;
  LPhrOpts.VocalMotifCount := 4;
  LPhr := SolvePhrasePlan(LPhrOpts);
  Check(LPhr.Solved and (Length(LPhr.Phrases) = 8), 'Phrase WFC solved 8 phrases');

  LAnyArp := False;
  LAnySoloTacet := False;
  for P := 0 to High(LPhr.Phrases) do
  begin
    if LPhr.Phrases[P].Role = prArpCounter then LAnyArp := True;
    if (LPhr.Phrases[P].Role in [prSoloFlurry, prRiffUnison, prLearnedVar]) and
       (LPhr.Phrases[P].Density = pcdTacet) then
      LAnySoloTacet := True;
  end;
  Check(not LAnyArp, 'Zero unlearned phr_arp_counter injected into non-arp rock riff');
  Check(not LAnySoloTacet, 'Zero cd_tacet 90%-silence attached to active solo/riff/var phrases');
  Check(LPhr.Phrases[0].VocalActive or LPhr.Phrases[0].VocalBreathBar, 'Vocal track flags populated on Phrase 0');
end;

begin
  GPassed := 0;
  GFailed := 0;
  TestCompressedFuzzAndTempoFold;
  TestUnisonRiffAndPhraseGating;
  WriteLn(Format('v62 universal learner tests: %d passed, %d failed', [GPassed, GFailed]));
  if GFailed > 0 then Halt(1);
end.
