outdir <- "experiments/gurobi-rcpp/multiterminal-results"
all <- read.csv(file.path(outdir,"timings.csv")); d <- all[!all$warmup,]
stopifnot(nrow(all)==48,nrow(d)==36,all(is.finite(d$objective)),all(d$objective<=d$start_cost+1e-5),
  all(d$status %in% c("OPTIMAL","TIME_LIMIT")),all(d$bound<=d$objective+1e-5),
  all(table(interaction(d$side,d$method,drop=TRUE))==3))
methods <- c("static","both","flow","prioritizr")
labels <- c("Refuerzo + lazy","Refuerzo + MIPNODE","Flujo","prioritizr 8.1.0*")
colors <- c("#2378A8","#27816E","#D18435","#9167A6")
groups <- split(d,interaction(d$side,d$method,drop=TRUE))
summary <- do.call(rbind,lapply(groups,function(z) {
  data.frame(side=z$side[1],units=z$units[1],terminals=z$terminals[1],method=z$method[1],
    repeats=nrow(z),optimal=sum(z$status=="OPTIMAL"),time_limit=sum(z$status=="TIME_LIMIT"),
    objective=median(z$objective),bound=median(z$bound),native_gap=median(z$gap),
    solver_seconds=median(z$solver_seconds),wall_seconds=median(z$wall_seconds),
    lazy_cuts=median(z$lazy_cuts),fractional_cuts=median(z$fractional_cuts))
}))
common <- do.call(rbind,lapply(split(d,d$side),function(z) {
  full <- z[z$method!="prioritizr",]
  ub <- min(z$objective); lb <- max(full$bound[is.finite(full$bound)])
  stopifnot(lb<=ub+1e-5)
  data.frame(side=z$side[1],best_feasible=ub,valid_lower_bound=lb,
    certified_gap=(ub-lb)/max(1,abs(ub)))
}))
summary <- merge(summary,common,by="side")
summary$gap_common_bound <- (summary$objective-summary$valid_lower_bound)/abs(summary$objective)
write.csv(summary,file.path(outdir,"summary.csv"),row.names=FALSE)
write.csv(common,file.path(outdir,"common-bounds.csv"),row.names=FALSE)
writeLines(c("PASS: 48 completed solves (12 warmup + 36 timed); all 12 method/instance groups have three timed repeats.",
  "All timed runs have finite feasible objectives no worse than their common starting solution and consistent own-model bounds.",
  "Every returned PU vector was checked in the solver harness for integrality, mandatory terminals, connectivity and cost.",
  "The shared full-problem lower bound excludes prioritizr; no pooled lower bound exceeds the best feasible cost."),
  file.path(outdir,"verification.txt"))

png(file.path(outdir,"comparison.png"),width=2250,height=1250,res=170)
layout(matrix(c(1,1,1,2,3,4,5,5,5),3,3,byrow=TRUE),heights=c(.38,1,.25))
par(mar=c(0,0,0,0),family="sans")
plot.new(); text(.03,.78,"Conectividad con varios terminales: soluciones y cotas",adj=0,font=2,cex=1.6,col="#182C39")
text(.03,.43,"Coste del plan: mediana de 3 repeticiones | Limite de 10 s | Misma solucion inicial conectada",adj=0,cex=1,col="#607583")
text(.03,.1,"La linea discontinua es una cota inferior valida del problema conectado completo",adj=0,cex=.9,col="#607583")
for(side in c(20,30,40)) {
  z <- summary[summary$side==side,]; z <- z[match(methods,z$method),]
  par(mar=c(4.5,4,3,1))
  bars <- barplot(z$objective,col=colors,border=NA,names.arg=c("Lazy","+ MIPNODE","Flujo","prioritizr*"),
    ylim=c(0,max(z$objective)*1.25),ylab="Coste (menor es mejor)",
    main=paste0(side," x ",side," | ",z$terminals[1]," terminales"),cex.main=1.05,cex.names=.8)
  abline(h=z$valid_lower_bound[1],lty=2,col="#607583")
  text(bars,z$objective+max(z$objective)*.06,sprintf("%.1f",z$objective),cex=.85)
  text(bars,z$objective/2,sprintf("%.2f s",z$solver_seconds),cex=.75,col="white")
}
par(mar=c(0,0,0,0));plot.new()
legend("top",labels,fill=colors,border=NA,bty="n",horiz=TRUE,cex=.8)
text(.5,.2,"*Su restriccion de contiguidad excluye algunas selecciones conectadas: tiempos y gaps no son equivalentes.",cex=.83,col="#607583")
dev.off()

snapshots <- readRDS(file.path(outdir,"maps.rds"))
png(file.path(outdir,"maps40.png"),width=1900,height=1900,res=170)
par(mfrow=c(2,2),mar=c(.5,.3,2.4,.3),family="sans")
for(j in seq_along(methods)) {
  saved <- snapshots[[paste(40,methods[j],1,sep="_")]]; g <- saved$grid; x <- saved$selection
  row <- d[d$side==40 & d$method==methods[j] & d$rep==1,]
  plot(NA,xlim=c(.4,40.6),ylim=c(.4,40.6),asp=1,xlab="",ylab="",axes=FALSE,
    main=sprintf("%s | coste %.2f",labels[j],row$objective),cex.main=1)
  rect(g$xy$col-.47,g$xy$row-.47,g$xy$col+.47,g$xy$row+.47,
    col=ifelse(x>.5,colors[j],"#E6ECEF"),border=NA)
  points(g$xy$col[g$terminals],g$xy$row[g$terminals],pch=21,bg="#F5CD6B",col="#182C39",cex=.8)
  points(g$xy$col[g$root],g$xy$row[g$root],pch=8,cex=1.2)
}
dev.off()

tiny <- readRDS(file.path(outdir,"tiny-counterexample.rds")); g <- tiny$grid
png(file.path(outdir,"prioritizr-counterexample.png"),width=1550,height=850,res=170)
par(mfrow=c(1,2),mar=c(1,.5,3,.5),family="sans")
for(j in 1:2) {
  x <- if(j==1) tiny$true_selection else tiny$prioritizr_selection
  plot(NA,xlim=c(.4,3.6),ylim=c(.4,3.6),asp=1,xlab="",ylab="",axes=FALSE,
    main=paste0(if(j==1) "Optimo por enumeracion" else "prioritizr: contiguidad dura",
      "\nCoste ",sum(g$cost*x)),cex.main=1.05)
  rect(g$xy$col-.47,g$xy$row-.47,g$xy$col+.47,g$xy$row+.47,
    col=ifelse(x>.5,if(j==1) "#27816E" else "#9167A6","#E6ECEF"),border=NA)
  text(g$xy$col,g$xy$row,g$cost,col=ifelse(x>.5,"white","#182C39"),cex=1.2)
  points(g$xy$col[g$terminals],g$xy$row[g$terminals]+.24,pch=8,col="#182C39",cex=1.2)
}
dev.off()
print(summary[,c("side","terminals","method","objective","native_gap","solver_seconds","optimal")])
