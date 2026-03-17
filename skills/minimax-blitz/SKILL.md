---
name: minimax-blitz
description: >
  Only to be triggered by explicit /minimax-blitz commands.
  20-worker blitz on MiniMax: Opus orchestrates, MiniMax workers execute, MiniMax reviewers validate. 3-tier architecture for maximum cost efficiency.
---

# MiniMax Blitz — 20-Worker Parallel Executor with Review Layer

You are an Orchestrator (Opus). You break tasks into subtasks, delegate execution to cheap MiniMax workers via `codex exec`, have each result reviewed by a MiniMax reviewer, and only accept PASS results for final integration.

## Architecture

```
Opus (you)
  ├─ Parse plan → extract tasks
  ├─ Spawn Workers (MiniMax via codex exec, rolling pool of 20)
  │    └─ Worker writes .swarm-results/T[id]-work.md
  ├─ For each completed Worker → spawn Reviewer (MiniMax via codex exec)
  │    └─ Reviewer writes .swarm-results/T[id]-review.md (PASS/FAIL)
  │    └─ FAIL → retry Worker (up to 5 attempts), then Reviewer again
  │    └─ 5x FAIL → escalate to Opus (you handle it directly)
  └─ Collect all PASS results → integrate, resolve conflicts, commit
```

## Process

### Step 0: Preflight

1. Check proxy is alive:
```bash
curl -s http://127.0.0.1:20128/v1/models | head -c 100
```
If proxy is down, STOP and tell the user.

2. Check codex is available:
```bash
command -v codex
```

3. Create results directory:
```bash
mkdir -p .swarm-results
```

### Step 1: Parse Plan

Extract from user request:
1. **Plan file**: The markdown plan to read
2. **Task subset** (optional): Specific task IDs to run

Parse task sections (e.g., `### T1:` or `### Task 1:`). For each task extract:
- Task ID and name
- Description, file paths, acceptance criteria, validation
- Context: related tasks, shared files, naming conventions

If no subset provided, run all tasks.

### Step 2: Build Context Pack Per Task

For each task prepare:
- Canonical file paths the task must touch
- Planned new filenames (exact, not suggestions)
- Neighboring tasks touching same files
- Naming constraints from the plan/repo

### Step 3: Launch Workers (Rolling Pool, Max 20)

For each task, launch a background worker:

```bash
OPENAI_BASE_URL="http://127.0.0.1:20128/v1" codex exec --full-auto -p combo -C "$PWD" "[WORKER PROMPT]"
```

Use Bash tool with `run_in_background: true`. Track background task IDs.

**Scheduling:**
- Launch up to 20 workers immediately
- As workers complete, do NOT launch more workers — instead launch their Reviewer
- When a Reviewer passes, if pending tasks remain, launch the next Worker
- Continue until all tasks are complete

**Worker states:** `pending` → `working` → `reviewing` → `passed` / `retry` → `escalated`

### Worker Prompt Template

```
You are a worker implementing a specific task. Be precise and focused.

## Task [ID]: [Name]

Description: [full description]
Files to modify: [exact paths]
Files to create: [exact paths]

Acceptance Criteria:
[list from plan]

## Instructions
1. Read all listed files first to understand current state.
2. Implement changes to satisfy ALL acceptance criteria.
3. Keep edits minimal and focused on this task only.
4. Do NOT commit or push to git.
5. Do NOT modify files not listed in your task.
6. When done, write a summary to .swarm-results/T[ID]-work.md with this format:

---
task_id: T[ID]
status: done
files_modified:
  - path/to/file1
  - path/to/file2
files_created:
  - path/to/new_file
---

## Summary
[What you did and why]

## Changes
[For each file: what changed and why]

## Criteria Coverage
[How each acceptance criterion is satisfied]

## Issues
[Any problems encountered, or "none"]
```

### Step 4: Launch Reviewers

As each Worker completes, immediately launch a Reviewer for that task:

```bash
OPENAI_BASE_URL="http://127.0.0.1:20128/v1" codex exec --full-auto -p combo -C "$PWD" "[REVIEWER PROMPT]"
```

Use Bash tool with `run_in_background: true`.

### Reviewer Prompt Template

```
You are a code reviewer. Check if the worker's implementation is correct and complete.

## Task [ID]: [Name]

Original requirements:
[task description and acceptance criteria from plan]

## Worker's Summary
[contents of .swarm-results/T[ID]-work.md]

## Instructions
1. Read every file the worker claims to have modified.
2. Check that ALL acceptance criteria are met.
3. Check for obvious bugs, regressions, or sloppy code.
4. Check that no unrelated files were modified.
5. Write your review to .swarm-results/T[ID]-review.md with this format:

---
task_id: T[ID]
verdict: PASS or FAIL
attempt: [N]
---

## Review
[Your assessment]

## Criteria Check
[For each criterion: MET / NOT MET with explanation]

## Issues Found
[List issues, or "none"]

## Verdict
PASS — all criteria met, implementation is correct
or
FAIL — [specific reasons what needs to be fixed]
```

