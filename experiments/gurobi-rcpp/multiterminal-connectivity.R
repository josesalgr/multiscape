# Larger, non-corridor instances; retain bounds/gaps at the common time limit.
options(multiscape.strengthened.definitions_only=TRUE)
source("experiments/gurobi-rcpp/strengthened-connectivity.R")
options(multiscape.strengthened.definitions_only=NULL)
outdir <- "experiments/gurobi-rcpp/multiterminal-results"
dir.create(outdir,showWarnings=FALSE)
params$TimeLimit <- 10L

make_multi <- function(side,k) {
  g <- make_grid(side)
  middle <- (side+1L)%/%2L
  anchors <- rbind(c(2,2),c(side-1,side-1),c(side-1,2),c(2,side-1),
    c(middle,middle),c(middle,2),c(side-1,middle),c(middle,side-1))
  g$terminals <- vapply(seq_len(k),function(i) which(g$xy$col==anchors[i,1] & g$xy$row==anchors[i,2]),integer(1))
  g$root <- g$terminals[1]; g$terminal <- g$terminals[k]
  set.seed(9000+side); g$cost <- round(runif(g$n,1,5),3)
  g
}
multi_base <- function(g) {
  k <- length(g$terminals)
  p <- suppressWarnings(multiscape::create_problem(data.frame(id=seq_len(g$n),cost=g$cost),
    data.frame(id=seq_len(k),name=paste0("terminal_",seq_len(k))),
    data.frame(pu=g$terminals,feature=seq_len(k),amount=1),cost="cost")) |>
    multiscape::add_actions(data.frame(id="reserve"),cost=0) |>
    multiscape::add_effects(data.frame(action="reserve",feature=seq_len(k),effect=0)) |>
    multiscape::add_constraint_targets_absolute(1) |>
    multiscape::add_constraint_locked_planning_units(locked_in=g$terminals) |>
    multiscape::add_objective_min_cost(alias="cost") |>
    multiscape::compile_model()
  raw <- multiscape:::.pa_model_from_ptr(p$data$model_ptr,args=p$data$model_args,drop_triplets=TRUE)
  m <- raw[c("A","obj","rhs","sense","vtype","modelsense")]
  m$lb <- raw$bounds$lower$val; m$ub <- raw$bounds$upper$val
  m$sense[m$sense=="=="] <- "="
  columns <- seq_len(g$n)+raw$w_offset
  m$lb[columns[g$terminals]] <- 1; m$ub[columns[g$terminals]] <- 1
  list(model=m,columns=columns)
}
multi_prioritizr <- function(g,start=NULL,hard=TRUE) {
  pu <- data.frame(id=seq_len(g$n),cost=g$cost)
  features <- paste0("terminal_",seq_along(g$terminals))
  for(j in seq_along(features)) pu[[features[j]]] <- as.numeric(seq_len(g$n)==g$terminals[j])
  p <- prioritizr::problem(pu,features=features,cost_column="cost") |>
    prioritizr::add_min_set_objective() |>
    prioritizr::add_absolute_targets(1) |>
    prioritizr::add_locked_in_constraints(g$terminals)
  if(hard) p <- prioritizr::add_contiguity_constraints(p,data=g$adjacency)
  p |>
    prioritizr::add_binary_decisions() |>
    prioritizr::add_gurobi_solver(gap=0,time_limit=params$TimeLimit,threads=1,presolve=2,
      verbose=FALSE,control=params,start_solution=if(is.null(start)) NULL else data.frame(solution_1=start))
}
solve_prior <- function(g,start=NULL) {
  s <- suppressWarnings(base::solve(multi_prioritizr(g,start),force=TRUE))
  raw <- .prio$last
  if(!is.null(raw$result$x)) stopifnot(all(abs(raw$result$x[seq_len(g$n)]-as.numeric(s$solution_1))<1e-6))
  for(key in names(params)) stopifnot(isTRUE(all.equal(as.numeric(raw$params[[key]]),as.numeric(params[[key]]))))
  if(!is.null(start)) stopifnot(all(raw$model$start[seq_len(g$n)]==start))
  list(sol=raw$result,x=as.numeric(s$solution_1),model=raw$model)
}
check_multi <- function() {
  trace_prioritizr(); on.exit(untrace("gurobi",where=asNamespace("gurobi")),add=TRUE)
  g <- make_grid(3); g$root <- 1L; g$terminal <- 7L; g$terminals <- c(1L,3L,7L)
  g$cost <- c(1,100,1,1,1,1,1,1,100)
  exact <- Inf; best <- NULL
  for(mask in 0:511) {
    x <- as.integer(intToBits(mask))[1:9]
    if(all(x[g$terminals]==1) && components(g,x)==1 && sum(g$cost*x)<exact) {
      exact <- sum(g$cost*x); best <- x
    }
  }
  b <- multi_base(g); strong <- strengthen(b,g)
  rows <- list()
  for(method in c("static","both","flow")) {
    model <- if(method=="flow") add_flow(b,g) else strong
    config <- if(method=="flow") NULL else list(columns=b$columns,edges=g$edges,root=g$root,fractional=method=="both")
    sol <- solve_gurobi_rcpp(model,params,FALSE,config)
    stopifnot(sol$status=="OPTIMAL",abs(sol$objval-exact)<1e-6,components(g,sol$x[b$columns])==1)
    rows[[method]] <- data.frame(method=method,objective=sol$objval,exhaustive_optimum=exact)
  }
  pr <- solve_prior(g)
  stopifnot(pr$sol$status=="OPTIMAL",components(g,pr$x)==1,all(pr$x[g$terminals]>.5))
  rows$prioritizr <- data.frame(method="prioritizr",objective=pr$sol$objval,exhaustive_optimum=exact)
  fixed <- pr$model
  fixed$lb[1:9] <- best; fixed$ub[1:9] <- best
  check <- gurobi::gurobi(fixed,params)
  fixed_status <- check$status
  suppressWarnings(base::solve(multi_prioritizr(g,hard=FALSE),force=TRUE))
  relaxed <- .prio$last$model
  relaxed$lb[1:9] <- best; relaxed$ub[1:9] <- best
  relaxed_check <- gurobi::gurobi(relaxed,params)
  stopifnot(relaxed_check$status=="OPTIMAL",abs(relaxed_check$objval-exact)<1e-6)
  saveRDS(list(prioritizr_model=pr$model,params=params,true_optimum=exact,
    true_selection=best,prioritizr_fixed_status=fixed_status,without_contiguity_status=relaxed_check$status),
    file.path(outdir,"counterexample-model.rds"))
  write.csv(do.call(rbind,rows),file.path(outdir,"tiny-correctness.csv"),row.names=FALSE)
  writeLines(c(paste("Exhaustive optimum:",exact),paste("prioritizr optimum:",pr$sol$objval),
    paste("Status of prioritizr model with true optimal PU selection fixed:",fixed_status),
    paste("Same selection without prioritizr contiguity constraints:",relaxed_check$status)),
    file.path(outdir,"prioritizr-equivalence.txt"))
  saveRDS(list(grid=g,true_selection=best,prioritizr_selection=pr$x),file.path(outdir,"tiny-counterexample.rds"))
  cat("TINY CHECK:","exact",exact,"prioritizr",pr$sol$objval,"fixed true selection",fixed_status,"\n")
}

