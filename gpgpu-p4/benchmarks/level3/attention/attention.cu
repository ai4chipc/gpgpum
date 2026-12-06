/* Single-head scaled dot-product attention over 8 tokens of width 4.
 * The score matrix is staged in __shared__, the row softmax uses the base-2
 * integer form, and the value mix reads the probabilities a different thread
 * wrote, so the barriers between the three phases are load bearing.
 *
 * Build: scripts/gpgpu-cc -o <dir> benchmarks/level3/attention/attention.cu
 */

#include <cuda_runtime.h>
#include <stdio.h>
#include <stdlib.h>

#define S 8
#define D 4
#define Q10 1024

__global__ void attention(const int *q, const int *k, const int *v, int *out) {
  __shared__ int sc[S][S];
  __shared__ int pr[S][S];
  int idx = threadIdx.x;
  int i = idx >> 3;
  int j = idx & 7;

  int acc = 0;
  for (int t = 0; t < D; ++t) acc += q[i * D + t] * k[j * D + t];
  sc[i][j] = acc / 2;
  __syncthreads();

  int m = sc[i][0];
  for (int t = 1; t < S; ++t) if (sc[i][t] > m) m = sc[i][t];
  int e = 1 << (m - sc[i][j]);
  pr[i][j] = e;
  __syncthreads();

  int total = 0;
  for (int t = 0; t < S; ++t) total += pr[i][t];
  pr[i][j] = (pr[i][j] * Q10) / total;
  __syncthreads();

  if (idx < S * D) {
    int oi = idx / D;
    int ok = idx % D;
    int a = 0;
    for (int t = 0; t < S; ++t) a += pr[oi][t] * v[t * D + ok];
    out[idx] = a / Q10;
  }
}

int main() {
  const int tok = S * D;
  const int sc_n = S * S;
  size_t tok_size = (size_t)tok * sizeof(int);

  int *h_q = (int*)malloc(tok_size);
  int *h_k = (int*)malloc(tok_size);
  int *h_v = (int*)malloc(tok_size);
  int *h_out = (int*)malloc(tok_size);
  if (!h_q || !h_k || !h_v || !h_out) return 1;
  for (int i = 0; i < tok; ++i) {
    h_q[i] = i % 3;
    h_k[i] = (i * 2 + 1) % 3;
    h_v[i] = (i % 13) + 1;
  }

  int *d_q = NULL, *d_k = NULL, *d_v = NULL, *d_out = NULL;
  if (cudaMalloc((void**)&d_q, tok_size) != cudaSuccess) return 1;
  if (cudaMalloc((void**)&d_k, tok_size) != cudaSuccess) return 1;
  if (cudaMalloc((void**)&d_v, tok_size) != cudaSuccess) return 1;
  if (cudaMalloc((void**)&d_out, tok_size) != cudaSuccess) return 1;
  if (cudaMemcpy(d_q, h_q, tok_size, cudaMemcpyHostToDevice) != cudaSuccess) return 1;
  if (cudaMemcpy(d_k, h_k, tok_size, cudaMemcpyHostToDevice) != cudaSuccess) return 1;
  if (cudaMemcpy(d_v, h_v, tok_size, cudaMemcpyDeviceToHost) != cudaSuccess) return 1;

  attention<<<1, S * S>>>(d_q, d_k, d_v, d_out);
  if (cudaGetLastError() != cudaSuccess) return 1;
  if (cudaDeviceSynchronize() != cudaSuccess) return 1;

  if (cudaMemcpy(h_out, d_out, tok_size, cudaMemcpyDeviceToHost) != cudaSuccess) return 1;

  int sc[S * S], pr[S * S];
  for (int i = 0; i < S; ++i) {
    for (int j = 0; j < S; ++j) {
      int acc = 0;
      for (int t = 0; t < D; ++t) acc += h_q[i * D + t] * h_k[j * D + t];
      sc[i * S + j] = acc / 2;
    }
  }
  for (int i = 0; i < S; ++i) {
    int m = sc[i * S];
    for (int t = 1; t < S; ++t) if (sc[i * S + t] > m) m = sc[i * S + t];
    int total = 0;
    for (int t = 0; t < S; ++t) total += 1 << (m - sc[i * S + t]);
    for (int t = 0; t < S; ++t)
      pr[i * S + t] = ((1 << (m - sc[i * S + t])) * Q10) / total;
  }

  int bad = 0;
  for (int idx = 0; idx < tok; ++idx) {
    int oi = idx / D, ok = idx % D;
    int want = 0;
    for (int t = 0; t < S; ++t) want += pr[oi * S + t] * h_v[t * D + ok];
    want /= Q10;
    if (h_out[idx] != want) {
      printf("mismatch at %d: got %d want %d\n", idx, h_out[idx], want);
      ++bad;
    }
  }
  (void)sc_n;
  printf("%s\n", bad ? "Test FAILED" : "Test PASSED");

  cudaFree(d_q);
  cudaFree(d_k);
  cudaFree(d_v);
  cudaFree(d_out);
  free(h_q);
  free(h_k);
  free(h_v);
  free(h_out);
  return bad ? 1 : 0;
}
