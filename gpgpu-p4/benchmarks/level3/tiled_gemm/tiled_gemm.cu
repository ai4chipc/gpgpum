/* Tiled matrix multiply: each block stages an 8x8 tile of A and of B in
 * __shared__ and accumulates over the tiles, so every inner product reads
 * values a different thread of the block stored.  The result must equal the
 * naive version.
 *
 * Build: scripts/gpgpu-cc -o <dir> benchmarks/level3/tiled_gemm/tiled_gemm.cu
 */

#include <cuda_runtime.h>
#include <stdio.h>
#include <stdlib.h>

#define N 16
#define TS 8

__global__ void tiledGemm(const int *a, const int *b, int *c, int n) {
  __shared__ int as[TS][TS];
  __shared__ int bs[TS][TS];
  int tx = threadIdx.x;
  int ty = threadIdx.y;
  int row = blockIdx.y * TS + ty;
  int col = blockIdx.x * TS + tx;
  int acc = 0;
  for (int k0 = 0; k0 < n; k0 += TS) {
    as[ty][tx] = a[row * n + (k0 + tx)];
    bs[ty][tx] = b[(k0 + ty) * n + col];
    __syncthreads();
    for (int k = 0; k < TS; ++k) {
      acc += as[ty][k] * bs[k][tx];
    }
    __syncthreads();
  }
  c[row * n + col] = acc;
}

int main() {
  const int n = N;
  const int elems = n * n;
  size_t size = (size_t)elems * sizeof(int);

  int *h_a = (int*)malloc(size);
  int *h_b = (int*)malloc(size);
  int *h_c = (int*)malloc(size);
  if (!h_a || !h_b || !h_c) return 1;
  for (int i = 0; i < elems; ++i) {
    h_a[i] = (i % 7) + 1;
    h_b[i] = (i % 5) + 1;
  }

  int *d_a = NULL, *d_b = NULL, *d_c = NULL;
  if (cudaMalloc((void**)&d_a, size) != cudaSuccess) return 1;
  if (cudaMalloc((void**)&d_b, size) != cudaSuccess) return 1;
  if (cudaMalloc((void**)&d_c, size) != cudaSuccess) return 1;
  if (cudaMemcpy(d_a, h_a, size, cudaMemcpyHostToDevice) != cudaSuccess) return 1;
  if (cudaMemcpy(d_b, h_b, size, cudaMemcpyHostToDevice) != cudaSuccess) return 1;

  dim3 grid(n / TS, n / TS);
  dim3 block(TS, TS);
  tiledGemm<<<grid, block>>>(d_a, d_b, d_c, n);
  if (cudaGetLastError() != cudaSuccess) return 1;
  if (cudaDeviceSynchronize() != cudaSuccess) return 1;

  if (cudaMemcpy(h_c, d_c, size, cudaMemcpyDeviceToHost) != cudaSuccess) return 1;

  int bad = 0;
  for (int i = 0; i < n; ++i) {
    for (int j = 0; j < n; ++j) {
      int want = 0;
      for (int k = 0; k < n; ++k) want += h_a[i * n + k] * h_b[k * n + j];
      if (h_c[i * n + j] != want) {
        printf("mismatch at (%d,%d): got %d want %d\n", i, j, h_c[i * n + j], want);
        ++bad;
      }
    }
  }
  printf("%s\n", bad ? "Test FAILED" : "Test PASSED");

  cudaFree(d_a);
  cudaFree(d_b);
  cudaFree(d_c);
  free(h_a);
  free(h_b);
  free(h_c);
  return bad ? 1 : 0;
}
