source("experiments/gurobi-rcpp/prioritizr-comparison/functions.R")
d <- read.csv(file.path(pr_out,"runs.csv"));a <- read.csv(file.path(pr_out,"fixed-plan-audit.csv"))
replacements <- read.csv(file.path(pr_out,"exact-replacement-audit.csv"))
saved <- readRDS(file.path(pr_out,"models.local.rds"));runs <- readRDS(file.path(pr_out,"runs.local.rds"))
stopifnot(nrow(d)==230,nrow(a)==1184,nrow(replacements)==888,all(replacements$pass))
exact <- d$method!="prioritizr_native"
stopifnot(all(d$plan_valid[exact]),all(d$residual[exact]<1e-6),
 all(d$bound[exact]<=d$reference_cost[exact]+1e-6))
for(i in which(d$plan_valid)) stopifnot(runs[[i]]$validation$valid)
summary <- do.call(rbind,lapply(split(d,interaction(d$case,d$method,drop=TRUE)),function(r) {
 totals <- tapply(r$wall_seconds,r$seed,sum)
 data.frame(case=r$case[1],method=r$method[1],runs=nrow(r),valid_plans=sum(r$plan_valid),
  same_optimum=sum(r$classification=="same_optimum"),
  higher_restricted_optimum=sum(r$classification=="higher_restricted_optimum"),
  false_infeasible=sum(r$classification=="false_infeasible_for_intended_problem"),
  unresolved=sum(r$classification=="unresolved"),median_total_seconds=median(totals),
  median_solver_seconds=median(r$solver_seconds),overshoots=sum(r$overshoot),
  variables=r$variables[1],constraints=r$constraints[1])
}))
write.csv(summary,file.path(pr_out,"summary.csv"),row.names=FALSE)
audit <- aggregate(admitted~permutation,a,sum);audit$true_feasible <- 296;audit$rejected <- 296-audit$admitted
write.csv(audit,file.path(pr_out,"audit-summary.csv"),row.names=FALSE)
methods <- c("multiscape_flow","multiscape_callbacks","prioritizr_flow","prioritizr_callbacks")
labels <- c(multiscape_flow="Multiscape / flow",multiscape_callbacks="Multiscape / callbacks",
 prioritizr_flow="Prioritizr / flow*",prioritizr_callbacks="Prioritizr / callbacks*",prioritizr_native="Prioritizr native")
cols <- c(multiscape_flow="#2563a6",multiscape_callbacks="#0f766e",prioritizr_flow="#7b61a8",prioritizr_callbacks="#dc7b22",prioritizr_native="#b42318")
metrics <- list(prioritizr_version=as.character(packageVersion("prioritizr")),
 commit="e128ed9f0019abfac9187a65116a06870fd11f89",gurobi=paste(gurobi_native_version(),collapse="."),
 total_runs=nrow(d),exact_replacement_runs=sum(exact),exact_same_optimum=sum(d$classification[exact]=="same_optimum"),
 native_runs=sum(!exact),native_same_optimum=sum(d$classification[!exact]=="same_optimum"),
 native_higher=sum(d$classification[!exact]=="higher_restricted_optimum"),
 native_false_infeasible=sum(d$classification[!exact]=="false_infeasible_for_intended_problem"),
 overshoots=sum(d$overshoot),max_exact_cost_delta=max(abs(d$cost[exact]-d$reference_cost[exact])),
 original_order_admitted=audit$admitted[audit$permutation=="identity"],
 true_feasible_tiny=296,fixed_native_checks=nrow(a),fixed_exact_checks=nrow(replacements))
jsonlite::write_json(metrics,file.path(pr_out,"metrics.json"),pretty=TRUE,auto_unbox=TRUE)
fig <- file.path(pr_out,"figures");dir.create(fig,showWarnings=FALSE)
png(file.path(fig,"timings.png"),width=1650,height=620,res=140)
par(mfrow=c(1,3),family="sans",mar=c(4.3,4.2,3.8,1),mgp=c(2.7,.7,0))
for(case in c("sim64_t30","sim64_t70","meseta100")) {
 r <- summary[summary$case==case,];v <- r$median_total_seconds[match(methods,r$method)]
 bp <- barplot(v,names.arg=c("M / flow","M / CB","P / flow*","P / CB*"),col=cols[methods],
  main=case,ylab="Median total seconds / epsilon sweep",ylim=c(0,max(v)*1.25),cex.names=.85)
 text(bp,v,labels=sprintf("%.2f",v),pos=3,cex=.95)
}
dev.off()
png(file.path(fig,"admissibility.png"),width=1300,height=620,res=140)
par(mfrow=c(1,2),family="sans",mar=c(5.2,4.3,3.8,1),mgp=c(2.7,.7,0))
v <- rbind(audit$admitted,audit$rejected);colnames(v) <- c("Original","Mixed PUs","Reverse actions","Reverse PUs")[match(audit$permutation,c("identity","mixed_units","reverse_actions","reverse_units"))]
bp <- barplot(v,col=c("#0f766e","#e4a397"),ylab="Connected feasible assignments",main="Same 296 plans; native formulation")
text(bp,v[1,]/2,labels=v[1,],col="white");legend("topright",legend=c("Admitted","Rejected"),fill=c("#0f766e","#e4a397"),bty="n",cex=.9)
cl <- table(factor(d$classification[!exact],levels=c("same_optimum","higher_restricted_optimum","false_infeasible_for_intended_problem","unresolved")))
bp <- barplot(as.numeric(cl),names.arg=c("Same cost","Higher cost","Infeasible","Unresolved"),col=c("#0f766e","#dc7b22","#b42318","#999999"),
 ylim=c(0,max(cl)*1.2),ylab="Solves",main="Native prioritizr: matched epsilon tasks",cex.names=.8)
