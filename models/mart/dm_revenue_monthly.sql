-- dm_revenue_monthly.sql
-- ============================================================
-- REVENUE + LOGO MOVEMENT — MONTHLY BY COMPANY
-- ============================================================
-- Leadership and CSM view of MRR movement at company grain.
-- Sources from fact_company_mrr_monthly (movement classification)
-- and joins dim_company for account attributes and health signals.
--
-- Metabase users can filter by company_name, region, company_tier,
-- is_enterprise, or movement_type without any join configuration.
--
-- movement_type values:
--   new      → first active month (or reactivated after churn)
--   retained → active and was active last month
--   churned  → went inactive this month (mrr_usd = 0, prev_mrr_usd > 0)
--   inactive → inactive for multiple consecutive months (excluded)
--
-- mrr_usd is a static seed field — directional only.
-- Replace with Stripe subscription events for billing-accurate MRR.
--
-- Grain: one row per (report_month, company_id)
--        excludes persistently inactive companies (movement_type = 'inactive')
-- ============================================================

with company_mrr as (
    select * from {{ ref('fact_company_mrr_monthly') }}
),

companies as (
    select * from {{ ref('dim_company') }}
)

select
    -- ── Time ──────────────────────────────────────────────────────────────────
    m.snapshot_month                                                as report_month,

    -- ── Company dimensions (from dim_company) ─────────────────────────────────
    m.company_id,
    c.company_name,
    m.company_tier,
    c.region,
    c.is_enterprise,
    c.is_paying,

    -- ── Movement ─────────────────────────────────────────────────────────────
    m.movement_type,
    m.is_new,
    m.is_churned,
    m.is_retained,

    -- ── MRR ──────────────────────────────────────────────────────────────────
    m.active_mrr,
    m.active_mrr * 12                                              as active_arr,
    m.new_mrr,
    m.churned_mrr,
    m.retained_mrr,
    m.prev_mrr_usd,

    -- ── Customer health signals (from dim_company — current snapshot) ─────────
    -- Use to correlate MRR movement with account health indicators
    c.total_customers,
    c.active_customers,
    c.at_risk_customers,
    c.needs_attention_customers,
    c.pct_customers_needing_attention,
    c.sla_breach_count,
    c.open_threads,
    c.avg_frt_mins,
    c.p90_frt_mins

from company_mrr m
left join companies c on m.company_id = c.company_id
where m.movement_type != 'inactive'     -- exclude months with no activity in either direction
order by report_month desc, active_mrr desc, company_name
