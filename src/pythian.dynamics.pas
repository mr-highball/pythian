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
unit pythian.dynamics;

{$mode delphi}
{$H+}

interface

const
  DynamicsVersion = 1;
  MaximumDynamicsMagnitude = 1E100;

type
  TCompressorSettings = record
    ThresholdDb: Double;
    Ratio: Double;
    KneeDb: Double;
    AttackSeconds: Double;
    ReleaseSeconds: Double;
    MakeupDb: Double;
  end;

  { Stereo-linked feed-forward peak compressor. Attack/release smooth positive
    gain reduction in dB. Times are one-pole time constants, zero is immediate. }
  TStereoCompressor = class
  strict private
    FSampleRate: Integer;
    FSettings: TCompressorSettings;
    FAttack: Double;
    FRelease: Double;
    FMakeupGain: Double;
    FLinearKneeLo: Double;
    FSlope: Double;
    FHalfKnee: Double;
    FInvTwoKnee: Double;
    FReductionDb: Double;
  public
    constructor Create(const ASampleRate: Integer; const ASettings: TCompressorSettings);
    procedure Reset;
    procedure SetSettings(const ASettings: TCompressorSettings);
    procedure Process(const ALeft, ARight: Double; out AOutputLeft, AOutputRight: Double);
    { Detector magnitude is external and nonnegative; channel linking remains shared. }
    procedure ProcessSidechain(const ALeft, ARight, ADetectorMagnitude: Double;
      out AOutputLeft, AOutputRight: Double);
    property ReductionDb: Double read FReductionDb;
  end;

  { Immediate linked sample-peak limiting, exponential linear-gain recovery.
    Zero latency; no intersample/true-peak guarantee and no lookahead. }
  TStereoPeakLimiter = class
  strict private
    FCeiling: Double;
    FRelease: Double;
    FGain: Double;
  public
    constructor Create(const ASampleRate: Integer; const ACeilingDb: Double = -1;
      const AReleaseSeconds: Double = 0.05);
    procedure Reset;
    procedure Process(const ALeft, ARight: Double; out AOutputLeft, AOutputRight: Double);
    property Gain: Double read FGain;
  end;

  { 4x oversampled stereo true-peak detector using a 12-tap windowed-sinc
    polyphase FIR interpolator (half-length latency = 6 frames). }
  TTruePeakDetector4x = class
  strict private
    FKernels: array[1..3, 0..11] of Double;
    FHistL: array[0..11] of Double;
    FHistR: array[0..11] of Double;
    FPos: Integer;
    procedure InitKernels;
  public
    constructor Create;
    procedure Reset;
    { Advances by one input frame, returns 4x true-peak magnitude centered at
      the frame delayed by 6 samples, and outputs that aligned frame. }
    function ProcessFrame(const ALeft, ARight: Double;
      out AAlignedLeft, AAlignedRight: Double): Double;
    class function LatencyFrames: Integer; static;
  end;

  { Broadcast-grade 4x oversampled lookahead true-peak brickwall limiter.
    Uses a sliding-minimum monotonic deque plus causal moving-average attack
    over the lookahead window for click-free, zero-overshoot limiting. }
  TTruePeakLimiter = class
  strict private
    FSampleRate: Integer;
    FCeiling: Double;
    FTargetCeiling: Double;
    FRelease: Double;
    FLookahead: Integer;
    FDetector: TTruePeakDetector4x;
    FDelayL: array of Double;
    FDelayR: array of Double;
    FDelayPos: Integer;
    FDequeIdx: array of Int64;
    FDequeVal: array of Double;
    FDequeHead: Integer;
    FDequeTail: Integer;
    FDequeCount: Integer;
    FSmoothBuf: array of Double;
    FSmoothPos: Integer;
    FSmoothSum: Double;
    FEnvGain: Double;
    FFrameIndex: Int64;
    FGain: Double;
    FMaxReductionDb: Double;
    procedure PushWindowMin(const AIndex: Int64; const AValue: Double);
    function CurrentWindowMin(const AMinIndex: Int64): Double;
  public
    constructor Create(const ASampleRate: Integer; const ACeilingDbTp: Double = -1.0;
      const AReleaseSeconds: Double = 0.08; const ALookaheadSeconds: Double = 0.002);
    destructor Destroy; override;
    procedure Reset;
    procedure Process(const ALeft, ARight: Double; out AOutputLeft, AOutputRight: Double);
    function LatencyFrames: Integer;
    property Gain: Double read FGain;
    property MaxReductionDb: Double read FMaxReductionDb;
  end;

  { Generic gain target smoothing. A Next call advances one sample interval. }
  TGainSmoother = class
  strict private
    FInitial: Double;
    FCurrent: Double;
    FTarget: Double;
    FCoefficient: Double;
  public
    constructor Create(const ASampleRate: Integer; const AInitialGain, ATimeSeconds: Double);
    procedure Reset;
    procedure SetTarget(const AGain: Double);
    function Next: Double; inline;
    property Current: Double read FCurrent;
    property Target: Double read FTarget;
  end;

