source("experiments/gurobi-rcpp/meseta-scaling/runner-functions.R")
stopifnot(length(all_rows)>=423)
for(case in c("n1500_s30","n3000_s60")) for(method in c("flow","lazy","fractional")) {
 done<-which(vapply(all_rows,function(r) r$case==case&&r$phase=="long_budget"&&r$method==method,TRUE))
 if(length(done)) next
 before<-which(vapply(all_rows,function(r) r$case==case&&r$phase=="main"&&r$method==method&&r$seed==1&&r$epsilon_index==2,TRUE))
 stopifnot(length(before)==1)
 previous<-readRDS(file.path(sc_out,"runs",sprintf("%04d.local.rds",before)))$x
 z<-load_z(case);b<-prepared(z,method)
 result<-solve_one(z,b$model,0,method,1,120,previous=previous)
 id<-length(all_rows)+1L;result$row$id<-id;result$row$phase<-"long_budget";result$row$reuse<-TRUE;result$row$epsilon_index<-3
 all_rows[[id]]<-result$row
 saveRDS(result,file.path(sc_out,"runs",sprintf("%04d.local.rds",id)))
 write.csv(do.call(rbind,all_rows),file.path(sc_out,"runs.csv"),row.names=FALSE)
 cat("LONG",id,case,method,result$s$status,result$v$cost,"gap",result$row$gap,"wall",result$row$wall_seconds,"\n");flush.console()
}
writeLines(c("6 additional calls: 120 seconds, epsilon 0, seed 1, two largest cases",
 "Starts match each method's 30-second main sweep; no additional heuristic",
 paste("total_runs",length(all_rows))),file.path(sc_out,"long-budget-manifest.txt"))
cat("LONG_BUDGET_OK\n")
