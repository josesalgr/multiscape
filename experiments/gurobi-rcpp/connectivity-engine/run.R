source("experiments/gurobi-rcpp/connectivity-engine/setup.R")
meta<-read.csv(file.path(study_out,"cases.csv"));rows<-if(file.exists(file.path(study_out,"runs.csv"))) {
 d<-read.csv(file.path(study_out,"runs.csv"));lapply(seq_len(nrow(d)),function(i) d[i,,drop=FALSE])
} else list()
run_case<-function(case,policies,budget,phase) {
 z<-readRDS(file.path(study_out,paste0(case,".local.rds")))
 engines<-lapply(c("flow","lazy","root"),function(b) connectivity_prepare(z,b));names(engines)<-c("flow","lazy","root")
 eps<-c(evaluate(z,z$seed)$carbon,ceiling(.9*evaluate(z,z$seed)$carbon),0);stopifnot(!anyDuplicated(eps))
 for(seed in 1:2) {
  previous<-setNames(vector("list",nrow(policies)),policies$policy)
  for(e in seq_along(eps)) for(j in ((seq_len(nrow(policies))+seed+e-2)%%nrow(policies))+1L) {
   policy<-policies[j,];key<-paste(case,phase,budget,seed,e,policy$policy,sep="/")
   done<-which(vapply(rows,function(r) r$key==key,TRUE))
   if(length(done)) {
    stopifnot(length(done)==1)
    previous[[policy$policy]]<-readRDS(file.path(study_out,"runs",sprintf("%04d.local.rds",done)))$x
    next
   }
   r<-connectivity_solve(engines[[policy$backend]],eps[e],budget,seed,
    previous[[policy$policy]],policy$reuse,policy$heuristic)
   previous[[policy$policy]]<-r$x
   id<-length(rows)+1L;r$row$id<-id;r$row$key<-key;r$row$phase<-phase;r$row$policy<-policy$policy
   r$row$region<-z$region;r$row$split<-z$split;r$row$epsilon_index<-e
   rows[[id]]<<-r$row
   saveRDS(r,file.path(study_out,"runs",sprintf("%04d.local.rds",id)))
   write.csv(do.call(rbind,rows),file.path(study_out,"runs.csv"),row.names=FALSE)
   cat("RUN",id,phase,case,budget,seed,e,policy$policy,r$solver$status,
    "cost",r$validation$cost,"gap",round(r$row$gap,4),"wall",round(r$row$wall_seconds,2),"\n");flush.console()
  }
 }
}
policies<-expand.grid(backend=c("flow","lazy","root"),heuristic=c(FALSE,TRUE),stringsAsFactors=FALSE)
policies$reuse<-TRUE;policies$policy<-paste0(policies$backend,ifelse(policies$heuristic,"_heur","_plain"))
for(case in meta$case[meta$split=="development"]) run_case(case,policies,30,"development")
abl<-policies[policies$backend%in%c("flow","root")&policies$heuristic,];abl$reuse<-FALSE
abl$policy<-paste0(abl$policy,"_no_transfer")
for(case in meta$case[meta$split=="development"&meta$n==1500]) run_case(case,abl,30,"no_transfer")

# Policy choice is written once and never changed after looking at reserved results.
selection_path<-file.path(study_out,"frozen-selection.csv")
if(!file.exists(selection_path)) {
 d<-do.call(rbind,rows);a<-d[d$phase=="development",];stopifnot(nrow(a)==144)
 a$rank<-ave(a$cost,interaction(a$case,a$seed,a$epsilon_index,drop=TRUE),FUN=function(x) rank(x,ties.method="average"))
 scores<-aggregate(rank~policy+backend+heuristic,a,mean)
 chosen<-do.call(rbind,lapply(c("flow","lazy","root"),function(b) {
  x<-scores[scores$backend==b,];x[order(x$rank,x$heuristic),][1,]
 }))
 chosen<-chosen[order(chosen$rank,match(chosen$backend,c("flow","lazy","root"))),]
 chosen$selected_backend<-seq_len(nrow(chosen))==1;chosen$reuse<-TRUE
 write.csv(scores,file.path(study_out,"development-selection-scores.csv"),row.names=FALSE)
 write.csv(chosen,selection_path,row.names=FALSE)
 writeLines(c(paste("frozen_at",format(Sys.time(),tz="UTC",usetz=TRUE)),
  paste("comparative_calls_completed",length(rows)),"no validation results read to select policy"),file.path(study_out,"selection-manifest.txt"))
}
chosen<-read.csv(selection_path);stopifnot(sum(chosen$selected_backend)==1,nrow(chosen)==3)
for(case in meta$case[meta$split=="validation"]) for(budget in c(15,60)) run_case(case,chosen,budget,"validation")
stopifnot(length(rows)==312)
cat("BENCHMARK_OK",length(rows),"\n")
