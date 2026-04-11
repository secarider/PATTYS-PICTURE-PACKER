#!/usr/bin/env bash

# -----------------------------------------------------------------------------------------
#                             Pattys_Picture_Packer
# -----------------------------------------------------------------------------------------
# PURPOSE:
# - Batch-shrink images in the current directory
# - Keep only results that actually save space
# - Build plain storage tarballs from Patty products or other working-dir items
# - Stay simple, safe, and directory-local
#
# DESIGN:
# - NON-DESTRUCTIVE BY DEFAULT
# - OUTPUTS MUST PROVE THEY EARNED THEIR KEEP
# - IF AN IMAGE DOES NOT GET SMALLER, IT GETS DUMPED
# - STORAGE TARBALLS ARE BUNDLES ONLY, NOT A SECOND COMPRESSION STAGE
#
# CURRENT IMAGE TYPES:
# - PNG  -> pngquant first, then optional oxipng tightening
# - JPG / JPEG -> jpegoptim
#
# OPTIONAL TOOLS:
# - pngquant   (recommended for PNG)
# - oxipng     (recommended for extra PNG tightening)
# - jpegoptim  (recommended for JPG/JPEG)
#
# REQUIRED BASE TOOLS:
# - stat, find, awk, tar
#
# INSTALL (Debian / Ubuntu / Mint):
# sudo apt update && sudo apt install ffmpeg pngquant jpegoptim -y
# optional: oxipng (may not be in all repos)
#
# Graceful Degradation
# Patty is designed to operate fully even when optional tools are unavailable.
#
# Core functionality is never blocked by missing enhancements.
#
# - If optional tools (like `oxipng`) are present, they are used
# - If they are missing, Patty continues without interruption
# - No feature silently fails in a way that compromises results
#
# This ensures consistent, predictable behavior across environments.
# -----------------------------------------------------------------------------------------

set -euo pipefail
IFS=$'\n\t'
shopt -s nullglob nocaseglob

# ------------------ COLORS ------------------
RED="\033[1;31m"
GREEN="\033[1;32m"
YELLOW="\033[1;33m"
CYAN="\033[1;36m"
MAGENTA="\033[1;35m"
WHITE="\033[1;37m"
NC="\033[0m"

RE=$'\033[1;1;31m'
REB=$'\033[5;1;31m'
YE=$'\033[1;1;33m'
YEB=$'\033[5;1;33m'
GR=$'\033[1;32m'
BW=$'\033[1;37m'

# ------------------ DEFAULTS ------------------
PATTY_IMAGE_VERSION="1.0"

PATTY_IMG_PNG_MIN_QUALITY=60
PATTY_IMG_PNG_MAX_QUALITY=80
PATTY_IMG_PNG_SPEED=1

PATTY_IMG_JPEG_MAX_QUALITY=80

PATTY_IMG_SIZE_TOLERANCE_PERCENT=0
PATTY_IMG_KEEP_ORIGINALS=1
PATTY_IMG_USE_OXIPNG=1

PATTY_IMG_META_DIR="PATTY_IMAGE_META"
PATTY_IMG_LEDGER="PATTY_IMAGE_LEDGER.csv"

# ------------------ HELPERS ------------------
pause() {
    echo
    echo -e "${GR}>->->->-> = = > Review Above Carefully.....${NC}"
    echo -e "${BW}>->->->-> = = > Press Enter To Continue....${NC}"
    read -r _
}

ask_yes_no() {
    local prompt="$1"
    local ans

    echo -e "${YELLOW}${prompt}${NC}"
    read -r ans

    ans="${ans,,}"
    ans="${ans//[[:space:]]/}"

    case "${ans:-2}" in
        y|yes|1)
            return 0
            ;;
        n|no|2|"")
            return 1
            ;;
        *)
            return 1
            ;;
    esac
}

is_exit_token() {
    local v="${1:-}"
    [[ "$v" == "0" || "$v" == "0." || "$v" == "q" || "$v" == "Q" ]]
}

have_cmd() {
    command -v "$1" >/dev/null 2>&1
}

