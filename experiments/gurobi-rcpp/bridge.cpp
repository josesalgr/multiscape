#include <Rcpp.h>
#include <gurobi_c.h>
#include <memory>
#include <cmath>
#include <queue>
#include <algorithm>
#include <chrono>
#include <functional>
using namespace Rcpp;

// C API avoids the compiler-specific ABI of Gurobi's C++ libraries.
struct EnvDelete { void operator()(GRBenv* p) const { GRBfreeenv(p); } };
struct ModelDelete { void operator()(GRBmodel* p) const { GRBfreemodel(p); } };
void checked(int code, GRBenv* env) {
  if (code) stop("Gurobi error %d: %s", code, env ? GRBgeterrormsg(env) : "environment creation failed");
}

struct MipsolEvent {
  double seconds, objective, bound, nodes, recomputed;
  int solution_count;
  int components = 0, cuts = 0;
};
struct MipsolRecorder {
  std::vector<MipsolEvent> events;
  std::vector<MipsolEvent> progress;
  double last_progress = -1;
  std::vector<double> objective, candidate;
  double constant = 0;
  int error = 0;
  int seen = 0;
  int dropped = 0;
  bool connectivity = false;
  int root = 0, cuts = 0, rejected = 0;
  std::vector<int> columns;
  std::vector<std::vector<int>> adjacency;
  bool fractional = false;
  int node_calls = 0, fractional_cuts = 0, mincut_calls = 0;
  bool root_only = false, reuse_network = false;
  int target_limit = 0;
  double fractional_seconds = 0, lazy_seconds = 0;
  bool repair = false;
  bool mandatory_representative = false;
  double repair_interval = 2, last_repair = -1e20, repair_seconds = 0;
  int repair_proposals = 0;
  std::vector<int> allowed, mandatory;
};
#include "repair-heuristic.h"

// Dinic on a split-vertex network. Residual capacities are native doubles.
struct CutNetwork {
  struct Edge { int to, reverse; double capacity; };
  std::vector<std::vector<Edge>> graph;
  std::vector<int> level, next;
  explicit CutNetwork(int n): graph(n),level(n),next(n) {}
  void add(int from,int to,double capacity) {
    Edge forward{to,static_cast<int>(graph[to].size()),capacity};
    Edge reverse{from,static_cast<int>(graph[from].size()),0};
    graph[from].push_back(forward); graph[to].push_back(reverse);
  }
  bool levels(int source,int target) {
    std::fill(level.begin(),level.end(),-1); std::queue<int> queue;
    level[source]=0; queue.push(source);
    while(!queue.empty()) {
      int v=queue.front(); queue.pop();
      for(const auto& edge:graph[v]) if(edge.capacity>1e-10 && level[edge.to]<0) {
        level[edge.to]=level[v]+1; queue.push(edge.to);
      }
    }
    return level[target]>=0;
  }
  double send(int v,int target,double amount) {
    if(v==target) return amount;
    for(int& k=next[v];k<static_cast<int>(graph[v].size());++k) {
      Edge& edge=graph[v][k];
      if(edge.capacity<=1e-10 || level[edge.to]!=level[v]+1) continue;
      double sent=send(edge.to,target,std::min(amount,edge.capacity));
      if(sent>1e-10) {
        edge.capacity-=sent; graph[edge.to][edge.reverse].capacity+=sent;
        return sent;
      }
    }
    return 0;
  }
  double flow(int source,int target,double limit) {
    double total=0;
    while(total<limit-1e-10 && levels(source,target)) {
      std::fill(next.begin(),next.end(),0);
      while(total<limit-1e-10) {
        double sent=send(source,target,limit-total);
        if(sent<=1e-10) break;
        total+=sent;
      }
    }
    return total;
  }
  std::vector<int> reachable(int source) {
    std::vector<int> mark(graph.size(),0), queue(1,source); mark[source]=1;
    for(size_t k=0;k<queue.size();++k) for(const auto& edge:graph[queue[k]])
      if(edge.capacity>1e-10 && !mark[edge.to]) { mark[edge.to]=1; queue.push_back(edge.to); }
    return mark;
  }
};
struct VertexCut { double capacity; std::vector<int> nodes; };
void reset_split_network(CutNetwork& network,const std::vector<double>& x) {
  int n=x.size();
  for(int v=0;v<2*n;++v) for(auto& edge:network.graph[v]) {
    edge.capacity = (v%2==0 && edge.to==v+1) ? std::max(0.0,std::min(1.0,x[v/2])) :
      ((v%2==1 && edge.to%2==0 && edge.to!=v-1) ? n+1.0 : 0.0);
  }
}
VertexCut reused_vertex_cut(CutNetwork& network,const std::vector<double>& x,int root,int target,double limit) {
  reset_split_network(network,x);
  VertexCut cut{network.flow(2*root+1,2*target,limit),{}};
  if(cut.capacity<limit-1e-7) {
    auto reached=network.reachable(2*root+1);
    for(int j=0;j<static_cast<int>(x.size());++j) if(reached[2*j] && !reached[2*j+1]) cut.nodes.push_back(j);
  }
  return cut;
}
VertexCut vertex_cut(const std::vector<double>& x,
                     const std::vector<std::vector<int>>& adjacency,
                     int root,int target,double limit) {
  int n=x.size(); CutNetwork network(2*n);
  for(int v=0;v<n;++v) {
    network.add(2*v,2*v+1,std::max(0.0,std::min(1.0,x[v])));
    for(int j:adjacency[v]) network.add(2*v+1,2*j,n+1.0);
  }
  // Source is root-out and sink target-in: neither terminal can be cut.
  VertexCut cut{network.flow(2*root+1,2*target,limit),{}};
  if(cut.capacity<limit-1e-7) {
    auto reached=network.reachable(2*root+1);
    for(int j=0;j<n;++j) if(reached[2*j] && !reached[2*j+1]) cut.nodes.push_back(j);
  }
  return cut;
}

