# Persistent instrumental synthesis

[Home](../README.md) · [Finite runtime](INSTRUMENTAL.md) · Stream task — DONE · [Studio](OPERATOR-STUDIO.md)

The library and deployed Studio use bounded WFC-to-instruments streaming.
**Studio accepts2seconds–24hour plans**, defaulting to two minutes, with seven-file
output estimates and disk admission. An actual learned hour completes and plays/
seeks in the browser with its retained original provider/seed. Ordinary two-minute
generation, close/reopen and24hour admission/cancel also pass. A complete24hour
render and recording-derived style quality are not claimed. The standalone
example below uses explicitly authored material.

## Musical graph and performance

```mermaid
flowchart LR
  subgraph W[One bounded musical graph]
    C[Context pass] --> H[Harmony / rhythm passes]
    H --> V[Named pitched voices]
    H --> D[Named percussion passes]
    H --> Q
    V --> Q[Harmonic coverage witnesses]
  end
  W --> P[Persistent Pascal instruments / buses / effects]
```

Each musical window defaults to **16 time cells**, each half a quarter note.
Version5 put context, harmony, rhythm, ordered pitched roles, percussion and
harmonic coverage proofs in the companion's primary joint voices graph.
Each pass has the current window's `N × 1 × 1` shape; vocabulary sizes and
coverage-pass counts come from the actual models. Each drum is a named auxiliary
sequence pass constrained by the same rhythm and its declared hit preferences.
Known full-window restrictions propagate backward and forward before upstream
choices. Temporal propagation, graph compilation and binary arc support are
owned by primary WFC. There is no source-grain renderer or copied solver.

`TInstrumentalMusicStream` in `pythian.wfc.instrumental.stream` uses the
companion's primary joint musical graph. Models and pitched instruments are
borrowed; the stream owns its percussion recipes. Neutral articulation retains
one private planning window, the shared model frontier and explicit future
constraints. Only the returned prefix commits; provisional suffix choices are
discarded together. Sparse future edits cannot change committed cells.
The runtime/schema version, seed, segmentation, clock, context binding, models
and recipes define replay. Fresh choices can change across runtime versions;
previous recordings, decision journals and their actual lineage remain preserved.

### Repeated figures and uncertain tempo

A fast subdivision and a slower pulse can both explain a recording.
When the full-window estimate has confidence from 0.08 up to 0.25
(exclusive), the [tempo estimator](../src/pythian.acoustic.profile.pas)
checks the strongest pulse and its 3:2 and 2:3 alternatives. It looks
for a pulse and a longer return near three or four pulses. Both must
recur in the combined, low and high onset signals. The search allows
one hop of band misalignment and a quarter pulse of drift over the
longer figure. At least three figure lengths must fit in the window.
The strongest product of the two supports wins.

