# Junction reference

Rules for the junction mode of this skill.

## When junction mode applies

Only when the user explicitly chose it in Phase 1. If they chose default locations, this file is irrelevant.

## Naming rules

Target subdirectory names are **semantic and versionless**:

- `vite-plus` — the tool's data root
- `vite-plus-config` — the same tool's roaming config
- `npm-cache`, `npm-global`, `pnpm`, `yarn`, `yarn-config`
- `bun`, `node`, `corepack`

Rules:

1. Lowercase kebab-case.
2. No version numbers. Upgrades replace contents, not directory names.
3. When a tool has both a local and a roaming directory, suffix the roaming one with `-config` (or `-roaming`) so the two never collide.
4. Language roots follow the user's chosen layout, e.g. `<root>/{js,python,go,rust}` or a single flat root. Record the decision in `config.json`; do not change it silently between runs.

## Target layout example

```
D:\APP\Programming\Core\            <- targetRoot
├── js\                             <- language root (configurable)
│   ├── vite-plus\
│   ├── vite-plus-config\
│   ├── bun\
│   ├── npm-cache\
│   ├── npm-global\
│   ├── pnpm\
│   ├── yarn\
│   ├── yarn-config\
│   ├── node\
│   └── corepack\
└── python\ ...
```

`targetRoot` in `config.json` points at the language root's parent (`D:\APP\Programming\Core`); the language segment is derived from the skill's routing table. If the user prefers a flat root, the language segment is omitted — record `"layout": "flat"` in config.

## Safety rules

- **Never** junction the Windows tree (`%SystemRoot%`) or a protected root itself (`C:\Program Files`, `C:\Program Files (x86)`, `C:\ProgramData`). Everything under `%SystemRoot%` (including `Windows\Temp`) is always refused, with no override.
- Application subdirectories under the protected app roots (e.g. `C:\Program Files\Go`, `C:\ProgramData\MyApp`) may be junctioned only with `apply-junctions.ps1 -AllowProtectedRoots` from an **elevated** shell. Without the switch the script refuses them; with it, the root itself stays refused and any create/migrate action requires elevation.
- **Never** junction a path that already exists as a non-empty real directory without user confirmation and a migration plan.
- **Never** delete a junction with `Remove-Item -Recurse` on PowerShell 5.1.
- **Delete junctions with `cmd /c rmdir "<link>"`.** PowerShell 5.1's `Remove-Item`
  can throw `NullReferenceException` on a junction (observed in testing) and leave
  the link in place; `rmdir` without `/s` removes only the link.
- **Never** junction inside the target root pointing back to C:.
- Verify the target volume is NTFS and local.
- Check free space on the target drive before migrating large directories (node toolchains are often 500 MB–1 GB).

## Verification

```powershell
Get-Item -LiteralPath $link -Force | Select-Object FullName, LinkType, Target
```

Expected: `LinkType = Junction`, `Target` = the D: path.

## Repair after upgrade / uninstall

Upgrades and uninstalls may replace a junction with a real directory (writing back to C:) or delete the link entirely. Run `scripts/apply-junctions.ps1` afterwards; it is idempotent:

- link intact → skip
- link missing → recreate
- real directory → migrate with robocopy and re-link
- wrong target → warn, no destructive action

Also re-run discovery first if the tool version changed; the layout itself may have changed (single-root → split-root is a real historical example).

## Reporting

Always tell the user, per tool:

- the C: link path
- the physical target path
- total size on the target drive
- what happens on uninstall (data on target is removed, link remains)
