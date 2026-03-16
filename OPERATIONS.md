# Antfarm Operations Guide

This guide covers deployment, maintenance, backup, and recovery procedures for the Antfarm system.

---

## 1. Deployment Guide

### First-time Setup

```bash
# Install Node.js >=22 (required runtime)
# Then install the gateway
npm install -g openclaw@latest
# or: pnpm add -g openclaw@latest

# Run the onboarding wizard
openclaw onboard --install-daemon
```

The wizard will:
- Create `~/.openclaw/` state directory
- Generate `openclaw.json` configuration
- Install the Gateway daemon (launchd on macOS, systemd on Linux)
- Configure initial auth tokens

### Building from Source

```bash
git clone https://github.com/openclaw/openclaw.git
cd openclaw

# Install dependencies (pnpm recommended)
pnpm install

# Build UI (auto-installs UI deps on first run)
pnpm ui:build

# Build the project
pnpm build

# Run onboarding with local build
pnpm openclaw onboard --install-daemon

# Dev loop (auto-reload on TS changes)
pnpm gateway:watch
```

### Starting Gateway Service

**Via CLI (foreground):**
```bash
# Start with verbose logging
openclaw gateway --port 18789 --verbose

# Start allowing unconfigured state (Docker/container use)
openclaw gateway --allow-unconfigured
```

**Via Daemon (background):**
```bash
# Check daemon status
openclaw status

# Restart the gateway service
openclaw restart

# Start if not running
openclaw start
```

**Docker Deployment:**
```bash
# Build image
docker build -t openclaw .

# Run with host networking (recommended)
docker run --network host -v ~/.openclaw:/home/node/.openclaw openclaw

# Or with port mapping (requires bind to 0.0.0.0)
docker run -p 18789:18789 -e OPENCLAW_GATEWAY_BIND=0.0.0.0 openclaw
```

---

## 2. Backup Procedures

### What to Backup

| Component | Path | Priority |
|-----------|------|----------|
| Config file | `~/.openclaw/openclaw.json` | Critical |
| Session store | `~/.openclaw/agents/*/sessions/sessions.json` | High |
| Session transcripts | `~/.openclaw/agents/*/sessions/*.jsonl` | Medium |
| OAuth credentials | `~/.openclaw/oauth/` | Critical |
| Workspace skills | `~/.openclaw/workspace/skills/` | Medium |
| Agent identities | `~/.openclaw/agents/` | High |

### Automated Backup Scripts

**Create backup (built-in):**
```bash
# Full backup (config + state + workspace)
openclaw backup create --output ~/backups/

# Config-only backup
openclaw backup create --only-config --output ~/backups/

# Dry run to see what would be backed up
openclaw backup create --dry-run

# With verification
openclaw backup create --verify --output ~/backups/
```

**Manual tar backup script:**
```bash
#!/bin/bash
set -euo pipefail

BACKUP_DIR="${HOME}/backups/antfarm"
TIMESTAMP=$(date +%Y%m%d_%H%M%S)
mkdir -p "$BACKUP_DIR"

# Create backup
tar czf "$BACKUP_DIR/backup_${TIMESTAMP}.tar.gz" \
  -C "$HOME" \
  .openclaw/openclaw.json \
  .openclaw/oauth \
  .openclaw/agents \
  .openclaw/workspace/skills

echo "Backup created: $BACKUP_DIR/backup_${TIMESTAMP}.tar.gz"
```

**Automated daily backup via cron:**
```bash
# Add to crontab (crontab -e)
0 2 * * * /usr/local/bin/antfarm-backup.sh >> /var/log/antfarm-backup.log 2>&1

# Or use systemd timer (see systemd/ directory)
systemctl enable --user openclaw-session-cleanup.timer
```

### Backup Verification

```bash
# List contents of backup
tar tzf backup_20240315_120000.tar.gz

# Extract and verify manifest
openclaw backup verify backup_20240315_120000.tar.gz

# Test restore to temp location
mkdir -p /tmp/restore-test
tar xzf backup_20240315_120000.tar.gz -C /tmp/restore-test
ls -la /tmp/restore-test/.openclaw/
```

---

## 3. Health Checks

### Quick Status Check Commands

