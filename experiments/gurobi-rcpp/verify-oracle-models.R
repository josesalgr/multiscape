source("experiments/gurobi-rcpp/overnight-functions.R")
source("experiments/gurobi-rcpp/overnight-extra-functions.R")
params$TimeLimit <- 30;params$NetworkCuts <- 0L
rows <- list()
for(file in list.files(outdir,"-oracle.rds$",full.names=TRUE)) {
 z <- readRDS(file);g <- z$grid;x <- z$result$selection;b <- multi_base(g)
 fb <- b;fb$model <- all_anchor_strength(b,g)
 for(name in c("base","flow")) {
  m <- if(name=="base") b$model else add_flow(fb,g)
  m$lb[b$columns] <- x;m$ub[b$columns] <- x
  for(api in c("R","Rcpp")) {
   s <- if(api=="R") gurobi::gurobi(m,params) else solve_gurobi_rcpp(m,params)
   stopifnot(s$status=="OPTIMAL",abs(s$objval-z$result$cost)<1e-5)
   v <- as.numeric(m$A %*% s$x)-m$rhs
   violation <- max(c(0,abs(v[m$sense=="="]),v[m$sense=="<="],-v[m$sense==">="]))
   stopifnot(violation<1e-6)
   rows[[length(rows)+1L]] <- data.frame(case=sub("-oracle.rds$","",basename(file)),model=name,api=api,
    status=s$status,objective=s$objval,oracle=z$result$cost,max_linear_violation=violation)
  }
 }
}
write.csv(do.call(rbind,rows),file.path(outdir,"oracle-model-feasibility.csv"),row.names=FALSE)
cat("PASS",length(rows),"fixed oracle model/API checks\n")
