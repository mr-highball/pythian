(*
Copyright (c) 2026 mr-highball
SPDX-License-Identifier: LicenseRef-Pythian-NC-1.0
Pythian - noncommercial research and use with attribution.
Commercial use requires written permission. See LICENSE and NOTICE.md.
*)
unit pythian.mix.recipe;

{$mode delphi}{$H+}

interface

uses pythian.bus, pythian.effects.catalog, pythian.effects.rack;

type
  TEffectRecipes = TCatalogEffectRecipes;
  TPartMixRecipe = record
    Gain: Double;
    Pan: Double;
    BypassEffects: Boolean;
    Effects: TEffectRecipes;
  end;
  TPartMixRecipes = array of TPartMixRecipe;
  TStemMixRecipe = record
    Parts: TPartMixRecipes;
    StemGain: Double;
    MasterGain: Double;
    MasterEffects: TEffectRecipes;
    BypassEffects: Boolean;
    LimitOutputs: Boolean;
    CeilingDb: Double;
    LimiterReleaseSeconds: Double;
    { Explicit saved zero-input tail; no claim of infinite effect decay. }
    TailSeconds: Double;
  end;

function DefaultStemMixRecipe(const AParts: Integer): TStemMixRecipe;
function CopyStemMixRecipe(const ARecipe: TStemMixRecipe): TStemMixRecipe;
procedure ValidateStemMixRecipe(const ARecipe: TStemMixRecipe;
  const ASampleRate: Integer);
{ Owned graph. Inputs0..N-1 each run their effects exactly once, then feed both
  stem busesN..2N-1 and master2N through post-fader sends. Stems and master have
  independent output limiters. Changing pull boundaries never resets history.
  No I/O, WFC, device or browser dependency; caller owns the returned graph. }
function CreateStemMixGraph(const ARecipe: TStemMixRecipe;
  const ASampleRate: Integer): TBusGraph;
{ Owned graph with companion clean-acoustic input buses for multi-class dynamic
  orchestration. Layout:
    0..N-1           : Primary inputs (N = Length(ARecipe.Parts))
    N..N+P-1         : Companion clean-acoustic inputs (P = Length(ACleanParts) <= N)
    N+P..2*N+P-1     : Stem output taps (same N stems as CreateStemMixGraph)
    2*N+P            : Master bus
  Both primary input I and clean input N+I feed stem tap N+P+I and Master post-fader. }
function CreateDualClassStemMixGraph(const ARecipe: TStemMixRecipe;
  const ACleanParts: TPartMixRecipes; const ASampleRate: Integer;
  out ACleanBusOffset, AStemBusOffset, AMasterBus: Integer): TBusGraph;

{ Mix a separately rendered stereo performance into its stem and the master
  at the original block levels. Source and outputs start at the same frame. }
procedure AccumulateStemBlocks(const ASamples: array of Single;
  var AStem, AMaster: array of Single; const ABlockStart, ABlockLength: array of Int64;
  const ABlockGain: array of Single; const ACount: Integer;
  const ALevel, AMasterScale: Double);
{ Mix a separately rendered stereo performance into its stem and master using
  a frame-exact smoothed arc gain curve independent of stream block boundaries. }
procedure AccumulateStemFrames(const ASamples: array of Single;
  var AStem, AMaster: array of Single; const AFrameGain: array of Single;
  const AFrames: Int64; const ALevel, AMasterScale: Double);

implementation

uses pythian.audio, pythian.effects, pythian.effects.studio;

procedure AccumulateStemBlocks(const ASamples: array of Single;
  var AStem, AMaster: array of Single; const ABlockStart, ABlockLength: array of Int64;
  const ABlockGain: array of Single; const ACount: Integer;
  const ALevel, AMasterScale: Double);
var
  I: Integer;
  J, LStart, LEnd: SizeInt;
  LGain, LSample: Double;
begin
  if (ACount < 0) or (ACount > Length(ABlockStart)) or (ACount > Length(ABlockLength)) or
     (ACount > Length(ABlockGain)) then
    raise EAudio.Create('Missing stem block levels or clock');
  LEnd := 0;
  for I := 0 to ACount - 1 do
  begin
    if (ABlockStart[I] <> LEnd div 2) or (ABlockLength[I] <= 0) or
       (ABlockLength[I] > (Length(ASamples) - LEnd) div 2) or
       (ABlockLength[I] > (Length(AStem) - LEnd) div 2) or
       (ABlockLength[I] > (Length(AMaster) - LEnd) div 2) then
      raise EAudio.Create('Invalid stem block clock');
    LStart := LEnd;
    Inc(LEnd, SizeInt(ABlockLength[I]) * 2);
    LGain := ToFloat64(ABlockGain[I]) * ALevel;
    for J := LStart to LEnd - 1 do
    begin
      LSample := ToFloat64(ASamples[J]) * LGain;
      AStem[J] := AStem[J] + ToFloat32(LSample);
      AMaster[J] := AMaster[J] + ToFloat32(LSample * AMasterScale);
    end;
  end;
