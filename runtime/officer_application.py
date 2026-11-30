"""Trusted PostgreSQL composition root for Saltwater officer tool commands.

All host identity and credential resolution remains injected by trusted server
code. Constructing this object performs no database I/O, writes, or migrations.
"""
from __future__ import annotations

from dataclasses import dataclass
from typing import Any, Callable

from runtime.officer_command_runtime import OfficerCommandRuntime
from runtime.officer_host_adapter import OfficerCredentialProvider, TrustedOfficerHostAdapter
from runtime.officer_tool_handler import handle_officer_command
from runtime.player_host_adapter import TrustedHostContext
from runtime.postgres_security import (
    PostgresAuditSink,
    PostgresGrantProvider,
    PostgresSessionVerifier,
    PostgresOfficerSessionVerifier,
)
from runtime.security import AuthorizationService


@dataclass(frozen=True, slots=True)
class PostgresOfficerToolApplication:
    """One trusted officer tool endpoint backed by persisted game security."""

    verifier: PostgresSessionVerifier
    audit_sink: PostgresAuditSink
    grant_provider: PostgresGrantProvider
    authorization: AuthorizationService
    command_runtime: OfficerCommandRuntime
    host_adapter: TrustedOfficerHostAdapter

    def handle(self, tool_arguments: Any, trusted_context: TrustedHostContext | None):
        """Handle model-controlled command text using host-controlled identity."""
        return handle_officer_command(tool_arguments, trusted_context, self.host_adapter)


def create_postgres_officer_tool_application(
    connect: Callable[[], Any],
    credential_provider: OfficerCredentialProvider,
    *,
    policy_version: str = "1",
) -> PostgresOfficerToolApplication:
    """Compose PostgreSQL verification, audit, grants and officer command path.

    `connect` and `credential_provider` must be supplied by trusted server
    infrastructure. This factory neither issues credentials nor creates a host
    identity context, opens a connection, or modifies the database.
    """
    if not callable(connect):
        raise TypeError("connect must be a trusted PostgreSQL connection factory")
    if not callable(getattr(credential_provider, "resolve", None)):
        raise TypeError("credential_provider must provide resolve(context)")
    if not isinstance(policy_version, str) or not policy_version.strip():
        raise ValueError("policy_version must be nonblank text")

    session_verifier = PostgresSessionVerifier(connect)
    verifier = PostgresOfficerSessionVerifier(connect, session_verifier)
    audit_sink = PostgresAuditSink(connect)
    grant_provider = PostgresGrantProvider(connect)
    authorization = AuthorizationService(
        verifier, audit_sink, grant_provider, policy_version=policy_version
    )
    command_runtime = OfficerCommandRuntime(connect, verifier, authorization)
    host_adapter = TrustedOfficerHostAdapter(credential_provider, command_runtime)
    return PostgresOfficerToolApplication(
        verifier=verifier,
        audit_sink=audit_sink,
        grant_provider=grant_provider,
        authorization=authorization,
        command_runtime=command_runtime,
        host_adapter=host_adapter,
    )
