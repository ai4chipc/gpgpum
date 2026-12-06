/* Memory copy: a rotated byte copy, which exercises sub-word loads and stores
 * as well as a non-identity address mapping.
 *
 * Build: scripts/gpgpu-cc -o <dir> benchmarks/level1/memcopy/memcopy.cu
 */

#include <cuda_runtime.h>
#include <stdio.h>
#include <stdlib.h>

__global__ void memCopy(const unsigned char *src, unsigned char *dst,
                        int n, int shift) {
  int i = blockDim.x * blockIdx.x + threadIdx.x;
  if (i < n) {
    dst[i] = src[(i + shift) % n];
  }
}

int main() {
  const int n = 512;
  const int shift = 37;

  unsigned char *h_src = (unsigned char*)malloc(n);
  unsigned char *h_dst = (unsigned char*)malloc(n);
  if (!h_src || !h_dst) return 1;
  for (int i = 0; i < n; ++i) {
    h_src[i] = (unsigned char)((i * 7 + 3) & 0xFF);
  }

  unsigned char *d_src = NULL, *d_dst = NULL;
  if (cudaMalloc((void**)&d_src, n) != cudaSuccess) return 1;
  if (cudaMalloc((void**)&d_dst, n) != cudaSuccess) return 1;
  if (cudaMemcpy(d_src, h_src, n, cudaMemcpyHostToDevice) != cudaSuccess) return 1;

  memCopy<<<n / 32, 32>>>(d_src, d_dst, n, shift);
  if (cudaGetLastError() != cudaSuccess) return 1;
  if (cudaDeviceSynchronize() != cudaSuccess) return 1;

  if (cudaMemcpy(h_dst, d_dst, n, cudaMemcpyDeviceToHost) != cudaSuccess) return 1;

  int bad = 0;
  for (int i = 0; i < n; ++i) {
    unsigned char want = h_src[(i + shift) % n];
    if (h_dst[i] != want) {
      printf("mismatch at %d: got %u want %u\n", i, h_dst[i], want);
      ++bad;
    }
  }
  printf("%s\n", bad ? "Test FAILED" : "Test PASSED");

  cudaFree(d_src);
  cudaFree(d_dst);
  free(h_src);
  free(h_dst);
  return bad ? 1 : 0;
}
