require_relative "native"

module Csound
  # A running Csound instance. Each instrument definition is compiled into it
  # with csoundCompileOrc the first time a note uses it, and notes are started
  # with csoundEvent, their values passed as p-fields; no CSD or score text is
  # involved.
  class Engine
    INSTR_EVENT = 0

    attr_reader :sample_rate

    def self.offline(path, **settings)
      path = File.expand_path(File.path(path))
      raise ArgumentError, "output path cannot contain a null byte" if path.include?("\0")
      if path.match?(/["\\]/)
        raise ArgumentError, "Csound output paths cannot contain double quotes or backslashes"
      end

      new(["-W", "-f", %Q(--output="#{path}")], **settings)
    end

    # Csound's CoreAudio output fills a buffer sized for `--iobufsamps`
    # frames, but writes as many as the device asks for. Bluetooth devices
    # refuse Csound's default of 128 and ask for 256 or more, which overruns
    # the buffer and corrupts memory, so this asks for enough for any device.
    REALTIME_BUFFERS = ["--iobufsamps=1024", "--hardwarebufsamps=2048"].freeze

    # Seconds of silence played when a realtime engine starts, before its
    # clock starts at 0. Bluetooth speakers take a moment to start sounding
    # once audio arrives, which would otherwise swallow the first notes.
    LEAD_IN = 0.5

    def self.realtime(**settings)
      new(["-odac", *REALTIME_BUFFERS], lead_in: LEAD_IN, **settings)
    end

    # With `verbose: true`, Csound's own messages are printed to $stderr as it
    # runs (drawings of tables, warnings, and the overall amplitudes at the
    # end), along with a line for each note as it starts, showing its
    # instrument and parameters.
    def initialize(options, sample_rate: 48_000, ksmps: 32, channels: 1, verbose: false, lead_in: 0)
      [sample_rate, ksmps, channels].each do |value|
        raise ArgumentError, "engine settings must be positive integers" unless value.is_a?(Integer) && value.positive?
      end

      @api = Native.api
      @sample_rate = sample_rate
      @verbose = verbose
      # Leave signal handlers and process-exit cleanup to Ruby.
      check!(@api.csoundInitialize(3), "initialization", positive_success: true)
      @csound = @api.csoundCreate(nil, nil)
      raise Error, "Could not create a Csound instance" if @csound.null?

      @instruments = {}.compare_by_identity
      @names = Hash.new(0)
      @tables = {}
      @buses = {}
      @announcements = []
      @partial_message = +""
      @api.csoundCreateMessageBuffer(@csound, 0)
      [
        # -m6: warnings and out-of-range samples, but not amplitudes per note.
        *(verbose ? ["-m6"] : ["-d", "-m0"]), "--sample-accurate", "--nchnls=#{channels}", "--0dbfs=1",
        "--sample-rate=#{sample_rate}", "--ksmps=#{ksmps}", *options
      ].each { |option| check!(@api.csoundSetOption(@csound, option), "setting #{option}") }
      check!(@api.csoundStart(@csound), "starting performance")
      print_messages
      @origin = 0
      perform_until(lead_in)
      @origin = @api.csoundGetCurrentTimeSamples(@csound)
    rescue StandardError
      close
      raise
    end

    # Starts a note `at` seconds after the engine's current time.
    def schedule(note, at: note.at)
      number = compile(note.definition, note.instrument.label)
      fields = note.fields.map { |field| field.is_a?(Table) ? define(field) : field }
      parameters = [number, at, note.duration, *fields].map(&:to_f)
      @api.csoundEvent(@csound, INSTR_EVENT, parameters.pack("d*"), parameters.size, 0)
      announce_later(note, time + at) if @verbose
      print_messages
    end

    # Creates `table` if this engine doesn't have it yet; returns its number.
    def define(table)
      @tables.fetch(table) do
        check!(@api.csoundCompileOrc(@csound, table.to_orc, 0), "creating #{table.name}")
        print_messages
        @tables[table] = evaluate("return #{table.name}").to_i
      end
    end

    def evaluate(code)
      @api.csoundEvalCode(@csound, code)
    end

    # Seconds since the engine started, not counting its lead-in.
    def time
      (@api.csoundGetCurrentTimeSamples(@csound) - @origin).fdiv(sample_rate)
    end

    def perform_cycle
      status = @api.csoundPerformKsmps(@csound)
      check!(status, "performance", positive_success: true)
      print_messages
      print_announcements
      status.zero?
    end

    def perform_until(seconds)
      perform_cycle while time < seconds
    end

    def close
      return unless @csound && !@csound.null?

      if @verbose
        # Resetting prints Csound's end-of-performance summary. Destroying
        # would print an empty one, straight to stderr.
        @api.csoundReset(@csound)
        print_messages
        $stderr.print(@partial_message) unless @partial_message.empty?
        @api.csoundSetMessageLevel(@csound, 0)
      end
      @api.csoundDestroy(@csound)
      @csound = nil
    end

    private

    # Each definition (one per note shape) becomes a Csound instrument named
    # after the Ruby instrument and numbered (e.g. `Pizz_3`), so Csound's
    # messages say which instrument is playing.
    def compile(definition, instrument)
      @instruments.fetch(definition) do
        definition.buses.each { |bus| define_bus(bus) }
        definition.tables.each { |table| define(table) }
        name = instrument_name(instrument)
        orchestra = "instr #{name}\n#{definition.body}endin\n"
        check!(@api.csoundCompileOrc(@csound, orchestra, 0), "compilation")
        @instruments[definition] = @api.csoundGetInstrNumber(@csound, name)
      end
    end

    def define_bus(bus)
      @buses.fetch(bus) do
        check!(@api.csoundCompileOrc(@csound, "#{bus.variable} init 0\n", 0), "creating bus #{bus.name}")
        @buses[bus] = true
      end
    end

    def instrument_name(instrument)
      base = instrument.to_s.gsub(/[^A-Za-z0-9_]/, "_").sub(/\A(?=[^A-Za-z_]|\z)/, "instr_")
      "#{base}_#{@names[base] += 1}"
    end

    def announce_later(note, start)
      values = note.parameters.filter_map { |name, value| "#{name}=#{format_value(value)}" unless value.nil? }
      line = ["note", "%8.3f" % start, note.instrument.label, "duration=#{format_value(note.duration)}", *values].join("  ")
      index = @announcements.bsearch_index { |entry| entry[0] > start } || @announcements.size
      @announcements.insert(index, [start, line])
    end

    # Called after each cycle, so a note is printed after Csound's messages
    # from the cycle it starts in.
    def print_announcements
      now = time
      while (announcement = @announcements.first) && announcement[0] < now
        $stderr.puts(@announcements.shift[1])
      end
    end

    def format_value(value)
      case value
      when Float then "%g" % value
      when Array then "[#{value.map { |item| format_value(item) }.join(", ")}]"
      when Table then "ftable #{@tables.fetch(value)}"
      else value.to_s
      end
    end

    # Csound bookkeeping that says nothing useful here: instrument numbers
    # and allocations, and a section header (sections are handled in Ruby).
    QUIET_MESSAGES = /\A(instr \S+ uses instrument number|resetting Csound instance|new alloc for instr |inactive allocs returned|SECTION \d+:)/

    # Csound sends some lines in pieces, so messages are printed a line at a
    # time.
    def print_messages
      return unless @verbose

      while @api.csoundGetMessageCnt(@csound).positive?
        @partial_message << @api.csoundGetFirstMessage(@csound).to_s
        @api.csoundPopFirstMessage(@csound)
      end
      while (newline = @partial_message.index("\n"))
        line = @partial_message.slice!(0..newline)
        next if line.match?(QUIET_MESSAGES)

        $stderr.print(line)
      end
    end

    def check!(status, operation, positive_success: false)
      return if status.zero? || (positive_success && status.positive?)

      messages = +""
      if @csound && !@csound.null?
        while @api.csoundGetMessageCnt(@csound).positive?
          messages << @api.csoundGetFirstMessage(@csound).to_s
          @api.csoundPopFirstMessage(@csound)
        end
      end

      raise Error, "Csound failed during #{operation} (#{status}).\n#{messages}".strip
    end
  end
end
