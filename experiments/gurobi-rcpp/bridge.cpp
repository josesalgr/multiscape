#include <Rcpp.h>
#include <gurobi_c.h>
#include <memory>
#include <cmath>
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
  std::vector<double> objective, candidate;
  double constant = 0;
  int error = 0;
  int seen = 0;
  int dropped = 0;
  bool connectivity = false;
  int root = 0, cuts = 0, rejected = 0;
  std::vector<int> columns;
  std::vector<std::vector<int>> adjacency;
};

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
    index.push_back(log.columns[components[k][0]]); value.push_back(-1);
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
  if (where != GRB_CB_MIPSOL) return 0;
  auto& log = *static_cast<MipsolRecorder*>(userdata);
  try {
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
    if(log.connectivity && (code=separate_connectivity(log,cbdata,event))) {
      log.error=code; return 1;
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
    checked(GRBsetintparam(GRBgetenv(rawmodel),"LazyConstraints",1),rawenv);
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
  if (count>0) {
    NumericVector x(n); double value=0;
    checked(GRBgetdblattrarray(rawmodel,"X",0,n,x.begin()),rawenv);
    checked(GRBgetdblattr(rawmodel,"ObjVal",&value),rawenv);
    out["x"]=x; out["objval"]=value;
  }
  if (record_mipsol) {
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
  }
  return out;
}
