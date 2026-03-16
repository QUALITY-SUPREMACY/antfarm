#!/bin/bash
# ═══════════════════════════════════════════════════════════════════════════════
# OpenClaw + Antfarm Deployment Script
# https://github.com/openclaw/openclaw
# ═══════════════════════════════════════════════════════════════════════════════
#
# One-liner install:
#   curl -fsSL https://raw.githubusercontent.com/yourrepo/openclaw-deploy/main/install.sh | bash
#
# With options:
#   curl -fsSL ... | bash -s -- --source /path/to/backup --skip-gateway
#
# ═══════════════════════════════════════════════════════════════════════════════

set -euo pipefail

# ── Script Configuration ─────────────────────────────────────────────────────
SCRIPT_VERSION="1.0.0"
OPENCLAW_MIN_VERSION="2026.3.0"
NODE_MIN_VERSION="22"

# ── Default Paths ─────────────────────────────────────────────────────────────
OPENCLAW_DIR="${OPENCLAW_DIR:-$HOME/.openclaw}"
CONFIG_SOURCE=""
SKIP_GATEWAY=false
SKIP_DAEMON=false
VERBOSE=false
BUILD_FROM_SOURCE=false
SOURCE_DIR="${SOURCE_DIR:-$HOME/openclaw}"

# ── Colors ────────────────────────────────────────────────────────────────────
RED='\033[0;31m'
GREEN='\033[0;32m'
YELLOW='\033[1;33m'
BLUE='\033[0;34m'
NC='\033[0m' # No Color

# ── Logging ───────────────────────────────────────────────────────────────────
log_info() { echo -e "${BLUE}[INFO]${NC} $1"; }
log_success() { echo -e "${GREEN}[OK]${NC} $1"; }
log_warn() { echo -e "${YELLOW}[WARN]${NC} $1"; }
log_error() { echo -e "${RED}[ERROR]${NC} $1" >&2; }

# ── Usage ─────────────────────────────────────────────────────────────────────
usage() {
    cat << EOF
OpenClaw + Antfarm Deployment Script v${SCRIPT_VERSION}

Usage: $0 [OPTIONS]

Options:
    -s, --source PATH       Restore configs from backup at PATH
    -b, --build             Build openclaw from source instead of npm install
    -d, --source-dir DIR    Source directory when building (default: ~/openclaw)
    --skip-gateway          Skip gateway service installation
    --skip-daemon           Skip daemon/service setup
    -v, --verbose           Enable verbose output
    -h, --help              Show this help message

Examples:
    # Fresh install
    $0

    # Restore from backup
    $0 --source ~/backups/openclaw-backup-20260315

    # Build from source
    $0 --build --source-dir ~/projects/openclaw

EOF
}

# ── Parse Arguments ───────────────────────────────────────────────────────────
while [[ $# -gt 0 ]]; do
    case $1 in
        -s|--source)
            CONFIG_SOURCE="$2"
            shift 2
            ;;
        -b|--build)
            BUILD_FROM_SOURCE=true
            shift
            ;;
        -d|--source-dir)
            SOURCE_DIR="$2"
            shift 2
            ;;
        --skip-gateway)
            SKIP_GATEWAY=true
            shift
            ;;
        --skip-daemon)
            SKIP_DAEMON=true
            shift
            ;;
        -v|--verbose)
            VERBOSE=true
            shift
            ;;
        -h|--help)
            usage
            exit 0
            ;;
        *)
            log_error "Unknown option: $1"
            usage
            exit 1
            ;;
    esac
done

# ── Verbose Mode ──────────────────────────────────────────────────────────────
if [[ "$VERBOSE" == true ]]; then
    set -x
fi

# ── Detect OS ─────────────────────────────────────────────────────────────────
detect_os() {
    case "$(uname -s)" in
        Darwin*)
            OS="macos"
            SERVICE_MANAGER="launchd"
            SERVICE_DIR="$HOME/Library/LaunchAgents"
            ;;
        Linux*)
            OS="linux"
            if command -v systemctl &> /dev/null; then
                SERVICE_MANAGER="systemd"
                SERVICE_DIR="$HOME/.config/systemd/user"
            else
                SERVICE_MANAGER="none"
            fi
            ;;
        *)
            log_error "Unsupported operating system: $(uname -s)"
            exit 1
            ;;
    esac
    log_info "Detected OS: $OS (service manager: $SERVICE_MANAGER)"
}