function DefaultCompressorSettings: TCompressorSettings;
procedure ValidateCompressor(const ASettings: TCompressorSettings);
function CompressorReductionDb(const AInputDb: Double;
  const ASettings: TCompressorSettings): Double;

{ Fast IEEE-754 finite + dynamics-magnitude check without FPU NaN traps or
  managed string / SEH overhead on the per-sample hot path. }
function IsFiniteDoubleFast(const AValue: Double): Boolean; inline;
function IsWithinDynamicsMagnitude(const AValue: Double): Boolean; inline;

implementation

uses
  Math,
  pythian.audio;

const
  CDynamicsLn10Over20 = 0.11512925464970228420;
  {$ifndef pas2js}
  CMaxDynamicsMagnitudeBits = QWord($54B249AD2594C37D); { IEEE-754 binary64 for 1E100 }
  {$endif}

function IsFiniteDoubleFast(const AValue: Double): Boolean; inline;
begin
  {$ifndef pas2js}
  {$ifdef ENDIAN_LITTLE}
  Result := (PQWord(@AValue)^ and QWord($7FF0000000000000)) <> QWord($7FF0000000000000);
  {$else}
  Result := (not IsNan(AValue)) and (not IsInfinite(AValue));
  {$endif}
  {$else}
  Result := (not IsNan(AValue)) and (not IsInfinite(AValue));
  {$endif}
end;

function IsWithinDynamicsMagnitude(const AValue: Double): Boolean; inline;
begin
  {$ifndef pas2js}
  {$ifdef ENDIAN_LITTLE}
  Result := (PQWord(@AValue)^ and QWord($7FFFFFFFFFFFFFFF)) <= CMaxDynamicsMagnitudeBits;
  {$else}
  Result := (not IsNan(AValue)) and (not IsInfinite(AValue)) and
    (Abs(AValue) <= MaximumDynamicsMagnitude);
  {$endif}
  {$else}
  Result := (not IsNan(AValue)) and (not IsInfinite(AValue)) and
    (Abs(AValue) <= MaximumDynamicsMagnitude);
  {$endif}
end;

procedure RaiseDynamicsMagnitudeError(const AValue: Double);
begin
  RequireFinite(AValue, 'Dynamics sample');
  raise EAudio.Create('Dynamics sample exceeds magnitude bound');
end;

procedure CheckMagnitude(const AValue: Double); inline;
begin
  if not IsWithinDynamicsMagnitude(AValue) then
    RaiseDynamicsMagnitudeError(AValue);
end;

function TimeCoefficient(const ASampleRate: Integer; const ASeconds: Double): Double;
begin
  ValidateAudioFormat(ASampleRate, 1);
  RequireFinite(ASeconds, 'Dynamics time');
  if (ASeconds < 0) or (ASeconds > 60) then
  begin
    raise EAudio.Create('Dynamics time must be 0..60 seconds');
  end;
  Result := 0;
  if ASeconds > 0 then
  begin
    { Avoid reciprocal overflow for subnormal positive time constants. }
    if ASeconds * ASampleRate > 1E-6 then
    begin
      Result := Exp(-1 / (ASeconds * ASampleRate));
    end;
  end;
