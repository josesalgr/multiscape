library(jsonlite)
out <- "experiments/gurobi-rcpp/multiobjective-results"
d <- read.csv(file.path(out,"runs.csv"));inputs <- readRDS(file.path(out,"inputs.local.rds"))
runs <- readRDS(file.path(out,"runs.local.rds"));cases <- inputs$cases;oracle <- inputs$oracle
lex <- read.csv(file.path(out,"lexicographic-reference.csv"))
source("experiments/gurobi-rcpp/multiobjective/functions.R")
stopifnot(nrow(d)==111L,all(d$valid),all(d$residual<1e-6))
key <- interaction(d$case,d$epsilon,drop=TRUE)
d$pooled_best_cost <- ave(d$cost,key,FUN=function(x) min(x,na.rm=TRUE))
d$relative_cost_excess <- 100*(d$cost/d$pooled_best_cost-1)
d$certificate_consistent <- !is.finite(d$bound) | d$bound<=d$pooled_best_cost+1e-6
stopifnot(all(d$certificate_consistent),all(abs(d$cost[d$status=="OPTIMAL"]-d$pooled_best_cost[d$status=="OPTIMAL"])<1e-6))
write.csv(d,file.path(out,"validated-runs.csv"),row.names=FALSE)
methods <- c("flow","callbacks","callbacks_heuristic")
labels <- c(flow="Flow",callbacks="Callbacks",callbacks_heuristic="Callbacks + heuristic")
cols <- c(flow="#2563a6",callbacks="#0f766e",callbacks_heuristic="#dc7b22")
summaries <- do.call(rbind,lapply(split(d,interaction(d$case,d$method,drop=TRUE)),function(a) {
 totals <- tapply(a$wall_seconds,a$seed,sum)
 data.frame(case=a$case[1],method=a$method[1],runs=nrow(a),valid=sum(a$valid),
  optimal=sum(a$status=="OPTIMAL"),time_limit=sum(a$status=="TIME_LIMIT"),
  median_total_seconds=median(totals),median_point_seconds=median(a$wall_seconds),
  median_gap_percent=100*median(a$gap,na.rm=TRUE),
  median_cost_excess_percent=median(a$relative_cost_excess),max_cost_excess_percent=max(a$relative_cost_excess),
  pooled_best=sum(a$relative_cost_excess<1e-6),
  heuristic_feasible=sum(is.finite(a$heuristic_cost)),
  heuristic_improved_previous=sum(is.finite(a$heuristic_cost)&(is.na(a$previous_start_cost)|a$heuristic_cost<a$previous_start_cost-1e-8)),
  fractional_seconds=sum(a$fractional_seconds),wall_seconds=sum(a$wall_seconds))
}))
write.csv(summaries,file.path(out,"summary.csv"),row.names=FALSE)
metrics <- list(native="14.0.0",runs=nrow(d),valid=sum(d$valid),optimal=sum(d$status=="OPTIMAL"),
 time_limits=sum(d$status=="TIME_LIMIT"),max_residual=max(d$residual),
 total_wall_seconds=sum(d$wall_seconds),tiny_assignments=oracle$examined,
 tiny_feasible=nrow(oracle$all),tiny_front_points=nrow(oracle$front),
 tiny_solver_runs=sum(d$case=="tiny6"),tiny_exact_matches=sum(d$case=="tiny6"&abs(d$cost-d$exact_cost)<1e-6,na.rm=TRUE),
 all_certificates_consistent=all(d$certificate_consistent),
 lexicographic_runs=nrow(lex),lexicographic_proved=sum(lex$certified_Pareto),
 lexicographic_seconds=sum(lex$runtime),
 heuristic_feasible=sum(is.finite(d$heuristic_cost)),
 summary=summaries)
