require_relative "../lib/csound"

# "Daisy Bell" (Harry Dacre, 1892), sung by the computer, inspired by the 1961
# Bell Labs version by Max Mathews, et al.
#
#   ruby examples/daisy.rb            # plays through your audio device
#   ruby examples/daisy.rb --render   # renders daisy.wav

# How the voice forms vowels and consonants.
module Speech
  # One formant: its centre frequency (Hz), level (dB), and bandwidth (Hz).
  Formant = Data.define(:frequency, :level, :bandwidth) do
    def amplitude = 10**(level / 20.0)
  end

  def self.formants(*rows) = rows.map { |row| Formant.new(*row) }.freeze

  # Five formants per vowel, each [frequency, level, bandwidth].
  # Based on the tenor formant table in the Csound manual.
  VOWELS = {
    a:  formants([650, 0, 80], [1080, -6, 90], [2650, -7, 120], [2900, -8, 130], [3250, -22, 140]),
    ae: formants([620, 0, 80], [1660, -8, 90], [2430, -14, 120], [3200, -16, 130], [3580, -24, 140]),
    uh: formants([560, 0, 70], [1120, -8, 80], [2480, -15, 110], [2900, -16, 120], [3250, -26, 130]),
    er: formants([470, 0, 60], [1300, -10, 80], [1650, -10, 100], [2900, -18, 120], [3250, -26, 120]),
    e:  formants([400, 0, 70], [1700, -14, 80], [2600, -12, 100], [3200, -14, 120], [3580, -20, 120]),
    i:  formants([290, 0, 40], [1870, -15, 90], [2800, -18, 100], [3250, -20, 120], [3540, -30, 120]),
    o:  formants([400, 0, 40], [800, -10, 80], [2600, -12, 100], [2800, -12, 120], [3000, -26, 120]),
    u:  formants([350, 0, 40], [600, -20, 60], [2700, -17, 100], [2900, -14, 120], [3300, -26, 120]),
    # Voiced consonants that begin a syllable: brief targets the voice glides from.
    m:  formants([250, -6, 60], [1100, -30, 100], [2400, -30, 120], [2900, -34, 130], [3250, -40, 140]),
    n:  formants([250, -6, 60], [1700, -28, 100], [2600, -30, 120], [3200, -34, 130], [3500, -40, 140]),
    l:  formants([360, -3, 60], [1300, -16, 90], [2700, -20, 120], [2900, -24, 130], [3250, -30, 140]),
    r:  formants([420, -2, 60], [1250, -12, 90], [1500, -12, 100], [2900, -24, 130], [3250, -30, 140]),
    y:  formants([260, -2, 40], [2100, -14, 90], [3000, -16, 100], [3300, -20, 120], [3600, -30, 120]),
    w:  formants([300, -2, 40], [600, -22, 60], [2400, -26, 100], [2800, -28, 120], [3200, -34, 120])
  }.freeze

  # Where the formants head as the mouth closes for a consonant: at the lips
  # (b, p, f, v), the tongue tip (d, t, s, z), the back of the tongue (g, k),
  # or the hard palate ("sh", "j").
  LOCI = {
    lips:   formants([250, -6, 70], [800, -18, 100], [2200, -24, 140], [3000, -30, 150], [3300, -40, 160]),
    tip:    formants([250, -6, 70], [1800, -18, 100], [2700, -22, 140], [3200, -28, 150], [3500, -38, 160]),
    back:   formants([250, -6, 70], [1900, -16, 100], [2300, -18, 140], [3100, -28, 150], [3400, -38, 160]),
    palate: formants([300, -6, 70], [1900, -16, 100], [2500, -20, 140], [3200, -28, 150], [3500, -38, 160])
  }.freeze

  # A fricative's hiss: noise in a band around `centre`, `bandwidth` wide (Hz).
  Hiss = Data.define(:centre, :bandwidth, :level)

  # Consonants that aren't just a formant target. Each takes `length` seconds
  # and may have:
  #   locus:      where the formants glide from (onset) or to (coda)
  #   voiced:     the voice keeps humming quietly through it
  #   burst:      a ~10 ms puff as a closure opens
  #   aspiration: level of breath through the vocal tract, as in "p", "h"
  #   hiss:       a fricative's hiss
  Consonant = Data.define(:length, :locus, :voiced, :burst, :aspiration, :hiss) do
    def initialize(length:, locus: nil, voiced: false, burst: false, aspiration: nil, hiss: nil) = super
  end

  CONSONANTS = {
    b:  Consonant.new(length: 0.07, locus: :lips, voiced: true, burst: true),
    d:  Consonant.new(length: 0.07, locus: :tip, voiced: true, burst: true),
    g:  Consonant.new(length: 0.07, locus: :back, voiced: true, burst: true),
    p:  Consonant.new(length: 0.06, locus: :lips, burst: true, aspiration: 1.2),
    t:  Consonant.new(length: 0.06, locus: :tip, burst: true, aspiration: 1.2),
    k:  Consonant.new(length: 0.06, locus: :back, burst: true, aspiration: 1.2),
    f:  Consonant.new(length: 0.09, locus: :lips, hiss: Hiss.new(4500, 3000, 0.1)),
    v:  Consonant.new(length: 0.06, locus: :lips, voiced: true, hiss: Hiss.new(4000, 2500, 0.05)),
    s:  Consonant.new(length: 0.11, locus: :tip, hiss: Hiss.new(5500, 2200, 0.22)),
    z:  Consonant.new(length: 0.08, locus: :tip, voiced: true, hiss: Hiss.new(5200, 2000, 0.12)),
    sh: Consonant.new(length: 0.11, locus: :palate, hiss: Hiss.new(2800, 1400, 0.22)),
    j:  Consonant.new(length: 0.08, locus: :palate, voiced: true, burst: true, hiss: Hiss.new(2800, 1400, 0.15)),
    h:  Consonant.new(length: 0.12, aspiration: 1.0)
  }.freeze

  BURST = 0.012
  BREATH = 0.1

  # Builds a linseg through `keys`, each [target, hold, glide]: hold the value
  # the block picks from the target, then glide to the next one.
  def formant_path(keys)
    points = keys.flat_map do |target, hold, glide|
      value = yield(target)
      [value, hold, value, *glide]
    end
    linseg(*points)
  end

  # An envelope that is silent except for `events`, each a start time and a
  # list of [duration, level] steps. Events must be in order.
  def timeline(events)
    points = [0]
    now = 0
    events.each do |start, steps|
      points.push(start - now, 0) unless start.is_a?(Numeric) && now.is_a?(Numeric) && (start - now).abs < 1e-9
      steps.each { |duration, level| points.push(duration, level) }
      now = start + steps.sum(&:first)
    end
    points.push(0.001, 0) if points.length == 1
    linseg(*points, rate: :audio)
  end