end;

function DefaultCompressorSettings: TCompressorSettings;
begin
  Result.ThresholdDb := -14;
  Result.Ratio := 4;
  Result.KneeDb := 6;
  Result.AttackSeconds := 0.005;
  Result.ReleaseSeconds := 0.15;
  Result.MakeupDb := 0;
end;

procedure ValidateCompressor(const ASettings: TCompressorSettings);
begin
  RequireFinite(ASettings.ThresholdDb, 'Compressor threshold');
  RequireFinite(ASettings.Ratio, 'Compressor ratio');
  RequireFinite(ASettings.KneeDb, 'Compressor knee');
  RequireFinite(ASettings.AttackSeconds, 'Compressor attack');
  RequireFinite(ASettings.ReleaseSeconds, 'Compressor release');
  RequireFinite(ASettings.MakeupDb, 'Compressor makeup');
  if (ASettings.ThresholdDb < -120) or (ASettings.ThresholdDb > 24) or
    (ASettings.Ratio < 1) or (ASettings.Ratio > 100) or
    (ASettings.KneeDb < 0) or (ASettings.KneeDb > 48) or
    (ASettings.AttackSeconds < 0) or (ASettings.AttackSeconds > 60) or
    (ASettings.ReleaseSeconds < 0) or (ASettings.ReleaseSeconds > 60) or
    (ASettings.MakeupDb < -24) or (ASettings.MakeupDb > 48) then
  begin
    raise EAudio.Create('Compressor settings outside threshold/ratio/knee/time/makeup bounds');
  end;
end;

function StaticReduction(const AInputDb: Double; const ASettings: TCompressorSettings): Double;
var
  LOver: Double;
  LSlope: Double;
begin
  LOver := AInputDb - ASettings.ThresholdDb;
  LSlope := 1 - 1 / ASettings.Ratio;
  if LOver <= -ASettings.KneeDb / 2 then
  begin
    Exit(0);
  end;
  if (ASettings.KneeDb > 0) and (LOver < ASettings.KneeDb / 2) then
  begin
    Exit(LSlope * Sqr(LOver + ASettings.KneeDb / 2) / (2 * ASettings.KneeDb));
  end;
  Result := LSlope * LOver;
end;

function CompressorReductionDb(const AInputDb: Double;
  const ASettings: TCompressorSettings): Double;
begin
  ValidateCompressor(ASettings);
  RequireFinite(AInputDb, 'Detector level');
  if Abs(AInputDb) > 2000 then
  begin
    raise EAudio.Create('Detector level magnitude must be at most 2000 dB');
  end;
  Result := StaticReduction(AInputDb, ASettings);
end;

constructor TStereoCompressor.Create(const ASampleRate: Integer;
  const ASettings: TCompressorSettings);
begin
  inherited Create;
  ValidateAudioFormat(ASampleRate, 2);
  FSampleRate := ASampleRate;
  SetSettings(ASettings);
  Reset;
end;

procedure TStereoCompressor.Reset;
begin
  FReductionDb := 0;
end;

procedure TStereoCompressor.SetSettings(const ASettings: TCompressorSettings);
var
  LAttack: Double;
  LRelease: Double;
begin
  ValidateCompressor(ASettings);
  LAttack := TimeCoefficient(FSampleRate, ASettings.AttackSeconds);
  LRelease := TimeCoefficient(FSampleRate, ASettings.ReleaseSeconds);
  FSettings := ASettings;
  FAttack := LAttack;
  FRelease := LRelease;
  FMakeupGain := Power(10.0, ASettings.MakeupDb / 20.0);
  FHalfKnee := ASettings.KneeDb * 0.5;
  if ASettings.KneeDb > 0.0 then
    FInvTwoKnee := 0.5 / ASettings.KneeDb
  else
    FInvTwoKnee := 0.0;
  FSlope := 1.0 - 1.0 / ASettings.Ratio;
  FLinearKneeLo := Power(10.0, (ASettings.ThresholdDb - FHalfKnee) / 20.0);
