# Variant on an all-combinatorial row, C D F G E D# | A A# B F# C# G#,
# whose hexachords are (023457) and its I1 complement. Three masses reveal
# three transpositions of E D# A A# (0167), partitioning the aggregate.
# The masses follow dissolving_masses.rb; the coda turns the row into
# vowel percussion and then four independent trichordal arrays.
#
#   ruby examples/combinatorial_masses.rb       # renders combinatorial_masses.wav
#   ruby examples/combinatorial_masses.rb --play # plays through your audio device
#
require_relative "../lib/csound"
require_relative "instruments/vowel_tick"

score = Csound::Score.new(sample_rate: 44_100, ksmps: 10, channels: 2)

PP, P, MP, MF = 0.05, 0.08, 0.12, 0.17

# Every sustained sound: a clear attack, a quick settle to a softer level,
# then that level held until a brief release at the very end.
HOLD = ->(builder, duration) do
  builder.linseg(0, 0.015, 1, 0.105, 0.6, duration - 0.16, 0.6, 0.04, 0, rate: :audio)
end

MOUTH = Csound::Bus.new(:mouth)
SAW, SQUARE, PULSE = 0, 10, 2

# One tone of a mass, sent to the mouth filter with only a trace heard
# directly. Its pitch wavers slightly so the mass never settles into a chord.
# It holds its level, then fades out over `fade` seconds.
MassTone = Csound::Instrument.new(:mass_tone, :pitch, :dynamic, wave: SAW, fade: 0.4) do |note|
  frequency = Csound.pch(note.pitch) * (opcode(:jitter, 0.004, 0.5, 2, rate: :control) + 1)
  envelope = linseg(0, 0.015, 1, 0.105, 0.6, note.duration - 0.12 - note.fade, 0.6, note.fade, 0, rate: :audio)
  sound = opcode(:vco2, 1, frequency, note.wave, 0.15) * envelope * note.dynamic
  send_to MOUTH, sound
  out sound * 0.08, sound * 0.08
end

# The mouth filters. Each starts with a short consonant burst, then holds a
# shape. Their resonances drift slowly and differently in each channel.
def drift(rate) = opcode(:lfo, 0.04, rate, rate: :control) + 1

# "ksh": a bright k, then a long sh over a low, open body.
KSh = Csound::Instrument.new(:ksh) do |note|
  mass = receive_from(MOUTH)
  burst = opcode(:butbp, mass, 1_800, 2_500) * expseg(1, 0.06, 0.001, rate: :audio) * 2
  sides = [0.13, 0.17].map do |rate|
    sh = opcode(:buthp, mass, 1_600)
    body = opcode(:butlp, mass, 450 * drift(rate * 0.7)) + opcode(:butbp, mass, 1_000 * drift(rate * 0.9), 700) * 0.5
    opcode(:butbp, sh, 2_800 * drift(rate), 2_000) + opcode(:butbp, sh, 4_600 * drift(rate * 1.3), 1_500) * 0.5 +
      body * 0.25
  end
  out (sides[0] + burst) * 3.6, (sides[1] + burst) * 3.6
end

# A held, voiced k: a low murmur with the second and third formants pinched
# together, as when air is voiced through the k shape.
KVoiced = Csound::Instrument.new(:k_voiced) do |note|
  mass = receive_from(MOUTH)
  burst = opcode(:butbp, mass, 2_000, 1_500) * expseg(1, 0.05, 0.001, rate: :audio) * 2
  sides = [0.11, 0.16].map do |rate|
    murmur = opcode(:butbp, mass, 250 * drift(rate), 100)
    pinch = opcode(:butbp, mass, 1_900 * drift(rate * 1.2), 150) + opcode(:butbp, mass, 2_150 * drift(rate * 0.8), 150)
    opcode(:butlp, murmur * 1.6 + pinch, 3_000)
  end
  out (sides[0] + burst) * 1.5, (sides[1] + burst) * 1.5
end

# "tee": a short t, then a held ee.
TEe = Csound::Instrument.new(:t_ee) do |note|
  mass = receive_from(MOUTH)
  burst = opcode(:butbp, mass, 4_000, 3_000) * expseg(1, 0.03, 0.001, rate: :audio) * 2
  sides = [0.12, 0.19].map do |rate|
    opcode(:butbp, mass, 270 * drift(rate), 90) * 1.2 + opcode(:butbp, mass, 2_290 * drift(rate * 1.1), 160) +
      opcode(:butbp, mass, 3_010 * drift(rate * 0.9), 220) * 0.7
  end
  out (sides[0] + burst) * 3.1, (sides[1] + burst) * 3.1
end

Buzz = Csound::Instrument.new(:buzz, :pitch, :dynamic, position: 0.5) do |note|
  frequency = Csound.pch(note.pitch)
  source = opcode(:vco2, 1, frequency, 10) * 0.6 + opcode(:vco2, 1, frequency * 0.998, 10) * 0.4
  body = opcode(:moogladder, source, min(frequency * 6, 12_000), 0.3)
  left, right = pan2(body * HOLD.(self, note.duration) * note.dynamic * 1.6, note.position)
  out left, right
end

# A chord tone that starts inside the mass: wavering and sent through the
# mouth filter like the others. By `emerge` it has moved out of the filter
# and steadied, and grows a little until it fades over `fade`. Once out, each
# tone has its own life: `beat` detunes a second oscillator by that many Hz,
# and `sweep` is where its filter heads (as a multiple of its frequency).
Emerge = Csound::Instrument.new(:emerge, :pitch, :dynamic, :emerge,
  wave: SAW, fade: 0.15, beat: 0.3, sweep: 6, position: 0.5) do |note|
  waver = linseg(0.004, note.emerge, 0.0005, note.duration - note.emerge, 0.0005)
  base = Csound.pch(note.pitch)
  frequency = base * (opcode(:jitter, 1, 0.5, 2, rate: :control) * waver + 1)
  rest = note.duration - note.emerge
  envelope = linseg(0, 0.015, 1, 0.105, 0.6, note.emerge - 0.12, 0.6,
    rest - note.fade, 0.8, note.fade, 0, rate: :audio)
  source = opcode(:vco2, 1, frequency, note.wave, 0.3) * 0.6 + opcode(:vco2, 1, frequency + note.beat, 12) * 0.4
  cutoff = linseg(base * 1.5, note.emerge, base * 6, rest, base * note.sweep)
  bright = opcode(:butlp, source, min(cutoff, 10_000))
  inside = linseg(1, note.emerge, 0, rest, 0)
  sound = bright * envelope * note.dynamic
  send_to MOUTH, sound * inside
  left, right = pan2(sound * (1 - inside * 0.85) * 1.8, note.position)
  out left, right
end

Bassoon = Csound::Instrument.new(:bassoon, :pitch, :dynamic, position: 0.4, tremolo: 0, speed: 14, fade: 0.06) do |note|
  frequency = Csound.pch(note.pitch)
  envelope = linseg(0, 0.025, 1, note.duration - 0.025 - note.fade, 0.8, note.fade, 0, rate: :audio)
  source = opcode(:vco2, 1, frequency)
  body = opcode(:butbp, source, 480, 160) + opcode(:butbp, source, 1_150, 300) * 0.5 +
    opcode(:butlp, source, 900) * 0.4
  tremolo = opcode(:lfo, note.tremolo * 0.5, note.speed) + 1 - note.tremolo * 0.5
  left, right = pan2(body * envelope * tremolo * note.dynamic * 1.3, note.position)
  out left, right
end

Pluck = Csound::Instrument.new(:pluck, :pitch, :dynamic, position: 0.6) do |note|
  frequency = Csound.pch(note.pitch)
  envelope = expseg(0.001, 0.004, 1, note.duration - 0.004, 0.001, rate: :audio)
  cutoff = expseg(min(frequency * 14, 14_000), note.duration, frequency * 1.2)
  source = opcode(:vco2, 1, frequency, 2, 0.2)
  sound = opcode(:moogladder, source, cutoff, 0.4) * envelope * note.dynamic * 1.6
  left, right = pan2(sound, note.position)
  out left, right
end

