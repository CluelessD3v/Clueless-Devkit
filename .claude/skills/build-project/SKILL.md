---
name: build-project
description: Load the full GDD into context before planning a build. Run this before /new-build so Claude has complete design awareness — feature docs, lore, systems, and prior builds.
disable-model-invocation: true
allowed-tools: Read Glob Bash
---

You are loading the project's Game Design Document into context so that build planning is fully informed.

## Step 1 — Discover GDD files

Glob `GDD/**/*` to find every file in the GDD directory tree.
If the `GDD/` folder does not exist, tell the user and stop — there is nothing to load.

## Step 2 — Read every file

Read each discovered file in full. Do not summarise or truncate — the goal is to have the complete design in context.

## Step 3 — Present a structured summary

After reading everything, output a structured summary:

```
## GDD Loaded

### Builds on record
- B1: {goal} — {status: open/closed}
- …

### Feature docs found
- {filename}: {one-line topic}
- …

### Other docs found
- {filename}: {one-line topic}
- …
```

If a section has no files, omit it entirely.

## Step 4 — Confirm readiness

End with exactly this line:

> GDD loaded. Run `/new-build` when you're ready to plan the next build.
