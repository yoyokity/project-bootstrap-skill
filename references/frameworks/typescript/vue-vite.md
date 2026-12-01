# Vue 3 + Vite (TypeScript)

## Scaffold

Two acceptable routes:

```powershell
# Official Vue scaffolding (recommended: includes router/store prompts)
npm create vue@latest my-app

# Minimal Vite template
pnpm create vite my-app --template vue-ts
```

Prefer `create-vue` when the user wants Vue Router / Pinia / Vitest in one step. Use the Vite template for a bare SPA with no extras.

Non-interactive `create-vue`:

```powershell
npm create vue@latest my-app -- --typescript --router --pinia --vitest --eslint --prettier
```

Drop flags the user does not need. `--jsx` and `--tests-e2e` are opt-in.

## Post-scaffold

```powershell
cd my-app
pnpm install
```

## Initial config check

- `vite.config.ts` contains `@vitejs/plugin-vue`.
- `tsconfig.json` uses `vue-tsc` for type checking; do not replace with plain `tsc`.
- `package.json` scripts: `dev`, `build`, `preview`, `type-check` (create-vue names it `type-check`), `lint`.

## Verification

```powershell
pnpm type-check    # vue-tsc
pnpm build
```

Dev-server smoke test:

```powershell
$p = Start-Process pnpm -ArgumentList "dev","--","--port","5198","--strictPort" -PassThru -NoNewWindow
Start-Sleep -Seconds 5
try { (Invoke-WebRequest http://127.0.0.1:5198 -UseBasicParsing -TimeoutSec 10).StatusCode } finally { Stop-Process -Id $p.Id -Force -ErrorAction SilentlyContinue }
```

## Pitfalls

- **`tsc` instead of `vue-tsc`**: `.vue` files are invisible to plain `tsc`. Always use the project's `type-check` script.
- **Interactive flags**: `create-vue` prompts for every feature; pass the full flag set for automation.
- **npm extra-arg separator**: with `npm create`, put `--` before the flags.
- **Pinia vs Vuex**: new projects use Pinia. Do not add Vuex.
