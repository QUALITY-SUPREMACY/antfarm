#!/bin/bash
set -e

# OpenClaw + Antfarm Local Deployment Script
# Usage: ./install-local.sh [path/to/snapshot.tar.gz]

SNAPSHOT_FILE="${1:-./snapshot.tar.gz}"
INSTALL_DIR="$HOME/.openclaw"

echo "🚀 OpenClaw + Antfarm Deployment"
echo "================================"

# Check if snapshot exists
if [ ! -f "$SNAPSHOT_FILE" ]; then
    echo "❌ Snapshot not found: $SNAPSHOT_FILE"
    echo "Download with: curl -L ... | tar xz"
    exit 1
fi

# Create backup of existing installation
if [ -d "$INSTALL_DIR" ]; then
    BACKUP_NAME="openclaw-backup-$(date +%Y%m%d-%H%M%S)"
    echo "📦 Backing up existing installation to ~/$BACKUP_NAME..."
    mv "$INSTALL_DIR" "$HOME/$BACKUP_NAME"
fi

# Extract snapshot
echo "📂 Extracting snapshot to $INSTALL_DIR..."
mkdir -p "$INSTALL_DIR"
tar xzf "$SNAPSHOT_FILE" -C "$INSTALL_DIR" --strip-components=1

# Fix paths (replace placeholder username)
echo "🔧 Fixing paths..."
find "$INSTALL_DIR" -type f \( -name "*.json" -o -name "*.sh" -o -name "*.yml" -o -name "*.yaml" \) -exec sed -i '' "s|/Users/PLACEHOLDER|$HOME|g" {} \; 2>/dev/null || \
find "$INSTALL_DIR" -type f \( -name "*.json" -o -name "*.sh" -o -name "*.yml" -o -name "*.yaml" \) -exec sed -i "s|/home/PLACEHOLDER|$HOME|g" {} \; 2>/dev/null || true

# Install openclaw globally
echo "📥 Installing OpenClaw..."
if ! command -v openclaw &> /dev/null; then
    npm install -g openclaw@latest
fi

# Setup environment
echo "⚙️  Setting up environment..."
if [ ! -f "$INSTALL_DIR/.env" ]; then
    cp "$INSTALL_DIR/.env.template" "$INSTALL_DIR/.env"
    echo "📝 Created $INSTALL_DIR/.env - EDIT THIS FILE with your API keys!"
fi

if [ ! -f "$INSTALL_DIR/openclaw.json" ]; then
    cp "$INSTALL_DIR/openclaw.json.template" "$INSTALL_DIR/openclaw.json"
    echo "📝 Created $INSTALL_DIR/openclaw.json - EDIT THIS FILE with your settings!"
fi

# Install antfarm from source
echo "🔨 Building Antfarm..."
if [ -d "$INSTALL_DIR/workspace/antfarm" ]; then
    cd "$INSTALL_DIR/workspace/antfarm"
    pnpm install 2>/dev/null || npm install
    pnpm build 2>/dev/null || npm run build
fi

# Setup services
echo "🔌 Setting up services..."
if [[ "$OSTYPE" == "darwin"* ]]; then
    # macOS launchd
    cp "$INSTALL_DIR/launchd/ai.openclaw.gateway.plist" ~/Library/LaunchAgents/ 2>/dev/null || true
    launchctl load ~/Library/LaunchAgents/ai.openclaw.gateway.plist 2>/dev/null || true
elif [[ "$OSTYPE" == "linux-gnu"* ]]; then
    # Linux systemd
    sudo cp "$INSTALL_DIR/systemd/openclaw-gateway.service" /etc/systemd/system/ 2>/dev/null || true
    sudo systemctl daemon-reload 2>/dev/null || true
    sudo systemctl enable openclaw-gateway 2>/dev/null || true
fi

echo ""
echo "✅ Deployment complete!"
echo ""
echo "Next steps:"
echo "1. Edit ~/.openclaw/.env with your API keys"
echo "2. Edit ~/.openclaw/openclaw.json with your configuration"
echo "3. Run: openclaw onboard"
echo "4. Start gateway: openclaw start"
echo ""
echo "Documentation: https://github.com/QUALITY-SUPREMACY/antfarm-docs"
