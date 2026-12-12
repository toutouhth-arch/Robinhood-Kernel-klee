# Robinhood Kernel

Custom kernel for **POCO X8 Pro / Redmi Turbo 5 (`klee`)**.

By **@dv_Achraf** (Telegram).

| | |
|---|---|
| Version | **v1.0** |
| Linux | **6.6.118** |
| Root | KernelSU-Next |
| Made for | HyperOS 4 |

## Features

- Based on the stock HyperOS kernel (6.6.118)
- ColorOS ports support
- Power profile: less heat, better battery
- ADIOS I/O scheduler
- Baseband-guard: protects critical partitions from root apps
- KernelSU-Next built in, with SuSFS support
- Robinhood Control module: bypass charging (manual, in games, or charge limit)
- Robinhood Performance module: performance mode with foreground boost (uclamp) and heat guard
- Flash with Kernel Flasher, recovery or fastboot
- Kernel name: `6.6.118-Robinhood-v1.0`

## Download

See **Releases**.

## Flash

1. Bootloader unlocked. **Keep your stock `boot.img`** (same ROM version) on a PC.
2. Flash the zip with **Kernel Flasher** or a custom recovery,
   or the boot image with `fastboot flash boot boot-Robinhood-v1.0-klee.img`.
3. If it does not boot: `fastboot flash boot boot.img` (stock).

Only for klee.

## License

GPL-2.0, same as the Linux kernel.
