# Preserve both passes and replace the entire affected case in the final
# comparison, never select individual favourable solver outcomes.
out <- "experiments/gurobi-rcpp/multiobjective-results"
first <- read.csv(file.path(out,"initial-runs.csv"));again <- read.csv(file.path(out,"recheck-runs.csv"))
stopifnot(nrow(first)==111,nrow(again)==45,all(again$case=="sim64_t70"),all(again$valid))
key <- function(d) paste(d$case,d$seed,d$epsilon_index,d$method)
old <- first[match(key(again),key(first)),]
stopifnot(all(abs(old$epsilon-again$epsilon)<1e-8),all(old$budget_seconds==again$budget_seconds))
anomalies <- first[first$wall_seconds>first$budget_seconds+1,]
write.csv(anomalies,file.path(out,"timing-anomalies.csv"),row.names=FALSE)
initial_plans <- readRDS(file.path(out,"initial-runs.local.rds"))
new_plans <- readRDS(file.path(out,"recheck-runs.local.rds"))
keep <- which(first$case!="sim64_t70")
first$timing_pass <- "initial";first$source_id <- first$id
again$timing_pass <- "recheck";again$source_id <- again$id
d <- rbind(first[keep,],again);d$id <- seq_len(nrow(d))
write.csv(d,file.path(out,"runs.csv"),row.names=FALSE)
saveRDS(c(initial_plans[keep],new_plans),file.path(out,"runs.local.rds"))
jsonlite::write_json(list(initial_runs=nrow(first),recheck_runs=nrow(again),
 final_comparison_runs=nrow(d),initial_overshoots=nrow(anomalies),
 initial_optimal=sum(first$status=="OPTIMAL"),recheck_optimal=sum(again$status=="OPTIMAL"),
 final_optimal=sum(d$status=="OPTIMAL"),recheck_max_wall_seconds=max(again$wall_seconds),
 recheck_overshoots=sum(again$wall_seconds>again$budget_seconds+1),
 cause="unconfirmed; do not infer workstation suspension or solver defect from timing alone",
 policy="repeat entire sim64_t70 case; retain original pass and raw recheck; no per-run cherry-picking"),
 file.path(out,"timing-recheck.json"),pretty=TRUE,auto_unbox=TRUE)
