module Csound
  class Error < StandardError; end

  NOTE_NAME = /\A([A-Ga-g])([#b]?)(-?\d+)?(?:([+-](?:\d+(?:\.\d+)?|\.\d+))c)?\z/
  NOTE_SEMITONES = { "C" => 0, "D" => 2, "E" => 4, "F" => 5, "G" => 7, "A" => 9, "B" => 11 }.freeze
  private_constant :NOTE_NAME, :NOTE_SEMITONES

  # Converts Csound's octave.pitch-class notation to Hz exactly as
  # cps2pch(pch, 12) does: 8.00 is middle C and 8.09 is (very nearly) A 440.
  # Also accepts note names such as "A" (A4) or "F#4+10c".
  def self.pch(value)
    return value.builder.opcode(:cps2pch, value, 12, rate: value.rate) if value.is_a?(Signal)
    return named_pitch(value) if value.is_a?(String)

    unless value.is_a?(Numeric) && value.real? && value.finite?
      raise ArgumentError, "pitch must be a finite real number"
    end

    octave = value.to_f.truncate.to_f
    fraction = value.to_f - octave
    2.0**(octave + (100.0 * fraction) / 12.0) * 1.02197503906
  end

  def self.named_pitch(value)
    match = NOTE_NAME.match(value)
    raise ArgumentError, "invalid note name: #{value.inspect} (expected a pitch like F#4+10c)" unless match

    letter, accidental, octave, cents = match.captures
    semitones = NOTE_SEMITONES.fetch(letter.upcase) + { "" => 0, "#" => 1, "b" => -1 }.fetch(accidental)
    distance = 12 * ((octave || "4").to_i - 4) + semitones - 9 + cents.to_f / 100
    frequency = 440 * 2.0**(distance / 12)
    unless frequency.finite? && frequency.positive?
      raise ArgumentError, "note name is out of frequency range: #{value.inspect}"
    end

    frequency
  end
  private_class_method :named_pitch

  # A function table, like an `f` statement: `Csound.table(4096, 10, 1, 0.5)`
  # is `f n 0 4096 10 1 .5`. Shorthand for Table.new.
  def self.table(size, gen, *arguments) = Table.new(size, gen, *arguments)

  # A new Score, with the block run inside it so it can call `note`,
  # `section`, and `tempo` directly:
  #
  #   Csound.score(channels: 2) do
  #     note(Tone, at: 0, duration: 1, frequency: 440)
  #   end.run
  #
  # A block that takes an argument is passed the score instead.
  def self.score(**settings, &block)
    score = Score.new(**settings)
    if block&.arity == 0
      score.instance_exec(&block)
    elsif block
      yield score
    end
    score
  end

  def self.literal(value)
    unless value.is_a?(Numeric) && value.real? && value.finite? && value.to_f.finite?
      raise ArgumentError, "Csound values must be finite real numbers, not #{value.inspect}"
    end

    value.to_f.to_s
  end
end

require_relative "csound/table"
require_relative "csound/bus"
require_relative "csound/tempo"
require_relative "csound/signal"
require_relative "csound/builder"
require_relative "csound/instrument"
require_relative "csound/note"
require_relative "csound/engine"
require_relative "csound/score"
require_relative "csound/runner"
require_relative "csound/live"
