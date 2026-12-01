# Windows environment reference

Generic Windows knowledge used by this skill. No machine-specific facts here; detect those with `scripts/detect-env.ps1`.

## Directory redirection options

| Mechanism | Works for directories | Cross-volume | Admin required | Notes |
|---|---|---|---|---|
| Hard link | **No** | **No** | No | NTFS hard links are files-only and same-volume only. Do not promise "hard-link a directory". |
| Junction (`mklink /J`) | Yes | Yes (local volumes) | No | Best default for C: → D: redirects. Transparent to almost all software. |
| Symbolic link (`mklink /D`) | Yes | Yes | Yes (unless Developer Mode) | Same effect, needs privilege; avoid when junction suffices. |
| Mount point / volume | Yes | N/A | Yes | Overkill for one toolchain. |

Use junctions.

## Junction behaviour you must know

- **Deleting a junction does not delete the target**, but prefer `cmd /c rmdir "<link>"`. PowerShell 5.1's `Remove-Item` sometimes throws `NullReferenceException` on junctions and leaves the link behind.
- **`Remove-Item -Recurse` on a junction in PowerShell 5.1 can follow the link and delete target contents.** This is the single most dangerous trap. To delete a junction: `Remove-Item -LiteralPath <link>` **without** `-Recurse`, or `cmd /c rmdir "<link>"`.
- Tools that call `remove_dir_all` may or may not follow junctions depending on their runtime version. This is why every install must be followed by an audit.
- Junctions require the target to exist first. Create the target directory, then the link.
- Junction targets must be on a mounted local NTFS volume. Network paths are not allowed.
- `Get-Item <link> -Force` shows `LinkType = Junction` and `Target`. `fsutil reparsepoint query <link>` also works but is noisier.

## PATH behaviour

- User PATH is stored in `HKCU\Environment\Path`; machine PATH in `HKLM\...\Environment\Path`.
- New processes inherit the **parent's** environment, not the registry. After installers modify PATH, an already-running shell or IDE will not see it. Tell the user to restart the shell (or the IDE) — do not try to "fix" it inside the old process.
- When simulating a fresh session in a non-interactive shell, rebuild PATH deliberately:
  `$env:Path = [Environment]::GetEnvironmentVariable('Path','Machine') + ';' + [Environment]::GetEnvironmentVariable('Path','User')`
- Duplicate entries are harmless but make audits noisy. Avoid appending a path that already exists.
- `setx` truncates at 1024 characters. Use `[Environment]::SetEnvironmentVariable(name, value, 'User')` instead.

## Installers

- Vendor one-liners (`irm https://host/install.ps1 | iex`) run in the current PowerShell process. TLS 1.2 may need enabling on older PowerShell 5.1:
  `[Net.ServicePointManager]::SecurityProtocol = [Net.SecurityProtocolType]::Tls12`
- `-NoProfile` for automation; profiles may be slow or noisy.
- SmartScreen/Defender may block unsigned installers. Report the warning instead of disabling protections.
- Elevated installers (Program Files, machine PATH) need an elevated terminal. The skill should detect non-elevation and hand the user a ready-to-paste elevated command.

## Filesystem

- Long paths (>260 chars) can break older tools. Prefer short target roots, e.g. `D:\APP\Programming\Core`, over deeply nested ones.
- `robocopy` exit codes: 0–7 success, ≥8 failure. `/MOVE` deletes sources after copying; `/E` includes empty dirs and hidden/system files.
- Disk space check: `Get-PSDrive -Name C,D | Select Name,Free` (bytes).

## Proxies and mirrors

- npm reads `proxy`/`https-proxy` from `.npmrc`; other tools vary.
- For automated downloads, set `HTTP_PROXY` / `HTTPS_PROXY` for the child process only, never globally, unless the user asks.
- Do not hardcode a proxy port. Read it from `config.json` or ask.

## Anti-patterns

- Creating junctions for `%LOCALAPPDATA%\Temp` or other system-managed directories.
- Junctions inside the target root that point back to C: (loops).
- Migrating a directory while a process has files open in it.
- Deleting a junction with `-Recurse`.
- Assuming an installer succeeded because it exited 0.
