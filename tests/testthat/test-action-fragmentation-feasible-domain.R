test_that('action fragmentation has no availability toggle', {
  expect_false('available_only' %in% names(formals(add_objective_min_fragmentation_action)))
})

test_that('native, MO and reporting use the same feasible action domain', {
  for (full in c(FALSE, TRUE)) for (directed in c(FALSE, TRUE)) {
    pairs <- if (full) expand.grid(pu=1:4,action=c('a','b')) else
      data.frame(pu=c(1,2,2,3),action=c('a','a','b','b'))
    edges <- if (directed) data.frame(pu1=c(1,2,2,3,3),pu2=c(2,1,3,2,4),weight=c(2,.8,5,1,3)) else
      data.frame(pu1=c(1,2,3,1),pu2=c(2,3,4,1),weight=c(2,5,3,.7))
    for (subset in list(NULL,'b')) {
      aw <- c(a=2,b=3);mul<-.5
      p <- suppressWarnings(create_problem(data.frame(id=1:4,cost=1),data.frame(id=1),data.frame(pu=1:4,feature=1,amount=0))) |>
        add_actions(data.frame(id=c('a','b')),include_pairs=pairs,cost=1) |>
        add_constraint_action_cardinality(2,'max') |>
        add_effects(transform(pairs,feature=1,outcome=1)) |>
        add_spatial_relations(edges,'network',directed=directed,allow_self=!directed) |>
        add_objective_min_fragmentation_action(relation_name='network',actions=subset,action_weights=aw,weight_multiplier=mul)
      built<-multiscape:::.pa_build_model(p);m<-built$data$model_list;da<-built$data$dist_actions_model
      ir<-multiscape:::.pamo_objective_to_ir(p,list(objective_id='min_action_fragmentation',objective_args=list(relation_name='network',actions=subset,action_weights=aw,weight_multiplier=mul)))
      term<-ir$terms[[1]]
      mo<-multiscape:::.pamo_objvec_action_boundary_cut(built,term)
      expect_equal(as.numeric(m$obj),mo,tolerance=1e-12)
      support<-unique(data.frame(i=pmin(edges$pu1[edges$pu1!=edges$pu2],edges$pu2[edges$pu1!=edges$pu2]),j=pmax(edges$pu1[edges$pu1!=edges$pu2],edges$pu2[edges$pu1!=edges$pu2])))
      support<-support[order(support$i,support$j),]
      # All assignments for restricted pairs; a deterministic subset when all
      # eight pairs exist. Some feasible actions are deliberately unselected.
      masks<-if(full)c(0,1,3,15,85,170,255) else 0:15
      for(mask in masks) {
        x<-matrix(0,4,2);x[cbind(pairs$pu,match(pairs$action,c('a','b')))]<-as.integer(as.logical(intToBits(mask)[seq_len(nrow(pairs))]))
        v<-numeric(length(m$obj));v[seq_len(4)]<-as.numeric(rowSums(x)>0)
        v[m$x_offset+da$internal_row]<-x[cbind(da$internal_pu,da$internal_action)]
        v[m$y_action_offset+seq_len(nrow(support)*2)]<-as.numeric(t(x[support$i,,drop=FALSE]*x[support$j,,drop=FALSE]))
        expected<-0
        for(action in if(is.null(subset))c('a','b') else subset) {
          a<-match(action,c('a','b'));available<-pairs$pu[pairs$action==action]
          for(r in seq_len(nrow(edges))) {
            i<-edges$pu1[r];j<-edges$pu2[r]
            if(!(i %in% available && j %in% available))next
            cut<-if(i==j)x[i,a] else if(directed)x[i,a]*(1-x[j,a]) else abs(x[i,a]-x[j,a])
            expected<-expected+mul*aw[action]*edges$weight[r]*cut
          }
        }
        reported<-multiscape:::.pamo_eval_action_boundary_cut_on_solution(built,list(problem=built,solution=list(vector=v)),term)
        expect_equal(sum(m$obj*v),as.numeric(expected),tolerance=1e-12)
        expect_equal(sum(mo*v),as.numeric(expected),tolerance=1e-12)
        expect_equal(reported,as.numeric(expected),tolerance=1e-12)
      }
    }
  }
})
