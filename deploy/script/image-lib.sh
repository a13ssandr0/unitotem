#!/bin/bash
# Reads a UniTotem disk image directly: no parts files, no root (no loop device, no mount). Sourced by remote-deploy.sh, write-sd.sh and
# make-preboot-image.sh.
#
#   image_open IMAGE       the image (a compressed .xz is decoded on the fly) is split by image-slice.py into one sparse file per partition
#                          in tmpfs (/dev/shm, or $UNITOTEM_TMPFS when that is tmpfs too): IMG_TMP/p<N>, plus IMG_TABLE, a sparse file of
#                          the image's size holding its first and last MiB. Only the data in use takes memory; an image whose data do not
#                          fit is refused.
#   image_close            removes what image_open wrote
#   image_node N           file of partition N of the image
#   image_dump             the partition table of the image as `sfdisk --dump` prints it, devices named /dev/image<N>
#   image_stream N         partition N on stdout as the OTA engine's restore-part reads it: `partclone.<fs> -c` (a raw copy for the
#                          BIOS boot partition) through xz
#   image_describe DIR ARCH   the descriptor of the image in DIR (a tmpfs directory, a few KiB): parts.manifest, layout.sfdisk,
#                          bootcode.bin, and the file-level tar of the boot partition (p<N>-<LABEL>.bootfs.tar.xz)
#
# Minimal image (boot partition and ROOT_A only, no ROOT_B and no DATA): the target layout is synthesized from unitotem-layout on the
# boot partition (UNITOTEM_SLOT_SECTORS). ROOT_A is described at the slot size, ROOT_B (p3, blank) and DATA (p4, data) are added, and
# the manifest carries UNITOTEM_SYNTH=1 (ROOT_A is grown to the slot on the target).
#
# Not meant to be executed directly.

IMG_TMP="" IMG_TABLE="" IMG_RAW=0
IMG_SLICER="$(dirname -- "${BASH_SOURCE[0]}")/image-slice.py"
IMG_TMPFS="${UNITOTEM_TMPFS:-/dev/shm}"
# Slot bounds (sectors) for unitotem-layout: 512 MiB to 1 TiB. DATA nominal size: 256 MiB (grown to the disk end by the target).
IMG_SLOT_MIN=1048576 IMG_SLOT_MAX=2147483648 IMG_DATA_SECTORS=524288
IMG_LINUX_TYPE=0FC63DAF-8483-4772-8E79-3D69D8477DE4

_img_err() { printf '%s ERROR %s\n' "$(date +%Y-%m-%dT%H:%M:%S)" "$1" >&2; }

# Only tmpfs (or ramfs) takes the expanded image.
image_tmpfs_ok() {
    case "$(findmnt -no FSTYPE -T "$1" 2>/dev/null)" in tmpfs|ramfs) return 0 ;; *) return 1 ;; esac
}

image_open() {
    local image="$1" avail st
    [ -f "$image" ] || { _img_err "image not found: $image"; return 1; }
    image_tmpfs_ok "$IMG_TMPFS" || { _img_err "$IMG_TMPFS is not tmpfs: the image is split only in memory"; return 1; }
    case "$image" in
        *.xz) IMG_RAW=$(xz --robot --list -- "$image" | awk -F'\t' '$1=="totals"{print $5}') ;;
        *)    IMG_RAW=$(stat -c %s -- "$image") ;;
    esac
    case "$IMG_RAW" in ''|*[!0-9]*) _img_err "cannot read the size of $image"; return 1 ;; esac
    # The files are sparse: only the data in use takes memory, so the free space is not compared with the image size; a full tmpfs
    # stops the copy (ENOSPC) and the image is refused below.
    avail=$(df -B1 --output=avail "$IMG_TMPFS" | tail -n 1 | tr -d ' ')
    IMG_TMP=$(mktemp -d "$IMG_TMPFS/unitotem-image.XXXXXX")
    echo "$(date +%Y-%m-%dT%H:%M:%S) INFO reading $(basename -- "$image") into $IMG_TMPFS" >&2
    case "$image" in
        *.xz) xz -dc -T0 -- "$image" | pv -N expand -s "$IMG_RAW" | python3 -I "$IMG_SLICER" "$IMG_TMP" --size "$IMG_RAW" ;;
        *)    pv -N read -s "$IMG_RAW" -- "$image" | python3 -I "$IMG_SLICER" "$IMG_TMP" --size "$IMG_RAW" ;;
    esac
    st=("${PIPESTATUS[@]}")
    [ "${st[0]}" = 0 ] && [ "${st[${#st[@]}-1]}" = 0 ] || { _img_err "the data of $image do not fit in $IMG_TMPFS ($((avail / 1048576)) MiB free) or it is damaged"; image_close; return 1; }
    IMG_TABLE="$IMG_TMP/table.img"
    sfdisk --dump -- "$IMG_TABLE" 2>/dev/null | sed -E -e "s#^device: .*#device: /dev/image#" -e "s#^${IMG_TABLE}([0-9]+) :#/dev/image\1 :#" > "$IMG_TMP/table.dump"
    [ -s "$IMG_TMP/table.dump" ] || { _img_err "no partition table in $image"; image_close; return 1; }
    return 0
}

