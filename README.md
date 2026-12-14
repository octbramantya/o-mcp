# o-mcp — ontology, topology, and the MCP server over them

The vocabulary and the plant model for tenant 3 of the **valkyrie** database, and the base
for an MCP server that exposes the plant rather than the schema.

Moved here from `../prs_diags/docs/` on **2026-10-01**. Every path reference in the moved
files was rewritten, in both directions; nothing points at a stale location.

## What is here

| path | what it is |
|---|---|
| `design/graph-sankey.md` | `graph.sankey`: a sankey that names no device or node, solved on the graph and rolled up the category tree; the September 2026 reconcile that led to 046–052 (§9) and the build (§10) |
| `grafana/graph-sankey/` | the Grafana panels over `graph.sankey` (Business Charts) and `graph.sankey_diagnostics` (table): the queries, the panel code, and how to install them beside the old panel. Energy only: the functions have no cost mode since 062 |
| `design/graph-network-design.md` | the base topology: `graph.node` / `graph.edge`, the solver (`solve_flow`, `get_node_quantity`, `get_sankey_flow`), node and edge classes, the migration phasing |
| `design/type-property.md` | node ontology — `node_type`, `graph.property`, `type_property`, `v_property_gaps`. Applied as migrations 025 and 026 |
| `design/edge-type.md` | edge ontology — `edge_type`, `edge_type_endpoint`, `carries_flow`, `v_edge_gaps`. Applied as migrations 027–030 |
| `design/draft_load_types.csv` | the reviewed node-typing worksheet, source of truth for migration 030 |
| `design/node_type_descriptions.csv` | the reviewed rewrite of 15 one-line node type descriptions: current, proposed, the basis of each claim, and notes. Source of truth for migration 042 |
| `design/quantity_terms.csv` | the quantity vocabulary worksheet: code, unit, reading and description for each quantity the meters report. Source of truth for migration 037 |
| `design/graph-*.csv`, `graph-seed-v1.csv` | hand-authored topology seeds (electricity, water) |
| `design/trafo_tenant_3.csv`, `capbank_tenant_3.csv`, `draft_current_ratings*.csv` | site surveys that feed node properties |
| `reference/wtp-pid.xml` | the water P&ID (draw.io), source for the water graph |
| `reference/graph_sankey_{assigned,categories,orphan}.csv` | category assignment and the orphan review export |
| `reference/production_nodes.csv` | node → device → department mapping |
| `migrations/` | every migration that touches the `graph` schema (and 068 and 069, which also write `public`: the PV tariffs, two meters; 070 adds a view in a new schema, `pq`, 071 five functions in it, and 072 two forecast views): `008–013`, `016–021`, `023–072`, plus `028_pre_solver_bodies.sql` (an undo helper, never run forward) and `rollback_graph.sql` |
| `tools/dev_refresh.sh` | rebuilds the dev database from production: all structure, the data of `graph`, `public.devices`, `public.quantities`, `public.tenant_shift_periods`, the tariffs (`public.utility_sources`, `utility_rates`, `device_utility_mappings`, since 068), `frontend.tenant` (the rest of `frontend` as structure only), the roles' per-database settings, and optionally one window of telemetry and `daily_energy_cost_summary`, and up to 2 days of minute `telemetry_data` (`--raw`) |
| `tools/migrate.sh` | applies migrations one at a time and records each in the target database's ledger, `graph.schema_migration`. See "Databases and migrations" |
| `tools/gen_030.py` | renders migration 030 from `design/draft_load_types.csv`. Regenerate; never hand-edit the `.sql` |
| `tools/gen_037.py` | renders migration 037 from `design/quantity_terms.csv`. Same rule |
| `tools/gen_042.py` | renders migration 042 from `design/node_type_descriptions.csv`. Same rule |
| `tools/validate_brick.py` | checks Brick class names against a downloaded Brick TTL |
| `tools/sld.py`, `tools/sld.sql` | draws a single-line diagram (SVG) of one node down to `--depth` levels at `--as-of`, from the effective window. Read-only; output goes to `logs/<label>/`. `--save-json` writes the data as an `o-mcp/subgraph` v1 document; `--no-legend` leaves the legend out; `--rows`/`--feeder-rows` leave room for figures at each node and feeder and `--anchors` writes where each goes (`design/frontend.md` §5) |
| `design/subgraph-v1.schema.json` | the definition of the `o-mcp/subgraph` v1 format (JSON Schema, a description on every field). The MCP topology tools' `outputSchema` |
| `design/subgraph-format.md` | the same format explained: guarantees, findings, and the versioning rule |
| `design/mcp-tools.md` | drafts for the MCP server: the `plant_section` and `plant_vocabulary` tools' descriptions and input schemas, how a model learns what a response means, and where each ontology description comes from |
| `design/mcp-tenancy.md` | one Hermes agent per tenant: the authorization layers that keep each agent to its tenant, a database role per tenant enforced by Postgres, and what that changes in migration 043 (proposed, decisions open) |
| `design/mcp-catalogue.md` | every tool the MCP server is expected to need, by layer (vocabulary, topology, instruments, values, analysis), how their discovery is staggered (by release, not at run time), and what it shares with the frontend's API (§6) |
| `design/frontend.md` | the custom frontend that replaces Grafana in the long run: dashboard time range and refresh, snapping tiles, one tenant per user plus an admin group, each user's own dashboards in a `frontend` schema, database pooling through one shared API, and the monorepo layout (decided 2026-10-22; its database side built as 059–061) |
| `design/frontend-review.md` | the handover for the review and redesign of `web/` slices 1–3: where the work stands, how to run the frontend against production's data (`.env.api`) and the checks against dev (`.env.api-dev`), known gaps, and the log of questions and answers |
| `tools/check_subgraph.py` | checks v1 documents against the schema, strictly: `uv run --no-project --with jsonschema tools/check_subgraph.py doc.json` |
| `server/` | the MCP server, phases 1 and 2: `plant_vocabulary`, `plant_find`, `plant_section`, `node_meters`, `meter_readings`, `node_value`, one module each in `server/tools/` (each holds the tool's description and input schema). Run against dev: `O_MCP_TOKEN=… O_MCP_BIND=127.0.0.1:8765 O_MCP_TENANT=3 O_MCP_TZ=Asia/Jakarta uv run python -m server --env-file .env` (`--phase 1` for the topology tools only). Keys in `.env.example` |
| `design/{vocabulary,nodelist,meters,readings,values}-v1.schema.json` | the output formats of the other five tools, under the same rules as `o-mcp/subgraph` |
| `design/devicelist-v1.schema.json` | `o-mcp/devicelist` v1, the Reference view's index: every device of the register, where the model reads it and what it reported in the last day (`GET /api/devices`, `plant/devices.py`; no MCP tool yet) |
| `design/aggregate-v1.schema.json` | `o-mcp/aggregate` v1, the frontend's Aggregate widget: one quantity across several nodes, a total per node or each meter's minimum, mean, 95th percentile and maximum (`GET /api/aggregate`; no MCP tool yet) |
| `server/tests/` | `uv run pytest`; with `O_MCP_TEST_ENV=.env O_MCP_TEST_WINDOW=START:END` (and `O_MCP_TENANT`, `O_MCP_TZ`) also every tool against dev, each result checked strictly against its schema |
| `plant/` | the plant queries shared by `server/` and `api/`: time windows, node resolution, the vocabulary, solving a value over a window cut at plant changes, and the finder, section, meters, device list and readings queries (`design/frontend.md` §9) |
| `api/` | the frontend's HTTP API (`design/frontend.md` §7): log-in, sessions, the tenant switch and the super admin's accounts, against `frontend.*` as `frontend_api`; users' own dashboards, read-only to an admin; a pool per tenant role, `GET /api/values` at minute, 15-minute or daily resolution, `GET /api/aggregate` (`api/aggregate.py`), the finder, section, meters, readings, sankey and diagnostics routes on the MCP tools' queries, the device list (`GET /api/devices`), a node's last readings and many nodes' at once (`GET /api/now/nodes`), the data's status and the sankey's category tree (`api/reads.py`), and each account's starred nodes. Plant answers are cached until the data they read moves (`api/cache.py`, `api/fresh.py`). `uv run python -m api --env-file FILE serve`; the first account: `… create-super-admin EMAIL`. Keys in `.env.example` |
| `api/tests/` | `uv run pytest`; with `O_API_TEST_ENV=FILE` (frontend_api's log-in and dev's superuser, which removes the test's accounts) also the log-in, session, tenant, account, dashboard, value and plant-read flows against dev, each plant answer checked strictly against its schema |
| `web/` | the frontend (React, Vite, TypeScript; `design/frontend.md` §4, §5): log-in, the site switch, the super admin's accounts, users' dashboards on a 24-column grid with one time range and refresh, channels, eight widgets on the API's plant routes (Compare since 2026-10-28; Readings draws each unit on its own axis or panel, `src/widgets/chart.ts`), data health in the bottom bar, an Activity Bar and resizable side bar on every page of a site to find, browse by category or star nodes, and a Reference view that looks up a node, device or quantity as of today (Node information and Meters, merged and moved out of the canvas on 2026-10-30, `src/frame/`), a single-line diagram (`src/widgets/sld.ts`, `tools/sld.py`'s drawing, compared with it by `npm test`) with an optional total at each node over the range and up to three readings at its end, each meter's on its node or feeder, exported as one SVG (since 2026-11-02), one widget in full screen with a settings panel beside it in edit mode (`src/dashboards/FullScreen.tsx`, decision 31, since 2026-11-09), a drag on Readings and Compare zooming the dashboard's range, with ↶ back (decision 32, since 2026-11-09), and export and import as JSON. Every control with behaviour of its own (popovers, menus, selects, the node combobox, search, toggles, dialogs, folds, tooltips, the calendar) is React Aria Components behind `src/ui/`, styled by `src/styles.css` alone (`design/frontend.md` decision 30, since 2026-11-02). `cd web && npm install && npm run dev` with the API on `O_API_BIND`; `npm test` runs the unit tests; `npm run types` regenerates `src/types/formats/` from the `design/*-v1.schema.json` files |
| `tools/web_check.py` | drives the frontend in a headless browser against dev, from log-in to a saved dashboard, stars, the category tree, the diagram, an exported and imported dashboard, Readings widgets' shared tooltip, the side bar's Reference view (a node, a device, a quantity, Back, search, ⓘ from Find) and a retired widget's placeholder, Readings' dual axis and panels beside two Compare widgets, the single-line diagram with energy at each of 121 nodes and a meter's readings on its feeder, exported as one SVG, the React Aria controls by keyboard and at a 400 px screen, one widget in full screen with its settings panel, and drag to zoom with ↶ back, and reports console errors, failed API calls and widget errors: `uv run --with playwright python tools/web_check.py --env-file .env.api` with the API and `npm run dev` running. Creates and removes its own accounts; screenshots in `logs/web-check/` |
| `design/dashboard-v1.schema.json` | the saved dashboard's document, `o-mcp/dashboard` v1, checked by the API on every save |
| `tools/deploy_server.sh`, `deploy/o-mcp.service` | deploys a pushed commit of the server to a tenant's agent instance over SSH-over-SSM (`tools/deploy_server.sh hermes-prs --confirm hermes-prs`): a release per commit under `/opt/o-mcp`, the systemd unit, a `/healthz` check and rollback. Never writes `/etc/o-mcp/env` |
| `tools/deploy_hermes.sh`, `deploy/hermes-gateway.service`, `deploy/hermes-managed.yaml`, `deploy/hermes-SOUL.md` | installs Hermes Agent's Telegram gateway on the same instance (`tools/deploy_hermes.sh hermes-prs --confirm hermes-prs`): a pinned Hermes release built without its installer, the settings the agent may not change (model, toolsets, allowlist) in Hermes's managed scope, the agent's standing instructions, and a sandboxed unit. Never writes the bot token or `/etc/hermes/.env` (the Telegram user IDs) |
| `tools/hermes_toolcheck.py` | run by `deploy_hermes.sh` on the host before the gateway starts: the tools the model gets on Telegram must be exactly the six plant tools and memory, through the gateway's own config loader |
| `tools/mcp_smoke.py` | calls a running server over HTTP as a client does, prints the size of `tools/list`, and checks every answer: `O_MCP_URL=… O_MCP_TOKEN=… uv run python tools/mcp_smoke.py --window START END` |

## What stayed in `../prs_diags`

**Migrations `001–007`, `014`, `015`, `022`** and `rollback.sql` / `rollback_demand_daily.sql`:
the `prs` schema, the legacy drops and `public.demand_daily`. The graph migrations moved here
on 2026-10-01 (see `../prs_diags/docs/database/MOVED.md`). **The numbering is still one
sequence across both folders**: a new migration takes the next number after the highest in
*both* `migrations/` folders, so the two never both hold the same number.

Also left behind, because they are not ontology: the general valkyrie reference
(`docs/database/README.md`, `public-views.md`, `public-functions.md`, `schema/`), the
maintenance and cleanup notes, the Grafana/Sankey visualisation docs
(`docs/prs/sankey*.md`), and `scripts/` — `graph_seed_export.py` and `wages_sync.py` are
graph authoring tools but they import `scripts/db.py`, so they move only together with it.

## Current state of the model (dev and production, 2026-11-11)

Tenant 3, after migration 068, on dev and production alike. Migrations 031–042 were rehearsed
on a fresh copy of production and replayed there on 2026-10-07 (below); production's ledger
starts with `baseline 030`. Backup taken first: `logs/prod/graph_backup_pre031.20261007-113054.dump`.
Migrations 046–056 were applied to production on 2026-10-19, 057 the same day, and 058–062 on
2026-10-22, 063–065 on 2026-10-27, 066 on 2026-11-09 and 067–068 on 2026-11-11 (below).

- **188 nodes and 192 edges in effect** (190 and 227 rows; 223 edges have `is_active`).
  Every node carries a `node_type`; `graph.v_edge_gaps` is empty. 97 nodes are metered (103
  devices); the solver resolves the rest.
- **Ontology:** 7 node classes (`SOURCE / BUS / CONVERSION / TREATMENT / STORAGE / LOAD / SINK`),
  27 node types (2 abstract, `SWITCHBOARD` and `WATER_TREATMENT`, parents of 8 subtypes),
  3 edge classes, 11 edge types with 77 endpoint rules, and 27 properties on 90 type links
  (13 REQUIRED). Classes, types and properties are tables with a description each; endpoint
  rules, attrs and abstract types are checked by trigger.
- **Vocabularies:** 34 Brick/SAREF alignment rows (`graph.vocabulary_alignment`), 97 quantity
  terms (`graph.quantity_term`), 10 solver rules (`graph.quantity_rule`), 1 alias and 1 derived
  quantity (`PF_TRUE`).
- `graph.v_property_gaps` holds **31 MISSING** rows — the site-check list (`rated_kw` 17,
  `main_breaker_a` 11, `nominal_v` 3). Each names a reader in `used_by`; a property is REQUIRED
  only if a real reader needs it.
- `site_status`: 4 nodes `inactive` (`LVMDB_TEXTURE`, `HEATER_8`, `AIR_DRYER`, `CB_MDP3`),
  10 `normal`, all capacitor banks.
- Known-wrong on purpose: `AIR_DRYER` is typed `AIR_COMPRESSOR`. See `design/edge-type.md` §9.
- Open:
  - 7 electrical nodes have more than one live feeder, each a transformer plus PV or the gas
    engine, as drawn. The 18 Texture loads fed from both Texture boards were settled by 049/050
    (`LVMDB_TEXTURE` out of service since 2026-05-11).
  - `WASTEWATER_TREATMENT`, `WATER_OUTFALL` and `RECYCLE_CUT` have no alignment row (added after 031).
- `tx_impedance_pct` is empty on all 12 boards and OPTIONAL, which is why harmonics uses a
  blanket strict 5% TDD instead of per-board IEEE 519 limits.

## Migrations 031–042 (on production since 2026-10-07)

`graph.property.external_ref` for `tx_equipment_code` held
`docs/database/design/trafo_tenant_3.csv`. Migration 031 (**applied on dev
2026-10-01, on production 2026-10-07**) moves Brick and SAREF references into
`graph.vocabulary_alignment` and corrects that path to `design/trafo_tenant_3.csv`, relative to
this repository.

Migration 032 (**applied on dev 2026-10-01, on production 2026-10-07**) retires the unused
`DISTRIBUTION` node class: a level below a bus is a node type (`SUB_BOARD`), never a class.
`design/subgraph-v1.schema.json` already lists the five classes.

Migration 033 (**applied on dev 2026-10-01, on production 2026-10-07**) gives classes a table each,
`graph.node_class` (5) and `graph.edge_class` (3: `FEEDER`, `PIPE`, `COMPENSATION`), with a
description per class, turns the four class checks into foreign keys, retires the five edge
classes nothing ever used, and checks endpoint rules by trigger.

Migration 034 (**applied on dev 2026-10-01, on production 2026-10-07**) adds the node class `TREATMENT`
and moves `WATER_TREATMENT` and its four subtypes, with their nodes, out of `CONVERSION`, which
now means only a change of utility (compressor, boiler).

Migrations 035 and 036 (**applied on dev 2026-10-01, on production 2026-10-07**) add the node class
`SINK` (where the utility leaves the graph unconsumed), narrow `LOAD`, and redraw the water exits:
the two IPALs become `WASTEWATER_TREATMENT` with an outfall each, `WTP1_OVR` an outfall,
`WTP1_REUSE` a `RECYCLE_CUT` re-entering at `WTP1_RAN`, and `WTP1_WJL_REC` the tank it is,
now feeding Tandon Bio. 035 also deletes the 11 dead `SUPPLY_LV` rules that let a `LOAD`
feed something.

Migration 037 (**applied on dev 2026-10-02, on production 2026-10-07**) adds `graph.quantity_term`,
the vocabulary for metered quantities: a readable code, a unit, `COUNTER` or `SAMPLE`, and a
description for the 96 quantities tenant 3's meters report plus air (5932). `public.quantities`
(ported from Schneider PME) is untouched. Every `quantity_rule` must now have a term, and
`derived_quantity` gains a unit and description. Units were checked against telemetry where
possible (`unit_basis`): the harmonic magnitudes and "THD RMS Current" are percent of the
fundamental, not amperes, and Schneider power factor is quadrant-encoded on -2..2.

Migration 038 (**applied on dev 2026-10-02, on production 2026-10-07**) dates the retirement of
`MC302_BARU` and `MC303_BARU` (retired 2026-09-28, so `effective_to = 2026-09-27`, the last
day in service), replacing the `'-infinity'` that had marked real equipment as never true, and
makes `v_property_gaps` filter the effective window.

Migration 039 (**applied on dev 2026-10-05, on production 2026-10-07**) makes `site_status` and
`site_status_as_of` OPTIONAL on every equipment type (all but `RECYCLE_CUT`; still REQUIRED on
capacitor banks) and records `LVMDB_TEXTURE`, `HEATER_8` and `AIR_DRYER` as `inactive` as of
2026-10-02: deliberately turned off on site, kept whole in the graph. The status is kept by
hand, so the MCP server pairs it with each device's last reading (`design/mcp-tools.md`, gap 5).

Migration 040 (**applied on dev 2026-10-05, on production 2026-10-07**) deletes `quantity_rule` 2097
(THD current phase A) and its 99 measurement rows. The solver rolled it up as the RSS of the
children's percentages, which ignores their currents, ran into sources, and used phase A only.
Harmonic current is assessed per device and per phase by `harmonics_report.py` and Grafana.

Migration 041 (**applied on dev 2026-10-05, on production 2026-10-07**) adds
`graph.node_type.is_abstract`, TRUE on `SWITCHBOARD` and `WATER_TREATMENT`. A trigger refuses an
abstract type on a node, and another refuses making a type abstract while nodes use it.

Migration 042 (**applied on dev 2026-10-06, on production 2026-10-07**) replaces the 15 node type
descriptions that restated the name, rendered by `tools/gen_042.py` from
`design/node_type_descriptions.csv`. Each says what the type covers, how its nodes sit in the
graph, and what may not be inferred: a `PRODUCTION_MACHINE` node may be one machine or a
panel, a `WATER_INTAKE` may be a well, the municipal supply, a river or rainwater. Both stay
provisional, not abstract, until their subtypes exist (`design/type-property.md`, "When a new
type is justified").

## Migrations 043–045 (on production since 2026-10-12)

Migration 043 (**applied on dev and production 2026-10-12**) rewrites `PF_TOTAL`'s
description, which named two of tenant 3's device codes in a vocabulary every tenant reads: Schneider
meters code power factor by quadrant on -2..2, generic power meters and PLCs report it on -1..1.
`design/quantity_terms.csv` now holds the current text, so `tools/gen_037.py` no longer overwrites
the applied 037 (it checks the CSV and writes only with `--out`). See `design/mcp-tenancy.md` §5.

Migration 044 (**applied on dev and production 2026-10-12**) creates `prs_hermes_agent`,
tenant 3's agent role, kept to tenant 3 by Postgres: row-level security on the five `graph` tables
that hold tenant rows (a permissive policy keeps every other role as it was), `security_invoker` on
the `graph` views, and `security_barrier` views of the shared `public` tables in `prs`, which the
role's `search_path` puts first. It drops `pfn_mcp_reader`. `LOGIN` and the password are set by hand.
See `design/mcp-tenancy.md` §4. On production `pfn_mcp_reader` still held a grant on schema `public` in
the `postgres` database, so 044 left it `NOLOGIN` with nothing in `valkyrie` (as it is written to).

Rehearsed on a fresh copy of production (2026-10-12, telemetry 2026-09-28 to 2026-10-13), then
applied there. Backup first: `logs/prod/graph_prs_backup_pre043.20261012-143422.dump`, and
`pfn_mcp_reader`'s grants in `logs/prod/pfn_mcp_reader_grants_pre044.20261012-143422.sql`.

Migration 045 (**applied on dev and production 2026-10-12**) rewrites `PROCESS_HEATER`'s
description without tenant 3's heaters. `tools/gen_030.py`, which holds the 030 text, no longer
overwrites 030.

## Migrations 046–052 (on production since 2026-10-19)

Migration 046 moves device 28 (LVMDB A5) from the node `LVMDB_A5` to its feeder edge
`FACTORY_AB → LVMDB_A5`, as a documentation correction (node rows `effective_to = '-infinity'`,
edge rows from `'-infinity'`). PLTS A5 joins after the meter, so 28 reads the net grid draw: the
solver now gives A5 = 28 + 27 (61,188 kWh in September, against 11,424 before). `THD_VOLTAGE_LN`
(1119) stays on the node. **Reversed by 066 (2026-11-09):** the site's account was wrong. Migration 047 swaps the codes and names of `WTP_1` and `WTP_2`, so
device 92 is "WTP 1" and 91 "WTP 2", as `public.devices` has them. Both come from the Sankey
reconcile (`design/graph-reconcile.md`, local). The September
run that checked them, and the open corrections it found, are in `design/graph-sankey.md` §9.

Migration 048 adds a second active-energy row to `LVMDB_A4`: device 167 (PLTS A4) × ⅓. A
point-of-common-coupling mistake makes meter 26 read the board on two phases and the grid on
the third, so 26 = A4 load − ⅓ of PV (September per-phase data; `design/graph-sankey.md` §9.2).
Migration 049 ends `LVMDB_TEXTURE`'s 20 live edges on 2026-08-17. It was out of service by
2026-08-18, and with both Texture boards live the solver lost 115,972 kWh a month into it. The
18 Texture loads now have one live board parent.
Migration 050 moves that end back to 2026-05-11, the day of the board's meter (107)'s last
reading in production.

Migration 051 changes `graph.solve_flow`, so the gas engine's share of A1–A3 is solved from
FACTORY_AB's meter instead of split 50/50 (`design/graph-sankey.md` §9.5). It adds a rule for
passthrough nodes: the unknown out-edges share what the node's meter leaves after its known
out-edges, in proportion to the targets' values, capped at what the targets take. The even split
of several unknown in-edges now runs only as a last resort, and `FACTORY_AB` is flagged
passthrough. The migration solves September before and after and aborts if anything but the
engine and its six edges moves. On dev the engine is 234,879 kWh for September (279,858 before).

Migration 052 moves `COMP_WINDER`'s feed from `LVMDP_SPINNING_3` to `LVSDP_COMP_23`, beside
`COMP_INTERLACE`, as a documentation correction (the old edge `'-infinity'`). Only
`LVSDP_COMP_23`'s solved value changes.

All seven were applied on dev, then on production on 2026-10-19 without a fresh-copy rehearsal:
production's graph matched dev's starting point (row counts, solver md5, no edits since
2026-10-07). Each migration's checks ran again there, and 051 and 052 gave the same before/after
values as on dev. Backup taken first: `logs/prod/graph_backup_pre046.20261019-121543.dump`.

## Migrations 053–055 (on production since 2026-10-19)

Migration 053 adds `graph.node_type_category`, a category default per node type (tenant 3:
`AIR_COMPRESSOR` → Compressor, `BOILER` → Boiler, `AHU` → HVAC, `LIGHTING` → Lighting), renames
the `FUNCTIONAL` root from Purchased Energy to `SUPPLY` / Supply, gives every category a
`display_color`, and puts `WORKSHOP` under Production.

Migration 054 adds `graph.sankey`, `graph.sankey_diagnostics` and `graph.sankey_nodes`. They name
no device and no node: each node's own value comes from the solver (value minus what it passes
on), and its category from, in order, its `node_category` rows, its type's default, its unmetered
children, its nearest categorised ancestor, or Unassigned. A node inserted into the graph is on
the diagram the same day. The migration checks the balances on September 2026 and aborts if one
fails. `prs.get_sankey_energy_flow` is not touched. See `design/graph-sankey.md` §10 for the
September figures and the diagnostics (three negative residuals, seven silent meters).

Migration 055 moves `SIPPA` from `FINISHING_22` to `WWTP`, as the user's SLD has it, and retypes
`WWTP` from `PUMP` to `SUB_BOARD` (with `nominal_v` 400) so it can feed. It is a documentation
correction (the old edge `'-infinity'`). Meter 139 was already reading SIPPA's load, so
`FINISHING_22`'s −9,641 kWh negative residual disappears, and only the two boards' own values change.

All three were applied on dev, then on production on 2026-10-19. 054's self-test and 055's
before/after check passed there with the same September figures as on dev, and `grafReader` can
call the functions. Backup taken first: `logs/prod/graph_backup_pre053.20261019-150404.dump`
(taken with `pg_dump` 16; production runs PostgreSQL 16).

## Migration 056 (on production since 2026-10-19)

Migration 056 puts `FLR_124` (Work Panel Fl. 1, 2, 4) under Production, the client's two broad
classes being Production and Utilities. It is the only unmetered panel on `LVMDP_SPINNING_1`, so
the board's residual (60,764 kWh in September) moves from Unassigned to Production. Applied on
dev, then on production on 2026-10-19 with the same result. Backup first:
`logs/prod/graph_backup_pre056.20261019-152347.dump`.

## Migration 057 (on production since 2026-10-19)

Migration 057 adds `graph.sld_devices(tenant, device, depth, as_of)`, the devices of one SLD
section for a Grafana variable, in place of static `IN (...)` lists: the root device, every
device metering a node `depth` levels below it (on the node or its feeder edge), and the PV
plants and gas engine injecting into those nodes, at the depth of the board they feed
(`PLTS_TEXTURE` beside `LVMDB_TEXTURE_2`). The INCOMING_PLN list it replaces had missed
`LVMDB_TEXTURE_2` (163) and `LVMDB_TF630` (106). Granted to `grafReader` and `prs_hermes_agent`.
Applied on dev, then on production on 2026-10-19; its self-test passed there, and `grafReader`
can call it. Backup first: `logs/prod/graph_backup_pre057.20261019-155452.dump`.

## Migration 058 (on production since 2026-10-22)

Migration 058 adds the 15 category rows of the G3 worklist (`design/graph-sankey.md` §10), as the
user decided them on 2026-10-19 and 2026-10-22: `LVMDB_A1`, `LVMDB_B2` and `LABKNIT` under
Fabric, `LVMDP_SPINNING_2` and `MC_SP_A/B/C` under Spinning, `LVMDB_TF630` and `OFFICE_2` under
Production, `LVMDB_TEXTURE_2` under Yarn, `MC_MOTOR_5/6` under MC Motor, `HEATER_5/6/11` under
Heater. Board rows are there only where the one-level CHILDREN rule can't reach the board from
its loads. In September 2026 Unassigned falls from 390,413 to 200,472 kWh, meter 94's
unaccounted remainder alone, and Production rises by the same amount; Utilities doesn't move.
The migration checks all three. Applied on dev, then on production on 2026-10-22 with the same
September figures. Backup first: `logs/prod/graph_backup_pre058.20261022-110149.dump`.

## Migrations 059–061 (on production since 2026-10-22)

The database side of the custom frontend (`design/frontend.md`).

Migration 059 adds `graph.change_dates(tenant, start, end)`, the days inside a range on which the
graph in effect changes (a live node, edge, measurement or category row starts that day or ended the
day before; `'-infinity'` is not a change). Tenant 3 has two in 2026: 2026-05-12 and 2026-09-28.
`node_value` now cuts its window there and solves each piece on its own network, adding energy and
volume; THD is solved on the last day's network. It no longer takes `as_of`; `o-mcp/values` gains
`query.pieces` and the finding `PLANT_CHANGED`, within version 1.

Migration 060 adds `prs.telemetry_data` and the solver's short-window paths: a transaction that
sets `graph.resolution = 'minute'` gets minute totals from every `device_totals` call
(`graph.device_totals_minute`, at most 6 hours, refused before the oldest minute reading;
production keeps 14 days), and `'15min'` gets electricity energy from 15-minute buckets instead of
the daily summary (`graph.device_totals_15min`). Both clean steps with `graph.register_step`, the
15-minute views' rules. Compared on production's 2026-10-21 (copied with `tools/dev_refresh.sh --raw`), no device
differs on a non-zero amount. A flat register is 0 on minutes, where the daily summary leaves the
device out (decided 2026-10-22, `design/frontend.md` §3).

Migration 061 adds the `frontend` schema (tenants, users, sessions, dashboards, audit) and two
`NOLOGIN` roles: `frontend_api`, which writes `frontend` only, and `prs_frontend`, tenant 3's plant
reads for the frontend, under the same `tenant_3` policies as `prs_hermes_agent`.

Applied on dev, then on production on 2026-10-22. Production's first attempt at 060 stopped at its
own check and rolled back: the 15-minute comparison took the daily summary's last day, which on
production is today, still filling, so its window had no buckets yet. The check now takes the last
finished site day; nothing 060 creates changed, and dev's ledger, which holds the earlier version's
hash, flags the file. On production 060 compared 2026-10-21 at minute and 15-minute resolution
with no register more than 1% off. Backup first: `logs/prod/graph_prs_backup_pre059.20261022-145339.dump`
(`graph` and `prs`), with the roles in `logs/prod/roles_pre059.20261022-145339.sql` (no passwords).


## Migration 062 (on production since 2026-10-22)

Migration 062 takes `p_is_cost` out of `graph.sankey`, `graph.sankey_nodes` and
`graph.sankey_diagnostics`: the sankey shows energy flow only. Its cost mode solved per-meter costs
through the graph as if they were energy, and didn't balance (Supply 140 M IDR against 174.6 M IDR
of categories on 2026-10-20 to 21); a cost flow needs an average price per kWh across grid, PV and
gas engine first, which is out of scope. The functions are dropped and created with their grants
and comments carried over, and the energy output for 2026-10-20 to 21 is checked row for row
before and after. `graph.solve_flow` and `graph.device_totals` keep `p_is_cost`. The Grafana panels
in `grafana/graph-sankey/` use it. Applied on dev, then on production on 2026-10-22 with the same
row-for-row result; `grafReader` runs the panel's queries there.

