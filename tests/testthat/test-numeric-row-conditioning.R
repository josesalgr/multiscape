test_that('small-row conditioning preserves constraints and original model', {
  A <- Matrix::sparseMatrix(i=c(1,1,2,3,3,4),j=c(1,2,1,1,2,2),
                           x=c(1e-8,-2e-8,1,0.25,0.5,2),dims=c(5,2))
  original <- list(A=A,rhs=c(1e-8,1,0.4,2,0),sense=c('>=','<=','=','<=','='),
                   obj=c(20,-3))
  scaled <- multiscape:::.pa_upscale_small_rows(original)
  expect_equal(scaled$factors,c(1e6,1,2,1,1))
  expect_equal(original$A,A)
  expect_equal(scaled$model$obj,original$obj)
  expect_equal(scaled$model$sense,original$sense)
  expect_equal(scaled$model$rhs,original$rhs*scaled$factors)
  expect_equal(as.matrix(scaled$model$A),as.matrix(A)*scaled$factors)
  # Exhaustively check feasibility, equality and residual units on binary vectors.
  for (x in list(c(0,0),c(1,0),c(0,1),c(1,1))) {
    raw <- as.numeric(A %*% x)-original$rhs
    conditioned <- as.numeric(scaled$model$A %*% x)-scaled$model$rhs
    expect_equal(conditioned/scaled$factors,raw,tolerance=1e-14)
    expect_equal(sign(conditioned),sign(raw))
  }
  expect_equal(multiscape:::.pa_upscale_small_rows(scaled$model)$factors,
               c(50,1,1,1,1)) # capped tiny rows can need another pass; used once
})

test_that('empty and already well-scaled rows are retained', {
  m <- list(A=Matrix::Matrix(0,2,2,sparse=TRUE),rhs=c(0,1),obj=c(1,2))
  z <- multiscape:::.pa_upscale_small_rows(m)
  expect_equal(z$model,m)
  expect_equal(z$factors,c(1,1))
})
