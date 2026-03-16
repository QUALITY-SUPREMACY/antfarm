# Antfarm Skill

## Overview

### What is Antfarm Framework

Antfarm is an autonomous multi-agent workflow orchestration framework designed for executing complex, long-running tasks through coordinated agent collaboration. It implements a **Ralph loop** pattern where each agent runs in a fresh session with clean context, while memory persists via git history and progress files.

**Core Philosophy:**
- Story-based execution pipeline
- Fresh session per agent execution (clean context)
- Persistent memory through git and progress files
- Self-advancing workflows via cron-based scheduling
- No manual orchestration required

### When to Use This Skill

Use this skill when:
- Operating or debugging the Antfarm workflow system
- Investigating stuck workflows, ghost steps, or zombie runs
- Performing maintenance on cron jobs or database state
- Recovering from system failures or deadlocks
- Monitoring agent activity and workflow progress

---

## Quick Start

### Essential Commands

```bash
# Check workflow runs status
node ~/.openclaw/workspace/antfarm/dist/cli/cli.js workflow runs

# Check agent work status
node ~/.openclaw/workspace/antfarm/dist/cli/cli.js step peek <agent-id>

# Check medic/monitoring status
node ~/.openclaw/workspace/antfarm/dist/cli/cli.js medic status

# View cron job status
node ~/.openclaw/workspace/antfarm/dist/cli/cli.js cron status

# Stop/cancel a run
node ~/.openclaw/workspace/antfarm/dist/cli/cli.js workflow stop <run-id>

# Resume a run
node ~/.openclaw/workspace/antfarm/dist/cli/cli.js workflow resume <run-id>
```

### Common Workflows

**Start a New Feature Development Task:**
```bash
# Submit task to planner agent
# The workflow auto-advances through: plan → setup → implement (loop) → verify → test → pr → review
```

**Check System Health:**
```bash
# Quick health check
sqlite3 ~/.openclaw/antfarm/antfarm.db "SELECT status, COUNT(*) FROM runs GROUP BY status;"
sqlite3 ~/.openclaw/antfarm/antfarm.db "SELECT status, COUNT(*) FROM steps GROUP BY status;"
```

---

## Core Concepts

### Workflows, Runs, Steps, Stories, Agents

| Entity | Description | Analogy |
|--------|-------------|---------|
| **Workflow** | Definition of agent pipeline (feature-dev, bug-fix, security-audit) | Project template |
| **Run** | Instance of a workflow executing a specific task | Project instance |
| **Step** | Individual stage in workflow executed by an agent | Task stage |
| **Story** | Unit of work within a step (for loop steps) | Subtask |
| **Agent** | AI worker with specific role (planner, developer, verifier, etc.) | Team member |

**Workflow Types:**
- `feature-dev`: Story-based feature development pipeline
- `bug-fix`: Bug triage, investigation, and fix pipeline  
- `security-audit`: Vulnerability scanning and remediation pipeline

### Cron-Based Scheduling

Workflows are self-advancing via per-agent cron jobs. Each agent has its own cron job that polls for work every 5 minutes.

**Job Configuration Location:** `~/.openclaw/cron/jobs.json`

```json
{
  "jobs": [
    {
      "id": "antfarm/feature-dev/planner",
      "enabled": true,
      "schedule": {
        "intervalMs": 300000,
        "anchorMs": 1773625500000
      },
      "state": {
        "nextRunAtMs": 1773625800000
      }
    }
  ]
}
```

### State Management

**Database:** SQLite at `~/.openclaw/antfarm/antfarm.db`

**Key Tables:**
- `runs`: Workflow instances and their status
- `steps`: Individual steps within runs
- `stories`: Units of work for loop steps
- `medic_checks`: Health check history

**Status Values:**
- **Run status:** `running`, `completed`, `failed`, `cancelled`
- **Step status:** `waiting`, `pending`, `running`, `done`, `failed`
- **Story status:** `pending`, `in_progress`, `done`

---

## Common Operations

### Reading State

#### Check Runs Status
```sql
-- Summary by status
SELECT status, COUNT(*) FROM runs GROUP BY status;

-- Active runs with details
SELECT r.id, r.workflow_id, r.task, r.status, 
       datetime(r.created_at) as created,
       datetime(r.updated_at) as updated
FROM runs r
WHERE r.status = 'running'
ORDER BY r.updated_at DESC;

-- Specific run details
SELECT * FROM runs WHERE id = '<run-id>';
```

