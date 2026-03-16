# 🎯 ANTFARM CRISIS ACTION PLAN

## EMERGENCY STATUS: 🔴 CRITICAL

---

## IMMEDIATE ACTIONS (Next 30 Minutes)

### Action 1: Fix Timeout Crisis ⏱️
**Owner:** System Admin  
**Impact:** Fixes 85% of failures

```bash
# Edit workflow.yml
nano ~/.openclaw/workspace/antfarm/workflows/feature-dev/workflow.yml
```

**Change line 14:**
```yaml
# BEFORE
polling:
  model: default
  timeoutSeconds: 120  # 2 minutes - TOO SHORT!

# AFTER  
polling:
  model: default
  timeoutSeconds: 1800  # 30 minutes minimum
```

**Verification:**
```bash
grep "timeoutSeconds" ~/.openclaw/workspace/antfarm/workflows/feature-dev/workflow.yml
```

---

### Action 2: Kill Ghost Step 👻
**Owner:** Database Admin  
**Impact:** Releases database locks

```sql
-- Connect to database
sqlite3 ~/.openclaw/antfarm/antfarm.db

-- Fix ghost step (9+ hours in completed run!)
UPDATE steps 
SET status = 'failed', 
    updated_at = datetime('now'),
    output = 'Manually terminated - ghost step detected'
WHERE id = 'ffe27b47-3848-47b5-8b00-d69da1eb2ad6';

-- Verify
SELECT id, run_id, step_id, status, 
       (julianday('now') - julianday(updated_at)) * 24 * 60 as hours_stuck
FROM steps 
WHERE status = 'running' AND type = 'loop' AND current_story_id IS NULL;

.quit
```

---

### Action 3: Reset Zombie Runs 🧟
**Owner:** Database Admin  
**Impact:** Cleans up 10 stuck runs

```sql
-- Find zombie runs (running but no active steps)
SELECT r.id, r.status, COUNT(s.id) as active_steps
FROM runs r
LEFT JOIN steps s ON r.id = s.run_id AND s.status IN ('running', 'pending')
WHERE r.status = 'running'
GROUP BY r.id
HAVING active_steps = 0;

-- Reset them to failed (or cancelled if appropriate)
UPDATE runs 
SET status = 'failed',
    detail = 'Auto-terminated: zombie run (no active steps)',
    updated_at = datetime('now')
WHERE status = 'running' 
  AND id IN (
    SELECT r.id FROM runs r
    LEFT JOIN steps s ON r.id = s.run_id AND s.status IN ('running', 'pending')
    WHERE r.status = 'running'
    GROUP BY r.id
    HAVING COUNT(s.id) = 0
  );
```

---

### Action 4: Fix Database Busy Timeout 🔒
**Owner:** Developer  
**File:** `~/.openclaw/workspace/antfarm/src/db.ts` (or similar)

```typescript
// Add at connection initialization
const db = new Database(DB_PATH);
db.exec("PRAGMA busy_timeout = 5000");  // 5 second timeout
db.exec("PRAGMA journal_mode = WAL");
```

**Alternative (immediate workaround):**
```bash
# Set environment variable
export SQLITE_BUSY_TIMEOUT=5000
```

---

## URGENT ACTIONS (Next 2-4 Hours)

### Action 5: Fix Agent Configuration Paths 🔧
**File:** `~/.openclaw/workspace/antfarm/workflows/feature-dev/workflow.yml`

**Setup Agent (lines ~116-145):**
```yaml
# BEFORE
workspace:
  baseDir: agents/setup
  files:
    AGENTS.md: ../../agents/shared/setup/AGENTS.md  # WRONG
    SOUL.md: ../../agents/shared/setup/SOUL.md      # WRONG
    IDENTITY.md: ../../agents/shared/setup/IDENTITY.md  # WRONG

# AFTER
workspace:
  baseDir: agents/setup
  files:
    AGENTS.md: ../../../antfarm/agents/shared/setup/AGENTS.md
    SOUL.md: ../../../antfarm/agents/shared/setup/SOUL.md
    IDENTITY.md: ../../../antfarm/agents/shared/setup/IDENTITY.md
```

**Verifier Agent (lines ~200-263):**
```yaml
# Add missing skill
skills:
  - agent-browser  # Already present, verify

# Fix paths
files:
  AGENTS.md: ../../../antfarm/agents/shared/verifier/AGENTS.md
  SOUL.md: ../../../antfarm/agents/shared/verifier/SOUL.md
  IDENTITY.md: ../../../antfarm/agents/shared/verifier/IDENTITY.md
```

**Tester Agent (lines ~265-302):**
```yaml
# Add missing skill
skills:
  - agent-browser  # ADD THIS
```

---

### Action 6: Database Integrity Cleanup 🧹

