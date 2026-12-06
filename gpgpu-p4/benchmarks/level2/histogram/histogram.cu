/* Histogram with atomicAdd: 256 threads bump 8 bins concurrently, so a lost
 * update anywhere shows up as a short bin count.
 *
 * Build: scripts/gpgpu-cc -o <dir> benchmarks/level2/histogram/histogram.cu
 */

#include <cuda_runtime.h>
#include <stdio.h>
#include <stdlib.h>

#define NBINS 8
#define BS 64

__global__ void histogram(const int *in, int *bins, int n) {
  int g = blockIdx.x * blockDim.x + threadIdx.x;
  if (g >= n) return;
  int v = in[g];
  if (v < 0) v = -v;
  atomicAdd(&bins[v % NBINS], 1);
}

int main() {
  const int n = 256;
  size_t size = (size_t)n * sizeof(int);
  size_t bsize = (size_t)NBINS * sizeof(int);

  int *h_in = (int*)malloc(size);
  int *h_bins = (int*)malloc(bsize);
  if (!h_in || !h_bins) return 1;
  for (int i = 0; i < n; ++i) h_in[i] = (i * 5 + 1) % 37 - 18;
  for (int i = 0; i < NBINS; ++i) h_bins[i] = 0;

  int *d_in = NULL, *d_bins = NULL;
  if (cudaMalloc((void**)&d_in, size) != cudaSuccess) return 1;
  if (cudaMalloc((void**)&d_bins, bsize) != cudaSuccess) return 1;
  if (cudaMemcpy(d_in, h_in, size, cudaMemcpyHostToDevice) != cudaSuccess) return 1;
  if (cudaMemcpy(d_bins, h_bins, bsize, cudaMemcpyHostToDevice) != cudaSuccess) return 1;

  histogram<<<n / BS, BS>>>(d_in, d_bins, n);
  if (cudaGetLastError() != cudaSuccess) return 1;
  if (cudaDeviceSynchronize() != cudaSuccess) return 1;

  if (cudaMemcpy(h_bins, d_bins, bsize, cudaMemcpyDeviceToHost) != cudaSuccess) return 1;

  int want[NBINS];
  for (int i = 0; i < NBINS; ++i) want[i] = 0;
  for (int i = 0; i < n; ++i) {
    int v = h_in[i];
    if (v < 0) v = -v;
    want[v % NBINS]++;
  }

  int bad = 0;
  for (int i = 0; i < NBINS; ++i) {
    if (h_bins[i] != want[i]) {
      printf("bin %d: got %d want %d\n", i, h_bins[i], want[i]);
      ++bad;
    }
  }
  printf("%s\n", bad ? "Test FAILED" : "Test PASSED");

  cudaFree(d_in);
  cudaFree(d_bins);
  free(h_in);
  free(h_bins);
  return bad ? 1 : 0;
}
