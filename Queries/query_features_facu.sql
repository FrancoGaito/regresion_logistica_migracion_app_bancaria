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

/* =======================
   BASE: pagos para promosgral
   ======================= */
base AS (
    SELECT
        user_id,
        binary_source,
        operation_date,
        DATE(operation_date) AS op_date,
        status,
        status_detail,
        payment_promotion,
        payment_flow,
        payment_id
    FROM mart_beneficios_oferta.model_payments_with_banks_for_promosgral
    -- sin filtro de fecha para que matchee tus months; si querés, podés acotarlo
),

/* ===========================================
   VENTANAS + MODO, ANCLADAS EN month_start
   =========================================== */
ventanas_y_modo_mensual AS (
    SELECT
        m.month_start,
        b.user_id,

        -- Ventanas banco (APP bancaria) respecto a month_start
        COUNT(*) FILTER (
            WHERE b.status = 'APPROVED'
              AND b.binary_source = 'APP BANCARIA'
              AND b.op_date BETWEEN DATE_ADD('day', -59, m.month_start) AND m.month_start
        ) AS q_banco_60d,

        COUNT(*) FILTER (
            WHERE b.status = 'APPROVED'
              AND b.binary_source = 'APP BANCARIA'
              AND b.op_date BETWEEN DATE_ADD('day', -29, m.month_start) AND m.month_start
        ) AS q_banco_30d,

        COUNT(*) FILTER (
            WHERE b.status = 'APPROVED'
              AND b.binary_source = 'APP BANCARIA'
              AND b.op_date BETWEEN DATE_ADD('day', -14, m.month_start) AND m.month_start
        ) AS q_banco_15d,

        COUNT(*) FILTER (
            WHERE b.status = 'APPROVED'
              AND b.binary_source = 'APP BANCARIA'
              AND b.op_date BETWEEN DATE_ADD('day', -13, m.month_start) AND m.month_start
        ) AS q_banco_14d,

        -- Totales todas las sources (para shares)
        COUNT(*) FILTER (
            WHERE b.status = 'APPROVED'
              AND b.op_date BETWEEN DATE_ADD('day', -59, m.month_start) AND m.month_start
        ) AS total_60d,

        COUNT(*) FILTER (
            WHERE b.status = 'APPROVED'
              AND b.op_date BETWEEN DATE_ADD('day', -29, m.month_start) AND m.month_start
        ) AS total_30d,

        COUNT(*) FILTER (
            WHERE b.status = 'APPROVED'
              AND b.binary_source = 'APP BANCARIA'
              AND b.op_date BETWEEN DATE_ADD('day', -29, m.month_start) AND m.month_start
        ) AS banco_30d,

        COUNT(*) FILTER (
            WHERE b.status = 'APPROVED'
              AND b.op_date BETWEEN DATE_ADD('day', -89, m.month_start) AND m.month_start
        ) AS total_90d,

        COUNT(*) FILTER (
            WHERE b.status = 'APPROVED'
              AND b.binary_source = 'APP BANCARIA'
              AND b.op_date BETWEEN DATE_ADD('day', -89, m.month_start) AND m.month_start
        ) AS banco_90d,

        -- Primer / último pago MODO (aprobado) hasta ese month_start
        MIN(CASE
                WHEN b.binary_source = 'MODO' AND b.status = 'APPROVED'
                     AND b.op_date <= m.month_start
                THEN b.op_date
            END) AS primer_pago_modo,

        MAX(CASE
                WHEN b.binary_source = 'MODO' AND b.status = 'APPROVED'
                     AND b.op_date <= m.month_start
                THEN b.op_date
            END) AS ultimo_pago_modo

    FROM base b
    JOIN months m
      ON b.op_date <= m.month_start   -- sólo operaciones hasta el mes de referencia
    GROUP BY m.month_start, b.user_id
),

