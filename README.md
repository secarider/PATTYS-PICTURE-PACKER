![Archies-Archival-Array_Logo](patty.png)
# PATTYS-PICTURE-PACKER

## What It Does

Patty now has **two main jobs**:

### 1. Image Shrink Pass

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

### 2. Storage Tarball Builder

Patty can also build plain **storage tarballs** from the current working directory.

These tarballs are:

* **bundles only**
* **not a second compression stage**
* useful for convenient storage or transport
* able to include Patty products or other user-selected working-dir items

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

For storage tarballs, Patty is equally conservative:

* no originals are modified
* no extra compression is attempted
* bundling is for **organization and storage convenience only**

---

## Main Menu Modes

Patty now offers three main paths:

### 1. Shrink Images

Runs the normal PNG / JPG / JPEG optimization pass.

### 2. Build Patty Products Storage Tarball

Builds a plain `.tar` bundle from Patty-generated outputs only, such as:

* `PATTY_IMG_*`
* `PATTY_IMAGE_META/`
* `PATTY_IMAGE_LEDGER.csv`

This is useful when you want to pack up the results of a Patty run without including the originals.

### 3. Build General Working-Dir Storage Tarball

Builds a plain `.tar` bundle from **user-selected items in the current working directory**.

This mode is broader than image shrinking and can bundle:

* pictures
* folders
* mixed working files
* other current-directory contents

This mode is intended for **storage only**, not compression.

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

### Example 3: Patty Products Storage Bundle

After a Patty shrink pass, folder contains:

* `PATTY_IMG_*` outputs
* `PATTY_IMAGE_META/`
* `PATTY_IMAGE_LEDGER.csv`

Patty can bundle those into a plain storage tarball such as:

```
CurrentFolder_PATTY_STORAGE_YYYY-MM-DD_HHMM.tar
```

Outcome:

* easy to store
* easy to move
* originals remain outside the bundle unless you deliberately include them elsewhere

---

### Example 4: General Working-Dir Storage Bundle

Folder contains a mix of:

* pictures
* notes
* side folders
* assorted working files

Patty can let the user select items from the working directory and bundle them into a plain tarball such as:

```
CurrentFolder_OTHER_STORAGE_YYYY-MM-DD_HHMM.tar
```

Outcome:

* convenient storage container
* works even if no image shrink pass was run
* useful for mixed-content working folders

---

## Output Behavior

### Image Outputs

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

## Tarball Behavior

### Patty Products Tarball

Typical naming:

```
CurrentFolder_PATTY_STORAGE_YYYY-MM-DD_HHMM.tar
```

### General Working-Dir Tarball

Typical naming:

```
CurrentFolder_<TAG>_STORAGE_YYYY-MM-DD_HHMM.tar
```

Examples:

```
CurrentFolder_OTHER_STORAGE_YYYY-MM-DD_HHMM.tar
CurrentFolder_BOX1_STORAGE_YYYY-MM-DD_HHMM.tar
CurrentFolder_MIXED_STORAGE_YYYY-MM-DD_HHMM.tar
```

### Important Note

These tarballs are:

* **plain `.tar` bundles**
* **not recompressed**
* meant for **storage, grouping, and transport**
* not intended to reduce file size

---

## Safety

* **Non-destructive by default**
* Originals are never modified by image shrinking
* Outputs must prove they are smaller
* Failed or useless outputs are removed automatically
* Storage tarballs do **not** delete source files
* Storage tarballs are just bundles, not destructive conversions

---

## Requirements

### Required

* `stat`
* `find`
* `awk`
* `tar`

### Recommended

* `pngquant`
* `jpegoptim`

### Optional

* `oxipng`

Install (Debian / Ubuntu / Mint):

```
sudo apt update && sudo apt install pngquant jpegoptim tar -y
```

---

## Summary

Patty is now both:

* a **batch image optimizer with a strict “no gain, no keep” rule**
* and a **plain storage tarball builder for Patty products or other working-dir selections**

It is most useful when:

* dealing with large, messy image collections
* cleaning up screenshots or downloaded assets
* reclaiming disk space without manual effort
* bundling Patty outputs for storage
* bundling selected working-dir items into plain storage tarballs

It is intentionally conservative:

* no forced compression
* no blind overwrites
* no guessing
* no hidden destructive behavior

Just measurable results and clean storage bundles.
