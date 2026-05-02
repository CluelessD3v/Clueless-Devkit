---
name: style-check
description: Review recently edited Luau code for style compliance. Use before reporting any coding task complete. Checks strict mode, module headers, const/local discipline, comment quality, vendor reuse, and naming conventions.
allowed-tools: Bash Read Glob Grep
paths: "**/*.luau"
---

Run this before reporting any coding task complete. Do not skip it.

## Step 1 — Mechanical checks

Run the check script against all .luau files edited in this session:

```powershell
Get-ChildItem -Path "src" -Recurse -Filter "*.luau" |
  Where-Object { $_.LastWriteTime -gt (Get-Date).AddMinutes(-120) } |
  ForEach-Object {
    powershell -NonInteractive -File "${CLAUDE_SKILL_DIR}/scripts/check-luau.ps1" $_.FullName
  }
```

Fix every reported violation before continuing to Step 2.

## Step 2 — Vendor check

Read [vendor-catalog.md](references/vendor-catalog.md).

For each recently edited file, verify that no custom utility reimplements something
already covered by a vendor module. If it does, replace the custom code with the
vendor API and note the change.

## Step 3 — Semantic review

Check each recently edited file against the following. Fix violations as you find them.

**Module header**
Every file must open with `--!strict` on line 1, immediately followed by:
```lua
--[[
    ModuleName (Server | Client | Shared)
    ======================================
    Author: Clueless_Dev (1761758398)
    Updated: DD/MM/YY

    Short description.
]]
```

**`const` vs `local`**
`const` for every binding that will not be reassigned: services, requires, module-level
constants, functions. `local` only where the value genuinely mutates.

**Code style**
- Backtick string interpolation only — never `..` concatenation
- Generic `for _, v in t do` — never `pairs` or `ipairs`
- Guard clauses at the top of functions — not nested `if` chains
- No raw return literals (exception: `return true` for side-effect-only modules)
- Closure constructors using `.` — never `:` methods or `__index` metatables

**Comments**
Add a comment only where the WHY is non-obvious: a hidden constraint, a subtle
invariant, a workaround, or behaviour that would surprise a reader. Never explain
WHAT the code does — well-named identifiers handle that. No multi-line comment blocks.

**Naming**
Services and `require` results: PascalCase. Everything else: camelCase.

Report what was fixed before marking the task done.

## Additional resources

- Full style guide with annotated examples: `.claude/Styleguide.md`
- Vendor module catalog: [vendor-catalog.md](references/vendor-catalog.md)
