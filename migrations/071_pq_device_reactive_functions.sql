-- Migration: 071_pq_device_reactive_functions.sql
-- Description: pq.is_schneider_pf, pq.decode_pf, pq.device_hourly, pq.device_summary and
--              pq.device_series: the read-only functions behind the `Device Information`
--              Grafana dashboard (the "Reactive Energy" tab, the PF decode, and the generic
--              series every panel reads).
-- Author: Claude (SQL drafted and tested outside this project by the user)
-- Date: 2026-12-09
-- Requires: 070_pq_kvarh_daily_view.sql
--
-- WHY
-- ---
-- Grafana's panels each copied the source switch and the Schneider PF decode. These functions
-- hold them once, for any tenant and device (arguments), in schema pq (created by 070).
--
-- Objects:
--   pq.is_schneider_pf(tenant, device)  does the meter store the -2..+2 PF register?
--   pq.decode_pf(register, is_sch)      register -> signed PF   (schneider_pf.py)
--   pq.device_hourly(tenant, device, from, to)   one row per hour: kWh, fundamental kVArh,
--                                       kVArh/kWh, PF, plus the 0.62 / 0.85 reference lines
--   pq.device_summary(tenant, device, from, to)  one row for the stat tiles
--   pq.device_series(tenant, device, from, to, quantities[], decode_pf)
--                                       the generic time series behind every panel of the
--                                       dashboard: long format (ts, qty, val), source picked here
--
-- Basis: same as pq.v_kvarh_daily / pf_report.py "fundamental" — kWh from register 124
-- forward differences (dropout rejection), Q = kWh * sqrt(1/DPF^2 - 1) with DPF = 1206
-- decoded, leading buckets count 0 kVArh. Import only. Hours are UTC-aligned, which
-- equals Asia/Jakarta hours (UTC+7, no DST).
--
-- Differences from pq.v_kvarh_daily, on purpose:
--   * buckets with a kWh interval but no usable DPF are left OUT of kVArh, kVAh, ratio
--     and PF (the view counts them as Q = 0, i.e. PF 1). `dpf_coverage_pct` says how much
--     of the hour's kWh was covered.
--   * an hour below 5 % of the device's own peak hour in the window (idle) gets NULL
--     ratio / PF, so min PF is not an idle-hour artefact; relative, so small devices
--     work too. Sums and averages still include it.
-- Same caveat as the view: telemetry_15min_agg is last(value) per bucket, so volatile
-- DPF inflates Q (see Nov 2026 anomaly).
--
-- Read-only: SELECT from telemetry_15min_agg, telemetry_data and devices; nothing is written.
-- The tariff numbers (0.85, 0.62) are constants in device_hourly, as in 070. No graph table
-- changes, so no before/after solve is needed. grafReader gets EXECUTE.

BEGIN;

DO $$
BEGIN
    IF to_regclass('pq.v_kvarh_daily') IS NULL THEN
        RAISE EXCEPTION '071: pq.v_kvarh_daily is missing (070 not applied)';
    END IF;
    IF to_regprocedure('pq.device_hourly(integer,integer,timestamptz,timestamptz)') IS NOT NULL
       OR to_regprocedure('pq.decode_pf(float8,boolean)') IS NOT NULL THEN
        RAISE EXCEPTION '071: a pq function of this migration already exists';
    END IF;
    IF to_regclass('public.telemetry_15min_agg') IS NULL
       OR to_regclass('public.telemetry_data') IS NULL
       OR to_regclass('public.devices') IS NULL THEN
        RAISE EXCEPTION '071: telemetry_15min_agg, telemetry_data or devices is missing';
    END IF;
    IF NOT EXISTS (SELECT 1 FROM pg_roles WHERE rolname = 'grafReader') THEN
        RAISE EXCEPTION '071: role grafReader is missing';
    END IF;
END $$;

