/* Warp shuffle: every thread exchanges values with a neighbour of its own warp
 * and combines what it receives with what it sent.  A per-thread private copy
 * cannot produce the answer, so this only passes if the exchange really
 * crosses lanes.
 *
 * Build: scripts/gpgpu-cc -o <dir> benchmarks/level2/warp_shuffle/warp_shuffle.cu
 */

#include <cuda_runtime.h>
#include <stdio.h>
#include <stdlib.h>

#define BS 64

__global__ void warpShuffle(const int *in, int *out, int n) {
  int t = threadIdx.x;
  int g = blockIdx.x * BS + t;
  int v = (g < n) ? in[g] : 0;
  // two butterfly exchanges: the source lane is always in range for a full
  // warp, so the result does not depend on how an out-of-range shuffle is
  // defined
  int x16 = __shfl_xor_sync(0xffffffffu, v, 16);
  int x8 = __shfl_xor_sync(0xffffffffu, v, 8);
  if (g < n) {
    out[g] = x16 + x8;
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

  warpShuffle<<<n / BS, BS>>>(d_in, d_out, n);
  if (cudaGetLastError() != cudaSuccess) return 1;
  if (cudaDeviceSynchronize() != cudaSuccess) return 1;

  if (cudaMemcpy(h_out, d_out, size, cudaMemcpyDeviceToHost) != cudaSuccess) return 1;

  int bad = 0;
  for (int b = 0; b < n / BS; ++b) {
    for (int t = 0; t < BS; ++t) {
      int g = b * BS + t;
      int want = h_in[b * BS + (t ^ 16)] + h_in[b * BS + (t ^ 8)];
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
