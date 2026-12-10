require_relative "../lib/csound"

# A sine tone with short fades to avoid clicks.
Sine = Csound::Instrument.new(:sine, :frequency, amplitude: 0.1) do |note|
  fade = min(0.005, note.duration / 2)
  envelope = linen(note.amplitude, fade, note.duration, fade, rate: :audio)
  out_all opcode(:poscil, envelope, note.frequency)
end
score = Csound::Score.new

score.note(Sine, at: 0, duration: 1, frequency: 440, amplitude: 0.06)
score.note(Sine, at: 1, duration: 1, frequency: 523.25, amplitude: 0.08)
score.note(Sine, at: 2, duration: 2, frequency: 659.25, amplitude: 0.10)
score.note(Sine, at: 2, duration: 2, frequency: 440, amplitude: 0.08)

verbose = ARGV.include?("--verbose")
if ARGV.include?("--play")
  score.play(verbose:)
else
  puts score.render(File.expand_path("../study.wav", __dir__), verbose:)
end
