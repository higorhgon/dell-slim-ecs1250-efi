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

**Causa raiz:** o `OpenLinuxBoot.efi` **não** usa o rótulo do volume FAT32 da ESP como fonte de título (hipótese inicial, descartada — ver abaixo). Ele só tira o nome de duas fontes: o campo `title=` em `/loader/entries/*.conf` (Boot Loader Spec, usado por systemd-boot/Arch/Fedora) ou, no modo de autodetecção "crua" de `vmlinuz` (Debian/Ubuntu-like), o `/etc/os-release`. Nenhuma dessas flags do driver (`Docs/Configuration.tex`, seção OpenLinuxBoot) permite usar o rótulo do disco como título. O Omarchy provavelmente usa Unified Kernel Image (`/EFI/Linux/*.efi` via systemd-boot) sem `/loader/entries/*.conf` tradicional, cenário para o qual o `OpenLinuxBoot` não documenta extração de título — daí cair num nome genérico tipo "NONAME".

No sistema atual, o disco do Linux é o NVMe Micron de 512GB (reservado inteiramente pro dual-boot, enquanto o macOS roda no SSD SATA de 128GB — ver contexto no início deste arquivo). **Atenção:** o identificador `diskN` desse disco muda entre reinicializações (já vimos ele como `disk0`, depois `disk2`). Sempre confirme com `diskutil list` antes de mexer — procure pelo disco de ~512GB com uma partição `EFI` chamada `NO NAME` (ou o nome que você já tiver colocado).

**Tentativa 1 (insuficiente sozinha):** renomear o rótulo da ESP do Linux para o nome real da distro (`Omarchy`):

```
# 1. Descobrir o identificador atual do disco (ex: disk0s1)
diskutil list

# 2. Verificar a partição antes de mexer (só leitura, não altera nada)
sudo fsck_msdos -n /dev/rdiskNs1

# 3. Montar e renomear
sudo diskutil mount /dev/diskNs1
diskutil rename /dev/diskNs1 "Omarchy"
```

Isso funciona (a partição passou a se chamar `OMARCHY` no `diskutil list`), mas **não mudou o nome mostrado no picker do OpenCore**, que continuou "NONAME" — confirmando que o rótulo do volume não é usado como título (ver causa raiz acima).

**Causa raiz real / fix definitivo:** o OpenCore tem um mecanismo de override de nome por arquivo, independente do que o `OpenLinuxBoot` detecta: um arquivo texto `.contentDetails` colocado na **mesma pasta do bootloader/.efi** que está sendo iniciado, na ESP do Linux. Da documentação oficial (`Docs/Configuration.tex`, FAQ "How do I customise boot entries?"):

> OpenCore follows standard Apple Bless model and extracts the entry name from `.contentDetails` and `.disk_label.contentDetails` files in the booter directory if present. These files contain an ASCII string with an entry title, which may then be customised by the user.

Esse é o mesmo mecanismo que o usuário já tinha usado com sucesso antes de formatar o disco do Linux (na instalação anterior). **Nota:** cheguei a suspeitar que isso exigia o bit `0x0002` (`OC_ATTR_USE_DISK_LABEL_FILE`) ativo em `Misc > Boot > PickerAttributes` (que estava/está em `145`, sem esse bit) e cheguei a testar mudar para `147` — mas como o `.contentDetails` já funcionava antes com `PickerAttributes = 145` (confirmado por comparação com o backup original do EFI, que tinha o mesmo valor), a mudança não era necessária e foi revertida. Esse bit provavelmente só controla o rótulo **pré-renderizado** em bitmap (`.disk_label`, via `bless`/`disklabel`), não o fallback simples em texto puro do `.contentDetails`.

**Fix aplicado:**

1. Criar o arquivo `.contentDetails` (texto ASCII simples, sem extensão, começando com ponto) contendo `Omarchy`, na mesma pasta do `.efi` que o Linux usa para iniciar (para Omarchy/systemd-boot, normalmente `/EFI/Linux/` na ESP do Linux — confirmar antes com `find` na ESP montada, pois pode variar):

```
# 1. Descobrir o identificador atual do disco (ex: disk0s1) — pode mudar entre boots
diskutil list

# 2. Montar a ESP do Linux (rodar no Terminal do usuário; requer sudo interativo)
sudo diskutil mount /dev/diskNs1

# 3. Localizar o(s) arquivo(s) .efi que o OpenLinuxBoot está iniciando
find /Volumes/OMARCHY/EFI -iname "*.efi"

# 4. Criar o .contentDetails na MESMA pasta encontrada acima (ajustar o caminho)
echo -n "Omarchy" | sudo tee "/Volumes/OMARCHY/EFI/Linux/.contentDetails" >/dev/null
```

3. Reiniciar para o picker do OpenCore refletir o novo nome.