```bash
# Full health check with channel probes
openclaw health --verbose

# JSON output for monitoring systems
openclaw health --json

# Quick gateway status
openclaw status

# Check daemon is running
openclaw status --daemon

# Session store summary
openclaw sessions list --count
```

**HTTP Health Endpoints:**
```bash
# Liveness probe (returns 200 if gateway is up)
curl http://127.0.0.1:18789/healthz

# Readiness probe (returns 200 if ready to accept connections)
curl http://127.0.0.1:18789/readyz

# Full health snapshot (requires auth if configured)
curl -H "Authorization: Bearer $OPENCLAW_GATEWAY_TOKEN" \
  http://127.0.0.1:18789/health
```

### Log Analysis

```bash
# View gateway logs
openclaw logs

# Follow logs in real-time
openclaw logs --follow

# View last 100 lines
openclaw logs --lines 100

# Check for errors only
grep -i "error\|fatal\|exception" ~/.openclaw/logs/gateway.log | tail -50
```

**Key log files:**
| Log | Path | Description |
|-----|------|-------------|
| Gateway | `~/.openclaw/logs/gateway.log` | Main gateway logs |
| Sessions | `~/.openclaw/logs/sessions.log` | Session lifecycle |
| Channels | `~/.openclaw/logs/channels.log` | Channel connections |

### Metric Extraction

```bash
# Session count per agent
openclaw sessions list --json | jq '. | length'

# Channel health status
openclaw health --json | jq '.channels'

# Gateway uptime and connections
openclaw status --json | jq '{uptime, connections, version}'

# Disk usage for session stores
du -sh ~/.openclaw/agents/*/sessions/

# Largest session files
find ~/.openclaw/agents -name "*.jsonl" -exec ls -lh {} + | sort -k5 -rh | head -10
```

---

## 4. Maintenance Tasks

### Periodic Ghost Step Cleanup

Ghost steps are orphaned workflow steps that accumulate over time.

```bash
# Preview cleanup (dry run)
openclaw sessions cleanup --dry-run

# Execute cleanup for specific agent
openclaw sessions cleanup --agent main --enforce

# Cleanup all agents
openclaw sessions cleanup --all-agents --enforce

# Fix missing transcript references
openclaw sessions cleanup --fix-missing --enforce
```

**Manual cleanup script (from our fixes):**
```bash
#!/bin/bash
# Session cleanup - prevents context overflow crashes
set -euo pipefail

OPENCLAW_DIR="${OPENCLAW_DIR:-$HOME/.openclaw}"
SESSIONS_DIR="${SESSIONS_DIR:-$OPENCLAW_DIR/agents/main/sessions}"
SESSIONS_JSON="$SESSIONS_DIR/sessions.json"
MAX_SIZE="${MAX_SIZE:-256000}"  # 250KB threshold

# Check prerequisites
if [ ! -f "$SESSIONS_JSON" ]; then
    echo "[$(date)] No sessions.json found, skipping"
    exit 0
fi

# Clean up debris files
find "$SESSIONS_DIR" -name '*.deleted.*' -delete 2>/dev/null || true
find "$SESSIONS_DIR" -name '*.bak*' -not -name '*.bak-cleanup' -delete 2>/dev/null || true

# Process session files
ACTIVE_IDS=$(grep -oP '"sessionId":\s*"\K[^"]+' "$SESSIONS_JSON" 2>/dev/null || true)
WIPE_IDS=""

for f in "$SESSIONS_DIR"/*.jsonl; do
    [ -f "$f" ] || continue
    BASENAME=$(basename "$f" .jsonl)
    
    # Check if session is active
    IS_ACTIVE=false
    for ID in $ACTIVE_IDS; do
        if [ "$BASENAME" = "$ID" ]; then
            IS_ACTIVE=true
            break
        fi
    done
    
    if [ "$IS_ACTIVE" = false ]; then
        echo "Removing inactive session: $BASENAME"
        rm -f "$f"
    else
        # Check size for bloated active sessions
        SIZE_BYTES=$(stat -c%s "$f" 2>/dev/null || echo 0)
        if [ "$SIZE_BYTES" -gt "$MAX_SIZE" ]; then
            echo "Session $BASENAME is bloated, forcing fresh session"
            rm -f "$f"
            WIPE_IDS="$WIPE_IDS $BASENAME"
        fi
    fi
done

# Clean up sessions.json references for wiped sessions
if [ -n "$WIPE_IDS" ]; then
    cp "$SESSIONS_JSON" "$SESSIONS_JSON.bak-cleanup"
    python3 << EOF
import json, sys
with open('$SESSIONS_JSON', 'r') as f:
    data = json.load(f)
for id in "$WIPE_IDS".split():
    to_remove = [k for k, v in data.items() if isinstance(v, dict) and v.get('sessionId') == id]
    for k in to_remove:
        del data[k]
        print(f'Removed session key: {k}')
with open('$SESSIONS_JSON', 'w') as f:
    json.dump(data, f, indent=2)
EOF
    rm -f "$SESSIONS_JSON.bak-cleanup"
fi
```

