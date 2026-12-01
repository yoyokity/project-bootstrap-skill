# Go environment guide

Status: **implemented** — verified 2026-11-28 with go1.27.4 on Windows.

## Version policy

- Latest stable from `https://go.dev/VERSION?m=text`. One toolchain per machine is enough; `GOTOOLCHAIN=auto` (default since 1.21) downloads newer toolchains into GOMODCACHE when a `go.mod` requires them.
- Verify the installer's SHA256 against `https://go.dev/dl/?mode=json`.

## Install (Windows)

Official MSI: `go<ver>.windows-amd64.msi` from https://go.dev/dl/. Silent install:
`msiexec /i <msi> /qn /norestart` (needs elevation; exit code 0 or 3010 = success).
The MSI installs to `C:\Program Files\Go` and appends `...\Go\bin` to the **machine** PATH. It does not set GOROOT — Go derives it from the executable path, so a junction is transparent.

## Default locations (measured with go1.27.4)

| Var | Default | Notes |
|---|---|---|
| GOROOT | `C:\Program Files\Go` | executable-derived; MSI-owned |
| GOPATH | `%USERPROFILE%\go` | GOMODCACHE lives in `%GOPATH%\pkg\mod` |
| GOCACHE | `%LOCALAPPDATA%\go-build` | trimmed automatically after ~5 days |
| telemetry / `go env -w` config | `%APPDATA%\go` | created on first build (Go 1.23+) |

Always confirm with `go env GOPATH GOMODCACHE GOCACHE GOROOT` — treat this table as a hint.

## Junction mode

- One spec covers four mappings: `gopath`, `go-build-cache`, `go-config`, and `%ProgramFiles%\Go` (GOROOT).
- Run `scripts/apply-junctions.ps1 -MappingsFile <spec> -AllowProtectedRoots` from an **elevated** shell:
  - `-AllowProtectedRoots` is required for the GOROOT entry (protected Program Files root). The script still refuses the protected root itself and the Windows tree, and refuses create/migrate actions without elevation.
  - The script creates missing targets, migrates an existing real GOROOT with `robocopy /MOVE`, then links it.
  - Re-running without elevation is still useful: correctly linked entries report `ok` because no write is needed.
- Do **not** set GOPATH/GOCACHE in the environment; leaving the defaults keeps the junctions transparent.
- After an MSI upgrade, expect the junction to be replaced by a real directory. Re-run the same elevated command, then the Phase 6 audit.

## GOPROXY

- Prefer a **User environment variable** over `go env -w`: the latter writes `%APPDATA%\go\env`, an extra directory that then needs mapping.
- Go reads `HTTP_PROXY`/`HTTPS_PROXY` env vars, **not** the Windows system (WinINET) proxy settings.
- China mirror: `GOPROXY=https://goproxy.cn,direct`. The mirror also serves sumdb data, so no extra `GOSUMDB` is needed.
- Default (`https://proxy.golang.org,direct`) is fine when the shell has a working HTTPS proxy.

## Project baseline

- `go mod init <module>`
- Layout: `cmd/`, `internal/`, `pkg/` only when the project needs them; do not add structure for its own sake.
- `golangci-lint` optional.

## Verification

```powershell
go version
go env GOPATH GOMODCACHE GOCACHE GOROOT
go mod tidy
go build ./...
go test ./...
```

A smoke test that imports a downloadable module (e.g. `rsc.io/quote`) proves GOPROXY and the module-cache junction in one shot.

## Pitfalls

- `GOPATH` relocation after install does not move the existing module cache; migrate `%GOPATH%\pkg\mod` explicitly.
- Old `%LOCALAPPDATA%\go-build` caches from a previous Go installation are version-keyed and safe to migrate; Go trims stale entries itself.
- Uninstalling the MSI through Apps & Features will follow the junction and delete the physical files on the target drive, leaving the link behind — remove the link with `cmd /c rmdir` afterwards.
