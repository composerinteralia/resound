module Csound
  class Note
    # What an instrument's `define` receives: `note.duration`, plus each
    # parameter by name (`note.pitch`) or with `note[:pitch]`. Numbers are
    # placeholders for the values each note sends to Csound.
    class Parameters
      attr_reader :duration

      def initialize(duration, values)
        @duration = duration
        @values = values
        values.each_key do |name|
          define_singleton_method(name) { @values.fetch(name) }
        end
      end

      def [](name)
        @values.fetch(name)
      end

      def to_h
        @values.dup
      end
    end

    # `fields` are the values sent to Csound after the duration (p4 onward).
    attr_reader :instrument, :at, :duration, :parameters, :definition, :fields

    def self.build(instrument, at:, duration:, **values)
      unless instrument.is_a?(Class) && instrument < Instrument
        raise ArgumentError, "instrument must be a subclass of Csound::Instrument"
      end

      at = time(at, "at")
      duration = time(duration, "duration")
      raise ArgumentError, "at must be nonnegative" if at.negative?
      raise ArgumentError, "duration must be positive" unless duration.positive?
      raise ArgumentError, "note end time must be finite" unless (at + duration).finite?

      new(instrument, at, duration, instrument.note_values(values))
    end

    def self.time(value, name)
      unless value.is_a?(Numeric) && value.real? && value.finite? && value.to_f.finite?
        raise ArgumentError, "#{name} must be a finite real number"
      end

      value.to_f
    end
    private_class_method :time

    def initialize(instrument, at, duration, values)
      @instrument = instrument
      @at = at
      @section_time = at
      @duration = duration
      @parameters = values.freeze
      @definition, @fields = instrument.prepare(values)
      freeze
    end

    def [](name)
      parameters.fetch(name)
    end

    def end_time
      at + duration
    end

    # The note's time within its section (see Score#section).
    attr_reader :section_time

    # A copy of the note in a section that starts at `offset` seconds.
    def delayed(offset)
      copy = dup
      copy.instance_variable_set(:@section_time, at)
      copy.instance_variable_set(:@at, at + offset)
      copy.freeze
    end
  end
end
