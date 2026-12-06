/* Several hardware CTAs on one core.  hw_grid is 4 while the CUDA grid is 8,
 * so the CTA dispatcher has to hand out four CTAs and the software group loop
 * covers the rest of the grid inside each of them.
 *
 * Build: scripts/gpgpu-cc -o <dir> benchmarks/level2/multiBlock/multiBlock.cu
 */

#include <cuda_runtime.h>
#include <stdio.h>
#include <stdlib.h>

#define BS 64

__global__ void multiBlock(const int *in, int *out, int n) {
  int g = blockIdx.x * blockDim.x + threadIdx.x;
  if (g >= n) return;
  /* a pure per-element write, so a group that runs more than once is harmless */
  out[g] = in[g] * 3 + blockIdx.x;
}

int main() {
  const int n = 512;
  size_t size = (size_t)n * sizeof(int);

  int *h_in = (int*)malloc(size);
  int *h_out = (int*)malloc(size);
  if (!h_in || !h_out) return 1;
  for (int i = 0; i < n; ++i) h_in[i] = i * 2 + 1;

  int *d_in = NULL, *d_out = NULL;
  if (cudaMalloc((void**)&d_in, size) != cudaSuccess) return 1;
  if (cudaMalloc((void**)&d_out, size) != cudaSuccess) return 1;
  if (cudaMemcpy(d_in, h_in, size, cudaMemcpyHostToDevice) != cudaSuccess) return 1;

  multiBlock<<<n / BS, BS>>>(d_in, d_out, n);
  if (cudaGetLastError() != cudaSuccess) return 1;
  if (cudaDeviceSynchronize() != cudaSuccess) return 1;

  if (cudaMemcpy(h_out, d_out, size, cudaMemcpyDeviceToHost) != cudaSuccess) return 1;

  int bad = 0;
  for (int g = 0; g < n; ++g) {
    int want = h_in[g] * 3 + (g / BS);
    if (h_out[g] != want) {
      printf("mismatch at %d: got %d want %d\n", g, h_out[g], want);
      ++bad;
    }
  }
  printf("%s\n", bad ? "Test FAILED" : "Test PASSED");

  cudaFree(d_in);
  cudaFree(d_out);
  free(h_in);
  free(h_out);
  return bad ? 1 : 0;
}
