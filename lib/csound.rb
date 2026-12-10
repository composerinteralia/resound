module Csound
  class Error < StandardError; end

  # Converts Csound's octave.pitch-class notation to Hz exactly as
  # cps2pch(pch, 12) does: 8.00 is middle C and 8.09 is (very nearly) A 440.
  # Inside an instrument, a note's pitch is a Signal, and this uses cps2pch.
  def self.pch(value)
    return value.builder.opcode(:cps2pch, value, 12, rate: value.rate) if value.is_a?(Signal)

    unless value.is_a?(Numeric) && value.real? && value.finite?
      raise ArgumentError, "pitch must be a finite real number"
    end

    octave = value.to_f.truncate.to_f
    fraction = value.to_f - octave
    2.0**(octave + (100.0 * fraction) / 12.0) * 1.02197503906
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
require_relative "csound/live"
