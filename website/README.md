> **Scope correction — 2026-12-01:** BP01–BP44 are the active canonical structure. Any later references in this document to BP01–BP15 as the active blueprint are historical and must not override SW-CANON-003.

# Saltwater City & Police Simulation Workstation

## Purpose and active scope

The private browser workstation is a user-facing test and exploration interface. The canonical project blueprint is **BP01–BP44**, restored on 2026-12-01 under SW-CANON-003. The website navigation now lists all 44 canonical divisions. Generic division pages show scope and evidence position; specialist data views remain limited to the connected geography/property services and must not be mistaken for complete domain implementations.

- All 44 original divisions and their individual specifications remain active.
- The 44-division navigation catalogue follows the canonical BP01–BP44 ownership model; specialist workspaces remain limited to verified connected services.
- Existing code, records and tests remain usable only after their original BP owner and criterion are identified.
- No division is merged, removed or renamed by the website.

Authoritative scope: [Saltwater Master Blueprint BP01–BP44](../docs/blueprint/SALTWATER-MASTER-BLUEPRINT.md) · [SW-CANON-003 restoration decision](../docs/blueprint/decisions/SW-CANON-003-restore-44-blueprint-framework.md).

## Deployment and repository

- Website: https://saltwater-test.vercel.app
- Vercel project: `saltwater-test`
- Repository: `Joshuaogri/saltwater`
- Development branch: `main` only
- Vercel root directory: `website`
- Access: Vercel Authentication / SSO protection remains enabled. Do not make the private test portal public.

## Interface structure


### First-time recruit application

After player sign-in, the personnel dashboard reads the authenticated profile and career status. If the runtime confirms that the player has no recruit intake or police career, the dashboard presents a recruit application confirmation form. The applicant confirms their intention and submits through the existing `recruit` player command and PKG-003 recruitment service. The returned intake remains pending until an authorised recruitment decision; submission does not create an appointment, personnel record, rank or police authority.

The current PKG-003 request contract persists the player account display name and pending intake reference only. It does not yet capture a separate legal name, contact details, qualifications or free-text application statement. The interface therefore does not display fields that the current backend would silently discard. The recruit application path requires the existing runtime's active-play/player-present gate. No Neon production migration or write is included.

### Authenticated player entry

After player sign-in, the workstation reads the existing BP06 personnel profile and BP07 career record through the authenticated player command API. It presents a Recruit School entry for an explicitly identified recruit, a serving-officer workstation for an explicitly appointed/serving officer, and the department command workspace for a Police Chief. It displays rank, personnel status, position, posting and service number only when returned by the source records. If the source response is missing or ambiguous, the interface does not guess a category or widen access; it leaves the player in a verification state with access to the command console. This is a presentation layer over existing records, not a new appointment, graduation or permission mechanism.

### Active BP navigation

The left navigation contains exactly BP01–BP15, each with its consolidated ownership and current evidence position.

### Specialist workspaces

Specialist views are nested under the correct active owner, not presented as additional blueprint divisions:

- **BP02 — Connected city map:** one continuous city-wide map built from the canonical BP02 coordinates, road graph, district/neighbourhood boundaries, parcels and landmarks. It has light/dark themes, selectable layers, zoom/full-screen controls, gently curved road presentation, an optional isometric 3D-style view, clickable roads and parcels, district/neighbourhood profiles and landmark selection. The detailed Master City Atlas v2 remains linked for its 1,474 building footprints and full property/building registers. Players are not sent to the source repository.
- **BP04 — Property & premises:** property/building/premises inventory and links to canonical map context.
- **BP04 — Business directory:** business identities, sector catalogue, establishments, operating sites and canon minimum.
- **BP04 — Organisations:** public bodies, healthcare, education, transport, logistics, utilities and civic institutions.
- **BP06 — Training & qualifications:** essential officer training and verified qualification evidence only. This is not a standalone academy-management system.
- **BP15 — Player command console and acceptance/evidence view.**

The map is the existing read-only 1.44 MB SVG atlas generated from accepted BP02 geography and BP04 property-world source data. It includes 8 districts, 24 neighbourhoods, 42 named roads, 685 connected road/bridge segments, 420 canonical properties/addresses, 1,474 named building footprints and 18 landmarks. See [map guide and legend](../docs/maps/README.md).

## Truthful capability and data boundaries

- The website is a carefully structured interface catalogue and private test portal; it is **not yet a connected 15-division game UI**.
- The browser has no direct Neon connection and contains no database credentials.
- No production Neon writes, migrations, imports or population/business/property seeds are performed by the website.
- No fabricated business total, organisation count, population count, training cohort, course result or qualification is displayed as live data.
- Saltwater has no fixed or dynamic citywide population admission ceiling. The opening target is 9,500 distinct people (9,000 civilian residents plus 500 police); all valid living people are counted once. Property dwelling capacity is not a population cap.
- The canon requires at least 10,000 distinct businesses; the actual authoritative registry total is not asserted until verified.
- Navigation, map viewing and page rendering do not advance simulation time.
- The command console does not fake command execution. It remains disconnected until a trusted server-side player-session and command gateway are connected.
- Hidden investigation truth remains protected by the authoritative runtime.
- A screen becomes live only when its owning domain service, authenticated player access, data contract and relevant end-to-end test are in place.

## Verification and evidence

