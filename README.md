# Csound for Ruby

A Ruby frontend to Csound 7. Define instruments in Ruby, write scores note by
note, and render a WAV or play through your audio device. Ruby calls Csound's
C API directly using Ruby's Fiddle binding; Csound does the synthesis. There
is no subprocess, CSD file, or Ruby audio callback.

## How it talks to Csound

Each engine is a `CSOUND*` instance created with `csoundCreate` and started
with `csoundStart`. An instrument is a Ruby class that builds Csound
orchestra code, which is compiled into the running engine with
`csoundCompileOrc`. Notes are started with `csoundEvent`, with their values
passed as p-fields, so notes with the same shape share one compiled
instrument (see "Define instruments"). Function tables are created with
`ftgen`; no score text is generated. Rendering advances the engine with
`csoundPerformKsmps` until the last note ends.

## Setup

Requires Ruby 3.2+ and Csound 7. From the project directory, run:

```sh
bin/setup
```

Setup installs Csound with `brew install csound` on macOS if the library
can't be found, installs the Ruby dependencies, and verifies the native
binding. Homebrew must already be installed. On other platforms, install
Csound 7, including its development files (which provide `csound.pc`),
before running setup.

The library is found via pkg-config. To use a specific library instead, set
`CSOUND_LIBRARY` to its path.

## Write a score

```ruby
require_relative "lib/csound"

class Sine < Csound::Instrument
  parameters :pitch, amplitude: 0.1

  def define(note)
    envelope = linen(note.amplitude, 0.005, note.duration, 0.005)
    out_all opcode(:poscil, envelope, pch(note.pitch))
  end
end

score = Csound.score do
  note(Sine, at: 0, duration: 1, pitch: "A", amplitude: 0.15)
  note(Sine, at: 1, duration: 2, pitch: "F#4+10c", amplitude: 0.10)
  note(Sine, at: 1, duration: 2, pitch: 8.04, amplitude: 0.08)
end

score.render("study.wav")
# Or: score.play
# Or: score.run, which plays unless run with --render or -o PATH
```

Inside the `Csound.score` block, `note`, `section`, and `tempo` are the
score's own methods. Top-level helper methods called from the block can
call `note` the same way (see `sing` in `examples/daisy.rb`). A block that
takes an argument (`|score|`) is passed the score instead. `Csound.score`
returns the score, so a piece can end with `end.run`.

Without a tempo map, start times and durations are in seconds. Every other
keyword is a parameter of the instrument (see "Define instruments" below;
there are no built-in instruments). Notes may overlap and may be entered in
any order; there are no implied loops, patterns, quantization, or
randomization.

`Csound.score` (and `Csound::Score.new`) takes the CSD header settings:
`sample_rate:` (default 48000), `ksmps:` (32), and `channels:` (1). Output is
a floating-point WAV with `0dbfs = 1`; overlapping notes are summed, so
leave headroom. Output paths may contain spaces, but not double quotes or
backslashes, which Csound does not preserve in filenames.

`section do ... end` works like Csound's `s` statement: times inside the
block are measured from the end of everything written so far.

`tempo(0 => 100, 12 => 100, 18 => 40, 19 => 100)` adds a Csound `t`
tempo map. When set before adding notes, `at:` and `duration:` are in beats;
the library converts each start and end beat to seconds, interpolating the
seconds per beat between tempo points as Csound does. Instruments still
receive note durations in seconds. Tempo maps and sections cannot yet
be combined.

## Define instruments

```ruby
class Pluck < Csound::Instrument
  parameters :pitch, :amplitude, reverb: nil
  exact_parameters voices: 1

  SINE = Csound.table(16_384, 10, 1)      # like `f 1 0 16384 10 1`

  def define(note)
    envelope = linseg(0, 0.01, 1, note.duration - 0.01, 0)
    frequency = pch(note.pitch)
    voices = (1..note.voices).map { |voice| oscil(note.amplitude / note.voices, frequency * voice, SINE) }
    sound = voices.reduce(:+) * envelope
    sound = sound + nreverb(sound, note.reverb, 0.5) * 0.3 if note.reverb
    out(*pan2(sound, 0.5))
  end
end

score = Csound.score(sample_rate: 44_100, ksmps: 10, channels: 2) do
  note(Pluck, at: 0, duration: 1, pitch: 8.09, amplitude: 0.2, reverb: 2)
  note(Pluck, at: 1, duration: 1, pitch: 8.11, amplitude: 0.2, voices: 3)
end
```

An instrument is a subclass of `Csound::Instrument`, and the class name is
its name. `parameters` and `exact_parameters` take names for required note
parameters and keywords for optional ones with defaults. `at` and `duration`
are reserved; `note.duration` is always available. Subclasses inherit their
parent's parameters and can override methods, which is handy for instruments
that differ only slightly (see `examples/shared_effects.rb`). Helper methods
shared by several instruments can go in a module that each one includes;
they can call opcodes just as `define` does (see `examples/composition.rb`).
The instrument
implements `define(note)`, which describes how it sounds as Csound code: it
calls opcodes and finishes with `out`. Playing a note doesn't call it; see
below. Arithmetic on signals (`+ - * /`) builds Csound expressions.

Inside `define`, a note's numbers (and tables, and `note.duration`) are
placeholders, not Ruby numbers: each note sends its own values to Csound as
p-fields when it plays. Placeholders can go anywhere an opcode or arithmetic
takes a value, and `Csound.pch` accepts them (generating `cps2pch`). Ruby
can't compare or round them (`note.pitch > 9`, `[a, b].min`); use opcodes
such as `min` and `max`, which Csound evaluates per note.

