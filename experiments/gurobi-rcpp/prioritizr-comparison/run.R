source("experiments/gurobi-rcpp/prioritizr-comparison/functions.R")
stopifnot(file.exists(file.path(pr_out,"fixed-plan-audit.csv")))
cases <- load_cases()
r <- read.csv("experiments/gurobi-rcpp/multiobjective-results/runs.csv")
mr <- read.csv("experiments/gurobi-rcpp/multiobjective-results/meseta-runs.csv")
reference <- unique(rbind(r[c("case","epsilon","cost")],mr[c("case","epsilon","cost")]))
stopifnot(!anyDuplicated(reference[c("case","epsilon")]))
methods <- c("multiscape_flow","multiscape_callbacks","prioritizr_native","prioritizr_flow","prioritizr_callbacks")
rows <- list();runs <- list();setup <- list();saved <- list()
budget <- 20
for(case in names(cases)) {
 z <- cases[[case]];v <- variants(z);saved[[case]] <- list(z=z,variants=v)
 setup[[case]] <- data.frame(case=case,stage=names(v$times),seconds=unlist(v$times),row.names=NULL)
 write.csv(do.call(rbind,setup),file.path(pr_out,"setup-times.csv"),row.names=FALSE)
 saveRDS(saved,file.path(pr_out,"models.local.rds"))
 eps <- sort(unique(reference$epsilon[reference$case==case]),decreasing=TRUE)
 seeds <- if(case=="tiny6") 1L else 1:3
 for(seed in seeds) {
  previous <- setNames(vector("list",length(methods)),methods)
  for(e in seq_along(eps)) {
   ref <- reference$cost[reference$case==case&abs(reference$epsilon-eps[e])<1e-8]
   stopifnot(length(ref)==1)
   order <- methods[((seq_along(methods)+seed+e-2)%%length(methods))+1]
   for(method in order) {
    t <- clock();b <- v$models[[method]];m <- addrow(b$model,b$cvec,">=",eps[e])
    ispr <- grepl("^prioritizr",method);native <- method=="prioritizr_native"
    start <- previous[[method]]
    if(!is.null(start)) {
     stopifnot(evaluate(z,start,eps[e])$valid)
     if(ispr) m$start <- encode_pr(b,z,start)
     else {m$start<-rep(NA_real_,length(m$obj));m$start[seq_along(z$b$model$obj)]<-start[seq_along(z$b$model$obj)]}
    }
    preparation <- clock()-t;pp <- parms;pp$Seed <- seed;pp$TimeLimit <- max(.01,budget-preparation)
    s <- solve_gurobi_rcpp(m,pp,TRUE,if(grepl("callbacks",method)) pr_conf(b,z) else NULL)
    wall <- clock()-t
    x <- if(ispr) decode_pr(b,z,s$x) else s$x
    vv <- evaluate(z,x,eps[e]);residual <- if(is.null(s$x)) NA_real_ else row_violation(m,s$x)
    if(!is.null(s$x)) {
     stopifnot(vv$valid,residual<1e-6,abs(vv$cost-s$objval)<1e-6,vv$cost>=ref-1e-6)
     previous[[method]] <- x[seq_along(z$b$model$obj)]
    }
    if(!native) {
     stopifnot(s$status!="INFEASIBLE",s$objbound<=ref+1e-6)
     if(s$status=="OPTIMAL") stopifnot(abs(s$objval-ref)<1e-6)
    }
    classification <- if(s$status=="INFEASIBLE") "false_infeasible_for_intended_problem" else
     if(s$status=="OPTIMAL"&&abs((vv$cost%||%Inf)-ref)<1e-6) "same_optimum" else
     if(s$status=="OPTIMAL") "higher_restricted_optimum" else "unresolved"
    id <- length(rows)+1L
    rows[[id]] <- data.frame(id=id,case=case,seed=seed,epsilon_index=e,epsilon=eps[e],method=method,
     status=s$status,classification=classification,plan_valid=!is.null(s$x)&&vv$valid,
     cost=vv$cost%||%NA_real_,carbon=vv$carbon%||%NA_real_,reference_cost=ref,
     bound=s$objbound,gap=s$mipgap,wall_seconds=wall,solver_seconds=s$runtime,
     preparation_seconds=preparation,budget_seconds=budget,overshoot=wall>budget+1,
     variables=length(m$obj),constraints=nrow(m$A),nodes=s$nodecount,
     residual=residual,used_start=!is.null(start),
     lazy_cuts=s$connectivity_cuts%||%0,fractional_cuts=s$fractional_cuts%||%0,
     fractional_seconds=s$fractional_seconds%||%0)
    runs[[id]] <- list(s=s,validation=vv,decoded=x,case=case,method=method,seed=seed,epsilon=eps[e])
    write.csv(do.call(rbind,rows),file.path(pr_out,"runs.csv"),row.names=FALSE)
    saveRDS(runs,file.path(pr_out,"runs.local.rds"))
    cat("RUN",id,case,seed,e,method,s$status,vv$cost%||%NA,"reference",ref,
     "wall",round(wall,3),classification,"\n");flush.console()
   }
  }
 }
}
writeLines(c(paste("prioritizr",packageVersion("prioritizr")),
 "prioritizr_commit e128ed9f0019abfac9187a65116a06870fd11f89",
 paste("native_Gurobi",paste(gurobi_native_version(),collapse=".")),
 paste("runs",length(rows)),"threads 1","seeds 1 2 3; tiny seed 1",
 "nominal_seconds_per_solve 20; includes epsilon and start preparation",
 "case compilation and connectivity setup timed separately; excluded from solve timing",
 "all compiled models solved with the same native bridge; public prioritizr solve() not timed",
 "prioritizr_callbacks and prioritizr_flow are experimental replacements, not built-in package options"),
 file.path(pr_out,"manifest.txt"))
cat("BENCHMARK_OK",length(rows),"\n")
