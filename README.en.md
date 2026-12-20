# Canon LBP2900B USB for macOS

[Русский](README.md) | [Download v1.0.1](https://github.com/Astralix10/canon-lbp2900b-macos/releases/tag/v1.0.1) | [A4 test sheet](tests/A4.pdf)

Print over USB from an Apple Silicon Mac with a native arm64 CUPS filter. The driver works without Rosetta, the Canon LBP3000 package or an additional background service.

**Tested on macOS 27.3** with a physical LBP2900B. A single A4 sheet printed at 600 dpi. Text, gray levels and corner marks were checked on paper. This unit identifies itself as LBP2900. The original LBP2900 model has not been tested separately.

## Installation

1. Connect the printer by USB, turn it on and load A4 paper.
2. Download `LBP2900B-USB-1.0.1-arm64.pkg` and `SHA256SUMS` from the [release assets](https://github.com/Astralix10/canon-lbp2900b-macos/releases/tag/v1.0.1).
3. Run `shasum -a 256 -c SHA256SUMS` in the download directory to check the file. The checksum verifies file integrity. The package has no Developer ID signature or Apple notarization. If macOS blocks it, [build locally](#build-and-test) and leave system protections enabled.
4. Open the package and approve installation. Choose **Canon LBP2900B USB** in the print dialog. Print the [test sheet](tests/A4.pdf) at 100% scale and check that all four corner marks are visible and the ruler measures 100 mm.
5. To make this queue the default, choose it under System Settings > Printers & Scanners > Default printer.

The installer creates a separate local queue named `LBP2900B_USB`. It preserves your previous queue, default printer and Canon startup settings. An old Canon monitor may still trigger a Rosetta warning. Avoid sending jobs to both queues at once.

If a queue named `Canon_LBP2900` contains a serial number, the installer uses it first. Otherwise, it looks for exactly one USB-connected LBP2900 or LBP2900B. Check the previous serial if you changed printers. Redact serial numbers from public issue reports.

## Scope

- Monochrome printing at 600 dpi. The default is A4 plain paper. The PPD also offers toner saving, media selection and manual duplex.
- The build targets macOS 14 and later on Apple Silicon. Only macOS 27.3 has been tested. Compatibility with macOS 28 remains unverified. Requires PPD support, the macOS rasterizer and bidirectional CUPS USB transport.
- Multiple pages and out-of-paper recovery have been tested in simulation. Special media and manual duplex have not been verified on paper.

If printing stops, check paper, cable and queue status with `lpstat -p LBP2900B_USB`. Check the output tray before retrying.

## Build and test

Use an Apple Silicon Mac with Xcode Command Line Tools and Python 3. Run these commands from the repository root.

```sh
BUILD_DIR=$(./build.sh | tail -n 1)
./test.sh "$BUILD_DIR/payload"
echo "$BUILD_DIR"
```

The build produces a package in a fresh temporary directory. The 12 offline tests simulate CUPS side and back channels, compare the decoded Hi-SCoA data against the input raster, and check status handling, fragmented USB replies, invalid input and mismatched devices. They do not install the package or print physical pages.

To test an installed copy, run `./test.sh /Library/Printers/LBP2900BNative/1.0.1`.

## Credits and license

Based on [duy12i1i7's macOS port](https://github.com/duy12i1i7/canon-LBP2900-for-macOS/tree/12953b00c791ad115f3649c6e2efb7e58d413b3d) of [captdriver](https://github.com/mounaiban/captdriver). This adaptation fixes job IDs, fragmented replies, generic Canon USB identification and raster alignment. It adds a separate queue, a localized PPD, installer scripts and an offline test harness.

See [AUTHORS](AUTHORS), the source headers and [GNU GPL v3](COPYING). Provided without warranty. This community project is independent of Canon.
By GPT Astra 6.3 ultra
