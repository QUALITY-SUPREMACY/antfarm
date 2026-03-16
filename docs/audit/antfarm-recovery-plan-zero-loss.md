# 🛡️ ZERO-LOSS RECOVERY PLAN
## Главный принцип: НИКОГДА не терять прогресс

---

## 🚨 ЗАПРЕЩЕНО (НАВСЕГДА)

```sql
-- ❌ НЕЛЬЗЯ - удаляет прогресс!
DELETE FROM runs WHERE ...
DELETE FROM steps WHERE ...
DELETE FROM stories WHERE ...

-- ❌ НЕЛЬЗЯ - сбрасывает достигнутое!
UPDATE runs SET status='failed' WHERE status='running'
UPDATE steps SET status='failed' WHERE ...
UPDATE stories SET status='pending' WHERE status='done'
```

---

## ✅ РАЗРЕШЕНО (Восстановление)

### 1. Увеличение таймаута (Безопасно)
```yaml
# workflow.yml - только это меняем!
polling:
  timeoutSeconds: 3600  # 60 минут вместо 120
```

### 2. Восстановление Ghost Steps (Без потери данных)
```sql
-- Ghost step - вернуть в очередь, НЕ сбрасывать!
UPDATE steps 
SET status = 'pending',  -- вернуть в очередь
    abandoned_count = abandoned_count + 1,
    updated_at = datetime('now'),
    output = output || '\n[GHOST RECOVERY] Step returned to queue at ' || datetime('now')
WHERE id = 'ffe27b47-3848-47b5-8b00-d69da1eb2ad6'
  AND status = 'running' 
  AND type = 'loop' 
  AND current_story_id IS NULL;

-- Соответствующий story тоже вернуть в pending
UPDATE stories 
SET status = 'pending',
    output = output || '\n[RECOVERY] Story returned to queue'
WHERE id = (
    SELECT current_story_id FROM steps 
    WHERE id = 'ffe27b47-3848-47b5-8b00-d69da1eb2ad6'
)
AND status = 'running';
```

### 3. Восстановление Zombie Runs (Без потери данных)
```sql
-- Zombie run - активировать заново, НЕ удалять!
UPDATE runs 
SET status = 'running',  -- оставить running
    detail = COALESCE(detail, '') || '\n[ZOMBIE RECOVERY] Reactivated at ' || datetime('now'),
    updated_at = datetime('now')
WHERE status = 'running' 
  AND id IN (
    -- Найти runs без активных шагов
    SELECT r.id FROM runs r
    LEFT JOIN steps s ON r.id = s.run_id AND s.status IN ('running', 'pending')
    WHERE r.status = 'running'
    GROUP BY r.id
    HAVING COUNT(s.id) = 0
  );

-- Активировать первый waiting step
UPDATE steps 
SET status = 'pending'
WHERE run_id IN (
    SELECT id FROM runs 
    WHERE detail LIKE '%[ZOMBIE RECOVERY]%'
)
AND step_index = (
    SELECT MIN(step_index) 
    FROM steps s2 
    WHERE s2.run_id = steps.run_id 
    AND s2.status = 'waiting'
);
```

---

## 🏗️ АРХИТЕКТУРНЫЙ STEP (Сохранение прогресса)

### Концепция
Каждые N минут или после каждого story - принудительный checkpoint:

```yaml
# workflow.yml
steps:
  - id: plan
    max_retries: 3
    checkpoint:
      every_minutes: 10
      save_context: true
      
  - id: implement
    type: loop
    max_retries: 10
    checkpoint:
      every_story: true      # После КАЖДОГО story
      save_git_state: true   # git commit --amend с прогрессом
      save_progress_file: true
      
  - id: verify
    type: loop
    max_retries: 3
    checkpoint:
      every_story: true
```

