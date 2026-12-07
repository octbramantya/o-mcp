-- Migration: 070_pq_kvarh_daily_view.sql
-- Description: pq.v_kvarh_daily, a read-only view of the daily and month-to-date reactive energy
--              (kVArh) and PLN's reactive charge for INCOMING_PLN, for Grafana.
-- Author: Claude (SQL drafted and tested outside this project by the user)
-- Date: 2026-12-07
-- Requires: 069_tf630_office_meter_ev_charger.sql
--
-- WHY
-- ---
-- PLN bills reactive energy on the calendar month: when the month's power factor (kWh over kVAh)
-- is below 0.85, the charge is (kVArh - 0.62 kWh)+ at the kVArh rate. The view gives one row per
-- local (Asia/Jakarta) day with the day's energy and the month-to-date running totals PLN bills on,
-- on two bases: the registers (*_total, harmonics included, an upper bound) and the fundamental
-- (Q_fund = kWh * sqrt(1/DPF^2 - 1), which follows the bill). It mirrors pf_report.py for
-- INCOMING_PLN (INTERVALS_SQL, fundamental_energy, pln_charge, billing_months).
--
-- It reads graph.v_device_attachment, public.devices and telemetry_15min_agg only, and writes
-- nothing. The kVArh rate (1114.74) and the tenant (3) are constants in the view's first CTE, as
-- in pf_report.py; when PLN changes the tariff, replace the view in a new migration. Charge columns
-- are derived in the dashboard query (billable_kvarh_mtd * kvarh_rate), so the rate is one number.
-- The new schema pq is for power-quality views; grafReader gets USAGE and SELECT.
-- No graph table changes, so no before/after solve is needed.

BEGIN;

DO $$
DECLARE n int;
BEGIN
    IF EXISTS (SELECT 1 FROM pg_namespace WHERE nspname = 'pq')
       AND to_regclass('pq.v_kvarh_daily') IS NOT NULL THEN
        RAISE EXCEPTION '070: pq.v_kvarh_daily already exists';
    END IF;
    IF to_regclass('graph.v_device_attachment') IS NULL THEN
        RAISE EXCEPTION '070: graph.v_device_attachment is missing';
    END IF;
    IF to_regclass('public.telemetry_15min_agg') IS NULL THEN
        RAISE EXCEPTION '070: telemetry_15min_agg is missing';
    END IF;
    IF NOT EXISTS (SELECT 1 FROM pg_roles WHERE rolname = 'grafReader') THEN
        RAISE EXCEPTION '070: role grafReader is missing';
    END IF;
    SELECT count(*) INTO n FROM graph.v_device_attachment
     WHERE tenant_id = 3 AND node_code = 'INCOMING_PLN';
    IF n = 0 THEN
        RAISE EXCEPTION '070: no device is attached to INCOMING_PLN';
    END IF;
END $$;

CREATE SCHEMA IF NOT EXISTS pq;