image_close() {
    case "$IMG_TMP" in "$IMG_TMPFS"/unitotem-image.*) rm -rf -- "$IMG_TMP" ;; esac
    IMG_TMP="" IMG_TABLE="" IMG_RAW=0
}

image_node() {   # $1 partition number
    [ -f "$IMG_TMP/p$1" ] && echo "$IMG_TMP/p$1"
}

image_dump() { cat -- "$IMG_TMP/table.dump"; }

# Action and cloner per partition label. EFI and FIRMWARE are copied file by file (never partclone'd: a restore must not
# clobber the resident fallback on the same partition); DATA is kept or made new, never streamed; ROOT_B is blanked (first MiB zeroed,
# cloned from ROOT_A at the first boot).
_img_action() {
    case "$1" in
        EFI|FIRMWARE) echo filecopy ;;
        DATA)         echo data ;;
        BOOT|ROOT|ROOT_A) echo restore ;;
        ROOT_B)       echo blank ;;
        BIOS)         echo raw ;;
        *)            echo skip ;;
    esac
}
_img_cloner() {
    case "$1" in
        EFI|FIRMWARE) echo fat ;;
        BOOT|ROOT|ROOT_A) echo extfs ;;
        BIOS)         echo dd ;;
        *)            echo "" ;;
    esac
}

# ext4 used bytes: (blocks - free blocks) * block size
_img_ext4_used() {
    local o t f b
    o=$(dumpe2fs -h "$1" 2>/dev/null) || { echo 0; return; }
    t=$(awk -F': *' '/^Block count:/{print $2}' <<<"$o"); f=$(awk -F': *' '/^Free blocks:/{print $2}' <<<"$o")
    b=$(awk -F': *' '/^Block size:/{print $2}' <<<"$o")
    [ -n "$t" ] && [ -n "$f" ] && [ -n "$b" ] && echo $(( (t - f) * b )) || echo 0
}

# Label of a partition of the image; the GPT BIOS boot partition (no filesystem) is BIOS.
_img_label() {   # $1 file, $2 number
    local l t; l=$(blkid -p -s LABEL -o value "$1" 2>/dev/null || true)
    if [ -z "$(_img_cloner "$l")" ]; then
        t=$(sed -nE "s#^/dev/[^ ]*[^0-9]$2 : .*type=([0-9A-Fa-f-]+).*#\1#p" "$IMG_TMP/table.dump" | tr 'A-F' 'a-f')
        [ "$t" != "21686148-6449-6e6f-744e-656564454649" ] || l=BIOS
    fi
    echo "$l"
}

# Slot size (sectors) from unitotem-layout at the root of the boot partition file $1. The file holds exactly one line,
# UNITOTEM_SLOT_SECTORS=<digits>, within the bounds; anything else is refused.
image_slot_sectors() {
    local dev="$1" v="" f
    f=$(mcopy -n -i "$dev" ::unitotem-layout - 2>/dev/null || true)
    if [ -n "$f" ] && [ "$(printf '%s\n' "$f" | grep -c '')" = 1 ]; then
        v=$(printf '%s\n' "$f" | sed -nE 's/^UNITOTEM_SLOT_SECTORS=([0-9]+)$/\1/p')
    fi
    case "$v" in ''|*[!0-9]*) _img_err "minimal image: no valid unitotem-layout (UNITOTEM_SLOT_SECTORS) on $dev"; return 1 ;; esac
    [ "${#v}" -le 12 ] || { _img_err "unitotem-layout: slot of $v sectors is out of bounds"; return 1; }
    v=$((10#$v))
    [ "$v" -ge "$IMG_SLOT_MIN" ] && [ "$v" -le "$IMG_SLOT_MAX" ] || { _img_err "unitotem-layout: slot of $v sectors is out of bounds"; return 1; }
    echo "$v"
}

# Minimal image (checked on the open image, labels of the filesystems): ROOT_A, and neither ROOT_B, DATA nor a partition numbered 3 or 4.
# $1 is the layout dump. Works for GPT and MBR tables (the MBR dump has no partition names).
image_minimal() {
    local n dev l has_a=0
    for n in $(sed -nE 's#^/dev/[^ ]*[^0-9]([0-9]+) *:.*#\1#p' "$1" | sort -n); do
        if [ "$n" = 3 ] || [ "$n" = 4 ]; then return 1; fi
        dev=$(image_node "$n") || continue
        l=$(_img_label "$dev" "$n")
        case "$l" in ROOT_A) has_a=1 ;; ROOT_B|DATA) return 1 ;; esac
    done
    [ "$has_a" = 1 ]
}

