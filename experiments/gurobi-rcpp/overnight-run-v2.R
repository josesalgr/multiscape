source("experiments/gurobi-rcpp/overnight-functions.R")
source("experiments/gurobi-rcpp/overnight-extra-functions.R")
args <- commandArgs(trailingOnly=TRUE)
mode <- if(length(args)) args[1] else "correctness"
params$TimeLimit <- 15
check_solution <- function(g,b,sol,oracle=NULL) {
  if(is.finite(oracle %||% Inf)) stopifnot(sol$status=="OPTIMAL",abs(sol$objval-oracle)<1e-5)
  if(!is.null(sol$x)) {
    x <- sol$x[b$columns]; stopifnot(valid(g,x),abs(sum(g$cost*x)-sol$objval)<1e-5)
    if(is.finite(sol$objbound)) stopifnot(sol$objbound<=sol$objval+1e-5)
  }
}
if(mode=="correctness") {
  check_fractional(); check_multi()
  for(seed in 1:30) {
    set.seed(seed);g <- make_grid(3);x <- runif(9);x[c(1,9)] <- 1
    original_cut <- rooted_vertex_cut(x,g$edges,1L,9L)
    reused_cut <- rooted_vertex_cut(x,g$edges,1L,9L,TRUE)
    stopifnot(abs(original_cut$capacity-reused_cut$capacity)<1e-8,
      abs(sum(x[reused_cut$nodes])-original_cut$capacity)<1e-8)
  }
  trace_prioritizr()
  records <- list(); preserved <- 0L
  set.seed(765)
  permutations <- c(list(1:9,9:1),replicate(28,sample(9),simplify=FALSE))
  original <- make_grid(3);original$root <- 1L;original$terminals <- c(1L,3L,7L);original$terminal <- 7L
  original$cost <- c(1,100,1,1,1,1,1,1,100)
  for(i in seq_along(permutations)) {
    g <- permute_grid(original,permutations[[i]]); exact <- exhaustive(g)
    b <- multi_base(g);h <- heuristic(g);pre <- preprocess(b,g,h$cost)
    for(method in c("static","all","reuse","select","root","flow","tight")) {
      model <- if(method=="flow") add_flow(b,g) else if(method=="tight") tight_flow(pre$base,g,pre$K) else dedup_strength(pre$base,g)
      conf <- if(method %in% c("flow","tight")) NULL else list(columns=b$columns,edges=g$edges,root=g$root,
        fractional=method!="static",reuse_network=method %in% c("reuse","select","root"),
        root_only=method=="root",target_limit=if(method=="select") 3L else 0L)
      sol <- solve_gurobi_rcpp(model,params,FALSE,conf);check_solution(g,b,sol,exact$cost)
      records[[length(records)+1]] <- data.frame(test="permutation",case=i,method=method,objective=sol$objval,oracle=exact$cost,pass=TRUE)
    }
    # Check every legal subset whose cost is within incumbent against preprocessed static rows.
    model <- dedup_strength(pre$base,g)
    for(x in exact$legal) if(sum(g$cost*x)<=h$cost+1e-8) {
      # Pruning is an optimality reduction: only require the true optimum to survive.
      if(sum(g$cost*x)==exact$cost) {
        fixed <- model;fixed$lb[b$columns] <- x;fixed$ub[b$columns] <- x
        stopifnot(solve_gurobi_rcpp(fixed,params)$status=="OPTIMAL");preserved <- preserved+1L
      }
    }
    pr <- tryCatch(solve_prior(g),error=function(e) list(sol=.prio$last$result))
    value <- pr$sol$objval %||% Inf
    records[[length(records)+1]] <- data.frame(test="permutation",case=i,method=paste0("prioritizr_",packageVersion("prioritizr")),objective=value,oracle=exact$cost,pass=abs(value-exact$cost)<1e-5)
    cat("PERMUTATION",i,"exact",exact$cost,"prioritizr",value,pr$sol$status,"\n")
  }
  untrace("gurobi",where=asNamespace("gurobi"))
  for(seed in 1:15) {
    g <- make_grid(3);g$root <- 1L;g$terminals <- c(1L,5L,9L);g$terminal <- 9L
    set.seed(2000+seed);g$cost <- round(runif(9,1,8),3)
    keep <- runif(nrow(g$edges))>.2;g$edges <- g$edges[keep,,drop=FALSE]
    g$adjacency <- sparseMatrix(i=c(g$edges[,1],g$edges[,2]),j=c(g$edges[,2],g$edges[,1]),x=1,dims=c(9,9))
    exact <- exhaustive(g);b <- multi_base(g);h <- heuristic(g)
    ub <- if(is.null(h)) sum(g$cost) else h$cost;pre <- preprocess(b,g,ub)
    for(method in c("static","reuse","select","root","tight")) {
      m <- if(method=="tight") tight_flow(pre$base,g,pre$K) else dedup_strength(pre$base,g)
      conf <- if(method=="tight") NULL else list(columns=b$columns,edges=g$edges,root=g$root,fractional=method!="static",reuse_network=TRUE,root_only=method=="root",target_limit=if(method=="select") 3L else 0L)
      s <- solve_gurobi_rcpp(m,params,FALSE,conf)
      if(is.finite(exact$cost)) check_solution(g,b,s,exact$cost) else stopifnot(s$status=="INFEASIBLE")
      records[[length(records)+1]] <- data.frame(test="random_graph",case=seed,method=method,objective=s$objval %||% Inf,oracle=exact$cost,pass=TRUE)
    }
    cat("EXHAUSTIVE",seed,exact$cost,"\n")
  }
  for(seed in 1:4) {
    g <- make_case(12,4,seed,"tree");b <- multi_base(g);h <- heuristic(g);pre <- preprocess(b,g,h$cost)
    oracle_x <- integer(g$n);gr <- graph_of(g)
    for(t in g$terminals) oracle_x[as.integer(igraph::shortest_paths(gr,g$root,to=t)$vpath[[1]])] <- 1
    oracle <- sum(g$cost*oracle_x)
    for(method in c("static","tight")) {
      m <- if(method=="tight") tight_flow(pre$base,g,pre$K) else dedup_strength(pre$base,g)
      cf <- if(method=="tight") NULL else list(columns=b$columns,edges=g$edges,root=g$root)
      s <- solve_gurobi_rcpp(m,params,FALSE,cf);check_solution(g,b,s,oracle)
      stopifnot(abs(h$cost-oracle)<1e-6)
      records[[length(records)+1]] <- data.frame(test="tree_oracle",case=seed,method=method,objective=s$objval,oracle=oracle,pass=TRUE)
    }
  }
  write.csv(do.call(rbind,records),file.path(outdir,"correctness.csv"),row.names=FALSE)
  writeLines(c(paste("PASS native correctness; optimal subsets retained:",preserved),capture.output(sessionInfo())),file.path(outdir,"session.txt"))
  quit(status=0)
}

