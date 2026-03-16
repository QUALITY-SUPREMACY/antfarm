## Overview
Development roadmap for Antfarm based on operational experience

## Phase 1: Stability (P0) - Immediate

### Automated Ghost Step Cleanup
- Problem: Ghost steps return after manual cleanup
- Solution: Automated detection and cleanup
- Implementation: Cron job or gateway plugin
- Status: Proposed

### Cron Drift Startup Script
- Problem: Timestamps drift to year 58173 on restart
- Solution: Auto-reset script on gateway start
- Implementation: Node.js script in startup sequence
- Status: Proposed

### Failed Run Auto-Retry
- Problem: Run #1 permanently failed
- Solution: Auto-retry with increased max_retries
- Implementation: Medic enhancement
- Status: Proposed

## Phase 2: Reliability (P1) - Short Term

### Database Connection Pooling
- Problem: "database is locked" errors
- Solution: Connection pool for SQLite
- Implementation: better-sqlite3 or similar
- Status: Proposed

### Enhanced Monitoring
- Problem: Limited visibility into system health
- Solution: Metrics endpoint, health dashboard
- Implementation: Prometheus metrics, Grafana dashboard
- Status: Proposed

### Webhook Notifications
- Problem: Telegram delivery failures
- Solution: Generic webhook support
- Implementation: Configurable webhook URLs
- Status: Proposed

## Phase 3: Architecture (P2) - Medium Term

### PostgreSQL Backend
- Problem: SQLite limitations at scale
- Solution: PostgreSQL as optional backend
- Implementation: Knex.js or similar abstraction
- Status: Long-term

### verifyEach Redesign
- Problem: Architectural deadlock
- Solution: Alternative verification pattern
- Implementation: Workflow engine changes
- Status: Requires careful design

### Distributed Mode
- Problem: Single-node limitations
- Solution: Multi-node gateway support
- Implementation: Redis for coordination
- Status: Long-term

## Phase 4: Features (P3) - Nice to Have

### Workflow Visualizer
- Web UI for workflow definition
- Real-time run visualization

### Agent Market
- Pre-built agent templates
- Community sharing

### A/B Testing for Agents
- Compare agent configurations
- Performance metrics

## Completed Items

### ✅ Phase 1 Fixes (2026-03-16)
- Cron timestamp reset
- Ghost steps cleanup
- Zombie runs completion
- Medic delivery fix

### ✅ Phase 2 Fixes (2026-03-16)
- max_retries nesting fix
- Antfarm rebuild v0.5.1
- Timeout alignment 600→180
- max_retries standardization

## Contribution Guidelines

### Timeline Estimates

| Phase | Duration | Resources |
|-------|----------|-----------|
| Phase 1 | 1-2 weeks | 1 developer |
| Phase 2 | 1-2 months | 1-2 developers |
| Phase 3 | 3-6 months | 2-3 developers |
| Phase 4 | Ongoing | Community |

### Proposing Features

1. Open an issue with the `roadmap` label
2. Include problem statement, proposed solution, and implementation approach
3. Tag with priority: P0 (Critical), P1 (Important), P2 (Planned), P3 (Nice to have)

### Implementation Process

1. Fork the repository
2. Create a feature branch: `feature/phase-X/description`
3. Add tests for new functionality
4. Update documentation
5. Submit pull request with detailed description

### Resource Requirements

- **Phase 1-2**: Core team resources only
- **Phase 3**: Additional backend expertise required
- **Phase 4**: Community contributions welcome
