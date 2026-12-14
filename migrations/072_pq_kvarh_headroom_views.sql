-- Migration: 072_pq_kvarh_headroom_views.sql
-- Description: pq.v_kvarh_headroom (where the calendar month is heading and how much kVArh the
--              site can still draw) and pq.v_kvarh_child_mtd (month-to-date kWh and kVArh of
--              INCOMING_PLN's direct ELECTRICITY children), read-only views for Grafana.
-- Author: Claude (SQL drafted and tested outside this project by the user)
-- Date: 2026-12-14
-- Requires: 071_pq_device_reactive_functions.sql
--
-- WHY
-- ---
-- 070's pq.v_kvarh_daily says what the month has used so far. These two views answer what the
-- Grafana dashboard "kVArh headroom" asks next.
--
--   pq.v_kvarh_headroom     one row: the month-end forecast and the kVArh the site can still draw
--                           before PLN's charge starts. Built ON pq.v_kvarh_daily, so the billing
--                           rule (fundamental basis, 0.62 allowance, 0.85 gate, rate) stays in one
--                           place; the first CTE repeats the constants only to price the forecast,
--                           and a tariff change replaces both views in a new migration.
--   pq.v_kvarh_child_mtd    month-to-date kWh / kVArh of INCOMING_PLN's direct ELECTRICITY
--                           children (live in the effective window), plus an "unattributed" row so
--                           the rows add up to the billing node.
--
-- Forecast (decided 2026-12-14; backtested June to November 2026: RMS month-end kWh error 12 % at
-- day 3, 10 % day 7, 7 % day 14, 4 % day 21; a 3-month baseline was 17 % at every day):
--   pace   = kWh/day over COMPLETE local days of the month (today is partial, excluded); fewer than
--            min_days complete days -> mean of the last trail_days complete days (crosses the
--            month boundary).
--   remaining kWh = max(pace - today's kWh so far, 0) + pace * days after today.
--   conservative  = remaining kWh x 0.85 (about the worst backtest miss).
--   The weekday effect is negligible (weekday means within +-3 %), so none is modelled.
--   Known blind spot: holiday shutdowns (Lebaran 2026-03-24..27 ran about 4 MWh/day).
-- Projected reactive uses the last recent_days complete days' kVArh/kWh and kVAh/kWh.
--
-- Basis note: the headroom view is fundamental basis (follows the bill). The child view is
-- REGISTER 89 (delivered kVArh, harmonics included): device 85 (LVMDP_SPINNING_1) has no 1206 DPF
-- register, so a fundamental basis does not exist for every child. Its shares therefore do not add
-- up to the headroom view's fundamental kVArh.
--
-- Both read pq.v_kvarh_daily, graph.node, graph.edge, graph.v_device_attachment and
-- telemetry_15min_agg, and write nothing. pq already exists (070); grafReader gets SELECT.
-- No graph table changes, so no before/after solve is needed. The dashboard JSON that uses them
-- is kept outside this repository.

BEGIN;

DO $$
DECLARE n int;
BEGIN
    IF to_regclass('pq.v_kvarh_daily') IS NULL THEN
        RAISE EXCEPTION '072: pq.v_kvarh_daily is missing (070)';
    END IF;
    IF to_regclass('pq.v_kvarh_headroom') IS NOT NULL
       OR to_regclass('pq.v_kvarh_child_mtd') IS NOT NULL THEN
        RAISE EXCEPTION '072: a pq headroom view already exists';
    END IF;
    IF to_regclass('graph.v_device_attachment') IS NULL THEN
        RAISE EXCEPTION '072: graph.v_device_attachment is missing';
    END IF;
    IF to_regclass('public.telemetry_15min_agg') IS NULL THEN
        RAISE EXCEPTION '072: telemetry_15min_agg is missing';
    END IF;
    IF NOT EXISTS (SELECT 1 FROM pg_roles WHERE rolname = 'grafReader') THEN
        RAISE EXCEPTION '072: role grafReader is missing';
    END IF;
    SELECT count(*) INTO n FROM graph.node WHERE tenant_id = 3 AND node_code = 'INCOMING_PLN';
    IF n <> 1 THEN
        RAISE EXCEPTION '072: expected one INCOMING_PLN node for tenant 3, found %', n;
    END IF;
END $$;

CREATE OR REPLACE VIEW pq.v_kvarh_headroom AS
WITH p AS (
    SELECT 0.62::float8 AS tan,  0.85::float8 AS pf_gate,  1114.74::float8 AS rate,   -- = v_kvarh_daily
           0.85::float8 AS cons_factor, 3 AS min_days, 14 AS trail_days, 3 AS recent_days,
           (timezone('Asia/Jakarta', now()))::date AS today
),
m AS (
    SELECT today,
           date_trunc('month', today)::date                                        AS m0,
           (date_trunc('month', today) + interval '1 month - 1 day')::date         AS eom
    FROM p
),
last_row AS (       -- latest day of this month with data: carries the month-to-date totals
    SELECT v.day, v.kwh_mtd, v.kvarh_fund_mtd, v.kwh_mtd / NULLIF(v.pf_disp_mtd, 0) AS kvah_fund_mtd
    FROM pq.v_kvarh_daily v, m
    WHERE v.day >= m.m0
    ORDER BY v.day DESC LIMIT 1
),
mtd_days AS (
    SELECT count(*) AS n, sum(v.kwh) AS kwh
    FROM pq.v_kvarh_daily v, m WHERE v.day >= m.m0 AND v.day < m.today
),
trail_days AS (
    SELECT count(*) AS n, sum(v.kwh) AS kwh
    FROM pq.v_kvarh_daily v, m, p WHERE v.day >= m.today - p.trail_days AND v.day < m.today
),
recent AS (
    SELECT sum(r.kvarh_fund) / NULLIF(sum(r.kwh), 0)  AS kvarh_per_kwh,
           sum(r.kvah_fund)  / NULLIF(sum(r.kwh), 0)  AS kvah_per_kwh,
           count(*)                                   AS n
    FROM (SELECT v.* FROM pq.v_kvarh_daily v, m WHERE v.day < m.today
          ORDER BY v.day DESC LIMIT (SELECT recent_days FROM p)) r
),
today_row AS (
    SELECT COALESCE(sum(v.kwh), 0) AS kwh FROM pq.v_kvarh_daily v, m WHERE v.day = m.today
),
f AS (
    SELECT m.today, m.m0, m.eom, (m.eom - m.today) AS days_after,
           COALESCE(l.kwh_mtd, 0)        AS kwh_mtd,
           COALESCE(l.kvarh_fund_mtd, 0) AS kvarh_mtd,
           COALESCE(l.kvah_fund_mtd, 0)  AS kvah_mtd,
           l.day                         AS as_of_day,
           CASE WHEN d.n >= p.min_days THEN d.kwh / d.n ELSE t.kwh / NULLIF(t.n, 0) END AS pace,
           CASE WHEN d.n >= p.min_days THEN 'month to date' ELSE 'last ' || t.n || ' days' END AS pace_basis,
           d.n AS mtd_days,
           td.kwh AS today_kwh,
           r.kvarh_per_kwh, r.kvah_per_kwh,
           p.tan, p.pf_gate, p.rate, p.cons_factor
    FROM m CROSS JOIN p CROSS JOIN mtd_days d CROSS JOIN trail_days t CROSS JOIN recent r
         CROSS JOIN today_row td LEFT JOIN last_row l ON TRUE
),
g AS (
    SELECT f.*,
           GREATEST(f.pace - f.today_kwh, 0) + f.pace * f.days_after                AS rem_likely,
           f.cons_factor * (GREATEST(f.pace - f.today_kwh, 0) + f.pace * f.days_after) AS rem_cons
    FROM f
),
h AS (
    SELECT g.*,
           g.kwh_mtd + g.rem_likely AS kwh_end_likely,
           g.kwh_mtd + g.rem_cons   AS kwh_end_cons,
           g.kvarh_mtd + g.kvarh_per_kwh * g.rem_likely AS kvarh_end_proj,        -- at the recent ratio, likely kWh
           g.kvarh_mtd + g.kvarh_per_kwh * g.rem_cons   AS kvarh_end_proj_cons,
           g.kvah_mtd  + g.kvah_per_kwh  * g.rem_likely AS kvah_end_proj,
           g.kvah_mtd  + g.kvah_per_kwh  * g.rem_cons   AS kvah_end_proj_cons
    FROM g
)
SELECT h.today, h.as_of_day, h.m0 AS month_start, h.eom AS month_end,
       h.pace AS pace_kwh_day, h.pace_basis, h.mtd_days AS complete_days,
       h.kwh_mtd, h.kvarh_mtd,
       h.tan * h.kwh_mtd - h.kvarh_mtd                                AS headroom_now,
       h.rem_likely                                                    AS rem_kwh_likely,
       h.rem_cons                                                      AS rem_kwh_cons,
       h.kwh_end_likely, h.kwh_end_cons,
       h.tan * h.kwh_end_likely - h.kvarh_mtd                          AS headroom_end_likely,
       h.tan * h.kwh_end_cons   - h.kvarh_mtd                          AS headroom_end_cons,
       -- kVArh/kWh the rest of the month can run at before the allowance is used up
       (h.tan * h.kwh_end_likely - h.kvarh_mtd) / NULLIF(h.rem_likely, 0) AS required_ratio_likely,
       (h.tan * h.kwh_end_cons   - h.kvarh_mtd) / NULLIF(h.rem_cons, 0)   AS required_ratio_cons,
       h.kvarh_per_kwh                                                 AS recent_ratio,
       h.kvarh_end_proj, h.kvarh_end_proj_cons,
       h.kwh_end_likely / NULLIF(h.kvah_end_proj, 0)                   AS pf_end_proj,
       h.kwh_end_cons   / NULLIF(h.kvah_end_proj_cons, 0)              AS pf_end_proj_cons,
       CASE WHEN h.kwh_end_likely / NULLIF(h.kvah_end_proj, 0) < h.pf_gate
            THEN GREATEST(h.kvarh_end_proj - h.tan * h.kwh_end_likely, 0) ELSE 0 END * h.rate AS charge_end_proj_idr,
       CASE WHEN h.kwh_end_cons / NULLIF(h.kvah_end_proj_cons, 0) < h.pf_gate
            THEN GREATEST(h.kvarh_end_proj_cons - h.tan * h.kwh_end_cons, 0) ELSE 0 END * h.rate AS charge_end_proj_cons_idr,
       h.today_kwh, h.tan, h.cons_factor, h.rate
FROM h;


CREATE OR REPLACE VIEW pq.v_kvarh_child_mtd AS
WITH p AS (
    SELECT 3 AS tenant_id, 'INCOMING_PLN' AS billing_node, 0.62::float8 AS tan,
           48 AS lookback_h, 0.01::float8 AS restore_tol, 999999::float8 AS ceiling,
           (timezone('Asia/Jakarta', now()))::date AS today,
           (date_trunc('month', timezone('Asia/Jakarta', now())) AT TIME ZONE 'Asia/Jakarta') AT TIME ZONE 'UTC' AS us
),
nodes AS (          -- the billing node itself (ord 0) and its live direct ELECTRICITY children
    SELECT n.node_code, n.node_name, 0 AS ord
    FROM graph.node n, p WHERE n.tenant_id = p.tenant_id AND n.node_code = p.billing_node
    UNION ALL
    SELECT c.node_code, c.node_name, 1
    FROM graph.edge e
    JOIN graph.node pn ON pn.id = e.from_node_id
    JOIN graph.node c  ON c.id  = e.to_node_id
    CROSS JOIN p
    WHERE pn.tenant_id = p.tenant_id AND pn.node_code = p.billing_node
      AND e.tenant_id = p.tenant_id AND e.utility_code = 'ELECTRICITY' AND e.edge_class = 'FEEDER'
      AND e.is_active AND c.is_active
      AND p.today BETWEEN e.effective_from AND COALESCE(e.effective_to, 'infinity'::date)
),
dev AS (            -- one meter per node (DISTINCT ON guards against double counting)
    SELECT DISTINCT ON (nd.node_code) nd.node_code, nd.node_name, nd.ord, a.device_id
    FROM nodes nd
    JOIN graph.v_device_attachment a ON a.node_code = nd.node_code
    JOIN p ON a.tenant_id = p.tenant_id
    ORDER BY nd.node_code, a.device_id
),
d AS (
    SELECT t.device_id, t.quantity_id, t.bucket,
           t.aggregated_value - LAG(t.aggregated_value) OVER w AS dv
    FROM telemetry_15min_agg t, p
    WHERE t.tenant_id = p.tenant_id
      AND t.device_id IN (SELECT device_id FROM dev)
      AND t.quantity_id IN (124, 89)
      AND t.bucket >= p.us - make_interval(hours => p.lookback_h)
      AND t.aggregated_value <> 'NaN'
    WINDOW w AS (PARTITION BY t.device_id, t.quantity_id ORDER BY t.bucket)
),
e AS (              -- same dropout rejection as pq.v_kvarh_daily
    SELECT device_id, quantity_id, bucket, dv,
           LAG(dv)  OVER w AS prev_dv,
           LEAD(dv) OVER w AS next_dv
    FROM d
    WINDOW w AS (PARTITION BY device_id, quantity_id ORDER BY bucket)
),
s AS (
    SELECT e.device_id,
           COALESCE(sum(e.dv) FILTER (WHERE e.quantity_id = 124), 0) AS kwh,
           COALESCE(sum(e.dv) FILTER (WHERE e.quantity_id = 89),  0) AS kvarh
    FROM e, p
    WHERE e.bucket >= p.us AND e.dv BETWEEN 0 AND p.ceiling
      AND NOT COALESCE(e.prev_dv < 0 AND abs(e.dv + e.prev_dv) <= p.restore_tol * e.dv, FALSE)
      AND NOT COALESCE(e.next_dv < 0 AND abs(e.dv + e.next_dv) <= p.restore_tol * e.dv, FALSE)
    GROUP BY e.device_id
),
rows_ AS (
    SELECT dv.node_code, dv.node_name, dv.ord, dv.device_id, s.kwh, s.kvarh
    FROM dev dv LEFT JOIN s USING (device_id)
),
tot AS (SELECT kwh, kvarh FROM rows_ WHERE ord = 0),
parts AS (
    SELECT 'child'::text AS kind, node_code, node_name, device_id, kwh, kvarh FROM rows_ WHERE ord = 1
    UNION ALL
    SELECT 'unattributed', 'UNATTRIBUTED', 'Unattributed (transformer / unmetered)', NULL,
           (SELECT kwh FROM tot)   - COALESCE((SELECT sum(kwh)   FROM rows_ WHERE ord = 1), 0),
           (SELECT kvarh FROM tot) - COALESCE((SELECT sum(kvarh) FROM rows_ WHERE ord = 1), 0)
)
SELECT parts.kind, parts.node_code, parts.node_name, parts.device_id,
       parts.kwh   AS kwh_mtd,
       parts.kvarh AS kvarh_mtd,
       CASE WHEN parts.kind = 'child' THEN parts.kvarh / NULLIF(parts.kwh, 0) END AS kvarh_per_kwh,
       100 * parts.kvarh / NULLIF((SELECT kvarh FROM tot), 0)     AS share_pct,
       CASE WHEN parts.kind = 'child' THEN parts.kvarh - p.tan * parts.kwh END AS kvarh_over_allowance,  -- NULL for unattributed
       (SELECT kvarh FROM tot)                                    AS total_kvarh_mtd,
       (SELECT kwh   FROM tot)                                    AS total_kwh_mtd
FROM parts CROSS JOIN p;

GRANT USAGE ON SCHEMA pq TO "grafReader";
GRANT SELECT ON pq.v_kvarh_headroom, pq.v_kvarh_child_mtd TO "grafReader";

-- Both views must run; the child rows must add up to the billing node; grafReader must read them.
DO $$
DECLARE n int; kwh_gap float8; h record;
BEGIN
    SELECT * INTO h FROM pq.v_kvarh_headroom;
    IF NOT FOUND THEN
        RAISE EXCEPTION '072: pq.v_kvarh_headroom returned no row';
    END IF;
    RAISE NOTICE '072: headroom as of %, pace % kWh/day (%), month-end % kWh likely',
        h.as_of_day, round(h.pace_kwh_day::numeric, 0), h.pace_basis, round(h.kwh_end_likely::numeric, 0);

    SELECT count(*) FILTER (WHERE kind = 'child'),
           abs(sum(kwh_mtd) - max(total_kwh_mtd))
      INTO n, kwh_gap FROM pq.v_kvarh_child_mtd;
    RAISE NOTICE '072: pq.v_kvarh_child_mtd has % children', n;
    IF n = 0 THEN
        RAISE EXCEPTION '072: INCOMING_PLN has no live ELECTRICITY child';
    END IF;
    IF kwh_gap > 0.001 THEN
        RAISE EXCEPTION '072: child rows differ from the billing node by % kWh', kwh_gap;
    END IF;

    IF NOT has_table_privilege('grafReader', 'pq.v_kvarh_headroom', 'SELECT')
       OR NOT has_table_privilege('grafReader', 'pq.v_kvarh_child_mtd', 'SELECT') THEN
        RAISE EXCEPTION '072: grafReader cannot select from the new views';
    END IF;
END $$;

COMMIT;

-- ============================================================================
-- Rollback (reference only)
-- ============================================================================
-- DROP VIEW pq.v_kvarh_child_mtd;
-- DROP VIEW pq.v_kvarh_headroom;
