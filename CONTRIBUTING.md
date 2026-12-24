# Working on Jumper

Xcode is enough to build and test (see [Build from source](README.md#build-from-source)):

```bash
xcodebuild -project Jumper.xcodeproj -scheme Jumper -derivedDataPath build test
```

The project file is generated from `project.yml`. If you add, move or remove
files, run `xcodegen generate` and commit `Jumper.xcodeproj` with the change.

To try things without touching your own actions and settings, start Jumper
with `JUMPER_CONFIG_DIR=/some/folder`.

Tests use fake `claude`, `codex` and `agy` executables; they never call a real
AI service.

## Changes

- Keep a pull request to one change, branched from `main`.
- Write commit messages in the imperative ("Add …", "Fix …"), without type
  prefixes, and say why the change is needed.
- Bump the version only in `project.yml` (`MARKETING_VERSION`), then
  regenerate the project.
