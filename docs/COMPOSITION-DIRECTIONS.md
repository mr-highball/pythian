# Directing guitar openings and replies

Experimental. Use the normal Studio job path. Learn one recording or a
playlist, or select a saved instrumental style. Open **Opening and guitar replies**
and turn on **Compose a new guitar hook**. The recording teaches the players.
The generated take uses the instrumental stream and its selected instruments.

## Listen in Studio

1. In **Samples**, choose **Learn** beside a recording for the whole song.
   Use **Slice** to work on a shorter phrase. For several recordings, open
   **Styles** and choose whether to combine them or learn a style from each.
2. Choose an output length, for example **1 min 15 sec**. Set the physical
   quality, then expand **Opening and guitar replies** to try a hook. **More sound
   options** holds additional processing. **Blend with a saved style** lets
   you choose an existing style before generating.
3. Open **Stage** to play the take. Use **Filters** to narrow by date or fit.
   Clearing those filters keeps your search and library view. Use the
   speaker control to adjust listening level or mute. The level is local
   to this browser and leaves the exported audio unchanged. If it shows
   **Device**, use the device volume for the current media.
4. Choose **Stems** in the player. Pause, select a part and compare it with
   **Full Mix** at the same point. Tap the same soloed part again to return
   to the mix, or tap another part to switch directly. **Source** and
   **Parent** each remember their own position when available.
   **Set start**, seek or play forward at least half a second, then **Set
   end** to repeat a passage across the mix and its parts. **Clear** releases
   the repeat. Changing takes clears the markers.
5. Choose **Mixer** to hear several parts together. Press Play in the
   preview, adjust levels, mute with **M** or solo with **S**. The dock
   plays the saved take. Switching between the two during playback keeps
   the position for that take. **Reset mix** restores all six preview
   levels and clears mute and solo. **Guided Inpaint** uses the same
   controls for edits. Preview changes alone never write a new take.

   To balance a single phrase, choose **Loop** above its graph, then
   open **Mixer** on the same take. Press Play in the preview. The
   slider covers the marked passage. Try lowering Chords as you listen
   for the lead. **Stop** returns to the start of the passage. **Clear
   loop** in Mixer or **Clear** in the player restores the full slider
   and keeps your fader settings. Guided Inpaint keeps its own edit range.

   After moving a fader, tap **Compare at 100%** to hear the parts at
   their original levels. The loop keeps playing. Mute, solo and your
   listening volume stay in effect. The sound can get louder, including
   parts you turned down to zero. Use **M** to keep a part silent.
   The sliders still show your edits. Tap **Hear my levels** or move
   a fader to hear those edits again. Comparing requires separate
   stems. To hear the mastered take, use **Full Mix** in the player.

6. Open **X-Ray** to inspect the graph, or choose the title in the dock
   to rate the take and organize albums. Saving a rating does not retrain
   the style.

In **X-Ray**, open **Modeled instruments** to see the players on the take.
A second lead voice uses its own strings and amp. For picked electric bass,
the low pickup signal carries the low notes alongside the driven cabinet.
The percentages show how the renderer blended those signals. They describe
Pythian's settings. The source recording supplies no equipment measurements.
**Levels before mixing** shows the signal before the final mix and mastering.
Older takes retain their original instrument summary.

Select a part in **Modeled instruments** to hear it at the current
position. Select it again to return to the mix. The buttons track
the selection in **Stems**. If they are disabled, load the inspected
take in the player first.

When the score asks the guitarist to connect notes, **Requested joins**
on the **Lead** row counts those requests across the entire take. Listen
for a hammer-on, pull-off or slide. The player may pick again if a note
is out of reach or the preceding note has stopped.

In the **Drums** row, **Cymbal strokes** counts the closed hats,
open hats, rides and crashes in the physical kit's performed score.
It covers the entire take even when the piano roll shows only its
opening. A shorter preview can leave some counted strokes off screen.
The top drum row uses gold for closed hats (**CL**), green for open
hats (**OP**), blue for rides (**RD**) and pink for crashes (**CR**).
Narrow cells use different heights in place of letters. Select **Hat**
to hear that row, including any auxiliary percussion. When the score
reports a ride or crash, the same button reads **Cymbals**.
These labels describe the score. The electronic kit can share one
circuit across several cymbal keys.

## Reading the learned tempo

Each admitted window in `playlist_learning.provider_windows` reports
`measured_tempo_microseconds` for its initial estimate and
`tempo_microseconds` for the grid used to learn from that window.
Both are microseconds per quarter note. Divide 60,000,000 by a value
to get BPM. A true `tempo_regridded` means the source consensus changed
the grid. The original estimate's `tempo_confidence` is a relative
weight. Older receipts can lack these fields.