#### Check Steps Status
```sql
-- Summary by status
SELECT status, COUNT(*) FROM steps GROUP BY status;

-- Running steps with run info
SELECT s.id, s.run_id, s.step_id, s.agent_id, s.status,
       s.current_story_id, s.retry_count, s.max_retries,
       datetime(s.updated_at) as updated
FROM steps s
WHERE s.status = 'running'
ORDER BY s.updated_at DESC;

-- Steps for a specific run
SELECT step_id, agent_id, status, retry_count, max_retries
FROM steps
WHERE run_id = '<run-id>'
ORDER BY step_index;
```

#### Check Stories Progress
```sql
-- Summary by status
SELECT status, COUNT(*) FROM stories GROUP BY status;

-- Stories for a specific run
SELECT story_id, title, status, retry_count, story_index
FROM stories
WHERE run_id = '<run-id>'
ORDER BY story_index;

-- Pending stories count per run
SELECT run_id, COUNT(*) as pending_stories
FROM stories
WHERE status = 'pending'
GROUP BY run_id;
```

#### Check Agent Status
```bash
# Check all antfarm agents
for agent in feature-dev_planner feature-dev_setup feature-dev_developer \
             feature-dev_verifier feature-dev_tester feature-dev_reviewer; do
  echo "=== $agent ==="
  node ~/.openclaw/workspace/antfarm/dist/cli/cli.js step peek $agent 2>/dev/null || echo "No work"
done
```

---

### Emergency Procedures

#### Ghost Step Cleanup SQL

**Definition:** Ghost step = step with `status='running'` AND `type='loop'` AND `current_story_id IS NULL`

```sql
-- Find ghost steps
SELECT id, run_id, step_id, status, current_story_id, datetime(updated_at)
FROM steps
WHERE status='running' AND type='loop' AND current_story_id IS NULL;

-- Reset ghost steps to pending
UPDATE steps
SET status='pending',
    running_at_ms=NULL,
    updated_at=datetime('now')
WHERE status='running' AND type='loop' AND current_story_id IS NULL;

-- Verify cleanup
SELECT changes() as reset_count;
```

**Automated Cleanup Script:**
```bash
#!/bin/bash
# ~/.openclaw/cleanup-ghost-steps.sh

DB="$HOME/.openclaw/antfarm/antfarm.db"
LOG="$HOME/.openclaw/logs/ghost-cleanup.log"
mkdir -p "$(dirname "$LOG")"

log() {
    echo "[$(date '+%Y-%m-%d %H:%M:%S')] $1" | tee -a "$LOG"
}

# Backup before cleanup
cp "$DB" "$DB.backup.ghost.$(date +%s)"

# Reset ghost steps
sqlite3 "$DB" << 'EOF'
UPDATE steps
SET status = 'pending',
    running_at_ms = NULL,
    updated_at = datetime('now')
WHERE status = 'running' 
  AND type = 'loop' 
  AND current_story_id IS NULL;
EOF

log "Ghost step cleanup complete"
```

#### Cron Timestamp Reset

**Problem:** Cron timestamps drift to the future, preventing job execution.

**Detection:**
```bash
# Check if timestamps are in the future
NOW=$(date +%s000)
cat ~/.openclaw/cron/jobs.json | grep nextRunAtMs | \
  awk -F: '{print $2}' | tr -d ' ,' | while read ts; do
    if [ "$ts" -gt "$((NOW + 3600000))" ]; then 
      echo "FUTURE TIMESTAMP: $ts"
    fi
  done
```

**Fix Script:**
```bash
#!/bin/bash
# ~/.openclaw/cron/reset-on-startup.sh

JOBS_FILE="$HOME/.openclaw/cron/jobs.json"
NOW=$(date +%Y%m%d-%H%M%S)

# Backup
cp "$JOBS_FILE" "$JOBS_FILE.bak.$NOW"

# Reset timestamps
node << 'NODESCRIPT'
const fs = require('fs');
const path = '/Users/maksimdementev/.openclaw/cron/jobs.json';
const data = JSON.parse(fs.readFileSync(path, 'utf8'));
const now = Date.now();

let stagger = 0;
const STAGGER_MS = 30000; // 30 seconds

data.jobs.forEach(job => {
    if (job.enabled) {
        if (job.schedule && job.schedule.anchorMs) {
            job.schedule.anchorMs = now + stagger;
        }
        if (job.state && job.state.nextRunAtMs) {
            job.state.nextRunAtMs = now + stagger;
        }
        stagger += STAGGER_MS;
    }
});

fs.writeFileSync(path, JSON.stringify(data, null, 2));
console.log(`Reset ${data.jobs.length} jobs`);
NODESCRIPT
```

