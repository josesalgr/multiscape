source("experiments/gurobi-rcpp/multiobjective/setup.R")
print(gurobi_native_version())
stopifnot(gurobi_native_version()[1]==14L)
s <- solve_gurobi_rcpp(list(A=sparseMatrix(i=1,j=1,x=1,dims=c(1,1)),obj=1,rhs=1,sense=">=",lb=0,ub=1,vtype="B",modelsense="min"),list(OutputFlag=0))
stopifnot(s$status=="OPTIMAL",s$objval==1)
sim <- multiscape::load_sim_multiaction()
print(names(sim));print(head(sf::st_drop_geometry(sim$planning_units)));print(sim$features)
print(sim$actions);print(head(sim$action_costs));print(head(sim$effect_assumptions))
print(names(formals(multiscape::add_constraint_targets_absolute)))
print(exists("add_objective_max_effect",asNamespace("multiscape")))
print(head(sim$dist_features));print(tail(sim$action_costs));print(head(sim$effects))
p <- multiscape::create_problem(sim$planning_units,sim$features,sim$dist_features,cost="cost") |>
 multiscape::add_actions(sim$actions,cost=sim$action_costs) |>
 multiscape::add_effects(sim$effect_assumptions) |>
 multiscape::add_constraint_action_cardinality(count=1,sense="max") |>
 multiscape::add_constraint_targets_relative(.3) |>
 multiscape::add_objective_min_cost() |> multiscape::compile_model()
raw <- multiscape:::.pa_model_from_ptr(p$data$model_ptr,args=p$data$model_args,drop_triplets=TRUE)
print(names(raw));print(head(raw$xvar));str(raw$registry,max.level=2)
print(head(p$data$x));print(names(p$data));print(formals(multiscape::add_constraint_budget))
saveRDS(list(sim=sim,raw=raw,p=p),"experiments/gurobi-rcpp/multiobjective/probe.local.rds")