Flutter = Csound::Instrument.new(:flutter, :pitch, :dynamic, :speed, position: 0.5, fade: 0.055) do |note|
  frequency = Csound.pch(note.pitch)
  envelope = linseg(0, 0.018, 1, note.duration - 0.018 - note.fade, 0.8, note.fade, 0, rate: :audio)
  flutter = opcode(:lfo, 0.4, linseg(note.speed, note.duration, note.speed * 1.35)) + 0.6
  source = opcode(:vco2, 1, frequency, 10) * 0.6 + opcode(:vco2, 1, frequency * 0.997) * 0.4
  sound = opcode(:moogladder, source, min(frequency * 5, 14_000), 0.2) * envelope * flutter * note.dynamic
  left, right = pan2(sound, note.position)
  out left, right
end

OO, AH, EH, EE = VowelPercussion::VOWELS

def stroke(section, pitch_class, at:, duration:, vowel:, dynamic:, position:)
  register = VowelPercussion::REGISTERS.fetch(pitch_class / 3)
  section.note(VowelPercussion::Tick, at:, duration:, register:, **vowel, dynamic:, position:)
end

# First mass, through "ksh". Same texture and timing as the source example;
# it reveals C C# F# G (0167), then lets the high G leave first.
score.section do |section|
  section.note(MassTone, at: 0, duration: 1.18, pitch: 10.01, dynamic: 0.030, wave: PULSE, fade: 0.55)
  section.note(MassTone, at: 0, duration: 1.29, pitch: 10.10, dynamic: 0.030, wave: PULSE, fade: 0.6)
  section.note(MassTone, at: 0, duration: 1.26, pitch: 9.07, dynamic: 0.030, wave: PULSE, fade: 0.35)
  section.note(MassTone, at: 0, duration: 1.40, pitch: 10.03, dynamic: 0.025, wave: SAW, fade: 0.45)
  section.note(MassTone, at: 0, duration: 1.57, pitch: 5.10, dynamic: 0.050, wave: SQUARE, fade: 0.35)
  section.note(MassTone, at: 0, duration: 1.72, pitch: 5.08, dynamic: 0.050, wave: SQUARE, fade: 0.45)
  section.note(MassTone, at: 0, duration: 1.73, pitch: 6.06, dynamic: 0.045, wave: SAW, fade: 0.3)
  section.note(MassTone, at: 0, duration: 2.20, pitch: 8.08, dynamic: 0.040, wave: SAW, fade: 0.6)
  section.note(MassTone, at: 0, duration: 2.17, pitch: 7.03, dynamic: 0.040, wave: SAW, fade: 0.35)
  section.note(MassTone, at: 0, duration: 2.31, pitch: 9.09, dynamic: 0.035, wave: SQUARE, fade: 0.45)
  section.note(MassTone, at: 0, duration: 2.32, pitch: 6.04, dynamic: 0.045, wave: SAW, fade: 0.3)
  section.note(MassTone, at: 0, duration: 2.53, pitch: 8.00, dynamic: 0.035, wave: PULSE, fade: 0.55)
  section.note(MassTone, at: 0, duration: 2.70, pitch: 7.06, dynamic: 0.040, wave: SQUARE, fade: 0.6)
  section.note(MassTone, at: 0, duration: 2.66, pitch: 9.11, dynamic: 0.030, wave: PULSE, fade: 0.35)
  section.note(MassTone, at: 0, duration: 2.81, pitch: 7.01, dynamic: 0.040, wave: SAW, fade: 0.45)
  section.note(MassTone, at: 0, duration: 3.17, pitch: 6.11, dynamic: 0.045, wave: SAW, fade: 0.55)
  section.note(MassTone, at: 0, duration: 3.29, pitch: 8.01, dynamic: 0.035, wave: SQUARE, fade: 0.6)
  section.note(MassTone, at: 0, duration: 3.25, pitch: 7.09, dynamic: 0.040, wave: PULSE, fade: 0.35)
  section.note(MassTone, at: 0, duration: 3.40, pitch: 6.07, dynamic: 0.045, wave: SAW, fade: 0.45)
  section.note(MassTone, at: 0, duration: 3.47, pitch: 8.10, dynamic: 0.040, wave: SAW, fade: 0.35)
  section.note(MassTone, at: 0, duration: 3.61, pitch: 9.04, dynamic: 0.030, wave: SQUARE, fade: 0.45)
  section.note(MassTone, at: 0, duration: 3.63, pitch: 7.11, dynamic: 0.040, wave: SAW, fade: 0.3)
  section.note(MassTone, at: 0, duration: 1.95, pitch: 6.09, dynamic: 0.045, wave: SQUARE, fade: 0.5)
  section.note(MassTone, at: 0, duration: 2.45, pitch: 5.03, dynamic: 0.050, wave: SAW, fade: 0.45)
  section.note(MassTone, at: 0, duration: 2.95, pitch: 4.11, dynamic: 0.055, wave: SAW, fade: 0.55)
  section.note(MassTone, at: 0, duration: 3.35, pitch: 5.04, dynamic: 0.050, wave: SQUARE, fade: 0.5)
  section.note(MassTone, at: 0, duration: 3.30, pitch: 9.05, dynamic: 0.030, wave: SQUARE, fade: 0.45)
  section.note(MassTone, at: 0, duration: 3.50, pitch: 7.02, dynamic: 0.040, wave: SAW, fade: 0.4)
  section.note(Emerge, at: 0, duration: 5.70, pitch: 6.00, dynamic: 0.070, emerge: 3.4, wave: SAW, beat: 0.5, sweep: 3, position: 0.40)
  section.note(Emerge, at: 0, duration: 5.18, pitch: 6.01, dynamic: 0.045, emerge: 3.4, wave: SAW, sweep: 4, position: 0.50)
  section.note(Emerge, at: 0, duration: 5.35, pitch: 7.06, dynamic: 0.060, emerge: 3.4, wave: PULSE, sweep: 10, position: 0.55)
  section.note(Emerge, at: 0, duration: 5.00, pitch: 8.07, dynamic: 0.050, emerge: 3.4, wave: SQUARE, position: 0.48)
  section.note(KSh, at: 0, duration: 5.75)
end

# Two lines: I1's first hexachord low in the bassoon against P0's first
# hexachord high in the pluck, together an aggregate.
score.section do |section|
  section.note(Bassoon, at: 0.10, duration: 0.70, pitch: 6.01,  dynamic: MP)
  section.note(Pluck,   at: 0.35, duration: 0.35, pitch: 9.00,  dynamic: MF)
  section.note(Pluck,   at: 0.65, duration: 0.25, pitch: 10.02, dynamic: P)
  section.note(Bassoon, at: 0.90, duration: 0.45, pitch: 5.11,  dynamic: P)
  section.note(Pluck,   at: 1.25, duration: 0.50, pitch: 8.05,  dynamic: MP)
  section.note(Bassoon, at: 1.55, duration: 0.95, pitch: 6.08,  dynamic: MF)
  section.note(Pluck,   at: 2.05, duration: 0.30, pitch: 9.07,  dynamic: PP)
  section.note(Bassoon, at: 2.60, duration: 0.40, pitch: 5.06,  dynamic: PP)
  section.note(Pluck,   at: 2.80, duration: 0.45, pitch: 10.04, dynamic: MF)
  section.note(Bassoon, at: 3.15, duration: 0.55, pitch: 6.09,  dynamic: MP)
  section.note(Pluck,   at: 3.45, duration: 0.40, pitch: 8.03,  dynamic: P)
  section.note(Bassoon, at: 3.80, duration: 0.60, pitch: 5.10,  dynamic: P)
end

