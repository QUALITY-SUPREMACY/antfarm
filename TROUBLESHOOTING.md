# Antfarm Troubleshooting Guide

This document contains troubleshooting guides for common and critical issues in the Antfarm system.

> **Priority Legend:**
> - **P0 (Critical):** System outage, data corruption, or complete functionality failure
> - **P1 (High):** Degraded performance or significant user impact
> - **P2 (Medium):** Non-critical issues with workarounds available

---

## Critical Issues (P0)

### 1. verifyEach Deadlock

Deadlock condition in the `verifyEach` handler that prevents parallel step execution from completing.

#### Symptoms
- Workflow runs stuck in "running" state indefinitely
- Multiple parallel steps created but none progressing
- System appears to hang during parallel execution
- No new steps being processed despite pending work

#### Root Cause
The `verifyEach` handler has a race condition when processing parallel steps. Multiple concurrent executions can create a circular dependency where steps wait for each other to complete, resulting in a deadlock.

#### Detection Query
```sql
-- Find runs with verifyEach that may be deadlocked
SELECT 
    r.id AS run_id,
    r.status,
    r.target_fn,
    COUNT(s.id) AS step_count,
    COUNT(CASE WHEN s.status = 'running' THEN 1 END) AS running_steps,
    COUNT(CASE WHEN s.status = 'pending' THEN 1 END) AS pending_steps,
    MAX(s.created_at) AS last_step_created
FROM runs r
JOIN steps s ON s.run_id = r.id
WHERE r.target_fn LIKE '%verifyEach%'
    AND r.status = 'running'
    AND r.created_at < NOW() - INTERVAL '5 minutes'
GROUP BY r.id, r.status, r.target_fn
HAVING COUNT(s.id) > 1 
    AND COUNT(CASE WHEN s.status = 'running' THEN 1 END) > 0
    AND COUNT(CASE WHEN s.status = 'pending' THEN 1 END) > 0;
```

#### Workaround (SQL Cleanup)
```sql
-- WARNING: Emergency fix only - manually mark deadlocked steps
BEGIN;

-- Identify stuck steps
UPDATE steps 
SET status = 'failed',
    output = '{"error": "Deadlock recovery - step manually failed"}'::jsonb
WHERE id IN (
    SELECT s.id
    FROM steps s
    JOIN runs r ON r.id = s.run_id
    WHERE r.target_fn LIKE '%verifyEach%'
        AND r.status = 'running'
        AND s.status = 'running'
        AND s.updated_at < NOW() - INTERVAL '10 minutes'
);

-- Force run to failed state
UPDATE runs 
SET status = 'failed',
    error = '{"error": "Deadlock detected and recovered"}'::jsonb
WHERE target_fn LIKE '%verifyEach%'
    AND status = 'running'
    AND created_at < NOW() - INTERVAL '15 minutes';

COMMIT;
```

#### Permanent Fix Options
1. **Implement timeout-based deadlock detection:** Add a watchdog that checks for step execution timeouts
2. **Add row-level locking:** Use `SELECT FOR UPDATE` when claiming steps
3. **Implement step queuing:** Use a proper job queue (e.g., Redis, RabbitMQ) instead of polling
4. **Reduce parallel batch size:** Limit `verifyEach` to process fewer items concurrently

---

### 2. Cron Timestamp Drift (Year 58173)

Cron jobs scheduled far into the future due to timestamp unit confusion (seconds vs milliseconds).

#### Symptoms
- Cron jobs not executing as expected
- Jobs showing next run time in year 58173 or similarly distant future
- `next_run` column contains impossibly large timestamp values
- Scheduler appears to be "stuck" or not picking up jobs

#### Root Cause
The cron scheduler expects Unix timestamps in **seconds** but receives values in **milliseconds**. This causes the next run time to be calculated as year 58173+ (approx. 56 billion seconds from epoch).

