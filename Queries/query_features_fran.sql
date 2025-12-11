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

historic_payments AS (
    SELECT
        m.month_start,
        p.user_id,
        p.amount,
        lower(trim(p.bank_name)) AS bank_name_norm,
        p.merchant_cuit,
        p.merchant_name,
        p.bank_id,
        p.bank_name,
        p.acquirer_name,
        p.operation_date,
        p.payment_method_type,
        CASE 
            WHEN lower(coalesce(p.binary_source, '')) = 'app bancaria' THEN 1
            ELSE 0
        END AS is_app_bancaria
    FROM mart_data_platform.fact_payments p
    JOIN months m
        ON p.operation_date >= m.month_start - INTERVAL '60' DAY
       AND p.operation_date <  m.month_start
    AND p.status = 'APPROVED'
),

features_agg AS (
    SELECT
        month_start,
        user_id,

        COUNT(*) AS total_payments_60d,
        SUM(is_app_bancaria) AS app_bancaria_payments_60d,
        CASE 
            WHEN COUNT(*) > 0 
            THEN CAST(SUM(is_app_bancaria) AS DOUBLE) / COUNT(*) 
            ELSE NULL
        END AS share_app_bancaria_60d,

        SUM(amount) AS total_amount_60d,
        AVG(amount) AS avg_amount_60d,
        stddev_pop(amount) AS std_amount_60d,

        -- Diversidad
        COUNT(DISTINCT merchant_cuit) AS merchants_distintos_60d,
        COUNT(DISTINCT bank_id)       AS bancos_distintos_60d,
        COUNT(DISTINCT acquirer_name) AS acquirers_distintos_60d,

        -- Mix de tipo de pago
        SUM(CASE WHEN upper(payment_method_type) = 'CARD'    THEN 1 ELSE 0 END) AS card_payments_60d,
        SUM(CASE WHEN upper(payment_method_type) = 'ACCOUNT' THEN 1 ELSE 0 END) AS account_payments_60d,
        CASE 
            WHEN COUNT(*) > 0 
            THEN CAST(SUM(CASE WHEN upper(payment_method_type) = 'CARD' THEN 1 ELSE 0 END) AS DOUBLE) / COUNT(*) 
            ELSE NULL
        END AS share_card_60d,

        -- Recencia
        DATE_DIFF('day', MAX(operation_date), month_start) AS recency_days,
        DATE_DIFF(
            'day',
            MAX(CASE WHEN is_app_bancaria = 1 THEN operation_date END),
            month_start
        ) AS recency_app_bancaria_days,

        -- ===========
        -- SHARES POR BANCO
        -- ===========
        SUM(CASE WHEN bank_name_norm LIKE '%nación%'    THEN 1 ELSE 0 END) AS pagos_nacion,
        SUM(CASE WHEN bank_name_norm LIKE '%bbva%'      THEN 1 ELSE 0 END) AS pagos_bbva,
        SUM(CASE WHEN bank_name_norm LIKE '%galicia%'   THEN 1 ELSE 0 END) AS pagos_galicia,
        SUM(CASE WHEN bank_name_norm LIKE '%santander%' THEN 1 ELSE 0 END) AS pagos_santander,
        SUM(CASE WHEN bank_name_norm LIKE '%macro%'     THEN 1 ELSE 0 END) AS pagos_macro,
        SUM(CASE WHEN bank_name_norm LIKE '%credicoop%' THEN 1 ELSE 0 END) AS pagos_credicoop,

        CASE WHEN COUNT(*) > 0 THEN SUM(CASE WHEN bank_name_norm LIKE '%nación%'    THEN 1 ELSE 0 END) * 1.0 / COUNT(*) END AS share_nacion_60d,
        CASE WHEN COUNT(*) > 0 THEN SUM(CASE WHEN bank_name_norm LIKE '%bbva%'      THEN 1 ELSE 0 END) * 1.0 / COUNT(*) END AS share_bbva_60d,
        CASE WHEN COUNT(*) > 0 THEN SUM(CASE WHEN bank_name_norm LIKE '%galicia%'   THEN 1 ELSE 0 END) * 1.0 / COUNT(*) END AS share_galicia_60d,
        CASE WHEN COUNT(*) > 0 THEN SUM(CASE WHEN bank_name_norm LIKE '%santander%' THEN 1 ELSE 0 END) * 1.0 / COUNT(*) END AS share_santander_60d,
        CASE WHEN COUNT(*) > 0 THEN SUM(CASE WHEN bank_name_norm LIKE '%macro%'     THEN 1 ELSE 0 END) * 1.0 / COUNT(*) END AS share_macro_60d,
        CASE WHEN COUNT(*) > 0 THEN SUM(CASE WHEN bank_name_norm LIKE '%credicoop%' THEN 1 ELSE 0 END) * 1.0 / COUNT(*) END AS share_credicoop_60d

    FROM historic_payments
    GROUP BY month_start, user_id
)

SELECT
    month_start,
    user_id,

    total_payments_60d,
    app_bancaria_payments_60d,
    share_app_bancaria_60d,

    total_amount_60d,
    avg_amount_60d,
    std_amount_60d,

    merchants_distintos_60d,
    bancos_distintos_60d,
    acquirers_distintos_60d,

    card_payments_60d,
    account_payments_60d,
    share_card_60d,

    recency_days,
    recency_app_bancaria_days,

    -- shares por banco
    share_nacion_60d,
    share_bbva_60d,
    share_galicia_60d,
    share_santander_60d,
    share_macro_60d,
    share_credicoop_60d

FROM features_agg
WHERE total_payments_60d > 0
  AND share_app_bancaria_60d < 0.7
ORDER BY month_start, user_id;
