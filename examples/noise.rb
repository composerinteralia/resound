# Noise, translated from Noise.csd.
#
#   ruby examples/noise.rb          # renders noise.wav
#   ruby examples/noise.rb --play   # plays through your audio device
#
require_relative "../lib/csound"

score = Csound::Score.new(sample_rate: 44_100, ksmps: 10, channels: 2)

SINE = score.table(16_384, 10, 1)
TREMOLANDO_ENVELOPE = score.table(4097, 5, 0.001, 1200, 1, 1696, 1, 1201, 0.001)
TREMOLO_ENVELOPE = score.table(4097, 5, 0.001, 800, 0.001, 1200, 1, 96, 1, 1201, 0.001, 800, 0.001)
REVERB = Csound::Bus.new(:reverb)

Tremolando = Csound::Instrument.new(:tremolando, :low_pitch, :high_pitch) do |note|
  low = Csound.pch(note.low_pitch)
  high = Csound.pch(note.high_pitch)
  centre = (low + high) / 2
  tremolo_a = oscil(1, 7, TREMOLANDO_ENVELOPE, 0.5, rate: :control)
  tremolo_b = oscil(1, 7, TREMOLANDO_ENVELOPE, rate: :control)
  envelope = oscil1(0, 1, note.duration * 2, SINE)
  left = oscil(0.2 * tremolo_a, low, SINE)
  right = oscil(0.2 * tremolo_b, high, SINE)
  sound = reson(left + right, centre, high - low, 1)
  sound = balance(sound, oscil(0.2, centre, SINE)) * envelope
  out sound, sound
end

Tremolo = Csound::Instrument.new(:tremolo, :pitch) do |note|
  frequency = Csound.pch(note.pitch)
  tremolo = oscil(0.8, 14, TREMOLO_ENVELOPE, rate: :control)
  envelope = linen(1, 0.05, note.duration, 0.05)
  sound = reson(oscil(tremolo, frequency, SINE), frequency, 4, 1) * envelope
  out sound, sound
end

NoisyPizz = Csound::Instrument.new(:noisy_pizz, :pitch, :end_band) do |note|
  frequency = Csound.pch(note.pitch)
  band = expseg(0.01, note.duration, note.end_band)
  envelope = linen(1, note.duration * 0.05, note.duration, note.duration * 0.07)
  source = noise(0.4)
  divisors = [1, 11, 21, 3, 39, 47, 55, 62, 68, 73]
  partials = divisors.each_with_index.map do |divisor, index|
    reson(source / divisor, frequency * (index + 1), band)
  end
  sound = balance(partials.reduce(:+), source) * envelope / 2
  out sound, sound
end

Strings = Csound::Instrument.new(:strings, :pitch) do |note|
  frequency = Csound.pch(note.pitch)
  band = expseg(10, note.duration, frequency * 4)
  envelope = linen(1, note.duration * 0.4, note.duration, 0.01)
  source = buzz(0.4, frequency, 20, SINE)
  filters = [110, 880, 440, 220].map { |centre| reson(source, centre, band) }
  sound = balance(filters.reduce(:+), source) * envelope / 4
  send_to REVERB, sound
  out sound, sound
end

BrighterStrings = Csound::Instrument.new(:brighter_strings, :pitch) do |note|
  frequency = Csound.pch(note.pitch)
  band = expseg(10, note.duration, frequency * 4)
  envelope = linen(1, note.duration * 0.4, note.duration, 0.01)
  source = buzz(0.4, frequency, 20, SINE)
  filters = [22_050, 1500, 880, 700].map { |centre| reson(source, centre, band) }
  sound = balance(filters.reduce(:+), source) * envelope / 4
  out sound, sound
end

Pulse = Csound::Instrument.new(:pulse, :pitch) do |note|
  frequency = Csound.pch(note.pitch)
  band = expseg(900, note.duration * 0.5, 30_000, note.duration * 0.5, 5000)
  source = mpulse(0.4, 1 / frequency)
  sound = balance(reson(source, 22_050, band), source / 2)
  out sound, sound
end

