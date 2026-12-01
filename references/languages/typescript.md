# TypeScript environment guide

Covers Node.js + package manager installation and baseline TypeScript configuration. Framework-specific work is in `references/frameworks/typescript/`.

## Version policy

- **Node.js**: current LTS by default. Do not pin a version unless the project already pins one (`.node-version`, `.nvmrc`, `engines.node`, `devEngines.runtime`).
- **TypeScript**: whatever the framework's scaffold ships. Do not upgrade it as part of bootstrapping.
- **Package manager**: match the project when one exists (`pnpm-lock.yaml` → pnpm, `package-lock.json` → npm, `yarn.lock` → yarn, `bun.lock*` → bun). For a new project, default to pnpm unless the user says otherwise.

## Choosing an installation method

Ask only if the user has a stated preference; otherwise pick by context:

| Situation | Method |
|---|---|
| Toolchain should be managed as a unit, updates handled centrally | **Vite+ (`vp`)** — manages Node plus npm/pnpm/yarn/bun and their shims |
| User wants the plain official Node install | Official Windows MSI or `winget install OpenJS.NodeJS.LTS` |
| Multiple Node versions per project needed | `fnm` or `volta` |

The skill must not assume any of these are installed. `scripts/detect-env.ps1` reports what exists; install only what is missing.

## Method A — Vite+ (vp)

Official installer (Windows PowerShell):

```powershell
[Net.ServicePointManager]::SecurityProtocol = [Net.SecurityProtocolType]::Tls12
irm https://vite.plus/ps1 | iex
```

What it produces (verify against `assets/path-sources.json` at install time):

- data/bin/cache/state under `%LOCALAPPDATA%\vite-plus`
- config under `%APPDATA%\vite-plus`
- managed Node runtime and package managers inside the data directory
- shims for `node`, `npm`, `npx`, `pnpm`, `pnpx`, `pn`, `pnx`, `yarn`, `yarnpkg`, `bun`, `bunx`, `vpx`, `vpr`

After install:

```powershell
. "$env:APPDATA\vite-plus\env.ps1"   # current session
vp env doctor                        # all checks should pass
```

Add the dot-source line to the user's PowerShell profile (both Windows PowerShell and pwsh if both are used) so new terminals pick it up. Do not overwrite an existing profile — append only if the line is absent.

Managed package managers are downloaded lazily. `node -v`, `pnpm -v`, etc. trigger the download. Verify each one the user will use.

## Method B — Official Node LTS

```powershell
winget install OpenJS.NodeJS.LTS
```

Then verify `node -v`, `npm -v`. Note that this installs to `C:\Program Files\nodejs` by default; junction mode needs to map that path too if the user wants it off C:.

## Method C — Version manager

`fnm` or `volta`: follow their official installers. These store runtimes under `%LOCALAPPDATA%\fnm_multishells` or `%LOCALAPPDATA%\Volta`. Add their directory to the tool registry in `assets/path-sources.json` before using junction mode with them.

## Baseline TypeScript config

Only create/modify config when the scaffold does not already provide it.

`tsconfig.json` minimum for an application:

```json
{
  "compilerOptions": {
    "target": "ES2022",
    "lib": ["ES2022", "DOM", "DOM.Iterable"],
    "module": "ESNext",
    "moduleResolution": "bundler",
    "strict": true,
    "noUncheckedIndexedAccess": true,
    "noEmit": true,
    "skipLibCheck": true,
    "esModuleInterop": true,
    "resolveJsonModule": true,
    "isolatedModules": true
  },
  "include": ["src"]
}
```

Notes:

- `noEmit: true` for bundler-based apps; libraries use their own build config.
- Enable `noUncheckedIndexedAccess` for new projects; skip for existing codebases to avoid a flood of errors.
- Do not set `paths` aliases unless the bundler is configured to match.

## Verification checklist

```powershell
node -v                # resolves to the chosen runtime
npm -v                 # or pnpm -v / yarn -v / bun -v
where.exe node         # path matches the install method
tsc --version          # if TypeScript is installed locally
```

For a project, `scripts/verify-project.ps1` runs the real checks.

## Common pitfalls

- **Shim vs binary**: `where node` returning a `vite-plus\bin` shim is expected in managed mode; the real runtime is in `data\js_runtime`. Report both if the user asks.
- **PATH not refreshed**: a new node install is invisible to already-running terminals/IDEs. Restart them.
- **Multiple managers fighting**: if `npm -v` and `pnpm -v` come from different installations, resolve before scaffolding. Never scaffold with one and install with another.
- **Proxy**: `.npmrc` may carry `proxy`/`https-proxy`; the scaffolder inherits it. If downloads stall, check the proxy before blaming the registry.
- **Long paths**: deep `node_modules` under a deeply nested project path can exceed 260 chars. Prefer short project paths.
