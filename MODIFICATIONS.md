# MODIFICATIONS.md - Antfarm/OpenClaw Custom Changes

## Overview

This document details all modifications made to our fork of Antfarm/OpenClaw from the upstream repository. These changes include new LLM provider integrations, framework architecture fixes, deployment improvements, and configuration adjustments.

---

## 1. LLM Provider Modifications

### 1.1 Minimax Integration

**Files Modified:**
- `src/agents/models-config.providers.static.ts`
- `src/agents/models-config.providers.ts`
- `src/infra/provider-usage.fetch.minimax.ts`
- `src/commands/onboard-auth.config-minimax.ts`

**Changes:**

Added native support for MiniMax API with Anthropic-compatible message format:

```typescript
// From src/agents/models-config.providers.static.ts
const MINIMAX_PORTAL_BASE_URL = "https://api.minimax.io/anthropic";
const MINIMAX_DEFAULT_MODEL_ID = "MiniMax-M2.5";
const MINIMAX_DEFAULT_VISION_MODEL_ID = "MiniMax-VL-01";

export function buildMinimaxProvider(): ProviderConfig {
  return {
    baseUrl: MINIMAX_PORTAL_BASE_URL,
    api: "anthropic-messages",
    authHeader: true,
    models: [
      {
        id: "MiniMax-VL-01",
        name: "MiniMax VL 01",
        reasoning: false,
        input: ["text", "image"],
        cost: { input: 0.3, output: 1.2, cacheRead: 0.03, cacheWrite: 0.12 },
        contextWindow: 200000,
        maxTokens: 8192,
      },
      {
        id: "MiniMax-M2.5",
        name: "MiniMax M2.5",
        reasoning: true,
        input: ["text"],
        cost: { input: 0.3, output: 1.2, cacheRead: 0.03, cacheWrite: 0.12 },
        contextWindow: 200000,
        maxTokens: 8192,
      },
    ],
  };
}
```

**Configuration Example:**
```yaml
models:
  providers:
    minimax:
      apiKey: ${MINIMAX_API_KEY}
```

**Environment Variable:** `MINIMAX_API_KEY`

**Model Mapping:**
| Model ID | Name | Capabilities |
|----------|------|--------------|
| MiniMax-M2.5 | MiniMax M2.5 | text, reasoning |
| MiniMax-M2.5-highspeed | MiniMax M2.5 Highspeed | text, reasoning |
| MiniMax-VL-01 | MiniMax VL 01 | text, image |

---

### 1.2 Kimi (Moonshot) Integration

**Files Modified:**
- `src/agents/models-config.providers.static.ts`
- `src/agents/models-config.providers.ts`
- `src/commands/onboard-auth.config-core.ts`

**Changes:**

Added support for Moonshot AI (Kimi) API with two variants:

```typescript
// Standard Moonshot API
const MOONSHOT_BASE_URL = "https://api.moonshot.ai/v1";

export function buildMoonshotProvider(): ProviderConfig {
  return {
    baseUrl: MOONSHOT_BASE_URL,
    api: "openai-completions",
    models: [
      {
        id: "kimi-k2.5",
        name: "Kimi K2.5",
        reasoning: false,
        input: ["text", "image"],
        contextWindow: 256000,
        maxTokens: 8192,
      },
    ],
  };
}

// Kimi for Coding (separate endpoint)
const KIMI_CODING_BASE_URL = "https://api.kimi.com/coding/";

export function buildKimiCodingProvider(): ProviderConfig {
  return {
    baseUrl: KIMI_CODING_BASE_URL,
    api: "anthropic-messages",
    headers: {
      "User-Agent": "claude-code/0.1.0",
    },
    models: [
      {
        id: "k2p5",
        name: "Kimi for Coding",
        reasoning: true,
        input: ["text", "image"],
        contextWindow: 262144,
        maxTokens: 32768,
      },
    ],
  };
}
```

**Configuration Examples:**

Standard Moonshot:
```yaml
models:
  providers:
    moonshot:
      apiKey: ${MOONSHOT_API_KEY}
```

Kimi for Coding:
```yaml
models:
  providers:
    kimi-coding:
      apiKey: ${KIMI_CODING_API_KEY}
```

**Environment Variables:**
- `MOONSHOT_API_KEY` for standard API
- `KIMI_CODING_API_KEY` for coding endpoint

---

### 1.3 OpenAI Optional

**Changes:**

Made OpenAI truly optional by implementing fallback mechanisms when `OPENAI_API_KEY` is not present:

```typescript
// Implicit provider resolution skips OpenAI if no API key available
// Default models gracefully fallback to other configured providers
```

**Fallback Mechanism:**
1. If OpenAI API key is missing, the provider is not auto-registered
2. Model selection prefers available providers
3. Error messages guide users to configure alternative providers

---

## 2. Framework Architecture Changes

