(*
Copyright (c) 2026 mr-highball
SPDX-License-Identifier: LicenseRef-Pythian-NC-1.0
Pythian - noncommercial research and use with attribution.
Commercial use requires written permission. See LICENSE and NOTICE.md.
*)
program pythian.tests.wfc.style.learner;

{$mode delphi}
{$H+}

uses
  SysUtils,
  Math,
  pythian.chord,
  pythian.music.proposal,
  pythian.acoustic.profile,
  pythian.wfc.style.learner;

procedure Check(const ACond: Boolean; const AMsg: String);
begin
  if not ACond then
  begin
    WriteLn('FAIL: ', AMsg);
    Halt(1);
  end;
end;

function MakeSyntheticGrid(const ABars: Integer; const AStyleKind: Integer): TProposedMusicalGrid;
var
  LCells, C, B, S: Integer;
  LPitch: Integer;
begin
  Result := Default(TProposedMusicalGrid);
  LCells := ABars * 8;
  SetLength(Result.Frames, LCells);
  SetLength(Result.Known, LCells);
  SetLength(Result.Drums, LCells);
  for C := 0 to LCells - 1 do
  begin
    B := C div 8;
    S := C mod 8;
    Result.Known[C] := True;
    SetLength(Result.Frames[C], 3);
    // Bass
    if (S = 0) or ((AStyleKind = 1) and ((S = 2) or (S = 4) or (S = 6))) then
    begin
      Result.Frames[C][0].Action := caAttack;
      SetLength(Result.Frames[C][0].Tones, 1);
      Result.Frames[C][0].Tones[0].Pitch := 36 + ((B mod 4) * 2);
      Result.Frames[C][0].Tones[0].Velocity := 88;
    end
    else
    begin
      Result.Frames[C][0].Action := caHold;
      SetLength(Result.Frames[C][0].Tones, 1);
      Result.Frames[C][0].Tones[0].Pitch := 36 + ((B mod 4) * 2);
      Result.Frames[C][0].Tones[0].Velocity := 88;
    end;
    // Harmony
    if (S = 0) or ((AStyleKind = 0) and (S = 4)) or ((AStyleKind = 1) and ((S = 3) or (S = 6))) then
    begin
      Result.Frames[C][1].Action := caAttack;
      SetLength(Result.Frames[C][1].Tones, 3);
      Result.Frames[C][1].Tones[0].Pitch := 48 + ((B mod 4) * 2);
      Result.Frames[C][1].Tones[0].Velocity := 72 + (B mod 3) * 14;
      Result.Frames[C][1].Tones[1].Pitch := 52 + ((B mod 4) * 2);
      Result.Frames[C][1].Tones[1].Velocity := 72 + (B mod 3) * 14;
      Result.Frames[C][1].Tones[2].Pitch := 55 + ((B mod 4) * 2);
      Result.Frames[C][1].Tones[2].Velocity := 76 + (B mod 3) * 14;
    end
    else
      Result.Frames[C][1].Action := caRest;
    // Lead melody (distinct contours for Style 0 Piano vs Style 1 Rock!)
    if AStyleKind = 0 then
    begin
      // Classical piano lyrical arpeggio contour (ascending 0, 4, 7, 12, 11, 7, rest)
      if S in [0, 1, 2, 4, 5, 6] then
      begin
        case S of
          0: LPitch := 60;
          1: LPitch := 64;
          2: LPitch := 67;
          4: LPitch := 72;
          5: LPitch := 71;
        else
          LPitch := 67;
        end;
        Result.Frames[C][2].Action := caAttack;
        SetLength(Result.Frames[C][2].Tones, 1);
        Result.Frames[C][2].Tones[0].Pitch := LPitch + ((B mod 4) * 2);
        Result.Frames[C][2].Tones[0].Velocity := 66 + (B mod 3) * 16;
      end
      else
        Result.Frames[C][2].Action := caRest;
      // Inject stray low-energy hammer clicks to verify DrumPresence01 gating suppresses them!
      Result.Drums[C][0] := IfThen(S = 0, 50, 0);
      Result.Drums[C][1] := 0;
      Result.Drums[C][2] := 0;
    end
    else
    begin
      // Stoner rock pentatonic riff contour (0, 3, 5, 7, 3, 0)
      if S in [0, 2, 3, 5, 6] then
      begin
        case S of
          0: LPitch := 60;
          2: LPitch := 63;
          3: LPitch := 65;
          5: LPitch := 67;
        else
          LPitch := 63;
        end;
        Result.Frames[C][2].Action := caAttack;
        SetLength(Result.Frames[C][2].Tones, 1);
        Result.Frames[C][2].Tones[0].Pitch := LPitch + ((B mod 4) * 2);
        Result.Frames[C][2].Tones[0].Velocity := 104;
      end
      else
        Result.Frames[C][2].Action := caRest;
      Result.Drums[C][0] := IfThen((S = 0) or (S = 4), 100, 0);
      Result.Drums[C][1] := IfThen((S = 2) or (S = 6), 105, 0);
      Result.Drums[C][2] := 70;
    end;
  end;
