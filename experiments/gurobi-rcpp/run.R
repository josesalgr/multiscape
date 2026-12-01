# Run from repository root: Rscript experiments/gurobi-rcpp/run.R
# Optional arguments: directory with .rds linear Gurobi model lists; output CSV.
suppressPackageStartupMessages(library(Matrix))
stopifnot(requireNamespace("Rcpp"), requireNamespace("gurobi"))
args <- commandArgs(trailingOnly = TRUE)
home <- Sys.getenv("GUROBI_HOME")
stopifnot(nzchar(home), dir.exists(home))
`%||%` <- function(x, y) if (is.null(x)) y else x
Sys.setenv(PKG_CPPFLAGS = paste0('-I"', file.path(home, "include"), '"'))
if (.Platform$OS.type == "windows") {
  dlls <- list.files(file.path(home, "bin"), "^gurobi[0-9]+[.]dll$", full.names = TRUE)
  stopifnot(length(dlls) == 1L)
  # MinGW can link directly to the C DLL; no MSVC C++ library is needed.
  Sys.setenv(PKG_LIBS = paste0('"', normalizePath(dlls, winslash = "/"), '"'))
  Sys.setenv(PATH = paste(file.path(home, "bin"), Sys.getenv("PATH"), sep = .Platform$path.sep))
  dyn.load(dlls)
} else {
  libs <- list.files(file.path(home, "lib"), "^libgurobi[0-9]+[.](so|dylib)$", full.names = TRUE)
  stopifnot(length(libs) == 1L)
  Sys.setenv(PKG_LIBS = paste0('"', libs, '" -Wl,-rpath,"', file.path(home, "lib"), '"'))
}
Rcpp::sourceCpp("experiments/gurobi-rcpp/bridge.cpp")

make_model <- function(A, obj, rhs, sense, vtype = rep("B", length(obj)),
                       lb = rep(0, length(obj)), ub = rep(1, length(obj)),
                       modelsense = "min", objcon = 0) {
  list(A = as(as(Matrix(A, sparse = TRUE), "generalMatrix"), "CsparseMatrix"),
       obj = as.numeric(obj), rhs = as.numeric(rhs), sense = sense,
       vtype = vtype, lb = as.numeric(lb), ub = as.numeric(ub),
       modelsense = modelsense, objcon = objcon)
}
models <- list(
  binary_unique = make_model(matrix(c(1,1,1),1), c(1,2,4), 1, ">="),
  integer_max = make_model(matrix(c(2,1),1), c(3,2), 5, "<=", c("I","I"), ub=c(3,4), modelsense="max"),
  continuous_mixed_senses = make_model(rbind(c(1,1),c(1,-1),c(1,0)), c(1,2), c(3,1,4), c(">=","=","<="), c("C","C"), ub=c(Inf,Inf)),
  mixed_types_offset = make_model(rbind(c(1,1,1),c(0,1,-1)), c(4,1,2), c(2.5,0), c(">=",">="), c("B","I","C"), c(0,0,-1), c(1,3,Inf), objcon=7),
  alternative_optima = make_model(matrix(c(1,1),1), c(1,1), 1, "="),
  infeasible = make_model(rbind(1,1), 1, c(1,0), c(">=","<=")),
  unbounded = make_model(matrix(0,1,1), -1, 0, "<=", "C", ub=Inf),
  negative_lower_bound = make_model(matrix(1,1,1), 1, 2, "<=", "C", lb=-3, ub=Inf)
)
# A small spatial selection MILP: coverage targets and a boundary penalty.
# Each auxiliary y linearizes |x_i - x_j| on a 3x3 grid.
edges <- rbind(cbind(c(1,2,4,5,7,8),c(2,3,5,6,8,9)), cbind(1:6,4:9))
ne <- nrow(edges)
A <- matrix(0, 3+2*ne, 9+ne)
A[1,1:9] <- c(2,1,0,1,0,2,0,1,1)
A[2,1:9] <- c(0,1,2,0,2,0,1,1,0)
A[3,1:9] <- 1
for (k in seq_len(ne)) {
  A[3+2*k-1,c(edges[k,],9+k)] <- c(1,-1,-1)
  A[3+2*k,c(edges[k,],9+k)] <- c(-1,1,-1)
}
models$spatial_coverage_boundary <- make_model(A, c(c(3,2,4,2,5,1,4,3,2),rep(.3,ne)),
  c(4,3,5,rep(0,2*ne)), c(">=",">=","<=",rep("<=",2*ne)), c(rep("B",9),rep("C",ne)))
