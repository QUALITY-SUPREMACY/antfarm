#!/bin/bash
# ═══════════════════════════════════════════════════════════════════════════════
# OpenClaw + Antfarm Configuration Deployment Script
# https://github.com/openclaw/openclaw
# ═══════════════════════════════════════════════════════════════════════════════
#
# Deploys configuration from a backup/source directory to the active OpenClaw
# installation. Handles path fixes, database migration, and validation.
#
# Usage:
#   ./deploy-configs.sh --source /path/to/backup
#   ./deploy-configs.sh --source /path/to/backup --dest /custom/openclaw/dir
#
# ═══════════════════════════════════════════════════════════════════════════════

set -euo pipefail

# ── Script Configuration ─────────────────────────────────────────────────────
SCRIPT_VERSION="1.0.0"
DRY_RUN=false
FORCE=false
FIX_PATHS=true

# ── Default Paths ─────────────────────────────────────────────────────────────
SOURCE_DIR=""
DEST_DIR="${DEST_DIR:-$HOME/.openclaw}"
BACKUP_BEFORE_DEPLOY=true

# ── Colors ────────────────────────────────────────────────────────────────────
RED='\033[0;31m'
GREEN='\033[0;32m'
YELLOW='\033[1;33m'
BLUE='\033[0;34m'
CYAN='\033[0;36m'
NC='\033[0m' # No Color

# ── Logging ───────────────────────────────────────────────────────────────────
log_info() { echo -e "${BLUE}[INFO]${NC} $1"; }
log_success() { echo -e "${GREEN}[OK]${NC} $1"; }
log_warn() { echo -e "${YELLOW}[WARN]${NC} $1"; }
log_error() { echo -e "${RED}[ERROR]${NC} $1" >&2; }
log_section() { echo -e "\n${CYAN}▶ $1${NC}"; }

# ── Usage ─────────────────────────────────────────────────────────────────────
usage() {
    cat << EOF
OpenClaw Configuration Deployment Script v${SCRIPT_VERSION}

Usage: $0 [OPTIONS] --source PATH

Required:
    -s, --source PATH       Source backup directory to deploy from

Options:
    -d, --dest PATH         Destination directory (default: ~/.openclaw)
    -n, --dry-run           Show what would be done without making changes
    -f, --force             Skip confirmation prompts
    --no-path-fix           Skip automatic path fixing
    --no-backup             Don't create backup before deployment
    -h, --help              Show this help message

Examples:
    # Deploy from backup
    $0 --source ~/backups/openclaw-20260315

    # Dry run to preview changes
    $0 --source ~/backups/openclaw-20260315 --dry-run

    # Deploy without path fixing (for same machine restore)
    $0 --source ~/backups/openclaw-20260315 --no-path-fix

EOF
}

# ── Parse Arguments ───────────────────────────────────────────────────────────
while [[ $# -gt 0 ]]; do
    case $1 in
        -s|--source)
            SOURCE_DIR="$2"
            shift 2
            ;;
        -d|--dest)
            DEST_DIR="$2"
            shift 2
            ;;
        -n|--dry-run)
            DRY_RUN=true
            shift
            ;;
        -f|--force)
            FORCE=true
            shift
            ;;
        --no-path-fix)
            FIX_PATHS=false
            shift
            ;;
        --no-backup)
            BACKUP_BEFORE_DEPLOY=false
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

# ── Validation ────────────────────────────────────────────────────────────────
if [[ -z "$SOURCE_DIR" ]]; then
    log_error "Source directory is required. Use --source PATH"
    usage
    exit 1
fi

if [[ ! -d "$SOURCE_DIR" ]]; then
    log_error "Source directory not found: $SOURCE_DIR"
    exit 1
fi

# Expand paths
SOURCE_DIR="$(cd "$SOURCE_DIR" && pwd)"
DEST_DIR="${DEST_DIR/#\~/$HOME}"

log_info "Source: $SOURCE_DIR"
log_info "Destination: $DEST_DIR"

