# PATTYS-PICTURE-PACKER

## What It Does

Patty scans the current folder for:

* PNG
* JPG / JPEG

For each image it:

* creates a compressed output (`PATTY_IMG_*`)
* compares original vs new size
* **keeps only files that are actually smaller**
* deletes anything that does not earn its keep
* logs results to a CSV ledger (`PATTY_IMAGE_LEDGER.csv`)
* **never modifies or deletes the original files**

---

## Core Philosophy

Patty is not trying to “force compression.”

Patty is designed to:

> **automatically harvest wasted space without risk**

If an image is already optimized:

* nothing changes
* no duplicate is kept

If an image has inefficiencies:

* Patty captures the savings
* keeps the improved version

This makes Patty safe to run on large batches without worrying about damage or clutter.

---

## Where Patty Shines

### 1. Unoptimized PNGs (Major Wins)

Common sources:

* screenshots
* UI exports
* downloaded web images
* images saved multiple times

Typical results:

* **30%–80% size reduction**
* visually identical output

Patty uses:

* `pngquant` for smart palette reduction
* optional `oxipng` for additional tightening

---

### 2. Over-Quality JPEGs

Common sources:

* “quality 100” exports
* camera originals
* images with metadata bloat

Typical results:

* **10%–40% size reduction**
* no noticeable visual loss at sane settings

Patty uses:

* `jpegoptim` for recompression + metadata stripping

---

## Where Patty Does Little (By Design)

Patty will often skip:

* already optimized PNGs
* web-ready JPEGs
* very small images

In these cases:

* Patty tests the file
* sees no improvement
* deletes the candidate output

Result: **zero clutter, zero risk**

---

## Example Runs

### Example 1: Screenshot Folder

Folder contains:

* 120 PNG screenshots

Results:

* 85 images reduced (average ~50%)
* 35 images unchanged (already efficient)

Outcome:

* ~1.2 GB → ~620 MB
* only improved images kept
* originals preserved

---

### Example 2: Mixed Download Folder

Folder contains:

* 300 images (PNG + JPG)

Results:

* PNGs shrink heavily
* JPEGs shrink moderately
* some files skipped entirely

Outcome:

* selective cleanup without touching good files
* no manual sorting required

---

## Output Behavior

* Outputs are named:

  ```
  PATTY_IMG_<original_filename>
  ```

* Working files stored in:

  ```
  PATTY_IMAGE_META/
  ```

* Ledger file:

  ```
  PATTY_IMAGE_LEDGER.csv
  ```

Ledger tracks:

* original file
* output file
* original size
* new size
* percent change
* tool used
* timestamp

---

## Safety

* **Non-destructive by default**
* Originals are never modified
* Outputs must prove they are smaller
* Failed or useless outputs are removed automatically

---

## Requirements

### Required:

* `stat`
* `find`
* `awk`

### Recommended:

* `pngquant`
* `jpegoptim`

### Optional:

* `oxipng`

Install (Debian / Ubuntu / Mint):

```
sudo apt update && sudo apt install pngquant jpegoptim -y
```

---

## Summary

Patty is a **batch image optimizer with a strict “no gain, no keep” rule**.

It is most useful when:

* dealing with large, messy image collections
* cleaning up screenshots or downloaded assets
* reclaiming disk space without manual effort

It is intentionally conservative:

* no forced compression
* no blind overwrites
* no guessing

Just measurable results.

---
