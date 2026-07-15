# Versões
- macOS Tahoe 26.5.2
- OpenCore (build atual — mais recente que a 1.0.6 usada na instalação original; kexts: Lilu 1.7.2, WhateverGreen 1.7.0, VirtualSMC 1.3.8)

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
Ver [NOTES.md](NOTES.md) para diagnósticos de performance, causas raízes de problemas já resolvidos, e procedimentos (ex: renomear entrada de boot do Linux, desabilitar WhateverGreen antes de atualizações do macOS).
