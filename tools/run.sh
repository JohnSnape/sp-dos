#!/usr/bin/env bash
# SP-DOS - run.sh
# Build SP-DOS on Linux and start it in QEMU.
#
#   bash tools/run.sh               in a window
#   bash tools/run.sh -nographic    in this terminal (Ctrl-A, then X, stops it)
#
# Anything after run.sh is passed on to QEMU. The PC's UEFI firmware comes
# from the ovmf package (edk2-ovmf in some distributions). If it's kept
# somewhere else, set OVMF_CODE and OVMF_VARS to its two files.

set -e
cd "$(dirname "$0")/.."

bash tools/build.sh

if [ -z "$OVMF_CODE" ]; then
    for d in /usr/share/OVMF /usr/share/edk2/ovmf /usr/share/edk2/x64; do
        for pair in OVMF_CODE_4M.fd:OVMF_VARS_4M.fd OVMF_CODE.fd:OVMF_VARS.fd \
                    OVMF_CODE.4m.fd:OVMF_VARS.4m.fd; do
            if [ -f "$d/${pair%:*}" ] && [ -f "$d/${pair#*:}" ]; then
                OVMF_CODE=$d/${pair%:*}
                OVMF_VARS=$d/${pair#*:}
                break 2
            fi
        done
    done
fi
if [ -z "$OVMF_CODE" ]; then
    echo "Can't find QEMU's UEFI firmware. Install ovmf, or set OVMF_CODE and OVMF_VARS." >&2
    exit 1
fi

# The firmware keeps its settings in the second file, so it gets a copy.
cp "$OVMF_VARS" build/vars.fd
chmod u+w build/vars.fd

exec "${QEMU:-qemu-system-x86_64}" \
    -machine q35 -m 256M -net none \
    -drive "if=pflash,format=raw,readonly=on,file=$OVMF_CODE" \
    -drive "if=pflash,format=raw,file=build/vars.fd" \
    -drive "if=virtio,format=raw,readonly=on,file.driver=vvfat,file.label=SYSTEM,file.dir=build/esp" \
    "$@"
