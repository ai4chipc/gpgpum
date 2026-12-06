/* Integer arithmetic: multiply, add, shift, xor and a signed remainder.
 *
 * Build: scripts/gpgpu-cc -o <dir> benchmarks/level1/int_arith/int_arith.cu
 */

#include <cuda_runtime.h>
#include <stdio.h>
#include <stdlib.h>

__global__ void intArith(const int *a, const int *b, int *c, int n) {
  int i = blockDim.x * blockIdx.x + threadIdx.x;
  if (i < n) {
    int x = a[i];
    int y = b[i];
    c[i] = ((x * 3 + y) ^ (x >> 2)) + (y % 7);
  }
}

int main() {
  const int n = 256;
  size_t size = (size_t)n * sizeof(int);

  int *h_a = (int*)malloc(size);
  int *h_b = (int*)malloc(size);
  int *h_c = (int*)malloc(size);
  if (!h_a || !h_b || !h_c) return 1;
  for (int i = 0; i < n; ++i) {
    h_a[i] = i * 7 + 1;
    h_b[i] = 1000 - i * 3;
  }

  int *d_a = NULL, *d_b = NULL, *d_c = NULL;
  if (cudaMalloc((void**)&d_a, size) != cudaSuccess) return 1;
  if (cudaMalloc((void**)&d_b, size) != cudaSuccess) return 1;
  if (cudaMalloc((void**)&d_c, size) != cudaSuccess) return 1;
  if (cudaMemcpy(d_a, h_a, size, cudaMemcpyHostToDevice) != cudaSuccess) return 1;
  if (cudaMemcpy(d_b, h_b, size, cudaMemcpyHostToDevice) != cudaSuccess) return 1;

  intArith<<<n / 32, 32>>>(d_a, d_b, d_c, n);
  if (cudaGetLastError() != cudaSuccess) return 1;
  if (cudaDeviceSynchronize() != cudaSuccess) return 1;

  if (cudaMemcpy(h_c, d_c, size, cudaMemcpyDeviceToHost) != cudaSuccess) return 1;

  int bad = 0;
  for (int i = 0; i < n; ++i) {
    int x = h_a[i], y = h_b[i];
    int want = ((x * 3 + y) ^ (x >> 2)) + (y % 7);
    if (h_c[i] != want) {
      printf("mismatch at %d: got %d want %d\n", i, h_c[i], want);
      ++bad;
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