## Migrations 063 and 064 (on production since 2026-10-27)

Migration 063 turns on row-level security in `frontend`: `frontend_api` sees and writes every row
as before, `grafReader` sees `frontend.tenant`'s rows and nothing else, and every other role
nothing. `grafReader` gets USAGE and SELECT on the schema, which `pg_dump` needs to dump even the
structure (it locks each table). Before it, `tools/dev_refresh.sh` left `frontend` out and a
refreshed dev had no such schema while its ledger said 061 had run. Now the structure comes across
with every other schema's, a data dump is refused, and `dev_refresh` copies `frontend.tenant`'s
rows. Checked on dev as a member of `grafReader`: 0 of the users, the tenant row, and the whole
schema's structure in the dump.

Migration 064 adds `frontend.starred_node`, each account's starred nodes per tenant, for the
frontend's left panel (decided 2026-10-27: per account in the database, not per browser). A user's
stars are in their own tenant, by trigger as on `frontend.dashboard`; the node is `graph.node.id`
with no foreign key, as nodes in a dashboard document are; deleting an account deletes its stars.
`frontend_api` reads, adds and removes them under 063's row-level security; `grafReader` gets the
structure and no rows.

063 was applied on dev on 2026-10-26 and 064 on 2026-10-27, then both on production on 2026-10-27,
where `frontend` held its one tenant row and no accounts. Each migration's checks ran again there, and
as `grafReader` production shows the tenant row, 0 accounts and 0 stars. Backup first:
`logs/prod/frontend_backup_pre063.20261027-113611.dump`. `frontend_api` and `prs_frontend` are still
`NOLOGIN` on production.

