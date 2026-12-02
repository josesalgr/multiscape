stopifnot(requireNamespace("Rcpp"), requireNamespace("gurobi"))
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
Rcpp::sourceCpp(Sys.getenv("MULTISCAPE_BRIDGE_SOURCE","experiments/gurobi-rcpp/bridge.cpp"))
