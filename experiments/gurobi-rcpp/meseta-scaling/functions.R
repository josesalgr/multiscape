source("experiments/gurobi-rcpp/multiobjective/functions.R")
sc_out <- "experiments/gurobi-rcpp/meseta-scaling-results"
dir.create(sc_out,recursive=TRUE,showWarnings=FALSE)
dir.create(file.path(sc_out,"runs"),showWarnings=FALSE)
stopifnot(identical(as.integer(gurobi_native_version()),c(14L,0L,0L)))
context <- function() {
 m <- multiscape::load_meseta()
 xy <- sf::st_coordinates(sf::st_centroid(sf::st_geometry(m$planning_units)))
 # Choose a root credited for both previously examined species under BAU.
 focal <- m$features$id[match(c("CISJUNC","DENMINO"),m$features$name)]
 bau <- m$outcomes[m$outcomes$action=="BAU",]
 both <- intersect(bau$pu[bau$feature==focal[1]],bau$pu[bau$feature==focal[2]])
 stopifnot(length(both)>0)
 center <- apply(xy,2,median)
 root <- both[which.min(rowSums(sweep(xy[match(both,m$planning_units$id),],2,center)^2))]
 adj <- split(c(m$boundary$pu2,m$boundary$pu1),c(m$boundary$pu1,m$boundary$pu2))
 bfs <- root;cursor <- 1L
 while(length(bfs)<3000L) {stopifnot(cursor<=length(bfs));bfs<-unique(c(bfs,sort(adj[[as.character(bfs[cursor])]])));cursor<-cursor+1L}
 bfs <- bfs[1:3000]
 species <- m$features$id[m$features$id<=151 & nchar(m$features$name)>=6]
 common <- species[species%in%bau$feature[bau$pu%in%bfs[1:50]]]
 # Nested catalog across the 100/500/1500-unit factorial; no solver-based selection.
 common <- unique(c(focal,sort(setdiff(common,focal))))
 stopifnot(length(common)>=30)
 list(m=m,xy=xy,root=root,bfs=bfs,bau=bau,common=common,species=species)
}
build_case <- function(ctx,n,k) {
 m <- ctx$m;chosen <- sort(ctx$bfs[seq_len(n)]);seed_ids <- ctx$bfs[seq_len(ceiling(n/2))]
 if(k<=length(ctx$common)) species <- ctx$common[seq_len(k)] else {
  extra <- sort(setdiff(intersect(ctx$species,ctx$bau$feature[ctx$bau$pu%in%seed_ids]),ctx$common))
  species <- c(ctx$common,extra)[seq_len(k)]
 }
 stopifnot(!anyNA(species));species<-sort(species)
 carbon_id <- m$features$id[m$features$name=="CARBON"];ids <- c(species,carbon_id)
 pu <- m$planning_units[match(chosen,m$planning_units$id),]
 f <- m$features[match(ids,m$features$id),]
 df <- expand.grid(pu=chosen,feature=ids);df$amount<-0
 stopifnot(all(m$dist_features$amount==0))
 outcomes <- m$outcomes[m$outcomes$pu%in%chosen&m$outcomes$feature%in%ids,]
 ac <- m$action_costs[m$action_costs$pu%in%chosen,]
 bau_total <- sapply(species,function(j) sum(ctx$bau$outcome[ctx$bau$pu%in%chosen&ctx$bau$feature==j]))
 seed_total <- sapply(species,function(j) sum(ctx$bau$outcome[ctx$bau$pu%in%seed_ids&ctx$bau$feature==j]))
 targets <- pmin(.4*bau_total,.8*seed_total)
 stopifnot(all(targets>0))
 seed_cost <- sum(ac$cost[ac$pu%in%seed_ids&ac$action=="BAU"])+sum(pu$cost[pu$id%in%seed_ids])
 budget <- seed_cost*1.05
 build <- function(carbon=FALSE) {
  p <- multiscape::create_problem(pu,f,df,cost="cost") |>
   multiscape::add_actions(m$actions,cost=ac) |>
   multiscape::add_effects(outcomes) |>
   multiscape::add_constraint_action_cardinality(count=1,sense="max") |>
   multiscape::add_constraint_targets_absolute(targets,features=species) |>
   multiscape::add_constraint_budget(budget,sense="max") |>
   multiscape::add_constraint_locked_planning_units(locked_in=ctx$root)
  if(carbon) p<-multiscape::add_objective_max_effect(p,features="CARBON") else p<-multiscape::add_objective_min_cost(p)
  extract(p)
 }
 t <- clock();b<-build();bc<-build(TRUE);compile_seconds<-clock()-t
 stopifnot(identical(as.character(b$pu_ids),as.character(chosen)),identical(b$model$A,bc$model$A))
 da <- b$da;keys<-paste(da$pu,da$action)
 amounts <- sapply(ids,function(j) {r<-outcomes[outcomes$feature==j,];v<-r$outcome[match(keys,paste(r$pu,r$action))];v[is.na(v)]<-0;v})
 cost <- ac$cost[match(keys,paste(ac$pu,ac$action))]
 cvec<-numeric(length(b$model$obj));cvec[b$action_columns]<-amounts[,k+1]
 stopifnot(max(abs(bc$model$obj-cvec))<1e-10)
 rr<-b$registry[b$registry$name=="target_recovery",];stopifnot(nrow(rr)==k)
 for(j in seq_len(k)) stopifnot(max(abs(as.numeric(b$model$A[rr$start0[j]+1,b$action_columns])-amounts[,j]))<1e-10)
 ed<-m$boundary[m$boundary$pu1%in%chosen&m$boundary$pu2%in%chosen,c("pu1","pu2")]
 ed<-unique(t(apply(cbind(match(ed$pu1,chosen),match(ed$pu2,chosen)),1,sort)))
 coords<-ctx$xy[match(chosen,m$planning_units$id),]
 g<-list(n=n,root=match(ctx$root,chosen),edges=ed,xy=data.frame(col=(coords[,1]-min(coords[,1]))/1000+1,row=(coords[,2]-min(coords[,2]))/1000+1),
  adjacency=sparseMatrix(i=c(ed[,1],ed[,2]),j=c(ed[,2],ed[,1]),x=1,dims=c(n,n)))
 b$model$lb[b$columns[g$root]]<-1;b$model$ub[b$columns[g$root]]<-1
 z<-list(id=paste0("n",n,"_s",k),n=n,k=k,b=b,g=g,cvec=cvec,cost=cost,carb=amounts[,k+1],
  gains=amounts[,seq_len(k),drop=FALSE],targets=targets,budget=budget,unitcost=pu$cost,pu=pu,
  features=f,chosen=chosen,species_ids=species,bau_total=bau_total,seed_total=seed_total,compile_seconds=compile_seconds)
 assignment<-integer(n);bau_action<-unique(da$internal_action[da$action=="BAU"])
 assignment[chosen%in%seed_ids]<-bau_action
 z$seed<-from_assignment(z,assignment)
 stopifnot(evaluate(z,z$seed)$valid)
 z
}
flow_start <- function(z,x) {
 # A complete, independently checked tree flow avoids unequal start completion.
 selected<-which(x[z$b$columns]>.5);parent<-integer(z$n);seen<-logical(z$n)
 queue<-z$g$root;seen[queue]<-TRUE;cursor<-1L
 while(cursor<=length(queue)) {
  u<-queue[cursor];v<-which(z$g$adjacency[u,]!=0 & seq_len(z$n)%in%selected & !seen)
  if(length(v)) {seen[v]<-TRUE;parent[v]<-u;queue<-c(queue,v)};cursor<-cursor+1L
 }
 stopifnot(setequal(queue,selected))
 sizes<-as.numeric(seq_len(z$n)%in%selected);arcs<-rbind(z$g$edges,z$g$edges[,2:1,drop=FALSE]);flow<-numeric(nrow(arcs))
 keys<-paste(arcs[,1],arcs[,2])
 for(v in rev(queue[-1])) {u<-parent[v];flow[match(paste(u,v),keys)]<-sizes[v];sizes[u]<-sizes[u]+sizes[v]}
 c(x[seq_along(z$b$model$obj)],flow)
}
configuration <- function(z,method) {
 if(method=="flow") return(NULL)
 c<-conf(z);c$fractional<-method!="lazy";c
}
# General many-feature local search. Starts feasible, preserves every target,
# and checks connectivity before accepting unit removals. No solver calls.
improve_start <- function(z,x,eps,seconds=2,seed=1L) {
 set.seed(seed);t<-clock();da<-z$b$da;na<-max(da$internal_action)
 lookup<-matrix(0L,z$n,na);lookup[cbind(da$internal_pu,da$internal_action)]<-seq_len(nrow(da))
 assignment<-integer(z$n);on<-x[z$b$action_columns]>.5;assignment[da$internal_pu[on]]<-da$internal_action[on]
 v<-evaluate(z,x,eps);stopifnot(v$valid);got<-v$achieved;carbon<-v$carbon;changes<-0L
 while(clock()-t<seconds) {
  changed<-FALSE
  for(u in sample.int(z$n)) {
   if(clock()-t>=seconds) break
   if(assignment[u]==0) next
   old<-lookup[u,assignment[u]]
   for(a in order(z$cost[lookup[u,]])) {
    j<-lookup[u,a];if(j==0 || z$cost[j]>=z$cost[old]-1e-9) next
    dg<-z$gains[j,]-z$gains[old,];dc<-z$carb[j]-z$carb[old]
    if(all(got+dg>=z$targets-1e-8)&&carbon+dc>=eps-1e-8) {
     assignment[u]<-a;got<-got+dg;carbon<-carbon+dc;old<-j;changed<-TRUE;changes<-changes+1L
    }
   }
   if(u==z$g$root) next
   if(all(got-z$gains[old,]>=z$targets-1e-8)&&carbon-z$carb[old]>=eps-1e-8) {
    w<-as.numeric(assignment>0);w[u]<-0
    if(components(z$g,w)==1L) {assignment[u]<-0;got<-got-z$gains[old,];carbon<-carbon-z$carb[old];changed<-TRUE;changes<-changes+1L}
   }
  }
  if(!changed) break
 }
 result<-from_assignment(z,assignment);stopifnot(evaluate(z,result,eps)$valid)
 list(x=result,seconds=clock()-t,changes=changes,initial_cost=v$cost,cost=evaluate(z,result)$cost)
}