end;

procedure TStereoCompressor.Process(const ALeft, ARight: Double;
  out AOutputLeft, AOutputRight: Double);
var
  LDet: Double;
begin
  CheckMagnitude(ALeft);
  CheckMagnitude(ARight);
  LDet := Abs(ALeft);
  if Abs(ARight) > LDet then LDet := Abs(ARight);
  ProcessSidechain(ALeft, ARight, LDet, AOutputLeft, AOutputRight);
end;

procedure TStereoCompressor.ProcessSidechain(const ALeft, ARight,
  ADetectorMagnitude: Double; out AOutputLeft, AOutputRight: Double);
var
  LDetectorDb: Double;
  LOver: Double;
  LTarget: Double;
  LCoefficient: Double;
  LReduction: Double;
  LGain: Double;
  LLeft: Double;
  LRight: Double;
begin
  CheckMagnitude(ALeft);
  CheckMagnitude(ARight);
  CheckMagnitude(ADetectorMagnitude);
  if ADetectorMagnitude < 0 then
    raise EAudio.Create('Sidechain magnitude must be nonnegative');

  { Fast path when below knee threshold and release has completely settled:
    zero Log10, zero Exp/Power! Exact bit-equivalent to static reduction = 0. }
  if (FReductionDb <= 1e-12) and (ADetectorMagnitude <= FLinearKneeLo) then
  begin
    LLeft := ALeft * FMakeupGain;
    LRight := ARight * FMakeupGain;
    CheckMagnitude(LLeft);
    CheckMagnitude(LRight);
    FReductionDb := 0.0;
    AOutputLeft := LLeft;
    AOutputRight := LRight;
    Exit;
  end;

  if ADetectorMagnitude <= FLinearKneeLo then
    LTarget := 0.0
  else
  begin
    LDetectorDb := 20.0 * Log10(ADetectorMagnitude);
    LOver := LDetectorDb - FSettings.ThresholdDb;
    if LOver <= -FHalfKnee then
      LTarget := 0.0
    else if (FHalfKnee > 0.0) and (LOver < FHalfKnee) then
      LTarget := FSlope * Sqr(LOver + FHalfKnee) * FInvTwoKnee
    else
      LTarget := FSlope * LOver;
  end;

  if LTarget > FReductionDb then
    LCoefficient := FAttack
  else
    LCoefficient := FRelease;
  LReduction := LCoefficient * FReductionDb + (1.0 - LCoefficient) * LTarget;
  if LReduction < 1e-15 then
  begin
    LReduction := 0.0;
    LGain := FMakeupGain;
  end
  else
    LGain := Exp((FSettings.MakeupDb - LReduction) * CDynamicsLn10Over20);
  LLeft := ALeft * LGain;
  LRight := ARight * LGain;
  CheckMagnitude(LLeft);
  CheckMagnitude(LRight);
  FReductionDb := LReduction;
  AOutputLeft := LLeft;
  AOutputRight := LRight;
end;

constructor TStereoPeakLimiter.Create(const ASampleRate: Integer;
  const ACeilingDb, AReleaseSeconds: Double);
begin
  inherited Create;
  RequireFinite(ACeilingDb, 'Limiter ceiling');
  if (ACeilingDb < -60) or (ACeilingDb > 0) then
  begin
    raise EAudio.Create('Limiter ceiling must be -60..0 dBFS');
  end;
  FRelease := TimeCoefficient(ASampleRate, AReleaseSeconds);
  FCeiling := Power(10, ACeilingDb / 20);
  Reset;
end;

procedure TStereoPeakLimiter.Reset;
begin
  FGain := 1;
end;

procedure TStereoPeakLimiter.Process(const ALeft, ARight: Double;
  out AOutputLeft, AOutputRight: Double);
var
  LPeak: Double;
  LGain: Double;
  LLeft: Double;
  LRight: Double;