#### Zombie Run Recovery

**Definition:** Zombie run = run stuck in `running` status but no actual work is being done (ghost steps or deadlocked).

```sql
-- Find zombie runs (running but all steps done or ghost)
SELECT r.id, r.workflow_id, r.status,
       COUNT(s.id) as total_steps,
       SUM(CASE WHEN s.status='done' THEN 1 ELSE 0 END) as done_steps,
       SUM(CASE WHEN s.status='running' THEN 1 ELSE 0 END) as running_steps
FROM runs r
LEFT JOIN steps s ON s.run_id = r.id
WHERE r.status = 'running'
GROUP BY r.id
HAVING done_steps = total_steps OR (running_steps > 0 AND total_steps > 0);

-- Mark zombie run as completed
UPDATE runs
SET status = 'completed',
    updated_at = datetime('now')
WHERE id = '<zombie-run-id>';

-- Or mark as failed for investigation
UPDATE runs
SET status = 'failed',
    updated_at = datetime('now')
WHERE id = '<zombie-run-id>';
```

#### Gateway Restart

```bash
# Stop gateway
launchctl stop com.openclaw.gateway

# Wait for full stop
sleep 5

# Start gateway
launchctl start com.openclaw.gateway

# Verify
sleep 5
launchctl list | grep openclaw

# Reset cron timestamps after restart (CRITICAL)
bash ~/.openclaw/cron/reset-on-startup.sh
```

---

### Configuration

#### workflow.yml Structure

```yaml
id: feature-dev
name: Feature Development Workflow
version: 5
description: |
  Story-based execution pipeline...

polling:
  model: default
  timeoutSeconds: 120  # Should be ≤ 180 for cron compatibility

agents:
  - id: planner
    name: Planner
    role: analysis
    description: Decomposes tasks into ordered user stories
    workspace:
      baseDir: agents/planner
      files:
        AGENTS.md: agents/planner/AGENTS.md
        SOUL.md: agents/planner/SOUL.md
        IDENTITY.md: agents/planner/IDENTITY.md

steps:
  - id: plan
    agent: planner
    input: |
      Decompose the following task into ordered user stories...
    expects: "STATUS: done"
    max_retries: 6  # At step level, NOT inside on_fail
    on_fail:
      escalate_to: human

  - id: implement
    agent: developer
    type: loop          # Loop step processes stories
    loop:
      over: stories
      completion: all_done
      fresh_session: true
    input: |
      Implement the following user story...
    expects: "STATUS: done"
    max_retries: 2
    on_fail:
      escalate_to: human

  - id: verify
    agent: verifier
    input: |
      Verify ALL implemented stories...
    expects: "STATUS: done"
    on_fail:
      retry_step: implement
      max_retries: 2        # WRONG - should be at step level
      on_exhausted:
        escalate_to: human
```

#### Cron Jobs Configuration

**Location:** `~/.openclaw/cron/jobs.json`

```json
{
  "jobs": [
    {
      "id": "antfarm/feature-dev/planner",
      "enabled": true,
      "kind": "cron",
      "schedule": {
        "intervalMs": 300000,
        "anchorMs": 1773625500000
      },
      "state": {
        "nextRunAtMs": 1773625800000,
        "lastRunAtMs": 1773625500000
      }
    }
  ]
}
```

#### Timeout and Retry Settings

| Parameter | Recommended | Maximum | Notes |
|-----------|-------------|---------|-------|
| `timeoutSeconds` | 120 | 180 | Must be ≤ 180s (cron hard limit) |
| `max_retries` (step) | 2-6 | 10 | Higher for setup/plan steps |
| `max_retries` (story) | 2 | 5 | Per-story retry limit |
| `polling.intervalMs` | 300000 | - | 5 minutes standard |

---

