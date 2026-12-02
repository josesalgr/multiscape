source("experiments/gurobi-rcpp/overnight-functions.R")
source("experiments/gurobi-rcpp/overnight-extra-functions.R")
params$TimeLimit <- 15
rows <- list();preserved <- 0L
for(seed in 1:15) {
  g <- make_grid(3);g$root <- 1L;g$terminals <- c(1L,5L,9L);g$terminal <- 9L
  set.seed(3000+seed);g$cost <- round(runif(9,1,7),3)
  g$edges <- g$edges[runif(nrow(g$edges))>.15,,drop=FALSE]
  g$adjacency <- sparseMatrix(i=c(g$edges[,1],g$edges[,2]),j=c(g$edges[,2],g$edges[,1]),x=1,dims=c(9,9))
  exact <- exhaustive(g);b <- multi_base(g);m <- all_anchor_strength(b,g)
  extra <- seq.int(nrow(b$model$A)+1L,nrow(m$A))
  for(x in exact$legal) {
    stopifnot(all(as.numeric(m$A[extra,b$columns,drop=FALSE] %*% x)<=m$rhs[extra]+1e-8))
    preserved <- preserved+1L
  }
  for(method in c("multi_static","multi_frac","multi_flow","mandatory_static","repair_static","repair_frac")) {
    model <- if(method=="multi_flow") add_flow(list(model=m,columns=b$columns),g) else if(grepl("^multi",method)) m else dedup_strength(b,g)
    conf <- if(method=="multi_flow") NULL else list(columns=b$columns,edges=g$edges,root=g$root,fractional=grepl("frac",method),
      reuse_network=TRUE,target_limit=32L,repair=grepl("^repair",method),repair_interval=.1,
      mandatory_representative=method=="mandatory_static")
    s <- solve_gurobi_rcpp(model,params,TRUE,conf)
    if(is.finite(exact$cost)) stopifnot(s$status=="OPTIMAL",abs(s$objval-exact$cost)<1e-5,valid(g,s$x[b$columns]))
    else stopifnot(s$status=="INFEASIBLE")
    rows[[length(rows)+1L]] <- data.frame(seed=seed,method=method,status=s$status,objective=s$objval %||% Inf,oracle=exact$cost,proposals=s$repair_proposals %||% 0)
  }
}
g <- make_case(12,4,4512);b <- multi_base(g);h <- heuristic(g);m <- dedup_strength(b,g)
m$start <- rep(NA_real_,length(m$obj));m$start[b$columns] <- h$x
config <- list(columns=b$columns,edges=g$edges,root=g$root,repair=TRUE,repair_interval=.1)
s <- solve_gurobi_rcpp(m,params,TRUE,config)
stopifnot(valid(g,s$x[b$columns]),s$objval<=h$cost+1e-5,s$repair_proposals>0,s$max_memory_gb>0)
write.csv(do.call(rbind,rows),file.path(outdir,"extra-correctness.csv"),row.names=FALSE)
writeLines(c(paste("PASS: all-anchor static cuts preserve",preserved,"enumerated connected plans"),
  "15 exhaustive graphs x six new variants match optima/infeasibility.",
  paste("12x12 native repair proposals:",s$repair_proposals,"final cost",s$objval,"initial",h$cost),
  paste("Gurobi MaxMemUsed GB:",s$max_memory_gb)),file.path(outdir,"extra-correctness.txt"))
cat("EXTRA CHECKS PASS",preserved,"plans",s$repair_proposals,"repair proposals\n")