begin
  CheckMagnitude(ALeft);
  CheckMagnitude(ARight);
  LPeak := Abs(ALeft);
  if Abs(ARight) > LPeak then LPeak := Abs(ARight);
  if (FGain = 1.0) and (LPeak <= FCeiling) then
  begin
    AOutputLeft := ALeft;
    AOutputRight := ARight;
    Exit;
  end;
  LGain := 1.0 - FRelease * (1.0 - FGain);
  if LPeak > FCeiling then
  begin
    if (FCeiling / LPeak) < LGain then
      LGain := FCeiling / LPeak;
  end
  else if (1.0 - LGain) < 1e-12 then
    LGain := 1.0;
  LLeft := ALeft * LGain;
  if LLeft > FCeiling then LLeft := FCeiling else if LLeft < -FCeiling then LLeft := -FCeiling;
  LRight := ARight * LGain;
  if LRight > FCeiling then LRight := FCeiling else if LRight < -FCeiling then LRight := -FCeiling;
  FGain := LGain;
  AOutputLeft := LLeft;
  AOutputRight := LRight;
end;

{ TTruePeakDetector4x }

constructor TTruePeakDetector4x.Create;
begin
  inherited Create;
  InitKernels;
  Reset;
end;

procedure TTruePeakDetector4x.InitKernels;
const
  CN = 12;
  CHalf = 6;
var
  LPhase, K: Integer;
  LFrac, LX, LWin, LSinc, LSum: Double;
begin
  for LPhase := 1 to 3 do
  begin
    LFrac := LPhase * 0.25;
    LSum := 0.0;
    for K := 0 to CN - 1 do
    begin
      { Distance from fractional sample position (CHalf - 1 + LFrac) to tap K }
      LX := (CHalf - 1 + LFrac) - K;
      if Abs(LX) < 1E-12 then
        LSinc := 1.0
      else
        LSinc := Sin(Pi * LX) / (Pi * LX);
      { Blackman window across 12 taps centered around the interpolation interval }
      LWin := 0.42 - 0.5 * Cos(2.0 * Pi * (K + 0.5) / CN) +
        0.08 * Cos(4.0 * Pi * (K + 0.5) / CN);
      FKernels[LPhase, K] := LSinc * LWin;
      LSum := LSum + FKernels[LPhase, K];
    end;
    if Abs(LSum) > 1E-12 then
      for K := 0 to CN - 1 do
        FKernels[LPhase, K] := FKernels[LPhase, K] / LSum;
  end;
end;

procedure TTruePeakDetector4x.Reset;
var
  K: Integer;
begin
  for K := 0 to 11 do
  begin
    FHistL[K] := 0.0;
    FHistR[K] := 0.0;
  end;
  FPos := 0;
end;

class function TTruePeakDetector4x.LatencyFrames: Integer;
begin
  Result := 6;
end;

function TTruePeakDetector4x.ProcessFrame(const ALeft, ARight: Double;
  out AAlignedLeft, AAlignedRight: Double): Double;
var
  LPhase, K, LIdx, LAlignedIdx: Integer;
  LSumL, LSumR, LPeak: Double;
begin
  CheckMagnitude(ALeft);
  CheckMagnitude(ARight);
  FHistL[FPos] := ALeft;
  FHistR[FPos] := ARight;

  { Oldest sample in ring is at (FPos + 1) mod 12; aligned center tap (K = 5) is
    6 samples behind the newly written sample at FPos. }
  LAlignedIdx := (FPos + 6) mod 12;
  AAlignedLeft := FHistL[LAlignedIdx];
  AAlignedRight := FHistR[LAlignedIdx];
  LPeak := Max(Abs(AAlignedLeft), Abs(AAlignedRight));

  for LPhase := 1 to 3 do
  begin
    LSumL := 0.0;
    LSumR := 0.0;
    LIdx := FPos + 1;
    for K := 0 to 11 do
    begin
      if LIdx >= 12 then Dec(LIdx, 12);
      LSumL := LSumL + FHistL[LIdx] * FKernels[LPhase, K];
      LSumR := LSumR + FHistR[LIdx] * FKernels[LPhase, K];
      Inc(LIdx);
    end;
    if Abs(LSumL) > LPeak then LPeak := Abs(LSumL);
    if Abs(LSumR) > LPeak then LPeak := Abs(LSumR);
  end;

  Inc(FPos);
  if FPos >= 12 then FPos := 0;
  Result := LPeak;
