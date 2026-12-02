# Stage a separate experimental translation unit; leave bridge.cpp unchanged.
stage_diverse<-file.path(tempdir(),"multiscape-diverse-targets")
dir.create(stage_diverse,showWarnings=FALSE,recursive=TRUE)
file.copy(list.files("experiments/gurobi-rcpp","[.]h$",full.names=TRUE),stage_diverse,overwrite=TRUE)
file.copy("experiments/gurobi-rcpp/meseta-scaling/diverse-targets.h",stage_diverse,overwrite=TRUE)
lines<-readLines("experiments/gurobi-rcpp/bridge.cpp")
insert_after<-function(pattern,code) {
 at<-which(grepl(pattern,lines,fixed=TRUE));stopifnot(length(at)==1L)
 lines<<-append(lines,code,after=at)
}
insert_after('#include "repair-heuristic.h"','#include "diverse-targets.h"')
insert_after('#include <functional>','#include <set>')
insert_after('int target_limit = 0;',c('  bool diverse_targets = false, deduplicate_fractional = false;',
 '  int fractional_duplicates_skipped = 0;', '  std::set<std::vector<int>> submitted_fractional;'))
insert_after('std::stable_sort(order.begin(),order.end(),[&](int a,int b){return x[a]>x[b];});',
 '  if(log.diverse_targets) order=diverse_target_order(x,log.adjacency,log.root,log.target_limit);')
insert_after('recorder.target_limit=config.containsElementNamed("target_limit") ? as<int>(config["target_limit"]) : 0;',
 c('      recorder.diverse_targets=config.containsElementNamed("diverse_targets") && as<bool>(config["diverse_targets"]);',
 '      recorder.deduplicate_fractional=config.containsElementNamed("deduplicate_fractional") && as<bool>(config["deduplicate_fractional"]);'))
insert_after('if(lhs>=x[target]-1e-6) continue;',c(
 '    if(log.deduplicate_fractional) {',
 '      std::vector<int> key=cut.nodes;std::sort(key.begin(),key.end());key.push_back(-1);key.push_back(target);',
 '      if(!log.submitted_fractional.insert(key).second) {++log.fractional_duplicates_skipped;continue;}',
 '    }'))
insert_after('out["fractional_cuts"]=recorder.fractional_cuts;',
 '    out["fractional_duplicates_skipped"]=recorder.fractional_duplicates_skipped;')
lines<-c(lines,'// [[Rcpp::export]]',
 'Rcpp::IntegerVector inspect_diverse_order(Rcpp::NumericVector values,Rcpp::IntegerMatrix edges,int root,int limit) {',
 'std::vector<double> x(values.begin(),values.end());std::vector<std::vector<int>> adjacency(x.size());',
 'for(int j=0;j<edges.nrow();++j) {int a=edges(j,0)-1,b=edges(j,1)-1;adjacency[a].push_back(b);adjacency[b].push_back(a);}',
 'auto order=diverse_target_order(x,adjacency,root-1,limit);for(int& v:order) ++v;return Rcpp::wrap(order);}',
 '// [[Rcpp::export]]','Rcpp::IntegerVector gurobi_native_version() {int a,b,c;GRBversion(&a,&b,&c);return Rcpp::IntegerVector::create(a,b,c);}')
writeLines(lines,file.path(stage_diverse,"bridge-diverse.cpp"))
Rcpp::sourceCpp(file.path(stage_diverse,"bridge-diverse.cpp"))
stopifnot(identical(as.integer(gurobi_native_version()),c(14L,0L,0L)))
