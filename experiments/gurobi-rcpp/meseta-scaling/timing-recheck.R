source("experiments/gurobi-rcpp/meseta-scaling/runner-functions.R")
d<-read.csv(file.path(sc_out,"runs.csv"));stopifnot(nrow(d)==429)
bad<-d[d$overshoot,];dir.create(file.path(sc_out,"timing-recheck-runs"),showWarnings=FALSE)
families<-unique(bad[c("case","phase","seed")])
if(nrow(families)) {
 families$ratio<-vapply(seq_len(nrow(families)),function(i) {
  f<-families[i,];max(d$wall_seconds[d$case==f$case&d$phase==f$phase&d$seed==f$seed]/d$budget_seconds[d$case==f$case&d$phase==f$phase&d$seed==f$seed])
 },0.0)
 families<-head(families[order(families$ratio,decreasing=TRUE),],2)
}
write.csv(families,file.path(sc_out,"timing-recheck-selection.csv"),row.names=FALSE)
rows<-list()
for(i in seq_len(nrow(families))) {
 f<-families[i,];z<-load_z(f$case)
 original<-d[d$case==f$case&d$phase==f$phase&d$seed==f$seed,]
 methods<-unique(original$method);eps<-sort(unique(original$epsilon),decreasing=TRUE)
 previous<-setNames(vector("list",length(methods)),methods)
 hard<-setNames(as.list(rep(f$phase=="adaptive",length(methods))),methods)
 for(e in seq_along(eps)) for(method in original$method[original$epsilon==eps[e]]) {
  old<-original[original$method==method&original$epsilon==eps[e],];stopifnot(nrow(old)==1)
  if(f$phase=="long_budget") {
   p<-d[d$case==f$case&d$phase=="main"&d$seed==f$seed&d$method==method&d$epsilon_index==2,]
   stopifnot(nrow(p)==1)
   previous[[method]]<-readRDS(file.path(sc_out,"runs",sprintf("%04d.local.rds",p$id)))$x
  }
  b<-prepared(z,method);before<-proc.time()
  r<-solve_one(z,b$model,eps[e],method,f$seed,old$budget_seconds,
   previous=if(f$phase=="no_transfer") NULL else previous[[method]],
   adaptive=grepl("^adaptive",method),heuristic_gate=hard[[method]])
  cpu<-proc.time()-before
  previous[[method]]<-r$x;hard[[method]]<-r$s$status!="OPTIMAL"||r$row$solver_seconds>10||r$row$gap>.02
  id<-length(rows)+1L;r$row$id<-id;r$row$original_id<-old$id;r$row$phase<-f$phase
  r$row$cpu_seconds<-sum(cpu[c("user.self","sys.self")]);r$row$epsilon_index<-old$epsilon_index
  rows[[id]]<-r$row
  saveRDS(r,file.path(sc_out,"timing-recheck-runs",sprintf("%04d.local.rds",id)))
  write.csv(do.call(rbind,rows),file.path(sc_out,"timing-recheck.csv"),row.names=FALSE)
  cat("TIMING_RECHECK",id,f$case,method,f$seed,eps[e],r$s$status,"wall",r$row$wall_seconds,"CPU",r$row$cpu_seconds,"\n");flush.console()
 }
}
cat("TIMING_RECHECK_OK",length(rows),"\n")
