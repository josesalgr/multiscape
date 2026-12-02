source("experiments/gurobi-rcpp/multiobjective/setup.R")
out <- "experiments/gurobi-rcpp/multiobjective-results"
dir.create(out,recursive=TRUE,showWarnings=FALSE)
clock <- function() unname(proc.time()["elapsed"])
parms <- list(OutputFlag=0L,Threads=1L,Seed=1L,MIPGap=0,MIPGapAbs=0,
 FeasibilityTol=1e-9,IntFeasTol=1e-9,DualReductions=0L,Presolve=2L)
extract <- function(p) {
 p <- multiscape::compile_model(p)
 r <- multiscape:::.pa_model_from_ptr(p$data$model_ptr,args=p$data$model_args,drop_triplets=TRUE)
 m <- r[c("A","obj","rhs","sense","vtype","modelsense")]
 m$lb <- r$bounds$lower$val;m$ub <- r$bounds$upper$val
 m$sense[m$sense=="=="] <- "="
 list(model=m,columns=seq_len(r$n_pu)+r$w_offset,
  action_columns=seq_len(r$n_x)+r$x_offset,da=p$data$dist_actions_model,
  registry=r$registry,pu_ids=p$data$pu$id)
}
addrow <- function(m,coef,sense,rhs) {
 m$A <- rbind(m$A,Matrix(coef,nrow=1,sparse=TRUE))
 m$rhs <- c(m$rhs,rhs);m$sense <- c(m$sense,sense);m
}
make_case <- function(id="sim64",target=.3) {
 sim <- multiscape::load_sim_multiaction()
 tiny <- id=="tiny6"
 if(tiny) {
  n <- 6L;xy <- expand.grid(col=1:3,row=1:2)
  pu <- data.frame(id=1:n,x=xy$col-.5,y=xy$row-.5,cost=0)
  df <- expand.grid(pu=1:n,feature=1:2)
  df$amount <- c(1,3,2,1,1,4,3,1,2,4,2,1)
  ac <- expand.grid(pu=1:n,action=c("protect","restore"))
  ac$cost <- c(1.05,1.3,1.2,1.1,1.5,1.4,1.8,1.6,2.1,1.7,1.9,1.5)
  budget <- 8.5;root <- 1L
 } else {
  pu <- sf::st_drop_geometry(sim$planning_units);n <- nrow(pu)
  xy <- data.frame(col=as.integer(pu$x+.5),row=as.integer(pu$y+.5))
  df <- sim$dist_features;ac <- sim$action_costs;budget <- 45;root <- 26L
 }
 # Original two ecological features and actions; carbon is an explicit,
 # synthetic third feature for the experiment, not measured carbon stock.
 carbon <- cbind(.4+2*exp(-((xy$col-max(xy$col))^2+(xy$row-1)^2)/6),
                  1+4*exp(-((xy$col-1)^2+(xy$row-max(xy$row))^2)/6))
 ef <- do.call(rbind,lapply(1:2,function(a) data.frame(pu=1:n,
  action=c("protect","restore")[a],feature=3L,effect=carbon[,a])))
 species_ef <- merge(df,sim$effect_assumptions,by="feature")
 species_ef$effect <- species_ef$amount*species_ef$relative_change
 effects <- rbind(species_ef[c("pu","action","feature","effect")],ef)
 f <- rbind(sim$features,data.frame(id=3L,name="carbon"))
 dist <- rbind(df,data.frame(pu=1:n,feature=3L,amount=10))
 targets <- target*as.numeric(tapply(df$amount,df$feature,sum))
 build <- function(carbon_objective=FALSE) {
  p <- multiscape::create_problem(pu,f,dist,cost="cost") |>
   multiscape::add_actions(sim$actions,cost=ac) |>
   multiscape::add_effects(effects) |>
   multiscape::add_constraint_action_cardinality(count=1,sense="max") |>
   multiscape::add_constraint_targets_absolute(targets,features=1:2) |>
   multiscape::add_constraint_budget(budget,sense="max") |>
   multiscape::add_constraint_locked_planning_units(locked_in=root)
  if(carbon_objective) p <- multiscape::add_objective_max_effect(p,features="carbon")
  else p <- multiscape::add_objective_min_cost(p)
  extract(p)
 }
 b <- build();bc <- build(TRUE)
 stopifnot(identical(as.character(b$pu_ids),as.character(pu$id)))
 stopifnot(identical(b$model$A,bc$model$A),identical(b$model$rhs,bc$model$rhs),
  identical(b$action_columns,bc$action_columns))
 da <- b$da;keys <- paste(da$pu,da$action)
 cost <- as.numeric(ac$cost[match(keys,paste(ac$pu,ac$action))])
 gains <- sapply(1:2,function(f) {
  z <- effects[effects$feature==f,]
  baseline <- df$amount[match(paste(z$pu,z$feature),paste(df$pu,df$feature))]
  (z$effect+baseline)[match(keys,paste(z$pu,z$action))]
 })
 carb <- carbon[cbind(da$internal_pu,match(da$action,c("protect","restore")))]
 cvec <- numeric(length(b$model$obj));cvec[b$action_columns] <- carb
 stopifnot(max(abs(bc$model$obj-cvec))<1e-10,
  max(abs(b$model$obj[b$action_columns]-cost))<1e-10)
 # Targets count post-action amounts; verify against the original inputs.
 rr <- b$registry[b$registry$name=="target_recovery",]
 stopifnot(nrow(rr)==2)
 for(j in 1:2) stopifnot(max(abs(as.numeric(b$model$A[rr$start0[j]+1,b$action_columns])-gains[,j]))<1e-10)
 b$model$lb[b$columns[root]] <- 1;b$model$ub[b$columns[root]] <- 1
 ed <- do.call(rbind,lapply(1:n,function(i) {
  js <- which(abs(xy$col-xy$col[i])+abs(xy$row-xy$row[i])==1)
  if(any(js>i)) cbind(i,js[js>i]) else NULL
 }))
 g <- list(n=n,xy=xy,root=root,edges=ed,adjacency=sparseMatrix(
  i=c(ed[,1],ed[,2]),j=c(ed[,2],ed[,1]),x=1,dims=c(n,n)))
 list(id=id,target_fraction=target,b=b,g=g,cvec=cvec,cost=cost,carb=carb,
  gains=gains,targets=targets,budget=budget,carbon=carbon,pu=pu,effects=effects,unitcost=pu$cost)
}
conf <- function(z) list(columns=z$b$columns,edges=z$g$edges,root=z$g$root,
 fractional=TRUE,reuse_network=TRUE,target_limit=32L)
