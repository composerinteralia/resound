# HBD
#
#   ruby examples/hbd.rb          # renders hbd.wav
#   ruby examples/hbd.rb --play   # plays through your audio device
#
# Note times and durations below are in beats. The tempo map converts them
# to seconds, including the gradual slowdown from beat 12 to beat 18.
require_relative "../lib/csound"

score = Csound::Score.new(sample_rate: 44_100, ksmps: 10, channels: 2)
score.tempo(0 => 100, 12 => 100, 18 => 40, 19 => 100)

SINE = score.table(16_384, 10, 1)
TREMOLANDO_ENVELOPE = score.table(4097, 5, 0.001, 1200, 1, 1696, 1, 1201, 0.001)
TREMOLO_ENVELOPE = score.table(4097, 5, 0.001, 800, 0.001, 1200, 1, 96, 1, 1201, 0.001, 800, 0.001)
BUZZ = score.table(256, 5, 0.005, 3, 24, 125, 4, 100, 3.8, 28, 0.001)
PIZZ_ENVELOPE = score.table(256, 5, 0.005, 2, 10, 26, 2, 128, 2.5, 100, 0.005)

REVERB = Csound::Bus.new(:reverb)

Tremolando = Csound::Instrument.new(:tremolando, :amplitude, :pitches) do |note|
  low, high = note.pitches.map { |pitch| Csound.pch(pitch) }
  centre = (low + high) / 2
  tremolo_a = oscil(1, 7, TREMOLANDO_ENVELOPE, 0.5, rate: :control)
  tremolo_b = oscil(1, 7, TREMOLANDO_ENVELOPE, rate: :control)
  envelope = oscil1(0, 1, note.duration * 2, SINE)
  sound = oscil(note.amplitude * tremolo_a, low, SINE) + oscil(note.amplitude * tremolo_b, high, SINE)
  sound = reson(sound, centre, high - low, 1)
  sound = balance(sound, oscil(note.amplitude / 4, centre, SINE)) * envelope
  out sound, sound
end

Tremolo = Csound::Instrument.new(:tremolo, :amplitude, :pitch) do |note|
  frequency = Csound.pch(note.pitch)
  tremolo = oscil(1, 14, TREMOLO_ENVELOPE, rate: :control)
  envelope = linen(note.amplitude, 0.05, note.duration, 0.05)
  sound = reson(oscil(tremolo, frequency, SINE), frequency, 4, 1) * envelope
  out sound, sound
end

Pizz = Csound::Instrument.new(:pizz, :amplitude, :pitch) do |note|
  frequency = Csound.pch(note.pitch)
  envelope = linen(1, 0.05, note.duration, note.duration - 0.05)
  excitation = noise(note.amplitude)
  partials = [
    reson(excitation, frequency, 0.00001),
    reson(excitation / 1.1, frequency * 2, 0.00001),
    reson(excitation / 2, frequency * 3, 0.00001),
    reson(excitation / 3, frequency * 4, 0.00001),
    reson(excitation / 3.5, frequency * 5, 0.00001),
    reson(excitation / 4, frequency * 6, 0.00001),
    reson(excitation / 5, frequency * 7, 0.00001),
    reson(excitation / 6, frequency * 8, 0.00001)
  ]
  mix = partials.reduce(:+)
  sound = balance(mix, oscil(note.amplitude / 5, frequency, SINE)) * envelope
  out sound, sound
end

Strings = Csound::Instrument.new(:strings, :amplitude, :pitch) do |note|
  frequency = Csound.pch(note.pitch)
  band = expseg(10, note.duration * 0.2, frequency * 4, note.duration * 0.6, frequency * 4,
    note.duration * 0.2, frequency)
  envelope = linen(note.amplitude / 4, note.duration * 0.4, note.duration, note.duration * 0.2)
  source = buzz(0.4, frequency, 20, SINE)
  mix = [110, 880, 440, 220].map { |centre| reson(source, centre, band) }.reduce(:+)
  sound = balance(mix, source) * envelope / 2
  send_to REVERB, sound
  out sound, sound
end

Buzzy = Csound::Instrument.new(:buzzy, :amplitude, :pitch, :pan_start, :pan_end, structural: [:pitch]) do |note|
  frequency = Csound.pch(note.pitch)
  pan = line(note.pan_start, note.duration, note.pan_end)
  amplitudes = [1, 0, 0.07, 0.05, 0.06, 0.05, 0.02, 0.005, 0.005, 0.002, 0.001]
  envelopes = amplitudes.each_with_index.map do |amplitude, index|
    oscil1(index * 0.01, amplitude, note.duration - index * 0.01, PIZZ_ENVELOPE)
  end
  partials = envelopes.each_with_index.map do |envelope, index|
    oscil(note.amplitude * envelope, frequency * (index + 1), BUZZ)
  end
  count = if frequency <= 2000
    11
  elsif frequency <= 2200
    10
  else
    9
  end
  left, right = pan2(partials.first(count).reduce(:+) / 3, pan)
  out left, right
end

