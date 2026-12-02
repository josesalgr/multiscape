# Six-way ablation: baseline, static cuts, fractional cuts, both, flow, prioritizr.
options(multiscape.connectivity.definitions_only=TRUE)
source("experiments/gurobi-rcpp/connectivity-tests.R")
options(multiscape.connectivity.definitions_only=NULL)
outdir <- "experiments/gurobi-rcpp/strengthened-results"
dir.create(outdir,showWarnings=FALSE)
# Same preprocessing setting for ALL six variants, including prioritizr.
params$PreCrush <- 1L

strengthen <- function(base,g) {
  m <- base$model; ii <- jj <- integer(); xx <- numeric(); row <- 0L
  append_row <- function(vertices,values) {
    row <<- row+1L
    ii <<- c(ii,rep(row,length(vertices)))
    jj <<- c(jj,base$columns[vertices]); xx <<- c(xx,values)
  }
  for(v in setdiff(seq_len(g$n),g$root)) {
    neighbors <- which(g$adjacency[v,]>0)
    # Necessary for connectivity: a selected non-root vertex has a neighbor.
    append_row(c(v,neighbors),c(1,rep(-1,length(neighbors))))
  }
  graph <- igraph::graph_from_adjacency_matrix(g$adjacency,mode="undirected")
  distance <- as.numeric(igraph::distances(graph,v=g$root))
  # Every root-terminal path crosses every intermediate BFS distance layer.
  for(terminal in setdiff(g$terminals %||% g$terminal,g$root)) {
    d <- distance[terminal]
    if(!is.finite(d)) append_row(terminal,1)
    else if(d>1) for(k in seq_len(d-1)) {
      layer <- which(distance==k)
      append_row(c(terminal,layer),c(1,rep(-1,length(layer))))
    }
  }
  extra <- sparseMatrix(i=ii,j=jj,x=xx,dims=c(row,length(m$obj)))
  m$A <- rbind(m$A,extra); m$rhs <- c(m$rhs,rep(0,row))
  m$sense <- c(m$sense,rep("<=",row)); m
}

check_fractional <- function() {
  g <- make_grid(3); g$root <- 1L; g$terminal <- 9L
  # Nonintegral relaxation with insufficient capacity between the terminals.
  x <- rep(.2,9); x[c(1,9)] <- 1
  cut <- rooted_vertex_cut(x,g$edges,1L,9L)
  stopifnot(abs(cut$capacity-.4)<1e-8,abs(sum(x[cut$nodes])-cut$capacity)<1e-8)
  # Independently enumerate vertex separators (never remove either terminal).
  capacity <- Inf
  graph <- igraph::graph_from_adjacency_matrix(g$adjacency,mode="undirected")
  for(mask in 0:127) {
    removed <- (2:8)[as.logical(as.integer(intToBits(mask))[1:7])]
    available <- setdiff(1:9,removed)
    sub <- igraph::induced_subgraph(graph,available)
    comp <- igraph::components(sub)$membership
    if(comp[match(1,available)]!=comp[match(9,available)]) capacity <- min(capacity,sum(x[removed]))
  }
  stopifnot(abs(capacity-cut$capacity)<1e-8)
  for(trial in 1:5) {
    set.seed(100+trial); fractional <- runif(9); fractional[c(1,9)] <- 1
    native <- rooted_vertex_cut(fractional,g$edges,1L,9L)
    exact_capacity <- Inf
    for(mask in 0:127) {
      removed <- (2:8)[as.logical(as.integer(intToBits(mask))[1:7])]
      available <- setdiff(1:9,removed)
      comp <- igraph::components(igraph::induced_subgraph(graph,available))$membership
      if(comp[match(1,available)]!=comp[match(9,available)])
        exact_capacity <- min(exact_capacity,sum(fractional[removed]))
    }
    stopifnot(abs(native$capacity-exact_capacity)<1e-8,
      abs(sum(fractional[native$nodes])-exact_capacity)<1e-8)
  }
  for(seed in 1:3) {
    set.seed(seed); g$cost <- round(runif(9,1,5),3)
    m <- list(A=sparseMatrix(i=1:2,j=c(1,9),x=1,dims=c(2,9)),obj=g$cost,
      rhs=c(1,1),sense=c(">=",">="),vtype=rep("B",9),modelsense="min",
      lb=c(1,rep(0,8)),ub=rep(1,9))
    b <- list(model=m,columns=1:9); strong <- strengthen(b,g)
    exact <- Inf
    for(mask in 0:511) {
      selection <- as.integer(intToBits(mask))[1:9]
      if(selection[1] && components(g,selection)==1) {
        # Both the dynamic cut and ALL static rows preserve every legal subset.
        stopifnot(sum(selection[cut$nodes])>=selection[9])
        extra <- seq.int(nrow(m$A)+1,nrow(strong$A))
        stopifnot(all(as.numeric(strong$A[extra,,drop=FALSE] %*% selection)<=1e-9))
        if(selection[9]) exact <- min(exact,sum(g$cost*selection))
      }
    }
    for(method in c("static","fractional","both")) {
      config <- list(columns=1:9,edges=g$edges,root=1L,fractional=method!="static")
      model <- if(method=="fractional") m else strong
      sol <- solve_gurobi_rcpp(model,params,FALSE,config)
      stopifnot(sol$status=="OPTIMAL",abs(sol$objval-exact)<1e-6,components(g,sol$x)==1)
    }
  }
  # Infeasibility must remain correctly detected with fractional separation on.
  disconnected <- g
  disconnected$edges <- g$edges[!(g$xy$col[g$edges[,1]]==2 & g$xy$col[g$edges[,2]]==3),,drop=FALSE]
  disconnected$adjacency <- sparseMatrix(i=c(disconnected$edges[,1],disconnected$edges[,2]),
    j=c(disconnected$edges[,2],disconnected$edges[,1]),x=1,dims=c(9,9))
  config <- list(columns=1:9,edges=disconnected$edges,root=1L,fractional=TRUE)
  for(model in list(m,strengthen(b,disconnected)))
    stopifnot(solve_gurobi_rcpp(model,params,FALSE,config)$status=="INFEASIBLE")
  writeLines("PASS: six fractional vectors checked against all 128 vertex separators each; all static rows and a fractional cut preserve all connected 3x3 selections; three cost instances match exhaustive optima in all enhanced variants; disconnected graph remains infeasible.",
    file.path(outdir,"correctness.txt"))
}

