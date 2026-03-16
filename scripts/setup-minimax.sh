#!/usr/bin/env bash
set -euo pipefail

# Antfarm MiniMax M2.5 Setup Script
# Updates OpenClaw config and .env to use MiniMax M2.5 via 9router

CONFIG="$HOME/.openclaw/openclaw.json"
ENV_FILE="$(dirname "$0")/../.env"

echo "=== Antfarm MiniMax M2.5 Setup ==="

# Check prerequisites
if [ ! -f "$CONFIG" ]; then
  echo "ERROR: OpenClaw config not found at $CONFIG"
  echo "Install OpenClaw first: npm install -g openclaw"
  exit 1
fi

# Backup config
BACKUP="$CONFIG.backup.$(date +%Y%m%d-%H%M%S)"
cp "$CONFIG" "$BACKUP"
echo "Config backed up to: $BACKUP"

# Update default model to 9router combo (MiniMax -> Kimi fallback)
# Uses node to safely modify JSON
node -e "
const fs = require('fs');
const config = JSON.parse(fs.readFileSync('$CONFIG', 'utf-8'));

// Update default model
if (!config.agents) config.agents = {};
if (!config.agents.defaults) config.agents.defaults = {};
config.agents.defaults.model = { primary: '9router/minimax/MiniMax-M2.5' };

// Update subagents model
if (!config.agents.defaults.subagents) config.agents.defaults.subagents = {};
config.agents.defaults.subagents.model = '9router/minimax/MiniMax-M2.5';

// Update antfarm-medic model
if (config.agents.list) {
  const medic = config.agents.list.find(a => a.id === 'antfarm-medic');
  if (medic) medic.model = '9router/minimax/MiniMax-M2.5';
}

fs.writeFileSync('$CONFIG', JSON.stringify(config, null, 2) + '\n');
console.log('Updated openclaw.json model defaults to 9router/minimax/MiniMax-M2.5');
"

# Update .env
if [ -f "$ENV_FILE" ]; then
  sed -i.bak 's/MODEL=.*/MODEL=minimax\/MiniMax-M2.5/' "$ENV_FILE"
  rm -f "$ENV_FILE.bak"
  echo "Updated .env MODEL to minimax/MiniMax-M2.5"
else
  echo "OPENAI_API_KEY=your-key-here" > "$ENV_FILE"
  echo "OPENAI_BASE_URL=http://localhost:20128/v1" >> "$ENV_FILE"
  echo "MODEL=minimax/MiniMax-M2.5" >> "$ENV_FILE"
  echo "Created .env with MiniMax defaults"
fi

echo ""
echo "=== Setup Complete ==="
echo ""
echo "Next steps:"
echo "1. Configure 9router combo with MiniMax first, Kimi fallback"
echo "2. Rebuild antfarm: npm run build"
echo "3. Reinstall workflows: antfarm install"
echo "4. Start a test run: antfarm workflow run feature-dev 'Add hello world endpoint'"
echo ""
echo "To revert: cp $BACKUP $CONFIG"
