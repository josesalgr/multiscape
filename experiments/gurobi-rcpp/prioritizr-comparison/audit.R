source("experiments/gurobi-rcpp/prioritizr-comparison/functions.R")
z <- make_case("tiny6");oracle <- enumerate_tiny(z)
pp <- parms;pp$TimeLimit <- 5
specs <- list(identity=list(pu=1:6,zone=1:2),reverse_units=list(pu=6:1,zone=1:2),
 reverse_actions=list(pu=1:6,zone=2:1),mixed_units=list(pu=c(3,6,2,5,1,4),zone=1:2))
records <- list();examples <- list()
for(name in names(specs)) {
 spec <- specs[[name]];b <- pr_model(z,TRUE,spec$pu,spec$zone)
 for(j in seq_len(nrow(oracle$all))) {
  a <- oracle$all[j,];x <- oracle$plans[[as.character(a$index)]]
  fixed <- b$model;values <- encode_pr(b,z,x)
  fixed$lb[b$action_columns] <- values[b$action_columns]
  fixed$ub[b$action_columns] <- values[b$action_columns]
  s <- solve_gurobi_rcpp(fixed,pp)
  stopifnot(s$status%in%c("OPTIMAL","INFEASIBLE"))
  if(s$status=="OPTIMAL") stopifnot(abs(s$objval-a$cost)<1e-6,row_violation(fixed,s$x)<1e-6)
  id <- length(records)+1L
  records[[id]] <- data.frame(permutation=name,enumeration_index=a$index,cost=a$cost,
   carbon=a$carbon,true_connected=TRUE,admitted=s$status=="OPTIMAL",status=s$status)
  if(s$status=="INFEASIBLE" && is.null(examples[[name]])) examples[[name]] <- list(z=z,plan=x,
    pr_model=b,oracle_row=a,permutation=spec)
 }
 cat("AUDIT_NATIVE",name,"admitted",sum(vapply(tail(records,nrow(oracle$all)),function(r) r$admitted,TRUE)),
  "of",nrow(oracle$all),"\n");flush.console()
}
write.csv(do.call(rbind,records),file.path(pr_out,"fixed-plan-audit.csv"),row.names=FALSE)
# The two exact replacements must retain every independently enumerated plan.
b <- pr_selection(pr_model(z),z);f <- b;f$model <- add_flow(b,z$g)
exact <- list()
for(j in seq_len(nrow(oracle$all))) for(method in c("base","flow","callbacks")) {
 a <- oracle$all[j,];x <- oracle$plans[[as.character(a$index)]]
 bb <- if(method=="flow") f else b
 fixed <- bb$model;values <- encode_pr(b,z,x)
 fixed$lb[b$action_columns] <- values[b$action_columns];fixed$ub[b$action_columns] <- values[b$action_columns]
 fixed$lb[b$columns] <- x[z$b$columns];fixed$ub[b$columns] <- x[z$b$columns]
 s <- solve_gurobi_rcpp(fixed,pp,FALSE,if(method=="callbacks") pr_conf(b,z) else NULL)
 stopifnot(s$status=="OPTIMAL",abs(s$objval-a$cost)<1e-6,row_violation(fixed,s$x)<1e-6)
 exact[[length(exact)+1L]] <- data.frame(method=method,enumeration_index=a$index,pass=TRUE)
}
write.csv(do.call(rbind,exact),file.path(pr_out,"exact-replacement-audit.csv"),row.names=FALSE)
saveRDS(examples,file.path(pr_out,"tiny-reproducer.rds"),compress="xz")
write.csv(oracle$front,file.path(pr_out,"tiny-exact-front.csv"),row.names=FALSE)
cat("AUDIT_OK",length(records),"native checks",length(exact),"replacement checks\n")
