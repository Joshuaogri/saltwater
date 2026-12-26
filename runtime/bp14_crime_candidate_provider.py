"""Canonical BP02/BP03-backed candidate source for BP14 crime generation."""
from __future__ import annotations
from typing import Any, Callable
from runtime.bp14_occurrence_expansion import generate_expanded_occurrence
from runtime.crime_occurrence import WorldLocation, WorldPerson

class BP14CandidateProviderError(RuntimeError):
    """Canonical BP03/BP02 inputs cannot safely supply a BP14 candidate."""

class PostgresBP14CrimeCandidateProvider:
    """Read deterministic civilian/location inputs and generate at most one case."""
    CIVILIAN_SOURCE_PREFIX = "SW-OPENING-CIVILIAN-RESIDENT-SEED-V1:%"

    def __init__(self, connect: Callable[[], Any], *, interval_ticks: int = 240) -> None:
        if not callable(connect):
            raise TypeError("connect must be a trusted PostgreSQL connection factory")
        if type(interval_ticks) is not int or not 1 <= interval_ticks <= 10000:
            raise ValueError("interval_ticks must be between 1 and 10000")
        self._connect = connect
        self._interval_ticks = interval_ticks

    def __call__(self, world_tick: int) -> tuple[dict[str, object], ...]:
        if type(world_tick) is not int or world_tick < 0:
            raise ValueError("world_tick must be a non-negative integer")
        if world_tick == 0 or world_tick % self._interval_ticks:
            return ()
        occurrence_id = f"SWBP14-T{world_tick:012d}"
        with self._connect() as conn:
            with conn.cursor() as cursor:
                cursor.execute("SELECT occurrence_id FROM sw_crime.player_occurrence WHERE occurrence_id=%s", (occurrence_id,))
                if cursor.fetchone() is not None:
                    return ()
                base_query = """
                    FROM sw_people.person p
                    JOIN sw_people.person_residence_current r ON r.person_id=p.person_id
                    JOIN sw_geo.bp02_parcel parcel ON parcel.source_id=r.bp02_parcel_source_id
                    WHERE p.source_ref LIKE %s
                      AND r.residence_status='current'
                      AND parcel.operational_status='ACTIVE_IN_GAME'
                      AND parcel.record->>'neighbourhood_id' IS NOT NULL
                """
                cursor.execute("SELECT DISTINCT parcel.record->>'neighbourhood_id' " + base_query + " ORDER BY 1", (self.CIVILIAN_SOURCE_PREFIX,))
                neighbourhoods = [row[0] for row in cursor.fetchall() if isinstance(row,(tuple,list)) and row and isinstance(row[0],str) and row[0].strip()]
                if not neighbourhoods:
                    return ()
                slot = world_tick // self._interval_ticks - 1
                neighbourhood_id = neighbourhoods[slot % len(neighbourhoods)]
                location_ref = f"bp02:bp02_neighbourhood:{neighbourhood_id}"
                cursor.execute("SELECT sw_geo.resolve_bp02_location(%s)", (location_ref,))
                spatial_row = cursor.fetchone()
                if not spatial_row or type(spatial_row[0]) is not int or spatial_row[0] < 1:
                    raise BP14CandidateProviderError("the selected BP02 neighbourhood has no canonical spatial identity")
                cursor.execute("SELECT count(*) " + base_query + " AND parcel.record->>'neighbourhood_id'=%s", (self.CIVILIAN_SOURCE_PREFIX, neighbourhood_id))
                count_row = cursor.fetchone()
                if not count_row or type(count_row[0]) is not int or count_row[0] < 3:
                    return ()
                offset = (slot * 3) % (count_row[0] - 2)
                cursor.execute("""
                    SELECT p.person_id,
                           COALESCE(NULLIF(BTRIM(CONCAT_WS(' ',p.given_name,p.middle_name,p.family_name)),''),
                                    'Resident ' || p.person_id::text)
                """ + base_query + " AND parcel.record->>'neighbourhood_id'=%s ORDER BY p.person_id LIMIT 3 OFFSET %s",
                    (self.CIVILIAN_SOURCE_PREFIX, neighbourhood_id, offset))
                people_rows = cursor.fetchall()
        if len(people_rows) != 3:
            return ()
        people = []
        person_id_map = {}
        for row in people_rows:
            if not isinstance(row,(tuple,list)) or len(row)!=2 or type(row[0]) is not int or row[0]<1:
                raise BP14CandidateProviderError("BP03 returned an invalid civilian identity")
            source_id=f"bp03-person-{row[0]}"
            people.append(WorldPerson(person_id=source_id,display_name=str(row[1] or "").strip() or f"Resident {row[0]}"))
            person_id_map[source_id]=row[0]
        location=WorldLocation(location_ref=location_ref,display_name=f"BP02 neighbourhood {neighbourhood_id}")
        expanded=generate_expanded_occurrence(occurrence_id=occurrence_id,seed=1400000000+world_tick*37,occurred_tick=world_tick,location=location,people=tuple(people))
        return ({"occurrence":expanded,"person_id_map":person_id_map,"location_identity":{"location_ref":location_ref,"spatial_id":spatial_row[0]}},)
