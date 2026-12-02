# Independent exact reference for these positive-cost, few-terminal graph fixtures.
# No Gurobi call; not a solver for general multi-feature/action conservation models.
Rcpp::sourceCpp("experiments/gurobi-rcpp/steiner-oracle.cpp")
oracle_out <- "experiments/gurobi-rcpp/overnight-results"
for(seed in 1:30) {
  set.seed(8000+seed);n <- 9L
  edges <- rbind(cbind(c(1,2,4,5,7,8),c(2,3,5,6,8,9)),cbind(1:6,4:9))
  edges <- edges[runif(nrow(edges))>.2,,drop=FALSE];storage.mode(edges) <- "integer"
  cost <- round(runif(n,1,7),3);terminals <- sort(sample(1:9,3))
  adjacency <- Matrix::sparseMatrix(i=c(edges[,1],edges[,2]),j=c(edges[,2],edges[,1]),x=1,dims=c(n,n))
  exact <- Inf
  for(mask in 0:511) {
    x <- as.integer(intToBits(mask))[1:9]
    if(all(x[terminals]==1) && igraph::components(igraph::graph_from_adjacency_matrix(adjacency[x==1,x==1],mode="undirected"))$no==1)
      exact <- min(exact,sum(cost*x))
  }
  dp <- steiner_subset_oracle(cost,edges,terminals)
  stopifnot(isTRUE(all.equal(dp$cost,exact,tolerance=1e-8)))
}
rows <- list()
for(file in list.files(oracle_out,"-input[.]rds$",full.names=TRUE)) {
  z <- readRDS(file);g <- z$grid
  dp <- steiner_subset_oracle(g$cost,g$edges,as.integer(g$terminals));x <- dp$selection
  stopifnot(all(x[g$terminals]==1),abs(sum(g$cost*x)-dp$cost)<1e-6,
    igraph::components(igraph::graph_from_adjacency_matrix(g$adjacency[x==1,x==1],mode="undirected"))$no==1)
  id <- sub("-input.rds$","",basename(file))
  rows[[length(rows)+1L]] <- data.frame(case=id,units=g$n,terminals=length(g$terminals),optimum=dp$cost,
    oracle_seconds=dp$seconds,states=dp$states,state_cells=dp$state_cells)
  saveRDS(list(grid=g,result=dp),file.path(oracle_out,paste0(id,"-oracle.rds")))
}
write.csv(do.call(rbind,rows),file.path(oracle_out,"exact-oracles.csv"),row.names=FALSE)
writeLines("PASS: subset DP matches exhaustive optima/infeasibility on 30 random 3x3 graphs; all nine large reconstructed plans independently connected, mandatory and cost-consistent.",file.path(oracle_out,"oracle-verification.txt"))
cat("EXACT ORACLES COMPLETE\n")
