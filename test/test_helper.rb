require "minitest/autorun"
require "csound"

# A sine tone with short fades, used throughout the tests.
class Tone < Csound::Instrument
  parameters :frequency, amplitude: 0.1

  def define(note)
    fade = min(0.005, note.duration / 2)
    envelope = linen(note.amplitude, fade, note.duration, fade, rate: :audio)
    out_all opcode(:poscil, envelope, note.frequency)
  end
end
