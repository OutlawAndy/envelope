#!/usr/bin/env ruby
# envelope.rb — Generate a print-ready envelope PDF from a LaTeX template.
#
# Usage:
#   envelope.rb --manual         # enter recipient info by hand
#   envelope.rb --help

require "erb"
require "yaml"
require "tmpdir"
require "fileutils"
require "optparse"

# ---------------------------------------------------------------------------
# Config
# ---------------------------------------------------------------------------

CONFIG_PATH = File.expand_path("~/.config/envelope/config.yml")
TEMPLATE_PATH = File.expand_path("~/.config/envelope/template.tex.erb")

def load_config
  unless File.exist?(CONFIG_PATH)
    abort <<~MSG
      No config found at #{CONFIG_PATH}.
      Copy config.yml.example there and fill in your return address.
    MSG
  end
  YAML.safe_load(File.read(CONFIG_PATH), symbolize_names: true)
end

Contact = Struct.new(:name, :label, :street, :city, :state, :zip, :country)

# ---------------------------------------------------------------------------
# Manual entry
# ---------------------------------------------------------------------------

def enter_manually
  print "Recipient name:   "
  name   = $stdin.gets.chomp
  print "Street address:   "
  street = $stdin.gets.chomp
  print "City, State ZIP:  "
  city_line = $stdin.gets.chomp
  print "Country (blank for US): "
  country = $stdin.gets.chomp

  Contact.new(name, "", street, "", "", "", country).tap do |c|
    # Store city_line raw — we'll use it directly in the template
    c.define_singleton_method(:address_lines) do
      lines = []
      lines << street unless street.empty?
      lines << city_line unless city_line.empty?
      lines << country unless country.empty?
      lines
    end
  end
end

# ---------------------------------------------------------------------------
# LaTeX compilation
# ---------------------------------------------------------------------------

def render_template(template_path, config, contact)
  return_addr = config[:return_address] || {}
  recipient_name    = contact.name
  recipient_address = contact.address_lines

  font_size = config[:font_size] || 11
  envelope_size = config[:envelope_size] || "no10"

  erb = ERB.new(File.read(template_path), trim_mode: "-")
  erb.result(binding)
end

def compile_pdf(tex_source, output_path)
  Dir.mktmpdir("envelope") do |tmpdir|
    tex_file = File.join(tmpdir, "envelope.tex")
    File.write(tex_file, tex_source)

    cmd = "pdflatex -interaction=nonstopmode -output-directory #{tmpdir} #{tex_file}"
    output = `#{cmd} 2>&1`

    pdf = File.join(tmpdir, "envelope.pdf")
    unless File.exist?(pdf)
      puts "\n--- pdflatex output ---\n#{output}\n-----------------------"
      abort "pdflatex failed. See output above."
    end

    FileUtils.cp(pdf, output_path)
  end
end

def check_pdflatex!
  return if system("which pdflatex > /dev/null 2>&1")
  abort <<~MSG
    pdflatex not found. Install BasicTeX (smaller) or MacTeX (full):
      brew install --cask basictex    # ~100 MB
      brew install --cask mactex      # ~4 GB, everything included
    Then reload your shell and run:
      sudo tlmgr update --self && sudo tlmgr install envlab geometry
  MSG
end

# ---------------------------------------------------------------------------
# Main
# ---------------------------------------------------------------------------

options = {}
OptionParser.new do |opts|
  opts.banner = "Usage: envelope.rb [options]"
  opts.on("--print",  "Send to default printer instead of opening PDF") { options[:print] = true }
  opts.on("--output PATH", "Where to save the PDF (default: ~/Desktop/envelope.pdf)") do |p|
    options[:output] = p
  end
  opts.on("--help", "Show this help") { puts opts; exit }
end.parse!

check_pdflatex!

config  = load_config
contact = enter_manually

puts "\nRecipient: #{contact.name}"
puts contact.address_lines.map { |l| "           #{l}" }.join("\n")

tex = render_template(TEMPLATE_PATH, config, contact)

output_path = options[:output] || File.expand_path("~/Desktop/envelope.pdf")
compile_pdf(tex, output_path)
puts "\nPDF saved to #{output_path}"

if options[:print]
  system("lpr #{output_path}")
  puts "Sent to default printer."
else
  system("open #{output_path}")
end
