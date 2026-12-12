module Csound
  # An instrument is a subclass whose `define` method describes, as a
  # Csound signal graph, how it sounds. The class name is the instrument's
  # name. `Tone.play(frequency: 440)` plays a note live.
  #
  #   class Tone < Csound::Instrument
  #     parameters :frequency, amplitude: 0.1
  #
  #     def define(note)
  #       out opcode(:poscil, note.amplitude, note.frequency)
  #     end
  #   end
  #
  # Names are required parameters; keywords are optional parameters with
  # defaults.
  #
  # `define` doesn't run for every note. Numbers and tables a note is given
  # are sent to Csound when it plays (as p-fields), so inside `define`
  # `note.frequency` is a placeholder that opcodes and arithmetic accept.
  # Ruby still sees the shape of each value (nil, true or false, a number, a
  # table, or a list of a given length), so `define` can branch on those.
  # To use a parameter's actual value in Ruby, for example to loop over it or
  # compare it, declare it with `exact_parameters` instead. `define` runs
  # once for each different shape and exact parameter value, and notes that
  # match share one compiled Csound instrument.
  class Instrument
    REQUIRED = Object.new.freeze
    private_constant :REQUIRED

    # The opcode helpers available inside `define`, such as `oscil` and `out`.
    BUILDER_METHODS = (Builder.public_instance_methods(false) - %i[definition field expression]).freeze
    private_constant :BUILDER_METHODS

    class << self
      # Sends these parameters to Csound with each note.
      def parameters(*required, **defaults)
        declare(:parameter, required, defaults)
      end

      # Passes these parameters to `define` exactly as given, instead of as
      # placeholders. Each different value compiles a separate Csound
      # instrument.
      def exact_parameters(*required, **defaults)
        declare(:exact_parameter, required, defaults)
      end

      # Plays a note through your audio device, now or `at` seconds from
      # now. Returns immediately, so notes can overlap.
      def play(duration: 1, at: 0, **parameters)
        Live.default.play(self, duration:, at:, **parameters)
        self
      end

      # A note's parameter values, with defaults filled in.
      def note_values(values)
        unknown = values.keys - declarations.keys
        missing = declarations.filter_map { |key, declaration| key if declaration.default.equal?(REQUIRED) } - values.keys
        raise ArgumentError, "#{label} does not accept #{unknown.join(', ')}" if unknown.any?
        raise ArgumentError, "#{label} requires #{missing.join(', ')}" if missing.any?

        declarations.to_h { |key, declaration| [key, values.fetch(key) { declaration.default }] }
      end

      # The shared definition for notes shaped like `values`, and the values
      # to send to Csound with the note (numbers, or tables to be numbered).
      def prepare(values)
        shape = values.to_h { |key, value| [key, exact_parameter?(key) ? [:value, value] : shape_of(value)] }
        definition = @lock.synchronize { @definitions[shape] ||= definition_for(shape) }
        fields = definition.fields.map do |key, *indexes|
          value = indexes.reduce(values.fetch(key)) { |list, index| list.fetch(index) }
          value.is_a?(Table) ? value : value.to_f
        end
        [definition, fields.freeze]
      end

      # The class name, or "instrument" for an anonymous class.
      def label
        name || "instrument"
      end

      protected

      def declarations
        @declarations ||= {}
      end

      private

      Declaration = Data.define(:kind, :default)

      def inherited(subclass)
        super
        subclass.instance_variable_set(:@declarations, declarations.dup)
        subclass.instance_variable_set(:@definitions, {})
        subclass.instance_variable_set(:@lock, Mutex.new)
      end

      def declare(kind, required, defaults)
        raise ArgumentError, "declare parameters on a subclass of Csound::Instrument" if equal?(Instrument)

        names = required.map(&:to_sym) + defaults.keys.map(&:to_sym)
        reserved = names & %i[at duration]
        raise ArgumentError, "#{reserved.join(', ')} cannot be instrument parameters" if reserved.any?

        @lock.synchronize do
          required.each { |key| declarations[key.to_sym] = Declaration.new(kind, REQUIRED) }
          defaults.each { |key, default| declarations[key.to_sym] = Declaration.new(kind, default) }
          @definitions.clear
        end
        nil
      end

      def exact_parameter?(key)
        declarations.fetch(key).kind == :exact_parameter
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

      # p1-p3 are the instrument, start, and duration; the note values
      # `define` uses follow.
      def definition_for(shape)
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
        instance = allocate
        instance.instance_variable_set(:@csound_builder, builder)
        instance.define(Note::Parameters.new(duration, values))
        builder.definition
      end
    end

    private_class_method :new, :allocate

    BUILDER_METHODS.each do |method|
      define_method(method) { |*arguments, **options, &block| @csound_builder.public_send(method, *arguments, **options, &block) }
    end

    def define(_note)
      raise NotImplementedError, "#{self.class.label} must implement define(note)"
    end
  end
end
