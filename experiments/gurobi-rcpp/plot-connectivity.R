outdir <- "experiments/gurobi-rcpp/connectivity-results"
saved <- readRDS(file.path(outdir,"maps.rds")); g <- saved$grid
d <- read.csv(file.path(outdir,"timings.csv"))
ink <- "#182C39"; muted <- "#607583"
png(file.path(outdir,"connectivity-maps.png"),width=2100,height=1500,res=170)
layout(matrix(c(1,1,2,3,4,5,6,6),4,2,byrow=TRUE),heights=c(.25,1,1,.22))
par(mar=c(0,0,0,0),family="sans")
plot.new(); text(.03,.7,"Conectividad estricta: tres formulaciones, el mismo optimo",adj=0,font=2,cex=1.5,col=ink)
text(.03,.2,"Cuadricula 7 x 7 | Vecindad por lados | Dos features obligatorias | Misma raiz seleccionada",adj=0,cex=.95,col=muted)
labels <- c(unconnected="Sin conectividad",lazy="MIPSOL + lazy constraints",flow="Flujo de una mercancia",prioritizr="prioritizr: contiguidad dura")
for(method in names(labels)) {
  x <- saved$maps[[method]]
  par(mar=c(.5,.3,2.1,.3))
  plot(NA,xlim=c(.35,7.65),ylim=c(.35,7.65),asp=1,xlab="",ylab="",axes=FALSE,
    main=paste0(labels[method]," | coste ",formatC(sum(g$cost*x),format="f",digits=3,decimal.mark=",")),cex.main=1.05,col.main=ink)
  rect(g$xy$col-.47,g$xy$row-.47,g$xy$col+.47,g$xy$row+.47,
    col=ifelse(x>.5,"#27816E","#E6ECEF"),border=NA)
  points(g$xy$col[c(g$root,g$terminal)],g$xy$row[c(g$root,g$terminal)],pch=c(8,21),
    bg="#F5CD6B",col=ink,cex=c(1.7,1.3),lwd=1.8)
  text(g$xy$col,g$xy$row-.22,format(g$cost,nsmall=2,digits=3),cex=.5,col=ifelse(x>.5,"white",muted))
}
par(mar=c(0,0,0,0));plot.new()
legend("center",c("Seleccionada","No seleccionada","Raiz / feature izquierda","Feature derecha"),
  pch=c(15,15,8,21),col=c("#27816E","#E6ECEF",ink,ink),pt.bg="#F5CD6B",bty="n",horiz=TRUE,cex=.85)
dev.off()

connected <- d[d$method!="unconnected",]
methods <- c("lazy","flow","prioritizr"); colors <- c("#2378A8","#D18435","#27816E")
png(file.path(outdir,"connectivity-timings.png"),width=1900,height=1050,res=170)
par(mfrow=c(1,2),mar=c(5,5,4,1),family="sans")
yr <- range(connected$solver_seconds*1000); yr[1] <- 0
plot(NA,xlim=range(connected$units),ylim=yr*1.1,xlab="Unidades de planificacion",
  ylab="Tiempo del solver (ms)",main="Gurobi: mediana y rango de 5 repeticiones",cex.main=.9,bty="n")
for(j in seq_along(methods)) {
  dd <- connected[connected$method==methods[j],]
  for(side in unique(dd$side)) {
    v <- dd$solver_seconds[dd$side==side]*1000; n <- side^2
    segments(n,min(v),n,max(v),col=colors[j])
  }
  med <- aggregate(solver_seconds~units,dd,median)
  lines(med$units,med$solver_seconds*1000,type="b",pch=j+14,col=colors[j],lwd=2)
}
legend("topleft",c("Lazy MIPSOL","Flujo","prioritizr"),col=colors,pch=15:17,lty=1,bty="n",cex=.85)
summary <- read.csv(file.path(outdir,"summary.csv"))
dd <- summary[summary$side==15 & summary$method!="unconnected",]
dd <- dd[match(methods,dd$method),]
barplot(dd$variables,names.arg=c("Lazy","Flujo","prioritizr"),col=colors,border=NA,
  ylab="Variables al iniciar la optimizacion",main="Tamano del modelo: cuadricula 15 x 15",cex.main=.9)
mtext("Mismo Gurobi, 1 hilo, gap 0; tres instancias estructuradas, sin buffers",side=1,outer=TRUE,line=-1,cex=.75,col=muted)
dev.off()
