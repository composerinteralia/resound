# A short study loosly inspired by Milton Babbitt
#
# The pitch structure uses P0 (C E C# A G# F | D# D B F# A# G) and its
# combinatorial partners I3, P6 and I9, so adjacent hexachords complete
# aggregates. A percussive line carries R0 as rhythm and register alone.
#
#   ruby examples/serial_study.rb          # renders serial_study.wav
#   ruby examples/serial_study.rb --play   # plays through your audio device
#
require_relative "../lib/csound"

score = Csound::Score.new(sample_rate: 44_100, ksmps: 10, channels: 2)

PP, P, MP, MF, F = 0.05, 0.08, 0.12, 0.17, 0.24

# Sawtooth and square through two formants, with a short noise chiff.
Chord = Csound::Instrument.new(:chord, :pitch, :dynamic) do |note|
  frequency = Csound.pch(note.pitch)
  envelope = linseg(0, 0.008, 1, 0.05, 0.7, note.duration - 0.088, 0.6, 0.03, 0, rate: :audio)
  source = opcode(:vco2, 1, frequency) * 0.6 + opcode(:vco2, 1, frequency * 1.003, 10) * 0.4
  body = opcode(:butbp, source, 700, 300) + opcode(:butbp, source, 1_900, 600) * 0.7 +
    opcode(:butlp, source, frequency * 3) * 0.5
  chiff = opcode(:butbp, noise(1), frequency * 4, frequency * 2) * expseg(0.5, 0.03, 0.001, rate: :audio)
  sound = (body + chiff) * envelope * note.dynamic
  out sound, sound
end

# Sawtooth through bassoon-like formants.
Bassoon = Csound::Instrument.new(:bassoon, :pitch, :dynamic) do |note|
  frequency = Csound.pch(note.pitch)
  envelope = linseg(0, 0.03, 1, note.duration - 0.08, 0.85, 0.05, 0, rate: :audio)
  source = opcode(:vco2, 1, frequency)
  sound = (opcode(:butbp, source, 480, 160) + opcode(:butbp, source, 1_150, 300) * 0.5 +
    opcode(:butlp, source, 900) * 0.4) * envelope * note.dynamic * 1.3
  out sound, sound
end

# Square and sawtooth through a low-pass filter, amplitude-modulated.
Tremolo = Csound::Instrument.new(:tremolo, :pitch, :dynamic, rate: 11, depth: 0.45) do |note|
  frequency = Csound.pch(note.pitch)
  envelope = linseg(0, 0.02, 1, note.duration - 0.06, 1, 0.04, 0, rate: :audio)
  flutter = opcode(:lfo, note.depth, note.rate) + (1 - note.depth)
  source = opcode(:vco2, 1, frequency, 10) * 0.6 + opcode(:vco2, 1, frequency * 0.997) * 0.4
  sound = opcode(:moogladder, source, frequency * 5, 0.2) * envelope * flutter * note.dynamic * 1.3
  out sound, sound
end

# A narrow pulse with a resonant filter that closes as it decays.
Pluck = Csound::Instrument.new(:pluck, :pitch, :dynamic) do |note|
  frequency = Csound.pch(note.pitch)
  envelope = expseg(0.001, 0.002, 1, note.duration - 0.002, 0.003, rate: :audio)
  cutoff = expseg(frequency * 14, note.duration, frequency * 1.2)
  source = opcode(:vco2, 1, frequency, 2, 0.2)
  sound = opcode(:moogladder, source, cutoff, 0.5) * envelope * note.dynamic * 1.6
  out sound, sound
end

