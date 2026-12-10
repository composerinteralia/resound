require "fiddle/import"
require "open3"
require "rbconfig"

module Csound
  module Native
    # Signatures from Csound 7's csound.h. cs_float is a double in libcsound64.
    SIGNATURES = [
      "int csoundInitialize(int)",
      "void* csoundCreate(void*, const char*)",
      "void csoundDestroy(void*)",
      "void csoundReset(void*)",
      "int csoundSetOption(void*, const char*)",
      "void csoundSetMessageLevel(void*, int)",
      "int csoundStart(void*)",
      "int csoundCompileOrc(void*, const char*, int)",
      "int csoundGetInstrNumber(void*, const char*)",
      "double csoundEvalCode(void*, const char*)",
      "void csoundEvent(void*, int, void*, int, int)",
      "int csoundPerformKsmps(void*)",
      "double csoundGetSr(void*)",
      "long long csoundGetCurrentTimeSamples(void*)",
      "void csoundCreateMessageBuffer(void*, int)",
      "int csoundGetMessageCnt(void*)",
      "const char* csoundGetFirstMessage(void*)",
      "void csoundPopFirstMessage(void*)"
    ].freeze

    def self.api
      @api ||= load
    end

    def self.load
      library = open_library
      api = Module.new do
        extend Fiddle::Importer
        dlload library
        extern "int csoundGetVersion()"
      end

      version = api.csoundGetVersion
      unless (7000...8000).cover?(version)
        raise Error, "Csound 7 is required; loaded library reports version #{version}"
      end

      SIGNATURES.each { |signature| api.extern(signature) }
      api
    rescue Fiddle::DLError => error
      raise Error, "Could not bind the Csound 7 API: #{error.message}"
    end

    def self.open_library
      path = ENV.fetch("CSOUND_LIBRARY") { library_path }
      Fiddle.dlopen(path)
    rescue Fiddle::DLError => error
      raise Error, "Could not load Csound 7 from #{path}: #{error.message}"
    end

    # Finds the library the way a C extension's extconf.rb would: from
    # pkg-config's link flags for the `csound` package.
    def self.library_path
      flags, status = Open3.capture2("pkg-config", "--libs", "csound")
      unless status.success?
        raise Error, "pkg-config has no csound package. Install Csound 7 (macOS: brew install csound), " \
          "or set CSOUND_LIBRARY to its shared library path."
      end

      library_from_flags(flags)
    end

    # Turns pkg-config's link flags into a library path: a macOS framework
    # (`-F<dir> -framework <name>`) or a shared library (`-L<dir> -l<name>`).
    def self.library_from_flags(flags)
      if (framework = flags[/-framework (\S+)/, 1])
        return File.join(flags[/-F(\S+)/, 1], "#{framework}.framework", framework)
      end

      library = "lib#{flags[/-l(\S+)/, 1]}.#{RbConfig::CONFIG['SOEXT']}"
      directory = flags[/-L(\S+)/, 1]
      directory ? File.join(directory, library) : library
    end

    private_class_method :open_library, :library_path
  end
end
