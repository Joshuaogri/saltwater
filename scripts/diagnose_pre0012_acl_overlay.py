"""Read-only diagnostic for the exact pre-0012 global catalogue ACL projection."""
import copy
import json
import os
from pathlib import Path

import psycopg
from scripts.fresh_schema_fingerprint import (
    _exclude_bp01_bp03_owner_ledgers,
    _exclude_bp35_owner_ledger,
    _exclude_bp37_domain_objects,
    _normalise_pre_0012_acl_overlay,
    collect_catalogue,
    exclude_bp02_domain_objects,
    load_manifest,
    sha256_json,
)

EXPECTED="32ca74dea96f7e23be5360be9a3b8f3b5089f322adb405ece5ba17015a0f28cb"
manifest=load_manifest(Path("db/schema-manifests/0012.json"))
with psycopg.connect(os.environ["DATABASE_URL"]) as conn:
    base=collect_catalogue(
        conn,manifest,allow_pre_0012_domain_overlay=True,
        normalize_pre_0012_acl_overlay=False,
    )
base=exclude_bp02_domain_objects(base)
base=_exclude_bp01_bp03_owner_ledgers(base)
base=_exclude_bp35_owner_ledger(base)
base=_exclude_bp37_domain_objects(base)
full=copy.deepcopy(base)
_normalise_pre_0012_acl_overlay(full,set(manifest["roles"]))

def digest(catalogue):
    return sha256_json({
        "manifest_version":manifest["manifest_version"],
        "manifest":manifest,
        "catalogue":catalogue,
    })

def entries(value):
    return value[1:-1].split(",") if isinstance(value,str) and value.startswith("{") and value.endswith("}") and value[1:-1] else []

acl_index={"schemas":2,"relations":5,"columns":11}
key_fn={
    "schemas":lambda r:(r[0],),
    "relations":lambda r:(r[0],r[1]),
    "columns":lambda r:(r[0],r[1],r[2],r[3]),
}
matches=[]
diffs=[]
for group,acl_col in acl_index.items():
    base_rows={key_fn[group](r):r for r in base[group]}
    full_rows={key_fn[group](r):r for r in full[group]}
    for key,brow in base_rows.items():
        frow=full_rows.get(key)
        if frow is None:
            continue
        be,fe=entries(brow[acl_col]),entries(frow[acl_col])
        if be==fe:
            continue
        removed=[x for x in be if x not in fe]
        if removed:
            diffs.append((group,key,removed))
        # Restore one original ACL item at a time, preserving PostgreSQL ACL order.
        for item in removed:
            principal=item.split("=",1)[0]
            grantor=item.rsplit("/",1)[-1]
            candidate=copy.deepcopy(full)
            crow=next(r for r in candidate[group] if key_fn[group](r)==key)
            ce=entries(crow[acl_col])
            replacement=next((i for i,x in enumerate(ce)
                              if x.split("=",1)[0]==principal and x.rsplit("/",1)[-1]==grantor),None)
            if replacement is None:
                # Rebuild in the original ACL order, adding only the tested item.
                original=entries(brow[acl_col])
                crow[acl_col]="{"+",".join(x for x in original if x in ce or x==item)+"}"
            else:
                ce[replacement]=item
                original=entries(brow[acl_col])
                chosen=set(ce)
                crow[acl_col]="{"+",".join(x for x in original if x in chosen)+"}"
            value=digest(candidate)
            if value==EXPECTED:
                matches.append({"group":group,"key":key,"restored_acl":item,"sha256":value})
        # Also test restoring the whole original ACL on this one object.
        candidate=copy.deepcopy(full)
        crow=next(r for r in candidate[group] if key_fn[group](r)==key)
        crow[acl_col]=brow[acl_col]
        value=digest(candidate)
        if value==EXPECTED:
            matches.append({"group":group,"key":key,"restored":"whole ACL","sha256":value})

print(json.dumps({
    "expected":EXPECTED,
    "current_normalized":digest(full),
    "exact_matches":matches,
    "objects_with_normalized_acl_differences":len(diffs),
    "normalized_acl_differences":diffs,
},default=str,sort_keys=True))
