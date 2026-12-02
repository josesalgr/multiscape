source("experiments/gurobi-rcpp/overnight-functions.R")
z <- readRDS(file.path(outdir,"diagnostic-models.rds"));g <- z$grid;b <- z$base
m <- z$models$multi_flow;h <- heuristic(g)
m$start <- rep(NA_real_,length(m$obj));m$start[b$columns] <- h$x
p <- z$params;p$TimeLimit <- 200;p$OutputFlag <- 1L
for(method in c("R","native_log","native_plain")) {
 p$LogFile <- file.path(outdir,paste0("replay-",method,".log"))
 s <- if(method=="R") gurobi::gurobi(m,p) else solve_gurobi_rcpp(m,p,method=="native_log")
 cat("REPLAY",method,s$status,s$objval,"bound",s$objbound,"\n")
 saveRDS(s,file.path(outdir,paste0("replay-",method,".rds")))
}
