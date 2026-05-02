---
name: new-build
description: Start a new build planning cycle. Creates the build document under GDD/builds/ and GitHub issues with TDD format and milestone. Only the user invokes this.
disable-model-invocation: true
allowed-tools: Bash Write Read Glob
argument-hint: [optional build name]
---

You are starting a new build planning cycle for the Blind Bomb project.

## Step 1 — Determine build number

Check `GDD/builds/` for existing files (B1.md, B2.md, …) and use the next number.
If the folder does not exist yet, start at B1.

## Step 2 — Gather build details

Ask the user for all of the following in a single message — do not ask one at a time:

- **Goal** — one sentence: what does this build achieve for the player?
- **In scope** — the systems or mechanics being built this cycle
- **Out of scope** — what is explicitly NOT happening in this build
- **Implementation order** — numbered list of tasks in dependency order (things that must exist before others come first), with a short note on why each ordering constraint exists

Wait for the user's response before continuing.

## Step 3 — Create the GitHub milestone

```bash
gh api repos/CluelessD3v/Blind-Bomb/milestones --method POST -f title="B$N: $GOAL" -f state="open"
```

## Step 4 — Write the build document

Write `GDD/builds/B{n}.md` using this exact format:

```markdown
# B{n}: {Goal}

## Goal
{one sentence}

## In Scope
- {feature}

## Out of Scope
- {explicit exclusion}

## Implementation Order
1. {task} — {dependency note if any}
2. {task}
```

## Step 5 — Create GitHub issues

For each item in the implementation order, create one GitHub issue.
Use this exact three-section body — no deviations, no added sections:

```
## Description
{Player/designer framing. What the feature is and why it exists.
Never mention functions, modules, or APIs here.}

## Acceptance Criteria
- [ ] {Observable, testable outcome — not an implementation step.}

## Implementation Guidelines
> Omit this section entirely if there are no strong technical opinions.

- {Constraint, pattern to follow, vendor API to prefer, or footgun to avoid.}
```

Create each issue with:

```bash
gh issue create \
  --title "{title}" \
  --milestone "B{n}: {goal}" \
  --label "Feature" \
  --assignee "CluelessD3v" \
  --body "$(cat <<'EOF'
{body}
EOF
)"
```

After all issues are created, print the issue numbers and titles for confirmation.
