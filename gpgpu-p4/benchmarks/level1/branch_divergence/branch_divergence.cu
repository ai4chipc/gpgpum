/* Branch divergence: a three-way branch on the low bits of the input, so the
 * threads of one warp take different paths and must reconverge.
 *
 * Build: scripts/gpgpu-cc -o <dir> benchmarks/level1/branch_divergence/branch_divergence.cu
 */

#include <cuda_runtime.h>
#include <stdio.h>
#include <stdlib.h>

__global__ void branchDivergence(const int *a, int *out, int n) {
  int i = blockDim.x * blockIdx.x + threadIdx.x;
  if (i >= n) return;
  int v = a[i];
  if (v & 1) {
    out[i] = v * 3 + 1;
  } else if (v & 2) {
    out[i] = v / 2;
  } else {
    out[i] = -v;
  }
}

int main() {
  const int n = 256;
  size_t size = (size_t)n * sizeof(int);

  int *h_a = (int*)malloc(size);
  int *h_o = (int*)malloc(size);
  if (!h_a || !h_o) return 1;
  for (int i = 0; i < n; ++i) {
    h_a[i] = i * 5 + (i % 3);
  }

  int *d_a = NULL, *d_o = NULL;
  if (cudaMalloc((void**)&d_a, size) != cudaSuccess) return 1;
  if (cudaMalloc((void**)&d_o, size) != cudaSuccess) return 1;
  if (cudaMemcpy(d_a, h_a, size, cudaMemcpyHostToDevice) != cudaSuccess) return 1;

  branchDivergence<<<n / 32, 32>>>(d_a, d_o, n);
  if (cudaGetLastError() != cudaSuccess) return 1;
  if (cudaDeviceSynchronize() != cudaSuccess) return 1;

  if (cudaMemcpy(h_o, d_o, size, cudaMemcpyDeviceToHost) != cudaSuccess) return 1;

  int bad = 0;
  for (int i = 0; i < n; ++i) {
    int v = h_a[i];
    int want;
    if (v & 1) want = v * 3 + 1;
    else if (v & 2) want = v / 2;
    else want = -v;
    if (h_o[i] != want) {
      printf("mismatch at %d: got %d want %d\n", i, h_o[i], want);
      ++bad;
    }
  }
  printf("%s\n", bad ? "Test FAILED" : "Test PASSED");

  cudaFree(d_a);
  cudaFree(d_o);
  free(h_a);
  free(h_o);
  return bad ? 1 : 0;
}