This can resolve a competing clock. It cannot identify the written
meter. A difference within the two-hop search radius keeps the finer
estimate for the subsequent octave check. A change can only lower the
reported confidence. Clip X-Ray and Learn use the same estimator.
See [window and output clocks](COMPOSITION-DIRECTIONS.md#reading-the-learned-tempo)
before comparing the result to a recording.

### Follow recorded entrances

**Follow entrances** is experimental. It starts on in Learn and in
generation from a saved style. To compare a take with and without the
opening, keep the recording or style, seed, instruments and levels fixed.
Leave Learned Groove on and clear Follow entrances for the second run.
An older style without entry evidence needs to be learned again for
this comparison.

In **Score & X-Ray**, **WFC entrances** shows the bar where each part
can start playing. The first bar is numbered 1. Select an entry to loop
its bar and the preceding bar, when available. A shared button means
two parts can enter together. The performed score shows their actual
first notes, which might come later. The buttons use the take's bar
clock. An entrance at a quarter of a two-minute recording can come
near 15 seconds in a one-minute composition.

Pythian compares contiguous provider windows within each recording.
It looks for a louder passage with stronger low-register activity,
sharper articulation or clearer percussion. Each cue records a relative
position, the strength of the change and the opening level relative
to that passage. These are suggestions for bass, lead and drums. A
change in attack softness alone cannot identify the lead instrument.

The entry graph can keep a part available from the start or let it
join near the proposed change. Simultaneous low-register and percussion
rises can share a decision. The harmony carries the quieter opening.
A joining part still follows the usual note, hold and rest decisions.
The original score remains available for comparison. Blends combine
the evidence for each role according to its support.

A single provider window, a source with no qualifying change or a gap
in its measured windows provides no entrance cue. The pass also skips
pinned arrangements, a selected opening hook, an isolated mix without
harmony, split vocals and multi-chapter plans. Disabling Learned Groove
skips the pass. For the independent switch in a job request, set
`multi_graph.disable_learned_entries` to `true`.

### What the source activity panel counts

In Score & X-Ray, open **Source activity** for a newly learned take.
Each provider window contributes its full proposal grid once, before
weighting. These totals describe the recording analysis. The score below
shows what the instruments played. For the subset admitted to the
primary musical model, use each provider window's `admitted_cells`.

A step can have periodic pitch, spectral pitch, measured silence or
unreadable pitch. A proposed bass and chord match when the first bass
tone has the pitch class of a chord tone. The counts include held notes.
They do not measure transcription accuracy. A single resonant sound can
suggest several parts. A drum candidate can coexist with unreadable pitch.
Only windows eligible for percussion contribute to the learned drum
patterns. A candidate does not require a performed hit.

In the bar view, a question mark means that the pitch was unreadable.
WFC may choose sound or a rest there. A cross marks measured silence.
For a bar with a bass pattern, a measured rest stays a rest. Styles record
missing pitch in the optional `unknown_steps` bit mask. Bit zero is the
first step. If some valid bars lack pitch, `step_coverage` carries the
observed fraction at each of the eight positions. Pooling and reblending
weight bass and chord attack rates by this fraction. Older styles have
no such evidence and keep their original rates. Learn again from the
recording to recover missing observations.

### How Studio measures instrument colour

The [acoustic profile](../src/pythian.acoustic.profile.pas) reads
up to six seconds at the sample rate of each analysis clip. The
harmonic clip supplies the low, middle and upper bands. The
percussive clip supplies the percussion band and drum descriptors.
Each can fall back to the original clip if its input is absent or
too short. The frequency bands overlap. They describe the available
sound and guide automatic instrument choices. They cannot establish
which instrument played a note.

New profiles use measurement policy v16. Playlist analysis v19
invalidates earlier window keys. If a profile is missing or
incompatible, Studio runs the normal separation and clock analysis
again for that window. A saved style can still carry v15 measurements.
Blending profiles with different measurement histories records
`mixed`. Reopening a style preserves the available evidence.
Learn again from the recording to refresh it. See the
comparison.

On a fresh playlist learn with all instruments set to automatic,
Studio can fit the initial harmony envelope to a native-rate
middle-band measurement. The recording must have a faster rise and
retain less of the peak than the catalog instrument. The [fit](../src/pythian.instrument.fingerprint.pas)
shortens the attack by the measured rise difference, capped by
the loss of sustain. Decay, sustain level and release scale by the
ratio of the measured levels retained 140–260 ms after a peak. The
scale cannot go below one half. This is an experimental way to
keep chord tails from covering the next attack.

The fitted envelope belongs to the saved sound. It does not change
the notes, their gates or the effects. The fit skips layered instruments,
custom gate curves, acoustic and guitar paths, explicit designs and
older or mixed measurement histories. WFC can still choose a different
instrument for a bar. See the listening comparison.

## Known note spans and articulation

The portable performance stream and retained decision journal share
`pythian.music.articulation`. Studio generation and replay
use the primary instrumental stream. The clock of a committed musical plan
can differ from the performed attacks after subdivisions and embellishments.

Gate percentage shortens a **complete note**, including actual following holds.
The performed gate is `max(1, floor(span × percent / 100))` sample frames. A
sustained attack's logical span ends at its next actual attack/rest or the true
music end. A one-shot instrument instead uses its known recipe gate, independent
of later logical rests. Subsequent holds retain the attack's frozen timing and
do not restart a released envelope. Effects and release tails continue normally.

The WFC adapter commits real planning prefixes until each shortened attack in
the head prefix has a known end. These are actual frozen future decisions, not
the solver's disposable suffix. `ArticulationLookaheadCells` defaults to512 and
must be at least `SegmentCells`, at most512. The limit bounds committed queued
cells, not the solver window or all transient copies. An unresolved note whose
next prefix exceeds that limit fails explicitly before publishing the head;
it never guesses the note length or buffers a whole requested track. Neutral100%
does not need this extra queue. `PlannedCells` includes all frozen prefixes;
`MaximumQueuedCells` reports the actual peak and queued cells cannot be edited.

Decision records v3 retain each attack's mode, full span and exact gate offset,
alongside expression, provider tokens and frame lengths. Journal framing remains
v1; older v1/v2 decision records retain their original semantics. Reader/writer
continuity checks reject contradictory holds/rests or an incomplete declared
span. Replay passes these exact saved offsets to the primary scheduler, without
solving or inferring a new duration. Unknown shortened sustained attacks reject;
callers with a complete span can supply `MakeMusicAttackGate` explicitly.

Decision record v4 adds a 0 or 1 `JoinPrevious` field after each gate.
Only a single-note attack can request a join. The field expresses a
fingering preference and leaves the gate length alone. The performance
writer uses v4 when a chunk requests a join. Earlier chunks can coexist
in the same journal and supply no preference. A guided edit that splits
a note retains the request at the attack. In X-Ray, `join_previous`
marks a requested note in the preview. `score.lead_join_requests` counts
requests for the enabled lead over the validated performed track. Zero
counts and unavailable tracks omit the field.

### Shorten a performed part

In Re-Render, **Note length** applies a maximum to bass, harmony and lead
independently. Choose **Apply lengths only** to render a separate take
with the original sounds and mix. At 100% a part keeps its existing releases.
Return to the parent to undo a shorter setting. This action needs a saved
performed journal with gate support. It does not rerun composition or learn
from the edit. See [the same request over MCP](STUDIO-MCP.md#compare-note-lengths).

`LimitPerformedNoteLengths` in [music decisions](../src/pythian.music.decisions.pas)
walks the performed cells in order. The next attack, rest or end of music
closes the span. A repeated pitch starts a new span even when it requests
a join. The cap is measured from the cell start, preserving the original
attack delay and signed strum. A gate that already ends sooner stays intact.
An edit that would shift an attack or require more than 512 pending cells
fails explicitly. The separate replay reader accepts at most 256 cells per
chunk. Neither bound describes the physical player's audio buffers.

The child keeps its nominal decisions and publishes a new performed receipt
when the gates change. A later replay checks that receipt against the
immediate parent before rendering. X-Ray's `score.performed[].notes[]`
includes an absolute `release_frame` on known gates, including subsequent
holds. The piano roll ends the note at that frame. An instrument or effect
may still ring afterwards. The chord release display reports the position
within the release step, which can differ from the percentage of the whole note.

Passage history and restore use the selected take's performed receipt
when present. On an identical clock a change to a release counts even
when the written notes match. The solo card shows each recorded player
and adds the saved recipe when the actual instrument differs. The recipe
can come from automatic selection. Default values for the editor never
stand in for a missing recipe.

### When the lead and bass move together

A guitar attack and sounding bass can agree at several changes even
when a passing note or rest interrupts the run. Keep this evidence
with the individual recording example. It survives pooling, blending
and saving. A repeating pitch, missing step or unrelated example
cannot establish a moving link.

After WFC chooses a theme's notes, intersect its retained backing
accents with the example's observed matches. Use moving lead attacks
at a shared bass and harmony step. Two distinct pitch classes must
support a consistent offset between the lead and backing origins.
The lead uses the octave of that offset nearest the register request.
Its passing notes keep their intervals. Existing range limits still
apply to the performed line.

The fit ignores dropped steps, already shared lead anchors and the
invented half of a new answer. Apply the same transposition to that
answer without labeling it as a recording match. Explicit openings,
replies, disabled learned groove and older styles without evidence
retain their previous path. [Studio's lead plan](COMPOSITION-DIRECTIONS.md#how-the-lead-fits-both-bars)
shows which steps determined the fit. These are proposals from a mix.

### Replaying a saved mix

For a direct comparison, change one instrument control on a saved
take and listen to the other five tracks before judging the change.
The graph shows rounded values. The renderer needs the original
values and the frame at which each change took effect.

New six-stem Studio renders with a solved production graph retain
`production_playback` in the completed stream plan. Its version,
sample rate, frame count and ordered events are covered by the
existing plan hash. Each bar records the filter target and actual
effect settings, including the delay in seconds. Each distinct
volume target records the first output frame that used it. Studio
also keeps the rendering precision of the source measurements.

A follow-up reports `production_playback_restored`. When true it
uses the original targets and the current sound choices. The bus
gain smoother advances once per stereo frame. Physical performances
use the gain at the end of each original audio block. Kick ducking
and effect tails respond to newly played samples. They can change
other parts when the kick changes. The final limiter sees the new mix.

A performed journal already corrected by the harmony guard keeps
its pitches during sound changes and Song Excerpt playback. A
logical score or an edit that splices in logical notes can still
require the guard. A guard enabled after generation can still act.

- Older plans without these events keep the legacy mixing path.
  Studio cannot recover exact sends from the rounded graph. A
  malformed or mismatched record fails playback.
- The record covers six-stem renders. Master-only streaming keeps
  its bounded window. Rebuilding dynamic mixes after an inpaint
  or revert can take longer because published stems already contain
  the filter and sends. Studio renders fresh input for those effects.
- The playback record describes production settings. It does not
  train a style or replace the decision journals. See the
  same-score comparison.

### A second guitar on the same score

On the pedalboard of a physical clean, crunch, fuzz or jazz guitar,
try **Second guitar** (Experimental). Begin at zero, play a Song
Excerpt, then try 65% at the same cue. Use **Apply Rig** and
re-render a child to hear it with the band. The second player has
another set of strings, body, pickup, amp and cabinet. This costs
another physical simulation. Zero keeps the solo performance and
skips that work.

Both guitars follow the same hand plan including strums, connected
slides, bends and measured movement. The first keeps its original
instrument and timing. For the second, the section player varies
the pick angle, position and strength and offsets the entrance by
4–14 ms. A gap longer than 20 ms allows a new entrance offset.
The same seed reproduces these choices. None of these differences
are observations of a second musician in the recording.

The control sets the second player's relative amplitude before
panning. At 100% both get equal weight. The measured midrange
stereo width guides their separation. Without an acoustic profile
the spread defaults to 60%. Each channel's two squared gains sum
to one. Listen in mono too, since the two strings can reinforce
or partially cancel one another.

The ensemble varies individual strings by up to 3.2 cents. The
section now applies each player's offset to initial tension by
multiplying by two raised to the offset in cents divided by 600.
That preserves the instrument's existing tuning. The shared fix
also applies to bowed sections. Previously only the stored detuning
changed for those strings, leaving the initial tension untouched.

See [Studio and MCP controls](STUDIO-MCP.md#preview-a-second-guitar)
and the listening comparison.

### Pickup and pedal

The physical fuzz guitar models an unbuffered pedal input in
parallel with the guitar controls. Its authored full-wet input
resistance is 56 kΩ. The connected conductance scales with the
fuzz amount. A setting of one third is equivalent to 168 kΩ across
the controls. This damps the pickup resonance before distortion.
The recording can influence the amount of fuzz. It supplies no
estimate of component values.

Set `Amp.FuzzInputOhm` to zero for a buffered input. A disconnected
amp or a bypassed fuzz pedal also removes the load. The pickup keeps
its original volume pot setting. This differs from the microphone
gain applied by Pick dynamics. See the listening check.

### Pick dynamics on a fuzz guitar

In Studio, open the pedalboard for a physical **Fuzz guitar**.
Play a Song Excerpt and compare **Pick dynamics** at 0%, 50% and
100%. At zero the amp and cabinet supply their usual compression.
At 100% more of the onset and decay of the vibrating string reach
the mix. The control is independent of recorded pitch and tone
motion. A preset that removes the fuzz also removes this effect.

The physical rig tracks the magnetic pickup's squared voltage
with a 5 ms smoother and follows that reading with a 115 ms
smoother. Both run at the string simulation rate. Take the square
root of the ratio of fast to slow power, adding 0.00001 to both
powers to return to unity in silence. Cap that ratio at 1.75.
Blend from unity by the requested depth times the smaller of
0.60 and twice the pedal amount. The resulting gain stays within
0.40–1.45. Apply the same gain to both microphones after taking
the feedback force. String vibration, amp drive and feedback
remain independent of the slider.

This authored response applies to the physical fuzz guitar with
an amp, cabinet, at least three preamp stages and pedal amount
above 0.002. It uses the simulated pickup signal. The style bank
supplies no fitted amplifier parameters. See the
comparison and
[preview settings](STUDIO-MCP.md#preview-pick-dynamics).

### When a fretted note dies early

At fret 12, the string on each side of the fret has the same
length. At fret 19 the unused side is close to twice the length of
the played side. In both cases, a vibration that leaks past the
fret can excite the unused string and disappear into the damping
under the finger. A symptom is an unusually thin note between two
healthy ones, even with the amp bypassed.

The [string solver](../src/pythian.phys.strings.sav.pas) uses the
geometric speaking length for pressed frets. A fret between grid
points permits a change of slope inside a cell. The solver estimates
the missing displacement per unit force from the interpolation
weights and the stiffness of the string. It adds the finger's
compliance, caches the result at the stop and applies the force to
both directions of vibration at the same time as the string tension.
The unused side still has finger damping. Light harmonic touches
and fretless fingering keep their separate contact rules.

This affects physical bass and rhythm guitar as well as lead. Playing
a saved WAV keeps the original sound. Rendering a saved performance
again with this solver can change the sound even with identical notes.
See the fretted string comparison.

### A quick turn over one chord

A learned theme can move with the bass and finish over a held chord.
The learner stores the moving pitches relative to the first moving
pitch and the stationary ones relative to the chord. Compare the
two reference points in the key established by the bass links.
Keep a split attack and the next attack together only if both
survive selection, both pitch classes agree with the same example
and the shared backing stays on one pitch. Fit the notes and their
subdivisions in range together. The harmony player keeps its part.

When the proposed next attack is exactly an octave from the first,
WFC can return to the earlier pitch if that shortens the interval
from the last subdivision. Each reading has one vote. A rising or
falling register request adds one vote to the reading in its
direction. A return depends on its unchanged predecessor, so two
adjacent attacks cannot both substitute the earlier note. This is
a choice of interpretation. A leap can be intentional.

In `theme_line.turn`, `steps` lists the supported attacks,
`octave_choices` lists the ambiguous landings and `returns` lists
those that used the closer pitch. Indices start at zero. The
decision belongs to the generated phrase. It never edits the
learned example. Variations and separately composed answers keep
their own ending rules.

### Match phrasing across two bars

In the Learn options or saved style controls, open **Parts, learned layers
and phrasing** and enable **Match phrasing**. It starts off. Switching off either
**Learned Groove** or **Learned Motifs** clears it. For a native Studio
Learn request, set the Boolean `instrumental.multi_graph.match_phrase_backing`.
Saved style generation reads `multi_graph.match_phrase_backing` at the
request root. Compare the same seed and players with the flag absent.
Relearn old styles to collect the new observations. Existing styles
without them still play.

Each new motif example may carry `backing_v1` with the split frame between
the bars and sixteen steps of evidence from that occurrence, captured
before pooling. Known steps, silence, bass attacks, held bass and the three
drum lanes have separate masks. The low eight bits belong to the first bar.
Do not infer a rest from a missing observation.

For each eligible melody slot, compare the two planned grooves to one
occurrence from the same recording and sample clock. A step counts once
if the bass gesture agrees and at least one of the same drum lanes strikes.
The product of the two counts measures cross-bar pairs. Use the strongest
single occurrence. An example with only first-bar matches cannot borrow
a second bar from another example. Reserve one unit of the existing WFC
weight for every eligible slot, scale the rest by one plus its pair count,
then normalize within that recording's eligible choices. The solver retains
alternatives. Pins, a directed hook and incomplete pairs take precedence.
Within a directed opening, the same switch can preserve a
[repeated rhythm](COMPOSITION-DIRECTIONS.md#repeated-rhythms-inside-an-opening)
from the focused example. To require that rhythm, set
`directions.require_figure` to true with a focus end time and keep
both learned layers enabled. Either setting influences the opening
splice. The bass and drums make their own decisions.

X-Ray's lead detail shows the two planned match counts and the change in
relative WFC weight for a chosen learned phrase. The phrase records
`input_groove_a`, `input_groove_b` and `backing_preferences_v1` for
inspection. Counts describe the pattern during selection. The rhythm
solver and performance can still rest, move or sustain a note. Listen to
the actual parts before drawing conclusions about resemblance.

### Drums when the arrangement thins out

On an unpinned `arc_drop` bar with a valid recording range and known
kit, the rhythm lattice offers the selected pattern's kick, snare and
hat strokes alongside rests. Strength and density influence the choice.
The bar may be silent. The stream skips automatic turnaround hits and
reports a failed collapse. Muted parts, explicit breakdowns, pinned
arrangements and the existing low-evidence path keep their own rules.
Evolution releases its temporary repair locks before rhythm planning.
Only actual operator bar pins remain marked. See the
two listening comparisons.

### Keeping a bass and chord answer

Each mined groove carries proposals from one bar. When the acoustic
profile cannot support a drum pattern, the bar can still teach timing
through a measured chord attack or a proposed bass attack with low-band
evidence. These examples carry `kit_unknown` in the style. They contribute
no local percussion hits, fills or measured rests. WFC can still draw on
other percussion evidence. An operator mute takes precedence.

Regular bars with and without a drum pattern divide the available places
in proportion to their group weights, keeping at least one example from
each group when both occur. The lo-fi comparison
shows how a release can reach the child this way.

In the bar comparison, **Source example** identifies the representative
that supplied the pattern. Studio shows its time range in the original
recording and the first eight characters of the recording ID. Inspect
the phrase with `studio_job_xray` for `bar_source_v1`. It gives the
recording SHA-256 in `source_id`, plus `sample_rate`, `first_frame`
and the exclusive `end_frame`. The learner uses the original cell
boundaries and window offset. It never uses the generated tempo to
estimate missing times. Older patterns and grids without a usable
clock or recording ID omit the range. A similar bar can contribute
weight without becoming the representative. See the
recording and replay check.

Similar drum parts can support different answers. When grouping bars
within a recording, keep the eight positions of bass and chord attacks
and holds, missing observations, chord release presence, bass carry
options and measured silences distinct. Accent changes can still share
an example. A representative supplies the fine timing. This grouping
does not reconstruct every played note.

When there are more examples than places, the [learner](../adapters/wfc/pythian.wfc.style.learner.pas)
selects whole bars twice. It first chooses within a window, then
across all the windows with eligible grooves. Up to two fills can
share the eight places with regular bars. Each group is considered
separately. A missing fill leaves room for another regular bar.

For each group, the learner counts the attacks of the three drum
parts, bass and chord attacks and holds, bass carry options, chord
releases and measured silence. It counts each event by step and
across the whole bar. The weighted averages describe what one bar
of that group usually contains. When choosing the fourth example,
for instance, the learner looks for the bar that brings the four
bars' combined counts closest to four times those averages. It
minimizes the sum of squared differences. Earlier rank breaks ties.

A discarded example shares its weight among the closest selected
bars in the same group. Only the weight moves. The selected bar
keeps its own velocities, estimated rolls, releases and silences.
This gives varied windows a chance to reach WFC. A small bank
can still miss a rare rhythm. Blending previously saved styles
retains the existing parent weighting and ranking rules. See
the two-attack comparison.

A learned groove between two matching bars survives the WFC solve.
A retry for a difficult arrangement keeps fills apart unless the pins
ask for adjacent fills. Both drum and groove pins can request a fill.
The [Studio groove view](COMPOSITION-DIRECTIONS.md#arrange-by-bar)
compares the selection with the performed score.

When a lead phrase leaves space, the arranger can request a fill.
That request ends with the production solve. Only operator pins
stay locked for the rhythm solve. On an unpinned fill with positive
snare evidence, the [rhythm graph](../adapters/wfc/pythian.wfc.rhythm.lattice.pas)
offers the selected pattern's snare steps, including optional ghost
notes. It scales the number of main strokes by the bar's drum density,
up to the number of available attacks. The kit can substitute a tom
on eligible steps if both hands are free. Explicit step pins, measured
silences, a drop and a directed wait still constrain the result.
The player adds no extra roll between these strokes. With no observed
snare in the selected fill, the usual turnaround remains available.

In an ordinary chord part, the WFC groove choice carries the selected
bar's eight proposed chord steps alongside the bass and kit. The
proposals share the grid's downbeat shift. The selected bar contributes
timing, while the generated score supplies pitch and voicing. An attack
can have a canonical velocity, especially in a dense mix. The player
uses the relative frequency of that accent to shape its level.

When another part needs a triplet or gallop, each backing part follows
its own evidence. A measured bass rest stays silent. A proposed hold
can still become an attack when the sounding pitches change. A delayed
entry keeps its place in the triplet. A gated pad also respects a
measured chord hold. Pin the matching triplet, gallop or gated texture
to request extra strikes. A drum pin alone leaves those choices alone.
If one part lacks a proposal, it can still use the automatic pattern.
See the bass comparison.

When automatic orchestration selects a synth with an observed middle
band, the accent describes the whole chord. For two or more notes the
player multiplies the attack expression by the largest note velocity
divided by the square root of the sum of squared velocities. Three
equally strong notes each get about 58% of the original expression.
The score keeps the individual velocities and the performance journal
keeps the resulting percentage. This estimates how separate synth
voices add together. It cannot recover an isolated chord level from
the recording. Physical strings, pinned bars, authored fallbacks and
holds bypass this adjustment.

With an older style or a missing step the previous articulation rules
still apply. A hold across incompatible pitches requires a fresh attack.
A backing break can silence the part. Explicit chops, chamber counterpoint
and arpeggio flow keep their own articulation. See the [Studio
comparison](COMPOSITION-DIRECTIONS.md#arrange-by-bar) and [compact MCP
fields](COMPOSITION-DIRECTIONS.md#stage-a-change-through-mcp).

The optional `chord_releases_v1` recording sidecar stores estimates
on the original step clock. Six observations per step compare the
power still present in 125–1190 Hz bins with the body of the attack.
The first measurement is centred one quarter of a step after onset.
At 48 kHz the analyser normally uses 4096 frames. If the attack
or any connected hold is shorter than twice that window, it uses
2048 frames for the entire chord. This keeps the reference and
later readings in the same frequency bins. An unknown step or one
too short for the smaller window ends the observation.

The detector looks for a sustained loss of at least three quarters
of the reference power. An isolated dip, missing step or inaudible
reference gives no reason to shorten a note. Older clocked sidecars
can be enriched from the bound recording. Older saved patterns play
without a proposed release.

A selected release marks a transition to rest within a known step,
including a held step. The player splits that interval and queues
the exact remainder. Other pitched voices continue, and later
subdivisions retain their clock. A competing short gate or delayed
attack can prevent a split. A new bar, new chord or explicit break
takes precedence. Acoustic decay can continue into a score rest,
especially on the final chord. The listening record
compares the performed decisions with the rendered guitar.

Experimental proposal policy v14 compares the three parts of a triplet
separately. A weaker onset can request a join into just the second
(`CLgfJoinSecond`) or third (`CLgfJoinThird`) note. A silent part breaks
the connection on either side. The existing `CLgfLegato` flag still
requests both joins for a triplet and the single join for a pair.
Each request travels on the corresponding performed attack in v4.
These are estimates from the mix. They do not identify a fingering.

### When the lead meets the bass

A moving pickup can precede a run where bass and lead share pitch
classes. The two observations use different starting pitches. The
[phrase adapter](../adapters/wfc/pythian.wfc.hook.pas) aligns their
offsets at the first shared attack. The next shared steps follow
the bass intervals. A rest ends the run.

To choose the octave, each example needs the first shared attack and
at least one different moving pitch in the run. The moving attacks
must agree with the shared offsets after transposition to the same
key. Missing or incompatible examples have no vote. The player tries
octaves above the solved root, keeping the pickup, shared line and
subdivisions together within MIDI 40–82. It minimizes the total
absolute distance from the example pitches adjusted by the WFC
register shift. Ties favor the lower fit.

This applies to ordinary learned phrases with groove enabled. Directed
hooks, explicit replies and selected theme lines retain their own
rules. Without a supported fit the existing player keeps the shared
lead two octaves above the bass. A mixed recording can support a
relationship without identifying the instruments that played it.

### Physical drum channels

Studio records the performed drum hits while the first mixer pass is
running. The simulated kit arrives later. The
[physical drum renderer](../src/pythian.phys.drum.render.pas) returns
three raw stereo channels. For a fresh kit, generation and saved-score
replay call `MixPhysicalDrumStems` with the output's scaled six-part
recipe. It selects Kick, Snare and Hat in that order, including toms
and auxiliary strikes on their assigned channels.

Each selected part runs its effects, balance, fader and stem output
stage on the [same graph implementation](../src/pythian.mix.recipe.pas)
as other parts. History spans the full render including the effect tail.
Bypass leaves pan and channel gain active. The output recipe already
includes the operator's level setting. An unchanged kit reused from a
parent job is already mixed. Neither operation needs a second pass
through the faders.

The resulting taps join the existing master and stem buffers before
dynamic sends and final output protection. Studio does not run the
master recipe again on the kit. With dynamic mixing, the kick also
drives the envelope that can attenuate other parts. An isolated
instrument can therefore sound different even with identical notes.

In Studio settings, `physical_drums` accepts `on`, `off`, `auto`
or a Boolean. An explicit choice works independently of physical
strings within the supported render length. A saved audio file keeps
its original sound. Rendering an old score again can now reveal a
drum effect that its earlier audio missed.

### Chord attacks in a selected bar

Select a bar in Studio. **Estimated chord rolls** lists the source
proposal by step, earlier register and time between registers. The
piano roll follows the saved performance. The two can differ when
WFC chooses a different texture, a role rests or the player has only
one note. A measured spread cannot tell us which string was picked
or which instrument played it.

The experimental [backing measurement](../src/pythian.music.backing.pas)
compares the energy just before a proposed chord with the part of
its spectrum that persists through the start of the chord. It works
per frequency bin, combining stereo powers from 125 to 1190 Hz.
At least 12% of the sustained power must be new. For timing, each
side of 380 Hz must also contribute at least 12% of the new power.
Every 5 ms the learner checks when each region reaches half of its
new power and stays there for another two hops. Only separations
of 5–40 ms give a direction. A drum under a sustained note or two
instruments arriving separately can still mislead this estimate.

In a saved style, `chord_attacks_v1` is optional in each retained
groove. Its eight entries are zero for missing evidence or a pair
`[level, spread_ms]`. Level is RMS in millionths of full scale.
Positive spread means low first, negative means high first and zero
means no usable order. A hold or rest cannot carry a pair.
Older styles keep their previous fallback. When the source is
available to a playlist, an old or invalid cache entry can be
measured again on its existing grid.

The [stream](../adapters/wfc/pythian.wfc.instrumental.stream.pas)
uses the pattern WFC selected. With two or more measured attacks,
each measured level scales its proposed velocity relative to their
RMS, within 0.5–1.25 times the proposed velocity. This replaces the
step-frequency accent estimate on those attacks. The player divides
the observed spread across the actual gaps between tones. An explicit
signed stroke also sets pick direction. This applies to authored
strokes too. In the absence of a direction the usual player choices
remain available.

### Hearing the same theme twice

For a recurring theme or contrast, the player remembers the bass and
chord pitches at each step of its four bars. On a return, the new
rhythm chooses when to play and how hard. A gap in either visit
prevents that part from borrowing a pitch there. The fourth bar of a
theme variation stays free for a new ending. Compare the score with
the performance in the return check.

### Saving attack timing

[Decision record v8](../src/pythian.music.decisions.pas) adds two
integer frame counts to each gate. `DelayFrames` is the nonnegative
offset from cell start. `StrumStepFrames` is the signed spacing
between consecutive tones. A negative step starts the last tone
first. Both are zero on holds and rests. A single tone cannot have
spacing. Before writing, the player fits the offsets within the cell
and any known gate. The decoder rejects out-of-range timing.
Versions 1–7 retain their existing layout and imply zero explicit
offsets. Timing previously omitted from a recording cannot be
recovered from those records.

Studio reads this timing when performing a saved score, scaling a
tone excerpt or splicing a passage. The performed X-Ray preview gives
`attack_offset_frames` on delayed notes and hits. Add it to the
cell's `start_frame` to locate the attack. Lead entry times already
include the initial delay. These are score times. They do not
measure acoustic peaks or the sound of an automatically chosen strum.

### Sparse hat articulation

In Studio, open **Modeled instruments** on a physical take. Select
**Hat** to hear it alone. Select a count such as **Open hat** to
cue 150 ms before the strike. Repeat to move through its occurrences
and wrap. Playback keeps its current part and pause state. A cue
outside a loop clears that loop. A total extending beyond the
performed preview stays plain text.

The experimental [measurement](../src/pythian.music.backing.pas)
uses short stereo power spectra around an existing hat proposal.
It looks for an attack in two upper bands and compares their
envelopes at 50–80 and 100–130 ms. A simultaneous snare, a strong
second rise, a missing source window or a sample rate below 32 kHz
leaves the strike unclassified. A longer decay suggests a possible
articulation. It does not identify a particular cymbal.

The clocked sidecar stores `hat_decays_v1` as 0 unknown, 1 short
or 2 ringing. Older sidecars with a usable clock can be measured
again from the recording. In saved styles, `hat_decay_prob` and
`hat_ring_prob` give frequencies per valid bar for each of the eight
aligned steps. Both carry the same parent weights in a blend.
Unknown observations add to neither frequency.

For a solved sparse rhythm, an optional 8×1 [WFC pass](../adapters/wfc/pythian.wfc.rhythm.lattice.pas)
called `hat_decay` offers a longer decay only at an unpinned closed
stroke with positive ringing evidence. The fraction of measured
strikes that ring at that step weights the choice. A closed stroke
remains possible. The limit is one open stroke per bar, including
pins. The physical hat uses key 46 instead of 42 at the same
strength. Any following closed subdivision still plays. Existing
one-shot kits address their zones by velocity. No evidence leaves
the original sparse solution alone.

On a fuller pattern the same pass can shorten an unpinned open hat,
ride or crash. If every classified strike on that step was short,
the graph chooses a closed hat. If some rang, the ratio
`hat_ring_prob / hat_decay_prob` weights keeping the original stroke.
All ringing, missing or invalid observations leave it alone. The pass
skips measured-kit-only bars and cannot add hits. A shortened stroke
uses the kit's closed articulation and velocity range. The original
accent still determines timing and subdivisions, including after the
step is pinned for another solve.

### When the backing leaves room for the lead

Experimental. For each clocked cell, compare the bass and lower mids
against two stronger cells within six steps on each side. Consecutive
strong steps qualify. If they straddle one softer step, both strong
steps must independently show the bass contrast. Compare the mid
bands against the pair's mean power. The middle step must keep at
least a quarter of that bass power and half the power in each mid
band. Two isolated hits cannot establish the backing.

At least a tenth of the reference power must remain. Require about 9 dB
of bass loss and a smaller share of both bands in the mix. A plain
fade does not qualify. Require either 5 dB of loss in the broad mid
band or 3 dB there plus 5 dB and a reduced share in the narrower band.
The filters use 145, 360 and 600 Hz cutoffs. A lead ringing above the
narrow band can otherwise obscure a break.

Require two whole steps. A short bass note can rise in pitch and
disappear in the average. Exclude a step from this count if the
first quarter carries more energy than the remaining three quarters
in both the bass and lower mids. Extend the start by one step only
if its final three quarters also pass on both sides. Compare stable 160–500 Hz
spectral power from two points in the preceding step with the first
two steps of the break. If at least half persists in both, treat it
as a continuing voice and withhold the break. This check needs enough
time and signal for a comparison. It cannot isolate individual players.

Studio stores these observations as `backing_contrast_v3`. On the
next learn, clocked windows missing them use the recording to refresh
the break evidence, dependent pitch pairs and reply links. Saved
performances retain their original decisions.

WFC can choose to play through. When a learned reply ends in a hold,
carry the last performed pitch or pair through its written ties,
including the last attack inside a subdivision. If the returning
harmony would force a pitch change, release the note. This avoids
creating a new attack on the return. Shared lines and new attacks
keep their own rules. [Cue a reply in Studio](COMPOSITION-DIRECTIONS.md#hear-a-reply-without-directing-an-opening).

### Connecting notes across steps

The experimental [connection measurement](../src/pythian.music.connections.pas)
looks at neighboring attacks one to four semitones apart. It needs matching
moving harmonic observations on both sides. It checks 10 ms bins around
the measured entry, or the regular subdivision when timing is missing.
A gap or a sharp rise in high frequencies argues for separate attacks.
A second instrument in the same band can mask or imitate either cue.

Studio keeps this extra evidence in the optional `lead_connections_v1`
array on the clocked gesture sidecar. Each byte holds only the requested
attacks in that step. The second and third notes use the flags above.
Bit 64 (`CLgfJoinFirst`) asks to approach the first note from the last
subdivision of the previous step. Missing or invalid arrays can be
measured again from the bound recording. Opening a saved style alone
cannot supply new evidence.

The WFC motif keeps these preferences with the notes. Its first step
cannot import an approach from a different phrase. During performance,
the incoming interval must still fit after transposition, and the
previous part must have one sounding note. A different contour, a
rest or a double stop can break the connection. The physical player
makes the final decision about string, reach and timing.

### Changing strings without a gap

For a clean, crunch, fuzz or hollowbody electric guitar, the
[performer](../src/pythian.phys.performer.fretted.pas) checks the
two neighboring gestures after selecting their strings. When a single
pick on a different string starts exactly as the previous single note
ends, the player touches the old string to stop it. The
[rig](../src/pythian.phys.rig.pas) applies its existing rest damper to
the departing string at the written end. The new pick still goes
through the same pickup, amp and cabinet.

An overlap, a gap, a multi-note stroke on either side or another note
on the same string keeps its normal release. A pull-off or slide can
still use energy in the previous note. This is a physical realization
of the performed gate. It needs no additional WFC decision or stored
timing field.

### Choosing a string after a rest

The same pitch can sound quite different on two strings. The electric
guitar can now use [tone readings](#tone-motion-on-a-picked-note) to
pick a starting position. It tries this at the start of a performance
and after at least half a second of rest across all playable strings.
It considers up to four single notes. A chord, a step over four
semitones or a gap outside the legato window ends the search. At least
two attacks must have measurements. The first one can be missing.

For each string that can fret the figure, the player estimates which
harmonics the pick will excite and the pickups will hear. The estimate
uses the vibrating length and pick and pickup positions. It considers
up to twelve harmonics through 3100 Hz. It compares the predicted
center of energy to each measured third, ignoring missing readings.
The player averages the absolute difference in octaves. Above fret 17
each extra fret at the start costs one semitone of fit. Within a
semitone of the best score, the lower starting fret wins. This is a
playing preference. Higher frets remain available.

This is an experimental estimate before distortion. A transposed
pitch can have its fundamental above the entire measured range.
The position guides the usual reach and connection checks. It
cannot identify which string the musician actually played. Without
enough evidence the hand follows its usual travel rules.

### Played lead dynamics

[Lead attack dynamics](COMPOSITION-DIRECTIONS.md#compare-the-leads-touch)
sets how much of each performed velocity reaches the instrument.
The lead rig stores `attack_dynamics` in the range 0 to 1. A missing
value gives 1. For a played velocity *v* and depth *d*, the player
uses `80 + (v - 80) * d`. The physical player adjusts the force on
a copy of the attack. The scheduled synth takes an integer velocity,
rounding ties up. The saved decisions, timing, pitch and tone curves
stay intact. Held notes keep their original attack. An accent can
change the patch's response as well as its level.

An observed pitch or tone curve travels with the original attack.
The attack velocity may also include inference and player choices.
Setting depth to 1 preserves those choices. It cannot recover the
original performer's picking force. The separate
[pick dynamics](#pick-dynamics-on-a-fuzz-guitar) control adjusts the
fuzz amp's response.

When a pitched attack goes to a scheduled synth, the player validates
its gate and translates the physical one-shot release on a local copy.
A held synth voice can continue through the following cell. Explicit
durations, joins and the binding rules for drums remain in force.

Studio now saves the adaptive timbre parameters at the precision used
for playback. New and replayed transfers use the same effect builder.
Only a change to the requested alignment percentage rescales a saved
transfer. Earlier takes with rounded parameters remain readable, but
their missing precision cannot be reconstructed.

### Tone motion on a picked note

Decision record v5 appends three integer frequencies to the attack gate
after `JoinPrevious`. They describe the center of energy of matching
harmonic peaks in the first, middle and last thirds of a single note.
Zero marks an unmeasured third. Values outside 70–3100 Hz are rejected
except for zero. In v5 and v6 only an attack can carry a curve. Earlier decisions
play without measured tone. A guided edit keeps the curve on the
original onset. An excerpt uses the new attack length after resampling.

Experimental proposal policy v15 measures these centers using the same
series that supported the moving pitch. Each subdivision draws its own
measurements. When every subnote has at least two supporting feature
hops, its relative RMS scales the step velocity between 50% and 150%.
The performed note stores the resulting velocity. The style and gesture
cache preserve each measured attack as three frequencies followed by
its accent percentage. A zero percentage leaves the split accents to
the fallback player. Older styles lack these measurements.

The physical renderer follows the curve on a single amplified lead
player after the cabinet, before room effects. Each player has separate
filter state. The three measurements sit at the midpoints of the
thirds. Between adjacent readings the target moves linearly. At a gap
the nearest measurement holds only to the edge of its own third.
A missing third or a release fades the filter out. The player smooths
the frequency and effect depth with a 12 ms time constant. A broad
resonance follows the measured group of harmonics. For a measured first
third, the pick also comes through a high-pass path that rises over
2 ms and decays with a 16 ms time constant. A requested legato join
skips that transient. The
[Studio motion control](COMPOSITION-DIRECTIONS.md#listen-for-tone-motion)
changes its depth independently of the amp and pitch decisions.

If a measured center lies below the new note's nominal fundamental,
the amplified lead adds the smallest common offset in Hz that brings
the lowest observation up to that fundamental. Zero still denotes a
gap. Each attack and each measured hold get their own offset so a
later observation cannot affect an earlier attack. Stored evidence,
the displayed source curve and pitch choices stay unchanged. The
offset applies only to the cabinet signal's moving filter. See the
register comparison.

### Tone motion during a hold

Decision record v7 uses the v6 layout. It can also carry `ToneHz` on
a single-note hold. A rest still cannot have a curve. Only attacks
can request a join, pitch motion or known release. Older record
versions reject tone changes on holds. A recorded hold can carry
a measurement even when the attack had none.

The [physical ledger](../src/pythian.phys.render.pas) attaches these
updates to the open string at absolute performance frames. The
initial curve runs until the first update. Each following one runs
to the next update or the end of the note. The filter state continues
across updates without repeating the pick. A subdivision for another
part leaves the tone clock alone. Information after an exact release
cannot start or extend a string.

On an amplified lead, the effective fuzz amount scales a parallel
soft-clipped signal from the moving filter. A shared stereo power
estimate keeps its level relative to the player. The saturator uses
first-order antiderivative antialiasing. The clean path at zero fuzz
uses the linear filter. At zero tone motion both paths are bypassed.
These are synthesis choices. The recording supplies the frequency
measurements, with no claim to identify a pedal or amplifier.

### Timing and pitch inside a step

Experimental proposal policy v16 also measures the placement of attacks
inside a learned pair or triplet. Each change needs two stable pitch
observations on either side. The estimator uses analysis window centers.
It rejects silence, competing pitches, multiple plausible switches and
gaps over 50 ms or half a subdivision. Changes within half a hop of the
grid keep the original split. The allowed shift is at most 40% of a
subdivision, with at least half a subdivision left between attacks.

The optional tail of a lead touch array has one integer for each
interior attack, in thousandths of the whole eighth note. For example,
a triplet ending in `[286, 0]` places its second attack at 28.6% and
keeps its third at the usual two-thirds boundary. Zero means no timing
override. Rows without timing or pitch motion keep four numbers per attack.
A pair with measured timing skips the fallback subdivision swing.
Shared kit and accompaniment splits keep their own clock. The performed
journal already stores exact durations, so replay needs no new field.

Experimental policy v17 keeps the harmonic frequency before MIDI
rounding. For each lead attack it uses the measured boundaries above,
counts each analysis window once and looks for the same pitch in at
least three adjacent fifths of the note. It rejects internal gaps and
spans below 12 cents. It averages by spectral power inside each fifth,
subtracts the mean of the supported fifths and leaves unsupported
ends at zero. This removes a fixed tuning offset. Mixed recordings can
still mistake another voice for movement in the lead.

With pitch evidence, a saved touch row for n attacks includes all
n−1 timing slots, even if zero, then five signed cents per attack.
The [decision journal](../src/pythian.music.decisions.pas) uses v6
for measured pitch. Each offset lies within ±100 cents. The five
integers must sum to within two cents of zero after rounding.
Only a single-note attack may carry a pitch curve. Versions 1–5 replay
without these estimates. The same motion follows the selected motif
through style saving, blending, the WFC performance and replay.

The fretted player reads the points at 10, 30, 50, 70 and 90% of
the note, interpolating between points and holding the ends. It
keeps a planned slide and replaces fallback bends and vibrato on
that attack. The [string](../src/pythian.phys.strings.sav.pas)
uses added tension for a rise and reduces the linear restoring
force on both axes for a dip. The bass stays on its own hand plan.
[Recorded pitch motion](COMPOSITION-DIRECTIONS.md#listen-for-pitch-motion)
scales a copy of the request. At zero the original hand plan runs.

The [scheduled synth](../src/pythian.music.stream.pas) also reads
the five points on a performed lead attack. It adds them in cents
to each layer's own pitch automation. The clock starts after the
attack delay. A known gate uses its sounding length. If production
replaces a logical span and the end is still unknown, the measured
gesture uses the rest of the attack interval and returns to zero
by the boundary. A later hold continues the patch's own modulation.
No note is shortened or retriggered. An absent curve leaves the
original patch untouched. The pedalboard controls also scale the
synth lead's measured offsets. At zero the patch keeps its own
pitch automation. A rebinding changes the next instrument while
the depth belongs to the role.

### Tone motion on a scheduled synth

An experimental [lead attack](../adapters/wfc/pythian.wfc.instrumental.stream.pas)
can bring three harmonic energy centers to the same player. These are
evidence about the recording. A low-pass synth layer interprets a rise
as a request to open its own filter. It leaves the patch's velocity
response, key tracking and authored sweep in place.

The [stream](../src/pythian.music.stream.pas) subtracts the mean of
the nonzero readings, divides by that mean and scales by the minimum
cutoff of the patch sweep or its fixed cutoff. One common scale limits
the movement to half the minimum cutoff and the available filter range.
The offsets add to the original patch before key and velocity scaling.
For example, readings of 225 Hz, missing and 375 Hz on a sweep down to
1,200 Hz request −300 Hz, zero and +300 Hz of movement.

The offsets follow the attack clock above. The curve passes through
the centers of measured thirds. During an unmeasured third the patch
plays without this offset. An open attack returns to its original
cutoff curve at the boundary. A constant or single measurement,
a span under six frames, another filter type or a patch without
room to move leaves the original cutoff intact. Separated estimates
can still be used on either side of a gap.

A measured hold adds its offsets to the sounding instrument at
its current age. The delay before the original attack does not
count toward that age. A hold returns to the underlying sweep at
its end. A later change of instrument applies to new attacks.
An unmeasured hold leaves the sweep alone. The scheduler checks
the work budget before publishing a change. Rejecting a batch
leaves the earlier gate and cutoff intact.

Use [Recorded tone motion](COMPOSITION-DIRECTIONS.md#listen-for-tone-motion)
to scale these offsets. Pitch has its own depth. The synth and
string players can both follow evidence while their own spectra
continue to shape what you hear.

### Theme duration

For instrumental theme entries the [phrase graph](../adapters/wfc/pythian.wfc.phrase.pas)
can favor the duration of recurring material. It counts sounding
eighth notes in a two-bar estimate only when the attack mask agrees
with the selected example and every hold follows a sounding step.
Rests break the run. Extra attacks inside a step consume no more
space. The density budgets use the same breath percentages as the
lead plan and currently allow 7, 11 or 13 of the 16 steps.

Before the motif slot resolves, each eligible example with evidence
votes for the nearest budgets in proportion to its slot weight after
donor balancing and its supported steps. An observation of 12 steps
splits equally between 11 and 13. The added weight is the base
density weight times the votes divided by total eligible slot
weight, rounded to the nearest integer. Uncertain slots contribute
to that denominator alone. No vote restricts the domain. Pinned
densities, vocal tracks and entries without evidence skip the change.

The phrase receipt records `sounding_steps` for supported slots and
`density_preferences` for changed weights. The compact MCP view
includes both. [Studio](COMPOSITION-DIRECTIONS.md#how-the-lead-fits-both-bars)
compares the selected slot with the plan. Its weight display covers
the whole eligible set and can include choices WFC passed over.

### A line from one passage

A single observed passage can support a complete line even when
the phrase graph found no recurring theme. A short average across
a whole bank used to remove the second half of such lines. For a
sparse or lyrical learned motif or variation, the [instrumental
stream](../adapters/wfc/pythian.wfc.instrumental.stream.pas) now
checks the attacks in both bars. One example must have lead evidence
at every proposed attack. Two incomplete examples cannot supply
each other's missing half.

The [same rhythm solver](../adapters/wfc/pythian.wfc.hook.pas)
keeps an attack in each bar within the density budget. It chooses
among existing attacks and their holds. The seed follows the phrase.
This pass adds no recurrence votes and borrows no pitch figures
from a second idea. Opening hooks, vocal passages, drops, explicit
articulation and incomplete phrases keep their own rules. If the
attack groups cannot fit, the ordinary treatment applies. A
contradiction after a feasible domain has been built still surfaces
as a solve error.

In a phrase receipt, `theme_line.single_passage` marks this origin.
`example_index` identifies the supporting example of the selected
slot. `selected_steps` includes holds. The performed journal retains
individual attacks inside those steps. Studio and the compact MCP
view use the same receipt.

### A lead answer after a backing break

A first-bar break can coexist with a second-bar lead figure over
the band. The rhythm solver reserves the attacks that WFC exposed
in the first bar, with their full holds. It needs evidence for every
attack in both bars from that same example. It spends the remaining
steps on the same two-bar solve, keeping an attack in each bar. A
split attack still costs one step. That lead choice alone cannot
create a backing break.

When the band plays through, the solver can protect the figure if
the selected example is known or there is only one example. It
cannot infer a source by merging breaks from different examples.
An offered link, a planned lead rest, an existing second-bar break
or a budget too small for the protected attacks and an answer leaves
the existing reply plan alone. A hold can still release when the
backing returns on a conflicting chord.

### An independent second break

In a sparse phrase, the last four steps normally fall outside the
backing decision. A complete two-bar line can give WFC a second
choice there. It needs a chosen first-bar break, at least two
consecutive lead attacks with measured backing contrast in that
same example and room for the two groups and their holds. An
offbeat pickup, shared note or density limit cannot be traded away.
The player can keep the backing going. A through override rules
out both breaks.

Each group keeps its own notes. No melodic link or low drum change
is inferred. The player carries the first figure's transposition
into the second when both come from the same passage and there
is no competing bass anchor. [Listen and inspect the two ranges](COMPOSITION-DIRECTIONS.md#hear-a-reply-without-directing-an-opening).
See the recording comparison.

See the listening comparison
and [how to cue the phrase](COMPOSITION-DIRECTIONS.md#hear-a-reply-without-directing-an-opening).

### Two possible registers for a reply

Experimental. A strong second harmonic can put a lead estimate one
octave above the player. An independent backing note below the lead
can also fool a pitch detector. The [pair measurement](../src/pythian.music.pairs.pas)
checks the last half of the previous step when a two-pitch estimate
starts on the beat. Both steps need measured backing contrast.

Two 80 ms windows must support the same member of the pair. Each
needs a fundamental with at least 15% of the measured power and
second and third partials with at least 3% each. The second can
have at most twice the fundamental's power. Reject near silence,
a difference of 32 percentage points or more in left-channel share,
two qualifying members or a conflicting pair. The windows can
overlap. These are experimental thresholds, not confidence scores.

The [reply solver](../adapters/wfc/pythian.wfc.hook.pas) can use
this evidence only for a moving, unsplit attack exactly one octave
above that member, followed by the other pitch of the pair. It
leaves pickups, existing pairs on the preceding step and replies
with a link choice alone. The graph gives the lower reading two
votes for the supporting windows and the primary estimate one.
Only the selected contour changes. Both attacks keep their own
timing. This does not add a simultaneous note or shift a whole
passage. The saved estimate stays available for other solves.

### An answer from overlapping figures

An unpinned returning idea can keep its first bar and develop its
second through [a separate WFC solve](../adapters/wfc/pythian.wfc.hook.pas).
This starts after the role, slot and attack mask resolve. A dedicated
opening, an offered backing reply, articulation gates, a shared lead,
an incomplete phrase and an unavailable second bar take precedence.
The selected estimate must supply the entry pitch and the ending.
With fewer than four attacks the existing interpretation stands.

In the selected recording, count three consecutive attacks with moving
pitch evidence as a figure. A two-note subdivision contributes two
attacks. A hold adds none. More than one silent eighth, a missing
estimate or a different recording breaks the evidence chain. Stay
within an octave of the answer entry. Exclude constant triples and
alternation of the same two pitches across a join. The frequency of
the figure supplies its WFC weight. The first matching occurrence
identifies a source for inspection.

Each graph cell spans three attacks. Adjacent cells agree exactly
on two pitches. Record the three signed semitone intervals across
each four-note window in the bank, including other recordings.
A state records the current figure and whether an interval sequence
absent from that set has occurred. The first state starts at the
measured pitch. The last state requires a new connection and lands
on the pitch class of the estimated ending or its backing harmony.
Propagate reachability from both ends to remove impossible choices.
When no complete path exists the measured line remains available.
A contradiction in a populated solve raises an error.

The player transposes the result as a unit into the available range
and uses it for the primary and inner notes. Subdivision offsets,
touches and accents belong to the selected rhythm. The source bank
is unchanged. The novelty check only covers the saved estimates.
It cannot say whether the passage occurs elsewhere in the recording.

### Integration history

The integration passes the original 192-cell free-form request on native and
actual pas2js with unchanged seed and search limits. Ordinary Studio qualification,
actual browser playback, complete CI547 and checked stable deployment now pass
with unguided form. This is implementation
acceptance; form listening retains its separate musical judgment.

Context binding is explicit. `icbAllRoles`, the streaming default, retains the
joint context's complete symbolic role choices while WFC chooses its path and
the role graphs authenticate their own paths. `icbDrivenRole` constrains H/R and
the selected role while other roles remain free. An authored context with no
selected motif has driven role−1 and binds H/R only in that mode. These frontiers can reach
incompatible continuations; small-window failures are retained evidence, not
hidden by restarting notes or looping audio. Neither mode promises arbitrary
future solvability. Finite context behavior retains its selected-role contract.

Earlier version2 added explicit structural support for the requested remainder to context
and percussion segment exits. The generic capacity/endpoint contract lives in
the separate WFC repository; musical clock/binding policy stays here. This avoids
an unsupported terminal branch when a continuing alternative exists. It does not
predict future caller masks or make a finite source cyclic. Actual source model,
seed, policy, instrument settings and requested/completed receipts remain saved.

The portable `TInstrumentMusicStream` in `pythian.music.stream` has no WFC, browser,
file or playback-device dependency. It admits native rest/attack/hold frames into
the primary scheduler and instrument planner. Holds retain the actual sources,
oscillators, envelopes and effect history. Drum bindings are natural one-shots;
a later rest does not choke them. Each PCM pull is at most 2,048 stereo frames
and obeys the primary weighted-work bound. Music/tail extents each have a one-day
bound. Pause freezes state; Stop discards future output.

`ReadOutputs` pulls the same performance into the mix and requested bus taps.
The primary bus publishes detached post-effect/post-fader blocks only after a
whole successful frame; failure invalidates them. Native Studio routes six stem
buses and one mix through seven bounded PCM16 writers, rather than rendering the
same music seven times. All seven finite output hashes match the previous path.
The shared WAV size calculator selects RIFF/RF64 from the exact extent without
allocating payload storage. File size grows with duration; working state does not.

Shared chord validation replaces the preview's duplicate validator. Shared
scheduler batch admission stages every new source before releasing predecessors;
failed preparation/cancellation leaves existing sound intact. Processing or
post-render observation failure is terminal and returns no partial failed block.
The adapter also treats failed future planning as terminal. Previously returned
PCM remains identified by `Position`.

## Native caller

Compile `examples/pythian.example.instrumental.stream.lpr` with `src`,
`adapters/wfc` and `vendor/wfc/src` on the unit path. Supply explicit `-FU` and
`-FE` directories outside the checkout. Run:

```text
pythian.example.instrumental.stream OUTPUT.wav [SECONDS [SEED [BPM]]]
```

Defaults are 120 seconds, seed731 and120BPM, plus one second of release/effects.
Durations1–86,400 seconds and40–240BPM are accepted. The primary PCM16 writer
selects RIFF/RF64 for the declared extent. Output disk use grows with duration;
graph and PCM working storage do not. The JSON sidecar retains settings and
actual provider model texts. It describes this versioned authored example;
it is not a complete general-purpose instrument/style archive.

Native and actual pas2js fixtures exercise continuous note/echo performance,
pull-partition replay, layered admission failure, pause/stop/cancellation,
planning cancellation, partial final cells and24-hour clocks. Same-target
sample replay is exact; these fixtures do not claim identical native/JS WAV
bytes. `tools/check-synthesis-portability.ps1 -IncludeWfc` adds the WFC consumer
to the core portability checks. The maintained native build runs both callers.

An earlier authored two-minute consumer produced 121 seconds including its tail,
30 planning windows,608 drum hits and12 peak active voices. Its WAV is an
audition artifact, not a musical-quality verdict. That initial example required
no generic WFC change. The later learned-hour consumer exposed a real segment-exit
gap, now addressed by the separate WFC continuation branch described above.

## Accepted Studio consumer

Native playlist jobs learn actual selected music and retain source/model/seed,
runtime version, requested/completed clocks, graph schema and instrument recipes.
The previously failed hour now completes14400cells in900windows and86424000frames
including its1second tail. It produced a3601second mix and six matching stems,
each345696044bytes. Browser playback seeks near the hour end without buffering
the entire WAV. The synthetic fixture has five peak voices and one drum hit;
this verifies execution, not musical richness.

The ordinary two-minute UI job reopens after tab closure and restores the same
request. Final saving closes8/8 atomically with job success. An actual24hour
request is admitted with the displayed54.07GiB seven-file estimate and cancels
without publishing a successful review. Its I/O-blocked worker needed the owned
supervisor's five-second grace stop; cancellation is checkpoint-based.
All five [WFC CI62 jobs](https://github.com/mr-highball/wfc/actions/runs/41189435399)
and [Pythian CI519](https://github.com/mr-highball/pythian/actions/runs/41189774156)
pass, alongside native/actual pas2js replay, continuation and failure checks.
Evidence is retained in private long-generation and sequence-continuation
packets. These were bounded local checks.