// Diagnostic entry point exercises exactly the min-cut routine used by MIPNODE.
// [[Rcpp::export]]
List rooted_vertex_cut(NumericVector selection,IntegerMatrix edges,int root,int target,bool reuse=false) {
  int n=selection.size();
  if(root<1 || root>n || target<1 || target>n || root==target || edges.ncol()!=2)
    stop("Invalid cut diagnostic input");
  std::vector<double> x(selection.begin(),selection.end());
  std::vector<std::vector<int>> adjacency(n);
  for(double value:x) if(!std::isfinite(value) || value<0 || value>1) stop("Invalid fractional selection");
  for(int k=0;k<edges.nrow();++k) {
    if(edges(k,0)<1 || edges(k,0)>n || edges(k,1)<1 || edges(k,1)>n) stop("Invalid diagnostic edge");
    int i=edges(k,0)-1,j=edges(k,1)-1;
    if(i==j) stop("Diagnostic self edge");
    adjacency[i].push_back(j); adjacency[j].push_back(i);
  }
  VertexCut cut;
  if(reuse) {
    CutNetwork network(2*n);
    for(int v=0;v<n;++v) {
      network.add(2*v,2*v+1,0);
      for(int j:adjacency[v]) network.add(2*v+1,2*j,n+1.0);
    }
    // Reset twice to test restoration after an earlier residual flow.
    reused_vertex_cut(network,x,root-1,target-1,n+1.0);
    cut=reused_vertex_cut(network,x,root-1,target-1,n+1.0);
  } else cut=vertex_cut(x,adjacency,root-1,target-1,n+1.0);
  IntegerVector nodes(cut.nodes.size());
  for(size_t k=0;k<cut.nodes.size();++k) nodes[k]=cut.nodes[k]+1;
  return List::create(_["capacity"]=cut.capacity,_["nodes"]=nodes);
}