Se `diskutil mount` falhar (comum em ESPs criadas por instaladores Linux, o driver FAT do macOS é mais rígido), usar o **Utilitário de Disco** (GUI): selecionar a partição na barra lateral → **Montar**, depois repetir os passos 3-4 via Terminal apontando para o caminho montado, ou usar o Finder (⌘+Shift+.) para criar o arquivo oculto manualmente.

## Outros pontos observados no config.plist (não urgentes)

- `ScanPolicy = 0`: sem restrição de dispositivos/filesystems escaneados pelo picker do OpenCore. Não é o gargalo do boot atual (confirmado — o problema estava na inicialização do macOS, não no picker), mas pode ser revisitado no futuro se quiser reduzir a lista de opções de boot.
- `ExposeSensitiveData = 15`: expõe todos os dados sensíveis (log, variáveis NVRAM, etc.) — não afeta performance, é mais uma questão de "verbosidade"/segurança.
- `DeviceProperties` da GPU injeta `device-id 0x67FF` (família Ellesmere/RX 470-580) com comentário "AMD Radeon RX 550" — provavelmente um spoof intencional para compatibilidade de framebuffer. Só investigar se aparecer algum problema de vídeo.

## 4. Linux não passa mais pelo OpenCore (2026-12-03)

**Sintoma:** desde 30/11/2026 o boot do Omarchy caía às vezes no emergency shell do initramfs (e depois em kernel panic). O kernel registrava `Initramfs unpacking failed: ZSTD-compressed data is corrupt` em quase todo boot.

**Causa raiz:** o boot do Linux passava por firmware → **OpenCore** → Limine → UKI. Os ajustes de memória e de runtime que o OpenCore aplica (seção `Booter → Quirks`, `OpenRuntime`) continuam valendo para o que ele inicia em seguida, e a imagem do initramfs (grande desde que o Omarchy trocou o Plymouth pelo `omarchy-splash`) chegava corrompida ao kernel. Teste com a mesma imagem: 2 de 2 boots falharam passando pelo OpenCore, 0 de 3 falharam com o Limine direto. Relatado em https://github.com/omacom/omarchy/issues/21107.

**Fix aplicado:**
- No firmware, o Limine é o primeiro na ordem de boot (entrada `Limine`, Boot0006). O OpenCore ficou em segundo, como reserva.
- O macOS é iniciado pelo Limine, pela entrada `macOS (OpenCore)` em `/boot/limine.conf` (`path: guid(3492b8a1-d522-495c-83d9-6963b2e8d130):/EFI/OC/OpenCore.efi`).
- Neste `config.plist`, `UEFI → Drivers`: `OpenLinuxBoot.efi`, `btrfs_x64.efi` e `ext4_x64.efi` ficaram com `Enabled = false`. Os arquivos continuam na pasta `Drivers`, e o Linux não aparece mais no menu do OpenCore. Backup: `config.plist.bak-20261203`.

**Não volte a iniciar o Linux pelo OpenCore.** Se o firmware voltar a abrir o OpenCore primeiro (depois de uma atualização da BIOS, por exemplo), recoloque o `Limine` em primeiro na ordem de boot.

## 5. Secure Boot do Omarchy e o OpenCore (planejado em 2026-12-04)

**Contexto:** o Omarchy oferece Secure Boot por um único comando, `omarchy-security-secure-boot` (revisado em 2026-12-07, no Omarchy 4.0.0.alpha; antes eram `omarchy-update-secure-bootloader` + `omarchy boot secure`). É o UEFI Secure Boot normal: o comando chama o `omarchy-boot-secure` (pacote `omarchy-boot-secure`), que usa o `sbctl` por baixo. Ele cria ou mantém as chaves do `sbctl`, acrescenta a CA raiz do Omarchy ao `db` e mantém as chaves da Microsoft. O kernel e o systemd-boot vêm já assinados pela CA do Omarchy; **não** assinar esses com o `sbctl`. Para valer, o Secure Boot precisa estar **ligado na BIOS**.

**Consequências para o macOS:**
- O Omarchy troca o Limine pelo **systemd-boot**, sem volta. A entrada `macOS (OpenCore)` do `limine.conf` (item 4) deixa de existir.
- O systemd-boot só inicia `.efi` da **mesma partição** em que está, e o OpenCore fica no SSD SATA. Por isso o OpenCore vai ter uma cópia na ESP do Linux (`/boot/EFI/OC`, no NVMe), com a entrada `/boot/loader/entries/macos.conf`. O Omarchy só gerencia as entradas `omarchy-*.conf`, então essa não é apagada por ele.
- Com o Secure Boot ligado, o firmware recusa qualquer `.efi` sem assinatura: o OpenCore e os drivers/ferramentas habilitados precisam ser assinados com as chaves do `sbctl`.