#### Detection
```sql
-- Find cron jobs with timestamp drift
SELECT 
    id,
    job_name,
    schedule,
    next_run,
    to_timestamp(next_run) AT TIME ZONE 'UTC' AS next_run_readable,
    created_at,
    CASE 
        WHEN next_run > 1000000000000 THEN 'MILLISECONDS (BUG!)'
        WHEN next_run > 2000000000 THEN 'LIKELY MILLISECONDS'
        ELSE 'SECONDS (OK)'
    END AS timestamp_unit
FROM cron_jobs
WHERE next_run > 2000000000  -- Anything beyond ~2033 in seconds
ORDER BY next_run DESC;
```

#### Fix (SQL UPDATE)
```sql
-- Convert millisecond timestamps back to seconds
UPDATE cron_jobs 
SET next_run = next_run / 1000
WHERE next_run > 1000000000000;  -- Values that are clearly in milliseconds

-- Verify fix
SELECT 
    id,
    job_name,
    to_timestamp(next_run) AT TIME ZONE 'UTC' AS next_run_corrected
FROM cron_jobs
WHERE next_run BETWEEN 0 AND 2000000000
ORDER BY next_run;
```

#### Prevention (Startup Script)
Add to your application startup script:

```bash
#!/bin/bash
# startup.sh - Application startup with cron validation

echo "Validating cron job timestamps..."

psql $DATABASE_URL -c "
    DO \$\$
    DECLARE
        fixed_count INTEGER;
    BEGIN
        UPDATE cron_jobs 
        SET next_run = next_run / 1000
        WHERE next_run > 1000000000000;
        
        GET DIAGNOSTICS fixed_count = ROW_COUNT;
        
        IF fixed_count > 0 THEN
            RAISE NOTICE 'Fixed % cron jobs with millisecond timestamps', fixed_count;
        END IF;
    END \$\$;
"

# Continue with normal startup
exec node dist/index.js
```

Or as a Node.js migration check:
```javascript
// migrations/fix-cron-timestamps.js
async function fixCronTimestamps(pool) {
    const result = await pool.query(`
        UPDATE cron_jobs 
        SET next_run = next_run / 1000
        WHERE next_run > 1000000000000
        RETURNING id, job_name
    `);
    
    if (result.rows.length > 0) {
        console.warn(`Fixed ${result.rows.length} cron jobs with millisecond timestamps:`);
        result.rows.forEach(row => console.warn(`  - ${row.job_name} (${row.id})`));
    }
}

module.exports = { fixCronTimestamps };
```

---

### 3. Ghost Steps

Steps that remain in "running" state after their parent run has completed or failed.

#### Symptoms
- Database shows steps with status 'running' but associated run is 'completed' or 'failed'
- Agent workload queries return incorrect counts
- Steps appear to be executing but make no progress
- Dashboard shows inflated "active" step counts

#### Root Cause
Race condition during run completion: The run status is updated before all step statuses are properly synchronized. This can occur when:
1. Run completes/fails while steps are still being updated
2. Step update transaction fails independently of run update
3. Concurrent step processing with incomplete error handling

#### Detection Query
```sql
-- Find ghost steps (running steps for non-running runs)
SELECT 
    s.id AS step_id,
    s.status AS step_status,
    s.step_name,
    s.updated_at AS step_last_updated,
    r.id AS run_id,
    r.status AS run_status,
    r.target_fn,
    r.updated_at AS run_last_updated,
    EXTRACT(EPOCH FROM (NOW() - s.updated_at))/60 AS minutes_since_step_update
FROM steps s
JOIN runs r ON r.id = s.run_id
WHERE s.status = 'running'
    AND r.status != 'running'
ORDER BY s.updated_at DESC;

-- Count ghost steps by run status
SELECT 
    r.status AS run_status,
    COUNT(*) AS ghost_step_count
FROM steps s
JOIN runs r ON r.id = s.run_id
WHERE s.status = 'running'
    AND r.status != 'running'
GROUP BY r.status;
```

