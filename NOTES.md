# Notas de performance (DELL Slim / MacPro7,1)

## 1. Boot demorando ~5 minutos — `SetApfsTrimTimeout`

**Sintoma:** boot demorando cerca de 5 minutos, muito mais lento do que era antes (instalação original do macOS 26 no fim de 2025, em versão anterior do OpenCore).

**Causa raiz:** analisando `log show --last boot --style syslog`, o maior intervalo do boot era:

```
kernel: (apfs) spaceman_scan_free_blocks:4431: disk2 scan took 133.266687 s, trims took 133.024330 s
kernel: (apfs) spaceman_scan_free_blocks:4444: disk2 9873997 blocks trimmed in 95020 extents (1399 us/trim, 714 trims/s)
```

O APFS estava fazendo um TRIM completo de todos os blocos livres do container ao montar, e o SSD SATA genérico ("SSD 128GB", sem marca identificável) responde a comandos TRIM muito devagar (714 trims/s). Isso sozinho consumia ~133s (>2min) do boot.

**Fix aplicado:** `Kernel > Quirks > SetApfsTrimTimeout` mudado de `-1` (sem limite / comportamento padrão do APFS) para `0` (desabilita esse scan bloqueante no boot; o TRIM incremental normal do dia a dia continua funcionando).

Atualização: comparando com o backup do EFI original (`~/Downloads/EFI.zip`), essa chave já era `-1` desde antes — não foi alterada por nenhuma atualização do OpenCore. A causa mais provável não é uma regressão de config, e sim o SSD ter acumulado bastante espaço livre não "trimado" ao longo dos meses de uso (instalações/remoções do Homebrew, etc.), fazendo esse scan ficar grande o suficiente pra demorar 133s só agora.

**Verificação:** após a mudança, `log show --last boot --style syslog | grep spaceman_scan_free_blocks` deve mostrar `scan took` na casa de milissegundos (como em boots sem trim pendente: `scan took 0.041689 s (no trims)`), e o boot voltou a ficar rápido.

## 2. Homebrew deixando a máquina inteira lenta (não é download)

**Sintoma:** durante `brew upgrade`, o Mac inteiro fica lento (não só o próprio brew), mesmo sem outros apps abertos.

**Causa raiz:** `/usr/local` (prefixo do Homebrew) tem ~150 mil arquivos e não está excluído da indexação do Spotlight. Toda atualização de pacotes mexe em uma quantidade grande desses arquivos, disparando reindexação pesada via `mdworker`/`mds_stores`. Isso é I/O de arquivo pequeno e aleatório — exatamente o tipo de operação em que o SSD SATA deste equipamento é fraco (mesmo disco do problema #1), então a fila de disco fica saturada e todo o sistema sente lentidão.

**Fix recomendado (ainda não aplicado — requer interface gráfica):**
1. Ajustes do Sistema → Spotlight → Privacidade do Spotlight
2. Adicionar a pasta `/usr/local` à lista de exclusões (⌘+Shift+G no Finder para digitar o caminho)

## 3. Entrada de boot do Linux aparecendo como "NONAME"

**Sintoma:** no picker do OpenCore, a entrada do Linux aparece com o nome "NONAME" em vez do nome da distro.

**Causa raiz:** o `OpenLinuxBoot.efi` usa o rótulo do volume FAT32 da partição EFI (ESP) do disco do Linux como nome de exibição, quando não encontra um título melhor via GRUB/systemd-boot. Essa partição estava sem rótulo (`NO NAME`).

No sistema atual, o disco do Linux é o NVMe Micron de 512GB (reservado inteiramente pro dual-boot, enquanto o macOS roda no SSD SATA de 128GB — ver contexto no início deste arquivo). **Atenção:** o identificador `diskN` desse disco muda entre reinicializações (já vimos ele como `disk0`, depois `disk2`). Sempre confirme com `diskutil list` antes de mexer — procure pelo disco de ~512GB com uma partição `EFI` chamada `NO NAME` (ou o nome que você já tiver colocado).

**Fix aplicado:** renomear o rótulo da ESP do Linux para o nome real da distro (`Omarchy`, nesse caso):

```
# 1. Descobrir o identificador atual do disco (ex: disk2s1)
diskutil list

# 2. Verificar a partição antes de mexer (só leitura, não altera nada)
sudo fsck_msdos -n /dev/rdiskNs1

# 3. Montar e renomear
sudo diskutil mount /dev/diskNs1
diskutil rename /dev/diskNs1 "Omarchy"
```

Se o `diskutil mount` falhar (comum em ESPs criadas por instaladores Linux, o driver FAT do macOS é mais rígido), usar o **Utilitário de Disco** (GUI): selecionar a partição `NO NAME` na barra lateral → **Renomear**.

Depois de renomear, reinicie para o picker do OpenCore refletir o novo nome.

## Outros pontos observados no config.plist (não urgentes)

- `ScanPolicy = 0`: sem restrição de dispositivos/filesystems escaneados pelo picker do OpenCore. Não é o gargalo do boot atual (confirmado — o problema estava na inicialização do macOS, não no picker), mas pode ser revisitado no futuro se quiser reduzir a lista de opções de boot.
- `ExposeSensitiveData = 15`: expõe todos os dados sensíveis (log, variáveis NVRAM, etc.) — não afeta performance, é mais uma questão de "verbosidade"/segurança.
- `DeviceProperties` da GPU injeta `device-id 0x67FF` (família Ellesmere/RX 470-580) com comentário "AMD Radeon RX 550" — provavelmente um spoof intencional para compatibilidade de framebuffer. Só investigar se aparecer algum problema de vídeo.
