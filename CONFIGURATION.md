# Antfarm Configuration Reference

Complete reference for Antfarm/OpenClaw configuration files, options, and best practices.

---

## Table of Contents

1. [Workflow Configuration](#1-workflow-configuration)
2. [Cron Jobs Configuration](#2-cron-jobs-configuration)
3. [Agent Configuration](#3-agent-configuration)
4. [LLM Provider Settings](#4-llm-provider-settings)
5. [Database Configuration](#5-database-configuration)
6. [Gateway Configuration](#6-gateway-configuration)
7. [Configuration Files](#7-configuration-files)

---

## 1. Workflow Configuration

Workflows in Antfarm define multi-step automation processes. Workflows are defined in `workflow.yml` files.

### 1.1 Step Types

#### Single Step
A one-time execution step:

```yaml
steps:
  - name: analyze_code
    type: single
    agent: code-reviewer
    prompt: "Review the following code for issues"
    timeout: 120
```

#### Loop Step
Iterates over a collection with optional verification:

```yaml
steps:
  - name: process_files
    type: loop
    agent: file-processor
    collection: "${files}"
    prompt: "Process file: ${item.path}"
    max_retries: 3
    timeout: 60
```

#### Parallel Step
Executes multiple sub-steps concurrently:

```yaml
steps:
  - name: parallel_analysis
    type: parallel
    max_concurrent: 4
    substeps:
      - name: security_scan
        agent: security-agent
        prompt: "Scan for vulnerabilities"
      - name: performance_check
        agent: perf-agent
        prompt: "Check performance metrics"
```

### 1.2 Agent Assignment

Agents can be assigned at workflow or step level:

```yaml
# Workflow-level default
agent: default-agent

steps:
  # Step-specific override
  - name: specialized_task
    agent: specialized-agent  # Overrides workflow default
    prompt: "Perform specialized analysis"
```

### 1.3 Retry Configuration

```yaml
steps:
  - name: flaky_operation
    type: single
    agent: api-agent
    prompt: "Call external API"
    max_retries: 3              # Maximum retry attempts (default: 0)
    retry_delay: 5000           # Initial delay in ms (default: 1000)
    retry_backoff: exponential  # Options: fixed, exponential, linear
```

### 1.4 The `verify_each` Pattern (Deprecated)

The `verify_each` pattern was previously used for per-item verification in loops:

```yaml
# DEPRECATED - Do not use
steps:
  - name: process_with_verify
    type: loop
    verify_each: true           # This causes issues with nested retries
    verify_agent: verifier      # Separate verification agent
```

**Problems with `verify_each`:**
- Creates nested retry contexts that are hard to debug
- Verification failures don't propagate correctly
- Makes error attribution ambiguous (which step failed?)
- Can cause infinite retry loops when verification itself fails

**Recommended Alternative:**
Use explicit verification steps with proper error handling:

```yaml
steps:
  - name: process_files
    type: loop
    max_retries: 2
    on_fail: notify_and_continue
    steps:
      - name: process
        agent: processor
        prompt: "Process ${item}"
      - name: verify
        agent: verifier
        prompt: "Verify processing of ${item}"
        on_fail: retry_process   # Explicit retry handler
```

### 1.5 Timeout Settings

Timeouts can be set at multiple levels:

```yaml
# Workflow-level default timeout
timeout: 300  # 5 minutes

steps:
  - name: quick_check
    timeout: 30  # 30 seconds, overrides workflow default
    
  - name: slow_operation
    timeout: 0   # No timeout (use with caution)
```

Timeout behavior:
- When a step times out, it's marked as failed
- `on_fail` handlers are triggered
- Running sub-processes receive SIGTERM, then SIGKILL after grace period

### 1.6 `on_fail` Handlers

Define failure recovery behavior:

```yaml
steps:
  - name: critical_step
    agent: main-agent
    prompt: "Perform critical operation"
    on_fail: 
      action: retry_with_fallback
      max_attempts: 3
      fallback_agent: backup-agent
      
  - name: optional_step
    agent: helper
    prompt: "Optional enhancement"
    on_fail: continue  # Skip and continue workflow
    
  - name: notification_step
    agent: notifier
    prompt: "Send notification"
    on_fail: abort     # Stop entire workflow
```

Available `on_fail` actions:
- `retry` - Retry the same step
- `retry_with_fallback` - Retry with different agent/settings
- `continue` - Skip and continue to next step
- `abort` - Stop workflow execution
- `notify_and_continue` - Send failure notification, then continue
- `custom:handler_name` - Call custom handler function

---

## 2. Cron Jobs Configuration

Cron jobs are stored in `~/.openclaw/cron/jobs.json` and managed via the Gateway scheduler.

### 2.1 Jobs.json Structure

```json
{
  "version": 1,
  "jobs": [
    {
      "id": "job-abc123",
      "name": "Daily Report",
      "description": "Generate daily summary",
      "enabled": true,
      "createdAtMs": 1704067200000,
      "updatedAtMs": 1704067200000,
      "schedule": {
        "kind": "cron",
        "expr": "0 9 * * *",
        "tz": "America/New_York"
      },
      "sessionTarget": "isolated",
      "wakeMode": "next-heartbeat",
      "payload": {
        "kind": "agentTurn",
        "message": "Generate daily summary report",
        "timeoutSeconds": 300,
        "lightContext": true
      },
      "delivery": {
        "mode": "announce",
        "channel": "slack",
        "to": "channel:C1234567890",
        "bestEffort": true
      },
      "state": {
        "nextRunAtMs": 1704153600000,
        "lastRunAtMs": 1704067200000,
        "lastRunStatus": "ok",
        "consecutiveErrors": 0
      }
    }
  ]
}
```

### 2.2 Schedule Types

#### One-shot (`at`)
Execute once at a specific time:

```json
{
  "schedule": {
    "kind": "at",
    "at": "2026-03-20T15:00:00Z"
  },
  "deleteAfterRun": true
}
```

#### Recurring Interval (`everyMs`)
Execute at fixed intervals:

```json
{
  "schedule": {
    "kind": "every",
    "everyMs": 3600000,
    "anchorMs": 1704067200000
  }
}
```

#### Cron Expression (`cron`)
Standard cron with timezone support:

```json
{
  "schedule": {
    "kind": "cron",
    "expr": "0 */6 * * *",
    "tz": "UTC",
    "staggerMs": 300000
  }
}
```

### 2.3 Delivery Options

#### `bestEffort` Mode
When `bestEffort: true`, delivery failures don't fail the job:

```json
{
  "delivery": {
    "mode": "announce",
    "channel": "telegram",
    "to": "-1001234567890",
    "bestEffort": true
  }
}
```

Use cases:
- Non-critical notifications
- Background reports
- Graceful degradation when channels are temporarily unavailable

#### Delivery Modes

| Mode | Description |
|------|-------------|
| `announce` | Deliver via channel adapter (Slack, Telegram, etc.) |
| `webhook` | POST to HTTP endpoint |
| `none` | No delivery, internal only |

### 2.4 Timeout Alignment

Cron job timeouts should align with schedule frequency:

```json
{
  "schedule": {
    "kind": "every",
    "everyMs": 300000
  },
  "payload": {
    "timeoutSeconds": 240
  }
}
```

**Best Practice:** Keep `timeoutSeconds` < `everyMs` to prevent overlapping runs.

For long-running jobs, use `maxConcurrentRuns`:

```json
{
  "cron": {
    "maxConcurrentRuns": 1
  }
}
```

---

## 3. Agent Configuration

### 3.1 Agent Types and Roles

```json
{
  "agents": {
    "defaults": {
      "model": {
        "primary": "anthropic/claude-sonnet-4-6",
        "fallbacks": ["openai/gpt-5.4", "google/gemini-3-flash-preview"]
      },
      "maxConcurrent": 4,
      "timeoutSeconds": 300,
      "subagents": {
        "maxConcurrent": 8,
        "maxSpawnDepth": 2,
        "maxChildrenPerAgent": 5
      }
    },
    "list": [
      {
        "id": "code-reviewer",
        "name": "Code Review Agent",
        "workspace": "~/workspaces/code-review",
        "model": {
          "primary": "anthropic/claude-opus-4-6"
        },
        "skills": ["github", "git", "code-analysis"],
        "heartbeat": {
          "every": "30m",
          "lightContext": true
        }
      },
      {
        "id": "ops-monitor",
        "name": "Operations Monitor",
        "model": {
          "primary": "openai/gpt-5-mini"
        },
        "heartbeat": {
          "every": "5m",
          "isolatedSession": true,
          "lightContext": true
        }
      }
    ]
  }
}
```

### 3.2 Runtime Types

Agents can use different runtime backends:

```json
{
  "agents": {
    "list": [
      {
        "id": "embedded-agent",
        "runtime": {
          "type": "embedded"
        }
      },
      {
        "id": "acp-agent",
        "runtime": {
          "type": "acp",
          "acp": {
            "agent": "codex",
            "backend": "claude-cli",
            "mode": "persistent"
          }
        }
      }
    ]
  }
}
```

### 3.3 Fresh Session Options

Control session context preservation:

```json
{
  "agents": {
    "defaults": {
      "heartbeat": {
        "isolatedSession": false,
        "lightContext": false
      }
    }
  }
}
```

| Option | Effect |
|--------|--------|
| `isolatedSession: true` | Each run starts with fresh conversation history |
| `lightContext: true` | Minimal bootstrap (only HEARTBEAT.md loaded) |
| Both false | Full session context with all bootstrap files |

**Use `isolatedSession: true` for:**
- Monitoring tasks that don't need conversation history
- High-frequency heartbeats (reduce token costs)
- Independent checks that shouldn't accumulate context

---

## 4. LLM Provider Settings

### 4.1 Provider Configuration

```json
{
  "models": {
    "mode": "merge",
    "providers": {
      "anthropic": {
        "baseUrl": "https://api.anthropic.com",
        "apiKey": "ANTHROPIC_API_KEY",
        "api": "anthropic-messages",
        "models": [
          {
            "id": "claude-opus-4-6",
            "name": "Claude Opus",
            "reasoning": true,
            "input": ["text", "image"],
            "cost": {
              "input": 0.015,
              "output": 0.075,
              "cacheRead": 0.001875,
              "cacheWrite": 0.00375
            },
            "contextWindow": 200000,
            "maxTokens": 8192,
            "compat": {
              "supportsStore": true,
              "supportsDeveloperRole": true,
              "supportsReasoningEffort": true,
              "maxTokensField": "max_tokens"
            }
          }
        ]
      }
    }
  }
}
```

### 4.2 Supported Providers

| Provider | API Type | Auth Mode |
|----------|----------|-----------|
| `anthropic` | `anthropic-messages` | api-key |
| `openai` | `openai-completions` / `openai-responses` | api-key |
| `google` | `google-generative-ai` | api-key |
| `amazon-bedrock` | `bedrock-converse-stream` | aws-sdk |
| `github-copilot` | varies | oauth |
| `ollama` | `ollama` | none |
| `minimax` | `openai-completions` | api-key |
| `moonshot` | `openai-completions` | api-key |
| `kimi-coding` | `openai-completions` | api-key |
| `volcengine` | `openai-completions` | api-key |

### 4.3 Model Selection

```json
{
  "agents": {
    "defaults": {
      "model": {
        "primary": "anthropic/claude-sonnet-4-6",
        "fallbacks": ["openai/gpt-5.4", "google/gemini-3-pro-preview"]
      },
      "imageModel": {
        "primary": "google/gemini-3-flash-preview"
      },
      "pdfModel": {
        "primary": "anthropic/claude-sonnet-4-6"
      }
    }
  }
}
```

### 4.4 Model Aliases

```json
{
  "agents": {
    "defaults": {
      "models": {
        "anthropic/claude-opus-4-6": {
          "alias": "opus",
          "params": {
            "cacheRetention": "short"
          }
        },
        "anthropic/claude-sonnet-4-6": {
          "alias": "sonnet"
        }
      }
    }
  }
}
```

Built-in aliases:
- `opus` → `anthropic/claude-opus-4-6`
- `sonnet` → `anthropic/claude-sonnet-4-6`
- `gpt` → `openai/gpt-5.4`
- `gpt-mini` → `openai/gpt-5-mini`
- `gemini` → `google/gemini-3.1-pro-preview`
- `gemini-flash` → `google/gemini-3-flash-preview`

---

## 5. Database Configuration

### 5.1 SQLite Settings

Antfarm uses SQLite for memory and vector storage:

```json
{
  "memory": {
    "backend": "builtin",
    "citations": "auto"
  }
}
```

### 5.2 WAL Mode

SQLite WAL (Write-Ahead Logging) is enabled by default for:
- Better concurrency (readers don't block writers)
- Improved performance for write-heavy workloads
- Safer crash recovery

WAL files are stored alongside the main database:
- `memory.db` - Main database
- `memory.db-wal` - WAL journal
- `memory.db-shm` - Shared memory file

### 5.3 Memory Backend Options

```json
{
  "memory": {
    "backend": "builtin",
    "qmd": {
      "command": "qmd",
      "searchMode": "vsearch",
      "paths": [
        {
          "path": "~/documents",
          "name": "docs",
          "pattern": "**/*.md"
        }
      ],
      "sessions": {
        "enabled": true,
        "exportDir": "~/.openclaw/memory/sessions",
        "retentionDays": 30
      },
      "update": {
        "interval": "1h",
        "debounceMs": 5000,
        "onBoot": true,
        "embedInterval": "5m"
      },
      "limits": {
        "maxResults": 10,
        "maxSnippetChars": 2000,
        "maxInjectedChars": 10000,
        "timeoutMs": 30000
      }
    }
  }
}
```

### 5.4 Connection Pooling (Future)

Connection pooling is planned for future releases to support:
- Higher concurrency limits
- Connection reuse across concurrent requests
- Better resource management under load

Current behavior uses per-operation connections with automatic cleanup.

---

## 6. Gateway Configuration

### 6.1 Port Settings

```json
{
  "gateway": {
    "port": 18789,
    "bind": "lan",
    "customBindHost": "192.168.1.100"
  }
}
```

Bind modes:
- `auto` - Loopback if available, else all interfaces
- `lan` - All interfaces (0.0.0.0)
- `loopback` - Local only (127.0.0.1)
- `tailnet` - Tailscale IP if available
- `custom` - User-specified IP

### 6.2 Launchd Service (macOS)

Create `~/Library/LaunchAgents/com.antfarm.gateway.plist`:

```xml
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" 
  "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
    <key>Label</key>
    <string>com.antfarm.gateway</string>
    <key>ProgramArguments</key>
    <array>
        <string>/usr/bin/node</string>
        <string>/usr/lib/node_modules/openclaw/dist/index.js</string>
        <string>gateway</string>
        <string>--port</string>
        <string>18791</string>
    </array>
    <key>RunAtLoad</key>
    <true/>
    <key>KeepAlive</key>
    <true/>
    <key>StandardOutPath</key>
    <string>~/.openclaw/logs/gateway.log</string>
    <key>StandardErrorPath</key>
    <string>~/.openclaw/logs/gateway.error.log</string>
    <key>EnvironmentVariables</key>
    <dict>
        <key>HOME</key>
        <string>/Users/username</string>
        <key>OPENCLAW_GATEWAY_PORT</key>
        <string>18791</string>
    </dict>
</dict>
</plist>
```

Load and start:
```bash
launchctl load ~/Library/LaunchAgents/com.antfarm.gateway.plist
launchctl start com.antfarm.gateway
```

### 6.3 Systemd Service (Linux)

Create `/etc/systemd/system/openclaw-gateway.service`:

```ini
[Unit]
Description=OpenClaw Gateway
After=network-online.target
Wants=network-online.target

[Service]
Type=simple
ExecStart=/usr/bin/node /usr/lib/node_modules/openclaw/dist/index.js gateway --port 18791
Restart=always
RestartSec=5
User=%h
Environment=HOME=%h
Environment=OPENCLAW_GATEWAY_PORT=18791

[Install]
WantedBy=multi-user.target
```

Enable and start:
```bash
sudo systemctl enable openclaw-gateway
sudo systemctl start openclaw-gateway
```

### 6.4 Log Locations

Default log paths:
- **Gateway logs:** `~/.openclaw/logs/gateway.log`
- **Error logs:** `~/.openclaw/logs/gateway.error.log`
- **Cron run logs:** `~/.openclaw/cron/runs/<job-id>.jsonl`
- **Session transcripts:** `~/.openclaw/agents/<agent>/sessions/`

Log rotation:
- Gateway logs: 7 days retention, 100MB max size
- Cron run logs: 2MB max, 2000 lines kept
- Session transcripts: 24h default retention (configurable via `cron.sessionRetention`)

### 6.5 Control UI Configuration

```json
{
  "gateway": {
    "controlUi": {
      "enabled": true,
      "basePath": "/openclaw",
      "allowedOrigins": ["https://app.example.com"],
      "allowInsecureAuth": false,
      "dangerouslyDisableDeviceAuth": false
    }
  }
}
```

### 6.6 Authentication Modes

```json
{
  "gateway": {
    "auth": {
      "mode": "token",
      "token": "your-secure-token",
      "rateLimit": {
        "maxAttempts": 10,
        "windowMs": 60000,
        "lockoutMs": 300000,
        "exemptLoopback": true
      }
    }
  }
}
```

Auth modes:
- `none` - No authentication (development only)
- `token` - Bearer token authentication
- `password` - Password-based auth
- `trusted-proxy` - Trust upstream proxy headers

---

## 7. Configuration Files

### 7.1 Main Config File

Location: `~/.openclaw/openclaw.json`

```json
{
  "$schema": "https://openclaw.ai/schemas/config.json",
  "meta": {
    "lastTouchedVersion": "2026.2.9",
    "lastTouchedAt": "2026-03-15T10:30:00Z"
  },
  "agents": {
    "defaults": {
      "model": {
        "primary": "anthropic/claude-sonnet-4-6"
      },
      "maxConcurrent": 4,
      "timeoutSeconds": 300,
      "heartbeat": {
        "every": "30m",
        "lightContext": true
      }
    }
  },
  "gateway": {
    "port": 18791,
    "mode": "local",
    "bind": "lan"
  },
  "cron": {
    "enabled": true,
    "store": "~/.openclaw/cron/jobs.json",
    "maxConcurrentRuns": 1,
    "sessionRetention": "24h",
    "runLog": {
      "maxBytes": "2mb",
      "keepLines": 2000
    }
  },
  "logging": {
    "level": "info",
    "redactSensitive": "tools"
  }
}
```

### 7.2 Environment Variables

| Variable | Description | Example |
|----------|-------------|---------|
| `OPENCLAW_GATEWAY_PORT` | Override gateway port | `18791` |
| `OPENCLAW_SKIP_CRON` | Disable cron scheduler | `1` |
| `ANTHROPIC_API_KEY` | Anthropic API key | `sk-ant-...` |
| `OPENAI_API_KEY` | OpenAI API key | `sk-...` |
| `HOME` | Home directory (affects config path) | `/Users/username` |

### 7.3 CLI Config Overrides

```bash
# Override config via CLI
openclaw gateway --port 18791 --bind lan

# Environment-based provider key
export ANTHROPIC_API_KEY=sk-ant-api03-...
```

---

## 8. Real-World Examples

### 8.1 Development Environment

```json
{
  "agents": {
    "defaults": {
      "model": {
        "primary": "anthropic/claude-sonnet-4-6"
      },
      "heartbeat": {
        "every": "1h",
        "isolatedSession": true
      }
    }
  },
  "gateway": {
    "port": 18789,
    "bind": "loopback",
    "auth": {
      "mode": "none"
    }
  }
}
```

### 8.2 Production Multi-Agent Setup

```json
{
  "agents": {
    "defaults": {
      "model": {
        "primary": "anthropic/claude-opus-4-6",
        "fallbacks": ["openai/gpt-5.4"]
      },
      "maxConcurrent": 8,
      "subagents": {
        "maxConcurrent": 16,
        "maxSpawnDepth": 3
      }
    },
    "list": [
      {
        "id": "oncall",
        "name": "On-Call Responder",
        "model": { "primary": "anthropic/claude-opus-4-6" },
        "heartbeat": {
          "every": "5m",
          "prompt": "Check PagerDuty and alert channels for incidents"
        }
      },
      {
        "id": "reviewer",
        "name": "PR Reviewer",
        "model": { "primary": "anthropic/claude-sonnet-4-6" },
        "skills": ["github", "git"]
      }
    ]
  },
  "bindings": [
    {
      "type": "route",
      "agentId": "oncall",
      "match": {
        "channel": "slack",
        "guildId": "T123456"
      }
    }
  ]
}
```

### 8.3 Cron-Heavy Monitoring Setup

```json
{
  "cron": {
    "enabled": true,
    "maxConcurrentRuns": 3,
    "sessionRetention": "12h",
    "runLog": {
      "maxBytes": "5mb",
      "keepLines": 3000
    },
    "retry": {
      "maxAttempts": 3,
      "backoffMs": [30000, 60000, 300000]
    }
  },
  "agents": {
    "defaults": {
      "heartbeat": {
        "isolatedSession": true,
        "lightContext": true
      }
    }
  }
}
```

---

*Last updated: 2026-03-15*
