/* Row-wise softmax.  The RTL has no exponential unit, so this is the base-2
 * form with integer exponents: e = 2^(max - x).  Restricting the exponent to
 * integers makes every intermediate an exact integer, which is what lets the
 * CPU golden be authoritative without depending on any rounding mode.
 *
 * Build: scripts/gpgpu-cc -o <dir> benchmarks/level3/softmax/softmax.cu
 */

#include <cuda_runtime.h>
#include <stdio.h>
#include <stdlib.h>

#define ROWS 4
#define COLS 64
#define Q10 1024

__global__ void softmax(const int *in, int *out, int cols) {
  __shared__ int s[COLS];
  int t = threadIdx.x;
  int r = blockIdx.x;
  int v = in[r * cols + t];
  s[t] = v;
  __syncthreads();
  for (int h = COLS / 2; h > 0; h >>= 1) {
    if (t < h) {
      int o = s[t + h];
      if (o > s[t]) s[t] = o;
    }
    __syncthreads();
  }
  int e = 1 << (s[0] - v);
  s[t] = e;
  __syncthreads();
  for (int h = COLS / 2; h > 0; h >>= 1) {
    if (t < h) s[t] += s[t + h];
    __syncthreads();
  }
  out[r * cols + t] = (e * Q10) / s[0];
}

int main() {
  const int n = ROWS * COLS;
  size_t size = (size_t)n * sizeof(int);

  int *h_in = (int*)malloc(size);
  int *h_out = (int*)malloc(size);
  if (!h_in || !h_out) return 1;
  for (int i = 0; i < n; ++i) h_in[i] = ((i % COLS) + (i / COLS) * 3) % 16;

  int *d_in = NULL, *d_out = NULL;
  if (cudaMalloc((void**)&d_in, size) != cudaSuccess) return 1;
  if (cudaMalloc((void**)&d_out, size) != cudaSuccess) return 1;
  if (cudaMemcpy(d_in, h_in, size, cudaMemcpyHostToDevice) != cudaSuccess) return 1;

  softmax<<<ROWS, COLS>>>(d_in, d_out, COLS);
  if (cudaGetLastError() != cudaSuccess) return 1;
  if (cudaDeviceSynchronize() != cudaSuccess) return 1;

  if (cudaMemcpy(h_out, d_out, size, cudaMemcpyDeviceToHost) != cudaSuccess) return 1;

  int bad = 0;
  for (int r = 0; r < ROWS; ++r) {
    int m = h_in[r * COLS];
    for (int t = 1; t < COLS; ++t) if (h_in[r * COLS + t] > m) m = h_in[r * COLS + t];
    int sum = 0;
    for (int t = 0; t < COLS; ++t) sum += 1 << (m - h_in[r * COLS + t]);
    for (int t = 0; t < COLS; ++t) {
      int e = 1 << (m - h_in[r * COLS + t]);
      int want = (e * Q10) / sum;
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
