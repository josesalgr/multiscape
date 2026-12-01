# Independent checks against the original data, not the compiled matrix.
library(multiscape)
outdir <- "experiments/gurobi-rcpp/real-results"
meseta_check <- load_meseta()
comparisons <- read.csv(file.path(outdir,"comparison.csv"))
coverage <- list()
for (factor in c(.5,1,1.5)) {
  case <- paste0("Meseta_target_",factor)
  if(comparisons$status_R[comparisons$case==case]=="INFEASIBLE") next
  dec <- readRDS(file.path(outdir,paste0(case,"-map.rds")))$decisions
  for (backend in c("R","Rcpp")) {
    selected <- dec[dec[[backend]]>.5,c("pu","action")]
    stopifnot(!anyDuplicated(selected$pu))
    amounts <- merge(meseta_check$outcomes,selected,by=c("pu","action"))
    represented <- tapply(amounts$outcome,amounts$feature,sum)
    target <- meseta_check$targets
    target$target <- target$target*factor
    target$represented <- as.numeric(represented[as.character(target$feature)])
    target$represented[is.na(target$represented)] <- 0
    target$slack <- target$represented-target$target
    stopifnot(all(target$slack>=-1e-6))
    action_cost <- merge(meseta_check$action_costs,selected,by=c("pu","action"))
    stopifnot(nrow(action_cost)==nrow(selected))
    expected <- comparisons[comparisons$case==case,paste0("objective_",backend)]
    stopifnot(length(expected)==1,abs(sum(action_cost$cost)-expected)<=1e-6)
    target$case <- case; target$backend <- backend
    coverage[[length(coverage)+1L]] <- target
    cat(case,backend,":",nrow(selected),"actions; cost",sum(action_cost$cost),
        "; all",nrow(target),"targets met; min slack",min(target$slack),"\n")
  }
}
write.csv(do.call(rbind,coverage),file.path(outdir,"feature-coverage.csv"),row.names=FALSE)
cat("PASS: original feature outcomes, action cardinality and implementation costs\n")
# A feature-wise upper bound ignores conflicts between different features;
# exceeding even this optimistic capacity certifies infeasibility.
caps <- aggregate(outcome~pu+feature,meseta_check$outcomes,max)
caps <- aggregate(outcome~feature,caps,sum)
target <- meseta_check$targets
target$target <- target$target*1.5
cert <- merge(target,caps,by="feature",all.x=TRUE)
cert$outcome[is.na(cert$outcome)] <- 0
cert$excess <- cert$target-cert$outcome
cert <- cert[cert$excess>1e-6,]
cert$feature_name <- meseta_check$features$name[match(cert$feature,meseta_check$features$id)]
if(any(comparisons$case=="Meseta_target_1.5" & comparisons$status_R=="INFEASIBLE")) {
  stopifnot(nrow(cert)>0)
  write.csv(cert,file.path(outdir,"infeasibility-certificate.csv"),row.names=FALSE)
  cat("INFEASIBILITY CERTIFICATE:",nrow(cert),"targets exceed maximum feature-wise capacity\n")
}
