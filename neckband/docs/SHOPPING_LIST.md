# Neckband v0 Shopping List

Prices are approximate, taken from store listings in early Dec 2026. Check each page before ordering, since stock and prices move.
The printer isn't included.

## 1. Electronics (order tonight)

| ✓ | Qty | Item | Why | Link | ~Price |
|---|-----|------|-----|------|--------|
| ☐ | 2 | **Seeed XIAO ESP32S3 Sense** (the standard version, *not* "Pre-Soldered") | Brain, camera, mic, Bluetooth, battery charger. Buy 2: one spare in case of a soldering accident. | [Seeed](https://www.seeedstudio.com/XIAO-ESP32S3-Sense-p-5639.html) · [DigiKey](https://www.digikey.com/en/products/detail/seeed-technology-co-ltd/113991115/18724504) | $14–21 each |
| ☐ | 2 | **Adafruit LiPo 3.7 V 500 mAh** (#1578), with built-in protection circuit | Power. 29×36×4.75 mm, 10.5 g. The spare lets you swap while one charges. | [Adafruit](https://www.adafruit.com/product/1578) | ~$8 each |
| ☐ | 3 | **JST PH 2-pin cable, male header, 200 mm** (#3814) | Solder to the XIAO's battery pads so the battery **plugs in** instead of being soldered | [Adafruit](https://www.adafruit.com/product/3814) | $0.75 each |
| ☐ | 1 | **JST PH extension with on/off switch** (#3064) (optional, recommended) | A power switch for bench testing (the XIAO has none) | [Adafruit](https://www.adafruit.com/product/3064) | ~$3 |
| ☐ | 1 | **6 mm tactile buttons, soft silicone top** (#4183, 20-pack) | The "talk" button on the battery pod | [Adafruit](https://www.adafruit.com/product/4183) | ~$5 |
| ☐ | 1 | **Silicone-cover stranded wire, 26 AWG** (#1970 multi-color, or single colors like #1877 red) | Super-flexible wire that runs through the band. It's 1.4 mm thick, and the CAD groove is sized for it. | [Adafruit multi-color](https://www.adafruit.com/product/1970) · [red](https://www.adafruit.com/product/1877) · [white](https://www.adafruit.com/product/1882) | ~$3–15 |
| ☐ | 1 | **Heat-shrink tubing assortment** (#4559) | Insulate every solder joint, which matters near a battery | [Adafruit](https://www.adafruit.com/product/4559) | ~$5 |

**Already have:** a USB-C cable that carries data (not a charge-only cable), and any Bluetooth earbuds or AirPods for audio.

## 2. Printing filament (Bambu US store)

| ✓ | Qty | Item | Used for | Link | ~Price |
|---|-----|------|----------|------|--------|
| ☐ | 1 | **PLA Basic** (any color) | Fast, cheap fit tests and the neck-size gauge | [Bambu filament](https://us.store.bambulab.com/collections/bambu-lab-3d-printer-filament) | ~$10–20 |
| ☐ | 1 | **PETG Basic** (the new formula), black or gray | The two electronics pods. It doesn't soften in a hot car the way PLA does. | [PETG Basic](https://us.store.bambulab.com/products/petg-basic) | ~$14–18 |
| ☐ | 1 | **TPU 95A HF**, black | The flexible band that wraps your neck | [TPU 95A HF](https://us.store.bambulab.com/products/tpu-95a-hf) | ~$25–42 |

**TPU on your P2S + AMS:** TPU 95A HF is **not AMS-compatible**. Load it from the **external spool holder** and feed it through the external input, not the AMS.
Dry it before printing (Bambu recommends 70 °C for 8 h), since TPU absorbs moisture and prints badly when wet.
The old "PETG HF" is discontinued, so buy the new PETG Basic.

## 3. Tools (skip anything you already own)

| ✓ | Item | Why | Link | ~Price |
|---|------|-----|------|--------|
| ☐ | **Digital calipers, 6"/150 mm** | **Most important tool.** Every CAD number marked "MEASURE" comes from these. | [SparkFun TOL-10997](https://www.sparkfun.com/6-digital-calipers.html) | ~$20 |
| ☐ | **Multimeter** | Check battery polarity *before* plugging anything in, and check for shorts | [SparkFun TOL-12966](https://www.sparkfun.com/tools/instruments/multimeters.html) | ~$22 |
| ☐ | **Fine-tip soldering iron**, if yours is old or has a big tip. Pinecil V2 is a great small one. | The XIAO's battery pads are tiny | [Pine64 wiki: official sellers](https://wiki.pine64.org/wiki/Pinecil) · [SparkFun](https://sparkfun.com/products/23913) | ~$26–65 |
| ☐ | **Solder, 0.5 mm rosin core** (#1886; current stock is 63/37 leaded, which is easiest for small joints) | Thin solder for small pads | [Adafruit #1886](https://www.adafruit.com/product/1886) · lead-free: [#1930](https://www.adafruit.com/product/1930) | ~$8 |

Avoid Pinecils from AliExpress. Pine64 says those aren't genuine.

## Rough total

About **$115–200**, depending on which tools you already have. That's roughly $55 in electronics, $50–80 in filament, and $0–85 in tools.

## Not needed yet (v1 ideas)
- External I2S MEMS mic, for better voice pickup than the onboard mic. Wait and see how the onboard one does first.
- OV5640 camera for the XIAO, for higher resolution and autofocus. [Seeed OV5640 for XIAO](https://core-electronics.com.au/ov5640-camera-xiao-esp32s3-sense.html)
- M2 heat-set inserts, for screw-down lids instead of press-fit ones
- A battery-voltage divider (two resistors), so the app can show battery %
