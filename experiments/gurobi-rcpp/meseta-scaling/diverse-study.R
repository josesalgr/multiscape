source("experiments/gurobi-rcpp/meseta-scaling/runner-functions.R")
stopifnot(length(all_rows)==429)
source("experiments/gurobi-rcpp/meseta-scaling/setup-diverse.R")
path<-cbind(1:4,2:5)
stopifnot(identical(as.integer(inspect_diverse_order(rep(1,5),path,3L,2L)),c(1L,5L)))
stopifnot(identical(as.integer(inspect_diverse_order(c(0,0,1,0,1),path,3L,2L)),5L))
tiny<-make_case("tiny6");oracle<-enumerate_tiny(tiny)
eps_tiny<-sort(unique(c(0,as.numeric(quantile(oracle$front$carbon,seq(0,1,length.out=6))))))
audit<-list();pp<-parms;pp$TimeLimit<-10
for(policy in 0:3) for(eps in eps_tiny) {
 cc<-conf(tiny);cc$diverse_targets<-policy%in%c(1,2);cc$deduplicate_fractional<-policy%in%c(2,3)
 s<-solve_gurobi_rcpp(epsilon_model(tiny,eps),pp,TRUE,cc)
 exact<-min(oracle$all$cost[oracle$all$carbon>=eps-1e-7])
 stopifnot(s$status=="OPTIMAL",abs(s$objval-exact)<1e-6,evaluate(tiny,s$x,eps)$valid,s$objbound<=exact+1e-6)
 audit[[length(audit)+1L]]<-data.frame(policy=policy,epsilon=eps,cost=s$objval,exact=exact,pass=TRUE)
}
write.csv(do.call(rbind,audit),file.path(sc_out,"diverse-audit.csv"),row.names=FALSE)
old_configuration<-configuration;policy_flag<-0L
configuration<-function(z,method) {cc<-old_configuration(z,"fractional");cc$diverse_targets<-policy_flag%in%c(1,2);cc$deduplicate_fractional<-policy_flag%in%c(2,3);cc}
d<-read.csv(file.path(sc_out,"runs.csv"));rows<-list()
dir.create(file.path(sc_out,"diverse-runs"),showWarnings=FALSE)
for(case in c("n500_s30","n1500_s30","n3000_s60")) for(seed in 1:3) {
 z<-load_z(case)
 before<-d[d$case==case&d$phase=="main"&d$method=="fractional"&d$seed==seed&d$epsilon_index==2,]
 stopifnot(nrow(before)==1)
 previous<-readRDS(file.path(sc_out,"runs",sprintf("%04d.local.rds",before$id)))$x
 policies<-(0:3+seed-1)%%4
 for(policy in policies) {
  policy_flag<-policy
  method<-c("fractional_original","fractional_diverse","fractional_diverse_dedup","fractional_original_dedup")[policy+1]
  r<-solve_one(z,z$b$model,0,method,seed,30,previous=previous)
  id<-length(rows)+1L;r$row$id<-id;r$row$phase<-"diverse_exploratory";r$row$epsilon_index<-3
  r$row$mipnode_calls<-r$s$mipnode_calls;r$row$mincut_calls<-r$s$mincut_calls
  r$row$fractional_duplicates_skipped<-r$s$fractional_duplicates_skipped
  rows[[id]]<-r$row
  saveRDS(r,file.path(sc_out,"diverse-runs",sprintf("%04d.local.rds",id)))
  write.csv(do.call(rbind,rows),file.path(sc_out,"diverse-study.csv"),row.names=FALSE)
  cat("DIVERSE",id,case,seed,method,r$s$status,r$v$cost,"gap",r$row$gap,"wall",r$row$wall_seconds,"\n");flush.console()
 }
}
cat("DIVERSE_STUDY_OK\n")
