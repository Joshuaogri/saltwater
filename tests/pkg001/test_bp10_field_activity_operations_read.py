import unittest
from datetime import datetime,timedelta,timezone
from uuid import uuid4

from runtime.bp10_field_activity_operations_read import (
    FieldActivityOperationsReadError,PostgresFieldActivityOperationsReadPort,
    PostgresAuthorisedFieldActivityOperationsReader,
)
from runtime.security import (
    AuthorizationService,Effect,Grant,InMemoryAuditSink,PrincipalKind,PrincipalStatus,SessionStatus,VerifiedSession,
)


class Cursor:
    def __init__(self,rows): self.rows,self.query,self.params=rows,None,None
    def __enter__(self): return self
    def __exit__(self,*args): return False
    def execute(self,query,params): self.query,self.params=query,params
    def fetchall(self): return self.rows


class Connection:
    def __init__(self,rows): self.cursor_value=Cursor(rows)
    def __enter__(self): return self
    def __exit__(self,*args): return False
    def cursor(self): return self.cursor_value


class Reader:
    def __init__(self,contacts=(),traffic=(),checkpoints=(),assistance=(),coverage=()):
        self.contacts,self.traffic,self.checkpoints,self.assistance,self.coverage=contacts,traffic,checkpoints,assistance,coverage
        self.calls=[]
    def read_contacts(self,activity_id,*,limit=50):
        self.calls.append(("contacts",activity_id,limit));return self.contacts
    def read_traffic(self,activity_id,*,limit=50):
        self.calls.append(("traffic",activity_id,limit));return self.traffic
    def read_checkpoints(self,plan_id,*,limit=100):
        self.calls.append(("checkpoints",plan_id,limit));return self.checkpoints
    def read_assistance(self,activity_id,*,limit=50):
        self.calls.append(("assistance",activity_id,limit));return self.assistance
    def read_coverage_evidence(self,plan_id):
        self.calls.append(("coverage",plan_id));return self.coverage


class Verifier:
    def __init__(self,session): self.session=session
    def verify(self,credential): return self.session if credential=="officer-session" else None


def contact_row(activity_id):
    return {
        "contact_id":uuid4(),"contact_kind":"public_assistance","contact_state":"ended",
        "person_ref":None,"identity_status":"unknown","contact_basis":"Member of public asked for help",
        "consent_state":"not_applicable","detention_state":"not_detained",
        "start_location_ref":"bp02:bp02_access_point:AP-1","started_tick":30,
        "ended_tick":34,"end_location_ref":"bp02:bp02_access_point:AP-1","end_outcome":"Advice provided",
    }


def traffic_row(activity_id):
    return {
        "traffic_event_id":uuid4(),"contact_id":uuid4(),"vehicle_ref":"vehicle:123",
        "observed_registration":"ABC123","registration_check_ref":None,
        "stop_reason":"Observed traffic issue","safe_location_ref":"bp02:bp02_access_point:AP-1",
        "traffic_state":"collision_referred","started_tick":35,"ended_tick":42,
        "outcome":"collision_referred","incident_ref":"incident:BP12-44",
    }


def assistance_row():
    return {
        "assistance_request_id":uuid4(),"request_kind":"distress","urgency":"emergency",
        "request_reason":"Officer distress call","location_ref":"bp02:bp02_access_point:AP-1",
        "requested_tick":49,"actor_ref":"officer-person:27",
    }


def checkpoint_row():
    return {
        "checkpoint_event_id":uuid4(),"beat_id":uuid4(),"field_activity_id":uuid4(),
        "checkpoint_ref":"bp02:bp02_access_point:AP-1","checkpoint_result":"reached",
        "effective_tick":48,"reason":"Planned checkpoint reached",
    }


