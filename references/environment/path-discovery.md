# Path discovery reference

How to find out where a toolchain will actually write files, before installing.

## Why this is mandatory in junction mode

A junction must point at the directory the installer will use. Guessing from memory produces empty junctions and a toolchain that quietly writes to C: anyway. Paths change between versions and between distributions — verify each time.

## Source priority

1. **Installer script** — the most authoritative. The path construction is literally in the code. Fetch the script (`*.ps1`, `*.sh`) and search for `LOCALAPPDATA`, `APPDATA`, `USERPROFILE`, `HOME`, `XDG_*`, `Join-Path`.
2. **Official docs "directories" / "layout" section** — usually a table of data/bin/cache/config/state. Capture both defaults and overrides.
3. **Package-manager config docs** — for caches, stores, and global prefixes.
4. **The tool's own introspection** — if it is already installed: `npm config get cache`, `pnpm store path`, `bun pm cache`, `pip cache dir`, `go env GOMODCACHE GOCACHE`, `cargo --version` + docs.
5. **Last resort: post-install audit** — install, observe, then migrate. Only allowed when the user accepted this trade-off.

Record which level the evidence came from in the mapping table.

## Extraction hints

`assets/path-sources.json` entries carry an `extract` field:

| extract | What to do |
|---|---|
| `installer-script` | Fetch the raw script. Grep for env-var/path joins. Identify the *default* branch (the one used when no override is set). |
| `docs-path-table` | Find the table. Extract every row (data/bin/cache/config/state). Note override variables. |
| `config-docs` | Find the documented default and the environment variable that overrides it. |
| `env-command` | Run the tool's introspection command locally. |

## Handling overrides

Many tools support relocating a directory by environment variable. Two valid strategies:

- **Junction only** — keep variables unset, link the default path. Chosen by this skill.
- **Variable override** — set e.g. `BUN_INSTALL`, `NPM_CONFIG_CACHE`. Not the default because it only affects processes that inherit the variable (IDE-launched installers, services, and other terminals may not).

If the docs say the default path is derived from a variable that is currently set (e.g. `VIP_HOME`, `BUN_INSTALL`, `CARGO_HOME`), that variable wins — map that path instead, and note it in the report.

## Caching

- Raw responses are saved under `%LOCALAPPDATA%\project-bootstrap\cache\discovery\<tool>\<slug>.<ext>`.
- The cache is evidence for the audit trail, **not** a fallback for offline installs.
- Each run overwrites the previous cache for the same URL.
- Keep the timestamp from the file (or store it in the index JSON) so the report can say when the evidence was fetched.

## Failure handling

| Failure | Action |
|---|---|
| DNS/connect timeout | Report URL + error; ask retry / default-locations / cancel |
| HTTP 4xx/5xx | Try the next probe URL in the entry; if all fail, same three-way question |
| Content fetched but paths not found | The docs changed structure; search for known tokens (`cache`, `data`, `%LOCALAPPDATA%`). If still nothing, treat as failure |
| Redirect to a different host | Follow with the redirected URL and note it |
| Content is binary (script served as octet-stream) | Do not parse; note the limitation and rely on the docs page |

Never proceed with junctions built from stale memory when discovery failed without telling the user.
