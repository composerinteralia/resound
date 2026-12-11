require "fileutils"
require "open3"
require "rbconfig"
require "tmpdir"
require_relative "test_helper"

class ExamplesTest < Minitest::Test
  PROJECT_ROOT = File.expand_path("..", __dir__)

  def test_all_rendering_examples_write_wav_files
    Dir.mktmpdir("csound-examples") do |directory|
      FileUtils.cp_r(File.join(PROJECT_ROOT, "examples"), directory)
      FileUtils.cp_r(File.join(PROJECT_ROOT, "lib"), directory)
      example_dir = File.join(directory, "examples")
      # live.rb is the sole example that intentionally plays to an audio device.
      examples = Dir.glob(File.join(example_dir, "*.rb")).reject do |path|
        File.basename(path) == "live.rb"
      end

      assert_equal 9, examples.length
      examples.each do |example|
        output, status = Open3.capture2e(RbConfig.ruby, example, "--render", chdir: directory)
        assert status.success?, "#{File.basename(example)} failed:\n#{output}"

        wave = File.join(directory, "#{File.basename(example, ".rb")}.wav")
        assert File.file?(wave), "#{File.basename(example)} did not create its WAV"
        assert_operator File.size(wave), :>, 44
        header = File.binread(wave, 12)
        assert_equal ["RIFF", "WAVE"], [header[0, 4], header[8, 4]]
      end
    end
  end
end
