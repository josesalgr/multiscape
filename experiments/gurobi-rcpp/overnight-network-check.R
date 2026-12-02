source("experiments/gurobi-rcpp/overnight-functions.R")
z <- readRDS(file.path(outdir,"diagnostic-models.rds"));g <- z$grid;b <- z$base
m <- z$models$multi_flow;h <- heuristic(g)
m$start <- rep(NA_real_,length(m$obj));m$start[b$columns] <- h$x
p <- z$params;p$TimeLimit <- 180;p$NetworkCuts <- 0L
rows <- list()
for(method in c("network_off","network_off_oracle_start")) {
 if(method=="network_off_oracle_start") m$start[b$columns] <- z$selection
 s <- gurobi::gurobi(m,p)
 stopifnot(s$objbound<=sum(g$cost*z$selection)+1e-5)
 violations <- as.numeric(m$A %*% s$x)-m$rhs
 residual <- max(c(0,abs(violations[m$sense=="="]),violations[m$sense=="<="],-violations[m$sense==">="]))
 rows[[length(rows)+1L]] <- data.frame(method=method,status=s$status,objective=s$objval,bound=s$objbound,
   runtime=s$runtime,max_linear_violation=residual,oracle_cost=sum(g$cost*z$selection))
 write.csv(do.call(rbind,rows),file.path(outdir,"network-validation.csv"),row.names=FALSE)
 saveRDS(s,file.path(outdir,paste0(method,".rds")))
 cat(method,s$status,s$objval,s$objbound,"violation",residual,"\n")
}
