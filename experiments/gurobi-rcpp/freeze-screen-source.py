"""Recover and verify the exact initial-screen bridge before optional repair additions."""
from pathlib import Path
import hashlib,json
base=Path(__file__).resolve().parent
source=(base/'bridge.cpp').read_text(encoding='utf-8')
source=source.replace('  bool mandatory_representative = false;\n','')
source=source.replace('      recorder.mandatory_representative=config.containsElementNamed("mandatory_representative") && as<bool>(config["mandatory_representative"]);\n','')
source=source.replace('''    int representative=components[k][0];
    if(log.mandatory_representative) for(int v:components[k]) if(log.mandatory[v]) {
      representative=v;break;
    }
    index.push_back(log.columns[representative]); value.push_back(-1);
''','    index.push_back(log.columns[components[k][0]]); value.push_back(-1);\n')
blocks=[
 '#include <functional>\n',
 '  bool repair = false;\n  double repair_interval = 2, last_repair = -1e20, repair_seconds = 0;\n  int repair_proposals = 0;\n  std::vector<int> allowed, mandatory;\n',
 '#include "repair-heuristic.h"\n',
 '''    if(log.repair && event.cuts) {
      auto repair_begun=std::chrono::steady_clock::now();
      code=repair_connectivity(log,cbdata,event.seconds);
      log.repair_seconds+=std::chrono::duration<double>(std::chrono::steady_clock::now()-repair_begun).count();
      if(code) { log.error=code;return 1; }
    }
''',
 '''      recorder.repair=config.containsElementNamed("repair") && as<bool>(config["repair"]);
      if(config.containsElementNamed("repair_interval")) recorder.repair_interval=as<double>(config["repair_interval"]);
      if(!std::isfinite(recorder.repair_interval) || recorder.repair_interval<.1) stop("repair_interval must be finite and at least 0.1 seconds");
      recorder.allowed.resize(vertices);recorder.mandatory.resize(vertices);
      for(int j=0;j<vertices;++j) {
        recorder.allowed[j]=ub[recorder.columns[j]]>.5;
        recorder.mandatory[j]=lb[recorder.columns[j]]>.5;
      }
''',
 '''  double peak_memory=NA_REAL;
  if(GRBgetdblattr(rawmodel,"MaxMemUsed",&peak_memory)!=0) peak_memory=NA_REAL;
  out["max_memory_gb"]=peak_memory;
''',
 '    out["repair_seconds"]=recorder.repair_seconds;\n    out["repair_proposals"]=recorder.repair_proposals;\n'
]
for block in blocks:
    assert source.count(block)==1,block[:70]
    source=source.replace(block,'',1)
manifest=json.loads((base/'overnight-results/source-hashes.json').read_text(encoding='utf-8-sig'))
expected=next(z['Hash'].lower() for z in manifest if z['Path'].endswith('bridge.cpp'))
data=source.encode('utf-8')
if hashlib.sha256(data).hexdigest()!=expected:
    data=source.replace('\n','\r\n').encode('utf-8')
assert hashlib.sha256(data).hexdigest()==expected,(hashlib.sha256(data).hexdigest(),expected)
out=base/'snapshots/bridge-screen.cpp';out.parent.mkdir(exist_ok=True)
out.write_bytes(data)
print('Exact screen source recovered and SHA256 verified:',out)
