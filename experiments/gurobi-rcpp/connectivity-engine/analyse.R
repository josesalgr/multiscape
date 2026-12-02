source("experiments/gurobi-rcpp/connectivity-engine/setup.R")
d<-read.csv(file.path(study_out,"runs.csv"));meta<-read.csv(file.path(study_out,"cases.csv"))
stopifnot(nrow(d)==312,!anyDuplicated(d$key),all(d$valid),all(d$residual<1e-6),
 sum(d$phase=="development")==144,sum(d$phase=="no_transfer")==24,sum(d$phase=="validation")==144)
ctx<-readRDS(file.path(study_out,"context.local.rds"));m<-ctx$m
published<-if(file.exists(file.path(study_out,"decisions.csv"))) read.csv(file.path(study_out,"decisions.csv")) else NULL
load_plan<-function(z,id) {
 path<-file.path(study_out,"runs",sprintf("%04d.local.rds",id))
 if(file.exists(path)&&!isTRUE(getOption("connectivity.use_published_plans",FALSE))) return(readRDS(path)$x)
 stopifnot(!is.null(published));plan<-published[published$id==id,]
 index<-match(paste(plan$pu,plan$action),paste(z$b$da$pu,z$b$da$action))
 stopifnot(nrow(plan)>0,!anyNA(index),!anyDuplicated(plan$pu))
 x<-numeric(length(z$b$model$obj));x[z$b$action_columns[index]]<-1
 x[z$b$columns[match(plan$pu,z$b$pu_ids)]]<-1;x
}
checks<-list();decisions<-list()
for(case in meta$case) {
 z<-readRDS(file.path(study_out,paste0(case,".local.rds")));da<-z$b$da
 ed<-m$boundary[m$boundary$pu1%in%z$chosen&m$boundary$pu2%in%z$chosen,]
 graph<-igraph::graph_from_data_frame(ed[c("pu1","pu2")],directed=FALSE,
  vertices=data.frame(name=as.character(z$chosen)))
 oo<-m$outcomes[m$outcomes$pu%in%z$chosen&m$outcomes$feature%in%z$features$id,]
 pair<-match(paste(oo$pu,oo$action),paste(da$pu,da$action));stopifnot(!anyNA(pair))
 credits<-sparseMatrix(i=match(oo$feature,z$features$id),j=pair,x=oo$outcome,
  dims=c(nrow(z$features),nrow(da)))
 ac<-m$action_costs[m$action_costs$pu%in%z$chosen,]
 costvec<-ac$cost[match(paste(da$pu,da$action),paste(ac$pu,ac$action))]
 expected_objective<-numeric(length(z$b$model$obj))
 expected_objective[z$b$action_columns]<-costvec
 expected_objective[z$b$columns]<-m$planning_units$cost[match(z$b$pu_ids,m$planning_units$id)]
 stopifnot(max(abs(z$b$model$obj-expected_objective))<1e-10)
 # Reconstruct targets and budget from the original BAU and cost tables.
 seedids<-z$b$pu_ids[z$seed[z$b$columns]>.5]
 bau<-m$outcomes[m$outcomes$action=="BAU",]
 target<-vapply(z$species_ids,function(f) min(.4*sum(bau$outcome[bau$pu%in%z$chosen&bau$feature==f]),
  .8*sum(bau$outcome[bau$pu%in%seedids&bau$feature==f])),0.0)
 seedcost<-sum(ac$cost[ac$pu%in%seedids&ac$action=="BAU"])+sum(m$planning_units$cost[match(seedids,m$planning_units$id)])
 stopifnot(max(abs(target-z$targets))<1e-9,abs(z$budget-1.05*seedcost)<1e-8)
 for(i in which(d$case==case)) {
  x<-load_plan(z,d$id[i])
  a<-x[z$b$action_columns];w<-x[z$b$columns];on<-a>.5;ids<-da$pu[on]
  actual<-as.numeric(credits%*%a)
  actualcost<-sum(a*costvec)+sum(m$planning_units$cost[match(ids,m$planning_units$id)])
  stopifnot(!anyDuplicated(ids),setequal(ids,z$b$pu_ids[w>.5]),
   z$b$pu_ids[z$g$root]%in%ids,
   igraph::components(igraph::induced_subgraph(graph,as.character(ids)))$no==1,
   all(actual[1:30]>=target-1e-6),actual[31]>=d$epsilon[i]-1e-6,
   actualcost<=z$budget+1e-6,abs(actualcost-d$cost[i])<1e-6,abs(actual[31]-d$carbon[i])<1e-6,
   row_violation(epsilon_model(z,d$epsilon[i]),x)<1e-6)
  checks[[length(checks)+1L]]<-data.frame(id=d$id[i],case=case,external_id_check=TRUE,
   connected=TRUE,minimum_target_ratio=min(actual[1:30]/target),cost=actualcost,carbon=actual[31])
  decisions[[length(decisions)+1L]]<-data.frame(id=d$id[i],pu=da$pu[on],action=as.character(da$action[on]))
 }
}
write.csv(do.call(rbind,checks),file.path(study_out,"independent-validation.csv"),row.names=FALSE)
write.csv(do.call(rbind,decisions),file.path(study_out,"decisions.csv"),row.names=FALSE)

