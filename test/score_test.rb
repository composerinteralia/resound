require "tmpdir"
require_relative "test_helper"

class ScoreTest < Minitest::Test
  def setup
    @instrument = Tone
    @score = Csound::Score.new
  end

  def test_keeps_explicit_note_parameters_and_reports_duration
    @score.note(@instrument, at: 2, duration: 0.5, frequency: 880, amplitude: 0.2)
    @score.note(@instrument, at: 0, duration: 1, frequency: 440, amplitude: 0.1)

    assert_equal [[2.0, 0.5, 880.0, 0.2], [0.0, 1.0, 440.0, 0.1]],
      @score.notes.map { |note| [note.at, note.duration, note[:frequency], note[:amplitude]] }
    assert_equal 2.5, @score.duration
  end

  def test_empty_scores_fail_before_creating_output
    Dir.mktmpdir do |directory|
      path = File.join(directory, "empty.wav")
      error = assert_raises(ArgumentError) { @score.render(path) }
      assert_match(/at least one note/, error.message)
      refute File.exist?(path)
    end
  end

  def test_rejects_invalid_note_parameters_without_adding_a_note
    invalid = [
      { at: -1 }, { duration: 0 }, { duration: -1 }, { at: Float::NAN },
      { duration: Float::INFINITY }, { frequency: "440\ni 1 0 1" },
      { amplitude: Complex(1, 1) }, { frequency: nil },
      { at: Float::MAX, duration: Float::MAX }
    ]

    invalid.each do |overrides|
      parameters = { at: 0, duration: 1, frequency: 440, amplitude: 0.1 }.merge(overrides)
      assert_raises(ArgumentError, overrides.inspect) { @score.note(@instrument, **parameters) }
    end

    assert_equal 0, @score.notes.count
  end

  def test_rejects_an_invalid_instrument
    assert_raises(ArgumentError) do
      @score.note("sine", at: 0, duration: 1, frequency: 440)
    end
  end

  def test_rejects_unknown_and_missing_parameters
    error = assert_raises(ArgumentError) { @score.note(@instrument, at: 0, duration: 1, frequency: 440, volume: 1) }
    assert_match(/volume/, error.message)
    error = assert_raises(ArgumentError) { @score.note(@instrument, at: 0, duration: 1) }
    assert_match(/frequency/, error.message)
  end

  def test_sections_start_where_the_previous_section_ends
    @score.note(@instrument, at: 1, duration: 2, frequency: 440)
    @score.section do |section|
      section.note(@instrument, at: 0.5, duration: 1, frequency: 440)
    end
    @score.note(@instrument, at: 0, duration: 1, frequency: 440)

    assert_equal [1.0, 3.5, 0.0], @score.notes.map(&:at)
  end

  def test_sections_can_use_the_score_as_their_receiver
    @score.note(@instrument, at: 1, duration: 2, frequency: 440)
    instrument = @instrument
    @score.section do
      note instrument, at: 0.5, duration: 1, frequency: 440
    end

    assert_equal [1.0, 3.5], @score.notes.map(&:at)
  end

  def test_csound_score_builds_a_score_with_itself_as_the_receiver
    score = Csound.score(sample_rate: 44_100, ksmps: 10) do
      note Tone, at: 1, duration: 2, frequency: 440
      section { note Tone, at: 0.5, duration: 1, frequency: 440 }
    end

    assert_instance_of Csound::Score, score
    assert_equal [1.0, 3.5], score.notes.map(&:at)
  end

  def test_tempo_map_converts_beats_and_note_durations_to_seconds
    score = Csound::Score.new
    score.tempo(0 => 100, 12 => 100, 18 => 40, 19 => 100)
    score.note(Tone, at: 12, duration: 6, frequency: 440)
    score.note(Tone, at: 18, duration: 1, frequency: 440)
    score.note(Tone, at: 19, duration: 1, frequency: 440)

    notes = score.notes
    assert_in_delta 7.2, notes[0].at, 1e-12
    assert_in_delta 6.3, notes[0].duration, 1e-12
    assert_in_delta 13.5, notes[1].at, 1e-12
    assert_in_delta 1.05, notes[1].duration, 1e-12
    assert_in_delta 14.55, notes[2].at, 1e-12
    assert_in_delta 0.6, notes[2].duration, 1e-12
  end

  def test_tempo_map_requires_ordered_points_starting_at_zero
    [
      { 1 => 100 }, { 0 => 100, 12 => 0 }, { 0 => 100, 12 => 90, 8 => 80 }
    ].each do |points|
      assert_raises(ArgumentError) { Csound::Score.new.tempo(points) }
    end
  end

  def test_tempo_map_and_sections_cannot_be_combined
    @score.tempo(120)
    error = assert_raises(ArgumentError) do
      @score.section { |section| section.note(@instrument, at: 0, duration: 1, frequency: 440) }
    end
    assert_match(/cannot be combined with a tempo map/, error.message)
    @score.note(@instrument, at: 0, duration: 1, frequency: 440)
    assert_equal 0, @score.notes.first.at
    assert_equal 0.5, @score.notes.first.duration
  end

  def test_notes_share_a_definition_unless_their_shape_or_exact_parameters_differ
    table = Csound.table(16_384, 10, 1)
    instrument = Class.new(Csound::Instrument) do
      parameters :pitch, reverb: nil
      exact_parameters voices: 1

      define_method(:define) do |note|
        signal = (1..note.voices).map { oscil(0.1 / note.voices, Csound.pch(note.pitch), table) }.reduce(:+)
        signal = nreverb(signal, note.duration, 0) if note.reverb
        out signal, signal
      end
    end
    note = ->(**values) { @score.note(instrument, at: 0, duration: 1, **values).notes.last }

    dry = note.(pitch: 8.09)
    assert_same dry.definition, note.(pitch: 7.00).definition
    assert_includes dry.definition.body, "cps2pch p4, 12.0"
    assert_equal [table], dry.definition.tables
    refute_includes dry.definition.body, "nreverb"

    wet = note.(pitch: 8.09, reverb: 0.3)
    assert_same wet.definition, note.(pitch: 8.00, reverb: 0.5).definition
    assert_match(/nreverb a\d+, p3, 0\.0/, wet.definition.body)
    assert_equal [8.09], wet.fields

    duet = note.(pitch: 8.09, voices: 2)
    refute_same dry.definition, duet.definition
    assert_includes duet.definition.body, "oscil 0.05, "
  end

  def test_sends_only_the_values_an_instrument_uses
    instrument = Class.new(Csound::Instrument) do
      parameters :formants, :amplitude

      def define(note)
        source = opcode(:rand, note.amplitude)
        out note.formants.first(2).map { |formant| reson(source, formant, 10) }.reduce(:+)
      end
    end
    note = @score.note(instrument, at: 0, duration: 1, formants: [100, 200, 300], amplitude: 0.5).notes.last

    assert_equal [0.5, 100.0, 200.0], note.fields
    assert_includes note.definition.body, "rand p4"
    assert_includes note.definition.body, "reson a1, p5, 10.0"
  end

  def test_named_opcodes_envelopes_waveforms_and_panned_output
    instrument = Class.new(Csound::Instrument) do
      parameters :frequency, :position

      def define(note)
        source = vco(0.1, note.frequency, waveform: :triangle)
        filtered = lowpass(bandpass(source, note.frequency, 120), 4_000)
        shaped = filtered * envelope(note.duration, attack: 0.01, decay: 0.08, sustain: 0.6, release: 0.03)
        out shaped, pan: note.position
      end
    end
    note = @score.note(instrument, at: 0, duration: 1, frequency: 440, position: 0.25).notes.last

    assert_includes note.definition.body, "vco2 0.1, p4, 12.0"
    assert_match(/butbp a\d+, p4, 120\.0/, note.definition.body)
    assert_match(/butlp a\d+, 4000\.0/, note.definition.body)
    assert_match(/linseg 0\.0, 0\.01, 1\.0, 0\.08, 0\.6, [iak]\d+, 0\.6, 0\.03, 0\.0/, note.definition.body)
    assert_match(/pan2 a\d+, p5/, note.definition.body)
    assert_match(/out a\d+, a\d+/, note.definition.body)
    assert_equal [440.0, 0.25], note.fields
  end

  def test_vco_rejects_unknown_waveform_names
    instrument = Class.new(Csound::Instrument) do
      def define(_note) = out(vco(0.1, 440, waveform: :violin))
    end

    error = assert_raises(ArgumentError) { @score.note(instrument, at: 0, duration: 1) }
    assert_match(/unknown vco waveform/, error.message)
  end

  def test_pch_converts_numeric_pitch_parameters_without_special_declarations
    instrument = Class.new(Csound::Instrument) do
      parameters :pitch

      def define(note) = out_all(poscil(0.1, pch(note.pitch)))
    end
    @score.note(instrument, at: 0, duration: 1, pitch: 8.061)
    @score.note(instrument, at: 1, duration: 1, pitch: 8.01)
    detuned, next_note = @score.notes

    assert_same detuned.definition, next_note.definition
    assert_equal [8.061], detuned.fields
    assert_equal [8.01], next_note.fields
    assert_includes detuned.definition.body, "cps2pch p4, 12.0"
  end

  def test_pch_rejects_malformed_and_unrepresentable_note_names
    instrument = Class.new(Csound::Instrument) do
      parameters :pitch

      def define(note) = out_all(poscil(0.1, pch(note.pitch)))
    end

    ["H4", "A4+10", "C9999"].each do |pitch|
      error = assert_raises(ArgumentError) { @score.note(instrument, at: 0, duration: 1, pitch:) }
      assert_includes error.message, pitch.inspect
    end
    assert_equal 0, @score.notes.count
  end

  def test_ruby_cannot_compare_values_that_are_sent_to_csound
    instrument = Class.new(Csound::Instrument) do
      parameters :pitch, :voices

      def define(note)
        out oscil(0.1, note.pitch > 9 ? 880 : 440, 0)
      end
    end

    error = assert_raises(ArgumentError) { @score.note(instrument, at: 0, duration: 1, pitch: 8, voices: 2) }
    assert_match(/note\.pitch is only known when the note plays/, error.message)
    assert_match(/declare :pitch with exact_parameters/, error.message)

    # With a number on the left, Ruby compares through Signal#coerce.
    looping = Class.new(instrument) do
      def define(note) = out((1..note.voices).sum { oscil(0.1, 440, 0) })
    end
    error = assert_raises(ArgumentError) { @score.note(looping, at: 0, duration: 1, pitch: 8, voices: 2) }
    assert_match(/note\.voices is only known when the note plays/, error.message)
  end

  def test_subclasses_inherit_parameters_and_compile_separately
    base = Class.new(Csound::Instrument) do
      parameters :frequency, amplitude: 0.1

      def define(note) = out(oscil(note.amplitude * level, note.frequency, 0))
      def level = 1
    end
    quieter = Class.new(base) do
      parameters position: 0.5

      def level = 0.5
    end

    loud = @score.note(base, at: 0, duration: 1, frequency: 440).notes.last
    quiet = @score.note(quieter, at: 0, duration: 1, frequency: 440, position: 0).notes.last
    error = assert_raises(ArgumentError) { @score.note(base, at: 0, duration: 1, frequency: 440, position: 0) }
    assert_match(/does not accept position/, error.message)
    assert_raises(ArgumentError) { @score.note(quieter, at: 0, duration: 1) }

    refute_same loud.definition, quiet.definition
    assert_match(/= p4 \* 0\.5/, quiet.definition.body)
    assert_raises(ArgumentError) { Csound::Note.build(Csound::Instrument, at: 0, duration: 1) }
  end

  def test_runner_chooses_output_and_mode_from_the_command_line
    default = Csound::Runner.new(@score, argv: [], program: "examples/piece.rb")
    assert_equal ["piece.wav", false, false], [default.output, default.render?, default.verbose?]

    rendered = Csound::Runner.new(@score, path: "named.wav", argv: ["--render", "--verbose"], program: "piece.rb")
    assert_equal ["named.wav", true, true], [rendered.output, rendered.render?, rendered.verbose?]

    overridden = Csound::Runner.new(@score, path: "named.wav", argv: ["-o", "take2.wav"], program: "piece.rb")
    assert_equal ["take2.wav", true], [overridden.output, overridden.render?]

    _, stderr = capture_subprocess_io do
      assert_raises(SystemExit) { Csound::Runner.new(@score, argv: ["--rendr"], program: "piece.rb") }
    end
    assert_match(/invalid option: --rendr/, stderr)
  end
end