```sql
-- Fix orphaned steps in finished runs
UPDATE steps 
SET status = 'failed',
    updated_at = datetime('now')
WHERE status IN ('running', 'pending')
  AND run_id IN (
    SELECT id FROM runs 
    WHERE status IN ('completed', 'failed', 'cancelled')
  );

-- Fix orphaned stories in finished runs
UPDATE stories 
SET status = 'failed',
    updated_at = datetime('now')
WHERE status IN ('running', 'pending')
  AND run_id IN (
    SELECT id FROM runs 
    WHERE status IN ('completed', 'failed', 'cancelled')
  );

-- Add unique constraint to prevent future story index collisions
CREATE UNIQUE INDEX IF NOT EXISTS idx_stories_run_story_id 
ON stories(run_id, story_id);
```

---

### Action 7: Fix Timestamp Formats ⏰

```sql
-- Standardize all timestamps to ISO8601 UTC
UPDATE runs 
SET created_at = datetime(created_at) || 'Z',
    updated_at = datetime(updated_at) || 'Z'
WHERE created_at NOT LIKE '%Z' OR updated_at NOT LIKE '%Z';

UPDATE steps 
SET created_at = datetime(created_at) || 'Z',
    updated_at = datetime(updated_at) || 'Z'
WHERE created_at NOT LIKE '%Z' OR updated_at NOT LIKE '%Z';

UPDATE stories 
SET created_at = datetime(created_at) || 'Z',
    updated_at = datetime(updated_at) || 'Z'
WHERE created_at NOT LIKE '%Z' OR updated_at NOT LIKE '%Z';
```

**Code fix (prevent future issues):**
```typescript
// Use consistent UTC formatting
const now = new Date().toISOString();  // Always produces 2026-03-16T10:45:00.000Z
```

---

## HIGH PRIORITY ACTIONS (Next 24 Hours)

### Action 8: Add Template Key Validation ✅

**File:** `~/.openclaw/workspace/antfarm/src/installer/step-ops.ts`

```typescript
// Before executing step, validate all required template keys
function validateTemplateKeys(template: string, context: any): string[] {
  const missing: string[] = [];
  const regex = /\{\{(\w+)\}\}/g;
  let match;
  
  while ((match = regex.exec(template)) !== null) {
    const key = match[1];
    if (!(key in context)) {
      missing.push(key);
    }
  }
  
  return missing;
}

// Use before claimStep
const missing = validateTemplateKeys(inputTemplate, runContext);
if (missing.length > 0) {
  throw new Error(`Missing required template key(s): ${missing.join(', ')}`);
}
```

---

### Action 9: Implement Exponential Backoff 📈

**File:** Cron/job execution logic

```typescript
function calculateRetryDelay(attempt: number): number {
  // Exponential backoff with jitter
  const base = Math.min(30, Math.pow(2, attempt));  // 1, 2, 4, 8, 16, 30, 30...
  const jitter = Math.random() * base * 0.1;  // ±10% jitter
  return (base + jitter) * 1000;  // Convert to ms
}

// Usage on retry
const delay = calculateRetryDelay(step.retry_count);
setTimeout(() => retryStep(stepId), delay);
```

---

### Action 10: Add Missing Indexes 📊

```sql
-- For faster status queries
CREATE INDEX IF NOT EXISTS idx_stories_status ON stories(status);
CREATE INDEX IF NOT EXISTS idx_steps_type ON steps(type);

-- For faster story lookups by index
CREATE INDEX IF NOT EXISTS idx_stories_run_index ON stories(run_id, story_index);
```

---

### Action 11: Git Repository Cleanup 🧹

```bash
cd ~/.openclaw/workspace/BOT-ROZIGRISH

# Push unpushed branches
git push -u origin feature/api-external-integration
git push -u origin feature/giveaway-types

# Clear old stash entries (WARNING: destructive)
git stash list  # Review first
git stash clear  # Or: git stash drop stash@{n} for specific ones

# Fix trailing whitespace
git diff --check  # Identify files
# Edit files to remove trailing whitespace

# Clean up untracked files
git clean -fd --dry-run  # Preview first
git clean -fd  # Execute
```

---

## MEDIUM PRIORITY ACTIONS (Next Week)

### Action 12: Implement Agent Pool Limits 🏊

```typescript
// Limit concurrent runs per agent
const AGENT_POOL_LIMITS: Record<string, number> = {
  'feature-dev_developer': 3,
  'feature-dev_planner': 2,
  'feature-dev_setup': 2,
  'feature-dev_verifier': 2,
  'feature-dev_tester': 2,
  'feature-dev_reviewer': 2
};

function canClaimAgent(agentId: string): boolean {
  const currentRuns = countRunningStepsForAgent(agentId);
  return currentRuns < (AGENT_POOL_LIMITS[agentId] || 1);
}
```

---

### Action 13: Add Circuit Breaker Pattern 🔌

