# Versões
- macOS Tahoe 26.5.2
- OpenCore 1.0.8 RELEASE (x64)
- Kexts principais — Lilu 1.7.2, WhateverGreen 1.7.1, VirtualSMC 1.3.8 e AppleALC 1.9.8

# Especificações do Sistema
```
CPU: i3 14100
GPU: AMD Radeon RX 550X (config.plist injeta device-id 0x67FF, da família RX 550, para compatibilidade de framebuffer — ver NOTES.md)
RAM: 16 GB DDR5
Network: RTL8111
```

# Dual boot
Linux (Omarchy) em disco NVMe dedicado, macOS em SSD SATA dedicado.

# Notas de manutenção
Ver [NOTES.md](NOTES.md) para diagnósticos de performance, causas raízes de problemas já resolvidos, e procedimentos (ex: renomear entrada de boot do Linux, desabilitar WhateverGreen antes de atualizações do macOS, Secure Boot com o OpenCore copiado para a ESP do Linux).