# Recompute the frozen choice from DEVELOPMENT ONLY before assessing validation.
a<-d[d$phase=="development",]
a$rank<-ave(a$cost,interaction(a$case,a$seed,a$epsilon_index,drop=TRUE),FUN=function(x) rank(x,ties.method="average"))
scores<-aggregate(rank~policy+backend+heuristic,a,mean)
frozen<-read.csv(file.path(study_out,"frozen-selection.csv"))
expected<-do.call(rbind,lapply(c("flow","lazy","root"),function(b) {s<-scores[scores$backend==b,];s[order(s$rank,s$heuristic),][1,]}))
expected<-expected[order(expected$rank,match(expected$backend,c("flow","lazy","root"))),]
stopifnot(identical(as.character(expected$policy),as.character(frozen$policy)),
 abs(expected$rank[1]-frozen$rank[1])<1e-8,
 max(d$id[d$phase!="validation"])<min(d$id[d$phase=="validation"]),
 all(meta$overlap_old[meta$split=="validation"]==0))

d$pooled_best<-NA_real_;d$pooled_bound<-NA_real_
for(case in meta$case) for(eps in unique(d$epsilon[d$case==case])) {
 ids<-which(d$case==case&d$epsilon==eps)
 best<-min(d$cost[d$case==case&d$carbon>=eps-1e-7])
 bound<-max(d$bound[d$case==case&d$epsilon<=eps+1e-7])
 stopifnot(bound<=best+1e-5,all(d$bound[ids]<=best+1e-5))
 d$pooled_best[ids]<-best;d$pooled_bound[ids]<-bound
}
d$excess_percent<-100*(d$cost/d$pooled_best-1)
d$dual_shortfall_percent<-100*pmax(0,1-d$bound/d$pooled_best)
d$externally_certified<-abs(d$cost-d$pooled_bound)<1e-5
stopifnot(all(d$externally_certified[d$status=="OPTIMAL"]))
write.csv(d,file.path(study_out,"validated-runs.csv"),row.names=FALSE)

