-- Migration: 069_tf630_office_meter_ev_charger.sql
-- Description: Two Schneider PM2220 meters under LVMDB_TF630, commissioned 2026-11-25: one on
--              OFFICE_2, one on a new node EV_CHARGER of a new node type EV_CHARGER.
-- Author: Claude
-- Date: 2026-11-30
-- Design: design/type-property.md ("When a new type is justified"); design/edge-type.md
-- Requires: 068_pv_ppa_tariffs.sql
--
-- WHY
-- ---
-- The site commissioned two meters on 2026-11-25, both behind the gateway 192.168.20.19 that
-- already serves meter 106 (LVMDB TF 630kVA):
--
--   LV630_Office     "LV630 Office"  Modbus slave 105  on OFFICE_2 (Office TF630kv), until now
--                                    unmetered: the solver gave it LVMDB_TF630's residual
--   LV630_EVCharger  "EV Charger"    Modbus slave 104  on a new node EV_CHARGER
--
-- Both are real changes of the plant, so everything dated here starts 2026-11-25, never
-- '-infinity': reports before that day stay as they were, and graph.change_dates (059) cuts the
-- solver's window there. No PV is on LVMDB_TF630 (site, 2026-11-30), so neither meter has the
-- double counting that 046 and 066 were about.
--
-- Devices. Production's public.devices ids are generated there and differ from dev's, so this
-- migration inserts the devices by (tenant_id, device_code) and reads each id back by that code;
-- no id appears in the file. The site team does not write to production, so the migration
-- registers them. A device_code already in use stops the migration: it would be someone else's row.
--
-- Node type. EV_CHARGER is a LOAD type, by the rule in design/type-property.md: what a reader may
-- infer differs from GENERIC_LOAD (a charger's draw follows vehicles arriving, not a schedule; its
-- node is not a charger count), and a Brick class fits it. It carries GENERIC_LOAD's optional
-- properties and nothing more: no reader needs a charger-only property yet. SUPPLY_LV already
-- accepts a LOAD (class) under a MAIN_LV_BOARD, so no endpoint rule changes. Brick 1.4 (the parsed
-- TTL, checked 2026-11-30) has Electric_Vehicle_Charging_Station <: Electrical_Equipment; our
-- nodes are feeders to a charger or a group, so the match is CLOSE.
--
-- Category. The new node is Utilities (user, 2026-11-30). OFFICE_2 keeps its Production row (058).
--
-- Cost. Both devices map to tenant 3's PLN_MAIN (public.utility_sources is per tenant: tenant 4 has
-- its own PLN_MAIN under another id) from 2026-11-25, as every other priced meter, so the cost
-- refresh does not price them at 0 (068's lesson for devices 167 and 168).
--
-- Expect: OFFICE_2 = its own meter from 2026-11-25, and LVMDB_TF630's residual falls by it. On dev
-- the telemetry ends before 2026-11-25, so section 3 proves the other direction: nothing before
-- the commissioning date moves.

\set ON_ERROR_STOP on

-- ============================================================================
-- 1. Evidence (read-only)
-- ============================================================================

\echo ''
\echo '=== 1.1 OFFICE_2 and its feeder ==='
SELECT n.node_code, n.node_type, p.node_code AS parent
FROM graph.node n
JOIN graph.edge e ON e.to_node_id = n.id AND e.is_active AND e.effective_from <= CURRENT_DATE
                 AND (e.effective_to IS NULL OR e.effective_to >= CURRENT_DATE)
JOIN graph.node p ON p.id = e.from_node_id
WHERE n.tenant_id = 3 AND n.node_code = 'OFFICE_2';
-- expect one row: OFFICE_2, GENERIC_LOAD, LVMDB_TF630

\echo ''
\echo '=== 1.2 Meters on the gateway 192.168.20.19 ==='
SELECT id, device_code, metadata->'data_concentrator'->>'slave_id' AS slave_id
FROM public.devices
WHERE metadata->'data_concentrator'->>'ip_address' = '192.168.20.19' ORDER BY id;
-- expect no slave 104 or 105, and neither LV630_Office nor LV630_EVCharger

\echo ''
\echo '=== 1.3 Meter 106 (LVMDB_TF630): the quantity set the new meters copy ==='
SELECT m.quantity_id, q.quantity_code
FROM graph.measurement m JOIN public.devices d ON d.id = m.device_id
LEFT JOIN public.quantities q ON q.id = m.quantity_id
WHERE d.tenant_id = 3 AND d.device_code = 'LV630' AND m.is_active AND m.effective_to IS NULL
ORDER BY 1;
-- expect 8 rows


-- ============================================================================
-- 2. Change
-- ============================================================================

BEGIN;

-- Checks before changing anything
DO $$
DECLARE
    n INT;
BEGIN
    SELECT count(*) INTO n FROM public.devices
    WHERE tenant_id = 3 AND device_code IN ('LV630_Office', 'LV630_EVCharger');
    IF n <> 0 THEN
        RAISE EXCEPTION '069: a device_code already exists (% rows)', n;
    END IF;
    SELECT count(*) INTO n FROM public.devices
    WHERE metadata->'data_concentrator'->>'ip_address' = '192.168.20.19'
      AND metadata->'data_concentrator'->>'slave_id' IN ('104', '105');
    IF n <> 0 THEN
        RAISE EXCEPTION '069: slave 104 or 105 is already on 192.168.20.19';
    END IF;
    SELECT count(*) INTO n FROM graph.node
    WHERE tenant_id = 3 AND node_code IN ('EV_CHARGER', 'OFFICE_2', 'LVMDB_TF630')
      AND is_active AND effective_from <= CURRENT_DATE
      AND (effective_to IS NULL OR effective_to >= CURRENT_DATE);
    IF n <> 2 THEN
        RAISE EXCEPTION '069: expected OFFICE_2 and LVMDB_TF630 in effect and no EV_CHARGER, found % of the three', n;
    END IF;
    IF EXISTS (SELECT 1 FROM graph.node_type WHERE code = 'EV_CHARGER') THEN
        RAISE EXCEPTION '069: node type EV_CHARGER already exists';
    END IF;
    SELECT count(*) INTO n FROM graph.measurement m
    JOIN public.devices d ON d.id = m.device_id
    WHERE d.tenant_id = 3 AND d.device_code = 'LV630' AND m.is_active AND m.effective_to IS NULL;
    IF n <> 8 THEN
        RAISE EXCEPTION '069: expected 8 live measurement rows on meter 106, found %', n;
    END IF;
    SELECT count(*) INTO n FROM public.utility_sources WHERE tenant_id = 3 AND source_code = 'PLN_MAIN';
    IF n <> 1 THEN
        RAISE EXCEPTION '069: expected one utility source PLN_MAIN for tenant 3, found %', n;
    END IF;
END
$$;

-- Before-state for the self-test: everything the sankey shows for October 2026, and the gaps
CREATE TEMP TABLE _before ON COMMIT DROP AS
SELECT * FROM graph.sankey(3, '2026-10-01', '2026-10-31', p_node_detail => TRUE);
CREATE TEMP TABLE _gaps_before ON COMMIT DROP AS
SELECT count(*) FILTER (WHERE status = 'MISSING') AS missing FROM graph.v_property_gaps;
CREATE TEMP TABLE _edge_gaps_before ON COMMIT DROP AS
SELECT count(*) AS n FROM graph.v_edge_gaps;

-- 2.1 The devices
INSERT INTO public.devices (tenant_id, device_code, device_name, device_type, display_name, is_active, status, metadata)
VALUES
    (3, 'LV630_Office', 'LV630 Office', 'Power Meter', 'LV630 Office', TRUE, 'ONLINE',
     '{"device_info": {"model": "PM2220", "manufacturer": "Schneider"},
       "communication": {"protocol": "Modbus TCP"},
       "data_concentrator": {"port": 502, "slave_id": 105, "ip_address": "192.168.20.19"}}'::jsonb),
    (3, 'LV630_EVCharger', 'EV Charger', 'Power Meter', 'EV Charger', TRUE, 'ONLINE',
     '{"device_info": {"model": "PM2220", "manufacturer": "Schneider"},
       "communication": {"protocol": "Modbus TCP"},
       "data_concentrator": {"port": 502, "slave_id": 104, "ip_address": "192.168.20.19"}}'::jsonb);

-- 2.2 The node type, its properties and its Brick alignment
INSERT INTO graph.node_type (code, node_class, parent_code, name, description) VALUES
    ('EV_CHARGER', 'LOAD', NULL, 'EV charger',
     'Electric vehicle charging: one charger, a bay or a group of chargers on one feed. An electrical '
     'load whose draw follows vehicles arriving and charging, not a production schedule, so it is '
     'low overnight and uneven by day. A node is a metered feed, not a charger count: do not infer '
     'how many chargers or vehicles it serves, their rating, or whether they are AC or DC. Which '
     'area it serves, if relevant, is its category.');

INSERT INTO graph.type_property (node_type, attr_key, requirement)
SELECT 'EV_CHARGER', attr_key, requirement FROM graph.type_property WHERE node_type = 'GENERIC_LOAD';

INSERT INTO graph.vocabulary_alignment (kind, code, scheme, scheme_version, uri, match, checked_on, note)
VALUES ('NODE_TYPE', 'EV_CHARGER', 'BRICK', '1.4.2',
        'https://brickschema.org/schema/Brick#Electric_Vehicle_Charging_Station', 'CLOSE', '2026-11-30',
        '<: Electrical_Equipment (parsed from the 1.4 TTL); our node is a metered feed to a charger or a group, not necessarily one station.');

-- 2.3 The node, its feeder and its category
INSERT INTO graph.node (tenant_id, node_code, node_name, node_class, node_type, attrs, effective_from)
VALUES (3, 'EV_CHARGER', 'EV Charger', 'LOAD', 'EV_CHARGER', '{}'::jsonb, '2026-11-25');

INSERT INTO graph.edge (tenant_id, from_node_id, to_node_id, utility_code, edge_class, edge_type, effective_from)
SELECT 3, p.id, c.id, 'ELECTRICITY', 'FEEDER', 'SUPPLY_LV', '2026-11-25'
FROM graph.node p, graph.node c
WHERE p.tenant_id = 3 AND p.node_code = 'LVMDB_TF630'
  AND c.tenant_id = 3 AND c.node_code = 'EV_CHARGER';

INSERT INTO graph.node_category (tenant_id, node_id, category_id, weight, effective_from)
SELECT 3, n.id, c.id, 1.0, '2026-11-25'
FROM graph.node n, graph.category c
WHERE n.tenant_id = 3 AND n.node_code = 'EV_CHARGER'
  AND c.tenant_id = 3 AND c.taxonomy_code = 'FUNCTIONAL' AND c.category_code = 'UTILITIES';

-- 2.4 The measurements: meter 106's quantity set on each new meter
INSERT INTO graph.measurement (tenant_id, node_id, device_id, quantity_id, utility_code, multiplier, role, effective_from)
SELECT 3, n.id, nd.id, m.quantity_id, m.utility_code, m.multiplier, m.role, '2026-11-25'
FROM (VALUES ('OFFICE_2', 'LV630_Office'), ('EV_CHARGER', 'LV630_EVCharger')) AS pair(node_code, device_code)
JOIN graph.node n ON n.tenant_id = 3 AND n.node_code = pair.node_code
JOIN public.devices nd ON nd.tenant_id = 3 AND nd.device_code = pair.device_code
JOIN public.devices ref ON ref.tenant_id = 3 AND ref.device_code = 'LV630'
JOIN graph.measurement m ON m.device_id = ref.id AND m.is_active AND m.effective_to IS NULL;

-- 2.5 The cost mapping
INSERT INTO public.device_utility_mappings
    (device_id, utility_source_id, mapping_type, priority_order, allocation_percentage, effective_from, is_active, created_by)
SELECT d.id, s.id, 'CONSUMPTION', 1, 100.00, '2026-11-25', TRUE, 'MIGRATION_069'
FROM public.devices d, public.utility_sources s
WHERE d.tenant_id = 3 AND d.device_code IN ('LV630_Office', 'LV630_EVCharger')
  AND s.tenant_id = 3 AND s.source_code = 'PLN_MAIN';


-- ============================================================================
-- 3. Self-test
-- ============================================================================

-- Nothing before the commissioning date moves: the whole October sankey is row for row the same
CREATE TEMP TABLE _after ON COMMIT DROP AS
SELECT * FROM graph.sankey(3, '2026-10-01', '2026-10-31', p_node_detail => TRUE);

DO $$
DECLARE
    n INT;
    miss_b BIGINT;
    miss_a BIGINT;
    eg_b BIGINT;
BEGIN
    SELECT count(*) INTO n FROM (
        (SELECT * FROM _before EXCEPT SELECT * FROM _after)
        UNION ALL
        (SELECT * FROM _after EXCEPT SELECT * FROM _before)) x;
    IF n <> 0 THEN
        RAISE EXCEPTION '069: % sankey rows for October 2026 differ after the change', n;
    END IF;

    -- the graph in effect the day before and from the commissioning day
    SELECT count(*) INTO n FROM graph.node
    WHERE tenant_id = 3 AND node_code = 'EV_CHARGER' AND is_active
      AND effective_from <= DATE '2026-11-24' AND (effective_to IS NULL OR effective_to >= DATE '2026-11-24');
    IF n <> 0 THEN RAISE EXCEPTION '069: EV_CHARGER is in effect before 2026-11-25'; END IF;
    SELECT count(*) INTO n FROM graph.node
    WHERE tenant_id = 3 AND node_code = 'EV_CHARGER' AND is_active
      AND effective_from <= DATE '2026-11-25' AND (effective_to IS NULL OR effective_to >= DATE '2026-11-25');
    IF n <> 1 THEN RAISE EXCEPTION '069: EV_CHARGER is not in effect on 2026-11-25'; END IF;

    -- each new meter has 8 measurement rows, none before 2026-11-25
    SELECT count(*) INTO n FROM graph.measurement m JOIN public.devices d ON d.id = m.device_id
    WHERE d.tenant_id = 3 AND d.device_code IN ('LV630_Office', 'LV630_EVCharger')
      AND m.effective_from = '2026-11-25' AND m.is_active;
    IF n <> 16 THEN RAISE EXCEPTION '069: expected 16 new measurement rows, found %', n; END IF;
    SELECT count(*) INTO n FROM graph.measurement m JOIN public.devices d ON d.id = m.device_id
    WHERE d.tenant_id = 3 AND d.device_code IN ('LV630_Office', 'LV630_EVCharger')
      AND m.effective_from <> '2026-11-25';
    IF n <> 0 THEN RAISE EXCEPTION '069: a new measurement row starts on another day'; END IF;

    -- the new meters are the only ones on OFFICE_2 and EV_CHARGER
    SELECT count(DISTINCT m.device_id) INTO n FROM graph.measurement m
    JOIN graph.node nd ON nd.id = m.node_id
    WHERE nd.tenant_id = 3 AND nd.node_code IN ('OFFICE_2', 'EV_CHARGER') AND m.is_active;
    IF n <> 2 THEN RAISE EXCEPTION '069: expected 2 devices on OFFICE_2 and EV_CHARGER, found %', n; END IF;

    -- no new gaps
    SELECT g.n INTO eg_b FROM _edge_gaps_before g;
    IF (SELECT count(*) FROM graph.v_edge_gaps) <> eg_b THEN
        RAISE EXCEPTION '069: v_edge_gaps changed';
    END IF;
    SELECT missing INTO miss_b FROM _gaps_before;
    SELECT count(*) FILTER (WHERE status = 'MISSING') INTO miss_a FROM graph.v_property_gaps;
    IF miss_a <> miss_b THEN
        RAISE EXCEPTION '069: v_property_gaps MISSING rows % -> %', miss_b, miss_a;
    END IF;

    -- the sankey still balances over the one commissioning week the data can't reach: structure only
    SELECT count(*) INTO n FROM public.device_utility_mappings u JOIN public.devices d ON d.id = u.device_id
    WHERE d.tenant_id = 3 AND d.device_code IN ('LV630_Office', 'LV630_EVCharger') AND u.is_active;
    IF n <> 2 THEN RAISE EXCEPTION '069: expected 2 cost mappings, found %', n; END IF;
END
$$;

\echo ''
\echo '=== 3.1 The new rows ==='
SELECT d.id AS device_id, d.device_code, d.device_name,
       d.metadata->'data_concentrator'->>'ip_address' AS ip,
       d.metadata->'data_concentrator'->>'slave_id' AS slave, n.node_code, count(*) AS quantities
FROM graph.measurement m
JOIN public.devices d ON d.id = m.device_id
JOIN graph.node n ON n.id = m.node_id
WHERE d.tenant_id = 3 AND d.device_code IN ('LV630_Office', 'LV630_EVCharger')
GROUP BY 1, 2, 3, 4, 5, 6 ORDER BY 2;
-- expect LV630_EVCharger -> EV_CHARGER (slave 104) and LV630_Office -> OFFICE_2 (slave 105), 8 each

\echo ''
\echo '=== 3.2 LVMDB_TF630 children in effect on 2026-11-25 ==='
SELECT c.node_code, c.node_type, nc.category_code
FROM graph.edge e
JOIN graph.node p ON p.id = e.from_node_id AND p.node_code = 'LVMDB_TF630' AND p.tenant_id = 3
JOIN graph.node c ON c.id = e.to_node_id
LEFT JOIN LATERAL (SELECT cat.category_code FROM graph.node_category x
                   JOIN graph.category cat ON cat.id = x.category_id
                   WHERE x.node_id = c.id AND x.is_active LIMIT 1) nc ON TRUE
WHERE e.is_active AND e.effective_from <= DATE '2026-11-25'
  AND (e.effective_to IS NULL OR e.effective_to >= DATE '2026-11-25')
ORDER BY 1;
-- expect EV_CHARGER (UTILITIES), LIGHTING_MAIN, OFFICE_2 (PRODUCTION), TWIST_PANEL, WTP_1

COMMIT;

-- ============================================================================
-- Rollback (reference only)
-- ============================================================================
-- DELETE FROM public.device_utility_mappings WHERE created_by = 'MIGRATION_069';
-- DELETE FROM graph.measurement WHERE device_id IN (SELECT id FROM public.devices WHERE tenant_id = 3 AND device_code IN ('LV630_Office', 'LV630_EVCharger'));
-- DELETE FROM graph.node WHERE tenant_id = 3 AND node_code = 'EV_CHARGER';   -- its edge and category cascade
-- DELETE FROM graph.vocabulary_alignment WHERE kind = 'NODE_TYPE' AND code = 'EV_CHARGER';
-- DELETE FROM graph.type_property WHERE node_type = 'EV_CHARGER';
-- DELETE FROM graph.node_type WHERE code = 'EV_CHARGER';
-- DELETE FROM public.devices WHERE tenant_id = 3 AND device_code IN ('LV630_Office', 'LV630_EVCharger');
