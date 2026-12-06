/* SAXPY: y := a * x + y, the second level-1 benchmark.
 *
 * Build: scripts/gpgpu-cc -o <dir> benchmarks/level1/saxpy/saxpy.cu
 */

#include <cuda_runtime.h>
#include <stdio.h>
#include <stdlib.h>

__global__ void saxpy(float a, const float *x, float *y, int n) {
  int i = blockDim.x * blockIdx.x + threadIdx.x;
  if (i < n) {
    y[i] = a * x[i] + y[i];
  }
}

int main() {
  const int n = 256;
  const float a = 2.0f;
  size_t size = (size_t)n * sizeof(float);

  float *h_x = (float*)malloc(size);
  float *h_y = (float*)malloc(size);
  if (!h_x || !h_y) return 1;
  for (int i = 0; i < n; ++i) {
    h_x[i] = i * 0.5f;
    h_y[i] = 100.0f - i * 0.25f;
  }

  float *d_x = NULL, *d_y = NULL;
  if (cudaMalloc((void**)&d_x, size) != cudaSuccess) return 1;
  if (cudaMalloc((void**)&d_y, size) != cudaSuccess) return 1;
  if (cudaMemcpy(d_x, h_x, size, cudaMemcpyHostToDevice) != cudaSuccess) return 1;
  if (cudaMemcpy(d_y, h_y, size, cudaMemcpyHostToDevice) != cudaSuccess) return 1;

  saxpy<<<n / 32, 32>>>(a, d_x, d_y, n);
  if (cudaGetLastError() != cudaSuccess) return 1;
  if (cudaDeviceSynchronize() != cudaSuccess) return 1;

  if (cudaMemcpy(h_y, d_y, size, cudaMemcpyDeviceToHost) != cudaSuccess) return 1;

  int bad = 0;
  for (int i = 0; i < n; ++i) {
    float want = a * (i * 0.5f) + (100.0f - i * 0.25f);
    if (h_y[i] != want) {
      printf("mismatch at %d: got %f want %f\n", i, h_y[i], want);
      ++bad;
    }
  }
  printf("%s\n", bad ? "Test FAILED" : "Test PASSED");

  cudaFree(d_x);
  cudaFree(d_y);
  free(h_x);
  free(h_y);
  return bad ? 1 : 0;
}
