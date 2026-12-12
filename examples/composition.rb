# Composition
#
#   ruby examples/composition.rb            # plays through your audio device
#   ruby examples/composition.rb --render   # renders composition.wav
#
# Add --verbose to either to print Csound's messages and each note as it
# starts.
#
# Pitches use Csound's octave.pitch-class notation (8.00 is middle C), pans
# run from 0 (left) to 1 (right), and a two-element array such as
# `pan: [1, 0.5]` moves from the first value to the second.
require_relative "../lib/csound"

# Tables and helpers shared by the instruments below, which include this
# module to call the helpers alongside opcodes such as `line` and `reson`.
module Helpers
  # Function tables (some of the CSD's f statements). The score passes the
  # waveforms to instruments as note values.
  SINE = Csound.table(16_384, 10, 1)
  SAWTOOTH = Csound.table(4096, 10, 1, 0.5, 0.3, 0.25, 0.2, 0.167, 0.14, 0.125, 0.111)
  SQUARE = Csound.table(4096, 10, 1, 0, 0.3, 0, 0.2, 0, 0.14, 0, 0.111)
  BUZZ = Csound.table(4096, 10, *[1] * 21)

  private

  # A pan position, or a line between two of them.
  def pan_line(pan, duration)
    from, to = pan.is_a?(Array) ? pan : [pan, pan]
    line(from, duration, to)
  end

  # Pans the sound and, if the note has `reverb: [from, to]`, adds a
  # reverberated copy that pans on its own (the CSD's revif1/rpan1/rpan2).
  def finish(note, sound, pan, reverb_source: sound)
    left, right = pan2(sound, pan)
    unless note.reverb
      out left, right
      return
    end

    tail = note.duration - note.sounding - 0.1
    fade = linseg(1, note.duration * 0.9, 0, note.duration * 0.1, 0)
    reverb_left, reverb_right = pan2(nreverb(reverb_source, tail, 0) * fade, pan_line(note.reverb, tail))
    out left + reverb_left, right + reverb_right
  end

  # Instruments 3 and 4: filtered noise with eight resonant partials. `tone`
  # skips the lowest partials (0: none, 1: the first, 2: the first three); it
  # decides which partials get built, so those instruments declare it with
  # `exact_parameters`.
  def pluck(note, bandwidths)
    frequency = pch(note.pitch)
    envelope = linseg(0, 0.05, 1, note.sounding - 0.05, 0, note.duration - note.sounding, 0)
    excitation = noise(note.amplitude)
    partials = [1, 2, 1.1, 4, 5, 4.5, 6, 7].each_with_index.map do |divisor, index|
      reson(excitation / divisor, frequency * (index + 1), bandwidths[index])
    end

    mix = partials.drop([0, 1, 3].fetch(note.tone)).reduce(:+)
    mix = reson(mix, note.formant, 100) if note.formant
    sound = balance(mix, oscil(note.amplitude / 5, frequency, SINE)) * envelope
    finish(note, sound, pan_line(note.pan, note.sounding))
  end

  # Instruments 5 and 6 share this envelope.
  def swell(note)
    peak = note.amplitude / 4
    linseg(0, note.sounding * 0.4, peak, note.sounding * 0.4, peak, note.sounding * 0.2, 0,
      note.duration - note.sounding, 0)
  end
end

# Instrument 1
class Tremolando < Csound::Instrument
  include Helpers
  parameters :amplitude, :pitches, :pan, :tremolo, :waveform, :formants

  ENVELOPE = Csound.table(2048, 5, 0.001, 600, 1, 848, 1, 600, 0.001)

  def define(note)
    low, high = note.pitches.map { |pitch| pch(pitch) }
    centre = (low + high) / 2
    tremolo = oscil(1, note.tremolo / 2, ENVELOPE, 0.5, rate: :control)
    tremolo2 = oscil(1, note.tremolo / 2, ENVELOPE, rate: :control)
    envelope = oscil1(0, 1, note.duration * 2, SINE)

    sound = oscil(note.amplitude * tremolo, low, note.waveform) +
      oscil(note.amplitude * tremolo2, high, note.waveform)
    sound = reson(sound, centre, high - low, 1)
    note.formants.each { |formant| sound = reson(sound, formant, 10) }
    sound = balance(sound, oscil(note.amplitude / 4, centre, SINE)) * envelope

    out(*pan2(sound, pan_line(note.pan, note.duration)))
  end
end

