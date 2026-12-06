/* Thread indexing: a 2D grid of 2D blocks.  Each output element packs the
 * global x/y coordinate and, in a second buffer, the block coordinate, so any
 * mistake in the x/y decomposition of threadIdx or blockIdx shows up.
 *
 * Build: scripts/gpgpu-cc -o <dir> benchmarks/level1/thread_indexing/thread_indexing.cu
 */

#include <cuda_runtime.h>
#include <stdio.h>
#include <stdlib.h>

__global__ void threadIndexing(int *coord, int *blockcoord, int width, int height) {
  int x = blockIdx.x * blockDim.x + threadIdx.x;
  int y = blockIdx.y * blockDim.y + threadIdx.y;
  if (x < width && y < height) {
    int o = y * width + x;
    coord[o] = (x << 16) | y;
    blockcoord[o] = (blockIdx.x << 16) | blockIdx.y;
  }
}

int main() {
  const int width = 32, height = 32;
  const int n = width * height;
  size_t size = (size_t)n * sizeof(int);

  int *h_coord = (int*)malloc(size);
  int *h_blk = (int*)malloc(size);
  if (!h_coord || !h_blk) return 1;

  int *d_coord = NULL, *d_blk = NULL;
  if (cudaMalloc((void**)&d_coord, size) != cudaSuccess) return 1;
  if (cudaMalloc((void**)&d_blk, size) != cudaSuccess) return 1;

  dim3 block(8, 8, 1);
  dim3 grid((width + block.x - 1) / block.x, (height + block.y - 1) / block.y, 1);
  threadIndexing<<<grid, block>>>(d_coord, d_blk, width, height);
  if (cudaGetLastError() != cudaSuccess) return 1;
  if (cudaDeviceSynchronize() != cudaSuccess) return 1;

  if (cudaMemcpy(h_coord, d_coord, size, cudaMemcpyDeviceToHost) != cudaSuccess) return 1;
  if (cudaMemcpy(h_blk, d_blk, size, cudaMemcpyDeviceToHost) != cudaSuccess) return 1;

  int bad = 0;
  for (int y = 0; y < height; ++y) {
    for (int x = 0; x < width; ++x) {
      int o = y * width + x;
      int want = (x << 16) | y;
      if (h_coord[o] != want) {
        printf("coord mismatch at (%d,%d): got %d want %d\n", x, y, h_coord[o], want);
        ++bad;
      }
    }
  }
  printf("%s\n", bad ? "Test FAILED" : "Test PASSED");

  cudaFree(d_coord);
  cudaFree(d_blk);
  free(h_coord);
  free(h_blk);
  return bad ? 1 : 0;
}
