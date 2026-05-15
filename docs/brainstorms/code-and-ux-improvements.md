# Code & UX Improvements Brainstorm

## Architecture

**1. Separate concerns into distinct classes**
Right now it's a flat procedural script. Split it into:
- `Recipient` — pure data object (name + address lines), no rendering logic
- `Config` — loads, validates, and exposes config values with sane defaults
- `EnvelopeRenderer` — takes a Recipient + Config, returns TeX source
- `PDFCompiler` — takes TeX source + output path, handles the tmpdir lifecycle
- `CLI` — parses options, resolves input mode, drives the pipeline

**2. Explicit input resolution pipeline**
Replace the `enter_manually` monolith with a layered input strategy:
```
CLI flags → environment variables → interactive prompt (fallback)
```
This makes every field individually addressable — useful for scripting and for partial inputs (e.g. "I know the name from the Share Extension, but still want to confirm the address").

**3. Exit codes and machine-readable errors**
Currently `abort` is used everywhere, which always exits 1 with a string. A proper CLI should use distinct exit codes and optionally emit structured output (JSON) for automation consumers.

---

## UX / CLI Interface

**4. Named flags for all recipient fields**
Accept the full recipient inline so a calling app never needs a TTY:
```sh
envelope.rb --name "Jane Doe" --street "123 Main St" --city "Austin" --state TX --zip 78701
```
Any omitted flag falls back to interactive prompt, so it's still friendly for humans. This is the key enabler for Share Extension / Automator.

**5. Piped/stdin JSON input mode**
For programmatic callers, accept a JSON payload on stdin:
```sh
echo '{"name":"Jane Doe","street":"123 Main","city":"Austin","state":"TX","zip":"78701"}' | envelope.rb --json
```
Or accept a file path: `--input address.json`. This gives Automator / Shortcuts a clean integration point.

**6. `--quiet` / `--porcelain` mode**
Suppress human-readable output and emit just the output path on stdout. Lets a calling workflow capture the PDF path without parsing chatty terminal output.

**7. Auto-open vs. auto-print as separate, composable flags**
Keep `--print` and add `--open` (explicit). Default with no flag: open. This lets you do `--output /tmp/x.pdf` without any side effects (useful for automation).

**8. Better interactive prompts**
The current bare `print` / `gets` is fragile — no readline, no blank-line validation. Replace with a small `prompt(label, required: true)` helper that re-asks on empty and handles `^C` gracefully.

---

## Extensibility for Automator / Share Extension

**9. Clean `--json-output` flag**
Emit a JSON result to stdout on completion:
```json
{"status":"ok","pdf":"/Users/andy/Desktop/envelope.pdf"}
```
On failure:
```json
{"status":"error","message":"pdflatex not found","code":2}
```
Automator and Shortcuts can consume this without screen-scraping.

**10. Make it invocable as a library, not just a script**
Wrap the main block in `if __FILE__ == $0` so another Ruby script (e.g. a Share Extension helper) can `require "envelope"` and call `Envelope.generate(recipient:, config:, output:)` directly.

**11. `--config PATH` override flag**
Let an Automator action point at a different config (e.g. a work return address vs. personal). Low-effort but very useful.

---

## Structural Quick Wins

**12. Remove the `define_singleton_method` hack**
`enter_manually` currently monkey-patches a singleton method onto a Struct instance to store the raw city_line. Replace with a plain `Recipient` class that holds `address_lines` as a first-class field — much cleaner.

**13. Validate config at load time, not at render time**
`render_template` silently falls back to `{}` if `:return_address` is missing. Validate required keys in `Config#load` and surface a clear error early.

---

## Suggested Priority Order

| Priority | Item |
|---|---|
| 1 | Named flags for all fields (#4) — unlocks everything else |
| 2 | `if __FILE__ == $0` guard + class decomposition (#1, #10) |
| 3 | `--quiet` / JSON output (#6, #9) |
| 4 | `prompt()` helper with validation (#8) |
| 5 | `--config` override (#11) |
| 6 | Stdin JSON mode (#5) |