end

# Sings one syllable. The note starts `lead` seconds before the beat so an
# onset consonant can sound before the vowel lands on it. Onset and coda are
# each a sound or a cluster such as [:k, :r] ("cr") or [:n, :t] ("nt").
class Voice < Csound::Instrument
  include Speech
  parameters :pitch, :vowels, onset: nil, coda: nil, dynamic: 0.3

  SINE = Csound.table(8192, 10, 1)
  # The rise of each FOF grain.
  RISE = Csound.table(1024, 19, 0.5, 0.5, 270, 0.5)

  def define(note)
    first, second = note.vowels.map { |vowel| VOWELS.fetch(vowel) }
    glide_in, glide_out = [note.onset, note.coda].map { |sounds| Array(sounds).filter_map { |sound| VOWELS[sound] }.first }
    onset, coda = [note.onset, note.coda].map { |sounds| Array(sounds).filter_map { |sound| CONSONANTS[sound] }.first }
    lead = onset ? onset.length : 0
    tail = coda ? coda.length : 0
    duration = note.duration

    # Voiced stops (b, d, g) begin with the mouth closed: a muffled hum with
    # the formants held where the closure is, then an abrupt release and a
    # quick slide into the vowel. Other consonants move the formants while
    # they sound.
    stop_in = onset && onset.burst && onset.voiced && !onset.hiss
    stop_out = coda && coda.burst && coda.voiced && !coda.hiss
    release = lead - BURST

    # Formants: from an onset locus and/or target, through the vowel (or two,
    # as in a diphthong, the first taking most of the note), to the coda.
    opening = []
    if stop_in
      opening << [LOCI.fetch(onset.locus), release, 0.045]
    elsif onset&.locus
      opening << [LOCI.fetch(onset.locus), lead * 0.4, lead * 0.6 + (onset.burst && !glide_in ? 0.02 : 0)]
    end
    opening << [glide_in, 0.04, 0.06] if glide_in
    closing = []
    closing << [glide_out, coda ? 0.06 : 0.1, coda&.locus && 0.03] if glide_out
    closing << [LOCI.fetch(coda.locus), tail, nil] if coda&.locus
    arrival = closing.any? ? (glide_out ? 0.07 : 0.03) : nil
    before = opening.sum { |_, hold, glide| hold + glide }
    after = arrival.to_f + closing.sum { |_, hold, glide| hold + glide.to_f }
    vowel_time = duration - before - after
    keys = opening
    if second
      keys << [first, vowel_time * 0.55, vowel_time * 0.3] << [second, vowel_time * 0.15, arrival]
    else
      keys << [first, vowel_time, arrival]
    end
    keys.concat(closing)

    formant_frequencies = (0..4).map { |index| formant_path(keys) { |target| target[index].frequency } }
    formant_bandwidths = (0..4).map { |index| formant_path(keys) { |target| target[index].bandwidth } }
    formant_levels = (0..4).map { |index| formant_path(keys) { |target| target[index].amplitude } }

    # The voice: silent (or a quiet hum, if voiced) through an onset
    # consonant, and closing off (or thinning to a hum) for a coda.
    start = if stop_in
      [[0.01, 0.15], [release - 0.01, 0.15], [0.005, 1]]
    elsif onset
      onset.voiced ? [[0.01, 0.25], [lead - 0.01, 0.25], [0.03, 1]] : [[lead, 0], [0.03, 1]]
    else
      [[0.05, 1]]
    end
    finish = if coda
      held = coda.voiced ? (coda.hiss ? 0.3 : 0.2) : 0
      [[0.03, held], [tail, held], [0.001, 0]]
    else
      [[0.07, 0]]
    end
    middle = duration - start.sum(&:first) - finish.sum(&:first)
    voicing = linseg(0, *start.flatten, middle, 0.85, *finish.flatten, rate: :audio)

    scoop = lead.zero? ? linseg(0.97, 0.07, 1, 1, 1) : linseg(1, lead, 1, 0.001, 0.97, 0.07, 1, 1, 1)
    vibrato = linseg(0, lead + 0.2, 0, 0.4, 1, 1, 1) * oscil(0.011, 5.3, SINE, rate: :control) + 1
    fundamental = pch(note.pitch) * scoop * vibrato
    voice = (0..4).map do |index|
      opcode(:fof, formant_levels[index], fundamental, formant_frequencies[index], 0,
        formant_bandwidths[index], 0.003, 0.02, 0.007, 60, SINE, RISE, duration)
    end.reduce(:+) * voicing * 0.25

    # Muffle the hum while a voiced stop is closed.
    if stop_in || stop_out
      cutoff = stop_in ? [400, release, 400, 0.005, 12_000] : [12_000]
      if stop_out
        closed = duration - finish.sum(&:first)
        cutoff.push(closed - (stop_in ? release + 0.005 : 0), 12_000, 0.02, 400)
      end
      voice = lowpass(voice, linseg(*cutoff))
    end

    # Breath through the same formants: the vocal tract shapes the noise of
    # an "h", the puff after "p", "t", or "k", and the burst as a closure opens,
    # so they all take the colour of the sounds around them.
    breath = (0..4).map do |index|
      reson(noise(1), formant_frequencies[index], formant_bandwidths[index] * 2, 2) * formant_levels[index]
    end.reduce(:+)

    closing = duration - tail
    airflow, hisses = [], []
    if onset
      if onset.burst
        level = onset.voiced ? 0.15 : 0.6
        airflow << [onset.voiced ? lead - BURST : 0, [[0.003, level], [BURST - 0.003, level * 0.3]]]
      end
      if onset.aspiration
        from = onset.burst ? BURST : 0
        level = onset.aspiration
        airflow << [from, [[(lead - from) * 0.5, level], [(lead - from) * 0.5, level], [0.04, 0]]]
      elsif onset.burst
        airflow.last[1] << [0.01, 0]
      end
      hisses << [0, [[lead * 0.6, 1], [lead * 0.4, 1], [0.02, 0]], onset.hiss] if onset.hiss
    end
    if coda
      if coda.burst
        at = coda.hiss ? closing + 0.02 : duration - 0.03
        level = coda.voiced ? 0.1 : 0.25
        steps = [[0.003, level], [BURST - 0.003, level * 0.3]]
        steps += coda.aspiration ? [[0.005, coda.aspiration * 0.4], [0.03 - BURST - 0.005, 0]] : [[0.01, 0]]
        airflow << [at, steps]
      end
      hisses << [closing, [[tail * 0.4, 1], [tail * 0.4, 1], [tail * 0.2, 0]], coda.hiss] if coda.hiss
    end

    noises = hisses.map do |start, steps, hiss|
      bandpass(noise(1), hiss.centre, hiss.bandwidth) * timeline([[start, steps]]) * hiss.level
    end
    noises << breath * timeline(airflow) * BREATH if airflow.any?

    sound = noises.reduce(voice) { |sum, noise| sum + noise }
    out(*pan2(sound * note.dynamic, 0.5))
  end
