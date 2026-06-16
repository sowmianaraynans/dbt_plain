-- fact_company_mrr_monthly.sql
-- ============================================================
-- MRR TIME-SERIES — COMPANY GRAIN
-- ============================================================
-- One row per (snapshot_month, company_id) — the foundation
-- for all MRR waterfall and logo movement analytics.
--
-- Movement classification per company per month:
--   new      → active this month, inactive (or absent) last month
--   churned  → inactive this month, active last month
--   retained → active both this month and last month
--   inactive → inactive both months (filter these out in marts)
--
-- Downstream consumers:
--   MetricFlow mrr_monthly semantic model  — aggregates to any dimension at query time
--   dm_revenue_monthly                     — joins dim_company for BI consumption
--
-- Free tier excluded — no MRR, not meaningful for revenue analysis.
-- Grain: one row per (snapshot_month, company_id)
-- ============================================================

with monthly as (
    select
        snapshot_month,
        company_id,
        company_tier,
        is_active,
        mrr_usd,

        -- Per-company prior month state — drives new/churned classification
        lag(is_active) over (
            partition by company_id
            order by snapshot_month
        )                                               as prev_is_active,

        lag(mrr_usd) over (
            partition by company_id
            order by snapshot_month
        )                                               as prev_mrr_usd

    from {{ ref('stg_company_snapshots') }}
    where company_tier != 'free'
)

select
    snapshot_month,
    company_id,
    company_tier,
    is_active,
    mrr_usd,
    coalesce(prev_mrr_usd, 0)                                   as prev_mrr_usd,

    -- ── Movement classification ────────────────────────────────
    case
        when     is_active and coalesce(prev_is_active, false) = false  then 'new'
        when not is_active and coalesce(prev_is_active, false) = true   then 'churned'
        when     is_active and coalesce(prev_is_active, false) = true   then 'retained'
        else 'inactive'
    end                                                         as movement_type,

    -- Boolean flags for easy filtering and aggregation
    (    is_active and coalesce(prev_is_active, false) = false) as is_new,
    (not is_active and coalesce(prev_is_active, false) = true)  as is_churned,
    (    is_active and coalesce(prev_is_active, false) = true)  as is_retained,

    -- ── MRR contribution per company ──────────────────────────
    case when is_active then mrr_usd else 0 end                 as active_mrr,

    case when is_active and coalesce(prev_is_active, false) = false
        then mrr_usd else 0 end                                 as new_mrr,

    -- Churned MRR uses prev_mrr_usd — mrr_usd is 0 once inactive
    case when not is_active and coalesce(prev_is_active, false) = true
        then coalesce(prev_mrr_usd, 0) else 0 end               as churned_mrr,

    case when is_active and coalesce(prev_is_active, false) = true
        then mrr_usd else 0 end                                 as retained_mrr

from monthly
order by snapshot_month desc, company_id
