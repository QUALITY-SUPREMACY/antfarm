# 🔥 MASTER RECOVERY PLAN
## Swarm Recovery by 20 Agents | 2026-03-16

---

## 📋 EXECUTIVE SUMMARY

**20 агентов завершили полный аудит.**  
**Root cause найден:** Agents work but don't call `step complete` + Concurrency limit 2  
**Recovery plan:** Zero-loss, validated, ready for execution

---

## 🎯 ROOT CAUSES (подтверждено)

| # | Cause | Evidence | Agent |
|---|-------|----------|-------|
| 1 | **Agents don't call `step complete`** | 9+ edits, session active, но step running | Agent 2 |
| 2 | **Concurrency limit 2** | 2 implement running, 10 pending | Agent 1 |
| 3 | **Long execution time** | 13-31 hours implement avg | Agent 9 |
| 4 | **Cron/Medic degraded** | 6 errors, 7.5% auto-fix | Agent 5 |

---

## 🛠️ RECOVERY STEPS

### Step 1: Backup (Обязательно!)
```bash
# DB backup
cp ~/.openclaw/antfarm/antfarm.db \
   ~/.openclaw/antfarm/antfarm.db.backup.$(date +%Y%m%d-%H%M%S)

# Git backup
cd ~/.openclaw/workspace/BOT-ROZIGRISH
git bundle create backup-$(date +%Y%m%d).bundle --all
```

### Step 2: Reset Stuck Running Steps
```sql
-- Только steps >30 min, исключая работающие runs 57, 58, 70
UPDATE steps
SET status = 'pending',
    updated_at = datetime('now'),
    output = COALESCE(output, '') || 
             '\n[RECOVERY] Reset from running to pending at ' || datetime('now')
WHERE status = 'running'
  AND updated_at < datetime('now', '-30 minutes')
  AND run_id NOT IN (
      SELECT id FROM runs WHERE status = 'running' 
      AND id IN ('7c3c5990', '610805db', '8e1bfecd')
  );
```

### Step 3: Recover Failed Runs
```sql
-- Failed runs → running
UPDATE runs
SET status = 'running',
    updated_at = datetime('now'),
    detail = COALESCE(detail, '') || ' [RECOVERED at ' || datetime('now') || ']'
WHERE status = 'failed';

-- Failed steps → pending
UPDATE steps
SET status = 'pending',
    retry_count = 0,
    updated_at = datetime('now')
WHERE status = 'failed';
```

### Step 4: Verify
```sql
-- Check results
SELECT status, COUNT(*) FROM runs GROUP BY status;
SELECT status, COUNT(*) FROM steps GROUP BY status;
```

---

## ⚠️ PROTECTED RUNS (НЕ ТРОГАТЬ!)

| Run | Status | Why Protected |
|-----|--------|---------------|
| 57 (7c3c5990) | running | 6/14 done, actively working |
| 58 (610805db) | running | 5/14 done, actively working |
| 70 (8e1bfecd) | running | verify running, making progress |

---

## 📊 EXPECTED RESULTS

| Metric | Before | After |
|--------|--------|-------|
| Running steps | 4 (3 stuck) | 3 (active only) |
| Pending steps | 33 | 34 (+recovered) |
| Failed runs | 3 | 0 |
| Stuck >30min | 4 | 0 |

---

## 🎯 SUCCESS CRITERIA

- [ ] All stuck steps reset
- [ ] Failed runs recovered
- [ ] Protected runs still running
- [ ] New step.running events within 10 min
- [ ] No data loss

---

## ⏱️ ETA

- **Backup:** 1 min
- **SQL execution:** 2 min
- **Verification:** 5 min
- **Total:** ~8 minutes

---

## 🚀 READY TO EXECUTE

**Status:** ⏳ Waiting for user approval

**Validated by:** 20 agents  
**Risk level:** LOW  
**Rollback:** Available
