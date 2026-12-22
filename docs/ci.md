# CI with zx84

This document records how the zx84 MCP server fits into the project’s CI flow
and what remains optional (packaging the server for other repositories).

## What zx84 needs

- **Node 22** (`mcp/server.ts` uses `import.meta.dirname` and runs through
  `tsx`; the repository’s deploy workflow already uses Node 22).
- **`pnpm install --frozen-lockfile`** in the zx84 checkout. `tsx` is a dev
  dependency, so `npx --no-install tsx mcp/server.ts` works after installation.
- **The +3 ROMs.** They are copyrighted and are *not* in the zx84 repository.
  `mcp/rom-fetch.ts` downloads the four `sinclair/plus3-*.rom` files from
  `https://zx84files.bitsparse.com/roms/` and caches them in
  `mcp/.cache/` (gitignored). CI must allow that host on the first run, or
  provide a warm `mcp/.cache` directory.
- **No display or terminal.** The MCP server is a stdio JSON-RPC process; the
  machine is headless. It does not need X11, a browser, or a PTY.

The smoke runner (`tools/zx84_smoke.py`) starts the server itself, so CI only
needs the checkout, its dependencies, and a writable ROM cache.

## What the workflow does

`.github/workflows/ci.yml` has two jobs:

1. **build-test** — installs Python and sjasmplus, runs `./build.sh` and the
   static unit tests.
2. **emulator-test** — a matrix with one runner per suite, so the wait is that
   of the longest suite. Each checks out zx84 into `zx84/`, installs its
   dependencies, builds the DSK images and runs one of:
   - `python3 tools/zx84_smoke.py --zx84 zx84`
   - `python3 tools/zx84_pip_test.py --zx84 zx84`
   - `python3 tools/zx84_edge_test.py --zx84 zx84`
   - `python3 tools/zx84_ansi.py --zx84 zx84`
   - `python3 tools/zx84_negative.py --zx84 zx84`

   A failure in one suite does not stop the others.

The sjasmplus binary, zx84's `node_modules` and the ROMs in `zx84/mcp/.cache`
are cached between runs. A new push to a pull request cancels the run in
progress; runs on `main` always finish.

### What keeps the suites quick

- The runners start the MCP server with `--fast`, which mixes no audio and
  draws each frame once. The Z80 cannot tell, so timing and memory are the
  same. A zx84 without the option ignores it and runs at about half the speed.
  `zx84_realworld.py --screenshots` leaves it off.
- A frame count in a test is a budget. `Smoke.settle` returns early once the
  BIOS is halted in `kbd_getchar` with the drive motor off, when nothing can
  change until a key is pressed. A program that polls the keyboard, such as
  `EDIT`, gets the whole budget. `zx84_smoke.py --fixed-waits` runs every
  budget in full, to rule the early return out when a check fails.

`tools/install-sjasmplus.sh` clones the pinned `v1.21.0` tag into
`build/sjasmplus-src` and prints the binary path, so the workflow can set
`SJASMPLUS` without a Windows-specific path.

`references/binaries/` is untracked, so CI builds a source-only disk. The
smoke runner always exercises `SMOKE.TXT` (from `src/test/smoke.txt`),
`PAGE.TXT` (from `src/test/page.txt`, the pagination fixture),
`HELLO16.TXT` on the 720K image (from `src/test/hello16.txt`),
`SMOKE.SUB` (from `src/test/smoke.sub`), `PARAM.SUB` (from
`src/test/param.sub`), the source-built `SUBMIT.COM`, `DATE.COM`,
`DISKTEST` (including the 16-bit block test), and the built-in
`ERA`/`REN` commands. PIP runs on source-only images, including the
list-device redirection and RAM disc checks. The external `RENAME.COM`
check uses a scratch copy when the reference binary is present.
The build also produces `build/cpm3-dist720.dsk`
(the 720K distribution) and `build/cpm3_720.dsk`
with `mkdsk.py --format 720k` for the 16-bit block test.

The zx84 checkout uses the current repository name,
`damieng-zx/zx84`. If it is private in a future org, add
`token: ${{ secrets.ZX84_TOKEN }}` to that `actions/checkout` step.

## Local equivalent

```bash
SJASMPLUS=$(tools/install-sjasmplus.sh) ./build.sh
python3 -m unittest discover -s tests -t .
python3 tools/zx84_smoke.py --zx84 ../zx84
python3 tools/zx84_pip_test.py --zx84 ../zx84
python3 tools/zx84_edge_test.py --zx84 ../zx84
python3 tools/zx84_ansi.py --zx84 ../zx84
python3 tools/zx84_negative.py --zx84 ../zx84
```

The suites write to different files under `build/`, so they can run at the same
time.

On Windows, keep using `build.cmd` and
`python tools\zx84_smoke.py --zx84 F:\src\zx\zx84`.

## Packaging options for zx84

We own zx84, so the setup can be published instead of duplicated in every
consumer’s workflow.

### 1. Composite action (recommended)

Add `.github/actions/setup-zx84-mcp/action.yml` in zx84:

```yaml
name: Setup zx84 MCP
description: Install zx84 dependencies and expose ZX84_DIR
runs:
  using: composite
  steps:
    - uses: actions/setup-node@v4
      with:
        node-version: '22'
    - run: corepack enable && pnpm install --frozen-lockfile
      shell: bash
      working-directory: ${{ github.action_path }}
    - run: echo "ZX84_DIR=${{ github.action_path }}" >> "$GITHUB_ENV"
      shell: bash
```

Consumers then use:

```yaml
- uses: damieng-zx/zx84/.github/actions/setup-zx84-mcp@main
- run: python3 tools/zx84_smoke.py --zx84 "$ZX84_DIR"
```

Advantages: versioned with zx84, no package registry, no extra checkout,
works with the same source tree. The ROM cache still lives under
`$ZX84_DIR/mcp/.cache`, which the caller can cache with `actions/cache`.
Composite actions do not share `node_modules` between jobs, so the
install runs once per job unless the caller caches it.

### 2. GHCR container image

Publish `ghcr.io/damieng-zx/zx84-mcp` containing Node, the zx84 source, and
`node_modules` (but **not** ROMs). Consumers run:

```yaml
- run: |
    docker run --rm -i \
      -v "$PWD/zx84-cache:/app/mcp/.cache" \
      -v "$PWD/build/cpm3-test.dsk:/cpm3-test.dsk:ro" \
      ghcr.io/damieng-zx/zx84-mcp \
      ...
```

This gives the most reproducible environment and removes Node setup from the
consumer, but adds image build/publish maintenance and a Docker dependency.
It is useful if several repositories need the emulator.

### 3. npm/GitHub Package

Publishing `@damieng-zx/zx84` to GitHub Packages is possible, but the current
`package.json` is `private`, has no `bin`/`exports`, and the MCP server imports
the TypeScript source directly. A publishable package needs:

- a `tsc` build of the MCP entry point (or a bundled `tsx` invocation),
- `bin`/`exports` entries,
- the browser build excluded from the package,
- a `publishConfig` for GitHub Packages,
- ROM fetching left as a runtime concern.

That is more work than a composite action and does not solve the ROM cache.
Use it only if non-GitHub CI consumers need an installable artifact.

## Caveats

- GitHub-hosted runners can reach the public ROM host; a locked-down
  self-hosted runner may need a pre-populated `zx84/mcp/.cache` or a mirror.
- ROMs must not be committed to either repository or baked into a public
  image.
- The workflow is intentionally a normal push/PR gate; `workflow_dispatch`
  allows a manual run.
- CI uses the tip of zx84's `main`, so a zx84 release can change or break a run
  without a commit here.
