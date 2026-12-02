# Analysis uses only completed checkpoints and verifies them before plotting.
out <- "experiments/gurobi-rcpp/overnight-results"
source("experiments/gurobi-rcpp/overnight-oracle.R")
oracles <- read.csv(file.path(out,"exact-oracles.csv"))
fig <- file.path(out,"figures");dir.create(fig,showWarnings=FALSE)
phases <- c("pilot","screen","extra","fixed","long","extended")
files <- file.path(out,paste0(phases,".csv"));files <- files[file.exists(files)]
parts <- lapply(files,read.csv);columns <- unique(unlist(lapply(parts,names)))
parts <- lapply(parts,function(z) {for(n in setdiff(columns,names(z))) z[[n]] <- NA;z[,columns]})
d <- do.call(rbind,parts);stopifnot(nrow(d)>0,!anyDuplicated(d$id))
for(n in c("repair_seconds","repair_proposals","recorded_candidates_dropped")) if(!n %in% names(d)) d[[n]] <- 0 else d[[n]][is.na(d[[n]])] <- 0
stopifnot(all(d$bound<=d$objective+1e-5),all(d$objective<=d$start_cost+1e-5),all(d$total_seconds>=d$wall_seconds),
  all(d$fractional_seconds+d$lazy_seconds+d$repair_seconds<=d$wall_seconds+1))
d$exact_optimum <- oracles$optimum[match(d$case,oracles$case)]
stopifnot(all(d$objective>=d$exact_optimum-1e-5))
d$certificate_valid <- d$bound<=d$exact_optimum+1e-5
write.csv(d[!d$certificate_valid,],file.path(out,"invalid-certificates.csv"),row.names=FALSE)
d$reported_status <- d$status;d$reported_bound <- d$bound;d$reported_gap <- d$gap
d$status[!d$certificate_valid] <- "INVALID_CERTIFICATE"
d$bound[!d$certificate_valid] <- NA_real_;d$gap[!d$certificate_valid] <- NA_real_
d$true_excess_percent <- 100*(d$objective/d$exact_optimum-1)
main <- d[!d$phase %in% c("pilot","fixed"),]; if(!nrow(main)) main <- d
thresholds <- list()
for(id in main$id) {
  r <- readRDS(file.path(out,"runs",paste0(id,".rds")))
  g <- readRDS(file.path(out,paste0(r$row$case,"-input.rds")))$grid
  x <- r$selection
  stopifnot(all(abs(x-round(x))<1e-6),all(x[g$terminals]>.5),abs(sum(g$cost*x)-r$row$objective)<1e-5)
  graph <- igraph::graph_from_adjacency_matrix(g$adjacency[x>.5,x>.5,drop=FALSE],mode="undirected")
  stopifnot(igraph::components(graph)$no==1)
  p <- r$solution$progress
  p <- rbind(p,data.frame(seconds=r$row$solver_seconds,objective=r$row$objective,bound=r$row$bound,nodes=r$row$nodes))
  p <- p[is.finite(p$objective) & is.finite(p$bound) & abs(p$objective)<1e50 & p$objective>0 &
    p$bound<=oracles$optimum[match(r$row$case,oracles$case)]+1e-5,,drop=FALSE]
  gap <- pmax(0,(p$objective-p$bound)/abs(p$objective))
  first <- function(target) if(any(gap<=target)) min(p$seconds[gap<=target]) else NA_real_
  thresholds[[length(thresholds)+1L]] <- data.frame(id=id,case=r$row$case,phase=r$row$phase,method=r$row$method,
    limit=r$row$limit,time_to_5_percent=first(.05),time_to_1_percent=first(.01))
}
write.csv(do.call(rbind,thresholds),file.path(out,"time-to-gap.csv"),row.names=FALSE)
best <- aggregate(main[,c("objective","bound")],list(case=main$case),function(x)c(min=min(x,na.rm=TRUE),max=max(x,na.rm=TRUE)))
cert <- data.frame(case=best$case,best_cost=best$objective[,"min"],best_bound=best$bound[,"max"])
cert$certified_gap <- (cert$best_cost-cert$best_bound)/abs(cert$best_cost)
if(file.exists(file.path(out,"heuristic-sweep.csv"))) {
  sweeps <- read.csv(file.path(out,"heuristic-sweep.csv"))
  for(i in seq_len(nrow(sweeps))) {
    z <- readRDS(file.path(out,paste0(sweeps$case[i],"-sweep-",sweeps$budget[i],".rds")))
    g <- z$grid;x <- z$selection
    stopifnot(all(x[g$terminals]>.5),abs(sum(g$cost*x)-sweeps$cost[i])<1e-5,
      igraph::components(igraph::graph_from_adjacency_matrix(g$adjacency[x>.5,x>.5],mode="undirected"))$no==1)
    k <- match(sweeps$case[i],cert$case);cert$best_cost[k] <- min(cert$best_cost[k],sweeps$cost[i])
  }
  cert$certified_gap <- (cert$best_cost-cert$best_bound)/abs(cert$best_cost)
}
stopifnot(all(cert$certified_gap>=-1e-6))
cert$exact_optimum <- oracles$optimum[match(cert$case,oracles$case)]
cert$true_excess_percent <- 100*(cert$best_cost/cert$exact_optimum-1)
write.csv(cert,file.path(out,"certificates.csv"),row.names=FALSE)
main$best_cost <- cert$best_cost[match(main$case,cert$case)]
main$excess_best_percent <- 100*(main$objective/main$best_cost-1)
write.csv(main,file.path(out,"all-results.csv"),row.names=FALSE)
labels <- c(static_old="Estatico + arranque previo",static_h="Estatico + heuristica",dedup_h="Estatico sin capas duplicadas",pre_static="Estatico + preproceso",
  flow_h="Flujo + heuristica",flow_pre="Flujo + preproceso",flow_static="Flujo + estaticos",tight_flow="Flujo reforzado",frac_all="MIPNODE completo",
  frac_reuse="MIPNODE reutilizando red",frac_select="MIPNODE 32 destinos",frac_root="MIPNODE solo raiz")
