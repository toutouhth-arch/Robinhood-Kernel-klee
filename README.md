# Robinhood Kernel

Custom kernel for **POCO X8 Pro / Redmi Turbo 5 (`klee`)**.

By **@dv_Achraf** (Telegram).

| | |
|---|---|
| Version | **v1.0** |
| Linux | **6.6.118** (HyperOS) / **6.6.162** (AOSP) |
| Root | KernelSU-Next |
| ROMs | HyperOS and AOSP |

## Features

- One zip for HyperOS and AOSP ROMs: the right kernel is picked automatically
- ColorOS ports support
- Power profile: less heat, better battery
- ADIOS I/O scheduler
- Baseband-guard: protects critical partitions from root apps
- KernelSU-Next built in, with SuSFS support
- Flash with Kernel Flasher, recovery or fastboot
- Kernel name: `6.6.x-Robinhood-v1.0`

## Download

See **Releases**.

## Flash

1. Bootloader unlocked. **Keep your stock `boot.img`** (same ROM version) on a PC.
2. Flash the zip with **Kernel Flasher** or a custom recovery,
   or on HyperOS the boot image with `fastboot flash boot boot-Robinhood-v1.0-klee-hyperos.img`.
3. If it does not boot: `fastboot flash boot boot.img` (stock).

Only for klee.

## License

GPL-2.0, same as the Linux kernel.
