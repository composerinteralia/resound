module Csound
  # An instrument is a Ruby block that builds a Csound signal graph for a note.
  #
  #   Tone = Csound::Instrument.new(:tone, :frequency, amplitude: 0.1) do |note|
  #     out opcode(:poscil, note.amplitude, note.frequency)
  #   end
  #
  # Positional names are required note parameters; keywords are optional
  # parameters with defaults.
  #
  # The block doesn't run for every note. Numbers and tables a note is given
  # are sent to Csound when it plays (as p-fields), so inside the block
  # `note.frequency` is a placeholder that opcodes and arithmetic accept.
  # Ruby still sees the shape of each value (nil, true or false, a number, a
  # table, or a list of a given length) and the values of parameters listed
  # in `structural:`, so the block can branch on those. It runs once for each
  # different shape, and notes with the same shape share one compiled
  # Csound instrument.
  class Instrument
    attr_reader :name

    def initialize(name, *required, structural: [], **defaults, &block)
      raise ArgumentError, "an instrument needs a block" unless block

      @name = name
      @required = required.map(&:to_sym).freeze
      @defaults = defaults.freeze
      @structural = structural.map(&:to_sym).freeze
      @block = block
      @definitions = {}
      @lock = Mutex.new
      reserved = (@required + @defaults.keys) & %i[at duration]
      raise ArgumentError, "#{reserved.join(', ')} cannot be instrument parameters" if reserved.any?

      undeclared = @structural - @required - @defaults.keys
      raise ArgumentError, "structural: names unknown parameters #{undeclared.join(', ')}" if undeclared.any?

      freeze
    end

    # Plays a note through your audio device, now or `at` seconds from now.
    # Returns immediately, so notes can overlap.
    def play(duration: 1, at: 0, **parameters)
      Live.default.play(self, duration:, at:, **parameters)
      self
    end

    def parameters(values)
      unknown = values.keys - @required - @defaults.keys
      missing = @required - values.keys
      raise ArgumentError, "#{name} does not accept #{unknown.join(', ')}" if unknown.any?
      raise ArgumentError, "#{name} requires #{missing.join(', ')}" if missing.any?

      (@required + @defaults.keys).to_h { |key| [key, values.fetch(key) { @defaults[key] }] }
    end

    # The shared definition for notes shaped like `values`, and the values to
    # send to Csound with the note (numbers, or tables to be numbered).
    def prepare(values)
      shape = values.to_h { |key, value| [key, structural?(key) ? [:value, value] : shape_of(value)] }
      definition = @lock.synchronize { @definitions[shape] ||= define(shape) }
      fields = definition.fields.map do |key, *indexes|
        value = indexes.reduce(values.fetch(key)) { |list, index| list.fetch(index) }
        value.is_a?(Table) ? value : value.to_f
      end
      [definition, fields.freeze]
    end

    def inspect
      "#<Csound::Instrument #{name}>"
    end

    private

    def structural?(key)
      @structural.include?(key)
    end

    def shape_of(value)
      case value
      when Table then :table
      when Numeric
        Csound.literal(value)
        :number
      when Array then [:list, value.map { |item| shape_of(item) }]
      else [:value, value]
      end
    end

    # p1-p3 are the instrument, start, and duration; the note values the
    # block uses follow.
    def define(shape)
      builder = Builder.new
      placeholder = lambda do |key, kind, path|
        case kind
        in :number | :table then Signal.new(builder, nil, :init, parameter: key, path:)
        in [:list, items] then items.each_with_index.map { |item, index| placeholder.(key, item, [*path, index]) }
        in [:value, value] then value
        end
      end
      values = shape.to_h { |key, kind| [key, placeholder.(key, kind, [key])] }
      duration = Signal.new(builder, "p3", :init, parameter: :duration)
      builder.build(Note::Parameters.new(duration, values), &@block)
    end
  end
end