#### Immediate Fix
```sql
-- Fix ghost steps by syncing with run status
BEGIN;

-- Mark ghost steps as failed where run failed
UPDATE steps 
SET status = 'failed',
    output = COALESCE(
        output || '{"_ghost_recovery": "Run failed, step marked as failed"}'::jsonb,
        '{"_ghost_recovery": "Run failed, step marked as failed"}'::jsonb
    ),
    ended_at = COALESCE(ended_at, NOW())
FROM runs r
WHERE steps.run_id = r.id
    AND steps.status = 'running'
    AND r.status = 'failed';

-- Mark ghost steps as completed where run succeeded
UPDATE steps 
SET status = 'completed',
    output = COALESCE(
        output || '{"_ghost_recovery": "Run completed, step marked as completed"}'::jsonb,
        '{"_ghost_recovery": "Run completed, step marked as completed"}'::jsonb
    ),
    ended_at = COALESCE(ended_at, r.ended_at, NOW())
FROM runs r
WHERE steps.run_id = r.id
    AND steps.status = 'running'
    AND r.status = 'completed';

-- For cancelled runs
UPDATE steps 
SET status = 'cancelled',
    output = COALESCE(
        output || '{"_ghost_recovery": "Run cancelled, step marked as cancelled"}'::jsonb,
        '{"_ghost_recovery": "Run cancelled, step marked as cancelled"}'::jsonb
    ),
    ended_at = COALESCE(ended_at, NOW())
FROM runs r
WHERE steps.run_id = r.id
    AND steps.status = 'running'
    AND r.status = 'cancelled';

COMMIT;
```

#### Recurring Issue Handling
Add a scheduled cleanup job:

```sql
-- Create a periodic cleanup function
CREATE OR REPLACE FUNCTION cleanup_ghost_steps()
RETURNS INTEGER AS $$
DECLARE
    fixed_count INTEGER;
BEGIN
    -- Update all ghost steps
    WITH ghost_updates AS (
        UPDATE steps 
        SET status = CASE r.status
                WHEN 'failed' THEN 'failed'
                WHEN 'completed' THEN 'completed'
                WHEN 'cancelled' THEN 'cancelled'
                ELSE 'failed'
            END,
            ended_at = COALESCE(ended_at, NOW()),
            updated_at = NOW()
        FROM runs r
        WHERE steps.run_id = r.id
            AND steps.status = 'running'
            AND r.status != 'running'
        RETURNING steps.id
    )
    SELECT COUNT(*) INTO fixed_count FROM ghost_updates;
    
    RETURN fixed_count;
END;
$$ LANGUAGE plpgsql;

-- Run cleanup (can be scheduled via pg_cron or application scheduler)
SELECT cleanup_ghost_steps();
```

---

## High Priority Issues (P1)

### 1. Database Locking

Excessive row or table locking causing performance degradation.

#### Symptoms
- Queries taking significantly longer than usual
- "Lock wait timeout exceeded" errors
- Deadlock exceptions in logs
- Cascading query slowdowns during peak load

#### Detection
```sql
-- Active locks and blocked queries
SELECT 
    blocked_locks.pid AS blocked_pid,
    blocked_activity.usename AS blocked_user,
    blocking_locks.pid AS blocking_pid,
    blocking_activity.usename AS blocking_user,
    blocked_activity.query AS blocked_statement,
    blocking_activity.query AS blocking_statement
FROM pg_catalog.pg_locks blocked_locks
JOIN pg_catalog.pg_stat_activity blocked_activity ON blocked_activity.pid = blocked_locks.pid
JOIN pg_catalog.pg_locks blocking_locks 
    ON blocking_locks.locktype = blocked_locks.locktype
    AND blocking_locks.relation = blocked_locks.relation
    AND blocking_locks.pid != blocked_locks.pid
JOIN pg_catalog.pg_stat_activity blocking_activity ON blocking_activity.pid = blocking_locks.pid
WHERE NOT blocked_locks.granted;

-- Long-running transactions
SELECT 
    pid,
    usename,
    application_name,
    state,
    EXTRACT(EPOCH FROM (NOW() - xact_start))/60 AS transaction_minutes,
    LEFT(query, 100) AS query_preview
FROM pg_stat_activity
WHERE xact_start IS NOT NULL
    AND state != 'idle'
ORDER BY xact_start;
```

#### Mitigation
```sql
-- Kill long-running queries (use with caution!)
SELECT pg_cancel_backend(pid) FROM pg_stat_activity 
WHERE state = 'active' 
    AND NOW() - query_start > INTERVAL '10 minutes'
    AND query NOT LIKE '%pg_stat_activity%';

-- For stuck locks, terminate the blocking process
SELECT pg_terminate_backend(pid) FROM pg_stat_activity 
WHERE pid = :blocking_pid;
```

