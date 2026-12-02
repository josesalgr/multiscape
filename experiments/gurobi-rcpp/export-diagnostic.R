.libPaths(c(Sys.getenv("R_LIBS_USER"),.libPaths()))
z <- readRDS("experiments/gurobi-rcpp/overnight-results/diagnostic-models.rds")
m <- z$models$multi_flow
gurobi::gurobi_write(m,"experiments/gurobi-rcpp/overnight-results/g30a-reproducer.mps.gz")
h <- readRDS("experiments/gurobi-rcpp/overnight-results/g30a-input.rds")$heuristic
jsonlite::write_json(list(columns=as.integer(z$base$columns-1L),initial=as.integer(h$x),oracle=as.integer(z$selection),
 oracle_cost=sum(z$grid$cost*z$selection),params=z$params),"experiments/gurobi-rcpp/overnight-results/g30a-reproducer.json",auto_unbox=TRUE)