epsilon_model <- function(z,eps) addrow(z$b$model,z$cvec,">=",eps)
row_violation <- function(m,x) {
 r <- as.numeric(m$A%*%x)-m$rhs
 v <- ifelse(m$sense%in%c("<=","<"),pmax(r,0),
  ifelse(m$sense%in%c(">=",">"),pmax(-r,0),abs(r)))
 max(c(0,v,m$lb-x,x-m$ub,abs(x[m$vtype!="C"]-round(x[m$vtype!="C"]))))
}
evaluate <- function(z,x,eps=0) {
 if(!is.null(z$chosen)) stopifnot(identical(as.character(z$b$pu_ids),as.character(z$chosen)))
 if(is.null(x)) return(list(valid=FALSE))
 a <- x[z$b$action_columns];w <- x[z$b$columns]
 achieved <- as.numeric(crossprod(a,z$gains));cost <- sum(a*z$cost)+sum(w*(z$unitcost%||%rep(0,z$g$n)));carbon <- sum(a*z$carb)
 # Independent checks use original tables, not only the solver's rows.
 counts <- as.numeric(rowsum(a,z$b$da$internal_pu,reorder=TRUE))
 residual <- row_violation(epsilon_model(z,eps),x[seq_along(z$b$model$obj)])
 connected <- components(z$g,w)==1L
 valid <- residual<1e-6 && connected && w[z$g$root]>.5 &&
  all(counts<=1+1e-7) && max(abs(w-counts))<1e-6 &&
  all(achieved>=z$targets-1e-7) && cost<=z$budget+1e-7 && carbon>=eps-1e-7
 list(valid=valid,cost=cost,carbon=carbon,achieved=achieved,residual=residual,
  connected=connected,units=sum(w>.5),actions=sum(a>.5))
}
from_assignment <- function(z,assignment) {
 x <- numeric(length(z$b$model$obj));x[z$b$columns] <- assignment>0
 da <- z$b$da
 x[z$b$action_columns] <- assignment[da$internal_pu]==da$internal_action
 x
}
nondominated <- function(d) {
 if(!nrow(d)) return(d)
 keep <- vapply(1:nrow(d),function(i) !any(d$cost<=d$cost[i]+1e-8 &
  d$carbon>=d$carbon[i]-1e-8 & (d$cost<d$cost[i]-1e-8 | d$carbon>d$carbon[i]+1e-8)),TRUE)
 unique(d[keep,,drop=FALSE])
}
enumerate_tiny <- function(z) {
 assignments <- as.matrix(expand.grid(rep(list(0:2),z$g$n)))
 records <- list();plans <- list()
 for(i in 1:nrow(assignments)) {
  x <- from_assignment(z,assignments[i,]);v <- evaluate(z,x)
  if(v$valid) {records[[length(records)+1]] <- data.frame(cost=v$cost,carbon=v$carbon,index=i);plans[[as.character(i)]] <- x}
 }
 d <- do.call(rbind,records)
 list(all=d,front=nondominated(d),plans=plans,examined=nrow(assignments))
}
# Randomized greedy construction with connected growth and one-action swaps.
# No optimization call: all work is charged to the heuristic arm's budget.
heuristic <- function(z,eps,seconds=1,previous=NULL,seed=1L) {
 set.seed(seed);t <- clock();best <- NULL;best_cost <- Inf;tries <- 0L
 da <- z$b$da;na <- max(da$internal_action);lookup <- matrix(0L,z$g$n,na)
 unitcost <- z$unitcost%||%rep(0,z$g$n)
 lookup[cbind(da$internal_pu,da$internal_action)] <- seq_len(nrow(da))
 neighbors <- lapply(1:z$g$n,function(i) which(z$g$adjacency[i,]!=0))
 while(clock()-t<seconds) {
  tries <- tries+1L
  if(tries==1L && !is.null(previous)) {
   assignment <- integer(z$g$n);ax <- previous[z$b$action_columns]
   assignment[da$internal_pu[ax>.5]] <- da$internal_action[ax>.5]
  } else {
   assignment <- integer(z$g$n)
   options <- which(lookup[z$g$root,]>0L)
   assignment[z$g$root] <- options[sample.int(length(options),1)]
  }
  for(step in 1:(3*z$g$n)) {
   x <- from_assignment(z,assignment);a <- x[z$b$action_columns]
   cost <- sum(a*z$cost)+sum(unitcost[assignment>0]);got <- as.numeric(crossprod(a,z$gains));carbon <- sum(a*z$carb)
   if(all(got>=z$targets-1e-8) && carbon>=eps-1e-8) {
    # Delete removable leaves/actions, testing every hard constraint.
    removable <- which(assignment>0 & seq_along(assignment)!=z$g$root)
    for(i in removable[sample.int(length(removable))]) {
     candidate <- assignment;candidate[i] <- 0L
     vv <- evaluate(z,from_assignment(z,candidate),eps)
     if(vv$valid) assignment <- candidate
    }
    xx <- from_assignment(z,assignment);vv <- evaluate(z,xx,eps)
    if(vv$valid && vv$cost<best_cost) {best <- xx;best_cost <- vv$cost}
    break
   }
   frontier <- unique(unlist(neighbors[which(assignment>0)]))
   # Existing cells may switch actions as long as progress remains positive.
   units <- unique(c(frontier,which(assignment>0)))
   cand <- expand.grid(unit=units,action=seq_len(na))
   cand <- cand[lookup[cbind(cand$unit,cand$action)]>0,,drop=FALSE]
   idx <- lookup[cbind(cand$unit,cand$action)]
   old <- lookup[cbind(cand$unit,pmax(1L,assignment[cand$unit]))]
   old[old==0L] <- idx[old==0L]
   active <- assignment[cand$unit]>0
   dc <- z$cost[idx]-ifelse(active,z$cost[old],0)+ifelse(active,0,unitcost[cand$unit])
   dg <- z$gains[idx,,drop=FALSE]-z$gains[old,,drop=FALSE]*active
   db <- z$carb[idx]-ifelse(active,z$carb[old],0)
   deficits <- pmax(0,z$targets-got)/pmax(z$targets,1e-9)
   score <- as.numeric(pmax(dg[,1],0)/max(z$targets[1],1e-9)*deficits[1]+
    pmax(dg[,2],0)/max(z$targets[2],1e-9)*deficits[2])+
    pmax(db,0)/max(eps,1)*max(0,eps-carbon)/max(eps,1)
   # Small exploration bonus permits low-benefit connector actions.
   score <- (score+.025*runif(nrow(cand)))/pmax(dc,.1)
   score[cost+dc>z$budget+1e-8 | (active & assignment[cand$unit]==cand$action)] <- -Inf
   # Avoid swaps that undo already accumulated targets/carbon.
   score[rowSums(sweep(dg,2,pmax(0,got-z$targets),"+") < -1e-8)>0 | db+pmax(0,carbon-eps) < -1e-8] <- -Inf
   if(!any(is.finite(score))) break
   pick <- order(score,decreasing=TRUE)[seq_len(min(4,sum(is.finite(score))))]
   j <- pick[sample.int(length(pick),1,prob=seq(length(pick),1))]
   assignment[cand$unit[j]] <- cand$action[j]
  }
 }
 list(x=best,seconds=clock()-t,tries=tries,cost=if(is.finite(best_cost)) best_cost else NA_real_)
}