## Migration 065 (on production since 2026-10-27)

Migration 065 changes `graph.device_totals_minute`'s check that the minute data reaches back to the
window. 060's `min(timestamp)` runs as the caller, and through `prs.telemetry_data` (security_barrier)
the planner scans every chunk: about 74 M rows on production, over 20 s, so every short window the
frontend or the agent asked for timed out. "A reading at or before the start" reads one index entry.
On dev the 597 device totals over 2026-10-21 17:00 to 22:59 are the same before and after; on
production, applied the same day, the 598 over 2026-10-26 23:00 to 2026-10-27 04:59, and an hour's
minute totals as `prs_frontend` take 94 ms. Backup first: `logs/prod/graph_backup_pre065.20261027-124011.dump`.

## Migration 066 (on production since 2026-11-09)

Migration 066 puts device 28 (LVMDB A5) back on the node `LVMDB_A5`, reversing 046 as a documentation
correction: its seven node rows are reopened and the feeder rows 046 added are marked never true
(`'-infinity'`). The meter never sees PV A5's output (its current stays flat while device 27 makes
about 310 A a phase at noon, and its received register hasn't moved in 15 months), and 27's voltage
THD tracks 28's at 0.99 per phase: PV A5 joins A5's LV bus above CT 28, and its surplus goes back up
A5's transformer to `FACTORY_AB`. With 28 on the feeder the solver counted PV A5 twice, once in A5's
load and once as gas engine output. Now `LVMDB_A5` = 28 and the feeder `FACTORY_AB → LVMDB_A5` =
28 − 27, negative when PV A5 exports (reverse flow, a `NEGATIVE_FLOW` diagnostic). In October 2026
the gas engine falls from 11,189 kWh to 0, `LVMDB_A5` from 64,279 to 10,847, and the feeder is
−42,586; the feeders to A1–A3 take what the engine loses. 1–3 November still gives the engine 579 kWh
(6,106 before). Every A5 result since 046 was applied is retroactively wrong.

