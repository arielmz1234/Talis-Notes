# The function reader

The small network behind *Take a picture of a function* (both apps): it finds the symbols of a written
or printed function in a photo, and `FunctionReader` (Kotlin and Swift) puts them together. It runs on
the device; nothing is sent anywhere.

These are the scripts it was trained with, on made-up photos: real handwritten symbols laid out as
random functions, on paper with lines, shadows, blur and noise. Needed to change or retrain it, not to
build the apps.

| File | What it does |
| --- | --- |
| `bank.py` | Turns the two handwriting sets into pen strokes (some writers kept apart, for testing) |
| `gen.py` | Makes a photo of a random function, with where each symbol is |
| `net.py`, `data.py`, `train.py` | The network, and training it: `train.py 26000 0.002 a.pt` (about 2 hours on a GTX 1060) |
| `read.py`, `pipe.py` | Symbols to a function, and the whole way from a photo: the reference for the apps' code |
| `ev.py` | How many unseen functions it reads right: `ev.py a.pt 1000 5 15` |
| `export.py` | The weights as `app/src/main/assets/function-reader.bin` (both apps use that file) |
| `few.py`, `cases.py` | Test photos: `testdata/functions.cases`, read by both apps' tests |

After changing the network or the reading rules: `ev.py`, `export.py`, `few.py`, then keep
`FunctionReader.kt` and `FunctionReader.swift` in step with `read.py` and `pipe.py`.

The handwriting comes from two public sets, which are not in this repository:
[HASYv2](https://zenodo.org/record/259444) (Martin Thoma, Open Database License) and
[EMNIST](https://www.nist.gov/itl/products-and-services/emnist-dataset) (Cohen, Afshar, Tapson and van Schaik, NIST).
