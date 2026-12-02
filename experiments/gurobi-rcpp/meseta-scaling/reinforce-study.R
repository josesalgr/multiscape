# Exploratory formulation control: valid only for the at-most-one-action cases.
# Adds w_i = sum_a x_ia, preserving integer feasible plans but strengthening LP.
source("experiments/gurobi-rcpp/meseta-scaling/runner-functions.R")
stopifnot(length(all_rows)==429)
strengthen<-function(z) {
 m<-z$b$model;n<-z$n;da<-z$b$da
 card<-z$b$registry[z$b$registry$name=="action_cardinality",]
 index<-unlist(Map(function(a,b) seq.int(a+1,b),card$start0,card$end0))
 expected<-sparseMatrix(i=da$internal_pu,j=z$b$action_columns,x=1,dims=c(n,length(m$obj)))
 # Cardinality rules can be emitted in external-ID order; align by the
 # actual action columns instead of assuming row order equals internal PU order.
 stopifnot(length(index)==n)
 entries<-Matrix::summary(m$A[index,,drop=FALSE]);action_index<-match(entries$j,z$b$action_columns)
 stopifnot(!anyNA(action_index))
 groups<-split(da$internal_pu[action_index],entries$i);row_pu<-integer(n)
 for(name in names(groups)) {u<-unique(groups[[name]]);stopifnot(length(u)==1);row_pu[as.integer(name)]<-u}
 stopifnot(setequal(row_pu,seq_len(n)))
 index<-index[match(seq_len(n),row_pu)]
 stopifnot(length(index)==n,all(m$rhs[index]==1),all(m$sense[index]%in%c("<=","<")),
  max(abs(m$A[index,,drop=FALSE]-expected))<1e-12)
 row<-expected;row[cbind(seq_len(n),z$b$columns)]<--1
 m$A<-rbind(m$A,row);m$rhs<-c(m$rhs,rep(0,n));m$sense<-c(m$sense,rep("=",n))
 m
}
d<-read.csv(file.path(sc_out,"runs.csv"));rows<-list();lp<-list()
dir.create(file.path(sc_out,"reinforced-runs"),showWarnings=FALSE)
for(case in c("n500_s30","n1500_s30","n3000_s60")) {
 z<-load_z(case);strong<-strengthen(z)
 for(kind in c("original","identity")) {
  m<-if(kind=="original") z$b$model else strong
  m$vtype[]<-"C";pp<-parms;pp$TimeLimit<-10
  s<-solve_gurobi_rcpp(m,pp)
  stopifnot(s$status=="OPTIMAL",row_violation(m,s$x)<1e-6,s$objval<=min(d$cost[d$case==case])+1e-6)
  lp[[length(lp)+1L]]<-data.frame(case=case,formulation=kind,LP_objective=s$objval,
   runtime=s$runtime,status=s$status,scope="business matrix relaxed before MIP presolve; excludes connectivity")
 }
 zz<-z;zz$b$model<-strong
 for(method in c("flow","lazy","fractional")) {
  before<-d[d$case==case&d$phase=="main"&d$method==method&d$seed==1&d$epsilon_index==2,]
  stopifnot(nrow(before)==1)
  previous<-readRDS(file.path(sc_out,"runs",sprintf("%04d.local.rds",before$id)))$x
  b<-prepared(zz,method);r<-solve_one(zz,b$model,0,method,1,30,previous=previous)
  id<-length(rows)+1L;r$row$id<-id;r$row$phase<-"identity_exploratory";r$row$epsilon_index<-3
  rows[[id]]<-r$row
  saveRDS(r,file.path(sc_out,"reinforced-runs",sprintf("%04d.local.rds",id)))
  write.csv(do.call(rbind,rows),file.path(sc_out,"reinforced-study.csv"),row.names=FALSE)
  write.csv(do.call(rbind,lp),file.path(sc_out,"selection-LP.csv"),row.names=FALSE)
  cat("IDENTITY",id,case,method,r$s$status,r$v$cost,"gap",r$row$gap,"wall",r$row$wall_seconds,"\n");flush.console()
 }
}
cat("REINFORCED_STUDY_OK\n")
