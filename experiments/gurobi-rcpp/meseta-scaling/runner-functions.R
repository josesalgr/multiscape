source("experiments/gurobi-rcpp/meseta-scaling/functions.R")
all_rows<-if(file.exists(file.path(sc_out,"runs.csv"))) {
 d<-read.csv(file.path(sc_out,"runs.csv"));lapply(seq_len(nrow(d)),function(i) d[i,,drop=FALSE])
} else list()
load_z<-function(id) readRDS(file.path(sc_out,paste0(id,".local.rds")))
solve_one<-function(z,base,eps,method,seed,budget,previous=NULL,adaptive=FALSE,heuristic_gate=FALSE) {
 actual_method<-switch(method,adaptive_flow="flow",adaptive_lazy="lazy",adaptive="fractional",method)
 t<-clock();coef<-c(z$cvec,rep(0,length(base$obj)-length(z$cvec)));m<-addrow(base,coef,">=",eps)
 start<-z$seed;v0<-evaluate(z,start,eps);stopifnot(v0$valid)
 if(!is.null(previous)&&evaluate(z,previous,eps)$valid&&evaluate(z,previous,eps)$cost<v0$cost) start<-previous
 hs<-0;hc<-0;hi<-evaluate(z,start,eps)$cost
 if(adaptive&&heuristic_gate) {
  h<-improve_start(z,start,eps,seconds=2,seed=seed)
  start<-h$x;hs<-h$seconds;hc<-h$changes
 }
 m$start<-if(actual_method=="flow") flow_start(z,start) else start
 # Objective length can include flow variables; the carbon row is zero there.
 stopifnot(length(m$start)==length(m$obj),row_violation(m,m$start)<1e-6)
 prep<-clock()-t;pp<-parms;pp$Seed<-seed;pp$TimeLimit<-max(.01,budget-prep)
 cc<-configuration(z,if(actual_method=="fractional_root") "fractional" else actual_method)
 if(method=="fractional_root") cc$root_only<-TRUE
 s<-solve_gurobi_rcpp(m,pp,TRUE,cc);wall<-clock()-t
 origin<-"solver";x<-if(is.null(s$x)) NULL else s$x[seq_along(z$b$model$obj)]
 if(!is.null(s$x)) stopifnot(row_violation(m,s$x)<1e-6,evaluate(z,x,eps)$valid,
  abs(evaluate(z,x)$cost-s$objval)<1e-6)
 if(is.null(x)||evaluate(z,x)$cost>evaluate(z,start)$cost+1e-7) {x<-start;origin<-"validated_start_fallback"}
 vv<-evaluate(z,x,eps);stopifnot(vv$valid,s$status!="INFEASIBLE",s$objbound<=vv$cost+1e-6)
 if(s$status=="OPTIMAL") stopifnot(abs(vv$cost-s$objval)<1e-6)
 list(s=s,x=x,v=vv,row=data.frame(case=z$id,n=z$n,species=z$k,seed=seed,epsilon=eps,method=method,
  status=s$status,origin=origin,cost=vv$cost,carbon=vv$carbon,bound=s$objbound,
  gap=(vv$cost-s$objbound)/max(1,abs(vv$cost)),solver_gap=s$mipgap,valid=vv$valid,
  units=vv$units,max_residual=vv$residual,minimum_target_ratio=min(vv$achieved/z$targets),
  wall_seconds=wall,solver_seconds=s$runtime,preparation_seconds=prep,budget_seconds=budget,
  overshoot=wall>budget+1,used_previous=!is.null(previous),heuristic_seconds=hs,
  heuristic_changes=hc,heuristic_initial_cost=hi,heuristic_final_cost=evaluate(z,start)$cost,
  nodes=s$nodecount,lazy_cuts=s$connectivity_cuts%||%0,fractional_cuts=s$fractional_cuts%||%0,
  fractional_seconds=s$fractional_seconds%||%0,lazy_seconds=s$lazy_seconds%||%0,
  variables=length(m$obj),constraints=nrow(m$A)))
}
prepared<-function(z,method) {
 if(method%in%c("flow","adaptive_flow")) {
  m<-add_flow(z$b,z$g)
  # solve_one expects a carbon vector matching the extended model.
  list(model=m,carbon=c(z$cvec,rep(0,length(m$obj)-length(z$cvec))))
 } else list(model=z$b$model,carbon=z$cvec)
}
run_sweep<-function(case,methods,phase="main",reuse=TRUE,budget=30,gate=FALSE) {
 z<-load_z(case);eps<-sort(unique(c(0,ceiling(.9*evaluate(z,z$seed)$carbon),evaluate(z,z$seed)$carbon)),decreasing=TRUE)
 bases<-lapply(methods,function(m) prepared(z,m));names(bases)<-methods
 for(seed in 1:3) {
  previous<-setNames(vector("list",length(methods)),methods);last_hard<-setNames(as.list(rep(gate,length(methods))),methods)
  for(e in seq_along(eps)) for(method in methods[((seq_along(methods)+seed+e-2)%%length(methods))+1]) {
   done<-which(vapply(all_rows,function(r) r$case==case&&r$phase==phase&&r$seed==seed&&r$epsilon_index==e&&r$method==method,TRUE))
   if(length(done)) {
    stopifnot(length(done)==1L)
    result<-readRDS(file.path(sc_out,"runs",sprintf("%04d.local.rds",done)))
    previous[[method]]<-result$x
    last_hard[[method]]<-result$s$status!="OPTIMAL"||result$row$solver_seconds>10||result$row$gap>.02
    next
   }
   b<-bases[[method]]
   result<-solve_one(z,b$model,eps[e],method,seed,budget,
    previous=if(reuse) previous[[method]] else NULL,adaptive=grepl("^adaptive",method),heuristic_gate=last_hard[[method]])
   previous[[method]]<-result$x
   last_hard[[method]]<-result$s$status!="OPTIMAL"||result$row$solver_seconds>10||result$row$gap>.02
   id<-length(all_rows)+1L;result$row$id<-id;result$row$phase<-phase;result$row$reuse<-reuse;result$row$epsilon_index<-e
   all_rows[[id]]<<-result$row
   saveRDS(result,file.path(sc_out,"runs",sprintf("%04d.local.rds",id)))
   write.csv(do.call(rbind,all_rows),file.path(sc_out,"runs.csv"),row.names=FALSE)
   cat("RUN",id,phase,case,seed,e,method,result$s$status,"cost",result$v$cost,"gap",round(result$row$gap,4),
    "wall",round(result$row$wall_seconds,2),"\n");flush.console()
  }
 }
}
