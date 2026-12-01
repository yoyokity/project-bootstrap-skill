# Rust environment guide (reserved)

Status: **not implemented**. Placeholder for routing-table stability.

When implementing, cover:

## Version policy

- Toolchain from `rust-toolchain.toml` when present; otherwise stable.
- Install via `rustup` (official init script or winget package).

## Install locations to map in junction mode

Add a `rust` entry in `assets/path-sources.json` after verifying:

- `CARGO_HOME` (default `%USERPROFILE%\.cargo`) — registry cache, installed binaries
- `RUSTUP_HOME` (default `%USERPROFILE%\.rustup`) — toolchains, often multi-GB

## Project baseline

- `cargo new <name>` (binary) or `cargo new --lib <name>`
- `rust-toolchain.toml` pinned to the project's required version
- `cargo fmt` / `cargo clippy` available via `rustup component add`

## Verification

```powershell
rustc --version
cargo --version
cargo build
cargo test
```

## Pitfalls

- MSVC build tools required on Windows (`Visual Studio Build Tools` with the C++ workload). `rustc` alone is not enough to link.
- Target directory `target/` grows quickly; not a junction concern but worth reporting disk usage.
- `RUSTUP_HOME` can reach tens of GB with multiple toolchains — a prime junction candidate.
