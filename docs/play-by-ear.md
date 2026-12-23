# Play by ear: guitar path and jam practice

Home → Play by ear opens two connected, offline practice modes. They use original
in-memory synthesized sound and collect no microphone input, account data or new
analytics. Results describe listening choices, not guitar performance.

## Get off tabs

Two guided four-chord lessons (G–D–Em–C and Am–C–Dm–E) lead into a third lesson
without reference tones or bass isolation. After that, **Try a fresh progression**
chooses a different order from six reviewed patterns in G major / E minor.
This is a small practice bank, not an unlimited song-transcription curriculum.

The learner hears a complete progression, then works through root and quality as
separate steps. Root choices show locations on a standard-tuned guitar. The guided
steps offer reference notes and isolated bass; the quality step can compare a
major and minor triad on the chosen root. That comparison keeps root, register
and fifth fixed and changes only the third. It uses a compact triad above the
bass, not the original open-string voicing.

First submitted choices are retained. Feedback distinguishes root and quality
errors, offers chosen/actual chord replay, demonstrates the third, and gives the
answer's six-string shape. Recap counts exact choices and choices made without
hints **or** reference comparisons. It does not establish perfect pitch or real
song transcription ability. Humming and finding the bass on a guitar are practice
prompts; neither is recorded or graded.

Backgrounding, an interruption beginning, or removal of the audio output stops
playback. Interrupted initial listens never unlock answers. Returning to a
building step after pausing requires another complete listen. Replaying a whole
progression while answering keeps the current step and choices visible.
Progress is session-local and resets when the mode closes.

## Stay in the jam

One chorus of straight-time 12-bar blues in A, four beats per bar, at 60 (default),
80 or 100 BPM. The form is I–I–I–I–IV–IV–I–I–V–IV–I–V, voiced A7, D7 and E7.
There are **six changes**, at bars 5, 7, 9, 10, 11 and 12. A7 occupies seven bars.
Original plucked chords, bass pulses and non-tonal clicks provide accompaniment.

Choose a chord once and hold it until the harmony moves. The first actual switch
at each change is scored; reaching the right chord on beat 1 or 2 counts. A wrong
first switch can be corrected so practice continues, but correction does not
rewrite change credit. Staying on A7 earns zero changes. Already holding a correct
chord at the boundary is explained in the recap and does not earn switch credit.
The secondary bar metric records the final held choice in each bar.

Guided practice reveals chord cues and marks its results assisted. By ear hides
live chord names and correctness feedback. **Find my place** reveals the current
and next chord and marks both bars assisted. Caught changes and independent
changes are separate. The score does not establish whether the user listened,
memorized the form, or played the right chord on a guitar.

Preparing is shown until the actual playback clock starts. A four-beat count-in,
beat indicator and bar index share that clock. Pause/resume replays the current
bar after another count-in, preserving held choices and first switches. A replay
cannot reopen a scored timing window. Restart clears the chorus. Failed playback
cannot produce completion, and configuration is locked during a chorus. Entry
never autoplays sound.

## Sound and verification

`EarPracticeSound` creates mono 16-bit PCM WAV at 22,050 Hz. Its deterministic
harmonic oscillators stay in tune, with higher partials fading faster and a 7 ms
per-note strum. Bass uses fewer harmonics. Clicks are filtered seeded noise.
A single linear phrase gain preserves the signal, with peak attenuation for
unexpected overlap; it does not add saturation products to chord mixtures.
No samples, downloaded audio, commercial recordings or song excerpts are used.
This is synthesized practice sound, not recorded-guitar realism.

Run silent deterministic checks:

```sh
python3 scripts/verify-ear-practice/run.py
python3 scripts/verify-ear-practice/run.py --audio-audit
python3 scripts/verify-daily-riff/run.py
python3 scripts/verify-practice/run.py
```

Native `PlayByEarUITests` covers the progression, specific feedback and recap,
held-chord full chorus, recovery, pause/background, and largest accessibility
text. Most tests use `--design-demo --ear-silent-preview`, a DEBUG-only silent
clock. One uses `--design-demo --ear-muted-audio-check`: real rendering,
AVAudioPlayer and playback timing, with volume zero. Both fixtures are excluded
from Release. The hands-on preview uses `--design-demo` alone, with real audio
only after the user presses a playback control. DesignDemo bypasses accounts and
production writes; its Home statistics are fictional.

Numerical signal checks measure pitch, levels, headroom, DC offset and clean
endings. They do not replace an audible musician review. Physical-device output
routes, headphones, speaker sound quality, and long-term learning efficacy remain
unverified.

## Claude collaboration

Claude Opus contributed a development proposal and separate critical reviews of
relevant source and synthetic tests. Tool access, hooks, browser integration and
session persistence were disabled for these reviews. No credentials, account data
or unrelated source was supplied. Initial plan-mode calls failed to produce useful
reviews; those are not counted as substantive collaboration.

Adopted and tested ideas include scoring harmonic changes, plucked harmonic
sound, isolated-third comparisons, explicit preparation, clearer recap feedback,
audio-session cleanup, and interruption-type filtering. Proposed bar counts and
some suggested scoring changes were rejected after checking the actual form:
constant A7 must not earn change credit, early holding is explained rather than
rewarded, and corrected held choices deliberately differ from first switches.
The supplied Karplus–Strong code was not copied; exact harmonic synthesis avoids
its unverified tuning behavior. Claude has not run the app or listened to sound.
The review record and numerical/native evidence are in the adjacent
`ear-path-evidence/claude` folder.

## Integration and delivery boundary

Independent checkout: `codex/ear-path-jam-20261105`, based on `440e025`.
Initial implementation commit: `305412af27dbfe73b88d272a0a45d901d4adc596`.
The other Daily Riff checkout, its devices and TestFlight work are untouched.
The only shared integration file is `HomeView.swift`: a state property, entry
card and presentation. Preserve the owner's newer Daily Riff changes when merging.

Local commits are authorized. Push is pending explicit approval. No merge,
version/build-number change, signing change, archive, deployment or TestFlight
upload is part of this work. A simulator preview is not evidence of inclusion in
TestFlight. Final build/test outcomes are recorded with the tested source hashes
in the adjacent evidence folder.
