// Native primal repair. Included after MipsolRecorder; never calls R.
// GRBcbsolution validates/completes the remaining model variables.
int repair_connectivity(MipsolRecorder& log,void* cbdata,double seconds) {
  if(!log.repair || seconds-log.last_repair<log.repair_interval) return 0;
  log.last_repair=seconds;
  int n=log.columns.size();std::vector<int> selected(n,0),connected(n,0);
  for(int j=0;j<n;++j) selected[j]=log.candidate[log.columns[j]]>.5;
  selected[log.root]=1;
  for(int iteration=0;iteration<n;++iteration) {
    std::fill(connected.begin(),connected.end(),0);
    std::vector<int> queue(1,log.root);connected[log.root]=1;
    for(size_t k=0;k<queue.size();++k) for(int j:log.adjacency[queue[k]])
      if(selected[j] && !connected[j]) {connected[j]=1;queue.push_back(j);}
    bool complete=true;
    for(int j=0;j<n;++j) if(selected[j] && !connected[j]) {complete=false;break;}
    if(complete) break;
    std::vector<double> distance(n,GRB_INFINITY);std::vector<int> previous(n,-1);
    using Item=std::pair<double,int>;
    std::priority_queue<Item,std::vector<Item>,std::greater<Item>> frontier;
    for(int j:queue) {distance[j]=0;frontier.push({0,j});}
    int target=-1;
    while(!frontier.empty()) {
      auto item=frontier.top();frontier.pop();int v=item.second;
      if(item.first>distance[v]+1e-10) continue;
      if(selected[v] && !connected[v]) {target=v;break;}
      for(int j:log.adjacency[v]) {
        if(!log.allowed[j]) continue;
        double cost=selected[j] ? 0 : std::max(0.0,log.objective[log.columns[j]]);
        double candidate=item.first+cost;
        if(candidate<distance[j]-1e-10) {
          distance[j]=candidate;previous[j]=v;frontier.push({candidate,j});
        }
      }
    }
    if(target<0) return 0; // No feasible connection: let lazy constraints handle it.
    for(int j=target;j>=0 && !connected[j];j=previous[j]) selected[j]=1;
  }
  // Optional positive-cost leaf pruning; mandatory bound-fixed vertices survive.
  bool changed=true;
  while(changed) {
    changed=false;
    for(int v=0;v<n;++v) if(selected[v] && !log.mandatory[v]) {
      int degree=0;for(int j:log.adjacency[v]) degree+=selected[j];
      if(degree<=1) {selected[v]=0;changed=true;}
    }
  }
  std::vector<double> proposal(log.candidate.size(),GRB_UNDEFINED);
  for(int j=0;j<n;++j) proposal[log.columns[j]]=selected[j];
  double objective=GRB_UNDEFINED;
  ++log.repair_proposals;
  return GRBcbsolution(cbdata,proposal.data(),&objective);
}
