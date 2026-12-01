# Gin

Gin is the most widely used Go web framework. It trades standard-library purity
for batteries: binding/validation, rendering helpers, and a large middleware
ecosystem. Use it when the team already knows Gin or needs those helpers; `net/http`
or chi is a smaller surface for a simple API.

## Scaffold

No official CLI. Module, dependency, and `main.go`:

```powershell
mkdir my-app
cd my-app
go mod init example.com/my-app
go get github.com/gin-gonic/gin
```

Write `main.go`:

```go
package main

import (
	"log"
	"net/http"
	"os"

	"github.com/gin-gonic/gin"
)

func main() {
	r := gin.Default() // Logger + Recovery

	r.GET("/healthz", func(c *gin.Context) {
		c.String(http.StatusOK, "ok")
	})

	addr := ":8080"
	if port := os.Getenv("PORT"); port != "" {
		addr = ":" + port
	}
	log.Printf("listening on %s", addr)
	if err := r.Run(addr); err != nil {
		log.Fatal(err)
	}
}
```

## Initial config check

- `go.mod` — check the minimum Go version Gin declares in its own `go.mod`;
  `go get` respects `GOTOOLCHAIN=auto` and will fetch a newer toolchain if needed.
  Do not raise the project's `go` directive to match the local install.
- `GIN_MODE` — unset means `debug`: colored logs plus a startup warning. Set
  `GIN_MODE=release` in the service environment for production, never in code.
- `gin.Default()` vs `gin.New()` — `Default()` installs Logger and Recovery;
  `New()` starts clean. Add only the middleware the project needs.
- Trusted proxies — call `r.SetTrustedProxies(nil)` unless the app sits behind a
  known proxy, or `c.ClientIP()` can be spoofed.

## Verification

```powershell
go vet ./...
go build ./...
go test ./... -count=1
gofmt -l .        # must print nothing
```

Or in one shot: `scripts/verify-project.ps1 -Path .` (detects `go.mod`).

Dev-server smoke test: same as the chi guide — start `go run .`, request
`/healthz` on port 8080, expect `200`, kill the process tree.

## Pitfalls

- **`GIN_MODE` leaks into production** — without `release`, the binary prints the
  route table and a warning at startup; set the variable in the deployment
  environment, not with `os.Setenv` in code.
- **Template and static paths break after build** — relative paths such as
  `r.LoadHTMLGlob("templates/*")` resolve against the working directory, which
  differs between `go run .` and a compiled binary. Use `//go:embed` or an
  absolute path.
- **Binding is not validation** — `c.ShouldBindJSON` returns the parse error;
  write an explicit `400` response instead of leaking the raw error to clients.
- **Trusted proxies default to all** — the default trusts every `X-Forwarded-For`
  sender (with a startup warning). Set `SetTrustedProxies(nil)` or the real proxy
  CIDRs.
- **Windows path separators in assets** — use `path/filepath` or forward slashes;
  Gin's asset helpers do not normalize `\`.
- **Middleware after route registration** — like chi, `r.Use` only affects
  handlers registered afterwards; put global middleware first.