-- Schneider PM2xxx / PM5xxx (same rule as schneider_pf.is_schneider_pf; PM710 is not matched)
CREATE OR REPLACE FUNCTION pq.is_schneider_pf(p_tenant integer, p_device integer)
RETURNS boolean
LANGUAGE sql STABLE AS $fn$
    SELECT COALESCE(
        (SELECT lower(trim(d.metadata -> 'device_info' ->> 'manufacturer')) = 'schneider'
            AND upper(trim(d.metadata -> 'device_info' ->> 'model')) ~ '^PM[25][0-9]{3}$'
         FROM devices d
         WHERE d.id = p_device AND d.tenant_id = p_tenant),
        FALSE)
$fn$;

-- Signed PF from the register. Schneider: 0..1 lag import, 1..2 -> 2-r (lead import),
-- -1..0 lag export, -2..-1 -> -2-r (lead export), outside -2..2 -> NULL.
-- Other brands already store plain PF: returned as is. 0 is returned as 0 ("no current");
-- display panels wrap it in NULLIF(…, 0).
CREATE OR REPLACE FUNCTION pq.decode_pf(r float8, is_sch boolean)
RETURNS float8
LANGUAGE sql IMMUTABLE PARALLEL SAFE AS $fn$
    SELECT CASE WHEN NOT COALESCE(is_sch, FALSE) THEN r
                WHEN r BETWEEN 0 AND 1        THEN r
                WHEN r > 1 AND r <= 2         THEN 2 - r
                WHEN r >= -1 AND r < 0        THEN r
                WHEN r >= -2 AND r < -1       THEN -2 - r
           END
$fn$;

CREATE OR REPLACE FUNCTION pq.device_hourly(
    p_tenant integer, p_device integer, p_from timestamptz, p_to timestamptz)