# A muted, metallic stroke: inharmonic triangles ring-modulated with noise,
# shaped by a two-formant vowel scaled into one of four registers, with the
# fizz above the vowel rolled off.
Tick = Csound::Instrument.new(:tick, :register, :f1, :f2, :dynamic) do |note|
  envelope = expseg(0.001, 0.012, 1, note.duration - 0.012, 0.001, rate: :audio)
  first = note.f1 * note.register
  second = note.f2 * note.register
  metal = opcode(:vco2, 1, first * 0.71, 12) + opcode(:vco2, 1, first * 1.13, 12) +
    opcode(:vco2, 1, second * 0.89, 12)
  # Slow ring modulation (a low first formant) sounds rough, so strokes whose
  # first formant sits below 600 Hz use less of it.
  roughness = 0.5 * min(opcode(:sqrt, first / 600, rate: :init), 1)
  source = metal * noise(1) * roughness + noise(1) * (1 - roughness)
  vowel = opcode(:butbp, source, first, first * 0.15) + opcode(:butbp, source, second, second * 0.12) * 0.8
  # The low register gets a lower cutoff to stay smooth.
  cutoff = second * 1.5 * min(opcode(:sqrt, note.register, rate: :init), 1)
  smooth = opcode(:butlp, vowel, min(cutoff, 16_000))
  # Narrow low bands pass less energy; boost them so registers balance.
  sound = smooth * envelope * note.dynamic * 7 / opcode(:sqrt, note.register, rate: :init)
  out sound, sound
end

# Registers scale the vowel formants.
LOW, LOW_MID, HIGH_MID, HIGH = 0.35, 1, 2.8, 7

# Vowels (first and second formants in Hz at register 1).
OO = { f1: 300, f2: 870 }
AH = { f1: 730, f2: 1_090 }
EH = { f1: 530, f2: 1_840 }
EE = { f1: 270, f2: 2_290 }

# Opening: P0 trichord 1 attacked together in three timbres that release at
# different times, then trichord 2 broken between a bright dyad and a low pluck.
score.note(Chord,   at: 0.00, duration: 0.55, pitch: 6.00, dynamic: F)
score.note(Pluck,   at: 0.00, duration: 0.30, pitch: 8.01, dynamic: F)
score.note(Bassoon, at: 0.00, duration: 0.85, pitch: 7.04, dynamic: MF)
score.note(Chord,   at: 0.31, duration: 0.14, pitch: 9.09, dynamic: MP)
score.note(Chord,   at: 0.31, duration: 0.14, pitch: 8.08, dynamic: MP)
score.note(Pluck,   at: 0.48, duration: 0.40, pitch: 5.05, dynamic: MF)

# Plain counterpoint: P0 hexachord 2 low in the bassoon (completing the
# aggregate) against I3 hexachord 2 high in the pluck.
score.note(Bassoon, at: 0.95, duration: 0.70, pitch: 5.03, dynamic: MP)
score.note(Pluck,   at: 1.10, duration: 0.25, pitch: 9.00, dynamic: MF)
score.note(Pluck,   at: 1.30, duration: 0.18, pitch: 10.01, dynamic: P)
score.note(Bassoon, at: 1.70, duration: 0.30, pitch: 6.02, dynamic: MF)
score.note(Pluck,   at: 1.80, duration: 0.40, pitch: 8.04, dynamic: F)
score.note(Bassoon, at: 2.05, duration: 0.55, pitch: 5.11, dynamic: P)
score.note(Pluck,   at: 2.40, duration: 0.14, pitch: 9.09, dynamic: PP)
score.note(Bassoon, at: 2.65, duration: 0.22, pitch: 6.06, dynamic: F)
score.note(Pluck,   at: 2.75, duration: 0.35, pitch: 8.05, dynamic: MP)
score.note(Bassoon, at: 2.95, duration: 0.40, pitch: 6.10, dynamic: MP)
score.note(Pluck,   at: 3.15, duration: 0.22, pitch: 9.08, dynamic: MF)
score.note(Bassoon, at: 3.40, duration: 0.60, pitch: 5.07, dynamic: PP)

# Flutter: P6 hexachord 1 in tremolos of changing speed, interleaved with
# I9 hexachord 1 in quick, high plucks.
score.note(Tremolo, at: 3.75, duration: 0.45, pitch: 8.06, dynamic: P, rate: 13)
score.note(Pluck,   at: 3.82, duration: 0.10, pitch: 10.09, dynamic: PP)
score.note(Pluck,   at: 3.93, duration: 0.09, pitch: 9.05, dynamic: P)
score.note(Tremolo, at: 4.02, duration: 0.20, pitch: 9.10, dynamic: PP, rate: 17)
score.note(Pluck,   at: 4.05, duration: 0.08, pitch: 10.08, dynamic: PP)
score.note(Tremolo, at: 4.20, duration: 0.50, pitch: 7.07, dynamic: MP, rate: 14)
score.note(Pluck,   at: 4.24, duration: 0.07, pitch: 11.00, dynamic: P)
score.note(Pluck,   at: 4.38, duration: 0.12, pitch: 9.01, dynamic: MP)
score.note(Tremolo, at: 4.52, duration: 0.18, pitch: 9.03, dynamic: P, rate: 15)
score.note(Pluck,   at: 4.60, duration: 0.10, pitch: 10.04, dynamic: PP)
score.note(Tremolo, at: 4.72, duration: 0.30, pitch: 8.02, dynamic: PP, rate: 11)
score.note(Tremolo, at: 4.92, duration: 0.40, pitch: 8.11, dynamic: P, rate: 12)

