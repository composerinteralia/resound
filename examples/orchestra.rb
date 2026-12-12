require_relative "../lib/csound"
require_relative "support/midi"

# Mozart, Symphony No. 25 in G minor, K. 183: the first 37 bars of the
# Allegro con brio, played by synthesized oboes, horns, and strings in a
# concert hall.
#
#   ruby examples/orchestra.rb            # plays through your audio device
#   ruby examples/orchestra.rb --render   # renders orchestra.wav
#
# The notes come from the Mutopia Project's public-domain edition (after
# Breitkopf & Härtel, 1880; typeset by Stelios Samelis), read from its MIDI
# file. The dynamics, the tremolo, and the basses doubling the cellos are
# from the printed score.

# The stage, the hall around it, and how the players shape their sound.
module Orchestra
  SINE = Csound.table(8192, 10, 1)

  HALL_LEFT = Csound::Bus.new(:hall_left)
  HALL_RIGHT = Csound::Bus.new(:hall_right)

  # Overall level, leaving headroom for the loudest chords.
  MASTER = 0.45

  # Places a sound on the stage (0 is far left, 1 far right) and sends some
  # of it to the hall; instruments further back send more.
  def seat(sound, position, depth)
    left, right = pan2(sound * MASTER, position)
    send_to HALL_LEFT, left * depth
    send_to HALL_RIGHT, right * depth
    out left, right
  end

  # How a player shapes a note: in over `attack`, swelling a little through
  # the middle, and easing off before the `release`.
  def phrased(duration, attack:, release:, swell: 0.15)
    held = duration - attack - release
    linseg(0, attack, 1 - swell, held * 0.45, 1, held * 0.55, 1 - swell, release, 0)
  end

  # A tone built from sine harmonics of `frequency`, one per amplitude.
  def harmonics(frequency, amplitudes)
    amplitudes.each_with_index.map { |amplitude, index| poscil(amplitude, frequency * (index + 1)) }.reduce(:+)
  end

  # Louder playing brings out higher harmonics disproportionately: harmonic n
  # follows `level` raised to 1 + (n - 1) * flare.
  def brightened(level, spectrum, flare)
    spectrum.each_with_index.map do |amplitude, index|
      index.zero? ? level * amplitude : opcode(:pow, level, 1 + index * flare, rate: :control) * amplitude
    end
  end

  # Shapes a spectrum by a resonance of the instrument's body or bell,
  # centred on `centre` Hz: harmonics near it are louder.
  def resonance(frequency, spectrum, centre, width)
    spectrum.each_with_index.map do |amplitude, index|
      distance = (frequency * (index + 1) - centre) / width
      (1 / (distance * distance + 1) + 0.3) * amplitude
    end
  end
end

# A string section. `size` scales the body: 1 for violins, down to about a
# third for double basses. With `tremolo` (strokes per second), the players
# shake the bow rapidly on the string.
class Strings < Csound::Instrument
  include Orchestra
  parameters :pitch, :dynamic, size: 1, position: 0.5, attack: 0.06, release: 0.15, tremolo: nil

  # The resonances of a violin's wooden body, each [Hz, gain, Q]: the air
  # inside it near 275 Hz, the wood's modes, and the bridge's brightness
  # near 2.5 kHz. Larger instruments have the same pattern lower down
  # (`size`). As vibrato sweeps each harmonic across these peaks its
  # loudness flickers, which is much of what makes a real string sound
  # alive.
  VIOLIN_BODY = [
    [275, 1.0, 10], [460, 0.7, 14], [530, 0.9, 14], [700, 0.5, 12], [1000, 0.4, 10],
    [1400, 0.35, 8], [2100, 0.6, 6], [2700, 0.8, 6], [3400, 0.5, 6], [4400, 0.25, 5]
  ].freeze

  # Six players per section, each a little out of tune with the others, with
  # their own vibrato, and starting a moment apart: [detune, vibrato rate
  # (Hz), vibrato depth, delay (s)].
  PLAYERS = Random.new(3).then do |random|
    Array.new(6) { [random.rand(-0.0035..0.0035), random.rand(5.2..6.3), random.rand(0.0025..0.004), random.rand(0.0..0.015)] }
  end.freeze

  def define(note)
    frequency = pch(note.pitch)
    section = PLAYERS.each_with_index.map do |(detune, speed, depth, delay), index|
      vibrato = linseg(0, 0.3, 0, 0.6, 1, 1, 1) * oscil(depth, speed, SINE, index / 6.0, rate: :control)
      player = vco(1, frequency * (detune + vibrato + jitter(0.001, 0.4, 1.5) + 1))
      player * linseg(0, delay + 0.001, 0, note.attack, 1, 1, 1)
    end.reduce(:+) / PLAYERS.length
    bow = highpass(noise(1), 2000) * 0.02
    sound = lowpass(wooden_body(section + bow, note.size), note.dynamic * 7000 + 2500)
    envelope = phrased(note.duration, attack: note.attack, release: note.release)
    envelope *= oscil(0.35, note.tremolo, SINE, rate: :control) + 0.65 if note.tremolo
    seat(sound * envelope * note.dynamic * 1.25, note.position, 0.35)
  end

  def wooden_body(sound, size)
    resonances = VIOLIN_BODY.map { |hz, gain, q| bandpass(sound, size * hz, size * hz / q) * gain }
    resonances.reduce(:+) + sound * 0.15
  end
