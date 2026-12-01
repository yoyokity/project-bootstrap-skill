# Vite + React (TypeScript)

## Scaffold

```powershell
# pnpm (default)
pnpm create vite my-app --template react-ts
# npm
npm create vite@latest my-app -- --template react-ts
# yarn / bun equivalent
```

Run from the parent directory of the intended project. Do not scaffold into the current directory unless the user asked for it.

## Post-scaffold

```powershell
cd my-app
pnpm install
```

Optional additions only when relevant:

- Tailwind: `pnpm add -D tailwindcss @tailwindcss/vite` (Vite plugin form)
- Router: `pnpm add react-router`
- Testing: `pnpm add -D vitest @testing-library/react @testing-library/jest-dom jsdom`

Do not add a state library or UI kit unless the user asked.

## Initial config check

- `tsconfig.json` — Vite's template splits `tsconfig.app.json` / `tsconfig.node.json`; leave the split intact.
- `vite.config.ts` — verify `@vitejs/plugin-react` (or `-swc`) is present.
- `package.json` scripts: `dev`, `build`, `preview`. Add `typecheck: "tsc -b --noEmit"` if missing (the default build already typechecks; the script makes verification explicit).

## Verification

```powershell
pnpm typecheck   # or: pnpm exec tsc -b --noEmit
pnpm build
```

Dev-server smoke test:

```powershell
$p = Start-Process pnpm -ArgumentList "dev","--","--port","5199","--strictPort" -PassThru -NoNewWindow
Start-Sleep -Seconds 5
try { (Invoke-WebRequest http://127.0.0.1:5199 -UseBasicParsing -TimeoutSec 10).StatusCode } finally { Stop-Process -Id $p.Id -Force -ErrorAction SilentlyContinue }
```

Expected: `200`. Then stop the server.

## Pitfalls

- **Template flag order**: with npm, extra args need `--`; get this wrong and Vite asks questions interactively.
- **Node version**: Vite 6+ requires Node 18+ / 20+ depending on version; the LTS policy covers it.
- **Port already in use**: use `--strictPort` in smoke tests so the test fails instead of silently moving ports.
- **Windows path with spaces**: quote the project path in every command.