# Number of the partition labelled $2 (filesystem label) in layout dump $1, on the open image; fails when there is none.
image_part_number() {
    local n dev
    for n in $(sed -nE 's#^/dev/[^ ]*[^0-9]([0-9]+) *:.*#\1#p' "$1" | sort -n); do
        dev=$(image_node "$n") || continue
        if [ "$(_img_label "$dev" "$n")" = "$2" ]; then echo "$n"; return 0; fi
    done
    return 1
}

# Field of partition $2 of layout file $1: start or size (sectors).
_img_layout_field() {
    sed -nE "s#^/dev/[^ ]*[^0-9]$2 : (.*[ ,])?$3= *([0-9]+),.*#\2#p" "$1" | head -n 1
}

# File of the boot partition (EFI or FIRMWARE) of the layout file $1, found on the open image.
image_boot_node() {
    local n dev
    for n in $(sed -nE 's#^/dev/[^ ]*[^0-9]([0-9]+) *:.*#\1#p' "$1" | sort -n); do
        dev=$(image_node "$n") || continue
        case "$(_img_label "$dev" "$n")" in EFI|FIRMWARE) echo "$dev"; return 0 ;; esac
    done
    return 1
}

# Target layout of a minimal image, in place: layout dump $1, slot $2 sectors, number $3 of ROOT_A. ROOT_A takes the slot; ROOT_B (p3)
# starts on the next 2048-sector boundary after ROOT_A and is one slot long; DATA (p4) starts on the next boundary after ROOT_B. GPT lines
# take the device name of the image's partitions, the GUID type and the partition names; MBR lines are type 83.
image_layout_synth() {
    local f="$1" slot="$2" an="$3" dev base a b d
    dev=$(awk -F' : ' '/^\/dev\//{print $1; exit}' "$f")
    base=$(sed -E 's/[0-9]+$//' <<<"$dev")
    a=$(_img_layout_field "$f" "$an" start)
    [ -n "$a" ] && [ -n "$base" ] || return 1
    sed -i -E "s#^(/dev/[^ ]*[^0-9]${an} : .*size=) *[0-9]+,#\1${slot},#" -- "$f"
    b=$(( (a + slot + 2047) / 2048 * 2048 ))
    d=$(( (b + slot + 2047) / 2048 * 2048 ))
    if grep -q '^label: gpt' "$f"; then
        printf '%s3 : start=%s, size=%s, type=%s, name="ROOT_B"\n' "$base" "$b" "$slot" "$IMG_LINUX_TYPE" >> "$f"
        printf '%s4 : start=%s, size=%s, type=%s, name="DATA"\n' "$base" "$d" "$IMG_DATA_SECTORS" "$IMG_LINUX_TYPE" >> "$f"
    else
        printf '%s3 : start=%s, size=%s, type=83\n' "$base" "$b" "$slot" >> "$f"
        printf '%s4 : start=%s, size=%s, type=83\n' "$base" "$d" "$IMG_DATA_SECTORS" >> "$f"
    fi
}