end;

{ TTruePeakLimiter }

constructor TTruePeakLimiter.Create(const ASampleRate: Integer;
  const ACeilingDbTp, AReleaseSeconds, ALookaheadSeconds: Double);
begin
  inherited Create;
  ValidateAudioFormat(ASampleRate, 2);
  RequireFinite(ACeilingDbTp, 'True-peak limiter ceiling');
  RequireFinite(ALookaheadSeconds, 'True-peak limiter lookahead');
  if (ACeilingDbTp < -60) or (ACeilingDbTp > 0) then
    raise EAudio.Create('True-peak limiter ceiling must be -60..0 dBTP');
  if (ALookaheadSeconds < 0.0005) or (ALookaheadSeconds > 0.02) then
    raise EAudio.Create('True-peak limiter lookahead must be 0.5..20 ms');

  FSampleRate := ASampleRate;
  FCeiling := Power(10, ACeilingDbTp / 20);
  { -0.04 dB internal detection margin prevents tiny gain-slope intersample ripples }
  FTargetCeiling := FCeiling * 0.9954;
  FRelease := TimeCoefficient(ASampleRate, AReleaseSeconds);
  FLookahead := Max(8, Round(ASampleRate * ALookaheadSeconds));
  FDetector := TTruePeakDetector4x.Create;
  SetLength(FDelayL, FLookahead);
  SetLength(FDelayR, FLookahead);
  SetLength(FDequeIdx, FLookahead + 2);
  SetLength(FDequeVal, FLookahead + 2);
  SetLength(FSmoothBuf, FLookahead);
  Reset;
end;

destructor TTruePeakLimiter.Destroy;
begin
  FDetector.Free;
  inherited Destroy;
end;

procedure TTruePeakLimiter.Reset;
var
  I: Integer;
begin
  FDetector.Reset;
  for I := 0 to FLookahead - 1 do
  begin
    FDelayL[I] := 0.0;
    FDelayR[I] := 0.0;
    FSmoothBuf[I] := 1.0;
  end;
  FDelayPos := 0;
  FDequeHead := 0;
  FDequeTail := 0;
  FDequeCount := 0;
  FSmoothPos := 0;
  FSmoothSum := FLookahead;
  FEnvGain := 1.0;
  FFrameIndex := 0;
  FGain := 1.0;
  FMaxReductionDb := 0.0;
end;

function TTruePeakLimiter.LatencyFrames: Integer;
begin
  { 6 frames from 4x FIR interpolator + (FLookahead - 1) frames from lookahead buffer }
  Result := TTruePeakDetector4x.LatencyFrames + FLookahead - 1;
end;

procedure TTruePeakLimiter.PushWindowMin(const AIndex: Int64; const AValue: Double);
var
  LCap, LBack: Integer;
begin
  LCap := Length(FDequeIdx);
  while FDequeCount > 0 do
  begin
    LBack := FDequeTail - 1;
    if LBack < 0 then LBack := LCap - 1;
    if FDequeVal[LBack] >= AValue then
    begin
      FDequeTail := LBack;
      Dec(FDequeCount);
    end
    else
      Break;
  end;
  FDequeIdx[FDequeTail] := AIndex;
  FDequeVal[FDequeTail] := AValue;
  Inc(FDequeTail);
  if FDequeTail >= LCap then FDequeTail := 0;
  Inc(FDequeCount);
end;

function TTruePeakLimiter.CurrentWindowMin(const AMinIndex: Int64): Double;
var
  LCap: Integer;
