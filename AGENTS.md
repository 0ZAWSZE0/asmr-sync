## Agent skills

### Issue tracker

Issues and specs are tracked as local Markdown under `.scratch/<feature>/`. See `docs/agents/issue-tracker.md`.

### Triage labels

Triage uses the five canonical status labels. See `docs/agents/triage-labels.md`.

### Domain docs

Single-context domain docs live in `GLOSSARY.md` and `docs/adr/`. See `docs/agents/domain.md`.

### UI screenshots (README)

Whenever app UI or visual behavior is modified (under `lib/`, `windows/`, or `assets/`), run `.\tool\capture-screenshots.ps1` (pass `-Flutter` if Flutter is not on `PATH`), visually inspect the updated PNGs under `docs/screenshots/`, and include them in the commit so `README.md` always displays real, up-to-date UI screenshots. If a major screen or workflow is added or renamed, update the `## 界面预览` section of `README.md` and `test/readme_screenshots_test.dart`.
