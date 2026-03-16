#!/bin/bash
# ═══════════════════════════════════════════════════════════════════════════════
# OpenClaw + Antfarm Backup Script
# https://github.com/openclaw/openclaw
# ═══════════════════════════════════════════════════════════════════════════════
#
# Creates a timestamped backup of the OpenClaw installation.
# Excludes sensitive files (API keys, sessions, logs) by default.
#
# Usage:
#   ./backup.sh                          # Backup to ~/.openclaw/backups/
#   ./backup.sh --dest /path/to/backups  # Backup to custom location
#   ./backup.sh --full                   # Include normally excluded files
#
# ═══════════════════════════════════════════════════════════════════════════════

set -euo pipefail

# ── Script Configuration ─────────────────────────────────────────────────────
SCRIPT_VERSION="1.0.0"

# ── Default Paths ─────────────────────────────────────────────────────────────
SOURCE_DIR="${SOURCE_DIR:-$HOME/.openclaw}"
DEST_DIR="${DEST_DIR:-$HOME/.openclaw/backups}"
FULL_BACKUP=false
COMPRESS=true
VERIFY=true
RETENTION_DAYS=30

# ── Exclusions (sensitive/temporary files) ────────────────────────────────────
DEFAULT_EXCLUDES=(
    # Session files (contain temporary context)
    "agents/*/sessions"
    "agents/*/*/sessions"
    "*/sessions/*.json"
    "*.session"
    
    # Log files (large, not needed for restore)
    "logs/*"
    "*.log"
    "*.log.*"
    "cron/*.log"
    "antfarm/*.log"
    "session-cleanup.log"
    "gateway.log"
    
    # Temporary and cache files
    "*.tmp"
    "*.temp"
    "*.cache"
    
    # Backup files (don't backup backups)
    "backups"
    "*.bak"
    "*.bak.*"
    "*.backup"
    
    # OS files
    ".DS_Store"
    "Thumbs.db"
    
    # Git repositories within openclaw
    "workspace/*/.git"
    "workspaces/*/.git"
    
    # Large binary files that can be regenerated
    "media/*"
    "delivery-queue/*"
    
    # Analysis reports (large text files)
    "*.txt"
    "PHASE*-ANALYSIS*"
    "REPORT-*"
    "*-ANALYSIS*"
    "SYSTEM-STATUS*"
    "PATCH-NOTES*"
)

# Files that are always excluded (security)
SECURITY_EXCLUDES=(
    # Never backup raw API keys
    ".env.local"
    ".env.production"
    "credentials/*"
    
    # Private keys
    "*.pem"
    "*.key"
    "id_rsa"
    "id_ed25519"
    "*.p12"
    "*.pfx"
    
    # Session tokens
    "*.token"
    "tokens.json"
)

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
OpenClaw Backup Script v${SCRIPT_VERSION}

Usage: $0 [OPTIONS]

Options:
    -s, --source PATH       Source directory (default: ~/.openclaw)
    -d, --dest PATH         Destination directory (default: ~/.openclaw/backups)
    -f, --full              Include logs and normally excluded files
    --no-compress           Don't compress the backup (keep as directory)
    --no-verify             Skip verification step
    --retention DAYS        Keep backups for N days (default: 30, 0=disable)
    -h, --help              Show this help message

Examples:
    # Standard backup (excludes logs, sessions)
    $0

    # Full backup including logs
    $0 --full

    # Backup to external drive
    $0 --dest /Volumes/External/openclaw-backups

    # Keep uncompressed for quick access
    $0 --no-compress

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
        -f|--full)
            FULL_BACKUP=true
            shift
            ;;
        --no-compress)
            COMPRESS=false
            shift
            ;;
        --no-verify)
            VERIFY=false
            shift
            ;;
        --retention)
            RETENTION_DAYS="$2"
            shift 2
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

# Expand paths
SOURCE_DIR="${SOURCE_DIR/#\~/$HOME}"
DEST_DIR="${DEST_DIR/#\~/$HOME}"

# ── Validation ────────────────────────────────────────────────────────────────
if [[ ! -d "$SOURCE_DIR" ]]; then
    log_error "Source directory not found: $SOURCE_DIR"
    exit 1
fi

# Ensure destination exists
mkdir -p "$DEST_DIR"

# ── Generate Backup Name ──────────────────────────────────────────────────────
TIMESTAMP=$(date +%Y%m%d-%H%M%S)
HOSTNAME=$(hostname -s 2>/dev/null || echo "unknown")
BACKUP_NAME="openclaw-backup-${TIMESTAMP}-${HOSTNAME}"
BACKUP_PATH="$DEST_DIR/$BACKUP_NAME"

log_info "Backup name: $BACKUP_NAME"
log_info "Source: $SOURCE_DIR"
log_info "Destination: $DEST_DIR"

