"""Check report/data consistency and record the reviewed artifact hashes."""
from pathlib import Path
import csv,json,hashlib
from pypdf import PdfReader
root=Path(__file__).resolve().parents[3];out=root/'experiments/gurobi-rcpp/prioritizr-results'
def read(name):
 with (out/name).open(encoding='utf-8-sig',newline='') as f:return list(csv.DictReader(f))
def digest(p):return hashlib.sha256(p.read_bytes()).hexdigest()
d=read('runs.csv');native=[r for r in d if r['method']=='prioritizr_native'];exact=[r for r in d if r['method']!='prioritizr_native']
assert len(d)==230 and len(exact)==184 and len(native)==46
for r in exact:
 assert r['status']=='OPTIMAL' and r['plan_valid']=='TRUE' and r['classification']=='same_optimum'
 assert abs(float(r['cost'])-float(r['reference_cost']))<1e-6
 assert float(r['bound'])<=float(r['reference_cost'])+1e-6
for r in d:
 assert r['overshoot']=='FALSE'
 if r['plan_valid']=='TRUE':assert float(r['residual'])<1e-6 and float(r['carbon'])>=float(r['epsilon'])-1e-6
assert sum(r['classification']=='same_optimum' for r in native)==3
assert sum(r['classification']=='higher_restricted_optimum' for r in native)==31
assert sum(r['classification']=='false_infeasible_for_intended_problem' for r in native)==12
a=read('fixed-plan-audit.csv');b=read('exact-replacement-audit.csv')
assert len(a)==1184 and len(b)==888 and all(r['pass']=='TRUE' for r in b)
assert sum(r['admitted']=='TRUE' for r in a if r['permutation']=='identity')==69
public=read('public-reproducer.csv')
assert [r['status'] for r in public]==['INFEASIBLE','OPTIMAL'] and float(public[1]['objective'])==2
pdf=root/'output/pdf/multiscape-prioritizr-callbacks-comparacion.pdf';pages=PdfReader(pdf).pages
qa=json.loads((root/'tmp/pdfs/prioritizr/qa-summary.json').read_text())
assert len(pages)==7 and all(len(p.extract_text())>150 for p in pages)
assert qa['pdf_sha256']==digest(pdf) and qa['replacement_characters']==0
paths=[pdf,*sorted((out/'figures').glob('*.png')),*sorted(out.glob('*.csv')),
 *sorted(Path(__file__).parent.glob('*.R')),*sorted(Path(__file__).parent.glob('*.py')),
 out/'tiny-reproducer.rds',root/'experiments/gurobi-rcpp/bridge.cpp']
result={'comparative_solves':230,'exact_optimum_matches':184,'fixed_plan_checks':2072,
 'public_two_unit_reproducer_verified':True,'public_reproducer_excluded_from_Gurobi14_timings':True,
 'all_pdf_pages_visually_reviewed':True,'pdf_pages':7,'visual_review_date':'2026-12-02',
 'hashes':{str(p.relative_to(root)).replace('\\','/'):digest(p) for p in paths}}
(out/'artifact-verification.json').write_text(json.dumps(result,indent=2),encoding='utf-8')
print(json.dumps({k:v for k,v in result.items() if k!='hashes'}))