LongStrings = Csound::Instrument.new(:long_strings, :pitch) do |note|
  frequency = Csound.pch(note.pitch)
  band = expseg(10, note.duration * 0.2, frequency * 4, note.duration * 0.6, frequency * 4,
    note.duration * 0.2, frequency)
  envelope = linen(1, note.duration * 0.4, note.duration, note.duration * 0.2)
  source = buzz(0.4, frequency, 20, SINE)
  filters = [110, 880, 440, 220].map { |centre| reson(source, centre, band) }
  sound = balance(filters.reduce(:+), source) * envelope / 4
  send_to REVERB, sound
  out sound, sound
end

Reverb = Csound::Instrument.new(:reverb) do
  sound = opcode(:reverb, receive_from(REVERB), 1.5)
  out sound, sound
end

LateReverb = Csound::Instrument.new(:late_reverb) do
  sound = opcode(:reverb, receive_from(REVERB), 1.5)
  out sound, sound
end

score.note(NoisyPizz, at: 0, duration: 0.39, pitch: 7.05, end_band: 0.01)
score.note(NoisyPizz, at: 0.4, duration: 0.39, pitch: 7.02, end_band: 0.01)
score.note(NoisyPizz, at: 0.8, duration: 0.39, pitch: 5.06, end_band: 0.01)
score.note(NoisyPizz, at: 1, duration: 0.39, pitch: 6.03, end_band: 500)
score.note(NoisyPizz, at: 1.4, duration: 0.39, pitch: 6.00, end_band: 1000)
score.note(NoisyPizz, at: 1.7, duration: 4, pitch: 9.04, end_band: 200)

score.section do |section|
  section.note(Tremolando, at: 0, duration: 2, low_pitch: 8.01, high_pitch: 8.04)
  section.note(Tremolando, at: 2.6, duration: 1, low_pitch: 7.11, high_pitch: 8.03)
  section.note(Tremolando, at: 3.5, duration: 0.6, low_pitch: 8.02, high_pitch: 8.10)
  section.note(Tremolando, at: 4, duration: 1.6, low_pitch: 6.06, high_pitch: 8.09)
  section.note(Tremolo, at: 2, duration: 0.7, pitch: 8.00)
  section.note(Tremolo, at: 5, duration: 1.4, pitch: 6.06)
  section.note(Tremolo, at: 5, duration: 1.4, pitch: 8.09)
end

score.section do |section|
  at = 0.0
  [[2, 10.08], *[9.09, 8.10, 7.11, 7.00, 6.01].map { [0.4, _1] }, [0.7, 5.02]].each do |duration, pitch|
    section.note(Strings, at:, duration:, pitch:)
    at += duration
  end
  section.note(Reverb, at: 0, duration: 7)

  at = 4.5
  [[2, 10.08], *[9.09, 8.10, 7.11, 7.00, 6.01].map { [0.3, _1] }, [0.5, 5.02]].each do |duration, pitch|
    section.note(BrighterStrings, at:, duration:, pitch:)
    at += duration
  end

  at = 8.0
  [10.08, 9.09, 8.10, 7.11, 7.00, 6.01].each do |pitch|
    section.note(Pulse, at:, duration: 0.4, pitch:)
    at += 0.4
  end
  section.note(Pulse, at:, duration: 2, pitch: 5.02)
  section.note(Tremolo, at: 10.7, duration: 1.2, pitch: 7.06)
  section.note(Tremolo, at: 10.7, duration: 1.2, pitch: 8.04)
  section.note(Tremolo, at: 10.7, duration: 2, pitch: 9.07)
  section.note(Tremolando, at: 11.7, duration: 1.7, low_pitch: 7.06, high_pitch: 8.04)
end

score.section do |section|
  section.note(LongStrings, at: 0, duration: 2, pitch: 6.01)
  section.note(LateReverb, at: 0, duration: 9.5)
  section.note(LongStrings, at: 2, duration: 1.2, pitch: 5.02)
  section.note(LongStrings, at: 3, duration: 1.2, pitch: 6.10)
  section.note(LongStrings, at: 4, duration: 4, pitch: 5.11)
end

if ARGV.include?("--play")
  score.play(verbose: ARGV.include?("--verbose"))
else
  puts score.render(File.expand_path("../noise.wav", __dir__), verbose: ARGV.include?("--verbose"))
end
