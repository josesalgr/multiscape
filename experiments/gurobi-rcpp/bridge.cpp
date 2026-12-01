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

// Experimental linear models only; all vectors must be supplied explicitly.
// [[Rcpp::export]]
List solve_gurobi_rcpp(List input, List params) {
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
  checked(GRBoptimize(rawmodel),rawenv);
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
  return out;
}