int separate_fractional(MipsolRecorder& log,void* cbdata) {
  ++log.node_calls;
  int status=0,code=GRBcbget(cbdata,GRB_CB_MIPNODE,GRB_CB_MIPNODE_STATUS,&status);
  if(code || status!=GRB_OPTIMAL) return code;
  if(log.root_only) {
    double nodes=0;
    code=GRBcbget(cbdata,GRB_CB_MIPNODE,GRB_CB_MIPNODE_NODCNT,&nodes);
    if(code || nodes>0) return code;
  }
  code=GRBcbget(cbdata,GRB_CB_MIPNODE,GRB_CB_MIPNODE_REL,log.candidate.data());
  if(code) return code;
  int n=log.columns.size(); std::vector<double> x(n); std::vector<int> order;
  for(int j=0;j<n;++j) {
    x[j]=log.candidate[log.columns[j]];
    if(j!=log.root && x[j]>1e-6) order.push_back(j);
  }
  std::stable_sort(order.begin(),order.end(),[&](int a,int b){return x[a]>x[b];});
  int added=0;
  int tested=0;
  std::unique_ptr<CutNetwork> reused;
  if(log.reuse_network) {
    reused.reset(new CutNetwork(2*n));
    for(int v=0;v<n;++v) {
      reused->add(2*v,2*v+1,0);
      for(int j:log.adjacency[v]) reused->add(2*v+1,2*j,n+1.0);
    }
  }
  for(int target:order) {
    if(log.target_limit>0 && tested++>=log.target_limit) break;
    ++log.mincut_calls;
    VertexCut cut;
    if(reused) {
      // Reuse allocations/topology across sinks; reset residuals before each flow.
      cut=reused_vertex_cut(*reused,x,log.root,target,x[target]);
    } else cut=vertex_cut(x,log.adjacency,log.root,target,x[target]);
    if(cut.capacity>=x[target]-1e-6) continue;
    double lhs=0; std::vector<int> index; std::vector<double> value;
    for(int j:cut.nodes) { lhs+=x[j]; index.push_back(log.columns[j]); value.push_back(1); }
    if(lhs>=x[target]-1e-6) continue;
    index.push_back(log.columns[target]); value.push_back(-1);
    code=GRBcbcut(cbdata,index.size(),index.data(),value.data(),GRB_GREATER_EQUAL,0);
    if(code) return code;
    ++log.fractional_cuts;
    if(++added>=10) break; // Bound work per callback; MIPSOL remains mandatory.
  }
  return 0;
}

// For each selected component C not containing the locked-in root, add
// sum{x_j: j in external vertex boundary(C)} >= x_v for a selected v in C.
// Valid for every connected selection containing the root, even if v is dropped.
int separate_connectivity(MipsolRecorder& log, void* cbdata, MipsolEvent& event) {
  int n=log.columns.size();
  std::vector<int> label(n,-1), queue;
  std::vector<std::vector<int>> components;
  for (int v=0;v<n;++v) {
    if (label[v]>=0 || log.candidate[log.columns[v]]<=0.5) continue;
    int id=components.size(); queue.clear(); queue.push_back(v); label[v]=id;
    for (size_t k=0;k<queue.size();++k) for (int j:log.adjacency[queue[k]])
      if(label[j]<0 && log.candidate[log.columns[j]]>0.5) {
        label[j]=id; queue.push_back(j);
      }
    components.push_back(queue);
  }
  event.components=components.size();
  for (size_t k=0;k<components.size();++k) {
    if(label[log.root]==static_cast<int>(k)) continue;
    std::vector<int> index, marked(n,0); std::vector<double> value;
    for (int v:components[k]) for (int j:log.adjacency[v])
      if(label[j]!=static_cast<int>(k) && !marked[j]) {
        marked[j]=1; index.push_back(log.columns[j]); value.push_back(1);
      }
    int representative=components[k][0];
    if(log.mandatory_representative) for(int v:components[k]) if(log.mandatory[v]) {
      representative=v;break;
    }
    index.push_back(log.columns[representative]); value.push_back(-1);
    int code=GRBcblazy(cbdata,index.size(),index.data(),value.data(),GRB_GREATER_EQUAL,0);
    if(code) return code;
    ++event.cuts; ++log.cuts;
  }
  if(event.cuts) ++log.rejected;
  return 0;
}

