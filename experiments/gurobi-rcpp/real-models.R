# From repository root: Rscript experiments/gurobi-rcpp/real-models.R
# Captures actual solver calls, after runtime updates and numeric conditioning.
library(multiscape)
library(Matrix)
source("experiments/gurobi-rcpp/load-bridge.R")
outdir <- "experiments/gurobi-rcpp/real-results"
dir.create(outdir, recursive=TRUE, showWarnings=FALSE)
dir.create(file.path(outdir,"captures"), showWarnings=FALSE)
.parity <- new.env(parent=emptyenv())
.parity$rows <- list(); .parity$case <- ""; .parity$decisions <- list()

explicit_model <- function(m) {
  mathematical <- c("A","obj","rhs","sense","lb","ub","vtype","modelsense","objcon","start")
  metadata <- c("bounds","name","yvar","xvar","boundary_size","n_pu","n_x","n_z",
    "n_y_pu","n_y_action","n_y_intervention","n_u_intervention","w_offset","x_offset",
    "z_offset","y_pu_offset","y_action_offset","u_intervention_offset","y_intervention_offset",
    "registry","args")
  unknown <- setdiff(names(m),c(mathematical,metadata))
  if(length(unknown)) stop("Unexpected compiled model fields: ",paste(unknown,collapse=", "))
  # Drop only the explicitly audited multiscape bookkeeping fields.
  m <- m[intersect(names(m),mathematical)]
  m$A <- as(as(m$A,"generalMatrix"),"CsparseMatrix")
  m
}
violations <- function(m,x) {
  stopifnot(length(x)==length(m$obj), all(is.finite(x)))
  r <- as.numeric(m$A %*% x)-m$rhs
  row <- numeric(length(r))
  le <- m$sense %in% c("<","<="); ge <- m$sense %in% c(">",">=")
  eq <- m$sense %in% c("=","==")
  stopifnot(all(le|ge|eq))
  row[le] <- pmax(r[le],0); row[ge] <- pmax(-r[ge],0); row[eq] <- abs(r[eq])
  discrete <- m$vtype %in% c("B","I")
  c(row=max(c(0,row)), bound=max(c(0,m$lb-x,x-m$ub)),
    integer=max(c(0,abs(x[discrete]-round(x[discrete])))))
}
compare_actual_call <- function(input,params,reference) {
  m <- explicit_model(input)
  id <- length(.parity$rows)+1L
  cpp <- solve_gurobi_rcpp(m,params)
  stopifnot(identical(reference$status,cpp$status))
  if(reference$status=="INFEASIBLE") {
    stopifnot(is.null(reference$x),is.null(cpp$x))
    .parity$rows[[id]] <- data.frame(id=id,case=.parity$case,
      planning_units=input$n_pu,variables=ncol(m$A),constraints=nrow(m$A),nonzeros=length(m$A@x),
      warm_start=!is.null(m$start),status_R=reference$status,status_Rcpp=cpp$status,
      objective_R=NA_real_,objective_Rcpp=NA_real_,absolute_delta=NA_real_,relative_delta=NA_real_,
      binary_differences=NA_integer_,action_differences=NA_integer_,
      selected_actions_R=NA_integer_,selected_actions_Rcpp=NA_integer_,
      max_row_violation_R=NA_real_,max_row_violation_Rcpp=NA_real_,
      max_bound_violation_R=NA_real_,max_bound_violation_Rcpp=NA_real_,
      max_integer_violation_R=NA_real_,max_integer_violation_Rcpp=NA_real_,
      solver_seconds_R=reference$runtime,solver_seconds_Rcpp=cpp$runtime)
    saveRDS(list(model=m,params=params,R=reference,Rcpp=cpp),
      file.path(outdir,"captures",sprintf("%02d.rds",id)))
    write.csv(do.call(rbind,.parity$rows),file.path(outdir,"comparison.csv"),row.names=FALSE)
    cat("PARITY",id,.parity$case,": INFEASIBLE in both interfaces\n")
    return(invisible(NULL))
  }
  stopifnot(reference$status=="OPTIMAL")
  vr <- violations(m,reference$x); vc <- violations(m,cpp$x)
  # Absolute primal check in the exact row units sent to Gurobi.
  stopifnot(max(vr)<=1e-6,max(vc)<=1e-6)
  delta <- abs(reference$objval-cpp$objval)
  scale <- max(1,abs(reference$objval),abs(cpp$objval))
  stopifnot(delta/scale<=1e-8)
  for (s in list(reference,cpp)) stopifnot(
    abs(sum(m$obj*s$x)+(m$objcon %||% 0)-s$objval)/scale<=1e-8)
  binary <- which(m$vtype=="B")
  differing <- sum(abs(reference$x[binary]-cpp$x[binary])>1e-6)
  # Extract genuine action decision columns using the compiler's offsets.
  actions <- seq_len(input$n_x)+input$x_offset
  decision <- data.frame(index=actions,R=reference$x[actions],Rcpp=cpp$x[actions])
  .parity$decisions[[id]] <- decision
  .parity$rows[[id]] <- data.frame(id=id,case=.parity$case,
    planning_units=input$n_pu,variables=ncol(m$A),constraints=nrow(m$A),nonzeros=length(m$A@x),
    warm_start=!is.null(m$start),status_R=reference$status,status_Rcpp=cpp$status,
    objective_R=reference$objval,objective_Rcpp=cpp$objval,absolute_delta=delta,
    relative_delta=delta/scale,binary_differences=differing,
    action_differences=sum(abs(decision$R-decision$Rcpp)>1e-6),
    selected_actions_R=sum(decision$R>0.5),selected_actions_Rcpp=sum(decision$Rcpp>0.5),
    max_row_violation_R=vr["row"],max_row_violation_Rcpp=vc["row"],
    max_bound_violation_R=vr["bound"],max_bound_violation_Rcpp=vc["bound"],
    max_integer_violation_R=vr["integer"],max_integer_violation_Rcpp=vc["integer"],
    solver_seconds_R=reference$runtime,solver_seconds_Rcpp=cpp$runtime)
  saveRDS(list(model=m,params=params,R=reference,Rcpp=cpp),
    file.path(outdir,"captures",sprintf("%02d.rds",id)))
  write.csv(do.call(rbind,.parity$rows),file.path(outdir,"comparison.csv"),row.names=FALSE)
  cat(sprintf("PARITY %02d %s: %d variables, obj %.10g, delta %.3g, action differences %d\n",
    id,.parity$case,ncol(m$A),reference$objval,delta,tail(.parity$rows,1)[[1]]$action_differences))
}

