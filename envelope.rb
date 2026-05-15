#!/usr/bin/env ruby
# envelope.rb — Generate a print-ready envelope PDF from a LaTeX template.
#
# Usage:
#   envelope.rb [options]
#   envelope.rb --name "Jane Doe" --street "123 Main St" --city Austin --state TX --zip 78701
#   echo '{"name":"Jane","street":"123 Main","city":"Austin","state":"TX","zip":"78701"}' | envelope.rb --json
#   envelope.rb --help

require "erb"
require "yaml"
require "tmpdir"
require "fileutils"
require "optparse"
require "json"
require "open3"

module Envelope
  # ---------------------------------------------------------------------------
  # Exit codes
  # ---------------------------------------------------------------------------

  EXIT_OK                 = 0
  EXIT_GENERAL            = 1
  EXIT_MISSING_DEPENDENCY = 2
  EXIT_CONFIG_ERROR       = 3
  EXIT_COMPILE_FAILED     = 4
  EXIT_ABORTED            = 130

  # ---------------------------------------------------------------------------
  # Paths
  # ---------------------------------------------------------------------------

  CONFIG_PATH   = File.expand_path("~/.config/envelope/config.yml")
  TEMPLATE_PATH = File.expand_path("~/.config/envelope/template.tex.erb")

  # ---------------------------------------------------------------------------
  # Errors
  # ---------------------------------------------------------------------------

  class ConfigError      < RuntimeError; end
  class CompileError     < RuntimeError; end
  class DependencyError  < RuntimeError; end
  class InputError       < RuntimeError; end

  # ---------------------------------------------------------------------------
  # Config
  # ---------------------------------------------------------------------------

  class Config
    attr_reader :return_address, :font_size, :envelope_size

    def self.load(path = nil)
      path ||= CONFIG_PATH
      unless File.exist?(path)
        raise ConfigError, "No config found at #{path}.\nCopy config.yml.example there and fill in your return address."
      end
      data = YAML.safe_load(File.read(path), symbolize_names: true)
      raise ConfigError, "Missing required key: return_address" unless data.key?(:return_address)
      new(data).freeze
    end

    def initialize(data)
      @return_address = data[:return_address].freeze
      @font_size      = data[:font_size] || 11
      @envelope_size  = data[:envelope_size] || "no10"
    end
  end

  # ---------------------------------------------------------------------------
  # Recipient
  # ---------------------------------------------------------------------------

  class Recipient
    attr_reader :name, :street, :city_line, :country

    def initialize(name:, street:, city_line:, country: nil)
      @name      = name
      @street    = street
      @city_line = city_line
      @country   = country
    end

    def address_lines
      [street, city_line, country].reject { |l| l.nil? || l.empty? }
    end
  end

  # ---------------------------------------------------------------------------
  # EnvelopeRenderer
  # ---------------------------------------------------------------------------

  class EnvelopeRenderer
    def render(recipient, config)
      unless File.exist?(TEMPLATE_PATH)
        raise ConfigError, "No template found at #{TEMPLATE_PATH}.\nCopy template.tex.erb there."
      end

      return_addr       = config.return_address
      recipient_name    = recipient.name
      recipient_address = recipient.address_lines
      font_size         = config.font_size
      envelope_size     = config.envelope_size

      erb = ERB.new(File.read(TEMPLATE_PATH), trim_mode: "-")
      erb.result(binding)
    end
  end

  # ---------------------------------------------------------------------------
  # PDFCompiler
  # ---------------------------------------------------------------------------

  class PDFCompiler
    def compile(tex_source, output_path)
      Dir.mktmpdir("envelope") do |tmpdir|
        tex_file = File.join(tmpdir, "envelope.tex")
        File.write(tex_file, tex_source)

        output, = Open3.capture2e(
          "pdflatex", "-interaction=nonstopmode",
          "-output-directory", tmpdir, tex_file
        )

        pdf = File.join(tmpdir, "envelope.pdf")
        unless File.exist?(pdf)
          $stderr.puts "\n--- pdflatex output ---\n#{output}\n-----------------------"
          raise CompileError, "pdflatex failed. See output above."
        end

        FileUtils.cp(pdf, output_path)
      end
    end
  end

  # ---------------------------------------------------------------------------
  # Library API
  # ---------------------------------------------------------------------------

  def self.generate(recipient:, config:, output:)
    check_pdflatex!
    tex = EnvelopeRenderer.new.render(recipient, config)
    PDFCompiler.new.compile(tex, output)
  end

  # ---------------------------------------------------------------------------
  # Helpers
  # ---------------------------------------------------------------------------

  def self.check_pdflatex!
    return if system("which pdflatex > /dev/null 2>&1")
    raise DependencyError, <<~MSG.chomp
      pdflatex not found. Install BasicTeX (smaller) or MacTeX (full):
        brew install --cask basictex    # ~100 MB
        brew install --cask mactex      # ~4 GB, everything included
      Then reload your shell and run:
        sudo tlmgr update --self && sudo tlmgr install envlab geometry
    MSG
  end

  def self.prompt(label, required: true)
    loop do
      print label
      value = $stdin.gets
      raise InputError, "Unexpected end of input (stdin closed)" unless value
      value = value.chomp
      return value unless value.empty?
      return nil unless required
      puts "  (required, cannot be blank)"
    end
  rescue Interrupt
    puts "\nAborted."
    exit(EXIT_ABORTED)
  end

  def self.say(msg, quiet:)
    puts msg unless quiet
  end

  def self.resolve_recipient(options)
    if options[:json_input]
      parse_json_recipient(options[:json_input])
    else
      prompt_recipient(options)
    end
  end

  def self.parse_json_recipient(raw)
    begin
      data = JSON.parse(raw)
    rescue JSON::ParserError => e
      raise InputError, "Invalid JSON: #{e.message}"
    end

    name   = data["name"]   or raise InputError, "Missing required field: name"
    street = data["street"] or raise InputError, "Missing required field: street"
    city   = data["city"]
    state  = data["state"]
    zip    = data["zip"]

    city_line = if city && state && zip
      "#{city}, #{state} #{zip}".strip
    elsif city || state || zip
      raise InputError, "Provide all of city, state, and zip together, or omit all three."
    else
      raise InputError, "Missing required fields: city, state, zip"
    end

    Recipient.new(name: name, street: street, city_line: city_line, country: data["country"])
  end

  def self.prompt_recipient(options)
    name   = options[:name]   || prompt("Recipient name:   ")
    street = options[:street] || prompt("Street address:   ")

    city  = options[:city]
    state = options[:state]
    zip   = options[:zip]

    city_line = if city && state && zip
      "#{city}, #{state} #{zip}".strip
    elsif city || state || zip
      raise InputError, "Provide all of --city, --state, and --zip together, or omit all three."
    else
      prompt("City, State ZIP:  ")
    end

    country = if options.key?(:country)
      options[:country]
    elsif $stdin.isatty
      prompt("Country (blank for US): ", required: false)
    end

    Recipient.new(name: name, street: street, city_line: city_line, country: country)
  end

  private_class_method :parse_json_recipient, :prompt_recipient
