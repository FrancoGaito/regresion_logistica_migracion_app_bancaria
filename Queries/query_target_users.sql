WITH months AS (
    -- Generamos los month_start desde 2024-06-01 hasta 2025-06-01 (inclusive)
    SELECT
        CAST(month_start AS DATE) AS month_start
    FROM UNNEST(
        SEQUENCE(
            DATE '2024-06-01',
            DATE '2025-06-01',
            INTERVAL '1' MONTH
        )
    ) AS t(month_start)
),

-- 1) Ventana histórica: 60 días ANTES del month_start
historic_payments AS (
    SELECT
        m.month_start,
        p.user_id,
        CASE 
            WHEN lower(coalesce(p.binary_source, '')) = 'app bancaria' THEN 1
            ELSE 0
        END AS is_app_bancaria
    FROM mart_data_platform.fact_payments p
    JOIN months m
        ON p.operation_date >= m.month_start - INTERVAL '60' DAY
       AND p.operation_date <  m.month_start
    -- Opcional: sólo pagos aprobados
    -- AND p.status = 'APPROVED'
),

historic_agg AS (
    SELECT
        month_start,
        user_id,
        COUNT(*) AS total_past_payments,
        SUM(is_app_bancaria) AS past_app_bancaria_payments,
        CASE 
            WHEN COUNT(*) > 0
            THEN CAST(SUM(is_app_bancaria) AS DOUBLE) / COUNT(*)
            ELSE NULL
        END AS share_app_bancaria_past
    FROM historic_payments
    GROUP BY month_start, user_id
),

-- 2) Ventana futura: 60 días DESPUÉS del month_start
future_payments AS (
    SELECT
        m.month_start,
        p.user_id,
        CASE 
            WHEN lower(coalesce(p.binary_source, '')) = 'app bancaria' THEN 1
            ELSE 0
        END AS is_app_bancaria
    FROM mart_data_platform.fact_payments p
    JOIN months m
        ON p.operation_date >= m.month_start
       AND p.operation_date < m.month_start + INTERVAL '60' DAY
    -- Opcional: sólo pagos aprobados
    -- AND p.status = 'APPROVED'
),

future_agg AS (
    SELECT
        month_start,
        user_id,
        COUNT(*) AS total_future_payments,
        SUM(is_app_bancaria) AS future_app_bancaria_payments,
        CASE 
            WHEN COUNT(*) > 0
            THEN CAST(SUM(is_app_bancaria) AS DOUBLE) / COUNT(*)
            ELSE NULL
        END AS share_app_bancaria_future
    FROM future_payments
    GROUP BY month_start, user_id
)

-- 3) Sólo usuarios con share < 70% en los 2 meses anteriores
SELECT
    f.month_start,
    f.user_id,
    -- h.total_past_payments,
    -- h.share_app_bancaria_past,
    -- f.total_future_payments,
    -- f.share_app_bancaria_future,
    CASE 
        WHEN f.share_app_bancaria_future >= 0.7 THEN 1
        ELSE 0
    END AS target_migro
FROM future_agg f
JOIN historic_agg h
  ON f.month_start = h.month_start
 AND f.user_id     = h.user_id
WHERE h.total_past_payments > 0              -- tuvo uso previo
  AND h.share_app_bancaria_past < 0.7        -- menos de 70% app bancaria en los 2 meses anteriores
ORDER BY f.month_start, f.user_id;