RETURNS TABLE (
    ts               timestamptz,   -- start of the hour
    kwh              float8,        -- all kWh in the hour
    kwh_covered      float8,        -- kWh in buckets that have a usable DPF
    kvarh_fund       float8,        -- fundamental kVArh (covered buckets, leading = 0)
    kvah_fund        float8,        -- fundamental kVAh  (covered buckets)
    kvarh_ratio      float8,        -- kvarh_fund / kwh_covered, NULL when idle
    pf               float8,        -- kwh_covered / kvah_fund,  NULL when idle
    ratio_limit      float8,        -- 0.62
    pf_target        float8,        -- 0.85
    dpf_coverage_pct float8
)
LANGUAGE sql STABLE AS $fn$
WITH p AS (
    SELECT 0.85::float8 AS pf_target,
           0.62::float8 AS ratio_limit,
           0.05::float8 AS dpf_floor,
           0.01::float8 AS restore_tol,
           999999::float8 AS ceiling,
           0.05::float8 AS idle_frac,      -- hour < idle_frac * peak hour => idle
           48           AS lookback_h,
           (p_from AT TIME ZONE 'UTC') AS lo,   -- bucket is naive UTC
           (p_to   AT TIME ZONE 'UTC') AS hi,
           pq.is_schneider_pf(p_tenant, p_device) AS is_sch
),
-- register 124 -> per-bucket kWh, with the lookback needed for LAG and dropout checks
d AS (
    SELECT t.bucket,
           t.aggregated_value::float8 - LAG(t.aggregated_value::float8) OVER w AS dv
    FROM telemetry_15min_agg t, p
    WHERE t.tenant_id = p_tenant AND t.device_id = p_device AND t.quantity_id = 124
      AND t.bucket >= p.lo - make_interval(hours => p.lookback_h)
      AND t.bucket <  p.hi + interval '15 minutes'
      AND t.aggregated_value <> 'NaN'
    WINDOW w AS (ORDER BY t.bucket)
),
e AS (
    SELECT bucket, dv, LAG(dv) OVER w AS prev_dv, LEAD(dv) OVER w AS next_dv
    FROM d
    WINDOW w AS (ORDER BY bucket)
),
iv AS (
    SELECT e.bucket, e.dv AS kwh
    FROM e, p
    WHERE e.bucket >= p.lo AND e.bucket < p.hi
      AND e.dv BETWEEN 0 AND p.ceiling
      AND NOT COALESCE(e.prev_dv < 0 AND abs(e.dv + e.prev_dv) <= p.restore_tol * e.dv, FALSE)
      AND NOT COALESCE(e.next_dv < 0 AND abs(e.dv + e.next_dv) <= p.restore_tol * e.dv, FALSE)
),
-- displacement PF (1206), decoded
dpf AS (
    SELECT t.bucket,
           pq.decode_pf(t.aggregated_value::float8, p.is_sch) AS pf,
           (p.is_sch AND (t.aggregated_value > 1 AND t.aggregated_value <= 2
                          OR t.aggregated_value >= -2 AND t.aggregated_value < -1)) AS lead
    FROM telemetry_15min_agg t, p
    WHERE t.tenant_id = p_tenant AND t.device_id = p_device AND t.quantity_id = 1206
      AND t.bucket >= p.lo AND t.bucket < p.hi
      AND t.aggregated_value <> 'NaN'
),
fund AS (
    SELECT i.bucket, i.kwh,
           x.pf IS NOT NULL AS has_dpf,
           CASE WHEN x.lead THEN 0.0 ELSE q.q_mag END AS kvarh_fund,
           sqrt(i.kwh ^ 2 + q.q_mag ^ 2)               AS kvah_fund
    FROM iv i
    LEFT JOIN dpf x USING (bucket)
    CROSS JOIN p
    CROSS JOIN LATERAL (
        SELECT i.kwh * sqrt(1.0 / GREATEST(p.dpf_floor, LEAST(1.0, x.pf)) ^ 2 - 1.0) AS q_mag
    ) q
),
h AS (
    SELECT (date_trunc('hour', f.bucket) AT TIME ZONE 'UTC') AS ts,
           sum(f.kwh)                                        AS kwh,
           sum(f.kwh)        FILTER (WHERE f.has_dpf)        AS kwh_covered,
           sum(f.kvarh_fund) FILTER (WHERE f.has_dpf)        AS kvarh_fund,
           sum(f.kvah_fund)  FILTER (WHERE f.has_dpf)        AS kvah_fund
    FROM fund f
    GROUP BY 1
)
SELECT h.ts, h.kwh, h.kwh_covered, h.kvarh_fund, h.kvah_fund,
       CASE WHEN h.kwh_covered > 0 AND h.kwh_covered >= p.idle_frac * max(h.kwh_covered) OVER ()
            THEN h.kvarh_fund / h.kwh_covered END,
       CASE WHEN h.kwh_covered > 0 AND h.kwh_covered >= p.idle_frac * max(h.kwh_covered) OVER ()
            THEN h.kwh_covered / NULLIF(h.kvah_fund, 0) END,
       p.ratio_limit, p.pf_target,
       100 * h.kwh_covered / NULLIF(h.kwh, 0)
FROM h CROSS JOIN p
ORDER BY h.ts
$fn$;

CREATE OR REPLACE FUNCTION pq.device_summary(
    p_tenant integer, p_device integer, p_from timestamptz, p_to timestamptz)
RETURNS TABLE (
    hours               integer,
    kwh_sum             float8,
    kvarh_sum           float8,
    kwh_avg_h           float8,   -- mean per hour, idle hours included
    kvarh_avg_h         float8,
    kvarh_ratio         float8,   -- period kVArh / kWh (covered buckets)
    pf_avg              float8,   -- energy-weighted: kWh / kVAh
    pf_max              float8,   -- of non-idle hours
    pf_min              float8,
    hours_over_limit    integer,  -- hours with kVArh/kWh > 0.62
    hours_under_target  integer   -- hours with PF < 0.85
)
LANGUAGE sql STABLE AS $fn$
    SELECT count(*)::integer,
           sum(kwh), sum(kvarh_fund),
           avg(kwh), avg(kvarh_fund),
           sum(kvarh_fund) / NULLIF(sum(kwh_covered), 0),
           sum(kwh_covered) / NULLIF(sum(kvah_fund), 0),
           max(pf), min(pf),
           (count(*) FILTER (WHERE kvarh_ratio > ratio_limit))::integer,
           (count(*) FILTER (WHERE pf < pf_target))::integer
    FROM pq.device_hourly(p_tenant, p_device, p_from, p_to)
