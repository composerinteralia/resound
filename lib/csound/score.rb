module Csound
  class Score
    include Enumerable

    # Settings correspond to a CSD's sr, ksmps, and nchnls.
    def initialize(sample_rate: 48_000, ksmps: 32, channels: 1)
      @settings = { sample_rate:, ksmps:, channels: }
      @notes = []
      @tables = []
      @offset = 0.0
      @tempo = nil
    end

    # Set a Csound `t`-style map from beat => tempo in beats per minute. When
    # present, note `at:` and `duration:` values are beats instead of seconds.
    def tempo(points)
      raise ArgumentError, "tempo must be set before adding notes" unless @notes.empty?

      @tempo = Tempo.new(points)
      self
    end

    # A function table for this score's instruments, like an `f` statement:
    # `score.table(4096, 10, 1, 0.5)` is `f n 0 4096 10 1 .5`.
    def table(size, gen, *arguments)
      Table.new(size, gen, *arguments).tap { |table| @tables << table }
    end

    # Adds a note. Times are in seconds; every other keyword is a parameter
    # of the instrument. If a tempo map is set, `at:` and `duration:` are in
    # beats and are converted to seconds before the note is built.
    def note(instrument, at:, duration:, **parameters)
      if @tempo
        start = @tempo.seconds(at + @offset)
        finish = @tempo.seconds(at + @offset + duration)
        section_start = @tempo.seconds(@offset)
        note = Note.build(instrument, at: start - section_start, duration: finish - start, **parameters)
          .delayed(section_start)
      else
        note = Note.build(instrument, at:, duration:, **parameters).delayed(@offset)
      end
      @notes << note
      self
    end

    # Like Csound's `s` statement: times inside the block are measured from
    # the end of everything written so far. As in Csound, the new section
    # starts on the first control cycle (ksmps boundary) after that end.
    def section(&block)
      previous = @offset
      raise ArgumentError, "score sections cannot be combined with a tempo map yet" if @tempo

      ksmps, sample_rate = @settings.values_at(:ksmps, :sample_rate)
      @offset = ((duration * sample_rate / ksmps).ceil * ksmps).fdiv(sample_rate)
      if block&.arity == 0
        instance_exec(&block)
      else
        yield self
      end
      self
    ensure
      @offset = previous
    end

    def each(&)
      @notes.each(&)
    end

    def duration
      @notes.map(&:end_time).max || 0.0
    end

    # Pass `verbose: true` to print Csound's messages as it runs.
    def render(path, verbose: false)
      ensure_notes!
      perform(Engine.offline(path, **@settings, verbose:))
      File.expand_path(File.path(path))
    end

    def play(verbose: false)
      ensure_notes!
      perform(Engine.realtime(**@settings, verbose:))
      nil
    end

    # Renders or plays depending on the command line; see Runner.
    def run(path = nil, argv: ARGV)
      Runner.new(self, path:, argv:).run
    end

    private

    # When to start a note so it lands on the same sample as in a CSD. Csound
    # picks the control cycle from the note's absolute time but the sample
    # within that cycle from its time within the section, so the two can
    # disagree by a sample when the section's start isn't a round number.
    def start_time(note)
      ksmps, sample_rate = @settings.values_at(:ksmps, :sample_rate)
      cycle = ((note.at * sample_rate + 0.5 / sample_rate) / ksmps).floor
      frame = cycle * ksmps + (note.section_time * sample_rate).floor % ksmps
      return note.at if lands_on?(note.at, frame, cycle)

      time = frame.fdiv(sample_rate)
      time = time.next_float until lands_on?(time, frame, cycle)
      time
    end

    # Whether csoundEvent starts a note at `time` on `frame` in `cycle`.
    def lands_on?(time, frame, cycle)
      ksmps, sample_rate = @settings.values_at(:ksmps, :sample_rate)
      (time * sample_rate).floor == frame && (time * (sample_rate.fdiv(ksmps))).floor == cycle
    end

    def ensure_notes!
      raise ArgumentError, "score must contain at least one note" if @notes.empty?
    end

    def perform(engine)
      @tables.each { |table| engine.define(table) }
      @notes.each { |note| engine.schedule(note, at: start_time(note)) }
      engine.perform_until(duration)
    ensure
      engine&.close
    end
  end
end