# Second mass, through a held, voiced k. The middle leaves first, then the
# high pulses and low squares, until D D# G# A (0167) emerges: another
# transposition of the same tetrachord, with its bottom note leaving first.
score.section do |section|
  section.note(MassTone, at: 0.25, duration: 1.08, pitch: 8.10, dynamic: 0.040, wave: SAW, fade: 0.55)
  section.note(MassTone, at: 0.25, duration: 1.19, pitch: 8.11, dynamic: 0.040, wave: SAW, fade: 0.6)
  section.note(MassTone, at: 0.25, duration: 1.16, pitch: 7.08, dynamic: 0.045, wave: SAW, fade: 0.35)
  section.note(MassTone, at: 0.25, duration: 1.30, pitch: 9.06, dynamic: 0.030, wave: PULSE, fade: 0.45)
  section.note(MassTone, at: 0.25, duration: 1.68, pitch: 10.05, dynamic: 0.025, wave: PULSE, fade: 0.35)
  section.note(MassTone, at: 0.25, duration: 1.82, pitch: 9.01, dynamic: 0.030, wave: PULSE, fade: 0.45)
  section.note(MassTone, at: 0.25, duration: 1.83, pitch: 9.00, dynamic: 0.030, wave: SQUARE, fade: 0.3)
  section.note(MassTone, at: 0.25, duration: 2.40, pitch: 5.09, dynamic: 0.050, wave: SQUARE, fade: 0.6)
  section.note(MassTone, at: 0.25, duration: 2.36, pitch: 6.00, dynamic: 0.045, wave: SQUARE, fade: 0.35)
  section.note(MassTone, at: 0.25, duration: 2.51, pitch: 5.01, dynamic: 0.050, wave: SQUARE, fade: 0.45)
  section.note(MassTone, at: 0.25, duration: 2.52, pitch: 5.06, dynamic: 0.050, wave: SAW, fade: 0.3)
  section.note(MassTone, at: 0.25, duration: 2.83, pitch: 6.02, dynamic: 0.045, wave: SAW, fade: 0.45)
  section.note(MassTone, at: 0.25, duration: 2.84, pitch: 7.05, dynamic: 0.040, wave: SQUARE, fade: 0.3)
  section.note(MassTone, at: 0.25, duration: 3.06, pitch: 6.08, dynamic: 0.045, wave: SAW, fade: 0.55)
  section.note(MassTone, at: 0.25, duration: 3.17, pitch: 7.11, dynamic: 0.040, wave: PULSE, fade: 0.6)
  section.note(MassTone, at: 0.25, duration: 3.27, pitch: 6.10, dynamic: 0.045, wave: SAW, fade: 0.55)
  section.note(MassTone, at: 0.25, duration: 3.39, pitch: 7.09, dynamic: 0.040, wave: SAW, fade: 0.6)
  section.note(MassTone, at: 0.25, duration: 3.35, pitch: 8.00, dynamic: 0.035, wave: SQUARE, fade: 0.35)
  section.note(MassTone, at: 0.25, duration: 3.50, pitch: 5.07, dynamic: 0.050, wave: SAW, fade: 0.45)
  section.note(MassTone, at: 0.25, duration: 3.30, pitch: 8.04, dynamic: 0.035, wave: SQUARE, fade: 0.45)
  section.note(MassTone, at: 0.25, duration: 3.40, pitch: 6.07, dynamic: 0.045, wave: SAW, fade: 0.4)
  section.note(MassTone, at: 0.25, duration: 3.45, pitch: 7.03, dynamic: 0.040, wave: PULSE, fade: 0.5)
  section.note(Emerge, at: 0.25, duration: 4.55, pitch: 6.02, dynamic: 0.060, emerge: 3.2, wave: SQUARE, beat: 0.5, position: 0.44)
  section.note(Emerge, at: 0.25, duration: 4.75, pitch: 7.03, dynamic: 0.050, emerge: 3.2, wave: SAW, sweep: 4, position: 0.58)
  section.note(Emerge, at: 0.25, duration: 4.95, pitch: 8.08, dynamic: 0.050, emerge: 3.2, wave: PULSE, sweep: 9, position: 0.50)
  section.note(Emerge, at: 0.25, duration: 5.15, pitch: 8.09, dynamic: 0.045, emerge: 3.2, wave: SAW, sweep: 6, position: 0.53)
  section.note(KVoiced, at: 0.25, duration: 5.20)
end

# Four lines in four timbres and registers. P0 (pluck, high) with I1
# (bassoon, low), and R0 (flutter, middle) with RI1 (buzz), each pair
# completing an aggregate.
score.section do |section|
  section.note(Pluck,   at: 0, duration: 0.30, pitch: 9.00,  dynamic: MF)
  section.note(Bassoon, at: 0.15, duration: 0.80, pitch: 5.01,  dynamic: P)
  section.note(Flutter, at: 0.35, duration: 0.50, pitch: 8.08,  dynamic: PP, speed: 15)
  section.note(Buzz,    at: 0.50, duration: 0.45, pitch: 8.05,  dynamic: 0.056, position: 0.3)
  section.note(Pluck,   at: 0.65, duration: 0.22, pitch: 10.02, dynamic: P)
  section.note(Flutter, at: 1.00, duration: 0.70, pitch: 7.01,  dynamic: MP, speed: 11)
  section.note(Bassoon, at: 1.10, duration: 0.40, pitch: 6.11,  dynamic: MP)
  section.note(Buzz,    at: 1.35, duration: 0.40, pitch: 8.00,  dynamic: 0.080, position: 0.3)
  section.note(Pluck,   at: 1.60, duration: 0.45, pitch: 9.05,  dynamic: MP)
  section.note(Flutter, at: 1.80, duration: 0.35, pitch: 8.06,  dynamic: P,  speed: 17)
  section.note(Bassoon, at: 1.95, duration: 1.00, pitch: 5.08,  dynamic: MF)
  section.note(Buzz,    at: 2.10, duration: 0.55, pitch: 8.07,  dynamic: 0.056, position: 0.3)
  section.note(Pluck,   at: 2.35, duration: 0.20, pitch: 10.07, dynamic: PP)
  section.note(Flutter, at: 2.50, duration: 0.80, pitch: 7.11,  dynamic: MF, speed: 13)
  section.note(Buzz,    at: 2.90, duration: 0.40, pitch: 8.02,  dynamic: 0.104, position: 0.3)
  section.note(Bassoon, at: 3.15, duration: 0.35, pitch: 6.06,  dynamic: PP)
  section.note(Flutter, at: 3.40, duration: 0.40, pitch: 8.10,  dynamic: P,  speed: 16)
  section.note(Pluck,   at: 3.45, duration: 0.35, pitch: 9.04,  dynamic: MF)
  section.note(Bassoon, at: 3.75, duration: 0.60, pitch: 6.09,  dynamic: MP)
  section.note(Buzz,    at: 3.90, duration: 0.45, pitch: 8.03,  dynamic: 0.040, position: 0.3)
  section.note(Flutter, at: 4.10, duration: 0.75, pitch: 7.09,  dynamic: MP, speed: 12)
  section.note(Pluck,   at: 4.55, duration: 0.30, pitch: 10.03, dynamic: P)
  section.note(Bassoon, at: 4.60, duration: 0.90, pitch: 5.10,  dynamic: P)
  section.note(Buzz,    at: 4.90, duration: 0.60, pitch: 8.04,  dynamic: 0.080, position: 0.3)
end

