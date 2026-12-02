source("experiments/gurobi-rcpp/meseta-scaling/functions.R")
source("experiments/gurobi-rcpp/connectivity-engine/engine.R")
connectivity_output_dir<-Sys.getenv("MULTISCAPE_CONNECTIVITY_RESULTS",unset="")
study_out<-if(nzchar(connectivity_output_dir)) connectivity_output_dir else "experiments/gurobi-rcpp/connectivity-validation-results"
dir.create(study_out,recursive=TRUE,showWarnings=FALSE)
dir.create(file.path(study_out,"runs"),showWarnings=FALSE)