image_describe() {   # $1 directory, $2 arch
    local out="$1" arch="$2" n dev label fstype action cloner used sectors start nparts=0 data_part="" bootfs_part="" layout=1 total_used=0 min_disk table_type
    local raw_size=$IMG_RAW
    local synth=0 slot="" boot anum
    mkdir -p -- "$out"
    image_dump > "$out/layout.sfdisk"
    dd if="$IMG_TABLE" of="$out/bootcode.bin" bs=440 count=1 status=none
    if image_minimal "$out/layout.sfdisk"; then
        boot=$(image_boot_node "$out/layout.sfdisk") || { _img_err "minimal image: no boot partition (EFI or FIRMWARE)"; return 1; }
        slot=$(image_slot_sectors "$boot") || return 1
        anum=$(image_part_number "$out/layout.sfdisk" ROOT_A) || { _img_err "minimal image: no ROOT_A"; return 1; }
        image_layout_synth "$out/layout.sfdisk" "$slot" "$anum" || { _img_err "cannot synthesize the target layout"; return 1; }
        synth=1
    fi
    : > "$out/parts.manifest.partial"
    for n in $(sed -nE 's#^/dev/[^ ]*[^0-9]([0-9]+) *:.*#\1#p' "$out/layout.sfdisk" | sort -n); do
        if [ "$synth" = 1 ] && { [ "$n" = 3 ] || [ "$n" = 4 ]; }; then
            # ROOT_B and DATA are not in the image: the deploy blanks ROOT_B (blank-part) and makes DATA (data-op)
            dev=""; cloner=""; fstype=ext4
            if [ "$n" = 3 ]; then label=ROOT_B; action=blank; else label=DATA; action=data; fi
            start=$(_img_layout_field "$out/layout.sfdisk" "$n" start); sectors=$(_img_layout_field "$out/layout.sfdisk" "$n" size)
        else
            dev=$(image_node "$n") || continue
            label=$(_img_label "$dev" "$n"); action=$(_img_action "$label")
            [ "$action" != skip ] || continue
            cloner=$(_img_cloner "$label"); fstype=$(blkid -p -s TYPE -o value "$dev" 2>/dev/null || true)
            start=$(_img_layout_field "$out/layout.sfdisk" "$n" start); sectors=$(_img_layout_field "$out/layout.sfdisk" "$n" size)
            # the image's ROOT_A is the shrunk one; the target grows it to the slot
            if [ "$synth" = 1 ] && [ "$label" = ROOT_A ]; then sectors=$slot; fi
        fi
        nparts=$((nparts + 1))
        case "$label" in DATA) data_part=$n ;; ROOT_A) layout=2 ;; EFI|FIRMWARE) bootfs_part=$n ;; esac
        {
            echo "UNITOTEM_PART=$n"; echo "UNITOTEM_PART_LABEL=${label:-none}"; echo "UNITOTEM_PART_FSTYPE=${fstype:-none}"
            echo "UNITOTEM_PART_CLONER=${cloner:-none}"; echo "UNITOTEM_PART_ACTION=$action"
            echo "UNITOTEM_PART_START=$start"; echo "UNITOTEM_PART_SECTORS=$sectors"
            # FAT serial of the boot partition: GRUB's images find their config by it, a deploy that reformats it gives it back.
            [ "$action" != filecopy ] || echo "UNITOTEM_PART_VOLID=$(blkid -p -s UUID -o value "$dev" 2>/dev/null || true)"
        } >> "$out/parts.manifest.partial"
        case "$action" in
            data|blank) echo "" >> "$out/parts.manifest.partial"; continue ;;
            filecopy)
                local tarball="p${n}-${label}.bootfs.tar.xz"
                local tree; tree=$(mktemp -d "$IMG_TMPFS/unitotem-bootfs.XXXXXX")
                mcopy -s -p -m -n -i "$dev" :: "$tree" >/dev/null || { rm -rf -- "$tree"; _img_err "cannot read the files of partition $n"; return 1; }
                tar -C "$tree" --owner=0 --group=0 --numeric-owner -cf - . | xz -T0 -3 --check=sha256 > "$out/$tarball"
                rm -rf -- "$tree"
                { echo "UNITOTEM_PART_STREAM_FILE=$tarball"; echo "UNITOTEM_PART_COMP=xz"; echo ""; } >> "$out/parts.manifest.partial"
                continue ;;
        esac
        used=$((sectors * 512)); [ "$cloner" != extfs ] || used=$(_img_ext4_used "$dev")
        total_used=$((total_used + used))
        { echo "UNITOTEM_PART_USED_BYTES=$used"; echo "UNITOTEM_PART_COMP=xz"; echo ""; } >> "$out/parts.manifest.partial"
    done
    # the image's own table: gpt (amd64) or dos (arm64); a Raspberry Pi deploy converts gpt later (image_table_dos)
    table_type=$(awk -F': *' '/^label:/{print $2; exit}' "$out/layout.sfdisk")
    min_disk=$raw_size
    if [ "$synth" = 1 ]; then
        min_disk=$(( ($(_img_layout_field "$out/layout.sfdisk" "$data_part" start) + 2048 + 33) * 512 ))
    elif [ -n "$data_part" ]; then
        min_disk=$(( ($(_img_layout_field "$out/layout.sfdisk" "$data_part" start) + 2048 + 33) * 512 ))
    fi
    {
        echo "UNITOTEM_LAYOUT=$layout"; echo "UNITOTEM_ARCH=$arch"; echo "UNITOTEM_RAW_SIZE=$raw_size"
        echo "UNITOTEM_MIN_DISK_BYTES=$min_disk"; echo "UNITOTEM_TABLE=$table_type"; echo "UNITOTEM_SECTOR_SIZE=512"
        echo "UNITOTEM_NPARTS=$nparts"; echo "UNITOTEM_DATA_PART=${data_part:-0}"; echo "UNITOTEM_BOOTFS_PART=${bootfs_part:-1}"
        echo "UNITOTEM_TOTAL_USED_BYTES=$total_used"
        if [ "$synth" = 1 ]; then echo "UNITOTEM_SYNTH=1"; fi
        echo ""
        cat "$out/parts.manifest.partial"
    } > "$out/parts.manifest"
    rm -f -- "$out/parts.manifest.partial"
}