features_ventanas_mensual AS (
    SELECT
        month_start,
        user_id,
        q_banco_60d,
        q_banco_30d,
        q_banco_15d,
        q_banco_14d,
        total_60d,
        total_30d,
        banco_30d,
        total_90d,
        banco_90d,
        primer_pago_modo,
        ultimo_pago_modo,

        -- share banco en 60d (para filtrar < 70%)
        q_banco_60d * 1.0 / NULLIF(total_60d, 0) AS share_banco_60d,

        -- 1) Slope 60 vs 30 (en pagos/día)
        (q_banco_30d / 30.0)
          - ((q_banco_60d - q_banco_30d) / 30.0) AS slope_pagos_banco_60_vs_30,

        -- 2) ratio 15d / 60d
        q_banco_15d * 1.0 / NULLIF(q_banco_60d, 0) AS ratio_pagos_banco_15_sobre_60,

        -- 3) ΔShare banco (últimos 30d vs 90d)
        banco_30d * 1.0 / NULLIF(total_30d, 0) AS share_banco_30d,
        banco_90d * 1.0 / NULLIF(total_90d, 0) AS share_banco_90d,
        (banco_30d * 1.0 / NULLIF(total_30d, 0))
          - (banco_90d * 1.0 / NULLIF(total_90d, 0)) AS delta_share_banco_30_vs_90,

        -- 4) Momento de migración en MODO (respecto a month_start)
        DATE_DIFF('day', primer_pago_modo, month_start) AS dias_desde_primer_pago_modo,
        DATE_DIFF('day', ultimo_pago_modo, month_start) AS dias_desde_ultimo_pago_modo,

        -- 5) Flag uso reciente banco (últimos 14d)
        CASE
            WHEN q_banco_14d > 0 THEN 1
            ELSE 0
        END AS flag_uso_reciente_banco_14d

    FROM ventanas_y_modo_mensual
),

/* ==============================
   INTERVALOS Y STREAKS A NIVEL USER
   ============================== */
intervalos_banco AS (
    SELECT
        user_id,
        AVG(DATE_DIFF('day', prev_op_date, op_date)) AS avg_dias_entre_pagos_banco
    FROM (
        SELECT
            user_id,
            op_date,
            LAG(op_date) OVER (PARTITION BY user_id ORDER BY op_date) AS prev_op_date
        FROM base
        WHERE binary_source = 'APP BANCARIA'
          AND status = 'APPROVED'
    ) t
    WHERE prev_op_date IS NOT NULL
    GROUP BY user_id
),

dias_banco AS (
    SELECT DISTINCT
        user_id,
        op_date
    FROM base
    WHERE binary_source = 'APP BANCARIA'
      AND status = 'APPROVED'
),

dias_banco_rn AS (
    SELECT
        user_id,
        op_date,
        ROW_NUMBER() OVER (PARTITION BY user_id ORDER BY op_date) AS rn
    FROM dias_banco
),

dias_banco_grp AS (
    SELECT
        user_id,
        op_date,
        DATE_DIFF('day', DATE '1970-01-01', op_date) - rn AS grp
    FROM dias_banco_rn
),

streaks_banco AS (
    SELECT
        user_id,
        MAX(cnt) AS max_streak_dias_consecutivos_banco
    FROM (
        SELECT
            user_id,
            grp,
            COUNT(*) AS cnt
        FROM dias_banco_grp
        GROUP BY user_id, grp
    ) s
    GROUP BY user_id
),

extra_user_features_mensual AS (
    SELECT
        fvm.month_start,
        fvm.user_id,
        fvm.share_banco_60d,
        fvm.slope_pagos_banco_60_vs_30,
        fvm.ratio_pagos_banco_15_sobre_60,
        fvm.share_banco_30d,
        fvm.share_banco_90d,
        fvm.delta_share_banco_30_vs_90,
        fvm.dias_desde_primer_pago_modo,
        fvm.dias_desde_ultimo_pago_modo,
        fvm.flag_uso_reciente_banco_14d,
        ib.avg_dias_entre_pagos_banco,
        sb.max_streak_dias_consecutivos_banco
    FROM features_ventanas_mensual fvm
    LEFT JOIN intervalos_banco ib
        ON fvm.user_id = ib.user_id
    LEFT JOIN streaks_banco sb
        ON fvm.user_id = sb.user_id
)

-- SELECT final de estas features mensuales (para joinear con tu panel principal)
SELECT
    month_start,
    user_id,
    share_banco_60d,
    slope_pagos_banco_60_vs_30,
    ratio_pagos_banco_15_sobre_60,
    share_banco_30d,
    share_banco_90d,
    delta_share_banco_30_vs_90,
    dias_desde_primer_pago_modo,
    dias_desde_ultimo_pago_modo,
    flag_uso_reciente_banco_14d,
    avg_dias_entre_pagos_banco,
    max_streak_dias_consecutivos_banco
FROM extra_user_features_mensual
WHERE total_60d > 0           -- tiene pagos en los últimos 60 días
  AND share_banco_60d < 0.7   -- menos de 70% de uso app bancaria en esos 60 días
ORDER BY month_start, user_id;
