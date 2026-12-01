# Static, exportable figures from the measured comparisons.
library(sf)
outdir <- "experiments/gurobi-rcpp/real-results"
d <- read.csv(file.path(outdir,"comparison.csv"))
real <- d[grepl("^Meseta",d$case),]
stopifnot(nrow(real)==3)
ink <- "#182C39"; muted <- "#607583"; blue <- "#2378A8"; orange <- "#E28C37"
png(file.path(outdir,"comparison.png"),width=2100,height=1250,res=170)
layout(matrix(c(1,1,2,3),2,2,byrow=TRUE),heights=c(.68,1))
par(mar=c(0,0,0,0),family="sans")
plot.new(); plot.window(c(0,1),c(0,1))
text(.035,.85,"Gurobi: R frente a Rcpp",adj=0,cex=2.1,font=2,col=ink)
text(.035,.64,"Modelos construidos y resueltos por multiscape 1.4.4 | Sin callbacks",adj=0,cex=1.05,col=muted)
text(.035,.34,paste(nrow(d),"/",nrow(d),"estados coincidentes"),adj=0,cex=1.3,font=2,col=blue)
text(.54,.34,sprintf("Max. diferencia relativa: %.2g",max(d$relative_delta,na.rm=TRUE)),adj=0,cex=1.3,font=2,col=blue)
text(.035,.13,paste("Meseta completa: 11.109 unidades | 155 features | 4 acciones"),adj=0,cex=1,col=muted)
par(mar=c(4.3,5,3,1),col.axis=muted,col.lab=ink)
y <- seq_len(nrow(real))
plot(real$objective_R,y,type="n",ylim=c(.5,3.5),yaxt="n",ylab="",xlab="Coste optimo",main="Meseta Iberica: tres niveles de targets",col.main=ink,cex.main=1.05,
     xlim=range(real$objective_R,na.rm=TRUE)*c(.85,1.15),bty="n")
abline(h=y,col="#E6ECEF")
axis(2,at=y,labels=c("0,5 x","1,0 x","1,5 x"),las=1,tick=FALSE)
points(real$objective_R,y,pch=21,bg=blue,col=blue,cex=2.4)
points(real$objective_Rcpp,y,pch=4,col=orange,cex=1.4,lwd=2)
text(real$objective_R,y+.2,format(real$objective_R,big.mark=".",decimal.mark=",",scientific=FALSE),col=ink,cex=.9)
infeasible <- which(real$status_R=="INFEASIBLE")
if(length(infeasible)) text(mean(range(real$objective_R,na.rm=TRUE)),infeasible,
  "INFACTIBLE en ambas vias",col=muted,font=2,cex=.9)
legend("bottomright",c("R: gurobi::gurobi()","Rcpp: API C"),pch=c(21,4),pt.bg=blue,col=c(blue,orange),bty="n",cex=.85)
par(mar=c(4.3,5,3,2))
feasible <- d[d$status_R=="OPTIMAL",]
diffs <- vapply(split(feasible$action_differences,feasible$case),max,numeric(1))
plot(seq_along(diffs),diffs,type="n",xaxt="n",ylim=c(0,max(1,diffs)*1.25),
     xlab="",ylab="Decisiones de accion distintas (max.)",main="Coincidencia de decisiones",col.main=ink,cex.main=1.05,bty="n")
abline(h=0,col="#CAD5DC")
points(seq_along(diffs),diffs,pch=19,col=blue,cex=1.4)
text(seq_along(diffs),diffs+.08*max(1,diffs),diffs,col=ink)
labels <- c(Meseta_target_0.5="M 0,5",Meseta_target_1="M 1,0",Meseta_target_1.5="M 1,5",
  Sim64_cost="S coste",Sim64_epsilon="S epsilon",Sim64_weighted="S pesos")
axis(1,at=seq_along(diffs),labels=labels[names(diffs)],cex.axis=.75)
mtext("M: Meseta | S: ejemplo espacial simulado de 64 unidades",side=1,line=2.5,cex=.65,col=muted)
dev.off()

map <- readRDS(file.path(outdir,"Meseta_target_1-map.rds"))
pu <- map$pu; dec <- map$decisions
stopifnot(all(c("pu","action","R","Rcpp") %in% names(dec)))
action_names <- as.character(map$actions$id)
code <- function(values) {
  sel <- which(values>.5)
  stopifnot(!anyDuplicated(dec$pu[sel]))
  out <- integer(nrow(pu)); idx <- match(dec$pu[sel],pu$id)
  stopifnot(!anyNA(idx))
  out[idx] <- match(as.character(dec$action[sel]),action_names)
  out
}
ra <- code(dec$R); ca <- code(dec$Rcpp)
colors <- c("#E3E9EC","#27816E","#D9A441","#577CB7","#A76B9C")
png(file.path(outdir,"meseta-maps.png"),width=2400,height=1150,res=180)
layout(matrix(c(1,1,1,2,3,4,5,5,5),3,3,byrow=TRUE),heights=c(.32,1,.25))
par(mar=c(0,0,0,0),family="sans")
plot.new(); text(.02,.7,"Meseta Iberica: mismo modelo, dos interfaces",adj=0,font=2,cex=1.7,col=ink)
text(.02,.25,"Targets originales | Coste minimo | 11.109 unidades de planificacion",adj=0,cex=1,col=muted)
par(mar=c(.5,.2,2,.2))
plot(st_geometry(pu),col=colors[ra+1],border=NA,main="R: gurobi::gurobi()",cex.main=1.05)
plot(st_geometry(pu),col=colors[ca+1],border=NA,main="Rcpp: API C de Gurobi",cex.main=1.05)
different <- ra!=ca
plot(st_geometry(pu),col=ifelse(different,orange,"#E3E9EC"),border=NA,
     main=sprintf("Diferencias: %s / 11.109 unidades",sum(different)),cex.main=1.05)
par(mar=c(0,0,0,0)); plot.new()
legend("center",legend=c("Sin accion",action_names),fill=colors,border=NA,bty="n",horiz=TRUE,cex=.9)
dev.off()
cat("Figures saved in",outdir,"\n")