Applied on a fresh copy of production (telemetry 2026-10-01 to 2026-11-04), then on production the
same day with the same 29 before/after rows. Backup first:
`logs/prod/graph_backup_pre066.20261109-143350.dump` (taken with the write account: `grafReader`
can't read the `graph` sequences).

## Migrations 067 and 068 (on production since 2026-11-11)

Migration 067 records the four PV plants' DC capacity in `rated_kwp`, as the site gave it on
2026-11-11 (A4 1,082.75, A5 495.72, B2 845.64, Texture 1,094.34 kWp; 3,518.45 in all), and makes
`rated_kwp` REQUIRED on `PV_PLANT`. Its reader is `tools/exec_report.py`, which gives each plant's
specific yield (kWh/kWp) and capacity factor. October 2026: 3.39–3.58 kWh/kWp a day.

Migration 068 prices the PV under its PPA, as the site gave it on 2026-11-11: a discount on PLN's LWBP
(Rp 1,035.78). PLTS A4 and PLTS Texture are at −10% (Rp 932.20) from 2026-08-18, under a new source,
`SOLAR_PV_LWBP10`, with a FLAT rate. Until now devices 167 and 168 had no `device_utility_mappings`
row, so the cost refresh priced them at 0. PLTS A5 and PLTS B2 keep `SOLAR_PV`'s Rp 968.45 (−6.5%).
Both PV rates record their basis in `rate_parameters`: when PLN changes LWBP, change them too. 068
reprices 167's and 168's `daily_energy_cost_summary` rows since 2026-08-18 (`refresh_method`
`MIGRATION_068`). These are `public` tables in this repository's sequence, and `tools/dev_refresh.sh`
now copies the three tariff tables. `public.get_utility_rate` picks rates by `CURRENT_DATE`, not the
reading's time, so effective dates there are a record, not a switch.

Both applied on dev (refreshed with telemetry 2026-10-01 to 2026-11-10), then on production on
2026-11-11, where 068 repriced 2,008 rows. October 2026: PV bill Rp 361.3 M against Rp 395.8 M at
LWBP, Rp 34.4 M saved. Backup first: `logs/prod/graph_backup_pre067.20261111-165639.dump`, the
tariff tables in `logs/prod/tariffs_backup_pre067.20261111-165639.dump`, and 167's and 168's cost rows
in `logs/prod/decs_167_168_pre068.20261111-165639.csv`.

## Migration 069 (on production since 2026-11-30)

Migration 069 registers two Schneider PM2220 meters commissioned on 2026-11-25 behind the gateway
192.168.20.19 (`LV630_Office`, Modbus slave 105, on `OFFICE_2`; `LV630_EVCharger`, slave 104, on a new
node `EV_CHARGER`), and adds the node type `EV_CHARGER` (LOAD; Brick `Electric_Vehicle_Charging_Station`,
CLOSE). The migration inserts the devices into `public.devices` and reads their ids back by
`device_code`, because production's ids are generated there and differ from dev's (dev 175 and 176,
production 173 and 174). The new node hangs off `LVMDB_TF630` by `SUPPLY_LV`, category Utilities; both
meters carry meter 106's eight quantities and map to tenant 3's `PLN_MAIN` (source 1; tenant 4 has its own
under id 3). Everything starts 2026-11-25: the check solves October 2026 before and after and requires
every sankey row unchanged.

Applied on dev, then on production on 2026-11-30 with the same checks passing. **Open:** the migration
only registers the meters. On 2026-11-30 production had no readings from devices 173 and 174 (meter 106
reads), so the collector still has to be given 192.168.20.19, slaves 104 and 105; until then
`OFFICE_2` and `EV_CHARGER` solve to 0 and `LVMDB_TF630`'s residual still holds them (4,964 kWh for 25 to
29 November). Readings from 25 November to the first poll will not exist. Backup first:
`logs/prod/graph_backup_pre069.20261130-110511.dump` (`graph`) and
`logs/prod/devices_mappings_backup_pre069.20261130-110511.dump` (`public.devices` and
`device_utility_mappings`; two dumps, since `pg_dump -n` with `-t` selects only the tables in the schema).

