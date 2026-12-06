/* Parallel reduction: a tree reduction inside each block using shared memory and
 * __syncthreads(), one partial sum per block.
 *
 * The block is 64 threads, i.e. two warps, so every __syncthreads() really has
 * to wait for a second warp rather than being satisfied by the issuing warp.
 *
 * Build: scripts/gpgpu-cc -o <dir> benchmarks/level2/reduction/reduction.cu
 */

#include <cuda_runtime.h>
#include <stdio.h>
#include <stdlib.h>

#define BS 64

__global__ void reduceSum(const int *in, int *out, int n) {
  __shared__ int sdata[BS];
  int t = threadIdx.x;
  int g = blockIdx.x * BS + t;
  sdata[t] = (g < n) ? in[g] : 0;
  __syncthreads();
  for (int s = BS / 2; s > 0; s >>= 1) {
    if (t < s) {
      sdata[t] += sdata[t + s];
    }
    __syncthreads();
  }
  if (t == 0) {
    out[blockIdx.x] = sdata[0];
  }
}

int main() {
  const int n = 256;
  const int nblocks = n / BS;
  size_t size = (size_t)n * sizeof(int);

  int *h_in = (int*)malloc(size);
  int *h_out = (int*)malloc((size_t)nblocks * sizeof(int));
  if (!h_in || !h_out) return 1;
  for (int i = 0; i < n; ++i) h_in[i] = i + 1;

  int *d_in = NULL, *d_out = NULL;
  if (cudaMalloc((void**)&d_in, size) != cudaSuccess) return 1;
  if (cudaMalloc((void**)&d_out, (size_t)nblocks * sizeof(int)) != cudaSuccess) return 1;
  if (cudaMemcpy(d_in, h_in, size, cudaMemcpyHostToDevice) != cudaSuccess) return 1;

  reduceSum<<<nblocks, BS>>>(d_in, d_out, n);
  if (cudaGetLastError() != cudaSuccess) return 1;
  if (cudaDeviceSynchronize() != cudaSuccess) return 1;

  if (cudaMemcpy(h_out, d_out, (size_t)nblocks * sizeof(int),
                 cudaMemcpyDeviceToHost) != cudaSuccess) return 1;

  int bad = 0;
  for (int b = 0; b < nblocks; ++b) {
    int want = 0;
    for (int t = 0; t < BS; ++t) want += h_in[b * BS + t];
    if (h_out[b] != want) {
      printf("mismatch in block %d: got %d want %d\n", b, h_out[b], want);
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
