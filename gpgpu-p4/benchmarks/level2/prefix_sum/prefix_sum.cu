/* Prefix sum: an inclusive Hillis-Steele scan inside each block.
 *
 * Every step reads elements a different thread wrote in the previous step, so
 * the two __syncthreads() per iteration are load bearing.
 *
 * Build: scripts/gpgpu-cc -o <dir> benchmarks/level2/prefix_sum/prefix_sum.cu
 */

#include <cuda_runtime.h>
#include <stdio.h>
#include <stdlib.h>

#define BS 64

__global__ void prefixSum(const int *in, int *out, int n) {
  __shared__ int sdata[BS];
  int t = threadIdx.x;
  int g = blockIdx.x * BS + t;
  sdata[t] = (g < n) ? in[g] : 0;
  __syncthreads();
  for (int s = 1; s < BS; s <<= 1) {
    int v = 0;
    if (t >= s) {
      v = sdata[t - s];
    }
    __syncthreads();
    sdata[t] += v;
    __syncthreads();
  }
  if (g < n) {
    out[g] = sdata[t];
  }
}

int main() {
  const int n = 256;
  const int nblocks = n / BS;
  size_t size = (size_t)n * sizeof(int);

  int *h_in = (int*)malloc(size);
  int *h_out = (int*)malloc(size);
  if (!h_in || !h_out) return 1;
  for (int i = 0; i < n; ++i) h_in[i] = (i % 7) + 1;

  int *d_in = NULL, *d_out = NULL;
  if (cudaMalloc((void**)&d_in, size) != cudaSuccess) return 1;
  if (cudaMalloc((void**)&d_out, size) != cudaSuccess) return 1;
  if (cudaMemcpy(d_in, h_in, size, cudaMemcpyHostToDevice) != cudaSuccess) return 1;

  prefixSum<<<nblocks, BS>>>(d_in, d_out, n);
  if (cudaGetLastError() != cudaSuccess) return 1;
  if (cudaDeviceSynchronize() != cudaSuccess) return 1;

  if (cudaMemcpy(h_out, d_out, size, cudaMemcpyDeviceToHost) != cudaSuccess) return 1;

  int bad = 0;
  for (int b = 0; b < nblocks; ++b) {
    int acc = 0;
    for (int t = 0; t < BS; ++t) {
      acc += h_in[b * BS + t];
      if (h_out[b * BS + t] != acc) {
        printf("mismatch at %d: got %d want %d\n", b * BS + t, h_out[b * BS + t], acc);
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
