# Two physically adjacent units, two zones, two features. Only the public
# prioritizr API and its ordinary Gurobi R solver; no bridge or extracted model.
# This is a feasibility reproducer, NOT part of the matched Gurobi-14 timings.
library(prioritizr)
capture <- new.env();capture$last <- NULL
trace("gurobi",where=asNamespace("gurobi"),print=FALSE,
 exit=quote({.capture <- get("capture",envir=.GlobalEnv);.capture$last <- returnValue()}))
records <- list()
for(reverse in c(FALSE,TRUE)) {
 order <- if(reverse) 2:1 else 1:2
 costs <- matrix(1,2,2,dimnames=list(NULL,c("A","B")))
 rij <- list(A=rbind(c(1,0),c(0,0)),B=rbind(c(0,0),c(0,1)))
 rij <- lapply(rij,function(x) x[,order,drop=FALSE])
 features <- data.frame(id=1:2,name=c("f1","f2"))
 targets <- data.frame(feature=c("f1","f2"),type="absolute",target=1)
 targets$zone <- list(c("A","B"),c("A","B"))
 adjacency <- matrix(c(0,1,1,0),2)
 p <- problem(costs[order,,drop=FALSE],features,rij_matrix=rij) |>
  add_min_set_objective() |> add_manual_targets(targets) |>
  add_binary_decisions() |>
  add_contiguity_constraints(zones=matrix(1,2,2),data=adjacency[order,order]) |>
  add_gurobi_solver(gap=0,time_limit=10,threads=1,verbose=FALSE,
   control=list(OutputFlag=0L,MIPGapAbs=0,Seed=1L))
 capture$last <- NULL
 # The intentionally sparse 2-unit fixture triggers the optional data-quality
 # presolve check; force=TRUE requests optimization of the specified problem.
 result <- tryCatch(base::solve(p,force=TRUE),error=function(e) NULL)
 stopifnot(!is.null(capture$last))
 status <- capture$last$status
 stopifnot(status==if(reverse) "OPTIMAL" else "INFEASIBLE")
 records[[length(records)+1]] <- data.frame(order=if(reverse) "reversed" else "original",
  status=status,objective=if(is.null(capture$last$objval)) NA_real_ else capture$last$objval,
  prioritizr_version=as.character(packageVersion("prioritizr")),
  gurobi_R_package=as.character(packageVersion("gurobi")))
}
untrace("gurobi",where=asNamespace("gurobi"))
result <- do.call(rbind,records)
write.csv(result,"experiments/gurobi-rcpp/prioritizr-results/public-reproducer.csv",row.names=FALSE)
print(result)