**Script:** `scripts/copiar-oc-para-esp-linux.sh`. Ele copia esta pasta para `/boot/EFI/OC`, sem `.git`, `*.md`, `*.bak*`, `scripts/` e os arquivos `._*`/`.DS_Store` do macOS. Também cria a entrada `macos.conf` e, se o `sbctl` já tiver chaves, assina o `OpenCore.efi` e os drivers e ferramentas com `Enabled = true` no `config.plist`. A ESP do macOS fica em `noexec`, então rode com `bash`:

```
sudo bash /run/media/administrador/EFI/EFI/OC/scripts/copiar-oc-para-esp-linux.sh --dry-run   # simula
sudo bash /run/media/administrador/EFI/EFI/OC/scripts/copiar-oc-para-esp-linux.sh
```

**Ordem dos passos:**
1. ✅ (2026-12-07) Em `config.plist`, `UEFI → Quirks → DisableSecurityPolicy` mudado para `false` (backup: `config.plist.bak-20261207`). Com `true`, a verificação de assinatura do firmware fica desligada e o Secure Boot não serve para nada. O script avisa se voltar a ficar `true`.
2. ✅ (2026-12-07) `Misc → Security → SecureBootModel` mudado para `Default` (backup: `config.plist.bak-20261207-sbm`). Com o Secure Boot ligado e o modelo em `Disabled`, escolher macOS no OpenCore só voltava para o próprio picker: o firmware recusava o `boot.efi`, que é assinado pela Apple e não pelas nossas chaves. Se o macOS não subir com `Default` (por exemplo, por root patch do OCLP: `csr-active-config = 0x803` e `AMFIPass.kext` sugerem que tem), voltar o backup e rodar o script de novo; nesse caso o macOS não abre com o Secure Boot ligado.
3. Rodar `omarchy-security-secure-boot`. Primeiro ele troca para o systemd-boot (duas reinicializações; o assistente reabre sozinho depois de cada uma). O aviso de que `macOS (OpenCore)` sai do menu é esperado.
4. Com a troca terminada, rodar o script uma vez para o macOS voltar ao menu, ainda sem assinar.
5. Rodar `omarchy-security-secure-boot` de novo. Ele pede para limpar as chaves na BIOS; o caminho que ele indica para Dell é *Boot Configuration → Secure Boot → Expert Key Management → Enable Custom Mode → Delete All Keys*, mantendo o Custom Mode ligado. Na volta, o assistente reabre e grava as chaves.
6. **Antes de aceitar o "Reboot now?" final**, rodar o script de novo: agora o `sbctl` tem chaves e ele assina o OpenCore. Na Dell, o Secure Boot pode passar a valer já nessa reinicialização; se o OpenCore não estiver assinado, o macOS não abre. Conferir também em `sbctl status` que as chaves da **Microsoft** continuam cadastradas (sem elas a RX 550X pode deixar a tela preta).
7. Ligar o Secure Boot na BIOS, se não tiver ligado sozinho. `sudo omarchy-boot-secure status` mostra o estado do lado do Linux.

**Manutenção:**
- O `config.plist` editado e versionado continua sendo o desta pasta (SSD). **Depois de qualquer mudança no OpenCore** (config, kexts, atualização de versão), rodar o script de novo. Ele recopia e reassina. Sem isso, o macOS sobe com a configuração antiga, ou nem sobe, se um `.efi` novo ficar sem assinatura.
- O `loader.conf` do Omarchy vem com `timeout 0` (menu escondido, só com **Espaço**). Em 2026-12-07 mudado à mão para `timeout 5` em `/boot/loader/loader.conf` (backup: `loader.conf.bak-20261207`). O `omarchy-boot-sync` só desfaz o timeout que ele mesmo marca (caso de dual boot com Windows) e não mexe num timeout escrito pelo usuário.
- **O OpenCore se colocava em primeiro na ordem de boot** a cada inicialização, por causa de `Misc → Boot → LauncherOption = Full`. Em 2026-12-07 mudado para `Disabled` (backup: `config.plist.bak-20261207-launcher`) e a ordem refeita com `efibootmgr -o 0007,0001,0000,0002,0003,0004,0005` (`Omarchy Boot` primeiro). A entrada `Boot0001 OpenCore` ficou, já apontando para a cópia assinada do NVMe, e continua acessível pelo F12.
- O picker do OpenCore listava o systemd-boot desta ESP como "NO NAME" (a partição não tem rótulo). O script grava `.contentVisibility` com `Disabled` em `/boot/EFI/BOOT` e `/boot/EFI/systemd`, o que esconde essa entrada. **Não iniciar o Linux pelo OpenCore** (item 4).
- A cópia no SSD não tem mais entrada própria no firmware (o `LauncherOption = Full` reescreveu a `Boot0001` para a cópia do NVMe) e, sem assinatura, não inicia com o Secure Boot ligado. Ela é só a fonte do script e o repositório git.
- O `sbctl sign -s` registra os arquivos no banco do `sbctl`. Se um driver for removido de `Drivers/`, rodar `sudo sbctl remove-file <caminho>` para o hook do pacman não falhar.