end;

var
  LPianoProf, LRockProf: TAcousticProfile;
  LPianoGrid, LRockGrid: TProposedMusicalGrid;
  LPianoCorpus, LRockCorpus, LBlendedCorpus: TLearnedProductionCorpus;
  LPianoBank, LRockBank, LBlendedBank: TLearnedMotifBank;
  LStyleA, LStyleB, LBlendedStyle: TLearnedStyleGraph;
  I: Integer;
  LHasPianoTag, LHasRockTag: Boolean;
  LW: Double;
begin
  // 1) Piano acoustic profile (high purity, zero drums)
  LPianoProf := DefaultAcousticProfile;
  LPianoProf.Valid := True;
  LPianoProf.HarmonicPurity01 := 0.96;
  LPianoProf.DynamicRange01 := 0.65;
  LPianoProf.DrumPresence01 := 0.01;
  LPianoProf.Pluckiness01 := 0.30;
  LPianoProf.SpaceTail01 := 0.55;
  LPianoProf.TimbreFamily := atfAcousticPiano;

  // 2) Stoner Rock acoustic profile (heavy guitar fuzz, real drums)
  LRockProf := DefaultAcousticProfile;
  LRockProf.Valid := True;
  LRockProf.HarmonicPurity01 := 0.05;
  LRockProf.DynamicRange01 := 0.08;
  LRockProf.DrumPresence01 := 0.42;
  LRockProf.GuitarFuzz01 := 0.54;
  LRockProf.Grit01 := 0.52;
  LRockProf.CymbalWash01 := 0.32;
  LRockProf.SpaceTail01 := 0.68;
  LRockProf.TimbreFamily := atfRockGuitar;

  LPianoGrid := MakeSyntheticGrid(12, 0);
  LRockGrid := MakeSyntheticGrid(12, 1);

  LPianoCorpus := LearnProductionCorpusFromGrid(LPianoGrid, LPianoProf, 'Scriabin Piano');
  Check(LPianoCorpus.Valid, 'Piano corpus must be valid');
  Check(LPianoCorpus.SourceBarCount = 12, 'Piano corpus bar count');
  Check(LPianoCorpus.AvgDrumHits < 0.01, 'DrumPresence01 gating must zero piano drum hits');
  Check((LPianoCorpus.TexWeights[SL_TEX_CHAMBER_POLY] + LPianoCorpus.TexWeights[SL_TEX_ARPEGGIO_FLOW]) > 0.70,
    'Piano corpus must learn chamber/arpeggio textures');
  WriteLn('Piano Corpus: ', SummarizeLearnedProductionCorpus(LPianoCorpus));

  LRockCorpus := LearnProductionCorpusFromGrid(LRockGrid, LRockProf, 'Stoner Rock');
  Check(LRockCorpus.Valid, 'Rock corpus must be valid');
  Check(LRockCorpus.AvgDrumHits > 4.0, 'Rock corpus must count real drum hits');
  Check((LRockCorpus.TexWeights[SL_TEX_POWER_RIFF] + LRockCorpus.TexWeights[SL_TEX_PALM_CHUG] +
         LRockCorpus.TexWeights[SL_TEX_HALFTIME_HEAVY]) > 0.60,
    'Rock corpus must learn rock guitar textures');
  WriteLn('Rock Corpus:  ', SummarizeLearnedProductionCorpus(LRockCorpus));

  LPianoBank := LearnMotifBankFromGrid(LPianoGrid, LPianoProf, 'Scriabin Piano');
  Check(LPianoBank.Valid and (Length(LPianoBank.Motifs) >= 1), 'Piano motif bank must mine motifs');
  WriteLn('Piano Bank:   ', SummarizeLearnedMotifBank(LPianoBank));
  WriteLn('  Motif 0:    ', SummarizeMotifItem(LPianoBank.Motifs[0]));

  LRockBank := LearnMotifBankFromGrid(LRockGrid, LRockProf, 'Stoner Rock');
  Check(LRockBank.Valid and (Length(LRockBank.Motifs) >= 1), 'Rock motif bank must mine motifs');
  WriteLn('Rock Bank:    ', SummarizeLearnedMotifBank(LRockBank));
  WriteLn('  Motif 0:    ', SummarizeMotifItem(LRockBank.Motifs[0]));

  // 3) Weighted 60/40 Multi-Graph Blend (60% Piano + 40% Stoner Rock!)
  LStyleA := DefaultLearnedStyleGraph;
  LStyleA.Valid := True;
  LStyleA.DonorLabel := 'Scriabin Piano';
  LStyleA.Profile := LPianoProf;
  LStyleA.ProductionCorpus := LPianoCorpus;
  LStyleA.MotifBank := LPianoBank;

  LStyleB := DefaultLearnedStyleGraph;
  LStyleB.Valid := True;
  LStyleB.DonorLabel := 'Stoner Rock';
  LStyleB.Profile := LRockProf;
  LStyleB.ProductionCorpus := LRockCorpus;
  LStyleB.MotifBank := LRockBank;

  LBlendedStyle := BlendStyleGraphs([LStyleA, LStyleB], [0.60, 0.40], True);
  LBlendedCorpus := LBlendedStyle.ProductionCorpus;
  LBlendedBank := LBlendedStyle.MotifBank;

  Check(LBlendedStyle.Valid, 'Blended style graph must be valid');
  Check(LBlendedCorpus.Valid, 'Blended production corpus must be valid');
  Check(LBlendedBank.Valid and (Length(LBlendedBank.Motifs) >= 2), 'Blended motif bank must contain motifs from both donors');
  Check(Abs((LBlendedCorpus.TexWeights[SL_TEX_CHAMBER_POLY] + LBlendedCorpus.TexWeights[SL_TEX_ARPEGGIO_FLOW]) -
            0.60 * (LPianoCorpus.TexWeights[SL_TEX_CHAMBER_POLY] + LPianoCorpus.TexWeights[SL_TEX_ARPEGGIO_FLOW])) < 0.02,
    'Exact 60% texture blend weight preserved');
  Check(Abs((LBlendedCorpus.TexWeights[SL_TEX_POWER_RIFF] + LBlendedCorpus.TexWeights[SL_TEX_PALM_CHUG] +
             LBlendedCorpus.TexWeights[SL_TEX_HALFTIME_HEAVY]) -
            0.40 * (LRockCorpus.TexWeights[SL_TEX_POWER_RIFF] + LRockCorpus.TexWeights[SL_TEX_PALM_CHUG] +
                    LRockCorpus.TexWeights[SL_TEX_HALFTIME_HEAVY])) < 0.02,
    'Exact 40% rock texture blend weight preserved');

  LHasPianoTag := False;
  LHasRockTag := False;
  LW := 0.0;
  for I := 0 to High(LBlendedBank.Motifs) do
  begin
    LW := LW + LBlendedBank.Motifs[I].Weight;
    if LBlendedBank.Motifs[I].SourceTag = 'Scriabin Piano' then LHasPianoTag := True;
    if LBlendedBank.Motifs[I].SourceTag = 'Stoner Rock' then LHasRockTag := True;
  end;
  Check(LHasPianoTag and LHasRockTag, 'Blended motif bank preserves provenance tags from BOTH donors');
  Check(Abs(LW - 1.0) < 0.01, 'Blended motif weights sum to 1.0');
  WriteLn('Blended 60/40:', SummarizeLearnedProductionCorpus(LBlendedCorpus));
  WriteLn('Blended Bank: ', SummarizeLearnedMotifBank(LBlendedBank));
  WriteLn('PASS: pythian.tests.wfc.style.learner');
end.
