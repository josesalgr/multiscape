# Replay actual multiscape models with the same parameters in three interfaces.
# Run real-models.R first if the local captures directory is missing.
library(Matrix)
source("experiments/gurobi-rcpp/load-bridge.R")
root <- "experiments/gurobi-rcpp"
outdir <- file.path(root,"callback-results")
dir.create(outdir,showWarnings=FALSE)
previous <- read.csv(file.path(root,"real-results/comparison.csv"))
files <- list.files(file.path(root,"real-results/captures"),"[.]rds$",full.names=TRUE)
stopifnot(length(files)==nrow(previous),length(files)==10)
traces <- list(); rows <- list()
check_solution <- function(m,s) {
  stopifnot(length(s$x)==length(m$obj),all(is.finite(s$x)))
  residual <- as.numeric(m$A %*% s$x)-m$rhs
  le <- m$sense %in% c("<","<="); ge <- m$sense %in% c(">",">=")
  eq <- m$sense %in% c("=","==")
  integer <- m$vtype %in% c("B","I")
  violation <- max(c(0,residual[le],-residual[ge],abs(residual[eq]),
    m$lb-s$x,s$x-m$ub,abs(s$x[integer]-round(s$x[integer]))))
  stopifnot(violation<=1e-6,
    abs(sum(m$obj*s$x)+(m$objcon %||% 0)-s$objval)<=1e-8*max(1,abs(s$objval)))
  violation
}
for (i in seq_along(files)) {
  capture <- readRDS(files[i]); m <- capture$model; params <- capture$params
  r <- gurobi::gurobi(m,params)
  plain <- solve_gurobi_rcpp(m,params)
  logged <- solve_gurobi_rcpp(m,params,record_mipsol=TRUE)
  stopifnot(identical(r$status,plain$status),identical(r$status,logged$status),
    identical(r$status,previous$status_R[i]),is.null(plain$mipsol_events))
  events <- logged$mipsol_events
  stopifnot(logged$mipsol_dropped==0,logged$mipsol_seen==nrow(events),
    all(diff(events$seconds)>=0),all(events$seconds>=0))
  events$id <- rep(i,nrow(events)); events$case <- rep(previous$case[i],nrow(events))
  traces[[i]] <- events
  delta <- differences <- violation <- NA_real_
  if(r$status=="OPTIMAL") {
    stopifnot(nrow(events)>0)
    violation <- max(vapply(list(r,plain,logged),function(s) check_solution(m,s),numeric(1)))
    delta <- max(abs(c(plain$objval,logged$objval)-r$objval))
    stopifnot(delta<=1e-8*max(1,abs(r$objval)),
      all(abs(events$objective-events$objective_from_x)<=1e-8*pmax(1,abs(events$objective))))
    differences <- sum(abs(plain$x-logged$x)>1e-6)
  } else {
    stopifnot(r$status=="INFEASIBLE",is.null(r$x),is.null(plain$x),is.null(logged$x),nrow(events)==0)
  }
  rows[[i]] <- data.frame(id=i,case=previous$case[i],warm_start=!is.null(m$start),
    status=r$status,objective_R=r$objval %||% NA_real_,objective_plain=plain$objval %||% NA_real_,
    objective_callback=logged$objval %||% NA_real_,max_objective_delta=delta,
    changed_variables=differences,max_violation=violation,mipsol_events=nrow(events),
    runtime_R=r$runtime,runtime_plain=plain$runtime,runtime_callback=logged$runtime)
  cat(i,previous$case[i],r$status,"events:",nrow(events),"delta:",delta,
    "changed variables:",differences,"\n")
}
results <- do.call(rbind,rows)
events <- do.call(rbind,traces)
write.csv(results,file.path(outdir,"comparison.csv"),row.names=FALSE)
write.csv(events,file.path(outdir,"mipsol-events.csv"),row.names=FALSE)

# LP: a registered MIPSOL callback must remain empty without integer search.
lp <- list(A=as(as(Matrix(matrix(c(1,1),1),sparse=TRUE),"generalMatrix"),"CsparseMatrix"),
  obj=c(1,2),rhs=1,sense=">=",lb=c(0,0),ub=c(Inf,Inf),vtype=c("C","C"),modelsense="min")
test_params <- list(OutputFlag=0,Threads=1,Seed=1,MIPGap=0)
sol <- solve_gurobi_rcpp(lp,test_params,TRUE)
stopifnot(sol$status=="OPTIMAL",sol$objval==1,nrow(sol$mipsol_events)==0)
# Maximization and objective constant: validate callback objective from its vector.
mip <- lp; mip$vtype <- c("B","B"); mip$ub <- c(1,1)
mip$modelsense <- "max"; mip$objcon <- 7
sol <- solve_gurobi_rcpp(mip,test_params,TRUE)
stopifnot(sol$status=="OPTIMAL",sol$objval==10,nrow(sol$mipsol_events)>0,
  all(abs(sol$mipsol_events$objective-sol$mipsol_events$objective_from_x)<1e-8))
# Two-thread solve plus repeated registration: state belongs to this solve only.
test_params$Threads <- 2
for (k in 1:2) {
  sol <- solve_gurobi_rcpp(mip,test_params,TRUE)
  stopifnot(sol$objval==10,sol$mipsol_seen==nrow(sol$mipsol_events),sol$mipsol_dropped==0)
}
writeLines(c("PASS: 10 captured multiscape models, LP, maximization/offset, two threads, repeated solves.",
  paste("Total MIPSOL events:",nrow(events)),
  trimws(capture.output(sessionInfo()),which="right")),file.path(outdir,"session.txt"))
cat("PASS: callback tests;",nrow(events),"MIPSOL events from actual multiscape models\n")

png(file.path(outdir,"mipsol-progress.png"),width=2000,height=1250,res=170)
par(mfrow=c(2,2),mar=c(4.3,4.7,3,1),family="sans")
for (id in c(1,4,8,9)) {
  e <- events[events$id==id,]
  # MIPSOL candidates need not improve; plot the best observed value explicitly.
  incumbent <- cummin(e$objective)
  bounds <- e$bound; bounds[abs(bounds)>=1e90] <- NA_real_
  yr <- range(c(incumbent,bounds),finite=TRUE)
  plot(e$seconds,incumbent,type="s",lwd=2,col="#2378A8",ylim=yr,
    xlab="Tiempo de optimizacion (s)",ylab="Objetivo (unidades del modelo)",
    main=paste0(results$case[id]," | ",nrow(e)," eventos"),cex.main=.95,bty="n")
  points(e$seconds,incumbent,pch=19,col="#2378A8",cex=.65)
  lines(e$seconds,bounds,type="s",lwd=1.5,lty=2,col="#D18435")
  abline(h=results$objective_R[id],lty=3,col="#607583")
  legend("topright",c("Mejor candidato MIPSOL","Cota en MIPSOL","Optimo final (R)"),
    col=c("#2378A8","#D18435","#607583"),lty=c(1,2,3),bty="n",cex=.65)
}
dev.off()
