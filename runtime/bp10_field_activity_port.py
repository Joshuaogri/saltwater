"""PostgreSQL command adapter for the BP10 field-activity lifecycle."""
from __future__ import annotations

import json
from typing import Any, Callable
from uuid import UUID


class PostgresFieldActivityPortError(RuntimeError):
    """The BP10 field-activity writer could not complete a command."""


class PostgresFieldActivityPort:
    """Calls only BP10's canonical SECURITY DEFINER lifecycle functions.

    Actor identity is accepted only from the authorised service boundary; this
    adapter does not accept player-facing commands or open its own credentials.
    """

    def __init__(self, connect: Callable[[], Any]):
        if not callable(connect):
            raise TypeError("connect must be a trusted connection factory")
        self._connect = connect

    @staticmethod
    def _identity(value: Any, expected: UUID, label: str) -> None:
        if value != expected:
            raise PostgresFieldActivityPortError(
                f"BP10 {label} writer returned a conflicting identity."
            )

    @staticmethod
    def _event_id(value: Any) -> None:
        if type(value) is not int or value < 1:
            raise PostgresFieldActivityPortError(
                "BP10 writer returned an invalid event identity."
            )

    def _execute(self, sql: str, params: tuple, *, expected_id: UUID,
                 expected_status: str, label: str, arrival: bool = False) -> dict:
        try:
            with self._connect() as conn:
                with conn.cursor() as cur:
                    cur.execute(sql, params)
                    row = cur.fetchone()
                if not isinstance(row, (tuple, list)) or len(row) != (4 if arrival else 3):
                    raise PostgresFieldActivityPortError(
                        f"BP10 {label} writer returned a malformed result."
                    )
                self._identity(row[0], expected_id, label)
                if row[1] != expected_status:
                    raise PostgresFieldActivityPortError(
                        f"BP10 {label} writer returned an invalid lifecycle state."
                    )
                self._event_id(row[2])
                result = {
                    "field_activity_id": row[0],
                    "status": row[1],
                    "event_id": row[2],
                }
                if arrival:
                    if row[3] is not None and (type(row[3]) is not int or row[3] < 1):
                        raise PostgresFieldActivityPortError(
                            "BP10 arrival writer returned an invalid incident event identity."
                        )
                    result["incident_event_id"] = row[3]
                return result
        except PostgresFieldActivityPortError:
            raise
        except Exception as exc:
            raise PostgresFieldActivityPortError(
                f"BP10 {label} database command failed."
            ) from exc

    def start_field_activity(self, **command: Any) -> dict:
        required = {
            "field_activity_id", "deployment_id", "activity_type", "actor_ref",
            "start_location_ref", "reason", "source_ref", "idempotency_key",
            "effective_tick",
        }
        if set(command) != required:
            raise ValueError("Invalid BP10 field-activity start command.")
        if not isinstance(command["field_activity_id"], UUID) or not isinstance(command["deployment_id"], UUID):
            raise ValueError("BP10 field-activity and deployment identities must be UUID values.")
        if type(command["effective_tick"]) is not int or command["effective_tick"] < 0:
            raise ValueError("effective_tick must be a non-negative integer.")
        return self._execute(
            """SELECT field_activity_id,status,event_id
               FROM sw_police.start_field_activity(%s,%s,%s,%s,%s,%s,%s,%s,%s)""",
            (
                command["field_activity_id"], command["deployment_id"],
                command["activity_type"], command["actor_ref"],
                command["start_location_ref"], command["reason"],
                command["source_ref"], command["idempotency_key"],
                command["effective_tick"],
            ),
            expected_id=command["field_activity_id"], expected_status="en_route",
            label="start",
        )

    def record_field_activity_arrival(self, **command: Any) -> dict:
        required = {
            "field_activity_id", "actor_ref", "location_ref", "reason",
            "source_ref", "idempotency_key", "effective_tick",
        }
        if set(command) != required:
            raise ValueError("Invalid BP10 field-activity arrival command.")
        if not isinstance(command["field_activity_id"], UUID):
            raise ValueError("field_activity_id must be a UUID.")
        if type(command["effective_tick"]) is not int or command["effective_tick"] < 0:
            raise ValueError("effective_tick must be a non-negative integer.")
        return self._execute(
            """SELECT field_activity_id,status,event_id,incident_event_id
               FROM sw_police.record_field_activity_arrival(%s,%s,%s,%s,%s,%s,%s)""",
            (
                command["field_activity_id"], command["actor_ref"],
                command["location_ref"], command["reason"], command["source_ref"],
                command["idempotency_key"], command["effective_tick"],
            ),
            expected_id=command["field_activity_id"], expected_status="on_scene",
            label="arrival", arrival=True,
        )


    def record_field_activity_attendance(self, **command: Any) -> dict:
        required = {
            "field_activity_id", "membership_id", "attendance_status", "actor_ref",
            "reason", "source_ref", "idempotency_key", "effective_tick",
        }
        if set(command) != required:
            raise ValueError("Invalid BP10 field-activity attendance command.")
        if not isinstance(command["field_activity_id"], UUID) or not isinstance(command["membership_id"], UUID):
            raise ValueError("BP10 attendance activity and membership identities must be UUID values.")
        if command["attendance_status"] not in {"present", "absent", "excused"}:
            raise ValueError("Unsupported BP10 attendance status.")
        if type(command["effective_tick"]) is not int or command["effective_tick"] < 0:
            raise ValueError("effective_tick must be a non-negative integer.")
        try:
            with self._connect() as conn:
                with conn.cursor() as cur:
                    cur.execute(
                        """SELECT field_activity_id,membership_id,attendance_status,event_id
                           FROM sw_police.record_field_activity_attendance(%s,%s,%s,%s,%s,%s,%s,%s)""",
                        (
                            command["field_activity_id"], command["membership_id"],
                            command["attendance_status"], command["actor_ref"],
                            command["reason"], command["source_ref"],
                            command["idempotency_key"], command["effective_tick"],
                        ),
                    )
                    row = cur.fetchone()
            if not isinstance(row, (tuple, list)) or len(row) != 4:
                raise PostgresFieldActivityPortError(
                    "BP10 attendance writer returned a malformed result."
                )
            self._identity(row[0], command["field_activity_id"], "attendance activity")
            self._identity(row[1], command["membership_id"], "attendance membership")
            if row[2] != command["attendance_status"]:
                raise PostgresFieldActivityPortError(
                    "BP10 attendance writer returned an invalid status."
                )
            self._event_id(row[3])
            return {
                "field_activity_id": row[0],
                "membership_id": row[1],
                "attendance_status": row[2],
                "event_id": row[3],
            }
        except PostgresFieldActivityPortError:
            raise
        except Exception as exc:
            raise PostgresFieldActivityPortError(
                "BP10 attendance database command failed."
            ) from exc

    def record_field_activity_movement(self, **command: Any) -> dict:
        required = {
            "field_activity_id", "from_location_ref", "to_location_ref", "actor_ref",
            "reason", "source_ref", "idempotency_key", "effective_tick",
        }
        if set(command) != required:
            raise ValueError("Invalid BP10 field-activity movement command.")
        if not isinstance(command["field_activity_id"], UUID):
            raise ValueError("field_activity_id must be a UUID.")
        if type(command["effective_tick"]) is not int or command["effective_tick"] < 0:
            raise ValueError("effective_tick must be a non-negative integer.")
        try:
            with self._connect() as conn:
                with conn.cursor() as cur:
                    cur.execute(
                        """SELECT field_activity_id,movement_event_id,sequence_no,
                                  from_location_ref,to_location_ref,effective_tick,event_id
                           FROM sw_police.record_field_activity_movement(%s,%s,%s,%s,%s,%s,%s,%s)""",
                        (
                            command["field_activity_id"], command["from_location_ref"],
                            command["to_location_ref"], command["actor_ref"],
                            command["reason"], command["source_ref"],
                            command["idempotency_key"], command["effective_tick"],
                        ),
                    )
                    row = cur.fetchone()
            if not isinstance(row, (tuple, list)) or len(row) != 7:
                raise PostgresFieldActivityPortError("BP10 movement writer returned a malformed result.")
            self._identity(row[0], command["field_activity_id"], "movement activity")
            if type(row[1]) is not int or row[1] < 1 or type(row[2]) is not int or row[2] < 1:
                raise PostgresFieldActivityPortError("BP10 movement writer returned invalid event sequence identities.")
            if row[3] != command["from_location_ref"] or row[4] != command["to_location_ref"]:
                raise PostgresFieldActivityPortError("BP10 movement writer returned conflicting location references.")
            if row[5] != command["effective_tick"]:
                raise PostgresFieldActivityPortError("BP10 movement writer returned a conflicting effective tick.")
            self._event_id(row[6])
            return {
                "field_activity_id": row[0], "movement_event_id": row[1],
                "sequence_no": row[2], "from_location_ref": row[3],
                "to_location_ref": row[4], "effective_tick": row[5], "event_id": row[6],
            }
        except PostgresFieldActivityPortError:
            raise
        except Exception as exc:
            raise PostgresFieldActivityPortError("BP10 movement database command failed.") from exc

    def record_field_activity_observation(self, **command: Any) -> dict:
        required = {
            "observation_id", "field_activity_id", "observation_type", "description",
            "subject_ref", "location_ref", "actor_ref", "reason", "source_ref",
            "idempotency_key", "effective_tick",
        }
        if set(command) != required:
            raise ValueError("Invalid BP10 field-activity observation command.")
        if not isinstance(command["observation_id"], UUID) or not isinstance(command["field_activity_id"], UUID):
            raise ValueError("Observation and field activity identities must be UUIDs.")
        if type(command["effective_tick"]) is not int or command["effective_tick"] < 0:
            raise ValueError("effective_tick must be a non-negative integer.")
        try:
            with self._connect() as conn:
                with conn.cursor() as cur:
                    cur.execute(
                        """SELECT observation_id,field_activity_id,observation_type,event_id
                           FROM sw_police.record_field_activity_observation(%s,%s,%s,%s,%s,%s,%s,%s,%s,%s,%s)""",
                        (
                            command["observation_id"], command["field_activity_id"],
                            command["observation_type"], command["description"],
                            command["subject_ref"], command["location_ref"],
                            command["actor_ref"], command["reason"], command["source_ref"],
                            command["idempotency_key"], command["effective_tick"],
                        ),
                    )
                    row = cur.fetchone()
            if not isinstance(row, (tuple, list)) or len(row) != 4:
                raise PostgresFieldActivityPortError("BP10 observation writer returned a malformed result.")
            self._identity(row[0], command["observation_id"], "observation")
            self._identity(row[1], command["field_activity_id"], "observation activity")
            if row[2] != command["observation_type"]:
                raise PostgresFieldActivityPortError("BP10 observation writer returned a conflicting type.")
            self._event_id(row[3])
            return {
                "observation_id": row[0], "field_activity_id": row[1],
                "observation_type": row[2], "event_id": row[3],
            }
        except PostgresFieldActivityPortError:
            raise
        except Exception as exc:
            raise PostgresFieldActivityPortError("BP10 observation database command failed.") from exc

    def complete_field_activity(self, **command: Any) -> dict:
        required = {
            "field_activity_id", "actor_ref", "result", "source_ref",
            "idempotency_key", "effective_tick",
        }
        if set(command) != required:
            raise ValueError("Invalid BP10 field-activity completion command.")
        if not isinstance(command["field_activity_id"], UUID):
            raise ValueError("field_activity_id must be a UUID.")
        if type(command["effective_tick"]) is not int or command["effective_tick"] < 0:
            raise ValueError("effective_tick must be a non-negative integer.")
        return self._execute(
            """SELECT field_activity_id,status,event_id
               FROM sw_police.complete_field_activity(%s,%s,%s,%s,%s,%s)""",
            (
                command["field_activity_id"], command["actor_ref"],
                command["result"], command["source_ref"],
                command["idempotency_key"], command["effective_tick"],
            ),
            expected_id=command["field_activity_id"], expected_status="completed",
            label="completion",
        )


    def terminate_field_activity(self, **command: Any) -> dict:
        required = {"field_activity_id","outcome","actor_ref","reason","source_ref","idempotency_key","effective_tick"}
        if set(command) != required:
            raise ValueError("Invalid BP10 field-activity termination command.")
        activity_id = command["field_activity_id"]
        if not isinstance(activity_id, UUID) or command["outcome"] not in {"cancelled","unable"}:
            raise ValueError("Invalid BP10 field-activity termination identity or outcome.")
        if type(command["effective_tick"]) is not int or command["effective_tick"] < 0:
            raise ValueError("effective_tick must be a non-negative integer.")
        return self._execute(
            """SELECT field_activity_id,status,event_id
               FROM sw_police.terminate_field_activity(%s,%s,%s,%s,%s,%s,%s)""",
            (activity_id,command["outcome"],command["actor_ref"],command["reason"],
             command["source_ref"],command["idempotency_key"],command["effective_tick"]),
            expected_id=activity_id,expected_status=command["outcome"],label="termination",
        )

    def pause_field_activity(self, **command: Any) -> dict:
        required = {"pause_id","field_activity_id","actor_ref","reason","source_ref","idempotency_key","effective_tick"}
        if set(command) != required:
            raise ValueError("Invalid BP10 field-activity pause command.")
        if not isinstance(command["pause_id"], UUID) or not isinstance(command["field_activity_id"], UUID):
            raise ValueError("BP10 pause and activity identities must be UUID values.")
        if type(command["effective_tick"]) is not int or command["effective_tick"] < 0:
            raise ValueError("effective_tick must be a non-negative integer.")
        try:
            with self._connect() as conn:
                with conn.cursor() as cur:
                    cur.execute(
                        """SELECT pause_id,pause_state,event_id
                           FROM sw_police.pause_field_activity(%s,%s,%s,%s,%s,%s,%s)""",
                        (command["pause_id"],command["field_activity_id"],command["actor_ref"],
                         command["reason"],command["source_ref"],command["idempotency_key"],command["effective_tick"]),
                    )
                    row=cur.fetchone()
            if not isinstance(row,(tuple,list)) or len(row)!=3:
                raise PostgresFieldActivityPortError("BP10 pause writer returned a malformed result.")
            self._identity(row[0],command["pause_id"],"pause")
            if row[1]!="paused":
                raise PostgresFieldActivityPortError("BP10 pause writer returned an invalid state.")
            self._event_id(row[2])
            return {"pause_id":row[0],"pause_state":row[1],"event_id":row[2]}
        except PostgresFieldActivityPortError:
            raise
        except Exception as exc:
            raise PostgresFieldActivityPortError("BP10 pause database command failed.") from exc

    def resume_field_activity(self, **command: Any) -> dict:
        required = {"pause_id","actor_ref","reason","source_ref","idempotency_key","effective_tick"}
        if set(command) != required:
            raise ValueError("Invalid BP10 field-activity resume command.")
        if not isinstance(command["pause_id"], UUID):
            raise ValueError("pause_id must be a UUID.")
        if type(command["effective_tick"]) is not int or command["effective_tick"] < 0:
            raise ValueError("effective_tick must be a non-negative integer.")
        try:
            with self._connect() as conn:
                with conn.cursor() as cur:
                    cur.execute(
                        """SELECT pause_id,pause_state,event_id,field_activity_status
                           FROM sw_police.resume_field_activity(%s,%s,%s,%s,%s,%s)""",
                        (command["pause_id"],command["actor_ref"],command["reason"],
                         command["source_ref"],command["idempotency_key"],command["effective_tick"]),
                    )
                    row=cur.fetchone()
            if not isinstance(row,(tuple,list)) or len(row)!=4:
                raise PostgresFieldActivityPortError("BP10 resume writer returned a malformed result.")
            self._identity(row[0],command["pause_id"],"pause")
            if row[1]!="resumed" or row[3] not in {"en_route","on_scene"}:
                raise PostgresFieldActivityPortError("BP10 resume writer returned an invalid state.")
            self._event_id(row[2])
            return {"pause_id":row[0],"pause_state":row[1],"event_id":row[2],
                    "field_activity_status":row[3]}
        except PostgresFieldActivityPortError:
            raise
        except Exception as exc:
            raise PostgresFieldActivityPortError("BP10 resume database command failed.") from exc

    def handover_field_activity_automatically(self, **command: Any) -> dict:
        required = {"field_activity_id","receiving_deployment_id","reason","source_ref","idempotency_key","effective_tick"}
        if set(command) != required:
            raise ValueError("Invalid BP10 automatic handover command.")
        if not isinstance(command["field_activity_id"],UUID) or not isinstance(command["receiving_deployment_id"],UUID):
            raise ValueError("BP10 handover identities must be UUID values.")
        if type(command["effective_tick"]) is not int or command["effective_tick"]<0:
            raise ValueError("effective_tick must be a non-negative integer.")
        try:
            with self._connect() as conn:
                with conn.cursor() as cur:
                    cur.execute(
                        """SELECT handover_id,field_activity_id,status,event_id
                           FROM sw_police.handover_field_activity_automatically(%s,%s,%s,%s,%s,%s)""",
                        (command["field_activity_id"],command["receiving_deployment_id"],
                         command["reason"],command["source_ref"],command["idempotency_key"],
                         command["effective_tick"]),
                    )
                    row=cur.fetchone()
            if not isinstance(row,(tuple,list)) or len(row)!=4:
                raise PostgresFieldActivityPortError("BP10 automatic handover returned a malformed result.")
            if not isinstance(row[0],UUID):
                raise PostgresFieldActivityPortError("BP10 handover writer returned an invalid handover identity.")
            self._identity(row[1],command["field_activity_id"],"field activity")
            if row[2]!="handed_over":
                raise PostgresFieldActivityPortError("BP10 automatic handover returned an invalid state.")
            self._event_id(row[3])
            return {"handover_id":row[0],"field_activity_id":row[1],"status":row[2],"event_id":row[3]}
        except PostgresFieldActivityPortError:
            raise
        except Exception as exc:
            raise PostgresFieldActivityPortError("BP10 automatic handover database command failed.") from exc


    def submit_field_activity_report(self, **command: Any) -> dict:
        required = {
            "report_id", "field_activity_id", "report_version", "supersedes_report_id",
            "narrative", "actor_ref", "reason", "source_ref", "idempotency_key",
            "effective_tick",
        }
        if set(command) != required:
            raise ValueError("Invalid BP10 field-report submission command.")
        if not isinstance(command["report_id"], UUID) or not isinstance(command["field_activity_id"], UUID):
            raise ValueError("BP10 report and activity identities must be UUID values.")
        if command["supersedes_report_id"] is not None and not isinstance(command["supersedes_report_id"], UUID):
            raise ValueError("supersedes_report_id must be a UUID or None.")
        if type(command["report_version"]) is not int or command["report_version"] < 1:
            raise ValueError("report_version must be a positive integer.")
        if type(command["effective_tick"]) is not int or command["effective_tick"] < 0:
            raise ValueError("effective_tick must be a non-negative integer.")
        try:
            with self._connect() as conn:
                with conn.cursor() as cur:
                    cur.execute(
                        """SELECT report_id,report_version,activity_end_tick,submitted_tick,event_id
                           FROM sw_police.submit_field_activity_report(%s,%s,%s,%s,%s,%s,%s,%s,%s,%s)""",
                        tuple(command[k] for k in (
                            "report_id", "field_activity_id", "report_version",
                            "supersedes_report_id", "narrative", "actor_ref", "reason",
                            "source_ref", "idempotency_key", "effective_tick",
                        )),
                    )
                    row = cur.fetchone()
            if not isinstance(row, (tuple, list)) or len(row) != 5:
                raise PostgresFieldActivityPortError("BP10 report writer returned a malformed result.")
            self._identity(row[0], command["report_id"], "field report")
            if row[1] != command["report_version"]:
                raise PostgresFieldActivityPortError("BP10 report writer returned a conflicting version.")
            if any(type(row[i]) is not int or row[i] < 0 for i in (2, 3)):
                raise PostgresFieldActivityPortError("BP10 report writer returned invalid tick values.")
            self._event_id(row[4])
            return {
                "report_id": row[0], "report_version": row[1],
                "activity_end_tick": row[2], "submitted_tick": row[3], "event_id": row[4],
            }
        except PostgresFieldActivityPortError:
            raise
        except Exception as exc:
            raise PostgresFieldActivityPortError("BP10 report submission database command failed.") from exc

    def review_field_activity_report(self, **command: Any) -> dict:
        required = {
            "review_id", "report_id", "decision", "reviewer_actor_ref", "reason",
            "source_ref", "idempotency_key", "effective_tick",
        }
        if set(command) != required:
            raise ValueError("Invalid BP10 report-review command.")
        if not isinstance(command["review_id"], UUID) or not isinstance(command["report_id"], UUID):
            raise ValueError("BP10 report-review identities must be UUID values.")
        if command["decision"] not in {"accepted", "returned"}:
            raise ValueError("Unsupported BP10 report-review decision.")
        if type(command["effective_tick"]) is not int or command["effective_tick"] < 0:
            raise ValueError("effective_tick must be a non-negative integer.")
        try:
            with self._connect() as conn:
                with conn.cursor() as cur:
                    cur.execute(
                        """SELECT review_id,report_id,decision,reviewed_tick,event_id
                           FROM sw_police.review_field_activity_report(%s,%s,%s,%s,%s,%s,%s,%s)""",
                        tuple(command[k] for k in (
                            "review_id", "report_id", "decision", "reviewer_actor_ref",
                            "reason", "source_ref", "idempotency_key", "effective_tick",
                        )),
                    )
                    row = cur.fetchone()
            if not isinstance(row, (tuple, list)) or len(row) != 5:
                raise PostgresFieldActivityPortError("BP10 report-review writer returned a malformed result.")
            self._identity(row[0], command["review_id"], "report review")
            self._identity(row[1], command["report_id"], "reviewed report")
            if row[2] != command["decision"] or type(row[3]) is not int or row[3] < 0:
                raise PostgresFieldActivityPortError("BP10 report-review writer returned conflicting state or tick.")
            self._event_id(row[4])
            return {
                "review_id": row[0], "report_id": row[1],
                "decision": row[2], "reviewed_tick": row[3], "event_id": row[4],
            }
        except PostgresFieldActivityPortError:
            raise
        except Exception as exc:
            raise PostgresFieldActivityPortError("BP10 report-review database command failed.") from exc

    def field_activity_report_history(self, field_activity_id: UUID, limit: int = 20) -> list[dict]:
        if not isinstance(field_activity_id, UUID):
            raise ValueError("field_activity_id must be a UUID.")
        if type(limit) is not int or not 1 <= limit <= 100:
            raise ValueError("report history limit must be between 1 and 100.")
        try:
            with self._connect() as conn:
                with conn.cursor() as cur:
                    cur.execute(
                        """SELECT report_id,report_version,supersedes_report_id,narrative,
                                  activity_end_tick,submitted_tick,author_actor_ref,
                                  review_state,reviewer_actor_ref,reviewed_tick,review_reason
                           FROM sw_police.field_activity_report_history(%s,%s)""",
                        (field_activity_id, limit),
                    )
                    rows = cur.fetchall()
            result = []
            for row in rows:
                if not isinstance(row, (tuple, list)) or len(row) != 11:
                    raise PostgresFieldActivityPortError("BP10 report history returned a malformed row.")
                result.append(dict(zip((
                    "report_id", "report_version", "supersedes_report_id", "narrative",
                    "activity_end_tick", "submitted_tick", "author_actor_ref",
                    "review_state", "reviewer_actor_ref", "reviewed_tick", "review_reason",
                ), row, strict=True)))
            return result
        except PostgresFieldActivityPortError:
            raise
        except Exception as exc:
            raise PostgresFieldActivityPortError("BP10 report history query failed.") from exc

    def request_field_activity_external_handoff(self, **command: Any) -> dict:
        required = {
            "handoff_id", "field_activity_id", "target_division", "handoff_kind",
            "source_refs", "authority_ref", "actor_ref", "reason", "source_ref",
            "idempotency_key", "effective_tick",
        }
        if set(command) != required:
            raise ValueError("Invalid BP10 external handoff request.")
        if not isinstance(command["handoff_id"], UUID) or not isinstance(command["field_activity_id"], UUID):
            raise ValueError("BP10 handoff identities must be UUID values.")
        if command["target_division"] not in {
            "BP15","BP16","BP19","BP20","BP21","BP22","BP23","BP25","BP26",
            "BP30","BP31","BP35","BP41","BP42",
        }:
            raise ValueError("Unsupported external handoff owner.")
        if not isinstance(command["source_refs"], (tuple, list)) or not 1 <= len(command["source_refs"]) <= 12:
            raise ValueError("External handoff requires between one and twelve source references.")
        if any(not isinstance(ref, str) or not ref.strip() or len(ref) > 200 for ref in command["source_refs"]):
            raise ValueError("External handoff source references must be bounded non-empty strings.")
        if type(command["effective_tick"]) is not int or command["effective_tick"] < 0:
            raise ValueError("effective_tick must be a non-negative integer.")
        try:
            with self._connect() as conn:
                with conn.cursor() as cur:
                    cur.execute(
                        """SELECT handoff_id,target_division,handoff_state,requested_tick,event_id
                           FROM sw_police.request_field_activity_external_handoff(
                             %s,%s,%s,%s,%s::jsonb,%s,%s,%s,%s,%s,%s
                           )""",
                        (
                            command["handoff_id"], command["field_activity_id"],
                            command["target_division"], command["handoff_kind"],
                            json.dumps(list(command["source_refs"])), command["authority_ref"],
                            command["actor_ref"], command["reason"], command["source_ref"],
                            command["idempotency_key"], command["effective_tick"],
                        ),
                    )
                    row = cur.fetchone()
            if not isinstance(row, (tuple, list)) or len(row) != 5:
                raise PostgresFieldActivityPortError("BP10 external handoff writer returned a malformed result.")
            self._identity(row[0], command["handoff_id"], "external handoff")
            if row[1] != command["target_division"] or row[2] != "queued":
                raise PostgresFieldActivityPortError("BP10 external handoff returned a conflicting owner or state.")
            if type(row[3]) is not int or row[3] < 0:
                raise PostgresFieldActivityPortError("BP10 external handoff returned an invalid request tick.")
            self._event_id(row[4])
            return {
                "handoff_id": row[0], "target_division": row[1],
                "handoff_state": row[2], "requested_tick": row[3], "event_id": row[4],
            }
        except PostgresFieldActivityPortError:
            raise
        except Exception as exc:
            raise PostgresFieldActivityPortError("BP10 external handoff database command failed.") from exc

    def field_activity_external_handoff_history(self, field_activity_id: UUID, limit: int = 20) -> list[dict]:
        if not isinstance(field_activity_id, UUID):
            raise ValueError("field_activity_id must be a UUID.")
        if type(limit) is not int or not 1 <= limit <= 100:
            raise ValueError("external handoff history limit must be between 1 and 100.")
        fields = (
            "handoff_id","target_division","handoff_kind","source_refs","authority_ref",
            "reason","requested_tick","requesting_actor_ref","handoff_state","source_ref",
        )
        try:
            with self._connect() as conn:
                with conn.cursor() as cur:
                    cur.execute(
                        """SELECT handoff_id,target_division,handoff_kind,source_refs,
                                  authority_ref,reason,requested_tick,requesting_actor_ref,
                                  handoff_state,source_ref
                           FROM sw_police.field_activity_external_handoff_history(%s,%s)""",
                        (field_activity_id, limit),
                    )
                    rows = cur.fetchall()
            result = []
            for row in rows:
                if not isinstance(row, (tuple, list)) or len(row) != len(fields):
                    raise PostgresFieldActivityPortError("BP10 external handoff history returned a malformed row.")
                mapped = dict(zip(fields, row, strict=True))
                if (
                    not isinstance(mapped["handoff_id"], UUID)
                    or mapped["target_division"] not in {
                        "BP15","BP16","BP19","BP20","BP21","BP22","BP23","BP25","BP26",
                        "BP30","BP31","BP35","BP41","BP42",
                    }
                    or not isinstance(mapped["source_refs"], list)
                    or mapped["handoff_state"] != "queued"
                    or type(mapped["requested_tick"]) is not int
                ):
                    raise PostgresFieldActivityPortError("BP10 external handoff history returned invalid data.")
                result.append(mapped)
            return result
        except PostgresFieldActivityPortError:
            raise
        except Exception as exc:
            raise PostgresFieldActivityPortError("BP10 external handoff history query failed.") from exc

    def _execute_record(self, query: str, params: tuple, expected_id: UUID,
                        expected_state: str, label: str) -> dict:
        try:
            with self._connect() as conn:
                with conn.cursor() as cur:
                    cur.execute(query,params)
                    row=cur.fetchone()
            if not isinstance(row,(tuple,list)) or len(row)!=3:
                raise PostgresFieldActivityPortError(f"BP10 {label} writer returned a malformed result.")
            self._identity(row[0],expected_id,label)
            if row[1]!=expected_state:
                raise PostgresFieldActivityPortError(f"BP10 {label} writer returned an invalid state.")
            self._event_id(row[2])
            return {f"{label}_id":row[0],"state":row[1],"event_id":row[2]}
        except PostgresFieldActivityPortError:
            raise
        except Exception as exc:
            raise PostgresFieldActivityPortError(f"BP10 {label} database command failed.") from exc

    def start_field_activity_contact(self, **command: Any) -> dict:
        required={"contact_id","field_activity_id","contact_kind","person_ref","identity_status",
                  "contact_basis","consent_state","detention_state","detention_authority_ref",
                  "location_ref","actor_ref","source_ref","idempotency_key","effective_tick"}
        if set(command)!=required or not isinstance(command["contact_id"],UUID) or not isinstance(command["field_activity_id"],UUID):
            raise ValueError("Invalid BP10 contact-start command.")
        result=self._execute_record(
            """SELECT contact_id,contact_state,event_id
               FROM sw_police.start_field_activity_contact(%s,%s,%s,%s,%s,%s,%s,%s,%s,%s,%s,%s,%s,%s)""",
            tuple(command[k] for k in ("contact_id","field_activity_id","contact_kind","person_ref",
             "identity_status","contact_basis","consent_state","detention_state","detention_authority_ref",
             "location_ref","actor_ref","source_ref","idempotency_key","effective_tick")),
            command["contact_id"],"open","contact",
        )
        return {"contact_id":result["contact_id"],"contact_state":result["state"],"event_id":result["event_id"]}

    def end_field_activity_contact(self, **command: Any) -> dict:
        required={"contact_id","outcome","location_ref","actor_ref","source_ref","idempotency_key","effective_tick"}
        if set(command)!=required or not isinstance(command["contact_id"],UUID):
            raise ValueError("Invalid BP10 contact-end command.")
        result=self._execute_record(
            """SELECT contact_id,contact_state,event_id
               FROM sw_police.end_field_activity_contact(%s,%s,%s,%s,%s,%s,%s)""",
            tuple(command[k] for k in ("contact_id","outcome","location_ref","actor_ref","source_ref","idempotency_key","effective_tick")),
            command["contact_id"],"ended","contact",
        )
        return {"contact_id":result["contact_id"],"contact_state":result["state"],"event_id":result["event_id"]}

    def start_field_activity_traffic_event(self, **command: Any) -> dict:
        required={"traffic_event_id","contact_id","vehicle_ref","observed_registration","registration_check_ref",
                  "stop_reason","safe_location_ref","authority_ref","actor_ref","source_ref","idempotency_key","effective_tick"}
        if set(command)!=required or not isinstance(command["traffic_event_id"],UUID) or not isinstance(command["contact_id"],UUID):
            raise ValueError("Invalid BP10 traffic-start command.")
        result=self._execute_record(
            """SELECT traffic_event_id,traffic_state,event_id
               FROM sw_police.start_field_activity_traffic_event(%s,%s,%s,%s,%s,%s,%s,%s,%s,%s,%s,%s)""",
            tuple(command[k] for k in ("traffic_event_id","contact_id","vehicle_ref","observed_registration",
             "registration_check_ref","stop_reason","safe_location_ref","authority_ref","actor_ref","source_ref",
             "idempotency_key","effective_tick")),
            command["traffic_event_id"],"active","traffic_event",
        )
        return {"traffic_event_id":result["traffic_event_id"],"traffic_state":result["state"],"event_id":result["event_id"]}

    def end_field_activity_traffic_event(self, **command: Any) -> dict:
        required={"traffic_event_id","outcome","incident_ref","actor_ref","source_ref","idempotency_key","effective_tick"}
        if set(command)!=required or not isinstance(command["traffic_event_id"],UUID):
            raise ValueError("Invalid BP10 traffic-end command.")
        if command["outcome"] not in {"ended","collision_referred","abandoned"}:
            raise ValueError("Invalid BP10 traffic outcome.")
        result=self._execute_record(
            """SELECT traffic_event_id,traffic_state,event_id
               FROM sw_police.end_field_activity_traffic_event(%s,%s,%s,%s,%s,%s,%s)""",
            tuple(command[k] for k in ("traffic_event_id","outcome","incident_ref","actor_ref","source_ref","idempotency_key","effective_tick")),
            command["traffic_event_id"],command["outcome"],"traffic_event",
        )
        return {"traffic_event_id":result["traffic_event_id"],"traffic_state":result["state"],"event_id":result["event_id"]}

    def record_patrol_checkpoint(self, **command: Any) -> dict:
        required={"checkpoint_event_id","plan_id","beat_id","field_activity_id","checkpoint_ref","result",
                  "actor_ref","reason","source_ref","idempotency_key","effective_tick"}
        if set(command)!=required or any(not isinstance(command[k],UUID) for k in ("checkpoint_event_id","plan_id","beat_id","field_activity_id")):
            raise ValueError("Invalid BP10 checkpoint command.")
        if command["result"] not in {"reached","missed"}:
            raise ValueError("Invalid BP10 checkpoint result.")
        result=self._execute_record(
            """SELECT checkpoint_event_id,checkpoint_result,event_id
               FROM sw_police.record_patrol_checkpoint(%s,%s,%s,%s,%s,%s,%s,%s,%s,%s,%s)""",
            tuple(command[k] for k in ("checkpoint_event_id","plan_id","beat_id","field_activity_id",
             "checkpoint_ref","result","actor_ref","reason","source_ref","idempotency_key","effective_tick")),
            command["checkpoint_event_id"],command["result"],"checkpoint",
        )
        return {"checkpoint_event_id":result["checkpoint_id"],"checkpoint_result":result["state"],"event_id":result["event_id"]}


    def request_field_activity_assistance(self, **command: Any) -> dict:
        required={"assistance_request_id","field_activity_id","request_kind","urgency","reason",
                  "location_ref","actor_ref","source_ref","idempotency_key","effective_tick"}
        if set(command)!=required or not isinstance(command["assistance_request_id"],UUID) or not isinstance(command["field_activity_id"],UUID):
            raise ValueError("Invalid BP10 assistance request command.")
        if command["request_kind"] not in {"backup","medical","supervisor","specialist","distress","interagency"}:
            raise ValueError("Invalid BP10 assistance request kind.")
        if command["urgency"] not in {"routine","urgent","emergency"}:
            raise ValueError("Invalid BP10 assistance urgency.")
        if command["request_kind"]=="distress" and command["urgency"]!="emergency":
            raise ValueError("Officer distress requests must be emergency priority.")
        result=self._execute_record(
            """SELECT assistance_request_id,request_state,event_id
               FROM sw_police.request_field_activity_assistance(%s,%s,%s,%s,%s,%s,%s,%s,%s,%s)""",
            tuple(command[k] for k in ("assistance_request_id","field_activity_id","request_kind","urgency",
             "reason","location_ref","actor_ref","source_ref","idempotency_key","effective_tick")),
            command["assistance_request_id"],"requested","assistance_request",
        )
        return {"assistance_request_id":result["assistance_request_id"],
                "request_state":result["state"],"event_id":result["event_id"]}
