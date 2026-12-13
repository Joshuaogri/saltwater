import json,unittest
from pathlib import Path
from runtime.property_tenure_generator import _expand_columnar
from runtime.global_estate_capacity_audit import build_estate_capacity_audit, assess_household_capacity, assess_facility_service_capacity
ROOT=Path(__file__).resolve().parents[2]
def load(path): return _expand_columnar(json.loads((ROOT/path).read_text()))
class GlobalEstateCapacityAuditTests(unittest.TestCase):
 @classmethod
 def setUpClass(cls):
  cls.geo=json.loads((ROOT/"data/geography/saltwater-geography-v1.json").read_text())
  cls.world=load("data/property/saltwater-property-world-v1.json")
  cls.businesses=load("data/business/saltwater-business-registry-v1.json")
  cls.data=build_estate_capacity_audit(cls.geo,cls.world,cls.businesses)
 def test_household_capacity_is_an_estimate_not_authority(self):
  sample=[{"unit_class":"dwelling","floor_area_m2":25},{"unit_class":"dwelling","floor_area_m2":40},{"unit_class":"dwelling","floor_area_m2":60},{"unit_class":"dwelling","floor_area_m2":85},{"unit_class":"dwelling","floor_area_m2":120},{"unit_class":"office","floor_area_m2":200}]
  result=assess_household_capacity(sample)
  self.assertEqual(result["eligible_dwelling_unit_count"],5)
  self.assertEqual(result["low_person_capacity_estimate"],8)
  self.assertEqual(result["planning_person_capacity_estimate"],12)
  self.assertEqual(result["high_person_capacity_estimate"],15)
  self.assertEqual(result["status"],"PLANNING_ESTIMATE_ONLY_NOT_ADMISSION_CAPACITY")
  self.assertEqual(result["units_with_unknown_or_missing_area"],0)
 def test_household_assessment_integrated_without_changing_unit_count(self):
  assessment=self.data["summary"]["household_capacity_assessment"]
  self.assertEqual(assessment["eligible_dwelling_unit_count"],self.data["summary"]["units_by_class"]["dwelling"])
  self.assertEqual(assessment["status"],"PLANNING_ESTIMATE_ONLY_NOT_ADMISSION_CAPACITY")
  self.assertGreaterEqual(assessment["high_person_capacity_estimate"],assessment["planning_person_capacity_estimate"])
  self.assertGreaterEqual(assessment["planning_person_capacity_estimate"],assessment["low_person_capacity_estimate"])
 def test_facility_and_service_capacity_keeps_units_and_availability_separate(self):
  facilities=[
   {"facility_type":"healthcare","facility_status":"active","availability_status":"available","capacity_value":80,"capacity_unit":"beds"},
   {"facility_type":"healthcare","facility_status":"active","availability_status":"limited","capacity_value":20,"capacity_unit":"beds"},
   {"facility_type":"transport_terminal","facility_status":"active","availability_status":"available","capacity_value":1200,"capacity_unit":"passengers_per_hour"},
   {"facility_type":"healthcare","facility_status":"inactive","availability_status":"available","capacity_value":50,"capacity_unit":"beds"},
  ]
  services=[
   {"service_type":"emergency_care","service_status":"active","availability_status":"available","capacity_value":20,"capacity_unit":"patients_per_hour"},
   {"service_type":"public_transport","service_status":"active","availability_status":"limited","capacity_value":12,"capacity_unit":"vehicles"},
  ]
  result=assess_facility_service_capacity(facilities,services)
  self.assertEqual(result["status"],"REGISTERED_CAPACITY_ONLY_NOT_CITYWIDE_POPULATION_CAPACITY")
  beds=next(x for x in result["facilities_by_type_and_unit"] if x["capacity_unit"]=="beds")
  self.assertEqual(beds["registered_capacity"],150)
  self.assertEqual(beds["active_available_capacity"],80)
  self.assertEqual(beds["active_limited_nominal_capacity"],20)
  self.assertEqual(beds["active_available_record_count"],1)
  self.assertEqual(result["services_by_type_and_unit"][0]["active_available_capacity"],20)

 def test_citywide_capacity_fails_closed_without_authoritative_service_evidence(self):
  summary=self.data["summary"]
  assessment=summary["citywide_support_capacity_assessment"]
  self.assertEqual(assessment["status"],"NOT_ASSESSED")
  self.assertEqual(assessment["opening_phase_population_admission_limit"],10000)
  self.assertIsNone(assessment["permanent_population_ceiling"])
  self.assertEqual(assessment["admission_authority"],"NOT_AUTHORISED_BY_THIS_ASSESSMENT")
  self.assertEqual(assessment["housing"],"PLANNING_ESTIMATE_ONLY_NOT_ADMISSION_CAPACITY")
  self.assertEqual(assessment["facilities_and_services"],"SOURCE_NOT_SUPPLIED_NOT_ASSESSED")
  self.assertEqual(assessment["transport_and_port_throughput"],"SOURCE_NOT_SUPPLIED_NOT_ASSESSED")

 def test_citywide_capacity_uses_existing_building_services_assessment(self):
  household=assess_household_capacity([{"unit_class":"dwelling","floor_area_m2":60}])
  infrastructure={"status":"COVERAGE_RECORDS_ONLY_QUANTITATIVE_CITY_CAPACITY_UNKNOWN"}
  facilities={"status":"SOURCE_NOT_SUPPLIED_NOT_ASSESSED"}
  result=__import__("runtime.global_estate_capacity_audit",fromlist=["assess_citywide_support_capacity"]).assess_citywide_support_capacity(household,infrastructure,facilities)
  self.assertEqual(result["utilities"],infrastructure["status"])
  self.assertEqual(result["status"],"NOT_ASSESSED")
  self.assertEqual(result["opening_phase_population_admission_limit"],10000)

 def test_citywide_capacity_fails_closed_without_authoritative_service_evidence(self):
  summary=self.data["summary"]
  assessment=summary["citywide_support_capacity_assessment"]
  self.assertEqual(assessment["status"],"NOT_ASSESSED")
  self.assertEqual(assessment["opening_phase_population_admission_limit"],10000)
  self.assertIsNone(assessment["permanent_population_ceiling"])
  self.assertEqual(assessment["admission_authority"],"NOT_AUTHORISED_BY_THIS_ASSESSMENT")
  self.assertEqual(assessment["housing"],"PLANNING_ESTIMATE_ONLY_NOT_ADMISSION_CAPACITY")
  self.assertEqual(assessment["facilities_and_services"],"SOURCE_NOT_SUPPLIED_NOT_ASSESSED")
  self.assertEqual(assessment["transport_and_port_throughput"],"SOURCE_NOT_SUPPLIED_NOT_ASSESSED")

 def test_citywide_capacity_uses_existing_building_services_assessment(self):
  household=assess_household_capacity([{"unit_class":"dwelling","floor_area_m2":60}])
  infrastructure={"status":"COVERAGE_RECORDS_ONLY_QUANTITATIVE_CITY_CAPACITY_UNKNOWN"}
  facilities={"status":"SOURCE_NOT_SUPPLIED_NOT_ASSESSED"}
  from runtime.global_estate_capacity_audit import assess_citywide_support_capacity
  result=assess_citywide_support_capacity(household,infrastructure,facilities)
  self.assertEqual(result["utilities"],infrastructure["status"])
  self.assertEqual(result["status"],"NOT_ASSESSED")
  self.assertEqual(result["opening_phase_population_admission_limit"],10000)

 def test_missing_facility_registry_is_explicitly_not_assessed(self):
  result=self.data["summary"]["facility_service_capacity_assessment"]
  self.assertEqual(result["status"],"SOURCE_NOT_SUPPLIED_NOT_ASSESSED")
  self.assertEqual(result["facility_count"],0)
  self.assertEqual(result["service_count"],0)

 def test_building_free_site_count_uses_property_identity_not_difference(self):
  properties_with_buildings = {x["property_id"] for x in self.world["buildings"]}
  expected = sum(1 for x in self.world["properties"] if x["property_id"] not in properties_with_buildings)
  self.assertEqual(self.data["summary"]["properties_without_buildings"], expected)
  self.assertGreaterEqual(self.data["summary"]["properties_without_buildings"], 0)
 def test_source_totals_reconcile(self):
  s=self.data["summary"]
  self.assertEqual(s["property_site_count"],len(self.world["properties"]))
  self.assertEqual(s["building_count"],len(self.world["buildings"]))
  self.assertEqual(s["premises_count"],len(self.world["premises"]))
  self.assertEqual(s["unit_count"],len(self.world["units"]))
  self.assertEqual(s["business_count"],len(self.businesses["businesses"]))
  self.assertEqual(s["establishment_count"],len(self.businesses["establishments"]))
 def test_floor_area_and_height_are_source_derived(self):
  s=self.data["summary"]
  self.assertEqual(s["maximum_storeys_above"],max(x["storeys_above"] for x in self.world["buildings"]))
  self.assertEqual(s["gross_floor_area_m2"],round(sum(x["gross_floor_area_m2"] for x in self.world["buildings"]),3))
  self.assertGreater(s["gross_floor_area_m2"],0)
 def test_district_asset_totals_reconcile(self):
  rows=self.data["summary"]["district_asset_registers"]
  self.assertEqual(sum(x["properties"] for x in rows),len(self.world["properties"]))
  self.assertEqual(sum(x["buildings"] for x in rows),len(self.world["buildings"]))
  self.assertEqual(sum(x["units"] for x in rows),len(self.world["units"]))
  self.assertEqual(sum(x["establishments"] for x in rows),len(self.businesses["establishments"]))
 def test_global_hub_scale_gap_is_explicit(self):
  findings={x["finding_id"]:x for x in self.data["capacity_findings"]}
  self.assertEqual(findings["ESTATE-001"]["severity"],"high")
  self.assertEqual(findings["ESTATE-002"]["severity"],"high")
  self.assertEqual(findings["ESTATE-003"]["severity"],"high")
  self.assertEqual(self.data["design_constraints"]["opening_phase_population_cap"],10000)
  self.assertIsNone(self.data["design_constraints"]["permanent_population_ceiling"])
  self.assertEqual(self.data["design_constraints"]["population_capacity_model"],"dynamic_supported_capacity")
  self.assertEqual(self.data["design_constraints"]["population_capacity_status"],"NOT_ASSESSED")
  self.assertGreaterEqual(self.data["summary"]["buildings_at_least_20_storeys"],1)
  self.assertEqual(self.data["summary"]["vertical_profile_code"],"GLOBAL-ESTATE-VERTICAL-V1")
  self.assertTrue(self.data["design_constraints"]["one_city_only"])
 def test_audit_does_not_create_people_or_change_world(self):
  self.assertEqual(self.data["summary"]["people_records_created"],0)
  self.assertEqual(self.data["summary"]["population_records_created"],0)
  self.assertTrue(self.data["design_constraints"]["no_geometry_mutated"])
  self.assertTrue(self.data["design_constraints"]["no_operational_property_records_created"])
 def test_deterministic(self):
  other=build_estate_capacity_audit(self.geo,self.world,self.businesses)
  self.assertEqual(self.data["manifest_sha256"],other["manifest_sha256"])
if __name__=="__main__": unittest.main()