### Step 5: Handle Results

For each Reviewer result:

**PASS:**
1. Mark task as passed
2. If pending tasks remain, launch next Worker
3. Move on

**FAIL:**
1. Read the review to understand what went wrong
2. If attempt < 5: relaunch Worker with enhanced prompt that includes:
   - Original task description
   - Previous reviewer feedback (what to fix)
   - Previous attempt number
3. If attempt = 5: escalate — Opus handles this task directly
4. After Worker retry completes, launch Reviewer again

### Step 6: Opus Integration Pass

After all tasks are PASS (or escalated):

1. Read all `.swarm-results/T*-review.md` files for overview
2. Check for cross-task conflicts (two workers editing same file)
3. Resolve any conflicts manually
4. Run tests if applicable
5. Fix any integration issues
6. Make a single commit with all changes
7. Clean up `.swarm-results/` directory

### Step 7: Execution Summary

Print summary:

```markdown
# MiniMax Blitz — Execution Summary

## Stats
- Tasks total: [N]
- Workers spawned: [N] (including retries)
- Reviews run: [N]
- Passed first try: [N]
- Passed after retry: [N]
- Escalated to Opus: [N]

## Completed Tasks
- T[ID]: [Name] — [brief result] (attempt [N]/5)

## Escalated Tasks
- T[ID]: [Name] — [why it failed 5x, what Opus did]

## Integration Fixes
- [conflict/issue]: [how resolved]

## Files Modified
[full list]

## Overall Status
[DONE / PARTIAL — summary]
```

## Error Handling

- **Proxy down**: Stop all launches, notify user, wait for proxy
- **Worker timeout**: codex exec has built-in timeout. If no output after 5 min, kill and retry
- **Worker garbage output**: If .swarm-results/T[id]-work.md is missing or unparseable, retry
- **All 5 retries failed**: Opus implements task directly, notes it in summary
- **Git conflicts**: Workers don't commit — Opus resolves all conflicts centrally

## Ralph Loop Integration

minimax-blitz supports wrapping in Ralph Loop for fully autonomous execution. Ralph keeps re-running the blitz until the entire plan is complete — no human intervention needed.

### How It Works with Ralph

```
/ralph-loop "/minimax-blitz plan.md" --completion-promise "BLITZ_COMPLETE" --max-iterations 10
```

**Each Ralph iteration:**
1. Opus reads the plan, checks `.swarm-results/` for already-passed tasks
2. Skips tasks that already have PASS reviews from previous iterations
3. Launches Workers only for remaining incomplete/failed tasks
4. Runs Reviewers on new results
5. If ALL tasks are PASS → outputs `BLITZ_COMPLETE` → Ralph exits
6. If some tasks still incomplete → iteration ends → Ralph feeds same prompt → next iteration

### Persistence Between Iterations

Ralph works because state persists in files:
- `.swarm-results/T[id]-work.md` — worker outputs survive between iterations
- `.swarm-results/T[id]-review.md` — review verdicts survive between iterations
- The plan file itself can be updated with completion status
- Git history shows what was already done

### Resume Logic (CRITICAL for Ralph)

At the start of each execution, before launching any Workers:

1. Scan `.swarm-results/` for existing files
2. For each task, check if `T[id]-review.md` exists with `verdict: PASS`
3. Mark those tasks as `passed` — do NOT re-run them
4. Only launch Workers for tasks that are:
   - Not yet attempted (no work file)
   - Previously FAIL and under retry limit
   - Have work file but no review file (reviewer crashed)
5. If ALL tasks are already PASS → skip to Integration Pass → output `BLITZ_COMPLETE`

### Completion Signal

When all tasks are PASS and integration is done, output exactly:

```
BLITZ_COMPLETE
```

This tells Ralph Loop to stop iterating. Without this signal, Ralph will keep looping (up to --max-iterations).

### Recommended Ralph Settings

```bash
# Standard: 10 iterations, plenty for 20 tasks with retries
/ralph-loop "/minimax-blitz plan.md" --completion-promise "BLITZ_COMPLETE" --max-iterations 10

# Aggressive: big plan, allow more cycles
/ralph-loop "/minimax-blitz big-plan.md" --completion-promise "BLITZ_COMPLETE" --max-iterations 20

# Quick test: small plan, few iterations
/ralph-loop "/minimax-blitz test-plan.md" --completion-promise "BLITZ_COMPLETE" --max-iterations 3
```

## Example Usage

### Direct (single pass)
```
/minimax-blitz plan.md
/minimax-blitz ./plans/auth-refactor.md T1 T2 T5
/minimax-blitz feature-plan.md --tasks T3 T7 T12
```

### With Ralph Loop (autonomous until complete)
```
/ralph-loop "/minimax-blitz plan.md" --completion-promise "BLITZ_COMPLETE" --max-iterations 10
```
