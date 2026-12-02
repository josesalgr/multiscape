# Shared validation/refinement after the timed benchmark. Not charged to any arm.
# For each sampled epsilon: minimize cost (timed stage), then maximize carbon
# with cost fixed to its certified optimum. This removes dominated cost ties.
source("experiments/gurobi-rcpp/multiobjective/functions.R")
inputs <- readRDS(file.path(out,"inputs.local.rds"));runs <- readRDS(file.path(out,"runs.local.rds"))
d <- read.csv(file.path(out,"runs.csv"));rows <- list();plans <- list()
for(case in names(inputs$cases)) for(e in sort(unique(d$epsilon_index[d$case==case]))) {
 z <- inputs$cases[[case]];a <- d[d$case==case&d$epsilon_index==e&d$valid,]
 certified <- a[a$status=="OPTIMAL",]
 stopifnot(nrow(certified)>0)
 C <- min(certified$cost)
 stopifnot(all(a$cost>=C-1e-6))
 b <- z$b;b$model <- epsilon_model(z,a$epsilon[1])
 b$model <- addrow(b$model,z$b$model$obj,"<=",C+1e-7)
 m <- add_flow(b,z$g);m$obj <- c(z$cvec,rep(0,length(m$obj)-length(z$cvec)));m$modelsense <- "max"
 startrow <- a[which.max(ifelse(abs(a$cost-C)<1e-6,a$carbon,-Inf)),]
 start <- runs[[startrow$id]]$s$x
 m$start <- rep(NA_real_,length(m$obj));m$start[seq_along(z$b$model$obj)] <- start[seq_along(z$b$model$obj)]
 pp <- parms;pp$TimeLimit <- 60
 s <- solve_gurobi_rcpp(m,pp,TRUE);v <- evaluate(z,s$x,a$epsilon[1])
 stopifnot(v$valid,row_violation(m,s$x)<1e-6,abs(v$cost-C)<1e-6,
  v$carbon>=startrow$carbon-1e-6,s$objbound>=v$carbon-1e-6)
 id <- length(rows)+1L
 rows[[id]] <- data.frame(id=id,case=case,epsilon_index=e,epsilon=a$epsilon[1],cost=v$cost,
  carbon=v$carbon,status=s$status,certified_Pareto=s$status=="OPTIMAL",runtime=s$runtime,
  bound=s$objbound,gap=s$mipgap,unpolished_min_carbon=min(a$carbon[abs(a$cost-C)<1e-6]),
  unpolished_max_carbon=max(a$carbon[abs(a$cost-C)<1e-6]))
 plans[[id]] <- list(s=s,validation=v,case=case,epsilon=a$epsilon[1],epsilon_index=e)
 write.csv(do.call(rbind,rows),file.path(out,"lexicographic-reference.csv"),row.names=FALSE)
 saveRDS(plans,file.path(out,"lexicographic-reference.local.rds"))
 cat("POLISH",case,e,s$status,"cost",v$cost,"carbon",v$carbon,"\n");flush.console()
}
cat("POLISH_OK\n")