text(bp,as.numeric(cl),labels=cl,pos=3)
dev.off()
png(file.path(fig,"frontiers.png"),width=1650,height=620,res=140)
par(mfrow=c(1,3),family="sans",mar=c(4.5,4.4,3.7,1),mgp=c(2.7,.7,0))
for(case in c("sim64_t30","sim64_t70","meseta100")) {
 r <- d[d$case==case&d$plan_valid,]
 plot(NA,xlim=range(r$cost),ylim=range(r$carbon),xlab="Cost",ylab="Carbon credits",main=case);grid(col="#e5e7eb")
 for(method in c("prioritizr_flow","prioritizr_callbacks","prioritizr_native")) {
  rr <- r[r$method==method&r$seed==1,];rr <- rr[order(rr$cost),]
  points(rr$cost,rr$carbon,col=cols[method],pch=c(1,2,4)[match(method,c("prioritizr_flow","prioritizr_callbacks","prioritizr_native"))],cex=1.1)
  lines(rr$cost,rr$carbon,col=cols[method],lty=match(method,c("prioritizr_flow","prioritizr_callbacks","prioritizr_native")))
 }
 legend("bottomright",legend=c("Exact flow*","Exact callbacks*","Native contiguity"),col=cols[c("prioritizr_flow","prioritizr_callbacks","prioritizr_native")],pch=c(1,2,4),bty="n",cex=.85)
}
dev.off()
draw <- function(z,assignment,title,subtitle=NULL,indices=NULL) {
 xy <- z$g$xy;plot(NA,xlim=c(.5,max(xy$col)+.5),ylim=c(.5,max(xy$row)+.5),asp=1,xlab="",ylab="Row",main=title)
 rect(xy$col-.48,xy$row-.48,xy$col+.48,xy$row+.48,col=c("#eef1f4","#2563a6","#52ad82")[assignment+1],border="white")
 points(xy$col[z$g$root],xy$row[z$g$root],pch=8,cex=1.2,lwd=2)
 if(!is.null(indices)) text(xy$col,xy$row,labels=indices,cex=1.2,pos=3)
 if(!is.null(subtitle)) mtext(subtitle,side=1,line=2.8,cex=.85)
}
examples <- readRDS(file.path(pr_out,"tiny-reproducer.rds"));ex <- examples$identity;z <- ex$z
assignment <- integer(z$g$n);sel <- ex$plan[z$b$action_columns]>.5
assignment[z$b$da$internal_pu[sel]] <- z$b$da$internal_action[sel]
png(file.path(fig,"counterexample.png"),width=1200,height=560,res=140)
par(mfrow=c(1,2),family="sans",mar=c(4.5,3.5,3.7,1))
for(order in c("identity","reverse_units")) {
 admitted <- a$admitted[a$permutation==order&a$enumeration_index==ex$oracle_row$index]
 indices <- if(order=="identity") 1:6 else 6:1
 draw(z,assignment,paste(if(order=="identity") "Original order" else "Reversed order",if(admitted) "ADMITTED" else "REJECTED"),
  sprintf("Same physical plan | cost %.2f | carbon %.2f",ex$oracle_row$cost,ex$oracle_row$carbon),indices)
}
dev.off()
png(file.path(fig,"maps.png"),width=1500,height=1050,res=140)
par(mfrow=c(2,3),family="sans",mar=c(4.5,3.3,3.4,1))
for(case in c("sim64_t30","sim64_t70")) for(method in c("prioritizr_native","prioritizr_flow","prioritizr_callbacks")) {
 rr <- d[d$case==case&d$seed==1&d$epsilon_index==3&d$method==method,]
 z <- saved[[case]]$z;assignment <- integer(z$g$n)
 if(rr$plan_valid) {
  x <- runs[[rr$id]]$decoded;sel <- x[z$b$action_columns]>.5
  assignment[z$b$da$internal_pu[sel]] <- z$b$da$internal_action[sel]
 }
 draw(z,assignment,paste(case,c("native","flow*","callbacks*")[match(method,c("prioritizr_native","prioritizr_flow","prioritizr_callbacks"))]),
  if(rr$plan_valid) sprintf("Cost %.2f | carbon %.2f",rr$cost,rr$carbon) else "INFEASIBLE for native formulation")
}
dev.off()
print(summary);cat("ANALYSIS_OK\n")
