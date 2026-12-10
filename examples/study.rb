require_relative "../lib/csound"

# A struck, bell-like FM tone. A modulator at a non-integer `ratio` of the
# frequency gives inharmonic overtones, and the brightness fades with the
# volume.
Bell = Csound::Instrument.new(:bell, :frequency, ratio: 1.41, amplitude: 0.1) do |note|
  envelope = expseg(0.0001, 0.003, 1, note.duration - 0.003, 0.0001, rate: :audio)
  modulator = opcode(:poscil, envelope * note.frequency * note.ratio * 3, note.frequency * note.ratio)
  out_all opcode(:poscil, envelope * note.amplitude, note.frequency + modulator)
end
score = Csound::Score.new

score.note(Bell, at: 0, duration: 4, frequency: 187, amplitude: 0.12)
score.note(Bell, at: 0.7, duration: 3, frequency: 421.3, ratio: 2.76, amplitude: 0.06)
score.note(Bell, at: 1.1, duration: 2.5, frequency: 293.7, ratio: 1.73)
score.note(Bell, at: 1.8, duration: 0.6, frequency: 897, ratio: 3.5, amplitude: 0.04)
score.note(Bell, at: 2.1, duration: 0.6, frequency: 743, ratio: 2.5, amplitude: 0.04)
score.note(Bell, at: 3.1, duration: 3, frequency: 61.4, ratio: 1.07, amplitude: 0.15)

verbose = ARGV.include?("--verbose")
if ARGV.include?("--play")
  score.play(verbose:)
else
  puts score.render(File.expand_path("../study.wav", __dir__), verbose:)
end