$fn$;

-- Generic series for the dashboard panels, long format; each panel pivots the quantities it
-- wants. One place for the source switch that every panel used to copy:
--   * raw 1-minute telemetry_data (MAX per minute) when the range is <= 12 h AND still inside
--     raw retention (14 days; 13 used as margin), otherwise
--   * telemetry_15min_agg buckets. A short range older than the raw retention therefore gets
--     15-minute points instead of an empty panel.
-- p_decode_pf: the quantities are PF registers: decode (pq.decode_pf) before aggregating,
-- and 0 (no current) becomes NULL.
CREATE OR REPLACE FUNCTION pq.device_series(
    p_tenant integer, p_device integer, p_from timestamptz, p_to timestamptz,
    p_quantities integer[], p_decode_pf boolean DEFAULT FALSE)
RETURNS TABLE (ts timestamptz, qty integer, val float8)
LANGUAGE plpgsql STABLE AS $fn$
DECLARE
    v_sch boolean := p_decode_pf AND pq.is_schneider_pf(p_tenant, p_device);
BEGIN
    IF p_to - p_from > interval '12 hours' OR p_from < now() - interval '13 days' THEN
        RETURN QUERY
        SELECT (t.bucket AT TIME ZONE 'UTC'), t.quantity_id,
               CASE WHEN p_decode_pf THEN NULLIF(pq.decode_pf(t.aggregated_value::float8, v_sch), 0)
                    ELSE t.aggregated_value::float8 END
        FROM telemetry_15min_agg t
        WHERE t.tenant_id = p_tenant AND t.device_id = p_device
          AND t.quantity_id = ANY (p_quantities)
          AND t.bucket >= (p_from AT TIME ZONE 'UTC') AND t.bucket <= (p_to AT TIME ZONE 'UTC');
    ELSE
        RETURN QUERY
        SELECT (time_bucket('1 minute', t.timestamp) AT TIME ZONE 'UTC'), t.quantity_id,
               max(CASE WHEN p_decode_pf THEN NULLIF(pq.decode_pf(t.value::float8, v_sch), 0)
                        ELSE t.value::float8 END)
        FROM telemetry_data t
        WHERE t.tenant_id = p_tenant AND t.device_id = p_device
          AND t.quantity_id = ANY (p_quantities)
          AND t.timestamp >= (p_from AT TIME ZONE 'UTC') AND t.timestamp <= (p_to AT TIME ZONE 'UTC')
        GROUP BY 1, 2;
    END IF;
END
$fn$;

GRANT EXECUTE ON FUNCTION pq.is_schneider_pf(integer, integer)                       TO "grafReader";
GRANT EXECUTE ON FUNCTION pq.decode_pf(float8, boolean)                              TO "grafReader";
GRANT EXECUTE ON FUNCTION pq.device_hourly(integer, integer, timestamptz, timestamptz)  TO "grafReader";
GRANT EXECUTE ON FUNCTION pq.device_summary(integer, integer, timestamptz, timestamptz) TO "grafReader";
GRANT EXECUTE ON FUNCTION pq.device_series(integer, integer, timestamptz, timestamptz, integer[], boolean) TO "grafReader";