### 2.1 Cron System Modifications

**Files Modified:**
- `src/cron/types.ts`
- `src/cron/delivery.ts`
- `src/cron/service/timer.ts`
- `src/cron/service/jobs.ts`

**Timestamp Handling Fixes:**

Fixed timestamp drift in cron job scheduling:

```typescript
// From src/cron/types.ts
export type CronJobState = {
  nextRunAtMs?: number;
  runningAtMs?: number;
  lastRunAtMs?: number;
  lastRunStatus?: CronRunStatus;
  // Added for drift detection
  consecutiveErrors?: number;
  scheduleErrorCount?: number;
};
```

**bestEffort Delivery Mode:**

Added `bestEffort` delivery option for cron jobs that should not fail on delivery errors:

```typescript
// From src/cron/types.ts
export type CronDelivery = {
  mode: CronDeliveryMode;
  channel?: CronMessageChannel;
  to?: string;
  accountId?: string;
  bestEffort?: boolean;  // NEW: Don't fail job on delivery error
  failureDestination?: CronFailureDestination;
};
```

Usage:
```yaml
cron:
  jobs:
    - name: "health-check"
      schedule: "*/5 * * * *"
      delivery:
        mode: announce
        channel: telegram
        bestEffort: true  # Job succeeds even if delivery fails
```

---

### 2.2 Retry Logic Standardization

**Files Modified:**
- `src/infra/retry.ts`
- `src/infra/retry-policy.ts`

**max_retries Nesting Fix:**

Fixed inconsistent retry configuration nesting:

```typescript
// Before: Inconsistent nesting
export const DISCORD_RETRY_DEFAULTS = {
  attempts: 3,  // Was 'max_retries' in some places
  minDelayMs: 500,
  maxDelayMs: 30_000,
  jitter: 0.1,
};

// After: Standardized to 10 retries for production reliability
export const DISCORD_RETRY_DEFAULTS = {
  attempts: 10,
  minDelayMs: 500,
  maxDelayMs: 30_000,
  jitter: 0.1,
};

export const TELEGRAM_RETRY_DEFAULTS = {
  attempts: 10,  // Standardized from 3
  minDelayMs: 400,
  maxDelayMs: 30_000,
  jitter: 0.1,
};
```

**Standardized Retry Configuration:**

```typescript
// Default retry config uses 10 attempts
const DEFAULT_RETRY_CONFIG = {
  attempts: 10,  // Changed from 3
  minDelayMs: 300,
  maxDelayMs: 30_000,
  jitter: 0,
};
```

---

## 3. Deployment Changes

### 3.1 macOS Launchd Service

**Files Modified:**
- `src/daemon/launchd.ts`
- `src/daemon/launchd-plist.ts`
- `src/cli/daemon-cli/register-service-commands.ts`

**Service Configuration:**

Auto-generated launchd plist for macOS auto-start:

```typescript
// From src/daemon/launchd-plist.ts
export const LAUNCH_AGENT_THROTTLE_INTERVAL_SECONDS = 1;
export const LAUNCH_AGENT_UMASK_DECIMAL = 0o077;

export function buildLaunchAgentPlist({
  label,
  programArguments,
  workingDirectory,
  stdoutPath,
  stderrPath,
  environment,
}): string {
  return `<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" 
  "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
  <dict>
    <key>Label</key>
    <string>${label}</string>
    <key>RunAtLoad</key>
    <true/>
    <key>KeepAlive</key>
    <true/>
    <key>ThrottleInterval</key>
    <integer>1</integer>
    <key>Umask</key>
    <integer>63</integer>
    <key>ProgramArguments</key>
    <array>
      <string>${programPath}</string>
      <string>gateway</string>
      <string>run</string>
    </array>
    <key>StandardOutPath</key>
    <string>${stdoutPath}</string>
    <key>StandardErrorPath</key>
    <string>${stderrPath}</string>
  </dict>
</plist>`;
}
```

**Installation:**
```bash
# Service is installed to ~/Library/LaunchAgents/
openclaw daemon install

# Auto-starts on login
launchctl load -w ~/Library/LaunchAgents/com.openclaw.gateway.plist
```

---

### 3.2 SQLite WAL Mode

**Files Modified:**
- `src/memory/manager.ts`
- `src/memory/sqlite.ts`

**Changes:**

Enabled Write-Ahead Logging (WAL) mode for better concurrency:

```typescript
// From src/memory/manager.ts (initialization code)
private initializeDatabase(): void {
  // Enable WAL mode for better read concurrency
  this.db.exec("PRAGMA journal_mode = WAL;");
  this.db.exec("PRAGMA synchronous = NORMAL;");
  
  // Additional performance pragmas
  this.db.exec("PRAGMA cache_size = -64000;");  // 64MB cache
  this.db.exec("PRAGMA temp_store = memory;");
}
```

