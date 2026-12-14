# Pythian

**What can a new piece keep from a recording besides its sound?**

Pythian is a Pascal research project for learning musical relationships,
composing with [Wave Function Collapse (WFC)](https://github.com/mr-highball/wfc),
and playing the result with synthesized instruments. Start with one recording
or a collection. Explore which parts enter together, change a constraint,
then listen to what changes in the next take.

The instrumental workflow is experimental. A pitch in a mix can suggest
several parts, and a convincing performance can still miss the original
phrasing. Pythian keeps the proposed notes and the performed notes available
for comparison.

## How it works

| Layer | What it does |
| --- | --- |
| [Audio library](src/) | Measures timing, pitch and energy. Synthesizes voices, strings and percussion, routes effects and writes audio. Works independently of WFC. |
| [Musical graphs](adapters/wfc/) | Turn observations into weighted choices for form, rhythm, voicing and phrasing. WFC resolves compatible choices with a seed and optional constraints. |
| [Studio](tools/label-workbench/) | Pairs a browser interface written in Pascal with a native service for learning, generation and listening. |

## Render a phrase

With Free Pascal installed, save this as `phrase.lpr` in the checkout.
It plays four plucked notes over a bass note and saves a stereo WAV.
No recording, WFC checkout or audio device is needed for this example.

```pascal
program Phrase;
{$mode delphi}{$H+}
uses pythian.audio, pythian.engine, pythian.wave;

const
  Notes: array[0..3] of Integer = (60, 63, 67, 70);
var
  Synth: TPythianSynthEngine;
  Clip: TAudioClip;
  I: Integer;
begin
  Synth := TPythianSynthEngine.Create(44100, 2, 2026);
  try
    Synth.LoadBuiltInPatch(0, 'analog-bass');
    Synth.LoadBuiltInPatch(1, 'plucked-string');
    Synth.ScheduleNote(0, 36, 90, 0.0, 1.6);
    for I := 0 to High(Notes) do
      Synth.ScheduleNote(1, Notes[I], 84, I * 0.4, 0.35);
    Clip := Synth.RenderClip(2.2);
    try
      SaveWavePcm16('phrase.wav', Clip);
    finally
      Clip.Free;
    end;
  finally
    Synth.Free;
  end;
end.
```

Run `fpc -Fusrc phrase.lpr`, then run `./phrase` or `.\phrase.exe`.
For a fuller arrangement, try the [synth example](examples/pythian.example.synth.lpr).
For graph-based generation, initialize the WFC submodule with
`git submodule update --init vendor/wfc` and see the
[instrumental example](examples/pythian.example.instrumental.lpr).

## Explore a take in Studio

Choose recordings you have permission to use, learn a style, and generate
a take. Solo the bass against the drums, inspect a bar in X-Ray, then pin
a choice and compare another performance. Saved styles can also be blended.
How well a blend develops its own musical identity is an open research question.

[Architecture](docs/ARCHITECTURE.md) · [Composition controls](docs/COMPOSITION-DIRECTIONS.md) · [Build and packages](docs/PACKAGING.md) · [Research provenance](docs/PROVENANCE.md)

## Research and licensing

Noncommercial research, teaching, replication and creative use are welcome
with attribution. Please credit **[Pythian by mr-highball](https://github.com/mr-highball/pythian)**.
Commercial use requires prior written permission from the repository owner.
Read the [license](LICENSE) and [notices](NOTICE.md). WFC and inherited
MIT-licensed portions retain their original terms.
