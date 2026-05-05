# envelope.rb

Command-line envelope PDF generator. Pulls recipient info from Contacts or
manual entry, merges it into a LaTeX template, and compiles a print-ready PDF.
No GUI apps required.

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

**Search Contacts by name:**

```sh
envelope.rb "Jane Doe"
```

Fuzzy-matches against Contacts. If multiple people or addresses match, you
get a numbered pick-list in the terminal — no dialogs, no GUI.

**Enter manually:**

```sh
envelope.rb --manual
```

**Save PDF to a specific path:**

```sh
envelope.rb "Jane Doe" --output ~/Documents/jane_envelope.pdf
```

**Send straight to the printer:**

```sh
envelope.rb "Jane Doe" --print
```

This calls `lpr` with your default printer. To target a specific printer:

```sh
envelope.rb "Jane Doe" --print && lpr -P "Printer Name" ~/Desktop/envelope.pdf
```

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

## First-run permissions

macOS will prompt you to grant Terminal access to Contacts. Allow it.
If you accidentally denied it: System Settings → Privacy & Security → Contacts.