## Known Issues & Solutions

### verifyEach Deadlock

**Severity:** HIGH (Structural)

**Problem:** When `verify_each: true` is used in a loop step, the `implement` step stays `running` while processing stories, blocking the `verify` step from being claimed (SQL query requires all previous steps to be 'done').

**Symptoms:**
- Ghost steps appear (running but current_story_id IS NULL)
- Runs stuck at implement step indefinitely
- Verify step never starts

**Workaround:**
```sql
-- Periodic ghost step cleanup (run every 30-60 minutes)
UPDATE steps
SET status='pending', running_at_ms=NULL
WHERE status='running' AND type='loop' AND current_story_id IS NULL;
```

**Long-term Fix:** Remove `verify_each` from workflow.yml; run verify once after all stories complete.

### Ghost Steps

**Severity:** MEDIUM

**Problem:** Steps stuck in `running` status but not processing any story (current_story_id IS NULL). Caused by verifyEach deadlock or interrupted step execution.

**Detection:**
```sql
SELECT COUNT(*) as ghost_count 
FROM steps 
WHERE status='running' AND type='loop' AND current_story_id IS NULL;
```

**Solution:** See "Ghost Step Cleanup SQL" in Emergency Procedures.

### Cron Timestamp Drift

**Severity:** CRITICAL

**Problem:** After gateway restart, cron timestamps (`nextRunAtMs`, `anchorMs`) drift to the future, preventing job execution.

**Detection:**
```bash
NOW=$(date +%s000)
grep nextRunAtMs ~/.openclaw/cron/jobs.json | head -1
# If timestamp > NOW + 1 hour, drift has occurred
```

**Solution:** Always run timestamp reset script after gateway restart. See "Cron Timestamp Reset" in Emergency Procedures.

### Database Locking

**Severity:** LOW

**Problem:** Concurrent access to SQLite database may cause temporary locks.

**Symptoms:** "database is locked" errors in logs

**Solution:**
- SQLite handles locking automatically; errors are typically transient
- If persistent, restart the gateway
- For manual queries, ensure no other process is writing

---

## File Locations

### Critical Files

| File | Path | Purpose |
|------|------|---------|
| Database | `~/.openclaw/antfarm/antfarm.db` | All workflow state |
| Cron Config | `~/.openclaw/cron/jobs.json` | Job scheduling |
| Feature Workflow | `~/.openclaw/workspace/antfarm/workflows/feature-dev/workflow.yml` | Feature pipeline |
| Bugfix Workflow | `~/.openclaw/workspace/antfarm/workflows/bug-fix/workflow.yml` | Bugfix pipeline |
| Security Workflow | `~/.openclaw/workspace/antfarm/workflows/security-audit/workflow.yml` | Security pipeline |
| Main Config | `~/.openclaw/openclaw.json` | OpenClaw configuration |

### Log Files

| Log | Path | Content |
|-----|------|---------|
| Cron Log | `~/.openclaw/cron.log` | Cron execution history |
| Gateway Log | `~/.openclaw/gateway.log` | Gateway activity |
| Dashboard Log | `~/.openclaw/antfarm/dashboard.log` | Dashboard activity |
| Events | `~/.openclaw/antfarm/events.jsonl` | Structured events |

### Backup Locations

| Backup | Path | Created |
|--------|------|---------|
| Emergency | `~/.openclaw/backups/emergency-*/` | Before major fixes |
| Phase 2 | `~/.openclaw/backups/phase2-*/` | Intermediate state |
| Cron Full | `~/.openclaw/backups/emergency-*/cron-full/` | Complete cron state |

---

## Example Scenarios

### "System appears stuck"

**Diagnosis:**
```sql
-- Check for ghost steps
SELECT COUNT(*) as ghosts 
FROM steps 
WHERE status='running' AND type='loop' AND current_story_id IS NULL;

-- Check run status distribution
SELECT status, COUNT(*) FROM runs GROUP BY status;

-- Check if cron timestamps are in future
-- (See "Cron Timestamp Drift" detection above)
```

**Resolution:**
1. If ghost steps > 0: Run ghost step cleanup
2. If cron timestamps in future: Reset cron timestamps
3. If zombie runs: Mark as completed or failed
4. Restart gateway if needed

### "Cron jobs not running"