# ── Create Backup ─────────────────────────────────────────────────────────────
if [[ "$BACKUP_BEFORE_DEPLOY" == true ]] && [[ "$DRY_RUN" == false ]]; then
    log_section "Creating Pre-Deployment Backup"
    
    local backup_script
    backup_script="$(dirname "$0")/backup.sh"
    
    if [[ -f "$backup_script" ]]; then
        log_info "Running backup script..."
        "$backup_script" --dest "$DEST_DIR/backups"
    else
        log_warn "backup.sh not found, creating simple backup..."
        local timestamp
        timestamp=$(date +%Y%m%d-%H%M%S)
        local pre_backup="$DEST_DIR/backups/pre-deploy-$timestamp"
        mkdir -p "$pre_backup"
        
        # Copy critical files
        for item in openclaw.json antfarm.db cron jobs.json; do
            if [[ -e "$DEST_DIR/$item" ]]; then
                cp -r "$DEST_DIR/$item" "$pre_backup/" 2>/dev/null || true
            fi
        done
        
        log_success "Pre-deployment backup created: $pre_backup"
    fi
fi

# ── Helper Functions ──────────────────────────────────────────────────────────
run_cmd() {
    if [[ "$DRY_RUN" == true ]]; then
        echo "  [DRY-RUN] $*"
    else
        "$@"
    fi
}

confirm() {
    if [[ "$FORCE" == true ]]; then
        return 0
    fi
    
    echo
    read -p "$1 [y/N] " -n 1 -r
    echo
    [[ $REPLY =~ ^[Yy]$ ]]
}

# ── Get Old Username from Source ──────────────────────────────────────────────
get_old_username() {
    local old_user=""
    
    # Try to extract from openclaw.json
    if [[ -f "$SOURCE_DIR/openclaw.json" ]]; then
        old_user=$(grep -o '"workspace": *"[^"]*"' "$SOURCE_DIR/openclaw.json" | head -1 | sed 's/.*"/\//;s/".*//' | xargs dirname | xargs dirname | xargs basename 2>/dev/null || true)
    fi
    
    # Fallback to directory ownership
    if [[ -z "$old_user" ]]; then
        old_user=$(stat -c '%U' "$SOURCE_DIR" 2>/dev/null || stat -f '%Su' "$SOURCE_DIR" 2>/dev/null || echo "")
    fi
    
    echo "$old_user"
}

OLD_USER=$(get_old_username)
CURRENT_USER=$(whoami)

if [[ "$FIX_PATHS" == true ]] && [[ -n "$OLD_USER" ]] && [[ "$OLD_USER" != "$CURRENT_USER" ]]; then
    log_warn "Detected username change: $OLD_USER -> $CURRENT_USER"
    log_info "Path fixing will be applied during deployment"
fi

# ── Deploy Files ──────────────────────────────────────────────────────────────
log_section "Deploying Configuration Files"

# Files to deploy
DEPLOY_ITEMS=(
    "openclaw.json:main config"
    "antfarm.db:antfarm database"
    "cron/jobs.json:cron jobs"
    "antfarm/workflows:workflow definitions"
    "antfarm/agents:antfarm agents"
    "agents:agent configurations"
    "skills:custom skills"
    "memory:memory files"
    "identity:identity files"
    "credentials:credential store"
    "telegram:telegram configs"
    "canvas:canvas files"
    "devices:device configs"
)

deployed_count=0
skipped_count=0

for item_spec in "${DEPLOY_ITEMS[@]}"; do
    IFS=':' read -r item description <<< "$item_spec"
    
    source_path="$SOURCE_DIR/$item"
    dest_path="$DEST_DIR/$item"
    
    if [[ ! -e "$source_path" ]]; then
        log_warn "Source not found, skipping: $item"
        ((skipped_count++)) || true
        continue
    fi
    
    log_info "Deploying: $description ($item)"
    
    # Create parent directory
    if [[ "$DRY_RUN" == false ]]; then
        mkdir -p "$(dirname "$dest_path")"
    fi
    
    # Copy with preservation
    if [[ -d "$source_path" ]]; then
        # For directories, merge contents
        run_cmd cp -R "$source_path" "$dest_path"
    else
        # For files, backup existing first
        if [[ -f "$dest_path" ]] && [[ "$DRY_RUN" == false ]]; then
            mv "$dest_path" "$dest_path.bak.$(date +%s)"
        fi
        run_cmd cp "$source_path" "$dest_path"
    fi
    
    ((deployed_count++)) || true
