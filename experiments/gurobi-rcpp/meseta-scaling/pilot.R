source("experiments/gurobi-rcpp/meseta-scaling/runner-functions.R")
rows<-list()
for(case in c("n100_s30","n500_s30","n1500_s30","n3000_s60")) {
 z<-load_z(case)
 for(method in c("flow","lazy","fractional")) {
  b<-prepared(z,method)
  r<-solve_one(z,b$model,0,method,1,15)
  rows[[length(rows)+1L]]<-r$row
  write.csv(do.call(rbind,rows),file.path(sc_out,"pilot.csv"),row.names=FALSE)
  cat("PILOT",case,method,r$s$status,r$v$cost,"gap",r$row$gap,"wall",r$row$wall_seconds,"\n");flush.console()
 }
}
cat("PILOT_OK\n")