# Third mass, through "tee". The high pulses leave first, then five tones
# together, until E F A# B (0167) emerges: the third transposition of the same
# tetrachord. Its inner F leaves first, low E last. The three chords partition
# all twelve pitch classes.
score.section do |section|
  section.note(MassTone, at: 0.55, duration: 0.97, pitch: 10.00, dynamic: 0.030, wave: PULSE, fade: 0.55)
  section.note(MassTone, at: 0.55, duration: 1.09, pitch: 9.03, dynamic: 0.030, wave: PULSE, fade: 0.6)
  section.note(MassTone, at: 0.55, duration: 1.50, pitch: 8.09, dynamic: 0.040, wave: SAW, fade: 0.6)
  section.note(MassTone, at: 0.55, duration: 1.47, pitch: 7.11, dynamic: 0.045, wave: SAW, fade: 0.35)
  section.note(MassTone, at: 0.55, duration: 1.60, pitch: 8.07, dynamic: 0.040, wave: SAW, fade: 0.45)
  section.note(MassTone, at: 0.55, duration: 1.62, pitch: 6.04, dynamic: 0.045, wave: SAW, fade: 0.3)
  section.note(MassTone, at: 0.55, duration: 1.83, pitch: 9.02, dynamic: 0.030, wave: SQUARE, fade: 0.55)
  section.note(MassTone, at: 0.55, duration: 2.10, pitch: 5.02, dynamic: 0.050, wave: SQUARE, fade: 0.6)
  section.note(MassTone, at: 0.55, duration: 2.06, pitch: 5.03, dynamic: 0.050, wave: SQUARE, fade: 0.35)
  section.note(MassTone, at: 0.55, duration: 2.21, pitch: 6.05, dynamic: 0.045, wave: SAW, fade: 0.45)
  section.note(MassTone, at: 0.55, duration: 2.67, pitch: 9.05, dynamic: 0.030, wave: PULSE, fade: 0.55)
  section.note(MassTone, at: 0.55, duration: 2.79, pitch: 9.10, dynamic: 0.030, wave: PULSE, fade: 0.6)
  section.note(MassTone, at: 0.55, duration: 2.75, pitch: 10.04, dynamic: 0.025, wave: SQUARE, fade: 0.35)
  section.note(MassTone, at: 0.55, duration: 2.90, pitch: 8.11, dynamic: 0.040, wave: SAW, fade: 0.45)
  section.note(MassTone, at: 0.55, duration: 3.17, pitch: 6.07, dynamic: 0.045, wave: SQUARE, fade: 0.35)
  section.note(MassTone, at: 0.55, duration: 3.31, pitch: 8.03, dynamic: 0.040, wave: SAW, fade: 0.45)
  section.note(MassTone, at: 0.55, duration: 3.33, pitch: 7.00, dynamic: 0.045, wave: SAW, fade: 0.3)
  section.note(MassTone, at: 0.55, duration: 3.54, pitch: 7.09, dynamic: 0.040, wave: SQUARE, fade: 0.55)
  section.note(MassTone, at: 0.55, duration: 3.45, pitch: 7.01, dynamic: 0.035, wave: SQUARE, fade: 0.4) # C#
  section.note(MassTone, at: 0.55, duration: 3.50, pitch: 7.06, dynamic: 0.035, wave: PULSE, fade: 0.4) # F#
  section.note(MassTone, at: 0.55, duration: 3.55, pitch: 8.08, dynamic: 0.035, wave: SAW, fade: 0.45) # G#
  section.note(Emerge, at: 0.55, duration: 6.35, pitch: 6.04, dynamic: 0.062, emerge: 3.3, wave: SAW, fade: 0.1, beat: 0.5, sweep: 2.5, position: 0.42)
  section.note(Emerge, at: 0.55, duration: 5.30, pitch: 7.05, dynamic: 0.045, emerge: 3.3, wave: PULSE, fade: 0.1, sweep: 8, position: 0.60)
  section.note(Emerge, at: 0.55, duration: 5.65, pitch: 8.10, dynamic: 0.018, emerge: 3.3, wave: SAW, fade: 0.1, sweep: 4, position: 0.47)
  section.note(Emerge, at: 0.55, duration: 6.00, pitch: 8.11, dynamic: 0.016, emerge: 3.3, wave: SQUARE, fade: 0.1, beat: 0.4, sweep: 6, position: 0.52)
  # A stroke starts at each chord tone's release, lending its last ring to the
  # percussion line. The final low E hands directly into the next section.
  stroke(section, 5,  at: 5.75, duration: 0.45, vowel: AH, dynamic: 0.085, position: 0.28)
  stroke(section, 10, at: 6.10, duration: 0.45, vowel: EE, dynamic: 0.075, position: 0.72)
  stroke(section, 11, at: 6.45, duration: 0.45, vowel: OO, dynamic: 0.075, position: 0.30)
  stroke(section, 4,  at: 6.80, duration: 0.45, vowel: EH, dynamic: 0.085, position: 0.70)
  section.note(TEe, at: 0.55, duration: 6.75)
end

