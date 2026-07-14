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

Suspeita: essa chave provavelmente não existia no config.plist antigo e foi adicionada com o valor padrão do sample durante alguma atualização do OpenCore (possivelmente para passar no OCValidate), sem que o valor `-1` fosse adequado para este SSD específico.

**Verificação:** após a mudança, `log show --last boot --style syslog | grep spaceman_scan_free_blocks` deve mostrar `scan took` na casa de milissegundos (como em boots sem trim pendente: `scan took 0.041689 s (no trims)`), e o boot voltou a ficar rápido.

## 2. Homebrew deixando a máquina inteira lenta (não é download)

**Sintoma:** durante `brew upgrade`, o Mac inteiro fica lento (não só o próprio brew), mesmo sem outros apps abertos.

**Causa raiz:** `/usr/local` (prefixo do Homebrew) tem ~150 mil arquivos e não está excluído da indexação do Spotlight. Toda atualização de pacotes mexe em uma quantidade grande desses arquivos, disparando reindexação pesada via `mdworker`/`mds_stores`. Isso é I/O de arquivo pequeno e aleatório — exatamente o tipo de operação em que o SSD SATA deste equipamento é fraco (mesmo disco do problema #1), então a fila de disco fica saturada e todo o sistema sente lentidão.

**Fix recomendado (ainda não aplicado — requer interface gráfica):**
1. Ajustes do Sistema → Spotlight → Privacidade do Spotlight
2. Adicionar a pasta `/usr/local` à lista de exclusões (⌘+Shift+G no Finder para digitar o caminho)

## Outros pontos observados no config.plist (não urgentes)

- `ScanPolicy = 0`: sem restrição de dispositivos/filesystems escaneados pelo picker do OpenCore. Não é o gargalo do boot atual (confirmado — o problema estava na inicialização do macOS, não no picker), mas pode ser revisitado no futuro se quiser reduzir a lista de opções de boot.
- `ExposeSensitiveData = 15`: expõe todos os dados sensíveis (log, variáveis NVRAM, etc.) — não afeta performance, é mais uma questão de "verbosidade"/segurança.
- `DeviceProperties` da GPU injeta `device-id 0x67FF` (família Ellesmere/RX 470-580) com comentário "AMD Radeon RX 550" — provavelmente um spoof intencional para compatibilidade de framebuffer. Só investigar se aparecer algum problema de vídeo.
