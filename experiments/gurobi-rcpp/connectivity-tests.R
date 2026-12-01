# Run from repository root. Actual multiscape model + lazy connectivity vs flow
# vs prioritizr::add_contiguity_constraints(), using the same Gurobi installation.
library(Matrix)
library(multiscape)
stopifnot(requireNamespace("prioritizr"),requireNamespace("igraph"))
source("experiments/gurobi-rcpp/load-bridge.R")
outdir <- "experiments/gurobi-rcpp/connectivity-results"
dir.create(outdir,showWarnings=FALSE)
params <- list(OutputFlag=0L,Threads=1L,Seed=1L,MIPGap=0,MIPGapAbs=0,
  TimeLimit=60,Presolve=2L,FeasibilityTol=1e-9,IntFeasTol=1e-9,DualReductions=0L)
make_grid <- function(side) {
  xy <- expand.grid(col=seq_len(side),row=seq_len(side)); n <- nrow(xy)
  middle <- (side+1L)%/%2L
  root <- which(xy$row==middle & xy$col==2)
  terminal <- which(xy$row==middle & xy$col==side-1)
  # Unique cheap direct corridor; strictly positive costs everywhere.
  cost <- 3 + ((seq_len(n)*37)%%101)/200
  cost[xy$row==middle] <- 1.2 + xy$col[xy$row==middle]/1000
  cost[c(root,terminal)] <- 1
  edges <- rbind(cbind(which(xy$col<side),which(xy$col<side)+1L),
    cbind(which(xy$row<side),which(xy$row<side)+side))
  list(side=side,n=n,xy=xy,root=root,terminal=terminal,cost=cost,edges=edges,
    adjacency=sparseMatrix(i=c(edges[,1],edges[,2]),j=c(edges[,2],edges[,1]),x=1,dims=c(n,n)))
}
components <- function(g,x) {
  selected <- which(x>.5)
  if(!length(selected)) return(0L)
  graph <- igraph::graph_from_adjacency_matrix(g$adjacency[selected,selected,drop=FALSE],mode="undirected")
  igraph::components(graph)$no
}
build_multiscape <- function(g) {
  pu <- data.frame(id=seq_len(g$n),cost=g$cost)
  p <- multiscape::create_problem(pu,data.frame(id=1:2,name=c("left","right")),
    data.frame(pu=c(g$root,g$terminal),feature=1:2,amount=1),cost="cost") |>
    multiscape::add_actions(data.frame(id="reserve"),cost=0) |>
    multiscape::add_effects(data.frame(action="reserve",feature=1:2,effect=0)) |>
    multiscape::add_constraint_targets_absolute(1) |>
    multiscape::add_constraint_locked_planning_units(locked_in=g$root) |>
    multiscape::add_objective_min_cost(alias="cost") |>
    multiscape::compile_model()
  raw <- multiscape:::.pa_model_from_ptr(p$data$model_ptr,args=p$data$model_args,drop_triplets=TRUE)
  m <- raw[c("A","obj","rhs","sense","vtype","modelsense")]
  m$lb <- raw$bounds$lower$val; m$ub <- raw$bounds$upper$val
  m$sense[m$sense=="=="] <- "="
  columns <- seq_len(g$n)+raw$w_offset
  # Reinforce the existing root constraint as a bound required by the callback.
  m$lb[columns[g$root]] <- 1; m$ub[columns[g$root]] <- 1
  list(model=m,columns=columns)
}
add_flow <- function(base,g) {
  m <- base$model; original <- length(m$obj)
  arcs <- rbind(g$edges,g$edges[,2:1,drop=FALSE]); a <- nrow(arcs)
  # One unit consumed at each selected non-root vertex; root supplies their sum.
  balance <- sparseMatrix(i=c(arcs[,2],arcs[,1]),
    j=rep(seq_len(a),2),x=rep(c(1,-1),each=a),dims=c(g$n,a))
  select <- sparseMatrix(i=seq_len(g$n),j=base$columns,x=-1,dims=c(g$n,original))
  select[g$root,] <- 0
  select[g$root,base$columns[-g$root]] <- 1
  # Separate tail/head capacity rows so every flow endpoint must be selected.
  tailcap <- sparseMatrix(i=seq_len(a),j=base$columns[arcs[,1]],x=-(g$n-1),dims=c(a,original))
  headcap <- sparseMatrix(i=seq_len(a),j=base$columns[arcs[,2]],x=-(g$n-1),dims=c(a,original))
  m$A <- rbind(cbind(m$A,Matrix(0,nrow(m$A),a,sparse=TRUE)),cbind(select,balance),
    cbind(tailcap,Diagonal(a)),cbind(headcap,Diagonal(a)))
  m$A <- as(as(m$A,"generalMatrix"),"CsparseMatrix")
  m$obj <- c(m$obj,rep(0,a)); m$lb <- c(m$lb,rep(0,a)); m$ub <- c(m$ub,rep(g$n-1,a))
  m$vtype <- c(m$vtype,rep("C",a)); m$rhs <- c(m$rhs,rep(0,g$n+2*a))
  m$sense <- c(m$sense,rep("=",g$n),rep("<=",2*a)); m
}
build_prioritizr <- function(g) {
  pu <- data.frame(id=seq_len(g$n),cost=g$cost,left=as.numeric(seq_len(g$n)==g$root),right=as.numeric(seq_len(g$n)==g$terminal))
  prioritizr::problem(pu,features=c("left","right"),cost_column="cost") |>
    prioritizr::add_min_set_objective() |>
    prioritizr::add_absolute_targets(1) |>
    prioritizr::add_locked_in_constraints(g$root) |>
    prioritizr::add_contiguity_constraints(data=g$adjacency) |>
    prioritizr::add_binary_decisions() |>
    prioritizr::add_gurobi_solver(gap=0,time_limit=60,threads=1,presolve=2,verbose=FALSE,control=params)
}
.prio <- new.env(); .prio$last <- NULL
trace_prioritizr <- function() trace("gurobi",where=asNamespace("gurobi"),print=FALSE,
  exit=quote({
    .capture_env <- get(".prio",envir=.GlobalEnv)
    .capture_env$last <- list(model=model,params=params,result=returnValue())
  }))
