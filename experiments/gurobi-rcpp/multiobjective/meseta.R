source("experiments/gurobi-rcpp/multiobjective/functions.R")
m <- multiscape::load_meseta()
ids <- m$features$id[match(c("CISJUNC","DENMINO","CARBON"),m$features$name)]
stopifnot(!anyNA(ids))
xy <- sf::st_coordinates(sf::st_centroid(sf::st_geometry(m$planning_units)))
species <- m$outcomes[m$outcomes$feature%in%ids[1:2],]
both <- intersect(unique(species$pu[species$feature==ids[1]]),unique(species$pu[species$feature==ids[2]]))
center <- apply(xy,2,median)
root_id <- both[which.min(rowSums(sweep(xy[match(both,m$planning_units$id),],2,center)^2))]
# Connected 100-unit crop by breadth-first search of the supplied relation.
adj <- split(c(m$boundary$pu2,m$boundary$pu1),c(m$boundary$pu1,m$boundary$pu2))
chosen <- root_id;cursor <- 1L
while(length(chosen)<100L) {
 stopifnot(cursor<=length(chosen))
 chosen <- unique(c(chosen,sort(adj[[as.character(chosen[cursor])]])))
 cursor <- cursor+1L
}
chosen <- sort(chosen[1:100]);n <- length(chosen)
pu <- m$planning_units[match(chosen,m$planning_units$id),]
f <- m$features[match(ids,m$features$id),]
# The bundled reference explicitly stores zeros at one PU and uses implicit
# zero elsewhere. Materialize those zeros for a crop that excludes that PU.
stopifnot(all(m$dist_features$amount==0))
df <- expand.grid(pu=chosen,feature=ids);df$amount <- 0
outcomes <- m$outcomes[m$outcomes$pu%in%chosen&m$outcomes$feature%in%ids,]
ac <- m$action_costs[m$action_costs$pu%in%chosen,]
potential <- sapply(ids[1:2],function(j) sum(tapply(outcomes$outcome[outcomes$feature==j],outcomes$pu[outcomes$feature==j],max)))
targets <- .4*potential;budget <- 90
build <- function(carbon=FALSE) {
 p <- multiscape::create_problem(pu,f,df,cost="cost") |>
  multiscape::add_actions(m$actions,cost=ac) |>
  multiscape::add_effects(outcomes) |>
  multiscape::add_constraint_action_cardinality(count=1,sense="max") |>
  multiscape::add_constraint_targets_absolute(targets,features=ids[1:2]) |>
  multiscape::add_constraint_budget(budget,sense="max") |>
  multiscape::add_constraint_locked_planning_units(locked_in=root_id)
 if(carbon) p <- multiscape::add_objective_max_effect(p,features="CARBON")
 else p <- multiscape::add_objective_min_cost(p)
 extract(p)
}
b <- build();bc <- build(TRUE)
stopifnot(identical(as.character(b$pu_ids),as.character(chosen)))
da <- b$da;keys <- paste(da$pu,da$action)
cost <- ac$cost[match(keys,paste(ac$pu,ac$action))]
amounts <- sapply(ids,function(j) {
 a <- outcomes[outcomes$feature==j,];v <- a$outcome[match(keys,paste(a$pu,a$action))];v[is.na(v)] <- 0;v
})
ed <- m$boundary[m$boundary$pu1%in%chosen&m$boundary$pu2%in%chosen,c("pu1","pu2")]
ed <- cbind(match(ed$pu1,chosen),match(ed$pu2,chosen))
ed <- unique(t(apply(ed,1,sort)))
g <- list(n=n,root=match(root_id,chosen),edges=ed,
 xy=data.frame(col=(xy[match(chosen,m$planning_units$id),1]-min(xy[match(chosen,m$planning_units$id),1]))/1000+1,
 row=(xy[match(chosen,m$planning_units$id),2]-min(xy[match(chosen,m$planning_units$id),2]))/1000+1),
 adjacency=sparseMatrix(i=c(ed[,1],ed[,2]),j=c(ed[,2],ed[,1]),x=1,dims=c(n,n)))
cvec <- numeric(length(b$model$obj));cvec[b$action_columns] <- amounts[,3]
stopifnot(identical(b$model$A,bc$model$A),max(abs(bc$model$obj-cvec))<1e-10,
 max(abs(b$model$obj[b$action_columns]-cost))<1e-10)
rr <- b$registry[b$registry$name=="target_recovery",]
for(j in 1:2) stopifnot(max(abs(as.numeric(b$model$A[rr$start0[j]+1,b$action_columns])-amounts[,j]))<1e-10)
b$model$lb[b$columns[g$root]] <- 1;b$model$ub[b$columns[g$root]] <- 1
z <- list(id="meseta100",g=g,b=b,cvec=cvec,cost=cost,carb=amounts[,3],gains=amounts[,1:2],
 targets=targets,budget=budget,unitcost=pu$cost,pu=pu,features=f,chosen=chosen,provenance=m$provenance)
