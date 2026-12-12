require_relative "../lib/csound"

# A filtered sawtooth that slides from one frequency to another.
class Glide < Csound::Instrument
  parameters :from, :to, amplitude: 0.08

  def define(note)
    envelope = linseg(0, 0.05, note.amplitude, note.duration - 0.25, note.amplitude, 0.2, 0, rate: :audio)
    frequency = expseg(note.from, note.duration, note.to)
    saw = opcode(:vco2, 1, frequency)
    out_all opcode(:moogladder, saw, frequency * 6, 0.5) * envelope
  end
end

Glide.play(from: 97, to: 141, duration: 3)
sleep 0.8
Glide.play(from: 333, to: 251, duration: 2.4)
sleep 0.6
Glide.play(from: 1200, to: 455, duration: 1.4, amplitude: 0.05)
sleep 1.8
Glide.play(from: 72, to: 68.5, duration: 2.5, amplitude: 0.1)
Glide.play(from: 609, to: 643, duration: 2.5, amplitude: 0.04)
sleep 2.4
3.times do
  Glide.play(from: 1400, to: 10, duration: 0.2, amplitude: 0.07)
  sleep 0.1
end
sleep 0.2