When the pulse is uncertain, the learner also checks whether low and high
attacks agree on a [repeating figure](INSTRUMENTAL-STREAMS.md#repeated-figures-and-uncertain-tempo).
A repeated figure can help choose a tempo without establishing the meter.
A new Learn uses the current measurement policy. Reopening an old take
keeps its saved clock.

Nearby periods vote together. The vote uses the duration and confidence
of each window. A faster grid can fit more bars in the same time without
getting a larger vote. The playlist applies each source's influence
to the windows it contributed. Read `output_tempo_microseconds` for
the resulting base clock. The performed tempo can vary by bar.

## Arrange by bar

Open **X-Ray → Arrange by bar**. Select a bar number to inspect it.
Use the arrow keys to move by one bar, or Home and End for the first
and last bars. **Cue** shows the start time and moves the player there.
**Loop** sets the repeat range to that bar across the mix and stems.
Press Play if paused. Select **Loop** again on the same bar to clear it.
Browsing bars leaves playback and all constraints alone.

If the saved voicing changed during the solve, the bar names the
earlier choice and the one WFC used. This can happen when a retry
relaxes a rule or the final arc or texture changes. An explicit voicing
pin wins. A warning tells you when that pin falls outside the usual
choices for the bar. Set **Voicing** to **Free** to let WFC choose
again on the next solve.

For a phrase fetched with `studio_job_xray`, read `bars[].voicing_role`
for the final choice. `replaced_voicing` gives the earlier choice only
where WFC had to solve again. `voicing_pin_conflict` appears only where
the requested voicing took precedence over the compatibility rules.
Older jobs can lack this information.

Read **Groove** (or **Drum steps** on an older score) from left to
right. The columns follow the eight
logical steps in a bar. A gold dot is a strike proposed by the selected
learned pattern. No dot means the pattern did not identify a strike.
A cross marks observed silence across the mix. A cyan block means the
performed score includes one or more attacks within the step. For
example, two quick taps can share a block. The top lane includes
cymbals and auxiliary percussion. These marks describe the score.
Muting a stem or changing its volume can change what you hear.

For a learned groove, a triplet can move a strike later within its
step. Triplet, sextuplet and gallop timing alone cannot add new kit
hits. Separately measured sixteenths can still play. On an ordinary
sparse cymbal pattern, a competing suggestion can move a strike to
another supported step. If waits or pins use up all the strikes, a
suggestion cannot bring them back.

**Quiet kit** appears when the overall recording has little percussion
but the selected local pattern has drum evidence. At each gold drum
step WFC can choose a soft strike or leave space. It may also leave
the whole bar quiet. In this mode a blank drum step supplies no hit.
Only a cross establishes measured silence. The kit adds no automatic
fills or extra ticks between the steps. A locked wait still applies.

The production bar reports `measured_kit_only` when this policy is
active. Compare it with the saved `groove_pattern_index`, performed
`drum_step_masks` and part levels. A muted stem can have a played
note in the journal. With all three instruments on automatic, a
zero part level stays muted. Automatic selection can replace nonzero
levels. Older takes keep their saved settings.

In **Bass** and **Chords**, a gold dash proposes a hold. A cyan dash
means the score carried it without another attack. A cyan block below
a gold dash can mean the generated pitches changed and the player
needed to strike again. An empty upper row gives no timing advice.
Try pinning a different **Groove** to hear another relationship between
the drums, bass and harmony. These proposals are experimental.
A mixed recording can make a moving lead sound like a chord change.

A hollow gold ring marks an uncertain bass attack. WFC can keep the
previous note ringing or strike again. Compare the cyan mark underneath
with the kick. Try **Loop** to hear whether the bass follows the kick
or leaves it space. A missing bass or chord lane means the performance
data for that part is unavailable.

A short vertical line ends a chord. Gold shows the release proposed
by the groove. Cyan shows when the performed score entered a rest.
For example, a line a third of the way across step six leaves the
remaining two thirds open. Use **Cue** or **Loop** to hear how long
the strings and room continue to sound after that point.

Under **Next solve**, pick a groove, drum phrase, arc, feel, texture,
voicing, space or kit. **Free** shows the saved value while leaving the
next choice to WFC. Selecting a value pins it. Set the field back to
**Free** to remove that draft pin. Gold marks on the bar numbers show
pending edits. Use the Bass, Chords and Lead buttons to pick an
instrument. Selecting a pinned instrument again releases it.
The diagram continues to show the saved take until a new solve finishes.
Expand **WFC passes and timing** for the underlying graph details.

For a closer comparison, choose **Reuse seed** before solving again.
It appears when a single output supplies a usable seed. The normal
default still advances the seed. **Keep saved synthesis settings**
carries forward available physical string, sound quality, drum model,
drum rig and timbre matching choices. Clear it to use the defaults
for those fields. It does not freeze the mixer or the arrangement.
A pin can change other parts of a linked WFC solution even at the
same seed. Older jobs without a performed clock omit the step view.

## Hear a reply without directing an opening

Leave **Compose a new guitar hook** unchecked. In **Replies in learned
phrases**, the default lets WFC keep the backing going or release bass
and harmony under a measured lead line. Compare **Allow breaks with a
solo lead** to hear the same break without the second pitch. **Keep the
backing playing** disables these releases. The underlying rhythm can
still include its own rests. A directed hook and its returns have their
own backing and lead controls.

In **X-Ray**, expand **Lead reply**, **Repeated reply**, **Two-note
reply** or **Backing plays through** on a phrase card. The numbers
count eighth notes from 1 to 16. Solid marks show where the backing
rests. Outlines show unused opportunities when the band plays through.
If only one of two breaks was chosen, the card can outline the other
one from the selected example. Cue that range to hear what the band
actually did there. The cue moves the playhead and leaves the score
alone.

A **Two-bar idea** can appear alongside the reply. Play both bars
to hear how the lead answers the opening. The band may leave space
again without the lead repeating its first figure. The reply marks
describe the backing. The lead strip shows the notes that actually
played.

Choose **Cue 5–7** to hear the approach from step 4. A second range
has its own cue. Each cue starts one eighth early where possible,
stays within the phrase and follows the tempo of the lead-in. If
paused, press Play to listen. The selected instrument stays active.
A loop covering the cue stays on. Cueing outside it clears the loop.

The source time covers the whole example. The lead can be transposed.
When the backing returns, a held lead note that conflicts with the
chord can end there. The player waits for a written attack to pick
again.

This choice needs at least two adjacent lead attacks over a measured
backing break in the same example. It cannot combine isolated estimates
across recordings. The phrase role, production plan, explicit gates,
delayed pickups and available phrase length constrain eligibility.
Single notes remain possible even with evidence for a second pitch.
A bank without this evidence keeps its usual backing.

### Hear a second answer in the same phrase

Find **Repeated reply** on a phrase card. The two groups of eight marks
span two bars. A tall divided mark indicates a paired lead and a short
cyan mark indicates a single lead in a backing break. A low grey mark
is outside that reply. Choose **Loop** to hear the mix, then solo Lead.
Open the summary to see the choices. For example, **WFC repeats 5–7 on
13–15** means the figure starts on the fifth eighth note of each bar.
**Source match after**
gives the elapsed time in the recording. Studio performs the steps at
the generated tempo. The two durations can differ.

This Experimental observation compares how the spectrum changes in
two distinct backing breaks. It cannot identify the instrument or
prove that every note was the same. The example retains both pitch
estimates. WFC can keep the second reading, including its subdivisions,
or bring back the earlier figure with the second passage's accents.
For a sparse phrase this can mean resting the lead in an earlier
group. **Lead rests** shows the affected steps. A linked figure never
needs a second voice when you select **Allow breaks with a solo lead**.

In the saved example, `reply_link` records two zero-based starts, the
span in eighth notes, sample lag and spectral similarity in thousandths.
Similarity describes how closely the spectra match. Transcription
accuracy remains unknown. In the played reply, `link_choice` records `local` or
`linked` when offered. `pair_eligible_steps` refers to direct source
evidence. `paired_steps` includes any carried voicing. A linked
second answer can therefore play pairs that were unclear in the second
source passage. Older saved styles without this observation still work.

**Softer drums** means WFC chose lower kick and snare velocities
during both linked answers. The other reading keeps the usual accents.
Both preserve hit timing. A production pin for drum phrase, groove
pattern or kit on either bar keeps the usual accents.

The Experimental measurement needs a kick or snare proposal just
after each break and another within one break length before it.
Missing observations, a kick or snare proposal within either break or
a low band that stays at half the surrounding RMS or more rule this
out. The stored example gives the higher of the two low-band ratios
as `reply_low_rms_pct`. The performed phrase gives
`kit_velocity_pct` when the choice was available. A value of 100 keeps
the original velocities. The other value uses the observed percentage
as a performance suggestion. Low frequencies include bass and guitar.
We cannot tell how hard a drummer struck a particular drum from this.

## Cue a phrase and edit its role

**Cue** on a phrase moves the player to the first bar of that phrase.
The take keeps its selected stem. If you were comparing the source or
parent, the player returns to the take. Seeking outside a repeat releases
that repeat.

**Same motif · bar 23** cues another place where WFC used this
motif or a variation. The number is the destination bar. The last
use links back to the first. Listen for changes in register, timing
and backing. The button needs a recorded lead attack in each phrase
and a verified bar clock. It skips breaths and separate hook overrides.
Phrases beyond the performed preview still have ordinary **Cue**
when their start is known. Neither action stages an edit.

Choose **Loop** beside **Cue** to repeat the phrase across the mix
and its stems. Playback stays paused if you were paused. Press Play
when ready. Choose another phrase to move the loop or press the active
**Loop** button again to clear it without jumping. The loop follows
the saved timing of every bar, including tempo changes. If a boundary
is missing, you can still mark a range by ear in the player.

Choose **Role** and **Density** below **Cue** to stage either or both
for the next solve. Set either field to **Free** to clear its pin.
The card still describes the saved take. Its rest percentage is a target. Expand
**Phrase graph and learned motifs** for the recorded shape, linked
passes and motif examples. A re-solve from X-Ray keeps the explicit
guitar directions stored with the take.

The piano roll label distinguishes performed events from the logical plan.
Paired pitches and drum subdivisions can produce more events than WFC
steps. The roll previews up to 512 events. Click within it to seek within
the preview. The effect tail is outside the score. Cue controls require
verified bar times and a sample rate. A missing performance journal
leaves the plan available for inspection. In the X-Ray response, `score.cells`
retains the plan and `score.performed` contains the performance preview.
`score.bar_frames` includes the exclusive music end. `parts[].attacks`
counts performed attacks over the entire track when available, and
`parts[].logical_attacks` gives the corresponding count in the plan.

### Inspect one attack

In **X-Ray**, tap the piano roll to seek. A white diamond marks the
nearest attack. Tap higher or lower to pick a note when several start
together. The arrows below the roll move the player one attack at a
time. Solo a part to step through just that instrument. A held note
adds no new attack. A three-note chord has three entries, even when
all three start together. The blue playhead can move past the selection.

For example, **Velocity 80 × 66%** means the player sent a note with
velocity 80 and an expression scale of 66%. It is not a volume reading.
Synths, modeled strings and drums interpret those inputs differently.
The preview retains `vel` and adds `velocity_percent` to attacks in
`score.performed`. The controls disappear for a plan alone or a
preview without expression data.

## Listen and inspect

Start with 75 seconds. Favor the first 12 seconds of the recording, prefer
shared bass accents, and keep drums silent through the first guitar phrase.
Leave the phrase length to WFC. The first 12 seconds are a source window,
not a requested drum entry time.

In the phrase inspector, each column is one generated eighth note. The guitar
row distinguishes picks, holds and rests. A 2 or 3 marks a group within
a step. Hover over a pick to see its semitone offsets and whether the
learner found a moving harmonic series. The linked row shows picks with
bass support. A cross closes the drum window. An open circle permits a hit.
The drum graph still decides whether to play. Compare the performed journal
and stems to hear the difference.

Use the numbered buttons to stage a different window for the next **Styles**
generation. Highlighted ends had at least one combination in the previous
solve, subject to that solve's constraints. Other values can still be tried.
Changing the end by two eighths moves the earliest permitted hit by one beat.
The actual entry can come later. The current recording stays intact.
A later solve can choose different notes or find a conflict.

## Cue a bright attack in the source

Open **Clip X-Ray** on a saved clip or a library selection of up to
two minutes. Choose a bar on the timeline. The **Bright attacks**
strip is Experimental. It uses the original recording at 32 kHz
or higher. It can appear even when the learner has left some
attacks unassigned.

- **+ Hat** marks a new candidate based on a sharp rise across three
  high bands with nearby support. A guitar pick can also cause a rise.
- **Hat** and **Snare** identify steps that already had a proposal.
  **No vote** means the rise did not add an instrument.
- A plain step number has no detected rise to cue. The recording
  may contain sustained sound or a softer attack there.

Choose a labeled step to cue the current listening mode 150 ms
before the rise. Playback stays paused if it was paused. Try
**Original WAV**, **HPSS Perc** and **Transcribed MIDI** at the
same position. The transcription plays the proposed grid and can
land earlier or later than the recording. **Next + Hat** jumps to
the first proposed hat in the next matching bar, wrapping at the end.

This view measures the selection directly. A whole-song style can
use different analysis windows and a subset of aligned bars. The
rhythm graph can omit proposals or use another combination. Cueing
does not edit the recording, the style or the generated take.


## Follow a fragment's pitch changes

Use **Lead pitch in each fragment** to compare three readings of the same
passage. Start with **Follow the line · allow pairs in breaks**. Try
**Follow the line solo** with the same seed to hear what the second pitch
contributes. **Let WFC reshape the line** releases the measured contour.
Listen for a turn or descent that gets flattened when the chords change
underneath it.

The **Source** row in the opening inspector shows estimates from the
selected examples. Each dot marked ● starts a fragment. The arrows show
pitch direction and = shows a repeated pitch. Hover for the estimated MIDI
pitch and change in semitones. A small dot means there is no estimate in use.
Compare this row with the performance. An octave adjustment, shared bass
agreement or clash correction can change an interval.

Each example can carry sixteen primary attack pitches in `lead_attacks`.
The value -1 means no estimate. Holds, rests and unknown cells supply no
pitch anchors. The learner never substitutes the top of a chord for a
missing attack in this row. Older examples can omit the entire field.
The optional `lead_bass_steps` list belongs to that same example.
It records zero-based lead attack positions where the estimated
sounding bass and lead share a pitch class. Both a held bass and a
new bass attack can support this estimate. An old example without
the list supplies no evidence of this relationship.

The solver intersects each selected fragment with the example's attack
positions. A fragment needs at least two supported attacks. Inspect
`contour_evidence` on each opening step to see which positions qualify.

The first supported pick sets a transposition in the generated register.
The other supported picks use the same shift, within the instrument range.
A required shared pitch can reset it. The answer starts its own line.
Reshaping the line uses the chord-relative and moving-series rules. The
three choices leave the earlier WFC fragment and drum decisions intact.
The novelty count compares motif proposals before these performance changes.

## Leave room for a lead answer

**Experimental.** A player can answer a low chord while the rest of the
band pulls back. Use the backing selector to explore that relationship
independently of pitch tracking.

- **Off** keeps the normal accompaniment choices.
- **Let WFC choose** allows both continuous backing and measured breaks.
  This is the default. More supported lead attacks give the break more
  weight. The ordinary accompaniment remains available.
- **Require an observed break** asks WFC to find an opening with at least
  one supported lead attack over a break. A missing observation cannot
  satisfy the request. If the direction fails, try another passage or
  remove the requirement.

The detector measures each channel separately on the source cell clock.
It looks for at least two neighboring cells with less low and lower-mid
power between stronger passages on both sides. Both bands must also shrink
as a share of the mix. A fade, silence or an isolated transient alone
cannot establish this relationship. These are estimates from mixed audio.
They do not prove which instruments were playing.

The learner keeps only those steps with known primary lead attacks on
the same example. See `backing_break_steps` on its saved source row.
A legacy example carries no such evidence. Studio can measure an older
clocked analysis cache again from its bound audio. It never infers breaks
from the pitches in the cache.

In the opening graph, `backing_break_evidence` marks an opportunity from
the selected head or answer. A filled diamond means WFC selected the
break (`backing_break`). A hollow diamond shows an unused opportunity.
Check the performed score for what played. On a selected step the bass and
harmony release together, including subdivisions. The next held pitch
has to start again. A returning hook can use the same break while its
lead is active. Explicit note gates are preserved.

## Hear two pitches in the reply

**Experimental.** In a measured backing break, the lead can carry two
pitches at once. The **Pairs** row appears when the selected phrase has
enough evidence. Read the two numbers in each column from top to bottom.
They give the distance in semitones at the first and second half of that
eighth note. A **1** below a pair means one of its pitches comes
forward alone in the second half. A dot means no additional pair or
single return was measured there. Filled cells
indicate a paired WFC choice. Outlines indicate the solo alternative.
The performed score remains the record of what actually sounded.

For example, a 3 above a 4 can describe G with B♭ followed by E♭ with G.
Both pitches move with the generated fragment. The backing roles remain
free to rest. On a driven physical guitar, two simultaneous lead pitches
use separate amplifier paths to keep the tones distinct. Intentional
strums and larger chords stay together. When G moves from the lower
position to the upper one, the player can keep it on the same guitar
and pick it again. A common tone leading into a single note takes
priority if the two ends of the phrase would need different players.

The learner looks for two fundamental frequencies with separate
overtones in two 80 ms windows per half of an eighth note. It sums channel power so
opposite phase cannot erase the evidence. A common lower fundamental
counts against the pair unless the two frequencies differ clearly in
stereo balance. This is a conservative estimate from the mix. Effects
and overtones can still fool it. It cannot identify players or stems.

- Saved examples store sparse `lead_pairs` rows with zero-based step,
  half (0 or 1), lower MIDI pitch and upper MIDI pitch. An optional
  fifth value on half 0 identifies which of the two pitches returns
  alone. Half 1 can instead record a new pair. These observations
  exclude each other. A four-value row has no single return evidence.
  An optional sixth value records which member had harmonic support
  in the previous step. In that form a zero fifth value means no
  single return. Older rows have no evidence for the preceding pitch.
  Existing styles without this field stay solo. When a clocked recording
  is learned again, Studio can measure a missing observation from that
  recording. A return requires the selected pitch to gain energy in
  both late windows while the other family drops away. A fading
  partner alone gives no reason to strike the remaining note again.
- With **Let WFC use breaks and paired notes**, a [second register](INSTRUMENTAL-STREAMS.md#two-possible-registers-for-a-reply)
  can be available for the note leading into a pair. The reply card
  says whether WFC kept the higher octave or chose the lower one.
  Cue the range to hear it. The pitch match count still compares
  intervals with the original estimate. Choosing the lower octave
  can reduce the count even if the phrase sounds more connected.
  **Allow breaks with a solo lead** keeps the original octave proposal.
  The graph stores the possible steps in `octave_options` and the
  chosen lower readings in `lower_octaves`. These use zero-based
  steps. The card counts from one. Check the performed notes for
  the final register after transposition.
- The lead must have a measured attack in the selected break. WFC only
  offers pairs with at least two supported observations in a connected
  reply. It preserves the voicing choice until a gap or a fragment join.
  The local reading keeps pickups and triplets on their own clock.
  A linked answer inherits the whole first reading. Pairs can recover a missed
  second attack without moving the step boundary.
- Inspect `pair_eligible`, `paired`, `first_interval` and `second_interval`
  on each opening step. The two interval fields describe the evidence.
  Zero means no additional interval was measured in that slot. The
  evidence can survive even if WFC chooses a solo line. A positive
  `resolve_pitch` identifies the source pitch before transposition.
  In a phrase reply, `resolution_steps` lists zero-based steps where
  WFC selected a pair with this return. The screen counts from 1.

## How a passage influences a take

The experimental pitch tracker looks for groups of partials moving together
in 128 ms windows spaced 32 ms apart. It requires three stable observations
and two nearby pitch class changes. It runs on the harmonic signal in
**Include** mode. The longer 512 ms window still measures harmony. A
percussion-free solo can supply short notes. This method can also follow a
moving bass or a vocal line, so check the pitches against the recording.

Sometimes the lowest frequency of a note fades and its second harmonic
sounds stronger. The tracker can keep the lower note through at most
four observations (128 ms). It needs the same measured lower pitch
twice on either side, a stronger fit to the lower series before the
missing fundamental penalty, and both the second harmonic and a common
odd harmonic throughout. A longer gap or missing support leaves the
higher estimate alone. This is still an inference from a mix. A change
to one note can change the rank of a whole phrase and the music WFC
selects elsewhere, even with the seed held constant.

When learning a playlist, Studio considers the two strongest overlapping
proposals from the individual windows before pooling. If either disappears
from the global ranking, it can replace a lower-ranked, out-of-focus slot
from the same source in the generation copy, retaining that slot's weight.
The saved parent stays unchanged. A saved style alone has only its retained
examples. Zero matches leaves focus inactive.

The opening inspector shows the source intervals for the head and answer.
These are the parent motif spans. The solver uses fragments of them.
Each matching fragment multiplies the candidate weight by twice the number
of slots divided by the number of matches, rounded down. The two factors
apply independently. An answer outside the focus can still win. The focus
preference leaves all legal candidates in the graph.

When **Keep drums silent until the guitar phrase ends** is checked and a
focused fragment wins, the stream reduces the harmony velocity by the share
of steps with moving harmonics, up to 55 percent. The inspector shows
the resulting multiplier. On a hook return the same reduction applies for
the same number of steps. Other phrases use normal backing dynamics.
This arrangement choice is independent of the recording's mix.

### Which ideas survive learning

When the recording contains more candidates than the bank can keep,
a moving lead that comes back with variations can earn a higher rank.
The example needs a measured return with at least nine matching lead
positions out of sixteen. The learner then counts where both passages
attack the same upper pitch class after transposition. At least three
different pitch classes must match. A held note or an unknown step
adds nothing to that count.

Eight confirmed attacks out of sixteen count as half an extra observation.
In this example the candidate's original score is multiplied by the square
root of 1.5. A motif that already combined multiple observations keeps
its original count. The bank still holds at most twelve motifs. WFC can
choose another idea, vary it or leave space. Relearn from the recording
to try the new ranking. Loading an existing saved style keeps its weights.

## A theme without a directed opening

Leave **Compose a new guitar hook** off. A recording can still suggest
a returning theme. In **Song X-Ray** open **WFC chose idea** or
**Theme considered** on a phrase card. Ideas are numbered from one.
The details show the weight change and, when available, the two
estimated starts in the same recording. The cue button links uses
with actual lead attacks in the preview. A weighted proposal alone
does not establish that the player sounded it.

Only complete two-bar entries to the main theme or its variation in
the initial production plan qualify. The solver skips a drop, a large
fill, a silent density or an incompatible role lock. It looks for
another eligible entry in the same motif group at least two phrases
away and at least as far apart as the measured return. It can choose
a different spacing. Later drum and texture planning can adjust the
backing.

The lead must agree on more than eight of sixteen source positions
at one transposition. The original lead attacks must span at least
three pitch classes. Support is the smaller of the number of known
lead attacks and the number of matching lead positions, including
holds. The matching positions need not all be attacks. This estimate
differs from the stricter comparison of paired attacks used during
learning.

Within the available group, each alternative keeps at least one unit
of weight. WFC divides the remaining weight for a recording in proportion
to each idea's remaining weight times one plus its strongest support
count. Ideas without support use a multiplier of one. The sum stays
fixed for that recording and label. Examples that mix sources stay
outside the adjustment. The two learned phrase roles also gain the
fraction of eligible weight redistributed, unless the role is pinned.
The selection weights are relative preferences. A different role,
an alternative idea or silence can still win. The saved style keeps
its original weights.

### How the lead fits both bars

The cue, loop and selectors sit above the graph. **Pinned for next take**
shows that an edit is staged. The role and rest target above the
buttons describe the saved take.

Expand **WFC chose idea**. Where a returning theme has a **Lead plan**,
read the two groups of eight from left to right. Cyan includes attacks
and holds. A gold dot marks a proposed lead attack at a backing change
or accent. It gave the step more weight. It can fall over a rest in
the chosen plan. Use **Loop** to hear where the guitar leaves space.

A gold diamond marks a **Bass link** in the plan. Try looping the
two bars, listening to bass and lead separately, then bringing both
back. Listen for the notes where they move together. The instruments
can play in different octaves. The link requires two distinct notes
from one recording estimate that survived the choice of steps. A
single matching note does not fix the lead's register.

A quick figure can come back to its first note or jump an octave.
If WFC considered both, the lead plan names the landing step and
the choice. Cue the last three attacks under **Lead attacks**.
The pitch graph compares first attacks only, so a short passing
note can be audible between two equal dots.

When the selected idea has a complete estimate, the violet marks
under the plan show which steps sounded in the recording. Count a
held step once. A group of quick notes also takes one step. Check for
gaps in cyan above a violet run to find places WFC shortened the line.

**Density weight** shows how evidence from all eligible ideas changed
a choice before WFC solved the phrase. A shift from 6 to 55 favors
the 13-step option. A shorter version can still win. These numbers
are relative weights. To try another length, change **Density** on
that phrase. The open comparison, cue and loop stay in place while
you prepare the next take. The comparison describes the take you
heard. A pinned density bypasses this vote on the next solve.

Open **Lead notes** on a phrase with a performed lead. The same
panel shows the WFC theme choice when available. **Lead attacks**
counts starts in the performed score across those
bars. A quick run can have three attacks in a single step. A held note
adds none. **Requested joins** counts how often the score asked the
player to connect an attack to the preceding note. A gold arc under
two marks shows where the request lands. Select the right mark to
read **Join requested**. Step back one note to hear the approach.
The player can still change strings or pick again. Older results may
have only a total. The strip hides the join count when it is zero.

**Pitch contour** compares the selected recording estimate (violet
rings) with the performed lead (cyan dots). Read each half as one bar.
Both lines are aligned at the first shared note, so you can see the same
shape in a different key. A drop of twelve semitones and a repeated
note look and count differently.

Each shared step after the first shared note counts once. The distance from
the first shared note must agree in direction and size. This checks
the first attack in each eighth note. Holds, extra notes within that
step and steps with a missing estimate or no single lead attack add
nothing to the count. A perfect match can still sound different.
Loop the bars to hear the timing, tone and the turns inside each step.
The comparison needs at least two shared notes.

#### Hear where the answer changes

A **New answer** chart shows the planned pitches in the second bar,
one dot per attack. Its horizontal spacing is by note number. The
lead strip above it shows the actual timing. Gold marks the first
four-note connection absent from the saved examples in every key.
Each overlapping group of three notes came from the recording.

Choose **Cue new turn** to seek to the start of those four notes.
The player keeps its current play or pause state. Tap any dot to cue
its note. With the chart focused, use the arrow keys to move one note
or Home and End to jump to the first or last. The lead strip and the
chart follow the same selection. The chart shows the idea, example and
starting attack for the group of three ending on your selection.
The first two notes show the first group. The state count tells you
how many WFC choices survived the entry and ending constraints at
that position. The same pitches can occur in two states depending on
whether a new connection has already happened.

The chart appears only with a complete lead strip and a solved answer.
A role or density pin keeps that phrase on the existing interpretation
path. To let WFC invent an answer, leave both selectors at **Free**.
The source pitch comparison still uses the original idea.

The rest target sets a limit for this plan. Sparse leaves room for
seven active steps. Lyrical allows eleven and Driving allows thirteen.
A step can contain several quick notes. The rhythm graph fits whole
notes including their holds and keeps an attack in each bar. Pickups
and notes linked to the bass stay together with their holds. Where
the same space allows it, a bar with several notes inside one step
keeps at least one such turn. A return to the same idea at the same
density can keep the same spaces while the backing changes.

This additional choice applies to a supported theme entry with room
for both bars. It leaves explicit opening plans, vocal passages,
articulation gates and phrases with their own backing reply choices
alone. If a two-bar plan cannot fit, the ordinary phrase treatment
remains in effect. Older jobs have no such plan. The saved
`theme_line` lists zero-based positions in `selected_steps` and
`backing_accents`. These are WFC choices. Inspect the performed
score to see the attacks that reached the player.

For a fitted line, `theme_line.bass_anchors` gives the selected
positions counted from zero. `fitted_shift` is the semitone adjustment
to the lead's base pitch before fitting the phrase into range. It
can be zero. The register arc still describes the height WFC requested.
The [register fit](INSTRUMENTAL-STREAMS.md#when-the-lead-and-bass-move-together)
keeps that preference from transposing one side of a linked passage.

### Hear a phrase from one passage

In **Song X-Ray**, open **Lead notes · Two-bar idea**. Studio shows
the time of the supporting passage in its source when available.
The violet marks in the lead plan show the estimate from the recording.
The plan can keep fewer steps while preserving a run in each bar.
Select a mark in the note strip and use the arrows to cue the actual entries.
One active step can contain several notes.

This is an experimental estimate from a single passage. There is
no requirement that the phrase returned in the source. The
[selection rules](INSTRUMENTAL-STREAMS.md#a-line-from-one-passage)
explain when it can replace the average phrase cutoff.

### Cue a single lead attack

In **Melody and backing**, open **Lead notes**. If WFC chose a
theme, its number appears in the same heading. Under **Lead attacks**,
the thin lines mark eighth notes and the heavy center line
separates the two bars. Each cyan mark is an attack in the saved
performance. Taller marks mean stronger attacks. Blank space can
contain a held note or a rest.

Tap near a mark to cue it. The selected attack turns gold and shows
its played note, time from the start of its bar and velocity. Between
two single notes the readout gives the interval from the previous
mark in the phrase, even across a bar line. A chord shows the notes
together and breaks the interval comparison. For closely spaced
notes, use the arrows beside this readout to step through
the phrase. The arrows appear after you select a note in a phrase
with multiple attacks. On a keyboard, Left and Right step through
the notes. Home and End jump to the first and last attacks.
Use **Loop** to hear the whole phrase again. Cueing leaves the next
solve's pins unchanged.

Select **Try lead tone here** to open the pedalboard at this attack.
The song button shows the played time, including any delay after
the grid line. Studio checks the exact saved onset before it changes
the sample rate. **Audition Rig** plays the selected
note and up to 3.2 seconds of music, with a fresh instrument state.
The excerpt can sound different from the continuous performance.
Switch to **Test Riff** and back to keep this cue. Open the lead
pedalboard from the instrument settings for the first phrase again.
The speaker and slider change listening volume only. **Apply Rig**
stages settings for **Re-Render Child WAV**. Cancel discards them.

For MCP, request a phrase with `studio_job_xray`. Each item of
`bars[].lead.entries` is a pair of absolute start frame and peak
MIDI velocity. Divide the frame by `sample_rate` for seconds from
the start of the take. A chord counts once. These are score times.
Picking, strumming and effects can move the audible peak. Older
responses without entries still show the counts.

The matching `bars[].lead.pitches` array has one list of performed
MIDI pitches per entry. For example, `[[58],[53],[58]]` falls five
semitones and returns. A double stop such as `[58,65]` occupies one
entry. Full X-Ray keeps these lists in `score.lead_by_bar[].pitches`.
Older responses with no pitches can still cue the attack. These are
the notes sent to the player. The [shared riff](INSTRUMENTAL-STREAMS.md#when-the-lead-meets-the-bass)
can use a different octave from the source estimate.

### Compare the lead's touch

In the lead pedalboard choose **Song Excerpt** and move **Lead attack
dynamics** from 100% to 0%. At 100% the instrument receives the played
accents. At 0% every lead attack reaches the instrument at velocity 80.
Try an intermediate setting to narrow the difference between light and
heavy touches. A held note keeps its existing attack.

Keep **Recorded tone motion** and **Recorded pitch motion** unchanged
for this comparison. The patch or amp can still respond differently to
a stronger note. Compare at a similar listening level. This control acts
on the performed notes, including any inferred or authored accents.
It does not measure how hard someone played the original recording.

For an MCP song preview set `role` to 2 and supply
`"tone_rig":{"attack_dynamics":0}`. For a new performance without any
other pedal settings, use `"tone_rigs":[null,null,{"enabled":true,"attack_dynamics":0}]`.
If a take has existing pedal settings, keep them and change only the lead
field. Values range from 0 to 1. Omitting the setting gives full dynamics.
Choosing another amp preset preserves the slider. **Reset to Stock**
restores 100%. The comparison leaves the original performance intact.

### Hear two picks on one pitch

Pick a passage with two back-to-back attacks at the same pitch. Cue
the **first** attack so the player can prepare the second. In the tone
panel for physical clean, crunch or fuzz guitar or picked bass, compare
**Pick separation** at 0% and 100% at the same volume. Listen for the
second stroke, then try less if the gap sounds exaggerated. Use the song
preview. The test riff may have no eligible pair.

At 0% the first note rings as usual. At 100% the player touches the
string for up to 45 milliseconds before the next stroke, capped at a
quarter of the first note. Only consecutive single notes picked on the
same string qualify. Holds, legato, overlaps, rests and chords keep
their timing. This is an optional performance choice. The recording
does not establish that the musician used this technique.

**Reset to Stock** restores 0%. Choosing a different amp preset for a
supported player keeps the amount. Switching to an unsupported instrument
or disabling physical strings clears it.

### Listen for tone motion

In **Melody and backing**, expand **Lead notes**. **Measured tone**
counts lead attacks with at least one measurement of harmonic color.
This is an estimate from the recording. It does not tell us which
pedal or picking technique the musician used.

[Cue a lead attack](#cue-a-single-lead-attack) to see its gold curve.
The three numbers under **Tone estimate** give the center of energy of
the matching harmonics in the first, middle and final thirds of a
segment. Higher numbers indicate more energy in the upper harmonics.
A dash leaves a gap in the curve. **Held +359 ms**, for example, means
the same note gets a new sweep 359 milliseconds after the attack.
The plots for one note use a common frequency scale. Use the numbers
to compare different notes. The trace shows the
request sent to the guitar. The pitch trace and the sound coming
out of the amp can both move differently.

For a synthesized lead, the [experimental synth response](INSTRUMENTAL-STREAMS.md#tone-motion-on-a-scheduled-synth)
moves the patch's own low-pass filter when the attack has at least
two different estimates. Later hold curves currently play only on
physical strings. The pedalboard controls below apply to the electric
guitar.

Open the pedalboard for the electric guitar or synth lead. Choose
**Song Excerpt** or the time of the attack you cued. The short
preview uses the selected instrument throughout. A song can
switch instruments at bar boundaries.
Move **Recorded tone motion** between zero and 100%. Listen for a note
getting brighter and darker while its pitch stays steady. Zero gives
you the same notes and accents with the measured movement off.
A [synth layer with a low-pass filter](INSTRUMENTAL-STREAMS.md#tone-motion-on-a-scheduled-synth)
keeps its built-in sweep. Listen for the change on the attack
and during a held note. Layers without a compatible filter can
still play measured pitch. On guitar the player can also use the
measurements to [choose a string after a rest](INSTRUMENTAL-STREAMS.md#choosing-a-string-after-a-rest).
Moving this slider keeps that fingering in place.

The slider starts at full strength and keeps its position when you try another
preset. **Reset to Stock** restores the original depth. **Test Riff**
has no recorded movements. Older performances and unmeasured notes
have none either. On a driven guitar the moving resonance also picks
up some of the grit from the fuzz setting. A clean rig with zero
fuzz keeps the moving filter alone.

For a quick run, the learner measures each note's thirds between
its estimated start and the next boundary. It counts each spectral
window once, even when several analysis frames refer to it. Relative
accents require at least two distinct windows per note. With less
evidence the player keeps its existing accent rules.

For a measured attack, the performed X-Ray preview gives `tone_hz` as
three frequencies in time order. A zero in the array marks missing
evidence. In a phrase reply, `bars[].lead.tone_attacks` includes
measurements beyond the preview. For individual notes, look up the
attack's zero-based position in that bar's `entries` in the optional
`bars[].lead.tone_hz` object. For example, `"1":[420,0,710]` describes
the second attack with no estimate for the middle third. X-Ray uses
the same keys inside `score.lead_by_bar[].tone_hz`.

When the string keeps ringing, `held_tone_hz` uses that same attack
index. Each row contains the absolute start frame of a later sweep
and three frequencies. Look in the bar where the attack happened,
even if the sweep falls in a later bar. A held update leaves the
attack count alone.

To audition the stored performance
through MCP, use `studio_tone_preview` with the saved job, role 2,
its electric guitar instrument ID and `"tone_rig":{"tone_motion":0.5}`
for half depth. This leaves the other pedal settings at stock.

### Listen for pitch motion

A violet dot above a [lead attack](#cue-a-single-lead-attack) means
the recording gave us a pitch estimate inside that note. Cue the
attack to see the curve. Read it left to right. The dashed line is the
written pitch. A rise of 100 cents is one semitone. The range beside
the curve shows how far this estimate moves in each direction. The
line describes the request to the player. It cannot identify a finger
movement or measure the resulting audio.

A scheduled synth lead adds the measured movement to the patch's
own pitch modulation. If the end of the note is unknown, the
measured movement returns to zero before the next interval.
The comparison controls below apply to the electric guitar.

On the electric guitar or synth lead's pedalboard, choose **Song
Excerpt** or the time of the attack you cued.
Leave **Recorded tone motion** alone and compare **Recorded pitch
motion** at 100% and zero. At zero, the player uses its ordinary
bends and vibrato. Preset changes keep both sliders. **Reset to
Stock** restores both to 100%. **Test Riff** and older takes have
no recorded pitch curves.

For the same comparison in MCP use `studio_tone_preview` with the
saved job and `"tone_rig":{"pitch_motion":0}`, then try 1. To cue an
attack, set `start_frame` to its exact frame in the original song.
The first number of each `bars[].lead.entries` pair is that frame.
A missing attack returns an error. Omit the cue for the usual excerpt.
The performed X-Ray preview carries five signed `pitch_cents` values
on each measured note. For the full performance, read
`bars[].lead.pitch_cents` in a phrase reply. Keys count attacks from
zero inside that bar. A missing curve means no estimate is available.

## Bring the idea back

In **Hook returns**, choose **Let WFC decide**, **Opening only** or
**Require at bar**. Bar numbers start at 1. A two-bar phrase can start at
3, 5, 7 and so on. A required return must fit through its last step and
respect silence and role locks. It can follow the opening immediately.
It leaves other phrase slots open. A return reuses the generated idea.
The stream moves the generated lead line by one interval from the new
bass root and register. A variation keeps the head and can change its
answer. Shared bass notes and the optional semitone clash guard can
adjust a pitch. Only the opening controls the drum entrance.

For a new analysis the learner compares each eligible 16-step source
window with up to eight later windows at two-bar intervals within the
same analysis run. It compares sounding pitch classes under one shared
transposition. A moving part needs at least nine matching steps across
three pitch classes, and the lead needs four matching steps. The score
adds the strongest qualifying part's count to the lead count, favoring
the earlier return on a tie. The evidence belongs to that source example.
A repeated bass with an unrelated lead can still give a false positive.

With **Let WFC decide** on a directed hook, WFC considers theme boundaries at multiples
of the measured interval, skipping drops and the phrase immediately after
the opening. The match count multiplies the learned phrase role weights.
The hook slot's weight is the other slots' combined weight times the ratio
of matches to misses, with a minimum denominator and weight of one. This
is a preference. A different role or motif can win. Older styles without
return evidence still allow incidental reuse.

Inspect the opening in **Song X-Ray** to see which proposals won. Click
a bar to stage a required return for **Styles**. Review the other settings
before generating. This action does not modify the style or the current take.

## Native request

Set the existing stream duration and seed, provide the learned production
corpus and motif bank, and enable production. The portable
[directions](../src/pythian.music.directions.pas) record is independent of
WFC. The [hook solver](../adapters/wfc/pythian.wfc.hook.pas) and the
[instrumental stream](../adapters/wfc/pythian.wfc.instrumental.stream.pas)
resolve the musical decisions.

```pascal
LOptions.MusicFrames := Int64(75) * LSampleRate;
LOptions.Seed := 2026;
LOptions.EnableProductionGraph := True;
LOptions.Directions := DefaultCompositionDirections;
LOptions.Directions.GuitarFocus.EndMs := 12000;
LOptions.Directions.PreferBassAccents := True;
LOptions.Directions.FollowContour := True;
LOptions.Directions.FollowBreaks := True;
LOptions.Directions.RequireBreaks := False;
LOptions.Directions.WaitForGuitar := True;
LOptions.Directions.ReturnBar := 0;
```

To bring the opening hook back at bar 13, set
`LOptions.Directions.ReturnBar := 13`. Only the bar is fixed. WFC can change the sections, register and other returns
when it solves the request again. Zero leaves placement open and
−1 allows only the opening. For an entirely unguided solve, omit
the directions and leave the stream options at their defaults.

The optional source ID is the source SHA-256. Omit it to focus on the same
range in each track. Both endpoints are milliseconds from the start of that
source. The end is exclusive. Set both to zero for no focus. Focus weights
an entire retained motif when its evidence intersects the range. Inspect
`focus_matches` to detect a range with no retained examples. Older banks can
still generate without source coordinates.

## Studio jobs and MCP

The Studio job field is `instrumental.multi_graph.directions` when learning,
or `multi_graph.directions` when generating from a style. The MCP argument
is `directions` on `studio_learn_clip`, `studio_learn_bulk_style`,
`studio_generate_from_style`, `studio_blend_styles` and `studio_batch_generate`.
Omit it for automatic generation. Set `opening` to false to change
ordinary replies alone. For example, this keeps the original backing
plan without requesting a hook.

```json
{ "version": 1, "opening": false, "replies": "through" }
```

The `replies` modes are `auto` (default), `single` and `through`.
An explicit directions object defaults to `opening: true` for existing
callers. Opening fields such as `wait_for_guitar` conflict with
`opening: false`. Inspect `phrase_graph.replies` for the mode. Each
eligible phrase has a `reply` with zero-based `eligible_steps`,
`break_steps`, `pair_eligible_steps` and `paired_steps`. Eligibility is
the union of possibilities. The chosen example, when present, supplies
the actual break and pitch evidence. The performed journal records
each attack, including subdivisions within a step.

The following request additionally directs the opening.

```json
{
  "version": 1,
  "focus_start_ms": 0,
  "focus_end_ms": 12000,
  "prefer_bass_accents": true,
  "follow_contour": true,
  "follow_breaks": true,
  "follow_pairs": true,
  "require_breaks": false,
  "wait_for_guitar": true,
  "phrase_end_step": 0,
  "latest_eligible_step": 0,
  "return_bar": 0
}
```

A positive `phrase_end_step` requests an exact end within the sixteen-step
phrase. Some short ends have no usable answer. A positive
`latest_eligible_step` limits the length of the closed window. For example,
14 and 12 conflict when waiting is required. Zero leaves each choice open.
A contradictory lock and a backtrack limit have different diagnostics.

The optional `follow_contour`, `follow_breaks` and `follow_pairs` default
to true on a directed request. Pairs require both a followed contour and a
selected break. Set `follow_pairs` to false to compare the same hook with
a single lead. `require_breaks` defaults to false. Setting it to true
with `follow_breaks` disabled is a conflict.
Set `return_bar` to -1 for opening only, 0 for automatic or an odd bar from
3 onward for a required return. The head's optional `recurrence` includes
the second source span, shift modulo 12 and match counts. Roles 0, 1 and 2
mean bass, harmony and lead. Each entry in `phrase_graph.phrases` shows
`return_suggested`, `return_weight`, `return_pinned` and `plays_hook`.
Add one to the internal `start_bar` to obtain the bar number in Studio.

Read `phrase_graph.opening` for the selected fragments, source frames, entry
window, number of alternatives, and the generated steps. Source timestamps
describe the observed motif windows. The split and answer offset identify
the fragments used. `plays_hook` marks the phrase slots that use the new
hook, including variations. These are planning decisions, not audio onset
measurements. A repeated slot is possible but not guaranteed.

### Repeated rhythms inside an opening

In **Learn** or **Styles**, choose an opening and focus a source passage.
For an unpinned take without an opening hook, try
[Follow entrances](INSTRUMENTAL-STREAMS.md#follow-recorded-entrances)
to let WFC decide when bass, lead and percussion join. A chosen hook
takes precedence over that experiment.

Enable **Learned Groove** and **Learned Motifs**. There are two ways to
use the repeated rhythm.

- **[Match phrasing](INSTRUMENTAL-STREAMS.md#match-phrasing-across-two-bars)**
  lets WFC choose between a repeated figure and the full set of answers.
- **Require the focused rhythm to repeat** leaves only answers that keep
  the figure. This works with Match phrasing on or off. If no distinct
  answer fits, widen the passage or relax the conflicting direction.
  Clearing the requirement restores the ordinary choice.

In **Song X-Ray**, look for **Repeat** underneath the opening guitar.
A filled circle (●) marks a lead attack in the pattern. A diamond (◆) marks
one of those attacks where bass and the same drum voice also entered
in both source bars. Listen for that accent at the corresponding
place in each generated bar. The backing players have their own
choices and may play through it.

Pythian checks a single focused example for at least three lead attacks
in the same eighth-note positions, with the same intervening holds and
rests, the same signed pitch changes and at least one change of pitch.
The second bar may start on a different note. Both bars need observations
throughout the figure and at least one shared bass and drum accent.
The proposed opening must retain the rhythm across both fragments.
Its notes, subdivisions and ending can change. Two identical bars or
a transposition alone cannot qualify as the new answer.

For the preference, pass `True` as the last argument to `SolveHook`
or enable `MatchPhraseBacking` on the instrumental stream. For a
requirement, set `RequireFigure` in the directions. Both default to
false. This native example focuses the first twelve seconds and lets
the rest of the song move on after the opening.

```pascal
Options.Directions := DefaultCompositionDirections;
Options.Directions.GuitarFocus.EndMs := 12000;
Options.Directions.RequireFigure := True;
Options.Directions.ReturnBar := -1;
```

The equivalent `directions` value for Studio or MCP is

```json
{ "version": 1, "focus_end_ms": 12000, "require_figure": true, "return_bar": -1 }
```

A requirement needs an enabled opening and a focus with a positive end
time. WFC checks it alongside novelty, the phrase ending and required
breaks before choosing an optional guitar exchange. A missing example,
a passage without a measured repeat or an impossible combination of
constraints stops generation. No free answer can replace a requirement.

In `phrase_graph.opening`, `figure_candidates` counts the remaining
splices that can carry a repeated figure. `figure_weight` counts the
intervals in the longest qualifying figure. For a preference, WFC
compares that weight with a free choice of weight one. A free reading
retains the full remaining domain. With `require_figure` true, the
solver skips this vote. If `figure_selected` is true, `figure_attack`
and `source_band_accent` identify the steps in the opening plan. With no
supported choice, these fields are absent. **Opening only** still
prevents a requested return later in the song.

### Guitar exchanges

Focus a passage in the opening controls and allow backing breaks.
If the selected example has two or more groups of adjacent, on-time
lead attacks over dips in the backing, WFC can keep their spacing.
The splice has to fall between groups. The answer needs its own
observations at the required steps. An extra break that fills the gap
doesn't qualify. A longer answer can add notes after the last group.

Read **Guitar exchange** in the opening plan. It counts how many
legal hooks could keep the spacing. Follow the filled diamonds on
**Breaks** and listen for the band between the runs. The source
windows can overlap. A repeated sound does not prove the player
repeated a figure in the recording.

In `phrase_graph.opening`, `exchange_candidates` counts compatible
splices after checking the ending, drum window and novelty.
`exchange_weight` is the highest number of supported groups among
those choices. WFC weighs keeping the exchange against a free
choice with weight one. With `exchange_selected` true, the plan
gives the chosen `exchange_groups` count and the zero-based
`exchange_steps` from the head. The free choice retains all legal
splices and honors any required break. Without compatible choices
these fields are absent and the ordinary solve continues.

### Let WFC find a figure

In **Learn** or **Styles**, leave the opening direction off. Turn on
**Match phrasing** with Learned Groove and Learned Motifs available.
For an unpinned instrumental arrangement, WFC can offer a two-bar figure
when the recorded lead repeats a rhythm with pitch movement and shares
an accent with bass and drums. No time selection is needed. This uses
the retained examples and makes no assumption about genre.

Listen to the opening. Look in Review for **WFC chose a repeating figure**.
The opening uses a new combination of fragments. It does not require
the kit to wait. WFC can also choose a free arrangement, leave the
figure alone after the opening, repeat it later or vary it. A short
take, a silent phrase or an unsupported response can have no audible
return. Opening directions and saved entrances keep their own rules.

The number of available endings is a choice count. To hear a specific
one, look for a played return with a varied ending. Compare the last
attacks after the repeated head. In a backed variation the lead can
change intervals while preserving the rests and pickup positions.
If a return at a particular bar matters, use the controls below.

### Varying a hook return

In **Learn** or **Styles**, open **Opening and guitar replies** and
choose how the hook should come back. Follow the lead line and keep
Learned Groove and Learned Motifs enabled to try a different ending.

| Hook returns | Placement | Ending |
| --- | --- | --- |
| Let WFC decide | Automatic | Ordinary phrase choices |
| Opening only | No return | Opening stays intact |
| Require at bar | The chosen odd bar from bar 3 | Replay by default |
| Vary if it returns | Automatic | Offer alternatives on a learned variation |
| Vary at bar | The chosen odd bar from bar 3 | Prefer a different measured ending |

**Vary at bar** requires the placement. It can replay the original
answer when no alternative fits. An explicit phrase role takes
precedence. Pin a learned motif to replay it. A learned variation
can use a different ending.

For a native request, start with `DefaultCompositionDirections`,
set `DevelopAnswer := True` and set `ReturnBar := 9` to try the
ninth bar. Leave `ReturnBar` at zero to let WFC choose the placement.
The equivalent Studio and MCP direction is

```json
{ "version": 1, "develop_answer": true, "return_bar": 9 }
```

When the band keeps playing, WFC can change the pitches while
keeping the same head, split and phrase length. A candidate must
also preserve the attacks, rests, holds, subdivisions and pickup
offsets. It needs at least two measured attacks. A shared lead
pitch, a selected double stop or an inherited entrance lock can
rule out this change. A simple transposition supplies no new choice.
A selected guitar exchange takes priority.

For a focused exchange, the alternative must keep the same head,
split, phrase end, backing breaks and sequence of attacks, rests
and holds. The answer needs at least two on-time measured attacks
over the exposed backing, without a selected double stop. Subdivisions
can change. WFC chooses among different compatible lines. Overlapping
windows with the same interval classes and subdivisions count once.
The player fits the whole line in one register and carries the last
subdivision into a tie. Without support the ordinary variation remains
available.

In the saved phrase, `hook_answer` records the number of distinct
alternatives in `choices`, the zero-based motif `slot`, `example`
and source `start_step`. The first played attack is at `first_step`
in the phrase. The three pitches in this object describe the source
before transposition. A varied ending over the band carries
`kind: "backed"` and the selected source example's frame range.
`opening.backed_answers` counts the alternatives for that reading.

In **Song X-Ray**, open the performance details for the opening and
its return. Compare the planned and performed attack steps first.
Then compare the head and the ending separately. An ending can start
on another note and still keep the same interval. Moving from C to
G below and from D to A below both give a drop of five semitones.

The read-only `hook_comparison` uses the first lead attack of each
eighth note in the performed journal. Each fragment has `reference`
and `performed` arrays. A value of -1 means no unambiguous pitch is
available. A chord still counts as an attack. `matching_intervals`
counts equal signed pitch changes among the `compared_intervals` between
first attacks. A rest on both sides keeps the connection. A missing,
extra or ambiguous attack breaks it. The head and ending start fresh.

When either side has several attacks in one step, `strike_groups`
shows all of them in order, including the first. For example, a step
that begins on C may rise seven semitones in the opening and fall
seven in a return. That change is visible even when the first pitches
on adjacent steps stay level. Studio displays the two pitch paths and
the changes within the step separately from the first-attack count.
A varied ending uses its selected example and the subdivisions at
the corresponding motif offset. A missing strike stays missing.
The comparison is absent when the performed journal or fragment
evidence is missing. Listen to the lead stem for articulation and feel.

### Edit just the returning lead

In **Song X-Ray**, expand **Opening performance** or **Return performance**.
Choose **Edit this lead**. Studio stages a two-bar edit using the saved
start and end frames, even when the two bars have different lengths.
The title shows the range and, where available, the lead recipe and
original take seed. Staging submits nothing.

Set a new WFC seed. Narrow the pitch range if needed. Choose **Generate
lead variation** to make a child take. WFC can depart from the original
figure within those bars. The comparison in Review keeps the original
plan and shows the latest performance. A note edit with a saved report
also shows its own seed, parent and affected frames. The displayed
last frame is inclusive. A note can still ring past its written end.

Studio can change a pitch without replacing the performance. Each
changed score note must have one matching played attack in its time
slot. A late pick stays late, its velocity and tone stay intact, and
the new pitch continues through any held cells inside the edit. If
the mapping is ambiguous or the score changes rhythm or expression,
Studio can rebuild the selected passage from the score. Review tells
you which happened. Listen for any change in feel before keeping it.

**Use whole take** clears the staged edit and restores your previous
part selections. If you change tracks, choose a passage again. An old
selection cannot apply to another take. Studio offers the shortcut
only when both the performance comparison and the two contiguous
bars are available.

### Which passage played the figure

A motif can have several examples. When Studio follows one of them,
the source window matters even when the notes look alike. Listen for
the relative strength of the picks, the time between them, the tone
and the small pitch movements. In a linked reply the first figure
plays again at the second step's base velocity. A new hook takes its
answer from `answer_start_step` and drops any approach from the
discarded note just before it.

In a saved example, `lead_touch_steps` lists the measured groups.
Each row holds the zero-based step, action (1 attack or 2 hold),
note count, pickup offset code, two semitone offsets from the first
note and the same measurements used by `lead_touches`. The group
must fit the selected step. Missing or incompatible measurements
leave the player its ordinary articulation. A hold can change tone
without introducing a pick. The performed score shows what reached
the instrument, including timing adjustments for shared drum hits.

A triplet pickup waits for its position in the beat. You may hear the
previous note continue until then. A tie after a quick run carries the
last pitch of the run. A conflicting chord can end it early. Listen to
the lead stem on its own to distinguish a tied note from a repeated
pick. A backing arpeggio leaves rests in the learned lead intact.

An empty list means there are no usable measurements. Older examples
may lack the field. For a single example the motif's original touches
remain available. A choice between several older examples has no
reliable local timing or accent information.

### Stage a change through MCP

To inspect one phrase, call `studio_job_xray` with `job_id` and
`"phrase": 0` for the opening. The reply shows that phrase's saved
role, density and motif, plus any lead plan or backing break. The
`bars` rows include the saved frame range, groove and available
`drum_step_masks` in kick, snare, cymbal order. Bit zero marks the
first eighth note of each bar. The optional `chord_steps` row comes
from the selected learned pattern. Zero is unknown, 1–127 gives a
proposed attack velocity and 128 proposes a tie. The two numbers in
`chord_step_masks` mark played attacks and held steps, in that order.
Bit zero has the same meaning as in the drum masks.

For bass, optional `bass_steps` has eight positions. A value of zero
provides no strike, 1–127 proposes a strike and the high bit indicates
a hold. A set bit in `bass_carry_mask` allows a hold instead of the
proposed attack. The pair in `bass_step_masks` gives performed attacks
then held steps. An attack and subsequent hold within one step count
as an attack. Full X-Ray stores the pairs in `score.bass_step_masks`
by bar. Missing data is different from a pair of zeros.

A dotted edge on the bass row marks an experimental rest option.
The full pattern's `bass_optional_mask` records weak low-frequency
support in both the initial quarter of the step and its remaining
body. It cannot establish which instrument played. WFC can keep the
proposal or leave space, preserving measured kicks and solved bass
accents locked to the kick. A weak hold can continue a rest until new
support arrives. The cyan marks still report the actual performance.
A blank performance alone does not identify the cause of a rest.

Optional `chord_releases` (proposal) and `played_chord_releases`
(performance) rows give the percentage elapsed in each of the eight
steps at release. Zero means no release recorded. A release exactly
at a boundary belongs to the preceding step at 100%. The performed
row reports the first transition to rest in each step. Full X-Ray
stores these rows in `score.played_chord_releases` by bar, with gaps
for absent rows.

Each available `lead` row reports `attacks` and `join_requests`.
Optional `join_entries` lists zero-based indices into that bar's
`entries` array. Each index identifies the later attack of a requested
connection. Index 0 can refer to a transition from the previous bar.
A missing list supplies no positions. Full X-Ray uses the same fields
under `score.lead_by_bar`.
The optional `theme_pitches` object gives
`anchor_step`, `shared_steps` and `matching_intervals` plus two arrays
of sixteen MIDI pitches, `reference` and `performed`. A value of -1
marks an unavailable pitch. The full X-Ray holds these rows under
`score.theme_pitches`, indexed by phrase with gaps for missing rows.

When WFC finds [a new answer](#hear-where-the-answer-changes),
`theme_line.answer` gives the source `root`, planned `pitches`, and
phrase `steps` for the second bar. Subdivisions repeat a step.
`join_at` is the index of the attack completing the first new
four-note turn. Row *i* of `figures` describes attacks *i* through
*i* + 2. It identifies a matching `slot`, `example` and starting
`attack`, and reports the number of eligible states in `choices`
before collapse. Indices start at zero. The player can transpose
the plan. Use lead entries for the actual frame times.

Divide frame positions by `sample_rate`
to cue the generated audio. The end frame is exclusive. Omit `phrase`
when asking for `"detail": "full"`. The bridge still reads the full
X-Ray from Studio and sends just the selected passage to the caller.

Use `studio_resolve_multigraph` with arrays of pin rows. The earlier
object-map description did not match the worker. Bar and phrase
indices start at zero. Put a role and density for the same phrase in
one row. This request pins the groove of the second bar and changes
the lead density of the first two-bar phrase.

```json
{
  "parent_job_id": "replace-with-your-completed-job-id",
  "seed": 2026,
  "bar_pins": [{"bar": 1, "groove_pattern": "gp_core_1"}],
  "phrase_pins": [
    {"phrase": 0, "role": "phr_learned_motif", "density": "cd_lyrical_hook"}
  ],
  "keep_player_settings": true,
  "wait": false
}
```

Use a groove available to the parent track. For the phrase density
choose `cd_sparse_sing`, `cd_lyrical_hook`, `cd_driving_peak` or
`cd_tacet`. Omit an optional field to leave that choice to WFC.
The client forwards `bar_pins` as `production_pins`. It keeps
available synthesis settings by default. For an ordinary recording
job it also carries over the six saved levels when available.
A fresh solve can still change the rest of the arrangement.

## Reuse and inheritance

When multiple parents offer the same top motifs, the initial pool can
leave some of the twelve slots empty. In that case the solver considers
the rest of each active parent's retained bank as well. It normalizes each
represented parent's share over its surviving material. A repeated example
at the same source interval occupies one position in a merged motif.
Two intervals that only overlap keep their own pitch observations.
The same range from a different recording also stays separate.
The aggregate source phrase count includes observations from each input
and can include overlapping material.

- When learning with a saved style, `base_style_weight` controls identity
  from 0 to 90 percent. Zero keeps clip tempo and sound. Generate directly
  from the saved style to hear the pure donor.
- `base_style_enrichment` independently scales optional drum suggestions
  from 0 to 100 percent. It defaults to zero. This first implementation
  needs a learned groove and an active core pattern. An unobserved step
  can receive a suggestion. A confirmed rest, an observed hit, a pinned
  step or a closed window takes precedence. The measured probabilities
  remain separate from suggestions.
- Save a directed take with **This take only** to leave its new relationship
  out of the saved preferences. Choose **Prefer** or **Lock** to keep its
  phrase length and drum window under a new style name. MCP accepts
  `keep_entrance` on `studio_style_save` with values `prefer` or `lock`.
  A preference leaves other timings available. An incompatible lock reports
  a conflict. Parent records stay untouched. Saving listening feedback
  does not keep an entrance.
- A child retains distinct originating take IDs, with one entry per take.
  Repeated ancestry cannot multiply a saved preference. The current limit
  is 64 entries. An incompatible pair of locks requires a different
  selection of parents or a version without the conflicting lock.

## Scope of the evidence

The hook is assembled from beat-aligned learned fragments. The similarity
check rejects a candidate with fewer than two differing steps against any
retained motif after compensating for transposition. It cannot establish
originality against the full recording. At most twelve motifs and eight
occurrences per motif are retained. A sparse pitch estimate can still produce
a slow or unconvincing guitar line. The quality decision belongs to the
listener. Broader relationships, a full ancestry editor and general
technique inference remain open in the active tasks.
