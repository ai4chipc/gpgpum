/* Direct 2D convolution: one thread per output pixel, no shared memory.
 *
 * Build: scripts/gpgpu-cc -o <dir> benchmarks/level3/conv2d/conv2d.cu
 */

#include <cuda_runtime.h>
#include <stdio.h>
#include <stdlib.h>

#define IN 8
#define K 3
#define OUT (IN - K + 1)

__global__ void conv2d(const int *in, const int *kw, int *out, int w) {
  int idx = threadIdx.x;
  if (idx < OUT * OUT) {
    int oy = idx / OUT;
    int ox = idx % OUT;
    int acc = 0;
    for (int ky = 0; ky < K; ++ky) {
      for (int kx = 0; kx < K; ++kx) {
        acc += in[(oy + ky) * w + (ox + kx)] * kw[ky * K + kx];
      }
    }
    out[idx] = acc;
  }
}

int main() {
  const int in_elems = IN * IN;
  const int out_elems = OUT * OUT;
  size_t in_size = (size_t)in_elems * sizeof(int);
  size_t kw_size = (size_t)(K * K) * sizeof(int);
  size_t out_size = (size_t)out_elems * sizeof(int);

  int *h_in = (int*)malloc(in_size);
  int *h_kw = (int*)malloc(kw_size);
  int *h_out = (int*)malloc(out_size);
  if (!h_in || !h_kw || !h_out) return 1;
  for (int i = 0; i < in_elems; ++i) h_in[i] = (i % 9) + 1;
  for (int i = 0; i < K * K; ++i) h_kw[i] = (i % 4) + 1;

  int *d_in = NULL, *d_kw = NULL, *d_out = NULL;
  if (cudaMalloc((void**)&d_in, in_size) != cudaSuccess) return 1;
  if (cudaMalloc((void**)&d_kw, kw_size) != cudaSuccess) return 1;
  if (cudaMalloc((void**)&d_out, out_size) != cudaSuccess) return 1;
  if (cudaMemcpy(d_in, h_in, in_size, cudaMemcpyHostToDevice) != cudaSuccess) return 1;
  if (cudaMemcpy(d_kw, h_kw, kw_size, cudaMemcpyHostToDevice) != cudaSuccess) return 1;

  conv2d<<<1, 64>>>(d_in, d_kw, d_out, IN);
  if (cudaGetLastError() != cudaSuccess) return 1;
  if (cudaDeviceSynchronize() != cudaSuccess) return 1;

  if (cudaMemcpy(h_out, d_out, out_size, cudaMemcpyDeviceToHost) != cudaSuccess) return 1;

  int bad = 0;
  for (int idx = 0; idx < out_elems; ++idx) {
    int oy = idx / OUT, ox = idx % OUT;
    int want = 0;
    for (int ky = 0; ky < K; ++ky)
      for (int kx = 0; kx < K; ++kx)
        want += h_in[(oy + ky) * IN + (ox + kx)] * h_kw[ky * K + kx];
    if (h_out[idx] != want) {
      printf("mismatch at %d: got %d want %d\n", idx, h_out[idx], want);
      ++bad;
    }
  }
  printf("%s\n", bad ? "Test FAILED" : "Test PASSED");

  cudaFree(d_in);
  cudaFree(d_kw);
  cudaFree(d_out);
  free(h_in);
  free(h_kw);
  free(h_out);
  return bad ? 1 : 0;
}