summary<-do.call(rbind,lapply(split(d,interaction(d$case,d$phase,d$budget_seconds,d$policy,drop=TRUE)),function(a) {
 times<-tapply(a$wall_seconds,a$seed,sum)
 setup<-tapply(a$setup_seconds,a$seed,max)
 data.frame(case=a$case[1],region=a$region[1],n=a$n[1],phase=a$phase[1],budget=a$budget_seconds[1],
  policy=a$policy[1],backend=a$backend[1],heuristic=a$heuristic[1],runs=nrow(a),
  median_cost0=median(a$cost[a$epsilon==0]),median_excess0=median(a$excess_percent[a$epsilon==0]),
  median_gap0=100*median(a$gap[a$epsilon==0]),median_dual_shortfall0=median(a$dual_shortfall_percent[a$epsilon==0]),
  median_sweep_seconds=median(times),median_sweep_with_setup=median(times+setup),
  setup_seconds=median(setup),solver_optimal=sum(a$status=="OPTIMAL"),certified=sum(a$externally_certified),
  heuristic_improvements=sum(a$start_cost<a$initial_cost-1e-6),used_previous=sum(a$used_previous),
  overshoots=sum(a$overshoot))
}))
write.csv(summary,file.path(study_out,"summary.csv"),row.names=FALSE)
v<-d[d$phase=="validation",];selected<-frozen$policy[frozen$selected_backend]
tasks<-do.call(rbind,lapply(split(v,interaction(v$case,v$budget_seconds,v$seed,v$epsilon_index,drop=TRUE)),function(a) {
 b<-a[a$policy==selected,];stopifnot(nrow(b)==1,nrow(a)==3)
 data.frame(case=b$case,budget=b$budget_seconds,seed=b$seed,epsilon_index=b$epsilon_index,
  selected_policy=selected,selected_cost=b$cost,best_matched_cost=min(a$cost),
  regret_percent=100*(b$cost/min(a$cost)-1),tied_best=b$cost<=min(a$cost)+1e-6)
}))
write.csv(tasks,file.path(study_out,"heldout-selection-assessment.csv"),row.names=FALSE)
effects<-do.call(rbind,lapply(which(d$phase=="development"&d$heuristic),function(i) {
 a<-d[i,];b<-d[d$phase=="development"&d$case==a$case&d$backend==a$backend&
  d$seed==a$seed&d$epsilon_index==a$epsilon_index&!d$heuristic,];stopifnot(nrow(b)==1)
 data.frame(case=a$case,backend=a$backend,seed=a$seed,epsilon_index=a$epsilon_index,
  plain_cost=b$cost,heuristic_cost=a$cost,delta_percent=100*(a$cost/b$cost-1))
}))
write.csv(effects,file.path(study_out,"heuristic-paired-effects.csv"),row.names=FALSE)
transfer<-do.call(rbind,lapply(which(d$phase=="no_transfer"),function(i) {
 a<-d[i,];b<-d[d$phase=="development"&d$case==a$case&d$backend==a$backend&
  d$seed==a$seed&d$epsilon_index==a$epsilon_index&d$heuristic,];stopifnot(nrow(b)==1)
 data.frame(case=a$case,backend=a$backend,seed=a$seed,epsilon_index=a$epsilon_index,
  no_transfer_cost=a$cost,transfer_cost=b$cost,delta_percent=100*(b$cost/a$cost-1))
}))
write.csv(transfer,file.path(study_out,"transfer-paired-effects.csv"),row.names=FALSE)
root_effects<-effects[effects$backend=="root",];transfer_after_first<-transfer[transfer$epsilon_index>1,]
metrics<-list(runs=nrow(d),development=144,no_transfer=24,validation=144,oracle_checks=84,
 independently_validated=nrow(d),native_optimal=sum(d$status=="OPTIMAL"),
 externally_certified=sum(d$externally_certified),overshoots=sum(d$overshoot),
 max_wall=max(d$wall_seconds),total_call_seconds=sum(d$wall_seconds),
 heuristic_calls=sum(d$heuristic),heuristic_improvements=sum(d$start_cost<d$initial_cost-1e-6),
 selected_policy=selected,heldout_tasks=nrow(tasks),heldout_best_or_tied=sum(tasks$tied_best),
 heldout_median_regret=median(tasks$regret_percent),heldout_max_regret=max(tasks$regret_percent),
 root_heuristic_pairs=nrow(root_effects),root_heuristic_better=sum(root_effects$delta_percent< -1e-6),
 root_heuristic_tied=sum(abs(root_effects$delta_percent)<=1e-6),root_heuristic_worse=sum(root_effects$delta_percent>1e-6),
 transfer_pairs_after_first=nrow(transfer_after_first),transfer_better=sum(transfer_after_first$delta_percent< -1e-6),
 transfer_tied=sum(abs(transfer_after_first$delta_percent)<=1e-6),transfer_worse=sum(transfer_after_first$delta_percent>1e-6),
 selection_recomputed_from_development_only=TRUE,spatial_holdout=TRUE,
 sample_frontier_complete=FALSE,prioritizr_rebenchmarked=FALSE)
