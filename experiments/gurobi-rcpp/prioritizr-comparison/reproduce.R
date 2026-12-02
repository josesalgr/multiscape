# Minimal fixed-plan counterexample, independently of any timing benchmark.
source("experiments/gurobi-rcpp/prioritizr-comparison/functions.R")
ex <- readRDS(file.path(pr_out,"tiny-reproducer.rds"))$identity
z <- ex$z;x <- ex$plan;pp <- parms;pp$TimeLimit <- 10
stopifnot(evaluate(z,x)$valid)
for(order in list(original=1:6,reversed=6:1)) {
 b <- pr_model(z,TRUE,pu_order=order)
 values <- encode_pr(b,z,x);m <- b$model
 m$lb[b$action_columns] <- values[b$action_columns];m$ub[b$action_columns] <- values[b$action_columns]
 s <- solve_gurobi_rcpp(m,pp)
 cat("PU order",paste(order,collapse=","),"status",s$status,"\n")
 if(identical(order,1:6)) stopifnot(s$status=="INFEASIBLE")
 else stopifnot(s$status=="OPTIMAL")
}
cat("Physical plan: cost",evaluate(z,x)$cost,"carbon",evaluate(z,x)$carbon,
 "connected",evaluate(z,x)$connected,"\n")