bytes_to_human() {
    local bytes="${1:-0}"

    awk -v b="$bytes" 'BEGIN {
        split("B KB MB GB TB", u, " ")
        i=1
        while (b >= 1024 && i < 5) {
            b /= 1024
            i++
        }
        if (i == 1) printf "%.0f%s", b, u[i];
        else printf "%.1f%s", b, u[i];
    }'
}

percent_change() {
    local orig_size="$1"
    local new_size="$2"

    awk -v o="$orig_size" -v n="$new_size" 'BEGIN {
        if (o <= 0) print 0;
        else printf "%.0f", ((n - o) / o) * 100
    }'
}

size_gate_passes() {
    local orig_size="$1"
    local new_size="$2"
    local tolerance_percent="${3:-$PATTY_IMG_SIZE_TOLERANCE_PERCENT}"
    local allowed_max

    if (( tolerance_percent <= 0 )); then
        (( new_size < orig_size ))
        return
    fi

    allowed_max=$(awk -v o="$orig_size" -v t="$tolerance_percent" 'BEGIN { printf "%.0f", o * (1 + t/100) }')
    (( new_size <= allowed_max ))
}

trim_name() {
    local name="$1"
    local max_len="${2:-42}"

    if (( ${#name} <= max_len )); then
        printf '%s\n' "$name"
    else
        printf '...%s\n' "${name: -$max_len}"
    fi
}

safe_stem() {
    local name="$1"
    name="${name##*/}"
    name="${name%.*}"
    name="${name// /_}"
    name="${name//[^A-Za-z0-9._-]/_}"
    printf '%s\n' "$name"
}

current_dir_name() {
    basename -- "$PWD"
}

timestamp_now_compact() {
    date '+%Y-%m-%d_%H%M'
}

run_with_progress() {
    local label="$1"
    shift

    echo -e "${CYAN} = = > ${label}${NC}" >&2

    "$@" &
    local pid=$!

    while kill -0 "$pid" 2>/dev/null; do
        echo -ne "${YELLOW}....PLEASE-STAND-BY....${NC}\r" >&2
        sleep 1
    done

    wait "$pid"
    local status=$?

    echo -ne "                                        \r" >&2
    printf '\n' >&2
    return "$status"
}

print_targets() {
    local title="$1"
    shift
    local items=("$@")

    echo -e "${CYAN} = = > ${title}:${NC} ${YELLOW}${#items[@]}${NC}"
    if ((${#items[@]} > 0)); then
        printf "${CYAN}   - ${NC}%s\n" "${items[@]}"
    fi
    echo
}

# ------------------ STORAGE TARBALL HELPERS ------------------
build_patty_storage_tarball() {
    local folder_name tar_name timestamp
    local -a tar_items=()
    local f

    folder_name="$(current_dir_name)"
    folder_name="${folder_name// /_}"
    folder_name="${folder_name//[^A-Za-z0-9._-]/_}"
    timestamp="$(timestamp_now_compact)"
    tar_name="${folder_name}_PATTY_STORAGE_${timestamp}.tar"

    shopt -s nullglob
    for f in PATTY_IMG_*; do
        [[ -f "$f" ]] || continue
        tar_items+=("$f")
    done
    shopt -u nullglob

    [[ -d "$PATTY_IMG_META_DIR" ]] && tar_items+=("$PATTY_IMG_META_DIR")
    [[ -f "$PATTY_IMG_LEDGER" ]] && tar_items+=("$PATTY_IMG_LEDGER")

    if (( ${#tar_items[@]} == 0 )); then
        echo -e "${YELLOW} = = > No Patty Products Found To Archive.${NC}"
        echo
        return 1
    fi

    if ! run_with_progress "Building Patty Storage Tarball: $(trim_name "$tar_name")" \
        tar -cf "$tar_name" "${tar_items[@]}"; then
        echo -e "${REB} = = > Patty Storage Tarball Build Failed.${NC}"
        rm -f -- "$tar_name"
        echo
        return 1
    fi

    echo -e "${GR} = = > Patty Storage Tarball Created:${NC} ${CYAN}$tar_name${NC}"
    echo -e "${CYAN} = = > Storage Only:${NC} ${YELLOW}Plain .tar bundle, no extra compression${NC}"
    echo -e "${CYAN} = = > Includes:${NC} Patty Outputs + Meta Folder + Ledger"
    echo
    return 0
}

offer_patty_storage_tarball() {
    local have_products=0
    local f

    shopt -s nullglob
    for f in PATTY_IMG_*; do
        [[ -f "$f" ]] || continue
        have_products=1
        break
    done
    shopt -u nullglob

    if (( have_products == 0 )) && [[ ! -d "$PATTY_IMG_META_DIR" ]] && [[ ! -f "$PATTY_IMG_LEDGER" ]]; then
        echo -e "${YELLOW} = = > No Patty Products Exist To Bundle Into A Storage Tarball.${NC}"
        echo
        return 0
    fi

    if ! ask_yes_no " = = > Build Storage Tarball For Patty Products? (y/n or 1/2): "; then
        echo -e "${YELLOW} = = > Patty Storage Tarball Skipped.${NC}"
        echo
        return 0
    fi

    build_patty_storage_tarball
}

collect_working_dir_storage_candidates() {
    local f
    shopt -s nullglob dotglob
    for f in *; do
        [[ "$f" == "." || "$f" == ".." ]] && continue
        printf '%s\n' "$f"
    done
    shopt -u nullglob dotglob
}

build_general_storage_tarball_from_selection() {
    local bundle_tag="$1"
    shift
    local -a tar_items=("$@")
    local folder_name tar_name timestamp

    if (( ${#tar_items[@]} == 0 )); then
        echo -e "${YELLOW} = = > Nothing Selected For Storage Tarball.${NC}"
        echo
        return 1
    fi

    folder_name="$(current_dir_name)"
    folder_name="${folder_name// /_}"
    folder_name="${folder_name//[^A-Za-z0-9._-]/_}"

    bundle_tag="${bundle_tag// /_}"
    bundle_tag="${bundle_tag//[^A-Za-z0-9._-]/_}"
    [[ -z "$bundle_tag" ]] && bundle_tag="OTHER"

    timestamp="$(timestamp_now_compact)"
    tar_name="${folder_name}_${bundle_tag}_STORAGE_${timestamp}.tar"

    if ! run_with_progress "Building Storage Tarball: $(trim_name "$tar_name")" \
        tar -cf "$tar_name" "${tar_items[@]}"; then
        echo -e "${REB} = = > General Storage Tarball Build Failed.${NC}"
        rm -f -- "$tar_name"
        echo
        return 1
    fi

    echo -e "${GR} = = > Storage Tarball Created:${NC} ${CYAN}$tar_name${NC}"
    echo -e "${CYAN} = = > Storage Only:${NC} ${YELLOW}Plain .tar bundle, no extra compression${NC}"
    echo -e "${CYAN} = = > Items Bundled:${NC} ${YELLOW}${#tar_items[@]}${NC}"
    echo
    return 0
}

run_general_storage_tarball_menu() {
    local -a candidates=()
    local -a selected=()
    local mode raw_selection bundle_tag idx item
    local total=0

    clear
    echo -e "${CYAN}================================================${NC}"
    echo -e "${CYAN}         GENERAL WORKING-DIR STORAGE TARBALL    ${NC}"
    echo -e "${CYAN}================================================${NC}"
    echo
    echo -e "${YELLOW} = = > This Mode Builds A Plain .tar Storage Bundle.${NC}"
    echo -e "${YELLOW} = = > No Extra Compression Is Attempted.${NC}"
    echo -e "${YELLOW} = = > You Can Bundle Pictures, Folders, Or Other Working-Dir Items.${NC}"
    echo

    mapfile -t candidates < <(collect_working_dir_storage_candidates)
    total="${#candidates[@]}"

    if (( total == 0 )); then
        echo -e "${YELLOW} = = > Current Working Directory Has No Items To Bundle.${NC}"
        echo
        pause
        return 0
    fi

    echo -e "${CYAN} = = > Working-Dir Items Available:${NC} ${YELLOW}$total${NC}"
    echo
    idx=1
    for item in "${candidates[@]}"; do
        echo -e "${CYAN}     ${idx})${NC} ${GREEN}$item${NC}"
        ((idx+=1)) || :
    done
    echo
    echo -e "${CYAN} = = > Selection Mode:${NC}"
    echo -e "${CYAN}     1) Bundle Everything In Working Dir${NC}"
    echo -e "${CYAN}     2) Select Specific Items By Number${NC}"
    echo -e "${CYAN}     0) Return${NC}"
    echo

    echo -e "${YELLOW} = = > Choose [1-2 | 0=return]: ${NC}"
    read -r mode
    mode="${mode//[[:space:]]/}"

    if is_exit_token "$mode"; then
        echo -e "${YELLOW} = = > General Storage Tarball Cancelled.${NC}"
        echo
        pause
        return 0
    fi

    case "$mode" in
        1)
            selected=("${candidates[@]}")
            ;;
        2)
            echo
            echo -e "${YELLOW} = = > Enter Item Numbers Separated By Spaces (Example: 1 4 7): ${NC}"
            read -r raw_selection

            for idx in $raw_selection; do
                [[ "$idx" =~ ^[0-9]+$ ]] || continue
                (( idx >= 1 && idx <= total )) || continue
                selected+=("${candidates[$((idx - 1))]}")
            done

            if (( ${#selected[@]} == 0 )); then
                echo -e "${YELLOW} = = > No Valid Items Were Selected.${NC}"
                echo
                pause
                return 0
            fi
            ;;
        *)
            echo -e "${YELLOW} = = > Invalid Selection. Returning.${NC}"
            echo
            pause
            return 0
            ;;
    esac

    print_targets "Storage Tarball Selection" "${selected[@]}"

    echo -e "${YELLOW} = = > Enter Storage Bundle Tag (Example: OTHER, MIXED, BOX1) [Enter=OTHER]: ${NC}"
    read -r bundle_tag
    bundle_tag="${bundle_tag//[[:space:]]/_}"
    [[ -z "$bundle_tag" ]] && bundle_tag="OTHER"

    if ! ask_yes_no " = = > Build Plain Storage Tarball From Selected Items? (y/n or 1/2): "; then
        echo -e "${YELLOW} = = > General Storage Tarball Cancelled.${NC}"
        echo
        pause
        return 0
    fi

    build_general_storage_tarball_from_selection "$bundle_tag" "${selected[@]}"
    pause
}

# ------------------ PATTY IMAGE HELPERS ------------------
patty_img_ensure_meta_dir() {
    mkdir -p -- "$PATTY_IMG_META_DIR"
}

patty_img_ensure_ledger() {
    if [[ ! -f "$PATTY_IMG_LEDGER" ]]; then
        printf '%s\n' \
            "source_file,output_file,kind,orig_size,new_size,delta_percent,processed_utc,tool_used" \
            > "$PATTY_IMG_LEDGER"
    fi
}

patty_img_append_ledger_row() {
    local src="$1"
    local out="$2"
    local kind="$3"
    local orig_size="$4"
    local new_size="$5"
    local delta_percent="$6"
    local tool_used="$7"
    local processed_utc

    processed_utc="$(date -u '+%Y-%m-%dT%H:%M:%SZ')"

    patty_img_ensure_ledger
    printf '"%s","%s","%s","%s","%s","%s","%s","%s"\n' \
        "$src" "$out" "$kind" "$orig_size" "$new_size" "$delta_percent" "$processed_utc" "$tool_used" \
        >> "$PATTY_IMG_LEDGER"
}

# ------------------ DISCOVERY ------------------
patty_img_collect_targets() {
    local f
    for f in *.{png,jpg,jpeg}; do
        [[ -f "$f" ]] || continue
        [[ "$f" =~ ^(PATTY_IMG_|OEM_) ]] && continue
        printf '%s\n' "$f"
    done
}

# ------------------ ENGINES ------------------
patty_img_process_png() {
    local src="$1"
    local out="$2"
    local tmp_png="$3"

    pngquant \
        --quality="${PATTY_IMG_PNG_MIN_QUALITY}-${PATTY_IMG_PNG_MAX_QUALITY}" \
        --speed "$PATTY_IMG_PNG_SPEED" \
        --force \
        --output "$tmp_png" \
        -- "$src"

    if (( PATTY_IMG_USE_OXIPNG == 1 )) && have_cmd oxipng; then
        oxipng -o 4 --quiet -- "$tmp_png" >/dev/null 2>&1 || true
    fi

    mv -f -- "$tmp_png" "$out"
}

patty_img_process_jpeg() {
    local src="$1"
    local out="$2"

    cp -f -- "$src" "$out"
    jpegoptim --max="$PATTY_IMG_JPEG_MAX_QUALITY" --strip-all --quiet -- "$out" >/dev/null 2>&1
}

# ------------------ MAIN IMAGE PASS ------------------
run_patty_image() {
    local -a targets=()
    local -a outputs=()
    local f ext stem out tmp_work tool_used
    local orig_size new_size delta_percent
    local success_count=0
    local no_gain_count=0
    local fail_count=0
    local batch_source_total_bytes=0
    local batch_kept_total_bytes=0
    local batch_saved_bytes=0
    local batch_delta_percent=0

    clear
    echo -e "${CYAN}================================================${NC}"
    echo -e "${CYAN}            PATTY_IMAGE.SH  v${PATTY_IMAGE_VERSION}               ${NC}"
    echo -e "${CYAN}================================================${NC}"
    echo
    echo -e "${YELLOW} = = > PURPOSE: Shrink images in the current directory only when the result is smaller.${NC}"
    echo -e "${YELLOW} = = > PNG uses pngquant first. JPEG uses jpegoptim.${NC}"
    echo -e "${YELLOW} = = > If an output does not earn its keep, it gets dumped.${NC}"
    echo

    mapfile -t targets < <(patty_img_collect_targets)

    if ((${#targets[@]} == 0)); then
        echo -e "${YELLOW} = = > No Eligible PNG / JPG / JPEG Files Found.${NC}"
        pause
        return 0
    fi

    print_targets "Eligible Image Targets" "${targets[@]}"

    if ! ask_yes_no " = = > Proceed With Image Shrink Pass? (y/n or 1/2): "; then
        echo -e "${YELLOW} = = > Image Shrink Pass Canceled.${NC}"
        pause
        return 0
    fi

    patty_img_ensure_meta_dir

    for f in "${targets[@]}"; do
        ext="${f##*.}"
        ext="${ext,,}"
        stem="${f%.*}"
        out="PATTY_IMG_${f}"
        tmp_work="$PATTY_IMG_META_DIR/$(safe_stem "$f").working.${ext}"
        tool_used=""

        orig_size="$(stat -c%s -- "$f" 2>/dev/null || printf '0')"
        batch_source_total_bytes=$(( batch_source_total_bytes + orig_size ))

        echo -e "${CYAN} = = > Processing:${NC} ${GREEN}$f${NC}"
        echo -e "${CYAN} = = > Candidate Output:${NC} ${GREEN}$out${NC}"

        rm -f -- "$tmp_work" "$out"

        if [[ "$ext" == "png" ]]; then
            if ! have_cmd pngquant; then
                echo -e "${REB} = = > pngquant Missing. Cannot Process PNG:${NC} ${GREEN}$f${NC}"
                ((fail_count+=1)) || :
                echo
                continue
            fi

            tool_used="pngquant"
            if ! run_with_progress "Shrinking PNG: $(trim_name "$f")" \
                patty_img_process_png "$f" "$out" "$tmp_work"; then
                echo -e "${REB} = = > PNG Processing Failed:${NC} ${GREEN}$f${NC}"
                rm -f -- "$tmp_work" "$out"
                ((fail_count+=1)) || :
                echo
                continue
            fi
        elif [[ "$ext" == "jpg" || "$ext" == "jpeg" ]]; then
            if ! have_cmd jpegoptim; then
                echo -e "${REB} = = > jpegoptim Missing. Cannot Process JPEG:${NC} ${GREEN}$f${NC}"
                ((fail_count+=1)) || :
                echo
                continue
            fi

            tool_used="jpegoptim"
            if ! run_with_progress "Shrinking JPEG: $(trim_name "$f")" \
                patty_img_process_jpeg "$f" "$out"; then
                echo -e "${REB} = = > JPEG Processing Failed:${NC} ${GREEN}$f${NC}"
                rm -f -- "$out"
                ((fail_count+=1)) || :
                echo
                continue
            fi
        else
            echo -e "${YELLOW} = = > Unsupported Extension Skipped:${NC} ${GREEN}$f${NC}"
            ((fail_count+=1)) || :
            echo
            continue
        fi

        if [[ ! -f "$out" ]]; then
            echo -e "${REB} = = > Processing Reported Success But No Output Was Found:${NC} ${GREEN}$out${NC}"
            ((fail_count+=1)) || :
            echo
            continue
        fi

        new_size="$(stat -c%s -- "$out" 2>/dev/null || printf '0')"

        if ! size_gate_passes "$orig_size" "$new_size" "$PATTY_IMG_SIZE_TOLERANCE_PERCENT"; then
            echo -e "${YELLOW} = = > No Size Gain. Removing Candidate:${NC} ${CYAN}$out${NC}"
            echo -e "${YELLOW} = = > Original Size:${NC} ${YELLOW}$orig_size${NC} bytes"
            echo -e "${YELLOW} = = > New Size:${NC} ${YELLOW}$new_size${NC} bytes"
            rm -f -- "$out"
            ((no_gain_count+=1)) || :
            echo
            continue
        fi

        delta_percent="$(percent_change "$orig_size" "$new_size")"
        batch_kept_total_bytes=$(( batch_kept_total_bytes + new_size ))
        outputs+=("$out")

        patty_img_append_ledger_row \
            "$f" "$out" "$ext" "$orig_size" "$new_size" "$delta_percent" "$tool_used"

        echo -e "${GR} = = > Created:${NC} ${CYAN}$out${NC}"
        echo -e "${CYAN} = = > Size Reduced From:${NC} ${YELLOW}$(bytes_to_human "$orig_size")${NC} ${CYAN}to${NC} ${YELLOW}$(bytes_to_human "$new_size")${NC}"
        echo -e "${CYAN} = = > Percent Change:${NC} ${YELLOW}${delta_percent}%${NC}"
        echo

        ((success_count+=1)) || :
    done

    batch_saved_bytes=$(( batch_source_total_bytes - batch_kept_total_bytes ))
    batch_delta_percent="$(percent_change "$batch_source_total_bytes" "$batch_kept_total_bytes")"

    echo -e "${CYAN}================================================${NC}"
    echo -e "${CYAN}             IMAGE SHRINK SUMMARY               ${NC}"
    echo -e "${CYAN}================================================${NC}"
    echo -e "${GREEN} = = > Successful Outputs Kept:${NC} ${YELLOW}$success_count${NC}"
    echo -e "${YELLOW} = = > No-Gain Outputs Removed:${NC} ${YELLOW}$no_gain_count${NC}"
    echo -e "${RED} = = > Failed / Skipped:${NC} ${YELLOW}$fail_count${NC}"
    echo
    echo -e "${CYAN} = = > Source Batch Total:${NC} ${YELLOW}$(bytes_to_human "$batch_source_total_bytes")${NC}"
    echo -e "${CYAN} = = > Kept Archive Total:${NC} ${YELLOW}$(bytes_to_human "$batch_kept_total_bytes")${NC}"

    if (( batch_saved_bytes >= 0 )); then
        echo -e "${GR} = = > Net Space Saved:${NC} ${YELLOW}$(bytes_to_human "$batch_saved_bytes")${NC}"
    else
        echo -e "${YE} = = > Net Space Delta:${NC} ${YELLOW}$(bytes_to_human "$(( -batch_saved_bytes ))")${NC}"
    fi

    echo -e "${CYAN} = = > Batch Percent Change:${NC} ${YELLOW}${batch_delta_percent}%${NC}"
    echo -e "${CYAN} = = > Image Ledger:${NC} ${GREEN}$PATTY_IMG_LEDGER${NC}"
    echo -e "${CYAN} = = > Working Meta Folder:${NC} ${GREEN}$PATTY_IMG_META_DIR${NC}"
    echo

    if ((${#outputs[@]} > 0)); then
        print_targets "New Image Outputs" "${outputs[@]}"
        offer_patty_storage_tarball
    else
        echo -e "${YELLOW} = = > No New Outputs Survived The Size Gate.${NC}"
        echo
    fi

    pause
}

# ------------------ MAIN MENU ------------------
run_patty_main_menu() {
    local choice

    while true; do
        clear
        echo -e "${CYAN}================================================${NC}"
        echo -e "${CYAN}            PATTYS PICTURE PACKER               ${NC}"
        echo -e "${CYAN}================================================${NC}"
        echo
        echo -e "${CYAN}     1) Shrink Images${NC}"
        echo -e "${CYAN}     2) Build Patty Products Storage Tarball${NC}"
        echo -e "${CYAN}     3) Build General Working-Dir Storage Tarball${NC}"
        echo
        echo -e "${CYAN}     0) Exit${NC}"
        echo
        echo -e "${YELLOW} = = > Select option [1-3 | 0=exit]: ${NC}"
        read -r choice
        choice="${choice//[[:space:]]/}"

        if is_exit_token "$choice"; then
            return 0
        fi

        case "$choice" in
            1)
                run_patty_image
                ;;
            2)
                clear
                echo -e "${CYAN}================================================${NC}"
                echo -e "${CYAN}         PATTY PRODUCTS STORAGE TARBALL         ${NC}"
                echo -e "${CYAN}================================================${NC}"
                echo
                echo -e "${YELLOW} = = > This Builds A Plain .tar Storage Bundle.${NC}"
                echo -e "${YELLOW} = = > Includes Patty Outputs + Meta Folder + Ledger.${NC}"
                echo -e "${YELLOW} = = > No Extra Compression Is Attempted.${NC}"
                echo
                build_patty_storage_tarball || true
                pause
                ;;
            3)
                run_general_storage_tarball_menu
                ;;
            *)
                echo
                echo -e "${YE} = = > Invalid Selection.${NC}"
                pause
                ;;
        esac
    done
}

# ------------------ DEP CHECK ------------------
check_deps() {
    local missing=0
    local base_cmd

    for base_cmd in stat find awk tar; do
        if ! have_cmd "$base_cmd"; then
            echo -e "${REB} = = > Missing Required Command:${NC} ${YELLOW}$base_cmd${NC}"
            missing=1
        fi
    done

    if ! have_cmd pngquant; then
        echo -e "${YELLOW} = = > Optional But Important: pngquant Missing (PNG shrink disabled)${NC}"
    fi

    if ! have_cmd jpegoptim; then
        echo -e "${YELLOW} = = > Optional But Important: jpegoptim Missing (JPEG shrink disabled)${NC}"
    fi

    if ! have_cmd oxipng; then
        echo -e "${YELLOW} = = > Optional: oxipng Missing (extra PNG tightening disabled)${NC}"
    fi

    if (( missing != 0 )); then
        echo
        echo -e "${REB} = = > One Or More Required Base Commands Are Missing. Cannot Continue.${NC}"
        exit 1
    fi

    if ! have_cmd pngquant && ! have_cmd jpegoptim; then
        echo
        echo -e "${YE} = = > Image shrink mode will have little or nothing useful to do without pngquant or jpegoptim.${NC}"
        echo -e "${YE} = = > Storage tarball modes still work because they only need plain tar.${NC}"
        echo
    fi
}

# ------------------ START ------------------
check_deps
run_patty_main_menu
