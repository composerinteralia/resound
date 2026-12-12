module Csound
  # A value inside an instrument: a note parameter, the output of an opcode,
  # or an arithmetic expression. Signals are placeholders while the instrument
  # is being defined; Csound computes their values when each note plays.
  class Signal
    RATES = { init: "i", control: "k", audio: "a" }.freeze

    attr_reader :rate, :builder

    # A note value's placeholder has a `path` (its parameter, then list
    # indexes) and gets a p-field number only once the instrument uses it.
    def initialize(builder, name, rate, parameter: nil, path: nil)
      @builder = builder
      @name = name
      @rate = rate
      @parameter = parameter
      @path = path
    end

    def name
      @name ||= @builder.field(@path)
    end

    %i[+ - * /].each do |operator|
      define_method(operator) { |other| @builder.expression(self, operator, other) }
    end

    def -@
      @builder.expression(Csound.literal(0), :-, self)
    end

    # Lets numbers appear on the left, as in `2 * signal`.
    def coerce(number)
      [Signal.new(@builder, Csound.literal(number), :init), self]
    end

    # Comparing or converting a signal needs its value, which Ruby doesn't
    # have while building the instrument. Without these, `note.tone == 1`
    # would quietly be false.
    %i[== < <= > >= <=> to_f to_i to_int to_r round floor ceil truncate zero? positive? negative?].each do |method|
      define_method(method) { |*arguments| raise ArgumentError, unknown_value_message(method, arguments) }
    end

    def to_s
      name
    end

    def inspect
      "#<Csound::Signal #{@name || "note.#{@parameter}"} (#{rate})>"
    end

    protected

    attr_reader :parameter

    private

    # Names the note parameter involved, including when a number was on the
    # left (`1 <= note.voices` compares a coerced literal to the parameter).
    def unknown_value_message(method, arguments)
      parameter = [self, *arguments].find { |value| value.is_a?(Signal) && value.parameter }&.parameter
      subject = parameter ? "note.#{parameter}" : "This value"
      advice = "use Csound opcodes such as min and max instead"
      advice = "declare :#{parameter} with exact_parameters, or #{advice}" if parameter && parameter != :duration
      "#{subject} is only known when the note plays, so Ruby can't use `#{method}` on it " \
        "while building the instrument; #{advice}."
    end
  end
end