saveRDS(z,file.path(out,"meseta-inputs.local.rds"))
write.csv(data.frame(pu=chosen,root=chosen==root_id),file.path(out,"meseta-crop.csv"),row.names=FALSE)
am <- add_flow(b,g);am$obj <- c(cvec,rep(0,length(am$obj)-length(cvec)));am$modelsense <- "max"
pp <- parms;pp$TimeLimit <- 90
anchor <- solve_gurobi_rcpp(am,pp,TRUE);av <- evaluate(z,anchor$x);stopifnot(av$valid)
saveRDS(anchor,file.path(out,"meseta-anchor.local.rds"))
cat("MESETA_ANCHOR",anchor$status,av$carbon,"targets",targets,"root",root_id,"\n");flush.console()
cost_anchor <- solve_gurobi_rcpp(add_flow(b,g),pp,TRUE)
cv <- evaluate(z,cost_anchor$x);stopifnot(cv$valid,cost_anchor$status=="OPTIMAL")
saveRDS(cost_anchor,file.path(out,"meseta-cost-anchor.local.rds"))
raw_anchor_carbon <- cv$carbon
# The cheap endpoint itself must be lexicographic: arbitrary cost ties can
# otherwise place most sampled thresholds below the real conflict interval.
lexmod <- add_flow(b,g)
lexmod <- addrow(lexmod,c(b$model$obj,rep(0,length(lexmod$obj)-length(b$model$obj))),"<=",cv$cost+1e-7)
lexmod$obj <- am$obj;lexmod$modelsense <- "max";lexmod$start <- cost_anchor$x
lexanchor <- solve_gurobi_rcpp(lexmod,pp,TRUE)
cv <- evaluate(z,lexanchor$x);stopifnot(cv$valid,lexanchor$status=="OPTIMAL")
saveRDS(list(min_cost=cost_anchor,max_carbon=anchor,lexicographic_min_cost=lexanchor),
 file.path(out,"meseta-payoff-anchors.local.rds"))
pilot <- Sys.getenv("MESETA_PHASE", "frontier")=="range_pilot"
prefix <- if(pilot) "meseta-range-pilot" else "meseta"
# The first broad pilot had no binding carbon threshold. Preserve its raw
# results and use the payoff anchors to sample the actual conflict interval.
eps <- if(pilot) c(.9,.45,0)*av$carbon else seq(cv$carbon,av$carbon,length.out=3)[3:1]
write.csv(data.frame(phase=prefix,unpolished_carbon_min_cost=raw_anchor_carbon,carbon_min_cost=cv$carbon,cost_min=cv$cost,
 carbon_max=av$carbon,cost_at_max=av$cost,epsilon=eps),file.path(out,paste0(prefix,"-range.csv")),row.names=FALSE)
rows <- list();runs <- list()
methods <- c("flow","callbacks","callbacks_heuristic")
for(seed in 1:3) {
 previous <- setNames(vector("list",3),methods)
 for(e in 1:3) for(method in methods[((1:3+seed+e-2)%%3)+1]) {
  t <- clock();mod <- epsilon_model(z,eps[e]);start <- previous[[method]]
  h <- list(seconds=0,tries=0,cost=NA_real_,x=NULL)
  if(method=="callbacks_heuristic") {
   h <- heuristic(z,eps[e],2,previous=start,seed=seed*1000+e)
   if(!is.null(h$x)&&(is.null(start)||h$cost<evaluate(z,start)$cost-1e-8)) start <- h$x
  }
  if(method=="flow") {bb <- b;bb$model <- mod;mod <- add_flow(bb,g)}
  if(!is.null(start)) {
   mod$start <- rep(NA_real_,length(mod$obj));mod$start[seq_along(b$model$obj)] <- start[seq_along(b$model$obj)]
   if(length(start)==length(mod$obj)) mod$start <- start
  }
  preparation <- clock()-t;pp <- parms;pp$Seed <- seed;pp$TimeLimit <- max(.01,20-preparation)
  s <- solve_gurobi_rcpp(mod,pp,TRUE,if(method=="flow") NULL else conf(z));elapsed <- clock()-t
  v <- evaluate(z,s$x,eps[e]);residual <- if(is.null(s$x)) NA_real_ else row_violation(mod,s$x)
  if(!is.null(s$x)) {stopifnot(v$valid,residual<1e-6,abs(v$cost-s$objval)<1e-6);previous[[method]] <- s$x}
  id <- length(rows)+1L
  rows[[id]] <- data.frame(id=id,case="meseta100",seed=seed,epsilon_index=e,epsilon=eps[e],method=method,
   budget_seconds=20,preparation_seconds=preparation,heuristic_seconds=h$seconds,
   heuristic_tries=h$tries,heuristic_cost=h$cost,used_start=!is.null(start),status=s$status,valid=!is.null(s$x)&&v$valid,
   cost=v$cost%||%NA_real_,carbon=v$carbon%||%NA_real_,bound=s$objbound,gap=s$mipgap,
   residual=residual,wall_seconds=elapsed,solver_seconds=s$runtime,nodes=s$nodecount,
   lazy_cuts=s$connectivity_cuts%||%0,fractional_cuts=s$fractional_cuts%||%0,
   fractional_seconds=s$fractional_seconds%||%0,units=v$units%||%NA_integer_,
   achieved1=(v$achieved%||%c(NA,NA))[1],achieved2=(v$achieved%||%c(NA,NA))[2],target1=targets[1],target2=targets[2])
  runs[[id]] <- list(s=s,validation=v,heuristic=h,seed=seed,epsilon=eps[e],epsilon_index=e,method=method)
  write.csv(do.call(rbind,rows),file.path(out,paste0(prefix,"-runs.csv")),row.names=FALSE)
  saveRDS(runs,file.path(out,paste0(prefix,"-runs.local.rds")))
  cat("MESETA_RUN",id,seed,e,method,s$status,v$cost%||%NA,"carbon",v$carbon%||%NA,"wall",elapsed,"\n");flush.console()
 }
}
cat("MESETA_OK\n")