# Instrument 2
class Tremolo < Csound::Instrument
  include Helpers
  parameters :amplitude, :pitch, :pan, :tremolo, :waveform, :formants

  ENVELOPE = Csound.table(2048, 5, 0.001, 60, 0.001, 800, 1, 328, 1, 800, 0.001, 60, 0.001)

  def define(note)
    frequency = pch(note.pitch)
    tremolo = oscil(1, note.tremolo, ENVELOPE, rate: :control)
    envelope = linen(note.amplitude / 4, 0.05, note.duration, 0.05)

    sound = reson(oscil(note.amplitude, frequency, note.waveform), frequency, 10, 1)
    note.formants.each { |formant| sound = reson(sound, formant, 20) }
    sound = balance(sound, oscil(tremolo, frequency, SINE)) * envelope

    out(*pan2(sound, pan_line(note.pan, note.duration)))
  end
end

# Instrument 3: pizzicato with noise
class NoisyPizz < Csound::Instrument
  include Helpers
  parameters :sounding, :amplitude, :pitch, :pan, reverb: nil, formant: nil
  exact_parameters tone: 0

  def define(note)
    band = linseg(10, note.sounding, 0, note.duration - note.sounding, 0)
    pluck(note, [band, band, band, band, 0.00001, 0.00001, 0.00001, 0.00001])
  end
end

# Instrument 4: pizzicato
class Pizz < Csound::Instrument
  include Helpers
  parameters :sounding, :amplitude, :pitch, :pan, reverb: nil, formant: nil
  exact_parameters tone: 0

  def define(note)
    pluck(note, [0.1, 0.00001, 0.00001, 0.00001, 0.00001, 0.00001, 10, 100])
  end
end

# Instrument 5
class Strings < Csound::Instrument
  include Helpers
  parameters :sounding, :amplitude, :pitch, :pan, :harmonics, reverb: nil

  def define(note)
    frequency = pch(note.pitch)
    s = note.sounding
    band = expseg(10, s * 0.2, frequency * 4, s * 0.4, frequency * 4, s * 0.2, frequency, s * 0.2, 10,
      note.duration - s, 0.00001)

    source = buzz(0.4, frequency, note.harmonics, SINE)
    mix = [110, 880, 440, 220].map { |centre| reson(source, centre, band) }.reduce(:+)
    sound = balance(mix, source) * swell(note)
    finish(note, sound, pan_line(note.pan, s))
  end
end

# Instrument 6
class Other < Csound::Instrument
  include Helpers
  parameters :sounding, :amplitude, :pitch, :pan, :harmonics, :formants, reverb: nil

  def define(note)
    source = buzz(0.4, pch(note.pitch), note.harmonics, SINE)
    mix = note.formants.map { |formant| reson(source, formant, 10) }.reduce(:+)
    sound = balance(mix, source) * swell(note)
    finish(note, sound, pan_line(note.pan, note.sounding))
  end
end

# Instrument 7
class HarshBuzz < Csound::Instrument
  include Helpers
  parameters :sounding, :amplitude, :pitch, :pan, reverb: nil

  WAVE = Csound.table(4096, 5, 0.005, 66, 24, 2000, 4, 1700, 3.8, 330, 0.001)
  ENVELOPE = Csound.table(256, 5, 0.005, 2, 10, 26, 2, 128, 2.5, 100, 0.005)

  def define(note)
    envelope = oscil1(0, 1, note.sounding, ENVELOPE)
    sound = oscil(note.amplitude * envelope, pch(note.pitch), WAVE)
    finish(note, sound / 3, pan_line(note.pan, note.sounding), reverb_source: sound)
  end
end

# Instrument 8
class Buzzy < Csound::Instrument
  include Helpers
  parameters :sounding, :amplitude, :pitch, :pan, reverb: nil

  def define(note)
    s = note.sounding
    band = expseg(900, s * 0.4, 30_000, s * 0.3, 5000, s * 0.3, 0.0001, note.duration - s, 0.0001)
    pulses = mpulse(note.amplitude, 1 / pch(note.pitch))
    sound = balance(reson(pulses, 22_050, band), pulses / 4)
    finish(note, sound, pan_line(note.pan, s))
  end
end

# Like Csound's `<`: the value at time `at` on straight lines between
# `time => value` points.
def ramp(at, points)
  points = points.sort
  (t0, v0), (t1, v1) = points.each_cons(2).find { |_, (time, _)| at <= time } || points.last(2)
  v0 + (v1 - v0) * (at - t0) / (t1 - t0)
end

# The score passes the waveform tables to instruments.
include Helpers

