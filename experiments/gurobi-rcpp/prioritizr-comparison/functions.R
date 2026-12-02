source("experiments/gurobi-rcpp/multiobjective/functions.R")
stopifnot(as.character(packageVersion("prioritizr"))=="9.0.1.2")
pr_out <- "experiments/gurobi-rcpp/prioritizr-results"
dir.create(pr_out,showWarnings=FALSE,recursive=TRUE)
pr_model <- function(z,native=FALSE,pu_order=seq_len(z$g$n),zone_order=NULL) {
 n <- z$g$n;da <- z$b$da;na <- max(da$internal_action)
 if(is.null(zone_order)) zone_order <- seq_len(na)
 stopifnot(setequal(pu_order,seq_len(n)),setequal(zone_order,seq_len(na)),nrow(da)==n*na)
 lookup <- matrix(0L,n,na);lookup[cbind(da$internal_pu,da$internal_action)] <- seq_len(nrow(da))
 unitcost <- z$unitcost%||%rep(0,n)
 costs <- sapply(zone_order,function(a) z$cost[lookup[pu_order,a]]+unitcost[pu_order])
 names <- vapply(zone_order,function(a) unique(as.character(da$action[da$internal_action==a])),"")
 colnames(costs) <- names
 rij <- lapply(zone_order,function(a) {
  r <- rbind(t(z$gains[lookup[pu_order,a],,drop=FALSE]),rep(1,n))
  rownames(r) <- c("species_1","species_2","keep_corridors");r
 });names(rij) <- names
 p <- prioritizr::problem(costs,data.frame(id=1:3,name=c("species_1","species_2","keep_corridors")),rij_matrix=rij)
 p <- prioritizr::add_min_set_objective(p)
 targets <- data.frame(feature=c("species_1","species_2","keep_corridors"),
  type="absolute",target=c(z$targets,1))
 targets$zone <- rep(list(names),3)
 p <- prioritizr::add_manual_targets(p,targets)
 p <- prioritizr::add_binary_decisions(p)
 p <- prioritizr::add_linear_constraints(p,z$budget,"<=",costs)
 root <- matrix(0,n,na);root[match(z$g$root,pu_order),] <- 1
 p <- prioritizr::add_linear_constraints(p,1,">=",root)
 if(native) p <- prioritizr::add_contiguity_constraints(p,zones=matrix(1,na,na),
  data=z$g$adjacency[pu_order,pu_order,drop=FALSE])
 op <- prioritizr::compile(p)
 m <- list(A=op$A(),obj=op$obj(),rhs=op$rhs(),sense=op$sense(),lb=op$lb(),ub=op$ub(),vtype=op$vtype(),modelsense=op$modelsense())
 m$A <- as(as(m$A,"generalMatrix"),"CsparseMatrix")
 m$sense[m$sense=="=="] <- "="
 columns <- (match(da$internal_action,zone_order)-1L)*n+match(da$internal_pu,pu_order)
 stopifnot(all(sort(columns)==seq_len(n*na)),
  max(abs(m$obj[columns]-(z$cost+unitcost[da$internal_pu])))<1e-10)
 cvec <- numeric(length(m$obj));cvec[columns] <- z$carb
 list(model=m,action_columns=columns,cvec=cvec,pu_order=pu_order,zone_order=zone_order,
  native=native,row_ids=op$row_ids(),col_ids=op$col_ids())
}
pr_selection <- function(b,z) {
 m <- b$model;old <- length(m$obj);n <- z$g$n
 m$A <- cbind(m$A,Matrix(0,nrow(m$A),n,sparse=TRUE))
 m$obj <- c(m$obj,rep(0,n));m$lb <- c(m$lb,rep(0,n));m$ub <- c(m$ub,rep(1,n));m$vtype <- c(m$vtype,rep("B",n))
 select <- sparseMatrix(i=z$b$da$internal_pu,j=b$action_columns,x=-1,dims=c(n,old+n))
 select[cbind(seq_len(n),old+seq_len(n))] <- 1
 m$A <- rbind(m$A,select);m$rhs <- c(m$rhs,rep(0,n));m$sense <- c(m$sense,rep("=",n))
 b$columns <- old+seq_len(n)
 m$lb[b$columns[z$g$root]] <- 1;m$ub[b$columns[z$g$root]] <- 1
 b$model <- m;b$cvec <- c(b$cvec,rep(0,n));b
}
decode_pr <- function(b,z,x) {
 if(is.null(x)) return(NULL)
 out <- numeric(length(z$b$model$obj));a <- x[b$action_columns]
 out[z$b$action_columns] <- a
 out[z$b$columns] <- as.numeric(rowsum(a,z$b$da$internal_pu,reorder=TRUE))
 out
}
encode_pr <- function(b,z,x) {
 out <- rep(NA_real_,length(b$model$obj))
 out[b$action_columns] <- x[z$b$action_columns]
 if(!is.null(b$columns)) out[b$columns] <- x[z$b$columns]
 out
}
pr_conf <- function(b,z) {
 c <- conf(z);c$columns <- b$columns;c
}
load_cases <- function() {
 a <- readRDS("experiments/gurobi-rcpp/multiobjective-results/inputs.local.rds")$cases
 a$meseta100 <- readRDS("experiments/gurobi-rcpp/multiobjective-results/meseta-inputs.local.rds")
 a
}
variants <- function(z) {
 # Compile each case once and report setup separately from matched solver times.
 times <- list()
 time <- function(name,f) {t<-clock();v<-f();times[[name]]<<-clock()-t;v}
 pb <- time("prioritizr_base",function() pr_model(z))
 ps <- time("prioritizr_selection_links",function() pr_selection(pb,z))
 pn <- time("prioritizr_native",function() pr_model(z,TRUE))
 pf <- ps;pf$model <- time("prioritizr_flow",function() add_flow(ps,z$g))
 pf$cvec <- c(ps$cvec,rep(0,length(pf$model$obj)-length(ps$cvec)))
 mb <- z$b;mb$cvec <- z$cvec
 mf <- mb;mf$model <- time("multiscape_flow",function() add_flow(mb,z$g))
 mf$cvec <- c(z$cvec,rep(0,length(mf$model$obj)-length(z$cvec)))
 list(models=list(multiscape_flow=mf,multiscape_callbacks=mb,prioritizr_native=pn,
  prioritizr_flow=pf,prioritizr_callbacks=ps),times=times)
}