### Cron Timestamp Verification

Verify cron job timestamps are being updated correctly:

```bash
# List all cron jobs
openclaw cron list

# Check last run timestamps
openclaw cron list --json | jq '.jobs[] | {name, lastRunAt, nextRunAt}'

# Verify specific job
openclaw cron logs --job <job-id>

# Trigger manual run for testing
openclaw cron run --job <job-id> --dry-run
```

### Database Optimization

Session store maintenance:

```bash
# Prune stale entries (default: older than 30 days)
openclaw sessions cleanup --enforce

# Cap entry count (default: 500 entries)
openclaw sessions cleanup --enforce

# Check disk budget
openclaw sessions cleanup --dry-run --json | jq '.diskBudget'

# Force session store rotation
# (Happens automatically at 10MB, manual trigger via restart)
openclaw restart
```

**Configuration in `openclaw.json`:**
```json5
{
  session: {
    maintenance: {
      mode: "enforce",           // "warn" or "enforce"
      pruneAfter: "30d",         // Prune entries older than
      maxEntries: 500,           // Cap total entries
      rotateBytes: "10MB",       // Rotate sessions.json at size
      maxDiskBytes: "1GB",       // Disk budget limit
      highWaterBytes: "800MB",   // Start eviction at
    }
  }
}
```

### Log Rotation

```bash
# Built-in log file size cap (default 500MB)
# Configured in openclaw.json:
{
  logging: {
    file: "~/.openclaw/logs/gateway.log",
    maxFileBytes: 524288000,  // 500MB cap
    level: "info"
  }
}

# Manual log rotation via system logrotate
cat > /etc/logrotate.d/openclaw << 'EOF'
~/.openclaw/logs/*.log {
    daily
    rotate 7
    compress
    delaycompress
    missingok
    notifempty
    create 0600 user user
}
EOF
```

---

## 5. Recovery Procedures

### Gateway Restart

```bash
# Graceful restart (preserves connections)
openclaw restart

# Force restart if stuck
openclaw restart --force

# Stop and start manually
openclaw stop
sleep 5
openclaw start

# Check restart health
openclaw health --verbose
```

### Database Recovery from Backup

```bash
# Stop gateway first
openclaw stop

# Backup current state (just in case)
cp -r ~/.openclaw ~/.openclaw.broken.$(date +%Y%m%d)

# Restore from backup
tar xzf backup_20240315_120000.tar.gz -C ~

# Verify restored files
ls -la ~/.openclaw/openclaw.json
ls -la ~/.openclaw/agents/

# Start gateway
openclaw start

# Verify recovery
openclaw health --verbose
```

### Workflow Recovery

If a workflow/session is stuck:

```bash
# List active sessions
openclaw sessions list

# Get session details
openclaw sessions get <session-key>

# Force reset a stuck session
openclaw sessions reset <session-key>

# Archive old session and start fresh
openclaw sessions archive <session-key>

# For cron-related stuck workflows:
openclaw cron disable <job-id>
# Fix the issue
openclaw cron enable <job-id>
openclaw cron run <job-id>  # Test run
```

### Full System Reset

**Warning: Destructive operation - use with caution!**

```bash
# Step 1: Create final backup
openclaw backup create --output ~/backups/pre-reset/

# Step 2: Uninstall service (keeps CLI)
openclaw uninstall --service --yes

# Step 3: Reset state (choose scope)
# Config only
openclaw reset --scope config --yes

# Config + credentials + sessions
openclaw reset --scope config+creds+sessions --yes

# Full reset (everything except CLI)
openclaw reset --scope full --yes

# Step 4: Re-run onboarding
openclaw onboard --install-daemon
```

