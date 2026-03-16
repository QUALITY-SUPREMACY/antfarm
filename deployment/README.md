# OpenClaw + Antfarm Deployment Guide

> Automated deployment package for OpenClaw AI Gateway with Antfarm workflow orchestration.

## Overview

This deployment package provides automated installation, configuration, and backup/restore capabilities for OpenClaw with Antfarm workflows.

### What's Included

| Component | Description |
|-----------|-------------|
| `install.sh` | Main installation script with prerequisites checking |
| `deploy-configs.sh` | Deploy configurations from backup with path fixing |
| `backup.sh` | Create timestamped backups with automatic cleanup |
| `configs/` | Configuration templates and service definitions |

## Quick Start

### One-Liner Install

```bash
curl -fsSL https://raw.githubusercontent.com/yourrepo/openclaw-deploy/main/install.sh | bash
```

Or with a backup restore:

```bash
curl -fsSL ... | bash -s -- --source ~/backups/openclaw-backup-20260315
```

### Manual Installation

```bash
# Clone or download this deployment package
git clone https://github.com/yourrepo/openclaw-deploy.git
cd openclaw-deploy

# Run installer
./install.sh

# Or restore from backup
./install.sh --source /path/to/backup
```

## Prerequisites

### Required

- **Node.js** >= 22
  ```bash
  # macOS with Homebrew
  brew install node@22

  # Or use a version manager
  curl -fsSL https://fnm.vercel.app/install | bash
  fnm install 22
  ```

- **Package Manager** (one of):
  - pnpm (recommended): `curl -fsSL https://get.pnpm.io/install.sh | sh -`
  - npm (included with Node.js)

- **Git**: For building from source

### Optional

- **Service Manager**:
  - macOS: launchd (built-in)
  - Linux: systemd (most distributions)

## Installation Options

### Fresh Install

```bash
./install.sh
```

### Build from Source

```bash
./install.sh --build --source-dir ~/projects/openclaw
```

### Skip Services

```bash
./install.sh --skip-daemon    # Don't set up launchd/systemd
./install.sh --skip-gateway   # Don't install gateway service
```

### Restore from Backup

```bash
# Full restore
./install.sh --source ~/backups/openclaw-backup-20260315

# Deploy configs to existing install
./deploy-configs.sh --source ~/backups/openclaw-backup-20260315
```

## Directory Structure

After installation, your `~/.openclaw/` directory will contain:

```
~/.openclaw/
├── agents/                 # Agent configurations
│   ├── main/              # Main agent
│   ├── antfarm-medic/     # Antfarm maintenance
│   ├── feature-dev_*/     # Feature development agents
│   └── bug-fix_*/         # Bug fix agents
├── antfarm/
│   ├── workflows/         # Workflow definitions
│   │   ├── feature-dev/
│   │   ├── bug-fix/
│   │   └── security-audit/
│   ├── agents/            # Antfarm agent configs
│   └── antfarm.db         # Antfarm database
├── cron/
│   ├── jobs.json          # Scheduled jobs
│   └── runs/              # Job execution history
├── backups/               # Automatic backups
├── workspace/             # Default workspace
├── skills/                # Custom skills
├── logs/                  # Service logs
├── openclaw.json          # Main configuration
├── .env                   # Environment variables
└── session-cleanup.sh     # Session maintenance script
```

## Configuration

### Environment Variables (`~/.openclaw/.env`)

```bash
# Gateway authentication (recommended)
OPENCLAW_GATEWAY_TOKEN=$(openssl rand -hex 32)

# Model provider API keys (set at least one)
OPENAI_API_KEY=sk-...
ANTHROPIC_API_KEY=sk-ant-...
GEMINI_API_KEY=...

# Optional: Additional providers
OPENROUTER_API_KEY=sk-or-...

# Channels (enable what you use)
TELEGRAM_BOT_TOKEN=123456:ABCDEF...
DISCORD_BOT_TOKEN=...
SLACK_BOT_TOKEN=xoxb-...
```

### Main Config (`~/.openclaw/openclaw.json`)

Key sections to customize:

```json
{
  "models": {
    "providers": {
      "openai": {
        "apiKey": "${OPENAI_API_KEY}",
        "models": [{ "id": "gpt-4o", ... }]
      }
    }
  },
  "agents": {
    "defaults": {
      "model": { "primary": "openai/gpt-4o" },
      "workspace": "/Users/YOURNAME/.openclaw/workspace"
    }
  }
}
```

## Backup & Restore

### Create Backup

```bash
# Standard backup (excludes logs, sessions)
./backup.sh

# Full backup (includes everything)
./backup.sh --full

# Custom destination
./backup.sh --dest /Volumes/External/openclaw-backups

# Uncompressed (faster access)
./backup.sh --no-compress
```

### Restore from Backup

```bash
# During installation
./install.sh --source ~/backups/openclaw-backup-20260315

# Or to existing installation
./deploy-configs.sh --source ~/backups/openclaw-backup-20260315

# Dry run (preview changes)
./deploy-configs.sh --source ~/backups/openclaw-backup-20260315 --dry-run
```