**Benefits:**
- Readers don't block writers
- Writers don't block readers
- Better concurrency for memory search operations
- Improved performance under load

---

## 4. Configuration Differences

### 4.1 Timeout Alignment

**Changed:** `timeoutSeconds` default from 600s to 180s

**Rationale:**
- 600s (10 minutes) was excessive for most operations
- 180s (3 minutes) balances user experience with resource usage
- Long-running operations should use explicit timeout overrides

**Configuration:**
```yaml
defaults:
  agent:
    timeoutSeconds: 180  # Changed from 600
```

**Per-Agent Override:**
```yaml
agents:
  medic:
    timeoutSeconds: 300  # Longer for complex analysis
  quick:
    timeoutSeconds: 60   # Shorter for simple tasks
```

---

### 4.2 Delivery Settings

**bestEffort for Medic Agent:**

```yaml
agents:
  medic:
    cron:
      delivery:
        bestEffort: true  # Don't fail on delivery errors
```

This ensures the medic agent's scheduled health checks complete even if the notification channel is temporarily unavailable.

---

## 5. Known Limitations

### 5.1 Upstream Issues We Work Around

**Ghost Steps**
- **Issue:** Phantom tool execution steps appearing in transcripts
- **Workaround:** Filtered in UI rendering; filtered from compaction
- **File:** `src/agents/pi-embedded-helpers.ts`

**Cron Drift**
- **Issue:** Cron jobs drift from scheduled time due to processing delays
- **Workaround:** `scheduleErrorCount` tracking with auto-disable
- **File:** `src/cron/service/jobs.ts`

**Database Locking**
- **Issue:** SQLite database locks during concurrent access
- **Workaround:** WAL mode enabled; retry logic with exponential backoff
- **Files:** `src/memory/manager.ts`, `src/infra/retry.ts`

---

## 6. Migration Guide

### From Upstream OpenClaw

**Step 1: Backup Configuration**
```bash
cp ~/.openclaw/config.yaml ~/.openclaw/config.yaml.backup
```

**Step 2: Update Environment Variables**
```bash
# Add to ~/.zshrc or ~/.bashrc
export MINIMAX_API_KEY="your-minimax-key"
export MOONSHOT_API_KEY="your-moonshot-key"
export KIMI_CODING_API_KEY="your-kimi-coding-key"
```

**Step 3: Update Config Format**

Add new provider sections:
```yaml
models:
  providers:
    # Existing providers...
    openai:
      apiKey: ${OPENAI_API_KEY}
    
    # New providers
    minimax:
      apiKey: ${MINIMAX_API_KEY}
    moonshot:
      apiKey: ${MOONSHOT_API_KEY}
    kimi-coding:
      apiKey: ${KIMI_CODING_API_KEY}
```

**Step 4: Adjust Timeouts**
```yaml
defaults:
  agent:
    timeoutSeconds: 180  # Update from 600
```

**Step 5: Enable SQLite WAL (optional but recommended)**
```bash
# WAL is auto-enabled on first run with new version
# To manually enable on existing database:
sqlite3 ~/.openclaw/memory.db "PRAGMA journal_mode = WAL;"
```

**Step 6: Install Launchd Service (macOS)**
```bash
openclaw daemon install
openclaw daemon start
```

**Step 7: Verify Installation**
```bash
openclaw doctor
openclaw models list
```

---

## Appendix A: File Change Summary

| File | Change Type | Description |
|------|-------------|-------------|
| `src/agents/models-config.providers.static.ts` | Added | Minimax, Moonshot, Kimi provider definitions |
| `src/agents/models-config.providers.ts` | Modified | Implicit provider loaders for new providers |
| `src/infra/provider-usage.fetch.minimax.ts` | Added | MiniMax API fetch implementation |
| `src/infra/retry.ts` | Modified | Standardized retry attempts to 10 |
| `src/infra/retry-policy.ts` | Modified | Updated default retry configs |
| `src/cron/types.ts` | Modified | Added bestEffort delivery option |
| `src/cron/delivery.ts` | Modified | bestEffort handling in delivery |
| `src/daemon/launchd-plist.ts` | Added | Launchd plist generation |
| `src/memory/manager.ts` | Modified | WAL mode enablement |
| `src/config/types.agent-defaults.ts` | Modified | timeoutSeconds default changed |

---

## Appendix B: Environment Variables

| Variable | Provider | Required |
|----------|----------|----------|
| `OPENAI_API_KEY` | OpenAI | Optional |
| `MINIMAX_API_KEY` | Minimax | Optional |
| `MOONSHOT_API_KEY` | Moonshot | Optional |
| `KIMI_CODING_API_KEY` | Kimi Coding | Optional |
| `ANTHROPIC_API_KEY` | Anthropic | Optional |

---

*Last Updated: 2026-03-15*