-- Checks. decode_pf on known registers; the functions run; grafReader can call them; and
-- over the days v_kvarh_daily covers (both ends dropped), device_hourly's kWh for the
-- billing meter equals the view's (same register, same dropout rules).
DO $$
DECLARE dev int; n int; v_kwh float8; h_kwh float8; d0 date; d1 date; s record;
BEGIN
    IF pq.decode_pf(1.2, TRUE) IS DISTINCT FROM 0.8 AND abs(pq.decode_pf(1.2, TRUE) - 0.8) > 1e-9 THEN
        RAISE EXCEPTION '071: decode_pf(1.2, schneider) is not 0.8';
    END IF;
    IF abs(pq.decode_pf(-1.5, TRUE) - -0.5) > 1e-9 OR pq.decode_pf(2.5, TRUE) IS NOT NULL
       OR pq.decode_pf(0.9, FALSE) <> 0.9 THEN
        RAISE EXCEPTION '071: decode_pf gives a wrong value';
    END IF;

    SELECT count(DISTINCT device_id), min(device_id) INTO n, dev
      FROM graph.v_device_attachment WHERE tenant_id = 3 AND node_code = 'INCOMING_PLN';
    SELECT min(day) + 1, max(day) - 1 INTO d0, d1 FROM pq.v_kvarh_daily;
    IF n = 1 AND d0 IS NOT NULL AND d1 >= d0 THEN
        SELECT sum(kwh) INTO v_kwh FROM pq.v_kvarh_daily WHERE day BETWEEN d0 AND d1;
        SELECT sum(kwh) INTO h_kwh FROM pq.device_hourly(3, dev,
            (d0::timestamp AT TIME ZONE 'Asia/Jakarta'), ((d1 + 1)::timestamp AT TIME ZONE 'Asia/Jakarta'));
        RAISE NOTICE '071: device % kWh % to %: view %, device_hourly %', dev, d0, d1, v_kwh, h_kwh;
        IF v_kwh > 0 AND abs(h_kwh - v_kwh) > 0.001 * v_kwh THEN
            RAISE EXCEPTION '071: device_hourly kWh % differs from pq.v_kvarh_daily %', h_kwh, v_kwh;
        END IF;
        SELECT * INTO s FROM pq.device_summary(3, dev,
            (d0::timestamp AT TIME ZONE 'Asia/Jakarta'), ((d1 + 1)::timestamp AT TIME ZONE 'Asia/Jakarta'));
        RAISE NOTICE '071: summary hours %, kvarh %, pf_avg %', s.hours, s.kvarh_sum, s.pf_avg;
        SELECT count(*) INTO n FROM pq.device_series(3, dev,
            (d0::timestamp AT TIME ZONE 'Asia/Jakarta'), ((d1 + 1)::timestamp AT TIME ZONE 'Asia/Jakarta'),
            ARRAY[1206], TRUE);
        RAISE NOTICE '071: device_series (15 min, PF) gave % rows', n;
    ELSE
        RAISE NOTICE '071: no single INCOMING_PLN meter or no days in the view; data check skipped';
    END IF;

    IF NOT (has_function_privilege('grafReader', 'pq.device_hourly(integer,integer,timestamptz,timestamptz)', 'EXECUTE')
        AND has_function_privilege('grafReader', 'pq.device_summary(integer,integer,timestamptz,timestamptz)', 'EXECUTE')
        AND has_function_privilege('grafReader', 'pq.device_series(integer,integer,timestamptz,timestamptz,integer[],boolean)', 'EXECUTE')
        AND has_function_privilege('grafReader', 'pq.decode_pf(float8,boolean)', 'EXECUTE')
        AND has_function_privilege('grafReader', 'pq.is_schneider_pf(integer,integer)', 'EXECUTE')) THEN
        RAISE EXCEPTION '071: grafReader cannot execute every function';
    END IF;
END $$;

COMMIT;

-- ============================================================================
-- Rollback (reference only)
-- ============================================================================
-- DROP FUNCTION IF EXISTS pq.device_series(integer, integer, timestamptz, timestamptz, integer[], boolean);
-- DROP FUNCTION IF EXISTS pq.device_summary(integer, integer, timestamptz, timestamptz);
-- DROP FUNCTION IF EXISTS pq.device_hourly(integer, integer, timestamptz, timestamptz);
-- DROP FUNCTION IF EXISTS pq.decode_pf(float8, boolean);
-- DROP FUNCTION IF EXISTS pq.is_schneider_pf(integer, integer);
