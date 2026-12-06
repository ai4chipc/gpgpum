/* atomicAdd built on a compare-and-swap retry loop.  The result is the plain sum
 * of the inputs, so it is deterministic even though the interleaving is not.
 *
 * Build: scripts/gpgpu-cc -o <dir> benchmarks/level2/atomic_cas/atomic_cas.cu
 */

#include <cuda_runtime.h>
#include <stdio.h>
#include <stdlib.h>

#define BS 32

__global__ void casAdd(int *counter, const int *in, int n) {
  int g = blockIdx.x * blockDim.x + threadIdx.x;
  if (g >= n) return;
  int v = in[g];
  int old = *counter;
  int assumed;
  do {
    assumed = old;
    old = atomicCAS(counter, assumed, assumed + v);
  } while (assumed != old);
}

int main() {
  const int n = 64;
  size_t size = (size_t)n * sizeof(int);

  int *h_in = (int*)malloc(size);
  if (!h_in) return 1;
  int h_counter = 0;
  for (int i = 0; i < n; ++i) h_in[i] = i * 5 + 2;

  int *d_in = NULL, *d_counter = NULL;
  if (cudaMalloc((void**)&d_in, size) != cudaSuccess) return 1;
  if (cudaMalloc((void**)&d_counter, sizeof(int)) != cudaSuccess) return 1;
  if (cudaMemcpy(d_in, h_in, size, cudaMemcpyHostToDevice) != cudaSuccess) return 1;
  if (cudaMemcpy(d_counter, &h_counter, sizeof(int), cudaMemcpyHostToDevice) != cudaSuccess) return 1;

  casAdd<<<n / BS, BS>>>(d_counter, d_in, n);
  if (cudaGetLastError() != cudaSuccess) return 1;
  if (cudaDeviceSynchronize() != cudaSuccess) return 1;

  if (cudaMemcpy(&h_counter, d_counter, sizeof(int), cudaMemcpyDeviceToHost) != cudaSuccess) return 1;

  int want = 0;
  for (int i = 0; i < n; ++i) want += h_in[i];

  int bad = (h_counter != want);
  if (bad) printf("counter: got %d want %d\n", h_counter, want);
  printf("%s\n", bad ? "Test FAILED" : "Test PASSED");

  cudaFree(d_in);
  cudaFree(d_counter);
  free(h_in);
  return bad ? 1 : 0;
}