## Migration 070 (on production since 2026-12-07)

Migration 070 adds the schema `pq` and `pq.v_kvarh_daily`, the daily and month-to-date reactive
energy and PLN's reactive charge for `INCOMING_PLN`, for Grafana (from an outside draft that
mirrors `pf_report.py`). It is read-only over `telemetry_15min_agg`; the kVArh rate (1,114.74) and
the tenant are constants in the view, so a tariff change is a new migration. `grafReader` has
SELECT. On dev it returns 43 days from 2026-09-30; on production 347 days from 2025-12-01. Applied on dev, then on
production on 2026-12-07 with its checks passing. Backup first: `logs/prod/graph_backup_pre070.20261207-093343.dump`.

## Migration 071 (on production since 2026-12-09)

Migration 071 adds five read-only functions to `pq` for the `Device Information` Grafana dashboard,
for any tenant and device: `is_schneider_pf`, `decode_pf` (the -2..2 register to a signed PF),
`device_hourly` (hourly kWh, fundamental kVArh, kVArh/kWh and PF, on 070's basis), `device_summary`
(the stat tiles) and `device_series` (long-format series; raw minutes for ranges up to 12 h inside
raw retention, 15-minute buckets otherwise). Unlike the view, buckets with no usable DPF are left out
of kVArh and PF (`dpf_coverage_pct` says how much was covered), and hours under 5% of the window's
peak get no ratio or PF. `grafReader` has EXECUTE. Applied on dev, then on production on
2026-12-09: device 94's kWh from `device_hourly` equals `pq.v_kvarh_daily`'s exactly (25,668,544 kWh,
2025-12-02 to 2026-12-08). Creates functions only, so no backup was taken.

## Migration 072 (on production since 2026-12-14)

Migration 072 adds two read-only views to `pq` for the kVArh headroom Grafana dashboard.
`pq.v_kvarh_headroom` is one row: where the calendar month is heading (pace = kWh/day over complete
local days, or the last 14 days before the 3rd complete day; remaining kWh = rest of today plus pace
times the days after; a conservative case at x0.85, about the worst backtest miss) and the kVArh the
site can still draw before PLN's charge starts. It is built on `pq.v_kvarh_daily`, so the billing rule
stays in 070. The forecast was decided 2026-12-14 on a June to November 2026 backtest (RMS month-end
kWh error 12 % at day 3, 4 % at day 21). Holiday shutdowns are a known blind spot.
`pq.v_kvarh_child_mtd` is month-to-date kWh and kVArh of `INCOMING_PLN`'s live direct ELECTRICITY
children plus an "unattributed" row, on register 89 (harmonics included), not the fundamental basis
of the headroom view, so the shares don't add up to its kVArh. `grafReader` has SELECT. Creates views
only, so no backup was taken. Applied on dev (telemetry ends 2026-11-10, so the forecast was NULL
there), then on production on 2026-12-14: 13 complete days, pace 74,320 kWh/day, 6 children, child
kWh summing to the node's. The dashboard JSON is kept outside this repository.

## Two rules worth not rediscovering

**Filter the effective window, not just `is_active`.** `graph.node` and `graph.edge` have two
independent retirement mechanisms. `is_active` alone over-reports (on dev, 2026-10-05: 221 edge
rows are active, 212 are in effect) and it has already produced two wrong findings and one wrong
view.

```sql
is_active AND effective_from <= CURRENT_DATE
          AND (effective_to IS NULL OR effective_to >= CURRENT_DATE)
```

**Valid time versus documentation correction.** `effective_to = <date>` means the plant
changed on that date and past reports stay valid. `effective_to = '-infinity'` means never
true — recorded from an SLD that was simply wrong — so past reports built on it are
retroactively wrong. `DELETE` only when the wrong belief has no evidential value. The site
engineers do not insert panels; they realise the SLD we hold is incorrect and request a
redraw, which is `'-infinity'`, not a date.

## Databases and migrations

Develop against a **development database**, not valkyrie. Its connection goes in `.env`
(gitignored; copy `.env.example`), and superuser access there is fine. The migrations check
the data before changing anything (for example 031 refuses to run unless there are exactly 24
node types), so dev must match production where the migrations look. Rebuild it before
testing each migration:

```bash
tools/dev_refresh.sh -s .env.prod-ro --confirm dev                              # structure + graph data
tools/dev_refresh.sh -s .env.prod-ro --telemetry 2026-09-07 2026-09-14 --confirm dev   # + a telemetry week, for solver changes
```

`.env.prod-ro` holds read-only production credentials (`grafReader`) for that session, and the
tunnel must be up. The script drops and recreates the dev database. It copies the full
structure, plus the data of `graph`, `public.devices` and `public.quantities` (graph's foreign
keys point at those two), and creates the roles as `NOLOGIN` without passwords. Telemetry is
copied only when asked for: without it, solver before/after checks compare empty to empty.
`--telemetry` also copies `public.daily_energy_cost_summary` for the same days, with its shifts
and costs, since `graph.device_totals` reads electricity energy from it, not from telemetry.

Dev doesn't need TimescaleDB. Hypertables and continuous aggregates become plain tables with
the same columns, so views over them keep working. Objects that can't exist without
TimescaleDB are reported and skipped. The run fails unless every `graph` object and every
copied row count matches production.

```bash
tools/migrate.sh status                      # what this database has run; read-only
tools/migrate.sh apply 031 --confirm dev     # run one migration and record it
```

**Promotion to production means replaying the same files, never copying the dev database.**
Each database keeps its own ledger, so `status` against production lists exactly what is
pending there:

1. Write the migration in `migrations/`, apply it to dev, and check the output.
2. Create `.env.prod` for that session only, with `DB_LABEL=prod` and write credentials, and open the tunnel:
   `ssh -f -N -o ExitOnForwardFailure=yes -L 15432:localhost:5432 ec2-ssm`
3. `tools/migrate.sh -e .env.prod status`, then `tools/migrate.sh -e .env.prod apply NNN --confirm prod`.
4. Delete `.env.prod` and revert the write credentials.

The same checks that ran on dev run again on production. If production differs from what
dev was restored from, the migration aborts inside its transaction and changes nothing.
After a migration is applied anywhere, don't edit it: `status` flags any file whose hash no
longer matches its ledger row.

**First use of each database:** `init` creates the ledger. Then `baseline 030` records the
migrations that ran before the ledger existed, without running them again.

Each run's output goes to `logs/<label>/` (gitignored).

## Next

- The MCP server: phases 1 and 2 are built (`design/mcp-tools.md`, "Built") and, since
  2026-10-12, deployed on tenant 3's agent instance `hermes-prs` as `prs_hermes_agent`, passing
  against production. Hermes Agent (v2026.9.24, Sonnet 5.5 on Bedrock) is installed there since
  2026-10-13 with only the plant tools and memory; the Telegram gateway starts once the bot token
  is in place. Hermes sends the model `inputSchema` only, never `outputSchema`. Watch cold-cache
  timings on long THD windows (one 7-day call took 13 s cold, 0.6 s warm, against a 20 s limit).
  Phase 3 waits on where the Python analyses run (`design/mcp-catalogue.md` §4).
- `STEAM` utility and steam distribution, once the site team finishes documenting it.
- Collect `tx_impedance_pct`, which needs `harmonics_report.py` to read it first.
