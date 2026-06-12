# Data Lineage — plain_analytics

Full lineage from seeds to BI consumption layer.
Raw models (1:1 views of seeds) are collapsed into the Staging layer for readability.

```mermaid
flowchart LR

    %% ── Seeds ──────────────────────────────────────────────────
    subgraph SEEDS["Seeds (CSV)"]
        direction TB
        s_companies([companies])
        s_customers([customers])
        s_tenants([tenants])
        s_threads([threads])
        s_sla_breaches([sla_breaches])
        s_monthly_status([company_monthly_status])
    end

    %% ── Staging ─────────────────────────────────────────────────
    subgraph STAGING["Staging (Views)"]
        direction TB
        stg_companies[stg_companies]
        stg_customers[stg_customers]
        stg_tenants[stg_tenants]
        stg_threads[stg_threads]
        stg_sla_breaches[stg_sla_breaches]
        stg_snapshots[stg_company_snapshots]
    end

    %% ── DWH Facts ───────────────────────────────────────────────
    subgraph FACTS["DWH — Facts (Tables)"]
        direction TB
        fact_threads[[fact_threads]]
        fact_thread_measures[[fact_thread_measures]]
        fact_agent_daily[[fact_agent_daily]]
        fact_sla[[fact_sla_performance]]
        fact_mrr[[fact_mrr_monthly]]
        fact_cohorts[[fact_company_cohorts]]
    end

    %% ── DWH Dims ────────────────────────────────────────────────
    subgraph DIMS["DWH — Dims (Tables)"]
        direction TB
        dim_thread[[dim_thread]]
        dim_customer[[dim_customer]]
        dim_company[[dim_company]]
        dim_agent[[dim_agent_workload]]
    end

    %% ── Mart ────────────────────────────────────────────────────
    subgraph MART["Mart — BI Layer (Tables)"]
        direction TB
        mart_support([mart_support_monthly])
        mart_revenue([mart_revenue_monthly])
        mart_sla([mart_sla_monthly])
        mart_health([mart_customer_health])
    end

    %% ── MetricFlow ──────────────────────────────────────────────
    subgraph MF["MetricFlow Semantic Models"]
        direction TB
        mf_threads{{threads_daily}}
        mf_sla{{sla_performance_monthly}}
        mf_customers{{customer_health_snapshot}}
        mf_mrr{{mrr_monthly}}
    end

    %% ── Seeds → Staging ─────────────────────────────────────────
    s_companies     --> stg_companies
    s_customers     --> stg_customers
    s_tenants       --> stg_tenants
    s_threads       --> stg_threads
    s_sla_breaches  --> stg_sla_breaches
    s_monthly_status --> stg_snapshots

    %% ── Staging → fact_threads (thread grain, joins company) ────
    stg_threads     --> fact_threads
    stg_companies   --> fact_threads

    %% ── fact_threads → downstream facts & dims ──────────────────
    fact_threads    --> fact_thread_measures
    fact_threads    --> dim_thread
    fact_threads    --> mart_support

    %% ── stg_customers → dim_thread ──────────────────────────────
    stg_customers   --> dim_thread

    %% ── fact_agent_daily ────────────────────────────────────────
    stg_threads     --> fact_agent_daily
    stg_sla_breaches --> fact_agent_daily
    fact_agent_daily --> dim_agent

    %% ── fact_sla_performance ────────────────────────────────────
    stg_sla_breaches --> fact_sla
    stg_threads      --> fact_sla
    fact_sla         --> mart_sla
    fact_sla         --> mf_sla

    %% ── fact_mrr_monthly ────────────────────────────────────────
    stg_snapshots   --> fact_mrr
    fact_mrr        --> mart_revenue
    fact_mrr        --> mf_mrr

    %% ── fact_company_cohorts ────────────────────────────────────
    stg_companies   --> fact_cohorts
    stg_snapshots   --> fact_cohorts

    %% ── dim_customer ────────────────────────────────────────────
    stg_customers   --> dim_customer
    stg_companies   --> dim_customer
    stg_tenants     --> dim_customer
    stg_threads     --> dim_customer
    dim_customer    --> mart_health
    dim_customer    --> mf_customers

    %% ── dim_company ─────────────────────────────────────────────
    stg_companies   --> dim_company
    dim_customer    --> dim_company
    stg_tenants     --> dim_company
    stg_threads     --> dim_company
    stg_sla_breaches --> dim_company

    %% ── MetricFlow ──────────────────────────────────────────────
    fact_threads    --> mf_threads
    fact_thread_measures -.->|p90 / median\ndirect SQL| mf_threads

    %% ── Styling ─────────────────────────────────────────────────
    classDef seed    fill:#f5f5f5,stroke:#999,color:#333
    classDef staging fill:#dbeafe,stroke:#3b82f6,color:#1e40af
    classDef fact    fill:#dcfce7,stroke:#16a34a,color:#14532d
    classDef dim     fill:#fef9c3,stroke:#ca8a04,color:#713f12
    classDef mart    fill:#fce7f3,stroke:#db2777,color:#831843
    classDef mf      fill:#ede9fe,stroke:#7c3aed,color:#3b0764

    class s_companies,s_customers,s_tenants,s_threads,s_sla_breaches,s_monthly_status seed
    class stg_companies,stg_customers,stg_tenants,stg_threads,stg_sla_breaches,stg_snapshots staging
    class fact_threads,fact_thread_measures,fact_agent_daily,fact_sla,fact_mrr,fact_cohorts fact
    class dim_thread,dim_customer,dim_company,dim_agent dim
    class mart_support,mart_revenue,mart_sla,mart_health mart
    class mf_threads,mf_sla,mf_customers,mf_mrr mf
```

