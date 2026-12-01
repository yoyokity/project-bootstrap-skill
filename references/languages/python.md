# Python environment guide (reserved)

Status: **not implemented**. This file is a placeholder so the routing table stays stable.

When implementing, cover at minimum:

## Version policy

- Python version source of truth: `pyproject.toml` `requires-python`, `.python-version`, or the user's choice.
- Toolchain options: system install, `uv` (recommended for new projects), `pyenv-win`, conda (only if the user already uses it).

## Install locations to map in junction mode

Add a `python` entry to `assets/path-sources.json` after verifying:

- pip cache: `%LOCALAPPDATA%\pip\Cache` (`PIP_CACHE_DIR`)
- uv cache: `%LOCALAPPDATA%\uv\cache` (`UV_CACHE_DIR`)
- uv python installs: `%LOCALAPPDATA%\uv\python`
- pipx: `%LOCALAPPDATA%\pipx`

## Project baseline

- `pyproject.toml` with a build backend (hatchling or uv_build), `requires-python`, dependencies.
- Virtual environment policy: `.venv` inside the project (not global installs).
- Lockfile: `uv.lock` for uv projects.

## Verification

```powershell
python -V
uv --version
uv sync
uv run pytest
```

## Pitfalls

- Multiple Python installs on PATH (Store alias, python.org, conda).
- `python` vs `py` launcher resolution on Windows.
- Long path issues in `.venv` with deep dependencies.