labels <- c(labels,multi_static="Capas de todos los terminales",multi_frac="Todas las capas + MIPNODE",repair_static="Estatico + reparacion nativa",repair_frac="MIPNODE + reparacion nativa")
labels <- c(labels,multi_flow="Flujo + todas las capas",mandatory_static="Lazy con representante obligatorio")
palette <- c("#9b9b9b","#2a9d8f","#54a98f","#156b57","#647db3","#4d6aa0","#384f8d","#294a85","#d17a22","#a6511f","#ae355e","#6d478b","#668521","#3b6417","#e0983b","#bd5027","#147e94","#507866")
names(palette) <- names(labels)
open <- function(name,w=1600,h=1000) {png(file.path(fig,paste0(name,".png")),width=w,height=h,res=160);par(mar=c(6,5,4,2),bg="white",col.axis="#344054",col.lab="#344054",fg="#344054",family="sans")}
close <- function() dev.off()
inputs <- lapply(unique(main$case),function(id) readRDS(file.path(out,paste0(id,"-input.rds"))))
names(inputs) <- unique(main$case)
heur <- do.call(rbind,lapply(names(inputs),function(id) {
  z <- inputs[[id]];g <- z$grid;old <- z$old_start
  old_valid <- all(old[g$terminals]>.5) && igraph::components(igraph::graph_from_adjacency_matrix(g$adjacency[old>.5,old>.5],mode="undirected"))$no==1
  data.frame(case=id,old=if(old_valid)sum(old*g$cost) else NA,constructive=z$heuristic$constructive_cost,
      heuristic=z$heuristic$cost,seconds=median(main$heuristic_seconds[main$case==id]),forced=length(z$pre$forced),excluded=length(z$pre$excluded),K=z$pre$K)
}))
write.csv(heur,file.path(out,"heuristics.csv"),row.names=FALSE)
open("01-arranques")
v <- t(as.matrix(heur[,c("old","constructive","heuristic")]));bp <- barplot(v,beside=TRUE,col=c("#b9bec8","#77bcb0","#126c5a"),names.arg=heur$case,las=2,
  ylab="Coste de un plan conectado",main="Calidad del arranque antes de optimizar",border=NA)
