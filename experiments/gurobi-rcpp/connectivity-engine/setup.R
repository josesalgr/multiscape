source("experiments/gurobi-rcpp/meseta-scaling/functions.R")
source("experiments/gurobi-rcpp/connectivity-engine/engine.R")
study_out<-"experiments/gurobi-rcpp/connectivity-validation-results"
dir.create(study_out,recursive=TRUE,showWarnings=FALSE)
dir.create(file.path(study_out,"runs"),showWarnings=FALSE)
