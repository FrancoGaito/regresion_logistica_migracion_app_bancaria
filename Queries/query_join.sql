with target as (
	select *
	from sandbox_fgaito.target_usuarios_migracion_app_bancaria
),
features_fran AS (
select * from sandbox_fgaito.features_fran
),

features_facu AS (
select * from sandbox_fgaito.features_facu
),

final as (
select 
target.month_start,
target.user_id,
target.target_migro,
features_fran.total_payments_60d,
features_fran.app_bancaria_payments_60d,
features_fran.share_app_bancaria_60d,
features_fran.total_amount_60d,
features_fran.avg_amount_60d,
features_fran.std_amount_60d,
features_fran.merchants_distintos_60d,
features_fran.bancos_distintos_60d,
features_fran.acquirers_distintos_60d,
features_fran.card_payments_60d,
features_fran.account_payments_60d,
features_fran.share_card_60d,
features_fran.recency_days,
features_fran.recency_app_bancaria_days,
features_fran.share_nacion_60d,
features_fran.share_bbva_60d,
features_fran.share_galicia_60d,
features_fran.share_santander_60d,
features_fran.share_macro_60d,
features_fran.share_credicoop_60d,
features_facu.slope_pagos_banco_60_vs_30,
features_facu.ratio_pagos_banco_15_sobre_60,
features_facu.share_banco_30d,
features_facu.share_banco_90d,
features_facu.delta_share_banco_30_vs_90,
features_facu.dias_desde_primer_pago_modo,
features_facu.dias_desde_ultimo_pago_modo,
features_facu.flag_uso_reciente_banco_14d,
features_facu.avg_dias_entre_pagos_banco,
features_facu.max_streak_dias_consecutivos_banco

from target 
left join features_fran
on target.user_id = features_fran.user_id
and target.month_start = features_fran.month_start
left join features_facu
on target.user_id = features_facu.user_id
and target.month_start = features_facu.month_start
)
select * from final 