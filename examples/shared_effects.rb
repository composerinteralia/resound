# The same off-scale phrase dry, with stereo echoes, and in a huge reverb.
#
#   ruby examples/shared_effects.rb            # plays through your audio device
#   ruby examples/shared_effects.rb --render   # renders shared_effects.wav
#
require_relative "../lib/csound"

REVERB = Csound::Bus.new(:reverb)
ECHO = Csound::Bus.new(:echo)

# Plays dry; subclasses also send to an effect bus.
class DryNote < Csound::Instrument
  parameters :frequency, :amplitude

  def define(note)
    envelope = linen(note.amplitude, 0.008, note.duration, 0.04, rate: :audio)
    sound = opcode(:poscil, envelope * 0.55, note.frequency) +
      opcode(:poscil, envelope * 0.28, note.frequency * 2) +
      opcode(:poscil, envelope * 0.17, note.frequency * 4)
    send_to bus, sound if bus
    out sound * dry_level, sound * dry_level
  end

  def bus = nil
  def dry_level = 1
end

class EchoNote < DryNote
  def bus = ECHO
  def dry_level = 0.65
end

class ReverbNote < DryNote
  def bus = REVERB
  def dry_level = 0.25
end

class Reverb < Csound::Instrument
  def define(_note)
    sound = receive_from(REVERB)
    left, right = opcode(:reverbsc, sound, sound, 0.92, 7_000, outputs: 2)
    out left * 2, right * 2
  end
end

class Delay < Csound::Instrument
  def define(_note)
    sound = receive_from(ECHO)
    drift = opcode(:lfo, 0.003, 0.6, rate: :control)
    opcode(:delayr, 1)
    left = opcode(:tone, opcode(:deltapi, 0.45 + drift), 1_300)
    right = opcode(:tone, opcode(:deltapi, 0.9 - drift), 550)
    # Feed the darker tap back into the line so each bounce loses highs.
    opcode(:delayw, sound + right * 0.6, outputs: 0)
    out left, right
  end
end

Csound.score(sample_rate: 44_100, ksmps: 10, channels: 2) do
  phrase = [[0, 0.11, 173], [0.23, 0.14, 317], [0.55, 0.18, 487]]
  [[DryNote, 0], [EchoNote, 1.5], [ReverbNote, 6.5]].each do |instrument, start|
    phrase.each do |offset, duration, frequency|
      note(instrument, at: start + offset, duration:, frequency:, amplitude: 0.22)
    end
  end

  # These effect notes run past the source notes to let the tails ring out.
  note(Reverb, at: 0, duration: 12.23)
  note(Delay, at: 0, duration: 11.23)
end.run
