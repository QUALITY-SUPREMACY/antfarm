# Antfarm Documentation

[![Version](https://img.shields.io/badge/version-0.5.1-blue.svg)](./MODIFICATIONS.md)
[![Status](https://img.shields.io/badge/status-operational-success.svg)](./OPERATIONS.md)
[![License](https://img.shields.io/badge/license-Apache%202.0-green.svg)](https://www.apache.org/licenses/LICENSE-2.0)

> **Multi-agent workflow orchestration for deterministic, collaborative AI teams.**

---

## Table of Contents

- [What is Antfarm?](#what-is-antfarm)
- [Quick Deploy](#quick-deploy)
- [Key Features](#key-features)
- [Quick Links](#quick-links)
- [Key Differences from Upstream](#key-differences-from-upstream)
- [System Status](#system-status)
- [Directory Structure](#directory-structure)
- [Contributing](#contributing)
- [License](#license)

---

## What is Antfarm?

**Antfarm** is a powerful multi-agent workflow orchestration system that enables teams of specialized AI agents to collaborate on complex software engineering tasks. Built on top of [OpenClaw](https://docs.openclaw.ai), Antfarm transforms chaotic ad-hoc agent interactions into deterministic, repeatable workflows where multiple agents work together in structured pipelines.

### Multi-Agent Workflow Orchestration

Antfarm revolutionizes how AI agents work together by introducing:

- **🎯 Deterministic Workflows** — Same workflow, same steps, same order, every time. No surprises, no drift.
- **✅ Agent Verification** — Agents verify each other's work; developers don't mark their own homework. Quality is built-in.
- **🔄 Fresh Context Per Step** — Each agent gets a clean session via the Ralph loop pattern, preventing context pollution and hallucination accumulation.
- **⚡ Automatic Retry & Escalation** — Failed steps retry automatically with intelligent backoff, escalating to humans only when retries are exhausted.
- **📊 Real-Time Observability** — Monitor runs, track agent performance, and audit every decision through comprehensive logging.

### Key Features and Benefits

| Feature | Benefit |
|---------|---------|
| **YAML-Defined Workflows** | Declarative, version-controlled workflows that are easy to understand and modify |
| **Specialized Agent Teams** | Each agent has a specific role: planner, implementer, verifier, tester, reviewer |
| **Parallel Story Execution** | Complex tasks are decomposed into parallelizable stories for efficiency |
| **Multi-Provider LLM Support** | Seamlessly switch between Minimax, Kimi, and OpenAI models |
| **Smart Cron Scheduling** | Reliable scheduled workflows with drift compensation and conflict detection |
| **Human-in-the-Loop** | Graceful escalation when automation reaches its limits |
| **Rich CLI Interface** | Intuitive command-line interface for workflow management and monitoring |

---

## Quick Deploy

### Fresh Install
```bash
curl -fsSL https://raw.githubusercontent.com/QUALITY-SUPREMACY/antfarm-docs/main/deployment/install.sh | bash
```

### From Snapshot (with pre-configured workflows)
```bash
# Download and extract snapshot
curl -fsSL -o snapshot.tar.gz https://github.com/QUALITY-SUPREMACY/antfarm-docs/releases/download/v1.0.0/snapshot.tar.gz
tar xzf snapshot.tar.gz
cd deployment && ./install-local.sh
```

### Prerequisites
- Node.js >= 22
- pnpm or npm
- macOS (launchd) or Linux (systemd)

### Post-Install
1. Edit `~/.openclaw/.env` with your API keys
2. Edit `~/.openclaw/openclaw.json` with your settings  
3. Run `openclaw onboard`
4. Start with `openclaw start`

---

## Quick Links

Jump directly to the documentation you need:

| Document | Description | Purpose |
|----------|-------------|---------|
| **[SKILL.md](./SKILL.md)** | Kimi Skill for Operations | Complete skill definition for using Antfarm within Kimi Code CLI |
| **[ARCHITECTURE.md](./ARCHITECTURE.md)** | System Design & Architecture | Deep dive into how Antfarm works: workflows, runs, steps, and the Ralph loop |
| **[CONFIGURATION.md](./CONFIGURATION.md)** | Setup & Configuration Guide | Environment setup, credentials, workflow definitions, and customization |
| **[OPERATIONS.md](./OPERATIONS.md)** | Day-to-Day Operations | Running workflows, monitoring status, cron management, and maintenance |
| **[TROUBLESHOOTING.md](./TROUBLESHOOTING.md)** | Problem Solving Guide | Common issues, error resolution, debugging techniques, and diagnostics |
| **[MODIFICATIONS.md](./MODIFICATIONS.md)** | Our Custom Changes | Documented modifications made to the upstream OpenClaw codebase |
| **[ROADMAP.md](./ROADMAP.md)** | Future Plans & Roadmap | Upcoming features, known issues backlog, and improvement opportunities |
| **[deployment/](./deployment/)** | Deployment Scripts | Quick install and snapshot-based deployment automation |

---

## Key Differences from Upstream

This is a customized fork of OpenClaw with several enhancements tailored for our specific needs:

### 🔌 Multi-Provider LLM Support

| Provider | Status | Configuration |
|----------|--------|---------------|
| **Minimax** | ✅ Primary | `MINIMAX_API_KEY` — Default for most operations |
| **Kimi** | ✅ Supported | `KIMI_API_KEY` — Fallback and specialized tasks |
| **OpenAI** | ⚡ Optional | `OPENAI_API_KEY` — Available when needed |

Unlike the upstream OpenClaw (which is OpenAI-only), our fork supports multiple LLM providers with intelligent routing and fallback capabilities.

### ⏰ Better Cron Handling

Our enhanced cron system addresses critical upstream limitations:

- **Drift Compensation** — Automatically adjusts for scheduling drift; no more "ghost runs" at unexpected times
- **Conflict Detection** — Prevents overlapping workflow executions that can corrupt state
- **Recovery Mode** — Intelligent handling of missed schedules after downtime
- **Audit Trail** — Complete history of scheduled runs with timestamps and outcomes

See [TROUBLESHOOTING.md](./TROUBLESHOOTING.md#cron-timestamp-drift) for detailed analysis of cron improvements.

### 🛠️ Additional Enhancements

- **Enhanced Error Reporting** — More detailed error context for faster debugging
- **Improved State Management** — Better handling of concurrent runs and state transitions
- **Custom Workflow Templates** — Pre-configured workflows for common development tasks

---

## System Status

### Current Operational Status

| Component | Status | Notes |
|-----------|--------|-------|
| **Core Workflows** | 🟢 Operational | All primary workflows functional |
| **LLM Providers** | 🟢 Operational | Minimax primary, Kimi fallback active |
| **Cron Scheduler** | 🟢 Operational | Drift compensation enabled |
| **CLI Interface** | 🟢 Operational | All commands responding |
| **State Persistence** | 🟢 Operational | Database connections stable |

### Known Issues Summary

| Issue | Severity | Status | Reference |
|-------|----------|--------|-----------|
| Cron drift on system sleep | Medium | ✅ Mitigated | [TROUBLESHOOTING.md#cron-timestamp-drift](./TROUBLESHOOTING.md#cron-timestamp-drift) |
| Large workflow state bloat | Low | 📋 Planned | [ROADMAP.md](./ROADMAP.md) |
| Agent context window limits | Medium | 📋 Planned | [ROADMAP.md](./ROADMAP.md) |

### Quick Health Check

```bash
# Verify system status
antfarm status

# Check recent runs
antfarm runs list --limit 5

# Validate cron schedules
antfarm cron list
```

**Last Updated:** 2026-03-16

---

## Directory Structure

```
~/antfarm-docs/
├── README.md                    # This file — documentation entry point
├── SKILL.md                     # Kimi skill definitions and operations
├── ARCHITECTURE.md              # System architecture and design patterns
├── CONFIGURATION.md             # Setup guide and configuration reference
├── OPERATIONS.md                # Day-to-day operations and runbooks
├── TROUBLESHOOTING.md           # Problem solving and debugging guide
├── MODIFICATIONS.md             # Custom changes from upstream OpenClaw
├── ROADMAP.md                   # Future plans and known issues backlog
└── BACKUPS/                     # Analysis reports and backup artifacts
    ├── CRON-TIMESTAMP-DRIFT-ANALYSIS.txt
    ├── PATCH-NOTES-v0.5.1.txt
    ├── PHASE3-DANGEROUS-FIXES-ANALYSIS.txt
    ├── REPORT-GHOST-RUNS-ANALYSIS-*.txt
    └── SYSTEM-STATUS-COMPLETE.txt
```

---

## Contributing

We welcome contributions to the Antfarm documentation! Here's how you can help:

### 📝 Documentation Improvements

1. **Fix Typos & Clarity** — Found an error or unclear explanation? Submit a fix!
2. **Add Examples** — Real-world examples make documentation come alive
3. **Update Outdated Info** — Help keep everything current

### 🐛 Reporting Issues

When you find documentation issues:

1. Check if it's already documented in [TROUBLESHOOTING.md](./TROUBLESHOOTING.md)
2. If not, add it following the existing format
3. Include: symptoms, root cause (if known), and resolution steps

### 🔄 Contribution Workflow

```bash
# Documentation follows the same workflow as code
antfarm workflow run feature-dev "Update CONFIGURATION.md with new provider setup"
```

### 📋 Style Guide

- Use clear, concise language
- Include code examples where helpful
- Cross-reference related documents
- Keep the professional but welcoming tone

---

## License

This documentation and the Antfarm system are provided under the **Apache License 2.0**.

```
Copyright 2026 Antfarm Contributors

Licensed under the Apache License, Version 2.0 (the "License");
you may not use this file except in compliance with the License.
You may obtain a copy of the License at

    http://www.apache.org/licenses/LICENSE-2.0

Unless required by applicable law or agreed to in writing, software
distributed under the License is distributed on an "AS IS" BASIS,
WITHOUT WARRANTIES OR CONDITIONS OF ANY KIND, either express or implied.
See the License for the specific language governing permissions and
limitations under the License.
```

The Antfarm project is a derivative work based on [OpenClaw](https://docs.openclaw.ai), with substantial modifications documented in [MODIFICATIONS.md](./MODIFICATIONS.md).

---

<p align="center">
  <em>Built with ❤️ for teams who believe AI agents should work together, not alone.</em>
</p>

<p align="center">
  <a href="./SKILL.md">Get Started</a> •
  <a href="./ARCHITECTURE.md">Architecture</a> •
  <a href="./OPERATIONS.md">Operations</a> •
  <a href="./TROUBLESHOOTING.md">Help</a>
</p>
