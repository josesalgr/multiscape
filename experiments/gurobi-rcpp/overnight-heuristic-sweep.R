# Optional extra primal study. Run sequentially after the main solver phases.
# No bound from a restricted or heuristic problem is used as a global certificate.
source("experiments/gurobi-rcpp/overnight-functions.R")
files <- list.files(outdir,"-input[.]rds$",full.names=TRUE)
rows <- list()
for(file in files) {
  input <- readRDS(file);g <- input$grid;best <- input$heuristic$x
  set.seed(g$seed+701L);begun <- proc.time()[3];iteration <- 0L;thresholds <- c(1,5,30)
  pending <- thresholds
  while(length(pending)) {
    iteration <- iteration+1L
    temp <- g
    sigma <- c(.15,.35,.7)[(iteration-1L)%%3L+1L]
    # Positive random perturbations encourage alternative routes. Evaluate on real costs.
    temp$cost <- pmax(.001,g$cost*exp(rnorm(g$n,0,sigma)))
    order <- sample(g$terminals);x <- integer(g$n);x[order[1]] <- 1
    x <- connect_plan(temp,x,order[-1L])
    if(!is.null(x) && sum(g$cost*x)<sum(g$cost*best)-1e-8) {
      stopifnot(valid(g,x));best <- x
    }
    elapsed <- unname(proc.time()[3]-begun)
    crossed <- pending[pending<=elapsed]
    for(budget in crossed) {
      row <- data.frame(case=sub("-input.rds$","",basename(file)),budget=budget,
        actual_seconds=elapsed,iterations=iteration,base_cost=input$heuristic$cost,cost=sum(g$cost*best))
      rows[[length(rows)+1L]] <- row
      saveRDS(list(grid=g,selection=best,row=row),file.path(outdir,paste0(row$case,"-sweep-",budget,".rds")))
      cat(row$case,"budget",budget,"iterations",iteration,"cost",row$cost,"base",row$base_cost,"\n");flush.console()
    }
    pending <- setdiff(pending,crossed)
  }
  write.csv(do.call(rbind,rows),file.path(outdir,"heuristic-sweep.csv"),row.names=FALSE)
}