jsonlite::write_json(metrics,file.path(study_out,"metrics.json"),pretty=TRUE,auto_unbox=TRUE)
jsonlite::write_json(list(R=R.version.string,multiscape=as.character(packageVersion("multiscape")),
 native_Gurobi=paste(gurobi_native_version(),collapse="."),Matrix=as.character(packageVersion("Matrix")),
 igraph=as.character(packageVersion("igraph")),Rcpp=as.character(packageVersion("Rcpp")),
 sf=as.character(packageVersion("sf")),spatial_libraries=as.list(sf::sf_extSoftVersion()),threads=1,
 protocol_commit="0c00f72"),
 file.path(study_out,"environment.json"),pretty=TRUE,auto_unbox=TRUE)

fig<-file.path(study_out,"figures");dir.create(fig,showWarnings=FALSE)
colors<-c(flow="#2563a6",lazy="#0f766e",root="#8055a2")
device<-function(name,w=1700,h=1100) {png(file.path(fig,name),width=w,height=h,res=140);par(family="sans",mar=c(4.5,4.7,3.8,1),mgp=c(2.8,.7,0))}
device("regions.png",1400,1050);par(mar=c(1,1,3,1))
plot(sf::st_geometry(m$planning_units),col="#eef1f4",border=NA,main="Spatial development and validation regions")
regioncolors<-c("#2563a6","#73a7cf","#d17a25","#a24619")
for(j in 1:4) {
 r<-ctx$regions[[j]];plot(sf::st_geometry(m$planning_units[m$planning_units$id%in%r$chosen,]),add=TRUE,col=regioncolors[j],border=NA)
 root<-m$planning_units[m$planning_units$id==r$root,];xy<-sf::st_coordinates(sf::st_centroid(sf::st_geometry(root)))
 points(xy,pch=21,bg="white",cex=1.5);text(xy,labels=paste0("R",j),pos=3,cex=1.1)
}
legend("bottomleft",legend=c("R1 development","R2 development","R3 validation","R4 validation"),fill=regioncolors,bty="n",cex=1.1)
dev.off()

device("development.png",1700,1100);par(mfrow=c(2,2))
for(case in meta$case[meta$split=="development"]) {
 a<-summary[summary$case==case&summary$phase=="development",]
 mat<-sapply(c(FALSE,TRUE),function(h) vapply(c("flow","lazy","root"),function(b) a$median_excess0[a$backend==b&a$heuristic==h],0.0))
 barplot(t(mat),beside=TRUE,col=c("#b9c9d5","#0f766e"),names.arg=c("Flow","MIPSOL","Root"),
  main=case,ylab="Excess cost at epsilon 0 (%)",ylim=c(0,max(mat)*1.3+.1))
 legend("topleft",legend=c("No heuristic","Heuristic"),fill=c("#b9c9d5","#0f766e"),bty="n",cex=.85)
}
dev.off()

device("transfer.png",1500,650);par(mfrow=c(1,2))
for(case in meta$case[meta$split=="development"&meta$n==1500]) {
 a<-summary[summary$case==case&summary$phase%in%c("development","no_transfer")&summary$heuristic&summary$backend%in%c("flow","root"),]
 mat<-sapply(c("no_transfer","development"),function(p) vapply(c("flow","root"),function(b) a$median_excess0[a$phase==p&a$backend==b],0.0))
 barplot(mat,beside=TRUE,col=colors[c("flow","root")],names.arg=c("Common seed","Reuse own previous plan"),
  main=case,ylab="Excess cost at epsilon 0 (%)",ylim=c(0,max(mat)*1.3+.1),cex.names=.85)
 legend("topleft",legend=c("Flow + heuristic","Root + heuristic"),fill=colors[c("flow","root")],bty="n",cex=.85)
}
dev.off()

