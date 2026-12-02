source("experiments/gurobi-rcpp/connectivity-engine/setup.R")
base<-context();m<-base$m;ids<-m$planning_units$id;xy<-base$xy
stopifnot(all(m$boundary$weight>0))
adj<-split(c(match(m$boundary$pu2,ids),match(m$boundary$pu1,ids)),
 c(match(m$boundary$pu1,ids),match(m$boundary$pu2,ids)))
grow<-function(root,allowed,limit=1500L) {
 seen<-!allowed;seen[root]<-TRUE;q<-root;j<-1L
 while(length(q)<limit&&j<=length(q)) {
  v<-sort(unique(adj[[as.character(q[j])]]));v<-v[!seen[v]]
  if(length(v)) {seen[v]<-TRUE;q<-c(q,v)};j<-j+1L
 }
 if(length(q)<limit) return(NULL)
 ids[q[seq_len(limit)]]
}
old<-read.csv("experiments/gurobi-rcpp/meseta-scaling-results/n3000_s60-units.csv")$pu
carbon_id<-m$features$id[m$features$name=="CARBON"]
candidates<-match(unique(base$bau$pu[base$bau$feature==carbon_id&base$bau$outcome>0]),ids)
used<-integer();roots<-integer();meta<-list();regions<-list()
for(region in 1:4) {
 split<-if(region<=2) "development" else "validation"
 allowed<-!ids%in%c(used,if(split=="validation") old else integer())
 score<-if(!length(roots)) -rowSums(sweep(xy,2,xy[match(base$root,ids),])^2) else
  apply(sapply(roots,function(r) rowSums(sweep(xy,2,xy[match(r,ids),])^2)),1,min)
 options<-candidates[allowed[candidates]];options<-options[order(-score[options],ids[options])]
 found<-FALSE
 for(root in options) {
  crop<-grow(root,allowed);if(is.null(crop)) next
  common<-sort(intersect(base$species,base$bau$feature[base$bau$pu%in%crop[1:250]]))
  if(length(common)<30) next
  ctx<-base;ctx$root<-ids[root];ctx$bfs<-crop;ctx$common<-common[1:30]
  found<-TRUE;break
 }
 stopifnot(found)
 used<-c(used,crop);roots<-c(roots,ctx$root)
 regions[[region]]<-list(region=region,split=split,root=ctx$root,chosen=crop,species=ctx$common)
 for(n in c(500L,1500L)) {
  z<-build_case(ctx,n,30L);z$id<-sprintf("r%d_n%d",region,n);z$region<-region;z$split<-split
  saveRDS(z,file.path(study_out,paste0(z$id,".local.rds")))
  meta[[length(meta)+1L]]<-data.frame(case=z$id,region=region,split=split,n=n,species=30,
   root=ctx$root,seed_cost=evaluate(z,z$seed)$cost,seed_carbon=evaluate(z,z$seed)$carbon,
   budget=z$budget,compile_seconds=z$compile_seconds,capped_targets=sum(z$targets<.4*z$bau_total-1e-8),
   overlap_old=sum(z$chosen%in%old))
  write.csv(data.frame(pu=z$chosen,root=z$chosen==ctx$root),file.path(study_out,paste0(z$id,"-units.csv")),row.names=FALSE)
  write.csv(data.frame(feature=z$species_ids,name=z$features$name[1:30],target=z$targets,
   BAU_crop=z$bau_total,BAU_seed=z$seed_total),file.path(study_out,paste0(z$id,"-targets.csv")),row.names=FALSE)
  cat("BUILT",z$id,split,"root",ctx$root,"\n");flush.console()
 }
}
meta<-do.call(rbind,meta);stopifnot(all(meta$overlap_old[meta$split=="validation"]==0),!anyDuplicated(used))
saveRDS(list(m=m,regions=regions),file.path(study_out,"context.local.rds"))
write.csv(meta,file.path(study_out,"cases.csv"),row.names=FALSE)
cat("BUILD_OK",nrow(meta),"\n")
