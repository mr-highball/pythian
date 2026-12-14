# Studio: Library → Selection → Generate

**Help** opens the lesson for your current step. Clip and import dialogs have
their own Help buttons. **Show me the controls** highlights the actual tool;
**Back to guide** returns to its lesson. Close returns to your current work.
Reading or showing controls does not play, record, generate or change choices.

## 1. Library

Put private WAV recordings inside `local-audio/collections/<collection>/`, or
choose **Music folder** to see the configured folder. `PYTHIAN_AUDIO_LIBRARY`
can select another private root containing `collections/`. Recordings, catalogs,
answers and generated music stay outside source control.

Search tracks or styles, choose a collection, and press **Add** beside the music
you want. The listing uses metadata and bounded WAV headers; it does not download
or analyze entire tracks. Play/pause auditions a recording without adding it.
Each track's **N clips** button opens its reusable saved clips, with original
time ranges, labels, independent audio previews and **Use this clip**. These clips
remain available across playlists. Whole-track selection collapses child rows;
switch it off to choose individual clips. Removing a choice from a playlist does
not delete the saved clip file.

**Add music** imports a WAV. **Record** opens microphone recording directly.
Stop recording, inspect it, then add it to a collection. Phone recording needs
the existing HTTPS setup.
The dialog also retains optional analysis, Experimental MIDI/note preview and
effects tools. These are optional exploration, not required Generate steps.
Importing identical audio reuses its catalog recording and existing title.

## 2. Selection

Tracks marked for learning teach Pythian. Whole tracks are selected by default.
Choose **Choose clip** to save one or several passages instead. Audition or edit a clip,
switch back to the whole recording, or remove a track. The selected duration
updates immediately. Playback never changes training inclusion.

Optional **Choose by label** selects matching collection/whole-track or saved clip
labels. Preview the named tracks and exact ranges before applying. A matching
whole track takes priority over its clips; otherwise the matching clips teach.
Other saved choices stay in the playlist, marked **Not selected for learning**.
Overlapping matching clips must be edited before applying. Labels match exactly;
they select material and do not infer a genre's instruments. Add optional clip
labels beside Start/End. Manual inclusion edits clear the label rule.

Changes save automatically. **Playlists** reopens saved choices or starts a new
playlist. Earlier projects open as separate playlists; original snapshots and
review answers stay preserved. Saving choices never starts learning.

Each saved clip becomes an independent WAV automatically. **Clip file saved**
and **Save WAV** appear when it is ready. Copying runs on the host with progress,
Stop and retry, so the phone can leave and reconnect. Labels and influence remain
linked without copying the audio again. Existing ranges are saved when used.
Learning verifies and reads these clip files; it does not rescan their full parent
recordings. A saved clip still works when its original is unavailable. Missing or
changed clip data fails explicitly instead of silently substituting the original.

The host's configured `PYTHIAN_STUDIO_ARTIFACT_ROOT` holds canonical WAVs and
`<catalog-namespace>/clips/<clip-id>.json` origin receipts. Each receipt links the
original metadata snapshot, exact source-frame range, sample clock, audio hash
and known license/provenance. Audio preserves source sample bytes and format;
collection/clip labels remain in immutable playlist snapshots. The original file
is retained. Library discovery metadata is not claimed as a full audio digest.

## 3. Generate

**Songs** in the header finds recent completed generations and named output
playlists. **Save to playlist** names the exact current mix without rendering or
copying audio. **Download WAV** saves a copy to the device. Output playlists are
separate from the input playlists used to teach Pythian.

**Save style** keeps a finished track's learned musical providers, instruments
and effects under a name you choose. **Use a saved style** opens a small chooser
in Generate. Choose one, set the track length and generate without reading or
analyzing the original recordings again. **Learn from my selection** switches
back; changing the selected music also returns to playlist learning. Saving a
style changes metadata only and never starts a job. Older tracks without a
retained model explain that a new generation is needed. Sound-only edits retain
their actual changed recipe and complete frozen model parent, so they can be
saved and reused too. Passage edits retain the requested limits/preferences at
their musical positions when saved as a style. Longer tracks keep those
positions; a track too short for them asks for a longer length. Exact audition
notes stay with the song. Saving never treats them as new training or invented
locks. The scoped-control consumer — DONE records
its qualification status. Those saved passage controls were deployed after
complete CI559; WORK records subsequent deliveries and preserved data.

In the **Styles** panel, **Style Blender** combines two saved styles.
**Musical influence** sets the same weight for all nine musical providers.
At either end, only the selected side supplies their examples. The stronger
side supplies rules and expression, with A winning ties. Both styles remain
in the history. **Starting sounds & FX** is independent. Automatic
orchestration can still change instruments during the song.

