# Upscale small constraint rows in the solver copy of an MO model. The native
# matrix, biological data, objective units and postsolve checks stay unchanged.
# Never downscale: an absolute solver tolerance must not become looser in the
# original units. Cap amplification to limit coefficient growth within a row.
.pa_upscale_small_rows <- function(model) {
  n <- nrow(model$A)
  factors <- rep(1, n)
  entries <- Matrix::summary(methods::as(
    methods::as(model$A, 'generalMatrix'), 'CsparseMatrix'))
  if (nrow(entries)) {
    maxima <- tapply(abs(entries$x), entries$i, max)
    # MO slack and accounting variables can have unit coefficients alongside
    # small ecological decision coefficients. Use the integer decision block
    # to choose row units when present; scale the entire row, including slacks.
    # Pure continuous rows retain the full-row reference.
    if (!is.null(model$vtype)) {
      decisions <- entries[model$vtype[entries$j] %in% c('B', 'I') &
                             entries$x != 0, , drop = FALSE]
      if (nrow(decisions)) {
        decision_maxima <- tapply(abs(decisions$x), decisions$i, max)
        maxima[names(decision_maxima)] <- decision_maxima
      }
    }
    rows <- as.integer(names(maxima))
    eligible <- is.finite(maxima) & maxima > 0 & maxima < 1
    rows <- rows[eligible]
    factors[rows] <- pmin(1e6, 1 / maxima[eligible])
    # Preserve even pathological large finite right-hand sides without overflow.
    unsafe <- !is.finite(model$rhs * factors)
    factors[unsafe] <- 1
  }
  if (any(factors != 1)) {
    model$A <- Matrix::Diagonal(n, x = factors) %*% model$A
    model$rhs <- model$rhs * factors
  }
  list(model = model, factors = factors)
}
