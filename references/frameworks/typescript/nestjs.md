# NestJS (TypeScript)

## Scaffold

```powershell
npx @nestjs/cli@latest new my-api --package-manager pnpm --strict
```

Add `--skip-git` when the repo is already initialized and you do not want a nested repository.

## Post-scaffold

```powershell
cd my-api
pnpm install
```

## Initial config check

- `nest-cli.json`, `tsconfig.json` (`strict` when `--strict` was passed), `tsconfig.build.json`.
- `package.json` scripts: `build`, `start`, `start:dev`, `start:prod`, `test`, `test:e2e`, `lint`.
- Entry: `src/main.ts`; root module: `src/app.module.ts`.

Optional, only on request: `@nestjs/config`, `@nestjs/swagger`, TypeORM/Prisma.

## Verification

```powershell
pnpm build
pnpm test -- --passWithNoTests
```

Runtime smoke test:

```powershell
$p = Start-Process pnpm -ArgumentList "start" -PassThru -NoNewWindow
Start-Sleep -Seconds 6
try { (Invoke-WebRequest http://127.0.0.1:3000 -UseBasicParsing -TimeoutSec 10).StatusCode } finally { Stop-Process -Id $p.Id -Force -ErrorAction SilentlyContinue }
```

Expected: `200` on `/` (default `AppController`).

## Pitfalls

- **Interactive package-manager prompt**: always pass `--package-manager`; otherwise the CLI blocks on a question.
- **`--strict` changes lint output**: strict mode surfaces typing errors in the generated test files; fix or scope them rather than disabling strict.
- **Port 3000 collision**: check before the smoke test (`Get-NetTCPConnection -LocalPort 3000`).
- **Nested git**: `nest new` runs `git init`; use `--skip-git` inside an existing repo.
- **Global CLI vs npx**: prefer `npx @nestjs/cli` so the project pins its own CLI version; do not install `@nestjs/cli` globally as part of bootstrap.
