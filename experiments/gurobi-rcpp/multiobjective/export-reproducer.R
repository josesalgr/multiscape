# One-time portable export of the synthetic audited model (no license data).
library(Matrix)
d <- readRDS("experiments/gurobi-rcpp/overnight-results/diagnostic-models.rds")
j <- jsonlite::fromJSON("experiments/gurobi-rcpp/overnight-results/g30a-reproducer.json")
r <- list(model=d$models$multi_flow,columns=d$base$columns,selection=d$selection,
 initial=j$initial,params=d$params,oracle_cost=j$oracle_cost)
path <- "experiments/gurobi-rcpp/multiobjective/backend-reproducer.rds"
saveRDS(r,path,compress="xz")
stopifnot(identical(readRDS(path),r))
