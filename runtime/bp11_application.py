"""BP11 trusted application composition root.

The host supplies authenticated credentials, principal identity and a database
connection factory. Player command text never supplies credentials or database
connections. Construction is side-effect free; database connections are opened
only when an authorised command is invoked.
"""
from __future__ import annotations

from typing import Any, Callable
from uuid import UUID

from runtime.bp11_cad_lifecycle import PostgresCadLifecycle
from runtime.bp11_cad_port import PostgresCadPort
from runtime.bp11_communications_console import PostgresCommunicationsConsole
from runtime.bp11_contact_intake import PostgresContactIntake
from runtime.bp11_contact_port import PostgresContactPort
from runtime.bp11_message_port import PostgresMessagePort
from runtime.bp11_message_transport import PostgresMessageTransport
from runtime.bp11_text_record_port import PostgresTextRecordPort
from runtime.bp11_text_records import PostgresTextRecords
from runtime.bp11_operator_console import PostgresOperatorConsoleSessions
from runtime.bp11_operator_console_port import PostgresOperatorConsoleSessionPort


def create_postgres_communications_console(
    credential: str, authorization: Any, principal_id: UUID,
    connect: Callable[[], Any], *, channel_readiness: Any,
    service_registry: Any, operator_capacity: Any,
) -> PostgresCommunicationsConsole:
    """Compose all BP11 services over one trusted PostgreSQL connection factory."""
    if not isinstance(credential, str) or not credential.strip():
        raise ValueError("trusted host credential is required")
    if not callable(connect):
        raise TypeError("connect must be a trusted PostgreSQL connection factory")
    if not isinstance(principal_id, UUID):
        raise TypeError("principal_id must be a UUID")

    contact = PostgresContactIntake(
        authorization, principal_id, PostgresContactPort(connect),
        operator_capacity=operator_capacity, channel_readiness=channel_readiness,
    )
    messages = PostgresMessageTransport(
        authorization, principal_id, PostgresMessagePort(connect),
        channel_readiness=channel_readiness, service_registry=service_registry,
        operator_capacity=operator_capacity,
    )
    text_records = PostgresTextRecords(
        authorization, principal_id, PostgresTextRecordPort(connect),
        operator_capacity=operator_capacity,
    )
    cad = PostgresCadLifecycle(
        authorization, principal_id, PostgresCadPort(connect),
        operator_capacity=operator_capacity,
    )
    operator_sessions = PostgresOperatorConsoleSessions(
        authorization, principal_id, PostgresOperatorConsoleSessionPort(connect),
        operator_capacity=operator_capacity,
    )
    return PostgresCommunicationsConsole(
        credential, contact_intake=contact, message_transport=messages,
        text_records=text_records, cad_lifecycle=cad,
        operator_sessions=operator_sessions,
    )