OtherBuzzy = Csound::Instrument.new(:other_buzzy, :amplitude, :pitch) do |note|
  frequency = Csound.pch(note.pitch)
  band = expseg(900, note.duration * 0.5, 30_000, note.duration * 0.5, 5000)
  source = mpulse(note.amplitude, 1 / frequency)
  sound = balance(reson(source, 22_050, band), source / 4)
  out sound, sound
end

Reverb = Csound::Instrument.new(:reverb) do
  sound = opcode(:reverb, receive_from(REVERB), 1.5)
  out sound, sound
end

# The original score's omitted p-fields repeat the previous value for that
# instrument; they are written explicitly here for clarity.
score.note(Pizz, at: 0, duration: 1.5, amplitude: 0.4, pitch: 7.07)
score.note(Pizz, at: 2, duration: 1.5, amplitude: 0.15, pitch: 7.07)

score.note(Tremolo, at: 0.75, duration: 0.5, amplitude: 0.4, pitch: 7.07)
score.note(Tremolo, at: 1, duration: 1.5, amplitude: 0.4, pitch: 8.09)
score.note(Tremolo, at: 2, duration: 1.5, amplitude: 0.4, pitch: 8.07)
score.note(Tremolo, at: 3, duration: 1.5, amplitude: 0.4, pitch: 9.00)
score.note(Tremolo, at: 3, duration: 1.5, amplitude: 0.4, pitch: 8.00)
score.note(Tremolo, at: 4.5, duration: 1.5, amplitude: 0.3, pitch: 6.11)

score.note(Tremolando, at: 4, duration: 2, amplitude: 0.4, pitches: [7.11, 8.11])
score.note(Tremolando, at: 6, duration: 1, amplitude: 0.1, pitches: [7.07, 8.11])
score.note(Tremolando, at: 7, duration: 1, amplitude: 0.1, pitches: [7.09, 8.11])
score.note(Tremolando, at: 8, duration: 1, amplitude: 0.2, pitches: [7.07, 8.11])
score.note(Tremolando, at: 9, duration: 1, amplitude: 0.25, pitches: [8.02, 8.11])
score.note(Tremolando, at: 10, duration: 2, amplitude: 0.3, pitches: [8.00, 9.00])

score.note(Pizz, at: 6.75, duration: 1, amplitude: 0.3, pitch: 6.07)
score.note(Tremolo, at: 7, duration: 1, amplitude: 0.3, pitch: 7.09)
score.note(Tremolo, at: 8, duration: 1, amplitude: 0.3, pitch: 6.07)
score.note(OtherBuzzy, at: 10.3, duration: 1.8, amplitude: 0.07, pitch: 9.00)

score.note(Strings, at: 12, duration: 0.5, amplitude: 0.5, pitch: 5.07)
score.note(Reverb, at: 12, duration: 7)
score.note(Strings, at: 12.75, duration: 0.25, amplitude: 0.4, pitch: 5.07)
score.note(Strings, at: 13, duration: 2.2, amplitude: 0.4, pitch: 6.07)
score.note(Strings, at: 14, duration: 2.2, amplitude: 0.4, pitch: 6.04)
score.note(Strings, at: 15, duration: 3.5, amplitude: 0.4, pitch: 6.00)
score.note(Strings, at: 15.1, duration: 2, amplitude: 0.4, pitch: 6.08)
score.note(Strings, at: 16, duration: 1, amplitude: 0.6, pitch: 5.11)
score.note(Strings, at: 16.1, duration: 2.7, amplitude: 0.6, pitch: 6.05)
score.note(Strings, at: 17, duration: 1.6, amplitude: 0.5, pitch: 5.09)
score.note(Strings, at: 17, duration: 1.7, amplitude: 0.5, pitch: 6.09)

score.note(Pizz, at: 19, duration: 1.5, amplitude: 0.4, pitch: 7.05)
score.note(Pizz, at: 21, duration: 1.5, amplitude: 0.2, pitch: 6.00)
score.note(Tremolo, at: 19.75, duration: 0.5, amplitude: 0.5, pitch: 7.05)
score.note(Tremolo, at: 20, duration: 1.5, amplitude: 0.4, pitch: 8.04)
score.note(Tremolo, at: 21, duration: 1.5, amplitude: 0.4, pitch: 8.00)
score.note(Tremolo, at: 22, duration: 1.5, amplitude: 0.4, pitch: 9.02)
score.note(Tremolo, at: 22, duration: 1.5, amplitude: 0.4, pitch: 8.11)
score.note(Tremolo, at: 22, duration: 1.5, amplitude: 0.4, pitch: 8.02)
score.note(Tremolo, at: 22, duration: 1.5, amplitude: 0.4, pitch: 7.07)
score.note(Tremolando, at: 23, duration: 2, amplitude: 0.4, pitches: [8.00, 9.00])
score.note(Buzzy, at: 23, duration: 2.2, amplitude: 0.3, pitch: 5.00, pan_start: 0.5, pan_end: 0.5)

if ARGV.include?("--play")
  score.play(verbose: ARGV.include?("--verbose"))
else
  puts score.render(File.expand_path("../hbd.wav", __dir__), verbose: ARGV.include?("--verbose"))
end