end;

procedure AccumulateStemFrames(const ASamples: array of Single;
  var AStem, AMaster: array of Single; const AFrameGain: array of Single;
  const AFrames: Int64; const ALevel, AMasterScale: Double);
var
  F, J: SizeInt;
  LGain, LSample: Double;
begin
  if (AFrames < 0) or (AFrames > Length(AFrameGain)) or
     (AFrames > Length(ASamples) div 2) or (AFrames > Length(AStem) div 2) or
     (AFrames > Length(AMaster) div 2) then
    raise EAudio.Create('Invalid per-frame stem arc length or clock');
  for F := 0 to SizeInt(AFrames) - 1 do
  begin
    LGain := ToFloat64(AFrameGain[F]) * ALevel;
    J := F * 2;
    LSample := ToFloat64(ASamples[J]) * LGain;
    AStem[J] := AStem[J] + ToFloat32(LSample);
    AMaster[J] := AMaster[J] + ToFloat32(LSample * AMasterScale);
    LSample := ToFloat64(ASamples[J + 1]) * LGain;
    AStem[J + 1] := AStem[J + 1] + ToFloat32(LSample);
    AMaster[J + 1] := AMaster[J + 1] + ToFloat32(LSample * AMasterScale);
  end;
end;

function OutputLimiterSettings(const ARecipe: TStemMixRecipe): TCatalogEffectSettings;
var
  LDefinition: TEffectDefinition;
  I: Integer;
begin
  Result := DefaultCatalogEffect(ceLimiter);
  LDefinition := EffectDefinition(ceLimiter);
  for I := 0 to High(LDefinition.Parameters) do
  begin
    if LDefinition.Parameters[I].Key = 'ceiling_db' then
    begin
      Result.Values[I] := ARecipe.CeilingDb;
    end
    else if LDefinition.Parameters[I].Key = 'release_ms' then
    begin
      Result.Values[I] := ARecipe.LimiterReleaseSeconds * 1000;
    end;
  end;
end;

function DefaultStemMixRecipe(const AParts: Integer): TStemMixRecipe;
var
  I: Integer;
begin
  if (AParts < 1) or (AParts > (MaximumBuses - 1) div 2) then
  begin
    raise EAudio.Create('Stem mix needs1..15 source parts');
  end;
  Result := Default(TStemMixRecipe);
  SetLength(Result.Parts, AParts);
  for I := 0 to High(Result.Parts) do
  begin
    Result.Parts[I].Gain := 1;
  end;
  Result.StemGain := 0.7;
  Result.MasterGain := 0.7;
  Result.LimitOutputs := True;
  Result.CeilingDb := -1;
  Result.LimiterReleaseSeconds := 0.08;
  Result.TailSeconds := 1;
end;

function CopyStemMixRecipe(const ARecipe: TStemMixRecipe): TStemMixRecipe;
var
  I: Integer;
begin
  Result := ARecipe;
  Result.Parts := Copy(ARecipe.Parts);
  for I := 0 to High(Result.Parts) do
  begin
    Result.Parts[I].Effects := CopyEffectRecipes(ARecipe.Parts[I].Effects);
  end;
  Result.MasterEffects := CopyEffectRecipes(ARecipe.MasterEffects);
end;

procedure ValidateStemMixRecipe(const ARecipe: TStemMixRecipe;
  const ASampleRate: Integer);
var
  I: Integer;
  J: Integer;
