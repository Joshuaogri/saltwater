# BP04 gameplay-facing property and business lookup

**Status:** implemented on `main`; dedicated synthetic contract tests and the full archive-only disposable PostgreSQL workflow passed on PostgreSQL 16 and 18 in [run 45678245109](https://github.com/Joshuaogri/saltwater/actions/runs/45678245109).

## Purpose

Provide the game runtime with a small read-only lookup API over the existing compressed BP04 archives. The archives remain the canonical static source. This layer builds process-local indexes for stable identities and common navigation paths; it does not materialise or persist duplicate static rows in Neon.

## Supported identities

- Property ID and stable BP-02 parcel design ID (`SWP-…`)
- Address source ID and stable BP-02 address design ID (`SWA-…`)
- Building ID
- Premises ID
- Unit ID
- Access-point ID
- Business ID
- Establishment ID

## Supported operations

- Exact identity lookup with `get(entity_type, identifier)`, including `get("parcel", SWP_ID)` and `get("address", SWA_ID)` aliases.
- Bounded case-insensitive partial search for addresses, businesses and properties with `search(entity_type, query, limit=20)`. Limit is restricted to 1–100.
- Property dossier with its primary address, buildings and linked business operators using `property_detail(property_id_or_SWP_id)`.
- Address-to-property resolution using `address_detail(address_id_or_SWA_id)`.
- Business dossier with all establishments and their linked address/property using `business_detail(business_id)`.
- Indexed source collection counts through `counts`.

## Runtime use

The application supplies its existing psycopg connection. No new database object or write is required:

```python
from runtime.bp04_lookup import BP04Lookup

lookup = BP04Lookup(connection)

matches = lookup.search("address", "Harbour Avenue", limit=10)
address_id = matches[0]["address_id"] if matches else None
property_dossier = lookup.address_detail(address_id) if address_id else None

businesses = lookup.search("business", "Harbour Bank", limit=10)
business_dossier = (
    lookup.business_detail(businesses[0]["business_id"])
    if businesses else None
)
```

The constructor reads the required compressed world, business, tenure, security/access, building-services and facilities-operations archives once, verifies each SHA-256 digest through `bp04_archive_reader`, and retains only the selected identity/navigation fields. The decoded archive documents are not retained by the lookup object. The object is read-only and process-local; rebuild it when a new static BP04 release is activated. It is not a persistent cache or write model.

## Integrity and safety boundaries

- Missing collections, malformed rows, duplicate indexed identities and dangling core property/business links fail closed during index construction.
- Search is bounded, deterministic and case-insensitive. It is not an unrestricted full-text search engine.
- Stable `SWP-` parcel and `SWA-` address design IDs are derived deterministically from immutable source IDs and exposed in lookup records. They are aliases for linked BP04 property/address records, not separate duplicated records.
- Lookup details report `bp02_design_identity_bound_operational_release_blocked`; each design identity carries an explicit not-approved operational status. A generated address label is not treated as an activated operational address.
- The actual single-player command surface goes through `PlayerCommandRuntime` and the authenticated player-command gateway. The player is the only human principal; NPCs are simulated entities and never log in or query the database independently. `BP04PoliceLookupAccess` remains available for officer-service integrations that use its resource-scoped grant and audit contract.
- Property dossiers now include linked occupancies, access points, doors/locks/zones/groups/assignments, utility connections, building systems/equipment/meters, and facilities contracts/schedules/zones/SLAs. Business dossiers include linked establishments, occupancies, utility responsibilities and access groups.
- Staff/personnel employment remains authoritative in BP33. The final F01 integration item is to expose the BP33 employment/personnel reader through the same authorised police enquiry surface; BP04 does not duplicate employee/person records.
- Every indexed source record carries explicit provenance metadata: origin class, assertion class, source dataset/collection, source reference/basis, evidence class and available uncertainty fields. The player sees provenance and uncertainty for property/business records. `source_summary()` marks derived collection counts as summaries, not primary facts.
- Other BP04 registers not listed above (maintenance, valuation, development control, insurance, lifecycle, rights and capacity audit) remain available in their source archives and are not copied into routine police dossiers unless a gameplay query needs them.
- No Neon schema, archive or source data was changed.

## Verification

Dedicated tests cover exact ID lookup across all eight BP04 identity types, SWP/SWA design-ID aliases, design-ID search, address/business search, property/address/business dossier joins, missing identities, bounded search, source counts and fail-closed handling of dangling establishment links. The BP04 disposable workflow runs these tests alongside the full archive-only PostgreSQL acceptance on PostgreSQL 16 and 18.


## Player command integration

The single-player command interface consumes the shared lookup provider. `find address`, `find property` and `find business` remain bounded read-only searches; `inspect property`, `inspect address` and `inspect business` now print the linked occupancy, physical-access and service summaries returned by the expanded dossier. Business inspection reports the existing staffing band and makes clear that individual personnel identities remain owned by BP33. Read commands do not advance simulation time or write game records. The authenticated player command runtime remains the player-facing access boundary; NPCs are not separate principals or database clients.


The full classification contract is recorded in [BP04 provenance and uncertainty standard](BP04-provenance-and-uncertainty-standard.md).
