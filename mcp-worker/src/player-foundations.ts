export interface FoundationalCanon {
  readonly gameName:string;readonly playableCityCount:number;readonly sovereignJurisdictionCount:number;
  readonly populationCap:number;readonly openingCivilianPopulation:number;readonly openingPolicePopulation:number;
  readonly openingPopulation:number;readonly openingHeadroom:number;readonly minimumDistinctBusinesses:number;
  readonly humanPlayerCount:number;readonly universalNamingStandard:string;readonly textFirst:boolean;
  readonly offlineTimeAdvancement:boolean;
}
export const FOUNDATIONAL_CANON:FoundationalCanon=Object.freeze({
  gameName:"Saltwater",playableCityCount:1,sovereignJurisdictionCount:1,populationCap:10000,
  openingCivilianPopulation:9000,openingPolicePopulation:500,openingPopulation:9500,openingHeadroom:500,
  minimumDistinctBusinesses:10000,humanPlayerCount:1,universalNamingStandard:"SW-UNS-001",
  textFirst:true,offlineTimeAdvancement:false
});
export function validateFoundationalCanon(canon:FoundationalCanon=FOUNDATIONAL_CANON):void {
  if(canon.playableCityCount!==1||canon.sovereignJurisdictionCount!==1)throw new Error("Saltwater has exactly one playable city and jurisdiction");
  if(canon.openingCivilianPopulation+canon.openingPolicePopulation!==canon.openingPopulation)throw new Error("opening population cohorts do not reconcile");
  if(canon.openingPopulation+canon.openingHeadroom!==canon.populationCap)throw new Error("opening population and headroom do not reconcile");
  if(canon.populationCap!==10000||canon.minimumDistinctBusinesses<10000)throw new Error("foundational Saltwater population/business limits changed");
  if(canon.humanPlayerCount!==1||!canon.textFirst||canon.offlineTimeAdvancement)throw new Error("foundational single-player/time/interface rules changed");
  if(canon.universalNamingStandard!=="SW-UNS-001")throw new Error("SW-UNS-001 is the mandatory universal naming authority");
}
validateFoundationalCanon();