# ── Build Exclude List ────────────────────────────────────────────────────────
build_excludes() {
    local excludes=()
    
    # Always exclude security-sensitive files
    for item in "${SECURITY_EXCLUDES[@]}"; do
        excludes+=("--exclude=$item")
    done
    
    # Add default exclusions unless full backup requested
    if [[ "$FULL_BACKUP" != true ]]; then
        for item in "${DEFAULT_EXCLUDES[@]}"; do
            excludes+=("--exclude=$item")
        done
    fi
    
    echo "${excludes[@]}"
}

# ── Create Backup ─────────────────────────────────────────────────────────────
log_section "Creating Backup"

if [[ "$COMPRESS" == true ]]; then
    # Compressed backup using tar
    BACKUP_FILE="${BACKUP_PATH}.tar.gz"
    
    log_info "Creating compressed archive..."
    
    EXCLUDES=$(build_excludes)
    
    # Create tar archive
    tar -czf "$BACKUP_FILE" \
        -C "$SOURCE_DIR" \
        $EXCLUDES \
        . 2>&1 | grep -v "tar: Removing leading" || true
    
    if [[ $? -eq 0 ]]; then
        log_success "Archive created: $BACKUP_FILE"
    else
        log_error "Failed to create archive"
        exit 1
    fi
    
    # Get archive size
    ARCHIVE_SIZE=$(du -h "$BACKUP_FILE" | cut -f1)
    log_info "Archive size: $ARCHIVE_SIZE"
    
    # Verify archive
    if [[ "$VERIFY" == true ]]; then
        log_info "Verifying archive integrity..."
        if tar -tzf "$BACKUP_FILE" > /dev/null 2>&1; then
            log_success "Archive verification passed"
        else
            log_error "Archive verification failed!"
            rm -f "$BACKUP_FILE"
            exit 1
        fi
    fi
    
else
    # Uncompressed backup (directory copy)
    BACKUP_FILE="$BACKUP_PATH"
    
    log_info "Creating directory backup..."
    
    mkdir -p "$BACKUP_FILE"
    
    EXCLUDES=$(build_excludes)
    
    # Copy with tar (preserves permissions, handles excludes)
    tar -cf - \
        -C "$SOURCE_DIR" \
        $EXCLUDES \
        . 2>/dev/null | \
        tar -xf - -C "$BACKUP_FILE"
    
    if [[ $? -eq 0 ]]; then
        log_success "Backup created: $BACKUP_FILE"
    else
        log_error "Failed to create backup"
        rm -rf "$BACKUP_FILE"
        exit 1
    fi
    
    # Get backup size
    BACKUP_SIZE=$(du -sh "$BACKUP_FILE" | cut -f1)
    log_info "Backup size: $BACKUP_SIZE"
fi

# ── Create Metadata ───────────────────────────────────────────────────────────
log_section "Creating Backup Metadata"

METADATA_FILE="${BACKUP_FILE}.meta.json"

# Calculate source size
SOURCE_SIZE=$(du -sh "$SOURCE_DIR" | cut -f1)

# Count items
AGENT_COUNT=$(find "$SOURCE_DIR/agents" -maxdepth 1 -type d 2>/dev/null | wc -l)
WORKFLOW_COUNT=$(find "$SOURCE_DIR/antfarm/workflows" -maxdepth 1 -type d 2>/dev/null | wc -l)
JOB_COUNT=$(jq '.jobs | length' "$SOURCE_DIR/cron/jobs.json" 2>/dev/null || echo "0")

cat > "$METADATA_FILE" << EOF
{
    "version": "$SCRIPT_VERSION",
    "timestamp": "$TIMESTAMP",
    "hostname": "$HOSTNAME",
    "source": "$SOURCE_DIR",
    "sourceSize": "$SOURCE_SIZE",
    "backupType": "$([[ "$COMPRESS" == true ]] && echo "compressed" || echo "directory")",
    "fullBackup": $([[ "$FULL_BACKUP" == true ]] && echo "true" || echo "false"),
    "backupPath": "$BACKUP_FILE",
    "stats": {
        "agents": $AGENT_COUNT,
        "workflows": $WORKFLOW_COUNT,
        "cronJobs": $JOB_COUNT
    },
    "system": {
        "os": "$(uname -s)",
        "arch": "$(uname -m)",
        "user": "$(whoami)"
    }
}
EOF

log_success "Metadata saved: $METADATA_FILE"

# ── Create Restore Script ─────────────────────────────────────────────────────
RESTORE_SCRIPT="${BACKUP_FILE}.restore.sh"

cat > "$RESTORE_SCRIPT" << 'EOFSCRIPT'
#!/bin/bash
# Auto-generated restore script for this backup
# Generated: TIMESTAMP_PLACEHOLDER

set -e

