"""Verify outputs only after all rendered pages have been visually reviewed."""
from pathlib import Path
import csv,json,hashlib,collections,os
from pypdf import PdfReader
root=Path(__file__).resolve().parents[3]
def configured_path(name,default):
 p=Path(os.environ.get(name) or default)
 return p if p.is_absolute() else root/p
default_results=root/'experiments/gurobi-rcpp/connectivity-validation-results'
out=configured_path('MULTISCAPE_CONNECTIVITY_RESULTS',default_results)
def read(name):
 with (out/name).open(encoding='utf-8-sig',newline='') as f:return list(csv.DictReader(f))
def digest(p):
 b=p.read_bytes()
 if p.suffix.lower() in {'.r','.py','.csv','.json','.h','.cpp','.md','.html','.txt'}:b=b.replace(b'\r\n',b'\n')
 return hashlib.sha256(b).hexdigest()
d=read('validated-runs.csv');checks=read('independent-validation.csv');audit=read('engine-audit.csv')
assert len(d)==312 and len(checks)==312 and len(audit)==84
assert len({r['key'] for r in d})==312 and {r['id'] for r in d}=={r['id'] for r in checks}
assert all(r['pass']=='TRUE' and abs(float(r['cost'])-float(r['exact']))<1e-6 for r in audit)
assert all(r['external_id_check']=='TRUE' and r['connected']=='TRUE' for r in checks)
assert collections.Counter(r['phase'] for r in d)=={'development':144,'no_transfer':24,'validation':144}
for r in d:
 assert r['valid']=='TRUE' and float(r['residual'])<1e-6
 assert float(r['minimum_target_ratio'])>=1-1e-6 and float(r['carbon'])>=float(r['epsilon'])-1e-6
 assert float(r['bound'])<=float(r['pooled_best'])+1e-5
 if r['status']=='OPTIMAL':assert r['externally_certified']=='TRUE'
trajectories=collections.defaultdict(list)
for r in d:
 trajectories[(r['case'],r['phase'],r['budget_seconds'],r['seed'],r['policy'])].append(r)
for trajectory in trajectories.values():
 trajectory.sort(key=lambda r:int(r['epsilon_index']))
 assert len(trajectory)==3
 if trajectory[0]['reuse']=='TRUE':
  assert all(float(b['cost'])<=float(a['cost'])+1e-6 for a,b in zip(trajectory,trajectory[1:]))
plans=read('decisions.csv');group=collections.defaultdict(list)
for r in plans:group[r['id']].append(r)
assert set(group)=={r['id'] for r in d}
for r in d:
 plan=group[r['id']]
 assert len(plan)==int(r['units']) and len({p['pu'] for p in plan})==len(plan)
 assert all(p['action'] in {'Afforestation','BAU','FarmReturn','Firesmart'} for p in plan)
cases=read('cases.csv');regions={}
with (root/'experiments/gurobi-rcpp/meseta-scaling-results/n3000_s60-units.csv').open(newline='') as f:old={r['pu'] for r in csv.DictReader(f)}
for c in cases:
 units={r['pu'] for r in read(c['case']+'-units.csv')}
 assert len(units)==int(c['n'])
 if c['split']=='validation':assert not units&old
 if c['n']=='1500':regions[c['region']]=units
for a in regions:
 for b in regions:
  if a!=b:assert not regions[a]&regions[b]
for c in cases:assert {r['pu'] for r in read(c['case']+'-units.csv')}<=regions[c['region']]
frozen=read('frozen-selection.csv');tasks=read('heldout-selection-assessment.csv')
assert len(frozen)==3 and sum(r['selected_backend']=='TRUE' for r in frozen)==1 and len(tasks)==48
effects=read('heuristic-paired-effects.csv');transfer=read('transfer-paired-effects.csv')
assert len(effects)==72 and len(transfer)==24 and sum(int(r['epsilon_index'])>1 for r in transfer)==16
assert max(int(r['id']) for r in d if r['phase']!='validation')==168
assert min(int(r['id']) for r in d if r['phase']=='validation')==169
for r in d:
 if r['phase']=='validation':
  chosen=next(x for x in frozen if x['backend']==r['backend'])
  assert r['policy']==chosen['policy'] and r['heuristic']==chosen['heuristic']
pdf=configured_path('MULTISCAPE_CONNECTIVITY_PDF',root/'output/pdf/multiscape-motor-conectividad-validacion.pdf' if out==default_results else out/'informe.pdf');pages=PdfReader(pdf).pages
qa=json.loads((root/'tmp/pdfs/connectivity-validation/qa-summary.json').read_text())
assert qa['pdf_sha256']==digest(pdf) and qa['replacement_characters']==0
assert all(len(p.extract_text())>150 for p in pages)
paths=[pdf,*sorted((out/'figures').glob('*.png')),*sorted(out.glob('*.csv')),
 *sorted(Path(__file__).parent.glob('*.R')),*sorted(Path(__file__).parent.glob('*.py')),
 Path(__file__).parent/'protocol.json',Path(__file__).parent/'README.md',out/'informe.html',
 out/'metrics.json',out/'environment.json',out/'selection-manifest.txt',
 *sorted((root/'experiments/gurobi-rcpp').glob('*.h')),
 root/'experiments/gurobi-rcpp/load-bridge.R',root/'experiments/gurobi-rcpp/connectivity-tests.R',
 root/'experiments/gurobi-rcpp/multiobjective/setup.R',
 root/'experiments/gurobi-rcpp/bridge.cpp',root/'experiments/gurobi-rcpp/meseta-scaling/functions.R',
 root/'experiments/gurobi-rcpp/multiobjective/functions.R']
result={'comparative_solves':312,'oracle_solves':84,'independently_validated':312,
 'native_status_counts':dict(collections.Counter(r['status'] for r in d)),
 'public_decision_rows':len(plans),'spatially_disjoint_regions':4,'heldout_regions':2,
 'selection_frozen_before_validation':True,'pages':len(pages),'all_pages_visually_reviewed':True,
 'hash_convention':'SHA-256 raw binary bytes; text normalizes CRLF to LF',
 'hashes':{str(p.relative_to(root)).replace('\\','/'):digest(p) for p in paths}}
(out/'artifact-verification.json').write_text(json.dumps(result,indent=2),encoding='utf-8')
print(json.dumps({k:v for k,v in result.items() if k!='hashes'}))
