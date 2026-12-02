source("experiments/gurobi-rcpp/prioritizr-comparison/functions.R")
z <- make_case("tiny6");oracle <- enumerate_tiny(z);v <- variants(z)
pp <- parms;pp$TimeLimit <- 10
for(method in names(v$models)) {
 b <- v$models[[method]];m <- addrow(b$model,b$cvec,">=",0)
 s <- solve_gurobi_rcpp(m,pp,TRUE,if(grepl("callbacks",method)) pr_conf(b,z) else NULL)
 x <- if(grepl("^prioritizr",method)) decode_pr(b,z,s$x) else s$x
 cat("PILOT",method,s$status,s$objval%||%NA,"expected",min(oracle$all$cost),"\n")
 if(!is.null(s$x)) {stopifnot(row_violation(m,s$x)<1e-6);print(evaluate(z,x))}
}
cat("VERSION",as.character(packageVersion("prioritizr")),"\nPILOT_OK\n")