**Tempo** defaults to **Follow influence**. It averages how long a quarter
note lasts. With 173 and 77 BPM parents, equal influence gives about 107 BPM.
The preview uses rounded tempos. The performance uses the saved beat lengths.
Choose **Style A** or **Style B** to keep one tempo while moving the slider.
A supplies the form. When A has fixed sections, this panel keeps A's timing.
Save the result as a new style to use its tempo in the next blend.

The separate **Blend styles** dialog in the saved-style chooser combines two saved styles. **Music**
sets each musical idea's A/B weight and separately chooses whose note limits and
preferences apply. **Sounds** independently chooses each part's instrument,
effects and expression. **Timing** chooses tempo, master effects, sections and
shared musical context. Hear either parent's saved song in the dialog. Applying
choices starts no job; **Generate** combines the retained examples and performs
new instruments without scanning recordings. **Before** plays A's actual song.
Save the result as another named style to reuse it or blend it again. **Edit
blend** restores the current choices, including after reload. Changed choices
mark the existing player **Previous track** until another result is ready.
These controls were qualified through complete CI562 and live delivery. The
subsequent **Next track** estimate separates musical length from the sound tail:
two seconds of music with a two-second tail gives four seconds of playback.
Space counts the mix and six parts, including long WAV headers. Saved styles and
blends use their actual retained tails without scanning recordings or models.
An older browser draft may need its style selected again to load this metadata.
This estimate correction is delivered after native/JS/desktop/phone checks and
complete CI565. Actual musical usefulness remains in the
style task and WORK.

While generation starts or runs, a visible status and **Stop generation** remain
available across the three steps. Returning from background reconnects to the
same job. Stop intent is retained when a submitted request loses its response;
reconnecting does not silently submit that request again.

**More music controls · optional** explains and opens musical experiments.
It is not needed for ordinary Library → Selection → Generate.

Choose **Track length** in seconds, minutes or hours, then press **Generate music**.
The default is two minutes; plans from two seconds to24hours are supported.
The displayed disk estimate includes the mix, six parts and their sound tail.
Default instruments use one second; saved styles/blends use their retained tail.
Output storage grows with length; musical lookahead and PCM working blocks stay
bounded. Native admission checks free disk space before starting.
Optional **Track influence**
gives particular recordings more weight in learning; it is not playback volume.
The one action verifies/prepares selected sources, analyzes their included time,
learns musical providers, solves the WFC musical graph and performs Pythian
instruments. No manual labeling, proposal approval or authored starter is required.

The host computer keeps working if the phone sleeps or the page closes. Reopen
the same playlist to reconnect. One continuous workflow shows **Learn your music →
Plan the track → Synthesize audio → Save the result**. During learning, the counter
adds selected audio time across every recording or clip, including reused analysis.
During synthesis, it counts one persistent performance feeding mix and all six
instrument parts. Final saving counts all seven files and result publication.
File reads,
pitch/beat detection and intermediate saves update the activity without resetting
that progress. These are workflow steps, not an elapsed-time estimate;
the line below the bar shows the current file bytes, audio frames or work count.
Whole-track learning checks the full file's identity. Saved clips check only
their independent audio. Original comparison identifies the selected range in
the parent track; learning receipts keep local clip and original coordinates.
**Stop generation** cancels at a native checkpoint. A reconnect retries the saved
request rather than starting a duplicate job.

Play the result and **Save WAV** in the same step. **Compare an original excerpt**
plays a bounded reference from the actual selection. Playback pauses other app
players. **What Pythian learned from** shows analyzed and model-used duration
separately, plus the active label, source influence, proposed roles and excluded
recordings. A changed playlist is explicitly distinguished from an older result.

**Change sounds** makes another version of a finished track. Choose a Bass,
Harmony or Lead sound, then **Create new version**. Notes, drums, length, seed
and learning stay the same, including when your playlist has since changed.
Compare **Before** and **After**, or use **Back to previous version**. Stopping
the new render keeps the previous version available. The host continues working
after the page closes. Older tracks without saved notes need one new generation
before this control is available. The four current oscillator choices are a
starting point; deeper instrument and effect recipes remain planned.

**Change notes** changes selected parts within a time range. Start with the parts
you want to vary; **More choices** optionally limits each pitched part's MIDI
range or allows chords/rhythm to change. Choices must fit notes already in the
saved model. Keep other parts selected only when you allow them to change.
The requested range follows musical steps and the result displays its actual
bounds. Internal planning chunks do not pin old notes inside your passage.
Pythian reports a conflict or a valid unchanged result honestly. These follow-ups
reuse the saved models without learning again, retain the current instruments
and preserve the previous version. **Hear individual parts** compares the same
part Before/After; collapsing playback tools pauses their audio.

## Optional: Musical laboratory

