import hashlib
import os
import unittest
from unittest.mock import Mock, patch
from datetime import datetime, timedelta, timezone
from uuid import uuid4

import psycopg

from runtime.postgres_security import (
    PostgresAuditSink,
    PostgresDelegatedAuthorityStore,
    PostgresGrantProvider,
    PostgresSessionVerifier,
)
from runtime.postgres_sessions import PostgresSessionLifecycle
from runtime.security import AuthorizationService, Effect, Grant


def connect():
    return psycopg.connect(
        host=os.environ["PGHOST"],
        port=os.environ["PGPORT"],
        user=os.environ["PGUSER"],
        password=os.environ["PGPASSWORD"],
        dbname=os.environ["PGDATABASE"],
    )


class PostgresSecurityAdapterTests(unittest.TestCase):
    def _create_player_application(self, profile):
        # These tests exercise PostgreSQL authentication/authorization, not
        # Simulation Director schedule registration. Keep the game clock
        # stopped and replace only the three schedule-registration adapters.
        with patch(
            "runtime.application.register_bp08_roster_plan_schedule",
            return_value=(61, Mock()),
        ), patch(
            "runtime.application.register_npc_patrol_decision_schedule",
            return_value=(62, Mock()),
        ), patch(
            "runtime.application.register_bp16_task_deadline_schedule",
            return_value=(63, Mock()),
        ):
            from runtime.application import create_postgres_player_application
            return create_postgres_player_application(connect, profile)

    def setUp(self):
        self.now = datetime.now(timezone.utc)
        suffix = uuid4().hex
        self.principal_id = uuid4()
        self.session_id = uuid4()
        self.policy = "adapter-" + suffix
        self.token = "saltwater-test-token-" + suffix
        with connect() as conn:
            with conn.cursor() as cur:
                cur.execute("UPDATE sw_auth.policy_version SET active=false WHERE active=true")
                cur.execute(
                    "INSERT INTO sw_auth.policy_version(policy_version,description,active) VALUES (%s,%s,true)",
                    (self.policy, "Disposable adapter test"),
                )
                cur.execute(
                    """INSERT INTO sw_auth.principal
                       (principal_id,issuer,subject,principal_kind)
                       VALUES (%s,%s,%s,'player')""",
                    (self.principal_id, "test-issuer", suffix),
                )
                cur.execute(
                    """INSERT INTO sw_auth.session
                       (session_id,principal_id,credential_digest,issued_at,expires_at,policy_version)
                       VALUES (%s,%s,%s,%s,%s,%s)""",
                    (self.session_id, self.principal_id,
                     hashlib.sha256(self.token.encode()).digest(),
                     self.now-timedelta(minutes=1), self.now+timedelta(hours=1), self.policy),
                )
                cur.execute(
                    "INSERT INTO sw_auth.principal_role(principal_id,role_code) VALUES (%s,'player')",
                    (self.principal_id,),
                )
        self.verifier = PostgresSessionVerifier(connect)
        self.audit = PostgresAuditSink(connect)

    def test_durable_audit_survives_new_connection_and_rejects_update_delete(self):
        from runtime.security import SecurityAuditRecord

        record = SecurityAuditRecord(
            principal_id=self.principal_id,
            session_id=self.session_id,
            action="bp42.audit.integrity_test",
            resource="security-audit:test",
            purpose="security_audit_verification",
            allowed=False,
            reason="test_denial",
            policy_version=self.policy,
            decided_at=self.now,
        )
        self.audit.append(record)

        # A fresh database connection must observe the committed audit row.
        with connect() as conn:
            with conn.cursor() as cur:
                cur.execute(
                    """SELECT audit_id, action, resource, allowed, reason
                       FROM sw_auth.audit
                       WHERE session_id=%s AND action=%s
                       ORDER BY audit_id DESC LIMIT 1""",
                    (self.session_id, record.action),
                )
                row = cur.fetchone()
        self.assertIsNotNone(row)
        audit_id = row[0]
        self.assertEqual(row[1:], (
            record.action, record.resource, False, record.reason,
        ))

        # Owner-level append-only trigger rejects both mutation paths.
        with self.assertRaises(psycopg.Error):
            with connect() as conn:
                with conn.cursor() as cur:
                    cur.execute(
                        "UPDATE sw_auth.audit SET reason='rewritten' WHERE audit_id=%s",
                        (audit_id,),
                    )
        with self.assertRaises(psycopg.Error):
            with connect() as conn:
                with conn.cursor() as cur:
                    cur.execute(
                        "DELETE FROM sw_auth.audit WHERE audit_id=%s",
                        (audit_id,),
                    )

        with connect() as conn:
            with conn.cursor() as cur:
                cur.execute(
                    "SELECT reason FROM sw_auth.audit WHERE audit_id=%s",
                    (audit_id,),
                )
                self.assertEqual(cur.fetchone()[0], "test_denial")


    def test_policy_replacement_preserves_historical_audit_and_policy_version(self):
        from runtime.security import SecurityAuditRecord

        record = SecurityAuditRecord(
            principal_id=self.principal_id,
            session_id=self.session_id,
            action="bp42.policy.rollback_integrity",
            resource="security-policy:test",
            purpose="policy_history_verification",
            allowed=False,
            reason="policy_change_denied",
            policy_version=self.policy,
            decided_at=self.now,
        )
        self.audit.append(record)
        replacement_policy = self.policy + "-replacement"

        # Replace the active policy using a new immutable version; do not
        # rewrite or delete the version referenced by the historical audit.
        with connect() as conn:
            with conn.cursor() as cur:
                cur.execute(
                    "UPDATE sw_auth.policy_version SET active=false WHERE policy_version=%s",
                    (self.policy,),
                )
                cur.execute(
                    "INSERT INTO sw_auth.policy_version(policy_version,description,active) VALUES (%s,%s,true)",
                    (replacement_policy, "Replacement policy for rollback-history acceptance"),
                )
                cur.execute(
                    "SELECT policy_version, active FROM sw_auth.policy_version WHERE policy_version=%s",
                    (self.policy,),
                )
                self.assertEqual(cur.fetchone(), (self.policy, False))
                cur.execute(
                    "SELECT policy_version, reason FROM sw_auth.audit WHERE session_id=%s AND action=%s",
                    (self.session_id, record.action),
                )
                self.assertEqual(cur.fetchone(), (self.policy, "policy_change_denied"))

        with self.assertRaises(psycopg.Error):
            with connect() as conn:
                with conn.cursor() as cur:
                    cur.execute(
                        "DELETE FROM sw_auth.policy_version WHERE policy_version=%s",
                        (self.policy,),
                    )

    def test_audit_review_requires_separate_grant_and_returns_bounded_metadata(self):
        from runtime.postgres_security import PostgresAuditReader
        from runtime.security import SecurityAuditRecord

        record = SecurityAuditRecord(
            principal_id=self.principal_id,
            session_id=self.session_id,
            action="bp42.audit.review_fixture",
            resource="security-audit:fixture",
            purpose="security_audit_verification",
            allowed=False,
            reason="review_fixture_denial",
            policy_version=self.policy,
            decided_at=self.now,
        )
        self.audit.append(record)

        denied = PostgresAuditReader(connect, lambda actor, action, resource, purpose: False, lambda *args: None)
        with self.assertRaises(PermissionError):
            denied.recent(credential="player:unprivileged", limit=10)

        calls = []
        def authorize(actor, action, resource, purpose):
            calls.append((actor, action, resource, purpose))
            return True

        recorded = []
        reader = PostgresAuditReader(connect, authorize, lambda *args: recorded.append(args))
        rows = reader.recent(
            credential="test-credential-audit-review",
            limit=10,
            since=self.now - timedelta(minutes=1),
            allowed=False,
        )
        self.assertTrue(rows)
        self.assertTrue(all(row["allowed"] is False for row in rows))
        self.assertTrue(any(row["action"] == "bp42.audit.review_fixture" for row in rows))
        self.assertEqual(recorded, [calls[0]])
        self.assertEqual(calls, [(
            "test-credential-audit-review", "audit.read",
            "security-audit", "security_audit_review",
        )])
        with self.assertRaises(ValueError):
            reader.recent(credential="test-credential-audit-review", limit=501)

    def test_verifier_and_durable_audit_work_end_to_end(self):
        session = self.verifier.verify(self.token)
        self.assertEqual(session.principal_id, self.principal_id)
        self.assertEqual(session.session_id, self.session_id)
        self.assertIn("player", session.roles)
        auth = AuthorizationService(
            self.verifier, self.audit,
            (Grant("read_case", "case/*", "active_play", Effect.ALLOW,
                   principal_kind=session.principal_kind),),
        )
        decision = auth.decide(
            self.token, action="read_case", resource="case/test",
            purpose="active_play", now=self.now,
        )
        self.assertTrue(decision.allowed)
        with connect() as conn:
            with conn.cursor() as cur:
                cur.execute("SELECT count(*) FROM sw_auth.audit WHERE session_id=%s", (self.session_id,))
                self.assertEqual(cur.fetchone()[0], 1)
                cur.execute("SELECT count(*) FROM sw_auth.session WHERE credential_digest=%s",
                            (hashlib.sha256(self.token.encode()).digest(),))
                self.assertEqual(cur.fetchone()[0], 1)

    def test_durable_delegation_store_issues_scoped_grant_and_revokes_by_issuer(self):
        """Exercise the Python adapter against the disposable BP42 SQL API, including bounded revocation."""
        recipient_id = uuid4()
        recipient_session_id = uuid4()
        recipient_token = "saltwater-recipient-token-" + uuid4().hex
        starts = self.now + timedelta(minutes=1)
        expires = self.now + timedelta(minutes=30)
        with connect() as conn:
            with conn.cursor() as cur:
                cur.execute(
                    """INSERT INTO sw_auth.principal
                       (principal_id,issuer,subject,principal_kind)
                       VALUES (%s,'delegation-test',%s,'player')""",
                    (recipient_id, str(recipient_id)),
                )
                cur.execute(
                    """INSERT INTO sw_auth.session
                       (session_id,principal_id,credential_digest,issued_at,expires_at,policy_version)
                       VALUES (%s,%s,%s,%s,%s,%s)""",
                    (recipient_session_id, recipient_id,
                     hashlib.sha256(recipient_token.encode()).digest(),
                     self.now-timedelta(minutes=1), self.now+timedelta(hours=1), self.policy),
                )
                cur.execute(
                    """INSERT INTO sw_auth.permission_grant
                       (action,resource_pattern,purpose,effect,principal_id,policy_version,valid_from)
                       VALUES
                       ('delegate_authority','case/DELEGATED','case_review','allow',%s,%s,%s),
                       ('read_case','case/DELEGATED','case_review','allow',%s,%s,%s)""",
                    (self.principal_id,self.policy,self.now-timedelta(minutes=1),
                     self.principal_id,self.policy,self.now-timedelta(minutes=1)),
                )
        issuer = self.verifier.verify(self.token)
        recipient = self.verifier.verify(recipient_token)
        store = PostgresDelegatedAuthorityStore(connect)
        delegation_id = store.issue(
            issuer, recipient_principal_id=recipient_id, action="read_case",
            resource_pattern="case/DELEGATED", purpose="case_review",
            starts_at=starts, expires_at=expires, at=self.now,
        )
        grants = PostgresGrantProvider(connect).matching(
            session=recipient, action="read_case", resource="case/DELEGATED",
            purpose="case_review", at=starts+timedelta(minutes=1),
        )
        self.assertEqual(len(grants), 1)
        self.assertEqual(grants[0].effect, Effect.ALLOW)
        with self.assertRaises(Exception):
            store.revoke(recipient, delegation_id, at=starts+timedelta(minutes=2))
        self.assertTrue(store.revoke(issuer, delegation_id, at=starts+timedelta(minutes=3)))
        grants_after_revoke = PostgresGrantProvider(connect).matching(
            session=recipient, action="read_case", resource="case/DELEGATED",
            purpose="case_review", at=starts+timedelta(minutes=4),
        )
        self.assertEqual(grants_after_revoke, ())

    def test_revoked_session_and_disabled_principal_are_denied(self):
        with connect() as conn:
            with conn.cursor() as cur:
                cur.execute(
                    "UPDATE sw_auth.session SET status='revoked',revoked_at=now() WHERE session_id=%s",
                    (self.session_id,),
                )
        session = self.verifier.verify(self.token)
        self.assertEqual(session.session_status.value, "revoked")
        with connect() as conn:
            with conn.cursor() as cur:
                cur.execute("UPDATE sw_auth.principal SET status='disabled' WHERE principal_id=%s", (self.principal_id,))
        auth = AuthorizationService(self.verifier, self.audit)
        self.assertFalse(auth.decide(
            self.token, action="read_case", resource="case/test",
            purpose="active_play", now=self.now,
        ).allowed)

    def test_inactive_policy_restricts_existing_session(self):
        with connect() as conn:
            with conn.cursor() as cur:
                cur.execute("UPDATE sw_auth.policy_version SET active=false WHERE policy_version=%s", (self.policy,))
                cur.execute(
                    "INSERT INTO sw_auth.policy_version(policy_version,description,active) VALUES (%s,%s,true)",
                    (self.policy+"-next", "Replacement test policy"),
                )
        session = self.verifier.verify(self.token)
        self.assertEqual(session.session_status.value, "restricted")
        auth = AuthorizationService(self.verifier, self.audit)
        self.assertFalse(auth.decide(
            self.token, action="read_case", resource="case/test",
            purpose="active_play", now=self.now,
        ).allowed)


    def test_postgres_session_authorizes_composed_player_command_and_audits_it(self):
        from runtime.application import (
            bind_authorized_player_commands,
            create_postgres_player_application,
        )
        from runtime.player_interface import PlayerProfile
        from runtime.security import Effect, Grant

        profile = PlayerProfile(str(self.principal_id), "Database-backed Player")
        application = self._create_player_application(profile)
        authorization = AuthorizationService(
            self.verifier,
            self.audit,
            (
                Grant(
                    "player.command.profile",
                    f"player:{profile.player_id}",
                    "gameplay",
                    Effect.ALLOW,
                    principal_id=self.principal_id,
                ),
            ),
        )
        gateway = bind_authorized_player_commands(
            application, authorization, self.principal_id
        )

        result = gateway.execute(self.token, "profile")

        self.assertTrue(result.ok)
        self.assertIn("Database-backed Player", result.message)
        with connect() as conn:
            with conn.cursor() as cur:
                cur.execute(
                    """SELECT action, resource, purpose, allowed, reason
                       FROM sw_auth.audit WHERE session_id=%s
                       ORDER BY audit_id DESC LIMIT 1""",
                    (self.session_id,),
                )
                audit = cur.fetchone()
        self.assertEqual(
            audit,
            (
                "player.command.profile",
                f"player:{profile.player_id}",
                "gameplay",
                True,
                "explicit_allow",
            ),
        )

    def test_postgres_session_without_command_grant_is_denied_and_audited(self):
        from runtime.application import (
            bind_authorized_player_commands,
            create_postgres_player_application,
        )
        from runtime.player_interface import PlayerProfile

        profile = PlayerProfile(str(self.principal_id), "Unprivileged Player")
        application = self._create_player_application(profile)
        authorization = AuthorizationService(self.verifier, self.audit, ())
        gateway = bind_authorized_player_commands(
            application, authorization, self.principal_id
        )

        result = gateway.execute(self.token, "profile")

        self.assertFalse(result.ok)
        self.assertEqual(result.message, "Access denied.")
        with connect() as conn:
            with conn.cursor() as cur:
                cur.execute(
                    """SELECT action, allowed, reason FROM sw_auth.audit
                       WHERE session_id=%s ORDER BY audit_id DESC LIMIT 1""",
                    (self.session_id,),
                )
                audit = cur.fetchone()
        self.assertEqual(
            audit,
            ("player.command.profile", False, "no_matching_grant"),
        )


    def test_postgres_grants_are_loaded_and_revocation_takes_effect_immediately(self):
        from runtime.application import (
            bind_authorized_player_commands,
            create_postgres_player_application,
        )
        from runtime.player_interface import PlayerProfile

        profile = PlayerProfile(str(self.principal_id), "Grant-backed Player")
        application = self._create_player_application(profile)
        with connect() as conn:
            with conn.cursor() as cur:
                cur.execute(
                    """
                    INSERT INTO sw_auth.permission_grant
                      (action,resource_pattern,purpose,effect,principal_id,policy_version)
                    VALUES (%s,%s,%s,'allow',%s,%s)
                    """,
                    (
                        "player.command.profile",
                        f"player:{profile.player_id}",
                        "gameplay",
                        self.principal_id,
                        self.policy,
                    ),
                )
        authorization = AuthorizationService(
            self.verifier, self.audit, PostgresGrantProvider(connect)
        )
        gateway = bind_authorized_player_commands(
            application, authorization, self.principal_id
        )

        allowed = gateway.execute(self.token, "profile")
        self.assertTrue(allowed.ok)
        self.assertIn("Grant-backed Player", allowed.message)

        with connect() as conn:
            with conn.cursor() as cur:
                cur.execute(
                    """
                    UPDATE sw_auth.permission_grant
                    SET revoked_at=now()
                    WHERE action=%s AND principal_id=%s AND policy_version=%s
                    """,
                    ("player.command.profile", self.principal_id, self.policy),
                )
        denied = gateway.execute(self.token, "profile")
        self.assertFalse(denied.ok)
        self.assertEqual(denied.message, "Access denied.")
        with connect() as conn:
            with conn.cursor() as cur:
                cur.execute(
                    """
                    SELECT allowed, reason FROM sw_auth.audit
                    WHERE session_id=%s AND action='player.command.profile'
                    ORDER BY audit_id DESC LIMIT 2
                    """,
                    (self.session_id,),
                )
                audit = cur.fetchall()
        self.assertEqual(audit, [(False, "no_matching_grant"), (True, "explicit_allow")])


    def test_game_native_session_issue_hashes_credential_and_revokes(self):
        lifecycle = PostgresSessionLifecycle(connect)
        issued = lifecycle.issue(
            self.principal_id,
            lifetime=timedelta(minutes=30),
            now=self.now,
        )
        self.assertNotEqual(
            issued.credential,
            hashlib.sha256(issued.credential.encode("utf-8")).hexdigest(),
        )
        verified = self.verifier.verify(issued.credential)
        self.assertIsNotNone(verified)
        self.assertEqual(verified.session_id, issued.session_id)
        self.assertEqual(verified.principal_id, self.principal_id)

        with connect() as conn:
            with conn.cursor() as cur:
                cur.execute(
                    "SELECT credential_digest FROM sw_auth.session WHERE session_id=%s",
                    (issued.session_id,),
                )
                stored_digest = cur.fetchone()[0]
        self.assertEqual(
            stored_digest,
            hashlib.sha256(issued.credential.encode("utf-8")).digest(),
        )
        self.assertTrue(
            lifecycle.revoke(issued.session_id, principal_id=self.principal_id, now=self.now)
        )
        self.assertFalse(lifecycle.revoke(issued.session_id, now=self.now))
        revoked = self.verifier.verify(issued.credential)
        self.assertEqual(revoked.session_status.value, "revoked")

    def test_strong_session_strength_is_persisted_and_enforced_for_sensitive_actions(self):
        from runtime.security import Effect, Grant

        issued = PostgresSessionLifecycle(connect).issue(
            self.principal_id,
            lifetime=timedelta(minutes=15),
            authentication_strength="strong",
            now=self.now,
        )
        strong_session = self.verifier.verify(issued.credential)
        self.assertEqual(strong_session.authentication_strength, "strong")

        authorization = AuthorizationService(
            self.verifier,
            self.audit,
            (Grant(
                "security.manage", "security/policy", "policy_administration",
                Effect.ALLOW, principal_id=self.principal_id,
            ),),
            step_up_actions={"security.manage"},
        )
        standard = authorization.decide(
            self.token, action="security.manage", resource="security/policy",
            purpose="policy_administration", now=self.now,
        )
        self.assertFalse(standard.allowed)
        self.assertEqual(standard.reason, "step_up_authentication_required")

        strong = authorization.decide(
            issued.credential, action="security.manage", resource="security/policy",
            purpose="policy_administration", now=self.now,
        )
        self.assertTrue(strong.allowed)
        self.assertEqual(strong.reason, "explicit_allow")

    def test_session_issue_rejects_inactive_principal_and_bad_lifetime(self):
        lifecycle = PostgresSessionLifecycle(connect)
        with self.assertRaises(ValueError):
            lifecycle.issue(self.principal_id, lifetime=timedelta(0))
        with connect() as conn:
            with conn.cursor() as cur:
                cur.execute(
                    "UPDATE sw_auth.principal SET status='disabled' WHERE principal_id=%s",
                    (self.principal_id,),
                )
        with self.assertRaises(PermissionError):
            lifecycle.issue(self.principal_id)


    def test_postgres_grant_provider_filters_by_verified_session_action_purpose_and_scope(self):
        session = self.verifier.verify(self.token)
        self.assertIsNotNone(session)
        other_principal = uuid4()
        with connect() as conn:
            with conn.cursor() as cur:
                cur.execute(
                    "INSERT INTO sw_auth.principal(principal_id,issuer,subject,principal_kind) VALUES (%s,%s,%s,'player')",
                    (other_principal, "test-issuer", "other-" + uuid4().hex),
                )
                cur.execute(
                    """
                    INSERT INTO sw_auth.permission_grant
                      (action,resource_pattern,purpose,effect,principal_id,policy_version)
                    VALUES
                      ('read_case','case/SEC-42','investigation','allow',%s,%s),
                      ('read_case','case/SEC-42','investigation','deny',%s,%s),
                      ('read_case','case/SEC-42','training','allow',%s,%s),
                      ('read_case','case/OTHER','investigation','allow',%s,%s),
                      ('read_case','case/SEC-42','investigation','allow',%s,%s)
                    """,
                    (
                        self.principal_id,self.policy,
                        self.principal_id,self.policy,
                        self.principal_id,self.policy,
                        self.principal_id,self.policy,
                        other_principal,self.policy,
                    ),
                )
                cur.execute(
                    """
                    INSERT INTO sw_auth.permission_grant
                      (action,resource_pattern,purpose,effect,principal_kind,policy_version)
                    VALUES ('read_case','case/SEC-42','investigation','allow','officer',%s)
                    """,
                    (self.policy,),
                )
                cur.execute(
                    """
                    INSERT INTO sw_auth.permission_grant
                      (action,resource_pattern,purpose,effect,role_code,policy_version)
                    VALUES
                      ('read_case','case/*','investigation','allow','player',%s),
                      ('read_case','case/SEC-42','investigation','allow','case_supervisor',%s),
                      ('export_case','case/SEC-42','investigation','allow','player',%s)
                    """,
                    (self.policy,self.policy,self.policy),
                )

        at = datetime.now(timezone.utc) + timedelta(seconds=1)
        provider = PostgresGrantProvider(connect)
        grants = provider.matching(
            session=session,
            action="read_case",
            resource="case/SEC-42",
            purpose="investigation",
            at=at,
        )
        self.assertEqual(len(grants), 3)
        self.assertEqual(sum(grant.effect == Effect.ALLOW for grant in grants), 2)
        self.assertEqual(sum(grant.effect == Effect.DENY for grant in grants), 1)

        authorization = AuthorizationService(self.verifier, self.audit, provider)
        decision = authorization.decide(
            self.token,
            action="read_case",
            resource="case/SEC-42",
            purpose="investigation",
            now=at,
        )
        self.assertFalse(decision.allowed)
        self.assertEqual(decision.reason, "explicit_deny")

        # A second record of the same type has its own explicit allow for the
        # same verified principal, proving that one case denial does not
        # become a blanket denial (or blanket allow) for every case.
        other_record = authorization.decide(
            self.token,
            action="read_case",
            resource="case/OTHER",
            purpose="investigation",
            now=at,
        )
        self.assertTrue(other_record.allowed)
        self.assertEqual(other_record.reason, "explicit_allow")

    def test_postgres_grant_provider_rechecks_session_and_role_revocation(self):
        session = self.verifier.verify(self.token)
        with connect() as conn:
            with conn.cursor() as cur:
                cur.execute(
                    """
                    INSERT INTO sw_auth.permission_grant
                      (action,resource_pattern,purpose,effect,role_code,policy_version)
                    VALUES ('read_case','case/*','investigation','allow','player',%s)
                    """,
                    (self.policy,),
                )
        at = datetime.now(timezone.utc) + timedelta(seconds=1)
        provider = PostgresGrantProvider(connect)
        self.assertEqual(
            len(provider.matching(
                session=session, action="read_case", resource="case/SEC-42",
                purpose="investigation", at=at,
            )),
            1,
        )
        with connect() as conn:
            with conn.cursor() as cur:
                cur.execute(
                    "UPDATE sw_auth.principal_role SET revoked_at=%s WHERE principal_id=%s AND role_code='player'",
                    (at, self.principal_id),
                )
        self.assertEqual(
            provider.matching(
                session=session, action="read_case", resource="case/SEC-42",
                purpose="investigation", at=at,
            ),
            (),
        )



if __name__ == "__main__":
    unittest.main()