**Prevention:**
1. Add appropriate indexes for frequently locked columns
2. Reduce transaction scope - commit more frequently
3. Use advisory locks for application-level locking
4. Implement connection pooling with appropriate limits

---

### 2. Timeout Mismatches

Inconsistent timeout configurations causing premature or delayed failure detection.

#### Symptoms
- Steps timing out before expected duration
- "Step timeout exceeded" errors despite adequate processing time
- Steps running indefinitely without timeout enforcement
- Inconsistent behavior across different step types

#### Detection
```sql
-- Review current timeout configurations
SELECT 
    target_fn,
    timeout_seconds,
    CASE 
        WHEN timeout_seconds < 30 THEN 'TOO SHORT'
        WHEN timeout_seconds > 3600 THEN 'VERY LONG'
        ELSE 'OK'
    END AS timeout_assessment
FROM workflow_config
WHERE timeout_seconds IS NOT NULL;
```

#### Fix (Align Timeouts)
```sql
-- Standardize timeouts by workflow type
UPDATE workflow_config 
SET timeout_seconds = CASE target_fn
    WHEN 'quick_check' THEN 30
    WHEN 'data_processing' THEN 300
    WHEN 'batch_job' THEN 1800
    WHEN 'long_running_task' THEN 3600
    ELSE 300  -- default
END
WHERE target_fn IN ('quick_check', 'data_processing', 'batch_job', 'long_running_task');
```

**Best Practices:**
- Keep database timeout ≥ application timeout + buffer
- Document expected execution times per step type
- Implement progressive timeouts (warning at 80%, hard stop at 100%)

---

### 3. Failed Runs

Runs that have failed and require recovery or retry.

#### Symptoms
- High volume of failed runs in monitoring
- Users reporting incomplete workflows
- Error rates exceeding SLA thresholds

#### Detection
```sql
-- Recent failed runs with error details
SELECT 
    r.id,
    r.target_fn,
    r.status,
    r.error->>'message' AS error_message,
    r.error->>'stack' AS error_stack,
    r.created_at,
    r.updated_at
FROM runs r
WHERE r.status = 'failed'
    AND r.created_at > NOW() - INTERVAL '24 hours'
ORDER BY r.created_at DESC
LIMIT 50;

-- Failed runs grouped by error pattern
SELECT 
    COALESCE(r.error->>'message', 'Unknown') AS error_pattern,
    COUNT(*) AS failure_count,
    MIN(r.created_at) AS first_occurrence,
    MAX(r.created_at) AS last_occurrence
FROM runs r
WHERE r.status = 'failed'
    AND r.created_at > NOW() - INTERVAL '7 days'
GROUP BY r.error->>'message'
ORDER BY failure_count DESC;
```

#### Recovery Options
```sql
-- Option 1: Retry specific failed runs
UPDATE runs 
SET status = 'pending',
    error = NULL,
    retry_count = COALESCE(retry_count, 0) + 1,
    updated_at = NOW()
WHERE id IN (:run_ids)
    AND status = 'failed';

-- Option 2: Bulk retry by error pattern (be careful!)
UPDATE runs 
SET status = 'pending',
    error = NULL,
    retry_count = COALESCE(retry_count, 0) + 1
WHERE status = 'failed'
    AND error->>'message' LIKE '%timeout%'  -- Specific error pattern
    AND retry_count < 3
    AND created_at > NOW() - INTERVAL '24 hours';
```

---

## Medium Priority Issues (P2)

### 1. Delivery Failures

Webhook or callback delivery failures due to network issues or endpoint unavailability.

#### Symptoms
- "Delivery failed" errors in logs
- Callbacks not reaching external systems
- Retry exhaustion for delivery attempts

#### Detection
```sql
-- Failed deliveries
SELECT 
    d.id,
    d.run_id,
    d.endpoint,
    d.attempt_count,
    d.last_error,
    d.created_at,
    d.last_attempt_at
FROM deliveries d
WHERE d.status = 'failed'
    OR (d.status = 'pending' AND d.attempt_count > 5)
ORDER BY d.created_at DESC
LIMIT 50;
```

