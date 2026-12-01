# Go environment guide

Status: **implemented** — verified 2026-11-28 with go1.27.4 on Windows. The
`winget` and `golang.org/dl` paths below come from official docs and were not
exercised in that verification.

## Version policy

- Latest stable from `https://go.dev/VERSION?m=text`. One toolchain per machine is enough; `GOTOOLCHAIN=auto` (default since 1.21) downloads newer toolchains into GOMODCACHE when a `go.mod` requires them — it also satisfies a `go.mod` that pins an older directive without installing a second toolchain.
- Verify the installer's SHA256 against `https://go.dev/dl/?mode=json`.
- Do not hand-raise the `go` directive in `go.mod` just to match the local install; raise it only when the code uses newer language features.

## Install (Windows)

### MSI (default)

Official MSI: `go<ver>.windows-amd64.msi` from https://go.dev/dl/. Silent install:
`msiexec /i <msi> /qn /norestart` (needs elevation; exit code 0 or 3010 = success).
The MSI installs to `C:\Program Files\Go` and appends `...\Go\bin` to the **machine** PATH. It does not set GOROOT — Go derives it from the executable path, so a junction is transparent.

### winget

```powershell
winget install GoLang.Go
```

Same payload without a browser round-trip. Prefer the MSI when the version must be
explicit or SHA-verified.

### Side-by-side versions (`golang.org/dl`)

Only when a project cannot use the current toolchain and `GOTOOLCHAIN=auto` is not
enough:

```powershell
go install golang.org/dl/go1.24.6@latest
go1.24.6 download     # the launcher lands in %GOPATH%\bin
```

The SDK lands in `%USERPROFILE%\sdk\go1.24.6` — a directory that needs its own
junction mapping (`go-sdk`) in junction mode. Invoke `go1.24.6` instead of `go`, or
let `GOTOOLCHAIN` pick the version declared by `go.mod`.

## Default locations (measured with go1.27.4)

| Var | Default | Notes |
|---|---|---|
| GOROOT | `C:\Program Files\Go` | executable-derived; MSI-owned |
| GOPATH | `%USERPROFILE%\go` | GOMODCACHE lives in `%GOPATH%\pkg\mod` |
| GOCACHE | `%LOCALAPPDATA%\go-build` | trimmed automatically after ~5 days |
| telemetry / `go env -w` config | `%APPDATA%\go` | created on first build (Go 1.23+) |
| `golang.org/dl` SDKs | `%USERPROFILE%\sdk` | only when side-by-side versions are used |

Always confirm with `go env GOPATH GOMODCACHE GOCACHE GOROOT` — treat this table as a hint.

## Junction mode

- One spec covers five mappings: `gopath`, `go-build-cache`, `go-config`, `go-sdk` (only when `golang.org/dl` is used), and `%ProgramFiles%\Go` (GOROOT).
- Run `scripts/apply-junctions.ps1 -MappingsFile <spec> -AllowProtectedRoots` from an **elevated** shell:
  - `-AllowProtectedRoots` is required for the GOROOT entry (protected Program Files root). The script still refuses the protected root itself and the Windows tree, and refuses create/migrate actions without elevation.
  - The script creates missing targets, migrates an existing real GOROOT with `robocopy /MOVE`, then links it.
  - Re-running without elevation is still useful: correctly linked entries report `ok` because no write is needed.
- Record the GOROOT entry under `junction.protectedMappings` in `config.json` so later audits know it is intentional.
- Do **not** set GOPATH/GOCACHE/GOBIN in the environment; leaving the defaults keeps the junctions transparent. `go install` writes to `%GOPATH%\bin`, which the gopath junction covers.
- After an MSI upgrade, expect the junction to be replaced by a real directory. Re-run the same elevated command, then the Phase 6 audit.

## GOPROXY

