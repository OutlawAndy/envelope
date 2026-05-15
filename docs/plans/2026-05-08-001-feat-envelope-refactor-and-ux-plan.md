---
title: "feat: Refactor envelope.rb into classes and add full CLI / automation UX"
type: feat
status: completed
date: 2026-05-08
origin: docs/brainstorms/code-and-ux-improvements.md
---

# feat: Refactor envelope.rb into classes and add full CLI / automation UX

## Overview

`envelope.rb` is currently a flat procedural script with no named flags, no structured output, and brittle interactive input. This plan refactors it into a small class hierarchy, adds named CLI flags for all recipient fields, and adds flags (`--quiet`, `--json-output`, `--config`, `--input`, `--json`) that make the script reliably invocable from Automator, Shortcuts, or Share Extensions — with no TTY required.

---

## Problem Frame

The script works well for one-off manual use but cannot be driven by a calling workflow without a TTY and screen-scraping. The core gaps:

1. Every field requires interactive input — no way to pre-supply recipient info
2. There is no structured output — callers must parse human-readable text
3. `abort` exits with code 1 regardless of failure cause
4. The `define_singleton_method` hack on a Struct instance is fragile and surprising
5. Config errors surface late (at render time) rather than at startup

---

## Requirements Trace

- R1. All recipient fields (name, street, city, state, zip, country) can be supplied via named flags
- R2. Any field not supplied by a flag falls back gracefully to an interactive prompt
- R3. A structured JSON result is optionally emitted on stdout on success and failure
- R4. Human-readable output can be fully suppressed via a `--quiet` flag
- R5. The script is invocable as a library (`require "envelope"`) by another Ruby process
- R6. Config errors surface at startup with a clear message, not silently at render time
- R7. A caller can point at an alternate config file via `--config PATH`
- R8. A caller can supply the full recipient as JSON on stdin or as a file via `--input PATH`
- R9. Exit codes are distinct and predictable for different failure causes
- R10. Interactive prompts re-ask on blank input and handle `^C` gracefully
- R11. `--open` is an explicit flag; `--output` with neither `--open` nor `--print` produces the file without any post-processing side effect

---

## Scope Boundaries

- No test suite added — this is a personal tool; the brainstorm does not request tests
- No split into multiple files — the script stays self-contained for easy symlink distribution
- No changes to `template.tex.erb` layout or `config.yml.example` schema
- No Contacts framework integration (was dropped; see git history)
- `--print` continues to call `lpr`; advanced printer targeting is out of scope

---

## Context & Research

### Relevant Code and Patterns

- `envelope.rb` — single-file script with all existing logic
- `template.tex.erb` — ERB template; variables it expects: `return_addr`, `recipient_name`, `recipient_address`, `envelope_size`, `font_size`
- `config.yml.example` — expected YAML shape: `return_address: {name:, lines:[]}`, `envelope_size:`, `font_size:`
- `Contact = Struct.new(:name, :label, :street, :city, :state, :zip, :country)` — current data carrier (to be replaced by `Recipient`)
- `define_singleton_method(:address_lines)` on line 49 — the hack being removed

### Institutional Learnings

- None on file yet for this project.

---

## Key Technical Decisions

- **Single file**: Keep everything in `envelope.rb`. The script is distributed by symlinking; splitting into multiple files would break that. Classes are defined at the top of the file; the `if __FILE__ == $0` guard wraps the main block at the bottom.
- **`Recipient` holds `city_line` as a raw string**: The current template renders `recipient_address` as an array of lines. `Recipient#address_lines` assembles that array from `street`, `city_line` (the combined "Austin, TX 78701" string, whether typed interactively or assembled from `--city`, `--state`, `--zip` flags), and `country`. This keeps the template unchanged.
- **Named flag assembly of city_line**: When `--city`, `--state`, and/or `--zip` flags are supplied, assemble them into `city_line` as `"#{city}, #{state} #{zip}".strip`. When the field is omitted entirely and not prompted, omit that line.
- **Config validation at load time**: `Config.load` raises a descriptive `RuntimeError` (caught at the top level) if `:return_address` is absent from the YAML. This replaces the silent `|| {}` fallback in `render_template`.
- **Exit codes**: Use `exit(N)` with defined constants rather than `abort` throughout. When `--json-output` is active, emit the JSON error before exiting.
- **Library exposure**: `module Envelope` wraps the classes. `Envelope.generate(recipient:, config:, output:)` is the public API for library consumers. The `if __FILE__ == $0` guard prevents the CLI block from running on `require`.
- **Output suppression vs. input mode**: `--quiet` is purely an output control — it suppresses human-readable lines but does not affect prompt behavior. `--json` and `--input PATH` are input-mode flags — they imply no-TTY operation and suppress all interactive prompts by definition, independent of `--quiet`. `--json-output` is purely output — it does not suppress prompts on its own.
- **Partial `city`/`state`/`zip` flags**: If any of the three are missing when flags are used, fall back to a single combined `prompt("City, State ZIP:")` rather than prompting for individual missing sub-fields. This keeps the interactive path simple and matches the current behavior.

