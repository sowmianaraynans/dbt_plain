-- dm_sla_monthly.sql
-- ============================================================
-- SLA HEALTH — MONTHLY BY COMPANY
-- ============================================================
-- Leadership and CSM view of SLA compliance by month and company.
-- Joins stg_companies for company_name and region so Metabase
-- users can filter and group without any join configuration.
--
-- SELECTION BIAS NOTE:
--   fact_sla_performance only contains company-months that had at
--   least one breach. avg_compliance_pct is the average among
--   breaching company-months only — not fleet-wide compliance.
--   Interpretation: "of the companies that had a breach, how compliant
--   were they on average?" — not "what % of all threads met SLA?"
--   For true fleet-wide compliance, join to a full company-month spine.
--
-- Grain: one row per (report_month, company_id)
-- ============================================================

with sla as (
    select * from {{ ref('fact_sla_performance') }}
),

companies as (
    select
        company_id,
        company_name,
        region
    from {{ ref('stg_companies') }}
),

monthly as (
    select
        s.breach_month                                                  as report_month,
        s.company_id,
        co.company_name,
        s.company_tier,
        co.region,

        -- ── Breach summary ────────────────────────────────────────────
        sum(s.breach_count)                                             as total_breach_events,
        sum(s.threads_breached)                                         as threads_breached,

        -- ── Risk flag: worst across sla_type rows for this company-month
        case max(case s.risk_flag
            when 'critical' then 3
            when 'warning'  then 2
            else 1
        end)
            when 3 then 'critical'
            when 2 then 'warning'
            else 'ok'
        end                                                             as risk_flag,

        -- ── Compliance (average across sla_type rows for the company) ─
        round(avg(s.sla_compliance_pct), 1)                             as avg_compliance_pct,
        round(min(s.sla_compliance_pct), 1)                             as worst_compliance_pct,

        -- ── Severity ─────────────────────────────────────────────────
        round(avg(s.avg_breach_by_mins), 1)                             as avg_breach_severity_mins,
        round(max(s.worst_breach_mins), 1)                              as worst_single_breach_mins,

        -- ── Agents involved ──────────────────────────────────────────
        sum(s.agents_involved)                                          as agents_involved

    from sla s
    left join companies co on s.company_id = co.company_id
    group by 1, 2, 3, 4, 5
)

select
    report_month,
    company_id,
    company_name,
    company_tier,
    region,
    total_breach_events,
    threads_breached,
    risk_flag,
    avg_compliance_pct,
    worst_compliance_pct,
    avg_breach_severity_mins,
    worst_single_breach_mins,
    agents_involved
from monthly
order by report_month desc, risk_flag, threads_breached desc
