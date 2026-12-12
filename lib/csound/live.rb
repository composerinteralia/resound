require_relative "engine"

module Csound
  # Real-time playback. A background thread runs the Csound engine; notes are
  # queued and handed to Csound from that thread, so Csound is only ever
  # touched by one thread.
  #
  # Instrument.play uses a shared session (Live.default) that starts on first
  # use, so most code never needs to create one.
  class Live
    @lock = Mutex.new

    class << self
      # The shared session, started on first use. It is stereo, at the
      # engine's default sample rate.
      def default
        @lock.synchronize do
          @default = new(channels: 2) unless @default&.running?
          @default
        end
      end

      # Restarts the shared session with other settings, e.g.
      # `Csound::Live.start(sample_rate: 44_100, ksmps: 10, channels: 2)`.
      def start(**settings)
        @lock.synchronize do
          @default&.close
          @default = new(**settings)
        end
      end

      def stop
        @lock.synchronize do
          @default&.close
          @default = nil
        end
      end
    end

    def initialize(**settings)
      @requests = Queue.new
      @engine = Engine.realtime(**settings)
      @thread = Thread.new { run }
    end

    # Plays a note now, or `at` seconds from now, and returns immediately.
    def play(instrument, duration: 1, at: 0, **parameters)
      note = Note.build(instrument, at:, duration:, **parameters)
      unless running?
        @thread.join
        raise Error, "live session is closed"
      end

      @requests << note
      self
    end

    def running?
      @thread.alive?
    end

    # Waits for notes that are still sounding, then stops the engine.
    def close
      @requests << :close
      @thread.join
      nil
    end

    private

    def run
      finish = 0.0
      loop do
        until @requests.empty?
          request = @requests.pop
          if request == :close
            @engine.perform_cycle while @engine.time < finish
            return
          end

          @engine.schedule(request)
          finish = [finish, @engine.time + request.end_time].max
        end
        # Blocks on the audio device, which paces this loop in real time.
        @engine.perform_cycle
      end
    ensure
      @engine.close
    end
  end
end

# Let a script's last notes finish instead of cutting them off.
at_exit { Csound::Live.stop }
