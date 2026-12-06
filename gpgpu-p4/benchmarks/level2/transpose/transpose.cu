/* Matrix transpose through __shared__: each block stages an 8x8 tile, synchronises,
 * and writes the transposed tile back, so every element is read back from a
 * location a *different* thread of the same block stored.
 *
 * Build: scripts/gpgpu-cc -o <dir> benchmarks/level2/transpose/transpose.cu
 */

#include <cuda_runtime.h>
#include <stdio.h>
#include <stdlib.h>

#define TS 8
#define W 32
#define H 32

__global__ void transpose(const int *in, int *out, int w, int h) {
  __shared__ int tile[TS][TS];
  int x = blockIdx.x * TS + threadIdx.x;
  int y = blockIdx.y * TS + threadIdx.y;
  if (x < w && y < h) {
    tile[threadIdx.y][threadIdx.x] = in[y * w + x];
  }
  __syncthreads();
  int ox = blockIdx.y * TS + threadIdx.x;
  int oy = blockIdx.x * TS + threadIdx.y;
  if (ox < h && oy < w) {
    out[oy * h + ox] = tile[threadIdx.x][threadIdx.y];
  }
}

int main() {
  const int n = W * H;
  size_t size = (size_t)n * sizeof(int);

  int *h_in = (int*)malloc(size);
  int *h_out = (int*)malloc(size);
  if (!h_in || !h_out) return 1;
  for (int i = 0; i < n; ++i) h_in[i] = i * 7 + 3;

  int *d_in = NULL, *d_out = NULL;
  if (cudaMalloc((void**)&d_in, size) != cudaSuccess) return 1;
  if (cudaMalloc((void**)&d_out, size) != cudaSuccess) return 1;
  if (cudaMemcpy(d_in, h_in, size, cudaMemcpyHostToDevice) != cudaSuccess) return 1;

  dim3 grid(W / TS, H / TS);
  dim3 block(TS, TS);
  transpose<<<grid, block>>>(d_in, d_out, W, H);
  if (cudaGetLastError() != cudaSuccess) return 1;
  if (cudaDeviceSynchronize() != cudaSuccess) return 1;

  if (cudaMemcpy(h_out, d_out, size, cudaMemcpyDeviceToHost) != cudaSuccess) return 1;

  int bad = 0;
  for (int j = 0; j < H; ++j) {
    for (int i = 0; i < W; ++i) {
      int want = h_in[i * W + j];
      if (h_out[j * H + i] != want) {
        printf("mismatch at (%d,%d): got %d want %d\n", j, i, h_out[j * H + i], want);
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
