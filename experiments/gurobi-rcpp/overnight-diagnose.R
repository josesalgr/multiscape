source("experiments/gurobi-rcpp/overnight-functions.R")
source("experiments/gurobi-rcpp/overnight-extra-functions.R")
z <- readRDS(file.path(outdir,"g30a-oracle.rds"));g <- z$grid;x <- z$result$selection
b <- multi_base(g);h <- heuristic(g);pre <- preprocess(b,g,h$cost)
fb <- pre$base;fb$model <- all_anchor_strength(fb,g)
models <- list(base=b$model,pre=pre$base$model,static=dedup_strength(pre$base,g),all_anchor=fb$model,
 flow=add_flow(b,g),multi_flow=add_flow(fb,g))
params$TimeLimit <- 60
for(name in names(models)) {
 m <- models[[name]];m$lb[b$columns] <- x;m$ub[b$columns] <- x
 s <- solve_gurobi_rcpp(m,params,TRUE)
 cat("FIXED",name,s$status,s$objval %||% NA,"DP cost",sum(g$cost*x),"\n")
}
saveRDS(list(grid=g,base=b,models=models,selection=x,params=params),file.path(outdir,"diagnostic-models.rds"))
m <- models$multi_flow;m$start <- rep(NA_real_,length(m$obj));m$start[b$columns] <- x
s <- solve_gurobi_rcpp(m,params,TRUE)
cat("UNFIXED ORACLE START",s$status,s$objval,"bound",s$objbound,"\n")
saveRDS(s,file.path(outdir,"diagnostic-result.rds"))
