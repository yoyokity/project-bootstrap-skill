---
name: project-bootstrap
description: Install developer toolchains and scaffold new projects across languages and frameworks (TypeScript and Go implemented; Python, Rust reserved). Handles where tools live — default C: locations or junctions to a user-chosen root on another drive — by discovering official install paths before installing, then auditing real disk writes afterwards. Use whenever the user wants to set up a dev environment, install or update node/npm/pnpm/yarn/bun or go, configure a toolchain, free up C: space by moving tool directories, scaffold a Vite/Next/Vue/Node/Nest or chi/Gin/Go project, or says things like "set up my machine", "create a project from scratch", "install the TypeScript stack", even if they never say "bootstrap".
---

# Project Bootstrap

Guides an AI agent through installing development toolchains and scaffolding projects, with an explicit choice about where files live.

The skill is generic and publishable: it contains no machine-specific facts. Per-machine state (last chosen root, last mapping table, proxy) lives in the user's own config directory and is created on first use.

## Non-negotiable rules

1. **Ask about install location before installing anything.** Never assume. Never skip the question because "it worked last time".
2. **Never write a toolchain to C: silently.** If the user picks default locations, that is their explicit choice; if they pick junctions and discovery fails, ask again instead of falling back.
3. **Discover paths online before creating junctions.** Paths change between versions. Do not trust a hardcoded table, including the ones in `assets/path-sources.json` — treat them as *last known* hints, not facts.
4. **Audit after installing.** Compare C: directory snapshots before and after. Any real directory not covered by a junction must be migrated and mapped.
5. **Verify with real commands.** A tool "installed successfully" only means the installer exited 0. Prove it with `--version`, `where`, and a real build/typecheck/test run.
6. **Keep this skill free of local facts.** No hardcoded user paths, no proxy notes, no "on this machine". Those go into the state files below.

## Workflow

### Phase 0 — Identify the target

Extract from the conversation: language, framework, package manager, extra services (DB, Docker). Ask only for what is missing. Do not interrogate the user about details that have an obvious default.

Read `references/languages/<lang>.md` and, once chosen, `references/frameworks/<lang>/<framework>.md`.

### Phase 1 — Ask install location (MANDATORY)

Ask exactly once per environment operation:

- **A. Default locations (C:)** — simple, no extra setup.
- **B. Junction to a custom root** — prefill `targetRoot` from `config.json` if a previous choice exists, so the user can press enter to reuse it.

Do not proceed until the answer is explicit. If the user picks B, continue to Phase 2.

### Phase 2 — Discover paths online (junction mode only)