# ── Check Prerequisites ───────────────────────────────────────────────────────
check_prerequisites() {
    log_info "Checking prerequisites..."
    
    local has_errors=false
    
    # Check Node.js
    if ! command -v node &> /dev/null; then
        log_error "Node.js is not installed. Please install Node.js >= ${NODE_MIN_VERSION}"
        log_info "Visit: https://nodejs.org/ or use a version manager like fnm/nvm"
        has_errors=true
    else
        NODE_VERSION=$(node --version | sed 's/v//')
        NODE_MAJOR=$(echo "$NODE_VERSION" | cut -d. -f1)
        if [[ "$NODE_MAJOR" -lt "$NODE_MIN_VERSION" ]]; then
            log_error "Node.js version ${NODE_VERSION} is too old. Required: >= ${NODE_MIN_VERSION}"
            has_errors=true
        else
            log_success "Node.js ${NODE_VERSION}"
        fi
    fi
    
    # Check package manager (prefer pnpm)
    if command -v pnpm &> /dev/null; then
        PKG_MANAGER="pnpm"
        PKG_INSTALL="pnpm add -g"
        log_success "pnpm $(pnpm --version)"
    elif command -v npm &> /dev/null; then
        PKG_MANAGER="npm"
        PKG_INSTALL="npm install -g"
        log_success "npm $(npm --version)"
    else
        log_error "No package manager found. Please install pnpm or npm."
        log_info "To install pnpm: curl -fsSL https://get.pnpm.io/install.sh | sh -"
        has_errors=true
    fi
    
    # Check git
    if ! command -v git &> /dev/null; then
        log_warn "git not found. Required for building from source."
        if [[ "$BUILD_FROM_SOURCE" == true ]]; then
            has_errors=true
        fi
    else
        log_success "git $(git --version | awk '{print $3}')"
    fi
    
    # Check for existing installation
    if [[ -d "$OPENCLAW_DIR" ]] && [[ -z "$CONFIG_SOURCE" ]]; then
        log_warn "OpenClaw directory already exists at $OPENCLAW_DIR"
        log_info "Use --source to restore from backup, or backup first and remove the directory"
        read -p "Continue anyway? [y/N] " -n 1 -r
        echo
        if [[ ! $REPLY =~ ^[Yy]$ ]]; then
            exit 1
        fi
    fi
    
    if [[ "$has_errors" == true ]]; then
        exit 1
    fi
    
    log_success "All prerequisites met"
}

# ── Install OpenClaw ──────────────────────────────────────────────────────────
install_openclaw() {
    log_info "Installing OpenClaw..."
    
    if [[ "$BUILD_FROM_SOURCE" == true ]]; then
        install_from_source
    else
        install_from_npm
    fi
}

install_from_npm() {
    log_info "Installing from npm registry..."
    
    if [[ "$PKG_MANAGER" == "pnpm" ]]; then
        pnpm add -g openclaw@latest
    else
        npm install -g openclaw@latest
    fi
    
    log_success "OpenClaw installed via npm"
}

install_from_source() {
    log_info "Building from source: $SOURCE_DIR"
    
    if [[ ! -d "$SOURCE_DIR" ]]; then
        log_error "Source directory not found: $SOURCE_DIR"
        exit 1
    fi
    
    cd "$SOURCE_DIR"
    
    # Install dependencies
    if [[ "$PKG_MANAGER" == "pnpm" ]]; then
        pnpm install
        pnpm build
        pnpm link --global
    else
        npm install
        npm run build
        npm link
    fi
    
    log_success "OpenClaw built and linked from source"
}

# ── Create Directory Structure ────────────────────────────────────────────────
create_directories() {
    log_info "Creating directory structure at $OPENCLAW_DIR..."
    
    local dirs=(
        "agents"
        "antfarm/workflows/feature-dev/agents"
        "antfarm/agents"
        "backups"
        "canvas"
        "completions"
        "credentials"
        "cron/runs"
        "delivery-queue"
        "devices"
        "identity"
        "logs"
        "media"
        "memory"
        "skills"
        "subagents"
        "telegram"
        "workspace"
        "workspaces"
    )
    
    for dir in "${dirs[@]}"; do
        mkdir -p "$OPENCLAW_DIR/$dir"
    done
    
    log_success "Directory structure created"
}

