-- ============================================
-- ANTFARM SAFE RECOVERY SCRIPT
-- ZERO-LOSS RECOVERY - 2026-03-16
-- НИКОГДА НЕ УДАЛЯЕТ ДАННЫЕ - только обновляет статусы
-- ============================================

-- ⚠️ ПРОВЕРКА ПЕРЕД ЗАПУСКОМ:
-- 1. Сделать backup БД
-- 2. Убедиться что antfarm-daemon остановлен
-- 3. Запустить в sqlite3

-- ============================================
-- 0. BACKUP (обязательно!)
-- ============================================
-- sqlite3 antfarm.db ".backup 'antfarm-backup-$(date +%Y%m%d-%H%M%S).db'"

-- ============================================
-- 1. ВОССТАНОВЛЕНИЕ FAILED RUNS
-- ============================================

-- 1.1 Переводим failed runs в running
-- Это позволит системе продолжить их обработку
UPDATE runs
SET 
    status = 'running',
    updated_at = datetime('now'),
    detail = COALESCE(detail, '') || ' [RECOVERED at ' || datetime('now') || ']'
WHERE status = 'failed';

-- 1.2 Активируем их failed steps
UPDATE steps
SET 
    status = 'pending',
    retry_count = 0,  -- Сбрасываем для повторных попыток
    updated_at = datetime('now'),
    output = COALESCE(output, '') || '\n[RECOVERY] Step reset to pending at ' || datetime('now')
WHERE status = 'failed'
  AND run_id IN (SELECT id FROM runs WHERE status = 'running');

-- ============================================
-- 2. ВОССТАНОВЛЕНИЕ STUCK STEPS (>24h pending)
-- ============================================

-- 2.1 Находим и активируем застрявшие steps
-- Они pending более 24 часов - возможно cron не подхватывает
UPDATE steps
SET 
    status = 'waiting',  -- waiting = готов к claim
    updated_at = datetime('now'),
    output = COALESCE(output, '') || '\n[RECOVERY] Stuck step (>24h) activated at ' || datetime('now')
WHERE status = 'pending'
  AND updated_at < datetime('now', '-24 hours')
  AND run_id IN (SELECT id FROM runs WHERE status = 'running');

-- ============================================
-- 3. ВОССТАНОВЛЕНИЕ STORIES
-- ============================================

-- 3.1 Активируем pending stories
UPDATE stories
SET 
    status = 'pending',  -- Уже pending, но обновляем timestamp
    updated_at = datetime('now')
WHERE status = 'pending'
  AND run_id IN (SELECT id FROM runs WHERE status = 'running');

-- 3.2 Восстанавливаем failed stories
UPDATE stories
SET 
    status = 'pending',
    retry_count = 0,
    updated_at = datetime('now'),
    output = COALESCE(output, '') || '\n[RECOVERY] Story recovered at ' || datetime('now')
WHERE status = 'failed'
  AND run_id IN (SELECT id FROM runs WHERE status = 'running');

-- ============================================
-- 4. ОЧИСТКА ЗАВИСШИХ CRON JOBS
-- ============================================

-- Сбрасываем runningAtMs для зависших jobs (>40 часов)
-- Это позволит cron снова их запускать
UPDATE cron_jobs
SET 
    runningAtMs = NULL,
    lastStatus = 'ok',
    consecutiveErrors = 0,
    lastError = NULL,
    lastErrorReason = NULL
WHERE runningAtMs < (strftime('%s', 'now') * 1000 - 144000000)  -- 40 часов
   OR (lastStatus = 'error' AND consecutiveErrors > 5);

-- ============================================
-- 5. СТАТИСТИКА ПОСЛЕ ВОССТАНОВЛЕНИЯ
-- ============================================

SELECT '=== RECOVERY COMPLETE ===' as status;

SELECT 'RUNS STATUS:' as info;
SELECT status, COUNT(*) as count FROM runs GROUP BY status;

SELECT 'STEPS STATUS:' as info;
SELECT status, COUNT(*) as count FROM steps GROUP BY status;

SELECT 'STORIES STATUS:' as info;
SELECT status, COUNT(*) as count FROM stories GROUP BY status;

SELECT 'RUNNING RUNS PROGRESS:' as info;
SELECT 
    r.id as run_id,
    r.run_number,
    COUNT(s.id) as total_steps,
    SUM(CASE WHEN s.status = 'done' THEN 1 ELSE 0 END) as done,
    SUM(CASE WHEN s.status = 'pending' THEN 1 ELSE 0 END) as pending,
    SUM(CASE WHEN s.status = 'running' THEN 1 ELSE 0 END) as running
FROM runs r
LEFT JOIN steps s ON s.run_id = r.id
WHERE r.status = 'running'
GROUP BY r.id
ORDER BY r.run_number;

-- ============================================
-- КОНЕЦ СКРИПТА
-- ============================================
