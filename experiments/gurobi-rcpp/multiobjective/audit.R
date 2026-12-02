source("experiments/gurobi-rcpp/multiobjective/functions.R")
r <- readRDS("experiments/gurobi-rcpp/multiobjective/backend-reproducer.rds")
m <- r$model;cols <- r$columns
p <- r$params;p$TimeLimit <- 180;p$OutputFlag <- 0L
fixed <- m;fixed$lb[cols] <- r$selection;fixed$ub[cols] <- r$selection
f <- solve_gurobi_rcpp(fixed,p)
stopifnot(f$status=="OPTIMAL",abs(f$objval-r$oracle_cost)<1e-6,row_violation(fixed,f$x)<1e-6)
m$start <- rep(NA_real_,length(m$obj));m$start[cols] <- r$initial
t <- clock();s <- solve_gurobi_rcpp(m,p,TRUE)
stopifnot(s$objbound<=r$oracle_cost+1e-6,
 !(s$status=="OPTIMAL" && s$objval>r$oracle_cost+1e-6),row_violation(m,s$x)<1e-6)
summary <- data.frame(native=paste(gurobi_native_version(),collapse="."),
 test=c("fixed_independent_DP_plan","old_false_certificate_reproducer"),
 status=c(f$status,s$status),objective=c(f$objval,s$objval),
 bound=c(f$objbound,s$objbound),independent_optimum=r$oracle_cost,
 runtime=c(f$runtime,s$runtime),valid=TRUE)
write.csv(summary,file.path(out,"backend-audit.csv"),row.names=FALSE)
saveRDS(list(fixed=f,reproducer=s),file.path(out,"backend-audit.local.rds"))
print(summary);cat("AUDIT_OK\n")