Csound.score(sample_rate: 44_100, ksmps: 10, channels: 2) do
  section do
    note(NoisyPizz, at: 0, duration: 4.4, sounding: 2.2, amplitude: 0.46, pitch: 5.00, pan: 0.6, tone: 2, reverb: [1, 0], formant: 1000)
    note(NoisyPizz, at: 4, duration: 4.4, sounding: 2.2, amplitude: 0.46, pitch: 5.00, pan: 0.4, tone: 2, reverb: [0, 1], formant: 1000)
    note(Pizz, at: 2, duration: 4, sounding: 2.3, amplitude: 0.47, pitch: 5.00, pan: 0.5, reverb: [0.5, 0.5], formant: 400)
    note(Pizz, at: 6, duration: 4, sounding: 2.3, amplitude: 0.47, pitch: 5.00, pan: 0.5, reverb: [0.5, 0.5], formant: 400)

    note(Tremolando, at: 4.75, duration: 1.7, amplitude: 0.4, pitches: [8.06, 8.11], pan: 1, tremolo: 14, waveform: SAWTOOTH, formants: [1300, 3000, 5000, 6500])
    note(Tremolo, at: 5.25, duration: 1, amplitude: 0.4, pitch: 9.05, pan: [0.5, 1], tremolo: 14, waveform: BUZZ, formants: [2000, 3000, 4500, 10_000])
    note(Tremolo, at: 5.6, duration: 1, amplitude: 0.65, pitch: 7.10, pan: [0.5, 0], tremolo: 13, waveform: BUZZ, formants: [100, 200, 400, 700])
    note(Tremolo, at: 5.95, duration: 1, amplitude: 0.7, pitch: 8.04, pan: [1, 0.5], tremolo: 17, waveform: BUZZ, formants: [4000, 5000, 6500, 7000])

    note(HarshBuzz, at: 7.3, duration: 2.7, sounding: 0.8, amplitude: 0.3, pitch: 5.00, pan: [1, 0.5], reverb: [0.5, 1])
    note(Buzzy, at: 5.55, duration: 1.3, sounding: 0.7, amplitude: 0.4, pitch: 6.03, pan: 0.8)
    note(Buzzy, at: 5.75, duration: 1.3, sounding: 0.6, amplitude: 0.4, pitch: 6.09, pan: 0.8)
    note(Buzzy, at: 5.95, duration: 1.3, sounding: 0.5, amplitude: 0.55, pitch: 6.08, pan: 0.8)
    note(Buzzy, at: 6.15, duration: 1.3, sounding: 0.7, amplitude: 0.55, pitch: 7.02, pan: 0.2)
    note(Buzzy, at: 6.30, duration: 1.3, sounding: 0.7, amplitude: 0.7, pitch: 7.01, pan: 0.2)
    note(Buzzy, at: 6.55, duration: 1.3, sounding: 1.2, amplitude: 0.7, pitch: 8.07, pan: 0.2)

    # trem
    note(Tremolando, at: 7.5, duration: 6.5, amplitude: 0.05, pitches: [8.01, 8.02], pan: 0, tremolo: 12, waveform: SINE, formants: [1300, 3000, 5000, 6500])
    note(Tremolando, at: 11, duration: 4, amplitude: 0.3, pitches: [8.01, 8.02], pan: [0, 0.3], tremolo: 13.1, waveform: SQUARE, formants: [4000, 7500, 9000, 22_050])
    note(Tremolando, at: 12.5, duration: 4, amplitude: 0.3, pitches: [7.08, 8.07], pan: [0.8, 0.5], tremolo: 14, waveform: SAWTOOTH, formants: [100, 4000, 5000, 6000])
    note(Tremolo, at: 12.9, duration: 0.55, amplitude: 0.8, pitch: 7.03, pan: 1, tremolo: 14, waveform: SQUARE, formants: [4000, 7500, 9000, 22_050])
    note(Tremolo, at: 13.3, duration: 0.5, amplitude: 0.4, pitch: 9.09, pan: 0, tremolo: 16, waveform: SQUARE, formants: [4000, 7500, 9000, 22_050])

    note(Pizz, at: 14, duration: 3.1, sounding: 1.1, amplitude: 0.3, pitch: 8.00, pan: 0.5, reverb: [0.5, 0.5])
    note(NoisyPizz, at: 14.4, duration: 6, sounding: 3.6, amplitude: 0.35, pitch: 8.00, pan: [1, 0], tone: 2, reverb: [0, 1], formant: 800)

    # opening
    note(NoisyPizz, at: 15, duration: 3.6, sounding: 2.1, amplitude: 0.45, pitch: 5.00, pan: 0.4, tone: 2, reverb: [0, 1])
    note(Pizz, at: 17, duration: 3, sounding: 2.1, amplitude: 0.35, pitch: 5.00, pan: [0.5, 0.6], reverb: [0, 0])
    note(Buzzy, at: 17, duration: 2.5, sounding: 1.5, amplitude: 0.25, pitch: 5.00, pan: [0.8, 1], reverb: [0.5, 0.5])

    # pizz.
    note(Pizz, at: 17.5, duration: 1.1, sounding: 0.6, amplitude: 0.4, pitch: 6.11, pan: 0.3, reverb: [0, 0])
    note(Pizz, at: 17.77, duration: 1.1, sounding: 0.6, amplitude: 0.5, pitch: 7.04, pan: [0.4, 0.6], reverb: [0, 0])
    note(NoisyPizz, at: 18.1, duration: 3, sounding: 1.4, amplitude: 0.25, pitch: 9.10, pan: 0.7, tone: 2, reverb: [0, 1], formant: 1200)
    note(NoisyPizz, at: 19, duration: 3, sounding: 1, amplitude: 0.22, pitch: 8.05, pan: 0.9, tone: 1, reverb: [0, 1], formant: 1500)
    note(NoisyPizz, at: 19, duration: 3, sounding: 1, amplitude: 0.22, pitch: 7.06, pan: 0.1, tone: 1, reverb: [0, 1], formant: 800)
    note(Other, at: 19, duration: 1.7, sounding: 0, amplitude: 0.55, pitch: 6.00, pan: 0, harmonics: 20, formants: [600, 1000, 3000, 3240])

    # arco
    note(Strings, at: 19.85, duration: 1.9, sounding: 0.6, amplitude: 0.5, pitch: 6.01, pan: [0.6, 0.5], harmonics: 20, reverb: [0.5, 0.5])
    note(Strings, at: 20.2, duration: 1.9, sounding: 0.5, amplitude: 0.55, pitch: 5.08, pan: [0.7, 0.8], harmonics: 20, reverb: [0.5, 0.5])
    note(Strings, at: 20.4, duration: 2.1, sounding: 0.7, amplitude: 0.55, pitch: 6.07, pan: 1, harmonics: 20, reverb: [0.5, 0.5])
    note(Strings, at: 21.5, duration: 3.6, sounding: 1.7, amplitude: 0.2, pitch: 6.07, pan: [0.8, 0.1], harmonics: 20, reverb: [0.5, 0.5])
    note(Strings, at: 21.5, duration: 3.6, sounding: 1.7, amplitude: 0.2, pitch: 7.06, pan: [0.7, 0.2], harmonics: 20, reverb: [0.5, 0.5])
    note(Strings, at: 21.5, duration: 3.6, sounding: 1.7, amplitude: 0.2, pitch: 8.02, pan: [0.6, 0.3], harmonics: 20, reverb: [0.5, 0.5])
    note(Other, at: 20.8, duration: 2.3, sounding: 1.2, amplitude: 0.2, pitch: 6.07, pan: [0.3, 0.6], harmonics: 20, reverb: [0.5, 0.5], formants: [600, 1000, 3000, 3240])
    note(Other, at: 20.8, duration: 2.3, sounding: 1.2, amplitude: 0.2, pitch: 7.06, pan: [0.2, 0.7], harmonics: 20, reverb: [0.5, 0.5], formants: [600, 1000, 3000, 3240])
    note(Other, at: 20.8, duration: 2.3, sounding: 1.2, amplitude: 0.2, pitch: 8.02, pan: [0.1, 0.8], harmonics: 20, reverb: [0.5, 0.5], formants: [600, 1000, 3000, 3240])
    note(Pizz, at: 22.7, duration: 0.9, sounding: 0.4, amplitude: 0.3, pitch: 6.07, pan: 0.1, reverb: [1, 1])
    note(Pizz, at: 22.7, duration: 0.9, sounding: 0.4, amplitude: 0.25, pitch: 7.06, pan: 0.5, reverb: [0.5, 0.5])
    note(Pizz, at: 22.7, duration: 0.9, sounding: 0.4, amplitude: 0.2, pitch: 8.02, pan: 0.9, reverb: [0, 0])
    note(Other, at: 22.6, duration: 3.1, sounding: 3, amplitude: 0.5, pitch: 6.07, pan: [0.1, 0.5], harmonics: 18, formants: [100, 300, 500, 3000])
    note(Other, at: 22.6, duration: 3.1, sounding: 3, amplitude: 0.4, pitch: 7.06, pan: 0.5, harmonics: 18, formants: [100, 300, 500, 3000])
    note(Other, at: 22.6, duration: 3.1, sounding: 3, amplitude: 0.3, pitch: 8.02, pan: [0.9, 0.5], harmonics: 18, formants: [100, 300, 500, 3000])

    note(Tremolando, at: 23.1, duration: 4, amplitude: 0.3, pitches: [9.05, 9.10], pan: 0.5, tremolo: 14, waveform: SAWTOOTH, formants: [13_000, 14_000, 15_000, 22_050])
    note(Tremolo, at: 23.25, duration: 1, amplitude: 0.5, pitch: 8.11, pan: 0.5, tremolo: 14, waveform: SAWTOOTH, formants: [5000, 7000, 9000, 11_000])
    note(Tremolo, at: 23.7, duration: 1.8, amplitude: 0.4, pitch: 9.09, pan: 0.5, tremolo: 18, waveform: BUZZ, formants: [0, 500, 2000, 3000])
    note(Tremolo, at: 24, duration: 1.5, amplitude: 0.3, pitch: 10.04, pan: 0.5, tremolo: 18, waveform: SAWTOOTH, formants: [5000, 7000, 9000, 11_000])
    note(Tremolo, at: 24.7, duration: 1.1, amplitude: 0.6, pitch: 7.03, pan: 0.5, tremolo: 18, waveform: SQUARE, formants: [0, 500, 2000, 3000])

    # opening
    note(NoisyPizz, at: 26, duration: 3.5, sounding: 1.5, amplitude: 0.4, pitch: 5.00, pan: 0.6, tone: 2, reverb: [1, 0], formant: 1400)
    note(Strings, at: 26.5, duration: 6.1, sounding: 1, amplitude: 0.4, pitch: 5.00, pan: 0.5, harmonics: 25, reverb: [0.5, 0.5])
    note(Other, at: 27, duration: 6, sounding: 2, amplitude: 0.8, pitch: 6.01, pan: [0, 1], harmonics: 24, reverb: [0, 1], formants: [400, 2300, 5000, 7000])
    note(Pizz, at: 27.7, duration: 3, sounding: 0.5, amplitude: 0.4, pitch: 9.05, pan: [1, 0.8], tone: 2, reverb: [0.9, 0.7])
    note(Pizz, at: 28, duration: 3, sounding: 0.5, amplitude: 0.3, pitch: 10.02, pan: [1, 0.8], tone: 2, reverb: [0.9, 0.7])
    note(Pizz, at: 28.2, duration: 3, sounding: 0.5, amplitude: 0.2, pitch: 9.06, pan: [1, 0.8], tone: 2, reverb: [0.9, 0.7])
    note(Pizz, at: 28.4, duration: 2, sounding: 0.4, amplitude: 0.2, pitch: 10.07, pan: [0, 0.2], tone: 1, reverb: [0.1, 0.3])
    note(Pizz, at: 28.5, duration: 2, sounding: 0.4, amplitude: 0.4, pitch: 9.10, pan: [0.9, 0.7], tone: 1, reverb: [0.8, 0.6])
    note(Pizz, at: 28.6, duration: 2, sounding: 0.4, amplitude: 0.4, pitch: 8.11, pan: [0.9, 0.7], tone: 1, reverb: [0.8, 0.6])
    note(Pizz, at: 28.7, duration: 1.9, sounding: 0.4, amplitude: 0.3, pitch: 10.03, pan: [0, 0.2], reverb: [0.1, 0.3])
    note(Pizz, at: 28.8, duration: 1.8, sounding: 0.4, amplitude: 0.4, pitch: 8.04, pan: [0, 0.2], reverb: [0.1, 0.3])
    note(Pizz, at: 28.9, duration: 1.7, sounding: 0.4, amplitude: 0.4, pitch: 9.09, pan: [0.9, 0.7], tone: 2, reverb: [0.8, 0.6])
    note(Pizz, at: 29, duration: 1.6, sounding: 0.4, amplitude: 0.4, pitch: 10.08, pan: [0.9, 0.7], reverb: [0.8, 0.6])

    note(Other, at: 29.6, duration: 5, sounding: 1.2, amplitude: 0.57, pitch: 5.04, pan: 0.4, harmonics: 18, reverb: [0.4, 0], formants: [200, 600, 1400, 3000])
    note(Other, at: 29.6, duration: 5, sounding: 1.2, amplitude: 0.52, pitch: 6.00, pan: 0.3, harmonics: 17, reverb: [0.3, 0], formants: [200, 600, 1400, 3000])
    note(Other, at: 29.6, duration: 5, sounding: 1.2, amplitude: 0.52, pitch: 6.05, pan: 0.2, harmonics: 16, reverb: [0.2, 0], formants: [200, 600, 1400, 3000])
    note(Other, at: 30.5, duration: 8, sounding: 1.9, amplitude: 0.01, pitch: 9.08, pan: 1, harmonics: 21, reverb: [1, 0.5], formants: [700, 1000, 2000, 3500])
    note(Other, at: 30.5, duration: 8, sounding: 1.9, amplitude: 0.01, pitch: 8.09, pan: 1, harmonics: 22, reverb: [1, 0.5], formants: [700, 1000, 2000, 3500])
    note(Other, at: 30.5, duration: 8, sounding: 1.9, amplitude: 0.01, pitch: 7.01, pan: 1, harmonics: 24, reverb: [1, 0.5], formants: [700, 1000, 2000, 3500])
    note(Other, at: 32.1, duration: 8, sounding: 3, amplitude: 0.03, pitch: 9.07, pan: 0, harmonics: 31, reverb: [0, 0.5], formants: [400, 2000, 5000, 7000])
    note(Other, at: 32.1, duration: 8, sounding: 3, amplitude: 0.03, pitch: 8.10, pan: 0, harmonics: 32, reverb: [0, 0.5], formants: [400, 2000, 5000, 7000])
    note(Other, at: 32.1, duration: 8, sounding: 3, amplitude: 0.03, pitch: 7.11, pan: 0, harmonics: 34, reverb: [0, 0.5], formants: [400, 2000, 5000, 7000])
    note(Other, at: 33.8, duration: 3, sounding: 1.9, amplitude: 0.2, pitch: 10.02, pan: [0.5, 1], harmonics: 28, reverb: [1, 1], formants: [0, 5000, 6500, 8000])
    note(Other, at: 34.4, duration: 4, sounding: 1, amplitude: 0.2, pitch: 10.02, pan: [0.5, 0.3], harmonics: 20, reverb: [0.2, 0], formants: [0, 1000, 1500, 2000])
    note(Buzzy, at: 35.5, duration: 4, sounding: 2.7, amplitude: 0.08, pitch: 5.06, pan: [0.7, 0.9], reverb: [0.8, 1])
    note(Buzzy, at: 35.5, duration: 4, sounding: 2.7, amplitude: 0.05, pitch: 8.03, pan: [0.3, 0.5], reverb: [0.4, 0.6])
    note(Buzzy, at: 35.5, duration: 4, sounding: 2.7, amplitude: 0.04, pitch: 10.02, pan: [0.4, 0.2], reverb: [0.2, 0])
    note(HarshBuzz, at: 37.05, duration: 4, sounding: 1, amplitude: 0.07, pitch: 5.06, pan: [0.3, 0.1], reverb: [0.2, 0])
    note(HarshBuzz, at: 37.05, duration: 4, sounding: 1, amplitude: 0.04, pitch: 8.03, pan: [0.7, 0.5], reverb: [0.6, 0.4])
    note(HarshBuzz, at: 37.05, duration: 4, sounding: 1, amplitude: 0.03, pitch: 10.02, pan: [0.6, 0.8], reverb: [0.8, 1])
    note(Pizz, at: 37, duration: 1.5, sounding: 0.5, amplitude: 0.21, pitch: 5.06, pan: [0.5, 1], reverb: [0.6, 1])
    note(Pizz, at: 37, duration: 1.7, sounding: 0.5, amplitude: 0.16, pitch: 8.03, pan: [0.5, 1], reverb: [0.6, 1])
    note(Pizz, at: 37, duration: 2, sounding: 0.5, amplitude: 0.14, pitch: 10.02, pan: [0.5, 1], reverb: [0.6, 1])

    # short
    note(Pizz, at: 37.4, duration: 1, sounding: 0.4, amplitude: 0.2, pitch: 10.02, pan: 0, tone: 1, reverb: [0.5, 0.5], formant: 2000)
    note(Pizz, at: 37.9, duration: 2, sounding: 0.4, amplitude: 0.2, pitch: 8.09, pan: 0.2, tone: 2, reverb: [0.5, 0.5], formant: 9000)
    note(Pizz, at: 38.4, duration: 3, sounding: 0.4, amplitude: 0.2, pitch: 6.10, pan: 0.4, tone: 2, reverb: [0.5, 0.5], formant: 10_000)
    note(Pizz, at: 38.9, duration: 4, sounding: 0.4, amplitude: 0.2, pitch: 8.03, pan: 0.6, tone: 1, reverb: [0.5, 0.5], formant: 3000)
    note(Pizz, at: 39.4, duration: 5, sounding: 0.4, amplitude: 0.2, pitch: 7.06, pan: 0.8, reverb: [0.5, 0.5], formant: 6000)
    note(Pizz, at: 39.9, duration: 4, sounding: 3, amplitude: 0.15, pitch: 9.07, pan: 1, reverb: [0.5, 0.5], formant: 7000)
    note(Pizz, at: 42, duration: 1.1, sounding: 0.6, amplitude: 0.3, pitch: 9.07, pan: 0, reverb: [0, 0], formant: 0)
    note(Pizz, at: 42, duration: 1.1, sounding: 0.6, amplitude: 0.3, pitch: 5.11, pan: 0, tone: 2, reverb: [0, 0], formant: 0)
    note(Strings, at: 41.5, duration: 10, sounding: 6, amplitude: 0.01, pitch: 9.07, pan: [0, 0.5], harmonics: 20, reverb: [0, 0.4])
    note(Strings, at: 41.5, duration: 10, sounding: 6, amplitude: 0.05, pitch: 5.11, pan: [0, 0.5], harmonics: 20, reverb: [0, 0.4])
    note(Strings, at: 43.5, duration: 4, sounding: 2, amplitude: 0.2, pitch: 7.00, pan: 1, harmonics: 22, reverb: [0.9, 0.6])
    note(Strings, at: 45, duration: 4, sounding: 1, amplitude: 0.2, pitch: 6.01, pan: 1, harmonics: 22, reverb: [0.9, 0.6])
    note(Strings, at: 45.7, duration: 4, sounding: 1.8, amplitude: 0.2, pitch: 5.04, pan: 1, harmonics: 22, reverb: [0.9, 0.6])
    note(Strings, at: 46.6, duration: 4.1, sounding: 4, amplitude: 0.15, pitch: 5.05, pan: 0.5, harmonics: 30)
    note(Strings, at: 46.6, duration: 4.1, sounding: 4, amplitude: 0.15, pitch: 6.08, pan: 0.5, harmonics: 30)

    # A scatter whose amplitude, pans, and formants move (the CSD's `<`) from
    # the first note to the last. Each note starts 0.1 seconds after the
    # previous one (the CSD's `^+.1`).
    at = 44.8
    [6.05, 7.08, 9.04, 7.03, 11.07, 10.02, 9.11, 6.10, 8.06, 10.09, 8.01].each do |pitch|
      pan = ramp(at, 44.8 => 0, 45.9 => 1)
      formants = [3000, 4000, 5000, 6000].map { |formant| ramp(at, 44.8 => formant, 45.9 => formant / 10) }
      note(Other, at:, duration: 0.5, sounding: 0.3, amplitude: ramp(at, 44.8 => 0.07, 45.9 => 0.01), pitch:, pan:,
        harmonics: 35, reverb: [pan, 1 - pan], formants:)
      at += 0.1
    end
    note(Other, at:, duration: 0.5, sounding: 0.3, amplitude: 0.01, pitch: 11.00, pan: 1, harmonics: 35, reverb: [1, 0], formants: [300, 400, 500, 600])
    note(Buzzy, at: 46.2, duration: 3, sounding: 1.5, amplitude: 0.08, pitch: 5.09, pan: 1, reverb: [1, 1])

    # opening
    note(NoisyPizz, at: 50.1, duration: 3, sounding: 1.2, amplitude: 0.15, pitch: 5.00, pan: 0.6, tone: 2, reverb: [1, 0], formant: 300)
    note(NoisyPizz, at: 52.76, duration: 3, sounding: 1.2, amplitude: 0.25, pitch: 5.01, pan: 0.4, tone: 2, reverb: [0, 1], formant: 3000)
    note(Pizz, at: 51.1, duration: 3, sounding: 1.3, amplitude: 0.2, pitch: 5.00, pan: 0.5, reverb: [0.5, 0.5], formant: 2000)
    note(Pizz, at: 53.5, duration: 3, sounding: 1.3, amplitude: 0.3, pitch: 5.08, pan: 0.5, reverb: [0.5, 0.5], formant: 7000)

    # The scatter again, moving right to left. In the CSD the harmonics column
    # ramps (`<`) with no final value, which Csound plays as 0 after the first
    # note.
    at = 53.1
    [[6.05, 0.2], [7.08, 0.2], [9.04, 0.2], [7.03, 0.3], [11.07, 0.3], [10.02, 0.3],
     [9.11, 0.4], [6.10, 0.5], [8.06, 0.4], [10.09, 0.4], [8.01, 0.5], [11.00, 0.5]].each_with_index do |(pitch, amplitude), index|
      pan = ramp(at, 53.1 => 1, 54.2 => 0)
      note(Other, at:, duration: index == 11 ? 4 : 0.5, sounding: 0.3, amplitude:, pitch:, pan:,
        harmonics: index.zero? ? 35 : 0, reverb: [pan, 1 - pan], formants: [3000, 4000, 5000, 6000])
      at += 0.1
    end
    note(Tremolo, at: 55, duration: 2, amplitude: 0.3, pitch: 11.00, pan: 1, tremolo: 14, waveform: SQUARE, formants: [800, 1000, 2000, 3000])
    note(Pizz, at: 56.95, duration: 3, sounding: 0.7, amplitude: 0.3, pitch: 10.00, pan: 0, tone: 1, reverb: [0, 0])
  end

  section do
    note(Other, at: 0, duration: 1.8, sounding: 1.6, amplitude: 0.3, pitch: 9.00, pan: [0.5, 0.6], harmonics: 20, reverb: [0.5, 0.5], formants: [0, 100, 200, 250])
    note(Other, at: 2.1, duration: 1.6, sounding: 1.4, amplitude: 0.25, pitch: 9.08, pan: 0.5, harmonics: 20, reverb: [0.5, 0.5], formants: [100, 300, 500, 700])
    note(Other, at: 2.5, duration: 1.7, sounding: 1.4, amplitude: 0.25, pitch: 8.09, pan: 0.5, harmonics: 20, reverb: [0.5, 0.5], formants: [100, 300, 500, 700])
    note(Other, at: 2.8, duration: 2.6, sounding: 2.4, amplitude: 0.2, pitch: 10.10, pan: 0.5, harmonics: 20, reverb: [0.5, 0.5], formants: [0, 100, 200, 300])
    note(Tremolo, at: 0.9, duration: 2, amplitude: 0.1, pitch: 9.00, pan: [0.2, 0], tremolo: 16, waveform: SAWTOOTH, formants: [200, 300, 500, 700])
    note(Pizz, at: 1.5, duration: 3, sounding: 2.7, amplitude: 0.1, pitch: 8.05, pan: [0.7, 0.8], tone: 1, reverb: [0.8, 0.9], formant: 0)
    note(NoisyPizz, at: 2.3, duration: 3, sounding: 2.6, amplitude: 0.2, pitch: 8.01, pan: 0, reverb: [0, 0], formant: 20)

    [9.04, 9.11, 8.03].each do |pitch|
      note(NoisyPizz, at: 4.2, duration: 1.8, sounding: 1.4, amplitude: 0.15, pitch:, pan: 0.5, tone: 1, reverb: [0.5, 0.5], formant: 5000)
    end
    [9.04, 9.11, 8.03].each do |pitch|
      note(NoisyPizz, at: 5, duration: 3, sounding: 2.5, amplitude: 0.04, pitch:, pan: 0, tone: 2, reverb: [0, 0], formant: 100)
    end

    note(Pizz, at: 5.45, duration: 1.3, sounding: 0.6, amplitude: 0.2, pitch: 6.09, pan: 1, formant: 100)
    note(Pizz, at: 5.62, duration: 1.3, sounding: 0.5, amplitude: 0.35, pitch: 6.08, pan: 1, formant: 100)
    note(Pizz, at: 5.79, duration: 1.3, sounding: 0.7, amplitude: 0.35, pitch: 7.02, pan: 1, formant: 100)
    note(Pizz, at: 5.96, duration: 1.3, sounding: 0.7, amplitude: 0.4, pitch: 7.01, pan: 1, formant: 100)
    note(NoisyPizz, at: 6.15, duration: 2, sounding: 1.7, amplitude: 0.3, pitch: 8.07, pan: 1, reverb: [1, 0], formant: 700)

    # A run that speeds up as it climbs, growing louder and moving left. Each
    # gap is the time from one note to the next (the CSD's `^+`).
    at = 6.75
    pitches = [5.06, 5.07, 5.11, 5.10, 5.02, 5.03, 6.00, 6.05, 6.04, 6.01, 6.09, 6.08,
      7.03, 7.02, 7.10, 7.11, 7.07, 7.06, 8.08, 8.09, 8.01, 8.04, 8.05, 9.00]
    gaps = [0.1] * 17 + [0.08, 0.07, 0.06, 0.05, 0.04, 0.03]
    pitches.zip(gaps) do |pitch, gap|
      pan = [ramp(at, 6.75 => 1, 8.78 => 0.1), ramp(at, 6.75 => 0.9, 8.78 => 0)]
      note(Buzzy, at:, duration: 0.7, sounding: 0.5, amplitude: ramp(at, 6.75 => 0.1, 8.45 => 0.3, 8.78 => 0.5),
        pitch:, pan:, reverb: pan)
      at += gap if gap
    end

    note(NoisyPizz, at: 7.8, duration: 5.3, sounding: 5, amplitude: 0.1, pitch: 5.00, pan: [0.6, 1], tone: 2, reverb: [0.8, 0.5], formant: 100)
    note(NoisyPizz, at: 8.5, duration: 3, sounding: 2.8, amplitude: 0.1, pitch: 9.04, pan: 0.4, reverb: [0.4, 0], formant: 700)
    note(NoisyPizz, at: 8.9, duration: 5.3, sounding: 4.8, amplitude: 0.3, pitch: 10.05, pan: [0.6, 0.7], tone: 1, reverb: [0.7, 1], formant: 0)
    note(NoisyPizz, at: 9.3, duration: 3, sounding: 2.8, amplitude: 0.2, pitch: 8.03, pan: [0.2, 0.3], reverb: [0.2, 0.1], formant: 700)
    [
      [10.7, 5.2, 4.8, 0.1, 11.02], [11, 5, 4.5, 0.2, 9.10], [11.5, 4.4, 4.2, 0.1, 11.11],
      [11.9, 4.1, 3.9, 0.2, 9.07], [12.2, 4, 3.8, 0.15, 10.06]
    ].each do |at, duration, sounding, amplitude, pitch|
      pan = [ramp(at, 10.7 => 0.6, 12.2 => 0.4), ramp(at, 10.7 => 0.7, 12.2 => 0.3)]
      reverb = [ramp(at, 10.7 => 0.7, 12.2 => 0.3), ramp(at, 10.7 => 1, 12.2 => 0)]
      note(NoisyPizz, at:, duration:, sounding:, amplitude:, pitch:, pan:, tone: 1, reverb:,
        formant: ramp(at, 10.7 => 0, 12.2 => 2000))
    end
  end
end.run
