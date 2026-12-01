outdir <- "experiments/gurobi-rcpp/strengthened-results"
summary <- read.csv(file.path(outdir,"summary.csv"))
methods <- c("lazy","static","fractional","both","flow","prioritizr")
labels <- c("Lazy basico","Lazy + refuerzo inicial","Lazy + MIPNODE","Lazy + ambos","Flujo","prioritizr")
colors <- c("#9A6E5B","#2378A8","#9167A6","#27816E","#D18435","#566C7C")
png(file.path(outdir,"comparison.png"),width=2100,height=1250,res=170)
layout(matrix(c(1,1,2,3),2,2,byrow=TRUE),heights=c(.35,1))
par(mar=c(0,0,0,0),family="sans")
plot.new(); text(.03,.78,"Conectividad estricta: que mejora el rendimiento",adj=0,font=2,cex=1.8,col="#182C39")
text(.03,.43,"Mismos optimos en las seis variantes | Gurobi, 1 hilo, gap 0 | Medianas de 5 repeticiones",adj=0,cex=1.02,col="#607583")
text(.03,.12,"Refuerzo inicial: adyacencia y separadores por distancia a la raiz | MIPNODE: cortes minimos de vertices",adj=0,cex=.9,col="#607583")
par(mar=c(4.5,5,3,1))
plot(NA,xlim=range(summary$units),ylim=c(.7,max(summary$solver_seconds)*1300),log="y",
  xlab="Unidades de planificacion",ylab="Tiempo del solver (ms, escala log)",
  main="Tiempo de optimizacion",bty="n",cex.main=1.1)
for(j in seq_along(methods)) {
  d <- summary[summary$method==methods[j],]; d <- d[order(d$units),]
  lines(d$units,pmax(.8,d$solver_seconds*1000),type="b",col=colors[j],pch=14+j,lwd=2,
    lty=if(j==4) 2 else 1)
}
legend("topleft",legend=labels,col=colors,pch=15:20,lty=c(1,1,1,2,1,1),bty="n",cex=.75)
par(mar=c(5.5,4.7,3,1))
d <- summary[summary$side==15 & summary$method %in% methods[1:4],]
d <- d[match(methods[1:4],d$method),]
values <- rbind(d$lazy_cuts,d$fractional_cuts)
bars <- barplot(values,names.arg=c("Basico","Refuerzo","MIPNODE","Ambos"),
  col=c("#2378A8","#D18435"),border=NA,ylim=c(0,max(colSums(values))*1.18),
  main="Cortes agregados: 15 x 15",ylab="Cortes enviados desde callbacks",cex.main=1.1)
text(bars,colSums(values)+25,colSums(values),cex=.9)
legend("topright",c("Lazy en MIPSOL","Fraccionarios en MIPNODE"),fill=c("#2378A8","#D18435"),border=NA,bty="n",cex=.75)
mtext("La variante con ambos no necesita cortes MIPNODE en estas instancias",side=1,line=3.5,cex=.66,col="#607583")
dev.off()
