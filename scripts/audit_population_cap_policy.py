#!/usr/bin/env python3
"""Scan all tracked text files for fixed 10,000-person population ceiling logic."""
import json
import re
import subprocess
from pathlib import Path

NUM = re.compile(r"(?<!\d)(?:10,000|10000|10_000)(?!\d)", re.I)
POP = re.compile(r"\b(population|living people|living person|residents?|police population|people count|person count)\b", re.I)
CAP = re.compile(r"\b(cap|ceiling|maximum|limit|threshold|hard[- ]?stop|at capacity|admission cap)\b", re.I)
SYMBOL = re.compile(r"population_counter_living_included_check|enforce_population_cap|population_cap_guard|adjusted_count\s*>\s*10000", re.I)
EXT = {".md",".py",".sql",".json",".jsonc",".yml",".yaml",".ts",".tsx",".js",".mjs",".sh",".toml",".ini",".txt",".csv",".html",".css"}

def main():
    paths = subprocess.check_output(["git","ls-files","-z"], text=True).split("\0")
    findings, scanned = [], 0
    for name in filter(None, paths):
        p = Path(name)
        if p.suffix.lower() not in EXT:
            continue
        try:
            lines = p.read_text(encoding="utf-8").splitlines()
        except (UnicodeDecodeError, OSError):
            continue
        scanned += 1
        for i, line in enumerate(lines):
            context = lines[max(0,i-2):min(len(lines),i+3)]
            nearby = "\n".join(context)
            if (NUM.search(nearby) and POP.search(nearby) and CAP.search(nearby)) or (POP.search(line) and CAP.search(line)) or SYMBOL.search(nearby):
                findings.append({"path":name,"line":i+1,"text":line.strip()[:500],
                    "classification_hint":"historical" if re.search(r"archive|historical|evidence|superseded",name,re.I) else "active_or_current",
                    "context":[x.strip()[:500] for x in context]})
    unique, seen = [], set()
    for f in findings:
        key=(f["path"],f["line"])
        if key not in seen:
            seen.add(key); unique.append(f)
    report={"policy":"No fixed 10,000-person population ceiling","branch":subprocess.check_output(["git","branch","--show-current"],text=True).strip(),"tracked_text_files_scanned":scanned,"finding_count":len(unique),"findings":unique}
    out=Path("build/population-policy-audit"); out.mkdir(parents=True,exist_ok=True)
    (out/"population-cap-audit.json").write_text(json.dumps(report,indent=2,ensure_ascii=False)+"\n",encoding="utf-8")
    print(json.dumps({k:report[k] for k in ("policy","branch","tracked_text_files_scanned","finding_count")},indent=2))
    for f in unique:
        print(f'{f["classification_hint"]}: {f["path"]}:{f["line"]}: {f["text"]}')
if __name__=="__main__":
    main()