legend("topleft",c("Arranque previo (si es valido)","Multistart + MST","Con reconexiones locales"),fill=c("#b9bec8","#77bcb0","#126c5a"),bty="n",cex=.85);close()
screen <- main[main$phase=="screen",]
if(nrow(screen)) {
  cases <- unique(screen$case);methods <- names(labels)[names(labels) %in% screen$method]
  mat <- matrix(NA,length(methods),length(cases),dimnames=list(methods,cases))
  for(i in seq_len(nrow(screen))) mat[screen$method[i],screen$case[i]] <- 100*screen$gap[i]
  open("02-gaps-60s",1700,1100);par(mar=c(6,15,4,3))
  image(seq_along(cases),seq_along(methods),t(mat),col=colorRampPalette(c("#e3f2e8","#ffe1a0","#b93838"))(100),zlim=c(0,100*max(main$gap[main$phase %in% c("screen","extra")],na.rm=TRUE)),axes=FALSE,xlab="",ylab="",main="Gap propio tras 60 segundos (%)")
  axis(1,seq_along(cases),cases,las=2);axis(2,seq_along(methods),labels[methods],las=2,cex.axis=.75)
  for(i in seq_along(cases)) for(j in seq_along(methods)) if(is.finite(mat[j,i])) text(i,j,sprintf("%.1f",mat[j,i]),cex=.8)
  close()
  open("03-coste-callbacks",1700,950);par(mfrow=c(1,2),mar=c(12,5,4,1))
  profile_data <- main[main$phase %in% c("screen","extra") & main$method %in% c("pre_static","frac_all","frac_reuse","frac_select","frac_root","multi_static","multi_frac","mandatory_static","repair_static","repair_frac"),]
  profile <- aggregate(cbind(fractional_seconds,lazy_seconds,repair_seconds,solver_seconds)~method,profile_data,median)
  p <- match(names(labels),profile$method);p <- p[!is.na(p)];profile <- profile[p,]
  barplot(t(as.matrix(profile[,c("lazy_seconds","fractional_seconds","repair_seconds")])),names.arg=labels[profile$method],las=2,
    col=c("#7db8a9","#aa4771","#e0983b"),border=NA,ylab="Segundos (mediana)",main="Tiempo dentro de los callbacks",cex.names=.65)
  legend("topleft",c("MIPSOL","MIPNODE","Reparacion"),fill=c("#7db8a9","#aa4771","#e0983b"),bty="n",cex=.8)
  barplot(100*(profile$fractional_seconds+profile$lazy_seconds+profile$repair_seconds)/profile$solver_seconds,names.arg=labels[profile$method],las=2,
    col=palette[profile$method],border=NA,ylab="% del tiempo del solver",main="Carga del separador",cex.names=.65);close()
  write.csv(profile,file.path(out,"callback-profile.csv"),row.names=FALSE)
}
extra <- main[main$phase=="extra",]
if(nrow(extra)) {
  cases <- unique(extra$case);methods <- unique(extra$method)
  mat <- matrix(NA,length(methods),length(cases),dimnames=list(methods,cases))
  for(i in seq_len(nrow(extra))) mat[extra$method[i],extra$case[i]] <- 100*extra$gap[i]
  open("08-mejoras-adicionales",1700,800);par(mar=c(6,15,4,3))
  image(seq_along(cases),seq_along(methods),t(mat),col=colorRampPalette(c("#e3f2e8","#ffe1a0","#b93838"))(100),zlim=c(0,100*max(main$gap[main$phase %in% c("screen","extra")],na.rm=TRUE)),axes=FALSE,xlab="",ylab="",main="Capas desde cada terminal y reparacion nativa: gap a 60 s (%)")
  axis(1,seq_along(cases),cases,las=2);axis(2,seq_along(methods),labels[methods],las=2,cex.axis=.75)
  for(i in seq_along(cases)) for(j in seq_along(methods)) if(is.finite(mat[j,i])) text(i,j,sprintf("%.1f",mat[j,i]))
  close()
}
if(any(main$phase %in% c("long","extended"))) {
  long <- main[main$phase %in% c("long","extended"),]
  open("04-presupuesto",1700,1050);par(mfrow=c(2,3),mar=c(4,4,3,1))
  for(case in unique(long$case)) {
    chosen <- unique(long$method)
    z <- main[main$case==case & main$method %in% chosen,]
    plot(NA,xlim=c(50,max(z$limit)+20),ylim=c(0,max(z$gap,na.rm=TRUE)*105),log="x",xlab="Presupuesto (s)",ylab="Gap propio (%)",main=case)
    for(method in unique(z$method)) {s <- z[z$method==method,];s <- s[order(s$limit),];lines(s$limit,100*s$gap,type="b",col=palette[method],pch=19)}
    grid()
  }
  plot.new();chosen <- unique(long$method);legend("center",labels[chosen],col=palette[chosen],lty=1,pch=19,bty="n",cex=.75);close()
}
for(case in intersect(c("g30a","g40a"),main$case)) {
  chosen <- unique(main$method[main$phase %in% c("long","extended")])
  if(!length(chosen)) chosen <- c("pre_static","tight_flow","frac_select","frac_root")
  z <- main[main$case==case & main$method %in% chosen,]
  z <- z[order(z$limit,decreasing=TRUE),];z <- z[!duplicated(z$method),]
  open(paste0("05-progreso-",case),1700,950);par(mfrow=c(1,2),mar=c(5,5,4,1))
  for(type in c("objective","bound")) {
    yrange <- if(type=="objective") range(c(z$start_cost,z$objective,oracles$optimum[match(case,oracles$case)]),na.rm=TRUE) else range(c(0,z$bound,z$objective),na.rm=TRUE)
    span <- diff(yrange);if(span<1e-8) span <- max(1,abs(yrange[1])*.01)
    yrange <- yrange+c(-.05,.05)*span
    plot(NA,xlim=c(0,max(z$solver_seconds)),ylim=yrange,xlab="Segundos de solver",ylab="Coste",main=if(type=="objective") paste(case,"- mejores soluciones") else paste(case,"- cotas inferiores"))
    for(i in seq_len(nrow(z))) {
      r <- readRDS(file.path(out,"runs",paste0(z$id[i],".rds")));p <- r$solution$progress
      p <- p[is.finite(p[[type]]) & abs(p[[type]])<1e50,,drop=FALSE]
      if(type=="bound") p <- p[p$bound<=oracles$optimum[match(case,oracles$case)]+1e-5,,drop=FALSE]
      times <- c(0,p$seconds,z$solver_seconds[i]);values <- c(if(type=="objective") z$start_cost[i] else 0,p[[type]],z[[type]][i])
      o <- order(times);lines(times[o],values[o],col=palette[z$method[i]],type="s",lwd=2)
    }
    abline(h=oracles$optimum[match(case,oracles$case)],lty=3,col="#555555");grid()
    legend(if(type=="objective") "topright" else "bottomright",labels[z$method],col=palette[z$method],lty=1,bty="n",cex=.7)
  };close()
}
family_cases <- intersect(c("holes20","bottle20","tree20"),names(inputs))
if(length(family_cases)) {
  open("09-mapas-familias",1700,1000);par(mfrow=c(1,3),mar=c(2,2,4,1))
  family_names <- c(holes20="Huecos",bottle20="Cuello de botella",tree20="Arbol")
  for(case in family_cases) {
    g <- inputs[[case]]$grid;z <- main[main$case==case,];z <- z[order(z$objective,-z$bound),]
    selected <- readRDS(file.path(out,"runs",paste0(z$id[1],".rds")))$selection>.5
    plot(g$xy$col,g$xy$row,pch=15,col="#edf0f2",asp=1,xlab="",ylab="",axes=FALSE,cex=.65,
      main=paste0(family_names[case],"\nCoste ",sprintf("%.3f",z$objective[1])))
    e <- g$edges;segments(g$xy$col[e[,1]],g$xy$row[e[,1]],g$xy$col[e[,2]],g$xy$row[e[,2]],col="#cfd5dc",lwd=.6)
    chosen <- e[selected[e[,1]] & selected[e[,2]],,drop=FALSE]
    segments(g$xy$col[chosen[,1]],g$xy$row[chosen[,1]],g$xy$col[chosen[,2]],g$xy$row[chosen[,2]],col="#187b69",lwd=2)
    points(g$xy$col[selected],g$xy$row[selected],pch=15,col="#187b69",cex=.55)
    points(g$xy$col[g$terminals],g$xy$row[g$terminals],pch=21,bg="#efb13b",cex=1.1)
  };close()
}
if("g40a" %in% names(inputs)) {
  input <- inputs$g40a;g <- input$grid;z <- main[main$case=="g40a",]
  z <- z[order(z$limit,decreasing=TRUE),];z <- z[!duplicated(z$method),]
  pick <- function(pattern) {s <- z[grepl(pattern,z$method),];if(!nrow(s)) return(character());s$method[which.min(s$gap)]}
  chosen <- unique(c(pick("flow"),pick("^multi_(static|frac)$"),pick("^repair")))
  z <- z[match(chosen,z$method),];z <- z[!is.na(z$id),]
  oracle <- readRDS(file.path(out,"g40a-oracle.rds"))$result$selection
  plans <- c(list("Arranque previo"=input$old_start,"Nueva heuristica"=input$heuristic$x,"Referencia exacta DP"=oracle),setNames(lapply(z$id,function(id)readRDS(file.path(out,"runs",paste0(id,".rds")))$selection),labels[z$method]))
  open("06-mapas-40",1800,1200);par(mfrow=c(2,3),mar=c(2,2,4,1))
  for(name in names(plans)) {
    x <- plans[[name]];plot(g$xy$col,g$xy$row,pch=15,col=gray(.95-.16*(g$cost-min(g$cost))/diff(range(g$cost))),asp=1,xlab="",ylab="",axes=FALSE,cex=.65,
      main=paste0(name,"\nCoste ",sprintf("%.3f",sum(g$cost*x))))
    points(g$xy$col[x>.5],g$xy$row[x>.5],pch=15,col="#187b69",cex=.7)
    points(g$xy$col[g$terminals],g$xy$row[g$terminals],pch=21,bg="#efb13b",col="#683c00",cex=1.1)
  };close()
}
correct_files <- c(file.path(out,"correctness.csv"),file.path(out,"prior-current","correctness.csv"))
correct_files <- correct_files[file.exists(correct_files)]
correct <- do.call(rbind,lapply(correct_files,read.csv));pr <- correct[grepl("prioritizr",correct$method),]
open("07-permutaciones",1600,800);par(mfrow=c(1,length(unique(pr$method))),mar=c(5,5,4,1))
for(method in unique(pr$method)) {
  z <- pr[pr$method==method,];vals <- z$objective;vals[!is.finite(vals)] <- 115
  barplot(vals,names.arg=z$case,col=ifelse(!is.finite(z$objective),"#d9dce2",ifelse(z$pass,"#27836b","#ac4b52")),border=NA,
    ylim=c(0,125),ylab="Coste / inviable en gris",xlab="Permutacion de las mismas unidades",main=method,cex.names=.55)
  abline(h=6,col="#156b57",lty=2,lwd=2)
};close()
status <- aggregate(id~phase+status,d,length);write.csv(status,file.path(out,"status-counts.csv"),row.names=FALSE)
native <- correct[!grepl("prioritizr",correct$method),];stopifnot(all(native$pass))
extra_checks <- if(file.exists(file.path(out,"extra-correctness.csv"))) nrow(read.csv(file.path(out,"extra-correctness.csv"))) else 0L
metrics <- list(completed_runs=nrow(main),pilot_runs=sum(d$phase=="pilot"),native_checks=nrow(native),
  extra_native_checks=extra_checks,fixed_runs=sum(d$phase=="fixed"),
  oracle_checks=30L,oracle_seconds=sum(oracles$oracle_seconds),
  prior_summary=lapply(split(pr,pr$method),function(z)list(tested=nrow(z),correct=sum(z$pass),infeasible=sum(!is.finite(z$objective)),wrong_finite=sum(is.finite(z$objective)&!z$pass))),
  invalid_certificates=sum(!main$certificate_valid),
  optimal=sum(main$status=="OPTIMAL"),within_1_percent=sum(main$gap<=.01,na.rm=TRUE),within_5_percent=sum(main$gap<=.05,na.rm=TRUE),
  solver_hours=sum(main$solver_seconds)/3600,wall_hours=sum(main$total_seconds)/3600,
  heuristic_median_seconds=median(heur$seconds),heuristic_grid_reduction=100*median(1-heur$heuristic[grepl("^g",heur$case)]/heur$old[grepl("^g",heur$case)]),
  certificates=cert,phases=status)
jsonlite::write_json(metrics,file.path(out,"metrics.json"),pretty=TRUE,auto_unbox=TRUE,na="null")
writeLines(c("PASS feasibility independently revalidated for all checkpoints: connectivity, mandatory terminals, integrality and objective.",
  paste("INVALIDATED certificates above exact DP optimum:",sum(!main$certificate_valid)),
  "Remaining reported bounds are consistent with the independently known exact optimum; invalid final bounds/gaps are excluded.",
  paste("Completed benchmark jobs",nrow(main),"pilot",sum(d$phase=="pilot")),paste("Native correctness rows",nrow(native)),
  "Pilot timings excluded from all-results.csv and substantive performance summaries."),file.path(out,"verification.txt"))
cat("ANALYSIS COMPLETE",nrow(main),"benchmark jobs\n")