**Manual full reset:**
```bash
# Stop services
openclaw stop

# Remove state directories
rm -rf ~/.openclaw/

# Reinstall
openclaw onboard --install-daemon
```

---

## 6. Monitoring Setup

### Key Metrics to Watch

| Metric | Threshold | Alert Level |
|--------|-----------|-------------|
| Gateway response time | > 5s | Warning |
| Gateway down | > 30s | Critical |
| Session store size | > 80% of maxDiskBytes | Warning |
| Channel probe failures | > 3 consecutive | Warning |
| Memory usage | > 80% | Warning |
| Disk usage | > 90% | Critical |
| Error rate | > 10/min | Warning |

### Alert Thresholds

**Basic monitoring script:**
```bash
#!/bin/bash
# antfarm-monitor.sh

HEALTH=$(openclaw health --json 2>/dev/null)
if [ $? -ne 0 ]; then
    echo "CRITICAL: Gateway health check failed"
    # Send alert (customize for your alerting system)
    # curl -X POST $ALERT_WEBHOOK -d '{"alert":"gateway_down"}'
    exit 1
fi

# Check channel health
CHANNEL_FAILURES=$(echo "$HEALTH" | jq '[.channels[] | select(.probe.ok == false)] | length')
if [ "$CHANNEL_FAILURES" -gt 0 ]; then
    echo "WARNING: $CHANNEL_FAILURES channel(s) failing probe"
fi

# Check session count
SESSION_COUNT=$(echo "$HEALTH" | jq '.sessions.count')
if [ "$SESSION_COUNT" -gt 400 ]; then
    echo "WARNING: Session count high ($SESSION_COUNT / 500)"
fi
```

### Dashboard Queries

**Prometheus-style queries:**
```promql
# Gateway uptime
openclaw_gateway_up{instance=~".*"}

# Session count
openclaw_sessions_total{agent=~".*"}

# Channel health (1 = healthy, 0 = failing)
openclaw_channel_healthy{channel=~".*"}

# Response time
histogram_quantile(0.95, openclaw_request_duration_seconds_bucket)
```

**Grafana dashboard JSON (snippet):**
```json
{
  "panels": [
    {
      "title": "Gateway Health",
      "targets": [{
        "expr": "openclaw_gateway_up",
        "legendFormat": "{{instance}}"
      }]
    },
    {
      "title": "Session Count",
      "targets": [{
        "expr": "openclaw_sessions_total",
        "legendFormat": "{{agent}}"
      }]
    },
    {
      "title": "Channel Status",
      "targets": [{
        "expr": "openclaw_channel_healthy",
        "legendFormat": "{{channel}}"
      }]
    }
  ]
}
```

**Log-based alerts (using jq):**
```bash
# Alert on errors in last 5 minutes
openclaw logs --lines 1000 | \
  jq -s 'map(select(.level == "error" and (.time | fromdateiso8601) > now - 300)) | length'

# Alert on specific error patterns
openclaw logs --lines 500 | \
  grep -i "connection refused\|timeout\|authentication failed" | \
  wc -l
```

---

## Quick Reference Commands

| Task | Command |
|------|---------|
| Health check | `openclaw health` |
| Full status | `openclaw status` |
| View logs | `openclaw logs --follow` |
| Create backup | `openclaw backup create` |
| Session cleanup | `openclaw sessions cleanup --enforce` |
| Restart gateway | `openclaw restart` |
| Doctor (auto-fix) | `openclaw doctor --repair` |
| Reset config | `openclaw reset --scope config --yes` |

---

## Troubleshooting

| Issue | Solution |
|-------|----------|
| Gateway won't start | Check `openclaw logs`, verify port 18789 is free |
| Sessions not loading | Run `openclaw sessions cleanup --fix-missing` |
| High memory usage | Prune old sessions, check for stuck cron jobs |
| Channel disconnections | Check `openclaw health`, verify channel tokens |
| Backup failures | Check disk space, verify write permissions |
| Slow responses | Check session store size, rotate if > 10MB |