end

# The oboe, from its harmonic spectrum: a double reed, rich in harmonics,
# with a nasal resonance near 1.2 kHz. A little breath noise, a reedy
# "chiff" as each note speaks, and a gentle vibrato.
class Oboe < Csound::Instrument
  include Orchestra
  parameters :pitch, :dynamic, position: 0.48, attack: 0.03, release: 0.06

  SPECTRUM = [1, 0.9, 0.8, 0.6, 0.45, 0.35, 0.25, 0.18, 0.12, 0.08, 0.05, 0.03].freeze

  def define(note)
    wobble = linseg(0, 0.25, 0, 0.5, 1, 1, 1) * oscil(1, 5.2, SINE, rate: :control)
    base = pch(note.pitch)
    frequency = base * (wobble * 0.002 + jitter(0.001, 1, 3) + 1)
    level = phrased(note.duration, attack: note.attack, release: note.release) * (wobble * 0.03 + 1) * note.dynamic
    spectrum = resonance(frequency, SPECTRUM, 1200, 900)
    tone = harmonics(frequency, brightened(level, spectrum, 0.3))
    breath = bandpass(noise(1), 2500, 3000) * level * 0.01
    chiff = bandpass(noise(1), base * 3, base) * expseg(1, 0.03, 0.001, 1, 0.001) * note.dynamic * 0.05
    seat((tone + breath + chiff) * 0.18, note.position, 0.4)
  end
end

# The natural horn, after Jean-Claude Risset's analysis of brass: the harder
# the player blows, the more the upper harmonics grow, and they arrive later
# in the attack. The bell's resonance is low, and the hand in the bell
# darkens it further. Notes start a touch flat and a touch loud, as the lips
# settle.
class Horn < Csound::Instrument
  include Orchestra
  parameters :pitch, :dynamic, position: 0.3, attack: 0.06, release: 0.08

  SPECTRUM = (1..14).map { |harmonic| harmonic**-1.0 }.freeze

  def define(note)
    attack = note.attack
    frequency = pch(note.pitch) * expseg(0.97, attack * 1.5, 1, 1, 1) * (jitter(0.0015, 2, 4) + 1)
    held = note.duration - attack * 2 - note.release
    envelope = linseg(0, attack, 1.1, attack, 0.85, held * 0.45, 1, held * 0.55, 0.85, note.release, 0)
    level = envelope * note.dynamic
    tone = harmonics(frequency, brightened(level, resonance(frequency, SPECTRUM, 500, 700), 0.3))
    buzz = bandpass(noise(1), 500, 500) * expseg(1, attack * 2, 0.001, 1, 0.001) * note.dynamic * 0.1
    seat(lowpass(tone + buzz, 2200) * 0.2, note.position, 0.5)
  end
end

# The hall: sound reaches the walls a moment later, returns as a few early
# reflections, and then blends into a long reverberant tail.
class Hall < Csound::Instrument
  include Orchestra

  def define(_note)
    left, right = [receive_from(HALL_LEFT), receive_from(HALL_RIGHT)].map { |side| lowpass(side, 7000) }
    early_left = opcode(:multitap, left, 0.013, 0.5, 0.029, 0.35, 0.041, 0.25)
    early_right = opcode(:multitap, right, 0.017, 0.5, 0.023, 0.35, 0.047, 0.25)
    late_left, late_right = opcode(:reverbsc, opcode(:delay, left, 0.025) + early_right * 0.5,
      opcode(:delay, right, 0.025) + early_left * 0.5, 0.86, 6000, outputs: 2)
    out early_left * 0.4 + late_left, early_right * 0.4 + late_right
  end
end

