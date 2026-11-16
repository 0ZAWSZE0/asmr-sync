# Issue tracker: Local Markdown

Issues and specs for this repo live as markdown files in `.scratch/`.

## Conventions

- One feature per directory: `.scratch/<feature-slug>/`
- The spec is `.scratch/<feature-slug>/spec.md`
- Implementation issues are one file per ticket at `.scratch/<feature-slug>/issues/<NN>-<slug>.md`, numbered from `01`, never a single combined tickets file
- Triage state is recorded as a `Status:` line near the top of each issue file (see `triage-labels.md` for the role strings)
- Comments and conversation history append to the bottom of the file under a `## Comments` heading

## When a skill says "publish to the issue tracker"

Create a new file under `.scratch/<feature-slug>/` (creating the directory if needed).

## When a skill says "fetch the relevant ticket"

Read the file at the referenced path. The user will normally pass the path or the issue number directly.

## Wayfinding operations

Used by `/wayfinder`. The **map** is a file with one **child** file per ticket.

- **Map**: `.scratch/<effort>/map.md` (the Notes / Decisions-so-far / Fog body).
- **Child ticket**: `.scratch/<effort>/issues/NN-<slug>.md`, numbered from `01`, with the question in the body. A `Type:` line records the ticket type (`research`/`prototype`/`grilling`/`task`); `Status:` uses the five canonical roles from `triage-labels.md`, while `Resolution:` records implementation and verification progress.
- **Blocking**: a `Blocked by: NN, NN` line near the top. A dependency is satisfied when its file has a `Resolution:` recording completed implementation and verification.
- **Frontier**: scan `.scratch/<effort>/issues/` for files that are open, unblocked, and not yet claimed; first by number wins.
- **Claim**: set the canonical `Status:` role (`ready-for-agent` for AFK work or `ready-for-human` when human input is required) and save before any work.
- **Resolve**: append the answer under an `## Answer` heading, add `Resolution:` with implementation and verification evidence, keep `Status:` within the five canonical roles, then append a context pointer (gist + link) to the map's Decisions-so-far in `map.md`.