1. Read `assets/path-sources.json` and select the tools this task touches.
2. Run `scripts/discover-paths.ps1 -Tools <csv>`. It fetches every probe URL and saves the raw responses under `%LOCALAPPDATA%\project-bootstrap\cache\`.
3. Read the cached responses and extract the current paths. Each entry in `path-sources.json` has an `extract` hint (`installer-script`, `docs-path-table`, `config-docs`, `env-command`) that tells you where to look.
4. Build the mapping table (C: path → target subdirectory) and diff it against `config.junction.mappings`. Highlight entries that are **new**, **changed**, or **no longer present**.
5. Show the table to the user and get confirmation before creating anything.

If discovery fails (no network, proxy down, every source unreachable), stop and ask:

- install to default C: locations after being warned about disk usage,
- retry after the user fixes connectivity,
- cancel.

Never cache-fallback silently. Raw responses are cached for evidence, not for offline installs.

### Phase 3 — Snapshot before installing

Run `scripts/snapshot-dirs.ps1 -Label before`. It records the top level of `%LOCALAPPDATA%`, `%APPDATA%`, and `%USERPROFILE%` with link types so later diffs can tell junctions apart from real directories.

### Phase 4 — Apply junctions before installing

Run `scripts/apply-junctions.ps1 -MappingsFile <file>`. It creates empty targets under the chosen root and links them. It is idempotent: existing correct junctions are skipped, real directories are migrated with `robocopy /MOVE` and then replaced.

Entries under protected app roots (e.g. `%ProgramFiles%\Go` for GOROOT) come from `config.junction.protectedMappings`. Apply them from an **elevated** shell with `-AllowProtectedRoots`; the script still refuses the protected root itself and the Windows tree.

### Phase 5 — Install

Follow the language guide (`references/languages/*.md`) for toolchain install and the framework guide for scaffolding. Prefer official installers and `create-*` CLIs over hand-written files.

### Phase 6 — Audit after installing

Run `scripts/snapshot-dirs.ps1 -Label after` and `scripts/audit-new-dirs.ps1`.

For every newly created **real** directory (not a junction) under the watched roots:

1. Decide whether it belongs to the toolchain (name, content, timestamps).
2. If yes, migrate it to the target root, replace it with a junction, and append the entry to `config.json`.
3. If no (unrelated software), leave it alone and note it in the report.

### Phase 7 — Verify

- `scripts/detect-env.ps1` again: the tool must resolve from the expected location.
- `scripts/verify-project.ps1 -Path <project>` for a scaffolded project: Node projects run whichever of typecheck/lint/test/build scripts exist; Go projects run `go vet`, `go build`, `go test`, and `gofmt -l`.
- Report what was installed, where it physically lives, which junctions exist, and how to undo.

## Routing table

| Language | Environment guide | Frameworks |
|---|---|---|
| TypeScript | `references/languages/typescript.md` | `frameworks/typescript/`: vite-react, nextjs, vue-vite, hono-api, nestjs |
| Python | `references/languages/python.md` (reserved) | — |
| Go | `references/languages/go.md` | `frameworks/go/`: chi, gin |
| Rust | `references/languages/rust.md` (reserved) | — |

Read only the rows you need. If the target language is not listed, say so and fall back to the language's official docs rather than inventing a guide.

## State files

| Path | Purpose | In git? |
|---|---|---|
| `%APPDATA%\project-bootstrap\config.json` | user-level: last target root, last mappings, proxy | no |
| `<project>\.project-bootstrap.json` | project-level override (targetRoot, enabled) | optional |
| `%LOCALAPPDATA%\project-bootstrap\cache\` | raw discovery responses + snapshots | no |

Read priority: project override > user config > ask.

`config.json` stores only decisions, never environment facts:

```json
{
  "version": 1,
  "junction": {
    "enabled": true,
    "targetRoot": "D:\\APP\\Programming\\Core",
    "mappings": [{ "c": "%LOCALAPPDATA%\\vite-plus", "target": "vite-plus" }],
    "protectedMappings": [{ "c": "%ProgramFiles%\\Go", "target": "goroot" }],
    "updatedAt": "2026-11-28T13:00:00Z"
  },
  "network": { "proxy": "http://127.0.0.1:7890" }
}
```

Environment facts (which node is on PATH, whether vp manages it, admin rights, free disk) are always detected live by `scripts/detect-env.ps1`.

`protectedMappings` holds links under protected app roots (GOROOT is the Go case). Applying them requires an elevated shell and `-AllowProtectedRoots`; they are kept separate from ordinary mappings so a routine non-elevated run never touches them.

## Update / upgrade rule

Any upgrade (`vp upgrade`, `npm i -g`, `pip install -U`, …) invalidates the previous path knowledge. Re-run **Phase 2, 3, and 6**: discover again, snapshot again, audit again. New directories get mapped; stale mappings get corrected. Skipping this because "it was installed before" is how toolchains end up half on C:.

## Adding a new language

1. Add `references/languages/<lang>.md` with: version policy, toolchain install, verification commands.
2. Add `references/frameworks/<lang>/<framework>.md` per framework (scaffold command, initial config, pitfalls, verification).
3. Add a tool entry in `assets/path-sources.json` with probe URLs and last-known paths.
4. Add one row to the routing table above.
5. Nothing else in this file needs to change.