end

# A soft, reedy accompaniment: plucked bass notes and chords.
class Accompaniment < Csound::Instrument
  parameters :pitch, :dynamic, position: 0.5

  REED = Csound.table(8192, 10, 1, 0.4, 0.3, 0.15, 0.1, 0.05, 0.04)

  def define(note)
    frequency = pch(note.pitch)
    shape = expseg(0.001, 0.008, 1, note.duration - 0.008, 0.02, rate: :audio)
    sound = lowpass(oscil(1, frequency, REED), 2200) * shape * note.dynamic
    out(*pan2(sound, note.position))
  end
end

BEATS_PER_SECOND = 138 / 60.0

# Sings one syllable whose vowel starts on the beat `at`. Onset and coda are
# a Speech::VOWELS target the voice glides from or to (m, n, l, r, y, w), one
# of Speech::CONSONANTS, or a cluster of both in spoken order (`[:k, :r]`,
# `[:n, :t]`).
# An onset consonant starts just before the beat. Called inside the score.
def sing(at:, beats:, pitch:, vowels:, onset: nil, coda: nil)
  [[onset, :onset], [coda, :coda]].each do |sounds, position|
    sounds = Array(sounds)
    unknown = sounds.reject { |sound| Speech::VOWELS.key?(sound) || Speech::CONSONANTS.key?(sound) }
    raise ArgumentError, "unknown sound #{unknown.first.inspect}" if unknown.any?

    kinds = sounds.map { |sound| Speech::CONSONANTS.key?(sound) ? :consonant : :glide }
    allowed = position == :onset ? [[:consonant], [:glide], [:consonant, :glide]] : [[:glide], [:consonant], [:glide, :consonant]]
    raise ArgumentError, "#{position} #{sounds.inspect} isn't a supported cluster" unless sounds.empty? || allowed.include?(kinds)
  end
  lead = Speech::CONSONANTS[Array(onset).find { |sound| Speech::CONSONANTS.key?(sound) }]&.length.to_f * BEATS_PER_SECOND
  note(Voice, at: at - lead, duration: beats - 0.08 + lead, pitch:, vowels:, onset:, coda:)
