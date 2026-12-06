/* Sparse matrix-vector product in CSR form.  Every row has the same degree, so
 * the inner loop has a uniform trip count and needs no divergence handling.
 *
 * Build: scripts/gpgpu-cc -o <dir> benchmarks/level3/spmv/spmv.cu
 */

#include <cuda_runtime.h>
#include <stdio.h>
#include <stdlib.h>

#define ROWS 64
#define DEG 4

__global__ void spmv(const int *rowPtr, const int *colIdx, const int *val,
                     const int *x, int *y) {
  int r = threadIdx.x;
  int acc = 0;
  for (int e = rowPtr[r]; e < rowPtr[r + 1]; ++e) {
    acc += val[e] * x[colIdx[e]];
  }
  y[r] = acc;
}

int main() {
  const int nnz = ROWS * DEG;
  size_t rp_size = (size_t)(ROWS + 1) * sizeof(int);
  size_t ci_size = (size_t)nnz * sizeof(int);
  size_t x_size = (size_t)ROWS * sizeof(int);

  int *h_rp = (int*)malloc(rp_size);
  int *h_ci = (int*)malloc(ci_size);
  int *h_val = (int*)malloc(ci_size);
  int *h_x = (int*)malloc(x_size);
  int *h_y = (int*)malloc(x_size);
  if (!h_rp || !h_ci || !h_val || !h_x || !h_y) return 1;

  for (int r = 0; r <= ROWS; ++r) h_rp[r] = r * DEG;
  for (int e = 0; e < nnz; ++e) {
    int r = e / DEG;
    int k = e % DEG;
    h_ci[e] = (r * 5 + k * 13 + 1) % ROWS;
    h_val[e] = (e % 7) + 1;
  }
  for (int i = 0; i < ROWS; ++i) h_x[i] = (i % 11) + 1;

  int *d_rp = NULL, *d_ci = NULL, *d_val = NULL, *d_x = NULL, *d_y = NULL;
  if (cudaMalloc((void**)&d_rp, rp_size) != cudaSuccess) return 1;
  if (cudaMalloc((void**)&d_ci, ci_size) != cudaSuccess) return 1;
  if (cudaMalloc((void**)&d_val, ci_size) != cudaSuccess) return 1;
  if (cudaMalloc((void**)&d_x, x_size) != cudaSuccess) return 1;
  if (cudaMalloc((void**)&d_y, x_size) != cudaSuccess) return 1;
  if (cudaMemcpy(d_rp, h_rp, rp_size, cudaMemcpyHostToDevice) != cudaSuccess) return 1;
  if (cudaMemcpy(d_ci, h_ci, ci_size, cudaMemcpyHostToDevice) != cudaSuccess) return 1;
  if (cudaMemcpy(d_val, h_val, ci_size, cudaMemcpyHostToDevice) != cudaSuccess) return 1;
  if (cudaMemcpy(d_x, h_x, x_size, cudaMemcpyHostToDevice) != cudaSuccess) return 1;

  spmv<<<1, ROWS>>>(d_rp, d_ci, d_val, d_x, d_y);
  if (cudaGetLastError() != cudaSuccess) return 1;
  if (cudaDeviceSynchronize() != cudaSuccess) return 1;

  if (cudaMemcpy(h_y, d_y, x_size, cudaMemcpyDeviceToHost) != cudaSuccess) return 1;

  int bad = 0;
  for (int r = 0; r < ROWS; ++r) {
    int want = 0;
    for (int e = h_rp[r]; e < h_rp[r + 1]; ++e) want += h_val[e] * h_x[h_ci[e]];
    if (h_y[r] != want) {
      printf("mismatch at row %d: got %d want %d\n", r, h_y[r], want);
      ++bad;
    }
  }
  printf("%s\n", bad ? "Test FAILED" : "Test PASSED");

  cudaFree(d_rp);
  cudaFree(d_ci);
  cudaFree(d_val);
  cudaFree(d_x);
  cudaFree(d_y);
  free(h_rp);
  free(h_ci);
  free(h_val);
  free(h_x);
  free(h_y);
  return bad ? 1 : 0;
}