end

# ---------------------------------------------------------------------------
# CLI
# ---------------------------------------------------------------------------

if __FILE__ == $0
  options = {}

  OptionParser.new do |opts|
    opts.banner = "Usage: envelope.rb [options]"

    opts.separator ""
    opts.separator "Recipient fields (any omitted field will be prompted interactively):"
    opts.on("--name NAME",    "Recipient name")                                          { |v| options[:name]    = v }
    opts.on("--street ADDR",  "Street address")                                          { |v| options[:street]  = v }
    opts.on("--city CITY",    "City")                                                    { |v| options[:city]    = v }
    opts.on("--state STATE",  "State abbreviation")                                      { |v| options[:state]   = v }
    opts.on("--zip ZIP",      "ZIP code")                                                { |v| options[:zip]     = v }
    opts.on("--country NAME", "Country (omit for US)")                                   { |v| options[:country] = v }

    opts.separator ""
    opts.separator "Input modes:"
    opts.on("--json",         "Read recipient JSON from stdin (suppresses prompts)")     { options[:json_stdin] = true }
    opts.on("--input PATH",   "Read recipient JSON from file (suppresses prompts)")      { |v| options[:input]  = v }

    opts.separator ""
    opts.separator "Output control:"
    opts.on("--output PATH",  "Where to save the PDF (default: ~/Desktop/envelope.pdf)") { |v| options[:output] = v }
    opts.on("--open",         "Open the PDF after generating")                           { options[:open]  = true }
    opts.on("--print",        "Send to default printer instead of opening PDF")          { options[:print] = true }
    opts.on("--quiet",        "Suppress human-readable output")                          { options[:quiet] = true }
    opts.on("--json-output",  "Emit a JSON result on stdout")                            { options[:json_output] = true }

    opts.separator ""
    opts.separator "Config:"
    opts.on("--config PATH",  "Use alternate config file")                               { |v| options[:config] = v }

    opts.on("--help", "Show this help") { puts opts; exit }
  end.parse!

  emit_error = ->(msg, code) {
    if options[:json_output]
      puts JSON.generate(status: "error", message: msg, code: code)
    else
      $stderr.puts msg
    end
  }

  begin
    if options[:input] && options[:json_stdin]
      emit_error.("--input and --json are mutually exclusive.", Envelope::EXIT_GENERAL)
      exit(Envelope::EXIT_GENERAL)
    end

    if options[:input]
      path = File.expand_path(options[:input])
      raise Envelope::InputError, "No file found at #{path}" unless File.exist?(path)
      options[:json_input] = File.read(path)
    elsif options[:json_stdin]
      options[:json_input] = $stdin.read
    end

    quiet = options[:quiet] || options[:json_output]

    Envelope.check_pdflatex!

    config    = Envelope::Config.load(options[:config])
    recipient = Envelope.resolve_recipient(options)

    Envelope.say("\nRecipient: #{recipient.name}", quiet: quiet)
    recipient.address_lines.each { |l| Envelope.say("           #{l}", quiet: quiet) }

    output_path = options[:output] || File.expand_path("~/Desktop/envelope.pdf")
    Envelope.generate(recipient: recipient, config: config, output: output_path)

    Envelope.say("\nPDF saved to #{output_path}", quiet: quiet)

    if options[:open]
      system("open", output_path)
    elsif options[:print]
      system("lpr", output_path)
      Envelope.say("Sent to default printer.", quiet: quiet)
    end

    puts JSON.generate(status: "ok", pdf: output_path) if options[:json_output]
    exit(Envelope::EXIT_OK)

  rescue Envelope::DependencyError => e
    emit_error.(e.message, Envelope::EXIT_MISSING_DEPENDENCY)
    exit(Envelope::EXIT_MISSING_DEPENDENCY)

  rescue Envelope::ConfigError => e
    emit_error.(e.message, Envelope::EXIT_CONFIG_ERROR)
    exit(Envelope::EXIT_CONFIG_ERROR)

  rescue Envelope::CompileError => e
    emit_error.(e.message, Envelope::EXIT_COMPILE_FAILED)
    exit(Envelope::EXIT_COMPILE_FAILED)

  rescue Envelope::InputError => e
    emit_error.(e.message, Envelope::EXIT_GENERAL)
    exit(Envelope::EXIT_GENERAL)

  rescue => e
    emit_error.("Error: #{e.message}", Envelope::EXIT_GENERAL)
    exit(Envelope::EXIT_GENERAL)
  end
end