---

## Open Questions

### Resolved During Planning

- **Should `--city`, `--state`, `--zip` be separate flags or a single `--city-line`?** → Separate flags, assembled into `city_line` at resolve time. This matches the brainstorm's example (`--city Austin --state TX --zip 78701`) and is more composable for automation callers.
- **What is the default behavior when no flags are given?** → Prompt interactively for every field (existing behavior, unchanged).
- **Should `--json` imply `--quiet`?** → Yes: when reading input from stdin JSON or a file, human-readable prompts are suppressed. `--quiet` and `--json-output` are independently controllable on the output side.
- **Single file vs. multi-file?** → Single file; see Key Technical Decisions.

### Deferred to Implementation

- Whether `--json` stdin input should also accept `--json-output` implicitly — leave for implementation judgment.

---

## Implementation Units

- U1. **Class decomposition: `Recipient`, `Config`, `EnvelopeRenderer`, `PDFCompiler`, `module Envelope`**

**Goal:** Replace the flat procedural structure with four focused classes and an `Envelope` module namespace. Eliminates the `define_singleton_method` hack, validates config at load time, exposes a library API, and wraps the CLI entrypoint in `if __FILE__ == $0`.

**Requirements:** R5, R6

**Dependencies:** None

**Files:**
- Modify: `envelope.rb`

**Approach:**
- Define `module Envelope` at the top; nest all classes inside it
- `Recipient` — plain Ruby class with `name`, `street`, `city_line`, `country` attrs. `#address_lines` returns the non-empty lines array. No Struct, no singleton methods.
- `Config` — class method `Config.load(path)` that reads YAML, raises `"Missing required key: return_address"` if absent, returns a frozen Config object with readers `#return_address`, `#font_size`, `#envelope_size`
- `EnvelopeRenderer` — `#render(recipient, config)` returns TeX source string. Moves the ERB logic from `render_template`
- `PDFCompiler` — `#compile(tex_source, output_path)` handles tmpdir, pdflatex invocation, and copy. Raises on failure rather than calling `abort`
- `Envelope.generate(recipient:, config:, output:)` — calls renderer then compiler; the library entry point
- Bottom of file: `if __FILE__ == $0 ... end` wrapping the CLI block (initially still calling `enter_manually`; subsequent units replace it)

**Patterns to follow:**
- Existing `render_template` and `compile_pdf` method bodies — port logic, don't redesign it
- Existing `check_pdflatex!` — keep as a module-level method, call it in `generate`

**Test scenarios:**
- Happy path: `Config.load` with a valid YAML path returns a config object with expected values
- Error path: `Config.load` with a YAML missing `:return_address` raises with a clear message
- Happy path: `Recipient#address_lines` omits blank fields and returns only non-empty lines
- Happy path: `EnvelopeRenderer#render` returns a non-empty string containing the recipient name
- Happy path: `Envelope.generate` end-to-end with a fixture YAML and a known recipient produces a PDF at the target path (integration — requires pdflatex)

**Verification:**
- `ruby -c envelope.rb` passes (syntax clean)
- Running `envelope.rb` with no flags still prompts interactively and produces a PDF (regression)
- `require "envelope"` in a one-liner works without raising or running the CLI block

---

- U2. **`prompt()` helper with blank-input validation and `^C` handling**

**Goal:** Replace bare `print` / `gets` calls with a `prompt(label, required: true)` helper that loops on empty input and surfaces a clean message on `Interrupt`.

**Requirements:** R10

**Dependencies:** U1

**Files:**
- Modify: `envelope.rb`

**Approach:**
- Define as a private module-level method inside `module Envelope` (or a `CLI` inner class if U3 extracts one)
- `required: true` → re-prompt with `"  (required, cannot be blank)"` on empty
- `required: false` → accept blank, return `nil`
- `rescue Interrupt` → `puts "\nAborted."` then `exit(130)` (SIGINT convention)

**Patterns to follow:**
- Existing `print` + `gets.chomp` pattern in `enter_manually`

**Test scenarios:**
- Happy path: non-empty input returns the value
- Edge case: empty input when `required: true` re-prompts (verifiable by unit test with stubbed `$stdin`)
- Edge case: blank string with `required: false` returns `nil`
- Error path: `Interrupt` raised mid-prompt exits with code 130 and prints "Aborted."