The evidence view follows [BP01–BP15 Gameplay Acceptance Dashboard](../docs/blueprint/BP01-15-GAMEPLAY-ACCEPTANCE-DASHBOARD.md). The 33-test consolidated target consists of three tests per BP06–BP15 plus three shared whole-game tests. Nine tests were recorded as passed in the 2026-12-01 snapshot; 24 remained unreconciled. BP01 and BP03 were not yet measurable; BP05 closeout remained partial; BP07 remained partial as a wider division despite its three minimum tests passing.

Do not average unlike denominators into one project percentage. Documentation and UI presence do not prove implementation.

## Local preview

Open `index.html` in a browser. The map loads from the local `website/assets/` directory. The deployed private test site is protected by Vercel Authentication / SSO. The player-facing website contains no GitHub repository links.

## Next engineering milestone

The 2026-12-01 [website record-search domain audit](../docs/implementation/website-record-search-domain-audit-2026-12-01.md) reconciles existing source assets and runtime work against production Neon. The project already contains substantial BP03/BP04/BP06–BP10/BP14/BP15 source and disposable acceptance work, but production Neon currently contains only the foundation and BP02 geography schemas. The next domain release is the existing BP04 canonical property/business source package, followed by its dependent BP03 population release. The current production workflow stores BP04 as compressed archives only; the typed 113-table importer is disposable-only. Reuse the existing checksum-verified archive reader and BP04 lookup contract, then build/benchmark a Vercel-compatible safe search projection. Do not recreate existing source data or bypass the typed-import production guard. Any BP04 archive release and any separate search-index write require exact preflight and explicit user approval.


## Master map asset delivery

The connected BP02 map is stored at `website/assets/saltwater-connected-city-map-v1.svg`; the detailed 1.44 MB district atlas remains at `website/assets/saltwater-master-map-v2-atlas.svg`. Both are served as local static assets. The default map provides zoom, reset, theme and layer controls, full-screen viewing and read-only selection links to existing BP02/BP04 workspaces. The map remains a read-only visualisation of authoritative source datasets.


## Website record-search requirement

The player website is being developed as the sole player-facing interface for Saltwater records. The intended search experience is a global cross-domain search plus focused register searches, filters, complete in-site record views, stable identifiers, relationship navigation and record history. It must search authoritative records rather than inventing or hard-coding results. Search must run through authenticated server-side services; browser code must never receive database credentials or hidden investigation truth. GitHub is a development and source-control system only and must not appear as a player-facing data destination.

Current limitation: this static website does not yet have a connected server-side search API. The Neon production database currently exposes the BP02 geography register tables; other domains require verified source-to-record integration before they can honestly be advertised as searchable. No production database writes or migrations were performed as part of this website-link cleanup.

## Authoritative in-website record search

The workstation now includes a private server-side search endpoint at `/api/search` and a **Search all records** workspace. The browser calls the website API; it never connects directly to Neon. A separate BP04 archive-backed adapter (`/api/bp04-search`) is implemented and has six passing unit tests, but remains disabled until the BP04 archives are installed and cold-start/indexing checks are complete.

### Prepared but not yet enabled: BP04

The gated `/api/bp04-search` adapter supports property, address, building, premises, unit, access-point, business and establishment search from the two core BP04 source archives. It verifies archive hashes, validates canonical IDs and exposes only allowlisted fields. It returns 503 unless `SALTWATER_BP04_SEARCH_ENABLED=true`; that flag is not set, the route is not linked in player navigation, and the website reader has no BP04 archive grants. Its six synthetic-fixture tests pass, but it has not yet been tested against live BP04 archives or full cold-start performance. Do not enable it before the BP04 release and integration checks.

### Current connected coverage

The first verified search release is deliberately limited to the 13 BP02 geography tables:

- Districts, neighbourhoods, roads and road segments
- Parcels and canonical addresses
- Map features, junctions, access points and bridge connectors
- Routes, route-node links and route-segment links

The API searches record identifiers, display names, district/parent references and the complete approved JSON record payload. Results are paginated and can be opened in the website to inspect the complete returned record.

### Security boundary

- Vercel environment variable: `SALTWATER_DATABASE_URL`, stored as a Vercel sensitive secret and scoped to Production.
- Neon login: `saltwater_website_reader`, a dedicated `NOINHERIT`, non-superuser, non-creation, non-replication login.
- The role has `CONNECT`, `USAGE` on `sw_geo`, and `SELECT` on only the 13 approved BP02 geography tables.
- The role defaults to read-only transactions and has an 8-second statement timeout; it has no database/schema creation privileges.
- It has no access to `sw_core`, `sw_ops`, `sw_geo.source_archive`, migration metadata or simulation event records.
- No browser database credentials, direct database connection, writes, or game-time changes.
- Vercel Authentication / SSO protection remains enabled; the API is part of the same protected deployment.
- Queries are parameterised; record type and pagination are validated; responses are not cached.

### Remaining integration work

This is not yet an all-domain searchable registry. People, households, properties and property lifecycle, businesses, organisations, police personnel, units, incidents, crime, cases, evidence, custody, justice, runtime and player records are not connected to this endpoint. They must be reconciled to authoritative source tables and receive explicit least-privilege grants before being added. Hidden investigation truth, simulation events and archived source material remain excluded.

The Neon read-only login and encrypted Vercel environment variable have been provisioned. No production game records, migrations, imports or seeds were changed.


The optional isometric 3D-style map view is a presentation transform of the same 2D canonical BP02 geometry. It does not invent building heights or terrain elevation; all canonical IDs and source coordinates remain unchanged.