begin
  ValidateAudioFormat(ASampleRate, 2);
  if (Length(ARecipe.Parts) < 1) or
    (Length(ARecipe.Parts) > (MaximumBuses - 1) div 2) then
  begin
    raise EAudio.Create('Stem mix needs1..15 source parts');
  end;
  RequireFinite(ARecipe.StemGain, 'Stem gain');
  RequireFinite(ARecipe.MasterGain, 'Master gain');
  RequireFinite(ARecipe.TailSeconds, 'Effect tail');
  if (ARecipe.StemGain < 0) or (ARecipe.StemGain > 1) or
    (ARecipe.MasterGain < 0) or (ARecipe.MasterGain > 1) or
    (ARecipe.TailSeconds < 0) or (ARecipe.TailSeconds > 86400) then
  begin
    raise EAudio.Create('Mix output gains must be0..1; tail must be0..86400seconds');
  end;
  if (Length(ARecipe.MasterEffects) + Ord(ARecipe.LimitOutputs) > MaximumEffects) then
  begin
    raise EAudio.Create('Master effect chain exceeds the primary stage limit');
  end;
  if ARecipe.LimitOutputs then
  begin
    ValidateCatalogEffect(OutputLimiterSettings(ARecipe), ASampleRate);
  end;
  for I := 0 to High(ARecipe.MasterEffects) do
  begin
    ValidateCatalogEffect(ARecipe.MasterEffects[I].Settings, ASampleRate);
  end;
  for I := 0 to High(ARecipe.Parts) do
  begin
    RequireFinite(ARecipe.Parts[I].Gain, 'Part gain');
    RequireFinite(ARecipe.Parts[I].Pan, 'Part pan');
    if (ARecipe.Parts[I].Gain < 0) or (ARecipe.Parts[I].Gain > 1) or
      (ARecipe.Parts[I].Pan < -1) or (ARecipe.Parts[I].Pan > 1) or
      (Length(ARecipe.Parts[I].Effects) + Ord(ARecipe.Parts[I].Pan <> 0) > MaximumEffects) then
    begin
      raise EAudio.Create('Part gain must be0..1, pan must be-1..1, within the primary effect stage limit');
    end;
    for J := 0 to High(ARecipe.Parts[I].Effects) do
    begin
      ValidateCatalogEffect(ARecipe.Parts[I].Effects[J].Settings, ASampleRate);
    end;
  end;
end;

function CreateStemMixGraph(const ARecipe: TStemMixRecipe;
  const ASampleRate: Integer): TBusGraph;
var
  LSettings: array of TBusSettings;
  LGraph: TBusGraph;
  LCount: Integer;
  I: Integer;
  J: Integer;

  procedure AddOwned(const ABus: Integer; AEffect: TAudioEffect);
  begin
    try
      { Enforce dynamic mono-safe Side/Mid RMS guard on mix-bus stereo width
        stages so even pre-wide stereo stems never invert phase in mono. }
      if AEffect is TStereoWidthEffect then
        TStereoWidthEffect(AEffect).SetMaxSideRatio(0.72);
      LGraph.AddEffect(ABus, AEffect);
    except
      AEffect.Free;
      raise;
    end;
  end;

begin
  ValidateStemMixRecipe(ARecipe, ASampleRate);
  LCount := Length(ARecipe.Parts);
  SetLength(LSettings, LCount * 2 + 1);
  for I := 0 to High(LSettings) do
  begin
    LSettings[I] := Default(TBusSettings);
    if I < LCount then
    begin
      LSettings[I].Gain := ARecipe.Parts[I].Gain;
    end
    else if I < LCount * 2 then
    begin
      LSettings[I].Gain := ARecipe.StemGain;
    end
    else
    begin
      LSettings[I].Gain := ARecipe.MasterGain;
    end;
  end;
  LGraph := TBusGraph.Create(ASampleRate, LSettings);
  try
    for I := 0 to LCount - 1 do
    begin
      if not ARecipe.BypassEffects and not ARecipe.Parts[I].BypassEffects then
      begin
        for J := 0 to High(ARecipe.Parts[I].Effects) do
        begin
          if not ARecipe.Parts[I].Effects[J].Bypass then
          begin
            AddOwned(I, CreateCatalogEffect(ASampleRate, ARecipe.Parts[I].Effects[J].Settings));
          end;
        end;
      end;
      if ARecipe.Parts[I].Pan <> 0 then
      begin
        AddOwned(I, TStereoBalanceEffect.Create(ASampleRate, ARecipe.Parts[I].Pan));
      end;
      LGraph.AddSend(I, I + LCount, stPostFader, 1, 0);
      LGraph.AddSend(I, LCount * 2, stPostFader, 1, 0);
      if ARecipe.LimitOutputs then
      begin
        AddOwned(I + LCount, CreateCatalogEffect(ASampleRate, OutputLimiterSettings(ARecipe)));
      end;
    end;
    if not ARecipe.BypassEffects then
    begin
      for I := 0 to High(ARecipe.MasterEffects) do
      begin
        if not ARecipe.MasterEffects[I].Bypass then
        begin
          AddOwned(LCount * 2, CreateCatalogEffect(ASampleRate, ARecipe.MasterEffects[I].Settings));
        end;
      end;
    end;
    if ARecipe.LimitOutputs then
    begin
      AddOwned(LCount * 2, CreateCatalogEffect(ASampleRate, OutputLimiterSettings(ARecipe)));
    end;
    Result := LGraph;
  except
    LGraph.Free;
    raise;
  end;
