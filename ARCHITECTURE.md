# Antfarm Architecture

This document provides a comprehensive overview of the Antfarm multi-agent workflow orchestration system.

---

## 1. System Overview

### What is Antfarm?

**Antfarm** is a multi-agent workflow orchestration system that enables teams of specialized AI agents to collaborate on complex tasks. Built on top of [OpenClaw](https://docs.openclaw.ai), Antfarm provides deterministic, repeatable workflows where multiple agents work together in a structured pipeline.

Unlike ad-hoc agent interactions, Antfarm provides:
- **Deterministic workflows** — Same workflow, same steps, same order
- **Agent verification** — Agents verify each other's work; developers don't mark their own homework
- **Fresh context per step** — Each agent gets a clean session via the Ralph loop pattern
- **Automatic retry and escalation** — Failed steps retry automatically, escalating to humans only when retries exhaust

### Core Concepts

#### Workflows
A workflow is a YAML-defined pipeline consisting of agents and steps. Workflows are declarative specifications of how a complex task should be decomposed and executed by multiple agents.

**Example workflows:**
- `feature-dev`: plan → setup → implement → verify → test → PR → review (7 agents)
- `bug-fix`: triage → investigate → setup → fix → verify → PR (6 agents)
- `security-audit`: scan → prioritize → setup → fix → verify → test → PR (7 agents)

#### Runs
A run is an instance of a workflow executing a specific task. When you run `antfarm workflow run bug-fix "Fix login error"`, Antfarm creates a new run with:
- A unique run ID (UUID)
- The task description
- Initial context (empty or seeded)
- Status: `running`, `completed`, `failed`, or `cancelled`

#### Steps
Steps are the individual units of work within a workflow. Each step:
- Is assigned to a specific agent
- Has an input template with variable substitution (e.g., `{{task}}`, `{{repo}}`)
- Expects a specific output pattern (e.g., `STATUS: done`)
- Has retry logic and failure handling

**Step Types:**
- `single`: One-shot execution (default)
- `loop`: Iterates over stories with optional verification between iterations

#### Stories
Stories are subtasks created during workflow execution, typically by a planner agent. They enable parallelization and tracking of complex multi-part tasks. Each story has:
- Unique ID and title
- Description and acceptance criteria
- Status: `pending`, `running`, `done`, or `failed`
- Individual retry tracking

#### Agents
Agents are OpenClaw subagents provisioned specifically for workflow steps. Each agent:
- Has a defined role (e.g., `planner`, `developer`, `verifier`)
- Gets a dedicated workspace with persona files (AGENTS.md, SOUL.md, IDENTITY.md)
- Polls for work via cron jobs
- Claims steps, executes them, and reports results

---

## 2. Component Architecture

### High-Level System Components

```mermaid
graph TB
    subgraph "User Layer"
        CLI[Antfarm CLI]
        DASH[Dashboard<br/>Port 3333]
    end
    
    subgraph "Orchestration Layer"
        CRON[Cron Scheduler<br/>~/.openclaw/cron/jobs.json]
        GATE[OpenClaw Gateway]
        MEDIC[Medic Watchdog<br/>Health Checks]
    end
    
    subgraph "Agent Layer"
        AGENT1[Agent: planner]
        AGENT2[Agent: developer]
        AGENT3[Agent: verifier]
        AGENT4[Agent: pr]
        AGENTN[...]
    end
    
    subgraph "Data Layer"
        DB[(SQLite<br/>~/.openclaw/antfarm/antfarm.db)]
        EVENTS[events.jsonl]
        WF[Workflow Definitions<br/>~/.openclaw/antfarm/workflows/]
    end
    
    CLI --> DB
    CLI --> CRON
    DASH --> DB
    
    CRON --> AGENT1
    CRON --> AGENT2
    CRON --> AGENT3
    CRON --> AGENT4
    CRON --> AGENTN
    
    AGENT1 --> GATE
    AGENT2 --> GATE
    AGENT3 --> GATE
    AGENT4 --> GATE
    
    AGENT1 --> DB
    AGENT2 --> DB
    AGENT3 --> DB
    AGENT4 --> DB
    
    MEDIC --> DB
    MEDIC --> CRON
    
    DB --> EVENTS
```

### Workflow Execution Flow

```mermaid
sequenceDiagram
    participant U as User
    participant CLI as Antfarm CLI
    participant DB as SQLite
    participant CRON as Cron Job
    participant AG as Agent Session
    participant GATE as OpenClaw Gateway
    participant OC as OpenClaw Agent

    U->>CLI: antfarm workflow run bug-fix "Task"
    CLI->>DB: Create run record
    CLI->>DB: Create step records
    CLI->>DB: Create agent crons
    CLI->>U: Run ID returned
    
    loop Every 5 minutes
        CRON->>AG: Wake agent
        AG->>CLI: antfarm step peek
        CLI->>DB: Check pending steps
        CLI-->>AG: HAS_WORK / NO_WORK
        
        alt HAS_WORK
            AG->>CLI: antfarm step claim
            CLI->>DB: Mark step running
            CLI-->>AG: Resolved input
            AG->>OC: Execute task
            OC->>GATE: LLM calls
            OC-->>AG: Result
            AG->>CLI: antfarm step complete
            CLI->>DB: Update step status
            CLI->>DB: Advance pipeline
        end
    end
    
    CLI->>DB: Mark run completed
```

### Agent Lifecycle

```mermaid
stateDiagram-v2
    [*] --> Idle: Agent provisioned
    
    Idle --> Polling: Cron triggers
    Polling --> Checking: antfarm step peek
    Checking --> Idle: NO_WORK
    Checking --> Claiming: HAS_WORK
    
    Claiming --> Running: antfarm step claim<br/>returns input
    Claiming --> Idle: Claim failed
    
    Running --> Executing: Agent executes task
    Executing --> Completing: Task done
    Executing --> Failing: Task failed
    
    Completing --> Idle: antfarm step complete
    Failing --> Retrying: Retry count < max
    Failing --> Failed: Retries exhausted
    
    Retrying --> Running: Reset to pending
    
    Failed --> [*]: Escalate to human
    Completing --> [*]: All steps done
```

### Database Schema Relationships

```mermaid
erDiagram
    RUNS ||--o{ STEPS : contains
    RUNS ||--o{ STORIES : contains
    RUNS {
        string id PK
        string workflow_id
        string task
        string status
        string context
        string notify_url
        int run_number
        datetime created_at
        datetime updated_at
    }
    
    STEPS {
        string id PK
        string run_id FK
        string step_id
        string agent_id
        int step_index
        string input_template
        string expects
        string status
        string output
        int retry_count
        int max_retries
        string type
        string loop_config
        string current_story_id
        int abandoned_count
        datetime created_at
        datetime updated_at
    }
    
    STORIES {
        string id PK
        string run_id FK
        int story_index
        string story_id
        string title
        string description
        string acceptance_criteria
        string status
        string output
        int retry_count
        int max_retries
        datetime created_at
        datetime updated_at
    }
    
    MEDIC_CHECKS {
        string id PK
        datetime checked_at
        int issues_found
        int actions_taken
        string summary
        string details
    }
```

---

## 3. Data Flow

### How a Workflow Run Progresses

1. **Initialization**
   ```
   User runs: antfarm workflow run <workflow> "<task>"
   
   → CLI creates run record in SQLite
   → CLI creates step records for each workflow step
   → CLI creates/ensures agent crons exist
   → First step marked as 'pending', others as 'waiting'
   ```

2. **Step Claiming**
   ```
   Cron wakes agent every 5 minutes
   
   → Agent calls: antfarm step peek <agent-id>
   → System checks for pending steps assigned to this agent
   → Returns: "HAS_WORK" or "NO_WORK"
   
   If HAS_WORK:
   → Agent calls: antfarm step claim <agent-id>
   → System marks step as 'running'
   → System resolves template variables ({{task}}, {{repo}}, etc.)
   → Returns: JSON with stepId, runId, resolvedInput
   ```

3. **Step Execution**
   ```
   Agent receives input and executes task
   
   → Agent performs work (code analysis, implementation, etc.)
   → Agent captures output in KEY: value format
   → Agent calls: antfarm step complete <step-id>
   → System parses KEY: value output
   → System merges values into run context
   → System checks for STORIES_JSON and creates stories
   ```

4. **Pipeline Advancement**
   ```
   After step completion:
   
   → System marks step as 'done'
   → System finds next 'waiting' step
   → Next step marked as 'pending'
   → Agent cron will pick it up on next poll
   
   If no more steps:
   → Run marked as 'completed'
   → Agent crons torn down (if no other active runs)
   ```

### Step Claiming Mechanism

The claiming mechanism ensures atomic work distribution:

```mermaid
flowchart TD
    A[Agent calls<br/>antfarm step claim] --> B{Cleanup abandoned steps<br/>throttled: 5 min}
    
    B --> C[Query for pending step<br/>for this agent]
    
    C --> D{Step found?}
    D -->|No| E[Return: NO_WORK]
    D -->|Yes| F{Run status<br/>is 'failed'?}
    
    F -->|Yes| E
    F -->|No| G{Step type?}
    
    G -->|single| H[Mark step 'running']
    G -->|loop| I{Stories exist?}
    
    I -->|No| J[Fail step & run]
    I -->|Yes| K{Pending story?}
    
    K -->|No| L{Failed story?}
    L -->|Yes| M[Fail step & run]
    L -->|No| N[Mark step 'done'<br/>Advance pipeline]
    
    K -->|Yes| O[Claim story<br/>Mark 'running']
    O --> P[Inject story context<br/>into template]
    
    H --> Q[Resolve template<br/>variables]
    P --> Q
    
    Q --> R{Missing keys?}
    R -->|Yes| S[Fail step]
    R -->|No| T[Return: stepId,<br/>runId, resolvedInput]
```

### Story Processing in Loop Steps

Loop steps enable iterative processing of subtasks:

```mermaid
sequenceDiagram
    participant DB as Database
    participant LOOP as Loop Step
    participant STORY as Story Record
    participant VERIFY as Verify Step
    
    Note over DB,VERIFY: Loop Step Configuration
    Note over DB,VERIFY: over: stories<br/>completion: all_done<br/>verifyEach: true<br/>verifyStep: verify
    
    LOOP->>DB: Claim next pending story
    DB-->>LOOP: Story data
    LOOP->>STORY: Mark 'running'
    LOOP->>LOOP: Execute work
    LOOP->>DB: antfarm step complete
    
    alt verify_each enabled
        DB->>STORY: Mark 'done'
        DB->>VERIFY: Mark 'pending'
        VERIFY->>VERIFY: Verify story
        VERIFY->>DB: antfarm step complete
        
        alt Verification passed
            DB->>VERIFY: Mark 'waiting'
            DB->>LOOP: More stories?
        else Verification failed
            DB->>STORY: Mark 'pending'
            DB->>STORY: Increment retry
            DB->>LOOP: Mark 'pending'
        end
    else no verify_each
        DB->>STORY: Mark 'done'
        DB->>LOOP: Check more stories
    end
    
    LOOP->>DB: If no more stories,<br/>mark loop 'done'
```

---

## 4. Key Files Locations

### Database
```
~/.openclaw/antfarm/antfarm.db
```
Main SQLite database containing:
- `runs` — Workflow run records
- `steps` — Individual step states
- `stories` — Subtask records for loop steps
- `medic_checks` — Health check history

### Cron Configuration
```
~/.openclaw/cron/jobs.json
```
OpenClaw cron jobs configuration. Each agent gets a cron job that:
- Runs every 5 minutes (configurable)
- Wakes the agent with a specific message
- Contains the full execution protocol in the payload

### Workflow Definitions
```
~/.openclaw/antfarm/workflows/
├── bug-fix/
│   ├── workflow.yml      # Main workflow definition
│   ├── metadata.json     # Workflow metadata
│   └── agents/           # Agent workspace templates
├── feature-dev/
│   └── ...
└── security-audit/
    └── ...
```

### Agent Workspaces
```
~/.openclaw/agents/
├── bug-fix_triager/
│   ├── agent/
│   │   ├── auth.json
│   │   └── models.json
│   └── sessions/
├── bug-fix_fixer/
└── ...
```

### Antfarm Installation
```
~/.openclaw/workspace/antfarm/
├── dist/                 # Compiled CLI
├── src/                  # Source code
├── workflows/            # User-defined workflows
└── README.md
```

### Event Logs
```
~/.openclaw/antfarm/events.jsonl
```
Append-only event log for dashboard and debugging.

---

## 5. Technology Stack

| Component | Technology | Notes |
|-----------|-----------|-------|
| **Runtime** | Node.js >= 22 | Required for native `node:sqlite` support |
| **Language** | TypeScript | Compiled to ESM |
| **Database** | SQLite (node:sqlite) | Native Node.js module, WAL mode enabled |
| **Scheduling** | OpenClaw Cron | Agent polling via cron jobs |
| **LLM Integration** | OpenClaw Gateway | Via agent sessions |
| **CLI Framework** | Native Node.js | No external CLI framework |
| **Process Management** | PID files | Dashboard daemon control |

### Key Dependencies

**Runtime (zero external deps for core):**
- `node:sqlite` — Native SQLite bindings (Node 22+)
- `node:fs`, `node:path`, `node:os` — File system operations
- `node:crypto` — UUID generation
- `node:child_process` — Git operations

**Build/Dev:**
- TypeScript 5.x
- Native ESM output

### Architecture Principles

1. **Minimal Dependencies** — Only Node.js built-ins for runtime
2. **SQLite for State** — Single-file database, WAL mode for concurrency
3. **Cron-Based Polling** — No persistent connections or WebSockets
4. **Fresh Sessions** — Each agent gets clean context (Ralph loop pattern)
5. **Deterministic Flow** — YAML-defined workflows, no agent improvisation
6. **Observable** — Event log + dashboard for visibility

---

## 6. Security Considerations

- **Curated Workflows Only** — Antfarm only installs from official snarktank/antfarm repo
- **Reviewed for Prompt Injection** — All workflows reviewed before merging
- **Plain YAML/Markdown** — Workflow definitions are human-readable
- **Local Execution** — All agents run on your machine via OpenClaw
- **No External Services** — No cloud dependencies, no data leaves your system

---

## 7. Scaling Considerations

Antfarm is designed for personal/small-team use:

- **Database** — SQLite handles typical workloads (thousands of runs)
- **Concurrent Runs** — Limited by OpenClaw agent slots and cron frequency
- **Cron Frequency** — 5-minute default balances responsiveness vs. API usage
- **Cleanup** — Automatic abandonment detection and retry

For larger scale, consider:
- Sharding by workflow type
- External queue systems (would require architecture changes)
- Distributed OpenClaw gateway

---

*Last updated: 2026-03-16*
