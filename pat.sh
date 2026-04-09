#!/usr/bin/env bash

# -----------------------------------------------------------------------------------------
#                                ARCHIE_IMAGE.SH
# -----------------------------------------------------------------------------------------
# PURPOSE:
# - Batch-shrink images in the current directory
# - Keep only results that actually save space
# - Stay simple, safe, and directory-local like ARCHIE
#
# DESIGN:
# - NON-DESTRUCTIVE BY DEFAULT
# - OUTPUTS MUST PROVE THEY EARNED THEIR KEEP
# - IF AN IMAGE DOES NOT GET SMALLER, IT GETS DUMPED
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
# - stat, find, awk
# - sudo apt update && sudo apt install pngquant jpegoptim oxipng -y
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
ARCHIE_IMAGE_VERSION="1.0"

ARCHIE_IMG_PNG_MIN_QUALITY=60
ARCHIE_IMG_PNG_MAX_QUALITY=80
ARCHIE_IMG_PNG_SPEED=1

ARCHIE_IMG_JPEG_MAX_QUALITY=80

ARCHIE_IMG_SIZE_TOLERANCE_PERCENT=0
ARCHIE_IMG_KEEP_ORIGINALS=1
ARCHIE_IMG_USE_OXIPNG=1

ARCHIE_IMG_META_DIR="ARCHIE_IMAGE_META"
ARCHIE_IMG_LEDGER="ARCHIE_IMAGE_LEDGER.csv"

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

have_cmd() {
    command -v "$1" >/dev/null 2>&1
}

archie_img_bytes_to_human() {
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

archie_img_percent_change() {
    local orig_size="$1"
    local new_size="$2"

    awk -v o="$orig_size" -v n="$new_size" 'BEGIN {
        if (o <= 0) print 0;
        else printf "%.0f", ((n - o) / o) * 100
    }'
}

archie_img_size_gate_passes() {
    local orig_size="$1"
    local new_size="$2"
    local tolerance_percent="${3:-$ARCHIE_IMG_SIZE_TOLERANCE_PERCENT}"
    local allowed_max

    if (( tolerance_percent <= 0 )); then
        (( new_size < orig_size ))
        return
    fi

    allowed_max=$(awk -v o="$orig_size" -v t="$tolerance_percent" 'BEGIN { printf "%.0f", o * (1 + t/100) }')
    (( new_size <= allowed_max ))
}

