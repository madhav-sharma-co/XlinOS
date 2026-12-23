
## Built so far
- `base/installer/xlin-install-disk` (steps 1 to 3 above): lists disks (refuses the boot disk and mounted disks), shows the plan, needs the typed device name, then makes the GPT, the FAT32 ESP and the ext4 root with random identifiers and writes them as JSON. The CI test (`base/installer/test-install-disk.sh`, workflow "Installer disk step") runs it on a sparse image file and checks refusals, identifiers, file systems and fsck. Block devices use the same logic but were not exercised in CI. Nothing is installed onto the new file systems yet.
