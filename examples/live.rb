require_relative "../lib/csound"

# A sine tone with short fades to avoid clicks.
Sine = Csound::Instrument.new(:sine, :frequency, amplitude: 0.1) do |note|
  fade = min(0.005, note.duration / 2)
  envelope = linen(note.amplitude, fade, note.duration, fade, rate: :audio)
  out_all opcode(:poscil, envelope, note.frequency)
end

Sine.play(frequency: 251.63, amplitude: 0.06, duration: 1.9)
sleep 0.2
Sine.play(frequency: 319.63, amplitude: 0.06, duration: 1.7)
sleep 0.2
Sine.play(frequency: 382.0, amplitude: 0.06, duration: 1.5)
sleep 2.0
Sine.play(frequency: 251.63, amplitude: 0.04, duration: 0.3)
Sine.play(frequency: 319.63, amplitude: 0.04, duration: 0.3)
Sine.play(frequency: 382.0, amplitude: 0.04, duration: 0.3)
