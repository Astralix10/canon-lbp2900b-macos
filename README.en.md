# Canon LBP2900B USB for macOS

[Русский](README.md) | [Download driver 1.1.0 and Canon Print Manager 2.0](https://github.com/Astralix10/canon-lbp2900b-macos/releases/tag/v2.0.0) | [A4 test sheet](tests/A4.pdf)

Print over USB from an Apple Silicon Mac with a native arm64 CUPS filter. The driver works without Rosetta, the Canon LBP3000 package or an additional background service.

**Tested on macOS 27.3.** Driver 1.0.1 was tested with a physical LBP2900B. A single A4 sheet printed at 600 dpi. Text, gray levels and corner marks were checked on paper. The print queue lists this model as LBP2900. Its USB name may be Canon CAPT USB Device. The original LBP2900 model has not been tested separately.

## Canon Print Manager 2.0

**Upgrading from 1.x?** Finish any pending jobs, quit the manager, install driver 1.1.0 and replace the app in its existing folder. Keep the queue, USB address and local journal. App 2.0 supports driver 1.0.2 as well. Use driver 1.1.0 for raster measurements from other apps.

- Inspect page borders, review all sides in a thumbnail grid and compare toner adjustments before and after processing.
- Print 2, 4, 6, 8 or 16 pages per side, impose A5 booklets, or print manual duplex with a separate confirmation for the reverse pass.
- Track paper, review cartridge cycles, calibrate yield and export CSV reports. The menu bar widget supports quick access to the queue and test sheet previews. Notifications and daily release checks are opt-in.
- The manager recognizes the generic `Canon CAPT USB Device` by USB identifiers and checks the serial number when the queue specifies one. CUPS alerts appear if reported. The diagnostic panel can resume a paused queue after confirmation.

The new [Cactus CS-Q2612X-MPSXL](https://cactus-russia.ru/catalog/item/2003528/) preset uses a rated yield of 8,000 pages. The app assumes 5% A4 coverage for its estimates. Enter 0 g to track usage as a percentage when the toner weight is unknown. The app estimates remaining toner from print history.

For a new installation, install the USB driver first. For the optional companion app, download `Canon-Print-Manager-2.0-arm64.zip` from the [same release](https://github.com/Astralix10/canon-lbp2900b-macos/releases/tag/v2.0.0), unzip it and move the app to Applications. Its interface is in Russian.

Preview a PDF or image, adjust tone and layout, or open a sample sheet. To send a document from Word to the preview, enable the PDF menu item in the app settings. The app reads available CUPS job counts for the current user. It calculates coverage from black dots for documents opened in the app and reads measured dot counts for external jobs when available. It falls back to an adjustable average. Toner usage and remaining capacity are estimates. Configure cartridge yield and prices before relying on them.

[App source, instructions and tests](CanonPrintManager/README.md)

### Print counters and privacy

After a successful job the 1.1.0 filter stores up to 1,024 small records in `/Library/Application Support/CanonPrintMeter/<uid>` for the console user at install time. Each record contains job ID, timestamps, side count, aggregate black and total dot counts, and the hardware economy flag. The print service owns the private directory. The user can read their counters. No titles, page content or USB serial numbers are stored there. Printing continues if counters are unavailable. See the [CUPS filter documentation](https://openprinting.github.io/cups/doc/api-filter.html).

## A4 borders

Leave scaling at 100% and disable additional fitting. The driver keeps at least 1.35 mm of clearance inside the printable area. It may translate or shrink content near the edges, including scale-sensitive drawings. Physical borderless printing is unsupported. An upgrade from 1.0.1 preserves the local queue and USB address. Finish any pending jobs and reopen the print dialog after installing.

Version 2.0 detected the frame on all 36 reference pages in an offline render. USB and queue readiness were verified on a connected LBP2900B with driver 1.1.0. The updated driver and companion app have yet to be verified on paper.

## Installation

1. Connect the printer by USB, turn it on and load A4 paper.
2. Download `LBP2900B-USB-1.1.0-arm64.pkg`, the app ZIP and `SHA256SUMS.txt` from the [release assets](https://github.com/Astralix10/canon-lbp2900b-macos/releases/tag/v2.0.0).
3. Run `shasum -a 256 -c SHA256SUMS.txt` in the download directory to check both downloads. The checksum verifies file integrity. Both builds lack a Developer ID signature and Apple notarization. If macOS blocks it, [build locally](#build-and-test) and leave system protections enabled.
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

The build produces a package in a fresh temporary directory. The 16 offline tests simulate CUPS side and back channels, compare the decoded Hi-SCoA data against the input raster, and check status handling, fragmented USB replies, invalid input and mismatched devices. They do not install the package or print physical pages.

To test an installed copy, run `./test.sh /Library/Printers/LBP2900BNative/1.1.0`.

## Credits and license

Based on [duy12i1i7's macOS port](https://github.com/duy12i1i7/canon-LBP2900-for-macOS/tree/12953b00c791ad115f3649c6e2efb7e58d413b3d) of [captdriver](https://github.com/mounaiban/captdriver). This adaptation fixes job IDs, fragmented replies, generic Canon USB identification and raster alignment. It adds a separate queue, a localized PPD, installer scripts and an offline test harness.

See [AUTHORS](AUTHORS), the source headers and [GNU GPL v3](COPYING). Provided without warranty. This community project is independent of Canon.
By GPT Astra 6.3 ultra