# Trace entry copies the original input before the official wrapper modifies it.
# Trace exit compares its genuine return value; multiscape receives it unchanged.
trace("gurobi",where=asNamespace("gurobi"),print=FALSE,
  tracer=quote(.parity_original_input <- list(model=model,params=params)),
  exit=quote(if (!is.null(.parity_original_input$model$n_pu))
    get("compare_actual_call",envir=.GlobalEnv)(
      .parity_original_input$model,.parity_original_input$params,returnValue())))
run_suite <- function() {
  on.exit(untrace("gurobi",where=asNamespace("gurobi")),add=TRUE)
  settings <- function(p) set_solver_gurobi(p,gap_limit=0,time_limit=180,cores=1,
    verbose=FALSE,solver_params=list(Seed=1,MIPGapAbs=0,OutputFlag=0,DualReductions=0))
  sim <- load_sim_multiaction()
  base <- create_problem(sim$planning_units,sim$features,sim$dist_features,cost="cost") |>
    add_actions(sim$actions,cost=sim$action_costs) |>
    add_effects(sim$effect_assumptions) |>
    add_constraint_action_cardinality(count=1,sense="max") |>
    add_constraint_targets_relative(.3)
  .parity$case <- "Sim64_cost"
  multiscape::solve(settings(add_objective_min_cost(base,alias="cost")))
  spatial <- base |> add_spatial_boundary(include_self=TRUE,edge_factor=.5) |>
    add_objective_min_cost(alias="cost") |>
    add_objective_min_fragmentation_planning_units(alias="frag")
  .parity$case <- "Sim64_weighted"
  weighted <- spatial |> set_method_weighted_sum(aliases=c("cost","frag"),
    runs=set_runs_manual(data.frame(weight_cost=1,weight_frag=c(0,.1,1))),
    normalize_weights=FALSE,objective_scaling=FALSE)
  sw <- multiscape::solve(settings(weighted))
  vals <- get_objectives(sw)
  .parity$case <- "Sim64_epsilon"
  eps <- spatial |> set_method_epsilon_constraint(primary="cost",aliases=c("cost","frag"),
    runs=set_runs_manual(data.frame(eps_frag=seq(min(vals$frag),max(vals$frag),length.out=3))))
  multiscape::solve(settings(eps))

  cat("Loading full Meseta Iberica dataset\n")
  meseta <- load_meseta()
  cat(nrow(meseta$planning_units),"planning units;",nrow(meseta$features),"features\n")
  realbase <- create_problem(meseta$planning_units,meseta$features,meseta$dist_features,cost="cost") |>
    add_actions(meseta$actions,cost=meseta$action_costs) |>
    add_effects(meseta$outcomes) |>
    add_constraint_action_cardinality(count=1,sense="max")
  for (factor in c(.5,1,1.5)) {
    .parity$case <- paste0("Meseta_target_",factor)
    targets <- meseta$targets
    stopifnot("target" %in% names(targets))
    targets$target <- targets$target*factor
    p <- realbase |> add_constraint_targets_absolute(targets) |>
      add_objective_min_cost(include_pu_cost=FALSE,alias="cost")
    p <- compile_model(p)
    tryCatch(multiscape::solve(settings(p)),error=function(e) {
      last <- tail(.parity$rows,1)[[1]]
      if (!identical(last$case,.parity$case) || last$status_R!="INFEASIBLE" ||
          !grepl("infeasible",conditionMessage(e),ignore.case=TRUE)) stop(e)
      cat("Expected infeasibility propagated by multiscape:",conditionMessage(e),"\n")
    })
    id <- length(.parity$rows)
    if(.parity$rows[[id]]$status_R=="INFEASIBLE") next
    # Key action decisions in the same row order as the compiled decision table.
    da <- p$data$dist_actions_model
    decision <- .parity$decisions[[id]]
    stopifnot(nrow(da)==nrow(decision))
    saveRDS(list(pu=meseta$planning_units,actions=meseta$actions,
      decisions=cbind(da,decision)),file.path(outdir,paste0(.parity$case,"-map.rds")))
  }
  saveRDS(.parity$decisions,file.path(outdir,"action-decisions.rds"))
  writeLines(trimws(c(paste("multiscape:",packageVersion("multiscape")),
    paste("Gurobi R:",packageVersion("gurobi")),capture.output(sessionInfo())),which="right"),
    file.path(outdir,"session.txt"))
  cat("PASS:",length(.parity$rows),"actual multiscape solver calls compared\n")
}
run_suite()
source("experiments/gurobi-rcpp/validate-real-inputs.R")
