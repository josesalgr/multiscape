source("experiments/gurobi-rcpp/multiobjective/functions.R")
z <- readRDS(file.path(out,"meseta-inputs.local.rds"));d <- read.csv(file.path(out,"meseta-runs.csv"))
runs <- readRDS(file.path(out,"meseta-runs.local.rds"));original <- multiscape::load_meseta()
stopifnot(nrow(d)==27,all(d$valid),all(d$residual<1e-6),
 identical(as.character(z$b$pu_ids),as.character(z$chosen)))
# Reconstruct connectivity directly from the original external PU IDs. This
# deliberately bypasses the callback's internal indexing and graph object.
ed <- original$boundary[original$boundary$pu1%in%z$chosen&original$boundary$pu2%in%z$chosen,]
graph <- igraph::graph_from_data_frame(ed[c("pu1","pu2")],directed=FALSE,
 vertices=data.frame(name=as.character(z$chosen)))
for(i in 1:nrow(d)) {
 x <- runs[[i]]$s$x;ids <- z$b$pu_ids[x[z$b$columns]>.5]
 stopifnot(igraph::components(igraph::induced_subgraph(graph,as.character(ids)))$no==1,
  z$chosen[z$g$root]%in%ids)
 da <- z$b$da[x[z$b$action_columns]>.5,]
 pairkeys <- paste(da$pu,da$action)
 selected <- paste(original$outcomes$pu,original$outcomes$action)%in%pairkeys
 fids <- z$features$id
 amounts <- sapply(fids,function(j) sum(original$outcomes$outcome[selected&original$outcomes$feature==j]))
 costs <- original$action_costs$cost[match(pairkeys,paste(original$action_costs$pu,original$action_costs$action))]
 cost <- sum(costs)+sum(original$planning_units$cost[match(ids,original$planning_units$id)])
 stopifnot(abs(cost-d$cost[i])<1e-6,abs(amounts[3]-d$carbon[i])<1e-6,
  all(amounts[1:2]>=z$targets-1e-6),!anyDuplicated(da$pu))
}
best <- ave(d$cost,d$epsilon_index,FUN=min)
stopifnot(all(d$bound<=best+1e-6),all(d$cost[d$status=="OPTIMAL"]<=best[d$status=="OPTIMAL"]+1e-6))
methods <- c("flow","callbacks","callbacks_heuristic")
labels <- c(flow="Flow",callbacks="Callbacks",callbacks_heuristic="Callbacks + heuristic")
colors <- c(flow="#2563a6",callbacks="#0f766e",callbacks_heuristic="#dc7b22")
summary <- do.call(rbind,lapply(methods,function(method) {
 a <- d[d$method==method,]
 data.frame(method=method,runs=nrow(a),valid=sum(a$valid),optimal=sum(a$status=="OPTIMAL"),
  median_total_seconds=median(tapply(a$wall_seconds,a$seed,sum)),
  median_gap_percent=100*median(a$gap),heuristic_feasible=sum(is.finite(a$heuristic_cost)),
  max_residual=max(a$residual),independent_external_id_checks=TRUE)
}))
write.csv(summary,file.path(out,"meseta-summary.csv"),row.names=FALSE)
fig <- file.path(out,"figures");dir.create(fig,showWarnings=FALSE)
png(file.path(fig,"meseta.png"),width=1550,height=820,res=140)
par(mfrow=c(2,2),family="sans",mar=c(4.5,4.4,3.7,1),mgp=c(2.7,.7,0))
plot(NA,xlim=range(d$cost)+c(-.5,.5),ylim=range(d$carbon)+c(-.5,.5),
 xlab="Cost (original penalties)",ylab="CARBON (binary service credits)",main="Meseta: sampled cost / carbon trade-off")
grid(col="#e5e7eb")
for(j in seq_along(methods)) {
 a <- d[d$method==methods[j]&d$seed==1,];a <- a[order(a$cost),]
 lines(a$cost,a$carbon,col=colors[j],lty=j,lwd=2)
 points(a$cost,a$carbon,col=colors[j],pch=c(1,2,4)[j],cex=1.2)
}
legend("bottomright",legend=labels,col=colors,pch=c(1,2,4),lty=1:3,bty="n",cex=.9)
palette <- c("#eef1f4","#145a8d","#82b785","#e5ad42","#a36ba3")
catalog <- unique(z$b$da[c("internal_action","action")]);catalog <- catalog[order(catalog$internal_action),]
maprows <- list()
for(e in 3:1) {
 a <- d[d$method=="callbacks"&d$seed==1&d$epsilon_index==e,]
 x <- runs[[a$id]]$s$x;assignment <- integer(z$g$n)
 chosen <- x[z$b$action_columns]>.5
 assignment[z$b$da$internal_pu[chosen]] <- z$b$da$internal_action[chosen]
 plot(sf::st_geometry(z$pu),col=palette[assignment+1],border="white",lwd=.4,
  main=sprintf("epsilon %.1f | cost %.1f | carbon %.0f",a$epsilon,a$cost,a$carbon))
 plot(sf::st_geometry(z$pu[z$g$root,]),add=TRUE,border="#dc2626",lwd=2,col=NA)
 legend("bottomleft",legend=c("None",catalog$action),fill=palette,bty="n",cex=.85,ncol=2)
 maprows[[length(maprows)+1]] <- data.frame(epsilon=a$epsilon,pu=z$chosen,action=assignment,
  action_name=c("None",catalog$action)[assignment+1])
}
dev.off()
write.csv(do.call(rbind,maprows),file.path(out,"meseta-map-decisions.csv"),row.names=FALSE)
print(summary);cat("MESETA_ANALYSIS_OK\n")