done

log_success "Deployed $deployed_count items, skipped $skipped_count"

# ── Fix Paths ─────────────────────────────────────────────────────────────────
if [[ "$FIX_PATHS" == true ]] && [[ -n "$OLD_USER" ]] && [[ "$OLD_USER" != "$CURRENT_USER" ]]; then
    log_section "Fixing Paths"
    
    log_info "Replacing paths: /Users/$OLD_USER -> /Users/$CURRENT_USER"
    
    # Fix openclaw.json
    if [[ -f "$DEST_DIR/openclaw.json" ]]; then
        log_info "Updating paths in openclaw.json..."
        
        if [[ "$DRY_RUN" == false ]]; then
            # Create backup
            cp "$DEST_DIR/openclaw.json" "$DEST_DIR/openclaw.json.pathfix.bak"
            
            # Replace paths (macOS sed syntax)
            if [[ "$(uname)" == "Darwin" ]]; then
                sed -i '' "s|/Users/$OLD_USER|/Users/$CURRENT_USER|g" "$DEST_DIR/openclaw.json"
            else
                sed -i "s|/Users/$OLD_USER|/Users/$CURRENT_USER|g" "$DEST_DIR/openclaw.json"
            fi
            
            log_success "Updated openclaw.json"
        else
            echo "  [DRY-RUN] Would fix paths in openclaw.json"
        fi
    fi
    
    # Fix cron jobs.json
    if [[ -f "$DEST_DIR/cron/jobs.json" ]]; then
        log_info "Updating paths in cron/jobs.json..."
        
        if [[ "$DRY_RUN" == false ]]; then
            cp "$DEST_DIR/cron/jobs.json" "$DEST_DIR/cron/jobs.json.pathfix.bak"
            
            if [[ "$(uname)" == "Darwin" ]]; then
                sed -i '' "s|/Users/$OLD_USER|/Users/$CURRENT_USER|g" "$DEST_DIR/cron/jobs.json"
            else
                sed -i "s|/Users/$OLD_USER|/Users/$CURRENT_USER|g" "$DEST_DIR/cron/jobs.json"
            fi
            
            log_success "Updated cron/jobs.json"
        else
            echo "  [DRY-RUN] Would fix paths in cron/jobs.json"
        fi
    fi
    
    # Fix workflow files
    if [[ -d "$DEST_DIR/antfarm/workflows" ]]; then
        log_info "Updating paths in workflow files..."
        
        find "$DEST_DIR/antfarm/workflows" -name "*.yml" -o -name "*.yaml" 2>/dev/null | while read -r wf; do
            if [[ "$DRY_RUN" == false ]]; then
                if [[ "$(uname)" == "Darwin" ]]; then
                    sed -i '' "s|/Users/$OLD_USER|/Users/$CURRENT_USER|g" "$wf"
                else
                    sed -i "s|/Users/$OLD_USER|/Users/$CURRENT_USER|g" "$wf"
                fi
            else
                echo "  [DRY-RUN] Would fix paths in $wf"
            fi
        done
        
        log_success "Updated workflow files"
    fi
fi

# ── Fix Permissions ───────────────────────────────────────────────────────────
log_section "Setting Permissions"