def build_authorised(reader,grants=None):
    now=datetime.now(timezone.utc);principal_id=uuid4()
    session=VerifiedSession(
        session_id=uuid4(),principal_id=principal_id,principal_kind=PrincipalKind.OFFICER,
        principal_status=PrincipalStatus.ACTIVE,session_status=SessionStatus.ACTIVE,
        issued_at=now-timedelta(minutes=1),expires_at=now+timedelta(hours=1),
        active_person_id=27,roles=frozenset({"officer"}),
    )
    defaults=[
        Grant("bp10.field_activity.contact.read","field-activity:*","police_workflow",Effect.ALLOW,principal_kind=PrincipalKind.OFFICER),
        Grant("bp10.field_activity.contact.read_field","field-activity:*","police_workflow",Effect.ALLOW,principal_kind=PrincipalKind.OFFICER),
        Grant("bp10.field_activity.traffic.read","field-activity:*","police_workflow",Effect.ALLOW,principal_kind=PrincipalKind.OFFICER),
        Grant("bp10.field_activity.traffic.read_field","field-activity:*","police_workflow",Effect.ALLOW,principal_kind=PrincipalKind.OFFICER),
        Grant("bp10.patrol.checkpoint.read","coverage-plan:*","police_workflow",Effect.ALLOW,principal_kind=PrincipalKind.OFFICER),
        Grant("bp10.patrol.checkpoint.read_field","coverage-plan:*","police_workflow",Effect.ALLOW,principal_kind=PrincipalKind.OFFICER),
        Grant("bp10.patrol.coverage.read","coverage-plan:*","police_workflow",Effect.ALLOW,principal_kind=PrincipalKind.OFFICER),
        Grant("bp10.patrol.coverage.read_field","coverage-plan:*","police_workflow",Effect.ALLOW,principal_kind=PrincipalKind.OFFICER),
        Grant("bp10.patrol.coverage.read","coverage-plan:*","police_workflow",Effect.ALLOW,principal_kind=PrincipalKind.OFFICER),
        Grant("bp10.patrol.coverage.read_field","coverage-plan:*","police_workflow",Effect.ALLOW,principal_kind=PrincipalKind.OFFICER),
        Grant("bp10.field_activity.assistance.read","field-activity:*","police_workflow",Effect.ALLOW,principal_kind=PrincipalKind.OFFICER),
        Grant("bp10.field_activity.assistance.read_field","field-activity:*","police_workflow",Effect.ALLOW,principal_kind=PrincipalKind.OFFICER),
        Grant("read","location:*","police_workflow:linked",Effect.ALLOW,principal_kind=PrincipalKind.OFFICER),
        Grant("read","person:*","police_workflow:linked",Effect.ALLOW,principal_kind=PrincipalKind.OFFICER),
        Grant("read","vehicle:*","police_workflow:linked",Effect.ALLOW,principal_kind=PrincipalKind.OFFICER),
        Grant("read","incident:*","police_workflow:linked",Effect.ALLOW,principal_kind=PrincipalKind.OFFICER),
        Grant("read","beat:*","police_workflow:linked",Effect.ALLOW,principal_kind=PrincipalKind.OFFICER),
        Grant("read","field-activity:*","police_workflow:linked",Effect.ALLOW,principal_kind=PrincipalKind.OFFICER),
        Grant("read","contact:*","police_workflow:linked",Effect.ALLOW,principal_kind=PrincipalKind.OFFICER),
        Grant("read","coverage-plan:*","police_workflow:linked",Effect.ALLOW,principal_kind=PrincipalKind.OFFICER),
        Grant("read","authority:*","police_workflow:linked",Effect.ALLOW,principal_kind=PrincipalKind.OFFICER),
        Grant("read","source:*","police_workflow:linked",Effect.ALLOW,principal_kind=PrincipalKind.OFFICER),
    ]
    auth=AuthorizationService(Verifier(session),InMemoryAuditSink(),defaults if grants is None else grants)
    return PostgresAuthorisedFieldActivityOperationsReader(reader,auth,principal_id),auth


