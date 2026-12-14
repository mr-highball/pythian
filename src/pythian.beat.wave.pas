(*
Copyright (c) 2026 mr-highball
SPDX-License-Identifier: LicenseRef-Pythian-NC-1.0
Pythian - noncommercial research and use with attribution.
Commercial use requires written permission. See LICENSE and NOTICE.md.
*)
unit pythian.beat.wave;

{$mode delphi}
{$H+}

interface

uses pythian.progress,
  pythian.audio,
  pythian.analysis,
  pythian.activity,
  pythian.onset,
  pythian.onset.events,
  pythian.beat;

type
  TWaveBeatEvidence = record
    AnalysisOptions: TAnalysisOptions;
    ActivityOptions: TActivityOptions;
    LocationOptions: TOnsetLocationOptions;
    EventOptions: TOnsetEventOptions;
    Locations: TOnsetLocations;
    Events: TOnsetEventPlan;
    Observations: TBeatObservations;
    Grid: TBeatGridAnalysis;
  end;

{ Shared native onset-localization and pulse-ranking path. Retains every policy
  and admission decision. Source bytes/identity and candidate selection belong
  to the caller. No meter, downbeat or automatic confidence admission. }
function MeasureWaveBeats(const AClip: TAudioClip;
  const AOptions: TBeatGridOptions;
  const AProgress: TWorkProgressCallback = nil): TWaveBeatEvidence;

implementation

uses
  Math;

function MeasureWaveBeats(const AClip: TAudioClip;
  const AOptions: TBeatGridOptions;
  const AProgress: TWorkProgressCallback): TWaveBeatEvidence;
var
  LResult: TWaveBeatEvidence;
  LFeatures: TAudioFeatures;
  LPeak: Double;
  LIndex: Integer;
  LPoint: Integer;
begin
  if AClip = nil then
  begin
    raise EAudio.Create('Beat measurement requires a WAV clip');
  end;
  LResult := Default(TWaveBeatEvidence);
  LResult.Grid := EstimateBeatGrids(nil, AClip.SampleRate, AClip.FrameCount, AOptions, AProgress);
  LResult.AnalysisOptions := DefaultOnsetAnalysisOptions(AClip.SampleRate);
  LResult.ActivityOptions := DefaultActivityOptions;
  LResult.LocationOptions := DefaultOnsetLocationOptions(AClip.SampleRate);
  LResult.EventOptions := DefaultOnsetEventOptions(AClip.SampleRate);
  LFeatures := AnalyzeAudio(AClip, LResult.AnalysisOptions, AProgress);
  LResult.Locations := LocalizeAcousticOnsets(AClip, LFeatures, LResult.AnalysisOptions,
    LResult.ActivityOptions, LResult.LocationOptions, AProgress);
  LResult.Events := PlanOnsetEvents(LResult.Locations, AClip.FrameCount, LResult.EventOptions);
  SetLength(LResult.Observations, Length(LResult.Events.Bounds) - 2);
  LPeak := 0;
  for LIndex := 0 to High(LResult.Observations) do
  begin
    LPoint := LResult.Events.LocationIndices[LIndex + 1];
    LResult.Observations[LIndex].Frame := LResult.Locations[LPoint].Frame;
    LResult.Observations[LIndex].Weight := Sqrt(LResult.Locations[LPoint].EnergyRise);
    LPeak := Max(LPeak, LResult.Observations[LIndex].Weight);
  end;
  if LPeak > 0 then
  begin
    for LIndex := 0 to High(LResult.Observations) do
    begin
      LResult.Observations[LIndex].Weight := LResult.Observations[LIndex].Weight / LPeak;
    end;
  end;
  LResult.Grid := EstimateBeatGrids(LResult.Observations,
    AClip.SampleRate, AClip.FrameCount, AOptions, AProgress);
  Result := LResult;
end;

end.