// Only native C++ and Gurobi calls here: no R allocation, printing or R callback.
// Gurobi serializes callbacks for a synchronous GRBoptimize call.
int __stdcall record_mipsol_callback(GRBmodel*, void* cbdata, int where,
                                    void* userdata) noexcept {
  auto& log = *static_cast<MipsolRecorder*>(userdata);
  try {
    if(where==GRB_CB_MIP) {
      MipsolEvent e{};
      int code=GRBcbget(cbdata,where,GRB_CB_RUNTIME,&e.seconds);
      if(!code && e.seconds-log.last_progress>=1 && log.progress.size()<40000) {
        code=GRBcbget(cbdata,where,GRB_CB_MIP_OBJBST,&e.objective);
        if(!code) code=GRBcbget(cbdata,where,GRB_CB_MIP_OBJBND,&e.bound);
        if(!code) code=GRBcbget(cbdata,where,GRB_CB_MIP_NODCNT,&e.nodes);
        if(!code) { log.progress.push_back(e); log.last_progress=e.seconds; }
      }
      if(code) log.error=code;
      return code ? 1 : 0;
    }
    if(where==GRB_CB_MIPNODE && log.fractional) {
      auto begun=std::chrono::steady_clock::now();
      int code=separate_fractional(log,cbdata);
      log.fractional_seconds+=std::chrono::duration<double>(std::chrono::steady_clock::now()-begun).count();
      if(code) log.error=code;
      return code ? 1 : 0;
    }
    if(where!=GRB_CB_MIPSOL) return 0;
    ++log.seen;
    MipsolEvent event{};
    int code;
    if ((code=GRBcbget(cbdata,where,GRB_CB_RUNTIME,&event.seconds)) ||
        (code=GRBcbget(cbdata,where,GRB_CB_MIPSOL_OBJ,&event.objective)) ||
        (code=GRBcbget(cbdata,where,GRB_CB_MIPSOL_OBJBND,&event.bound)) ||
        (code=GRBcbget(cbdata,where,GRB_CB_MIPSOL_NODCNT,&event.nodes)) ||
        (code=GRBcbget(cbdata,where,GRB_CB_MIPSOL_SOLCNT,&event.solution_count)) ||
        (code=GRBcbget(cbdata,where,GRB_CB_MIPSOL_SOL,log.candidate.data()))) {
      log.error=code; return 1;
    }
    event.recomputed=log.constant;
    for (size_t j=0;j<log.candidate.size();++j)
      event.recomputed+=log.objective[j]*log.candidate[j];
    auto lazy_begun=std::chrono::steady_clock::now();
    if(log.connectivity && (code=separate_connectivity(log,cbdata,event))) {
      log.error=code; return 1;
    }
    log.lazy_seconds+=std::chrono::duration<double>(std::chrono::steady_clock::now()-lazy_begun).count();
    if(log.repair && event.cuts) {
      auto repair_begun=std::chrono::steady_clock::now();
      code=repair_connectivity(log,cbdata,event.seconds);
      log.repair_seconds+=std::chrono::duration<double>(std::chrono::steady_clock::now()-repair_begun).count();
      if(code) { log.error=code;return 1; }
    }
    // Truncating the recorder must never skip feasibility enforcement.
    if (log.events.size() >= 10000) { ++log.dropped; return 0; }
    log.events.push_back(event);
    return 0;
  } catch (...) {
    log.error=-1; return 1; // Never let an exception cross Gurobi's C boundary.
  }
}

