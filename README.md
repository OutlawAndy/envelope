# envelope.rb

Command-line envelope PDF generator. Enter recipient info manually, merge it
into a LaTeX template, and compile a print-ready PDF. No GUI apps required.

---

## Requirements

**Ruby** — ships with macOS, no install needed.

**pdflatex** — install via Homebrew:

```sh
brew install --cask basictex      # ~100 MB, recommended
# or
brew install --cask mactex        # ~4 GB, full TeX distribution
```

After install, reload your shell, then grab the two needed LaTeX packages:

```sh
sudo tlmgr update --self
sudo tlmgr install helvet geometry textpos
```

---

## Setup

```sh
mkdir -p ~/.config/envelope

# Copy the config and fill in your return address
cp config.yml.example ~/.config/envelope/config.yml
$EDITOR ~/.config/envelope/config.yml

# Copy the template (edit if you want to tweak the layout)
cp template.tex.erb ~/.config/envelope/template.tex.erb

# Make the script executable
chmod +x envelope.rb
```

Optionally symlink it somewhere on your PATH:

```sh
ln -s /path/to/envelope.rb /usr/local/bin/envelope
```

---

## Usage

**Enter recipient info interactively:**

```sh
envelope.rb
```

Prompts for name and address. Any field you supply as a flag is skipped.

**Supply recipient via flags (no prompts):**

```sh
envelope.rb --name "Jane Doe" --street "123 Main St" --city Austin --state TX --zip 78701
```

**Supply recipient as JSON on stdin:**

```sh
echo '{"name":"Jane Doe","street":"123 Main St","city":"Austin","state":"TX","zip":"78701"}' \
  | envelope.rb --json
```

**Supply recipient from a JSON file:**

```sh
envelope.rb --input ~/address.json
```

JSON schema: `name`, `street`, `city`, `state`, `zip` are required; `country` is optional.

**Open the PDF after generating:**

```sh
envelope.rb --open
```

**Save PDF to a specific path:**

```sh
envelope.rb --output ~/Documents/jane_envelope.pdf
```

`--output` alone writes the file with no other side effect (no auto-open).

**Send straight to the printer:**

```sh
envelope.rb --print
```

This calls `lpr` with your default printer.

**Suppress human-readable output:**

```sh
envelope.rb --name "Jane Doe" ... --quiet
```

**Emit a JSON result (for Automator / Shortcuts):**

```sh
envelope.rb --name "Jane Doe" ... --json-output
# stdout: {"status":"ok","pdf":"/Users/andy/Desktop/envelope.pdf"}
```

On failure: `{"status":"error","message":"...","code":3}`

**Use an alternate config file (e.g. a work return address):**

```sh
envelope.rb --config ~/work-envelope.yml --name "Jane Doe" ...
```

**Exit codes:**

| Code | Meaning             |
|------|---------------------|
| 0    | Success             |
| 1    | General error       |
| 2    | pdflatex not found  |
| 3    | Config error        |
| 4    | PDF compile failed  |
| 130  | Aborted (^C)        |

---

## Customising the layout

`envelope.tex.erb` is plain ERB — the variables available inside it are:

| Variable             | Type           | Description                        |
|----------------------|----------------|------------------------------------|
| `return_addr`        | Hash           | `:name` and `:lines` from config   |
| `recipient_name`     | String         | Full name                          |
| `recipient_address`  | Array<String>  | Address lines                      |
| `envelope_size`      | String         | `no10`, `a4dl`, `c5`, `no9`        |
| `font_size`          | Integer        | pt size from config                |

The `textpos` package places blocks at absolute coordinates on the page, so
adjusting position is just changing the `(x, y)` arguments to `\begin{textblock*}`.

---

## Using as a library

Another Ruby script can `require "envelope"` and call `Envelope.generate` directly without the CLI:

```ruby
require "/path/to/envelope"

config    = Envelope::Config.load
recipient = Envelope::Recipient.new(
  name:      "Jane Doe",
  street:    "123 Main St",
  city_line: "Austin, TX 78701"
)
Envelope.generate(recipient: recipient, config: config, output: "/tmp/envelope.pdf")
```