class BP10FieldActivityOperationsReadTests(unittest.TestCase):
    def test_contact_traffic_and_checkpoint_ports_use_bounded_sql_readers(self):
        activity_id,plan_id=uuid4(),uuid4()
        c=contact_row(activity_id);t=traffic_row(activity_id);p=checkpoint_row();a=assistance_row()
        ports=[
            (c,"field_activity_contact_history"),
            (t,"field_activity_traffic_history"),
            (p,"patrol_checkpoint_history"),
            (a,"field_activity_assistance_history"),
        ]
        for row,function in ports:
            conn=Connection([tuple(row.values())])
            port=PostgresFieldActivityOperationsReadPort(lambda conn=conn:conn)
            if function=="field_activity_contact_history":
                result=port.read_contacts(activity_id)
            elif function=="field_activity_traffic_history":
                result=port.read_traffic(activity_id)
            elif function=="patrol_checkpoint_history":
                result=port.read_checkpoints(plan_id)
            else:
                result=port.read_assistance(activity_id)
            self.assertEqual(len(result),1)
            self.assertIn(function,conn.cursor_value.query)

    def test_coverage_evidence_port_and_authorised_reader(self):
        plan_id,beat_id=uuid4(),uuid4()
        evidence={
            "plan_id":plan_id,"beat_id":beat_id,"beat_code":"SW-B01",
            "target_presence_minutes":30,"planned_checkpoint_count":2,
            "reached_checkpoint_count":1,"missed_checkpoint_count":0,
            "unverified_checkpoint_count":1,"checkpoint_gap_count":1,
            "distinct_activities_with_presence":1,"first_verified_tick":10,
            "last_verified_tick":10,"checkpoint_coverage_percent":50.0,
            "checkpoint_gap_percent":50.0,
            "evidence_state":"verified_checkpoint_presence",
        }
        conn=Connection([tuple(evidence.values())])
        port=PostgresFieldActivityOperationsReadPort(lambda:conn)
        self.assertEqual(port.read_coverage_evidence(plan_id)[0]["checkpoint_coverage_percent"],50.0)
        self.assertIn("patrol_coverage_evidence",conn.cursor_value.query)
        reader=Reader(coverage=[evidence])
        service,_=build_authorised(reader)
        self.assertEqual(len(service.read_coverage_evidence("officer-session",plan_id)),1)
        self.assertEqual(reader.calls[0][0],"coverage")

    def test_coverage_variance_rejects_inconsistent_checkpoint_totals(self):
        plan_id,beat_id=uuid4(),uuid4()
        evidence={
            "plan_id":plan_id,"beat_id":beat_id,"beat_code":"SW-B01",
            "target_presence_minutes":30,"planned_checkpoint_count":2,
            "reached_checkpoint_count":1,"missed_checkpoint_count":1,
            "unverified_checkpoint_count":1,"checkpoint_gap_count":1,
            "distinct_activities_with_presence":1,"first_verified_tick":10,
            "last_verified_tick":10,"checkpoint_coverage_percent":50.0,
            "checkpoint_gap_percent":50.0,
            "evidence_state":"verified_checkpoint_presence",
        }
        port=PostgresFieldActivityOperationsReadPort(lambda:Connection([tuple(evidence.values())]))
        with self.assertRaises(FieldActivityOperationsReadError):
            port.read_coverage_evidence(plan_id)

    def test_reader_rejects_malformed_identity_and_invalid_traffic_referral(self):
        activity_id=uuid4();row=traffic_row(activity_id);row["incident_ref"]=None
        port=PostgresFieldActivityOperationsReadPort(lambda:Connection([tuple(row.values())]))
        with self.assertRaises(FieldActivityOperationsReadError):
            port.read_traffic(activity_id)

    def test_traffic_row_is_omitted_when_linked_location_access_is_denied(self):
        activity_id=uuid4()
        row=traffic_row(activity_id)
        reader=Reader(traffic=[row])
        grants=[
            Grant("bp10.field_activity.traffic.read","field-activity:*","police_workflow",Effect.ALLOW,principal_kind=PrincipalKind.OFFICER),
            Grant("bp10.field_activity.traffic.read_field","field-activity:*","police_workflow",Effect.ALLOW,principal_kind=PrincipalKind.OFFICER),
            Grant("read","location:bp02:bp02_access_point:AP-1","police_workflow:linked",Effect.DENY,principal_kind=PrincipalKind.OFFICER),
            Grant("read","vehicle:*","police_workflow:linked",Effect.ALLOW,principal_kind=PrincipalKind.OFFICER),
            Grant("read","incident:*","police_workflow:linked",Effect.ALLOW,principal_kind=PrincipalKind.OFFICER),
            Grant("read","contact:*","police_workflow:linked",Effect.ALLOW,principal_kind=PrincipalKind.OFFICER),
            Grant("read","field-activity:*","police_workflow:linked",Effect.ALLOW,principal_kind=PrincipalKind.OFFICER),
        ]
        service,auth=build_authorised(reader,grants)
        result=service.read_traffic("officer-session",activity_id)
        self.assertEqual(result,[])
        self.assertTrue(any(
            item.resource=="location:bp02:bp02_access_point:AP-1" and not item.allowed
            for item in auth._audit.records
        ))

    def test_authorised_reader_applies_default_deny_before_database_read(self):
        activity_id=uuid4();reader=Reader(contacts=[contact_row(activity_id)])
        service,auth=build_authorised(reader,grants=())
        with self.assertRaises(PermissionError):
            service.read_contacts("officer-session",activity_id)
        self.assertEqual(reader.calls,[])

    def test_authorised_reader_returns_contact_traffic_and_checkpoint_history(self):
        activity_id,plan_id=uuid4(),uuid4()
        reader=Reader(
            contacts=[contact_row(activity_id)],traffic=[traffic_row(activity_id)],
            checkpoints=[checkpoint_row()],assistance=[assistance_row()],
        )
        service,_=build_authorised(reader)
        self.assertEqual(len(service.read_contacts("officer-session",activity_id)),1)
        self.assertEqual(len(service.read_traffic("officer-session",activity_id)),1)
        self.assertEqual(len(service.read_checkpoints("officer-session",plan_id)),1)
        self.assertEqual(len(service.read_assistance("officer-session",activity_id)),1)
        self.assertEqual([x[0] for x in reader.calls],["contacts","traffic","checkpoints","assistance"])


if __name__=="__main__":
    unittest.main()
