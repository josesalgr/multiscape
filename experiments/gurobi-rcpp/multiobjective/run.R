source("experiments/gurobi-rcpp/multiobjective/functions.R")
audit <- read.csv(file.path(out,"backend-audit.csv"))
stopifnot(all(audit$valid),all(audit$native=="14.0.0"))
cases <- list(tiny6=make_case("tiny6"),sim64_t30=make_case("sim64_t30",.3),
 sim64_t70=make_case("sim64_t70",.7))
oracle <- enumerate_tiny(cases$tiny6)
write.csv(oracle$all,file.path(out,"tiny-feasible-enumeration.csv"),row.names=FALSE)
write.csv(oracle$front,file.path(out,"tiny-exact-front.csv"),row.names=FALSE)
saveRDS(list(cases=cases,oracle=oracle),file.path(out,"inputs.local.rds"))
rows <- list();runs <- list();anchors <- list()
methods <- c("flow","callbacks","callbacks_heuristic")
budget <- 20;heuristic_seconds <- 2
prefix <- Sys.getenv("MULTISCAPE_RUN_PREFIX", "")
filter <- Sys.getenv("MULTISCAPE_CASE_FILTER", "")
case_names <- if(nzchar(filter)) strsplit(filter,",",fixed=TRUE)[[1]] else names(cases)
stopifnot(all(case_names%in%names(cases)))
for(case in case_names) {
 z <- cases[[case]]
 if(case=="tiny6") {
  # Include both ends and five internal exact front carbon thresholds.
  eps <- sort(unique(c(0,as.numeric(quantile(oracle$front$carbon,seq(0,1,length.out=6))))),decreasing=TRUE)
  seeds <- 1L
 } else {
  # Shared range construction is explicitly separate from per-method budgets.
  am <- add_flow(z$b,z$g);am$obj <- c(z$cvec,rep(0,length(am$obj)-length(z$cvec)));am$modelsense <- "max"
  pp <- parms;pp$TimeLimit <- 90
  a <- solve_gurobi_rcpp(am,pp,TRUE)
  av <- evaluate(z,a$x)
  stopifnot(av$valid)
  anchors[[case]] <- list(result=a,validation=av)
  cat("ANCHOR",case,a$status,av$carbon,"\n");flush.console()
  eps <- seq(0,.95*av$carbon,length.out=5)[5:1]
  seeds <- 1:3
 }
 saveRDS(anchors,file.path(out,"anchors.local.rds"))
 for(seed in seeds) {
  previous <- setNames(vector("list",length(methods)),methods)
  for(e in seq_along(eps)) {
   # Rotate execution order; every solve is sequential and single-threaded.
   order_methods <- methods[((seq_along(methods)+seed+e-2)%%length(methods))+1]
   for(method in order_methods) {
    t <- clock();m <- epsilon_model(z,eps[e]);h <- list(seconds=0,tries=0,x=NULL,cost=NA_real_)
    start <- previous[[method]]
    if(!is.null(start) && !evaluate(z,start,eps[e])$valid) start <- NULL
    previous_start_cost <- if(is.null(start)) NA_real_ else evaluate(z,start)$cost
    if(method=="callbacks_heuristic") {
     h <- heuristic(z,eps[e],heuristic_seconds,previous=start,seed=seed*1000+e)
     if(!is.null(h$x) && (is.null(start) || h$cost<evaluate(z,start)$cost-1e-8)) start <- h$x
    }
    if(method=="flow") {b <- z$b;b$model <- m;m <- add_flow(b,z$g)}
    if(!is.null(start)) {
     m$start <- rep(NA_real_,length(m$obj))
     m$start[seq_along(z$b$model$obj)] <- start[seq_along(z$b$model$obj)]
     # Transfer a complete flow solution when one is already available.
     if(method=="flow" && length(start)==length(m$obj)) m$start <- start
    }
    preparation <- clock()-t
    pp <- parms;pp$Seed <- seed;pp$TimeLimit <- max(.01,budget-preparation)
    s <- solve_gurobi_rcpp(m,pp,TRUE,if(method=="flow") NULL else conf(z))
    elapsed <- clock()-t
    v <- evaluate(z,s$x,eps[e]);full_residual <- if(is.null(s$x)) NA_real_ else row_violation(m,s$x)
    if(!is.null(s$x)) stopifnot(v$valid,full_residual<1e-6,
      abs(v$cost-s$objval)<1e-6)
    exact <- if(case=="tiny6") min(oracle$all$cost[oracle$all$carbon>=eps[e]-1e-7]) else NA_real_
    if(is.finite(exact)) stopifnot(s$status=="OPTIMAL",abs(s$objval-exact)<1e-6,s$objbound<=exact+1e-6)
    if(!is.null(s$x)) previous[[method]] <- s$x
    id <- length(rows)+1L
    rows[[id]] <- data.frame(id=id,case=case,seed=seed,epsilon_index=e,epsilon=eps[e],method=method,
     budget_seconds=budget,preparation_seconds=preparation,heuristic_seconds=h$seconds,
     heuristic_tries=h$tries,heuristic_cost=h$cost,previous_start_cost=previous_start_cost,
     used_start=!is.null(start),status=s$status,valid=!is.null(s$x)&&v$valid,
     cost=v$cost%||%NA_real_,carbon=v$carbon%||%NA_real_,bound=s$objbound,gap=s$mipgap,
     exact_cost=exact,units=v$units%||%NA_integer_,achieved1=(v$achieved%||%c(NA,NA))[1],
     achieved2=(v$achieved%||%c(NA,NA))[2],target1=z$targets[1],target2=z$targets[2],
     residual=full_residual,wall_seconds=elapsed,solver_seconds=s$runtime,nodes=s$nodecount,
     lazy_cuts=s$connectivity_cuts%||%0,fractional_cuts=s$fractional_cuts%||%0,
     fractional_seconds=s$fractional_seconds%||%0,variables=length(m$obj),constraints=nrow(m$A))
    runs[[id]] <- list(s=s,validation=v,heuristic=h,case=case,seed=seed,epsilon=eps[e],method=method)
    write.csv(do.call(rbind,rows),file.path(out,paste0(prefix,"runs.csv")),row.names=FALSE)
    saveRDS(runs,file.path(out,paste0(prefix,"runs.local.rds")))
    cat("RUN",id,case,seed,e,method,s$status,v$cost%||%NA,"carbon",v$carbon%||%NA,
     "wall",round(elapsed,3),"\n");flush.console()
   }
  }
 }
}
writeLines(c(paste("Gurobi",paste(gurobi_native_version(),collapse=".")),
 paste("multiscape",packageVersion("multiscape")),paste("R",getRversion()),
 paste("run_count",length(rows)),"threads 1","seeds 1 2 3",paste("per_epsilon_budget_seconds",budget),
 paste("heuristic_budget_seconds",heuristic_seconds),"real_carbon_range 0 to 95% of observed feasible flow maximum",
 "shared_compilation_and_anchors_excluded_from_comparison_budgets; all_arm_preparation_included",
 "no_DP_used_for_full_multiobjective_problem"),file.path(out,paste0(prefix,"manifest.txt")))
cat("BENCHMARK_OK",length(rows),"\n")
