from pathlib import Path
import sys,json,time,gzip,tempfile
ROOT=Path(__file__).resolve().parents[2]
sys.path.insert(0,str(ROOT.parent/'gurobi14-audit'))
import gurobipy as gp
out=ROOT/'experiments/gurobi-rcpp/overnight-results'
info=json.loads((out/'g30a-reproducer.json').read_text())
try:
    env=gp.Env(empty=True);env.setParam('OutputFlag',0);env.start()
    # Gurobi on Windows may require an external gzip program. Decompress natively.
    with tempfile.TemporaryDirectory() as tmp:
        plain=Path(tmp)/'g30a.mps'
        plain.write_bytes(gzip.decompress((out/'g30a-reproducer.mps.gz').read_bytes()))
        model=gp.read(str(plain),env)
    for k,v in info['params'].items():model.setParam(k,v)
    model.setParam('TimeLimit',180)
    variables=model.getVars()
    for i,x in zip(info['columns'],info['initial']):variables[i].Start=x
    model.optimize()
    result={'version':list(gp.gurobi.version()),'status':model.Status,'objective':model.ObjVal if model.SolCount else None,
      'bound':model.ObjBound,'seconds':model.Runtime,'oracle':info['oracle_cost']}
    assert model.ObjBound<=info['oracle_cost']+1e-5
except gp.GurobiError as e:
    result={'version':list(gp.gurobi.version()),'error':str(e)}
(out/'gurobi14-validation.json').write_text(json.dumps(result,indent=2))
print(result)
