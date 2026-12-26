# BP02 operational geography domain migrations

BP02 owns the canonical operational geography release, spatial identity, address/parcel references, and the released road graph.

## 0008 BP10 corrected-destination address reader

Migration 0008 grants only `sw_police_owner` SELECT access to the canonical BP02 address catalogue. BP10 uses it to resolve a corrected dispatch destination to the released spatial identifier before BP12 records the incident location. No geography records, geometry, roads, parcels or addresses are modified.
