-- BP09 reservation SQL acceptance against disposable PostgreSQL only.
DO $accept$
DECLARE
  first_event bigint;
  replay_event bigint;
  release_event bigint;
  fulfil_event bigint;
  expired_event bigint;
  message_text text;
  v_effective_status text;
BEGIN
  SELECT sw_police.reserve_resource_asset(
    'RES-001','ASSET-CAMERA-01','TASK-01','PERS-01',5,15,'player',
    'AUTH-RESERVE','Reserve camera for investigation task',
    'BP16:RES-001','reserve-camera-001'
  ) INTO first_event;
  SELECT sw_police.reserve_resource_asset(
    'RES-001','ASSET-CAMERA-01','TASK-01','PERS-01',5,15,'player',
    'AUTH-RESERVE','Reserve camera for investigation task',
    'BP16:RES-001','reserve-camera-001'
  ) INTO replay_event;
  IF first_event IS NULL OR replay_event<>first_event THEN
    RAISE EXCEPTION 'reservation replay did not return the original event';
  END IF;

  BEGIN
    PERFORM sw_police.reserve_resource_asset(
      'RES-OVERLAP','ASSET-CAMERA-01','TASK-02','PERS-02',5,12,'player',
      'AUTH-RESERVE','Attempt overlapping reservation',
      'BP16:RES-OVERLAP','reserve-camera-overlap'
    );
    RAISE EXCEPTION 'overlapping active reservation was accepted';
  EXCEPTION WHEN raise_exception THEN
    GET STACKED DIAGNOSTICS message_text=MESSAGE_TEXT;
    IF message_text NOT LIKE '%overlaps an existing active reservation%' THEN
      RAISE;
    END IF;
  END;

  BEGIN
    UPDATE sw_police.resource_asset
    SET location_ref='location:blocked'
    WHERE asset_id='ASSET-CAMERA-01';
    RAISE EXCEPTION 'active reservation did not protect asset location';
  EXCEPTION WHEN raise_exception THEN
    GET STACKED DIAGNOSTICS message_text=MESSAGE_TEXT;
    IF message_text NOT LIKE '%active reservation%' THEN
      RAISE;
    END IF;
  END;

  BEGIN
    BEGIN
      PERFORM sw_police.change_resource_asset_reservation(
        'RES-001','release','player','AUTH-RELEASE',
        'Simulate rollback after reservation release',
        'BP16:RES-001-ROLLBACK','release-camera-rollback'
      );
      RAISE EXCEPTION 'simulated BP16 snapshot failure after release';
    EXCEPTION WHEN raise_exception THEN
      GET STACKED DIAGNOSTICS message_text=MESSAGE_TEXT;
      IF message_text<>'simulated BP16 snapshot failure after release' THEN
        RAISE;
      END IF;
    END;
  END;
  IF (SELECT reservation_state FROM sw_police.resource_asset_reservation
      WHERE reservation_id='RES-001')<>'active' THEN
    RAISE EXCEPTION 'reservation release was not rolled back with BP16 snapshot failure';
  END IF;
  SELECT sw_police.change_resource_asset_reservation(
    'RES-001','release','player','AUTH-RELEASE',
    'Release camera after task cancellation',
    'BP16:RES-001-RELEASE','release-camera-001'
  ) INTO release_event;
  IF release_event IS NULL THEN
    RAISE EXCEPTION 'reservation release returned no event';
  END IF;
  SELECT sw_police.change_resource_asset_reservation(
    'RES-001','release','player','AUTH-RELEASE',
    'Release camera after task cancellation',
    'BP16:RES-001-RELEASE','release-camera-001'
  ) INTO replay_event;
  IF replay_event<>release_event THEN
    RAISE EXCEPTION 'reservation release replay did not return the original event';
  END IF;
  UPDATE sw_police.resource_asset
  SET location_ref='location:2'
  WHERE asset_id='ASSET-CAMERA-01';

  BEGIN
    BEGIN
      PERFORM sw_police.reserve_resource_asset(
        'RES-ROLLBACK','ASSET-CAMERA-01','TASK-ROLLBACK','PERS-01',5,12,'player',
        'AUTH-RESERVE','Simulate rollback after asset reservation',
        'BP16:RES-ROLLBACK','reserve-camera-rollback'
      );
      RAISE EXCEPTION 'simulated BP16 snapshot failure after reservation';
    EXCEPTION WHEN raise_exception THEN
      GET STACKED DIAGNOSTICS message_text=MESSAGE_TEXT;
      IF message_text<>'simulated BP16 snapshot failure after reservation' THEN
        RAISE;
      END IF;
    END;
  END;
  IF EXISTS(SELECT 1 FROM sw_police.resource_asset_reservation
            WHERE reservation_id='RES-ROLLBACK')
     OR EXISTS(SELECT 1 FROM sw_core.simulation_event
               WHERE idempotency_key='BP09:RESERVE:reserve-camera-rollback') THEN
    RAISE EXCEPTION 'asset reservation was not rolled back with BP16 snapshot failure';
  END IF;

  SELECT sw_police.reserve_resource_asset(
    'RES-002','ASSET-CAMERA-01','TASK-03','PERS-01',5,12,'player',
    'AUTH-RESERVE','Reserve camera for second investigation task',
    'BP16:RES-002','reserve-camera-002'
  ) INTO first_event;
  SELECT sw_police.change_resource_asset_reservation(
    'RES-002','fulfil','player','AUTH-FULFIL',
    'Fulfil camera use after completed task',
    'BP16:RES-002-FULFIL','fulfil-camera-002'
  ) INTO fulfil_event;
  IF fulfil_event IS NULL THEN
    RAISE EXCEPTION 'reservation fulfilment returned no event';
  END IF;
  SELECT effective_status INTO v_effective_status
  FROM sw_police.resource_asset_reservation_status
  WHERE reservation_id='RES-002';
  IF v_effective_status<>'fulfilled' THEN
    RAISE EXCEPTION 'fulfilled reservation status projection is incorrect';
  END IF;

  SELECT sw_police.reserve_resource_asset(
    'RES-003','ASSET-CAMERA-01','TASK-04','PERS-01',5,7,'player',
    'AUTH-RESERVE','Reserve camera for short task window',
    'BP16:RES-003','reserve-camera-003'
  ) INTO first_event;
  UPDATE sw_runtime.state SET world_tick=7 WHERE singleton=1;
  BEGIN
    PERFORM sw_police.change_resource_asset_reservation(
      'RES-003','release','player','AUTH-RELEASE',
      'Attempt to release expired camera reservation',
      'BP16:RES-003-RELEASE','release-camera-003'
    );
    RAISE EXCEPTION 'expired reservation was changed';
  EXCEPTION WHEN raise_exception THEN
    GET STACKED DIAGNOSTICS message_text=MESSAGE_TEXT;
    IF message_text NOT LIKE '%reservation is no longer active%' THEN
      RAISE;
    END IF;
  END;

  BEGIN
    UPDATE sw_police.resource_asset_reservation_event
    SET reason='tampered'
    WHERE reservation_id='RES-001';
    RAISE EXCEPTION 'reservation history update was accepted';
  EXCEPTION WHEN raise_exception THEN
    GET STACKED DIAGNOSTICS message_text=MESSAGE_TEXT;
    IF message_text NOT LIKE '%append-only%' THEN
      RAISE;
    END IF;
  END;

  IF (SELECT count(*) FROM sw_police.resource_asset_reservation_event)<>5 THEN
    RAISE EXCEPTION 'reservation event history has an unexpected row count';
  END IF;
END
$accept$;