score.section do |section|
  # 1. Vowel percussion solo: P0 on the left, I1 on the right, one
  # hexachord each. The written pitch classes become four bands, not pitches.
  stroke(section, 0,  at: 0.10, duration: 0.70, vowel: OO, dynamic: P,     position: 0.25)
  stroke(section, 1,  at: 0.31, duration: 0.55, vowel: EH, dynamic: MP,    position: 0.75)
  stroke(section, 2,  at: 0.54, duration: 0.42, vowel: OO, dynamic: MP,    position: 0.25)
  stroke(section, 11, at: 0.91, duration: 0.74, vowel: EH, dynamic: 0.095, position: 0.75)
  stroke(section, 5,  at: 1.15, duration: 0.87, vowel: OO, dynamic: 0.105, position: 0.25)
  stroke(section, 8,  at: 1.46, duration: 0.54, vowel: EH, dynamic: P,     position: 0.75)
  stroke(section, 7,  at: 1.69, duration: 0.52, vowel: AH, dynamic: 0.100, position: 0.25)
  stroke(section, 6,  at: 1.93, duration: 0.65, vowel: EE, dynamic: 0.105, position: 0.75)
  stroke(section, 4,  at: 2.26, duration: 0.72, vowel: AH, dynamic: 0.100, position: 0.25)
  stroke(section, 9,  at: 2.46, duration: 0.43, vowel: EE, dynamic: 0.130, position: 0.75)
  stroke(section, 3,  at: 2.77, duration: 0.77, vowel: AH, dynamic: MP,    position: 0.25)
  stroke(section, 10, at: 2.98, duration: 0.83, vowel: EE, dynamic: 0.100, position: 0.75)

  # Four independent arrays, with columns continuing across textures. A-D are
  # the four row forms below; each three-note cell is one lyne's trichord.
  #
  # A: 0 2 5 | 7 4 3 | 9 10 11 | 6 1 8     (P0)
  # B: 10 9 8 | 1 6 11 | 7 5 2 | 0 3 4     (I7, hexachords exchanged)
  # C: 3 4 7 | 5 2 0 | 8 1 6 | 11 10 9     (R0, hexachords exchanged)
  # D: 11 6 1 | 8 9 10 | 4 3 0 | 2 5 7     (RI7)
  #
  # Pluck: B D C A; bassoon: D A C B; flutter: B A D C.
  # Each instrument's four trichords complete an aggregate vertically;
  # each lyne completes one horizontally across its four columns.
  # The tick's first column is the existing solo, grouped by its two lines:
  # 0 2 5 | 7 4 3 | 1 11 8 | 6 9 10. Its next columns are
  # 3 4 7 | 2 6 11 | 5 9 10 | 0 1 8, then
  # 8 9 10 | 0 1 5 | 2 6 7 | 3 4 11, and finally D.

  # 2. The percussion solo's complementary trio. The pluck's broken bursts
  # cut across held bassoon tones; the flutter catches their releases.
  section.note(Pluck, at: 3.04, duration: 0.16, pitch: 9.10,  dynamic: MF,    position: 0.74)
  section.note(Pluck, at: 3.13, duration: 0.14, pitch: 7.09,  dynamic: MP,    position: 0.74)
  section.note(Pluck, at: 3.51, duration: 0.28, pitch: 10.08, dynamic: P,     position: 0.74)
  section.note(Pluck, at: 3.69, duration: 0.42, pitch: 8.01,  dynamic: MP,    position: 0.74)
  section.note(Pluck, at: 4.28, duration: 0.15, pitch: 10.06, dynamic: MF,    position: 0.74)
  section.note(Pluck, at: 4.37, duration: 0.19, pitch: 8.11,  dynamic: PP,    position: 0.74)
  section.note(Pluck, at: 4.46, duration: 0.17, pitch: 9.07,  dynamic: P,     position: 0.74)
  section.note(Pluck, at: 4.55, duration: 0.31, pitch: 7.05,  dynamic: MP,    position: 0.74)
  section.note(Pluck, at: 5.15, duration: 0.18, pitch: 10.02, dynamic: P,     position: 0.74)
  section.note(Pluck, at: 5.61, duration: 0.52, pitch: 8.00,  dynamic: MP,    position: 0.74)
  section.note(Pluck, at: 5.68, duration: 0.13, pitch: 9.03,  dynamic: P,     position: 0.74)
  section.note(Pluck, at: 6.16, duration: 0.42, pitch: 7.04,  dynamic: MF,    position: 0.74)

  section.note(Bassoon, at: 3.22, duration: 0.91, pitch: 5.11, dynamic: MP,    position: 0.29)
  section.note(Bassoon, at: 3.95, duration: 0.24, pitch: 6.06, dynamic: P,     position: 0.29)
  section.note(Bassoon, at: 4.36, duration: 0.39, pitch: 5.01, dynamic: MF,    position: 0.29)
  section.note(Bassoon, at: 4.79, duration: 0.17, pitch: 6.08, dynamic: MP,    position: 0.29)
  section.note(Bassoon, at: 4.91, duration: 0.21, pitch: 5.09, dynamic: P,     position: 0.29)
  section.note(Bassoon, at: 5.26, duration: 0.74, pitch: 6.10, dynamic: MP,    position: 0.29, tremolo: 0.55, speed: 17)
  section.note(Bassoon, at: 6.33, duration: 0.46, pitch: 5.04, dynamic: P,     position: 0.29)
  section.note(Bassoon, at: 6.62, duration: 0.18, pitch: 6.03, dynamic: MF,    position: 0.29)
  section.note(Bassoon, at: 7.11, duration: 0.63, pitch: 5.00, dynamic: MP,    position: 0.29)
  section.note(Bassoon, at: 7.76, duration: 0.16, pitch: 6.02, dynamic: P,     position: 0.29)
  section.note(Bassoon, at: 8.02, duration: 0.31, pitch: 5.05, dynamic: MF,    position: 0.29)
  section.note(Bassoon, at: 8.77, duration: 0.72, pitch: 6.07, dynamic: P,     position: 0.29, tremolo: 0.65, speed: 11)
  section.note(Flutter, at: 3.79, duration: 0.21, pitch: 8.10, dynamic: MP,    speed: 17, position: 0.63)
  section.note(Flutter, at: 4.05, duration: 0.16, pitch: 7.09, dynamic: MF,    speed: 21, position: 0.63)
  section.note(Flutter, at: 4.17, duration: 0.61, pitch: 8.08, dynamic: P,     speed: 11, position: 0.63)
  section.note(Flutter, at: 5.18, duration: 0.33, pitch: 7.01, dynamic: MP,    speed: 14, position: 0.63)
  section.note(Flutter, at: 5.62, duration: 0.14, pitch: 9.06, dynamic: P,     speed: 23, position: 0.63)
  section.note(Flutter, at: 5.78, duration: 0.28, pitch: 8.11, dynamic: MP,    speed: 18, position: 0.63)
  section.note(Flutter, at: 6.45, duration: 0.82, pitch: 7.07, dynamic: MF,    speed: 10, position: 0.63)
  section.note(Flutter, at: 7.03, duration: 0.19, pitch: 8.05, dynamic: P,     speed: 22, position: 0.63)
  section.note(Flutter, at: 7.62, duration: 0.23, pitch: 7.02, dynamic: MP,    speed: 16, position: 0.63)
  section.note(Flutter, at: 8.08, duration: 0.17, pitch: 8.00, dynamic: MF,    speed: 20, position: 0.63)
  section.note(Flutter, at: 8.19, duration: 0.14, pitch: 7.03, dynamic: P,     speed: 15, position: 0.63)
  section.note(Flutter, at: 9.22, duration: 0.64, pitch: 8.04, dynamic: MP,    speed: 12, position: 0.63)

  # 3. Pluck/bassoon: the bassoon continues while the pluck breaks off early.
  section.note(Bassoon, at: 9.82, duration: 0.91, pitch: 5.00, dynamic: MP,    position: 0.29)
  section.note(Pluck,   at: 10.13, duration: 0.14, pitch: 10.11, dynamic: P,   position: 0.74)
  section.note(Pluck,   at: 10.21, duration: 0.19, pitch: 8.06, dynamic: MF,   position: 0.74)
  section.note(Bassoon, at: 10.55, duration: 0.24, pitch: 6.02, dynamic: P,    position: 0.29)
  section.note(Pluck,   at: 10.83, duration: 0.38, pitch: 9.01, dynamic: MP,   position: 0.74)
  section.note(Bassoon, at: 10.96, duration: 0.39, pitch: 5.05, dynamic: MF,   position: 0.29)
  section.note(Bassoon, at: 11.39, duration: 0.17, pitch: 6.07, dynamic: MP,   position: 0.29)
  section.note(Bassoon, at: 11.51, duration: 0.21, pitch: 5.04, dynamic: P,    position: 0.29)
  section.note(Bassoon, at: 11.86, duration: 0.74, pitch: 6.03, dynamic: MP,   position: 0.29, tremolo: 0.65, speed: 17)

  # 4. Flutter/tick: the tick takes the pluck's broken-off space, not its rhythm.
  section.note(Flutter, at: 12.26, duration: 0.38, pitch: 8.00, dynamic: MP,    speed: 14, position: 0.63)
  stroke(section, 3,  at: 12.41, duration: 0.18, vowel: EE, dynamic: 0.105, position: 0.44)
  stroke(section, 4,  at: 12.52, duration: 0.29, vowel: EH, dynamic: P,     position: 0.53)
  section.note(Flutter, at: 12.87, duration: 0.16, pitch: 7.02, dynamic: MF,    speed: 22, position: 0.63)
  stroke(section, 7,  at: 13.08, duration: 0.36, vowel: OO, dynamic: MP,    position: 0.39)
  section.note(Flutter, at: 13.31, duration: 0.73, pitch: 8.05, dynamic: P,     speed: 11, position: 0.63)
  stroke(section, 2,  at: 13.84, duration: 0.62, vowel: AH, dynamic: 0.135, position: 0.46)
  stroke(section, 6,  at: 14.17, duration: 0.21, vowel: EE, dynamic: P,     position: 0.57)
  stroke(section, 11, at: 14.56, duration: 0.29, vowel: EH, dynamic: 0.115, position: 0.48)

  # 5. Pluck/bassoon/tick: three chromatic cells, with different attack spacing.
  section.note(Bassoon, at: 14.98, duration: 0.63, pitch: 5.09, dynamic: P,     position: 0.29)
  section.note(Pluck,   at: 15.19, duration: 0.18, pitch: 8.08, dynamic: MF,    position: 0.74)
  stroke(section, 5,  at: 15.36, duration: 0.31, vowel: OO, dynamic: MP,    position: 0.41)
  section.note(Pluck,   at: 15.43, duration: 0.14, pitch: 10.09, dynamic: PP,   position: 0.74)
  section.note(Bassoon, at: 15.79, duration: 0.17, pitch: 6.10, dynamic: MF,    position: 0.29)
  stroke(section, 9,  at: 15.91, duration: 0.19, vowel: AH, dynamic: 0.145, position: 0.55)
  section.note(Pluck,   at: 16.28, duration: 0.42, pitch: 9.10, dynamic: P,     position: 0.74)
  section.note(Bassoon, at: 16.57, duration: 0.51, pitch: 5.11, dynamic: MP,    position: 0.29, tremolo: 0.55, speed: 23)
  stroke(section, 10, at: 16.86, duration: 0.46, vowel: OO, dynamic: P,     position: 0.43)

  # 6. Flutter solo: a held low answer and a compressed, displaced echo of 5.
  section.note(Flutter, at: 17.61, duration: 0.74, pitch: 7.07, dynamic: MP,    speed: 10, position: 0.63)
  section.note(Flutter, at: 18.17, duration: 0.16, pitch: 9.04, dynamic: P,     speed: 23, position: 0.63)
  section.note(Flutter, at: 18.31, duration: 0.27, pitch: 8.03, dynamic: MF,    speed: 17, position: 0.63)
  section.note(Flutter, at: 19.04, duration: 0.19, pitch: 7.09, dynamic: P,     speed: 21, position: 0.63)
  section.note(Flutter, at: 19.13, duration: 0.14, pitch: 9.10, dynamic: MP,    speed: 15, position: 0.63)
  section.note(Flutter, at: 19.93, duration: 0.39, pitch: 8.11, dynamic: P,     speed: 12, position: 0.63)

  # 7. Pluck/flutter: pluck completes D while flutter completes A.
  section.note(Pluck,   at: 20.25, duration: 0.48, pitch: 7.04, dynamic: MF,    position: 0.74)
  section.note(Flutter, at: 20.61, duration: 0.18, pitch: 8.06, dynamic: MP,    speed: 19, position: 0.63)
  section.note(Pluck,   at: 20.73, duration: 0.14, pitch: 10.03, dynamic: MP,   position: 0.74)
  section.note(Pluck,   at: 20.82, duration: 0.21, pitch: 8.00, dynamic: P,     position: 0.74)
  section.note(Flutter, at: 21.18, duration: 0.53, pitch: 7.01, dynamic: P,     speed: 13, position: 0.63)
  section.note(Pluck,   at: 21.51, duration: 0.24, pitch: 9.02, dynamic: MP,    position: 0.74)
  section.note(Pluck,   at: 21.88, duration: 0.35, pitch: 8.05, dynamic: P,     position: 0.74)
  section.note(Flutter, at: 22.24, duration: 0.28, pitch: 8.08, dynamic: MF,    speed: 22, position: 0.63)
  section.note(Pluck,   at: 22.59, duration: 0.17, pitch: 10.07, dynamic: MP,   position: 0.74)

  # 8. Bassoon/tick: bassoon's aggregate closes well after the others'.
  stroke(section, 0,  at: 22.94, duration: 0.54, vowel: EH, dynamic: 0.140, position: 0.49)
  section.note(Bassoon, at: 23.16, duration: 0.21, pitch: 6.06, dynamic: P,     position: 0.29)
  stroke(section, 1,  at: 23.41, duration: 0.19, vowel: AH, dynamic: P,     position: 0.37)
  section.note(Bassoon, at: 23.77, duration: 0.37, pitch: 5.01, dynamic: MF,    position: 0.29)
  section.note(Bassoon, at: 24.19, duration: 0.56, pitch: 6.08, dynamic: P,     position: 0.29)
  stroke(section, 8,  at: 24.72, duration: 0.29, vowel: EE, dynamic: 0.110, position: 0.58)

  # 9. Bassoon solo: one rising breath, then a falling answer. Each trichord
  # keeps its register; the trio takes over the solo's falling contour.
  section.note(Bassoon, at: 25.12, duration: 0.62, pitch: 5.03, dynamic: P,     position: 0.29)
  section.note(Bassoon, at: 25.68, duration: 0.39, pitch: 5.04, dynamic: MP,    position: 0.29)
  section.note(Bassoon, at: 26.01, duration: 0.55, pitch: 5.07, dynamic: MF,    position: 0.29, tremolo: 0.35, speed: 17)
  section.note(Bassoon, at: 26.48, duration: 0.23, pitch: 6.05, dynamic: MP,    position: 0.29)
  section.note(Bassoon, at: 26.65, duration: 0.46, pitch: 6.02, dynamic: MP,    position: 0.29)
  section.note(Bassoon, at: 27.05, duration: 0.76, pitch: 6.00, dynamic: P,     position: 0.29, tremolo: 0.25, speed: 11, fade: 0.18)

  # 10. Pluck/flutter/tick: a rising pluck arc inside the flutter's long
  # descent. The tick marks changes of weight, not every new pitch.
  section.note(Pluck,   at: 27.83, duration: 1.05, pitch: 8.03, dynamic: MP,   position: 0.74)
  stroke(section, 8,  at: 28.07, duration: 0.80, vowel: OO, dynamic: 0.110, position: 0.40)
  section.note(Flutter, at: 27.94, duration: 1.02, pitch: 8.11, dynamic: P,     speed: 11, position: 0.63)
  section.note(Pluck,   at: 28.43, duration: 1.12, pitch: 8.04, dynamic: MF,    position: 0.74)
  stroke(section, 9,  at: 28.81, duration: 0.68, vowel: EH, dynamic: P,     position: 0.53)
  section.note(Flutter, at: 28.88, duration: 0.81, pitch: 8.06, dynamic: MP,    speed: 14, position: 0.63)
  section.note(Pluck,   at: 29.27, duration: 1.05, pitch: 8.07, dynamic: MP,    position: 0.74)
  section.note(Flutter, at: 29.61, duration: 0.88, pitch: 8.01, dynamic: P,     speed: 9, position: 0.63, fade: 0.22)
  stroke(section, 10, at: 30.13, duration: 0.44, vowel: AH, dynamic: MP,    position: 0.44)

  # 11. Pluck/tick: an anacrusis into a low resonance, with the percussion
  # gathering speed underneath its decay.
  section.note(Pluck, at: 30.52, duration: 0.48, pitch: 9.05, dynamic: P,     position: 0.74)
  section.note(Pluck, at: 30.70, duration: 0.74, pitch: 9.02, dynamic: MP,    position: 0.74)
  stroke(section, 0, at: 30.79, duration: 0.67, vowel: EE, dynamic: 0.100, position: 0.56)
  stroke(section, 1, at: 31.08, duration: 0.23, vowel: OO, dynamic: 0.155, position: 0.38)
  section.note(Pluck, at: 31.10, duration: 1.90, pitch: 8.00, dynamic: MF,    position: 0.74)
  stroke(section, 5, at: 31.61, duration: 0.65, vowel: EH, dynamic: P,     position: 0.49)
  stroke(section, 2, at: 32.04, duration: 0.63, vowel: EE, dynamic: 0.095, position: 0.58)
  stroke(section, 6, at: 32.38, duration: 0.43, vowel: AH, dynamic: MP,    position: 0.43)
  stroke(section, 7, at: 32.65, duration: 0.38, vowel: OO, dynamic: 0.130, position: 0.52)

  # 12. Bassoon/flutter: two connected breaths, with their peaks displaced.
  section.note(Flutter, at: 33.03, duration: 0.59, pitch: 7.08, dynamic: P,     speed: 10, position: 0.63)
  section.note(Bassoon, at: 33.19, duration: 0.84, pitch: 5.08, dynamic: P,     position: 0.29)
  section.note(Flutter, at: 33.55, duration: 0.46, pitch: 7.09, dynamic: MP,    speed: 13, position: 0.63)
  section.note(Bassoon, at: 33.96, duration: 0.98, pitch: 6.01, dynamic: MF,    position: 0.29, tremolo: 0.35, speed: 11)
  section.note(Flutter, at: 33.94, duration: 0.66, pitch: 8.10, dynamic: MF,    speed: 18, position: 0.63)
  section.note(Flutter, at: 34.53, duration: 0.25, pitch: 8.04, dynamic: MP,    speed: 18, position: 0.63)
  section.note(Flutter, at: 34.72, duration: 0.52, pitch: 8.03, dynamic: MP,    speed: 14, position: 0.63)
  section.note(Bassoon, at: 34.87, duration: 0.90, pitch: 5.06, dynamic: P,     position: 0.29, fade: 0.20)
  section.note(Flutter, at: 35.17, duration: 0.62, pitch: 8.00, dynamic: P,     speed: 9, position: 0.63, fade: 0.18)

  # 13. Bassoon/flutter/tick: the tick starts a swell carried by the winds;
  # its last stroke cuts across their independently arriving boundaries.
  stroke(section, 3,  at: 35.81, duration: 0.76, vowel: EH, dynamic: P,     position: 0.41)
  section.note(Bassoon, at: 35.94, duration: 0.84, pitch: 5.11, dynamic: P,     position: 0.29)
  section.note(Flutter, at: 36.13, duration: 0.61, pitch: 7.02, dynamic: P,     speed: 11, position: 0.63)
  stroke(section, 4,  at: 36.36, duration: 0.64, vowel: AH, dynamic: 0.120, position: 0.47)
  section.note(Flutter, at: 36.67, duration: 0.67, pitch: 7.05, dynamic: MF,    speed: 19, position: 0.63)
  section.note(Bassoon, at: 36.71, duration: 0.79, pitch: 5.10, dynamic: MF,    position: 0.29, tremolo: 0.40, speed: 19)
  stroke(section, 11, at: 37.09, duration: 0.68, vowel: EE, dynamic: 0.110, position: 0.57)
  section.note(Bassoon, at: 37.43, duration: 0.81, pitch: 6.09, dynamic: P,     position: 0.29, fade: 0.20)
  section.note(Flutter, at: 37.27, duration: 0.97, pitch: 7.07, dynamic: MP,    speed: 12, position: 0.63, fade: 0.24)

  # 14. Pluck solo: an expansive rising trichord answers with a falling
  # gesture opening into the low register. Its last resonance runs into tutti.
  section.note(Pluck, at: 38.26, duration: 1.18, pitch: 8.08, dynamic: MP,    position: 0.74)
  section.note(Pluck, at: 38.92, duration: 1.10, pitch: 9.01, dynamic: MF,    position: 0.74)
  section.note(Pluck, at: 39.51, duration: 0.92, pitch: 9.06, dynamic: MP,    position: 0.74)
  section.note(Pluck, at: 40.04, duration: 0.72, pitch: 8.11, dynamic: MP,    position: 0.74)
  section.note(Pluck, at: 40.46, duration: 0.63, pitch: 8.10, dynamic: P,     position: 0.74)
  section.note(Pluck, at: 40.81, duration: 0.75, pitch: 7.09, dynamic: MP,    position: 0.74)

  # 15. Tutti: the previously approved ending, unchanged except for its start.
  section.note(Pluck,   at: 41.25, duration: 0.17, pitch: 9.00,  dynamic: MP,     position: 0.74)
  section.note(Pluck,   at: 41.37, duration: 0.19, pitch: 10.02, dynamic: 0.125,  position: 0.74)
  section.note(Flutter, at: 41.42, duration: 0.34, pitch: 8.03,  dynamic: 0.105, speed: 13, position: 0.63)
  section.note(Bassoon, at: 41.48, duration: 0.26, pitch: 5.10,  dynamic: 0.105, position: 0.29)
  stroke(section, 11, at: 41.60, duration: 0.39, vowel: EE, dynamic: 0.110, position: 0.48)
  section.note(Pluck,   at: 41.69, duration: 0.29, pitch: 8.05,  dynamic: 0.105, position: 0.74)
  section.note(Bassoon, at: 41.70, duration: 0.27, pitch: 5.09,  dynamic: 0.100, position: 0.29)
  section.note(Flutter, at: 41.79, duration: 0.14, pitch: 7.04,  dynamic: 0.085, speed: 15, position: 0.63)
  section.note(Bassoon, at: 41.94, duration: 0.31, pitch: 6.08,  dynamic: 0.150, position: 0.29)
  section.note(Flutter, at: 41.95, duration: 0.29, pitch: 8.07,  dynamic: MP,    speed: 17, position: 0.63)
  stroke(section, 6,  at: 41.98, duration: 0.40, vowel: EE, dynamic: 0.140, position: 0.52)
  stroke(section, 1,  at: 42.07, duration: 0.52, vowel: EE, dynamic: P,     position: 0.45)

  section.note(Flutter, at: 42.20, duration: 0.18, pitch: 8.05,  dynamic: 0.160, speed: 17, position: 0.63)
  section.note(Bassoon, at: 42.22, duration: 0.29, pitch: 6.01,  dynamic: 0.145, position: 0.29)
  section.note(Pluck,   at: 42.23, duration: 0.28, pitch: 9.07,  dynamic: 0.140, position: 0.74)
  stroke(section, 8,  at: 42.29, duration: 0.40, vowel: EH, dynamic: 0.095, position: 0.52)
  section.note(Flutter, at: 42.33, duration: 0.26, pitch: 7.02,  dynamic: 0.110, speed: 19, position: 0.63)
  stroke(section, 9,  at: 42.38, duration: 0.32, vowel: EH, dynamic: 0.090, position: 0.43)
  section.note(Pluck,   at: 42.49, duration: 0.14, pitch: 10.04, dynamic: MP,    position: 0.74)
  section.note(Bassoon, at: 42.53, duration: 0.22, pitch: 5.06,  dynamic: 0.115, position: 0.29)
  section.note(Pluck,   at: 42.58, duration: 0.15, pitch: 9.03,  dynamic: 0.100, position: 0.74)
  section.note(Flutter, at: 42.60, duration: 0.37, pitch: 7.00,  dynamic: 0.095, speed: 14, position: 0.63)
  stroke(section, 10, at: 42.61, duration: 0.50, vowel: EH, dynamic: 0.130, position: 0.55)
  section.note(Bassoon, at: 42.64, duration: 0.23, pitch: 6.11,  dynamic: 0.130, position: 0.29)

  section.note(Pluck,   at: 42.80, duration: 0.15, pitch: 9.09,  dynamic: 0.140, position: 0.74)
  stroke(section, 4,  at: 42.83, duration: 0.42, vowel: AH, dynamic: 0.135, position: 0.46)
  section.note(Bassoon, at: 42.89, duration: 0.15, pitch: 5.07,  dynamic: MP,    position: 0.29)
  section.note(Pluck,   at: 42.91, duration: 0.13, pitch: 9.10,  dynamic: 0.110, position: 0.74)
  section.note(Flutter, at: 42.94, duration: 0.23, pitch: 8.08,  dynamic: 0.145, speed: 19, position: 0.63)
  section.note(Bassoon, at: 42.97, duration: 0.17, pitch: 5.05,  dynamic: 0.105, position: 0.29)
  stroke(section, 3,  at: 43.08, duration: 0.33, vowel: AH, dynamic: 0.100, position: 0.51)
  section.note(Pluck,   at: 43.12, duration: 0.29, pitch: 10.11, dynamic: 0.110, position: 0.74)
  section.note(Flutter, at: 43.13, duration: 0.15, pitch: 7.01,  dynamic: MP,    speed: 16, position: 0.63)
  section.note(Bassoon, at: 43.17, duration: 0.32, pitch: 6.02,  dynamic: 0.140, position: 0.29)
  stroke(section, 0,  at: 43.17, duration: 0.47, vowel: AH, dynamic: 0.160, position: 0.38)
  section.note(Flutter, at: 43.25, duration: 0.25, pitch: 8.06,  dynamic: 0.155, speed: 22, position: 0.63)

  section.note(Pluck,   at: 43.37, duration: 0.19, pitch: 10.06, dynamic: 0.140, position: 0.74)
  section.note(Bassoon, at: 43.39, duration: 0.31, pitch: 5.00,  dynamic: 0.150, position: 0.29)
  section.note(Flutter, at: 43.45, duration: 0.16, pitch: 7.11,  dynamic: 0.130, speed: 20, position: 0.63)
  stroke(section, 2, at: 43.50, duration: 0.39, vowel: OO, dynamic: 0.110, position: 0.46)
  section.note(Flutter, at: 43.55, duration: 0.24, pitch: 7.10,  dynamic: 0.155, speed: 18, position: 0.63)
  section.note(Pluck,   at: 43.60, duration: 0.18, pitch: 9.01,  dynamic: MF,    position: 0.74)
  stroke(section, 5, at: 43.63, duration: 0.36, vowel: OO, dynamic: 0.140, position: 0.52)
  section.note(Bassoon, at: 43.64, duration: 0.18, pitch: 5.03,  dynamic: 0.160, position: 0.29)
  section.note(Pluck,   at: 43.69, duration: 0.28, pitch: 10.08, dynamic: MP,    position: 0.74)
  section.note(Bassoon, at: 43.77, duration: 0.31, pitch: 6.04,  dynamic: 0.165, position: 0.29)
  section.note(Flutter, at: 43.78, duration: 0.38, pitch: 8.09,  dynamic: 0.115, speed: 22, position: 0.63)
  stroke(section, 7, at: 43.86, duration: 0.68, vowel: OO, dynamic: 0.130, position: 0.50)

  # Beyond the arrays: each four-part gesture unfolds one of the masses'
  # (0167) chords, X = C C# F# G, Y = D D# G# A, Z = E F A# B.
  # A shared attack opens out into exchanges of attack, body and release.
  section.note(Bassoon, at: 44.70, duration: 0.92, pitch: 5.07,  dynamic: MP,    position: 0.29, tremolo: 0.45, speed: 9)
  section.note(Flutter, at: 44.71, duration: 0.92, pitch: 8.01,  dynamic: MP,    speed: 9,  position: 0.63)
  section.note(Pluck,   at: 44.70, duration: 0.40, pitch: 9.06,  dynamic: MP,    position: 0.74)
  stroke(section, 0,  at: 44.72, duration: 0.80, vowel: OO, dynamic: 0.110, position: 0.48)

  # Pluck initiates; bassoon catches the resonance; flutter and tick close it.
  section.note(Pluck,   at: 45.58, duration: 0.64, pitch: 10.02, dynamic: P,     position: 0.74)
  section.note(Bassoon, at: 45.75, duration: 0.67, pitch: 5.08,  dynamic: MP,    position: 0.29, fade: 0.18)
  section.note(Flutter, at: 46.08, duration: 0.31, pitch: 8.03,  dynamic: MP,    speed: 18, position: 0.63)
  stroke(section, 9,  at: 46.08, duration: 0.43, vowel: EE, dynamic: 0.100, position: 0.52)

  # Reverse the relay: a low sustained start, then a high, paired release.
  section.note(Bassoon, at: 46.38, duration: 0.83, pitch: 5.05,  dynamic: MF,    position: 0.29, fade: 0.22)
  section.note(Flutter, at: 46.60, duration: 0.67, pitch: 7.11,  dynamic: MP,    speed: 12, position: 0.63, fade: 0.18)
  section.note(Pluck,   at: 46.98, duration: 0.52, pitch: 9.10,  dynamic: MP,    position: 0.74)
  stroke(section, 4,  at: 46.98, duration: 0.45, vowel: AH, dynamic: 0.110, position: 0.46)

  # Flutter and pluck braid the body; bassoon and tick supply the weight late.
  section.note(Flutter, at: 47.24, duration: 0.91, pitch: 8.07,  dynamic: MP,    speed: 10, position: 0.63, fade: 0.20)
  section.note(Pluck,   at: 47.40, duration: 0.74, pitch: 10.01, dynamic: MP,    position: 0.74)
  section.note(Bassoon, at: 47.86, duration: 0.62, pitch: 6.00,  dynamic: MP,    position: 0.29, tremolo: 0.40, speed: 11, fade: 0.20)
  stroke(section, 6,  at: 47.86, duration: 0.49, vowel: EH, dynamic: 0.110, position: 0.50)

  # Percussion leads a contracting answer; the next gesture opens in a pair.
  stroke(section, 3,  at: 48.30, duration: 0.72, vowel: EE, dynamic: 0.110, position: 0.53)
  section.note(Bassoon, at: 48.43, duration: 0.56, pitch: 5.09,  dynamic: MP,    position: 0.29, fade: 0.15)
  section.note(Pluck,   at: 48.75, duration: 0.34, pitch: 9.08,  dynamic: MP,    position: 0.74)
  section.note(Flutter, at: 48.75, duration: 0.34, pitch: 8.02,  dynamic: MP,    speed: 20, position: 0.63)
  section.note(Pluck,   at: 49.02, duration: 0.51, pitch: 10.05, dynamic: MF,    position: 0.74)
  section.note(Flutter, at: 49.02, duration: 0.63, pitch: 8.10,  dynamic: MF,    speed: 22, position: 0.63, fade: 0.16)
  section.note(Bassoon, at: 49.26, duration: 0.57, pitch: 6.04,  dynamic: MP,    position: 0.29, fade: 0.18)
  stroke(section, 11, at: 49.47, duration: 0.42, vowel: EH, dynamic: 0.130, position: 0.47)

  # The bassoon passes a tremolo across to flutter before the paired cutoff.
  section.note(Bassoon, at: 49.78, duration: 0.96, pitch: 5.06,  dynamic: MF,    position: 0.29, tremolo: 0.65, speed: 14, fade: 0.25)
  section.note(Flutter, at: 50.03, duration: 0.75, pitch: 7.07,  dynamic: MP,    speed: 14, position: 0.63, fade: 0.24)
  section.note(Pluck,   at: 50.48, duration: 0.48, pitch: 9.01,  dynamic: MF,    position: 0.74)
  stroke(section, 0,  at: 50.48, duration: 0.53, vowel: AH, dynamic: 0.140, position: 0.50)

  # The relays contract into a hocket, with occasional paired attacks;
  # only the arrival on Z brings all four onsets back together.
  section.note(Pluck,   at: 51.00, duration: 0.46, pitch: 9.09,  dynamic: MF,    position: 0.74)
  section.note(Bassoon, at: 51.08, duration: 0.42, pitch: 6.03,  dynamic: MP,    position: 0.29)
  section.note(Flutter, at: 51.29, duration: 0.30, pitch: 8.08,  dynamic: MF,    speed: 22, position: 0.63)
  stroke(section, 2,  at: 51.29, duration: 0.30, vowel: OO, dynamic: 0.140, position: 0.48)
  section.note(Flutter, at: 51.54, duration: 0.40, pitch: 8.05,  dynamic: MF,    speed: 22, position: 0.63)
  stroke(section, 10, at: 51.54, duration: 0.35, vowel: EE, dynamic: 0.140, position: 0.52)
  section.note(Bassoon, at: 51.70, duration: 0.35, pitch: 5.11,  dynamic: MF,    position: 0.29)
  section.note(Pluck,   at: 51.83, duration: 0.34, pitch: 10.04, dynamic: MF,    position: 0.74)
  section.note(Bassoon, at: 52.06, duration: 0.32, pitch: 6.06,  dynamic: 0.150, position: 0.29)
  section.note(Pluck,   at: 52.06, duration: 0.30, pitch: 10.07, dynamic: 0.150, position: 0.74)
  section.note(Flutter, at: 52.19, duration: 0.29, pitch: 8.00,  dynamic: 0.150, speed: 24, position: 0.63)
  stroke(section, 1,  at: 52.31, duration: 0.25, vowel: AH, dynamic: 0.150, position: 0.46)
  stroke(section, 3,  at: 52.50, duration: 0.29, vowel: EH, dynamic: 0.150, position: 0.54)
  section.note(Flutter, at: 52.58, duration: 0.25, pitch: 8.09,  dynamic: 0.150, speed: 24, position: 0.63)
  section.note(Bassoon, at: 52.70, duration: 0.26, pitch: 5.02,  dynamic: 0.150, position: 0.29)
  section.note(Pluck,   at: 52.70, duration: 0.24, pitch: 10.08, dynamic: 0.150, position: 0.74)
  section.note(Pluck,   at: 52.92, duration: 0.25, pitch: 10.11, dynamic: 0.160, position: 0.74)
  section.note(Flutter, at: 52.99, duration: 0.24, pitch: 7.10,  dynamic: 0.160, speed: 24, position: 0.63)
  section.note(Bassoon, at: 53.10, duration: 0.22, pitch: 6.05,  dynamic: 0.160, position: 0.29)
  stroke(section, 4,  at: 53.10, duration: 0.22, vowel: EE, dynamic: 0.155, position: 0.48)
  section.note(Bassoon, at: 53.29, duration: 0.22, pitch: 5.01,  dynamic: 0.160, position: 0.29)
  section.note(Flutter, at: 53.35, duration: 0.22, pitch: 8.06,  dynamic: 0.160, speed: 24, position: 0.63)
  section.note(Pluck,   at: 53.44, duration: 0.22, pitch: 11.00, dynamic: 0.150, position: 0.74)
  stroke(section, 7,  at: 53.44, duration: 0.22, vowel: AH, dynamic: 0.155, position: 0.52)
  section.note(Bassoon, at: 53.64, duration: 2.30, pitch: 5.04,  dynamic: MF,    position: 0.29, tremolo: 0.80, speed: 19, fade: 1.3)
  section.note(Flutter, at: 53.64, duration: 2.30, pitch: 8.11,  dynamic: MF,    speed: 18, position: 0.63, fade: 1.3)
  section.note(Pluck,   at: 53.64, duration: 0.70, pitch: 10.10, dynamic: MF,    position: 0.74)
  stroke(section, 5,  at: 53.64, duration: 1.40, vowel: OO, dynamic: 0.150, position: 0.50)

  # Dissolution, still tutti: slower, softer, lower chords whose parts
  # begin to stagger. The pluck sinks, the flutter's beating slows, and the
  # final Z, the last mass's chord, fades for several seconds.
  section.note(Pluck,   at: 55.82, duration: 1.20, pitch: 9.01,  dynamic: MP,    position: 0.74)
  section.note(Flutter, at: 56.06, duration: 1.95, pitch: 7.06,  dynamic: MP,    speed: 8,  position: 0.63, fade: 1.0)
  section.note(Bassoon, at: 56.48, duration: 1.54, pitch: 5.00,  dynamic: P,     position: 0.29, tremolo: 0.55, speed: 9, fade: 0.8)
  stroke(section, 7,  at: 56.48, duration: 1.10, vowel: EH, dynamic: 0.100, position: 0.50)

  stroke(section, 2,  at: 57.82, duration: 1.90, vowel: OO, dynamic: 0.085, position: 0.47)
  section.note(Bassoon, at: 58.10, duration: 2.45, pitch: 5.03,  dynamic: P,     position: 0.29, tremolo: 0.45, speed: 6, fade: 1.2)
  section.note(Pluck,   at: 58.62, duration: 1.60, pitch: 8.09,  dynamic: P,     position: 0.74)
  section.note(Flutter, at: 58.62, duration: 2.05, pitch: 7.08,  dynamic: P,     speed: 6,  position: 0.63, fade: 1.2)

  section.note(Bassoon, at: 60.32, duration: 4.40, pitch: 4.10,  dynamic: P,     position: 0.29, tremolo: 0.35, speed: 4, fade: 3.4)
  section.note(Flutter, at: 60.47, duration: 4.10, pitch: 7.05,  dynamic: PP,    speed: 4,  position: 0.63, fade: 3.2)
  section.note(Pluck,   at: 60.72, duration: 2.20, pitch: 8.11,  dynamic: PP,    position: 0.74)
  stroke(section, 4,  at: 60.72, duration: 2.80, vowel: OO, dynamic: 0.065, position: 0.50)
end

verbose = ARGV.include?("--verbose")
if ARGV.include?("--play")
  score.play(verbose:)
else
  puts score.render(File.expand_path("../combinatorial_masses.wav", __dir__), verbose:)
end
