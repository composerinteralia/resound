require "optparse"

module Csound
  # Decides from command-line arguments whether to play a score or render it,
  # so a piece can end with `score.run`:
  #
  #   ruby piece.rb                  # renders piece.wav in the current directory
  #   ruby piece.rb -o take2.wav     # renders to another file
  #   ruby piece.rb --play           # plays through the audio device
  #   ruby piece.rb --verbose        # either, printing Csound's messages
  class Runner
    attr_reader :output

    def initialize(score, path: nil, argv: ARGV, program: $PROGRAM_NAME)
      @score = score
      @output = path || "#{File.basename(program, ".*")}.wav"
      @play = false
      @verbose = false

      parser = parser(program)
      extra = parser.parse(argv)
      abort "unexpected argument: #{extra.join(" ")}\n#{parser}" if extra.any?
    rescue OptionParser::ParseError => error
      abort "#{error.message}\n#{parser}"
    end

    def run
      if play?
        @score.play(verbose: verbose?)
      else
        path = @score.render(output, verbose: verbose?)
        puts path
        path
      end
    end

    def play? = @play

    def verbose? = @verbose

    private

    def parser(program)
      OptionParser.new do |options|
        options.banner = "Usage: ruby #{File.basename(program)} [options]"
        options.on("-o", "--output PATH", "Render to PATH (default: #{@output})") { |path| @output = path }
        options.on("-p", "--play", "Play through the audio device instead of rendering") { @play = true }
        options.on("-v", "--verbose", "Print Csound's messages and each note as it starts") { @verbose = true }
        options.on("-h", "--help", "Show this help") do
          puts options
          exit
        end
      end
    end
  end
end
