source("experiments/gurobi-rcpp/multiobjective/functions.R")
cat("NATIVE",gurobi_native_version(),"\n")
for(id in c("tiny6","sim64")) {
 z <- make_case(id)
 cat("CASE",id,"vars",length(z$b$model$obj),"targets",z$targets,"\n")
 if(id=="tiny6") {
  oracle <- enumerate_tiny(z)
  stopifnot(nrow(oracle$front)>2)
  print(oracle$front)
  write.csv(oracle$front,file.path(out,"tiny-exact-front.csv"),row.names=FALSE)
 }
 pp <- parms;pp$TimeLimit <- 15
 s <- solve_gurobi_rcpp(z$b$model,pp,TRUE,conf(z))
 print(s[c("status","objval","objbound","runtime")]);print(evaluate(z,s$x))
 h <- heuristic(z,0,1);print(h[c("cost","seconds","tries")])
 if(!is.null(h$x)) stopifnot(evaluate(z,h$x)$valid)
 saveRDS(z,file.path(out,paste0(id,".local.rds")))
}
cat("PILOT_OK\n")
