"""Check final data provenance and record the visually reviewed artifact hashes."""
from pathlib import Path
import csv,json,hashlib,math
from pypdf import PdfReader
root=Path(__file__).resolve().parents[3]
out=root/'experiments/gurobi-rcpp/multiobjective-results'
def read(name):
    with (out/name).open(encoding='utf-8-sig',newline='') as f:return list(csv.DictReader(f))
def digest(path):return hashlib.sha256(path.read_bytes()).hexdigest()
final=read('runs.csv');first=read('initial-runs.csv');again=read('recheck-runs.csv');meseta=read('meseta-runs.csv')
assert len(final)==111 and len(first)==111 and len(again)==45 and len(meseta)==27
for r in final:
    source=(first if r['timing_pass']=='initial' else again)[int(r['source_id'])-1]
    for key in ('case','seed','epsilon_index','epsilon','method','status','cost','carbon','wall_seconds'):
        assert r[key]==source[key],(r['id'],key)
    assert r['valid']=='TRUE' and r['status']=='OPTIMAL'
    assert float(r['carbon'])>=float(r['epsilon'])-1e-6
    assert float(r['bound'])<=float(r['cost'])+1e-6
    assert float(r['wall_seconds'])<=float(r['budget_seconds'])+1
for r in meseta:
    assert r['valid']=='TRUE' and r['status']=='OPTIMAL'
    assert abs(float(r['cost'])-{39.:83.9,41.5:87.2,44.:89.4}[float(r['epsilon'])])<1e-6
lex=read('lexicographic-reference.csv')
assert len(lex)==17 and all(r['certified_Pareto']=='TRUE' for r in lex)
pdf=root/'output/pdf/multiscape-multiobjetivo-callbacks-informe.pdf'
pages=PdfReader(pdf).pages
assert len(pages)==8 and all(len(p.extract_text())>150 for p in pages)
qa=json.loads((root/'tmp/pdfs/multiobjective/qa-summary.json').read_text())
assert qa['pdf_sha256']==digest(pdf) and qa['replacement_characters']==0
paths=[pdf,*sorted((out/'figures').glob('*.png')),*sorted(Path(__file__).parent.glob('*.R')),
 *sorted(Path(__file__).parent.glob('*.py')),
 root/'experiments/gurobi-rcpp/bridge.cpp',root/'experiments/gurobi-rcpp/repair-heuristic.h']
result={'final_comparison_runs':len(final)+len(meseta),'valid_and_optimal':True,
 'initial_runs_retained':len(first),'recheck_runs_retained':len(again),
 'pdf_pages':len(pages),'all_pages_visually_reviewed':True,
 'visual_review_date':'2026-12-02','hashes':{str(p.relative_to(root)).replace('\\','/'):digest(p) for p in paths}}
(out/'artifact-verification.json').write_text(json.dumps(result,indent=2),encoding='utf-8')
print(json.dumps({k:v for k,v in result.items() if k!='hashes'}))
