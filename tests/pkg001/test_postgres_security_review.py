import unittest
from contextlib import contextmanager
from datetime import datetime, timedelta, timezone
from unittest.mock import MagicMock

from runtime.postgres_security import (
    PostgresAuditReader, evaluate_audit_health, run_audit_health_check,
)


class PostgresAuditReaderTests(unittest.TestCase):
    def setUp(self):
        self.now = datetime.now(timezone.utc)
        self.cursor = MagicMock()
        self.connection = MagicMock()
        self.connection.cursor.return_value.__enter__.return_value = self.cursor

        @contextmanager
        def connect():
            yield self.connection

        self.connect = connect

    def test_denies_without_separate_audit_review_grant(self):
        reader = PostgresAuditReader(
            self.connect,
            lambda actor, action, resource, purpose: False,
            lambda *args: None,
        )
        with self.assertRaises(PermissionError):
            reader.recent(credential="test-credential-denied")
        self.connection.cursor.assert_not_called()

    def test_fails_closed_when_authorization_provider_errors(self):
        def broken(*args):
            raise RuntimeError("policy store unavailable")

        reader = PostgresAuditReader(self.connect, broken, lambda *args: None)
        with self.assertRaisesRegex(PermissionError, "authorization is unavailable"):
            reader.recent(credential="test-credential-audit-review")
        self.connection.cursor.assert_not_called()

    def test_fails_closed_when_review_access_cannot_be_audited(self):
        reader = PostgresAuditReader(
            self.connect,
            lambda *args: True,
            lambda *args: (_ for _ in ()).throw(RuntimeError("audit sink unavailable")),
        )
        with self.assertRaisesRegex(PermissionError, "could not be audited"):
            reader.recent(credential="test-credential-audit-review")
        self.connection.cursor.assert_not_called()

    def test_authorized_query_is_parameterized_bounded_and_metadata_only(self):
        self.cursor.fetchall.return_value = [
            (7, self.now, None, None, "case.read", "case:1", "case_review",
             False, "no_matching_grant", "policy-1", None)
        ]
        calls = []

        def allow(*args):
            calls.append(args)
            return True

        recorded = []
        reader = PostgresAuditReader(self.connect, allow, lambda *args: recorded.append(args))
        rows = reader.recent(
            credential="test-credential-audit-review",
            limit=25,
            since=self.now - timedelta(hours=1),
            allowed=False,
        )
        self.assertEqual(len(rows), 1)
        self.assertEqual(rows[0]["action"], "case.read")
        self.assertNotIn("credential", rows[0])
        self.assertEqual(recorded, [calls[0]])
        self.assertEqual(calls, [(
            "test-credential-audit-review", "audit.read", "security-audit",
            "security_audit_review",
        )])
        sql, params = self.cursor.execute.call_args.args
        self.assertIn("ORDER BY decided_at DESC, audit_id DESC LIMIT %s", sql)
        self.assertIn("decided_at >= %s", sql)
        self.assertIn("allowed = %s", sql)
        self.assertEqual(params, (self.now - timedelta(hours=1), False, 25))

    def test_monitoring_summary_requires_own_grant_and_records_access(self):
        self.cursor.fetchone.return_value = (12, 3, self.now, self.now)
        calls, recorded = [], []

        def authorize(*args):
            calls.append(args)
            return True

        reader = PostgresAuditReader(
            self.connect, authorize, lambda *args: recorded.append(args)
        )
        result = reader.health_summary(
            credential="test-credential-audit-monitor",
            since=self.now - timedelta(hours=1),
        )
        self.assertEqual(result["event_count"], 12)
        self.assertEqual(result["denied_count"], 3)
        self.assertEqual(calls, [(
            "test-credential-audit-monitor", "audit.monitor",
            "security-audit", "security_audit_monitoring",
        )])
        self.assertEqual(recorded, calls)
        sql, params = self.cursor.execute.call_args.args
        self.assertIn("COUNT(*) FILTER (WHERE allowed = false)", sql)
        self.assertEqual(params, (self.now - timedelta(hours=1),))

    def test_monitoring_summary_denies_without_own_grant(self):
        reader = PostgresAuditReader(
            self.connect, lambda *args: False, lambda *args: None
        )
        with self.assertRaises(PermissionError):
            reader.health_summary(
                credential="test-credential-denied", since=self.now - timedelta(days=1)
            )
        self.connection.cursor.assert_not_called()


    def test_health_evaluator_uses_explicit_thresholds_without_audit_payloads(self):
        summary = {
            "event_count": 12,
            "denied_count": 3,
            "first_event_at": self.now - timedelta(minutes=10),
            "last_event_at": self.now - timedelta(minutes=2),
        }
        self.assertEqual(
            evaluate_audit_health(
                summary, checked_at=self.now,
                max_silence=timedelta(minutes=5), max_denied_events=3,
            ),
            (),
        )
        self.assertEqual(
            evaluate_audit_health(
                summary, checked_at=self.now,
                max_silence=timedelta(minutes=1), max_denied_events=2,
            ),
            ("audit_stream_stale", "denied_event_threshold_exceeded"),
        )

    def test_health_evaluator_flags_empty_and_future_audit_streams(self):
        empty = {"event_count": 0, "denied_count": 0, "last_event_at": None}
        self.assertEqual(
            evaluate_audit_health(
                empty, checked_at=self.now,
                max_silence=timedelta(minutes=5), max_denied_events=0,
            ),
            ("no_audit_events",),
        )
        future = {"event_count": 1, "denied_count": 0, "last_event_at": self.now + timedelta(seconds=1)}
        self.assertEqual(
            evaluate_audit_health(
                future, checked_at=self.now,
                max_silence=timedelta(minutes=5), max_denied_events=0,
            ),
            ("audit_timestamp_in_future",),
        )

    def test_health_evaluator_rejects_invalid_thresholds_and_counts(self):
        base = {"event_count": 1, "denied_count": 0, "last_event_at": self.now}
        with self.assertRaises(ValueError):
            evaluate_audit_health(base, checked_at=self.now, max_silence=timedelta(0), max_denied_events=0)
        with self.assertRaises(ValueError):
            evaluate_audit_health(base, checked_at=self.now, max_silence=timedelta(minutes=5), max_denied_events=-1)
        with self.assertRaises(ValueError):
            evaluate_audit_health({**base, "denied_count": 2}, checked_at=self.now, max_silence=timedelta(minutes=5), max_denied_events=0)


    def test_health_check_runner_notifies_only_with_aggregate_metadata(self):
        summary = {
            "event_count": 8,
            "denied_count": 4,
            "first_event_at": self.now - timedelta(hours=1),
            "last_event_at": self.now - timedelta(minutes=20),
            "protected_payload": "must never reach notifier",
        }
        reader = MagicMock()
        reader.health_summary.return_value = summary
        notifications = []
        result = run_audit_health_check(
            reader,
            credential="trusted-monitor-credential",
            since=self.now - timedelta(hours=2),
            checked_at=self.now,
            max_silence=timedelta(minutes=5),
            max_denied_events=2,
            notify=lambda codes, metadata: notifications.append((codes, metadata)),
        )
        self.assertEqual(
            result["alerts"],
            ("audit_stream_stale", "denied_event_threshold_exceeded"),
        )
        self.assertEqual(len(notifications), 1)
        codes, metadata = notifications[0]
        self.assertEqual(codes, result["alerts"])
        self.assertNotIn("protected_payload", metadata)
        self.assertNotIn("credential", metadata)
        reader.health_summary.assert_called_once_with(
            credential="trusted-monitor-credential",
            since=self.now - timedelta(hours=2),
        )

    def test_health_check_runner_does_not_notify_when_healthy(self):
        reader = MagicMock()
        reader.health_summary.return_value = {
            "event_count": 3,
            "denied_count": 1,
            "first_event_at": self.now - timedelta(minutes=4),
            "last_event_at": self.now - timedelta(minutes=1),
        }
        notify = MagicMock()
        result = run_audit_health_check(
            reader,
            credential="trusted-monitor-credential",
            since=self.now - timedelta(minutes=10),
            checked_at=self.now,
            max_silence=timedelta(minutes=5),
            max_denied_events=1,
            notify=notify,
        )
        self.assertEqual(result["alerts"], ())
        notify.assert_not_called()

    def test_health_check_runner_rejects_invalid_policy_before_audit_query(self):
        reader = MagicMock()
        for kwargs in (
            {"checked_at": datetime.now()},
            {"max_silence": timedelta(0)},
            {"max_denied_events": -1},
        ):
            values = {
                "credential": "trusted-monitor-credential",
                "since": self.now - timedelta(minutes=10),
                "checked_at": self.now,
                "max_silence": timedelta(minutes=5),
                "max_denied_events": 1,
                "notify": MagicMock(),
            }
            values.update(kwargs)
            with self.subTest(kwargs=kwargs), self.assertRaises(ValueError):
                run_audit_health_check(reader, **values)
        reader.health_summary.assert_not_called()

    def test_health_check_runner_fails_if_alert_delivery_fails(self):
        reader = MagicMock()
        reader.health_summary.return_value = {
            "event_count": 0, "denied_count": 0, "last_event_at": None,
        }
        def broken_notifier(*_args):
            raise RuntimeError("private notifier details")
        with self.assertRaisesRegex(RuntimeError, "alert delivery failed"):
            run_audit_health_check(
                reader,
                credential="trusted-monitor-credential",
                since=self.now - timedelta(minutes=10),
                checked_at=self.now,
                max_silence=timedelta(minutes=5),
                max_denied_events=1,
                notify=broken_notifier,
            )

    def test_rejects_invalid_bounds_before_database_access(self):
        reader = PostgresAuditReader(self.connect, lambda *args: True, lambda *args: None)
        for limit in (0, 501, True, 1.5):
            with self.subTest(limit=limit), self.assertRaises(ValueError):
                reader.recent(credential="test-credential-audit-review", limit=limit)
        with self.assertRaises(ValueError):
            reader.recent(credential="test-credential-audit-review", since=datetime.now())
        self.connection.cursor.assert_not_called()


if __name__ == "__main__":
    unittest.main()