# Converts the table of a GPT descriptor to MBR: same start and size of every partition, type c for the FAT firmware partition,
# 83 for the others, disk id taken from the GPT disk GUID; the MBR boot code of a GPT disk is empty, so bootcode.bin is dropped.
# A DOS descriptor (arm64 image) is left as it is: returns 0 without a change. Four primaries at most. Called by load_image for every
# Raspberry Pi (arm64, FIRMWARE=rpi); the Pi 3 / Zero 2 ROM reads MBR only. parts.manifest (UNITOTEM_TABLE) follows the table.
image_table_dos() {   # $1 descriptor directory
    local d="$1" f="$1/layout.sfdisk" id n=0 line st sz name t out
    [ "$(awk -F': *' '/^label:/{print $2}' "$f")" = gpt ] || return 0
    id=$(awk -F': *' '/^label-id:/{print $2}' "$f" | tr -d '-' | cut -c1-8 | tr 'A-F' 'a-f')
    out="label: dos"$'\n'"label-id: 0x${id}"$'\n'"unit: sectors"$'\n\n'
    while IFS= read -r line; do
        case "$line" in /dev/*" : "*) ;; *) continue ;; esac
        n=$((n + 1)); [ "$n" -le 4 ] || { _img_err "an MBR holds four primary partitions, the image has more"; return 1; }
        st=$(sed -nE 's/.*start= *([0-9]+),.*/\1/p' <<<"$line"); sz=$(sed -nE 's/.*size= *([0-9]+),.*/\1/p' <<<"$line")
        name=$(sed -nE 's/.*name="([^"]*)".*/\1/p' <<<"$line")
        case "$name" in FIRMWARE|EFI) t=c ;; *) t=83 ;; esac
        out+="${line%% : *} : start=${st}, size=${sz}, type=${t}"$'\n'
    done < "$f"
    printf '%s' "$out" > "$f"
    rm -f -- "$d/bootcode.bin"
    if [ -f "$d/parts.manifest" ]; then sed -i 's/^UNITOTEM_TABLE=gpt$/UNITOTEM_TABLE=dos/' -- "$d/parts.manifest"; fi
}

# One partition on stdout. extfs and fat: partclone's stream; dd: the raw partition. Compressed with xz (the engine's default
# decoder), quickly: the transfer is the limit, not the ratio.
# With pv installed and a terminal on stderr, a progress bar (percent, rate, time left) is shown while the partition is read; its size is
# IMG_STREAM_USED, the bytes in use of the partition, when the caller knows it.
image_stream() {   # $1 partition number
    local n="$1" dev label cloner pvc=(cat)
    if command -v pv >/dev/null 2>&1 && [ -t 2 ]; then pvc=(pv -pterb -N "partition $n" ${IMG_STREAM_USED:+-s "$IMG_STREAM_USED"}); fi
    dev=$(image_node "$n") || { _img_err "no partition $n in the image"; return 1; }
    label=$(_img_label "$dev" "$n"); cloner=$(_img_cloner "$label")
    case "$cloner" in
        dd)       dd if="$dev" bs=512 status=none | "${pvc[@]}" | xz -T0 -1 --check=sha256 ;;
        extfs|fat) "partclone.${cloner}" -c -s "$dev" -o - -F -B -L "$IMG_TMP/partclone.log" 2>/dev/null | "${pvc[@]}" | xz -T0 -1 --check=sha256 ;;
        *)        _img_err "partition $n ($label) has no stream"; return 1 ;;
    esac
}