**Symptoms:** No activity in `~/.openclaw/cron.log`, timestamps not updating

**Diagnosis:**
```bash
# Check gateway status
launchctl list | grep openclaw

# Check cron timestamps
grep nextRunAtMs ~/.openclaw/cron/jobs.json | head -3

# Calculate if timestamps are in the future
node -e "console.log('Now:', Date.now());"
```

**Resolution:**
1. If gateway not running: `launchctl start com.openclaw.gateway`
2. If timestamps in future: Run reset script
3. Verify: Check logs after 5 minutes for activity

### "Agent not picking up work"

**Diagnosis:**
```bash
# Check agent work status
node ~/.openclaw/workspace/antfarm/dist/cli/cli.js step peek <agent-id>

# Check if work is available
sqlite3 ~/.openclaw/antfarm/antfarm.db "
  SELECT s.id, s.step_id, s.status, s.agent_id
  FROM steps s
  JOIN runs r ON r.id = s.run_id
  WHERE s.agent_id = '<agent-id>'
    AND s.status = 'pending'
    AND r.status NOT IN ('failed', 'cancelled');
"
```

**Common Causes:**
1. Previous step not done (check step dependencies)
2. Ghost step blocking (cleanup needed)
3. Cron job disabled or timestamp drift
4. Agent ID mismatch in workflow.yml

### "Run failed, how to resume"

**Diagnosis:**
```sql
-- Find failed run and step
SELECT r.id, r.status, s.id as step_id, s.step_id, s.status, s.retry_count, s.max_retries
FROM runs r
JOIN steps s ON s.run_id = r.id
WHERE r.status = 'failed' OR s.status = 'failed';
```

**Resolution Options:**

**Option A: Reset retry count and resume**
```sql
UPDATE steps 
SET retry_count = 0, 
    status = 'pending',
    updated_at = datetime('now')
WHERE id = '<failed-step-id>';
```

**Option B: Mark run complete and start fresh**
```sql
UPDATE runs 
SET status = 'completed',
    updated_at = datetime('now')
WHERE id = '<run-id>';
```

**Option C: Resume from specific step**
```sql
-- Reset all steps after a specific point to pending
UPDATE steps 
SET status = 'pending',
    retry_count = 0
WHERE run_id = '<run-id>' 
  AND step_index >= <step-index>;
```

---

## SQL Quick Reference

### Diagnostic Queries

```sql
-- System overview
SELECT 'Runs' as metric, status, COUNT(*) as count FROM runs GROUP BY status
UNION ALL
SELECT 'Steps', status, COUNT(*) FROM steps GROUP BY status
UNION ALL
SELECT 'Stories', status, COUNT(*) FROM stories GROUP BY status;

-- Ghost steps
SELECT id, run_id, step_id, datetime(updated_at) 
FROM steps 
WHERE status='running' AND type='loop' AND current_story_id IS NULL;

-- Runs with step counts
SELECT r.id, r.status,
       COUNT(s.id) as total,
       SUM(CASE WHEN s.status='done' THEN 1 ELSE 0 END) as done,
       SUM(CASE WHEN s.status='running' THEN 1 ELSE 0 END) as running,
       SUM(CASE WHEN s.status='pending' THEN 1 ELSE 0 END) as pending
FROM runs r
LEFT JOIN steps s ON s.run_id = r.id
GROUP BY r.id;

-- Stories progress per run
SELECT run_id,
       COUNT(*) as total,
       SUM(CASE WHEN status='done' THEN 1 ELSE 0 END) as done,
       SUM(CASE WHEN status='pending' THEN 1 ELSE 0 END) as pending
FROM stories
GROUP BY run_id;
```

### Maintenance Queries

```sql
-- Reset ghost steps
UPDATE steps
SET status='pending', running_at_ms=NULL, updated_at=datetime('now')
WHERE status='running' AND type='loop' AND current_story_id IS NULL;

-- Fix zombie run
UPDATE runs SET status='completed', updated_at=datetime('now')
WHERE id = '<run-id>';

-- Reset step retries
UPDATE steps SET retry_count=0, status='pending'
WHERE id = '<step-id>';

-- Update all max_retries to standard value
UPDATE steps SET max_retries=10;
UPDATE stories SET max_retries=10;
```

---

*Last updated: 2026-03-16*
*Antfarm Version: v0.5.1*