if [[ "$DRY_RUN" == false ]]; then
    # Ensure proper ownership
    chown -R "$(whoami)" "$DEST_DIR" 2>/dev/null || true
    
    # Set secure permissions on sensitive files
    chmod 600 "$DEST_DIR/openclaw.json" 2>/dev/null || true
    chmod 600 "$DEST_DIR/.env" 2>/dev/null || true
    chmod 700 "$DEST_DIR/credentials" 2>/dev/null || true
    chmod 700 "$DEST_DIR/agents" 2>/dev/null || true
    
    # Scripts should be executable
    find "$DEST_DIR" -name "*.sh" -exec chmod +x {} \; 2>/dev/null || true
    
    log_success "Permissions set"
else
    echo "  [DRY-RUN] Would set permissions on $DEST_DIR"
fi

# ── Validate Deployment ───────────────────────────────────────────────────────
log_section "Validating Deployment"

validation_errors=0

# Check critical files
for file in openclaw.json; do
    if [[ ! -f "$DEST_DIR/$file" ]]; then
        log_error "Missing critical file: $file"
        ((validation_errors++)) || true
    fi
done

# Check critical directories
for dir in agents antfarm cron; do
    if [[ ! -d "$DEST_DIR/$dir" ]]; then
        log_warn "Missing directory: $dir"
    fi
done

# Validate JSON files
for json in openclaw.json cron/jobs.json; do
    if [[ -f "$DEST_DIR/$json" ]]; then
        if ! jq empty "$DEST_DIR/$json" 2>/dev/null; then
            log_error "Invalid JSON: $json"
            ((validation_errors++)) || true
        fi
    fi
done

# Check database
if [[ -f "$DEST_DIR/antfarm.db" ]]; then
    log_success "Database file exists"
    # Could add SQLite validation here
fi

if [[ $validation_errors -eq 0 ]]; then
    log_success "Validation passed"
else
    log_error "Validation failed with $validation_errors errors"
    exit 1
fi

# ── Restart Services ──────────────────────────────────────────────────────────
log_section "Restarting Services"

if [[ "$DRY_RUN" == false ]]; then
    if [[ "$(uname)" == "Darwin" ]]; then
        # macOS launchd
        if launchctl list | grep -q "ai.openclaw.gateway"; then
            log_info "Restarting gateway service..."
            launchctl unload ~/Library/LaunchAgents/ai.openclaw.gateway.plist 2>/dev/null || true
            sleep 1
            launchctl load ~/Library/LaunchAgents/ai.openclaw.gateway.plist 2>/dev/null || true
            log_success "Gateway service restarted"
        fi
        
        if launchctl list | grep -q "ai.openclaw.session-cleanup"; then
            log_info "Restarting session cleanup service..."
            launchctl unload ~/Library/LaunchAgents/ai.openclaw.session-cleanup.plist 2>/dev/null || true
            launchctl load ~/Library/LaunchAgents/ai.openclaw.session-cleanup.plist 2>/dev/null || true
            log_success "Session cleanup service restarted"
        fi
        
    elif command -v systemctl &> /dev/null; then
        # Linux systemd
        if systemctl --user list-units | grep -q "openclaw-gateway"; then
            log_info "Restarting gateway service..."
            systemctl --user restart openclaw-gateway 2>/dev/null || true
            log_success "Gateway service restarted"
        fi
        
        systemctl --user daemon-reload 2>/dev/null || true
    fi
else
    echo "  [DRY-RUN] Would restart services"
fi

# ── Summary ───────────────────────────────────────────────────────────────────
log_section "Deployment Summary"

echo "Source: $SOURCE_DIR"
echo "Destination: $DEST_DIR"
echo "Items deployed: $deployed_count"
echo "Items skipped: $skipped_count"
echo

if [[ "$DRY_RUN" == true ]]; then
    log_warn "This was a DRY RUN. No changes were made."
    echo "Run without --dry-run to apply changes."
else
    log_success "Configuration deployed successfully!"
    echo
    echo "Next steps:"
    echo "  1. Check logs: tail -f $DEST_DIR/logs/gateway.log"
    echo "  2. Run health check: openclaw doctor"
    echo "  3. Verify cron jobs: openclaw cron list"
fi

echo