# --- The score ------------------------------------------------------------
# Times are in beats (quarter notes), four to a bar; bar 1 starts at beat 0.

def bar(number) = (number - 1) * 4

LAST_BAR = 37
TEMPO = 152
SECONDS_PER_BEAT = 60.0 / TEMPO

# Mozart's dynamics: forte; piano from the second beat of bar 17 (the oboes
# and horns enter "fp" on its downbeat); a diminuendo through bars 25-26 to
# pianissimo; and forte again at bar 29. The first oboe's solo in bars 17-24
# sings out a little over the strings.
FORTE, PIANO, PIANISSIMO = 0.75, 0.3, 0.15

def dynamic_at(beat, part)
  if beat < bar(17) then FORTE
  elsif beat < bar(17) + 1 then %i[oboes horns].include?(part) ? 0.45 : FORTE
  elsif beat < bar(25) then part == :oboes ? PIANO * 1.5 : PIANO
  elsif beat < bar(27) then PIANO + (PIANISSIMO - PIANO) * (beat - bar(25)) / 8.0
  elsif beat < bar(29) then PIANISSIMO
  else FORTE
  end
end

# MIDI note numbers to Csound's octave.pitch-class: 60 (middle C) is 8.00.
def pitch_class(key) = (key / 12 + 3) + (key % 12) / 100.0

# How quickly each instrument speaks and stops, in seconds: [attack, release].
# Short notes get proportionally quicker ones.
ARTICULATION = { Strings => [0.06, 0.15], Oboe => [0.03, 0.06], Horn => [0.06, 0.08] }.freeze

# The parts, by MIDI track: [instrument, options for every note].
PARTS = {
  oboes: [Oboe, { position: 0.48 }],
  horns_in_b_flat: [Horn, { position: 0.32 }],
  horns_in_g: [Horn, { position: 0.26 }],
  first_violins: [Strings, { position: 0.2, size: 1 }],
  second_violins: [Strings, { position: 0.38, size: 1 }],
  violas: [Strings, { position: 0.6, size: 0.85 }],
  cellos: [Strings, { position: 0.72, size: 0.48 }]
}.freeze

# The second violins and violas play a measured tremolo (sixteenth notes) in
# bars 29-36, which the MIDI file stores as plain half notes.
TREMOLO = { parts: %i[second_violins violas], beats: bar(29)...bar(37), rate: TEMPO / 60.0 * 4 }.freeze

# No two notes are played exactly alike: nudges a start time and a dynamic
# by a hair, the same way on every run.
HUMAN = Random.new(11)

Csound.score(sample_rate: 44_100, ksmps: 16, channels: 2) do
  # A steady Allegro con brio that broadens into the final chord.
  tempo(0 => TEMPO, bar(LAST_BAR) - 4 => TEMPO, bar(LAST_BAR) + 1 => TEMPO * 0.75)

  tracks, = Midi.read(File.join(__dir__, "support/mozart_k183.mid"))
  tracks.reject { |track| track.notes.empty? }.zip(PARTS).each do |track, (part, (instrument, options))|
    notes = track.notes.select { |midi| midi.at <= bar(LAST_BAR) }
    chords = notes.group_by(&:at)
    notes.each do |midi|
      final = midi.at == bar(LAST_BAR)
      beats = final ? 2 : [midi.duration, bar(LAST_BAR) - midi.at].min
      seconds = beats * SECONDS_PER_BEAT
      dynamic = dynamic_at(midi.at, part.to_s.start_with?("horns") ? :horns : part)
      dynamic *= 0.75 if chords[midi.at].length > 1
      dynamic *= HUMAN.rand(0.95..1.05)
      at = [midi.at + HUMAN.rand(-0.01..0.01), 0].max
      attack, release = ARTICULATION.fetch(instrument)
      parameters = { pitch: pitch_class(midi.key), dynamic:, attack: [attack, seconds * 0.2].min,
        release: [release, seconds * 0.3].min, **options }
      if TREMOLO[:parts].include?(part) && TREMOLO[:beats].cover?(midi.at)
        parameters[:tremolo] = TREMOLO[:rate]
      end
      note(instrument, at:, duration: beats, **parameters)
      # The double basses play the cello line an octave lower.
      if part == :cellos
        basses = parameters.merge(pitch: pitch_class(midi.key - 12), dynamic: dynamic * 0.45, size: 0.32, position: 0.82)
        note(Strings, at:, duration: beats, **basses)
      end
    end
  end

  note(Hall, at: 0, duration: bar(LAST_BAR) + 8)
end.run