### Automated Backups

Add to crontab for daily backups:

```bash
# Edit crontab
crontab -e

# Add line for daily backup at 2 AM
0 2 * * * /path/to/deployment/backup.sh --dest ~/.openclaw/backups/auto

# Keep backups for 90 days
0 2 * * * /path/to/deployment/backup.sh --dest ~/.openclaw/backups/auto --retention 90
```

## Service Management

### macOS (launchd)

```bash
# Check status
launchctl list | grep openclaw

# View logs
tail -f ~/.openclaw/logs/gateway.log
tail -f ~/.openclaw/logs/gateway.err.log

# Restart services
launchctl unload ~/Library/LaunchAgents/ai.openclaw.gateway.plist
launchctl load ~/Library/LaunchAgents/ai.openclaw.gateway.plist

# Stop services
launchctl unload ~/Library/LaunchAgents/ai.openclaw.*.plist
```

### Linux (systemd)

```bash
# Check status
systemctl --user status openclaw-gateway

# View logs
journalctl --user -u openclaw-gateway -f
tail -f ~/.openclaw/logs/gateway.log

# Restart services
systemctl --user restart openclaw-gateway

# Stop services
systemctl --user stop openclaw-gateway

# Enable/disable auto-start
systemctl --user enable openclaw-gateway
systemctl --user disable openclaw-gateway
```

## Troubleshooting

### Installation Issues

#### Node.js version too old

```bash
# Check version
node --version  # Should be >= 22

# Update with fnm
fnm install 22
fnm use 22
fnm default 22
```

#### Permission errors

```bash
# Fix ownership
sudo chown -R $(whoami) ~/.openclaw

# Fix permissions
chmod 700 ~/.openclaw/credentials
chmod 600 ~/.openclaw/openclaw.json
```

#### openclaw command not found

```bash
# Add to PATH (pnpm)
export PATH="$HOME/.local/share/pnpm:$PATH"

# Add to PATH (npm)
export PATH="$HOME/.npm-global/bin:$PATH"

# Or restart your shell
exec $SHELL -l
```

### Service Issues

#### Gateway won't start

```bash
# Check for port conflict
lsof -i :18789

# Check logs
cat ~/.openclaw/logs/gateway.err.log

# Run manually for debugging
openclaw gateway --port 18789 --verbose
```

#### Session cleanup not running

```bash
# Run manually
~/.openclaw/session-cleanup.sh

# Check logs
cat ~/.openclaw/session-cleanup.log
cat ~/.openclaw/session-cleanup.err
```

### Configuration Issues

#### Path errors after restore

```bash
# The deploy script automatically fixes paths, but if needed:
# Update openclaw.json
sed -i '' 's|/Users/OLDUSER|/Users/NEWUSER|g' ~/.openclaw/openclaw.json

# Update cron jobs
sed -i '' 's|/Users/OLDUSER|/Users/NEWUSER|g' ~/.openclaw/cron/jobs.json
```

#### Invalid JSON after edit

```bash
# Validate
cat ~/.openclaw/openclaw.json | jq empty

# If invalid, restore from backup
cp ~/.openclaw/openclaw.json.bak.* ~/.openclaw/openclaw.json
```

## Health Checks

```bash
# Full system check
openclaw doctor

# Check gateway
openclaw gateway status
curl http://localhost:18789/health

# List cron jobs
openclaw cron list

# View recent runs
openclaw cron history --limit 10
```

## Security Notes

1. **API Keys**: Never commit `.env` files. The backup script automatically excludes them.

2. **File Permissions**: Sensitive files should have restricted permissions:
   ```bash
   chmod 600 ~/.openclaw/openclaw.json
   chmod 600 ~/.openclaw/.env
   chmod 700 ~/.openclaw/credentials
   ```

3. **Gateway Token**: Generate a strong random token:
   ```bash
   openssl rand -hex 32
   ```

4. **Backups**: Store backups securely. They contain configuration but exclude API keys by default.

## Updating

### Update OpenClaw

```bash
# If installed via npm/pnpm
npm update -g openclaw
# or
pnpm update -g openclaw

# If built from source
cd ~/openclaw
git pull
pnpm install
pnpm build
```

### Update Deployment Scripts

```bash
cd ~/antfarm-docs/deployment
git pull  # or re-download
```

## Migration Guide

### Moving to a New Machine

1. **On old machine**:
   ```bash
   ./backup.sh --dest ~/Desktop
   # Transfer backup to new machine
   ```

2. **On new machine**:
   ```bash
   # Install prerequisites (Node.js, pnpm)
   
   # Run installer with backup restore
   ./install.sh --source ~/openclaw-backup-20260315
   
   # The script automatically fixes paths
   ```

3. **Verify**:
   ```bash
   openclaw doctor
   openclaw gateway status
   ```

## Support

- **OpenClaw Docs**: https://docs.openclaw.ai
- **GitHub Issues**: https://github.com/openclaw/openclaw/issues
- **Discord**: https://discord.gg/clawd

## License

MIT License - See [LICENSE](LICENSE) for details.
