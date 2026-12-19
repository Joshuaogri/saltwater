"""PostgreSQL adapter for the authoritative Saltwater naming registry.

The caller owns the surrounding transaction. This adapter never commits or
rolls back, so domain creation and name reservation remain atomic.
"""
from __future__ import annotations

from dataclasses import dataclass
from typing import Any, Iterable

from runtime.naming import NORMALIZER_VERSION, GeneratedNameBatch, normalize_name


@dataclass(frozen=True, slots=True)
class PersistentNameRecord:
    reservation_id: int
    entity_type: str
    entity_id: int | None
    name_form: str
    display_name: str
    status: str
    ambiguous: bool
    entity_ref: str | None = None


class PostgresNameRegistry:
    """Thin, parameterized adapter over the disposable/production SQL contract."""

    def __init__(self, connection: Any):
        if connection is None or not callable(getattr(connection, "cursor", None)):
            raise TypeError("a DB-API compatible PostgreSQL connection is required")
        self._connection = connection

    def reserve(
        self, entity_type: str, entity_id: int, display_name: str, *,
        name_form: str = "canonical", source_ref: str, actor_ref: str,
        reason: str, effective_tick: int, generation_batch_id: int | None = None,
    ) -> int:
        normalize_name(display_name)  # fail fast; database remains authoritative
        with self._connection.cursor() as cursor:
            cursor.execute(
                """SELECT sw_names.reserve_name(
                     %s::text,%s::bigint,%s::text,%s::text,%s::text,%s::text,%s::text,%s::bigint,%s::bigint)""",
                (
                    entity_type.upper(), entity_id, name_form.lower(), display_name,
                    source_ref, actor_ref, reason, effective_tick, generation_batch_id,
                ),
            )
            row = cursor.fetchone()
        if not row:
            raise RuntimeError("name reservation returned no identifier")
        return int(row[0])

    def reserve_business(
        self, business_id: str, display_name: str, *, name_form: str,
        source_ref: str, actor_ref: str, reason: str, effective_tick: int,
        generation_batch_id: int | None = None,
    ) -> int:
        """Reserve a BP04 business name against its stable text business ID."""
        if not isinstance(business_id, str) or not business_id.strip() or len(business_id) > 120:
            raise ValueError("a non-empty stable text business ID is required")
        normalize_name(display_name)
        if name_form.lower() not in {"trading", "legal"}:
            raise ValueError("business name_form must be trading or legal")
        with self._connection.cursor() as cursor:
            cursor.execute(
                """SELECT sw_names.reserve_business_name(
                     %s::text,%s::text,%s::text,%s::text,%s::text,%s::text,%s::bigint,%s::bigint)""",
                (
                    business_id, name_form.lower(), display_name,
                    source_ref, actor_ref, reason, effective_tick, generation_batch_id,
                ),
            )
            row = cursor.fetchone()
        if not row:
            raise RuntimeError("business name reservation returned no identifier")
        return int(row[0])

    def reserve_business_batch(
        self, reservations: Iterable[tuple[str, str, str]], *,
        source_ref: str, actor_ref: str, reason: str, effective_tick: int,
        generation_batch_id: int | None = None,
    ) -> int:
        """Reserve (business_id, name_form, display_name) rows in one DB-API batch.

        The caller owns the transaction. Any collision aborts the caller's
        transaction; this method never commits or rolls back.
        """
        parameters = []
        for business_id, name_form, display_name in reservations:
            if not isinstance(business_id, str) or not business_id.strip() or len(business_id) > 120:
                raise ValueError("a non-empty stable text business ID is required")
            form = name_form.lower()
            if form not in {"trading", "legal"}:
                raise ValueError("business name_form must be trading or legal")
            normalize_name(display_name)
            parameters.append((
                business_id, form, display_name, source_ref, actor_ref,
                reason, effective_tick, generation_batch_id,
            ))
        if not parameters:
            return 0
        with self._connection.cursor() as cursor:
            cursor.executemany(
                """SELECT sw_names.reserve_business_name(
                     %s::text,%s::text,%s::text,%s::text,%s::text,%s::text,%s::bigint,%s::bigint)""",
                parameters,
            )
        return len(parameters)

    def reserve_text_entity(
        self, entity_type: str, entity_ref: str, display_name: str, *,
        source_ref: str, actor_ref: str, reason: str, effective_tick: int,
        generation_batch_id: int | None = None,
    ) -> int:
        """Reserve a canonical BP04 property/building/premises/organisation name."""
        kind = entity_type.upper()
        if kind not in {"PROPERTY", "BUILDING", "PREMISES", "ORGANISATION"}:
            raise ValueError("unsupported text-ID naming entity type")
        if not isinstance(entity_ref, str) or not entity_ref.strip() or len(entity_ref) > 120:
            raise ValueError("a non-empty stable text entity ID is required")
        normalize_name(display_name)
        with self._connection.cursor() as cursor:
            cursor.execute(
                """SELECT sw_names.reserve_text_entity_name(
                     %s::text,%s::text,'canonical',%s::text,%s::text,%s::text,
                     %s::text,%s::bigint,%s::bigint)""",
                (
                    kind, entity_ref, display_name, source_ref, actor_ref,
                    reason, effective_tick, generation_batch_id,
                ),
            )
            row = cursor.fetchone()
        if not row:
            raise RuntimeError("text entity name reservation returned no identifier")
        return int(row[0])

    def reserve_text_entity_batch(
        self, reservations: Iterable[tuple[str, str, str]], *,
        source_ref: str, actor_ref: str, reason: str, effective_tick: int,
        generation_batch_id: int | None = None,
    ) -> int:
        """Reserve (entity_type, entity_ref, display_name) rows atomically."""
        parameters = []
        for entity_type, entity_ref, display_name in reservations:
            kind = entity_type.upper()
            if kind not in {"PROPERTY", "BUILDING", "PREMISES", "ORGANISATION"}:
                raise ValueError("unsupported text-ID naming entity type")
            if not isinstance(entity_ref, str) or not entity_ref.strip() or len(entity_ref) > 120:
                raise ValueError("a non-empty stable text entity ID is required")
            normalize_name(display_name)
            parameters.append((
                kind, entity_ref, display_name, source_ref, actor_ref,
                reason, effective_tick, generation_batch_id,
            ))
        if not parameters:
            return 0
        with self._connection.cursor() as cursor:
            cursor.executemany(
                """SELECT sw_names.reserve_text_entity_name(
                     %s::text,%s::text,'canonical',%s::text,%s::text,%s::text,
                     %s::text,%s::bigint,%s::bigint)""",
                parameters,
            )
        return len(parameters)

    def search_text_entity(
        self, entity_type: str, value: str,
    ) -> tuple[PersistentNameRecord, ...]:
        kind = entity_type.upper()
        if kind not in {"PROPERTY", "BUILDING", "PREMISES", "ORGANISATION"}:
            raise ValueError("unsupported text-ID naming entity type")
        normalize_name(value)
        with self._connection.cursor() as cursor:
            cursor.execute(
                """SELECT reservation_id,entity_type,entity_ref,name_form,
                          display_name,status,ambiguous
                   FROM sw_names.search_text_entity_name(%s,%s)
                   ORDER BY entity_ref,reservation_id""",
                (kind, value),
            )
            rows = cursor.fetchall()
        return tuple(
            PersistentNameRecord(
                reservation_id=row[0], entity_type=row[1], entity_id=None,
                name_form=row[3], display_name=row[4], status=row[5],
                ambiguous=row[6], entity_ref=row[2],
            )
            for row in rows
        )

    def search_business(self, value: str) -> tuple[PersistentNameRecord, ...]:
        normalize_name(value)
        with self._connection.cursor() as cursor:
            cursor.execute(
                """SELECT reservation_id,entity_type,entity_ref,name_form,
                          display_name,status,ambiguous
                   FROM sw_names.search_business_name(%s)
                   ORDER BY entity_ref,reservation_id""",
                (value,),
            )
            rows = cursor.fetchall()
        return tuple(
            PersistentNameRecord(
                reservation_id=row[0], entity_type=row[1], entity_id=None,
                name_form=row[3], display_name=row[4], status=row[5],
                ambiguous=row[6], entity_ref=row[2],
            )
            for row in rows
        )

    def record_generation_batch(
        self, batch: GeneratedNameBatch, *, source_ref: str,
        actor_ref: str, reason: str,
    ) -> int:
        if not batch.candidates:
            raise ValueError("cannot persist an empty generator batch")
        with self._connection.cursor() as cursor:
            cursor.execute(
                """SELECT sw_names.record_generation_batch(
                     %s::text,%s::smallint,%s::smallint,%s::text,%s::bigint,%s::bytea,%s::integer,%s::text,%s::text,%s::text)""",
                (
                    batch.domain.upper(), batch.generator_version, batch.normalizer_version,
                    batch.config_version, batch.seed,
                    bytes.fromhex(batch.manifest_sha256), len(batch.candidates),
                    source_ref, actor_ref, reason,
                ),
            )
            row = cursor.fetchone()
        if not row:
            raise RuntimeError("generator manifest registration returned no identifier")
        return int(row[0])

    def preflight_generation_batch(
        self, generation_batch_id: int, display_names: Iterable[str],
    ) -> int:
        """Persist and preflight the exact candidate list in the caller's transaction.

        The SQL preflight binds the manifest and candidate rows to the current
        transaction. The caller must reserve names using this batch ID before
        committing; this adapter never commits or rolls back.
        """
        names = tuple(display_names)
        if generation_batch_id <= 0:
            raise ValueError("a positive generation batch ID is required")
        if not names:
            raise ValueError("cannot preflight an empty candidate list")
        for display_name in names:
            normalize_name(display_name)
        with self._connection.cursor() as cursor:
            cursor.execute(
                "SELECT sw_names.preflight_generation_batch(%s::bigint,%s::text[])",
                (generation_batch_id, list(names)),
            )
            row = cursor.fetchone()
        if not row:
            raise RuntimeError("generation-batch preflight returned no candidate count")
        return int(row[0])

    def add_alias(
        self, entity_type: str, entity_id: int, alias: str, *,
        source_ref: str, actor_ref: str, reason: str, effective_tick: int,
    ) -> int:
        normalize_name(alias)
        with self._connection.cursor() as cursor:
            cursor.execute(
                """SELECT sw_names.add_alias(%s::text,%s::bigint,%s::text,%s::text,%s::text,%s::text,%s::bigint)""",
                (entity_type.upper(), entity_id, alias, source_ref, actor_ref, reason, effective_tick),
            )
            row = cursor.fetchone()
        if not row:
            raise RuntimeError("alias reservation returned no identifier")
        return int(row[0])

    def change_status(
        self, reservation_id: int, event_code: str, *, effective_tick: int,
        source_ref: str, actor_ref: str, reason: str,
    ) -> None:
        with self._connection.cursor() as cursor:
            cursor.execute(
                "SELECT sw_names.change_status(%s::bigint,%s::text,%s::bigint,%s::text,%s::text,%s::text)",
                (reservation_id, event_code.lower(), effective_tick, source_ref, actor_ref, reason),
            )

    def retire(
        self, reservation_id: int, *, effective_tick: int,
        source_ref: str, actor_ref: str, reason: str,
    ) -> None:
        self.change_status(
            reservation_id, "retired", effective_tick=effective_tick,
            source_ref=source_ref, actor_ref=actor_ref, reason=reason,
        )

    def search(self, value: str) -> tuple[PersistentNameRecord, ...]:
        normalize_name(value)
        with self._connection.cursor() as cursor:
            cursor.execute(
                """SELECT reservation_id,entity_type,entity_id,name_form,
                          display_name,status,ambiguous
                   FROM sw_names.search_name(%s)
                   ORDER BY entity_type,entity_id,reservation_id""",
                (value,),
            )
            rows = cursor.fetchall()
        return tuple(PersistentNameRecord(*row) for row in rows)