**Verification:**
- `enter_manually` (or its successor in U3) uses `prompt()` for all fields
- Pressing `^C` at any prompt exits gracefully without a Ruby backtrace

---

- U3. **Named CLI flags for all recipient fields, interactive fallback, and `--open` flag**

**Goal:** Add `--name`, `--street`, `--city`, `--state`, `--zip`, `--country` flags. When a flag is supplied, skip the prompt for that field. When omitted, fall back to `prompt()`. Replace `enter_manually` with a layered `resolve_recipient(options)` method. Also adds `--open` as an explicit post-processing flag.

**Requirements:** R1, R2, R11

**Dependencies:** U1, U2

**Files:**
- Modify: `envelope.rb`

**Approach:**
- Add flags to the `OptionParser` block
- `resolve_recipient(options)` checks each field: if `options[:name]` is set, use it; otherwise call `prompt("Recipient name:")`
- City/state/zip: if all three are set, assemble `city_line = "#{city}, #{state} #{zip}".strip`; if any are missing, fall back to a single `prompt("City, State ZIP:")` for the combined line (same as current behavior)
- Also add `--open` as an explicit flag (currently implicit default); document that `--output` with neither `--open` nor `--print` produces the file with no side effect

**Patterns to follow:**
- Existing `OptionParser` block in `envelope.rb:109-116`

**Test scenarios:**
- Happy path: all flags supplied → `resolve_recipient` returns a `Recipient` with no prompts
- Happy path: no flags → all fields prompted interactively
- Edge case: `--city` and `--state` supplied but `--zip` missing → falls back to combined prompt for city line
- Happy path: `--city Austin --state TX --zip 78701` → `city_line` is `"Austin, TX 78701"`

**Verification:**
- `envelope.rb --name "Jane Doe" --street "123 Main" --city Austin --state TX --zip 78701` completes without prompting and produces a PDF

---

- U4. **`--quiet` / `--porcelain` and `--json-output` flags**

**Goal:** Add output-control flags. `--quiet` suppresses all human-readable lines. `--json-output` emits a single JSON object to stdout on success or failure.

**Requirements:** R3, R4

**Dependencies:** U1, U3

**Files:**
- Modify: `envelope.rb`

**Approach:**
- Add a `say(msg, quiet:)` helper that skips `puts` when `quiet` is true
- Replace every `puts` in the CLI block with `say(..., quiet: options[:quiet])`
- On success, if `--json-output`: `puts JSON.generate({status: "ok", pdf: output_path})`; `require "json"` at the top
- Errors (raised from `Config.load`, `PDFCompiler#compile`, `check_pdflatex!`) should be caught at the top level and re-emitted as JSON when `--json-output` is set, then exit with the appropriate code. The specific exit code constants are defined in U7 — implement U4 and U7 together; the top-level rescue block depends on both

**Patterns to follow:**
- Existing `puts` calls in the CLI block

**Test scenarios:**
- Happy path: with `--quiet`, running to completion produces no stdout lines except possibly the JSON result
- Happy path: with `--json-output` on success, stdout contains exactly one line parseable as `{"status":"ok","pdf":"..."}` with the correct path
- Error path: with `--json-output` and a missing config, stdout contains `{"status":"error","message":"...","code":3}`
- Integration: `--quiet --json-output` together: only the JSON line is emitted

**Verification:**
- `envelope.rb --name ... --quiet --json-output 2>/dev/null | jq .status` outputs `"ok"`
- `envelope.rb --quiet` with full flags prints nothing to stdout until the PDF path line (which is also suppressed)

---

- U5. **`--config PATH` override flag**

**Goal:** Allow passing a custom config file path, enabling an Automator action to use a work or secondary return address without touching the default config.

**Requirements:** R7

**Dependencies:** U1

**Files:**
- Modify: `envelope.rb`

**Approach:**
- Add `--config PATH` to `OptionParser`
- Pass `options[:config]` to `Config.load`; `Config.load` defaults to `CONFIG_PATH` when `nil`

**Patterns to follow:**
- Existing `--output PATH` flag pattern

**Test scenarios:**
- Happy path: `--config /tmp/alt.yml` loads that file instead of the default
- Error path: `--config /nonexistent.yml` produces a clear "No config found at..." error

**Verification:**
- `envelope.rb --config ~/work-address.yml --name ...` uses the alternate return address in the output PDF

---

- U6. **Stdin / file JSON input mode (`--json`, `--input PATH`)**

**Goal:** Accept a full recipient JSON payload from stdin (`--json`) or a file (`--input PATH`), enabling Automator and Shortcuts to drive the script without any TTY interaction.

**Requirements:** R8

**Dependencies:** U1, U3

**Files:**
- Modify: `envelope.rb`

