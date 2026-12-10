module Csound
  # Runs an instrument's block and records the Csound opcodes it uses. Note
  # values the block receives are mostly placeholders (see Instrument), so
  # one definition serves every note with the same shape.
  class Builder
    # `fields` are the paths of the note values the body uses as p4, p5, ...
    Definition = Data.define(:body, :tables, :fields, :buses)

    def build(note, &block)
      instance_exec(note, &block)
      definition
    end

    def initialize
      @lines = []
      @tables = []
      @fields = []
      @buses = []
      @count = 0
      @output = false
    end

    def definition
      raise ArgumentError, "instrument did not call out" unless @output

      Definition.new(body: @lines.map { |line| "  #{line}\n" }.join, tables: @tables.uniq.freeze,
        fields: @fields.freeze, buses: @buses.uniq.freeze)
    end

    # Numbers a note value's p-field the first time the instrument uses it,
    # so values it never uses aren't sent to Csound.
    def field(path)
      @fields << path
      "p#{3 + @fields.size}"
    end

    # Any Csound opcode: `opcode(:reson, signal, 440, 10)`.
    def opcode(name, *arguments, rate: :audio, outputs: 1)
      unless name.to_s.match?(/\A[A-Za-z_][A-Za-z0-9_]*\z/)
        raise ArgumentError, "invalid opcode name: #{name.inspect}"
      end

      prefix = Signal::RATES.fetch(rate) { raise ArgumentError, "rate must be one of #{Signal::RATES.keys}" }
      results = Array.new(outputs) { Signal.new(self, "#{prefix}#{@count += 1}", rate) }
      @lines << "#{results.join(', ')} #{name} #{arguments.map { |a| argument(a) }.join(', ')}".rstrip
      outputs == 1 ? results.first : results
    end

    def out(*signals)
      raise ArgumentError, "out needs at least one signal" if signals.empty?

      @lines << "out #{signals.map { |s| argument(s) }.join(', ')}"
      @output = true
      nil
    end

    # Sends one signal to every output channel.
    def out_all(signal)
      @lines << "outall #{argument(signal)}"
      @output = true
      nil
    end

    # Adds an audio signal to a global bus.
    def send_to(bus, signal)
      use_bus(bus)
      @lines << "#{bus.variable} = #{bus.variable} + #{argument(signal)}"
      nil
    end

    # Reads and clears a global bus for this control cycle.
    def receive_from(bus)
      use_bus(bus)
      signal = Signal.new(self, "a#{@count += 1}", :audio)
      @lines << "#{signal} = #{bus.variable}"
      @lines << "#{bus.variable} = 0"
      signal
    end

    def line(start, duration, finish, rate: :control) = opcode(:line, start, duration, finish, rate:)
    def linseg(*points, rate: :control) = opcode(:linseg, *points, rate:)
    def expseg(*points, rate: :control) = opcode(:expseg, *points, rate:)
    def linen(amplitude, rise, duration, decay, rate: :control) = opcode(:linen, amplitude, rise, duration, decay, rate:)
    def oscil(amplitude, frequency, table, phase = 0, rate: :audio) = opcode(:oscil, amplitude, frequency, table, phase, rate:)
    def oscil1(delay, amplitude, duration, table) = opcode(:oscil1, delay, amplitude, duration, table, rate: :control)
    def reson(signal, frequency, bandwidth, scale = 0) = opcode(:reson, signal, frequency, bandwidth, scale)
    def balance(signal, comparator) = opcode(:balance, signal, comparator)
    def noise(amplitude) = opcode(:rand, amplitude)
    def buzz(amplitude, frequency, harmonics, table) = opcode(:buzz, amplitude, frequency, harmonics, table)
    def mpulse(amplitude, interval) = opcode(:mpulse, amplitude, interval)
    def nreverb(signal, time, high_frequency_diffusion) = opcode(:nreverb, signal, time, high_frequency_diffusion)
    def pan2(signal, position) = opcode(:pan2, signal, position, outputs: 2)
    def min(*values) = opcode(:min, *values, rate: rate_of(values))
    def max(*values) = opcode(:max, *values, rate: rate_of(values))

    def expression(left, operator, right)
      rate = rate_of([left, right])
      result = Signal.new(self, "#{Signal::RATES.fetch(rate)}#{@count += 1}", rate)
      @lines << "#{result} = #{argument(left)} #{operator} #{argument(right)}"
      result
    end

    private

    # The fastest rate among `values`; plain numbers are init-rate.
    def rate_of(values)
      values.map { |value| value.is_a?(Signal) ? value.rate : :init }
        .max_by { |rate| Signal::RATES.keys.index(rate) }
    end

    def argument(value)
      case value
      when Signal then value.name
      when Table
        @tables << value
        value.name
      else
        literal = Csound.literal(value)
        literal.start_with?("-") ? "(#{literal})" : literal
      end
    end

    def use_bus(bus)
      raise ArgumentError, "expected a Csound::Bus" unless bus.is_a?(Bus)

      @buses << bus
    end
  end
end