end

# The chorus, one syllable per row: text, pitch, beats, onset, vowels, and
# coda (the sound that ends it). A row with no pitch is a rest.
CHORUS = [
  ["Dai",    8.09, 3, :d,  [:e, :i]],       ["sy",    8.06, 3, :z,  [:i]],
  ["Dai",    8.02, 3, :d,  [:e, :i]],       ["sy",    7.09, 3, :z,  [:i]],
  ["give",   7.11, 1, :g,  [:i], :v],       ["me",    8.01, 1, :m,  [:i]],        ["your",  8.02, 1, :y,  [:o], :r],
  ["an",     7.11, 2, nil, [:ae], :n],      ["swer",  8.02, 1, :s,  [:er], :r],
  ["do",     7.09, 5, :d,  [:u]],           [nil,     nil,  1],
  ["I'm",    8.04, 3, nil, [:a, :i], :m],   ["half",  8.09, 3, :h,  [:ae], :f],
  ["cra",    8.06, 3, [:k, :r], [:e, :i]],       ["zy",    8.02, 3, :z,  [:i]],
  ["all",    7.11, 1, nil, [:o], :l],       ["for",   8.01, 1, :f,  [:o], :r],    ["the",   8.02, 1, :d,  [:uh]],
  ["love",   8.04, 2, :l,  [:uh], :v],      ["of",    8.06, 1, nil, [:uh], :v],
  ["you",    8.04, 4, :y,  [:u]],           [nil,     nil,  1],                   ["It",    8.06, 1, nil, [:i], :t],
  ["won't",  8.07, 1, :w,  [:o, :u], [:n, :t]],   ["be",    8.06, 1, :b,  [:i]],        ["a",     8.04, 1, nil, [:uh]],
  ["sty",    8.09, 2, :s,  [:a, :i]],       ["lish",  8.06, 1, :l,  [:i], :sh],
  ["mar",    8.04, 1, :m,  [:ae]],           ["riage", 8.02, 3, :r,  [:i], :j],    [nil,     nil,  1],
  ["I",      8.04, 1, nil, [:a, :i]],
  ["can't",  8.06, 2, :k,  [:ae], [:n, :t]],      ["af",    8.02, 1, nil, [:ae]],
  ["ford",   7.11, 2, :f,  [:o], [:r, :d]],       ["a",     8.02, 1, nil, [:uh]],
  ["car",    7.11, 1, :k,  [:ae]],           ["riage", 7.09, 4, :r,  [:i], :j],    ["But",   8.01, 1, :b,  [:uh], :t],
  ["you'll", 8.02, 2, :y,  [:u], :l],       ["look",  8.06, 1, :l,  [:u], :k],
  ["sweet",  8.04, 2, [:s, :w], [:i], :t],       ["up",    7.09, 1, nil, [:uh], :p],
  ["on",     8.02, 2, nil, [:o], :n],       ["the",   8.06, 1, :d,  [:uh]],
  ["seat",   8.04, 1, :s,  [:i], :t],       ["of",    8.06, 1, nil, [:uh], :v],   ["a",     8.07, 1, nil, [:uh]],
  ["bi",     8.09, 1, :b,  [:a, :i]],       ["cy",    8.06, 1, :s,  [:i]],        ["cle",   8.02, 1, :k,  [:uh], :l],
  ["built",  8.04, 2, :b,  [:i], [:l, :t]],       ["for",   8.06, 1, :f,  [:o], :r],
  ["two",    8.02, 6, :t,  [:u]]
].freeze

