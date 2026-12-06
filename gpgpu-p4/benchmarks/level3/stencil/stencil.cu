/* Two Jacobi iterations of a 5-point stencil on an 8x8 interior with a one
 * cell halo.  The two iterations ping-pong between two global buffers, so the
 * __syncthreads() between them is load bearing: without it a thread could read
 * a neighbour the previous iteration had already overwritten.
 *
 * Build: scripts/gpgpu-cc -o <dir> benchmarks/level3/stencil/stencil.cu
 */

#include <cuda_runtime.h>
#include <stdio.h>
#include <stdlib.h>

#define W 8
#define HW 10

__global__ void stencil(int *a, int *b, int *out, int w, int hw) {
  // w is the interior width (one thread per interior cell) and hw is the row
  // stride of the halo'd buffers; they differ by the one cell of border.
  int idx = threadIdx.x;
  int y = idx / w;
  int x = idx % w;
  int c = (y + 1) * hw + (x + 1);

  b[c] = a[c] * 4 - a[c - hw] - a[c + hw] - a[c - 1] - a[c + 1];
  __syncthreads();
  a[c] = b[c] * 4 - b[c - hw] - b[c + hw] - b[c - 1] - b[c + 1];
  __syncthreads();
  out[idx] = a[c];
}

int main() {
  const int cells = HW * HW;
  const int interior = W * W;
  size_t cell_size = (size_t)cells * sizeof(int);
  size_t out_size = (size_t)interior * sizeof(int);

  int *h_a = (int*)malloc(cell_size);
  int *h_b = (int*)malloc(cell_size);
  int *h_out = (int*)malloc(out_size);
  if (!h_a || !h_b || !h_out) return 1;
  for (int i = 0; i < cells; ++i) h_a[i] = (i % 13) + 1;
  for (int i = 0; i < cells; ++i) h_b[i] = h_a[i];

  int *d_a = NULL, *d_b = NULL, *d_out = NULL;
  if (cudaMalloc((void**)&d_a, cell_size) != cudaSuccess) return 1;
  if (cudaMalloc((void**)&d_b, cell_size) != cudaSuccess) return 1;
  if (cudaMalloc((void**)&d_out, out_size) != cudaSuccess) return 1;
  if (cudaMemcpy(d_a, h_a, cell_size, cudaMemcpyHostToDevice) != cudaSuccess) return 1;
  if (cudaMemcpy(d_b, h_b, cell_size, cudaMemcpyHostToDevice) != cudaSuccess) return 1;

  stencil<<<1, W * W>>>(d_a, d_b, d_out, W, HW);
  if (cudaGetLastError() != cudaSuccess) return 1;
  if (cudaDeviceSynchronize() != cudaSuccess) return 1;

  if (cudaMemcpy(h_out, d_out, out_size, cudaMemcpyDeviceToHost) != cudaSuccess) return 1;

  int want_a[HW * HW], want_b[HW * HW];
  for (int i = 0; i < cells; ++i) { want_a[i] = h_a[i]; want_b[i] = h_a[i]; }
  for (int y = 0; y < W; ++y) {
    for (int x = 0; x < W; ++x) {
      int c = (y + 1) * HW + (x + 1);
      want_b[c] = want_a[c] * 4 - want_a[c - HW] - want_a[c + HW]
                - want_a[c - 1] - want_a[c + 1];
    }
  }
  for (int y = 0; y < W; ++y) {
    for (int x = 0; x < W; ++x) {
      int c = (y + 1) * HW + (x + 1);
      want_a[c] = want_b[c] * 4 - want_b[c - HW] - want_b[c + HW]
                - want_b[c - 1] - want_b[c + 1];
    }
  }

  int bad = 0;
  for (int idx = 0; idx < interior; ++idx) {
    int y = idx / W, x = idx % W;
    int want = want_a[(y + 1) * HW + (x + 1)];
    if (h_out[idx] != want) {
      printf("mismatch at %d: got %d want %d\n", idx, h_out[idx], want);
      ++bad;
    }
  }
  printf("%s\n", bad ? "Test FAILED" : "Test PASSED");

  cudaFree(d_a);
  cudaFree(d_b);
  cudaFree(d_out);
  free(h_a);
  free(h_b);
  free(h_out);
  return bad ? 1 : 0;
}
