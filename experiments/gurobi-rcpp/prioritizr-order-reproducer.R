# Minimal public-API reproducer: a connected three-vertex path, all mandatory.
# Run with either prioritizr 8.1.0 or GitHub 9.0.1.1 in an isolated R library.
library(Matrix)
library(prioritizr)
adj <- sparseMatrix(i=c(1,2,1,3),j=c(2,1,3,1),x=1,dims=c(3,3))
pu <- data.frame(id=1:3,cost=rep(1,3),feature=rep(1,3))
for(order in list(1:3,c(2L,1L,3L))) {
  reordered <- pu[order,,drop=FALSE];reordered$id <- 1:3
  p <- problem(reordered,features="feature",cost_column="cost") |>
    add_min_set_objective() |> add_absolute_targets(3) |>
    add_locked_in_constraints(1:3) |> add_binary_decisions() |>
    add_contiguity_constraints(data=adj[order,order]) |>
    add_gurobi_solver(gap=0,time_limit=15,threads=1,verbose=FALSE)
  result <- tryCatch(base::solve(p,force=TRUE),error=function(e) conditionMessage(e))
  cat("prioritizr",as.character(packageVersion("prioritizr")),"order",order,"\n")
  print(result)
}
