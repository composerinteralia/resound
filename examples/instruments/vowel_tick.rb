module VowelPercussion
  # Registers scale the two vowel formants.
  REGISTERS = [0.35, 1, 2.8, 7].freeze
  VOWELS = [
    { f1: 300, f2: 870 }.freeze,    # oo
    { f1: 730, f2: 1_090 }.freeze,  # ah
    { f1: 530, f2: 1_840 }.freeze,  # eh
    { f1: 270, f2: 2_290 }.freeze   # ee
  ].freeze

  # A muted metallic stroke, with gentler modulation in the low register.
  class Tick < Csound::Instrument
    parameters :register, :f1, :f2, :dynamic, :position

    def define(note)
      envelope = expseg(0.001, 0.012, 1, note.duration - 0.012, 0.001, rate: :audio)
      first = note.f1 * note.register
      second = note.f2 * note.register
      metal = opcode(:vco2, 1, first * 0.71, 12) + opcode(:vco2, 1, first * 1.13, 12) +
        opcode(:vco2, 1, second * 0.89, 12)
      roughness = 0.5 * min(opcode(:sqrt, first / 600, rate: :init), 1)
      source = metal * noise(1) * roughness + noise(1) * (1 - roughness)
      vowel = opcode(:butbp, source, first, first * 0.15) + opcode(:butbp, source, second, second * 0.12) * 0.8
      cutoff = second * 1.5 * min(opcode(:sqrt, note.register, rate: :init), 1)
      smooth = opcode(:butlp, vowel, min(cutoff, 16_000))
      # Narrow low bands pass less energy; boost them so registers balance.
      sound = smooth * envelope * note.dynamic * 7 / opcode(:sqrt, note.register, rate: :init)
      out(*pan2(sound, note.position))
    end
  end
end