# ── Copy Configuration Templates ──────────────────────────────────────────────
copy_templates() {
    log_info "Setting up configuration templates..."
    
    # Get the directory where this script is located
    local script_dir="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
    local templates_dir="$script_dir/configs"
    
    # Copy main config template if it doesn't exist
    if [[ ! -f "$OPENCLAW_DIR/openclaw.json" ]]; then
        if [[ -f "$templates_dir/openclaw.json.template" ]]; then
            cp "$templates_dir/openclaw.json.template" "$OPENCLAW_DIR/openclaw.json"
            log_success "Created openclaw.json from template"
        fi
    fi
    
    # Copy environment template
    if [[ ! -f "$OPENCLAW_DIR/.env" ]]; then
        if [[ -f "$templates_dir/env.template" ]]; then
            cp "$templates_dir/env.template" "$OPENCLAW_DIR/.env"
            log_success "Created .env from template"
        fi
    fi
    
    # Copy cron jobs template
    if [[ ! -f "$OPENCLAW_DIR/cron/jobs.json" ]]; then
        if [[ -f "$templates_dir/cron/jobs.json.template" ]]; then
            cp "$templates_dir/cron/jobs.json.template" "$OPENCLAW_DIR/cron/jobs.json"
            log_success "Created cron/jobs.json from template"
        fi
    fi
    
    # Copy workflow templates
    if [[ -d "$templates_dir/antfarm/workflows" ]]; then
        cp -r "$templates_dir/antfarm/workflows/"* "$OPENCLAW_DIR/antfarm/workflows/" 2>/dev/null || true
        log_success "Copied workflow templates"
    fi
    
    # Copy session cleanup script
    if [[ -f "$templates_dir/session-cleanup.sh.template" ]]; then
        cp "$templates_dir/session-cleanup.sh.template" "$OPENCLAW_DIR/session-cleanup.sh"
        chmod +x "$OPENCLAW_DIR/session-cleanup.sh"
        log_success "Created session-cleanup.sh"
    fi
}

# ── Setup Launchd Service (macOS) ─────────────────────────────────────────────
setup_launchd() {
    log_info "Setting up launchd services..."
    
    local script_dir="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
    local templates_dir="$script_dir/configs/launchd"
    local service_dir="$HOME/Library/LaunchAgents"
    
    mkdir -p "$service_dir"
    
    # Gateway service
    if [[ "$SKIP_GATEWAY" != true ]]; then
        local gateway_plist="$service_dir/ai.openclaw.gateway.plist"
        
        # Get Node path
        local node_path
        node_path=$(which node)
        
        # Get openclaw dist path
        local openclaw_dist
        if [[ "$BUILD_FROM_SOURCE" == true ]]; then
            openclaw_dist="$SOURCE_DIR/dist/entry.js"
        else
            # Find global openclaw installation
            openclaw_dist=$(npm root -g)/openclaw/dist/entry.js 2>/dev/null || \
                          echo "$HOME/.local/share/pnpm/global/5/node_modules/openclaw/dist/entry.js"
        fi
        
        cat > "$gateway_plist" << EOF
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
  <dict>
    <key>Label</key>
    <string>ai.openclaw.gateway</string>
    <key>Comment</key>
    <string>OpenClaw Gateway</string>
    <key>RunAtLoad</key>
    <true/>
    <key>KeepAlive</key>
    <true/>
    <key>ThrottleInterval</key>
    <integer>5</integer>
    <key>Umask</key>
    <integer>63</integer>
    <key>ProgramArguments</key>
    <array>
      <string>${node_path}</string>
      <string>${openclaw_dist}</string>
      <string>gateway</string>
      <string>--port</string>
      <string>18789</string>
    </array>
    <key>StandardOutPath</key>
    <string>${OPENCLAW_DIR}/logs/gateway.log</string>
    <key>StandardErrorPath</key>
    <string>${OPENCLAW_DIR}/logs/gateway.err.log</string>
    <key>EnvironmentVariables</key>
    <dict>
      <key>HOME</key>
      <string>${HOME}</string>
      <key>PATH</key>
      <string>/usr/local/bin:/opt/homebrew/bin:${HOME}/.local/bin:${HOME}/.npm-global/bin:${HOME}/.local/share/pnpm:/usr/bin:/bin</string>
    </dict>
  </dict>
</plist>
EOF
        
        # Load the service
        launchctl unload "$gateway_plist" 2>/dev/null || true
        launchctl load "$gateway_plist"
        
        log_success "Gateway service installed and started"
        log_info "Check status: launchctl list | grep openclaw"
        log_info "View logs: tail -f ${OPENCLAW_DIR}/logs/gateway.log"
    fi
    
    # Session cleanup service
    local cleanup_plist="$service_dir/ai.openclaw.session-cleanup.plist"
    
    cat > "$cleanup_plist" << EOF
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
    <key>Label</key>
    <string>ai.openclaw.session-cleanup</string>
    <key>ProgramArguments</key>
    <array>
        <string>${OPENCLAW_DIR}/session-cleanup.sh</string>
    </array>
    <key>StartInterval</key>
    <integer>3600</integer>
    <key>RunAtLoad</key>
    <true/>
    <key>StandardOutPath</key>
    <string>${OPENCLAW_DIR}/session-cleanup.log</string>
    <key>StandardErrorPath</key>
    <string>${OPENCLAW_DIR}/session-cleanup.err</string>
</dict>
</plist>
EOF
    
    launchctl unload "$cleanup_plist" 2>/dev/null || true
    launchctl load "$cleanup_plist"
    
    log_success "Session cleanup service installed"
}

