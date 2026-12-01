# Next.js (TypeScript)

## Scaffold

```powershell
npx create-next-app@latest my-app --typescript --eslint --app --src-dir --use-pnpm
```

Equivalent with other managers: `pnpm create next-app@latest ...`, `yarn create next-app ...`, `bun create next-app ...`.

Flags worth changing per project:

- `--tailwind` when the user wants Tailwind (prompt or flag).
- `--import-alias "@/*"` is the default; keep it.
- `--turbopack` when the Next version defaults to it; otherwise leave default.

Do not enable `--no-src-dir` unless the user asks; `src/` is the modern default.

## Post-scaffold

```powershell
cd my-app
pnpm install
```

## Initial config check

- `next.config.ts` — leave as generated; do not add experimental flags without a reason.
- `tsconfig.json` — generated with `strict: true`; keep.
- `package.json` scripts: `dev`, `build`, `start`, `lint`.
- `src/app/layout.tsx` and `src/app/page.tsx` should exist.

## Verification

```powershell
pnpm lint
pnpm exec tsc --noEmit
pnpm build
```

Build is the meaningful gate for Next.js; it exercises server/client boundaries. Dev-server smoke test:

```powershell
$p = Start-Process pnpm -ArgumentList "dev","--","-p","3199" -PassThru -NoNewWindow
Start-Sleep -Seconds 10
try { (Invoke-WebRequest http://127.0.0.1:3199 -UseBasicParsing -TimeoutSec 15).StatusCode } finally { Stop-Process -Id $p.Id -Force -ErrorAction SilentlyContinue }
```

## Pitfalls

- **Interactive prompts**: without all flags, `create-next-app` asks questions. Always pass the full flag set.
- **Missing `--use-pnpm`**: scaffolds with npm even if pnpm is the project manager. Pass it explicitly.
- **first build downloads fonts/SWC binaries**: allow extra time and network on the first run.
- **Windows + OneDrive**: scaffolding inside a synced folder causes noise and lock issues. Recommend a non-synced path.
- **ESLint version drift**: Next's lint config may warn about ESLint 9 flat config; do not "fix" it during bootstrap.