#### Fix (bestEffort: true)
When configuring webhooks, enable `bestEffort` mode for non-critical notifications:

```javascript
// Configuration option
const webhookConfig = {
    endpoint: 'https://api.example.com/webhook',
    bestEffort: true,  // Don't block on delivery failure
    retryAttempts: 3,
    retryBackoff: 'exponential'
};
```

Or update existing configurations:
```sql
-- Mark certain delivery types as best-effort
UPDATE webhook_config 
SET best_effort = true,
    max_retries = 3
WHERE event_type IN ('status_update', 'progress_notify')
    AND best_effort = false;
```

---

### 2. High Retry Count

Steps or runs exceeding expected retry thresholds.

#### Symptoms
- Runs with retry_count > 10
- Same step failing repeatedly
- Resource waste on doomed retries

#### Analysis
```sql
-- Runs with excessive retries
SELECT 
    r.id,
    r.target_fn,
    r.status,
    r.retry_count,
    r.error->>'message' AS last_error,
    r.created_at,
    r.updated_at,
    CASE 
        WHEN r.retry_count > 10 THEN 'EXCESSIVE'
        WHEN r.retry_count > 5 THEN 'HIGH'
        ELSE 'NORMAL'
    END AS retry_level
FROM runs r
WHERE r.retry_count > 5
ORDER BY r.retry_count DESC
LIMIT 50;

-- Steps with high retry counts
SELECT 
    s.step_name,
    s.status,
    COUNT(*) AS occurrence_count,
    AVG(s.attempt_count) AS avg_attempts,
    MAX(s.attempt_count) AS max_attempts
FROM steps s
WHERE s.created_at > NOW() - INTERVAL '7 days'
GROUP BY s.step_name, s.status
HAVING AVG(s.attempt_count) > 3
ORDER BY avg_attempts DESC;
```

#### Fix
```sql
-- Cap retries for stuck runs
UPDATE runs 
SET status = 'failed',
    error = COALESCE(error, '{}'::jsonb) || '{"_max_retries_exceeded": true}'::jsonb
WHERE retry_count > 10
    AND status IN ('pending', 'running');

-- Update retry configuration to prevent future issues
UPDATE workflow_config 
SET max_retries = LEAST(max_retries, 5),
    retry_backoff_multiplier = 2.0
WHERE max_retries > 10;
```

---

## Diagnostic Queries

### Ghost Step Detection
```sql
-- Find running steps for completed/failed runs
SELECT 
    s.id AS step_id,
    s.step_name,
    s.status AS step_status,
    r.id AS run_id,
    r.status AS run_status,
    EXTRACT(EPOCH FROM (NOW() - s.updated_at))/60 AS stale_minutes
FROM steps s
JOIN runs r ON r.id = s.run_id
WHERE s.status = 'running'
    AND r.status != 'running'
ORDER BY s.updated_at DESC;
```

### Run Status Overview
```sql
-- Current run status summary
SELECT 
    status,
    target_fn,
    COUNT(*) AS count,
    MIN(created_at) AS oldest,
    MAX(created_at) AS newest
FROM runs
WHERE created_at > NOW() - INTERVAL '24 hours'
GROUP BY status, target_fn
ORDER BY count DESC;
```

### Step Progress Tracking
```sql
-- Step progress for active runs
SELECT 
    r.id AS run_id,
    r.target_fn,
    r.status AS run_status,
    COUNT(s.id) AS total_steps,
    COUNT(CASE WHEN s.status = 'completed' THEN 1 END) AS completed_steps,
    COUNT(CASE WHEN s.status = 'running' THEN 1 END) AS running_steps,
    COUNT(CASE WHEN s.status = 'pending' THEN 1 END) AS pending_steps,
    COUNT(CASE WHEN s.status = 'failed' THEN 1 END) AS failed_steps,
    ROUND(
        COUNT(CASE WHEN s.status = 'completed' THEN 1 END) * 100.0 / NULLIF(COUNT(s.id), 0),
        2
    ) AS completion_pct
FROM runs r
LEFT JOIN steps s ON s.run_id = r.id
WHERE r.status = 'running'
GROUP BY r.id, r.target_fn, r.status
ORDER BY completion_pct ASC;
```