---

## Layer responsibilities

| Layer | Materialisation | Purpose |
|---|---|---|
| **Seeds** | CSV | Mock data mirroring Plain's GraphQL API shapes |
| **Raw** | View | 1:1 mirror of source — nothing dropped or cast |
| **Staging** | View | Typed, renamed, deduplicated. `company_id` on every table |
| **fact_threads** | Table | Thread-grain source of truth. Joins `stg_companies` once for `company_name` and `region` |
| **fact_thread_measures** | Table | Daily aggregation from `fact_threads`. Retains p90/median (non-additive, can only be computed here) |
| **fact_agent_daily** | Table | Agent-grain daily workload time-series |
| **fact_sla_performance** | Table | Monthly SLA breach summary by company |
| **fact_mrr_monthly** | Table | Monthly MRR waterfall by tier. Powered by `stg_company_snapshots` |
| **fact_company_cohorts** | Table | Period-by-period cohort triangle (cohort_month × period_month × tier) |
| **dim_thread** | Table | Thread descriptor — adds customer details and `resolution_bucket`. Sources from `fact_threads` |
| **dim_customer** | Table | Customer spine with health signal. The join key for all customer-level analytics |
| **dim_company** | Table | Account-level snapshot with SLA risk flag and open thread count |
| **dim_agent_workload** | Table | Current agent workload snapshot. Derived from `fact_agent_daily` |
| **mart_support_monthly** | Table | Monthly support KPIs at (month × company × region) grain for Metabase |
| **mart_revenue_monthly** | Table | MRR waterfall + logo movement for Metabase |
| **mart_sla_monthly** | Table | SLA breach concentration for Metabase |
| **mart_customer_health** | Table | Current health distribution by tier for Metabase |
| **MetricFlow** | Query-time | Semantic layer — metrics defined once, queried via dbt Semantic Layer API |

## Key design decisions

**`fact_threads` as the base fact** — thread grain with `stg_companies` joined once. All downstream models (`fact_thread_measures`, `dim_thread`, `mart_support_monthly`) inherit `company_name` and `region` without re-joining.

**Additive primitives in fact tables** — facts store `sum_frt_mins + frt_response_count`, never pre-divided averages. Any BI layer computes `SUM / SUM` for the correct weighted average regardless of grouping.

**p90 / median only in `fact_thread_measures`** — percentiles require all thread rows in the group and cannot be reconstructed by summing daily rows. Kept at daily grain; not exposed through MetricFlow.

**MetricFlow on `fact_threads`** — thread_id as primary entity, region and label as new slicing dimensions. Metrics aggregate at query time — no pre-aggregation needed in the semantic layer.

**Mart = BI consumption layer** — pre-joined, pre-aggregated tables at leadership reporting grain. Metabase users filter by company_name, region, or tier without any join configuration.