device("heldout-quality.png",1700,1100);par(mfrow=c(2,4))
for(budget in c(15,60)) for(case in meta$case[meta$split=="validation"]) {
 a<-summary[summary$case==case&summary$phase=="validation"&summary$budget==budget,];a<-a[match(c("flow","lazy","root"),a$backend),]
 bp<-barplot(a$median_excess0,col=colors[a$backend],names.arg=c("Flow","MIPSOL","Root"),
  main=paste(case,paste0(budget,"s")),ylab="Excess at epsilon 0 (%)",ylim=c(0,max(a$median_excess0)*1.3+.1),cex.names=.85)
 text(bp,a$median_excess0,sprintf("%.1f",a$median_excess0),pos=3,cex=.85)
}
dev.off()

device("heldout-primal-dual.png",1700,1000);par(mfrow=c(2,4))
for(field in c("excess_percent","dual_shortfall_percent")) for(case in meta$case[meta$split=="validation"]) {
 a<-v[v$case==case&v$epsilon==0,]
 plot(NA,xlim=c(13,62),ylim=c(0,max(a[[field]])*1.25+.1),xlab="Nominal seconds / solve",
  ylab=if(field=="excess_percent") "Cost above observed best (%)" else "Lower bound below observed best (%)",
  main=case,xaxt="n");axis(1,at=c(15,60));grid(col="#e5e7eb")
 for(b in c("flow","lazy","root")) {
  med<-vapply(c(15,60),function(t) median(a[[field]][a$backend==b&a$budget_seconds==t]),0.0)
  for(t in c(15,60)) {
   s<-a[[field]][a$backend==b&a$budget_seconds==t]
   if(diff(range(s))>1e-6) {
    segments(t,min(s),t,max(s),col=colors[b])
    segments(t-.7,c(min(s),max(s)),t+.7,c(min(s),max(s)),col=colors[b])
   }
  }
  lines(c(15,60),med,col=colors[b],type="b",lwd=2,pch=match(b,c("flow","lazy","root")))
 }
 legend("topright",legend=c("Flow","MIPSOL","Root"),col=colors,lty=1,pch=1:3,bty="n",cex=.7)
}
dev.off()

device("maps.png",2100,1400);par(mfrow=c(2,3),mar=c(2.8,1,3.3,1))
for(case in meta$case[meta$split=="validation"&meta$n==1500]) for(b in c("flow","lazy","root")) {
 z<-readRDS(file.path(study_out,paste0(case,".local.rds")))
 a<-v[v$case==case&v$backend==b&v$budget_seconds==60&v$epsilon==0&v$seed==1,]
 x<-load_plan(z,a$id)
 on<-x[z$b$action_columns]>.5;assignment<-integer(z$n)
 assignment[z$b$da$internal_pu[on]]<-z$b$da$internal_action[on]
 plot(sf::st_geometry(z$pu),col=c("#eef1f4","#145a8d","#82b785","#e5ad42","#a36ba3")[assignment+1],border=NA,
  main=paste(case,b))
 plot(sf::st_geometry(z$pu[z$g$root,]),add=TRUE,col=NA,border="#dc2626",lwd=2)
 mtext(sprintf("Cost %.1f | carbon %.0f | own gap %.1f%%",a$cost,a$carbon,100*a$gap),side=1,line=1.2,cex=.85)
}
dev.off()
cat("ANALYSIS_OK",nrow(d),"selected",selected,"heldout wins",sum(tasks$tied_best),"/",nrow(tasks),"\n")