### Cron Job Status
```sql
-- Cron job health check
SELECT 
    id,
    job_name,
    schedule,
    to_timestamp(next_run) AT TIME ZONE 'UTC' AS next_run_time,
    CASE 
        WHEN next_run > EXTRACT(EPOCH FROM NOW()) + 86400 THEN 'SCHEDULED_FAR_FUTURE'
        WHEN next_run < EXTRACT(EPOCH FROM NOW()) THEN 'OVERDUE'
        WHEN next_run > 1000000000000 THEN 'MILLIS_BUG'
        ELSE 'OK'
    END AS health_status,
    enabled,
    last_run_at,
    last_run_status
FROM cron_jobs
ORDER BY next_run;
```

### Agent Workload
```sql
-- Current agent workload distribution
SELECT 
    s.agent_id,
    COUNT(CASE WHEN s.status = 'running' THEN 1 END) AS active_tasks,
    COUNT(CASE WHEN s.status = 'pending' THEN 1 END) AS pending_tasks,
    MIN(s.created_at) AS oldest_task,
    MAX(s.updated_at) AS most_recent_update
FROM steps s
JOIN runs r ON r.id = s.run_id
WHERE r.status = 'running'
    AND s.created_at > NOW() - INTERVAL '24 hours'
GROUP BY s.agent_id
ORDER BY active_tasks DESC;
```

### System Health Dashboard
```sql
-- One-query system health check
WITH run_stats AS (
    SELECT 
        COUNT(*) FILTER (WHERE status = 'running') AS running_runs,
        COUNT(*) FILTER (WHERE status = 'failed' AND created_at > NOW() - INTERVAL '1 hour') AS recent_failures,
        COUNT(*) FILTER (WHERE status = 'pending') AS pending_runs
    FROM runs
    WHERE created_at > NOW() - INTERVAL '24 hours'
),
step_stats AS (
    SELECT 
        COUNT(*) FILTER (WHERE status = 'running' AND updated_at < NOW() - INTERVAL '10 minutes') AS stale_steps,
        COUNT(*) FILTER (WHERE status = 'running') AS running_steps
    FROM steps
),
cron_stats AS (
    SELECT 
        COUNT(*) FILTER (WHERE next_run > 1000000000000) AS broken_cron,
        COUNT(*) FILTER (WHERE enabled AND next_run < EXTRACT(EPOCH FROM NOW())) AS overdue_cron
    FROM cron_jobs
)
SELECT 
    r.running_runs,
    r.recent_failures,
    r.pending_runs,
    s.running_steps,
    s.stale_steps,
    c.broken_cron,
    c.overdue_cron,
    CASE 
        WHEN r.recent_failures > 100 THEN 'CRITICAL'
        WHEN s.stale_steps > 10 THEN 'WARNING'
        WHEN c.broken_cron > 0 THEN 'WARNING'
        ELSE 'HEALTHY'
    END AS overall_status
FROM run_stats r, step_stats s, cron_stats c;
```

---

## Quick Reference

| Issue | Priority | Detection Query | Quick Fix |
|-------|----------|-----------------|-----------|
| verifyEach Deadlock | P0 | `verifyEach` + multiple running steps | Fail stuck steps manually |
| Cron Timestamp Drift | P0 | `next_run > 1000000000000` | Divide by 1000 |
| Ghost Steps | P0 | `steps.status='running' AND runs.status!='running'` | Update step status to match run |
| Database Locking | P1 | `pg_locks` + `pg_stat_activity` | Cancel/terminate blocking queries |
| Timeout Mismatches | P1 | `workflow_config.timeout_seconds` | Standardize timeout values |
| Failed Runs | P1 | `runs.status='failed'` | Retry with `status='pending'` |
| Delivery Failures | P2 | `deliveries.status='failed'` | Enable `bestEffort: true` |
| High Retry Count | P2 | `retry_count > 10` | Cap retries, mark as failed |

---

*Last updated: 2026-03-15*