end;

function CreateDualClassStemMixGraph(const ARecipe: TStemMixRecipe;
  const ACleanParts: TPartMixRecipes; const ASampleRate: Integer;
  out ACleanBusOffset, AStemBusOffset, AMasterBus: Integer): TBusGraph;
var
  LGraph: TBusGraph;
  LSettings: array of TBusSettings;
  LCount, LCleanCount, LTotalBuses, I, J: Integer;

  procedure AddOwned(const ABus: Integer; AEffect: TAudioEffect);
  begin
    try
      { Enforce dynamic mono-safe Side/Mid RMS guard on mix-bus stereo width
        stages so even pre-wide stereo stems never invert phase in mono. }
      if AEffect is TStereoWidthEffect then
        TStereoWidthEffect(AEffect).SetMaxSideRatio(0.72);
      LGraph.AddEffect(ABus, AEffect);
    except
      AEffect.Free;
      raise;
    end;
  end;

begin
  ValidateStemMixRecipe(ARecipe, ASampleRate);
  LCount := Length(ARecipe.Parts);
  LCleanCount := Length(ACleanParts);
  if (LCleanCount < 0) or (LCleanCount > LCount) then
    raise EAudio.Create('Clean companion parts cannot exceed primary part count');
  LTotalBuses := LCount * 2 + LCleanCount + 1;
  if LTotalBuses > MaximumBuses then
    raise EAudio.Create('Dual-class stem mix exceeds bus limit');
  ACleanBusOffset := LCount;
  AStemBusOffset := LCount + LCleanCount;
  AMasterBus := LCount * 2 + LCleanCount;
  SetLength(LSettings, LTotalBuses);
  for I := 0 to High(LSettings) do
  begin
    LSettings[I] := Default(TBusSettings);
    if I < LCount then
      LSettings[I].Gain := ARecipe.Parts[I].Gain
    else if I < AStemBusOffset then
      LSettings[I].Gain := ACleanParts[I - LCount].Gain
    else if I < AMasterBus then
      LSettings[I].Gain := ARecipe.StemGain
    else
      LSettings[I].Gain := ARecipe.MasterGain;
  end;
  LGraph := TBusGraph.Create(ASampleRate, LSettings);
  try
    for I := 0 to LCount - 1 do
    begin
      if not ARecipe.BypassEffects and not ARecipe.Parts[I].BypassEffects then
      begin
        for J := 0 to High(ARecipe.Parts[I].Effects) do
          if not ARecipe.Parts[I].Effects[J].Bypass then
            AddOwned(I, CreateCatalogEffect(ASampleRate, ARecipe.Parts[I].Effects[J].Settings));
      end;
      if ARecipe.Parts[I].Pan <> 0 then
        AddOwned(I, TStereoBalanceEffect.Create(ASampleRate, ARecipe.Parts[I].Pan));
      LGraph.AddSend(I, AStemBusOffset + I, stPostFader, 1, 0);
      LGraph.AddSend(I, AMasterBus, stPostFader, 1, 0);
      if ARecipe.LimitOutputs then
        AddOwned(AStemBusOffset + I, CreateCatalogEffect(ASampleRate, OutputLimiterSettings(ARecipe)));
    end;
    for I := 0 to LCleanCount - 1 do
    begin
      if not ARecipe.BypassEffects and not ACleanParts[I].BypassEffects then
      begin
        for J := 0 to High(ACleanParts[I].Effects) do
          if not ACleanParts[I].Effects[J].Bypass then
            AddOwned(ACleanBusOffset + I, CreateCatalogEffect(ASampleRate, ACleanParts[I].Effects[J].Settings));
      end;
      if ACleanParts[I].Pan <> 0 then
        AddOwned(ACleanBusOffset + I, TStereoBalanceEffect.Create(ASampleRate, ACleanParts[I].Pan));
      LGraph.AddSend(ACleanBusOffset + I, AStemBusOffset + I, stPostFader, 1, 0);
      LGraph.AddSend(ACleanBusOffset + I, AMasterBus, stPostFader, 1, 0);
    end;
    if not ARecipe.BypassEffects then
    begin
      for I := 0 to High(ARecipe.MasterEffects) do
        if not ARecipe.MasterEffects[I].Bypass then
          AddOwned(AMasterBus, CreateCatalogEffect(ASampleRate, ARecipe.MasterEffects[I].Settings));
    end;
    if ARecipe.LimitOutputs then
      AddOwned(AMasterBus, CreateCatalogEffect(ASampleRate, OutputLimiterSettings(ARecipe)));
    Result := LGraph;
  except
    LGraph.Free;
    raise;
  end;
end;

end.
