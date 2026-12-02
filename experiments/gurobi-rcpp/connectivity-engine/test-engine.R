source("experiments/gurobi-rcpp/connectivity-engine/setup.R")
z<-make_case("tiny6");z$n<-z$g$n;z$k<-2L;o<-enumerate_tiny(z)
best<-o$all[which.max(o$all$carbon),];z$seed<-o$plans[[as.character(best$index)]]
eps<-sort(unique(c(0,as.numeric(quantile(o$front$carbon,seq(0,1,length.out=6))))),decreasing=TRUE)
stopifnot(length(eps)==7)
rows<-list();original<-serialize(z$b$model,NULL)
for(backend in c("flow","lazy","root")) for(heuristic in c(FALSE,TRUE)) for(reuse in c(FALSE,TRUE)) {
 engine<-connectivity_prepare(z,backend)
 results<-connectivity_sweep(engine,eps,10,1L,reuse,heuristic)
 for(i in seq_along(results)) {
  r<-results[[i]];exact<-min(o$all$cost[o$all$carbon>=eps[i]-1e-7])
  stopifnot(r$solver$status=="OPTIMAL",abs(r$validation$cost-exact)<1e-6,
   r$validation$valid,identical(serialize(z$b$model,NULL),original))
  rows[[length(rows)+1L]]<-data.frame(backend=backend,heuristic=heuristic,reuse=reuse,
   epsilon=eps[i],cost=r$validation$cost,exact=exact,pass=TRUE)
 }
}
bad<-z;bad$seed[]<-0
stopifnot(inherits(try(connectivity_prepare(bad,"lazy"),silent=TRUE),"try-error"))
write.csv(do.call(rbind,rows),file.path(study_out,"engine-audit.csv"),row.names=FALSE)
cat("ENGINE_TESTS_OK",length(rows),"invalid seed rejected; base model immutable\n")
