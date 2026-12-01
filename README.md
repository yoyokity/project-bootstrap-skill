# project-bootstrap

A ZCode skill that installs development toolchains and scaffolds projects, with first-class support for choosing **where** files live.

It is intentionally generic: no machine-specific paths or facts are stored in this repository. Per-machine state is created at runtime under `%APPDATA%\project-bootstrap\`.

## What it does

1. Asks where toolchains should live: default C: locations, or junctions to a root the user picks on another drive.
2. In junction mode, discovers the current official install paths **online** before touching the disk.
3. Creates directory junctions before installing, so the installer writes to the target drive from the first byte.
4. Installs the toolchain, scaffolds the project, and validates it with real commands.
5. Audits C: afterwards and maps any directory that slipped through.

Currently supported: TypeScript (Vite + React, Next.js, Vue + Vite, Hono API, NestJS) and Go on Windows. Python and Rust are reserved directories with skeleton guides.

## Install into ZCode

The skill directory can live anywhere and be linked into a discovery path:

```powershell
# Windows, develop in place on another drive
New-Item -ItemType Junction `
  -Path "$env:USERPROFILE\.agents\skills\project-bootstrap" `
  -Target "D:\BianCheng\project-bootstrap"
```

Discovery order (highest priority first): `<project>/.zcode/skills/`, `<project>/.agents/skills/`, `~/.zcode/skills/`, `~/.agents/skills/`.

## Layout

```
.
├── SKILL.md                     # entry point: workflow, gates, routing table
├── references/
│   ├── workflow.md              # detailed phases, failure branches
│   ├── environment/
│   │   ├── windows.md           # generic Windows knowledge
│   │   ├── junction.md          # junction rules, naming, safety
│   │   └── path-discovery.md    # how to read probe output
│   ├── languages/               # typescript/go (full), python/rust (reserved)
│   └── frameworks/typescript/   # vite-react, nextjs, vue-vite, hono-api, nestjs
├── scripts/
│   ├── detect-env.ps1           # read-only environment probe -> JSON
│   ├── discover-paths.ps1       # fetch official sources -> cache + JSON
│   ├── snapshot-dirs.ps1        # C: directory snapshot before/after
│   ├── apply-junctions.ps1      # idempotent junction creation/repair
│   ├── audit-new-dirs.ps1       # diff snapshots, surface unmapped dirs
│   └── verify-project.ps1       # run real project checks
└── assets/
    └── path-sources.json        # tool -> official sources registry
```

## State (not in this repo)

| Path | Contents |
|---|---|
| `%APPDATA%\project-bootstrap\config.json` | last target root, last mappings, proxy |
| `%LOCALAPPDATA%\project-bootstrap\cache\` | raw discovery responses, snapshots |
| `<project>\.project-bootstrap.json` | optional project-level override |

## Adding support for a language

See `SKILL.md` → "Adding a new language". In short: add a language guide, framework guides, a `path-sources.json` entry, and one routing-table row. No changes to scripts required.

## Publishing notes

- Keep all machine-specific facts out of this directory. If a fact is needed at runtime, detect it or store it in the user config.
- `references/languages/python.md` and `rust.md` and their `frameworks/` folders are placeholders; filling them is additive.
