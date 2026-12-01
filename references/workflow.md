# Workflow reference

Detailed expansion of the phases in `SKILL.md`. Read this when a phase needs clarification or when something fails.

## Phase 0 — Identify the target

Goal: know exactly what to install and scaffold before asking anything else.

Collect, in order of preference:

1. From the conversation — language, framework, package manager, extras (database, Docker, auth).
2. From the project directory — an existing `package.json`, `pyproject.toml`, `go.mod`, `Cargo.toml`.
3. By asking — only the genuinely ambiguous choices.

Do not ask "which Node version?" when the user just wants a working stack. Use the language guide's default policy.

Output of this phase: a one-line target statement, e.g. `TypeScript + Vite + React + pnpm, new empty directory`.

## Phase 1 — Install location gate

This is a hard gate. Two outcomes:

- **Default locations.** The toolchain writes wherever it normally would (typically under `%LOCALAPPDATA%`). No junctions, no discovery, no audit needed — but still report where things landed.
- **Junction mode.** Continue with Phases 2–4, 6.

Ask with the exact options from `SKILL.md` Phase 1. Prefill the previous `targetRoot` when `config.json` has one, and say so in the question text so the user knows pressing enter is safe.

If the user says "you decide": default to junction mode only if they previously chose it; otherwise default to default locations and say why.

## Phase 2 — Path discovery

Steps:

1. Select tool keys from `assets/path-sources.json` based on Phase 0. Installing Node tooling → `vite-plus` + `node-ecosystem`. Do not probe Python when installing TypeScript.
2. Run `scripts/discover-paths.ps1 -Tools vite-plus,node-ecosystem`.
3. The script writes each response to `%LOCALAPPDATA%\project-bootstrap\cache\discovery\<tool>\<slug>.txt` and prints a JSON index with `status`, `url`, `savedTo`.
4. Read the saved files. Follow the `extract` hint per entry:
   - `installer-script` — search for path construction (`LOCALAPPDATA`, `APPDATA`, `USERPROFILE`, `Join-Path`, `$env:`).
   - `docs-path-table` — locate the table of directories; capture both defaults and env-var overrides.
   - `config-docs` — locate the documented default and the env var that overrides it.
   - `env-command` — run the tool's own `env`/`config` command if it is installed.
5. Produce a proposed mapping table:

   | C: path | Target subdir | Evidence | Status |
   |---|---|---|---|
   | `%LOCALAPPDATA%\vite-plus` | `vite-plus` | global-cli table, line N | unchanged |
   | `%LOCALAPPDATA%\npm-cache` | `npm-cache` | npm folders doc | new |

6. Diff against `config.junction.mappings` and mark `new` / `changed` / `removed`.
7. Present the table to the user. Do not create junctions before confirmation.

### Discovery failure

Any of: no network, proxy rejects, all probes return non-2xx, fetched content does not contain the expected paths.

Report the concrete failure (URL + status/exception). Then ask the three-way choice from `SKILL.md`. If the user chooses default locations, log clearly in the final report that junctions were skipped due to discovery failure.

## Phase 3 — Pre-install snapshot

```powershell
scripts/snapshot-dirs.ps1 -Label before
```

Watches `%LOCALAPPDATA%`, `%APPDATA%`, `%USERPROFILE%` (top level only) and records name, full path, link type, last write time. Keep the output; Phase 6 diffs against it.

## Phase 4 — Apply junctions

```powershell
scripts/apply-junctions.ps1 -MappingsFile <path to confirmed mapping json>
```

Behaviour per entry:

- target missing → create under `targetRoot`
- link missing → create junction
- link is a junction to the right target → skip
- link is a junction to a wrong target → warn, do not touch
- link is a real directory → `robocopy /MOVE` to target, then replace with junction
- link is a file → warn, do not touch

Non-empty real directories are only migrated after the confirmation in Phase 2, so this step should never surprise the user.

## Phase 5 — Install

Use the language guide. Key rules:

- Prefer vendor installers (`irm … | iex` for vp) or official `create-*` CLIs.
- Run with the environment that will actually be used; do not install under a different shell than the one the user will use.
- Record the installer's own output (versions, paths it reports) for the final report.
- If an installer requires elevation and the shell is not elevated, say so and give the exact command to run in an elevated terminal instead of failing obscurely.

## Phase 6 — Post-install audit

```powershell
scripts/snapshot-dirs.ps1 -Label after
scripts/audit-new-dirs.ps1
```

The audit lists directories that appeared in the after snapshot and are **real directories**, not junctions, excluding known-unrelated names. For each:

- related to the toolchain → migrate + junction + append to config
- unrelated (other apps updating in the background) → ignore and note
- suspicious (large, unknown) → report to the user, do not delete

### Migration procedure for an unmapped directory

1. Ensure no process holds files in it (`Get-Process | Where-Object { $_.Path -like "$dir*" }`).
2. `robocopy "<dir>" "<target>" /E /MOVE /NFL /NDL /NJH /NJS`
3. `Remove-Item -LiteralPath "<dir>" -Force` (it should be empty)
4. `New-Item -ItemType Junction -Path "<dir>" -Target "<target>"`
5. Append to `config.json` mappings.

## Phase 7 — Verify

Run, in this order:

1. `scripts/detect-env.ps1` — confirm tool resolution and versions.
2. For junction mode: `Get-Item <each link> -Force | Select LinkType, Target` — every link must be a junction pointing at the chosen root.
3. For a scaffolded project: `scripts/verify-project.ps1 -Path <project>` — detects `package.json` (Node scripts) or `go.mod` (vet/build/test/gofmt).
4. A real smoke test when the framework has a dev server (start, curl the URL, stop).

Report template:

```
Installed:   vp 1.8.0, node 26.13.1, npm 11.20.0, pnpm 12.23.0, yarn 4.19.0, bun 1.4.5
Locations:   C:\...\vite-plus (junction) -> D:\...\vite-plus   [all data on D:]
Project:     D:\...\my-app (Vite+React) — typecheck/lint/build passed
C: audit:    no unmapped directories (checked <n> entries)
Undo:        vp implode; then delete junctions and target root
```

## Update / upgrade branch

Triggered by: `vp upgrade`, `npm i -g <pkg>`, `pip install -U`, `cargo install`, a Go MSI or `winget upgrade`, a `go.mod` `go` directive bump, framework major upgrade.

Do not assume the previous mapping still holds. Run Phase 2 (rediscover), Phase 3 (snapshot), Phase 5 (upgrade), Phase 6 (audit). If a probe now points to a different directory, treat it as `new` in the diff and map it.

## Undo

For vp-managed toolchains: `vp implode` removes vp and its data. In junction mode this empties the target directory but leaves the junction in place; afterwards run `scripts/apply-junctions.ps1` to either recreate (empty) junctions for a future reinstall or delete the links and the target root. Delete links with `cmd /c rmdir "<link>"` — PowerShell 5.1's `Remove-Item` can fail on junctions.

Always tell the user what will be deleted before suggesting `implode`.

For Go: remove the junctions first, then uninstall the MSI — the uninstaller follows junctions and deletes the physical files on the target drive, leaving the link behind. The full sequence is in `references/languages/go.md` (Undo / upgrade ordering).
