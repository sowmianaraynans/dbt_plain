-- dm_support_monthly.sql
-- ============================================================
-- SUPPORT OPERATIONS — MONTHLY BY COMPANY
-- ============================================================
-- Leadership and CSM view of support health.
-- fact_threads  → monthly thread metrics at company grain
-- dim_company   → account attributes + current health signals
--
-- Joining dim_company flattens the star schema so Metabase users
-- can filter by is_enterprise, mrr_usd, or at_risk_customers
-- without any join configuration.
--
-- Grain: one row per (report_month, company_id)
-- Weighted averages computed as SUM/COUNT — never avg(avg).
-- ============================================================

with threads as (
    select * from {{ ref('fact_threads') }}
),

companies as (
    select * from {{ ref('dim_company') }}
),

monthly as (
    select
        date_trunc('month', created_date)::date                         as report_month,

        -- ── Company identity (from fact_threads) ──────────────────
        t.company_id,
        t.company_name,
        t.company_tier,
        t.region,

        -- ── Volume ────────────────────────────────────────────────
        count(*)                                                        as thread_volume,
        countif(t.is_resolved)                                          as threads_resolved,
        countif(not t.is_resolved)                                      as threads_open_eod,
        countif(t.is_escalated)                                         as escalations,
        countif(t.is_high_priority)                                     as high_priority_threads,

        -- ── Resolution ────────────────────────────────────────────
        round(
            100.0 * countif(t.is_resolved) / nullif(count(*), 0), 1
        )                                                               as resolution_rate_pct,

        -- ── First response time (weighted avg) ────────────────────
        count(t.first_response_time_mins)                               as frt_threads_with_response,
        round(
            sum(t.first_response_time_mins)
                / nullif(count(t.first_response_time_mins), 0), 1
        )                                                               as avg_frt_mins,

        -- ── Time to resolution (weighted avg) ─────────────────────
        countif(t.is_resolved and t.resolution_time_mins is not null)   as ttr_threads_resolved,
        round(
            sum(case when t.is_resolved then t.resolution_time_mins end)
                / nullif(countif(t.is_resolved and t.resolution_time_mins is not null), 0), 1
        )                                                               as avg_ttr_mins,

        -- ── Engagement ────────────────────────────────────────────
        round(
            sum(t.message_count) / nullif(count(*), 0), 1
        )                                                               as avg_messages_per_thread

    from threads t
    group by 1, 2, 3, 4, 5
),

final as (
    select
        m.report_month,

        -- ── Account attributes (from dim_company) ─────────────────
        m.company_id,
        m.company_name,
        m.company_tier,
        m.region,
        c.is_enterprise,
        c.is_paying,
        c.mrr_usd,

        -- ── Current customer health signals (snapshot) ────────────
        -- Use to correlate support load with account health risk
        c.total_customers,
        c.active_customers,
        c.at_risk_customers,
        c.needs_attention_customers,
        c.pct_customers_needing_attention,
        c.sla_breach_count,

        -- ── Monthly thread metrics ─────────────────────────────────
        m.thread_volume,
        m.threads_resolved,
        m.threads_open_eod,
        m.escalations,
        m.high_priority_threads,
        m.resolution_rate_pct,
        m.frt_threads_with_response,
        m.avg_frt_mins,
        m.ttr_threads_resolved,
        m.avg_ttr_mins,
        m.avg_messages_per_thread

    from monthly m
    left join companies c on m.company_id = c.company_id
)

select * from final
order by report_month desc, thread_volume desc
