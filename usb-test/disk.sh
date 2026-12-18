# Add only an ephemeral file-backed disk to the emulator's existing xHCI.
(
set -e
truncate -s 4G /tmp/atl.img
echo '2048,8386560,83' | sfdisk /tmp/atl.img
mkfs.ext4 -q -F -b 4096 -E offset=1048576 -O ^metadata_csum_seed,^orphan_file -L ATLTEST /tmp/atl.img 1048320
launcher=/usr/lib/beanjar/core/beanjar/qemu.py
sed -i '/^        "qemu-xhci",$/a\        "-drive", "if=none,id=atlstick,file=/tmp/atl.img,format=raw", ' "$launcher"
grep -q atlstick "$launcher"
) || exit 1