### Реализация Checkpoint
```typescript
// checkpoint.ts
interface Checkpoint {
  run_id: string;
  step_id: string;
  story_id?: string;
  timestamp: string;
  progress_summary: string;
  git_commit?: string;
  files_modified: string[];
}

async function saveCheckpoint(
  runId: string, 
  stepId: string,
  storyId?: string
): Promise<void> {
  const checkpoint: Checkpoint = {
    run_id: runId,
    step_id: stepId,
    story_id: storyId,
    timestamp: new Date().toISOString(),
    progress_summary: await generateProgressSummary(runId),
    git_commit: await getLastCommit(),
    files_modified: await getModifiedFiles()
  };
  
  // Сохранить в БД
  db.prepare(`
    INSERT INTO checkpoints (run_id, step_id, story_id, data, created_at)
    VALUES (?, ?, ?, ?, ?)
  `).run(runId, stepId, storyId, JSON.stringify(checkpoint), checkpoint.timestamp);
  
  // Сохранить в файл (резервная копия)
  await fs.writeFile(
    `checkpoints/${runId}-${stepId}-${Date.now()}.json`,
    JSON.stringify(checkpoint, null, 2)
  );
  
  // Git commit с прогрессом
  await gitCommit(`checkpoint: ${stepId} ${storyId || ''} - ${checkpoint.progress_summary}`);
}

// Автоматический checkpoint каждые 10 минут
setInterval(() => {
  const activeRuns = getActiveRuns();
  for (const run of activeRuns) {
    saveCheckpoint(run.id, run.current_step_id, run.current_story_id);
  }
}, 10 * 60 * 1000);
```

---

## 🔄 ВОССТАНОВЛЕНИЕ ИЗ CHECKPOINT

```typescript
async function resumeFromCheckpoint(runId: string): Promise<void> {
  // Найти последний checkpoint
  const checkpoint = db.prepare(`
    SELECT * FROM checkpoints 
    WHERE run_id = ? 
    ORDER BY created_at DESC 
    LIMIT 1
  `).get(runId);
  
  if (!checkpoint) {
    throw new Error('No checkpoint found for run ' + runId);
  }
  
  const data = JSON.parse(checkpoint.data);
  
  // Восстановить состояние
  await restoreGitState(data.git_commit);
  await restoreFiles(data.files_modified);
  
  // Возобновить с нужного шага
  db.prepare(`
    UPDATE runs 
    SET current_step_id = ?,
        current_story_id = ?,
        status = 'running',
        detail = 'Resumed from checkpoint: ' || ?
    WHERE id = ?
  `).run(data.step_id, data.story_id, checkpoint.created_at, runId);
  
  // Активировать шаг
  db.prepare(`
    UPDATE steps 
    SET status = 'pending',
        output = output || '\n[RESUMED] From checkpoint at ' || ?
    WHERE run_id = ? AND step_id = ?
  `).run(checkpoint.created_at, runId, data.step_id);
}
```

---

## 📝 PROGRESS FILE FORMAT (Надёжное сохранение)

```markdown
# Progress Log
Run: {run_id}
Task: {task}
Started: {timestamp}
Status: {running|checkpoint|completed}

## Current State
- Step: {current_step}
- Story: {current_story_id}
- Last Checkpoint: {timestamp}
- Git Commit: {commit_hash}

## Completed Stories
1. [x] US-001 - {title} (commit: abc123)
2. [x] US-002 - {title} (commit: def456)
3. [ ] US-003 - {title} (IN PROGRESS)
   - Started: {timestamp}
   - Last activity: {timestamp}
   - Files modified: [list]
   - Current blockers: [if any]

## Codebase Patterns (Auto-updated)
...

## Checkpoints
- [2026-03-16T10:00:00Z] Step: implement, Story: US-003 (50% complete)
- [2026-03-16T10:10:00Z] Step: implement, Story: US-003 (75% complete)
- [2026-03-16T10:20:00Z] Step: implement, Story: US-003 (100% complete, awaiting verify)

## Raw Output
---
{agent_output}
---
```

---

## 🎯 EMERGENCY PROCEDURES

### Если агент "завис" более 30 минут:
1. **НЕ** убивать run
2. **НЕ** сбрасывать в failed
3. Создать checkpoint вручную
4. Увеличить timeout
5. Дождаться возобновления

### Если нужно перезапустить систему:
1. Создать checkpoints для всех active runs
2. Сохранить прогресс файлы
3. Перезапустить
4. Auto-resume из checkpoints

### Если БД повреждена:
1. Восстановить из backup
2. Найти последние checkpoints
3. Resume каждого run
4. Проверить consistency

---

## ✅ CHECKLIST: Перед ЛЮБЫМ действием

- [ ] Это действие сохраняет прогресс?
- [ ] Есть ли checkpoint перед действием?
- [ ] Можно ли откатить это действие?
- [ ] Записан ли текущий git commit?
- [ ] Обновлён ли progress file?

---

## 🔥 ГЛАВНОЕ ПРАВИЛО

```
ЛУЧШЕ 100 ЗАВИСШИХ RUNS С ПРОГРЕССОМ,
ЧЕМ 1 УДАЛЁННЫЙ RUN С ПОТЕРЯННОЙ РАБОТОЙ!
```

**Таймауты увеличиваем, прогресс сохраняем, автоматизацию не ломаем!**
