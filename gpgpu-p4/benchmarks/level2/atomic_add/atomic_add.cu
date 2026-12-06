/* atomicAdd onto a single counter: every thread of every warp updates the same
 * address, so the final sum is only right if no update is lost.
 *
 * Build: scripts/gpgpu-cc -o <dir> benchmarks/level2/atomic_add/atomic_add.cu
 */

#include <cuda_runtime.h>
#include <stdio.h>
#include <stdlib.h>

#define BS 64

__global__ void atomicAddKernel(const int *in, int *acc, int n) {
  int g = blockIdx.x * blockDim.x + threadIdx.x;
  if (g >= n) return;
  atomicAdd(acc, in[g]);
}

int main() {
  const int n = 256;
  size_t size = (size_t)n * sizeof(int);

  int *h_in = (int*)malloc(size);
  if (!h_in) return 1;
  int h_acc = 0;
  for (int i = 0; i < n; ++i) h_in[i] = i * 3 + 1;

  int *d_in = NULL, *d_acc = NULL;
  if (cudaMalloc((void**)&d_in, size) != cudaSuccess) return 1;
  if (cudaMalloc((void**)&d_acc, sizeof(int)) != cudaSuccess) return 1;
  if (cudaMemcpy(d_in, h_in, size, cudaMemcpyHostToDevice) != cudaSuccess) return 1;
  if (cudaMemcpy(d_acc, &h_acc, sizeof(int), cudaMemcpyHostToDevice) != cudaSuccess) return 1;

  atomicAddKernel<<<n / BS, BS>>>(d_in, d_acc, n);
  if (cudaGetLastError() != cudaSuccess) return 1;
  if (cudaDeviceSynchronize() != cudaSuccess) return 1;

  if (cudaMemcpy(&h_acc, d_acc, sizeof(int), cudaMemcpyDeviceToHost) != cudaSuccess) return 1;

  int want = 0;
  for (int i = 0; i < n; ++i) want += h_in[i];

  int bad = (h_acc != want);
  if (bad) printf("counter: got %d want %d\n", h_acc, want);
  printf("%s\n", bad ? "Test FAILED" : "Test PASSED");

  cudaFree(d_in);
  cudaFree(d_acc);
  free(h_in);
  return bad ? 1 : 0;
}