run <- function() {
  trace_prioritizr()
  on.exit(untrace("gurobi",where=asNamespace("gurobi")),add=TRUE)
  rows <- list(); maps <- list(); event_logs <- list()
  for(side in c(7L,11L,15L)) {
    g <- make_grid(side); base <- build_multiscape(g); flow <- add_flow(base,g)
    conf <- list(columns=base$columns,edges=g$edges,root=g$root)
    # Independent shortest-path optimum: each path pays its destination cost.
    graph <- igraph::graph_from_adjacency_matrix(g$adjacency,mode="directed")
    ends <- igraph::ends(graph,igraph::E(graph),names=FALSE)
    igraph::E(graph)$weight <- g$cost[ends[,2]]
    oracle <- g$cost[g$root]+igraph::distances(graph,v=g$root,to=g$terminal,weights=igraph::E(graph)$weight,mode="out")[1]
    for(rep in 0:5) for(method in c("unconnected","lazy","flow","prioritizr")) {
      start <- Sys.time()
      if(method=="prioritizr") {
        problem <- build_prioritizr(g)
        # Empty-feature cells are deliberately valid corridors in this fixture.
        s <- base::solve(problem,force=TRUE)
        raw <- .prio$last; sol <- raw$result
        x <- as.numeric(s$solution_1)
        variables <- length(raw$model$obj); constraints <- length(raw$model$rhs)
        # Verify the shared search parameters at the actual solver boundary.
        for(key in names(params)) stopifnot(isTRUE(all.equal(as.numeric(raw$params[[key]]),as.numeric(params[[key]]))))
      } else {
        m <- if(method=="flow") flow else base$model
        sol <- if(method=="lazy") solve_gurobi_rcpp(m,params,TRUE,conf) else solve_gurobi_rcpp(m,params)
        x <- sol$x[base$columns]
        variables <- length(m$obj); constraints <- length(m$rhs)
      }
      wall <- as.numeric(difftime(Sys.time(),start,units="secs"))
      stopifnot(sol$status=="OPTIMAL",length(x)==g$n,all(abs(x-round(x))<1e-6),
        x[g$root]>.5,x[g$terminal]>.5,abs(sum(g$cost*x)-sol$objval)<1e-6)
      nc <- components(g,x)
      if(method=="unconnected") stopifnot(nc==2,abs(sol$objval-2)<1e-6)
      else stopifnot(nc==1,abs(sol$objval-oracle)<1e-6)
      if(method=="lazy") stopifnot(sol$connectivity_cuts>0,sol$disconnected_candidates>0,sol$mipsol_dropped==0)
      if(rep==0 && side==7) {
        maps[[method]] <- x
        if(method=="lazy") event_logs[["grid7"]] <- sol$mipsol_events
      }
      if(rep>0) rows[[length(rows)+1L]] <- data.frame(side=side,units=g$n,rep=rep,method=method,
        objective=sol$objval,components=nc,variables=variables,initial_constraints=constraints,
        lazy_cuts=sol$connectivity_cuts %||% 0,rejected=sol$disconnected_candidates %||% 0,
        solver_seconds=sol$runtime,wall_seconds=wall)
      cat(side,rep,method,"cost",sol$objval,"components",nc,"seconds",sol$runtime,"\n")
    }
  }
  results <- do.call(rbind,rows)
  write.csv(results,file.path(outdir,"timings.csv"),row.names=FALSE)
  write.csv(event_logs$grid7,file.path(outdir,"grid7-lazy-events.csv"),row.names=FALSE)
  saveRDS(list(grid=make_grid(7),maps=maps),file.path(outdir,"maps.rds"))
  summary <- aggregate(cbind(solver_seconds,wall_seconds,variables,initial_constraints,lazy_cuts,rejected,objective)~side+method,
    results,median)
  write.csv(summary,file.path(outdir,"summary.csv"),row.names=FALSE)
  writeLines(c(paste("prioritizr",packageVersion("prioritizr")),paste("multiscape",packageVersion("multiscape")),
    "PASS: 3 grids, 3 connected formulations, shortest-path oracle, 5 timed repeats after warmup.",
    trimws(capture.output(sessionInfo()),which="right")),file.path(outdir,"session.txt"))
  print(summary)
}
check_small_cases <- function() {
  g <- make_grid(3); g$root <- 1L; g$terminal <- 9L
  for(seed in 1:3) {
    set.seed(seed); g$cost <- round(runif(9,1,5),3)
    m <- list(A=sparseMatrix(i=1:2,j=c(1,9),x=1,dims=c(2,9)),obj=g$cost,
      rhs=c(1,1),sense=c(">=",">="),vtype=rep("B",9),modelsense="min",
      lb=c(1,rep(0,8)),ub=rep(1,9))
    b <- list(model=m,columns=1:9)
    conf <- list(columns=1:9,edges=g$edges,root=1L)
    exact <- Inf
    for(mask in 0:511) {
      x <- as.integer(intToBits(mask))[1:9]
      if(x[1] && x[9] && components(g,x)==1) exact <- min(exact,sum(g$cost*x))
    }
    lazy <- solve_gurobi_rcpp(m,params,FALSE,conf)
    flow <- solve_gurobi_rcpp(add_flow(b,g),params)
    stopifnot(lazy$status=="OPTIMAL",flow$status=="OPTIMAL",
      abs(lazy$objval-exact)<1e-6,abs(flow$objval-exact)<1e-6,
      components(g,lazy$x)==1,is.null(lazy$mipsol_events))
  }
  # Disconnected input graph: no legal path between mandatory terminal cells.
  g$edges <- g$edges[!((g$xy$col[g$edges[,1]]==2 & g$xy$col[g$edges[,2]]==3)),,drop=FALSE]
  conf$edges <- g$edges
  lazy <- solve_gurobi_rcpp(m,params,TRUE,conf)
  flow <- solve_gurobi_rcpp(add_flow(b,g),params)
  stopifnot(lazy$status=="INFEASIBLE",flow$status=="INFEASIBLE")
  invalid <- m; invalid$lb[1] <- 0
  stopifnot(inherits(try(solve_gurobi_rcpp(invalid,params,FALSE,conf),silent=TRUE),"try-error"))
  writeLines("PASS: three 3x3 cost instances checked against all 512 subsets; disconnected graph; unlocked root rejected; enforcement without recording.",
    file.path(outdir,"edge-tests.txt"))
}
if(!isTRUE(getOption("multiscape.connectivity.definitions_only"))) {
  check_small_cases()
  run()
}