// Experimental linear models only; all vectors must be supplied explicitly.
// [[Rcpp::export]]
List solve_gurobi_rcpp(List input, List params, bool record_mipsol = false,
                      Nullable<List> connectivity = R_NilValue) {
  CharacterVector fields = input.names();
  for (auto f : fields) {
    std::string key = as<std::string>(f);
    if (key != "A" && key != "obj" && key != "rhs" && key != "sense" &&
        key != "lb" && key != "ub" && key != "vtype" && key != "modelsense" &&
        key != "objcon" && key != "start") stop("Unsupported model field: %s", key.c_str());
  }
  S4 a(input["A"]);
  if (!a.is("dgCMatrix")) stop("A must be a dgCMatrix");
  IntegerVector dim = a.slot("Dim"), ap = a.slot("p"), ai = a.slot("i");
  NumericVector ax = a.slot("x"), obj = clone(as<NumericVector>(input["obj"]));
  NumericVector rhs = clone(as<NumericVector>(input["rhs"]));
  NumericVector lb = clone(as<NumericVector>(input["lb"]));
  NumericVector ub = clone(as<NumericVector>(input["ub"]));
  CharacterVector senses(input["sense"]), types(input["vtype"]);
  int n = dim[1], m = dim[0];
  if (obj.size()!=n || lb.size()!=n || ub.size()!=n || types.size()!=n ||
      rhs.size()!=m || senses.size()!=m) stop("Inconsistent model dimensions");
  std::vector<char> sense(m), vtype(n);
  for (int j=0; j<n; ++j) {
    std::string t = as<std::string>(types[j]);
    if (t.size()!=1 || std::string("BCI").find(t)==std::string::npos) stop("Unsupported variable type");
    vtype[j]=t[0];
    if (!R_finite(obj[j]) || R_IsNA(lb[j]) || R_IsNaN(lb[j]) ||
        R_IsNA(ub[j]) || R_IsNaN(ub[j]) || lb[j]>ub[j]) stop("Invalid objective or bounds");
    if (std::isinf(lb[j])) lb[j] = lb[j]>0 ? GRB_INFINITY : -GRB_INFINITY;
    if (std::isinf(ub[j])) ub[j] = ub[j]>0 ? GRB_INFINITY : -GRB_INFINITY;
  }
  for (int r=0; r<m; ++r) {
    std::string s = as<std::string>(senses[r]);
    if (s=="<" || s=="<=") sense[r]='<';
    else if (s==">" || s==">=") sense[r]='>';
    else if (s=="=" || s=="==") sense[r]='=';
    else stop("Unsupported constraint sense");
    if (!R_finite(rhs[r])) stop("Nonfinite rhs");
  }
  for (double v : ax) if (!R_finite(v)) stop("Nonfinite matrix coefficient");
  std::string direction = as<std::string>(input["modelsense"]);
  if (direction!="min" && direction!="max") stop("modelsense must be min or max");
  GRBenv* rawenv = nullptr;
  int err = GRBemptyenv(&rawenv);
  std::unique_ptr<GRBenv, EnvDelete> env(rawenv);
  checked(err, rawenv);
  checked(GRBsetintparam(rawenv, "OutputFlag", 0), rawenv);
  CharacterVector names = params.names();
  for (int k=0; k<params.size(); ++k) {
    if (Rf_length(params[k])!=1) stop("Parameters must be scalar");
    std::string key = as<std::string>(names[k]);
    std::string value = as<std::string>(as<CharacterVector>(Function("as.character")(params[k]))[0]);
    checked(GRBsetparam(rawenv, key.c_str(), value.c_str()), rawenv);
  }
  checked(GRBstartenv(rawenv), rawenv);
  GRBmodel* rawmodel = nullptr;
  err = GRBnewmodel(rawenv, &rawmodel, "rcpp_parity", 0, nullptr, nullptr, nullptr, nullptr, nullptr);
  std::unique_ptr<GRBmodel, ModelDelete> model(rawmodel);
  checked(err, rawenv);
  // Create rows first, then supply the sparse matrix by columns without densifying.
  std::vector<int> rowbeg(m,0);
  checked(GRBaddconstrs(rawmodel,m,0,rowbeg.data(),nullptr,nullptr,sense.data(),rhs.begin(),nullptr),rawenv);
  checked(GRBaddvars(rawmodel,n,ax.size(),ap.begin(),ai.begin(),ax.begin(),obj.begin(),lb.begin(),ub.begin(),vtype.data(),nullptr),rawenv);
  checked(GRBsetintattr(rawmodel,"ModelSense",direction=="min" ? 1 : -1),rawenv);
  if (input.containsElementNamed("objcon")) checked(GRBsetdblattr(rawmodel,"ObjCon",as<double>(input["objcon"])),rawenv);
  if (input.containsElementNamed("start")) {
    NumericVector start = clone(as<NumericVector>(input["start"]));
    if (start.size()!=n) stop("Inconsistent start dimensions");
    for (double& value : start) {
      if (R_IsNA(value) || R_IsNaN(value)) value=GRB_UNDEFINED;
      else if (!R_finite(value)) stop("Invalid start value");
    }
    checked(GRBupdatemodel(rawmodel),rawenv);
    checked(GRBsetdblattrarray(rawmodel,"Start",0,n,start.begin()),rawenv);
  }
  // Userdata remains alive throughout optimization and callback detachment.
  MipsolRecorder recorder;
  bool use_callback=record_mipsol || connectivity.isNotNull();
  if (connectivity.isNotNull()) {
    List config(connectivity.get());
    IntegerVector columns=as<IntegerVector>(config["columns"]);
    IntegerMatrix edges=as<IntegerMatrix>(config["edges"]);
    int root_id=as<int>(config["root"]);
    if(root_id==NA_INTEGER) stop("Invalid connectivity root");
    int vertices=columns.size(), root=root_id-1;
    if(vertices<1 || root<0 || root>=vertices || edges.ncol()!=2)
      stop("Invalid connectivity dimensions or root");
    recorder.columns.resize(vertices); recorder.adjacency.resize(vertices);
    std::vector<int> seen(n,0);
    for(int v=0;v<vertices;++v) {
      if(columns[v]==NA_INTEGER) stop("Invalid connectivity column");
      int col=columns[v]-1;
      if(col<0 || col>=n || seen[col] || vtype[col]!='B') stop("Connectivity columns must be distinct binary variables");
      seen[col]=1; recorder.columns[v]=col;
    }
    int rootcol=recorder.columns[root];
    if(lb[rootcol]!=1 || ub[rootcol]!=1) stop("Connectivity root must be fixed to one");
    for(int k=0;k<edges.nrow();++k) {
      if(edges(k,0)==NA_INTEGER || edges(k,1)==NA_INTEGER) stop("Invalid connectivity edge");
      int i=edges(k,0)-1,j=edges(k,1)-1;
      if(i<0 || i>=vertices || j<0 || j>=vertices || i==j) stop("Invalid connectivity edge");
      recorder.adjacency[i].push_back(j); recorder.adjacency[j].push_back(i);
    }
    recorder.root=root; recorder.connectivity=true;
    recorder.fractional=config.containsElementNamed("fractional") && as<bool>(config["fractional"]);
      recorder.repair=config.containsElementNamed("repair") && as<bool>(config["repair"]);
      recorder.mandatory_representative=config.containsElementNamed("mandatory_representative") && as<bool>(config["mandatory_representative"]);
      if(config.containsElementNamed("repair_interval")) recorder.repair_interval=as<double>(config["repair_interval"]);
      if(!std::isfinite(recorder.repair_interval) || recorder.repair_interval<.1) stop("repair_interval must be finite and at least 0.1 seconds");
      recorder.allowed.resize(vertices);recorder.mandatory.resize(vertices);
      for(int j=0;j<vertices;++j) {
        recorder.allowed[j]=ub[recorder.columns[j]]>.5;
        recorder.mandatory[j]=lb[recorder.columns[j]]>.5;
      }
      recorder.root_only=config.containsElementNamed("root_only") && as<bool>(config["root_only"]);
      recorder.reuse_network=config.containsElementNamed("reuse_network") && as<bool>(config["reuse_network"]);
      recorder.target_limit=config.containsElementNamed("target_limit") ? as<int>(config["target_limit"]) : 0;
      if(recorder.target_limit<0) stop("target_limit must be nonnegative");
    checked(GRBsetintparam(GRBgetenv(rawmodel),"LazyConstraints",1),rawenv);
    if(recorder.fractional) checked(GRBsetintparam(GRBgetenv(rawmodel),"PreCrush",1),rawenv);
  }
  if (use_callback) {
    recorder.objective.assign(obj.begin(),obj.end());
    recorder.candidate.resize(n);
    recorder.constant=input.containsElementNamed("objcon") ? as<double>(input["objcon"]) : 0;
    recorder.events.reserve(64);
    checked(GRBsetcallbackfunc(rawmodel,record_mipsol_callback,&recorder),rawenv);
  }
  err=GRBoptimize(rawmodel);
  if (use_callback) {
    // Detach while userdata still exists, including on an optimizer error.
    int detach=GRBsetcallbackfunc(rawmodel,nullptr,nullptr);
    if (recorder.error==-1) stop("Native MIPSOL recorder failed");
    checked(recorder.error,rawenv);
    checked(detach,rawenv);
  }
  checked(err,rawenv);
  int status=0, count=0;
  checked(GRBgetintattr(rawmodel,"Status",&status),rawenv);
  checked(GRBgetintattr(rawmodel,"SolCount",&count),rawenv);
  const char* statuses[] = {"UNKNOWN","LOADED","OPTIMAL","INFEASIBLE","INF_OR_UNBD","UNBOUNDED","CUTOFF","ITERATION_LIMIT","NODE_LIMIT","TIME_LIMIT","SOLUTION_LIMIT","INTERRUPTED","NUMERIC","SUBOPTIMAL","INPROGRESS","USER_OBJ_LIMIT","WORK_LIMIT","MEM_LIMIT"};
  List out = List::create(_["status"]=status>=0 && status<=17 ? statuses[status] : "UNKNOWN");
  double runtime=0;
  checked(GRBgetdblattr(rawmodel,"Runtime",&runtime),rawenv);
  out["runtime"]=runtime;
  out["solution_count"]=count;
  double bound=NA_REAL,nodes=NA_REAL,gap=NA_REAL;
  if(GRBgetdblattr(rawmodel,"ObjBound",&bound)!=0) bound=NA_REAL;
  if(GRBgetdblattr(rawmodel,"NodeCount",&nodes)!=0) nodes=NA_REAL;
  if(count>0 && GRBgetdblattr(rawmodel,"MIPGap",&gap)!=0) gap=NA_REAL;
  out["objbound"]=bound; out["nodecount"]=nodes; out["mipgap"]=gap;
  double peak_memory=NA_REAL;
  if(GRBgetdblattr(rawmodel,"MaxMemUsed",&peak_memory)!=0) peak_memory=NA_REAL;
  out["max_memory_gb"]=peak_memory;
  if (count>0) {
    NumericVector x(n); double value=0;
    checked(GRBgetdblattrarray(rawmodel,"X",0,n,x.begin()),rawenv);
    checked(GRBgetdblattr(rawmodel,"ObjVal",&value),rawenv);
    out["x"]=x; out["objval"]=value;
  }
  if (record_mipsol) {
    NumericVector pt(recorder.progress.size()),pu(pt.size()),pl(pt.size()),pn(pt.size());
    for(int k=0;k<pt.size();++k) {
      pt[k]=recorder.progress[k].seconds; pu[k]=recorder.progress[k].objective;
      pl[k]=recorder.progress[k].bound; pn[k]=recorder.progress[k].nodes;
    }
    out["progress"]=DataFrame::create(_["seconds"]=pt,_["objective"]=pu,_["bound"]=pl,_["nodes"]=pn);
    int size=recorder.events.size();
    NumericVector seconds(size), objective(size), bound(size), nodes(size), recomputed(size);
    IntegerVector solutions(size),components(size),cuts(size);
    for (int k=0;k<size;++k) {
      const auto& e=recorder.events[k];
      seconds[k]=e.seconds; objective[k]=e.objective; bound[k]=e.bound;
      nodes[k]=e.nodes; recomputed[k]=e.recomputed; solutions[k]=e.solution_count;
      components[k]=e.components; cuts[k]=e.cuts;
    }
    out["mipsol_events"]=DataFrame::create(_["seconds"]=seconds,_["objective"]=objective,
      _["bound"]=bound,_["nodes"]=nodes,_["solution_count"]=solutions,
      _["objective_from_x"]=recomputed,_["components"]=components,_["lazy_cuts"]=cuts);
    out["mipsol_seen"]=recorder.seen;
    out["mipsol_dropped"]=recorder.dropped;
  }
  if(recorder.connectivity) {
    out["connectivity_cuts"]=recorder.cuts;
    out["disconnected_candidates"]=recorder.rejected;
    out["mipnode_calls"]=recorder.node_calls;
    out["fractional_cuts"]=recorder.fractional_cuts;
    out["mincut_calls"]=recorder.mincut_calls;
    out["fractional_seconds"]=recorder.fractional_seconds;
    out["lazy_seconds"]=recorder.lazy_seconds;
    out["repair_seconds"]=recorder.repair_seconds;
    out["repair_proposals"]=recorder.repair_proposals;
  }
  return out;
}
