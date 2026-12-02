# Shared, frozen definitions for the overnight experiment. Run from repository root.
options(multiscape.multiterminal.definitions_only=TRUE)
source("experiments/gurobi-rcpp/multiterminal-connectivity.R")
options(multiscape.multiterminal.definitions_only=NULL)
outdir <- Sys.getenv("OVERNIGHT_OUTPUT","experiments/gurobi-rcpp/overnight-results")
dir.create(outdir,showWarnings=FALSE,recursive=TRUE)
params$TimeLimit <- 60
graph_of <- function(g,directed=FALSE) igraph::graph_from_adjacency_matrix(g$adjacency,
  mode=if(directed) "directed" else "undirected")
valid <- function(g,x) length(x)==g$n && all(is.finite(x)) &&
  all(abs(x-round(x))<1e-6) && all(x[g$terminals]>.5) && components(g,x)==1
permute_grid <- function(g,p) {
  h <- g; inverse <- match(seq_len(g$n),p)
  h$xy <- g$xy[p,,drop=FALSE]; h$cost <- g$cost[p]; h$adjacency <- g$adjacency[p,p]
  h$edges <- matrix(inverse[g$edges],ncol=2); storage.mode(h$edges) <- "integer"
  h$root <- inverse[g$root]; h$terminals <- inverse[g$terminals]; h$terminal <- tail(h$terminals,1)
  h
}
make_case <- function(side,k,seed,family="grid") {
  g <- make_multi(side,k); set.seed(seed); g$cost <- round(runif(g$n,1,5),3)
  if(family=="holes") {
    blocked <- which(g$xy$col %% 6==0 & !g$xy$row %% 7 %in% c(2,3))
    blocked <- setdiff(blocked,g$terminals)
    g$edges <- g$edges[!g$edges[,1] %in% blocked & !g$edges[,2] %in% blocked,,drop=FALSE]
  }
  if(family=="bottleneck") {
    mid <- side%/%2
    crosses <- g$xy$col[g$edges[,1]]==mid & g$xy$col[g$edges[,2]]==mid+1
    g$edges <- g$edges[!crosses | g$xy$row[g$edges[,1]]==mid,,drop=FALSE]
  }
  if(family=="tree") {
    full <- graph_of(g); set.seed(seed+500)
    igraph::E(full)$weight <- runif(igraph::ecount(full))
    g$edges <- igraph::as_edgelist(igraph::mst(full),names=FALSE)
  }
  storage.mode(g$edges) <- "integer"
  g$adjacency <- sparseMatrix(i=c(g$edges[,1],g$edges[,2]),j=c(g$edges[,2],g$edges[,1]),x=1,dims=c(g$n,g$n))
  g$family <- family; g$seed <- seed; g
}
prune <- function(g,x) {
  repeat {
    degree <- as.numeric(g$adjacency %*% x)
    drop <- which(x>.5 & degree<=1 & !seq_len(g$n) %in% g$terminals)
    if(!length(drop)) return(x)
    x[drop] <- 0
  }
}
connect_plan <- function(g,initial,order) {
  graph <- graph_of(g,TRUE); ends <- igraph::ends(graph,igraph::E(graph),names=FALSE)
  x <- initial
  for(t in order) {
    if(x[t]) next
    weights <- g$cost[ends[,2]]; weights[x[ends[,2]]>.5] <- 0
    d <- igraph::distances(graph,v=t,to=which(x>.5),weights=g$cost[ends[,1]]*(1-x[ends[,1]]),mode="out")
    if(!any(is.finite(d))) return(NULL)
    # Reverse path: pay origin cost, so an already selected target costs zero.
    anchor <- which(x>.5)[which.min(d)]
    path <- igraph::shortest_paths(graph,from=anchor,to=t,weights=weights,mode="out")$vpath[[1]]
    x[as.integer(path)] <- 1
  }
  prune(g,x)
}
heuristic <- function(g,local=TRUE) {
  begun <- proc.time()[3]; candidates <- list(); set.seed(g$seed %||% 1L)
  orders <- c(list(g$terminals,rev(g$terminals)),replicate(12,sample(g$terminals),simplify=FALSE))
  for(order in orders) {
    x <- integer(g$n); x[order[1]] <- 1
    x <- connect_plan(g,x,order[-1]); if(!is.null(x)) candidates[[length(candidates)+1]] <- x
  }
  # Terminal metric MST, weighted by endpoint-inclusive node costs.
  dg <- graph_of(g,TRUE); en <- igraph::ends(dg,igraph::E(dg),names=FALSE)
  weights <- (g$cost[en[,1]]+g$cost[en[,2]])/2
  d <- igraph::distances(dg,v=g$terminals,to=g$terminals,weights=weights,mode="out")
  if(all(is.finite(d))) {
    d <- (d+t(d))/2
    tg <- igraph::graph_from_adjacency_matrix(d,mode="undirected",weighted=TRUE,diag=FALSE)
    tree <- igraph::as_edgelist(igraph::mst(tg),names=FALSE); x <- integer(g$n)
    for(i in seq_len(nrow(tree))) x[as.integer(igraph::shortest_paths(dg,g$terminals[tree[i,1]],
      to=g$terminals[tree[i,2]],weights=weights,mode="out")$vpath[[1]])] <- 1
    candidates[[length(candidates)+1]] <- prune(g,x)
  }
  if(!length(candidates)) return(NULL)
  costs <- vapply(candidates,function(x)sum(g$cost*x),numeric(1)); x <- candidates[[which.min(costs)]]
  before <- sum(g$cost*x)
  if(local) for(pass in 1:2) {
    vertices <- setdiff(which(x>.5),g$terminals)
    vertices <- head(vertices[order(g$cost[vertices],decreasing=TRUE)],40)
    improved <- FALSE
    for(v in vertices) {
      # Removing one expensive vertex leaves components; reconnect from one component.
      y <- x; y[v] <- 0
      sub <- igraph::induced_subgraph(graph_of(g),which(y>.5)); comp <- igraph::components(sub)$membership
      keep <- which(y>.5)[comp==comp[match(g$root,which(y>.5))]]
      start <- integer(g$n); start[keep] <- 1
      candidate <- connect_plan(g,start,g$terminals)
      if(!is.null(candidate) && valid(g,candidate) && sum(g$cost*candidate)<sum(g$cost*x)-1e-8) {
        x <- candidate; improved <- TRUE
      }
    }
    if(!improved) break
  }
  stopifnot(valid(g,x))
  list(x=x,cost=sum(g$cost*x),constructive_cost=before,seconds=unname(proc.time()[3]-begun),
    candidates=length(candidates))
}
old_start <- function(g) {
  plans <- lapply(1:2,function(direction) {
    x <- integer(g$n); anchor <- g$terminals[which.max(g$terminals)]; a <- g$xy[anchor,]
    for(t in g$terminals) {
      b <- g$xy[t,]
      if(direction==1) keep <- g$xy$row==a$row & g$xy$col>=min(a$col,b$col) & g$xy$col<=max(a$col,b$col) |
        g$xy$col==b$col & g$xy$row>=min(a$row,b$row) & g$xy$row<=max(a$row,b$row)
      else keep <- g$xy$col==a$col & g$xy$row>=min(a$row,b$row) & g$xy$row<=max(a$row,b$row) |
        g$xy$row==b$row & g$xy$col>=min(a$col,b$col) & g$xy$col<=max(a$col,b$col)
      x[keep] <- 1
    }; x
  })
  plans[[which.min(vapply(plans,function(x)sum(g$cost*x),numeric(1)))]]
}
preprocess <- function(base,g,incumbent) {
  begun <- proc.time()[3]; m <- base$model; graph <- graph_of(g)
  comp <- igraph::components(graph)$membership
  infeasible <- any(comp[g$terminals]!=comp[g$root])
  excluded <- which(comp!=comp[g$root]); forced <- g$terminals
  # Every articulation whose deletion separates mandatory vertices is mandatory.
  for(v in as.integer(igraph::articulation_points(graph))) {
    if(v %in% forced) next
    h <- igraph::delete_vertices(graph,v); membership <- igraph::components(h)$membership
    indices <- match(g$terminals,setdiff(seq_len(g$n),v))
    if(length(unique(membership[indices]))>1) forced <- c(forced,v)
  }
  # Positive-cost nonmandatory leaves cannot occur in an optimum (optimality reduction).
  active <- !seq_len(g$n) %in% excluded
  repeat {
    drop <- which(active & as.numeric(g$adjacency %*% as.numeric(active))<=1 & !seq_len(g$n) %in% forced)
    if(!length(drop)) break
    active[drop] <- FALSE
  }
  excluded <- setdiff(which(!active),forced)
  m$lb[base$columns[forced]] <- 1; m$ub[base$columns[excluded]] <- 0
  # Incumbent cost bound preserves every optimum; it need not preserve more expensive plans.
  m$A <- rbind(m$A,sparseMatrix(i=rep(1,g$n),j=base$columns,x=g$cost,dims=c(1,length(m$obj))))
  m$rhs <- c(m$rhs,incumbent+1e-7); m$sense <- c(m$sense,"<=")
  optional <- setdiff(which(active),forced); remaining <- incumbent-sum(g$cost[forced])+1e-7
  max_optional <- sum(cumsum(sort(g$cost[optional]))<=remaining)
  K <- length(forced)+max_optional
  if(infeasible) { m$A <- rbind(m$A,Matrix(0,1,length(m$obj),sparse=TRUE)); m$rhs <- c(m$rhs,1); m$sense <- c(m$sense,">=") }
  list(base=list(model=m,columns=base$columns),forced=forced,excluded=excluded,K=K,
    infeasible=infeasible,seconds=unname(proc.time()[3]-begun))
}
dedup_strength <- function(base,g) {
  m <- base$model; ii <- jj <- integer(); xx <- numeric(); rhs <- numeric(); nr <- 0L
  append <- function(v,x,b) {nr <<- nr+1L; ii <<- c(ii,rep(nr,length(v))); jj <<- c(jj,base$columns[v]); xx <<- c(xx,x);rhs <<- c(rhs,b)}
  for(v in setdiff(seq_len(g$n),g$root)) {nb <- which(g$adjacency[v,]>0);append(c(v,nb),c(1,rep(-1,length(nb))),0)}
  distance <- as.numeric(igraph::distances(graph_of(g),v=g$root))
  maximum <- max(distance[g$terminals])
  if(is.finite(maximum) && maximum>1) for(k in seq_len(maximum-1)) append(which(distance==k),rep(-1,sum(distance==k)), -1)
  m$A <- rbind(m$A,sparseMatrix(i=ii,j=jj,x=xx,dims=c(nr,length(m$obj))))
  m$rhs <- c(m$rhs,rhs);m$sense <- c(m$sense,rep("<=",nr));m
}
tight_flow <- function(base,g,K,strong=TRUE) {
  if(strong) base$model <- dedup_strength(base,g)
  nr <- nrow(base$model$A); nc <- length(base$model$obj); m <- add_flow(base,g)
  # All flow can be routed on a selected spanning tree; at most K-1 units cross any arc.
  M <- max(1,K-1); rows <- seq.int(nr+g$n+1,nrow(m$A))
  part <- m$A[rows,seq_len(nc),drop=FALSE]; part@x[part@x==-(g$n-1)] <- -M
  m$A[rows,seq_len(nc)] <- part; m$ub[seq.int(nc+1,length(m$obj))] <- M;m
}
exhaustive <- function(g) {
  best <- Inf; selection <- NULL; legal <- list()
  for(mask in 0:(2^g$n-1)) {
    x <- as.integer(intToBits(mask))[seq_len(g$n)]
    if(valid(g,x)) {legal[[length(legal)+1]] <- x;if(sum(g$cost*x)<best){best <- sum(g$cost*x);selection <- x}}
  }; list(cost=best,x=selection,legal=legal)
}