benchmark <- function() {
  trace_prioritizr()
  on.exit(untrace("gurobi",where=asNamespace("gurobi")),add=TRUE)
  rows <- list(); maps <- list()
  methods <- c("lazy","static","fractional","both","flow","prioritizr")
  for(side in c(7L,11L,15L)) {
    g <- make_grid(side); base <- build_multiscape(g)
    strong <- strengthen(base,g); flow <- add_flow(base,g)
    graph <- igraph::graph_from_adjacency_matrix(g$adjacency,mode="directed")
    ends <- igraph::ends(graph,igraph::E(graph),names=FALSE)
    oracle <- g$cost[g$root]+igraph::distances(graph,v=g$root,to=g$terminal,
      weights=g$cost[ends[,2]],mode="out")[1]
    for(rep in 0:5) {
      # Rotate method order across repetitions; retain one warmup for each.
      schedule <- methods[((seq_along(methods)+rep-1)%%length(methods))+1]
      for(method in schedule) {
        start <- Sys.time()
        if(method=="prioritizr") {
          s <- base::solve(build_prioritizr(g),force=TRUE)
          raw <- .prio$last; sol <- raw$result; x <- as.numeric(s$solution_1)
          variables <- length(raw$model$obj); constraints <- length(raw$model$rhs)
          for(key in names(params)) stopifnot(isTRUE(all.equal(as.numeric(raw$params[[key]]),as.numeric(params[[key]]))))
        } else {
          m <- switch(method,static=strong,both=strong,flow=flow,base$model)
          conf <- if(method=="flow") NULL else list(columns=base$columns,edges=g$edges,
            root=g$root,fractional=method %in% c("fractional","both"))
          sol <- solve_gurobi_rcpp(m,params,FALSE,conf)
          x <- sol$x[base$columns]; variables <- length(m$obj); constraints <- length(m$rhs)
        }
        wall <- as.numeric(difftime(Sys.time(),start,units="secs"))
        stopifnot(sol$status=="OPTIMAL",components(g,x)==1,x[g$root]>.5,x[g$terminal]>.5,
          all(abs(x-round(x))<1e-6),abs(sol$objval-oracle)<1e-6,abs(sum(g$cost*x)-oracle)<1e-6)
        if(side==7 && rep==0) maps[[method]] <- x
        if(rep>0) rows[[length(rows)+1L]] <- data.frame(side=side,units=g$n,rep=rep,method=method,
          objective=sol$objval,variables=variables,initial_constraints=constraints,
          static_rows=if(method %in% c("static","both")) nrow(strong$A)-nrow(base$model$A) else 0,
          lazy_cuts=sol$connectivity_cuts %||% 0,rejected=sol$disconnected_candidates %||% 0,
          mipnode_calls=sol$mipnode_calls %||% 0,fractional_cuts=sol$fractional_cuts %||% 0,
          mincut_calls=sol$mincut_calls %||% 0,solver_seconds=sol$runtime,wall_seconds=wall)
        cat(side,rep,method,"cost",sol$objval,"lazy",sol$connectivity_cuts %||% 0,
          "fractional",sol$fractional_cuts %||% 0,"seconds",sol$runtime,"\n")
      }
    }
  }
  results <- do.call(rbind,rows)
  stopifnot(sum(results$fractional_cuts)>0,sum(results$mipnode_calls)>0)
  write.csv(results,file.path(outdir,"timings.csv"),row.names=FALSE)
  summary <- aggregate(.~side+units+method,results[,setdiff(names(results),"rep")],median)
  write.csv(summary,file.path(outdir,"summary.csv"),row.names=FALSE)
  saveRDS(list(grid=make_grid(7),maps=maps),file.path(outdir,"maps.rds"))
  writeLines(c("PASS: all six variants attain exact shortest-path optima on all three grids.",
    "One warmup, five timed repetitions; rotated order; common PreCrush=1 and all previous parameters.",
    paste("prioritizr",packageVersion("prioritizr")),trimws(capture.output(sessionInfo()),which="right")),
    file.path(outdir,"session.txt"))
  print(summary)
}
if(!isTRUE(getOption("multiscape.strengthened.definitions_only"))) {
  check_fractional()
  benchmark()
}
