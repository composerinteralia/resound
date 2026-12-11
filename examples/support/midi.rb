module Midi
  # One note from a MIDI file: when it starts and how long it lasts (in
  # quarter-note beats), its MIDI note number, and its velocity (1-127).
  Note = Data.define(:at, :duration, :key, :velocity)

  # One track: its name and its notes, in order.
  Track = Data.define(:name, :notes)

  # Reads a standard MIDI file into its tracks, with times in beats, and the
  # tempo changes as { beat => beats per minute }.
  def self.read(path)
    data = File.binread(path)
    raise ArgumentError, "#{path} is not a MIDI file" unless data.start_with?("MThd")

    _format, count, division = data[8, 6].unpack("n3")
    raise ArgumentError, "SMPTE time division isn't supported" if division >= 0x8000

    offset = 14
    tempos = {}
    tracks = Array.new(count) do
      raise ArgumentError, "malformed MIDI track" unless data[offset, 4] == "MTrk"

      length = data[offset + 4, 4].unpack1("N")
      events = data.byteslice(offset + 8, length)
      offset += 8 + length
      read_track(events, division, tempos)
    end
    [tracks, tempos.sort.to_h]
  end

  def self.read_track(events, division, tempos)
    position = 0
    tick = 0
    status = nil
    name = nil
    sounding = {}
    notes = []

    variable = lambda do
      value = 0
      loop do
        byte = events.getbyte(position)
        position += 1
        value = (value << 7) | (byte & 0x7f)
        break value if byte < 0x80
      end
    end

    while position < events.bytesize
      tick += variable.call
      byte = events.getbyte(position)
      if byte >= 0x80
        status = byte
        position += 1
      end

      case status
      when 0xff
        type = events.getbyte(position)
        position += 1
        length = variable.call
        payload = events.byteslice(position, length)
        position += length
        name ||= payload.force_encoding("UTF-8").scrub if type == 0x03
        if type == 0x51
          microseconds = (payload.getbyte(0) << 16) | (payload.getbyte(1) << 8) | payload.getbyte(2)
          tempos[tick.fdiv(division)] = 60_000_000.0 / microseconds
        end
      when 0xf0, 0xf7
        position += variable.call
      else
        kind = status & 0xf0
        first = events.getbyte(position)
        second = [0xc0, 0xd0].include?(kind) ? nil : events.getbyte(position + 1)
        position += second ? 2 : 1
        key = [status & 0x0f, first]
        if kind == 0x90 && second.positive?
          sounding[key] = [tick, second]
        elsif kind == 0x80 || (kind == 0x90 && second.zero?)
          start, velocity = sounding.delete(key)
          notes << Note.new(start.fdiv(division), (tick - start).fdiv(division), first, velocity) if start
        end
      end
    end

    Track.new(name, notes.sort_by(&:at))
  end
end
