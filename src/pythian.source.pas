(*
Copyright (c) 2026 mr-highball
SPDX-License-Identifier: LicenseRef-Pythian-NC-1.0
Pythian - noncommercial research and use with attribution.
Commercial use requires written permission. See LICENSE and NOTICE.md.
*)
unit pythian.source;

{$mode delphi}
{$H+}

interface

uses
  pythian.audio;

const
  SourceContractVersion = 1;

type
  { Mutable playback instance, owned by its caller. Keep its factory alive.
    Frequency is the played pitch in Hz. Mono returns equal left/right values.
    Exhaustion returns False and zeros; Reset restores initial playback state.
    NoteOff is independent of amplitude release and must be idempotent. }
  TAudioSource = class abstract
  public
    procedure Reset; virtual; abstract;
    procedure NoteOff; virtual;
    function ReadFrame(const AFrequencyHz: Double; out ALeft, ARight: Double): Boolean;
      virtual; abstract;
  end;

  { Immutable reusable definition. CreateSource returns a distinct caller-owned
    instance. A factory must outlive its instances. Range/cost checks do not
    allocate playback state; cost is conservative scalar work per frame. }
  TAudioSourceFactory = class abstract
  public
    function CreateSource(const ASampleRate: Integer; const ASeed: Cardinal): TAudioSource;
      virtual; abstract;
    procedure ValidateRange(const AMinimumHz, AMaximumHz: Double;
      const ASampleRate: Integer); virtual;
    function FrameCost(const ASampleRate: Integer): Integer; virtual; abstract;
    function Channels: Integer; virtual; abstract;
  end;

implementation

procedure TAudioSource.NoteOff;
begin
end;

procedure TAudioSourceFactory.ValidateRange(const AMinimumHz, AMaximumHz: Double;
  const ASampleRate: Integer);
begin
  ValidateAudioFormat(ASampleRate, Channels);
  RequireFinite(AMinimumHz, 'Minimum source frequency');
  RequireFinite(AMaximumHz, 'Maximum source frequency');
  if (AMinimumHz < 0) or (AMaximumHz < AMinimumHz) or (AMaximumHz >= ASampleRate * 0.5) then
  begin
    raise EAudio.Create('Source frequency range must be nonnegative and below Nyquist');
  end;
end;

end.