if (length(args) && nzchar(args[1])) {
  files <- list.files(args[1], "[.]rds$", full.names=TRUE)
  stopifnot(length(files)>0)
  for (f in files) models[[paste0("exported_",basename(f))]] <- readRDS(f)
}
params <- list(OutputFlag=0L, Threads=1L, Seed=1L, MIPGap=0, MIPGapAbs=0,
               DualReductions=0L, FeasibilityTol=1e-9, IntFeasTol=1e-9)
check_feasible <- function(m, x, tol=1e-7) {
  stopifnot(length(x)==length(m$obj), all(is.finite(x)),
            all(x>=m$lb-tol), all(x<=m$ub+tol))
  integer <- m$vtype %in% c("B","I")
  stopifnot(all(abs(x[integer]-round(x[integer]))<=tol))
  residual <- as.numeric(m$A %*% x)-m$rhs
  stopifnot(all(residual[m$sense %in% c("<","<=")]<=tol),
            all(residual[m$sense %in% c(">",">=")]>=-tol),
            all(abs(residual[m$sense %in% c("=","==")])<=tol))
}
rows <- lapply(names(models), function(name) {
  m <- models[[name]]
  r <- gurobi::gurobi(m,params)
  cpp <- solve_gurobi_rcpp(m,params)
  stopifnot(identical(r$status, cpp$status))
  delta <- NA_real_; same_x <- NA
  if (!is.null(r$x)) {
    check_feasible(m,r$x); check_feasible(m,cpp$x)
    delta <- abs(r$objval-cpp$objval)
    tol <- 1e-7 * max(1,abs(r$objval))
    stopifnot(delta<=tol,
      abs(sum(m$obj*r$x)+(m$objcon %||% 0)-r$objval)<=tol,
      abs(sum(m$obj*cpp$x)+(m$objcon %||% 0)-cpp$objval)<=tol)
    same_x <- max(abs(r$x-cpp$x))<=1e-7
    if (name %in% c("binary_unique","continuous_mixed_senses","negative_lower_bound")) stopifnot(same_x)
  } else stopifnot(is.null(cpp$x))
  cat(name, r$status, "objective delta:", delta, "same x:", same_x, "\n")
  data.frame(case=name,status=r$status,objective_R=if(is.null(r$objval)) NA else r$objval,
             objective_Rcpp=if(is.null(cpp$objval)) NA else cpp$objval,delta=delta,same_x=same_x)
})
result <- do.call(rbind,rows)
# Unknown fields must fail rather than silently solve a different model.
bad <- models$binary_unique; bad$Q <- Diagonal(3)
stopifnot(inherits(try(solve_gurobi_rcpp(bad,params),silent=TRUE),"try-error"))
stopifnot(inherits(try(solve_gurobi_rcpp(models$binary_unique,list(NotAParameter=1)),silent=TRUE),"try-error"))
stopifnot(solve_gurobi_rcpp(models$binary_unique,params)$status=="OPTIMAL")
output <- if(length(args)>=2) args[2] else file.path(tempdir(),"gurobi-rcpp-parity.csv")
write.csv(result,output,row.names=FALSE)
cat("PASS:", nrow(result), "models; unsupported-field and parameter-error checks.\nResults:",output,"\n")
print(sessionInfo())
