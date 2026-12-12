require "tmpdir"
require "pathname"
require_relative "test_helper"

class RenderingTest < Minitest::Test
  class Waveform < Csound::Instrument
    parameters :frequency, table: nil, vibrato: nil

    def define(note)
      out opcode(:oscil, 0.1, note.frequency, note.table)
    end
  end

  def test_renders_note_timing_frequency_and_amplitude
    score = Csound::Score.new
    score.note(Tone, at: 0.25, duration: 0.125, frequency: 880, amplitude: 0.2)
    score.note(Tone, at: 0.05025, duration: 0.1, frequency: 440, amplitude: 0.4)

    Dir.mktmpdir do |directory|
      path = Pathname.new(directory).join("a score with spaces.wav")
      assert_equal path.to_s, score.render(path)
      rate, samples = read_wave(path)

      assert_in_delta 0.375, samples.length.fdiv(rate), 0.001
      assert silent?(samples[0...2_412]), "expected initial rest through the requested start time"
      assert_operator samples[2_414].abs, :>, 0.000001
      assert silent?(samples[7_680...11_520]), "expected rest between notes"

      first_note = samples[3_120...6_480]
      second_note = samples[12_720...17_280]
      assert_in_delta 440, frequency(first_note, rate), 15
      assert_in_delta 880, frequency(second_note, rate), 15
      assert_in_delta 0.4, first_note.map(&:abs).max, 0.001
      assert_in_delta 0.2, second_note.map(&:abs).max, 0.001
      assert_operator samples.first.abs, :<, 0.001
      assert_operator samples.last.abs, :<, 0.001
    end
  end

  def test_overlapping_instruments_are_summed_and_renders_are_repeatable
    score = Csound::Score.new
    score.note(Tone, at: 0, duration: 0.1, frequency: 440, amplitude: 0.1)
    score.note(Tone, at: 0, duration: 0.1, frequency: 440, amplitude: 0.2)

    Dir.mktmpdir do |directory|
      first = File.join(directory, "first.wav")
      second = File.join(directory, "second.wav")
      score.render(first)
      score.render(second)
      _, samples = read_wave(first)

      assert_in_delta 0.3, samples.map(&:abs).max, 0.001
      assert_equal samples, read_wave(second).last
    end
  end

  def test_shared_bus_carries_audio_into_another_instrument
    bus = Csound::Bus.new(:test_reverb)
    source = Class.new(Csound::Instrument) do
      define_method(:define) do |_note|
        signal = opcode(:poscil, 0.2, 440)
        send_to bus, signal
        out signal, signal
      end
    end
    effect = Class.new(Csound::Instrument) do
      define_method(:define) do |_note|
        signal = opcode(:reverb, receive_from(bus), 0.2)
        out signal, signal
      end
    end
    score = Csound::Score.new(channels: 2)
    score.note(source, at: 0, duration: 0.1)
    score.note(effect, at: 0, duration: 0.5)

    Dir.mktmpdir do |directory|
      path = File.join(directory, "bus.wav")
      score.render(path)
      _, samples = read_wave(path, channels: 2)

      assert_operator samples[0...4_800].map(&:abs).max, :>, 0.1
      assert_operator samples[4_800...20_000].map(&:abs).max, :>, 0.00001
    end
  end

  def test_reports_csound_compilation_errors_and_can_render_afterwards
    score = Csound::Score.new
    score.note(Tone, at: 0, duration: 0.02, frequency: 440)

    Dir.mktmpdir do |directory|
      path = File.join(directory, "note.wav")
      broken = Class.new(Csound::Instrument) { def define(_note) = out(opcode(:nonexistent_opcode, 1)) }
      invalid = Csound::Score.new.note(broken, at: 0, duration: 0.02)
      error = assert_raises(Csound::Error) { invalid.render(path) }
      assert_match(/compilation/, error.message)
      assert_match(/nonexistent_opcode/, error.message)

      score.render(path)
      assert_operator read_wave(path).last.length, :>, 0
    end
  end

  def test_verbose_rendering_prints_each_note_as_it_starts
    score = Csound::Score.new
    wave = Csound.table(1024, 10, 1)
    score.note(Tone, at: 0.05, duration: 0.02, frequency: 660, amplitude: 0.2)
    score.note(Waveform, at: 0, duration: 0.02, table: wave, frequency: 440)

    _, messages = capture_io do
      Dir.mktmpdir { |directory| score.render(File.join(directory, "note.wav"), verbose: true) }
    end

    notes = messages.lines.grep(/\Anote /)
    assert_equal 2, notes.size
    assert_match(/\Anote +0\.000  RenderingTest::Waveform  duration=0\.02  frequency=440  table=ftable \d+$/, notes[0])
    assert_match(/\Anote +0\.050  Tone  duration=0\.02  frequency=660  amplitude=0\.2$/, notes[1])
    refute_match(/alloc|SECTION|M:/, messages)
    assert_match(/overall amps: +0\.2\d+/, messages)
  end

  def test_reports_unwritable_output_paths
    score = Csound::Score.new
    score.note(Tone, at: 0, duration: 0.02, frequency: 440)

    Dir.mktmpdir do |directory|
      path = File.join(directory, "missing", "note.wav")
      error = assert_raises(Csound::Error) { score.render(path) }
      assert_match(/note\.wav/, error.message)
    end
  end

  def test_lead_in_plays_silence_before_the_engine_clock_starts
    Dir.mktmpdir do |directory|
      path = File.join(directory, "lead_in.wav")
      engine = Csound::Engine.new(["-W", "-f", %Q(--output="#{path}")], lead_in: 0.25)
      assert_equal 0.0, engine.time

      engine.schedule(Csound::Note.build(Tone, at: 0, duration: 0.1, frequency: 440, amplitude: 0.2))
      engine.perform_until(0.1)
      engine.close
      rate, samples = read_wave(path)

      lead_in = (0.25 * rate).round
      assert_in_delta 0.35, samples.length.fdiv(rate), 0.001
      assert silent?(samples[0...lead_in]), "expected silence through the lead-in"
      assert_operator samples[lead_in...].map(&:abs).max, :>, 0.1
    end
  end

  def test_pch_matches_csound_cps2pch
    engine = Csound::Engine.offline(File::NULL)
    [5.0, 6.11, 8.0, 8.06, 8.09, 10.09, 11.07].each do |pitch|
      expected = engine.evaluate("return cps2pch(#{pitch}, 12)")
      assert_in_delta expected, Csound.pch(pitch), expected * 1e-12, pitch.to_s
    end
    assert_equal 2.0e-05, engine.evaluate("return #{Csound.literal(1.0e-05)} * 2")
  ensure
    engine&.close
  end

  def test_pch_renders_note_names_and_csound_pitches_in_the_same_score
    instrument = Class.new(Csound::Instrument) do
      parameters :pitch

      def define(note) = out_all(poscil(0.1, pch(note.pitch)))
    end
    score = Csound::Score.new
    ["A", 8.09, "F#4+10c", 8.061, "Bb3-7.5c"].each_with_index do |pitch, index|
      score.note(instrument, at: index, duration: 1, pitch:)
    end

    Dir.mktmpdir do |directory|
      path = File.join(directory, "pitches.wav")
      score.render(path)
      rate, samples = read_wave(path)
      [440, 440, 372.138, 372.138, 232.074].each_with_index do |expected, index|
        assert_in_delta expected, frequency(samples.slice(index * rate, rate), rate), 1
      end
    end
  end

  def test_named_pitches_preserve_fractional_cents_and_accidentals
    assert_in_delta 440 * 2.0**(-2.9 / 12), Csound.pch("F#4+10c"), 1e-10
    assert_equal Csound.pch("F#4+10c"), Csound.pch("Gb4+10c")
    assert_in_delta 440 * 2.0**(-11.075 / 12), Csound.pch("Bb3-7.5c"), 1e-10
  end

  def test_stereo_output_pans_each_channel
    table = Csound.table(16_384, 10, 1)
    panned = Class.new(Csound::Instrument) do
      parameters :position

      define_method(:define) do |note|
        left, right = pan2(oscil(0.5, 440, table), note.position)
        out left, right
      end
    end
    score = Csound::Score.new(channels: 2)
    score.note(panned, at: 0, duration: 0.1, position: 0)
    score.note(panned, at: 0.1, duration: 0.1, position: 1)

    Dir.mktmpdir do |directory|
      path = File.join(directory, "stereo.wav")
      score.render(path)
      _, samples = read_wave(path, channels: 2)
      left, right = samples.each_slice(2).to_a.transpose
      assert_in_delta 0.5, left[0...4_800].map(&:abs).max, 0.001
      assert silent?(right[0...4_800])
      assert silent?(left[4_800..])
      assert_in_delta 0.5, right[4_800..].map(&:abs).max, 0.001
    end
  end

  def test_an_explicit_library_override_does_not_silently_fall_back
    previous = ENV["CSOUND_LIBRARY"]
    ENV["CSOUND_LIBRARY"] = "/nonexistent/csound-test-library"
    error = assert_raises(Csound::Error) { Csound::Native.load }
    assert_match(%r{/nonexistent/csound-test-library}, error.message)
  ensure
    previous.nil? ? ENV.delete("CSOUND_LIBRARY") : ENV["CSOUND_LIBRARY"] = previous
  end

  def test_finds_the_library_from_pkg_config_link_flags
    extension = RbConfig::CONFIG["SOEXT"]
    assert_equal "/opt/csound/Frameworks/CsoundLib64.framework/CsoundLib64",
      Csound::Native.library_from_flags("-F/opt/csound/Frameworks -framework CsoundLib64")
    assert_equal "/usr/local/lib/libcsound64.#{extension}",
      Csound::Native.library_from_flags("-L/usr/local/lib -lcsound64")
    assert_equal "libcsound64.#{extension}", Csound::Native.library_from_flags("-lcsound64")
  end

  def test_rejects_output_paths_that_csound_cannot_represent
    score = Csound::Score.new
    score.note(Tone, at: 0, duration: 0.02, frequency: 440)

    ['a "quoted" score.wav', 'a\\score.wav', "a\0score.wav"].each do |path|
      assert_raises(ArgumentError) { score.render(path) }
    end
  end

  private

  def read_wave(path, channels: 1)
    bytes = File.binread(path)
    assert_equal "RIFF", bytes[0, 4]
    assert_equal "WAVE", bytes[8, 4]
    chunks = {}
    offset = 12
    while offset + 8 <= bytes.bytesize
      name = bytes[offset, 4]
      size = bytes[offset + 4, 4].unpack1("V")
      chunks[name] = bytes[offset + 8, size]
      offset += 8 + size + size % 2
    end

    format, actual_channels, rate, _, _, bits = chunks.fetch("fmt ").unpack("vvVVvv")
    assert_equal 3, format, "expected IEEE float WAV"
    assert_equal channels, actual_channels
    assert_equal 48_000, rate
    assert_equal 32, bits
    [rate, chunks.fetch("data").unpack("e*")]
  end

  def silent?(samples)
    samples.all? { |sample| sample.abs < 0.000001 }
  end

  def frequency(samples, rate)
    crossings = samples.each_cons(2).count { |left, right| left <= 0 && right > 0 }
    crossings * rate.fdiv(samples.length)
  end
end
