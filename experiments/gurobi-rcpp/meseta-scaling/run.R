source("experiments/gurobi-rcpp/meseta-scaling/runner-functions.R")
pilot<-read.csv(file.path(sc_out,"pilot.csv"));stopifnot(nrow(pilot)==12)
design<-read.csv(file.path(sc_out,"cases.csv"))
gate<-do.call(rbind,lapply(split(pilot,pilot$case),function(a) data.frame(case=a$case[1],
 hard=any(a$status!="OPTIMAL")||max(a$wall_seconds)>8,
 difficulty=max(a$wall_seconds)+30*sum(a$status!="OPTIMAL"))))
gate<-gate[gate$hard,];gate<-head(gate[order(gate$difficulty,decreasing=TRUE),],3)
write.csv(gate,file.path(sc_out,"adaptive-selection.csv"),row.names=FALSE)
for(case in design$case) run_sweep(case,c("flow","lazy","fractional"),phase="main",reuse=TRUE,budget=30)
for(case in c("n1500_s30","n3000_s60")) {
 run_sweep(case,c("flow","lazy","fractional"),phase="no_transfer",reuse=FALSE,budget=30)
 run_sweep(case,"fractional_root",phase="root_only",reuse=TRUE,budget=30)
}
for(case in gate$case) run_sweep(case,c("adaptive_flow","adaptive_lazy","adaptive"),phase="adaptive",reuse=TRUE,budget=30,gate=TRUE)
writeLines(c(paste("Gurobi",paste(gurobi_native_version(),collapse=".")),
 paste("multiscape",packageVersion("multiscape")),paste("runs",length(all_rows)),
 "main 270 calls; no_transfer 54; root_only 18; adaptive matched controls up to 81",
 "common validated BAU seed for every method, including no_transfer",
 "30 seconds nominal per epsilon, inclusive of start preparation and heuristic",
 "fractional cuts: 32 targets, reusable network; root_only is separate ablation",
 "Gurobi heuristics remain enabled; external heuristic preserves all species targets",
 "sampled epsilon range is bounded by the common seed carbon, not the global maximum",
 "complete Pareto frontier and universal scalability are not claimed"),file.path(sc_out,"manifest.txt"))
cat("BENCHMARK_OK",length(all_rows),"\n")