# One complex simultaneity: P6 hexachord 2 as a low trichord and a bright one
# entering just after. G#, C and E drop out first, leaving the other
# augmented triad (F A C#) to thin out one note at a time into the close.
score.note(Chord, at: 5.45, duration: 1.50, pitch: 5.09, dynamic: F)
score.note(Chord, at: 5.45, duration: 0.45, pitch: 7.08, dynamic: F)
score.note(Chord, at: 5.45, duration: 1.15, pitch: 8.05, dynamic: F)
score.note(Chord, at: 5.62, duration: 0.25, pitch: 9.00, dynamic: MP)
score.note(Chord, at: 5.62, duration: 0.25, pitch: 10.04, dynamic: MP)
score.note(Chord, at: 5.62, duration: 0.68, pitch: 11.01, dynamic: MP)

# Sparse close: I9 hexachord 2, one note at a time, each in its own timbre.
# The tremolo patch sounds here as a steady tone (depth 0), not pulsing.
score.note(Bassoon, at: 6.40, duration: 0.90, pitch: 6.06, dynamic: P)
score.note(Pluck,   at: 6.95, duration: 0.60, pitch: 8.07, dynamic: MF)
score.note(Tremolo, at: 7.40, duration: 0.35, pitch: 9.10, dynamic: P, depth: 0)
score.note(Chord,   at: 7.75, duration: 0.35, pitch: 7.03, dynamic: MP)
score.note(Pluck,   at: 8.30, duration: 0.30, pitch: 10.11, dynamic: P)
score.note(Bassoon, at: 8.45, duration: 2.00, pitch: 5.02, dynamic: MF)

# Percussion: the unsounded row R0 (G A# F# | B D D# | F G# A | C# E C) as
# time points in a 12-unit bar of 2.4 seconds. Each pitch class becomes one of
# four registers (0-2 low, 3-5 low-mid, 6-8 high-mid, 9-11 high), and each of
# the row's four (014) trichords gets its own vowel.
score.note(Tick, at: 1.40, duration: 0.85, register: HIGH_MID, **OO, dynamic: MF)  # G
score.note(Tick, at: 2.00, duration: 0.60, register: HIGH,     **OO, dynamic: P)   # A#
score.note(Tick, at: 3.60, duration: 1.10, register: HIGH_MID, **OO, dynamic: F)   # F#
score.note(Tick, at: 4.60, duration: 0.70, register: HIGH,     **AH, dynamic: P)   # B
score.note(Tick, at: 5.20, duration: 1.35, register: LOW,      **AH, dynamic: F)   # D
score.note(Tick, at: 5.40, duration: 0.60, register: LOW_MID,  **AH, dynamic: PP)  # D#
score.note(Tick, at: 5.80, duration: 0.75, register: LOW_MID,  **EH, dynamic: P)   # F
score.note(Tick, at: 6.40, duration: 0.50, register: HIGH_MID, **EH, dynamic: MP)  # G#
score.note(Tick, at: 6.60, duration: 1.00, register: HIGH,     **EH, dynamic: MP)  # A
score.note(Tick, at: 7.40, duration: 0.70, register: LOW,      **EE, dynamic: P)   # C#
score.note(Tick, at: 8.00, duration: 1.25, register: LOW_MID,  **EE, dynamic: F)   # E
score.note(Tick, at: 9.60, duration: 0.85, register: LOW,      **EE, dynamic: MP)  # C

verbose = ARGV.include?("--verbose")
if ARGV.include?("--play")
  score.play(verbose:)
else
  puts score.render(File.expand_path("../serial_study.wav", __dir__), verbose:)
end
