# Extra static strengthening to evaluate after the initial screening.
# Definitions only: source overnight-functions.R before this file.
all_anchor_strength <- function(base,g) {
  m <- dedup_strength(base,g)
  graph <- graph_of(g);seen <- new.env(hash=TRUE,parent=emptyenv())
  ii <- jj <- integer();xx <- numeric();nr <- 0L
  fixed <- which(m$lb[base$columns]>.5);available <- which(m$ub[base$columns]>.5)
  for(anchor in g$terminals) {
    distance <- as.numeric(igraph::distances(graph,v=anchor))
    maximum <- max(distance[g$terminals])
    if(!is.finite(maximum) || maximum<=1) next
    for(k in seq_len(maximum-1)) {
      layer <- intersect(which(distance==k),available)
      if(any(layer %in% fixed)) next # A fixed selected vertex already satisfies it.
      key <- paste(layer,collapse=",")
      if(!nzchar(key)) key <- "empty"
      if(exists(key,seen,inherits=FALSE)) next
      assign(key,TRUE,seen);nr <- nr+1L
      ii <- c(ii,rep(nr,length(layer)));jj <- c(jj,base$columns[layer]);xx <- c(xx,rep(-1,length(layer)))
    }
  }
  if(nr) {
    m$A <- rbind(m$A,sparseMatrix(i=ii,j=jj,x=xx,dims=c(nr,length(m$obj))))
    m$rhs <- c(m$rhs,rep(-1,nr));m$sense <- c(m$sense,rep("<=",nr))
  }
  m
}