# Every completed job is checkpointed. Restarting a phase skips completed jobs.
specs <- data.frame(id=c("g20a","g20b","g30a","g30b","g40a","g40b","holes20","bottle20","tree20"),
  side=c(20,20,30,30,40,40,20,20,20),k=c(4,4,6,6,8,8,4,4,4),
  seed=c(9020,19020,9030,19030,9040,19040,2820,3820,4820),
  family=c(rep("grid",6),"holes","bottleneck","tree"))
methods <- c("static_old","static_h","dedup_h","pre_static","flow_h","flow_pre","flow_static","tight_flow","frac_all","frac_reuse","frac_select","frac_root")
if(mode=="pilot") {specs <- specs[c(1,7,9),];limit <- 10;methods <- c("pre_static","tight_flow","frac_all","frac_reuse","frac_select","frac_root")}
if(mode=="screen") limit <- 60
if(mode=="extra") {limit <- 60;methods <- c("multi_static","multi_frac","multi_flow","mandatory_static","repair_static","repair_frac")}
if(mode=="fixed") {limit <- 60;specs <- specs[c(1,3,5),];methods <- c("frac_all","frac_reuse");params$NodeLimit <- 100L;params$Heuristics <- 0}
if(mode=="long") {
  limit <- 300;specs <- specs[c(1,3,5,7,8),]
  extra <- read.csv(file.path(outdir,"extra.csv"))
  means <- aggregate(gap~method,extra[extra$family!="tree",],mean)
  pick <- function(pattern) {z <- means[grepl(pattern,means$method),];z$method[which.min(z$gap)]}
  screen <- read.csv(file.path(outdir,"screen.csv"))
  screen_means <- aggregate(gap~method,screen[screen$family!="tree",],mean)
  pick_screen <- function(candidates) {z <- screen_means[screen_means$method %in% candidates,];z$method[which.min(z$gap)]}
  flow_means <- rbind(screen_means[grepl("flow",screen_means$method),],means[means$method=="multi_flow",])
  best_flow <- flow_means$method[which.min(flow_means$gap)]
  dynamic_means <- rbind(screen_means[screen_means$method %in% c("frac_reuse","frac_select","frac_root"),],means[means$method=="mandatory_static",])
  best_frac <- dynamic_means$method[which.min(dynamic_means$gap)]
  methods <- c("pre_static",best_flow,best_frac,pick("^multi_(static|frac)$"),pick("^repair"))
  write.csv(data.frame(phase="long",method=methods),file.path(outdir,"long-selection.csv"),row.names=FALSE)
}
if(mode=="extended") {
  limit <- 900;specs <- specs[c(3,5),]
  previous <- read.csv(file.path(outdir,"long.csv"));previous <- previous[previous$case %in% specs$id,]
  means <- aggregate(gap~method,previous,mean);means <- means[order(means$gap),]
  flow_method <- means$method[grepl("flow",means$method)][1]
  methods <- unique(c(flow_method,head(means$method[means$method!=flow_method],2)))
  write.csv(data.frame(phase="extended",method=methods),file.path(outdir,"extended-selection.csv"),row.names=FALSE)
}
if(!exists("limit")) stop("Unknown phase")
csv <- file.path(outdir,paste0(mode,".csv")); rows <- if(file.exists(csv)) read.csv(csv) else data.frame()
dir.create(file.path(outdir,"runs"),showWarnings=FALSE)
manifest <- file.path(outdir,"deadline.rds")
if(!file.exists(manifest)) saveRDS(Sys.time()+7*3600,manifest)
deadline <- readRDS(manifest)
for(i in seq_len(nrow(specs))) {
  spec <- specs[i,];g <- make_case(spec$side,spec$k,spec$seed,spec$family)
  prep_begun <- proc.time()[3];b <- multi_base(g);compile_seconds <- unname(proc.time()[3]-prep_begun)
  h <- heuristic(g);stopifnot(!is.null(h),valid(g,h$x));pre <- preprocess(b,g,h$cost)
  old <- old_start(g);old_cost <- if(valid(g,old)) sum(g$cost*old) else NA_real_
  preparation <- list(grid=g,heuristic=h,pre=pre[c("forced","excluded","K","seconds")],old_start=old,compile_seconds=compile_seconds)
  saveRDS(preparation,file.path(outdir,paste0(spec$id,"-input.rds")))
  schedule <- methods[((seq_along(methods)+i-2)%%length(methods))+1]
  for(method in schedule) {
    id <- paste(mode,spec$id,method,sep="_")
    if(nrow(rows) && id %in% rows$id) next
    if(as.numeric(difftime(deadline,Sys.time(),units="secs"))<limit+120) {cat("DEADLINE RESERVE REACHED\n");quit(status=0)}
    start <- if(method=="static_old" && is.finite(old_cost)) old else h$x
    start_cost <- sum(g$cost*start)
    begun <- proc.time()[3]
    m <- switch(method,static_old=strengthen(b,g),static_h=strengthen(b,g),dedup_h=dedup_strength(b,g),flow_h=add_flow(b,g),
      flow_pre=add_flow(pre$base,g),flow_static={fb <- pre$base;fb$model <- dedup_strength(fb,g);add_flow(fb,g)},
      multi_flow={fb <- pre$base;fb$model <- all_anchor_strength(fb,g);add_flow(fb,g)},
      tight_flow=tight_flow(pre$base,g,pre$K),multi_static=all_anchor_strength(pre$base,g),multi_frac=all_anchor_strength(pre$base,g),dedup_strength(pre$base,g))
    model_seconds <- unname(proc.time()[3]-begun)
    m$start <- rep(NA_real_,length(m$obj));m$start[b$columns] <- start
    conf <- if(grepl("flow",method)) NULL else list(columns=b$columns,edges=g$edges,root=g$root,
      fractional=grepl("^frac",method) || method %in% c("multi_frac","repair_frac"),
      reuse_network=method %in% c("frac_reuse","frac_select","frac_root","multi_frac","repair_frac"),
      repair=grepl("^repair",method),repair_interval=2,
      mandatory_representative=method=="mandatory_static",
      root_only=method=="frac_root",target_limit=if(method %in% c("frac_select","frac_root","multi_frac","repair_frac")) 32L else 0L)
    params$TimeLimit <- limit;params$Seed <- 1L
    begun <- proc.time()[3];s <- solve_gurobi_rcpp(m,params,TRUE,conf);wall <- unname(proc.time()[3]-begun)
    check_solution(g,b,s);stopifnot(!is.null(s$x),s$objval<=start_cost+1e-5)
    prep <- compile_seconds+model_seconds+if(method=="static_old" && is.finite(old_cost)) 0 else h$seconds
    if(!method %in% c("static_old","static_h","dedup_h","flow_h")) prep <- prep+pre$seconds
    row <- data.frame(id=id,phase=mode,case=spec$id,family=spec$family,seed=spec$seed,side=g$side,units=g$n,
      terminals=length(g$terminals),method=method,limit=limit,status=s$status,old_cost=old_cost,
      constructive_cost=h$constructive_cost,heuristic_cost=h$cost,start_cost=start_cost,objective=s$objval,bound=s$objbound,
      gap=s$mipgap,nodes=s$nodecount,solver_seconds=s$runtime,wall_seconds=wall,prep_seconds=prep,total_seconds=prep+wall,
      heuristic_seconds=h$seconds,preprocess_seconds=pre$seconds,forced=length(pre$forced),excluded=length(pre$excluded),K=pre$K,
      variables=length(m$obj),constraints=length(m$rhs),lazy_cuts=s$connectivity_cuts %||% 0,
      fractional_cuts=s$fractional_cuts %||% 0,mincut_calls=s$mincut_calls %||% 0,
      fractional_seconds=s$fractional_seconds %||% 0,lazy_seconds=s$lazy_seconds %||% 0,
      repair_seconds=s$repair_seconds %||% 0,repair_proposals=s$repair_proposals %||% 0,
      max_memory_gb=s$max_memory_gb %||% NA_real_,recorded_candidates_dropped=s$mipsol_dropped %||% 0)
    rows <- rbind(rows,row);write.csv(rows,csv,row.names=FALSE)
    saveRDS(list(row=row,solution=s,selection=s$x[b$columns],params=params,config=conf),file.path(outdir,"runs",paste0(id,".rds")))
    cat(format(Sys.time()),id,s$status,"UB",s$objval,"LB",s$objbound,"gap",s$mipgap,"callback",s$fractional_seconds %||% 0,"\n");flush.console()
  }
}
cat("PHASE COMPLETE",mode,"\n")
