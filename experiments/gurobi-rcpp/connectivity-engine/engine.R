# Experimental common interface; definitions only. setup.R loads native helpers.
# Contract: compiled cost-minimizing model, exclusive actions, fixed root,
# and a known feasible seed. Does not change the public multiscape solver.
connectivity_prepare <- function(z, backend=c("flow","lazy","root")) {
 backend<-match.arg(backend);t<-clock()
 stopifnot(z$g$n==z$n,length(z$b$columns)==z$n,
  identical(as.character(z$b$pu_ids),as.character(z$pu$id)),
  all(z$b$model$obj>=0),evaluate(z,z$seed)$valid)
 model<-if(backend=="flow") add_flow(z$b,z$g) else z$b$model
 config<-if(backend=="flow") NULL else conf(z)
 if(!is.null(config)) {config$fractional<-backend=="root";config$root_only<-backend=="root"}
 structure(list(case=z,backend=backend,model=model,config=config,
  preparation_seconds=clock()-t),class="multiscape_connectivity_engine")
}

connectivity_solve <- function(engine,epsilon=0,seconds=30,seed=1L,
 previous=NULL,reuse=TRUE,heuristic=TRUE,heuristic_seconds=2) {
 stopifnot(inherits(engine,"multiscape_connectivity_engine"),is.finite(seconds),seconds>0,
  is.finite(epsilon),epsilon>=0,heuristic_seconds>=0)
 z<-engine$case;t<-clock();start<-z$seed
 stopifnot(evaluate(z,start,epsilon)$valid)
 used_previous<-FALSE
 if(reuse&&!is.null(previous)&&evaluate(z,previous,epsilon)$valid&&
    evaluate(z,previous)$cost<evaluate(z,start)$cost-1e-8) {
  start<-previous;used_previous<-TRUE
 }
 initial_cost<-evaluate(z,start)$cost;hsec<-0;changes<-0L
 if(heuristic) {
  h<-improve_start(z,start,epsilon,min(heuristic_seconds,seconds),seed)
  start<-h$x;hsec<-h$seconds;changes<-h$changes
 }
 m<-addrow(engine$model,c(z$cvec,rep(0,length(engine$model$obj)-length(z$cvec))),">=",epsilon)
 m$start<-if(engine$backend=="flow") flow_start(z,start) else start
 stopifnot(row_violation(m,m$start)<1e-6)
 preparation<-clock()-t;remaining<-seconds-preparation
 if(remaining>0) {
  p<-parms;p$TimeLimit<-remaining;p$Seed<-as.integer(seed)
  s<-solve_gurobi_rcpp(m,p,TRUE,engine$config)
 } else s<-list(status="PREPARATION_LIMIT",x=NULL,objbound=0,runtime=0,nodecount=0,mipgap=NA_real_)
 wall<-clock()-t;x<-if(is.null(s$x)) NULL else s$x[seq_along(z$b$model$obj)]
 if(!is.null(x)) stopifnot(row_violation(m,s$x)<1e-6,evaluate(z,x,epsilon)$valid,
  abs(evaluate(z,x)$cost-s$objval)<1e-6)
 fallback<-is.null(x)||evaluate(z,x)$cost>evaluate(z,start)$cost+1e-7
 if(fallback) x<-start
 v<-evaluate(z,x,epsilon)
 stopifnot(v$valid,s$status!="INFEASIBLE",s$objbound<=v$cost+1e-6)
 if(s$status=="OPTIMAL") stopifnot(abs(s$objval-v$cost)<1e-6)
 list(x=x,solver=s,validation=v,row=data.frame(case=z$id,n=z$n,species=z$k,
  backend=engine$backend,heuristic=heuristic,reuse=reuse,seed=seed,epsilon=epsilon,
  budget_seconds=seconds,status=s$status,cost=v$cost,carbon=v$carbon,bound=s$objbound,
  gap=max(0,(v$cost-s$objbound)/max(1,abs(v$cost))),valid=v$valid,
  residual=v$residual,minimum_target_ratio=min(v$achieved/z$targets),units=v$units,
  wall_seconds=wall,solver_seconds=s$runtime,start_seconds=preparation,
  setup_seconds=engine$preparation_seconds,overshoot=wall>seconds+1,
  heuristic_seconds=hsec,heuristic_changes=changes,initial_cost=initial_cost,
  start_cost=evaluate(z,start)$cost,used_previous=used_previous,
  fallback=fallback,nodes=s$nodecount,lazy_cuts=s$connectivity_cuts%||%0,
  fractional_cuts=s$fractional_cuts%||%0,fractional_seconds=s$fractional_seconds%||%0))
}

connectivity_sweep <- function(engine,epsilon,seconds=30,seed=1L,
 reuse=TRUE,heuristic=TRUE) {
 previous<-NULL;results<-vector("list",length(epsilon))
 for(i in seq_along(epsilon)) {
  results[[i]]<-connectivity_solve(engine,epsilon[i],seconds,seed,previous,reuse,heuristic)
  previous<-results[[i]]$x
 }
 results
}