benchmark_multi <- function(pilot=FALSE) {
  trace_prioritizr(); on.exit(untrace("gurobi",where=asNamespace("gurobi")),add=TRUE)
  rows <- list(); snapshots <- list()
  specs <- data.frame(side=c(20L,30L,40L),terminals=c(4L,6L,8L))
  methods <- c("static","both","flow","prioritizr")
  for(i in seq_len(nrow(specs))) {
    g <- make_multi(specs$side[i],specs$terminals[i])
    b <- multi_base(g); strong <- strengthen(b,g); flow <- add_flow(b,g)
    # Two monotone root-terminal unions are valid in all compared formulations.
    # Pick the cheaper one, independently of optimization; share it with all.
    starts <- lapply(c("horizontal","vertical"),function(order) {
      # prioritizr 8.1.0 orients its auxiliary connections towards lower IDs.
      # Anchor the common start at the highest-ID mandatory vertex, then use
      # decreasing-coordinate paths. The actual native root stays unchanged.
      selection <- integer(g$n); anchor <- g$terminals[which.max(g$terminals)]
      rootxy <- g$xy[anchor,]
      for(t in g$terminals) {
        target <- g$xy[t,]
        if(order=="horizontal") keep <- (g$xy$row==rootxy$row & g$xy$col>=target$col & g$xy$col<=rootxy$col) |
          (g$xy$col==target$col & g$xy$row>=target$row & g$xy$row<=rootxy$row)
        else keep <- (g$xy$col==rootxy$col & g$xy$row>=target$row & g$xy$row<=rootxy$row) |
          (g$xy$row==target$row & g$xy$col>=target$col & g$xy$col<=rootxy$col)
        selection[keep] <- 1L
      }
      selection
    })
    start_plan <- starts[[which.min(vapply(starts,function(x)sum(g$cost*x),numeric(1)))]]
    stopifnot(components(g,start_plan)==1,all(start_plan[g$terminals]==1))
    start_cost <- sum(g$cost*start_plan)
    native_start <- function(m) { m$start <- rep(NA_real_,length(m$obj)); m$start[b$columns] <- start_plan; m }
    strong <- native_start(strong); flow <- native_start(flow)
    for(rep in if(pilot) 0L else 0:3) {
      schedule <- methods[((seq_along(methods)+rep-1)%%length(methods))+1]
      for(method in schedule) {
        begun <- Sys.time()
        if(method=="prioritizr") {
          answer <- solve_prior(g,start_plan)
          sol <- answer$sol; x <- answer$x; model <- answer$model
        } else {
          model <- if(method=="flow") flow else strong
          config <- if(method=="flow") NULL else list(columns=b$columns,edges=g$edges,root=g$root,fractional=method=="both")
          sol <- solve_gurobi_rcpp(model,params,FALSE,config)
          x <- if(is.null(sol$x)) NULL else sol$x[b$columns]
        }
        wall <- as.numeric(difftime(Sys.time(),begun,units="secs"))
        if(length(x)) stopifnot(all(is.finite(x)),all(abs(x-round(x))<1e-6),
          all(x[g$terminals]>.5),components(g,x)==1,abs(sum(g$cost*x)-sol$objval)<1e-5)
        row <- data.frame(side=g$side,units=g$n,terminals=length(g$terminals),rep=rep,warmup=rep==0,
          method=method,status=sol$status,start_cost=start_cost,objective=sol$objval %||% NA_real_,bound=sol$objbound %||% NA_real_,
          gap=sol$mipgap %||% NA_real_,nodes=sol$nodecount %||% NA_real_,
          variables=length(model$obj),constraints=length(model$rhs),
          lazy_cuts=sol$connectivity_cuts %||% 0,fractional_cuts=sol$fractional_cuts %||% 0,
          mipnode_calls=sol$mipnode_calls %||% 0,mincut_calls=sol$mincut_calls %||% 0,
          solver_seconds=sol$runtime,wall_seconds=wall)
        rows[[length(rows)+1L]] <- row
        if(rep %in% c(0,1)) snapshots[[paste(g$side,method,rep,sep="_")]] <- list(grid=g,selection=x)
        write.csv(do.call(rbind,rows),file.path(outdir,if(pilot) "pilot.csv" else "timings.csv"),row.names=FALSE)
        saveRDS(snapshots,file.path(outdir,if(pilot) "pilot-maps.rds" else "maps.rds"))
        cat(g$side,length(g$terminals),rep,method,sol$status,"UB",row$objective,
          "LB",row$bound,"gap",row$gap,"sec",row$solver_seconds,"\n")
      }
    }
  }
  writeLines(c(paste("prioritizr",packageVersion("prioritizr")),
    "Common 10s limit, 1 thread, gap target 0, PreCrush=1, same connected monotone warm start per instance.",
    trimws(capture.output(sessionInfo()),which="right")),file.path(outdir,"session.txt"))
}
args <- commandArgs(trailingOnly=TRUE)
if(!isTRUE(getOption("multiscape.multiterminal.definitions_only"))) {
  check_multi()
  if(!"--check-only" %in% args) benchmark_multi("--pilot" %in% args)
}
