/* Level-synchronous breadth-first search.  Every thread owns one vertex and
 * relaxes only its own distance from the previous level, so no two threads
 * ever write the same element and the result does not depend on scheduling.
 * The fixed degree keeps the inner loop trip count uniform across the warp.
 *
 * Build: scripts/gpgpu-cc -o <dir> benchmarks/level3/bfs/bfs.cu
 */

#include <cuda_runtime.h>
#include <stdio.h>
#include <stdlib.h>

#define V 64
#define DEG 4
#define LEVELS 8

__global__ void bfs(const int *nbr, int *dist, int *tmp, int *out) {
  int u = threadIdx.x;
  for (int lvl = 1; lvl < LEVELS; ++lvl) {
    int mine = dist[u];
    int nd = mine;
    if (mine < 0) {
      for (int k = 0; k < DEG; ++k) {
        if (dist[nbr[u * DEG + k]] == lvl - 1) nd = lvl;
      }
    }
    tmp[u] = nd;
    __syncthreads();
    dist[u] = tmp[u];
    __syncthreads();
  }
  out[u] = dist[u];
}

int main() {
  const int nedges = V * DEG;
  size_t v_size = (size_t)V * sizeof(int);
  size_t e_size = (size_t)nedges * sizeof(int);

  int *h_nbr = (int*)malloc(e_size);
  int *h_dist = (int*)malloc(v_size);
  int *h_tmp = (int*)malloc(v_size);
  int *h_out = (int*)malloc(v_size);
  if (!h_nbr || !h_dist || !h_tmp || !h_out) return 1;

  for (int e = 0; e < nedges; ++e) {
    int u = e / DEG;
    int k = e % DEG;
    h_nbr[e] = (u * 5 + k * 13 + 1) % V;
  }
  for (int i = 0; i < V; ++i) h_dist[i] = -1;
  h_dist[0] = 0;
  for (int i = 0; i < V; ++i) h_tmp[i] = -1;

  int *d_nbr = NULL, *d_dist = NULL, *d_tmp = NULL, *d_out = NULL;
  if (cudaMalloc((void**)&d_nbr, e_size) != cudaSuccess) return 1;
  if (cudaMalloc((void**)&d_dist, v_size) != cudaSuccess) return 1;
  if (cudaMalloc((void**)&d_tmp, v_size) != cudaSuccess) return 1;
  if (cudaMalloc((void**)&d_out, v_size) != cudaSuccess) return 1;
  if (cudaMemcpy(d_nbr, h_nbr, e_size, cudaMemcpyHostToDevice) != cudaSuccess) return 1;
  if (cudaMemcpy(d_dist, h_dist, v_size, cudaMemcpyHostToDevice) != cudaSuccess) return 1;
  if (cudaMemcpy(d_tmp, h_tmp, v_size, cudaMemcpyHostToDevice) != cudaSuccess) return 1;

  bfs<<<1, V>>>(d_nbr, d_dist, d_tmp, d_out);
  if (cudaGetLastError() != cudaSuccess) return 1;
  if (cudaDeviceSynchronize() != cudaSuccess) return 1;

  if (cudaMemcpy(h_out, d_out, v_size, cudaMemcpyDeviceToHost) != cudaSuccess) return 1;

  int want[V];
  for (int i = 0; i < V; ++i) want[i] = -1;
  want[0] = 0;
  for (int lvl = 1; lvl < LEVELS; ++lvl) {
    int next[V];
    for (int i = 0; i < V; ++i) next[i] = want[i];
    for (int u = 0; u < V; ++u) {
      if (want[u] >= 0) continue;
      for (int k = 0; k < DEG; ++k) {
        if (want[h_nbr[u * DEG + k]] == lvl - 1) next[u] = lvl;
      }
    }
    for (int i = 0; i < V; ++i) want[i] = next[i];
  }

  int bad = 0;
  for (int i = 0; i < V; ++i) {
    if (h_out[i] != want[i]) {
      printf("mismatch at %d: got %d want %d\n", i, h_out[i], want[i]);
      ++bad;
    }
  }
  printf("%s\n", bad ? "Test FAILED" : "Test PASSED");

  cudaFree(d_nbr);
  cudaFree(d_dist);
  cudaFree(d_tmp);
  cudaFree(d_out);
  free(h_nbr);
  free(h_dist);
  free(h_tmp);
  free(h_out);
  return bad ? 1 : 0;
}
