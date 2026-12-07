#!/usr/bin/env python3
"""
EdgeConv - bit-accurate golden model (Python, no dependencies).

Same algorithm as tb/pkg/cnn_ref_model.svh:
    conv3x3 (valid, no padding) + bias -> ReLU -> >> shift -> sat(255) -> [maxpool 2x2]

Usage examples
    python3 cnn_golden.py --demo                       # print a small example
    python3 cnn_golden.py --img in.hex --w 16 --h 8 \
        --kernel 0,-1,0,-1,4,-1,0,-1,0 --bias 0 --shift 0 --pool 0 --out out.hex

Hex files contain one 2-digit pixel per line (raster order), usable with
$readmemh in a directed SystemVerilog test.
"""
import argparse
import random


def conv_relu_quant(img, w, h, kernel, bias, shift):
    """img: flat list (len w*h) of 0..255; kernel: 9 signed ints (row-major)."""
    ow, oh = w - 2, h - 2
    fmap = [[0] * ow for _ in range(oh)]
    for r in range(oh):
        for c in range(ow):
            acc = bias
            for i in range(9):
                acc += kernel[i] * img[(r + i // 3) * w + (c + i % 3)]
            if acc < 0:
                v = 0
            else:
                v = min(acc >> shift, 255)
            fmap[r][c] = v
    return fmap


def maxpool2x2(fmap):
    oh, ow = len(fmap), len(fmap[0])
    return [[max(fmap[2 * r][2 * c], fmap[2 * r][2 * c + 1],
                 fmap[2 * r + 1][2 * c], fmap[2 * r + 1][2 * c + 1])
             for c in range(ow // 2)] for r in range(oh // 2)]


def run(img, w, h, kernel, bias, shift, pool):
    fmap = conv_relu_quant(img, w, h, kernel, bias, shift)
    if pool:
        fmap = maxpool2x2(fmap)
    return [p for row in fmap for p in row]


def main():
    ap = argparse.ArgumentParser(description=__doc__,
                                 formatter_class=argparse.RawDescriptionHelpFormatter)
    ap.add_argument("--img"), ap.add_argument("--out")
    ap.add_argument("--w", type=int, default=8), ap.add_argument("--h", type=int, default=8)
    ap.add_argument("--kernel", default="0,0,0,0,1,0,0,0,0")
    ap.add_argument("--bias", type=int, default=0)
    ap.add_argument("--shift", type=int, default=0)
    ap.add_argument("--pool", type=int, default=0)
    ap.add_argument("--demo", action="store_true")
    a = ap.parse_args()

    kernel = [int(x) for x in a.kernel.split(",")]
    assert len(kernel) == 9 and all(-128 <= k <= 127 for k in kernel)

    if a.demo or not a.img:
        img = [random.randint(0, 255) for _ in range(a.w * a.h)]
    else:
        img = [int(l, 16) for l in open(a.img) if l.strip()]
    assert len(img) == a.w * a.h, "image size does not match --w x --h"

    out = run(img, a.w, a.h, kernel, a.bias, a.shift, a.pool)
    if a.out:
        with open(a.out, "w") as f:
            f.writelines(f"{p:02x}\n" for p in out)
    else:
        print(f"{len(out)} output pixels:", out[:32], "..." if len(out) > 32 else "")


if __name__ == "__main__":
    main()