```typescript
class CircuitBreaker {
  private failures = 0;
  private lastFailureTime: number | null = null;
  private state: 'CLOSED' | 'OPEN' | 'HALF_OPEN' = 'CLOSED';
  
  constructor(
    private threshold = 5,
    private timeout = 60000  // 1 minute
  ) {}
  
  async execute<T>(fn: () => Promise<T>): Promise<T> {
    if (this.state === 'OPEN') {
      if (Date.now() - (this.lastFailureTime || 0) > this.timeout) {
        this.state = 'HALF_OPEN';
      } else {
        throw new Error('Circuit breaker is OPEN');
      }
    }
    
    try {
      const result = await fn();
      this.onSuccess();
      return result;
    } catch (error) {
      this.onFailure();
      throw error;
    }
  }
  
  private onSuccess() {
    this.failures = 0;
    this.state = 'CLOSED';
  }
  
  private onFailure() {
    this.failures++;
    this.lastFailureTime = Date.now();
    if (this.failures >= this.threshold) {
      this.state = 'OPEN';
    }
  }
}
```

---

### Action 14: Implement Story Locking 🔒

```sql
-- Add lock column
ALTER TABLE stories ADD COLUMN locked_by_run_id TEXT;
ALTER TABLE stories ADD COLUMN locked_at TEXT;

-- Create index for lock lookups
CREATE INDEX idx_stories_locked ON stories(locked_by_run_id);
```

```typescript
// Before processing story
function lockStory(storyId: string, runId: string): boolean {
  const result = db.prepare(`
    UPDATE stories 
    SET locked_by_run_id = ?, locked_at = datetime('now')
    WHERE id = ? AND (locked_by_run_id IS NULL OR locked_by_run_id = ?)
  `).run(runId, storyId, runId);
  
  return result.changes > 0;
}
```

---

### Action 15: Add Checkpoint/Resume 💾

```yaml
# workflow.yml additions
workflow:
  checkpoint:
    enabled: true
    interval: 5  # Save progress every 5 stories
    resume_from_last: true
```

```typescript
// Save checkpoint after each story
function saveCheckpoint(runId: string, storyIndex: number) {
  db.prepare(`
    INSERT OR REPLACE INTO checkpoints (run_id, last_story_index, saved_at)
    VALUES (?, ?, datetime('now'))
  `).run(runId, storyIndex);
}
```

---

## MONITORING ACTIONS (Ongoing)

### Action 16: Add Health Checks 🏥

```bash
#!/bin/bash
# health-check.sh

# Check for ghost steps
GHOST_COUNT=$(sqlite3 ~/.openclaw/antfarm/antfarm.db "
  SELECT COUNT(*) FROM steps 
  WHERE status='running' AND type='loop' AND current_story_id IS NULL
")

if [ "$GHOST_COUNT" -gt 0 ]; then
  echo "ALERT: $GHOST_COUNT ghost steps detected"
  # Send notification
fi

# Check for zombie runs
ZOMBIE_COUNT=$(sqlite3 ~/.openclaw/antfarm/antfarm.db "
  SELECT COUNT(*) FROM runs r
  LEFT JOIN steps s ON r.id = s.run_id AND s.status IN ('running', 'pending')
  WHERE r.status = 'running'
  GROUP BY r.id
  HAVING COUNT(s.id) = 0
")

if [ "$ZOMBIE_COUNT" -gt 0 ]; then
  echo "ALERT: $ZOMBIE_COUNT zombie runs detected"
fi
```

---

## SUCCESS VERIFICATION CHECKLIST

| Check | Command | Expected Result |
|-------|---------|-----------------|
| Timeout fixed | `grep timeoutSeconds workflow.yml` | ≥ 1800 |
| Ghost steps gone | Ghost step SQL | 0 rows |
| Zombie runs fixed | Zombie run SQL | 0 rows |
| DB locks resolved | `grep "database is locked" dashboard.log` | No new entries |
| Agent paths fixed | Check workflow.yml | Correct paths |
| No orphaned records | Orphan SQL queries | 0 rows |
| Timestamps consistent | Timestamp SQL | All with 'Z' suffix |
| Git clean | `git status` | Clean working tree |

---

## ROLLBACK PLAN

If issues occur after changes:

```bash
# Restore workflow.yml from backup
cp ~/.openclaw/workspace/antfarm/workflows/feature-dev/workflow.yml.bak \
   ~/.openclaw/workspace/antfarm/workflows/feature-dev/workflow.yml

# Restore database from backup
cp ~/.openclaw/antfarm/backups/antfarm-$(date +%Y%m%d)*.db \
   ~/.openclaw/antfarm/antfarm.db

# Restart services
# (depends on your deployment)
```

---

**Plan created:** 2026-03-16  
**Next review:** After Phase 1 completion