Ruby does see each value's shape, so ordinary `if`s, loops, and methods can
depend on it: whether a parameter is `nil`, `true`, or `false` (as with
`reverb` above), a number, a table, or a list of a given length. To use a
parameter's actual value in Ruby, for example to loop over it, compare it,
or use it as an index, declare it with `exact_parameters` (as with
`voices`): `define` receives it exactly as given rather than as a
placeholder. Using a placeholder that way raises an error suggesting this.
`define` doesn't run for every note: it runs once for each different shape
and exact parameter value, and all notes that match share one compiled
Csound instrument; `examples/composition.rb`'s 181 notes compile 32. Because `define` may
run more than once, it should only build the instrument. Values an
instrument never uses aren't sent.

Opcodes available by name: `line`, `linseg`, `expseg`, `linen`, `oscil`,
`oscil1`, `reson`, `balance`, `noise` (Csound's `rand`), `buzz`, `mpulse`,
`nreverb`, `pan2`, `min`, and `max`. Any other opcode can be used with
`opcode(:name, *arguments, rate: :audio, outputs: 1)`, where `rate:` is
`:audio`, `:control`, or `:init`. Finish with `out` (one signal per channel)
or `out_all` (one signal to every channel).

Inside an instrument, `pch(note.pitch)` converts either Csound's numeric
octave.pitch-class notation (`8.01`, `8.061`) or a note name to Hz. It is
shorthand for `Csound.pch`. Numeric conversion uses `cps2pch(pch, 12)`; offsets.
Note names use A4 = 440 Hz, default to octave 4, and accept sharps, flats, and
signed cents offsets, such as `"F#4+10c"` or `"Bb3-7.5c"`.

Function tables are created with `Csound.table(size, gen, *arguments)`,
the equivalent of an `f` statement. Csound creates each table when a note
first uses it, whether an instrument refers to it or a note passes it as a
value. Make tables constants, in the instrument that uses them or in a module
of things several instruments share, rather than creating them in `define`,
which would give each compiled version of the instrument its own copy.

For a shared effect, `Csound::Bus` passes audio between instruments:

```ruby
REVERB = Csound::Bus.new(:reverb)
class Tone < Csound::Instrument
  parameters :frequency, :amplitude

  def define(note)
    sound = opcode(:poscil, note.amplitude, note.frequency)
    send_to REVERB, sound
    out sound, sound
  end
end

class Reverb < Csound::Instrument
  def define(_note)
    wet = opcode(:reverb, receive_from(REVERB), 1.5)
    out wet, wet
  end
end

Csound.score(channels: 2) do
  note(Tone, at: 0, duration: 1, frequency: 277, amplitude: 0.1)
  note(Reverb, at: 0, duration: 4)
end.run
```

The bus is cleared as it is read, once per control cycle. Only instruments
that send to a bus are affected by its receiver. The receiver is an ordinary
instrument, scheduled as a note; its note duration determines how long the
effect runs. Schedule bus senders before their receiver at the same time so
Csound processes them in that order. See `examples/shared_effects.rb` for
separate effect notes and a longer ring-out.

## Play from irb

```sh
irb -Ilib -rcsound
```

```ruby
# With Sine defined as above:
Sine.play(pitch: "A", amplitude: 0.1, duration: 2)
Sine.play(pitch: 8.09, amplitude: 0.05, duration: 1, at: 0.5)  # 0.5 s from now
```

`Instrument.play` returns immediately, so the prompt stays usable and notes
can overlap. The first call starts a shared Csound session (stereo, 48 kHz)
that keeps running; when a script exits, it waits for notes still sounding.
To use other settings, such as a score's, restart it with
`Csound::Live.start(sample_rate: 44_100, ksmps: 10, channels: 2)`.

`score.play` plays a whole score in real time and returns when it ends.

## Verbose output

`score.render(path, verbose: true)`, `score.play(verbose: true)`, and
`Csound::Live.start(verbose: true)` print Csound's messages to stderr as it
runs: drawings of each table, warnings, and the overall amplitudes at the
end. Each note gets a line as it starts, showing its instrument and
parameters (except those that are `nil`):

```
note     4.750  Tremolando  duration=1.7  amplitude=0.4  pitches=[8.06, 8.11]  pan=1  tremolo=14  waveform=ftable 102  formants=[1300, 3000, 5000, 6500]
```

Csound's own messages name instruments after the Ruby instrument with a
number (`Tremolando_1`), one for each shape the instrument is compiled for.

## Examples

Each example ends with `.run` on its score, which plays the score through your
audio device. Pass `--render` to write a WAV named after the script into
the current directory instead, `-o PATH` to render somewhere else, and
`--verbose` to see what's playing (`--help` lists these).

```sh
ruby examples/study.rb            # A simple instrument definition and score
ruby examples/live.rb             # Plays notes directly with Instrument.play
ruby examples/composition.rb      # A larger composition
ruby examples/hbd.rb              # A familiar tune
ruby examples/daisy.rb            # A computer sings "Daisy Bell", after Max Mathews
ruby examples/orchestra.rb        # The opening of Mozart's Symphony No. 25 on a synthesized orchestra
ruby examples/noise.rb            # A piece with a few sections
ruby examples/shared_effects.rb   # Selective reverb and delay sends
```

`examples/composition.rb` is a realistic composition fragment translated from a CSD:
eight instruments, function tables, two sections, and ramps between notes.
Compared sample by sample with Csound rendering the original CSD
(`--sample-accurate`), it matches to within 10⁻⁶ except for one sample at
the end of one note and the start of one note in the second section.

## Tests

```sh
bundle install
bundle exec rake test
```

The tests include native WAV rendering and require Csound 7, but do not open an
audio device.

## License

This project is available under the [MIT License](LICENSE).
