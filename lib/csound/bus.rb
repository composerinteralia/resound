module Csound
  # A global audio bus for sending a signal from one instrument to another.
  class Bus
    attr_reader :name, :variable

    def initialize(name)
      unless name.to_s.match?(/\A[A-Za-z_][A-Za-z0-9_]*\z/)
        raise ArgumentError, "bus name must be a Csound identifier"
      end

      @name = name.to_sym
      @variable = "ga_#{name}"
      freeze
    end

    def to_s
      name.to_s
    end
  end
end