# ── Setup Systemd Service (Linux) ─────────────────────────────────────────────
setup_systemd() {
    log_info "Setting up systemd services..."
    
    local service_dir="$HOME/.config/systemd/user"
    mkdir -p "$service_dir"
    
    # Get Node path
    local node_path
    node_path=$(which node)
    
    # Gateway service
    if [[ "$SKIP_GATEWAY" != true ]]; then
        local gateway_service="$service_dir/openclaw-gateway.service"
        
        cat > "$gateway_service" << EOF
[Unit]
Description=OpenClaw Gateway
After=network.target

[Service]
Type=simple
ExecStart=${node_path} ${HOME}/.npm-global/lib/node_modules/openclaw/dist/entry.js gateway --port 18789
Restart=always
RestartSec=5
Environment="HOME=${HOME}"
Environment="PATH=/usr/local/bin:/usr/bin:/bin"
StandardOutput=append:${OPENCLAW_DIR}/logs/gateway.log
StandardError=append:${OPENCLAW_DIR}/logs/gateway.err.log

[Install]
WantedBy=default.target
EOF
        
        systemctl --user daemon-reload
        systemctl --user enable openclaw-gateway.service
        systemctl --user start openclaw-gateway.service
        
        log_success "Gateway service installed and started"
        log_info "Check status: systemctl --user status openclaw-gateway"
    fi
    
    # Session cleanup timer
    local cleanup_service="$service_dir/openclaw-session-cleanup.service"
    local cleanup_timer="$service_dir/openclaw-session-cleanup.timer"
    
    cat > "$cleanup_service" << EOF
[Unit]
Description=OpenClaw Session Cleanup

[Service]
Type=oneshot
ExecStart=${OPENCLAW_DIR}/session-cleanup.sh
StandardOutput=append:${OPENCLAW_DIR}/session-cleanup.log
StandardError=append:${OPENCLAW_DIR}/session-cleanup.err
EOF
    
    cat > "$cleanup_timer" << EOF
[Unit]
Description=Run OpenClaw Session Cleanup Hourly

[Timer]
OnBootSec=5min
OnUnitActiveSec=1h

[Install]
WantedBy=timers.target
EOF
    
    systemctl --user daemon-reload
    systemctl --user enable openclaw-session-cleanup.timer
    systemctl --user start openclaw-session-cleanup.timer
    
    log_success "Session cleanup timer installed"
}

# ── Restore from Backup ───────────────────────────────────────────────────────
restore_from_backup() {
    if [[ -z "$CONFIG_SOURCE" ]]; then
        return 0
    fi
    
    log_info "Restoring configuration from backup: $CONFIG_SOURCE"
    
    if [[ ! -d "$CONFIG_SOURCE" ]]; then
        log_error "Backup directory not found: $CONFIG_SOURCE"
        exit 1
    fi
    
    # Run deploy-configs.sh if it exists
    if [[ -f "$(dirname "$0")/deploy-configs.sh" ]]; then
        "$(dirname "$0")/deploy-configs.sh" --source "$CONFIG_SOURCE" --dest "$OPENCLAW_DIR"
    else
        # Simple copy
        log_warn "deploy-configs.sh not found, doing simple copy..."
        
        # Copy specific directories
        for dir in agents antfarm cron skills; do
            if [[ -d "$CONFIG_SOURCE/$dir" ]]; then
                cp -r "$CONFIG_SOURCE/$dir" "$OPENCLAW_DIR/"
                log_success "Restored $dir/"
            fi
        done
        
        # Copy specific files
        for file in openclaw.json antfarm.db; do
            if [[ -f "$CONFIG_SOURCE/$file" ]]; then
                cp "$CONFIG_SOURCE/$file" "$OPENCLAW_DIR/"
                log_success "Restored $file"
            fi
        done
    fi
    
    log_success "Configuration restored from backup"
}

