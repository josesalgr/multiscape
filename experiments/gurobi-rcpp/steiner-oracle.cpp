#include <Rcpp.h>
#include <vector>
#include <queue>
#include <limits>
#include <functional>
#include <chrono>
using namespace Rcpp;
// Exact subset DP for positive node-weighted Steiner, few mandatory terminals.
// D[S,v]: minimum node cost to connect terminals S and vertex v.
// Merge at v subtracts its duplicated cost; multi-source Dijkstra adds paths.
// [[Rcpp::export]]
List steiner_subset_oracle(NumericVector costs,IntegerMatrix edges,IntegerVector terminals) {
  auto begun=std::chrono::steady_clock::now();
  int n=costs.size(),k=terminals.size();
  if(n<1 || k<1 || k>12 || edges.ncol()!=2) stop("Invalid oracle dimensions (1..12 terminals)");
  for(double c:costs) if(!std::isfinite(c) || c<=0) stop("Oracle requires positive finite node costs");
  std::vector<std::vector<int>> adjacency(n);std::vector<int> seen(n,0);
  for(int t:terminals) {if(t<1 || t>n || seen[t-1]++) stop("Invalid/distinct terminals required");}
  for(int e=0;e<edges.nrow();++e) {
    if(edges(e,0)==NA_INTEGER || edges(e,1)==NA_INTEGER) stop("Missing oracle edge");
    int a=edges(e,0)-1,b=edges(e,1)-1;
    if(a<0 || b<0 || a>=n || b>=n || a==b) stop("Invalid oracle edge");
    adjacency[a].push_back(b);adjacency[b].push_back(a);
  }
  int states=1<<k;size_t cells=static_cast<size_t>(states)*n;
  if(cells>30000000) stop("Oracle state memory guard exceeded");
  double inf=std::numeric_limits<double>::infinity();
  std::vector<double> dp(cells,inf);std::vector<int> parent(cells,-1),merge(cells,0);
  using Item=std::pair<double,int>;
  for(int mask=1;mask<states;++mask) {
    Rcpp::checkUserInterrupt();size_t offset=static_cast<size_t>(mask)*n;
    if((mask&(mask-1))==0) {
      int bit=0;while((1<<bit)!=mask) ++bit;
      int t=terminals[bit]-1;dp[offset+t]=costs[t];
    } else for(int sub=(mask-1)&mask;sub;sub=(sub-1)&mask) {
      int rest=mask^sub;if(sub>rest) continue;
      size_t a=static_cast<size_t>(sub)*n,b=static_cast<size_t>(rest)*n;
      for(int v=0;v<n;++v) {
        double value=dp[a+v]+dp[b+v]-costs[v];
        if(value<dp[offset+v]-1e-10) {dp[offset+v]=value;merge[offset+v]=sub;parent[offset+v]=-1;}
      }
    }
    std::priority_queue<Item,std::vector<Item>,std::greater<Item>> queue;
    for(int v=0;v<n;++v) if(std::isfinite(dp[offset+v])) queue.push({dp[offset+v],v});
    while(!queue.empty()) {
      auto item=queue.top();queue.pop();int v=item.second;
      if(item.first>dp[offset+v]+1e-10) continue;
      for(int w:adjacency[v]) {
        double value=item.first+costs[w];
        if(value<dp[offset+w]-1e-10) {dp[offset+w]=value;parent[offset+w]=v;merge[offset+w]=0;queue.push({value,w});}
      }
    }
  }
  int mask=states-1,root=terminals[0]-1;double optimum=dp[static_cast<size_t>(mask)*n+root];
  IntegerVector selection(n);
  if(std::isfinite(optimum)) {
    std::vector<std::pair<int,int>> stack{{mask,root}};std::vector<char> visited(cells,0);
    while(!stack.empty()) {
      auto state=stack.back();stack.pop_back();int s=state.first,v=state.second;
      size_t id=static_cast<size_t>(s)*n+v;if(visited[id]) continue;visited[id]=1;selection[v]=1;
      if(parent[id]>=0) stack.push_back({s,parent[id]});
      else if(merge[id]) {stack.push_back({merge[id],v});stack.push_back({s^merge[id],v});}
    }
    double reconstructed=0;for(int v=0;v<n;++v) reconstructed+=selection[v]*costs[v];
    if(std::abs(reconstructed-optimum)>1e-6) stop("DP reconstruction/cost mismatch");
  }
  return List::create(_["cost"]=optimum,_["selection"]=selection,
    _["seconds"]=std::chrono::duration<double>(std::chrono::steady_clock::now()-begun).count(),
    _["states"]=states-1,_["state_cells"]=static_cast<double>(cells));
}
