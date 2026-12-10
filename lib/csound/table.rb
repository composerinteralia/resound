module Csound
  # A Csound function table, built with one of Csound's GEN routines. Scores
  # usually create these with Score#table, the equivalent of an `f` statement.
  class Table
    @count = 0
    def self.next_name
      @count += 1
      "gi_table_#{@count}"
    end

    attr_reader :size, :gen, :arguments, :name

    def initialize(size, gen, *arguments)
      unless size.is_a?(Integer) && size.positive? && gen.is_a?(Integer)
        raise ArgumentError, "table size and GEN routine must be positive integers"
      end

      @size = size
      @gen = gen
      @arguments = arguments.map { |argument| Csound.literal(argument) }
      @name = self.class.next_name
      freeze
    end

    def to_orc
      "#{name} ftgen 0, 0, #{[size, gen, *arguments].join(', ')}\n"
    end
  end
end
