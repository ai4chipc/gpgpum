/* FP32 arithmetic: multiply, add and subtract in single precision.
 *
 * The inputs are multiples of 1/8 with small magnitudes, so every intermediate
 * is exactly representable in binary32 and the result does not depend on the
 * evaluation order.
 *
 * Build: scripts/gpgpu-cc -o <dir> benchmarks/level1/fp32_arith/fp32_arith.cu
 */

#include <cuda_runtime.h>
#include <stdio.h>
#include <stdlib.h>

__global__ void fp32Arith(const float *a, const float *b, const float *c,
                          float *out, int n) {
  int i = blockDim.x * blockIdx.x + threadIdx.x;
  if (i < n) {
    out[i] = a[i] * b[i] + c[i] - a[i];
  }
}

int main() {
  const int n = 256;
  size_t size = (size_t)n * sizeof(float);

  float *h_a = (float*)malloc(size);
  float *h_b = (float*)malloc(size);
  float *h_c = (float*)malloc(size);
  float *h_o = (float*)malloc(size);
  if (!h_a || !h_b || !h_c || !h_o) return 1;
  for (int i = 0; i < n; ++i) {
    h_a[i] = i * 0.5f;
    h_b[i] = 2.0f + i * 0.25f;
    h_c[i] = 1.0f + i * 0.125f;
  }

  float *d_a = NULL, *d_b = NULL, *d_c = NULL, *d_o = NULL;
  if (cudaMalloc((void**)&d_a, size) != cudaSuccess) return 1;
  if (cudaMalloc((void**)&d_b, size) != cudaSuccess) return 1;
  if (cudaMalloc((void**)&d_c, size) != cudaSuccess) return 1;
  if (cudaMalloc((void**)&d_o, size) != cudaSuccess) return 1;
  if (cudaMemcpy(d_a, h_a, size, cudaMemcpyHostToDevice) != cudaSuccess) return 1;
  if (cudaMemcpy(d_b, h_b, size, cudaMemcpyHostToDevice) != cudaSuccess) return 1;
  if (cudaMemcpy(d_c, h_c, size, cudaMemcpyHostToDevice) != cudaSuccess) return 1;

  fp32Arith<<<n / 32, 32>>>(d_a, d_b, d_c, d_o, n);
  if (cudaGetLastError() != cudaSuccess) return 1;
  if (cudaDeviceSynchronize() != cudaSuccess) return 1;

  if (cudaMemcpy(h_o, d_o, size, cudaMemcpyDeviceToHost) != cudaSuccess) return 1;

  int bad = 0;
  for (int i = 0; i < n; ++i) {
    float want = h_a[i] * h_b[i] + h_c[i] - h_a[i];
    if (h_o[i] != want) {
      printf("mismatch at %d: got %f want %f\n", i, h_o[i], want);
      ++bad;
    }
  }
  printf("%s\n", bad ? "Test FAILED" : "Test PASSED");

  cudaFree(d_a);
  cudaFree(d_b);
  cudaFree(d_c);
  cudaFree(d_o);
  free(h_a);
  free(h_b);
  free(h_c);
  free(h_o);
  return bad ? 1 : 0;
}