**Approach:**
- `--json`: reads `$stdin.read`, parses JSON, maps keys to `Recipient` fields. Requires all required fields to be present; otherwise exits with error.
- `--input PATH`: reads JSON from the given file; otherwise same as `--json`
- JSON schema: `{"name":"", "street":"", "city":"", "state":"", "zip":"", "country":""}` — `country` is optional
- `city_line` assembly from `city` + `state` + `zip` follows same rule as U3
- When `--json` or `--input` is active, interactive prompts are suppressed (no TTY needed)

**Patterns to follow:**
- `resolve_recipient` from U3 — JSON mode is a new resolution path in the same method

**Test scenarios:**
- Happy path: valid JSON on stdin with all required fields produces the correct `Recipient`
- Error path: JSON missing `name` exits with a clear message and non-zero code
- Error path: malformed JSON (not parseable) exits with a clear message
- Happy path: `--input address.json` reads from file and produces same result as stdin mode
- Edge case: `country` key absent in JSON → `country` is blank (treated as US, line omitted)

**Verification:**
- `echo '{"name":"Jane","street":"123 Main","city":"Austin","state":"TX","zip":"78701"}' | envelope.rb --json --quiet --json-output` completes non-interactively and emits `{"status":"ok","pdf":"..."}`

---

- U7. **Distinct exit codes**

**Goal:** Replace all `abort` calls with `exit(N)` using named constants, making failure cause machine-distinguishable.

**Requirements:** R9

**Dependencies:** U1, U4

**Files:**
- Modify: `envelope.rb`

**Approach:**
- Define constants inside `module Envelope`:
  - `EXIT_OK = 0`
  - `EXIT_GENERAL = 1`
  - `EXIT_MISSING_DEPENDENCY = 2`
  - `EXIT_CONFIG_ERROR = 3`
  - `EXIT_COMPILE_FAILED = 4`
  - `EXIT_ABORTED = 130` (SIGINT, from U2)
- Top-level rescue block maps exception classes to codes and emits JSON when `--json-output` is set
- `check_pdflatex!` raises a named exception (or exits 2 directly) instead of calling `abort`

**Patterns to follow:**
- Standard UNIX exit code conventions (0 success, 1 general, 2 misuse, 130 SIGINT)

**Test scenarios:**
- Happy path: successful run exits 0
- Error path: pdflatex not found → exits 2
- Error path: config missing → exits 3
- Error path: pdflatex compile failure → exits 4
- Integration: `--json-output` with a config error emits JSON with `"code":3` before exit

**Verification:**
- `echo $?` after each error scenario returns the expected code
- `--json-output` error JSON includes the `code` field matching the exit code

---

## System-Wide Impact

- **Interaction graph:** All output goes through `say()` (U4), so any future print site must use it. The top-level rescue block centralizes error emission.
- **Error propagation:** Classes raise `RuntimeError` (or a custom subclass) rather than calling `abort`. The CLI's top-level rescue translates them to exit codes and optionally JSON.
- **State lifecycle risks:** `PDFCompiler` uses `Dir.mktmpdir` — unchanged behavior; tmpdir is cleaned up on block exit.
- **API surface parity:** `Envelope.generate` and the CLI must accept the same recipient/config combination; they should share the same `EnvelopeRenderer` and `PDFCompiler` calls.
- **Unchanged invariants:** `template.tex.erb` variable names (`return_addr`, `recipient_name`, `recipient_address`, `envelope_size`, `font_size`) must remain unchanged. `Config.load` must continue to expose these same keys.

---

## Risks & Dependencies

| Risk | Mitigation |
|------|------------|
| `address_lines` assembly changes break template rendering | Keep `Recipient#address_lines` producing the same array shape the template already expects; add an integration check (manual smoke) |
| Partial city/state/zip flags produce a malformed city_line | Fall back to the combined prompt when any sub-field is missing; document this behavior |
| `--json` from stdin blocks when no data is piped | Only enter stdin-read mode when `--json` flag is explicitly set |
| Exit code conflicts with calling shell scripts that treat any non-zero as failure | Document exit codes in README; use conventional values (0/1/2/130) |

---

## Documentation / Operational Notes

- Update `README.md` usage section with examples for `--name`, `--json`, `--quiet`, `--json-output`, `--config`
- Update `README.md` "First-run permissions" section to remove the now-obsolete Contacts reference

---

## Sources & References

- **Origin document:** [docs/brainstorms/code-and-ux-improvements.md](docs/brainstorms/code-and-ux-improvements.md)
- Related code: `envelope.rb` (all logic), `template.tex.erb` (template variable contract)
- External docs: Ruby `OptionParser` stdlib, `JSON` stdlib
