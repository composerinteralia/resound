module Csound
  # Converts beats to seconds like Csound's `t` statement. Between tempo
  # points, seconds per beat changes linearly, matching Csound's realt().
  class Tempo
    Segment = Struct.new(:beat, :seconds_per_beat, :slope, :time)

    def initialize(points)
      points = { 0 => points } if points.is_a?(Numeric)
      unless points.is_a?(Hash) && points.any?
        raise ArgumentError, "tempo must be beats per minute or a hash of beat => beats per minute"
      end

      points.each do |beat, bpm|
        [beat, bpm].each do |value|
          unless value.is_a?(Numeric) && value.real? && value.to_f.finite?
            raise ArgumentError, "tempo points must be finite real numbers"
          end
        end
        raise ArgumentError, "tempo beats must be nonnegative" if beat.negative?
        raise ArgumentError, "tempos must be positive" unless bpm.positive?
      end
      entries = points.map { |beat, bpm| [beat.to_f, bpm.to_f] }
      raise ArgumentError, "the first tempo point must be at beat 0" unless entries.first.first.zero?
      raise ArgumentError, "tempo points must be in increasing beat order" unless entries.each_cons(2).all? { |a, b| a.first < b.first }

      @segments = build_segments(entries).freeze
      freeze
    end

    def seconds(beat)
      unless beat.is_a?(Numeric) && beat.real? && beat.to_f.finite? && beat >= 0
        raise ArgumentError, "beat must be a nonnegative finite real number"
      end

      segment = @segments.reverse_each.find { |item| beat >= item.beat }
      offset = beat - segment.beat
      (segment.slope * offset + segment.seconds_per_beat) * offset + segment.time
    end

    private

    # Csound interpolates seconds per beat, not BPM. This is a direct port of
    # realtset()'s segment setup and realt()'s quadratic evaluation.
    def build_segments(entries)
      beat, bpm = entries.first
      result = [Segment.new(beat, 60.0 / bpm, 0.0, 0.0)]
      entries.drop(1).each do |next_beat, next_bpm|
        previous = result.last
        span = next_beat - previous.beat
        seconds_per_beat = 60.0 / next_bpm
        average = (seconds_per_beat + previous.seconds_per_beat) * 0.5
        previous.slope = (average - previous.seconds_per_beat) / span
        result << Segment.new(next_beat, seconds_per_beat, 0.0, average * span + previous.time)
      end
      result.each(&:freeze)
    end
  end
end
