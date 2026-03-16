# 📊 ANTFARM PRIORITY MATRIX

## Impact vs Effort Analysis

```
                    HIGH IMPACT
                         │
                         │
    ┌────────────────────┼────────────────────┐
    │                    │                    │
    │  ○ Git cleanup     │  ● Fix timeout     │
    │  ○ Add indexes     │  ● Kill ghost step │
    │                    │  ● Fix DB locks    │
    │    DELEGATE        │       DO FIRST     │
LOW │                    │                    │ HIGH
EFFORT├───────────────────┼────────────────────┤ EFFORT
    │                    │                    │
    │  ○ Circuit breaker │  ● Agent paths     │
    │  ○ Story locking   │  ● DB integrity    │
    │                    │  ● Timestamp fix   │
    │     POSTPONE       │     SCHEDULE       │
    │                    │                    │
    └────────────────────┼────────────────────┘
                         │
                         │
                    LOW IMPACT
```

---

## 🔴 DO FIRST (Critical - High Impact, Low Effort)

| Priority | Action | Effort | Impact | Owner |
|----------|--------|--------|--------|-------|
| 1 | **Fix timeoutSeconds: 120 → 1800** | 5 min | CRITICAL | Admin |
| 2 | **Kill ghost step ffe27b47...** | 5 min | HIGH | DBA |
| 3 | **Reset 10 zombie runs** | 10 min | HIGH | DBA |
| 4 | **Add PRAGMA busy_timeout = 5000** | 15 min | HIGH | Dev |

**Expected Result:** 85% reduction in failures within 1 hour

---

## 🟠 SCHEDULE (High - High Impact, High Effort)

| Priority | Action | Effort | Impact | Owner |
|----------|--------|--------|--------|-------|
| 5 | Fix agent configuration paths | 30 min | HIGH | Dev |
| 6 | Database integrity cleanup | 1 hour | HIGH | DBA |
| 7 | Standardize timestamp formats | 1 hour | MEDIUM | Dev |
| 8 | Add template key validation | 2 hours | HIGH | Dev |

**Expected Result:** Eliminate config errors and data inconsistencies

---

## 🟡 DELEGATE (Medium - High Impact, Low Effort)

| Priority | Action | Effort | Impact | Owner |
|----------|--------|--------|--------|-------|
| 9 | Add database indexes | 15 min | MEDIUM | DBA |
| 10 | Git repository cleanup | 30 min | LOW | Dev |
| 11 | Fix PR max_retries | 5 min | LOW | Admin |
| 12 | Add agent-browser skill | 5 min | LOW | Admin |

**Expected Result:** Performance improvements and cleanup

---

## 🟢 POSTPONE (Low - Low Impact, High Effort)

| Priority | Action | Effort | Impact | Owner |
|----------|--------|--------|--------|-------|
| 13 | Implement circuit breaker | 4 hours | MEDIUM | Dev |
| 14 | Add story locking | 4 hours | MEDIUM | Dev |
| 15 | Implement checkpoints | 8 hours | MEDIUM | Dev |
| 16 | Add agent pool limits | 4 hours | LOW | Dev |

**Expected Result:** Long-term stability improvements

---

## 📈 Fix Progress Tracker

```
Phase 1: Emergency Fixes [████░░░░░░] 40%
├── ☐ Fix timeout
├── ☐ Kill ghost step
├── ☐ Reset zombie runs
└── ☐ Add busy_timeout

Phase 2: Database Integrity [░░░░░░░░░░] 0%
├── ☐ Fix status inconsistencies
├── ☐ Add indexes
├── ☐ Enable FK enforcement
└── ☐ Standardize timestamps

Phase 3: Configuration [░░░░░░░░░░] 0%
├── ☐ Fix agent paths
├── ☐ Add missing skills
├── ☐ Add template validation
└── ☐ Implement backoff

Phase 4: Resource Management [░░░░░░░░░░] 0%
├── ☐ Agent pool limits
├── ☐ Story locking
├── ☐ Circuit breaker
└── ☐ Checkpoints
```

---

## 🎯 Quick Wins (5-minute fixes)

| # | Fix | File | Line | Command |
|---|-----|------|------|---------|
| 1 | timeoutSeconds | workflow.yml | 14 | `sed -i 's/timeoutSeconds: 120/timeoutSeconds: 1800/' workflow.yml` |
| 2 | tester skill | workflow.yml | ~280 | Add `- agent-browser` under skills |
| 3 | PR retries | workflow.yml | ~331 | Change `max_retries: 2` to `max_retries: 3` |

---

## 📊 Risk vs Reward Analysis

| Action | Risk if NOT Fixed | Reward if Fixed | Risk of Fix |
|--------|-------------------|-----------------|-------------|
| timeoutSeconds | 85% failure rate | 60%+ success | Low |
| ghost step | DB locks, hangs | Stability | Very Low |
| zombie runs | Resource leak | Clean state | Very Low |
| DB busy_timeout | Dashboard crashes | Reliability | Low |
| agent paths | Agent failures | Correct execution | Low |
| DB integrity | Data corruption | Consistency | Medium |
| timestamps | Calculation errors | Accuracy | Low |

---

## ⏱️ Timeline Estimate

| Phase | Duration | Cumulative Success Rate |
|-------|----------|------------------------|
| Baseline | - | 9% |
| Phase 1 (Emergency) | 30 min | 60% |
| Phase 2 (DB Integrity) | +4 hours | 75% |
| Phase 3 (Config) | +8 hours | 85% |
| Phase 4 (Resources) | +24 hours | 90% |

**Target: 90% success rate within 36 hours**

---

## 🔗 Related Documents

- `antfarm-swarm-audit-report.md` - Full findings from 20 agents
- `antfarm-action-plan.md` - Detailed implementation steps
- `antfarm.db` - SQLite database
- `workflow.yml` - Main workflow configuration
