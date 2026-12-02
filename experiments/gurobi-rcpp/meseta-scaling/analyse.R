source("experiments/gurobi-rcpp/meseta-scaling/functions.R")
d<-read.csv(file.path(sc_out,"runs.csv"));meta<-read.csv(file.path(sc_out,"cases.csv"))
stopifnot(nrow(d)==429,all(d$valid),all(d$max_residual<1e-6))
# Windows elapsed-clock resolution can record a very short heuristic as 0 s.
# Recover activation from the declared policy, not from duration > 0.
d$heuristic_activated<-FALSE
active<-which(d$phase=="adaptive")
for(indices in split(active,interaction(d$case[active],d$seed[active],d$method[active],drop=TRUE))) {
 indices<-indices[order(d$epsilon_index[indices])]
 d$heuristic_activated[indices[1]]<-TRUE
 if(length(indices)>1) for(j in 2:length(indices)) {
  previous<-indices[j-1]
  d$heuristic_activated[indices[j]]<-d$status[previous]!="OPTIMAL"||d$solver_seconds[previous]>10||d$gap[previous]>.02
 }
}
stopifnot(all(d$heuristic_activated[d$heuristic_changes>0|d$heuristic_seconds>0]))
ctx<-readRDS(file.path(sc_out,"context.local.rds"));external<-list()
diag<-if(file.exists(file.path(sc_out,"timing-recheck.csv"))) read.csv(file.path(sc_out,"timing-recheck.csv")) else data.frame()
div<-read.csv(file.path(sc_out,"diverse-study.csv"));stopifnot(nrow(div)==36)
rein<-read.csv(file.path(sc_out,"reinforced-study.csv"));stopifnot(nrow(rein)==9)
extra_columns<-c("id","case","epsilon","cost","carbon","bound")
extras<-div[extra_columns];extras$source<-"diverse-runs"
e<-rein[extra_columns];e$source<-"reinforced-runs";extras<-rbind(extras,e)
if(nrow(diag)) {e<-diag[extra_columns];e$source<-"timing-recheck-runs";extras<-rbind(extras,e)}
diag_checks<-list()
stopifnot(all(ctx$m$boundary$weight>0))
d$max_memory_gb<-NA_real_;d$mipnode_calls<-0;d$mincut_calls<-0
for(case in meta$case) {
 z<-readRDS(file.path(sc_out,paste0(case,".local.rds")))
 # Reconstruct the physical graph from the original external IDs, bypassing
 # the callback's graph and internal vertex order.
 ed<-ctx$m$boundary[ctx$m$boundary$pu1%in%z$chosen&ctx$m$boundary$pu2%in%z$chosen,]
 graph<-igraph::graph_from_data_frame(ed[c("pu1","pu2")],directed=FALSE,vertices=data.frame(name=as.character(z$chosen)))
 oo<-ctx$m$outcomes[ctx$m$outcomes$pu%in%z$chosen&ctx$m$outcomes$feature%in%z$features$id,]
 da<-z$b$da;oo$pair<-match(paste(oo$pu,oo$action),paste(da$pu,da$action))
 stopifnot(!anyNA(oo$pair))
 credits<-sparseMatrix(i=match(oo$feature,z$features$id),j=oo$pair,x=oo$outcome,
  dims=c(nrow(z$features),nrow(da)))
 ac<-ctx$m$action_costs[ctx$m$action_costs$pu%in%z$chosen,]
 inputcost<-ac$cost[match(paste(da$pu,da$action),paste(ac$pu,ac$action))]
 for(i in which(d$case==case)) {
  r<-readRDS(file.path(sc_out,"runs",sprintf("%04d.local.rds",d$id[i])));x<-r$x
  d$max_memory_gb[i]<-r$s$max_memory_gb;d$mipnode_calls[i]<-r$s$mipnode_calls%||%0;d$mincut_calls[i]<-r$s$mincut_calls%||%0
  a<-x[z$b$action_columns];w<-x[z$b$columns];ids<-z$b$pu_ids[w>.5]
  actual<-as.numeric(credits%*%a)
  cost<-sum(a*inputcost)+sum(ctx$m$planning_units$cost[match(ids,ctx$m$planning_units$id)])
  stopifnot(igraph::components(igraph::induced_subgraph(graph,as.character(ids)))$no==1,
   ctx$root%in%ids,all(actual[seq_len(z$k)]>=z$targets-1e-6),
   abs(actual[z$k+1]-d$carbon[i])<1e-6,abs(cost-d$cost[i])<1e-6)
  external[[length(external)+1L]]<-data.frame(id=d$id[i],case=case,external_id_check=TRUE,
   minimum_target_ratio=min(actual[seq_len(z$k)]/z$targets),cost=cost,carbon=actual[z$k+1])
 }
 for(i in which(extras$case==case)) {
  r<-readRDS(file.path(sc_out,extras$source[i],sprintf("%04d.local.rds",extras$id[i])))
  a<-r$x[z$b$action_columns];w<-r$x[z$b$columns];ids<-z$b$pu_ids[w>.5]
  actual<-as.numeric(credits%*%a)
  cost<-sum(a*inputcost)+sum(ctx$m$planning_units$cost[match(ids,ctx$m$planning_units$id)])
  stopifnot(igraph::components(igraph::induced_subgraph(graph,as.character(ids)))$no==1,
   ctx$root%in%ids,all(actual[seq_len(z$k)]>=z$targets-1e-6),
   abs(actual[z$k+1]-extras$carbon[i])<1e-6,abs(cost-extras$cost[i])<1e-6)
  diag_checks[[length(diag_checks)+1L]]<-data.frame(id=extras$id[i],source=extras$source[i],case=case,external_id_check=TRUE,cost=cost,carbon=actual[z$k+1])
 }
}
write.csv(do.call(rbind,external),file.path(sc_out,"independent-validation.csv"),row.names=FALSE)
if(length(diag_checks)) write.csv(do.call(rbind,diag_checks),file.path(sc_out,"additional-validation.csv"),row.names=FALSE)
known<-d[c("case","epsilon","cost","carbon","bound")]
known<-rbind(known,extras[c("case","epsilon","cost","carbon","bound")])
d$pooled_best<-NA_real_;d$pooled_bound<-NA_real_
for(case in meta$case) for(eps in unique(d$epsilon[d$case==case])) {
 rows<-which(d$case==case&d$epsilon==eps)
 best<-min(known$cost[known$case==case&known$carbon>=eps-1e-7])
 bound<-max(known$bound[known$case==case&known$epsilon<=eps+1e-7],na.rm=TRUE)
 stopifnot(bound<=best+1e-5,all(d$bound[rows]<=best+1e-5))
 d$pooled_best[rows]<-best;d$pooled_bound[rows]<-bound
}
d$cost_excess_percent<-100*(d$cost/d$pooled_best-1)
d$dual_shortfall_percent<-100*pmax(0,1-d$bound/d$pooled_best)
d$pooled_gap_percent<-100*(d$cost-d$pooled_bound)/pmax(1,abs(d$cost))
d$externally_certified<-abs(d$cost-d$pooled_bound)<1e-5
write.csv(d,file.path(sc_out,"validated-runs.csv"),row.names=FALSE)
summary<-do.call(rbind,lapply(split(d,interaction(d$case,d$phase,d$method,drop=TRUE)),function(a) {
 data.frame(case=a$case[1],n=a$n[1],species=a$species[1],phase=a$phase[1],method=a$method[1],runs=nrow(a),
  solver_optimal=sum(a$status=="OPTIMAL"),externally_certified=sum(a$externally_certified),
  median_total_seconds=median(tapply(a$wall_seconds,a$seed,sum)),
  median_gap_percent=100*median(a$gap),median_excess_percent=median(a$cost_excess_percent),
  maximum_excess_percent=max(a$cost_excess_percent),
  epsilon0_gap_percent=100*median(a$gap[a$epsilon==0]),
  epsilon0_excess_percent=median(a$cost_excess_percent[a$epsilon==0]),
  epsilon0_dual_shortfall_percent=median(a$dual_shortfall_percent[a$epsilon==0]),
  fractional_share_percent=100*sum(a$fractional_seconds)/sum(a$solver_seconds),
  median_peak_solver_memory_gb=median(a$max_memory_gb),
  heuristic_seconds=sum(a$heuristic_seconds),heuristic_improved=sum(a$heuristic_final_cost<a$heuristic_initial_cost-1e-6),
  overshoots=sum(a$overshoot))
}))
write.csv(summary,file.path(sc_out,"summary.csv"),row.names=FALSE)
hv<-function(a,reference_cost) {
 a<-nondominated(a[c("cost","carbon")]);a<-a[order(a$carbon),]
 sum(diff(c(0,a$carbon))*pmax(0,reference_cost-a$cost))
}
frontrows<-list()
for(case in meta$case) {
 z<-readRDS(file.path(sc_out,paste0(case,".local.rds")));seedv<-evaluate(z,z$seed)
 seedpoint<-data.frame(cost=seedv$cost,carbon=seedv$carbon);refcost<-seedv$cost*1.01
 pool<-rbind(known[known$case==case,c("cost","carbon")],seedpoint);pooled_hv<-hv(pool,refcost)
 for(group in unique(paste(d$phase[d$case==case],d$method[d$case==case],sep="/"))) {
  parts<-strsplit(group,"/",fixed=TRUE)[[1]]
  for(seed in 1:3) {
   a<-d[d$case==case&d$phase==parts[1]&d$method==parts[2]&d$seed==seed,]
   if(parts[1]=="long_budget") next
   frontrows[[length(frontrows)+1L]]<-data.frame(case=case,phase=parts[1],method=parts[2],seed=seed,
    hypervolume=hv(rbind(a[c("cost","carbon")],seedpoint),refcost),pooled_hypervolume=pooled_hv)
  }
 }
}
front<-do.call(rbind,frontrows);front$pooled_hv_percent<-100*front$hypervolume/front$pooled_hypervolume
write.csv(front,file.path(sc_out,"sampled-front-quality.csv"),row.names=FALSE)
metrics<-list(runs=nrow(d),main_runs=sum(d$phase=="main"),independently_validated=nrow(d),
 solver_optimal=sum(d$status=="OPTIMAL"),externally_certified=sum(d$externally_certified),
 time_limits=sum(d$status=="TIME_LIMIT"),fallbacks=sum(d$origin!="solver"),
 overshoots=sum(d$overshoot),maximum_wall_seconds=max(d$wall_seconds),
 maximum_wall_at_30_seconds=max(d$wall_seconds[d$budget_seconds==30]),
 total_measured_seconds=sum(d$wall_seconds),max_residual=max(d$max_residual),
 minimum_target_ratio=min(d$minimum_target_ratio),
 heuristic_calls=sum(d$heuristic_activated),heuristic_improvements=sum(d$heuristic_final_cost<d$heuristic_initial_cost-1e-6),
 matched_heuristic_controls=TRUE,complete_frontier=FALSE,known_global_optimum_for_all_points=FALSE)
