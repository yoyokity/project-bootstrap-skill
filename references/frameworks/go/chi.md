# chi (net/http router)

chi is a lightweight router that composes with the standard library: handlers are
plain `http.HandlerFunc`, so nothing is locked in. Reach for plain `net/http` with
Go 1.22+ method-aware `ServeMux` when you only need a handful of routes; choose chi
when you want a middleware stack and route groups without a framework.

## Scaffold

There is no official chi scaffolding CLI. Create the module and add chi:

```powershell
mkdir my-app
cd my-app
go mod init example.com/my-app
go get github.com/go-chi/chi/v5
```

Write `main.go`:

```go
package main

import (
	"log"
	"net/http"
	"os"

	"github.com/go-chi/chi/v5"
	"github.com/go-chi/chi/v5/middleware"
)

func main() {
	r := chi.NewRouter()
	r.Use(middleware.RequestID)
	r.Use(middleware.RealIP)
	r.Use(middleware.Recoverer)

	r.Get("/healthz", func(w http.ResponseWriter, _ *http.Request) {
		w.WriteHeader(http.StatusOK)
		_, _ = w.Write([]byte("ok"))
	})

	addr := ":8080"
	if port := os.Getenv("PORT"); port != "" {
		addr = ":" + port
	}
	log.Printf("listening on %s", addr)
	if err := http.ListenAndServe(addr, r); err != nil {
		log.Fatal(err)
	}
}
```

## Initial config check

- `go.mod` — module path and the minimum `go` directive. chi v5 requires only a
  modest Go version; do not raise the directive just to match the local toolchain.
- Logging — chi's `middleware.Logger` writes unstructured access logs. Prefer
  `middleware.RequestLogger` (or a `slog`-based logger) when the project already
  uses structured logging.
- CORS / auth — add middleware explicitly (`github.com/go-chi/cors`,
  `github.com/go-chi/jwtauth`); chi does not enable anything by default.

## Verification

```powershell
go vet ./...
go build ./...
go test ./... -count=1
gofmt -l .        # must print nothing
```

Or in one shot: `scripts/verify-project.ps1 -Path .` (detects `go.mod`).

Dev-server smoke test:

```powershell
$p = Start-Process go -ArgumentList "run","." -PassThru -NoNewWindow
Start-Sleep -Seconds 3
try {
    (Invoke-WebRequest http://127.0.0.1:8080/healthz -UseBasicParsing -TimeoutSec 10).StatusCode
} finally {
    & taskkill /T /F /PID $p.Id *> $null
}
```

Expected: `200`. The script variant (`-DevServer -DevUrl http://127.0.0.1:8080/healthz`)
does the same with a longer startup wait.

## Pitfalls

- **Import path carries `/v5`** — `github.com/go-chi/chi/v5`. Importing the
  unversioned module path silently pulls v4, and the two do not share types.
- **Middleware order is registration order** — `r.Use` applies only to routes
  registered after it (or on the sub-router it is called on). Register `/healthz`
  after `Use` so logs and recovery cover it too.
- **`go run .` needs `main` in the module root** — if the entrypoint lives in
  `cmd/<name>/`, the dev command is `go run ./cmd/<name>` and the script's
  `-DevServer` smoke test will not find it.
- **Port collisions** — `ListenAndServe` fails with "Only one usage of each socket
  address" on Windows. Probe with `netstat -ano | findstr :8080` before choosing
  another port, and keep the port configurable via `PORT`.
- **`middleware.RealIP` trusts client headers** — it reads `X-Forwarded-For` /
  `X-Real-IP` unconditionally. Only enable it behind a real proxy; otherwise any
  client can spoof its address.
- **No built-in graceful shutdown** — add `http.Server` + `signal.NotifyContext`
  when the service runs under an orchestrator; `ListenAndServe` alone drops
  in-flight requests on shutdown.