BACKUP_FILE="$(cd "$(dirname "$0")" && pwd)/$(basename "$0" .restore.sh)"
[[ "$BACKUP_FILE" == *.tar.gz ]] && BACKUP_FILE="${BACKUP_FILE}.tar.gz"

echo "═══════════════════════════════════════════════════════════════"
echo "          OpenClaw Backup Restore Script"
echo "═══════════════════════════════════════════════════════════════"
echo
echo "Backup: $BACKUP_FILE"
echo

# Detect if compressed
if [[ "$BACKUP_FILE" == *.tar.gz ]]; then
    echo "Backup type: Compressed (tar.gz)"
else
    echo "Backup type: Directory"
fi

echo
echo "Restore options:"
echo "  1) Restore to default location (~/.openclaw)"
echo "  2) Restore to custom location"
echo "  3) Cancel"
echo
read -p "Select option [1-3]: " choice

case $choice in
    1)
        DEST="$HOME/.openclaw"
        ;;
    2)
        read -p "Enter destination path: " DEST
        DEST="${DEST/#\~/$HOME}"
        ;;
    *)
        echo "Restore cancelled."
        exit 0
        ;;
esac

echo
read -p "Restore to $DEST? [y/N] " confirm
[[ $confirm =~ ^[Yy]$ ]] || { echo "Cancelled."; exit 0; }

# Create destination
mkdir -p "$DEST"

# Extract/Copy
if [[ "$BACKUP_FILE" == *.tar.gz ]]; then
    echo "Extracting archive..."
    tar -xzf "$BACKUP_FILE" -C "$DEST"
else
    echo "Copying files..."
    cp -R "$BACKUP_FILE/"* "$DEST/"
fi

echo
echo "✓ Restore complete!"
echo "Destination: $DEST"
echo
echo "Next steps:"
echo "  1. Review and update paths in $DEST/openclaw.json"
echo "  2. Check ~/.env file and update any API keys"
echo "  3. Run: openclaw doctor"
echo
EOFSCRIPT

# Replace placeholder
sed -i.bak "s/TIMESTAMP_PLACEHOLDER/$TIMESTAMP/g" "$RESTORE_SCRIPT" 2>/dev/null || \
sed -i "s/TIMESTAMP_PLACEHOLDER/$TIMESTAMP/g" "$RESTORE_SCRIPT"
rm -f "${RESTORE_SCRIPT}.bak" 2>/dev/null || true

chmod +x "$RESTORE_SCRIPT"
log_success "Restore script created: $RESTORE_SCRIPT"

# ── Cleanup Old Backups ───────────────────────────────────────────────────────
if [[ $RETENTION_DAYS -gt 0 ]]; then
    log_section "Cleaning Up Old Backups"
    
    log_info "Removing backups older than $RETENTION_DAYS days..."
    
    DELETED_COUNT=0
    while IFS= read -r -d '' old_backup; do
        log_info "Removing: $(basename "$old_backup")"
        rm -rf "$old_backup"
        # Also remove associated files
        rm -f "${old_backup}.meta.json" "${old_backup}.restore.sh"
        ((DELETED_COUNT++)) || true
    done < <(find "$DEST_DIR" -name "openclaw-backup-*" -type f -mtime +$RETENTION_DAYS -print0 2>/dev/null)
    
    while IFS= read -r -d '' old_backup; do
        log_info "Removing: $(basename "$old_backup")"
        rm -rf "$old_backup"
        rm -f "${old_backup}.meta.json" "${old_backup}.restore.sh"
        ((DELETED_COUNT++)) || true
    done < <(find "$DEST_DIR" -name "openclaw-backup-*" -type d -mtime +$RETENTION_DAYS -print0 2>/dev/null)
    
    if [[ $DELETED_COUNT -gt 0 ]]; then
        log_success "Removed $DELETED_COUNT old backup(s)"
    else
        log_info "No old backups to remove"
    fi
fi

# ── Summary ───────────────────────────────────────────────────────────────────
log_section "Backup Summary"

echo "Backup Name:    $BACKUP_NAME"
echo "Source:         $SOURCE_DIR ($SOURCE_SIZE)"
echo "Destination:    $BACKUP_FILE"
[[ "$COMPRESS" == true ]] && echo "Archive Size:   $ARCHIVE_SIZE"
echo "Type:           $([[ "$FULL_BACKUP" == true ]] && echo "Full" || echo "Standard")"
echo
echo "Contents:"
echo "  - Agents:     $AGENT_COUNT"
echo "  - Workflows:  $WORKFLOW_COUNT"
echo "  - Cron Jobs:  $JOB_COUNT"
echo
echo "Files:"
echo "  - Backup:     $BACKUP_FILE"
echo "  - Metadata:   $METADATA_FILE"
echo "  - Restore:    $RESTORE_SCRIPT"
echo

log_success "Backup completed successfully!"

# Show restore command
echo
echo "To restore this backup, run:"
echo "  bash $RESTORE_SCRIPT"
echo
