require "minitest/autorun"
require "csound"

# A sine tone with short fades, used throughout the tests.
TONE = Csound::Instrument.new(:tone, :frequency, amplitude: 0.1) do |note|
  fade = min(0.005, note.duration / 2)
  envelope = linen(note.amplitude, fade, note.duration, fade, rate: :audio)
  out_all opcode(:poscil, envelope, note.frequency)
end
