/* Shared memory: each block stages its slice in __shared__, synchronises, and
 * then reads elements that a *different* thread of the same block wrote.
 *
 * A per-thread private copy would produce a different answer, so this is a
 * direct test that __shared__ really is shared inside a block.
 *
 * Build: scripts/gpgpu-cc -o <dir> benchmarks/level2/shared_memory/shared_memory.cu
 */

#include <cuda_runtime.h>
#include <stdio.h>
#include <stdlib.h>

#define BS 64

__global__ void sharedMem(const int *in, int *out, int n) {
  __shared__ int tile[BS];
  int t = threadIdx.x;
  int g = blockIdx.x * BS + t;
  tile[t] = (g < n) ? in[g] : 0;
  __syncthreads();
  if (g < n) {
    out[g] = tile[BS - 1 - t] + tile[t];
  }
}

int main() {
  const int n = 256;
  size_t size = (size_t)n * sizeof(int);

  int *h_in = (int*)malloc(size);
  int *h_out = (int*)malloc(size);
  if (!h_in || !h_out) return 1;
  for (int i = 0; i < n; ++i) h_in[i] = i * 3 + 1;

  int *d_in = NULL, *d_out = NULL;
  if (cudaMalloc((void**)&d_in, size) != cudaSuccess) return 1;
  if (cudaMalloc((void**)&d_out, size) != cudaSuccess) return 1;
  if (cudaMemcpy(d_in, h_in, size, cudaMemcpyHostToDevice) != cudaSuccess) return 1;

  sharedMem<<<n / BS, BS>>>(d_in, d_out, n);
  if (cudaGetLastError() != cudaSuccess) return 1;
  if (cudaDeviceSynchronize() != cudaSuccess) return 1;

  if (cudaMemcpy(h_out, d_out, size, cudaMemcpyDeviceToHost) != cudaSuccess) return 1;

  int bad = 0;
  for (int b = 0; b < n / BS; ++b) {
    for (int t = 0; t < BS; ++t) {
      int g = b * BS + t;
      int want = h_in[b * BS + (BS - 1 - t)] + h_in[g];
      if (h_out[g] != want) {
        printf("mismatch at %d: got %d want %d\n", g, h_out[g], want);
        ++bad;
      }
    }
  }
  printf("%s\n", bad ? "Test FAILED" : "Test PASSED");

  cudaFree(d_in);
  cudaFree(d_out);
  free(h_in);
  free(h_out);
  return bad ? 1 : 0;
}