- Prefer a **User environment variable** over `go env -w`: the latter writes `%APPDATA%\go\env`, an extra directory that then needs mapping.
- Go reads `HTTP_PROXY`/`HTTPS_PROXY` env vars, **not** the Windows system (WinINET) proxy settings.
- China mirror: `GOPROXY=https://goproxy.cn,direct`. The mirror also serves sumdb data, so no extra `GOSUMDB` is needed.
- Private modules: set `GOPRIVATE=github.com/yourorg/*`. It defaults `GONOPROXY` and `GONOSUMDB` to the same pattern, so internal code bypasses the proxy and the checksum DB without extra variables.
- Default (`https://proxy.golang.org,direct`) is fine when the shell has a working HTTPS proxy.

## Project baseline

- `go mod init <module>` — the module path is usually the repo URL, e.g. `github.com/you/app`.
- The `go` directive in `go.mod` is the project's **minimum** toolchain; leave it alone unless the code needs newer language features.
- Layout: `cmd/<binary>/main.go` + `internal/` for private packages; `pkg/` only for code other repos import. A single-binary service can keep `main.go` at the repo root — do not add structure for its own sake.
- `.gitignore` baseline: `*.exe`, `*.test`, `bin/`. Commit `go.sum`.
- Optional tooling, all installed into `%GOPATH%\bin` (covered by the gopath junction):
  - `go install golang.org/x/tools/gopls@latest` — editor LSP
  - `go install github.com/golangci/golangci-lint/cmd/golangci-lint@latest` — linter
  - `go install mvdan.cc/gofumpt@latest` — stricter formatter
- Do not set `GOBIN`: it redirects `go install` outside the junctioned tree.

## Verification

```powershell
go version
go env GOPATH GOMODCACHE GOCACHE GOROOT
go vet ./...
go build -o bin\ ./...   # bare `go build ./...` writes an exe into the repo root when there is exactly one main package
go test ./... -count=1
gofmt -l .            # must print nothing
```

`scripts/verify-project.ps1 -Path <project>` runs `go vet`, `go build`, `go test`,
and `gofmt -l` automatically for a directory that contains `go.mod`; add
`-DevServer -DevUrl <url>` for a `go run .` smoke test when the project serves HTTP.

A smoke test that imports a downloadable module (e.g. `rsc.io/quote`) proves GOPROXY and the module-cache junction in one shot.

## Undo / upgrade ordering

- **Upgrade:** an MSI upgrade replaces the GOROOT junction with a real directory.
  Re-run the elevated junction apply, then the Phase 6 audit.
- **Uninstall, order matters:**
  1. Remove the links first, elevated: `cmd /c rmdir "C:\Program Files\Go"`, and
     the same for `%USERPROFILE%\go`, `%LOCALAPPDATA%\go-build`, `%APPDATA%\go`,
     and `%USERPROFILE%\sdk` when they are junctioned. This keeps the physical
     files on the target drive.
  2. Uninstall Go through Apps & Features.
  3. Delete the target subdirectories later if the files are no longer wanted.

  If the uninstaller runs first, it follows the junction and deletes the physical
  files on the other drive, leaving the link behind.
- Set `GOTOOLCHAIN=local` before uninstalling so a stray `go` invocation cannot
  try to download a toolchain mid-removal.

## Pitfalls

- `GOPATH` relocation after install does not move the existing module cache; migrate `%GOPATH%\pkg\mod` explicitly.
- Old `%LOCALAPPDATA%\go-build` caches from a previous Go installation are version-keyed and safe to migrate; Go trims stale entries itself.
- **`go test -race` needs a C toolchain** — it fails on Windows without gcc on PATH (MSYS2/MinGW-w64). Run race tests in CI on Linux instead of requiring MinGW locally.
- **`go build` writes a binary into the current directory** when the module has exactly one main package — `go build ./...` included. Build into `bin\` or a throwaway directory (`go build -o bin\ ./...`), and keep `bin/` in `.gitignore`.
- **`gofmt -l` exits 0 even when it lists files** — verification scripts must treat non-empty output as failure, and must ignore `vendor\` or they will always fail.
- **A freshly installed toolchain is invisible to running terminals/IDEs** — restart them after the MSI finishes, or the old `go` (if any) answers first.