archie_img_trim_name() {
    local name="$1"
    local max_len="${2:-42}"

    if (( ${#name} <= max_len )); then
        printf '%s\n' "$name"
    else
        printf '...%s\n' "${name: -$max_len}"
    fi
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

archie_img_safe_stem() {
    local name="$1"
    name="${name##*/}"
    name="${name%.*}"
    name="${name// /_}"
    name="${name//[^A-Za-z0-9._-]/_}"
    printf '%s\n' "$name"
}

archie_img_ensure_meta_dir() {
    mkdir -p -- "$ARCHIE_IMG_META_DIR"
}

archie_img_ensure_ledger() {
    if [[ ! -f "$ARCHIE_IMG_LEDGER" ]]; then
        printf '%s\n' \
            "source_file,output_file,kind,orig_size,new_size,delta_percent,processed_utc,tool_used" \
            > "$ARCHIE_IMG_LEDGER"
    fi
}

archie_img_append_ledger_row() {
    local src="$1"
    local out="$2"
    local kind="$3"
    local orig_size="$4"
    local new_size="$5"
    local delta_percent="$6"
    local tool_used="$7"
    local processed_utc

    processed_utc="$(date -u '+%Y-%m-%dT%H:%M:%SZ')"

    archie_img_ensure_ledger
    printf '"%s","%s","%s","%s","%s","%s","%s","%s"\n' \
        "$src" "$out" "$kind" "$orig_size" "$new_size" "$delta_percent" "$processed_utc" "$tool_used" \
        >> "$ARCHIE_IMG_LEDGER"
}

# ------------------ DISCOVERY ------------------
archie_img_collect_targets() {
    local f
    for f in *.{png,jpg,jpeg}; do
        [[ -f "$f" ]] || continue
        [[ "$f" =~ ^(ARCHIVE_IMG_|OEM_) ]] && continue
        printf '%s\n' "$f"
    done
}

archie_img_print_targets() {
    local title="$1"
    shift
    local items=("$@")

    echo -e "${CYAN} = = > ${title}:${NC} ${YELLOW}${#items[@]}${NC}"
    if ((${#items[@]} > 0)); then
        printf "${CYAN}   - ${NC}%s\n" "${items[@]}"
    fi
    echo
}

# ------------------ ENGINES ------------------
archie_img_process_png() {
    local src="$1"
    local out="$2"
    local tmp_png="$3"

    pngquant \
        --quality="${ARCHIE_IMG_PNG_MIN_QUALITY}-${ARCHIE_IMG_PNG_MAX_QUALITY}" \
        --speed "$ARCHIE_IMG_PNG_SPEED" \
        --force \
        --output "$tmp_png" \
        -- "$src"

    if (( ARCHIE_IMG_USE_OXIPNG == 1 )) && have_cmd oxipng; then
        oxipng -o 4 --quiet -- "$tmp_png" >/dev/null 2>&1 || true
    fi

    mv -f -- "$tmp_png" "$out"
}

archie_img_process_jpeg() {
    local src="$1"
    local out="$2"

    cp -f -- "$src" "$out"
    jpegoptim --max="$ARCHIE_IMG_JPEG_MAX_QUALITY" --strip-all --quiet -- "$out" >/dev/null 2>&1
}

# ------------------ MAIN ------------------
run_archie_image() {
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
    echo -e "${CYAN}            ARCHIE_IMAGE.SH  v${ARCHIE_IMAGE_VERSION}               ${NC}"
    echo -e "${CYAN}================================================${NC}"
    echo
    echo -e "${YELLOW} = = > PURPOSE: Shrink images in the current directory only when the result is smaller.${NC}"
    echo -e "${YELLOW} = = > PNG uses pngquant first. JPEG uses jpegoptim.${NC}"
    echo -e "${YELLOW} = = > If an output does not earn its keep, it gets dumped.${NC}"
    echo

    mapfile -t targets < <(archie_img_collect_targets)

    if ((${#targets[@]} == 0)); then
        echo -e "${YELLOW} = = > No Eligible PNG / JPG / JPEG Files Found.${NC}"
        pause
        return 0
    fi

    archie_img_print_targets "Eligible Image Targets" "${targets[@]}"

    if ! ask_yes_no " = = > Proceed With Image Shrink Pass? (y/n or 1/2): "; then
        echo -e "${YELLOW} = = > Image Shrink Pass Canceled.${NC}"
        pause
        return 0
    fi

    archie_img_ensure_meta_dir

    for f in "${targets[@]}"; do
        ext="${f##*.}"
        ext="${ext,,}"
        stem="${f%.*}"
        out="ARCHIVE_IMG_${f}"
        tmp_work="$ARCHIE_IMG_META_DIR/$(archie_img_safe_stem "$f").working.${ext}"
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
            if ! run_with_progress "Shrinking PNG: $(archie_img_trim_name "$f")" \
                archie_img_process_png "$f" "$out" "$tmp_work"; then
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
            if ! run_with_progress "Shrinking JPEG: $(archie_img_trim_name "$f")" \
                archie_img_process_jpeg "$f" "$out"; then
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

        if ! archie_img_size_gate_passes "$orig_size" "$new_size" "$ARCHIE_IMG_SIZE_TOLERANCE_PERCENT"; then
            echo -e "${YELLOW} = = > No Size Gain. Removing Candidate:${NC} ${CYAN}$out${NC}"
            echo -e "${YELLOW} = = > Original Size:${NC} ${YELLOW}$orig_size${NC} bytes"
            echo -e "${YELLOW} = = > New Size:${NC} ${YELLOW}$new_size${NC} bytes"
            rm -f -- "$out"
            ((no_gain_count+=1)) || :
            echo
            continue
        fi

        delta_percent="$(archie_img_percent_change "$orig_size" "$new_size")"
        batch_kept_total_bytes=$(( batch_kept_total_bytes + new_size ))
        outputs+=("$out")

        archie_img_append_ledger_row \
            "$f" "$out" "$ext" "$orig_size" "$new_size" "$delta_percent" "$tool_used"

        echo -e "${GR} = = > Created:${NC} ${CYAN}$out${NC}"
        echo -e "${CYAN} = = > Size Reduced From:${NC} ${YELLOW}$(archie_img_bytes_to_human "$orig_size")${NC} ${CYAN}to${NC} ${YELLOW}$(archie_img_bytes_to_human "$new_size")${NC}"
        echo -e "${CYAN} = = > Percent Change:${NC} ${YELLOW}${delta_percent}%${NC}"
        echo

        ((success_count+=1)) || :
    done

    batch_saved_bytes=$(( batch_source_total_bytes - batch_kept_total_bytes ))
    batch_delta_percent="$(archie_img_percent_change "$batch_source_total_bytes" "$batch_kept_total_bytes")"

    echo -e "${CYAN}================================================${NC}"
    echo -e "${CYAN}             IMAGE SHRINK SUMMARY               ${NC}"
    echo -e "${CYAN}================================================${NC}"
    echo -e "${GREEN} = = > Successful Outputs Kept:${NC} ${YELLOW}$success_count${NC}"
    echo -e "${YELLOW} = = > No-Gain Outputs Removed:${NC} ${YELLOW}$no_gain_count${NC}"
    echo -e "${RED} = = > Failed / Skipped:${NC} ${YELLOW}$fail_count${NC}"
    echo
    echo -e "${CYAN} = = > Source Batch Total:${NC} ${YELLOW}$(archie_img_bytes_to_human "$batch_source_total_bytes")${NC}"
    echo -e "${CYAN} = = > Kept Archive Total:${NC} ${YELLOW}$(archie_img_bytes_to_human "$batch_kept_total_bytes")${NC}"

    if (( batch_saved_bytes >= 0 )); then
        echo -e "${GR} = = > Net Space Saved:${NC} ${YELLOW}$(archie_img_bytes_to_human "$batch_saved_bytes")${NC}"
    else
        echo -e "${YE} = = > Net Space Delta:${NC} ${YELLOW}$(archie_img_bytes_to_human "$(( -batch_saved_bytes ))")${NC}"
    fi

    echo -e "${CYAN} = = > Batch Percent Change:${NC} ${YELLOW}${batch_delta_percent}%${NC}"
    echo -e "${CYAN} = = > Image Ledger:${NC} ${GREEN}$ARCHIE_IMG_LEDGER${NC}"
    echo -e "${CYAN} = = > Working Meta Folder:${NC} ${GREEN}$ARCHIE_IMG_META_DIR${NC}"
    echo

    if ((${#outputs[@]} > 0)); then
        archie_img_print_targets "New Image Outputs" "${outputs[@]}"
    else
        echo -e "${YELLOW} = = > No New Outputs Survived The Size Gate.${NC}"
        echo
    fi

    pause
}

# ------------------ DEP CHECK ------------------
check_deps() {
    local missing=0
    local base_cmd

    for base_cmd in stat find awk; do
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
        echo -e "${REB} = = > Neither pngquant Nor jpegoptim Is Installed. Nothing Useful To Do.${NC}"
        echo -e "${REB} = = > sudo apt update && sudo apt install pngquant jpegoptim oxipng -y  ${NC}"
        exit 1
    fi
}

# ------------------ START ------------------
check_deps
run_archie_image
