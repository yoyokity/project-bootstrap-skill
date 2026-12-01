# Hono API (TypeScript, Node runtime)

## Scaffold

```powershell
npm create hono@latest my-api
# choose the "nodejs" runtime when prompted
```

Non-interactive form (flags vary by generator version — check `npm create hono@latest -- --help` when in doubt):

```powershell
npm create hono@latest my-api -- --template nodejs --install --pm pnpm
```

If the generator's flags have changed, scaffold interactively only for the runtime choice and pass `--install` to avoid a second install step.

## Post-scaffold

```powershell
cd my-api
pnpm install
```

Baseline additions worth making:

- `tsx` for local dev: `pnpm add -D tsx`
- Scripts: `"dev": "tsx watch src/index.ts"`, `"build": "tsc"`, `"start": "node dist/index.js"`, `"typecheck": "tsc --noEmit"`

Keep `src/index.ts` as the entry. For the Node runtime, export a `server` via `@hono/node-server`.

## Initial config check

- `tsconfig.json`: `module: "NodeNext"`, `moduleResolution: "NodeNext"`, `outDir: "dist"`, `strict: true`.
- No bundler by default; if the user wants one, prefer `tsdown` or `esbuild` rather than adding Vite for a server.

## Verification

```powershell
pnpm typecheck
pnpm build
```

Runtime smoke test:

```powershell
$p = Start-Process pnpm -ArgumentList "dev" -PassThru -NoNewWindow
Start-Sleep -Seconds 4
try { (Invoke-WebRequest http://127.0.0.1:3000 -UseBasicParsing -TimeoutSec 10).Content } finally { Stop-Process -Id $p.Id -Force -ErrorAction SilentlyContinue }
```

Expected: the template's default response (usually `Hello Hono!`). Then add one real route and re-check.

## Pitfalls

- **Picking the wrong runtime**: "nodejs" vs "bun" vs "deno" changes imports and the server bootstrap. Choose based on the actual deployment target, not the local manager.
- **Port binding**: the default port may differ by template; read `src/index.ts` before writing the smoke test.
- **ESM/CJS mismatch**: keep `"type": "module"` and `NodeNext` consistent, or `tsc` output will not run.
- **Watch mode leaks**: `tsx watch` spawns a child process; stop the whole tree in smoke tests or use `--port` + a single run.