In Generate, open **More music controls · optional**, then **Open musical
experiments** to try authored music or edited recording ideas. The main
Library → Selection → Generate flow remains the place to learn from your music.
The laboratory uses authored examples, optionally guided by your recording
ideas, with actual WFC decisions and the same native six-part synthesis,
progress, Stop and playback as ordinary jobs.

Analyze a recording in Choose clip, or an imported/captured input under
Earlier inputs & analysis, then press **Try these suggestions**. The optional
editor has Tempo & key, Pitch & part, Sound and Source tabs. Choose which part
uses a pitch line, correct notes/channel/context, bypass suggestions or enter
your own motif. **Use in experiment** saves the choices into the experiment;
it starts no learning or generation. Music-tab tempo/key edits retain their
actual correction origin. Clear recording ideas returns to authored input.
Only **Generate experiment** starts synthesis. Save/reopen retains the source
range, analysis identity, corrections and notes. These ideas are Experimental;
mixed audio is not separated into individual instruments. Ordinary playlist
generation continues without this optional step.

**Music** sets key, tempo and length, from one to32 four-beat bars. **Parts**
sets each part's sound or mix, plus pitched note ranges, activity, strength and
length. **Feel** fills editable energy/density/tension preferences; **Apply**
changes settings and starts no job. Follow the starter fixes its chords/rhythm;
Let WFC vary releases them. Preferences cannot override a hard pitch limit.

**Structure** optionally arranges named sections. Add a section, or repeat an
earlier one and choose the parts to keep. A repeat uses its source length.
Generated results can **Hear section** or **Change this section** through the
existing player/editor. Section changes may override that section's retained
parts; other sections stay saved. **Hear whole track** resumes full playback.
Experimental structure currently requires neutral activity/chord preferences
and100% global note strength/length. Each section has **Energy**, from0 soft
through50 neutral to100 strong. It changes new instrument attacks; held notes
keep ringing. Repeated parts keep their notes/rhythm while new attacks use the
current section's energy. Section density remains in progress.

Settings save automatically as named experiments. Reopen them in **Saved
experiments**. Only **Generate experiment** starts music. Successive generations
retain the last completed version for **Before/After**, including individual
parts. **Back to previous version** recovers it after a conflict or Stop. Closing
the page leaves native work running; returning reconnects to that same run.
**Experiment settings** returns to the form, and **Back to playlist** returns to
your recording-based choices. Contextual **?** help closes back to the form.
Settings retain their authored, recording-proposed and operator-corrected origins;
successful synthesis does not establish transcription accuracy.

## Current experimental limits

The long-generation result is validated:
actual hour playback/seeking, ordinary two-minute generation/reopen and24hour
admission/cancellation pass. A full24hour render has not been tested. Unsupported
learned constraints can still fail with an explanation; duration is never silently
truncated or satisfied with source fragments. Stop checks native checkpoints;
an I/O-blocked worker may need its supervisor's cancellation grace period.

All included audio is traversed in bounded windows. Pitch and pulse suggestions
use the first eight seconds of each window; spectral measurements cover the whole
window. A shared budget of 1,024 known eighth-note cells samples musical bars
across the selection. Analyzed duration is therefore larger than model-used
duration for long recordings. Unknown material and omitted time remain explicit.
Very short unsupported selections may be rejected with their choices preserved.

The arrangements are **Experimental**. Chroma, periodic pitches and spectral changes
propose bass, harmony, lead and percussion; this does not recover isolated source
instruments. The result performs primary Pythian instruments, never windows cut
from the training mix. Labels provide context until explicitly used in **Choose
by label**, where they select the sources/clips that teach. Influence changes
actual training counts. A genre label alone does not choose an instrument.

Source verification and first analysis can take time. Saved proposal caches are
reused. Disk latency can also affect jobs that process many small files.

Open **Songs**, open a finished track, then choose **Sounds & effects** to edit
its instruments and racks. **Create new version** keeps the saved notes and
learning model; compare Before/After or expand **Hear individual parts**.
**Saved sound setups** saves the complete sound settings without starting a job.
The editor is optional; the main Library → Selection → Generate flow stays simple.
See the accepted sound-design scope.

The listening workbench puts one question
and its player first. Choose review opens pending/completed questions; Help stays
in place. Hear selects the mix or a part, and Before/After keep the same position.
Notes show time; Save & next records feedback without retraining. Original context
is available when the experiment has a real recording reference.

The graph workbench and operator usefulness of
styles/blends remain open. The broader current Studio guide
is delivered. Existing library foundations do not imply that the simple Studio
exposes every graph control.
Optional correction/bypass of recording-derived musical proposals is
delivered. Importing/analyzing recordings and
automatic playlist learning do not require that editor.
Historical operator workflows are development records, not required steps in
this interface.