begin
  LCap := Length(FDequeIdx);
  while (FDequeCount > 0) and (FDequeIdx[FDequeHead] < AMinIndex) do
  begin
    Inc(FDequeHead);
    if FDequeHead >= LCap then FDequeHead := 0;
    Dec(FDequeCount);
  end;
  if FDequeCount > 0 then
    Result := FDequeVal[FDequeHead]
  else
    Result := 1.0;
end;

procedure TTruePeakLimiter.Process(const ALeft, ARight: Double;
  out AOutputLeft, AOutputRight: Double);
var
  LAlignedL, LAlignedR, LPeak4x, LReqGain, LWinMin, LSmoothGain: Double;
  LOutL, LOutR, LGrDb: Double;
  LReadPos: Integer;
begin
  LPeak4x := FDetector.ProcessFrame(ALeft, ARight, LAlignedL, LAlignedR);
  if LPeak4x > FTargetCeiling then
    LReqGain := FTargetCeiling / LPeak4x
  else
    LReqGain := 1.0;

  { Write aligned frame into lookahead delay ring; sample delayed by (FLookahead - 1)
    sits at (FDelayPos + 1) mod FLookahead so that when FLookahead consecutive holds
    have filled the moving average, the ramp completes on that exact sample. }
  FDelayL[FDelayPos] := LAlignedL;
  FDelayR[FDelayPos] := LAlignedR;
  LReadPos := FDelayPos + 1;
  if LReadPos >= FLookahead then LReadPos := 0;
  LOutL := FDelayL[LReadPos];
  LOutR := FDelayR[LReadPos];
  Inc(FDelayPos);
  if FDelayPos >= FLookahead then FDelayPos := 0;

  { Sliding window minimum over FLookahead samples + exponential release }
  PushWindowMin(FFrameIndex, LReqGain);
  LWinMin := CurrentWindowMin(FFrameIndex - FLookahead + 1);
  if LWinMin < FEnvGain then
    FEnvGain := LWinMin
  else
    FEnvGain := 1.0 - FRelease * (1.0 - FEnvGain);
  if FEnvGain > LWinMin then
    FEnvGain := LWinMin;

  { Causal moving average across FLookahead samples produces smooth linear attack
    that reaches <= LReqGain at the exact instant the delayed peak exits }
  FSmoothSum := FSmoothSum - FSmoothBuf[FSmoothPos] + FEnvGain;
  FSmoothBuf[FSmoothPos] := FEnvGain;
  Inc(FSmoothPos);
  if FSmoothPos >= FLookahead then FSmoothPos := 0;
  LSmoothGain := FSmoothSum / FLookahead;
  if LSmoothGain > 1.0 then LSmoothGain := 1.0
  else if LSmoothGain < 0.0 then LSmoothGain := 0.0;

  FGain := LSmoothGain;
  if FGain < 1.0 then
  begin
    LGrDb := -20.0 * Log10(Max(1E-12, FGain));
    if LGrDb > FMaxReductionDb then
      FMaxReductionDb := LGrDb;
  end;

  AOutputLeft := Max(-FCeiling, Min(FCeiling, LOutL * FGain));
  AOutputRight := Max(-FCeiling, Min(FCeiling, LOutR * FGain));
  Inc(FFrameIndex);
end;

constructor TGainSmoother.Create(const ASampleRate: Integer;
  const AInitialGain, ATimeSeconds: Double);
begin
  inherited Create;
  FCoefficient := TimeCoefficient(ASampleRate, ATimeSeconds);
  SetTarget(AInitialGain);
  FInitial := AInitialGain;
  Reset;
end;

procedure TGainSmoother.Reset;
begin
  FCurrent := FInitial;
  FTarget := FInitial;
end;

procedure TGainSmoother.SetTarget(const AGain: Double);
begin
  RequireFinite(AGain, 'Target gain');
  if (AGain < 0) or (AGain > 16) then
  begin
    raise EAudio.Create('Target gain must be 0..16');
  end;
  FTarget := AGain;
end;

function TGainSmoother.Next: Double;
begin
  if FCurrent <> FTarget then
    FCurrent := FTarget + FCoefficient * (FCurrent - FTarget);
  Result := FCurrent;
end;

end.