write_json(metrics,file.path(out,"metrics.json"),pretty=TRUE,auto_unbox=TRUE,na="null")
fig <- file.path(out,"figures");dir.create(fig,showWarnings=FALSE)
device <- function(name,w=1500,h=650) {png(file.path(fig,name),width=w,height=h,res=140);par(family="sans",col.axis="#475467",col.lab="#344054",mar=c(4.4,4.5,3.8,1.1),mgp=c(2.7,.7,0))}
device("pareto.png",1650,620);par(mfrow=c(1,3))
for(case in names(cases)) {
 a <- d[d$case==case,];xr <- range(a$cost);yr <- range(a$carbon)
 if(case=="tiny6") {xr <- range(c(xr,oracle$front$cost));yr <- range(c(yr,oracle$front$carbon))}
 plot(NA,xlim=xr,ylim=yr,xlab="Cost (minimize)",ylab="Carbon gain (maximize)",main=case)
 grid(col="#e5e7eb")
 ref <- lex[lex$case==case,];ref <- ref[order(ref$cost),]
 lines(ref$cost,ref$carbon,col="#111827",lwd=2)
 if(case=="tiny6") {f <- oracle$front[order(oracle$front$cost),];lines(f$cost,f$carbon,col="#a3aab3",lwd=2);points(f$cost,f$carbon,pch=16,cex=.45,col="#a3aab3")}
 for(j in seq_along(methods)) {
  m <- methods[j];b <- nondominated(a[a$method==m,c("cost","carbon")]);b <- b[order(b$cost),]
  lines(b$cost,b$carbon,col=cols[m],lwd=1.5,lty=j)
  points(a$cost[a$method==m],a$carbon[a$method==m],col=cols[m],pch=c(1,2,4)[j],cex=.9)
 }
 legend("bottomright",legend=labels,col=cols,pch=c(1,2,4),lty=1:3,bty="n",cex=.85)
}
dev.off()
device("performance.png",1650,650);par(mfrow=c(1,3))
real <- d[d$case!="tiny6",]
totals <- aggregate(wall_seconds~case+method+seed,real,sum)
groups <- c("sim64_t30","sim64_t70")
mat <- sapply(groups,function(ca) sapply(methods,function(m) median(totals$wall_seconds[totals$case==ca&totals$method==m])))
bp <- barplot(mat,beside=TRUE,col=cols,names.arg=c("Targets 30%","Targets 70%"),ylim=c(0,max(mat)*1.25),ylab="Seconds / 5 epsilon solves",main="Median total wall time")
text(bp,mat,labels=sprintf("%.1f",mat),pos=3,cex=.85)
legend("topleft",legend=labels,fill=cols,bty="n",cex=.7)
boxplot(lapply(methods,function(m) real$relative_cost_excess[real$method==m]),names=c("Flow","Callbacks","+ heuristic"),col=cols,ylab="Excess cost (%)",main="Cost versus pooled best",outline=TRUE,cex.axis=.85)
rate <- sapply(groups,function(ca) sapply(methods,function(m) mean(real$status[real$case==ca&real$method==m]=="OPTIMAL")*100))
bp <- barplot(rate,beside=TRUE,col=cols,names.arg=c("Targets 30%","Targets 70%"),ylim=c(0,115),ylab="Proved optimal (%)",main="Proof within the time budget")
text(bp,rate,labels=sprintf("%.0f%%",rate),pos=3,cex=.8)
dev.off()
draw_map <- function(z,values,title,subtitle=NULL,palette=c("#eef1f4","#2563a6","#52ad82")) {
 xy <- z$g$xy;plot(NA,xlim=c(.5,max(xy$col)+.5),ylim=c(.5,max(xy$row)+.5),asp=1,xlab="Column",ylab="Row",main=title)
 rect(xy$col-.48,xy$row-.48,xy$col+.48,xy$row+.48,col=palette[values+1],border="white")
 points(xy$col[z$g$root],xy$row[z$g$root],pch=8,cex=1.3,lwd=2,col="#111827")
 if(!is.null(subtitle)) mtext(subtitle,side=1,line=2.8,cex=.85)
}
device("action-maps.png",1500,1050);par(mfrow=c(2,3),mar=c(4.7,3.2,3,1))
map_rows <- list()
for(case in groups) for(e in c(5,3,1)) {
 a <- d[d$case==case&d$method=="callbacks_heuristic"&d$seed==1&d$epsilon_index==e,]
 stopifnot(nrow(a)==1)
 z <- cases[[case]];r <- runs[[a$id]];assignment <- integer(z$g$n)
 ax <- r$s$x[z$b$action_columns]>.5;assignment[z$b$da$internal_pu[ax]] <- z$b$da$internal_action[ax]
 draw_map(z,assignment,paste(case,"| epsilon",round(a$epsilon,1)),
  sprintf("Cost %.2f | carbon %.2f",a$cost,a$carbon))
 map_rows[[length(map_rows)+1]] <- data.frame(case=case,epsilon=a$epsilon,pu=seq_len(z$g$n),action=assignment)
}
dev.off();write.csv(do.call(rbind,map_rows),file.path(out,"map-decisions.csv"),row.names=FALSE)
device("inputs.png",1450,500);par(mfrow=c(1,4),mar=c(3.2,2.7,3,1))
z <- cases$sim64_t30;palette <- colorRampPalette(c("#f0f7ef","#79b879","#125848"))(40)
for(k in 1:4) {
 values <- if(k<=2) z$effects$effect[z$effects$feature==k&z$effects$action=="protect"] else z$carbon[,k-2]
 # Effects are joined/reordered explicitly by PU for the spatial input maps.
 if(k<=2) {a <- z$effects[z$effects$feature==k&z$effects$action=="protect",];values <- a$effect[match(seq_len(z$g$n),a$pu)]}
 bins <- as.integer(cut(values,breaks=40,include.lowest=TRUE))-1
 draw_map(z,bins,c("Woodland (reference)","Riparian (protect delta)","Carbon: protect","Carbon: restore")[k],palette=palette)
}
dev.off()
print(summaries);cat("ANALYSIS_OK\n")
