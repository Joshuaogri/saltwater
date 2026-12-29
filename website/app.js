const MAP="./assets/saltwater-connected-city-map-v1.svg?v=curved-isometric-20261211";
const ATLAS="./assets/saltwater-master-map-v2-atlas.svg";
const PLAYER_API="https://saltwater-player-api.vercel.app";
let playerCredential=null;
let roadTravelState={enabled:false,journeyId:null,state:null,currentPosition:null,destination:null};
let roadEndpointSelection="origin";
let pendingRoadCarState=null;
let roadRouteLayer=null;
let roadRouteJourneyId=null;
function updateRoadCarOnMap(position,fromPosition=null,animate=false){
 const map=document.getElementById("map-image");
 const svg=map&&map.contentDocument&&map.contentDocument.documentElement;
 const geometry=svg&&svg.querySelector("#city-geometry");
 const mapState=document.getElementById("map-load-state");
 if(!svg||!geometry){pendingRoadCarState={position,fromPosition,animate};return false}
 const ns="http://www.w3.org/2000/svg";
 const journeyId=roadTravelState.journeyId||"unassigned";
 if(!roadRouteLayer||roadRouteLayer.ownerSVGElement!==svg){
  roadRouteLayer=svg.querySelector("#sw-player-travelled-route");
  if(!roadRouteLayer){
   roadRouteLayer=document.createElementNS(ns,"g");
   roadRouteLayer.setAttribute("id","sw-player-travelled-route");
   roadRouteLayer.setAttribute("pointer-events","none");
   roadRouteLayer.setAttribute("aria-label","Roads travelled on the current journey");
   svg.appendChild(roadRouteLayer);
  }
 }
 const svgMatrix=svg.getCTM(),geometryMatrix=geometry.getCTM();
 if(svgMatrix&&geometryMatrix){
  const geometryInSvg=svgMatrix.inverse().multiply(geometryMatrix);
  roadRouteLayer.setAttribute("transform","matrix("+[geometryInSvg.a,geometryInSvg.b,geometryInSvg.c,geometryInSvg.d,geometryInSvg.e,geometryInSvg.f].join(" ")+")");
 }
 if(roadRouteLayer.parentNode!==svg)svg.appendChild(roadRouteLayer);
 const roadLayer=roadRouteLayer;
 if(roadRouteJourneyId!==journeyId){
  roadRouteLayer.replaceChildren();
  roadRouteJourneyId=journeyId;
 }
 const travelledSegment=fromPosition&&position&&fromPosition!==position?[...svg.querySelectorAll(".road-segment")].find(item=>
  (item.getAttribute("data-from-node")===fromPosition&&item.getAttribute("data-to-node")===position)||
  (item.getAttribute("data-from-node")===position&&item.getAttribute("data-to-node")===fromPosition)
 ):null;
 if(travelledSegment){
  const centre=travelledSegment.querySelector(".road-center");
  if(centre){
   const highlight=centre.cloneNode(false);
   highlight.removeAttribute("id");
   const sourceMatrix=centre.getCTM(),targetMatrix=roadRouteLayer.getCTM();
   if(sourceMatrix&&targetMatrix){
    const relativeMatrix=targetMatrix.inverse().multiply(sourceMatrix);
    highlight.removeAttribute("transform");
    highlight.setAttribute("transform","matrix("+[relativeMatrix.a,relativeMatrix.b,relativeMatrix.c,relativeMatrix.d,relativeMatrix.e,relativeMatrix.f].join(" ")+")");
   }
   highlight.setAttribute("class","player-travelled-road");
   highlight.setAttribute("fill","none");
   highlight.setAttribute("stroke","#24d9ff");
   highlight.setAttribute("stroke-width","96");
   highlight.setAttribute("style","display:inline!important;visibility:visible!important;opacity:1!important;stroke:#24d9ff!important;stroke-width:96!important;stroke-opacity:0.96!important;fill:none!important;filter:drop-shadow(0 0 18px #24d9ff)!important");
   highlight.setAttribute("stroke-linecap","round");
   highlight.setAttribute("stroke-linejoin","round");
   highlight.setAttribute("stroke-opacity","0.96");
   highlight.setAttribute("filter","drop-shadow(0 0 14px #24d9ff)");
   highlight.setAttribute("data-from-node",fromPosition);
   highlight.setAttribute("data-to-node",position);
   const length=typeof centre.getTotalLength==="function"?centre.getTotalLength():0;
   if(animate&&length>0){
    highlight.setAttribute("stroke-dasharray",length+" "+length);
    highlight.setAttribute("stroke-dashoffset",String(length));
    const reveal=document.createElementNS(ns,"animate");
    reveal.setAttribute("attributeName","stroke-dashoffset");
    reveal.setAttribute("from",String(length));
    reveal.setAttribute("to","0");
    reveal.setAttribute("dur","2.6s");
    reveal.setAttribute("fill","freeze");
    highlight.appendChild(reveal);
    roadRouteLayer.appendChild(highlight);
    if(typeof reveal.beginElement==="function")reveal.beginElement();
   }else roadRouteLayer.appendChild(highlight);
  }
 }
 let marker=svg.querySelector("#sw-player-road-car");
 if(!marker){
  marker=document.createElementNS(ns,"g");
  marker.setAttribute("id","sw-player-road-car");
  marker.setAttribute("pointer-events","none");
  marker.setAttribute("aria-label","Player car — saved road position");
  marker.setAttribute("style","display:inline;visibility:visible;opacity:1;filter:drop-shadow(0 5px 8px #000);");
  const body=document.createElementNS(ns,"path");
  body.setAttribute("d","M-126,-48 Q-118,-65 -92,-68 L70,-68 Q103,-66 116,-42 L130,-12 L130,35 Q122,65 94,68 L-92,68 Q-120,64 -130,38 L-130,-18 Q-130,-37 -126,-48 Z");
  body.setAttribute("fill","#f5a900");body.setAttribute("stroke","#101923");body.setAttribute("stroke-width","13");body.setAttribute("stroke-linejoin","round");marker.appendChild(body);
  const bonnet=document.createElementNS(ns,"path");bonnet.setAttribute("d","M72,-48 L103,-36 L117,-10 L117,10 L72,10 Z");bonnet.setAttribute("fill","#ffc43d");bonnet.setAttribute("stroke","#8e5b08");bonnet.setAttribute("stroke-width","4");marker.appendChild(bonnet);
  const cabin=document.createElementNS(ns,"path");cabin.setAttribute("d","M-54,-49 L45,-49 Q62,-46 68,-27 L68,28 Q62,49 44,49 L-54,49 Q-69,43 -69,25 L-69,-25 Q-69,-43 -54,-49 Z");cabin.setAttribute("fill","#102b3b");cabin.setAttribute("stroke","#d9e8ef");cabin.setAttribute("stroke-width","7");marker.appendChild(cabin);
  const glass=document.createElementNS(ns,"path");glass.setAttribute("d","M-53,-40 L-7,-40 L-7,40 L-53,40 Q-60,35 -60,24 L-60,-24 Q-60,-35 -53,-40 Z M3,-40 L43,-40 Q57,-34 60,-21 L60,21 Q57,34 43,40 L3,40 Z");glass.setAttribute("fill","#5790a8");glass.setAttribute("stroke","#14232c");glass.setAttribute("stroke-width","4");marker.appendChild(glass);
  for(const [x,y] of [[-93,-73],[54,-73],[-93,53],[54,53]]){const wheel=document.createElementNS(ns,"rect");wheel.setAttribute("x",String(x));wheel.setAttribute("y",String(y));wheel.setAttribute("width","43");wheel.setAttribute("height","20");wheel.setAttribute("rx","7");wheel.setAttribute("fill","#080d12");wheel.setAttribute("stroke","#71808a");wheel.setAttribute("stroke-width","4");marker.appendChild(wheel);}
  for(const x of [-99,99]){const lamp=document.createElementNS(ns,"rect");lamp.setAttribute("x",String(x-10));lamp.setAttribute("y","-15");lamp.setAttribute("width","22");lamp.setAttribute("height","30");lamp.setAttribute("rx","7");lamp.setAttribute("fill","#fff5c6");lamp.setAttribute("stroke","#7b520c");lamp.setAttribute("stroke-width","3");marker.appendChild(lamp);}
  const lightbar=document.createElementNS(ns,"g");const red=document.createElementNS(ns,"rect");red.setAttribute("x","-20");red.setAttribute("y","-58");red.setAttribute("width","20");red.setAttribute("height","10");red.setAttribute("rx","3");red.setAttribute("fill","#ff455c");lightbar.appendChild(red);const blue=document.createElementNS(ns,"rect");blue.setAttribute("x","1");blue.setAttribute("y","-58");blue.setAttribute("width","20");blue.setAttribute("height","10");blue.setAttribute("rx","3");blue.setAttribute("fill","#37c9ff");lightbar.appendChild(blue);marker.appendChild(lightbar);
  const lettering=document.createElementNS(ns,"text");lettering.setAttribute("x","-1");lettering.setAttribute("y","5");lettering.setAttribute("text-anchor","middle");lettering.setAttribute("font-family","Arial,sans-serif");lettering.setAttribute("font-size","13");lettering.setAttribute("font-weight","900");lettering.setAttribute("letter-spacing","2");lettering.setAttribute("fill","#f2f7fa");lettering.textContent="POLICE";marker.appendChild(lettering);
  const title=document.createElementNS(ns,"title");
  title.textContent="Your car · current road position";
  marker.appendChild(title);
 }
 const segments=[...svg.querySelectorAll(".road-segment")];
 const pointFor=(nodeRef,preferredSegment=null)=>{
  if(!nodeRef)return null;
  const segment=preferredSegment
   ||segments.find(item=>item.getAttribute("data-from-node")===nodeRef)
   ||segments.find(item=>item.getAttribute("data-to-node")===nodeRef);
  const path=segment&&segment.querySelector(".road-center");
  let x=NaN,y=NaN,angle=0;
  if(path&&typeof path.getPointAtLength==="function"){
   const length=path.getTotalLength();
   const atStart=segment.getAttribute("data-from-node")===nodeRef;
   const point=path.getPointAtLength(atStart?0:length);
   const before=path.getPointAtLength(atStart?0:Math.max(0,length-2));
   const after=path.getPointAtLength(atStart?Math.min(2,length):length);
   const sourceMatrix=path.getCTM(),targetMatrix=roadLayer.getCTM();
   const relativeMatrix=sourceMatrix&&targetMatrix?targetMatrix.inverse().multiply(sourceMatrix):null;
   const mappedPoint=relativeMatrix?new DOMPoint(point.x,point.y).matrixTransform(relativeMatrix):point;
   const mappedBefore=relativeMatrix?new DOMPoint(before.x,before.y).matrixTransform(relativeMatrix):before;
   const mappedAfter=relativeMatrix?new DOMPoint(after.x,after.y).matrixTransform(relativeMatrix):after;
   x=mappedPoint.x;y=mappedPoint.y;
   angle=Math.atan2(mappedAfter.y-mappedBefore.y,mappedAfter.x-mappedBefore.x)*180/Math.PI;
  }else{
   const junction=[...svg.querySelectorAll(".junction-node")].find(node=>node.getAttribute("data-id")===nodeRef);
   if(junction){x=Number(junction.getAttribute("cx"));y=Number(junction.getAttribute("cy"));}
  }
  return Number.isFinite(x)&&Number.isFinite(y)?{x,y,angle}:null;
 };
 marker.querySelectorAll("animateMotion").forEach(node=>node.remove());
 const from=pointFor(fromPosition,travelledSegment),to=pointFor(position,travelledSegment);
 if(animate&&from&&to&&fromPosition!==position){
  const segment=travelledSegment;
  const path=segment&&segment.querySelector(".road-center");
  if(path){
   marker.setAttribute("transform","scale(1.7)");
   const motion=document.createElementNS(ns,"animateMotion");
   const sourceMatrix=path.getCTM(),targetMatrix=roadLayer.getCTM();
   const relativeMatrix=sourceMatrix&&targetMatrix?targetMatrix.inverse().multiply(sourceMatrix):null;
   const length=path.getTotalLength(),steps=Math.max(2,Math.ceil(length/25)),commands=[];
   for(let index=0;index<=steps;index++){
    const point=path.getPointAtLength(length*index/steps);
    const mapped=relativeMatrix?new DOMPoint(point.x,point.y).matrixTransform(relativeMatrix):point;
    commands.push((index?"L":"M")+mapped.x.toFixed(2)+" "+mapped.y.toFixed(2));
   }
   motion.setAttribute("dur","2.6s");motion.setAttribute("path",commands.join(" "));motion.setAttribute("additive","sum");
   motion.setAttribute("rotate","auto");motion.setAttribute("fill","freeze");
   marker.appendChild(motion);
   if(typeof motion.beginElement==="function")motion.beginElement();
  }else{
   marker.setAttribute("transform","translate("+to.x+" "+to.y+") rotate("+to.angle+") scale(1.7)");
  }
 }else if(to){
  marker.setAttribute("transform","translate("+to.x+" "+to.y+") rotate("+to.angle+") scale(1.7)");
 }
 marker.setAttribute("visibility",to?"visible":"hidden");
 marker.setAttribute("opacity",to?"1":"0");
 marker.setAttribute("data-position",position);
 if(marker.parentNode!==roadLayer)roadLayer.appendChild(marker);
 if(mapState){
  mapState.textContent=to?"CONNECTED MAP LOADED · YOUR CAR AT "+position:"CONNECTED MAP LOADED · CAR POSITION NOT FOUND: "+position;
  mapState.classList.toggle("error",!to);
 }
 return Boolean(to);
}
const BP=[["BP01","Game Identity, Foundations and Governing Rules","Canon, player agency, one-city boundaries, hidden information, governing rules and controlled change.","Foundations","not-measured","47 criteria inventoried; evidence reconciliation remains incomplete.","Canon and world rules|Player identity and agency|Single-player boundaries|Hidden information|Core state and events|Change authority"],["BP02","Sovereign City-State and Geographical Architecture","One playable city-state: districts, neighbourhoods, roads, bridges, addresses, parcels, routes and spatial references.","City geography","verified","37/37 criteria passed. The accepted geography baseline is available in the master atlas.","City overview|Districts and neighbourhoods|Road register|Road segments and bridges|Junctions and access|Addresses and parcels|Master city map|Spatial references"],["BP03","Population and Individual Simulation","Canonical people, identity, lifecycle, households, NPC profiles and an uncapped distinct-person population ledger including police.","People and NPCs","not-measured","51 criteria inventoried; criterion-to-evidence reconciliation remains incomplete.","Population overview|People registry|Households and residences|Identity and naming|Life events|NPC profiles|Population ledger"],["BP04","Built World, Property, Businesses and Organisations","Buildings, premises, ownership, tenancy, businesses, public bodies, infrastructure and essential city services.","Built world","verified","48/48 criteria passed. The source/gameplay acceptance baseline is recorded; production release remains separate.","Built-world overview|Property register|Buildings and structures|Premises and units|Ownership and tenure|Business directory|Organisations and institutions|Facilities and services|Access and property lifecycle"],["BP05","Police Architecture","Police mandate, command hierarchy, ranks, divisions, units as organisational components, posts and reporting authority.","Police organisation","partial","38/49 criteria verified (77.6%); 3 partial, 6 externally blocked and 2 interagency criteria not evidenced.","Police service overview|Command hierarchy|Ranks and grades|Divisions and portfolios|Posts and establishments|Authority boundaries|Command continuity"],["BP06","Police Personnel","Individual police personnel identity, recruitment, service engagement, personnel dossier, employment status, service-number history and personnel-side supervision records.","Personnel","partial","Personnel foundations and opening cohort are implemented; three former consolidated gameplay tests passed as supporting evidence. Original PERS catalogue and full lifecycle traceability remain open.","Personnel directory|Officer profile|Recruitment and entry|Service and career history|Service state|Supervision history|Personnel reporting"],["BP07","Career System","Recruit entry, probation, rank and career episodes, promotion, transfer, retirement and career eligibility.","Career","partial","Opening career episodes and several NPC career/post transitions have evidence; full CAREER catalogue and lifecycle acceptance remain open.","Recruit progression|Rank history|Career episodes|Promotion|Transfer|Retirement|Career eligibility"],["BP08","Units and Deployment","Unit establishment, staffing, membership, supervisory readiness, deployment, vehicle reservation, availability and return lifecycle.","Units and deployment","partial","Unit readiness, membership, deployment and vehicle-reservation slices have disposable acceptance evidence; full UNIT catalogue remains open.","Unit directory|Unit establishment|Membership|Supervision|Deployment|Vehicle allocation|Return and availability"],["BP09","Police Resources","Police fleet, equipment, facilities, stores, availability, maintenance and resource readiness.","Police resources","partial","Resource catalogues, asset records and readiness projections exist; full resource lifecycle and original acceptance mapping remain open.","Fleet|Equipment|Facilities|Asset register|Readiness|Maintenance|Resource allocation"],["BP10","Patrol Operations","Patrol beats, routine and proactive patrol, response, field activity, traffic, officer welfare and supervisory field operations.","Patrol","partial","A field-activity lifecycle slice has focused acceptance; patrol coverage, beat allocation, route planning, shift handover and wider field operations remain open.","Patrol beats|Shift briefing|Field activity|Officer location|Movement checkpoints|Observations|Traffic activity|Handover"],["BP11","Emergency Communications","Emergency/non-emergency call intake, call-taking, triage, CAD, radio, dispatch, unit status and communication chronology.","Communications","partial","Dispatch lifecycle and call-to-response evidence exists under consolidated work; original COM catalogue and communications-specific traceability remain open.","Call intake|Call queue|Triage|CAD|Radio|Dispatch|Unit status|Communication history"],["BP12","Incident Management","Incident creation, classification, attendance, command, actions, resource links, reports, handover and closure.","Incident management","partial","Incident operations, call lineage, response and continuity slices have evidence; complete original incident acceptance remains open.","Incident register|Classification|Attendance|Incident command|Actions and resources|Reports|Handover|Closure"],["BP13","Crime Architecture","Offence and non-offence taxonomy, elements, classification, severity, reporting routes and distinction between occurrence, allegation and proven finding.","Crime model","not-run","The original BP13 catalogue and criterion-to-test map have not yet been reconciled to current code and evidence.","Offence taxonomy|Non-crime incidents|Elements|Classification|Severity|Reporting routes|Status distinctions"],["BP14","Crime Generation","Causally grounded occurrence generation, methods, actors, location, chronology, NPC knowledge and concealed truth.","Crime generation","partial","A deterministic occurrence generator, restricted storage and atomic writer exist under the former consolidated BP09 work; exact mapping to original BP14 acceptance is pending.","Occurrence catalogue|Causal generation|NPC decisions|Chronology|Location and actors|Hidden truth|Discovery projection"],["BP15","Case Management","Stable case identity, ownership, classification, objectives, actions, decisions, reviews, deadlines, linked incidents and closure.","Case management","not-run","Original case-management acceptance has not yet been reconciled to current implementation evidence.","Case register|Case ownership|Objectives|Actions|Reviews|Linked incidents|Deadlines|Closure"],["BP16","Investigation","Investigative plans, hypotheses, actions, leads, decisions, reviews, linked cases and investigative progression.","Investigation","not-run","Original investigation catalogue and implementation evidence mapping remain outstanding.","Investigation plans|Hypotheses|Actions|Leads|Decisions|Reviews|Cold cases|Linked series"],["BP17","Victims and Witnesses","Victim/witness identity links, welfare, vulnerability, contact, statements, availability and procedural status.","Participants","not-run","Original BP17 acceptance has not yet been reconciled to current implementation evidence.","Victim records|Witness records|Welfare|Vulnerability|Contact|Statements|Availability"],["BP18","Suspects and Offenders","Suspect/offender identity and case roles, risk, history and distinct allegation, suspicion, charge and finding states.","Suspects","not-run","Original BP18 acceptance has not yet been reconciled to current implementation evidence.","Person of interest|Suspect status|Offender status|Risk|History|Legal status distinctions"],["BP19","Interviews and Interrogations","Interview planning, participants, questions, answers, recordings, notes, statements, versions and procedural safeguards.","Interviews","not-run","Original BP19 acceptance has not yet been reconciled to current implementation evidence.","Planning|Participants|Interview record|Questions and answers|Recording|Statement versions|Safeguards"],["BP20","Surveillance","Physical observation, CCTV and technical monitoring, coverage, blind spots, authorisation, retrieval, retention and continuity.","Surveillance","not-run","Original BP20 acceptance has not yet been reconciled to current implementation evidence.","CCTV|Observation|Coverage|Blind spots|Authorisation|Retrieval|Retention"],["BP21","Intelligence","Source grading, reliability, confidence, analysis, restrictions, dissemination, review and distinction from evidence.","Intelligence","not-run","Original BP21 acceptance has not yet been reconciled to current implementation evidence.","Sources|Reliability|Confidence|Analysis|Restrictions|Dissemination|Review"],["BP22","Crime Scenes","Scene boundaries, access logs, security, search areas, examination, release and scene chronology.","Crime scenes","not-run","Original BP22 acceptance has not yet been reconciled to current implementation evidence.","Scene register|Boundaries|Access log|Security|Search areas|Examination|Release"],["BP23","Evidence Management","Exhibit identity, recovery, packaging, seals, handlers, transfers, custody, disclosure and provenance.","Evidence","not-run","Original BP23 acceptance has not yet been reconciled to current implementation evidence.","Exhibit register|Recovery|Packaging|Seals|Handlers|Transfers|Chain of custody|Disclosure"],["BP24","Forensics","Forensic submissions, disciplines, methods, results, limitations, contamination risks, quality and expert interpretation.","Forensics","not-run","Original BP24 acceptance has not yet been reconciled to current implementation evidence.","Submissions|Disciplines|Methods|Results|Limitations|Contamination|Review"],["BP25","Arrests and Warrants","Arrest grounds, authority, warrant applications, approvals, execution, searches and seizure.","Arrests and warrants","not-run","Original BP25 acceptance has not yet been reconciled to current implementation evidence.","Grounds|Authority|Warrant application|Approval|Execution|Search|Seizure"],["BP26","Custody Management","Booking, detention, welfare, custody reviews, property, release, transfer and custody-clock continuity.","Custody","not-run","Original BP26 acceptance has not yet been reconciled to current implementation evidence.","Booking|Detention|Welfare|Reviews|Property|Release|Transfer"],["BP27","Legal Processes","Charging, prosecution, defence, disclosure, filing, procedural state and legal workflow.","Legal process","not-run","Original BP27 acceptance has not yet been reconciled to current implementation evidence.","Charging|Prosecution|Defence|Disclosure|Filing|Hearings|Procedural state"],["BP28","Courts and Outcomes","Hearings, evidence, rulings, verdicts, sentencing, appeals and judicial outcomes.","Courts","not-run","Original BP28 acceptance has not yet been reconciled to current implementation evidence.","Court list|Hearings|Evidence|Rulings|Verdicts|Sentencing|Appeals"],["BP29","Corrections","Sentence execution, custody handover, supervision, rehabilitation, release, recall and post-sentence status.","Corrections","not-run","Original BP29 acceptance has not yet been reconciled to current implementation evidence.","Sentence execution|Supervision|Rehabilitation|Release|Recall|Post-release status"],["BP30","Department Governance","Police policy, command governance, delegation, orders, oversight, institutional authority and governance records.","Governance","not-run","Original BP30 implementation and acceptance have not been evidenced; BP05 command/structure controls are not a substitute for institutional governance.","Policies|Delegations|Orders|Governance records|Oversight|Authority|Audit"],["BP31","Professional Standards","Complaints, misconduct, internal investigations, hearings, findings, remedies and accountability.","Professional standards","not-run","Original BP31 acceptance and implementation evidence mapping remain outstanding.","Complaints|Misconduct|Standards investigations|Hearings|Findings|Remedies|Accountability"],["BP32","Training and Development","Academy, training catalogue, attendance, assessments, qualifications, competency and professional development.","Training","not-run","No independent BP32 training, assessment and qualification lifecycle implementation is verified. Qualification references consumed by BP06 are integration contracts, not BP32 implementation.","Training catalogue|Academy|Attendance|Assessment|Qualifications|Competency|Development"],["BP33","Human Resources","Employment contracts, attendance, leave, payroll, benefits, welfare and workforce administration.","Human resources","not-run","Original BP33 acceptance and implementation evidence mapping remain outstanding.","Contracts|Attendance|Leave|Payroll|Benefits|Welfare|Workforce"],["BP34","Finance and Procurement","Budgets, revenue, expenditure, funded posts, procurement, suppliers, purchasing and accounting.","Finance","not-run","Original BP34 acceptance and implementation evidence mapping remain outstanding.","Budgets|Revenue|Expenditure|Funded posts|Procurement|Suppliers|Accounting"],["BP35","Simulation Engine","Authoritative state, deterministic event processing, causality, NPC activity, scheduling integration and runtime controls.","Runtime engine","partial","BP35-01 deterministic event-intake/dispatch slice has focused verification; the full engine and world-activity scope remain incomplete.","Event intake|Ordering|Causality|NPC activity|Replay|Failure handling|Runtime controls"],["BP36","Relationships and Social Context","Households, relationships, social networks, groups, community context and effective-dated social links.","Social context","not-run","Original BP36 relationship/social-context implementation and acceptance have not been evidenced; BP03 household and identity data are not a substitute.","Households|Relationships|Social networks|Groups|Community context|Knowledge boundaries"],["BP37","Time and Scheduling","One authoritative clock, calendar, shifts, routines, opening hours, deadlines, recurrence and pause-safe scheduling.","Time","partial","BP37-01/02 clock and schedule foundations have focused evidence; full calendar, recurrence, cancellation and recovery coverage remain open.","Clock|Calendar|Time zones|Shifts|Routines|Deadlines|Recurrence|Pause/resume"],["BP38","Records and Databases","Canonical schemas, IDs, constraints, provenance, indexes, migrations, search and domain record ownership.","Records and databases","partial","Foundation database and migration tooling exist; website read/search coverage is limited to BP02 geography, with other domains pending.","Schemas|Stable IDs|Provenance|Migrations|Indexes|Search|Record ownership"],["BP39","Persistence and Recovery","Save state, checkpoints, backups, restore, recovery validation and continuity.","Persistence","partial","BP39-01 checkpoint/recovery slice has focused evidence; full backup, restore and continuity scope remains open.","Save state|Checkpoints|Backups|Restore|Recovery|Continuity"],["BP40","Interface","Laptop-style text interface, commands, navigation, record views and complete text gameplay workflows.","Interface","partial","Player command interface and private website prototype exist; full authoritative player/runtime integration remains open.","Command catalogue|Navigation|Record views|Player workspace|Contextual actions|Text workflows"],["BP41","Notifications and Reporting","Alerts, reports, briefings, summaries, attribution, delivery state and permission filtering.","Reporting","not-run","Original BP41 acceptance and implementation evidence mapping remain outstanding.","Alerts|Reports|Briefings|Summaries|Delivery|Attribution|Permissions"],["BP42","Security and Permissions","Identity trust, authentication, authorization, least privilege, clearances, secrets and security audit.","Security","partial","Permission-reader and authentication/persistence foundations have focused evidence; full BP42 security acceptance remains open.","Principals|Authentication|Authorization|Clearances|Secrets|Audit|Hidden truth"],["BP43","Testing and Quality Assurance","Unit, integration, schema, migration, replay, concurrency, population, storage and narrative-quality testing.","Quality assurance","partial","CI and disposable acceptance infrastructure exist; complete BP01–BP44 criterion coverage and quality gates remain open.","Test strategy|Fixtures|Integration|Replay|Concurrency|Storage|Narrative quality|Release evidence"],["BP44","Configuration and Change Control","Canon versions, configuration, decisions, traceability, controlled amendments and release/change governance.","Change control","not-run","Original BP44 acceptance and implementation evidence mapping remain outstanding.","Canon versions|Configuration|Decisions|Traceability|Impact assessment|Controlled change|Release"]];
const GROUPS=["Foundations","Geography","Population","Built world","Police service","Police operations","Crime and investigation","Justice","Governance","Runtime and continuity"];
const byId=Object.fromEntries(BP.map(x=>[x[0],x]));
const S={page:"home",filter:"",mapZoom:1,playerIdentity:null,bp41Prefill:null};
const $=id=>document.getElementById(id);
const PLAYER_RESUME_STORAGE_KEY="saltwater.player.resume.v1";
function readPlayerResumePoint(){
 try{
  const point=JSON.parse(localStorage.getItem(PLAYER_RESUME_STORAGE_KEY)||"null");
  return point&&point.version===1&&typeof point.route==="string"&&validRoute(point.route)&&point.route!=="console"?point:null;
 }catch(_error){return null}
}
function savePlayerResumePoint(){
 if(!playerCredential||!S.page||S.page==="console"||!validRoute(S.page))return;
 try{
  const viewport=$("map-viewport");
  localStorage.setItem(PLAYER_RESUME_STORAGE_KEY,JSON.stringify({
   version:1,route:S.page,scrollX:Math.max(0,window.scrollX||0),scrollY:Math.max(0,window.scrollY||0),
   mapZoom:S.mapZoom,mapScrollLeft:viewport?viewport.scrollLeft:0,mapScrollTop:viewport?viewport.scrollTop:0,
   savedAt:new Date().toISOString()
  }));
 }catch(_error){}
}
function resumePlayerAtSavedPoint(){
 const point=readPlayerResumePoint();
 if(point&&typeof point.mapZoom==="number")S.mapZoom=Math.max(.65,Math.min(2.4,point.mapZoom));
 go(point?point.route:"player-home");
 if(point){
  window.scrollTo(point.scrollX||0,point.scrollY||0);
  const viewport=$("map-viewport");
  if(viewport){viewport.scrollLeft=point.mapScrollLeft||0;viewport.scrollTop=point.mapScrollTop||0}
  savePlayerResumePoint();
 }
}
const esc=s=>String(s).replace(/[&<>"']/g,c=>({"&":"&amp;","<":"&lt;",">":"&gt;",'"':"&quot;","'":"&#39;"}[c]));
function statusName(s){return ({verified:"Verified baseline",partial:"Partial / bounded", "not-measured":"Not yet measurable","not-run":"Acceptance not yet evidenced"})[s]||"Not yet reconciled"}
function statusClass(s){return "state-"+s}
function activeBlueprintId(){
 const p=S.page;
 if(byId[p])return p;
 if(p.startsWith("section~")||p.startsWith("section-detail~"))return p.split("~")[1];
 if(p.startsWith("academy"))return "BP32";
 const map={map:"BP02",property:"BP04",businesses:"BP04",organisations:"BP04",records:"BP38",console:"BP40",tests:"BP43",training:"BP32",operations:"BP11",cases:"BP16",people:"BP05","evidence-scenes":"BP22",department:"BP30","legal-custody":"BP25","resources-finance":"BP34","reports-notifications":"BP41","system-status":"BP40"};
 return map[p]||"";
}
function quickWorkspaceActive(route){
 const p=S.page,owner=activeBlueprintId();
 if(p===route)return true;
 return (route==="academy"||route==="training")&&owner==="BP32" ||
        ["property","businesses","organisations"].includes(route)&&owner==="BP04"&&p===route ||
        route==="map"&&owner==="BP02" || route==="records"&&owner==="BP38" ||
        route==="console"&&owner==="BP40" || route==="tests"&&owner==="BP43";
}
function nav(){
 const quick=[["home","⌂","Command desk"],["player-home","♙","My personnel dashboard"],["reports-notifications","✉","Messages"],["operations","◈","Operations"],["cases","⌕","Cases and investigations"],["people","♙","People and career"],["evidence-scenes","▣","Evidence and scenes"],["department","▤","Department"],["legal-custody","§","Legal and custody"],["resources-finance","▦","Resources and finance"],["system-status","⌁","System status"],["map","⌖","Master city map"],["drive-map","🚗","Road Travel Map"],["records","⌕","Search all records"],["property","▦","Property & premises"],["businesses","▤","Business directory"],["organisations","◎","Organisations"],["academy","✦","Police Academy"],["console","›_","Player command console"],["tests","✓","Acceptance & evidence"]];
 $("quick-nav").innerHTML='<div class="nav-caption">PINNED WORKSPACES</div>'+quick.map(x=>'<button class="nav-link '+(quickWorkspaceActive(x[0])?"active":"")+'"'+(quickWorkspaceActive(x[0])?' aria-current="page"':"")+' data-go="'+x[0]+'"><span class="nav-symbol">'+x[1]+'</span><span>'+x[2]+'</span></button>').join("");
 const q=S.filter.trim().toLowerCase();
 $("main-nav").innerHTML='<div class="nav-caption">ACTIVE BLUEPRINT · 44 DIVISIONS</div>'+BP.filter(x=>!q||(x[0]+" "+x[1]+" "+x[2]).toLowerCase().includes(q)).map(x=>'<button class="nav-link bp-link '+(activeBlueprintId()===x[0]?"active":"")+'"'+(activeBlueprintId()===x[0]?' aria-current="page"':"")+' data-go="'+x[0]+'"><span class="bp-code">'+x[0]+'</span><span class="bp-name">'+esc(x[1])+'</span></button>').join("");
 document.querySelectorAll("[data-go]").forEach(b=>b.onclick=()=>go(b.dataset.go));
}
function go(page){if(!playerCredential&&page!=="console")page="console";S.page=page;history.pushState(null,"","#"+page);$("sidebar").classList.remove("open");render();nav();window.scrollTo(0,0);savePlayerResumePoint();$("view").focus({preventScroll:true})}
function eyebrow(t){return '<div class="eyebrow">'+esc(t)+'</div>'}
function pageHead(k,t,d,tag){return eyebrow(k)+'<div class="page-heading"><div><h1>'+esc(t)+'</h1><p>'+esc(d)+'</p></div>'+(tag?'<span class="heading-tag">'+esc(tag)+'</span>':"")+'</div>'}
function note(title,body,kind){return '<div class="notice '+(kind||"")+'"><span class="notice-mark">i</span><div><b>'+esc(title)+'</b><p>'+esc(body)+'</p></div></div>'}
function metric(name,value,detail){return '<article class="metric-card"><span>'+esc(name)+'</span><strong>'+esc(value)+'</strong><small>'+esc(detail)+'</small></article>'}
function panel(title,subtitle,body,extra){return '<section class="panel '+(extra||"")+'"><div class="panel-head"><div><h2>'+title+'</h2>'+(subtitle?'<p>'+subtitle+'</p>':"")+'</div></div>'+body+'</section>'}
function list(items){return '<div class="data-list">'+items.map(x=>'<div class="data-row"><span>'+esc(x[0])+'</span><b>'+esc(x[1])+'</b></div>').join("")+'</div>'}
function tag(s){return '<span class="state '+statusClass(s)+'">'+statusName(s)+'</span>'}
function bpCard(b){return '<button class="division-card" data-go="'+b[0]+'"><div class="division-top"><span class="bp-code">'+b[0]+'</span>'+tag(b[4])+'</div><h3>'+esc(b[1])+'</h3><p>'+esc(b[2])+'</p><div class="division-bottom"><span>'+esc(b[3])+'</span><span>Open workspace <b>↗</b></span></div></button>'}
function home(){
 const pass=BP.filter(x=>x[4]==="verified").length, partial=BP.filter(x=>x[4]==="partial").length, pending=BP.filter(x=>x[4]==="not-run"||x[4]==="not-measured").length;
 return pageHead("SALTWATER · PRIVATE TEST WORKSTATION","The city is your beat.","A single-player police simulation workspace for the fictional sovereign city-state of Saltwater. Explore the city, the police service and the complete active 44-division blueprint.","ACTIVE SCOPE · BP01—BP44")+
 '<div class="hero-strip"><div><div class="hero-kicker">THE SALTWATER SIMULATION</div><h2>One city. One officer. A world of people.</h2><p>Text-first gameplay, persistent NPCs and a connected city. This website is the test workstation; the authoritative game runtime remains a separate service.</p><div class="hero-actions"><button class="primary-btn" data-go="map">Explore the city map <span>↗</span></button><button class="quiet-btn" data-go="console">Open player console</button></div></div><div class="hero-seal"><span>SW</span><small>CITY-STATE</small><b>EST. CANON</b></div></div>'+
 '<div class="metric-grid">'+metric("Active divisions","44","BP01–BP44")+metric("Verified baselines",String(pass),"BP02 and BP04 criteria")+metric("Partial divisions",String(partial),"Bounded implementation evidence")+metric("Reconciliation pending",String(pending),"No completion inferred")+'</div>'+
 '<div class="section-title-row"><div><div class="eyebrow">PLAYER WORKSPACES</div><h2>Connected game registers</h2></div><span class="muted">Sign in once through Player console</span></div><div class="feature-grid"><button class="feature-card" data-go="operations"><span class="feature-overline">PLAYER WORKSPACE</span><b>Operations</b><small>Dispatch and runtime status</small><span class="feature-link">Open workspace ↗</span></button><button class="feature-card" data-go="cases"><span class="feature-overline">PLAYER WORKSPACE</span><b>Cases and investigations</b><small>Investigations, interviews and intelligence</small><span class="feature-link">Open workspace ↗</span></button><button class="feature-card" data-go="people"><span class="feature-overline">PLAYER WORKSPACE</span><b>People and career</b><small>Player career, training and HR</small><span class="feature-link">Open workspace ↗</span></button><button class="feature-card" data-go="evidence-scenes"><span class="feature-overline">PLAYER WORKSPACE</span><b>Evidence and scenes</b><small>Scenes, exhibits and forensics</small><span class="feature-link">Open workspace ↗</span></button><button class="feature-card" data-go="department"><span class="feature-overline">PLAYER WORKSPACE</span><b>Department</b><small>Chief, governance, standards and training</small><span class="feature-link">Open workspace ↗</span></button><button class="feature-card" data-go="legal-custody"><span class="feature-overline">PLAYER WORKSPACE</span><b>Legal and custody</b><small>Arrests through corrections</small><span class="feature-link">Open workspace ↗</span></button><button class="feature-card" data-go="resources-finance"><span class="feature-overline">PLAYER WORKSPACE</span><b>Resources and finance</b><small>HR and finance records</small><span class="feature-link">Open workspace ↗</span></button><button class="feature-card" data-go="reports-notifications"><span class="feature-overline">PLAYER WORKSPACE</span><b>Reports and notifications</b><small>Intelligence and Academy notices</small><span class="feature-link">Open workspace ↗</span></button><button class="feature-card" data-go="system-status"><span class="feature-overline">PLAYER WORKSPACE</span><b>System status</b><small>Runtime and workspace status</small><span class="feature-link">Open workspace ↗</span></button></div><div class="section-title-row"><div><div class="eyebrow">START HERE</div><h2>City and operational workspaces</h2></div><span class="muted">Specialist views sit under their owning BP</span></div>'+
 '<div class="feature-grid"><button class="feature-card feature-map" data-go="map"><span class="feature-icon">⌖</span><span class="feature-overline">BP02 · GEOGRAPHY</span><b>Connected city map</b><small>Eight districts · 24 neighbourhoods · 685 connected road segments</small><span class="feature-link">Open connected map ↗</span></button><button class="feature-card" data-go="property"><span class="feature-icon">▦</span><span class="feature-overline">BP04 · BUILT WORLD</span><b>Property & premises</b><small>Canonical assets, buildings, premises, units and access references</small><span class="feature-link">Open property register ↗</span></button><button class="feature-card" data-go="businesses"><span class="feature-icon">▤</span><span class="feature-overline">BP04 · COMMERCIAL WORLD</span><b>Business directory</b><small>Business identities, establishments, sectors and operating sites</small><span class="feature-link">Open business directory ↗</span></button><button class="feature-card" data-go="organisations"><span class="feature-icon">◎</span><span class="feature-overline">BP04 · INSTITUTIONS</span><b>Organisations</b><small>Public bodies, healthcare, education, transport and essential services</small><span class="feature-link">Open organisation register ↗</span></button><button class="feature-card" data-go="academy"><span class="feature-icon">✦</span><span class="feature-overline">BP32 · TRAINING</span><b>Training & qualifications</b><small>Essential training events and verified qualifications for role eligibility</small><span class="feature-link">Open personnel capability ↗</span></button><button class="feature-card" data-go="tests"><span class="feature-icon">✓</span><span class="feature-overline">BP43 · QUALITY ASSURANCE</span><b>Acceptance & evidence</b><small>See what has passed, what remains partial and what has not been tested</small><span class="feature-link">Open evidence register ↗</span></button></div>'+
 '<div class="section-title-row"><div><div class="eyebrow">ACTIVE BLUEPRINT</div><h2>All 44 divisions</h2></div><span class="muted">Approved scope · BP01–BP44</span></div>'+
 '<div class="division-grid">'+BP.map(bpCard).join("")+'</div>'+
 '<div class="section-title-row"><div><div class="eyebrow">BINDING CANON</div><h2>Rules that shape the world</h2></div></div><div class="canon-grid"><article><b>One sovereign city-state</b><p>Saltwater is one city and one playable geography. No second city or world expansion.</p></article><article><b>Uncapped population</b><p>All living people, including police and every NPC role, are counted once. The 9,500 opening cohort is a target, not a maximum. Housing capacity is not a citywide population limit.</p></article><article><b>10,000+ businesses</b><p>A canon minimum, not a claim that the current registry has been populated.</p></article><article><b>One human player</b><p>The player controls one officer. Every other person is an NPC with bounded knowledge.</p></article><article><b>One simulation clock</b><p>No world time advances while the player is absent or the simulation is paused.</p></article><article><b>Hidden case truth</b><p>Solutions remain concealed until the authoritative investigation rules permit disclosure.</p></article></div>'+
 '<div class="footnote-band"><b>Implementation honesty</b><span>Visible screens are not proof of live services. No browser action writes to production Neon or advances the simulation clock.</span></div>';
}
function mapPanel(){return '<div class="map-toolbar"><div><b>Saltwater Connected City Map</b><small>SW-LOCAL-01 · one continuous city · canonical BP02 coordinates · read-only</small></div><div class="map-actions"><span id="map-load-state" class="map-load-state" role="status">Loading connected map…</span><button id="zoom-out" aria-label="Zoom out">−</button><span id="zoom-label">100%</span><button id="zoom-in" aria-label="Zoom in">+</button><button id="zoom-reset">Reset view</button><button id="map-theme-toggle" type="button">Switch to dark</button><button id="map-view-toggle" type="button" aria-pressed="false">Isometric 3D view</button><button id="map-fullscreen" type="button">Full screen</button><a href="'+ATLAS+'" target="_blank" rel="noopener">Detailed district atlas ↗</a></div></div><form id="map-search-form" style="display:flex;align-items:center;gap:8px;flex-wrap:wrap;padding:10px 14px;background:#122a35;border-bottom:1px solid #38515b"><label for="map-search-query" style="color:#b8d0d3;font-size:10px">Find on map</label><input id="map-search-query" type="search" minlength="2" maxlength="120" placeholder="Search a road, district, neighbourhood or landmark" style="flex:1;min-width:220px" autocomplete="off"><button type="submit" class="quiet-btn">Find on map</button><span id="map-search-status" class="record-search-status" role="status">Search named locations in the connected city map.</span><div id="map-search-results" class="map-search-results" aria-live="polite"></div></form><div class="map-layer-toolbar" aria-label="Map layer controls"><b>MAP LAYERS</b><label><input type="checkbox" data-map-layer="roads" checked> Roads</label><label><input type="checkbox" data-map-layer="parcels" checked> Parcels</label><label><input type="checkbox" data-map-layer="landmarks" checked> Landmarks</label><label><input type="checkbox" data-map-layer="boundaries" checked> Districts &amp; neighbourhoods</label><label><input type="checkbox" data-map-layer="water" checked> Water &amp; terrain</label><label><input type="checkbox" data-map-layer="junctions" checked> Junctions</label><label><input type="checkbox" data-map-layer="labels" checked> Labels</label></div><div class="map-viewport" id="map-viewport"><object id="map-image" class="map-image map-object" type="image/svg+xml" data="'+MAP+'" aria-label="Saltwater continuous city map. Click a road, parcel, district, neighbourhood or landmark to inspect it."><p>The connected city map could not be displayed. Use the detailed district atlas or search records through the BP02/BP04 workspaces.</p></object></div><section id="map-selection-panel" class="map-selection-panel" hidden aria-live="polite"><div><span class="eyebrow">SELECTED MAP RECORD</span><h3 id="map-selection-title">Location</h3><p id="map-selection-meta"></p><small id="map-selection-description"></small></div><div class="map-selection-actions"><button type="button" class="quiet-btn" id="map-selection-find-road" hidden>Find road junctions</button><button type="button" class="primary-btn" id="map-selection-open-property" hidden>Open Property Explorer</button><button type="button" class="quiet-btn" id="map-selection-close">Close</button></div></section>'}
function roadTravelMapPage(){
 return '<div class="road-travel-workspace road-drive-simple">'+
 '<div class="road-drive-heading"><span>SALTWATER</span><b>DRIVE</b></div>'+
 '<section class="road-drive-console">'+
 '<div class="road-gps-hud" aria-label="Live GPS navigation"><div class="road-gps-primary"><span class="road-gps-kicker">GPS NAVIGATION</span><strong id="drive-guidance">READY TO DRIVE</strong><small id="drive-guidance-detail">Choose a destination to plan your journey.</small></div><div class="road-gps-metrics"><div><span>CURRENT POSITION</span><b id="drive-current-position">CONNECTING</b></div><div><span>DESTINATION</span><b id="drive-destination">NOT SET</b></div><div><span>JOURNEY</span><b id="drive-journey-state">STANDBY</b></div></div></div>'+
 '<form id="road-navigation-form" class="road-drive-form">'+
 '<input type="hidden" id="road-navigation-mode" value="car"><input type="hidden" id="road-navigation-origin" value="">'+
 '<div class="road-drive-destination"><label for="road-navigation-destination">DESTINATION</label><select id="road-navigation-destination" required><option value="">Choose a destination</option></select></div>'+
 '<button class="drive-btn drive-preview" type="submit" id="road-navigation-preview">Preview</button><span class="drive-control-divider"></span>'+
 '<button class="drive-btn drive-start" type="button" id="road-navigation-travel" hidden>Start</button><button class="drive-btn drive-continue" type="button" id="road-navigation-continue" hidden>Continue</button><button class="drive-btn drive-stop" type="button" id="road-navigation-stop" hidden>Stop</button>'+
 '</form><div class="road-drive-status-row"><span class="drive-status-dot"></span><div id="road-travel-status" class="road-drive-status" role="status">Connecting to your saved road position…</div></div>'+
 '<div id="road-navigation-status" hidden></div><pre id="road-navigation-results" hidden></pre><pre id="road-travel-results" hidden></pre></section>'+
 '<section class="road-drive-map">'+mapPanel().replace("Saltwater Connected City Map","Saltwater Drive").replace("SW-LOCAL-01 · one continuous city · canonical BP02 coordinates · read-only","Live fictional road network")+'</section></div>';
}
function mapPage(){
 return pageHead("BP02 · SOVEREIGN CITY-STATE","Explore Saltwater","Explore one continuous city map. Select roads, parcels, districts, neighbourhoods and landmarks to connect the map to their existing BP02/BP04 records.","BP02 VERIFIED · CONNECTED CITY MAP")+
 '<section class="panel universal-location-panel"><div class="panel-head"><div><h2>Universal Location Search</h2><p>One search across districts, neighbourhoods, streets, junction labels, landmarks, map codes, properties and addresses.</p></div><span class="eyebrow">CITY-WIDE · READ-ONLY</span></div><form id="universal-location-form"><label for="universal-location-query">Where in Saltwater?</label><div class="universal-location-input-row"><input id="universal-location-query" type="search" minlength="2" maxlength="120" placeholder="Try Westgate, Crown Street, a landmark, P001 or an address" autocomplete="off" required><button class="primary-btn" type="submit">Search all locations</button></div><div id="universal-location-status" class="record-search-status" role="status">Searches the connected BP02 map first. If no map label matches, it checks the existing read-only BP04 address/property lookup.</div><div id="universal-location-results" class="universal-location-results" aria-live="polite"></div></form></section>'+
 '<div class="map-stat-grid">'+metric("Districts","8","Accepted administrative areas")+metric("Neighbourhoods","24","Named localities")+metric("Named roads","42","Atlas inventory")+metric("Road segments","685","Connected road and bridge segments")+metric("Properties","420","Canonical gameplay property/address identities")+metric("Buildings","1,474","Mapped building footprints")+'</div>'+
 '<section class="panel city-explorer-index-panel"><div class="panel-head"><div><h2>Explore by category</h2><p>Browse the canonical BP02 directory and focus a district, neighbourhood, road or landmark on the connected city map.</p></div><span class="eyebrow">CANONICAL INDEX</span></div><div class="city-explorer-controls"><label for="city-explorer-category">Location type</label><select id="city-explorer-category"><option value="all">All categories</option><option value="districts">Districts</option><option value="neighbourhoods">Neighbourhoods</option><option value="roads">Roads</option><option value="landmarks">Landmarks</option></select><label for="city-explorer-filter">Filter locations</label><input id="city-explorer-filter" type="search" maxlength="100" placeholder="Search names or IDs"></div><div id="city-explorer-index-status" class="record-search-status" role="status">Loading City Explorer index…</div><div id="city-explorer-index-results" class="city-explorer-index-results" aria-live="polite"></div></section>'+
 '<section id="city-area-profile" class="panel city-area-profile" hidden aria-live="polite"><div class="panel-head"><div><span class="eyebrow">SELECTED MAP AREA</span><h2 id="city-area-profile-title">Area profile</h2><p id="city-area-profile-meta"></p></div><button type="button" class="quiet-btn" id="city-area-profile-close">Close profile</button></div><p id="city-area-profile-description"></p><div id="city-area-profile-related" class="city-area-profile-related"></div></section>'+
 '<section class="map-shell">'+mapPanel()+'</section>'+
 '<div class="map-bottom-grid">'+panel("Map legend","How to read the city atlas",'<div class="legend-list"><div><i class="legend-line arterial"></i><span><b>Primary arterial</b><small>Red route line / orbital distributor</small></span></div><div><i class="legend-line connector"></i><span><b>District connector</b><small>Amber connector roads</small></span></div><div><i class="legend-line local"></i><span><b>Local street</b><small>White centreline with dark casing</small></span></div><div><i class="legend-line bridge"></i><span><b>Harbour bridge</b><small>Blue crossing</small></span></div><div><i class="legend-box parcel"></i><span><b>Property parcel</b><small>Canonical parcel boundary and P-code</small></span></div><div><i class="legend-box building"></i><span><b>Building footprint</b><small>Building use class and B-code</small></span></div><div><i class="legend-dot"></i><span><b>Named landmark</b><small>Civic, transport, health and port facility</small></span></div></div>')+
 panel("Map index","Canonical map references",list([["Coordinate system","SW-LOCAL-01"],["Map extent","12,000 × 9,000 fictional metres"],["Property codes","P001…P420"],["Building codes","B001…B1474"],["Landmarks","18 named sites"],["Source ownership","BP02 geography · BP04 property"]]))+'</div>'+
 note("Map authority and limitations","This is a read-only visualisation of accepted fictional source geometry. Stable IDs and source datasets remain authoritative. It is not survey-grade geometry and does not show live traffic, calibrated travel times, closures or real-world access conditions.")+
 '<section class="panel road-navigation-panel"><div class="panel-head"><div><h2>Road Navigation</h2><p>Select a starting junction and destination by clicking junctions on the map, or search a road name to load its exact BP02 junction choices. Route preview remains read-only. Travel controls appear only when the authenticated BP42/BP35/BP37 travel contract is enabled.</p></div><span class="eyebrow">BP02 · ROUTE SELECTION</span></div>'+
  '<div class="road-location-lookup"><label for="road-location-query">Choose a road from the city atlas</label><div><input id="road-location-query" type="search" minlength="2" maxlength="120" placeholder="Search/select a named road"><button type="button" class="quiet-btn" id="road-location-find">Find junctions</button></div><div id="road-location-status" class="record-search-status" role="status">Click a junction on the map to set Point A, then click another junction to set Point B. Road search remains available.</div><div id="road-location-choices" class="road-location-choices"></div></div>'+
  '<form id="road-navigation-form" class="road-navigation-form"><label for="road-navigation-mode">Travel mode</label><select id="road-navigation-mode"><option value="car">Car</option><option value="walk">On foot</option></select><label for="road-navigation-origin">Origin junction / approved access-point ID</label><input id="road-navigation-origin" list="road-navigation-node-list" minlength="2" maxlength="160" placeholder="Select a BP02 junction ID" required><label for="road-navigation-destination">Destination junction / approved access-point ID</label><input id="road-navigation-destination" list="road-navigation-node-list" minlength="2" maxlength="160" placeholder="Select a BP02 junction ID" required><datalist id="road-navigation-node-list"></datalist><div class="road-navigation-actions"><button class="primary-btn" type="submit">Preview route</button><button class="quiet-btn" type="reset">Clear</button></div></form>'+
  '<div id="road-navigation-status" class="record-search-status" role="status">Route preview requires an accepted BP02 road graph and exact endpoint resolution. It does not start a journey.</div><pre id="road-navigation-results" class="terminal-output" tabindex="0" aria-live="polite"></pre><div id="road-travel-status" class="record-search-status" role="status">Travel controls are awaiting the BP42/BP35/BP37 runtime contract.</div><div class="road-navigation-actions"><button class="primary-btn" type="button" id="road-navigation-travel" hidden>Travel</button><button class="quiet-btn" type="button" id="road-navigation-continue" hidden>Continue journey</button><button class="quiet-btn" type="button" id="road-navigation-stop" hidden>Stop journey</button></div><pre id="road-travel-results" class="terminal-output" tabindex="0" aria-live="polite"></pre></section>'+
  '<div class="map-download-row"><button class="primary-btn" data-go="property">Open Property Explorer ↗</button><span class="muted">A route preview is not driving. Actual movement will be a separate simulation feature.</span></div>';
}
function propertyPage(){
 return pageHead("BP04 · BUILT WORLD","Property Explorer","Search and inspect existing property and address records. Results are read-only and come from the authorised BP04 lookup; map parcel codes are locators, not proof of occupancy or ownership.","BP04 · READ-ONLY LOOKUP")+
 '<div class="metric-grid">'+metric("Properties","420","Canonical gameplay property/address identities")+metric("Buildings","1,474","Mapped building footprints")+metric("Premises","27,730","Source summary")+metric("Units","180,733","Source summary")+metric("Access points","2,948","Gameplay locators; physical verification varies")+'</div>'+
 '<section class="panel property-explorer-panel"><div class="panel-head"><div><h2>Find a property or address</h2><p>Search by canonical ID, parcel code, address or supported location text.</p></div></div>'+
 '<form id="property-explorer-form" class="property-explorer-form"><label for="property-explorer-type">Record type</label><select id="property-explorer-type"><option value="property">Property</option><option value="address">Address</option></select><label for="property-explorer-query">Search term or exact ID</label><input id="property-explorer-query" type="search" minlength="2" maxlength="120" placeholder="Enter a property code, address or ID" required><div class="property-explorer-actions"><button class="primary-btn" type="submit">Search</button><button class="quiet-btn" type="button" id="property-explorer-inspect">Inspect exact ID</button></div></form>'+
 '<div id="property-explorer-status" class="record-search-status" role="status">Sign in to the player console first. Search and inspection do not change game state.</div><pre tabindex="0" id="property-explorer-results" class="terminal-output" aria-live="polite"></pre><div id="property-explorer-results-pagination" class="result-pagination" aria-live="polite"></div></section>'+
 '<div class="map-preview"><div><span class="eyebrow">SPATIAL CONTEXT</span><h3>Find this property in the city</h3><p>Use the connected city map for spatial context. A displayed parcel marker does not establish occupancy, ownership or a verified physical entrance.</p><button class="primary-btn" data-go="map">Open City Explorer ↗</button></div><div class="map-mini"><img src="'+MAP+'" alt="Saltwater city atlas preview" loading="lazy"></div></div>'+
 note("Ownership boundary","BP02 owns canonical parcel/address geography. BP04 owns property, building, premises, units and occupancy records. This explorer reads existing BP04 records and does not create a second property register.")+
 note("Data integrity","Missing addresses, access verification, occupancy or provenance remain missing or uncertain; the interface does not infer them.");
}
function businessPage(){
 return pageHead("BP04 · BUILT WORLD","Business directory","The commercial world of Saltwater: stable business identities, sectors, trading names, establishments and operating premises.","CANON MINIMUM · 10,000+")+
 note("A canon requirement is not a populated registry","Saltwater requires at least 10,000 distinct businesses. The current authoritative registry total has not been confirmed here, so this interface does not invent a count.")+
 '<div class="metric-grid">'+metric("Required minimum","10,000+","Binding city canon")+metric("Verified live total","Not confirmed","No connected read API")+metric("Canonical owner","BP04","Business identity and establishments")+metric("People / staffing","BP03 references","BP33 workforce references")+'</div>'+
 '<div class="two-col">'+panel("Directory views","Planned authorised filters",list([["Business name","Canonical and trading name"],["Sector","Industry and service category"],["District / neighbourhood","BP02 spatial references"],["Operating state","Open, closed, seasonal or inactive"],["Ownership","Canonical entity relationships"],["Premises","Linked property and unit"],["Public-facing services","Gameplay-relevant services"]]))+
 panel("Business profile","Identity is separate from site",list([["Business ID","Stable canonical identifier"],["Legal / trading names","SW-UNS-001 naming control"],["Establishments","One business may operate several sites"],["Premises","A site may occupy several units"],["Operating hours","Declared schedule; not proof of open now"],["People","Canonical BP03 references"],["History","Opening, closure, relocation and transfer"]]))+'</div>'+
 '<div class="sector-grid">'+["Finance and banking","Trade and import/export","Port and maritime","Freight and logistics","Technology and communications","Media and entertainment","Retail and hospitality","Professional services","Manufacturing and industry","Health and education services","Construction and property services","Energy and utilities"].map((x,i)=>'<article><span>SECTOR '+String(i+1).padStart(2,"0")+'</span><b>'+x+'</b></article>').join("")+'</div>'+
 note("Simulation depth","Every business needs a stable identity and coherent minimum profile. Expanded staffing, schedules, assets and activity should be concentrated where they materially support incidents, investigations or world continuity.");
}
function organisationsPage(){
 return pageHead("BP04 · BUILT WORLD","Organisations & institutions","The public and private institutions that make Saltwater function: government, healthcare, education, transport, logistics, utilities and civic services.","BP04 REGISTRY")+
 '<div class="institution-grid">'+[["Government and public bodies","Departments, authorities, public agencies and civic administration."],["Healthcare and social services","Hospitals, clinics, care providers and community support."],["Education and training","Schools, colleges and essential police training providers."],["Transport and logistics","Transit operators, terminals, freight and distribution."],["Utilities and infrastructure","Energy, water, communications and waste services."],["Commercial and civic organisations","Companies, charities, media, cultural and community bodies."]].map((x,i)=>'<article><span class="institution-symbol">'+["⌂","＋","✦","⇄","⌁","◎"][i]+'</span><div><b>'+x[0]+'</b><p>'+x[1]+'</p></div></article>').join("")+'</div>'+
 '<div class="two-col">'+panel("Organisation identity","Stable entity record",list([["Organisation ID","Canonical stable ID"],["Legal name","SW-UNS-001 controlled naming"],["Organisation type","Public, private, charitable, civic or institutional"],["Parent / subsidiary","Explicit relationship"],["Owner / operator","Separate effective-dated roles"],["History","Formation, merger, rename or closure"]]))+
 panel("Operational links","Keep the model lean and gameplay-relevant",list([["Sites and facilities","BP04 property references"],["Service and operating state","Essential service profile"],["Schedules","Only schedules that affect play"],["People","Canonical BP03 person references"],["Business relationships","BP04 entity links"],["Police enquiries","Case-linked, access-controlled references"]]))+'</div>'+
 note("Scope boundary","Organisations are not a second population or a separate enterprise simulator. The register contains only the detail needed to support the city, police gameplay and continuity.");
}
const ACADEMY = window.SALTWATER_ACADEMY || {schools:[]};
function academyPage(){
 return pageHead("BP32 · SALTWATER POLICE ACADEMY","The Saltwater Police Academy","A career-long institution: recruit education, mandatory professional development, command education, specialist colleges, aviation, advanced electives and individual honours.","14 SCHOOLS & OFFICES")+
 note("One Academy · one shared learning foundation","All schools use the existing BP32 course, enrolment, attendance, completion, assessment and qualification foundation. Instructors, assessors, registrars and boards are NPCs operated by the NPC Director. This catalogue is designed content; learner records are shown only when the owning service supplies them.")+
 '<div class="metric-grid">'+metric("Schools and offices",String(ACADEMY.schools.length),"Academy institutional structure")+metric("Career coverage","Recruit to Chief","Mandatory learning includes every serving rank")+metric("Specialist colleges","Intelligence · Aviation","Deep multi-level pathways")+metric("Honours","Individual assessment","Awards depend on contribution, not attendance")+'</div>'+
 '<div class="academy-principles">'+
 '<article><b>Recruit entry</b><p>Every recruit starts in Recruit School and must pass mandatory modules before graduation.</p></article>'+
 '<article><b>Career-long CPD</b><p>Mandatory refreshers apply to every serving officer, including senior command and the Chief.</p></article>'+
 '<article><b>Specialist progression</b><p>Pathways build from foundation learning through practitioner, advanced and leadership levels.</p></article>'+
 '<article><b>Individual honours</b><p>Major-operation referrals are assessed officer by officer using contribution evidence and award criteria.</p></article></div>'+
 '<div class="section-title-row"><div><div class="eyebrow">ACADEMIC STRUCTURE</div><h2>Schools, colleges and offices</h2></div><span class="muted">Select any school to open its programmes</span></div>'+
 '<div class="academy-school-grid">'+ACADEMY.schools.map((s,i)=>'<button class="academy-school-card" data-go="academy-school~'+s.id+'"><span class="academy-index">'+String(i+1).padStart(2,"0")+'</span><span class="academy-kind">'+esc(s.kind)+'</span><b>'+esc(s.name)+'</b><p>'+esc(s.remit)+'</p><small>Open school and curriculum ↗</small></button>').join("")+'</div>'+
 note("Academic authority and career boundaries","The Academy records learning and qualifications. It does not appoint, promote, post, deploy, grant operational powers or issue aircraft/mission authority. Those decisions remain with BP05–BP08 and the relevant operational owners.");
}
function academySchoolPage(id){
 const s=ACADEMY.schools.find(x=>x.id===id); if(!s)return academyPage();
 const route=(kind)=>'academy-panel~'+s.id+'~'+kind;
 return pageHead("BP32 · ACADEMY SCHOOL",s.name,s.remit,s.kind.toUpperCase())+
 '<div class="division-summary"><div><span class="eyebrow">SCHOOL PURPOSE</span><h2>'+esc(s.name)+'</h2><p>'+esc(s.remit)+'</p></div><button class="quiet-btn" data-go="academy">← Academy overview</button></div>'+
 '<div class="academy-quick-grid">'+[['pathways','Pathways and levels','Entry routes and progression'],['courses','Course catalogue','Subjects and learning modules'],['assessments','Examinations and assessment','Knowledge, practical and scenario tests'],['awards','Qualifications and awards','Certificates, diplomas and recognition'],['records','Learner records','Enrolment, attempts and transcript']].map(x=>'<button class="academy-quick-card" data-go="'+route(x[0])+'"><b>'+x[1]+'</b><small>'+x[2]+'</small><span>Open section ↗</span></button>').join("")+'</div>'+
 '<div class="two-col">'+panel("Learning pathways","Select a pathway to inspect its progression",'<div class="academy-link-list">'+s.pathways.map((x,i)=>'<button data-go="academy-topic~'+s.id+'~pathway~'+i+'"><span>PATHWAY '+String(i+1).padStart(2,"0")+'</span><b>'+esc(x)+'</b><small>View entry, progression and completion expectations ↗</small></button>').join("")+'</div>')+
 panel("Course catalogue","Select a course to inspect its learning design",'<div class="academy-link-list">'+s.courses.map((x,i)=>'<button data-go="academy-topic~'+s.id+'~course~'+i+'"><span>COURSE '+String(i+1).padStart(2,"0")+'</span><b>'+esc(x[0])+'</b><small>'+esc(x[1])+' · Open course ↗</small></button>').join("")+'</div>')+'</div>'+
 '<div class="two-col">'+panel("Assessment model","How learning is evaluated",'<ul class="academy-bullet-list">'+s.assessments.map(x=>'<li>'+esc(x)+'</li>').join("")+'</ul>')+
 panel("School records","Records retained by BP32",'<ul class="academy-bullet-list">'+s.records.map(x=>'<li>'+esc(x)+'</li>').join("")+'</ul>')+'</div>'+
 note("Player and NPC roles","The player chooses their own eligible learning and responds to meaningful results. NPC instructors teach, NPC assessors grade, NPC registrars maintain course records and the NPC Director operates the school. No NPC is treated as a second human player.");
}
function academyPanelPage(id,kind){
 const s=ACADEMY.schools.find(x=>x.id===id);if(!s)return academyPage();
 const labels={pathways:"Pathways and progression",courses:"Course catalogue",assessments:"Examinations and assessment",awards:"Qualifications and awards",records:"Learner records"};
 const items={pathways:s.pathways,courses:s.courses.map(x=>x[0]+" — "+x[1]),assessments:s.assessments,awards:s.awards,records:s.records}[kind]||[];
 return pageHead("BP32 · "+s.name.toUpperCase(),labels[kind]||"School section","Detailed "+(labels[kind]||"school")+" for "+s.name+".","SCHOOL DIRECTORY")+
 '<div class="academy-back-row"><button class="quiet-btn" data-go="academy-school~'+s.id+'">← Back to '+esc(s.name)+'</button><button class="quiet-btn" data-go="academy">Academy overview</button></div>'+
 '<div class="academy-detail-list">'+items.map((x,i)=>'<article><span>'+String(i+1).padStart(2,"0")+'</span><div><b>'+esc(x)+'</b><p>'+esc(kind==="pathways"?"A defined learning route with prerequisites, staged learning, assessment and an authorised completion decision.":kind==="assessments"?"Assessment is recorded as an individual attempt. A missed session, deferred assessment and failed assessment remain distinct outcomes.":kind==="awards"?"An award is recorded only after the required learning and assessment evidence and an authorised decision.":kind==="records"?"This record is maintained by BP32 and linked to the officer's career history without silently changing rank or posting.":"A course has a versioned syllabus, learning objectives, instructor-led or guided work, attendance, assessment and an explicit outcome.")+'</p></div></article>').join("")+'</div>'+
 note("Connection status","This is the Academy's designed school catalogue. It does not fabricate live enrolments, attendance, grades or qualifications. Existing BP32 training records remain the source for any connected learner history.");
}
function academyTopicPage(id,kind,index){
 const s=ACADEMY.schools.find(x=>x.id===id);if(!s)return academyPage();
 const item=kind==="course"?s.courses[Number(index)]:s.pathways[Number(index)];if(!item)return academySchoolPage(id);
 const name=kind==="course"?item[0]:item;const detail=kind==="course"?item[1]:"A staged pathway within "+s.name+". Entry and progression depend on the stated prerequisites, course completion and recorded assessment outcomes.";
 return pageHead("BP32 · "+s.name.toUpperCase(),name,detail,kind.toUpperCase())+
 '<div class="two-col">'+panel("Learning design","What the learner works through",'<ul class="academy-bullet-list"><li>Entry and prerequisite review</li><li>Versioned learning objectives and syllabus</li><li>NPC instructor-led teaching and guided exercises</li><li>Attendance and participation record</li><li>Knowledge, practical or scenario assessment as appropriate</li><li>Feedback, remediation or reassessment where required</li></ul>')+
 panel("Assessment and outcome","No automatic qualification",'<ul class="academy-bullet-list"><li>Enrolled is not the same as attended.</li><li>Attendance is not the same as course completion.</li><li>Completion is not automatically a qualification.</li><li>A pass requires an authorised assessment outcome.</li><li>Any qualification is issued as a separate BP32 award record.</li></ul>')+'</div>'+
 '<div class="academy-back-row"><button class="quiet-btn" data-go="academy-school~'+s.id+'">← Back to '+esc(s.name)+'</button><button class="quiet-btn" data-go="academy">Academy overview</button></div>'+
 note("Gameplay presentation","Course detail pages explain what the player is undertaking. NPC instructors and assessors provide narrative feedback and results through the Academy workflow; this page itself does not advance simulation time or create a training record.");
}
function trainingPage(){return academyPage();}
function divisionPage(b){
 const sections=b[6].split("|");
 const supporting={"BP02":"The master city map and spatial references are available as a read-only atlas.","BP03":"Saltwater has no citywide population admission ceiling. The 9,500 opening cohort is a target, not a maximum; all living people are counted once. Do not infer resident count from property capacity.","BP04":"Property, business and organisation views are available from this BP04 workspace.","BP32":"BP32 opens the full Police Academy, its 14 schools/offices, pathways, courses, assessments, qualifications and honours functions.","BP37":"The one simulation clock does not advance while the player is absent or paused.","BP40":"The website is a navigable test workstation; the authoritative player/runtime bridge is a separate integration.","BP43":"BP43 owns test strategy and cross-division evidence; each BP retains its own acceptance obligations."}[b[0]]||"Each item below opens a dedicated sub-workspace describing the section's purpose, gameplay records, lifecycle and owning interfaces. A page does not imply that an unconnected service is live.";
 return pageHead(b[0]+" · "+b[3],b[1],b[2],statusName(b[4]))+
 '<div class="division-summary"><div><span class="eyebrow">CURRENT EVIDENCE POSITION</span><h2>'+esc(b[5])+'</h2><p>'+esc(supporting)+'</p></div>'+tag(b[4])+'</div>'+
 '<div class="section-title-row"><div><div class="eyebrow">BLUEPRINT CONTENT</div><h2>Open a section</h2></div><span class="muted">'+sections.length+' clickable sections</span></div>'+
 '<div class="bp-section-grid">'+sections.map((x,i)=>'<button class="bp-section-card" data-go="'+(b[0]==="BP32"&&/academy/i.test(x)?"academy":"section~"+b[0]+"~"+i)+'"><span>'+String(i+1).padStart(2,"0")+'</span><b>'+esc(x)+'</b><small>Open detailed section ↗</small></button>').join("")+'</div>'+
 '<div class="two-col">'+panel("Integration and boundaries","Domain ownership remains with the relevant BP",list([["Active owner",b[0]],["Domain group",b[3]],["Evidence",statusName(b[4])],["Browser data API","Only explicitly connected sources"],["State-changing actions","Only through the owning service"],["World time on navigation","Never"]]))+
 panel("Open existing game screens","Shortcuts are shown only where a corresponding screen already exists",relatedWorkspaceLinks(b[0]))+'</div>'+
 note("Implementation honesty","A visible section is a navigable design/workspace, not proof of a connected domain service. Live records and actions appear only after their owning service has been integrated and verified.");
}
function sectionPage(route){
 const [,bpId,rawIndex]=route.split("~"),b=byId[bpId];if(!b)return home();
 const sections=b[6].split("|"),i=Number(rawIndex),name=sections[i];if(!name)return divisionPage(b);
 const p=(window.SALTWATER_BLUEPRINT_WORKSPACES||{})[bpId];
 if(!p)return divisionPage(b);
 const views=[["overview","Purpose and scope"],["workflow","Gameplay workflow"],["records","Records and history"],["roles","Player and NPC roles"],["connections","Connected blueprints"]];
 return pageHead(bpId+" · "+b[1].toUpperCase(),name,"Dedicated workspace within "+b[1]+". Explore its purpose, workflow, records, NPC responsibilities and links to related game systems.",statusName(b[4]))+
 '<div class="academy-back-row"><button class="quiet-btn" data-go="'+bpId+'">← Back to '+bpId+'</button><button class="quiet-btn" data-go="home">All 44 blueprints</button></div>'+
 '<div class="bp-workspace-intro"><span class="eyebrow">'+bpId+' · SECTION '+String(i+1).padStart(2,"0")+'</span><h2>'+esc(name)+'</h2><p>'+esc(p.goal)+'</p><small>Section content is grounded in the owning blueprint\'s scope. It is design guidance, not a claim that every workflow or record service is live.</small></div>'+
 '<div class="bp-section-grid">'+views.map((x,j)=>'<button class="bp-section-card" data-go="section-detail~'+bpId+'~'+i+'~'+x[0]+'"><span>'+String(j+1).padStart(2,"0")+'</span><b>'+x[1]+'</b><small>Open '+x[1].toLowerCase()+' ↗</small></button>').join("")+'</div>'+
 '<div class="two-col">'+panel("Section purpose","How this section fits the blueprint",'<p class="section-copy">'+esc(name+" is one of the functional areas through which BP"+bpId.slice(2)+" fulfils its remit. "+p.goal)+'</p>')+
 panel("Blueprint workflow","The larger division lifecycle",'<div class="academy-detail-list">'+p.flow.split(" → ").map((x,j)=>'<article><span>'+String(j+1).padStart(2,"0")+'</span><div><b>'+esc(x)+'</b><p>Part of the BP'+bpId.slice(2)+' lifecycle. The relevant owner controls the actual state transition.</p></div></article>').join("")+'</div>')+'</div>'+
 note("Evidence and integration","The blueprint\'s current evidence position is shown above. This workspace does not create records or claim a live connection; only verified owner services can supply real records and actions.");
}
function sectionDetailPage(route){
 const [,bpId,rawIndex,kind]=route.split("~"),b=byId[bpId];if(!b)return home();
 const name=b[6].split("|")[Number(rawIndex)]||"Blueprint section";
 const p=(window.SALTWATER_BLUEPRINT_WORKSPACES||{})[bpId];if(!p)return sectionPage("section~"+bpId+"~"+rawIndex);
 const labels={overview:"Purpose and scope",workflow:"Gameplay workflow",records:"Records and history",roles:"Player and NPC roles",connections:"Connected blueprints"};
 const back='<div class="academy-back-row"><button class="quiet-btn" data-go="section~'+bpId+'~'+rawIndex+'">← Back to '+name+'</button><button class="quiet-btn" data-go="'+bpId+'">Back to '+bpId+'</button><button class="quiet-btn" data-go="home">All blueprints</button></div>';
 let body="";
 if(kind==="overview")body='<div class="two-col">'+panel("Purpose","Why this section exists",'<p class="section-copy">'+esc(p.goal)+'</p><p class="section-copy">This section, “'+esc(name)+'”, is one part of that remit. It should present the player with the relevant context and next meaningful decision without duplicating another blueprint\'s authority.</p>')+panel("Player-facing use","What the player can do",'<p class="section-copy">'+esc(p.player)+'</p>')+'</div>';
 else if(kind==="workflow")body='<div class="academy-detail-list">'+p.flow.split(" → ").map((x,j)=>'<article><span>'+String(j+1).padStart(2,"0")+'</span><div><b>'+esc(x)+'</b><p>Owner-controlled stage. Any state change must be returned by the connected domain service; opening this view does not advance the simulation.</p></div></article>').join("")+'</div>';
 else if(kind==="records")body='<div class="two-col">'+panel("Records owned or referenced","Canonical record families",'<ul class="academy-bullet-list">'+p.records.split(/[,;]/).map(x=>x.trim()).filter(Boolean).map(x=>'<li>'+esc(x)+'</li>').join("")+'</ul>')+panel("Record discipline","History and authority",'<ul class="academy-bullet-list"><li>Stable identity is retained across views.</li><li>Changes belong to the owning blueprint workflow.</li><li>History and source references remain distinguishable from current state.</li><li>Related records are linked by reference, not duplicated.</li><li>No example or live record is fabricated by this design page.</li></ul>')+'</div>';
 else if(kind==="roles")body='<div class="two-col">'+panel("Player role","Player agency and decisions",'<p class="section-copy">'+esc(p.player)+'</p>')+panel("NPC roles","NPC Director responsibility",'<p class="section-copy">'+esc(p.npc)+'</p><p class="section-copy">NPCs are simulated actors, not additional human players. Their routine actions and decisions are managed by the NPC Director.</p>')+'</div>';
 else if(kind==="connections")body='<div class="academy-link-list">'+p.links.map(id=>{const x=byId[id];return x?'<button data-go="'+id+'"><span>'+id+'</span><b>'+esc(x[1])+'</b><small>Open connected blueprint ↗</small></button>':""}).join("")+'</div>';
 else body=panel("Workspace detail","Select a section",'<p class="section-copy">Choose one of the detailed views above.</p>');
 const shortcuts=relatedFor(bpId);
 const shortcutPanel=panel("Existing game screens","Open a connected screen when one is already available",relatedWorkspaceLinks(bpId));
 return pageHead(bpId+" · "+name.toUpperCase(),labels[kind]||"Section detail",labels[kind]+" for "+name+" within "+b[1]+".","SECTION WORKSPACE")+
 back+'<div class="bp-workspace-intro"><span class="eyebrow">'+bpId+' · '+esc(name)+'</span><h2>'+esc(labels[kind]||"Section detail")+'</h2><p>'+esc(p.goal)+'</p></div>'+body+shortcutPanel+
 note("Implementation status","This page explains the intended gameplay and record boundaries. It does not imply that every listed record family, workflow or cross-blueprint integration is already implemented.");
}
function relatedWorkspaceLinks(id){
 const links=relatedFor(id);
 return '<div class="academy-link-list">'+links.map(x=>'<button data-go="'+x[0]+'"><span>'+esc(x[1])+'</span><b>'+esc(x[2])+'</b><small>Open existing game screen ↗</small></button>').join("")+'</div>';
}
function relatedFor(id){
 const m={"BP02":[["map","⌖","Master city map"]],"BP16":[["investigations","⌕","Investigation register"]],"BP23":[["evidence","▣","Exhibit register"]],"BP24":[["forensics","⚗","Forensic examinations"]],"BP04":[["property","▦","Property and premises"],["businesses","▤","Business directory"],["organisations","◎","Organisations"]],"BP32":[["training","✦","Training and qualifications"]],"BP38":[["records","⌕","Search records"]],"BP40":[["console","›_","Player command console"]],"BP43":[["tests","✓","Acceptance and evidence"]]};
 return m[id]||[["home","⌂","Command desk"]];
}
function recordsPage(){
 return pageHead("BP38 · AUTHORITATIVE RECORD LOOKUP","Search property records","Search the existing BP04 property lookup through your authenticated player session. Results come from the game runtime; no separate browser database is used.","RENDER PLAYER API")+
 '<form id="record-search-form" class="record-search-form"><label for="record-q">Search terms</label><div class="record-search-controls"><select id="record-type" aria-label="Record type"><option value="property">Properties</option><option value="address">Addresses</option><option value="business">Businesses</option></select><input id="record-q" name="q" minlength="2" maxlength="120" placeholder="Enter a name, address or property reference" required><button class="primary-btn" type="submit">Search</button></div></form>'+
 '<div id="record-search-status" class="record-search-status" role="status">Sign in to the player console first. Search is read-only and returns up to 10 matches.</div><pre tabindex="0" id="record-search-results" class="terminal-output" aria-live="polite"></pre><div id="record-search-results-pagination" class="result-pagination" aria-live="polite" aria-label="Search result pages"></div>'+
 note("Connected coverage","This screen uses the existing BP04 property lookup command for property, address and business searches. It does not search people, police personnel, cases, evidence or justice records. Those registers are not represented as connected here.")+
 note("Provenance","Search rows show available source and status fields; inspection shows recorded time and uncertainty where supplied. Missing metadata is identified rather than inferred.")+
 note("Session","The player session credential stays in page memory. If you refresh the site, sign in again through the player console before searching.");
}
async function runPropertyExplorerLookup(action){
 const q=$("property-explorer-query").value.trim(),type=$("property-explorer-type").value;
 const status=$("property-explorer-status"),results=$("property-explorer-results");
 if(q.length<2){status.textContent="Enter at least two characters.";return}
 if(!playerCredential){status.textContent="Sign in through the player console first.";results.textContent="Open Player console, sign in, then return here.";return}
 status.textContent=action==="inspect"?"Inspecting the exact BP04 record…":"Searching the existing BP04 lookup…";results.textContent="";
 try{
  const response=await fetch(PLAYER_API+"/api/player/command",{
   method:"POST",headers:{"Content-Type":"application/json","Accept":"application/json","Authorization":"Bearer "+playerCredential},
   body:JSON.stringify({command_text:action+" "+type+" "+q})
  });
  const data=await response.json();
  if(!response.ok||!data.ok)throw new Error(data.message||"Property lookup unavailable.");
  status.textContent=(action==="inspect"?"Record inspection":"Search")+" complete · BP04 · read only · Retrieved "+new Date().toISOString()+" UTC.";
  renderPagedText(results,status,data.message||"No matching records.");
 }catch(error){
  status.textContent=error.message||"The property lookup could not be completed.";
  renderPagedText(results,status,"No data was changed. Check your player session and try again.");
  if(error&&/401|session|sign in/i.test(error.message||"")){playerCredential=null;go("console");}
 }
}
async function findRoadJunctions(query){
 const status=$("road-location-status"),choices=$("road-location-choices"),list=$("road-navigation-node-list");
 if(!query||query.trim().length<2){status.textContent="Enter at least two characters from a named city road.";return}
 if(!playerCredential){status.textContent="Sign in through the player console first.";return}
 status.textContent="Resolving exact road name against accepted BP02 records…";choices.innerHTML="";list.innerHTML="";
 try{
  const response=await fetch(PLAYER_API+"/api/player/command",{method:"POST",headers:{"Content-Type":"application/json","Accept":"application/json","Authorization":"Bearer "+playerCredential},body:JSON.stringify({command_text:'navigate road "'+query.trim().replace(/"/g,'')+'"'})});
  const data=await response.json();if(!response.ok||!data.ok)throw new Error(data.message||"Road junction lookup unavailable.");
  const lines=String(data.message||"").split("\n"),nodes=[];
  for(const line of lines){const match=line.match(/^\d+\.\s+([A-Z0-9-]+)\s+\|\s+(.+)$/);if(match)nodes.push({id:match[1],label:match[2]})}
  if(!nodes.length)throw new Error("No canonical junction choices were returned for that road.");
  nodes.forEach(node=>{const option=document.createElement("option");option.value=node.id;option.label=node.label;list.appendChild(option)});
  nodes.forEach(node=>{if([...choices.querySelectorAll("button")].some(existing=>existing.dataset.nodeId===node.id))return;const b=document.createElement("button");b.type="button";b.className="map-search-result";b.dataset.nodeId=node.id;b.textContent=node.id+" · "+node.label;b.onclick=()=>{const target=!$("road-navigation-origin").value?"road-navigation-origin":"road-navigation-destination";$(target).value=node.id;};choices.appendChild(b)});
  status.textContent=nodes.length+" exact BP02 junction nodes found for "+query.trim()+". Select any two as route endpoints.";
 }catch(error){status.textContent=error.message||"Road junction lookup unavailable.";if(/401|session|sign in/i.test(error.message||"")){playerCredential=null;go("console")}}
}
function drawRoadPreviewRoute(origin,destination){
 const map=$("map-image"),svg=map&&map.contentDocument&&map.contentDocument.documentElement;
 if(!svg)return false;
 const ns="http://www.w3.org/2000/svg";
 let layer=svg.querySelector("#sw-player-planned-route");
 if(!layer){layer=document.createElementNS(ns,"g");layer.id="sw-player-planned-route";layer.setAttribute("pointer-events","none");layer.setAttribute("aria-label","Selected GPS route");const roads=svg.querySelector("#layer-roads");if(roads)roads.appendChild(layer);else (svg.querySelector("#city-geometry")||svg).appendChild(layer);}
 layer.replaceChildren();
 const edges=[...svg.querySelectorAll(".road-segment")].map(el=>({el,a:el.getAttribute("data-from-node"),b:el.getAttribute("data-to-node"),path:el.querySelector(".road-center")})).filter(e=>e.a&&e.b&&e.path);
 const graph=new Map();
 for(const e of edges){if(!graph.has(e.a))graph.set(e.a,[]);if(!graph.has(e.b))graph.set(e.b,[]);graph.get(e.a).push({node:e.b,edge:e});graph.get(e.b).push({node:e.a,edge:e});}
 const queue=[origin],previous=new Map([[origin,null]]);
 for(let q=0;q<queue.length&&!previous.has(destination);q++){for(const next of graph.get(queue[q])||[]){if(!previous.has(next.node)){previous.set(next.node,{from:queue[q],edge:next.edge});queue.push(next.node);}}}
 if(!previous.has(destination))return false;
 const route=[];for(let node=destination;node!==origin;){const step=previous.get(node);route.unshift(step.edge);node=step.from;}
 for(const edge of route){const p=edge.path.cloneNode(false);p.removeAttribute("id");p.setAttribute("class","player-planned-road");p.setAttribute("fill","none");p.setAttribute("stroke","#f4b942");p.setAttribute("stroke-width","210");p.setAttribute("stroke-linecap","round");p.setAttribute("stroke-linejoin","round");p.setAttribute("stroke-opacity","0.95");p.setAttribute("filter","drop-shadow(0 0 22px #f4b942)");layer.appendChild(p);}
 layer.setAttribute("data-origin",origin);layer.setAttribute("data-destination",destination);layer.setAttribute("data-segments",String(route.length));
 return route.length>0;
}
async function runRoadNavigation(event){
 if(event)event.preventDefault();
 const mode=$("road-navigation-mode").value,origin=$("road-navigation-origin").value.trim(),destination=$("road-navigation-destination").value.trim();
 const status=$("road-navigation-status"),results=$("road-navigation-results");
 if(origin.length<2||destination.length<2){status.textContent="Enter both exact BP02 endpoint IDs.";return}
 if(!playerCredential){status.textContent="Sign in through the player console first.";results.textContent="Open Player console, sign in, then return here.";return}
 status.textContent="Checking the accepted BP02 graph and resolving both endpoints…";results.textContent="";
 try{
  const response=await fetch(PLAYER_API+"/api/player/command",{
   method:"POST",headers:{"Content-Type":"application/json","Accept":"application/json","Authorization":"Bearer "+playerCredential},
   body:JSON.stringify({command_text:"navigate "+mode+" "+origin+" "+destination})
  });
  const data=await response.json();
  if(!response.ok||!data.ok)throw new Error(data.message||"Road route preview unavailable.");
  status.textContent="Route preview returned · BP02 · read only · Retrieved "+new Date().toISOString()+" UTC.";const routeDrawn=drawRoadPreviewRoute(origin,destination);const guidance=$("drive-guidance"),detail=$("drive-guidance-detail"),target=$("drive-destination"),journey=$("drive-journey-state");if(guidance)guidance.textContent="ROUTE PREVIEW READY";if(detail)detail.textContent=routeDrawn?"GPS route highlighted on the map. "+(document.querySelector("#sw-player-planned-route")?.getAttribute("data-segments")||"")+" road segments. No journey has started.":"Route response received; map route could not be resolved from the visible road geometry.";if(target)target.textContent=destination;if(journey)journey.textContent="PREVIEW";
  renderPagedText(results,status,data.message||"No route details were returned.");
 }catch(error){
  status.textContent=error.message||"Road route preview unavailable.";
  renderPagedText(results,status,"No journey was started and no game time advanced.");
  if(error&&/401|session|sign in/i.test(error.message||"")){playerCredential=null;go("console");}
 }
}
async function loadRoadTravelStatus(){
 const status=$("road-travel-status"),travel=$("road-navigation-travel"),continueButton=$("road-navigation-continue"),stopButton=$("road-navigation-stop");
 const origin=$("road-navigation-origin"),destination=$("road-navigation-destination");
 if(!status||!travel||!continueButton||!stopButton)return;
 travel.hidden=true;continueButton.hidden=true;stopButton.hidden=true;
 if(!playerCredential){roadTravelState={enabled:false,journeyId:null,state:null,currentPosition:null};status.textContent="Sign in to check player road-travel availability.";return}
 try{
  const response=await fetch(PLAYER_API+"/api/player/command",{
   method:"POST",headers:{"Content-Type":"application/json","Accept":"application/json","Authorization":"Bearer "+playerCredential},
   body:JSON.stringify({command_text:"travel status"})
  });
  const data=await response.json();
  if(!response.ok||!data.ok)throw new Error(data.message||data.detail||"Travel status unavailable.");
  const message=data.message||"";
  const positionMatch=message.match(/Current position:\s*([^\s]+)/i);
  const journeyMatch=message.match(/Journey:\s*([0-9a-f-]{36})/i);
  const stateMatch=message.match(/State:\s*([a-z_]+)/i);
  const destinationMatch=message.match(/Destination:\s*([^\s]+)/i);
  const previousPosition=roadTravelState.currentPosition||null;
  roadTravelState={
   enabled:true,
   _previousPosition:previousPosition,
   journeyId:journeyMatch?journeyMatch[1]:null,
   state:stateMatch?stateMatch[1].toLowerCase():null,
   currentPosition:positionMatch&&positionMatch[1]!=="not"?positionMatch[1]:null,
   destination:destinationMatch?destinationMatch[1]:null
  };
  const hudPosition=$("drive-current-position"),hudDestination=$("drive-destination"),hudJourney=$("drive-journey-state"),hudGuidance=$("drive-guidance"),hudDetail=$("drive-guidance-detail");
  if(hudPosition)hudPosition.textContent=roadTravelState.currentPosition||"NOT SET";
  if(hudDestination)hudDestination.textContent=roadTravelState.destination||"NOT SET";
  if(hudJourney)hudJourney.textContent=(roadTravelState.state||"standby").replace(/_/g," ").toUpperCase();
  if(hudGuidance)hudGuidance.textContent=roadTravelState.state==="active"?"JOURNEY IN PROGRESS":(roadTravelState.state==="completed"?"DESTINATION REACHED":"READY TO DRIVE");
  if(hudDetail)hudDetail.textContent=roadTravelState.state==="active"?"Continue to the next junction to advance your journey.":(roadTravelState.currentPosition?"Choose a destination from your saved position.":"Select a destination to plan your journey.");
  if(roadTravelState.currentPosition){
   if(origin)origin.value=roadTravelState.currentPosition;
   const previousPosition=roadTravelState._previousPosition||null;
   const movedFrom=previousPosition&&previousPosition!==roadTravelState.currentPosition?previousPosition:null;
   updateRoadCarOnMap(roadTravelState.currentPosition,movedFrom,Boolean(movedFrom));
  }
  if(roadTravelState.state==="active"&&!roadTravelState.journeyId)throw new Error("Active journey reference is unavailable.");
  if(origin){
   if(roadTravelState.currentPosition){
    origin.value=roadTravelState.currentPosition;
    origin.readOnly=true;
    origin.dataset.currentPosition=roadTravelState.currentPosition;
    roadEndpointSelection="destination";
    const locationStatus=$("road-location-status");
    if(locationStatus)locationStatus.textContent="Point A is fixed at your saved current position. Click a canonical BP02 junction to set Point B.";
   }else{
    origin.readOnly=false;
    origin.dataset.currentPosition="";
    roadEndpointSelection="origin";
    const locationStatus=$("road-location-status");
    if(locationStatus)locationStatus.textContent="Click a canonical BP02 junction for Point A, then another for Point B.";
   }
  }
  if(roadTravelState.state==="active"&&roadTravelState.journeyId){
   if(destination&&destinationMatch){destination.value=destinationMatch[1];destination.readOnly=true;roadTravelState.destination=destinationMatch[1];}
   continueButton.hidden=false;stopButton.hidden=false;
   status.textContent="Active journey · current position "+(roadTravelState.currentPosition||"not yet set")+". Continue or stop at the last completed junction.";
  }else{
   if(destination){destination.value="";destination.readOnly=false;roadTravelState.destination=null;}
   travel.hidden=false;
   status.textContent=roadTravelState.currentPosition
    ?"Saved player position: "+roadTravelState.currentPosition+". Select a destination and start a new journey."
    :"Travel is enabled. Select Point A and Point B, preview the route, then travel.";
  }
 }catch(error){
  roadTravelState={enabled:false,journeyId:null,state:null,currentPosition:null};
  status.textContent=/access denied|not authorised|not authorized/i.test(error.message||"")
   ?"Travel is not enabled on this runtime yet; route preview remains available."
   :"Travel status unavailable; no movement was attempted.";
  if(/401|session|sign in/i.test(error.message||"")){playerCredential=null;go("console")}
 }
}
async function runRoadTravel(action){
 const status=$("road-travel-status"),results=$("road-travel-results");
 if(!roadTravelState.enabled){if(status)status.textContent="Travel is not enabled on this runtime yet; route preview remains available.";return}
 if(!playerCredential){if(status)status.textContent="Sign in through the player console first.";return}
 let command="";
 if(action==="start"){
  const mode=$("road-navigation-mode").value;
  const origin=$("road-navigation-origin").value.trim();
  const destination=$("road-navigation-destination").value.trim();
  if(origin.length<2||destination.length<2){status.textContent="Select both Point A and Point B before travelling.";return}
  if(roadTravelState.currentPosition&&origin!==roadTravelState.currentPosition){status.textContent="Point A must be your saved current position: "+roadTravelState.currentPosition+".";return}
  command="travel start "+mode+" "+origin+" "+destination+" "+crypto.randomUUID();
 }else{
  if(!roadTravelState.journeyId){status.textContent="No active road journey was found.";return}
  command="travel "+action+" "+roadTravelState.journeyId;
 }
 const previousPosition=roadTravelState.currentPosition;
 status.textContent=action==="stop"?"Stopping at the last completed junction…":"Advancing along canonical BP02 road segments…";
 if(results)results.textContent="";
 try{
  const response=await fetch(PLAYER_API+"/api/player/command",{
   method:"POST",headers:{"Content-Type":"application/json","Accept":"application/json","Authorization":"Bearer "+playerCredential},
   body:JSON.stringify({command_text:command})
  });
  const data=await response.json();
  if(!response.ok||!data.ok)throw new Error(data.message||data.detail||"Road travel command failed.");
  if(results)renderPagedText(results,status,data.message||"No travel details were returned.");
  await loadRoadTravelStatus();
 }catch(error){
  status.textContent=error.message||"Road travel command failed.";
  if(results)results.textContent="Check travel status before retrying; committed junction progress is preserved.";
  if(/401|session|sign in/i.test(error.message||"")){playerCredential=null;go("console")}
 }
}
async function runRecordSearch(event){
 if(event)event.preventDefault();
 const q=$("record-q").value.trim(),type=$("record-type").value;
 const status=$("record-search-status"),results=$("record-search-results");
 if(q.length<2){status.textContent="Enter at least two characters.";return}
 if(!playerCredential){status.textContent="Sign in through the player console first.";results.textContent="Open Player console, sign in, then return here.";return}
 status.textContent="Searching the existing BP04 lookup…";results.textContent="";
 try{
  const response=await fetch(PLAYER_API+"/api/player/command",{
   method:"POST",headers:{"Content-Type":"application/json","Accept":"application/json","Authorization":"Bearer "+playerCredential},
   body:JSON.stringify({command_text:"find "+type+" "+q})
  });
  const data=await response.json();
  if(!response.ok||!data.ok)throw new Error(data.message||"Record search unavailable.");
  status.textContent="Search complete · BP04 property lookup · Retrieved "+new Date().toISOString()+" UTC · read only.";
  renderPagedText(results,status,data.message||"No matching records.");
 }catch(error){
  status.textContent=error.message||"The record search could not be completed.";
  renderPagedText(results,status,"No data was changed. Check your player session and try again.");
  if(error&&/401|session|sign in/i.test(error.message||"")){playerCredential=null;go("console");}
 }
}
const OUTPUT_PAGE_SIZE=40;
function renderOutputPage(output,status,pagination){
 const lines=output._pageLines||[];
 const total=Math.max(1,Math.ceil(lines.length/OUTPUT_PAGE_SIZE));
 const page=Math.max(0,Math.min(output._pageIndex||0,total-1));
 output._pageIndex=page;
 output.textContent=lines.slice(page*OUTPUT_PAGE_SIZE,(page+1)*OUTPUT_PAGE_SIZE).join("\n");
 if(pagination){
  pagination.innerHTML=total>1?'<button type="button" data-output-page="prev" aria-label="Previous results page">Previous</button><span>Page '+(page+1)+' of '+total+'</span><button type="button" data-output-page="next" aria-label="Next results page">Next</button>':"";
  const previous=pagination.querySelector('[data-output-page="prev"]');
  const next=pagination.querySelector('[data-output-page="next"]');
  if(previous){previous.disabled=page===0;previous.onclick=()=>{output._pageIndex=page-1;renderOutputPage(output,status,pagination)}}
  if(next){next.disabled=page>=total-1;next.onclick=()=>{output._pageIndex=page+1;renderOutputPage(output,status,pagination)}}
 }
 if(status){
  status.textContent=status.textContent.replace(/ · Page \d+ of \d+$/,"");
  if(total>1)status.textContent+=" · Page "+(page+1)+" of "+total;
 }
}
function renderPagedText(output,status,text){
 output._pageLines=String(text==null?"":text).split(/\r?\n/);
 output._pageIndex=0;
 renderOutputPage(output,status,document.getElementById(output.id+"-pagination"));
}
const PLAYER_WORKSPACE_PANELS={
 operations:{title:"Operations",bp:"BP10–BP12",description:"Dispatch and live operational status from the existing game runtime.",commands:[["dispatch","Dispatch board"],["status","Runtime status"],["where","Current player location and workspace"]]},
 cases:{title:"Cases and investigations",bp:"BP16–BP21",description:"Existing investigation, interview, surveillance and intelligence records.",commands:[["investigation list","Investigations"],["interview list","Interviews"],["surveillance list","Surveillance operations"],["intelligence list","Intelligence reports"]]},
 people:{title:"People and career",bp:"BP04–BP08 · BP32–BP33",description:"Your player profile, recruitment/career state, learner progress and HR records.",commands:[["profile","Player profile"],["career","Career and recruitment"],["training list","Training courses and learner records"],["hr list","HR leave and attendance"]]},
 "evidence-scenes":{title:"Evidence and scenes",bp:"BP22–BP24",description:"Existing crime-scene, exhibit and forensic registers.",commands:[["scene list","Crime scenes"],["evidence list","Exhibits and custody"],["forensics list","Forensic examinations"]]},
 department:{title:"Department",bp:"BP05 · BP30–BP32",description:"Chief succession, governance, professional standards and training records.",commands:[["chief status","Chief succession"],["governance list","Governance decisions"],["standards list","Professional-standards matters"],["training list","Courses and learner records"]]},
 "legal-custody":{title:"Legal and custody",bp:"BP25–BP29",description:"Existing arrest, detention, legal referral, court and correctional records.",commands:[["arrest list","Arrests, warrants and searches"],["custody list","Custody records"],["legal list","Legal referrals"],["court list","Court proceedings"],["corrections list","Correctional records"]]},
 "resources-finance":{title:"Resources and finance",bp:"BP33–BP34",description:"Existing staff attendance, leave, budget, commitment and journal records.",commands:[["hr list","HR records"],["finance list","Finance registers"]]},
 "reports-notifications":{title:"Messages and reports",bp:"BP41 · BP21 · BP32",description:"Departmental correspondence from the BP41 mailbox, alongside existing intelligence and academy reporting sources.",commands:[["mail inbox","Inbox · Received messages"],["mail sent","Sent · Outgoing messages"],["intelligence list","Intelligence reports and products"],["academy overview","Academy overview and course catalogue"],["academy schools","Academy schools"]]},
 "system-status":{title:"System status",bp:"BP40 · BP42–BP44",description:"Live player-session status and current runtime navigation.",commands:[["status","Simulation status"],["workspaces","Runtime workspace catalogue"],["where","Current workspace context"],["help","Available game commands"]]}
};

function playerWorkspacePage(key){
 const cfg=PLAYER_WORKSPACE_PANELS[key];if(!cfg)return pageHead("BP40 · PLAYER WORKSPACES","Workspace unavailable","This workspace is not configured yet.");
 return pageHead("SALTWATER · "+cfg.bp.toUpperCase(),cfg.title,cfg.description,"CONNECTED PLAYER RUNTIME")+
 '<div class="record-search-controls"><span class="muted">Each panel requests current records from the existing game runtime.</span></div>'+
 cfg.commands.map((item,i)=>'<section class="panel"><div class="panel-head"><div><h2>'+esc(item[1])+'</h2><p>'+esc(item[0])+'</p></div><button class="primary-btn" type="button" aria-label="Load '+esc(item[1])+'" aria-controls="workspace-result-'+key+'-'+i+'" data-workspace-command="'+esc(item[0])+'" data-workspace-output="workspace-result-'+key+'-'+i+'">Load</button></div><div class="record-search-status" id="workspace-status-'+key+'-'+i+'" role="status">Sign in through Player console, then load this register.</div><pre tabindex="0" id="workspace-result-'+key+'-'+i+'" class="terminal-output" aria-live="polite"></pre><div id="workspace-result-'+key+'-'+i+'-pagination" class="result-pagination" aria-live="polite" aria-label="Workspace result pages"></div></section>').join("")+
 '<div class="hero-actions"><button class="quiet-btn" type="button" data-go="console">Open Player command console</button></div>'+
 note("Inspect a record","Use the exact stable ID returned by a register with its owning domain show command in Player console. The interface never guesses a target or invents missing details.")+
 note("Result provenance","The status line identifies the owner command and retrieval time. Record source, status, time and uncertainty are shown as returned by the owner service; missing metadata is not inferred.")+
 note("Read-only workspace","These buttons run existing list, status or profile commands. They do not create, alter or seed game records.")+
 note("Sign-in","Sign in through Player console first. The session credential is held in page memory.");
}
async function bp41Command(command){
 if(!playerCredential)throw new Error("Sign in through Player console first.");
 const response=await fetch(PLAYER_API+"/api/player/command",{method:"POST",headers:{"Content-Type":"application/json","Accept":"application/json","Authorization":"Bearer "+playerCredential},body:JSON.stringify({command_text:command})});
 const data=await response.json();
 if(!response.ok||!data.ok)throw new Error(data.message||"The BP41 command was not available.");
 return data.message||"";
}
function bp41Quote(value){
 return '"'+String(value).trim().replace(/\\/g,"\\\\").replace(/"/g,'\\"').replace(/[\r\n]+/g," ")+'"';
}
async function loadBp41Directory(){
 const status=$("bp41-directory-status"),select=$("bp41-recipient");
 if(!status||!select)return;
 status.textContent="Loading active police personnel…";select.innerHTML='<option value="">Select a recipient</option>';
 try{
  const result=await bp41Command("mail directory");
  const rows=result.split(/\r?\n/).slice(1).map(line=>line.match(/^(person:[0-9]+) \| (.*)$/)).filter(Boolean);
  rows.forEach(row=>{const option=document.createElement("option");option.value=row[1];option.textContent=row[2]+" · "+row[1];select.appendChild(option)});
  status.textContent=rows.length+" active personnel available.";
  if(!rows.length)status.textContent="No active NPC personnel were returned.";
  const prefill=S.bp41Prefill;
  if(prefill){
   const subject=$("bp41-subject"),body=$("bp41-body"),send=$("bp41-compose-form")?.querySelector('button[type="submit"]');
   if(subject&&!subject.value)subject.value=prefill.subject;
   if(body&&!body.value)body.value=prefill.body;
   if(prefill.academyFollowUp){
    // Academy staff are Academy-only NPCs, not active police personnel.
    // Never route an applicant's confidential follow-up by a name-only match.
    select.value="";
    select.disabled=true;
    if(send)send.disabled=true;
    status.textContent="Your reply is prepared, but the Academy Registrar is not yet a verified BP41 recipient. No message has been sent or routed to another officer.";
   }
  }
 }catch(error){status.textContent=error.message}
}
async function loadBp41Folder(){
 const view=S.bp41View||"inbox";
 if(!["inbox","sent","drafts","archive","notifications","reports"].includes(view))return;
 const list=$("bp41-message-list");if(!list)return;
 list.innerHTML='<div class="bp41-empty-icon">◌</div><b>Loading correspondence…</b><p>Requesting current records from BP41.</p>';
 try{
  const command=view==="archive"?"mail archived":"mail "+view;
  const result=await bp41Command(command);
  const lines=result.split(/\r?\n/);
  const rows=lines.slice(1).map(line=>{
   const parts=line.split(" | ");
   if(parts.length<5)return null;
   return {id:parts[0],state:parts[1],peer:parts[2],tick:parts[3],subject:parts.slice(4).join(" | ")};
  }).filter(Boolean);
  if(view==="inbox"||view==="notifications"){
   const unread=rows.filter(x=>x.state==="UNREAD").length;
   if(view==="inbox")$("bp41-count-inbox").textContent=String(rows.length);
   if(view==="notifications")$("bp41-count-priority").textContent=String(rows.length);
   $("bp41-count-unread").textContent=String(unread);
  }
  if(!rows.length){list.innerHTML='<div class="bp41-empty-icon">✉</div><b>Nothing here yet</b><p>'+(view==="sent"?"Messages you send will appear here.":view==="archive"?"Archived correspondence will appear here.":view==="reports"?"Issued reports available to your role will appear here.":"Your inbox is clear. Messages from department personnel will appear here.")+'</p>';return}
  list.innerHTML=rows.map(item=>'<button type="button" class="bp41-message-row '+(item.state==="UNREAD"?"unread":"")+'" data-bp41-message="'+esc(item.id)+'"><span class="bp41-message-main"><b>'+esc(item.subject)+'</b><small>'+esc(item.peer)+'</small></span><span class="bp41-message-date">Tick '+esc(item.tick)+'</span><span class="bp41-message-state">'+esc(item.state)+'</span></button>').join("");
  document.querySelectorAll("[data-bp41-message]").forEach(button=>button.onclick=()=>openBp41Message(button.dataset.bp41Message));
  const search=$("bp41-search");if(search)search.oninput=()=>{const q=search.value.toLowerCase();document.querySelectorAll("[data-bp41-message]").forEach(row=>row.hidden=!row.textContent.toLowerCase().includes(q))};
 }catch(error){list.innerHTML='<div class="bp41-empty-icon">!</div><b>Mailbox unavailable</b><p>'+esc(error.message)+'</p>'}
}
async function openBp41Message(id){
 const pane=document.querySelector(".bp41-reading-pane");if(!pane)return;
 pane.innerHTML='<div class="bp41-reading-empty"><b>Opening message…</b></div>';
 try{
  const result=await bp41Command((S.bp41View==="reports"?"mail report ":"mail open ")+id);
  const lines=result.split(/\r?\n/);const from=(lines.find(x=>x.startsWith("From: "))||"From: —").slice(6);
  const subject=(lines.find(x=>x.startsWith("Subject: "))||"Subject: —").slice(9);
  const tick=(lines.find(x=>x.startsWith("Tick: "))||"Tick: —").slice(6);
  const bodyIndex=lines.findIndex(x=>x==="");const body=bodyIndex>=0?lines.slice(bodyIndex+1).join("\n"):result;
  const isReport=S.bp41View==="reports";
  const reportMeta=isReport?["Period","State","Reconciliation","Sources","Source versions","Output SHA-256","Limitations"].map(label=>{const line=lines.find(x=>x.startsWith(label+": "));return line?'<span>'+esc(label.toUpperCase())+'</span><b>'+esc(line.slice(label.length+2))+'</b>':""}).join(""):"";
  pane.innerHTML='<div class="bp41-reading-head"><span class="bp41-section-kicker">'+(isReport?"REPORT DETAILS":"MESSAGE DETAILS")+'</span><h2>'+esc(subject)+'</h2><p>From '+esc(from)+'</p></div><div class="bp41-preview-meta"><span>FROM</span><b>'+esc(from)+'</b><span>WORLD TICK</span><b>'+esc(tick)+'</b><span>'+(isReport?"REPORT ID":"MESSAGE ID")+'</span><b>'+esc(id)+'</b>'+reportMeta+'</div><div class="bp41-message-body">'+esc(body)+'</div>'+(["inbox","notifications"].includes(S.bp41View)?'<div class="bp41-compose-foot"><span>Read status updated.</span><button type="button" class="bp41-filter-button" id="bp41-archive-message">Archive</button></div>':S.bp41View==="drafts"?'<div class="bp41-compose-foot"><span>Unsent draft · no delivery has occurred.</span><button type="button" class="bp41-compose-btn" id="bp41-send-draft">Send draft ↗</button></div>':"");
  const archive=$("bp41-archive-message");if(archive)archive.onclick=async()=>{try{await bp41Command("mail archive "+id);S.bp41View="archive";render()}catch(e){alert(e.message)}};
  const sendDraft=$("bp41-send-draft");if(sendDraft)sendDraft.onclick=async()=>{sendDraft.disabled=true;try{await bp41Command("mail send-draft "+id);S.bp41View="sent";render()}catch(e){sendDraft.disabled=false;alert(e.message)}};
  if(["inbox","notifications"].includes(S.bp41View))loadBp41Folder();
 }catch(error){pane.innerHTML='<div class="bp41-reading-empty"><b>Unable to open message</b><p>'+esc(error.message)+'</p></div>'}
}
async function saveBp41Draft(){
 const recipient=$("bp41-recipient")?.value,subject=$("bp41-subject")?.value,body=$("bp41-body")?.value,status=$("bp41-directory-status");
 if(S.bp41Prefill?.academyFollowUp){if(status)status.textContent="This Academy follow-up cannot be saved as a routed draft until the Registrar has a verified mailbox recipient.";return}
 if(!recipient||!subject?.trim()||!body?.trim()){if(status)status.textContent="Choose a recipient and complete the subject and message before saving.";return}
 const button=$("bp41-save-draft");if(button){button.disabled=true;button.textContent="Saving…"}
 try{await bp41Command("mail draft "+recipient+" "+bp41Quote(subject)+" "+bp41Quote(body));S.bp41View="drafts";render()}
 catch(error){if(status)status.textContent=error.message}
 finally{if(button){button.disabled=false;button.textContent="Save draft"}}
}
async function sendBp41Message(event){
 event.preventDefault();
 const recipient=$("bp41-recipient")?.value,subject=$("bp41-subject")?.value,body=$("bp41-body")?.value;
 const status=$("bp41-directory-status");
 if(S.bp41Prefill?.academyFollowUp){if(status)status.textContent="This Academy follow-up cannot be sent until the Registrar has a verified mailbox recipient. No message was sent.";return}
 if(!recipient||!subject?.trim()||!body?.trim()){if(status)status.textContent="Choose a recipient and complete the subject and message.";return}
 const button=event.submitter;if(button){button.disabled=true;button.textContent="Sending…"}
 try{
  await bp41Command("mail send "+recipient+" "+bp41Quote(subject)+" "+bp41Quote(body));
  S.bp41View="sent";render();
 }catch(error){if(status)status.textContent=error.message}
 finally{if(button){button.disabled=false;button.textContent="Send message ↗"}}
}
async function runWorkspaceCommand(command,outputId){
 const output=$(outputId),status=output?document.getElementById(outputId.replace("workspace-result-","workspace-status-")):null;
 if(!output||!status)return;
 if(!playerCredential){status.textContent="Sign in through Player console first.";output.textContent="Open Player console, sign in, then return here.";return}
 status.textContent="Requesting "+command+"…";output.textContent="";
 try{
  const response=await fetch(PLAYER_API+"/api/player/command",{method:"POST",headers:{"Content-Type":"application/json","Accept":"application/json","Authorization":"Bearer "+playerCredential},body:JSON.stringify({command_text:command})});
  const data=await response.json();
  if(!response.ok||!data.ok)throw new Error(data.message||"The runtime command was not available.");
  status.textContent="Loaded · Source command: "+command+" · Retrieved "+new Date().toISOString()+" UTC.";renderPagedText(output,status,data.message||"No records returned.");
 }catch(error){status.textContent=error.message||"The runtime request failed.";renderPagedText(output,status,"No data was changed. Check your player session and try again.");if(error&&/401|session|sign in/i.test(error.message||"")){playerCredential=null;go("console");}}
}
function evidencePage(){
 return pageHead("BP23 · EVIDENCE WORKSPACE","Exhibit register","Load exhibit and custody records from the existing BP23 game service. This screen is read-only.","RENDER PLAYER API")+
 '<div class="record-search-controls"><button class="primary-btn" id="evidence-refresh" type="button">Load exhibits</button></div>'+
 '<div id="evidence-status" class="record-search-status" role="status">Sign in through the player console, then load the exhibit register.</div>'+
 '<pre tabindex="0" id="evidence-results" class="terminal-output" aria-live="polite"></pre><div id="evidence-results-pagination" class="result-pagination" aria-live="polite" aria-label="Exhibit result pages"></div>'+
 note("Connected capability","Uses the existing evidence list command. Registering exhibits and custody changes remain in the game command interface.")+
 note("Session","Sign in through Player console first. The session credential is held in page memory.");
}
async function loadEvidence(){
 const status=$("evidence-status"),results=$("evidence-results");
 if(!playerCredential){status.textContent="Sign in through the player console first.";results.textContent="Open Player console, sign in, then return here.";return}
 status.textContent="Loading exhibits from BP23…";results.textContent="";
 try{
  const response=await fetch(PLAYER_API+"/api/player/command",{method:"POST",headers:{"Content-Type":"application/json","Accept":"application/json","Authorization":"Bearer "+playerCredential},body:JSON.stringify({command_text:"evidence list"})});
  const data=await response.json();
  if(!response.ok||!data.ok)throw new Error(data.message||"Evidence register unavailable.");
  status.textContent="Loaded · Source command: evidence list · Retrieved "+new Date().toISOString()+" UTC.";renderPagedText(results,status,data.message||"No exhibit records returned.");
 }catch(error){status.textContent=error.message||"Evidence register could not be loaded.";renderPagedText(results,status,"No data was changed. Check your player session and try again.");if(error&&/401|session|sign in/i.test(error.message||""))playerCredential=null}
}
function forensicsPage(){
 return pageHead("BP24 · FORENSICS WORKSPACE","Forensic examination register","Load examination and report status from the existing BP24 game service. This screen is read-only.","RENDER PLAYER API")+
 '<div class="record-search-controls"><button class="primary-btn" id="forensics-refresh" type="button">Load examinations</button></div>'+
 '<div id="forensics-status" class="record-search-status" role="status">Sign in through the player console, then load forensic examinations.</div>'+
 '<pre tabindex="0" id="forensics-results" class="terminal-output" aria-live="polite"></pre><div id="forensics-results-pagination" class="result-pagination" aria-live="polite" aria-label="Forensic result pages"></div>'+
 note("Connected capability","Uses the existing forensics list command. Requesting examinations and recording findings remain in the game command interface.")+
 note("Session","Sign in through Player console first. The session credential is held in page memory.");
}
async function loadForensics(){
 const status=$("forensics-status"),results=$("forensics-results");
 if(!playerCredential){status.textContent="Sign in through the player console first.";results.textContent="Open Player console, sign in, then return here.";return}
 status.textContent="Loading forensic examinations from BP24…";results.textContent="";
 try{
  const response=await fetch(PLAYER_API+"/api/player/command",{method:"POST",headers:{"Content-Type":"application/json","Accept":"application/json","Authorization":"Bearer "+playerCredential},body:JSON.stringify({command_text:"forensics list"})});
  const data=await response.json();
  if(!response.ok||!data.ok)throw new Error(data.message||"Forensic register unavailable.");
  status.textContent="Loaded · Source command: forensics list · Retrieved "+new Date().toISOString()+" UTC.";renderPagedText(results,status,data.message||"No examinations returned.");
 }catch(error){status.textContent=error.message||"Forensic register could not be loaded.";renderPagedText(results,status,"No data was changed. Check your player session and try again.");if(error&&/401|session|sign in/i.test(error.message||""))playerCredential=null}
}
function investigationsPage(){
 return pageHead("BP16 · INVESTIGATION WORKSPACE","Investigation register","View investigations returned by the existing player investigation service. This is a read-only list; creating or progressing investigations remains under player command control.","RENDER PLAYER API")+
 '<div class="record-search-controls"><button class="primary-btn" id="investigation-refresh" type="button">Load investigations</button></div>'+
 '<div id="investigation-status" class="record-search-status" role="status">Sign in through the player console, then load the investigation register.</div>'+
 '<pre tabindex="0" id="investigation-results" class="terminal-output" aria-live="polite"></pre><div id="investigation-results-pagination" class="result-pagination" aria-live="polite" aria-label="Investigation result pages"></div>'+
 note("Connected capability","This screen sends the existing `investigation list` command to the game runtime. It does not create sample investigations or maintain a separate browser register.")+
 note("Session","The player session credential stays in page memory. Sign in again after refreshing the site.");
}
async function loadInvestigations(){
 const status=$("investigation-status"),results=$("investigation-results");
 if(!playerCredential){status.textContent="Sign in through the player console first.";results.textContent="Open Player console, sign in, then return here.";return}
 status.textContent="Loading investigations from the existing BP16 service…";results.textContent="";
 try{
  const response=await fetch(PLAYER_API+"/api/player/command",{
   method:"POST",headers:{"Content-Type":"application/json","Accept":"application/json","Authorization":"Bearer "+playerCredential},
   body:JSON.stringify({command_text:"investigation list"})
  });
  const data=await response.json();
  if(!response.ok||!data.ok)throw new Error(data.message||"Investigation register unavailable.");
  status.textContent="Loaded · Source command: investigation list · Retrieved "+new Date().toISOString()+" UTC.";
  renderPagedText(results,status,data.message||"No investigation records returned.");
 }catch(error){
  status.textContent=error.message||"The investigation register could not be loaded.";
  renderPagedText(results,status,"No data was changed. Check your player session and try again.");
  if(error&&/401|session|sign in/i.test(error.message||""))playerCredential=null;
 }
}

function playerCommandData(command){
 return fetch(PLAYER_API+"/api/player/command",{method:"POST",headers:{"Content-Type":"application/json","Accept":"application/json","Authorization":"Bearer "+playerCredential},body:JSON.stringify({command_text:command})}).then(async response=>{const data=await response.json();if(!response.ok||!data.ok){const error=new Error(data.message||"Player record unavailable.");error.status=response.status;throw error}return data.message||""});
}
function playerField(text,labels){
 const match=String(text||"").match(new RegExp("^(?:"+labels.join("|")+")\s*:\s*(.+)$","im"));
 return match?match[1].trim():"";
}
function identifyPlayer(profile,career,player){
 const combined=String(profile||"")+"\n"+String(career||"");
 const status=playerField(combined,["Personnel status","Service status","Employment status","Appointment status","Career status","Recruitment status","Service state","Personnel state","Career state"])||playerField(combined,["Status"]);
 const rank=playerField(combined,["Substantive rank","Current rank","Rank"]);
 const position=playerField(combined,["Position","Appointment","Post"]);
 const division=playerField(combined,["Division","Unit","Posting"]);
 const serviceNumber=playerField(combined,["Service number","Personnel number","Officer number"]);
 const careerStage=playerField(profile,["Career"]).toLowerCase().split("/")[0].trim();
 const evidence=(status+" "+rank).toLowerCase();
 let kind="unconfirmed",label="Personnel status not confirmed";
 const careerText=String(career||"");
 if(careerStage==="recruit"||/\b(recruit|cadet|trainee)\b/.test(evidence)||/Intake:\s*accepted/i.test(careerText)||/Career:\s*recruit/i.test(careerText)){kind="recruit";label="Police recruit"}
 else if(/chief/.test(rank.toLowerCase())){kind="chief";label="Police Chief"}
 else if(careerStage==="serving"||(/\b(serving|appointed|active|employed)\b/.test(status.toLowerCase())&&rank)){kind="officer";label="Serving police officer"}
 else if(careerStage==="not_started"&&/No recruit intake or police career has been recorded/i.test(careerText)){kind="applicant";label="Eligible to apply · no personnel record"}
 else if(/Intake:\s*pending/i.test(careerText)){kind="applicant-pending";label="Recruit application pending review"}
 else if(/Intake:\s*rejected/i.test(careerText)){kind="applicant-rejected";label="Recruit application not accepted"}
 return {kind,label,player:player||"Player",status:status||"Not returned",rank:rank||"Not returned",position:position||"Not returned",division:division||"Not returned",serviceNumber:serviceNumber||"Not returned",profile:profile||"No profile text returned",career:career||"No career text returned"};
}
async function loadPlayerIdentity(){
 S.playerIdentity={kind:"checking",label:"Checking personnel record",player:S.playerIdentity?.player||"Player"};render();
 try{
  const [profile,career]=await Promise.all([playerCommandData("profile"),playerCommandData("career")]);
  S.playerIdentity=identifyPlayer(profile,career,S.playerIdentity?.player||"Player");
  if(["applicant","applicant-pending","applicant-rejected"].includes(S.playerIdentity.kind)){
   try{
    const applicationResponse=await fetch(PLAYER_API+"/api/player/recruit-application",{headers:{"Accept":"application/json","Authorization":"Bearer "+playerCredential}});
    if(applicationResponse.ok){
     const applicationData=await applicationResponse.json();
     if(applicationData.ok&&applicationData.application){
      const application=applicationData.application;
      if(application.status==="accepted"){
       S.playerIdentity={...S.playerIdentity,kind:"recruit",label:"Police recruit",application,serviceNumber:application.service_number||S.playerIdentity.serviceNumber};
      }else if(application.status==="rejected"){
       S.playerIdentity={...S.playerIdentity,kind:"applicant-rejected",label:"Recruit application not accepted",application};
      }else{
       S.playerIdentity={...S.playerIdentity,kind:"applicant-pending",label:"Application pending review",application};
      }
     }
    }
   }catch(_applicationReadError){}
  }
 }catch(error){
  S.playerIdentity={kind:"unconfirmed",label:"Personnel status not confirmed",player:S.playerIdentity?.player||"Player",status:"The personnel record could not be verified.",rank:"Not confirmed",position:"Not confirmed",division:"Not confirmed",serviceNumber:"Not confirmed",profile:error.message,career:"No career record was returned."};
  if(error.status===401){playerCredential=null;S.playerIdentity.label="Session expired — sign in again";}
 }
 render();
}

function recruitApplicationPanel(p){
 const roles=["Patrol Officer","Detective","Traffic Officer","Community Policing","Crime Scene Investigator","Dispatch","Cybercrime","Specialist Units"];
 const closed=new Date().getUTCMonth()!==0;
 const area=(label,name,hint,rows=3,required=true)=>'<label>'+label+'<textarea name="'+name+'" rows="'+rows+'" placeholder="'+hint+'" '+(required?'required':'')+'></textarea></label>';
 return '<section class="recruit-application-shell"><div class="recruit-application-hero"><div><div class="eyebrow">SALTWATER POLICE · RECRUITMENT</div><h2>Your application starts here.</h2><p>Complete your details, paste your CV and complete the initial candidate assessment. Everything is saved together in your Police Personnel File.</p></div><div class="recruit-open-window"><span>RECRUITMENT WINDOW</span><b>'+(closed?'CLOSED':'OPEN')+'</b><small>'+(closed?'Reopens January 1':'Closes January 31')+'</small></div></div>'+
 '<div class="recruit-steps"><span class="active">01 <b>Application</b></span><i></i><span>02 <b>Assessment</b></span><i></i><span>03 <b>Submit</b></span></div>'+
 (closed?'<div class="recruit-closed-note"><b>Applications are closed.</b><span>Recruit applications are accepted during January only. Submission opens again on January 1.</span></div>':'')+
 '<form id="recruit-application-form" class="recruit-form">'+
 '<section class="recruit-form-section"><div class="recruit-section-head"><span>01</span><div><h3>Applicant information</h3><p>Use your legal name and current US contact details. Your date of birth is verified on submission.</p></div></div><div class="recruit-form-grid">'+
 '<label>First / given name<input name="given_name" required autocomplete="given-name"></label><label>Middle name (optional)<input name="middle_name" autocomplete="additional-name"></label><label>Last / family name<input name="family_name" required autocomplete="family-name"></label><label>Date of birth<input name="date_of_birth" type="date" required max="'+new Date().toISOString().slice(0,10)+'"><small>Applicants must be 35 or younger.</small></label><label>Email<input name="email" type="email" required autocomplete="email"></label><label>Phone<input name="phone" type="tel" required autocomplete="tel"></label><label class="span-2">Street address<input name="address_line_1" required autocomplete="address-line1"></label><label class="span-2">Apartment / unit (optional)<input name="address_line_2" autocomplete="address-line2"></label><label>City<input name="city" required autocomplete="address-level2"></label><label>State<input name="state" required autocomplete="address-level1"></label><label>ZIP code<input name="postal_code" required autocomplete="postal-code"></label></div></section>'+
 '<section class="recruit-form-section"><div class="recruit-section-head"><span>02</span><div><h3>Education and experience</h3><p>List qualifications, employment and relevant experience.</p></div></div>'+area("Education and qualifications","education","Schools, qualifications, dates and relevant study…",3)+area("Employment and volunteer experience","employment_history","Employers, roles, dates and responsibilities…",4)+'<div class="recruit-form-grid">'+area("Certifications (optional)","certifications","Relevant certificates, licences and training…",3,false)+area("Professional references (optional)","references","Names, relationship and contact details…",3,false)+'</div></section>'+
 '<section class="recruit-form-section"><div class="recruit-section-head"><span>03</span><div><h3>CV</h3><p>Paste your CV, extract common details and review the fields before submitting.</p></div></div><label>Paste CV<textarea id="recruit-cv-text" name="cv_text" rows="8" maxlength="14000" placeholder="Paste your CV text here…"></textarea></label><div class="recruit-cv-actions"><button type="button" class="quiet-btn" id="recruit-cv-extract">Extract CV details</button><span id="recruit-cv-extract-status">The original CV text will be retained in your Personnel File.</span></div></section>'+
 '<section class="recruit-form-section"><div class="recruit-section-head"><span>04</span><div><h3>Initial candidate assessment</h3><p>Job-related self-reflection—not a psychological diagnosis or automatic hiring score.</p></div></div>'+area("Why do you want to serve?","motivation","What attracts you to public service and police work?",3)+
 '<div class="recruit-form-grid">'+area("Communication approach","communication_style","How do you communicate with upset or worried people?",3)+area("Teamwork","teamwork","How do you contribute to a team and handle disagreement?",3)+area("Learning preferences","learning_style","How do you learn and retain new procedures?",3)+area("Response to feedback","response_to_feedback","How do you respond to correction or constructive feedback?",3)+'</div>'+
 area("Responsibility example","responsibility_example","Describe a time you took responsibility for a difficult decision or mistake.",3)+
 '<div class="recruit-role-block"><h4>Police roles that interest you</h4><p>Preferences only; this does not assign a role.</p><div class="recruit-role-grid">'+roles.map(r=>'<label class="recruit-role-option"><input type="checkbox" name="role_interests" value="'+r+'"><span>'+r+'</span></label>').join("")+'</div></div>'+
 area("Situational judgement","judgement_scenario","You arrive at a heated public disagreement. Both parties want to speak and a crowd is gathering, but there is no immediate sign of violence. What would you do first, and why?",4)+
 area("Ethical decision-making","ethics_scenario","A colleague asks you to omit a relevant detail from a report to protect the team. How would you respond?",4)+
 area("Written communication sample","written_communication","Write a concise, factual account of an event you observed. Separate what you saw from what someone told you.",4)+
 '</section><section class="recruit-form-section recruit-declaration-section"><div class="recruit-section-head"><span>05</span><div><h3>Declaration and submission</h3><p>Check your details carefully before submitting.</p></div></div><label class="recruit-declaration"><input type="checkbox" name="declaration_confirmed" required><span>I confirm the information is accurate to the best of my knowledge. I understand that submission is not an appointment and that assessment answers support structured human review.</span></label><div class="recruit-submit-bar"><div><b>Decision deadline: 24 hours</b><small>Your application is timestamped with a 24-hour review deadline.</small></div><button class="primary-btn" type="submit" '+(closed?'disabled':'')+'>Submit application →</button></div><div id="recruit-application-status" class="record-search-status" role="status" aria-live="polite">Your application has not been submitted.</div></section></form></section>';
}
function extractRecruitCv(){
 const cv=$("recruit-cv-text"),status=$("recruit-cv-extract-status");
 if(!cv||!cv.value.trim()){if(status)status.textContent="Paste your CV first.";return}
 const text=cv.value,email=text.match(/[A-Z0-9._%+-]+@[A-Z0-9.-]+\.[A-Z]{2,}/i),phone=text.match(/(?:\+?1[ .-]?)?(?:\(?\d{3}\)?[ .-]?)\d{3}[ .-]?\d{4}/);
 const set=(name,value)=>{const el=document.querySelector('[name="'+name+'"]');if(el&&value&&!el.value.trim())el.value=value};
 set("email",email?.[0]||"");set("phone",phone?.[0]||"");
 const section=labels=>{const re=new RegExp("(?:^|\\n)\s*(?:"+labels+")[^\\n]*\\n([\s\\S]*?)(?=\\n\s*[A-Z][A-Za-z /&-]{2,35}\s*\\n|$)","i");const m=text.match(re);return m?m[1].trim():""};
 set("education",section("education|qualifications|academic background"));set("employment_history",section("employment|professional experience|work experience|experience"));set("certifications",section("certifications|licenses|licences|training"));
 if(status)status.textContent="Common details extracted where recognised. Review and correct them; your original CV remains in the file.";
}

function playerHomePage(){
 if(!playerCredential)return pageHead("SALTWATER · PLAYER ENTRY","Sign in required","Your personnel dashboard is available after an authenticated player session.","NO ACTIVE SESSION")+'<section class="panel"><h2>Player session required</h2><p>Sign in first. Saltwater will then read your profile and career records and select the appropriate interface.</p><button type="button" class="primary-btn" data-go="console">Open player sign-in</button></section>';
 const p=S.playerIdentity||{kind:"checking",label:"Checking personnel record",player:"Player"};
 const fields=[["PERSONNEL STATUS",p.status||"Checking…"],["SUBSTANTIVE RANK",p.rank||"Checking…"],["POSITION",p.position||"—"],["DIVISION / UNIT",p.division||"—"],["SERVICE NUMBER",p.serviceNumber||"—"]];
 let actions=[];
 if(p.kind==="recruit")actions=[["academy-school~recruit","Recruit School","Your entry training, learning and assessment workspace."],["people","Recruit profile","Your personnel and career record."],["console","Player command console","Use the existing authorised game commands."]];
 else if(p.kind==="officer")actions=[["operations","Operational desk","Dispatch, current operational status and field work."],["cases","Cases and investigations","Your authorised investigative workspace."],["people","Personnel and career","Your profile, career, training and HR records."],["console","Player command console","Use the existing authorised game commands."]];
 else if(p.kind==="chief")actions=[["department","Chief and department","Department governance and chief succession records."],["operations","Operational desk","Dispatch and operational status."],["people","Personnel and career","Your own personnel and career record."],["console","Player command console","Use the existing authorised game commands."]];
 return pageHead("SALTWATER · PLAYER ENTRY","Your police workstation","Your interface is selected from your authenticated personnel record. Rank, appointment and permissions remain controlled by the owning services.",p.kind==="checking"?"VERIFYING PERSONNEL":p.kind==="unconfirmed"?"IDENTITY NOT CONFIRMED":p.label.toUpperCase())+
 '<section class="division-summary"><div><span class="eyebrow">AUTHENTICATED PLAYER</span><h2>'+esc(p.player||"Player")+'</h2><p>'+esc(p.label||"Checking personnel status")+'. '+(p.kind==="recruit"?"Recruit School is your starting workspace.":p.kind==="officer"?"Your serving-officer workspace is ready.":p.kind==="chief"?"Your command workspace is ready.":"Saltwater will not guess your rank or grant a role while personnel status is unverified.")+'</p></div><button type="button" class="quiet-btn" id="player-signout-button">Sign out</button></section>'+
 '<div class="metric-grid">'+fields.map(x=>metric(x[0],x[1],"Authoritative player record")).join("")+'</div>'+
 (p.kind==="checking"?'<section class="panel"><h2>Verifying personnel status</h2><p>Reading your profile and career records from the authenticated Saltwater runtime. No role is assigned by this screen.</p></section>':"")+
 (p.kind==="applicant"?recruitApplicationPanel(p):"")+(p.kind==="applicant-pending"?'<section class="panel"><div class="eyebrow">RECRUITMENT · APPLICATION RECEIVED</div><h2>Application pending review</h2><p>Your application and initial assessment are saved in your Police Personnel File. You are not yet an appointed recruit.</p>'+(p.application?'<div class="data-list"><div class="data-row"><span>Submitted</span><b>'+esc(p.application.submitted_at||"Recorded")+'</b></div><div class="data-row"><span>Decision deadline</span><b>'+esc(p.application.decision_due_at||"Within 24 hours")+'</b></div><div class="data-row"><span>Academy stage</span><b>'+esc(({awaiting_hr:"Registrar review",awaiting_hr_follow_up:"Registrar re-review pending",awaiting_academy_head:"With Academy Commandant",accepted:"Accepted · appointment processing",rejected:"Not accepted"})[p.application.academy_workflow_status]||"Awaiting review")+'</b></div>'+(p.application.hr_recommendation?'<div class="data-row"><span>Registrar recommendation</span><b>'+esc(p.application.hr_recommendation.outcome||"Recorded")+'</b></div><div class="data-row"><span>Registrar note</span><b>'+esc(p.application.hr_recommendation.rationale||"No additional note")+'</b></div>':"")+(p.application.head_decision?'<div class="data-row"><span>Commandant decision</span><b>'+esc(p.application.head_decision.outcome||"Recorded")+'</b></div><div class="data-row"><span>Decision reason</span><b>'+esc(p.application.head_decision.rationale||"No reason recorded")+'</b></div>':"")+'<div class="data-row"><span>Role interests</span><b>'+esc((p.application.role_interests||[]).join(", "))+'</b></div></div>':"")+'<pre class="terminal-output">'+esc(p.career||"")+'</pre></section>':"")+
 (p.kind==="applicant-rejected"?'<section class="panel"><div class="eyebrow">RECRUITMENT · APPLICATION OUTCOME</div><h2>Application not accepted</h2><p>The Academy Commandant has recorded the final decision.</p>'+(p.application&&p.application.head_decision?'<div class="data-list"><div class="data-row"><span>Decision reason</span><b>'+esc(p.application.head_decision.rationale||"No reason recorded")+'</b></div><div class="data-row"><span>Decision recorded</span><b>'+esc(p.application.head_recorded_at||"Recorded")+'</b></div></div>':"")+'<pre class="terminal-output">'+esc(p.career||"")+'</pre></section>':"")+
 (actions.length?'<div class="section-title-row"><div><div class="eyebrow">YOUR WORKSPACES</div><h2>'+(p.kind==="recruit"?"Recruit training and progression":p.kind==="chief"?"Command and operational workspaces":"Serving officer workspaces")+'</h2></div><span class="muted">Access remains permission-controlled</span></div><div class="feature-grid">'+actions.map(x=>'<button class="feature-card" data-go="'+x[0]+'"><span class="feature-overline">PERSONNEL WORKSPACE</span><b>'+x[1]+'</b><small>'+x[2]+'</small><span class="feature-link">Open workspace ↗</span></button>').join("")+'</div>':"")+
 (p.kind==="unconfirmed"?'<section class="panel"><h2>Personnel verification required</h2><p>The profile/career response did not contain a clear recruit or serving appointment status. Your account remains signed in, but Saltwater has not guessed your personnel category. Use the command console to inspect the returned records or resolve the missing personnel data.</p><pre class="terminal-output">'+esc((p.profile||"")+"\\n\\n"+(p.career||""))+'</pre><button type="button" class="primary-btn" data-go="console">Open player command console</button></section>':"")+
 note("Personnel authority","This screen only presents the status returned by BP06/BP07. It cannot create an appointment, graduate a recruit, change rank, or grant permissions. If the record is incomplete or ambiguous, access is not widened.")+
 note("Session","Your short-lived session credential remains in page memory. Refreshing the website requires you to sign in again.");
}
function loginPage(){
 return '<main class="login-stage"><section class="login-card" aria-labelledby="login-title">'+
  '<div class="login-brand"><span class="login-crest">SW</span><div><b>SALTWATER</b><small>POLICE SIMULATION</small></div></div>'+
  '<div class="login-rule"></div><div class="login-eyebrow">PRIVATE PLAYER ACCESS</div>'+
  '<h1 id="login-title">Welcome back.</h1><p class="login-intro">Sign in to continue to your Saltwater game.</p>'+
  '<form id="player-signin-form" class="login-form">'+
   '<label for="player-access-key">Player access key</label>'+
   '<div class="access-key-control"><input id="player-access-key" type="password" minlength="13" maxlength="256" autocomplete="current-password" placeholder="Enter your access key" required autofocus><button type="button" id="toggle-player-access-key" class="access-key-toggle" aria-controls="player-access-key" aria-pressed="false">Show</button></div>'+
   '<button class="login-submit" type="submit">Sign in <span aria-hidden="true">→</span></button>'+
   '<div id="player-signin-status" class="login-status" role="status" aria-live="polite">Use your private player access key to enter.</div>'+
  '</form><div class="login-foot"><span class="login-lock" aria-hidden="true">▣</span><span>Private session · Encrypted connection · Single player</span></div>'+
 '</section><div class="login-copyright">SALTWATER <span>·</span> FICTIONAL CITY-STATE</div></main>';
}
function consolePage(){
 if(!playerCredential)return loginPage();
 return pageHead("BP40 · PLAYER INTERFACE","Player command console",playerCredential?"Your authenticated session is active. Send commands to the Saltwater game runtime.":"Sign in with your private player access key, then send commands to the existing Saltwater game runtime.","RENDER PLAYER API")+
 (!playerCredential?note("Single-player sign-in","Enter the private access key you configured in Render. The key is sent only to the player API over HTTPS; the returned short-lived session credential stays in this page's memory and is not saved in browser storage. Refreshing the page requires signing in again.")+
 '<form id="player-signin-form" class="record-search-form"><label for="player-access-key">Player access key</label><div class="record-search-controls"><input id="player-access-key" type="password" minlength="13" maxlength="256" autocomplete="current-password" placeholder="Enter your private access key" required><button class="primary-btn" type="submit">Sign in</button></div><div id="player-signin-status" class="record-search-status" role="status">Not signed in.</div></form>':"")+
 '<div class="metric-grid">'+metric("PKG-005 runtime","EXISTING","Authenticated game command runtime")+metric("PKG-006 adapter","EXISTING","Trusted host adapter")+metric("HTTP host","RENDER","Standalone player API")+metric("Session","IN MEMORY","Short-lived bearer credential")+'</div>'+
 '<div class="terminal"><div class="terminal-top"><span><i></i> saltwater://player/command</span><b>AUTHENTICATED GAME SESSION</b><button type="button" id="player-signout-button" class="terminal-signout" '+(playerCredential?"":"disabled")+' >Sign out</button></div><div class="terminal-content"><pre tabindex="0" id="player-command-output" class="terminal-output" role="status" aria-live="polite">saltwater &gt; session\n'+(playerCredential?"Player session active. Type help to begin.":"Sign in above to start your player session.")+'\nLocal screen navigation remains available.</pre><div id="player-command-output-pagination" class="result-pagination" aria-live="polite" aria-label="Command output pages"></div><form id="player-command-form" class="terminal-input"><label for="player-command-input">saltwater &gt;</label><input id="player-command-input" maxlength="256" autocomplete="off" placeholder="help, status, profile, recruit, dispatch…" aria-label="Player command"><button type="submit">Run</button></form></div></div>'+
 '<div class="two-col">'+panel("Local navigation","These open existing website screens without changing game state",list([["home · map · records","Open the corresponding screen"],["academy · property · businesses","Open existing specialist screens"],["workspace BP01–BP44","Open a blueprint overview"],["back","Return to the previous browser page"]]))+
 panel("Supported backend commands","The existing command parser and PKG-005 authorization remain authoritative",list([["help · status · profile · career","Read player and runtime state"],["recruit · start · pause · resume · quit","Existing lifecycle and recruitment commands"],["dispatch · investigation · evidence","Existing domain commands; runtime permissions apply"],["find · inspect","Existing property and record lookups"],["workspace · workspaces · where","Player workspace navigation"]]))+'</div>';
}
async function approveBp02GameworldAccessPoints(){
 if(!playerCredential)throw new Error("Player session unavailable.");
 const response=await fetch(PLAYER_API+"/api/player/access-points/approve",{
  method:"POST",headers:{"Accept":"application/json","Authorization":"Bearer "+playerCredential}
 });
 const data=await response.json().catch(()=>({}));
 if(!response.ok||!data.ok)throw new Error(data.detail||data.message||"BP02 access-point approval is unavailable.");
 const summary="BP02 access points · "+data.reviewed+" reviewed · "+data.auto_mapped+" road-mapped · "+data.npc_exceptions+" sent to NPC exception review.";
 const output=$("player-command-output");
 if(output)output.textContent+="\\n"+summary;
 return summary;
}
async function signInPlayer(event){
 if(event)event.preventDefault();
 const field=$("player-access-key"),status=$("player-signin-status"),output=$("player-command-output");
 if(!field||!status)return;
 const key=field.value;
 const button=$("player-signin-form").querySelector("button");
 field.disabled=true;if(button)button.disabled=true;
 status.textContent="Signing in to the Saltwater player API…";
 try{
  let response;
  try{
   response=await fetch(PLAYER_API+"/api/player/bootstrap",{
    method:"POST",headers:{"Content-Type":"application/json","Accept":"application/json"},
    body:JSON.stringify({access_key:key})
   });
  }catch(networkError){
   throw new Error("Could not reach the player API. Check your connection and try again.");
  }
  const data=await response.json().catch(()=>({}));
  if(!response.ok||!data.ok||!data.credential){
   const detail=data.detail||data.message||"The API returned an unexpected response.";
   const detailText=Array.isArray(detail)
    ?detail.map(item=>{
      if(item&&typeof item==="object"){
       const location=Array.isArray(item.loc)?item.loc.join("."):"";
       const message=typeof item.msg==="string"?item.msg:JSON.stringify(item);
       return (location?location+": ":"")+message;
      }
      return String(item);
     }).join("; ")
    :typeof detail==="string"?detail:JSON.stringify(detail);
   throw new Error("Sign-in rejected (HTTP "+response.status+"): "+detailText);
  }
  playerCredential=data.credential;
  const signout=$("player-signout-button");if(signout)signout.disabled=false;
  field.value="";
  status.textContent="Signed in as "+(data.player||"player")+". Session expires "+data.expires_at+".";
  if(output)output.textContent="saltwater > session\n"+(data.player||"Player")+" · session active.\nVerifying personnel record…";
  S.playerIdentity={kind:"checking",label:"Checking personnel record",player:data.player||"Player"};
  resumePlayerAtSavedPoint();
  await loadPlayerIdentity();
  try{
   const bp10Summary=await approveBp02GameworldAccessPoints();
   status.textContent+=" · "+bp10Summary;
  }catch(bp10Error){
   status.textContent+=" · BP02 access-point review will retry at the next sign-in.";
   if(output)output.textContent+="\\nBP02 approval pending: "+(bp10Error&&bp10Error.message?bp10Error.message:"review unavailable");
  }
 }catch(error){
  playerCredential=null;
  const signout=$("player-signout-button");if(signout)signout.disabled=true;
  status.textContent=error&&error.message?error.message:"Player sign-in could not be completed.";
 }finally{
  field.disabled=false;if(button)button.disabled=false;
 }
}
async function signOutPlayer(){
 const button=$("player-signout-button"),status=$("player-signin-status"),output=$("player-command-output");
 if(!playerCredential||!button)return;
 savePlayerResumePoint();
 button.disabled=true;
 let response;
 try{
  response=await fetch(PLAYER_API+"/api/player/logout",{
   method:"POST",headers:{"Accept":"application/json","Authorization":"Bearer "+playerCredential}
  });
  const data=await response.json();
  if(!response.ok||!data.ok)throw new Error("Sign-out could not be confirmed.");
  playerCredential=null;
  S.playerIdentity=null;
  if(status)status.textContent="Signed out. The server session has been revoked.";
  if(output)output.textContent="saltwater > session\nSigned out. Sign in again to continue.";
  go("console");
 }catch(error){
  if(response&&response.status===401){playerCredential=null;S.playerIdentity=null;go("console");}
  if(status)status.textContent="Sign-out could not be confirmed. The session may remain active until expiry.";
  if(output)output.textContent="saltwater > session\nSign-out could not be confirmed.";
 }finally{
  button.disabled=!playerCredential;
 }
}
function requiresGameplayConfirmation(raw){
 const parts=raw.trim().split(/\s+/),token=(parts[0]||"").toLowerCase(),action=(parts[1]||"").toLowerCase();
 const readOnly={
  dispatch:[],investigation:["list","show"],interview:["list","show"],
  surveillance:["list","show","coverage"],intelligence:["list","show"],
  scene:["list","show"],evidence:["list","show"],forensics:["list","show"],
  arrest:["list","show"],custody:["list","show"],legal:["list","show"],
  court:["list","show"],corrections:["list","show"],
  governance:["list","show","status"],standards:["list","show","status"],
  academy:["","overview","schools","school","curriculum","courses","course","eligibility","cadres","staff","timetable","pathway","mandatory","practicals","calendar","obligations","transcript","notifications"],
  training:["list","show"],hr:["list","leave-show","attendance-show","payroll-check"],
  finance:["list","budget-show","commit-show","journal-show"],chief:["","status","selection"],
  profile:[],career:[],status:[],help:[],home:[],workspaces:[],where:[],back:[],workspace:[]
 };
 if(token==="start"||token==="pause"||token==="resume"||token==="quit"||token==="recruit")return true;
 if(token==="workspace")return false;
 if(!(token in readOnly))return false;
 if(readOnly[token].length===0)return parts.length>1;
 return !readOnly[token].includes(action);
}
async function runConsoleNavigation(event){
 if(event)event.preventDefault();
 const field=$("player-command-input"),output=$("player-command-output");
 if(!field||!output)return;
 const raw=field.value.trim(),parts=raw.split(/\s+/),command=(parts[0]||"").toLowerCase(),arg=(parts[1]||"").toUpperCase();
 const routes={home:"home",map:"map",records:"records",property:"property",businesses:"businesses",organisations:"organisations",academy:"academy",training:"academy",tests:"tests",console:"console",operations:"operations",cases:"cases",people:"people","evidence-scenes":"evidence-scenes",department:"department","legal-custody":"legal-custody","resources-finance":"resources-finance","reports-notifications":"reports-notifications","system-status":"system-status"};
 let target="";
 if(!raw){output.textContent="Enter a command.";return}
 if(command==="back"&&parts.length===1){history.back();return}
 if(command==="workspace"&&parts.length===2){
  if(byId[arg])target=arg;
  else if(routes[(parts[1]||"").toLowerCase()])target=routes[(parts[1]||"").toLowerCase()];
 }
 else if(parts.length===1&&routes[command])target=routes[command];
 else if(parts.length===1&&/^bp\d{2}$/.test(command)&&byId[command.toUpperCase()])target=command.toUpperCase();
 if(target){go(target);return}
 if(requiresGameplayConfirmation(raw)&&!window.confirm("Send this command to the game runtime?\n\n"+raw+"\n\nIt may change simulation records or runtime state.")){output.textContent="saltwater > "+raw+"\nCancelled. No game command was sent.";return}
 field.disabled=true;
 const form=$("player-command-form");
 if(form){const button=form.querySelector("button");if(button)button.disabled=true}
 output.textContent="saltwater > "+raw+"\nSending one command to the trusted server…";
 try{
  if(!playerCredential)throw new Error("Sign in above before sending game commands.");
  const response=await fetch(PLAYER_API+"/api/player/command",{
   method:"POST",headers:{"Content-Type":"application/json","Accept":"application/json","Authorization":"Bearer "+playerCredential},
   body:JSON.stringify({command_text:raw})
  });
  const data=await response.json();
  renderPagedText(output,null,"saltwater > "+raw+"\nSource command: "+raw+" | Retrieved "+new Date().toISOString()+" UTC\n"+(data.message||"Command unavailable."));
  if(!response.ok){output.textContent+="\nRequest status: "+response.status;if(response.status===401){playerCredential=null;const signout=$("player-signout-button");if(signout)signout.disabled=true;go("console");}}
 }catch(error){
  renderPagedText(output,null,"saltwater > "+raw+"\n"+(error.message||"Player API unavailable. No game command was executed."));
 }finally{
  field.disabled=false;field.value="";field.focus();
  if(form){const button=form.querySelector("button");if(button)button.disabled=false}
 }
}

function testsPage(){
 return pageHead("BP43 · TESTING AND QUALITY ASSURANCE","Acceptance & evidence","The current BP01–BP44 criterion/evidence roll-up. Percentages count only evidence mapped to original division criteria, not code volume or screen coverage.","SNAPSHOT · 1 DEC 2026 · 44 DIVISIONS")+
 '<div class="metric-grid">'+metric("Active divisions","44","BP01–BP44")+metric("Source IDs mapped","228 / 228","52-source to 44-target crosswalk")+metric("Criteria passed","123","BP02, BP04 and BP05")+metric("Partial criteria","3","BP05")+'</div>'+
 '<div class="evidence-callout"><b>Do not calculate one overall project percentage.</b><span>232 explicit criteria are inventoried across BP01–BP05: 123 passed, 3 partial, 0 failed and 106 unverified/blocked. BP01 and BP03 still require criterion-to-evidence reconciliation. BP06–BP44 need full original-catalogue mapping; former BP01–BP15 tests are supporting evidence only.</span></div>'+
 '<div class="table-scroll"><table class="evidence-table"><thead><tr><th>Division</th><th>Verified position</th><th>Evidence / qualification</th></tr></thead><tbody>'+BP.map(b=>'<tr><td><b>'+b[0]+'</b><small>'+esc(b[1])+'</small></td><td>'+tag(b[4])+'</td><td>'+esc(b[5])+'</td></tr>').join("")+'</tbody></table></div>'+
 '<div class="two-col">'+panel("44-division acceptance model","Original division-owned acceptance catalogues",list([["Active divisions","BP01–BP44"],["Source requirements","168"],["Source tests","60"],["Source IDs mapped","228/228"],["Division criteria","Each BP retains its own catalogue"],["Evidence rule","Pass only exact mapped assertions"]]))+
 panel("Current criterion snapshot","44-division dashboard",list([["BP02","37/37 verified"],["BP04","48/48 verified"],["BP05","38/49 verified; 3 partial"],["BP01 / BP03","Criterion evidence reconciliation pending"],["BP06–BP44","Original acceptance mapping in progress"],["Production Neon","No writes authorised"]]))+'</div>'+
 note("Interpretation","A consolidated test from the former BP01–BP15 plan is supporting evidence only. It does not discharge a full original BP acceptance catalogue. A green workflow proves only the assertions it actually ran.");
}
function bp41InboxPage(){
 const view=S.bp41View||"inbox";
 const folders=[["inbox","Inbox","▣"],["sent","Sent","↗"],["drafts","Drafts","▤"],["notifications","Notifications","◉"],["reports","Reports","▥"],["archive","Archive","⌑"]];
 const labels={inbox:["INBOX","Your department correspondence"],sent:["SENT ITEMS","Messages sent from your desk"],drafts:["DRAFTS","Unsent correspondence"],notifications:["AUTOMATED ALERTS","Updates generated by department activity"],reports:["OFFICIAL REPORTS","Issued operational and management reports"],archive:["ARCHIVE","Filed correspondence and alerts"],compose:["NEW MESSAGE","Compose internal correspondence"]};
 const heading=labels[view]||labels.inbox;
 const folderNav=folders.map(([id,label,icon])=>`<button type="button" class="bp41-folder ${view===id?"active":""}" data-bp41-view="${id}"><span class="bp41-folder-icon">${icon}</span><span>${label}</span><span class="bp41-folder-count">—</span></button>`).join("");
 const empty=view==="notifications"?"No event alerts yet. Completed, supported simulation events will appear here automatically.":view==="reports"?"No issued reports are available in this view yet. Reports will appear here with their period, source coverage and limitations.":view==="sent"?"Messages you send will be listed here, with delivery and acknowledgement status.":view==="drafts"?"Your saved drafts will appear here.":view==="archive"?"Archived correspondence and event alerts will appear here.":"Your inbox is clear. Messages from the Chief, supervisors, detectives and other department personnel will appear here.";
 const compose=view==="compose";
 const reading=compose?`<div class="bp41-reading-head"><span class="bp41-section-kicker">NEW CORRESPONDENCE</span><h2>Compose message</h2><p>Send internal correspondence to an active member of Saltwater Police.</p></div><form class="bp41-compose-form" id="bp41-compose-form"><label>RECIPIENT<select id="bp41-recipient" required><option value="">Load and select a recipient</option></select></label><div class="bp41-compose-foot"><span id="bp41-directory-status" role="status">Load the active personnel directory.</span><button type="button" class="bp41-filter-button" id="bp41-load-directory">Load recipients</button></div><label>SUBJECT<input id="bp41-subject" type="text" maxlength="200" placeholder="Enter a clear subject" required></label><label>MESSAGE<textarea id="bp41-body" rows="8" maxlength="8000" placeholder="Write your message…" required></textarea></label><div class="bp41-compose-foot"><span>Internal Saltwater Police correspondence</span><button type="button" class="bp41-filter-button" id="bp41-save-draft">Save draft</button><button type="submit" class="bp41-compose-btn">Send message ↗</button></div></form>`:`<div class="bp41-reading-empty"><div class="bp41-envelope-art"><span>✉</span><i></i></div><span class="bp41-section-kicker">MESSAGE PREVIEW</span><h2>Select a message to read</h2><p>Choose an item from your ${view==="inbox"?"inbox":view} to see its full contents, sender details, priority and related department records.</p><div class="bp41-preview-meta"><span>FROM</span><b>—</b><span>RECEIVED</span><b>—</b><span>REFERENCE</span><b>—</b></div></div>`;
 return pageHead("BP41 · NOTIFICATIONS & REPORTING","Messages & correspondence","The internal communications centre for Saltwater Police. Read department messages, monitor operational alerts and access official reports.","BP41 COMMUNICATIONS")+ `
 <section class="bp41-commandbar"><div class="bp41-commandbar-copy"><span class="bp41-live-dot"></span><div><b>DEPARTMENT COMMUNICATIONS</b><small>Internal correspondence · Event alerts · Official reporting</small></div></div><div class="bp41-commandbar-actions"><span class="bp41-connection"><i></i> PLAYER SESSION REQUIRED</span><button class="bp41-compose-btn" type="button" data-bp41-view="compose">＋ Compose message</button></div></section>
 <div class="bp41-overview"><article><span>INBOX</span><b id="bp41-count-inbox">—</b><small>Messages received</small></article><article><span>UNREAD</span><b id="bp41-count-unread">—</b><small>Awaiting your attention</small></article><article><span>PRIORITY</span><b id="bp41-count-priority">—</b><small>Urgent and important</small></article><article><span>REPORTS</span><b id="bp41-count-reports">—</b><small>Issued this period</small></article></div>
 <div class="bp41-mail-layout"><aside class="bp41-mail-sidebar"><div class="bp41-sidebar-heading">MAILBOX</div>${folderNav}<div class="bp41-sidebar-divider"></div><div class="bp41-sidebar-heading">QUICK VIEWS</div><button class="bp41-quick-filter" type="button" data-bp41-view="inbox">All correspondence</button><button class="bp41-quick-filter" type="button" data-bp41-view="notifications">Operational alerts</button><button class="bp41-quick-filter" type="button" data-bp41-view="reports">Report library</button><div class="bp41-mailbox-note"><b>BP41 · SERVICE DESK</b><p>Messages are separate from automatic notifications. Official reports retain their source period and coverage limitations.</p></div></aside>
 <section class="bp41-message-list"><div class="bp41-list-top"><div><span class="bp41-section-kicker">${heading[0]}</span><h2>${heading[1]}</h2></div><button type="button" class="bp41-icon-button" id="bp41-refresh" aria-label="Refresh mailbox" title="Refresh mailbox">↻</button></div><div class="bp41-list-tools"><label class="bp41-search"><span>⌕</span><input id="bp41-search" type="search" placeholder="Search messages, people or subjects"></label><button class="bp41-filter-button" type="button" disabled>Filter⌄</button></div><div class="bp41-list-columns"><span>MESSAGE</span><span>RECEIVED</span></div><div class="bp41-empty-list" id="bp41-message-list"><div class="bp41-empty-icon">✉</div><b>Nothing here yet</b><p>${empty}</p></div><div class="bp41-list-foot"><span>Showing 0 items</span><span>BP41 MESSAGE CENTRE</span></div></section>
 <section class="bp41-reading-pane">${reading}</section></div>
 <div class="bp41-integrity-note"><span>i</span><p><b>Live records only.</b> Inbox, Sent, personnel lookup, message opening and sending use the signed-in player runtime. Notifications are generated from completed simulation events; official reports remain a separate service. No sample messages or fabricated activity are shown.</p></div>`;
}

function render(){
 if(!playerCredential&&S.page!=="console"){S.page="console";if(location.hash!=="#console")history.replaceState(null,"","#console");}
 document.body.classList.toggle("auth-locked",!playerCredential);
 const p=S.page;let out,title="Command desk";
 if(p==="home")out=home();
 else if(p==="map"){title="Master city map";out=mapPage()}
 else if(p==="drive-map"){title="Road Travel Map";out=roadTravelMapPage()}
 else if(p==="records"){title="Search all available records";out=recordsPage()}
 else if(p==="investigations"){title="Investigation register";out=investigationsPage()}
 else if(p==="evidence"){title="Exhibit register";out=evidencePage()}
 else if(p==="forensics"){title="Forensic examinations";out=forensicsPage()}
 else if(p==="operations"){title=PLAYER_WORKSPACE_PANELS["operations"].title;out=playerWorkspacePage("operations")}
 else if(p==="cases"){title=PLAYER_WORKSPACE_PANELS["cases"].title;out=playerWorkspacePage("cases")}
 else if(p==="people"){title=PLAYER_WORKSPACE_PANELS["people"].title;out=playerWorkspacePage("people")}
 else if(p==="evidence-scenes"){title=PLAYER_WORKSPACE_PANELS["evidence-scenes"].title;out=playerWorkspacePage("evidence-scenes")}
 else if(p==="department"){title=PLAYER_WORKSPACE_PANELS["department"].title;out=playerWorkspacePage("department")}
 else if(p==="legal-custody"){title=PLAYER_WORKSPACE_PANELS["legal-custody"].title;out=playerWorkspacePage("legal-custody")}
 else if(p==="resources-finance"){title=PLAYER_WORKSPACE_PANELS["resources-finance"].title;out=playerWorkspacePage("resources-finance")}
 else if(p==="reports-notifications"){title=PLAYER_WORKSPACE_PANELS["reports-notifications"].title+" · Messages";out=bp41InboxPage()}
 else if(p==="system-status"){title=PLAYER_WORKSPACE_PANELS["system-status"].title;out=playerWorkspacePage("system-status")}
 else if(p==="property"){title="Property and premises";out=propertyPage()}
 else if(p==="businesses"){title="Business directory";out=businessPage()}
 else if(p==="organisations"){title="Organisations";out=organisationsPage()}
 else if(p==="training"||p==="academy"){title="Saltwater Police Academy";out=academyPage()}
 else if(p.startsWith("academy-school~")){const id=p.split("~")[1];const school=ACADEMY.schools.find(x=>x.id===id);title=school?school.name:"Academy school";out=academySchoolPage(id)}
 else if(p.startsWith("academy-panel~")){const [,id,kind]=p.split("~");title="Academy · "+kind;out=academyPanelPage(id,kind)}
 else if(p.startsWith("academy-topic~")){const [,id,kind,index]=p.split("~");title="Academy course";out=academyTopicPage(id,kind,index)}
 else if(p.startsWith("section-detail~")){title="Blueprint section detail";out=sectionDetailPage(p)}
 else if(p.startsWith("section~")){title="Blueprint section";out=sectionPage(p)}
 else if(p==="player-home"){title="Your police workstation";out=playerHomePage()}
 else if(p==="console"){title="Player command console";out=consolePage()}
 else if(p==="tests"){title="Acceptance and evidence";out=testsPage()}
 else if(byId[p]){title=p+" · "+byId[p][1];out=divisionPage(byId[p])}
 else out=home();
 $("view").innerHTML=out;$("current-title").textContent=title;
 document.querySelectorAll("[data-go]").forEach(b=>b.onclick=()=>go(b.dataset.go));
 if(p==="map"||p==="drive-map"){setupMap();setupMapSearch();if(p==="map"){setupUniversalLocationSearch();setupCityExplorerIndex();}if(playerCredential)loadRoadTravelStatus();}
  if(p==="property"){const form=$("property-explorer-form");if(form)form.onsubmit=e=>{e.preventDefault();runPropertyExplorerLookup("find")};const inspect=$("property-explorer-inspect");if(inspect)inspect.onclick=()=>runPropertyExplorerLookup("inspect");}
  if(p==="map"||p==="drive-map"){const form=$("road-navigation-form");if(form)form.onsubmit=runRoadNavigation;const travel=$("road-navigation-travel"),continueButton=$("road-navigation-continue"),stopButton=$("road-navigation-stop");if(travel)travel.onclick=()=>runRoadTravel("start");if(continueButton)continueButton.onclick=()=>runRoadTravel("continue");if(stopButton)stopButton.onclick=()=>runRoadTravel("stop");const find=$("road-location-find");if(find)find.onclick=()=>findRoadJunctions($("road-location-query").value);const query=$("road-location-query");if(query)query.onchange=()=>findRoadJunctions(query.value);}
 if(p==="records"){$("record-search-form").onsubmit=runRecordSearch}
 if(p==="investigations"){$("investigation-refresh").onclick=loadInvestigations}
 if(p==="evidence"){$("evidence-refresh").onclick=loadEvidence}
 if(p==="forensics"){$("forensics-refresh").onclick=loadForensics}
 document.querySelectorAll("[data-workspace-command]").forEach(b=>b.onclick=()=>runWorkspaceCommand(b.dataset.workspaceCommand,b.dataset.workspaceOutput));
 if(p==="reports-notifications"){
  document.querySelectorAll("[data-bp41-view]").forEach(b=>b.onclick=()=>{S.bp41View=b.dataset.bp41View;render()});
  const refresh=$("bp41-refresh");if(refresh)refresh.onclick=loadBp41Folder;
  const loadDirectory=$("bp41-load-directory");if(loadDirectory)loadDirectory.onclick=loadBp41Directory;
  const form=$("bp41-compose-form");if(form){form.onsubmit=sendBp41Message;loadBp41Directory()}
  const saveDraft=$("bp41-save-draft");if(saveDraft)saveDraft.onclick=saveBp41Draft;
  if(["inbox","sent","drafts","archive","notifications","reports"].includes(S.bp41View||"inbox"))loadBp41Folder();
 }
 if(p==="player-home"){
  const followup=$("recruit-followup-message");
  if(followup)followup.onclick=()=>{
   const app=S.playerIdentity?.application||{};
   S.bp41Prefill={
    subject:"Recruit application follow-up · "+(app.academy_application_id||app.recruitment_year||"Application"),
    body:"To the Academy Registrar,\\n\\nI am responding to the request for additional information on my recruit application.\\n\\nApplication reference: "+(app.academy_application_id||"Not returned")+"\\n\\nMy additional information:\\n\\n\\nThank you.",
    academyFollowUp:true
   };
   S.bp41View="compose";go("reports-notifications");
  };
 }
 if(p==="console"){const signin=$("player-signin-form");if(signin)signin.onsubmit=signInPlayer;const accessKey=$("player-access-key"),toggle=$("toggle-player-access-key");if(accessKey&&toggle)toggle.onclick=()=>{const visible=accessKey.type==="password";accessKey.type=visible?"text":"password";toggle.textContent=visible?"Hide":"Show";toggle.setAttribute("aria-pressed",String(visible));};const command=$("player-command-form");if(command)command.onsubmit=runConsoleNavigation;const signout=$("player-signout-button");if(signout)signout.onclick=signOutPlayer;}
 if(p==="player-home"){const signout=$("player-signout-button");if(signout)signout.onclick=signOutPlayer;const application=$("recruit-application-form");if(application)application.onsubmit=submitRecruitApplication;const extract=$("recruit-cv-extract");if(extract)extract.onclick=extractRecruitCv;}
}
async function submitRecruitApplication(event){
 event.preventDefault();
 const form=$("recruit-application-form"),status=$("recruit-application-status"),button=event.submitter;
 if(!playerCredential){status.textContent="Your session has expired. Sign in again.";return}
 if(!form.checkValidity()){form.reportValidity();return}
 const values=Object.fromEntries(new FormData(form).entries());
 values.role_interests=Array.from(form.querySelectorAll('input[name="role_interests"]:checked')).map(x=>x.value);
 values.declaration_confirmed=form.querySelector('input[name="declaration_confirmed"]').checked;
 if(!values.role_interests.length){status.textContent="Select at least one police role interest.";return}
 const birth=new Date(values.date_of_birth+"T00:00:00Z"),today=new Date();let age=today.getUTCFullYear()-birth.getUTCFullYear();
 if(today.getUTCMonth()<birth.getUTCMonth()||(today.getUTCMonth()===birth.getUTCMonth()&&today.getUTCDate()<birth.getUTCDate()))age--;
 if(age>35){status.textContent="Applicants must be 35 or younger. Your application has not been sent.";return}
 if(today.getUTCMonth()!==0){status.textContent="Recruitment is closed. Applications reopen January 1.";return}
 if(button){button.disabled=true;button.textContent="Saving application…"}
 status.textContent="Saving your application and initial assessment to your Personnel File…";
 try{
  const response=await fetch(PLAYER_API+"/api/player/recruit-application",{method:"POST",headers:{"Content-Type":"application/json","Accept":"application/json","Authorization":"Bearer "+playerCredential},body:JSON.stringify(values)});
  const data=await response.json();if(!response.ok||!data.ok)throw new Error(data.detail||"Recruit application could not be saved.");
  status.textContent=data.message+" Decision deadline: "+new Date(data.decision_due_at).toLocaleString()+".";
  S.playerIdentity={...S.playerIdentity,kind:"applicant-pending",label:"Application pending review",application:data};render();
 }catch(error){status.textContent=error.message||"Application submission failed. No appointment was created."}
 finally{if(button){button.disabled=false;button.textContent="Submit application →"}}
}
function setupMap(){
 const map=$("map-image"),label=$("zoom-label"),viewport=$("map-viewport"),state=$("map-load-state");
 const selection=$("map-selection-panel"),selectionTitle=$("map-selection-title"),selectionMeta=$("map-selection-meta"),selectionDescription=$("map-selection-description");
 const openProperty=$("map-selection-open-property"),findRoad=$("map-selection-find-road");
 let selectedRecord=null,attached=false;
 function showSelection(kind,id,name,description){
  selectedRecord={kind,id,name,description};
  selectionTitle.textContent=name||kind;
  selectionMeta.textContent=kind+" · "+id;
  selectionDescription.textContent=description||"Canonical BP02 geographic reference. Source records remain authoritative.";
  openProperty.hidden=kind!=="parcel";
  findRoad.hidden=kind!=="road"&&kind!=="road segment";
  selection.hidden=false;
 }
 function attach(){
  const doc=map.contentDocument,svg=doc&&doc.documentElement;
  if(!svg||svg.localName!=="svg"||attached)return;
  attached=true;
  state.textContent="CONNECTED MAP LOADED · 685 SEGMENTS";
  if(pendingRoadCarState){
   const pending=pendingRoadCarState;pendingRoadCarState=null;
   updateRoadCarOnMap(pending.position,pending.fromPosition,pending.animate);
  }
  state.classList.add("loaded");
  if($("road-navigation-destination")){
   let driveStyle=svg.querySelector("#sw-drive-map-style");
   if(!driveStyle){
    driveStyle=svg.ownerDocument.createElementNS("http://www.w3.org/2000/svg","style");
    driveStyle.id="sw-drive-map-style";
    driveStyle.textContent="#layer-parcels,#layer-labels,#layer-landmarks{display:none!important}\n#layer-roads .road-casing{stroke:#07131d!important;opacity:1!important;filter:drop-shadow(0 0 12px #020a10)!important}\n#layer-roads .road-center{opacity:1!important}\n#layer-roads .road-casing,#layer-roads .road-center{stroke-linecap:square!important;stroke-linejoin:round!important}\n#layer-roads .road-segment[data-road-class=primary_arterial] .road-casing{stroke-width:164!important}\n#layer-roads .road-segment[data-road-class=primary_arterial] .road-center{stroke:#e0b96f!important;stroke-width:112!important}\n#layer-roads .road-segment[data-road-class=district_connector] .road-casing{stroke-width:88!important}\n#layer-roads .road-segment[data-road-class=district_connector] .road-center{stroke:#91b8c8!important;stroke-width:62!important}\n#layer-roads .road-segment[data-road-class=local_street] .road-casing{stroke-width:18!important;opacity:.12!important}\n#layer-roads .road-segment[data-road-class=local_street] .road-center{stroke:#496777!important;stroke-width:8!important;opacity:.16!important}\n#layer-roads .road-segment[data-road-class=bridge] .road-casing{stroke-width:94!important}\n#layer-roads .road-segment[data-road-class=bridge] .road-center{stroke:#54c4d8!important;stroke-width:64!important}\n#layer-roads .road-segment:hover .road-center{stroke:#b5f4e8!important;stroke-width:88!important}\nsvg{background:#07131c!important}\n#layer-junctions .junction-node{fill:#172b35!important;stroke:#718894!important;stroke-width:8!important;opacity:.55}\n.map-title,.map-subtitle,.scale-bar,.scale-text{display:none!important}\n.city-boundary{fill:#091923!important;stroke:#263d49!important;stroke-width:18!important}";
    svg.querySelector("defs")?.after(driveStyle);
   }
  }
  const destinationSelect=$("road-navigation-destination");
  if(destinationSelect){
   const savedDestination=roadTravelState.destination;
   const junctions=[...svg.querySelectorAll(".junction-node")].map(node=>({id:node.getAttribute("data-id"),label:node.getAttribute("aria-label")||node.getAttribute("data-name")||node.getAttribute("data-id")})).filter(node=>node.id);
   destinationSelect.innerHTML='<option value="">Choose a destination</option>'+junctions.map(node=>'<option value="'+esc(node.id)+'">'+esc(node.id)+(node.label&&node.label!==node.id?' · '+esc(node.label):'')+'</option>').join("");
   if(savedDestination)destinationSelect.value=savedDestination;
  }
  const theme=$("map-theme-toggle");
  svg.classList.add("theme-dark");
  if(theme)theme.textContent="Switch to light";
  if(theme)theme.onclick=()=>{const dark=svg.classList.toggle("theme-dark");theme.textContent=dark?"Switch to light":"Switch to dark";};
  const view3d=$("map-view-toggle"),geometry=svg.querySelector("#city-geometry"),flatGeometryTransform=geometry&&geometry.getAttribute("transform");
  if(view3d&&geometry){
   const isoMatrix="matrix(0.07 0.035 -0.07 0.035 760 300)";
   const geometryCounter="matrix(0.857143 -0.857143 1.714286 1.714286 0 0)";
   const overlayMatrix="matrix(0.583333 0.291667 0.583333 -0.291667 20.333 623.167)";
   const overlayCounter="matrix(0.102857 0.102857 0.205714 -0.205714 0 0)";
   const overlayGroups=["#layer-labels","#layer-landmarks"].map(selector=>svg.querySelector(selector)).filter(Boolean);
   const geometryNodes=[...geometry.querySelectorAll("text,circle")].map(node=>({node,matrix:geometryCounter}));
   const overlayNodes=overlayGroups.flatMap(group=>[...group.querySelectorAll("text,circle")]).map(node=>({node,matrix:overlayCounter}));
   const uprightNodes=[...geometryNodes,...overlayNodes];
   uprightNodes.forEach(({node})=>{node._swFlatTransform=node.getAttribute("transform");});
   const flatOverlayTransforms=overlayGroups.map(group=>group.getAttribute("transform"));
   view3d.onclick=()=>{
    const enabled=view3d.getAttribute("aria-pressed")!=="true";
    geometry.setAttribute("transform",enabled?isoMatrix:flatGeometryTransform);
    overlayGroups.forEach((group,index)=>{if(enabled)group.setAttribute("transform",overlayMatrix);else if(flatOverlayTransforms[index]===null)group.removeAttribute("transform");else group.setAttribute("transform",flatOverlayTransforms[index]);});
    uprightNodes.forEach(({node,matrix})=>{
     if(enabled){
      const x=Number.parseFloat(node.getAttribute("x")||node.getAttribute("cx")||"0");
      const y=Number.parseFloat(node.getAttribute("y")||node.getAttribute("cy")||"0");
      const base="translate("+x+" "+y+") "+matrix+" translate("+(-x)+" "+(-y)+")";
      node.setAttribute("transform",node._swFlatTransform?base+" "+node._swFlatTransform:base);
     }else if(node._swFlatTransform===null)node.removeAttribute("transform");
     else node.setAttribute("transform",node._swFlatTransform);
    });
    svg.classList.toggle("view-3d",enabled);
    viewport.classList.toggle("isometric-mode",enabled);
    view3d.setAttribute("aria-pressed",String(enabled));
    view3d.textContent=enabled?"Switch to 2D":"Isometric 3D view";
    state.textContent=enabled?"ISOMETRIC CITY VIEW · CANONICAL GEOMETRY":"CONNECTED MAP LOADED · 685 SEGMENTS";
   };
  }

  const layerSelectors={roads:["#layer-roads"],parcels:["#layer-parcels"],landmarks:["#layer-landmarks"],boundaries:[".district-area",".neighbourhood-area"],water:[".harbour-water",".canal-water",".terrain-feature"],junctions:["#layer-junctions"],labels:["#layer-labels"]};
  document.querySelectorAll("[data-map-layer]").forEach(input=>{
   input.onchange=()=>{for(const selector of layerSelectors[input.dataset.mapLayer]||[])svg.querySelectorAll(selector).forEach(node=>{node.style.display=input.checked?"":"none"});};
  });
  const full=$("map-fullscreen");
  full.onclick=()=>{if(viewport.requestFullscreen)viewport.requestFullscreen().catch(()=>{});};
  svg.addEventListener("click",event=>{
   const target=event.target&&event.target.closest?event.target.closest("[data-kind]"):null;
   if(!target)return;
   const kind=target.dataset.kind,id=target.dataset.id||"",name=target.dataset.name||target.dataset.roadName||id;
   if(kind==="road"||kind==="road-segment"){
    const roadName=target.dataset.roadName||name,roadId=target.dataset.roadId||id;
    showSelection("road",roadId,roadName,"Connected road segment. Junction choices are loaded from the authoritative BP02 road graph.");
    const query=$("road-location-query");if(query){query.value=roadName;findRoadJunctions(roadName)}
   }else if(kind==="parcel"){
    showSelection("parcel",id,name,"Canonical BP02 parcel. Select Open Property Explorer to search the existing BP04 property records; parcel identity does not imply ownership or occupancy.");
   }else if(kind==="landmark"){
    showSelection("landmark",id,name,"Recorded city landmark · "+(target.dataset.landmarkType||"facility")+".");
   }else if(kind==="junction"){
    const origin=$("road-navigation-origin"),destination=$("road-navigation-destination");
    if(roadTravelState.state==="active"){
     const status=$("road-location-status");
     if(status)status.textContent="A journey is active. Use Continue or Stop before selecting a different route.";
     showSelection("junction",id,"Road junction "+id,"Active travel must be continued or stopped before choosing another destination.");
     return;
    }
    if(origin&&destination){
     const fixedOrigin=Boolean(origin&&origin.readOnly);
     const target=fixedOrigin?destination:(roadEndpointSelection==="origin"?origin:destination);
     target.value=id;
     roadEndpointSelection=fixedOrigin?"destination":(roadEndpointSelection==="origin"?"destination":"origin");
     const status=$("road-location-status");
     if(status){
      if(fixedOrigin)status.textContent="Point B selected: "+id+". Point A remains your saved current position.";
      else{
       const point=target===origin?"A":"B";
       status.textContent=(origin.value&&destination.value)?"Point A and Point B selected from canonical BP02 junctions. Preview the route to check connectivity.":"Point "+point+" selected: "+id+". Click another junction to set Point "+(point==="A"?"B":"A")+".";
      }
     }
    }
    showSelection("junction",id,"Road junction "+id,"Connected BP02 junction. Its adjacent road segments are part of the single connected city network.");
   }else if(kind==="feature"){
    showSelection("geographic feature",id,name,"Recorded BP02 geographic feature.");
   }
  });
  svg.addEventListener("keydown",event=>{if((event.key==="Enter"||event.key===" ")&&event.target?.matches?.(".road-segment,.landmark-marker")){event.preventDefault();event.target.dispatchEvent(new MouseEvent("click",{bubbles:true}));}});
 }
 map.addEventListener("load",attach);
 map.addEventListener("error",()=>{state.textContent="CONNECTED MAP FAILED TO LOAD";state.classList.add("error")});
 if(map.contentDocument&&map.contentDocument.documentElement)attach();
 function setZoom(v){S.mapZoom=Math.max(.65,Math.min(3,v));map.style.width=(S.mapZoom*100)+"%";label.textContent=Math.round(S.mapZoom*100)+"%"}
 $("zoom-in").onclick=()=>setZoom(S.mapZoom+.15);
 $("zoom-out").onclick=()=>setZoom(S.mapZoom-.15);
 $("zoom-reset").onclick=()=>{setZoom(1);viewport.scrollTo({left:0,top:0,behavior:"smooth"})};
 $("map-selection-close").onclick=()=>{selection.hidden=true;selectedRecord=null};
 const routeForm=$("road-navigation-form");
 if(routeForm)routeForm.addEventListener("reset",event=>{
  const origin=$("road-navigation-origin"),destination=$("road-navigation-destination");
  if(roadTravelState.state==="active"){
   event.preventDefault();
   if(origin&&roadTravelState.currentPosition)origin.value=roadTravelState.currentPosition;
   roadEndpointSelection="destination";
  }else if(origin&&origin.readOnly&&roadTravelState.currentPosition){
   event.preventDefault();
   origin.value=roadTravelState.currentPosition;
   if(destination)destination.value="";
   roadEndpointSelection="destination";
  }else roadEndpointSelection="origin";
 });
 findRoad.onclick=()=>{if(!selectedRecord)return;const q=$("road-location-query");q.value=selectedRecord.name;findRoadJunctions(selectedRecord.name);$("road-navigation-form").scrollIntoView({behavior:"smooth",block:"center"})};
 openProperty.onclick=()=>{if(!selectedRecord)return;go("property");$("property-explorer-type").value="property";$("property-explorer-query").value=selectedRecord.id;runPropertyExplorerLookup("find")};
 setZoom(S.mapZoom);
}
function setupUniversalLocationSearch(){
 const form=$("universal-location-form"),input=$("universal-location-query"),status=$("universal-location-status"),results=$("universal-location-results");
 const map=$("map-image");
 let labels=[],svg=null,isReady=false,canonicalIndex=null;
 const indexReady=fetch("./assets/city-explorer-index.json",{cache:"no-cache"}).then(r=>{if(!r.ok)throw new Error("City Explorer index HTTP "+r.status);return r.json()}).then(data=>{canonicalIndex=data;isReady=false;return true}).catch(()=>false);
 function classify(label){
  const key=label.trim().toLocaleLowerCase();
  const districts=new Set(["westgate","northbank","civic core","east harbour","greenfields","southworks","central market","old quays"]);
  const neighbourhoods=new Set(["westgate gardens","foundry quarter","garden ward","northbank west","northbank east","university quarter","assembly quarter","civic terrace","museum gardens","port quarter","customs ward","marina point","parkside","reservoir ward","south gardens","industrial park","rail yards","canal end","grand market","exchange ward","theatre quarter","old harbour","ropewalk","dockside"]);
  if(/^SW-D\d{2}\s*[·|]/i.test(label)||districts.has(key))return "District";
  if(/^SW-D\d{2}-N\d+/i.test(label)||neighbourhoods.has(key))return "Neighbourhood";
  if(/^\d+\s+.+$/i.test(label)&&/\b(road|street|avenue|drive|boulevard|lane|way|crescent|close|court|terrace|place|highway)\b/i.test(label))return "Address";
  if(/\b(road|street|avenue|drive|boulevard|lane|way|crescent|close|court|terrace|place|highway)\b/i.test(label)||["civic spine","market cross","harbour bridge","customs bridge"].includes(key))return "Road / junction";
  if(/^P\d{3,}$/i.test(label))return "Property parcel";
  if(/^B\d{3,}$/i.test(label))return "Building reference";
  if(/^SW-[A-Z0-9-]+$/i.test(label))return "Canonical geography ID";
  return "Place / landmark";
 }
 function focusLabel(item){
  if(!item)return;
  const kind=item.kind||classify(item.label);
  if(kind==="Property parcel"){
   go("property");$("property-explorer-type").value="property";$("property-explorer-query").value=item.label;runPropertyExplorerLookup("find");status.textContent="Selected Property parcel: "+item.label+". Opened the BP04 Property Explorer; no map position is implied.";return;
  }
  if(kind==="Building reference"){status.textContent="Selected Building reference: "+item.label+". Direct building inspection is not yet available in the BP04 player lookup.";return;}
  if(kind==="Address"){go("property");$("property-explorer-type").value="address";$("property-explorer-query").value=item.label;runPropertyExplorerLookup("find");return;}
  if(!svg||!item.node)return;
  const box=item.node.getBBox(),view=svg.viewBox.baseVal,rect=map.getBoundingClientRect(),viewport=$("map-viewport");
  viewport.scrollTo({left:Math.max(0,(box.x+box.width/2)/view.width*rect.width-viewport.clientWidth/2),top:Math.max(0,(box.y+box.height/2)/view.height*rect.height-viewport.clientHeight/2),behavior:"smooth"});
  item.node.style.paintOrder="stroke";item.node.style.stroke="#fff";item.node.style.strokeWidth="7px";item.node.style.fontWeight="bold";
  window.setTimeout(()=>{item.node.style.stroke="";item.node.style.strokeWidth="";item.node.style.fontWeight="";},1600);
  status.textContent="Selected "+kind+": "+item.label+".";
  if(kind==="Road / junction"){
   const road=$("road-location-query");if(road){road.value=item.label;findRoadJunctions(item.label);$("road-navigation-form").scrollIntoView({behavior:"smooth",block:"center"});}
  }
  if(kind==="Property parcel"){
   go("property");$("property-explorer-type").value="property";$("property-explorer-query").value=item.label;runPropertyExplorerLookup("find");
  }
  if(kind==="Address"){
   go("property");$("property-explorer-type").value="address";$("property-explorer-query").value=item.label;runPropertyExplorerLookup("find");
  }
  if(kind==="Building reference"){
   status.textContent="Selected building reference: "+item.label+". The current BP04 player lookup supports addresses and properties, not direct building inspection.";
  }
 }
 function loadLabels(){
  if(isReady&&labels.length)return true;
  try{
   svg=map.contentDocument&&map.contentDocument.documentElement;
   if(!svg)return false;
   const found=Array.from(svg.querySelectorAll("text")).map(node=>({node,label:(node.textContent||"").trim()})).filter(x=>x.label);
   if(canonicalIndex&&canonicalIndex.categories){
    const seen=new Set(found.map(x=>x.label.toLocaleLowerCase()));
    for(const [key,kind] of [["districts","District"],["neighbourhoods","Neighbourhood"],["roads","Road / junction"],["landmarks","Place / landmark"]]){
     for(const item of canonicalIndex.categories[key]||[]){
      const name=(item.name||item.id||"").trim(),id=(item.id||"").trim();
      if(!name||!id)continue;
      const node=found.find(x=>x.label.toLocaleLowerCase()===name.toLocaleLowerCase()||x.label.toLocaleLowerCase().includes(name.toLocaleLowerCase())||x.label.toLocaleLowerCase().includes(id.toLocaleLowerCase()));
      if(node&&!seen.has((name+" · "+id).toLocaleLowerCase())){found.push({node:node.node,label:name+" · "+id,kind});seen.add((name+" · "+id).toLocaleLowerCase());}
     }
    }
   }
   if(!found.length){isReady=false;return false}
   labels=found;isReady=true;return true;
  }catch(_error){isReady=false;status.textContent="Atlas labels are still loading. You can also search a property or address through BP04.";return false}
 }
 let labelLoadAttempts=0;
 function ensureLabels(){
  if(loadLabels())return;
  if(labelLoadAttempts++<200)window.setTimeout(ensureLabels,100);
 }
 async function search(event){
  if(event)event.preventDefault();
  const q=input.value.trim();results.innerHTML="";
  if(q.length<2){status.textContent="Enter at least two characters.";return}
  await indexReady;
  isReady=false;loadLabels();
  const matches=labels.filter(x=>x.label.toLocaleLowerCase().includes(q.toLocaleLowerCase())).slice(0,30);
  if(matches.length){
   status.textContent=matches.length+" atlas match(es) found. Select a result to focus the map or open its linked explorer.";
   matches.forEach(item=>{
    const b=document.createElement("button");b.type="button";b.className="universal-location-result";
    const name=document.createElement("strong"),kind=document.createElement("span");
    name.textContent=item.label;kind.textContent=item.kind||classify(item.label);
    b.append(name,kind);b.onclick=()=>focusLabel(item);results.appendChild(b);
   });
   return;
  }
  const directKind=classify(q);
  if(directKind==="Property parcel"||directKind==="Building reference"||directKind==="Address"){
   const b=document.createElement("button");b.type="button";b.className="universal-location-result";
   const name=document.createElement("strong"),kind=document.createElement("span");name.textContent=q;kind.textContent=directKind;b.append(name,kind);
   b.onclick=()=>focusLabel({label:q,kind:directKind,node:null});results.appendChild(b);
   status.textContent="Canonical "+directKind.toLocaleLowerCase()+" reference recognised. Select it to open the relevant record workspace; no map location is inferred.";return;
  }
  if(!playerCredential){status.textContent="No atlas label matched. Sign in through the Player console to search BP04 addresses and properties.";return}
  status.textContent="No atlas label matched. Checking the existing BP04 address/property register…";
  try{
   const response=await fetch(PLAYER_API+"/api/player/command",{method:"POST",headers:{"Content-Type":"application/json","Accept":"application/json","Authorization":"Bearer "+playerCredential},body:JSON.stringify({command_text:"find address "+q})});
   const data=await response.json();
   if(!response.ok||!data.ok)throw new Error(data.message||"No matching address or property was found.");
   const pre=document.createElement("pre");pre.className="terminal-output";pre.textContent=data.message||"BP04 returned no matching records.";results.appendChild(pre);
   status.textContent="BP04 address search complete · read-only. Use Property Explorer to inspect an exact record.";
   const open=document.createElement("button");open.type="button";open.className="quiet-btn";open.textContent="Open Property Explorer";open.onclick=()=>{go("property");$("property-explorer-type").value="address";$("property-explorer-query").value=q;runPropertyExplorerLookup("find")};results.appendChild(open);
  }catch(error){status.textContent=error.message||"Universal location search is unavailable.";if(/401|session|sign in/i.test(error.message||"")){playerCredential=null;go("console")}}
 }
 form.onsubmit=search;
 map.addEventListener("load",ensureLabels,{once:true});
 ensureLabels();
}
function setupCityAreaProfiles(index){
 const map=$("map-image"),profile=$("city-area-profile"),title=$("city-area-profile-title"),meta=$("city-area-profile-meta"),description=$("city-area-profile-description"),related=$("city-area-profile-related"),close=$("city-area-profile-close");
 if(!map||!profile||!map.contentDocument)return;
 const svg=map.contentDocument.documentElement;
 const districts=index.categories.districts||[],neighbourhoods=index.categories.neighbourhoods||[];
 const districtById=new Map(districts.map(x=>[x.id,x]));
 let selectedShape=null,selectedOriginal=null;
 function highlight(node){
  if(selectedShape&&selectedOriginal){selectedShape.setAttribute("stroke",selectedOriginal.stroke);selectedShape.setAttribute("stroke-width",selectedOriginal.width)}
  selectedShape=node;selectedOriginal=node?{stroke:node.getAttribute("stroke"),width:node.getAttribute("stroke-width")}:null;
  if(node){node.setAttribute("stroke","#087f8c");node.setAttribute("stroke-width","6");}
 }
 function showArea(kind,item,node){
  if(!item)return;
  highlight(node);
  title.textContent=item.name;
  meta.textContent=(kind==="District"?"District":"Neighbourhood")+" · "+item.id+(item.district_name?" · "+item.district_name:"");
  description.textContent=kind==="District"?(item.description||"Administrative district of Saltwater."):"Neighbourhood within "+(item.district_name||"its parent district")+".";
  related.replaceChildren();
  const heading=document.createElement("strong");
  const entries=kind==="District"?neighbourhoods.filter(x=>x.district_id===item.id):[];
  heading.textContent=kind==="District"?"Neighbourhoods in this district":"Parent district";
  related.appendChild(heading);
  if(kind==="District"){
   const list=document.createElement("ul");
   entries.forEach(x=>{const li=document.createElement("li");li.textContent=x.name+" · "+x.id;list.appendChild(li)});
   related.appendChild(list);
  }else{
   const parent=districtById.get(item.district_id);
   const p=document.createElement("p");p.textContent=parent?parent.name+" · "+parent.id:"Parent district not recorded";related.appendChild(p);
  }
  profile.hidden=false;
  profile.scrollIntoView({behavior:"smooth",block:"nearest"});
 }
 // The SVG is generated in the same canonical district/neighbourhood order as BP02.
 const boundaryPaths=Array.from(svg.querySelectorAll('path[fill-opacity=".22"][stroke-dasharray="8 6"]'));
 if(boundaryPaths.length===neighbourhoods.length){
  neighbourhoods.forEach((item,i)=>{
   const shape=boundaryPaths[i];
   const label=Array.from(svg.querySelectorAll("text")).find(n=>(n.textContent||"").trim().toLocaleLowerCase()===item.name.toLocaleLowerCase());
   shape.dataset.cityAreaType="neighbourhood";shape.dataset.cityAreaId=item.id;shape.style.cursor="pointer";
   shape.setAttribute("aria-label",item.name+" neighbourhood boundary");
   if(label){label.dataset.cityAreaType="neighbourhood";label.dataset.cityAreaId=item.id;label.style.cursor="pointer";}
  });
 }
 // The eight district map panels are likewise emitted in canonical district order.
 const districtRects=Array.from(svg.querySelectorAll('rect[fill="#edf1e9"][stroke="#657d83"]'));
 districts.forEach((item,i)=>{
  const rect=districtRects[i];
  const heading=Array.from(svg.querySelectorAll("text")).find(n=>(n.textContent||"").trim().toLocaleLowerCase().startsWith(item.id.toLocaleLowerCase()));
  if(rect){rect.dataset.cityAreaType="district";rect.dataset.cityAreaId=item.id;rect.style.cursor="pointer";}
  if(heading){heading.dataset.cityAreaType="district";heading.dataset.cityAreaId=item.id;heading.style.cursor="pointer";}
 });
 svg.addEventListener("click",event=>{
  const target=event.target;
  if(target&&target.dataset&&target.dataset.cityAreaType){
   const id=target.dataset.cityAreaId;
   if(target.dataset.cityAreaType==="neighbourhood"){const item=neighbourhoods.find(x=>x.id===id);if(item)showArea("Neighbourhood",item,target);return}
   if(target.dataset.cityAreaType==="district"){const item=districtById.get(id);const shape=districtRects.find(x=>x.dataset.cityAreaId===id);if(item)showArea("District",item,shape);return}
  }
  let point;
  try{point=svg.createSVGPoint();point.x=event.clientX;point.y=event.clientY;point=point.matrixTransform(svg.getScreenCTM().inverse())}catch(_){return}
  const rect=districtRects.find(x=>{const b=x.getBBox();return point.x>=b.x&&point.x<=b.x+b.width&&point.y>=b.y&&point.y<=b.y+b.height});
  if(rect){const b=rect.getBBox(),edge=Math.min(Math.abs(point.x-b.x),Math.abs(point.x-(b.x+b.width)),Math.abs(point.y-b.y),Math.abs(point.y-(b.y+b.height)));
   if(edge<=18){const item=districtById.get(rect.dataset.cityAreaId);if(item){showArea("District",item,rect);return}}
  }
  const areaPath=boundaryPaths.find(path=>{try{return path.isPointInFill(point)}catch(_){return false}});
  if(areaPath){const item=neighbourhoods.find(x=>x.id===areaPath.dataset.cityAreaId);if(item){showArea("Neighbourhood",item,areaPath);return}}
  if(rect){const item=districtById.get(rect.dataset.cityAreaId);if(item)showArea("District",item,rect)}
 },true);
 close.onclick=()=>{profile.hidden=true;highlight(null)};
}
function setupCityExplorerIndex(){
 const category=$("city-explorer-category"),filter=$("city-explorer-filter"),status=$("city-explorer-index-status"),results=$("city-explorer-index-results");
 if(!category||!filter||!status||!results)return;
 let index=null;
 const groups=[["districts","District"],["neighbourhoods","Neighbourhood"],["roads","Road"],["landmarks","Landmark"]];
 function focus(item){
  const map=$("map-image"),viewport=$("map-viewport"),svg=map&&map.contentDocument&&map.contentDocument.documentElement;
  if(!svg){status.textContent="The canonical record is available, but the atlas has not finished loading. No map position has been invented.";return}
  const needle=(item.name||"").toLocaleLowerCase(),id=(item.id||"").toLocaleLowerCase();
  const node=Array.from(svg.querySelectorAll("text")).find(n=>{const value=(n.textContent||"").trim().toLocaleLowerCase();return value===id||value.includes(id)||value===needle||value.includes(needle)});
  if(!node){status.textContent=item.name+" ("+item.id+") exists in the canonical BP02 index but has no matching atlas text label. No coordinate has been inferred.";return}
  const box=node.getBBox(),view=svg.viewBox.baseVal,rect=map.getBoundingClientRect();
  viewport.scrollTo({left:Math.max(0,(box.x+box.width/2)/view.width*rect.width-viewport.clientWidth/2),top:Math.max(0,(box.y+box.height/2)/view.height*rect.height-viewport.clientHeight/2),behavior:"smooth"});
  node.style.paintOrder="stroke";node.style.stroke="#fff";node.style.strokeWidth="7px";node.style.fontWeight="bold";
  window.setTimeout(()=>{node.style.stroke="";node.style.strokeWidth="";node.style.fontWeight=""},1600);
  let relation="";
  if(item.district_name)relation=" · "+item.district_name;
  else if(item.description)relation=" · "+item.description;
  else if(item.road_class)relation=" · "+item.road_class.replaceAll("_"," ");
  status.textContent="Focused "+item.kind+": "+item.name+" ("+item.id+")"+relation+".";
 }
 function render(){
  if(!index)return;
  const selected=category.value,q=filter.value.trim().toLocaleLowerCase();
  const rows=[];
  for(const [key,kind] of groups){
   if(selected!=="all"&&selected!==key)continue;
   for(const item of index.categories[key]||[]){
    const hay=[item.name,item.id,item.district_name,item.description,item.road_class].join(" ").toLocaleLowerCase();
    if(!q||hay.includes(q))rows.push({...item,kind});
   }
  }
  results.replaceChildren();
  rows.slice(0,80).forEach(item=>{
   const button=document.createElement("button");button.type="button";button.className="city-explorer-index-item";button.onclick=()=>focus(item);
   const name=document.createElement("strong");name.textContent=item.name||item.id;
   const meta=document.createElement("span");meta.textContent=item.kind+" · "+item.id+(item.district_name?" · "+item.district_name:"")+(item.road_class?" · "+item.road_class.replaceAll("_"," "):"");
   button.append(name,meta);results.appendChild(button);
  });
  status.textContent=rows.length+" canonical location(s)"+(rows.length>80?" · showing first 80":"")+". Select one to focus its atlas label.";
 }
 category.onchange=render;filter.oninput=render;
 fetch("./assets/city-explorer-index.json",{cache:"no-cache"}).then(r=>{if(!r.ok)throw new Error("Index HTTP "+r.status);return r.json()}).then(data=>{
  index=data;
  const atlas=$("map-image");
  if(atlas){
   let attempts=0;
   const attachAreaProfiles=()=>{
    const doc=atlas.contentDocument;
    if(doc&&doc.documentElement&&doc.documentElement.localName==="svg"){
     try{setupCityAreaProfiles(index)}catch(error){console.warn("City area profile attachment unavailable:",error)}
     return;
    }
    if(attempts++<600)window.setTimeout(attachAreaProfiles,100);
   };
   attachAreaProfiles();
  }
  for(const key of ["districts","neighbourhoods","roads","landmarks"]){
   if(!Array.isArray((data.categories||{})[key])||(data.counts||{})[key]!==data.categories[key].length)throw new Error("Invalid "+key+" collection in canonical index");
  }
  render();
 }).catch(error=>{status.textContent="City Explorer index is unavailable: "+error.message+". Universal Location Search and the atlas remain available.";});
}
function setupMapSearch(){
 const map=$("map-image"),form=$("map-search-form"),input=$("map-search-query"),status=$("map-search-status"),results=$("map-search-results"),viewport=$("map-viewport");
 if(!map||!form||!input||!status||!results||!viewport)return;
 let labels=[],svg=null;
 function focus(item){
  if(!item||!svg)return;
  const box=item.node.getBBox(),view=svg.viewBox.baseVal,rect=map.getBoundingClientRect();
  viewport.scrollTo({left:Math.max(0,(box.x+box.width/2)/view.width*rect.width-viewport.clientWidth/2),top:Math.max(0,(box.y+box.height/2)/view.height*rect.height-viewport.clientHeight/2),behavior:"smooth"});
  item.node.style.paintOrder="stroke";item.node.style.stroke="#fff";item.node.style.strokeWidth="7px";item.node.style.fontWeight="bold";
  window.setTimeout(()=>{item.node.style.stroke="";item.node.style.strokeWidth="";item.node.style.fontWeight="";},1600);
  status.textContent="Focused city map label: "+item.label;const roadQuery=$("road-location-query");if(roadQuery&&/\b(road|street|avenue|drive|street|boulevard|way|lane)\b/i.test(item.label)){roadQuery.value=item.label;findRoadJunctions(item.label);}
 }
 function search(event){
  if(event)event.preventDefault();
  const q=input.value.trim().toLocaleLowerCase();results.innerHTML="";
  if(q.length<2){status.textContent="Enter at least two characters.";return}
  const matches=labels.filter(x=>x.label.toLocaleLowerCase().includes(q)).slice(0,20);
  if(!matches.length){status.textContent="No matching label appears in the connected city map. Try a district, road, landmark or canonical ID.";return}
  status.textContent=matches.length+" matching city map label(s) · select one to focus the map.";
  matches.forEach(item=>{const b=document.createElement("button");b.type="button";b.className="map-search-result";b.textContent=item.label;b.onclick=()=>focus(item);results.appendChild(b)});
  // Selection is explicit; do not trigger road lookup once automatically and again on click.
 }
 function ready(){
  try{
   svg=map.contentDocument&&map.contentDocument.documentElement;
   if(!svg)throw new Error("SVG unavailable");
   labels=Array.from(svg.querySelectorAll("text")).map(node=>({node,label:(node.textContent||"").trim()})).filter(x=>x.label);
   status.textContent="Search "+labels.length.toLocaleString()+" labels in the connected city map. Select a result to focus the map.";
   form.onsubmit=search;
   svg.querySelectorAll("text").forEach(node=>{node.style.cursor="pointer";node.addEventListener("click",()=>{const item=labels.find(x=>x.node===node);if(item)focus(item)})});
  }catch(_error){status.textContent="Connected city map label search is unavailable. Use Universal Location Search or Property Explorer."}
 }
 map.addEventListener("load",ready,{once:true});
 if(map.contentDocument&&map.contentDocument.documentElement)ready();
}
$("module-search").addEventListener("input",e=>{S.filter=e.target.value;nav()});
$("mobile-toggle").onclick=()=>$("sidebar").classList.toggle("open");
$("sidebar-scrim").onclick=()=>$("sidebar").classList.remove("open");
function validRoute(id){return id==="home"||id==="player-home"||id==="map"||id==="drive-map"||id==="records"||id==="reports-notifications"||id==="property"||id==="businesses"||id==="organisations"||id==="training"||id==="academy"||id==="console"||id==="tests"||["operations","cases","people","evidence-scenes","department","legal-custody","resources-finance","system-status","investigations","evidence","forensics"].includes(id)||Boolean(byId[id])||id.startsWith("academy-school~")||id.startsWith("academy-panel~")||id.startsWith("academy-topic~")||id.startsWith("section~")||id.startsWith("section-detail~")}
function syncRoute(){const id=location.hash.slice(1);if(!playerCredential){S.page="console";if(location.hash!=="#console")history.replaceState(null,"","#console");render();return}if(validRoute(id)){S.page=id;render();nav();savePlayerResumePoint()}}
window.addEventListener("popstate",syncRoute);
window.addEventListener("hashchange",syncRoute);
window.addEventListener("pagehide",savePlayerResumePoint);
const initialRoute=location.hash.slice(1);if(playerCredential&&validRoute(initialRoute))S.page=initialRoute;else S.page="console";
nav();render();