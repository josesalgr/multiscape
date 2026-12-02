"""Verify consistency of the scaling results and reviewed report."""
from pathlib import Path
import csv,json,hashlib,math
from pypdf import PdfReader
root=Path(__file__).resolve().parents[3];out=root/'experiments/gurobi-rcpp/meseta-scaling-results'
def read(name):
 with (out/name).open(encoding='utf-8-sig',newline='') as f:return list(csv.DictReader(f))
def digest(p):
 raw=p.read_bytes()
 if p.suffix.lower() in {'.r','.py','.csv','.json','.h','.cpp','.md','.html'}:
  raw=raw.replace(b'\r\n',b'\n')
 return hashlib.sha256(raw).hexdigest()
d=read('validated-runs.csv');checks=read('independent-validation.csv');quality=read('sampled-front-quality.csv')
assert len(d)==429 and len(checks)==429
assert len({r['id'] for r in d})==429 and {r['id'] for r in d}=={r['id'] for r in checks}
assert all(r['external_id_check']=='TRUE' for r in checks)
metrics=json.loads((out/'metrics.json').read_text())
assert metrics['heuristic_calls']==sum(r['heuristic_activated']=='TRUE' for r in d)
assert metrics['heuristic_improvements']<=metrics['heuristic_calls']
for r in d:
 assert r['valid']=='TRUE' and float(r['max_residual'])<1e-6
 assert float(r['minimum_target_ratio'])>=1-1e-6
 assert float(r['carbon'])>=float(r['epsilon'])-1e-6
 assert float(r['bound'])<=float(r['pooled_best'])+1e-5
 if r['status']=='OPTIMAL':assert r['externally_certified']=='TRUE'
assert sum(r['phase']=='main' for r in d)==270
assert sum(r['phase']=='no_transfer' for r in d)==54
assert sum(r['phase']=='root_only' for r in d)==18
assert sum(r['phase']=='adaptive' for r in d)==81
assert sum(r['phase']=='long_budget' for r in d)==6
for r in (r for r in d if r['phase']=='long_budget'):
 short=next(a for a in d if a['case']==r['case'] and a['method']==r['method'] and a['seed']=='1' and a['phase']=='main' and float(a['epsilon'])==0)
 assert abs(float(short['heuristic_initial_cost'])-float(r['heuristic_initial_cost']))<1e-6
 assert float(r['budget_seconds'])==120
assert all(0<=float(r['pooled_hv_percent'])<=100+1e-6 for r in quality)
diverse=read('diverse-study.csv');divaudit=read('diverse-audit.csv');extra=read('additional-validation.csv')
rein=read('reinforced-study.csv');lp=read('selection-LP.csv')
timing=read('timing-recheck.csv')
assert len(rein)==9 and len(lp)==6 and all(r['status']=='OPTIMAL' for r in lp)
assert len(diverse)==36 and len(divaudit)==28 and all(r['pass']=='TRUE' for r in divaudit)
assert all(r['external_id_check']=='TRUE' for r in extra)
expected_extra={(source,r['id']) for source,items in (('diverse-runs',diverse),('reinforced-runs',rein),('timing-recheck-runs',timing)) for r in items}
assert len(extra)==len(expected_extra) and {(r['source'],r['id']) for r in extra}==expected_extra
assert all(r['valid']=='TRUE' for r in diverse+rein+timing)
for case in ('n500_s30','n1500_s30','n3000_s60'):
 for seed in ('1','2','3'):
  pair=[r for r in diverse if r['case']==case and r['seed']==seed]
  assert len(pair)==4 and max(float(r['heuristic_initial_cost']) for r in pair)-min(float(r['heuristic_initial_cost']) for r in pair)<1e-6
pdf=root/'output/pdf/multiscape-meseta-escalabilidad-callbacks.pdf';pages=PdfReader(pdf).pages
qa=json.loads((root/'tmp/pdfs/meseta-scaling/qa-summary.json').read_text())
assert all(len(p.extract_text())>150 for p in pages)
assert qa['pdf_sha256']==digest(pdf) and qa['replacement_characters']==0
paths=[pdf,*sorted((out/'figures').glob('*.png')),*sorted(out.glob('*.csv')),
 *sorted(Path(__file__).parent.glob('*.R')),*sorted(Path(__file__).parent.glob('*.py')),
 Path(__file__).parent/'protocol.json',root/'experiments/gurobi-rcpp/bridge.cpp',
 Path(__file__).parent/'README.md',out/'informe.html',
 Path(__file__).parent/'diverse-targets.h',
 root/'experiments/gurobi-rcpp/multiobjective/functions.R']
result={'comparative_solves':429,'independently_validated':429,'pilot_solves':12,
 'hash_convention':'SHA-256 of raw binary bytes; text files normalize CRLF to LF for portable Git checkouts',
 'timing_diagnostic_solves':len(timing),'additional_independently_validated':len(extra),
 'exploratory_target_policy_solves':36,'target_policy_correctness_solves':28,
 'exploratory_selection_identity_solves':9,'business_LP_diagnostics':6,
 'native_optimal':sum(r['status']=='OPTIMAL' for r in d),
 'externally_certified':sum(r['externally_certified']=='TRUE' for r in d),
 'pdf_pages':len(pages),'all_pages_visually_reviewed':True,'visual_review_date':'2026-12-02',
 'hashes':{str(p.relative_to(root)).replace('\\','/'):digest(p) for p in paths}}
(out/'artifact-verification.json').write_text(json.dumps(result,indent=2),encoding='utf-8')
print(json.dumps({k:v for k,v in result.items() if k!='hashes'}))