# One chord per bar of 3/4: a bass note on the downbeat, then the chord twice.
CHORDS = {
  D:  [6.02, [7.06, 7.09, 8.02]], G:  [6.07, [7.07, 7.11, 8.02]], A7: [6.09, [7.07, 7.09, 8.01]],
  Bm: [6.11, [7.06, 7.11, 8.02]], E7: [6.04, [7.08, 7.11, 8.02]]
}.freeze
BARS = %i[D D D D G G D D A7 A7 D Bm E7 E7 A7 A7 A7 A7 D D D G A7 A7 D A7 D A7 D A7 D D].freeze
INTRO = 2

Csound.score(sample_rate: 44_100, ksmps: 16, channels: 2) do
  # A steady waltz that slows over the last two bars.
  total = (INTRO + BARS.length) * 3
  tempo(0 => 138, total - 6 => 138, total => 84)

  (%i[D D] + BARS).each_with_index do |name, bar|
    bass, chord = CHORDS.fetch(name)
    last = bar == INTRO + BARS.length - 1
    note(Accompaniment, at: bar * 3, duration: last ? 4 : 2.5, pitch: bass, dynamic: 0.16)
    (last ? [1] : [1, 2]).each do |beat|
      chord.each_with_index do |pitch, index|
        note(Accompaniment, at: bar * 3 + beat, duration: last ? 3.5 : 0.9, pitch:,
          dynamic: 0.035, position: 0.35 + index * 0.15)
      end
    end
  end

  beat = INTRO * 3
  CHORUS.each do |_text, pitch, beats, onset, vowels, coda|
    sing(at: beat, beats:, pitch:, vowels:, onset:, coda:) if pitch
    beat += beats
  end
end.run