metrics$timing_recheck_runs<-nrow(diag)
metrics$timing_recheck_overshoots<-if(nrow(diag)) sum(diag$overshoot) else 0
metrics$diverse_exploratory_runs<-nrow(div)
metrics$selection_identity_exploratory_runs<-nrow(rein)
jsonlite::write_json(metrics,file.path(sc_out,"metrics.json"),pretty=TRUE,auto_unbox=TRUE)
fig<-file.path(sc_out,"figures");dir.create(fig,showWarnings=FALSE)
colors<-c(flow="#2563a6",lazy="#0f766e",fractional="#dc7b22",fractional_root="#7b61a8",adaptive_flow="#2563a6",adaptive_lazy="#0f766e",adaptive="#dc7b22")
labels<-c(flow="Flow",lazy="MIPSOL",fractional="MIPSOL + MIPNODE",fractional_root="MIPNODE at root",adaptive_flow="Flow + heuristic",adaptive_lazy="MIPSOL + heuristic",adaptive="MIPNODE + heuristic")
device<-function(name,w=1650,h=650) {png(file.path(fig,name),width=w,height=h,res=140);par(family="sans",mar=c(4.5,4.5,3.8,1),mgp=c(2.7,.7,0))}
for(kind in c("time","gap")) {
 device(paste0("scaling-",kind,".png"));par(mfrow=c(1,3))
 for(k in c(2,10,30)) {
  a<-summary[summary$phase=="main"&summary$species==k,]
  y<-if(kind=="time") a$median_total_seconds else a$epsilon0_gap_percent
  raw<-d[d$phase=="main"&d$species==k,]
  all_y<-if(kind=="time") tapply(raw$wall_seconds,interaction(raw$case,raw$method,raw$seed),sum) else 100*raw$gap[raw$epsilon==0]
  plot(NA,xlim=range(a$n),ylim=c(0,max(c(y,all_y),na.rm=TRUE)*1.12+.05),log="x",xaxt="n",xlab="Planning units",
   ylab=if(kind=="time") "Seconds / 3 epsilon solves" else "Own certified gap at epsilon 0 (%)",main=paste(k,"species"));grid(col="#e5e7eb")
  axis(1,at=c(100,500,1500),labels=c("100","500","1500"))
  for(m in c("flow","lazy","fractional")) {
   b<-a[a$method==m,];b<-b[order(b$n),]
   yy<-if(kind=="time") b$median_total_seconds else b$epsilon0_gap_percent
   for(j in seq_len(nrow(b))) {
    r<-raw[raw$case==b$case[j]&raw$method==m,]
    spread<-if(kind=="time") tapply(r$wall_seconds,r$seed,sum) else 100*r$gap[r$epsilon==0]
    if(diff(range(spread))>1e-6) arrows(b$n[j],min(spread),b$n[j],max(spread),angle=90,code=3,length=.04,col=adjustcolor(colors[m],alpha.f=.55))
   }
   lines(b$n,yy,col=colors[m],lwd=2);points(b$n,yy,col=colors[m],pch=match(m,c("flow","lazy","fractional")))
  }
  legend("topleft",legend=labels[c("flow","lazy","fractional")],col=colors[c("flow","lazy","fractional")],pch=1:3,lty=1,bty="n",cex=.85)
 }
 dev.off()
}
device("scaling-primal-dual.png",1650,1000);par(mfrow=c(2,3))
for(kind in c("primal","dual")) for(k in c(2,10,30)) {
 raw<-d[d$phase=="main"&d$species==k&d$epsilon==0,]
 field<-if(kind=="primal") "cost_excess_percent" else "dual_shortfall_percent"
 plot(NA,xlim=range(raw$n),ylim=c(0,max(raw[[field]])*1.12+.05),log="x",xaxt="n",xlab="Planning units",
  ylab=if(kind=="primal") "Cost above pooled best (%)" else "Lower bound below pooled best (%)",main=paste(k,"species |",kind));grid(col="#e5e7eb")
 axis(1,at=c(100,500,1500),labels=c("100","500","1500"))
 for(m in c("flow","lazy","fractional")) {
  sizes<-sort(unique(raw$n));med<-vapply(sizes,function(n) median(raw[[field]][raw$n==n&raw$method==m]),0.0)
  for(n in sizes) {v<-raw[[field]][raw$n==n&raw$method==m];if(diff(range(v))>1e-6) arrows(n,min(v),n,max(v),angle=90,code=3,length=.04,col=adjustcolor(colors[m],alpha.f=.55))}
  lines(sizes,med,col=colors[m],lwd=2);points(sizes,med,col=colors[m],pch=match(m,c("flow","lazy","fractional")))
 }
 legend("topleft",legend=labels[c("flow","lazy","fractional")],col=colors[c("flow","lazy","fractional")],pch=1:3,lty=1,bty="n",cex=.8)
}
dev.off()
device("ablations.png",1650,1000);par(mfrow=c(2,3))
for(case in c("n1500_s30","n3000_s60")) {
 a<-summary[summary$case==case&summary$phase%in%c("main","no_transfer"),]
 for(key in c("median_total_seconds","epsilon0_excess_percent","epsilon0_gap_percent")) {
  methods<-c("flow","lazy","fractional")
  # Build by explicit keys to avoid dependence on split()/factor row ordering.
  mat<-sapply(c("no_transfer","main"),function(p) vapply(methods,function(m) a[[key]][a$phase==p&a$method==m],0.0))
  barplot(mat,beside=TRUE,col=colors[methods],names.arg=c("No transfer","Reuse"),ylim=c(0,max(mat)*1.4+.01),
   ylab=switch(key,median_total_seconds="Seconds / 3 epsilon solves",epsilon0_excess_percent="Excess vs pooled best at epsilon 0 (%)",epsilon0_gap_percent="Own gap at epsilon 0 (%)"),main=case)
  legend("topleft",legend=labels[methods],fill=colors[methods],bty="n",cex=.75)
 }
}
dev.off()
device("root-cuts.png",1500,650);par(mfrow=c(1,2))
for(case in c("n1500_s30","n3000_s60")) {
 a<-summary[summary$case==case&summary$phase%in%c("main","root_only"),]
 methods<-c("flow","lazy","fractional","fractional_root")
 v<-a$epsilon0_excess_percent[match(methods,a$method)]
 bp<-barplot(v,col=colors[methods],names.arg=c("Flow","MIPSOL","MIPNODE","Root only"),ylab="Excess cost at epsilon 0 (%)",main=case,ylim=c(0,max(v)*1.3+.1),cex.names=.85)
 text(bp,v,labels=sprintf("%.1f",v),pos=3)
}
dev.off()
device("heuristic.png",1650,1000);par(mfrow=c(2,3))
gate<-read.csv(file.path(sc_out,"adaptive-selection.csv"))
for(key in c("epsilon0_excess_percent","median_total_seconds")) for(case in gate$case) {
 a<-summary[summary$case==case&summary$phase%in%c("main","adaptive"),]
 plain<-c("flow","lazy","fractional");hybrid<-c("adaptive_flow","adaptive_lazy","adaptive")
 mat<-rbind(a[[key]][match(plain,a$method)],a[[key]][match(hybrid,a$method)])
 barplot(mat,beside=TRUE,col=c("#b9c9d5","#0f766e"),names.arg=c("Flow","MIPSOL","MIPNODE"),ylim=c(0,max(mat)*1.25+.01),
  main=case,ylab=if(key=="epsilon0_excess_percent") "Excess cost at epsilon 0 (%)" else "Seconds / 3 epsilon solves")
 legend("topleft",legend=c("Original","Adaptive heuristic"),fill=c("#b9c9d5","#0f766e"),bty="n",cex=.8)
}
dev.off()
device("frontiers.png",1500,1100);par(mfrow=c(2,2))
for(case in c("n100_s30","n500_s30","n1500_s30","n3000_s60")) {
 a<-d[d$case==case&d$seed==1&d$phase%in%c("main","adaptive"),]
 plot(NA,xlim=range(a$cost),ylim=range(a$carbon),xlab="Cost (original penalties)",ylab="CARBON (binary credits)",main=case);grid(col="#e5e7eb")
 for(m in unique(a$method)) {
  b<-nondominated(a[a$method==m,c("cost","carbon")]);b<-b[order(b$cost),]
  lines(b$cost,b$carbon,col=colors[m],lty=if(grepl("adaptive",m)) 2 else 1,lwd=2)
  points(b$cost,b$carbon,col=colors[m],pch=if(grepl("adaptive",m)) 4 else 1)
 }
 legend("bottomright",legend=c("Flow","MIPSOL","MIPNODE","Dashed: adaptive"),col=c(colors[c("flow","lazy","fractional")],"#333333"),lty=c(1,1,1,2),bty="n",cex=.8)
}
dev.off()
device("maps.png",2100,1400);par(mfrow=c(2,3),mar=c(2.7,1,3.4,1))
for(case in c("n500_s30","n1500_s30")) for(m in c("flow","lazy","fractional")) {
 z<-readRDS(file.path(sc_out,paste0(case,".local.rds")))
 a<-d[d$case==case&d$phase=="main"&d$method==m&d$seed==1&d$epsilon==0,]
 r<-readRDS(file.path(sc_out,"runs",sprintf("%04d.local.rds",a$id)))
 da<-z$b$da;on<-r$x[z$b$action_columns]>.5;assignment<-integer(z$n)
 assignment[da$internal_pu[on]]<-da$internal_action[on]
 plot(sf::st_geometry(z$pu),col=c("#eef1f4","#145a8d","#82b785","#e5ad42","#a36ba3")[assignment+1],border=NA,
  main=paste(case,labels[m]))
 plot(sf::st_geometry(z$pu[z$g$root,]),add=TRUE,col=NA,border="#dc2626",lwd=2)
 mtext(sprintf("Cost %.1f | carbon %.0f | gap %.1f%%",a$cost,a$carbon,100*a$gap),side=1,line=1.2,cex=.9)
}
dev.off()
print(metrics);cat("ANALYSIS_OK\n")
divsummary<-do.call(rbind,lapply(split(div,interaction(div$case,div$method,drop=TRUE)),function(a) data.frame(case=a$case[1],method=a$method[1],
 median_cost=median(a$cost),median_gap_percent=100*median(a$gap),median_seconds=median(a$wall_seconds),
 median_fractional_seconds=median(a$fractional_seconds),median_mincut_calls=median(a$mincut_calls),
 median_fractional_cuts=median(a$fractional_cuts),median_duplicates_skipped=median(a$fractional_duplicates_skipped))))
write.csv(divsummary,file.path(sc_out,"diverse-summary.csv"),row.names=FALSE)
device("diverse-targets.png",1650,650);par(mfrow=c(1,3))
for(case in c("n500_s30","n1500_s30","n3000_s60")) {
 a<-divsummary[divsummary$case==case,];a<-a[match(c("fractional_original","fractional_original_dedup","fractional_diverse","fractional_diverse_dedup"),a$method),]
 bp<-barplot(a$median_gap_percent,col=c("#dc7b22","#2563a6","#0f766e","#7b61a8"),names.arg=c("Original","Orig+cache","Spread","Spread+cache"),cex.names=.75,
 main=case,ylab="Own gap at epsilon 0 (%)",ylim=c(0,max(a$median_gap_percent)*1.25+.1))
 text(bp,a$median_gap_percent,labels=sprintf("%.1f",a$median_gap_percent),pos=3)
}
dev.off();cat("DIVERSE_ANALYSIS_OK\n")