CREATE OR REPLACE VIEW pq.v_kvarh_daily AS
WITH p AS (
    SELECT 3                 AS tenant_id,
           'INCOMING_PLN'    AS billing_node,
           0.85::float8      AS pln_pf,
           0.62::float8      AS pln_tan,
           1114.74::float8   AS kvarh_rate,
           0.05::float8      AS dpf_floor,
           48                AS lookback_h,
           0.01::float8      AS restore_tol,
           999999::float8    AS ceiling,
           -- start of the month 12 months back, as naive UTC (bucket's type)
           (date_trunc('month', timezone('Asia/Jakarta', now()) - interval '12 months')
                AT TIME ZONE 'Asia/Jakarta') AT TIME ZONE 'UTC' AS us
),
meter AS (
    SELECT DISTINCT a.device_id,
           (lower(trim(d.metadata -> 'device_info' ->> 'manufacturer')) = 'schneider'
            AND upper(trim(d.metadata -> 'device_info' ->> 'model')) ~ '^PM[25][0-9]{3}$') AS is_sch
    FROM graph.v_device_attachment a
    JOIN devices d ON d.id = a.device_id
    JOIN p ON a.tenant_id = p.tenant_id AND a.node_code = p.billing_node
),
-- cumulative registers -> per-bucket intervals (124 kWh, 89 kVArh del, 481 kVAh)
d AS (
    SELECT t.device_id, t.quantity_id, t.bucket,
           t.aggregated_value - LAG(t.aggregated_value) OVER w AS dv
    FROM telemetry_15min_agg t, p
    WHERE t.tenant_id = p.tenant_id
      AND t.device_id IN (SELECT device_id FROM meter)
      AND t.quantity_id IN (124, 89, 481)
      AND t.bucket >= p.us - make_interval(hours => p.lookback_h)
      AND t.aggregated_value <> 'NaN'
    WINDOW w AS (PARTITION BY t.device_id, t.quantity_id ORDER BY t.bucket)
),
e AS (
    SELECT device_id, quantity_id, bucket, dv,
           LAG(dv)  OVER w AS prev_dv,
           LEAD(dv) OVER w AS next_dv
    FROM d
    WINDOW w AS (PARTITION BY device_id, quantity_id ORDER BY bucket)
),
iv AS (
    SELECT e.device_id, e.bucket,
           sum(e.dv) FILTER (WHERE e.quantity_id = 124) AS kwh,
           sum(e.dv) FILTER (WHERE e.quantity_id = 89)  AS kvarh_del,
           sum(e.dv) FILTER (WHERE e.quantity_id = 481) AS kvah
    FROM e, p
    WHERE e.bucket >= p.us AND e.dv BETWEEN 0 AND p.ceiling
      AND NOT COALESCE(e.prev_dv < 0 AND abs(e.dv + e.prev_dv) <= p.restore_tol * e.dv, FALSE)
      AND NOT COALESCE(e.next_dv < 0 AND abs(e.dv + e.next_dv) <= p.restore_tol * e.dv, FALSE)
    GROUP BY e.device_id, e.bucket
),
-- displacement PF (1206): decode the Schneider -2..2 register, then Q_fund
dpf AS (
    SELECT g.device_id, g.bucket,
           CASE WHEN m.is_sch THEN
                CASE WHEN g.v BETWEEN 0 AND 1   THEN g.v
                     WHEN g.v > 1  AND g.v <= 2 THEN 2 - g.v
                     WHEN g.v >= -1 AND g.v < 0 THEN g.v
                     WHEN g.v >= -2 AND g.v < -1 THEN -2 - g.v END
                ELSE g.v END AS pf,
           (m.is_sch AND (g.v > 1 AND g.v <= 2 OR g.v >= -2 AND g.v < -1)) AS lead
    FROM (SELECT t.device_id, t.bucket, t.aggregated_value::float8 AS v
          FROM telemetry_15min_agg t, p
          WHERE t.tenant_id = p.tenant_id
            AND t.device_id IN (SELECT device_id FROM meter)
            AND t.quantity_id = 1206 AND t.bucket >= p.us
            AND t.aggregated_value <> 'NaN') g
    JOIN meter m USING (device_id)
),
fund AS (   -- buckets that have a kWh interval, as in fundamental_energy
    SELECT i.device_id, i.bucket, i.kwh, x.pf IS NOT NULL AS has_dpf,
           CASE WHEN x.lead THEN 0.0 ELSE q.q_mag END AS kvarh_fund,
           sqrt(i.kwh ^ 2 + q.q_mag ^ 2)               AS kvah_fund
    FROM iv i
    LEFT JOIN dpf x USING (device_id, bucket)
    CROSS JOIN p
    CROSS JOIN LATERAL (SELECT i.kwh * sqrt(1.0 / GREATEST(p.dpf_floor, LEAST(1.0, x.pf)) ^ 2 - 1.0)
                        AS q_mag) q
    WHERE i.kwh IS NOT NULL
),
day AS (
    SELECT (timezone('Asia/Jakarta', i.bucket AT TIME ZONE 'UTC'))::date AS day,
           coalesce(sum(i.kwh), 0)       AS kwh,
           coalesce(sum(i.kvarh_del), 0) AS kvarh_del,
           coalesce(sum(i.kvah), 0)      AS kvah,
           sum(f.kvarh_fund)             AS kvarh_fund,
           sum(f.kvah_fund)              AS kvah_fund,
           sum(f.kwh) FILTER (WHERE f.has_dpf) AS kwh_covered
    FROM iv i
    LEFT JOIN fund f USING (device_id, bucket)
    GROUP BY 1
),
mtd AS (
    SELECT day, kwh, kvarh_del, kvah, kvarh_fund, kvah_fund, kwh_covered,
           sum(kwh)        OVER m AS kwh_mtd,
           sum(kvarh_del)  OVER m AS kvarh_del_mtd,
           sum(kvah)       OVER m AS kvah_mtd,
           sum(kvarh_fund) OVER m AS kvarh_fund_mtd,
           sum(kvah_fund)  OVER m AS kvah_fund_mtd,
           sum(kwh_covered) OVER m AS kwh_covered_mtd
    FROM day
    WINDOW m AS (PARTITION BY date_trunc('month', day) ORDER BY day)
)
SELECT (m.day::timestamp AT TIME ZONE 'Asia/Jakarta')            AS ts,   -- Grafana time column
       m.day,
       to_char(m.day, 'YYYY-MM')                                 AS month,
       (m.day = (timezone('Asia/Jakarta', now()))::date)         AS is_today,
       m.kwh, m.kvarh_del, m.kvah, m.kvarh_fund, m.kvah_fund,
       -- daily PF (informational: PLN bills the month, not the day)
       m.kwh / NULLIF(m.kvah, 0)                                 AS pf_pln_day,
       m.kwh / NULLIF(m.kvah_fund, 0)                            AS pf_disp_day,
       m.kwh_mtd, m.kvarh_del_mtd, m.kvarh_fund_mtd,
       m.kwh_mtd / NULLIF(m.kvah_mtd, 0)                         AS pf_pln_mtd,
       m.kwh_mtd / NULLIF(m.kvah_fund_mtd, 0)                    AS pf_disp_mtd,
       100 * m.kwh_covered_mtd / NULLIF(m.kwh_mtd, 0)            AS dpf_coverage_pct_mtd,
       -- kVArh the month can still take before a charge starts (fundamental basis)
       p.pln_tan * m.kwh_mtd - m.kvarh_fund_mtd                  AS kvarh_headroom_mtd,
       -- fundamental basis: follows the bill
       CASE WHEN m.kwh_mtd IS NULL OR m.kvarh_fund_mtd IS NULL THEN NULL
            WHEN m.kwh_mtd / NULLIF(m.kvah_fund_mtd, 0) < p.pln_pf
                 OR m.kvah_fund_mtd IS NULL OR m.kvah_fund_mtd = 0
                 THEN GREATEST(m.kvarh_fund_mtd - p.pln_tan * m.kwh_mtd, 0)
            ELSE 0 END                                           AS billable_kvarh_mtd,
       -- register basis: upper bound (harmonics included)
       CASE WHEN m.kvah_mtd = 0 OR m.kwh_mtd / m.kvah_mtd < p.pln_pf
                 THEN GREATEST(m.kvarh_del_mtd - p.pln_tan * m.kwh_mtd, 0)
            ELSE 0 END                                           AS billable_kvarh_total_mtd,
       p.kvarh_rate
FROM mtd m CROSS JOIN p;

-- charge columns derived in the dashboard query, so the rate stays one number:
--   billable_kvarh_mtd       * kvarh_rate  AS charge_idr_mtd
--   billable_kvarh_total_mtd * kvarh_rate  AS charge_idr_total_mtd

GRANT USAGE ON SCHEMA pq TO "grafReader";
GRANT SELECT ON pq.v_kvarh_daily TO "grafReader";

-- The view must run, and must give no row before the month it starts at.
DO $$
DECLARE n int; first_day date;
BEGIN
    SELECT count(*), min(day) INTO n, first_day FROM pq.v_kvarh_daily;
    RAISE NOTICE '070: pq.v_kvarh_daily has % rows, from %', n, first_day;
    IF first_day IS NOT NULL
       AND first_day < date_trunc('month', timezone('Asia/Jakarta', now()) - interval '12 months')::date THEN
        RAISE EXCEPTION '070: a row before the 12-month start (%)', first_day;
    END IF;
    IF NOT has_table_privilege('grafReader', 'pq.v_kvarh_daily', 'SELECT') THEN
        RAISE EXCEPTION '070: grafReader cannot select from pq.v_kvarh_daily';
    END IF;
END $$;

COMMIT;

-- ============================================================================
-- Rollback (reference only)
-- ============================================================================
-- DROP VIEW pq.v_kvarh_daily;
-- DROP SCHEMA pq;   -- only if nothing else is in it
