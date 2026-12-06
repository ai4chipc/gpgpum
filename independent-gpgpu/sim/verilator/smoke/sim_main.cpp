// SPDX-License-Identifier: MIT
// C++ testbench for the counter4 smoke test.
//
// Drives the Verilated model and checks the expected count sequence.
// Exits with 0 on success, 1 on any mismatch.

#include "Vcounter4.h"
#include "verilated.h"

#include <cstdio>

static int g_failures = 0;

static void check(unsigned long long step, unsigned expected, unsigned got) {
    if (expected != got) {
        std::printf("FAIL step %llu: count=%u, expected=%u\n", step, got, expected);
        ++g_failures;
    } else {
        std::printf("ok   step %llu: count=%u\n", step, got);
    }
}

int main(int argc, char** argv) {
    Verilated::commandArgs(argc, argv);

    Vcounter4* dut = new Vcounter4;

    dut->clk = 0;
    dut->rst_n = 0;
    dut->en = 0;

    // ---- reset phase: two clock edges with rst_n low ------------------
    for (int i = 0; i < 2; ++i) {
        dut->clk = 1;
        dut->eval();
        dut->clk = 0;
        dut->eval();
    }
    check(0, 0, dut->count);

    // ---- release reset, keep 'en' low: count must stay 0 ---------------
    dut->rst_n = 1;
    dut->en = 0;
    for (int i = 0; i < 3; ++i) {
        dut->clk = 1;
        dut->eval();
        dut->clk = 0;
        dut->eval();
    }
    check(1, 0, dut->count);

    // ---- counting phase: 1,2,...,15,0,1 -------------------------------
    dut->en = 1;
    unsigned expected = 0;
    unsigned long long step = 2;
    for (unsigned i = 0; i < 17; ++i) {
        dut->clk = 1;
        dut->eval();
        dut->clk = 0;
        dut->eval();
        expected = (expected + 1) & 0xfu;
        check(step++, expected, dut->count);
    }

    dut->final();
    delete dut;

    if (g_failures) {
        std::printf("SMOKE TEST FAILED (%d mismatches)\n", g_failures);
        return 1;
    }
    std::printf("SMOKE TEST PASSED\n");
    return 0;
}
