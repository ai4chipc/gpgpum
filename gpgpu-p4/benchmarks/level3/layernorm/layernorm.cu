/* Row-wise layer normalisation in integers: subtract the row mean, divide by
 * the integer square root of the row variance, and scale by 16.  The square
 * root is an exact integer iteration, so the CPU golden is authoritative.
 *
 * Build: scripts/gpgpu-cc -o <dir> benchmarks/level3/layernorm/layernorm.cu
 */

#include <cuda_runtime.h>
#include <stdio.h>
#include <stdlib.h>

#define ROWS 4
#define COLS 64
#define SCALE 16

__global__ void layernorm(const int *in, int *out, int cols) {
  __shared__ int s[COLS];
  int t = threadIdx.x;
  int r = blockIdx.x;
  int v = in[r * cols + t];
  s[t] = v;
  __syncthreads();
  for (int h = COLS / 2; h > 0; h >>= 1) {
    if (t < h) s[t] += s[t + h];
    __syncthreads();
  }
  int mean = s[0] / cols;
  int dev = v - mean;
  s[t] = dev * dev;
  __syncthreads();
  for (int h = COLS / 2; h > 0; h >>= 1) {
    if (t < h) s[t] += s[t + h];
    __syncthreads();
  }
  int var = s[0] / cols;
  int root = 0;
  for (int i = 0; i < 16; ++i) {
    if ((root + 1) * (root + 1) <= var) ++root;
  }
  int denom = root > 0 ? root : 1;
  out[r * cols + t] = dev * SCALE / denom;
}

int main() {
  const int n = ROWS * COLS;
  size_t size = (size_t)n * sizeof(int);

  int *h_in = (int*)malloc(size);
  int *h_out = (int*)malloc(size);
  if (!h_in || !h_out) return 1;
  for (int i = 0; i < n; ++i) h_in[i] = ((i % COLS) * 3 + (i / COLS) * 5) % 16;

  int *d_in = NULL, *d_out = NULL;
  if (cudaMalloc((void**)&d_in, size) != cudaSuccess) return 1;
  if (cudaMalloc((void**)&d_out, size) != cudaSuccess) return 1;
  if (cudaMemcpy(d_in, h_in, size, cudaMemcpyHostToDevice) != cudaSuccess) return 1;

  layernorm<<<ROWS, COLS>>>(d_in, d_out, COLS);
  if (cudaGetLastError() != cudaSuccess) return 1;
  if (cudaDeviceSynchronize() != cudaSuccess) return 1;

  if (cudaMemcpy(h_out, d_out, size, cudaMemcpyDeviceToHost) != cudaSuccess) return 1;

  int bad = 0;
  for (int r = 0; r < ROWS; ++r) {
    int sum = 0;
    for (int t = 0; t < COLS; ++t) sum += h_in[r * COLS + t];
    int mean = sum / COLS;
    int vsum = 0;
    for (int t = 0; t < COLS; ++t) {
      int d = h_in[r * COLS + t] - mean;
      vsum += d * d;
    }
    int var = vsum / COLS;
    int root = 0;
    for (int i = 0; i < 16; ++i) {
      if ((root + 1) * (root + 1) <= var) ++root;
    }
    int denom = root > 0 ? root : 1;
    for (int t = 0; t < COLS; ++t) {
      int d = h_in[r * COLS + t] - mean;
      int want = d * SCALE / denom;
      if (h_out[r * COLS + t] != want) {
        printf("mismatch at (%d,%d): got %d want %d\n", r, t, h_out[r * COLS + t], want);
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
