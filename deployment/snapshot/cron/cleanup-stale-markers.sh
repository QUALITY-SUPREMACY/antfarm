#!/bin/bash
# Cleanup stale running markers from cron jobs
# Runs every minute to detect and fix stuck jobs

JOBS_FILE="/Users/maksimdementev/.openclaw/cron/jobs.json"
TEMP_FILE="/tmp/jobs-cleanup-temp.json"
TIMEOUT_MS=300000  # 5 minutes in milliseconds

if [ ! -f "$JOBS_FILE" ]; then
    echo "Jobs file not found: $JOBS_FILE"
    exit 1
fi

# Current timestamp in milliseconds
NOW_MS=$(python3 -c "import time; print(int(time.time() * 1000))")

# Check and cleanup stale markers
python3 << EOF
import json
import time
import sys

jobs_file = "$JOBS_FILE"
temp_file = "$TEMP_FILE"
timeout_ms = $TIMEOUT_MS
now_ms = $NOW_MS

try:
    with open(jobs_file, 'r') as f:
        data = json.load(f)
    
    cleaned = []
    for job in data.get('jobs', []):
        state = job.get('state', {})
        running_at = state.get('runningAtMs')
        
        if running_at and (now_ms - running_at > timeout_ms):
            job_name = job.get('name', 'unknown')
            agent_id = job.get('agentId', 'unknown')
            stale_minutes = (now_ms - running_at) / 60000
            print(f"[CLEANUP] Clearing stale running marker for {job_name} ({agent_id}) - stuck for {stale_minutes:.1f} minutes", file=sys.stderr)
            del state['runningAtMs']
            cleaned.append(job_name)
        
        # Also check if nextRunAtMs is in the past by more than 5 minutes
        next_run = state.get('nextRunAtMs')
        if next_run and (now_ms - next_run > timeout_ms) and not state.get('runningAtMs'):
            # Reset next run to now + 2 minutes
            state['nextRunAtMs'] = now_ms + 120000
            job_name = job.get('name', 'unknown')
            print(f"[CLEANUP] Resetting stale nextRunAtMs for {job_name}", file=sys.stderr)
    
    with open(temp_file, 'w') as f:
        json.dump(data, f, indent=2)
    
    # Atomic replace
    import shutil
    shutil.move(temp_file, jobs_file)
    
    if cleaned:
        print(f"Cleaned up {len(cleaned)} stale jobs: {', '.join(cleaned)}")
    else:
        print("No stale running markers found")
        
except Exception as e:
    print(f"Error: {e}", file=sys.stderr)
    sys.exit(1)
EOF
