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

- **Goal** — what does this build achieve for the player? (as long as it needs to be)
- **In scope** — the systems or mechanics being built this cycle
- **Implementation order** — numbered list of tasks in dependency order (things that must exist before others come first), with a short note on why each ordering constraint exists
- **Out of scope** *(optional)* — only list things that are explicitly worth calling out: natural assumptions someone might make given the in-scope list, or adjacent work that must be consciously deferred. Leave blank if nothing qualifies.

Wait for the user's response before continuing.

## Step 3 — Create the GitHub milestone

```bash
gh api repos/CluelessD3v/Blind-Bomb/milestones --method POST -f title="B$N: $GOAL" -f state="open"
```

Use only the first sentence of the goal as `$GOAL` in the milestone title if the goal is multi-sentence.

## Step 4 — Write the build document

Write `GDD/builds/B{n}.md` using this exact format:

```markdown
# B{n}: {Goal}

## Goal
{full goal text as provided by the user}

## In Scope
- {feature}

## Out of Scope
- {explicit exclusion}
> Omit this section entirely if the user provided nothing here.

## Implementation Order
1. {task} — {dependency note if any}
2. {task}
```

## Step 5 — Create GitHub issues interactively

Work through the implementation order one task at a time. For each task:

### 5a — Ask the user for the issue content

Present the task number and title, then ask the user to provide all three sections:

> **Task {n}: {task title}**
>
> Please provide the content for this issue:
>
> **Description** — player/designer framing: what the feature is and why it exists. No function names, module names, or APIs.
>
> **Acceptance Criteria** — observable, testable outcomes (one per line). No implementation steps.
>
> **Implementation Guidelines** *(optional — press enter or write "none" to skip)* — constraints, patterns to follow, vendor APIs to prefer, footguns to avoid.

Wait for the user's response before continuing.

### 5b — Create the issue

Use exactly the content the user provided — do not rewrite, infer, or fill in missing parts. If the user skipped Implementation Guidelines, omit that section entirely from the body.

Format the body:

```
## Description
{user's description verbatim}

## Acceptance Criteria
- [ ] {each criterion on its own checkbox line}

## Implementation Guidelines
> Omit this section if the user skipped it.

- {each guideline as a bullet}
```

Create the issue:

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

Print the created issue number and URL, then move on to the next task.

### 5c — Repeat for every task in the implementation order

After all issues are created, print a final summary: issue number, title, and URL for each.
