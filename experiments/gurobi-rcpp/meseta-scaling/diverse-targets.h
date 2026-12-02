#pragma once
#include <vector>
#include <queue>
#include <algorithm>

// Weighted farthest-point sampling on the ORIGINAL unweighted PU graph.
// This changes only which valid root/target separators are examined, not
// their inequalities or the mandatory MIPSOL connectivity enforcement.
inline std::vector<int> diverse_target_order(
    const std::vector<double>& x,
    const std::vector<std::vector<int>>& adjacency,
    int root, int limit) {
  const int n=x.size();
  std::vector<int> minimum(n,n+1), result;
  std::vector<bool> used(n,false);used[root]=true;
  auto update=[&](int source) {
    std::vector<int> distance(n,n+1);std::queue<int> queue;
    distance[source]=0;queue.push(source);
    while(!queue.empty()) {
      int u=queue.front();queue.pop();
      for(int v:adjacency[u]) if(distance[v]==n+1) {
        distance[v]=distance[u]+1;queue.push(v);
      }
    }
    for(int v=0;v<n;++v) minimum[v]=std::min(minimum[v],distance[v]);
  };
  update(root);
  const int cap=limit>0 ? std::min(limit,n-1) : n-1;
  for(int k=0;k<cap;++k) {
    int best=-1;double score=-1;
    for(int v=0;v<n;++v) if(!used[v] && x[v]>1e-6) {
      double value=x[v]*std::max(1,minimum[v]);
      if(value>score) {best=v;score=value;}
    }
    if(best<0) break;
    result.push_back(best);used[best]=true;update(best);
  }
  return result;
}
