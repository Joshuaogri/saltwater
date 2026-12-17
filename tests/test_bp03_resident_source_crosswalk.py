from runtime.bp03_resident_source_crosswalk import stable_id


def test_bp03_bp04_address_identity_matches_live_bp02_mapping():
    assert stable_id("SWA", "SWADDR-BPCSWD02N201701") == "SWA-0016C360DEB8F4C9"


def test_bp03_bp04_parcel_identity_matches_live_bp02_mapping():
    assert stable_id("SWP", "BPC-SWD02N2-017-01") == "SWP-B972C92A88BD6A74"
