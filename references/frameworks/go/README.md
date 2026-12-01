# Go frameworks

| Framework | Guide | When to choose |
|---|---|---|
| net/http + chi | `chi.md` | Default for new APIs: stdlib-first handlers, optional middleware stack |
| Gin | `gin.md` | Team already knows Gin, or binding/validation helpers are wanted |
| Echo | — | Reserved: same lane as Gin; add only when a user asks |
| Fiber | — | Reserved: fasthttp-based, different handler model |
| gRPC / Connect | — | Reserved: needs `protoc` + `protoc-gen-go` in `%GOPATH%\bin` |

To add one: create `<framework>.md` here following the TypeScript guide structure
(scaffold, initial config check, verification, pitfalls), then add it to the
routing table in `SKILL.md` and to the table above.