# ── Run Initial Setup ─────────────────────────────────────────────────────────
run_initial_setup() {
    log_info "Running initial setup..."
    
    # Check if openclaw CLI is available
    if ! command -v openclaw &> /dev/null; then
        log_warn "openclaw CLI not found in PATH. You may need to restart your shell."
        return 0
    fi
    
    # Run wizard if no config exists
    if [[ ! -f "$OPENCLAW_DIR/openclaw.json" ]] || [[ ! -s "$OPENCLAW_DIR/openclaw.json" ]]; then
        log_info "Running OpenClaw onboarding wizard..."
        log_info "Please follow the prompts to configure your installation."
        
        if [[ "$SKIP_DAEMON" == true ]]; then
            openclaw onboard
        else
            openclaw onboard --install-daemon
        fi
    fi
    
    log_success "Initial setup complete"
}

# ── Validation ────────────────────────────────────────────────────────────────
validate_installation() {
    log_info "Validating installation..."
    
    local has_errors=false
    
    # Check directories
    for dir in agents antfarm cron workspace; do
        if [[ ! -d "$OPENCLAW_DIR/$dir" ]]; then
            log_error "Missing directory: $OPENCLAW_DIR/$dir"
            has_errors=true
        fi
    done
    
    # Check openclaw CLI
    if ! command -v openclaw &> /dev/null; then
        log_warn "openclaw CLI not in PATH. Add to your shell profile:"
        log_info "  export PATH=\"\$HOME/.local/share/pnpm:\$HOME/.npm-global/bin:\$PATH\""
    fi
    
    # Check services
    if [[ "$OS" == "macos" ]] && [[ "$SKIP_DAEMON" != true ]]; then
        if ! launchctl list | grep -q "ai.openclaw"; then
            log_warn "OpenClaw services not running. Try:"
            log_info "  launchctl load ~/Library/LaunchAgents/ai.openclaw.*.plist"
        fi
    elif [[ "$OS" == "linux" ]] && [[ "$SKIP_DAEMON" != true ]]; then
        if ! systemctl --user list-units | grep -q "openclaw"; then
            log_warn "OpenClaw services not running. Try:"
            log_info "  systemctl --user start openclaw-gateway"
        fi
    fi
    
    if [[ "$has_errors" == true ]]; then
        log_error "Validation failed. Please check the errors above."
        return 1
    fi
    
    log_success "Installation validated"
}

# ── Print Summary ─────────────────────────────────────────────────────────────
print_summary() {
    echo
    echo "═══════════════════════════════════════════════════════════════════"
    echo "                OpenClaw + Antfarm Installation Complete"
    echo "═══════════════════════════════════════════════════════════════════"
    echo
    echo "Installation directory: $OPENCLAW_DIR"
    echo "Log files:              $OPENCLAW_DIR/logs/"
    echo
    echo "Quick commands:"
    echo "  openclaw doctor          Check installation health"
    echo "  openclaw gateway status  Check gateway status"
    echo "  openclaw agent           Start an agent session"
    echo
    if [[ "$OS" == "macos" ]]; then
        echo "Service management (macOS):"
        echo "  launchctl list | grep openclaw     List services"
        echo "  tail -f $OPENCLAW_DIR/logs/gateway.log"
    else
        echo "Service management (Linux):"
        echo "  systemctl --user status openclaw-gateway"
        echo "  journalctl --user -u openclaw-gateway -f"
    fi
    echo
    echo "Next steps:"
    echo "  1. Edit ~/.openclaw/.env and add your API keys"
    echo "  2. Edit ~/.openclaw/openclaw.json to configure channels"
    echo "  3. Run: openclaw doctor"
    echo "  4. Run: openclaw onboard (if not already done)"
    echo
    echo "═══════════════════════════════════════════════════════════════════"
}

# ── Main ──────────────────────────────────────────────────────────────────────
main() {
    echo "═══════════════════════════════════════════════════════════════════"
    echo "       OpenClaw + Antfarm Deployment Script v${SCRIPT_VERSION}"
    echo "═══════════════════════════════════════════════════════════════════"
    echo
    
    detect_os
    check_prerequisites
    
    if [[ -n "$CONFIG_SOURCE" ]]; then
        restore_from_backup
    else
        create_directories
        copy_templates
    fi
    
    install_openclaw
    
    if [[ "$SKIP_DAEMON" != true ]]; then
        if [[ "$SERVICE_MANAGER" == "launchd" ]]; then
            setup_launchd
        elif [[ "$SERVICE_MANAGER" == "systemd" ]]; then
            setup_systemd
        else
            log_warn "No service manager detected. Skipping service setup."
        fi
    fi
    
    run_initial_setup
    validate_installation
    print_summary
}

# Run main function
main "$@"
