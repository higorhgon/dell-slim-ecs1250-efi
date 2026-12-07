#!/bin/bash
# Copia o OpenCore deste repositório (ESP do SSD do macOS) para a ESP do Linux
# (/boot, no NVMe) e cria a entrada "macOS" no menu do systemd-boot.
# Se o sbctl já tiver chaves, assina os .efi copiados para o Secure Boot.
#
# Rodar DEPOIS de o Omarchy trocar o Limine pelo systemd-boot, e de novo a cada
# mudança no OpenCore (config.plist, kexts, drivers, atualização de versão).
# Ver NOTES.md, item 5.
#
# Uso: sudo ./copiar-oc-para-esp-linux.sh [--dry-run]

set -euo pipefail

ORIGEM=$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)
ESP=${ESP:-/boot}
DESTINO=$ESP/EFI/OC
ENTRADA=$ESP/loader/entries/macos.conf
DRY_RUN=0

[[ ${1:-} == --dry-run ]] && DRY_RUN=1

erro() { echo "ERRO: $*" >&2; exit 1; }
aviso() { echo "AVISO: $*" >&2; }

[[ -f $ORIGEM/OpenCore.efi && -f $ORIGEM/config.plist ]] ||
  erro "$ORIGEM não parece ser a pasta EFI/OC (falta OpenCore.efi ou config.plist)."
command -v rsync >/dev/null || erro "rsync não está instalado."
command -v python3 >/dev/null || erro "python3 não está instalado."

if ((!DRY_RUN)); then
  ((EUID == 0)) || erro "rode com sudo (ou use --dry-run para só simular)."
fi

# O systemd-boot precisa estar no lugar. Com o Limine ainda ativo, a entrada
# "macOS (OpenCore)" do limine.conf já funciona e esta cópia não é necessária.
if [[ ! -f $ESP/EFI/systemd/systemd-bootx64.efi || ! -d $ESP/loader ]]; then
  msg="o systemd-boot não está instalado em $ESP. Rode isto só depois da troca de bootloader do Omarchy."
  ((DRY_RUN)) && aviso "$msg" || erro "$msg"
fi
[[ -f $ESP/limine.conf ]] && aviso "$ESP/limine.conf ainda existe: a troca para o systemd-boot pode não ter terminado."

# Drivers e ferramentas habilitados no config.plist (são os .efi que o firmware
# vai verificar com o Secure Boot ligado), mais avisos sobre a configuração.
mapfile -t EFIS_ATIVOS < <(python3 -I - "$ORIGEM/config.plist" <<'EOF'
import plistlib, sys
p = plistlib.load(open(sys.argv[1], 'rb'))
print('OpenCore.efi')
for d in p['UEFI']['Drivers']:
    if d.get('Enabled'):
        print('Drivers/' + d['Path'])
for t in p['Misc'].get('Tools', []):
    if t.get('Enabled'):
        print('Tools/' + t['Path'])
if p['UEFI']['Quirks'].get('DisableSecurityPolicy'):
    print('AVISO: UEFI > Quirks > DisableSecurityPolicy = true anula o Secure Boot; mude para false antes de ligar o Secure Boot.', file=sys.stderr)
EOF
)

echo "Origem:  $ORIGEM"
echo "Destino: $DESTINO"

# vfat não guarda dono/permissões: -rt em vez de -a. --modify-window=1 por
# causa da resolução de 2 s do FAT. --delete só age dentro de $DESTINO.
RSYNC_OPTS=(-rt --modify-window=1 --delete --itemize-changes
  --exclude='.git' --exclude='.gitignore' --exclude='._*' --exclude='.DS_Store'
  --exclude='scripts/' --exclude='*.md' --exclude='*.bak*')
((DRY_RUN)) && RSYNC_OPTS+=(--dry-run)

((DRY_RUN)) || mkdir -p "$DESTINO"
rsync "${RSYNC_OPTS[@]}" "$ORIGEM/" "$DESTINO/"

# Entrada do systemd-boot. O Omarchy só gerencia as entradas omarchy-*.conf,
# então esta não é apagada pelas atualizações dele.
CONTEUDO_ENTRADA=$'title macOS\nefi /EFI/OC/OpenCore.efi'
if [[ -f $ENTRADA && $(cat "$ENTRADA") == "$CONTEUDO_ENTRADA" ]]; then
  echo "Entrada $ENTRADA já está correta."
elif ((DRY_RUN)); then
  echo "[dry-run] criaria $ENTRADA:"
  echo "$CONTEUDO_ENTRADA"
else
  mkdir -p "$(dirname "$ENTRADA")"
  printf '%s\n' "$CONTEUDO_ENTRADA" >"$ENTRADA"
  echo "Entrada criada: $ENTRADA"
fi

# Esconde do picker do OpenCore o systemd-boot desta ESP (aparecia como
# "NO NAME", porque a partição não tem rótulo). O Linux não deve ser iniciado
# pelo OpenCore (NOTES.md, item 4). O OpenCore lê .contentVisibility na pasta
# do .efi: EFI/BOOT (fallback) e EFI/systemd (entrada "Omarchy Boot").
for dir in "$ESP/EFI/BOOT" "$ESP/EFI/systemd"; do
  [[ -d $dir ]] || continue
  if [[ -f $dir/.contentVisibility && $(cat "$dir/.contentVisibility") == Disabled ]]; then
    continue
  elif ((DRY_RUN)); then
    echo "[dry-run] criaria $dir/.contentVisibility (Disabled)"
  else
    printf 'Disabled' >"$dir/.contentVisibility"
    echo "Escondido do OpenCore: $dir"
  fi
done

# Assinatura. O rsync acabou de copiar os .efi sem assinatura (a origem não é
# assinada), então eles precisam ser assinados a cada execução.
if command -v sbctl >/dev/null && sbctl status 2>/dev/null | grep -q '^Installed:.*✓'; then
  for efi in "${EFIS_ATIVOS[@]}"; do
    if ((DRY_RUN)); then
      echo "[dry-run] assinaria $DESTINO/$efi"
    else
      sbctl sign -s "$DESTINO/$efi"
    fi
  done
else
  aviso "o sbctl ainda não tem chaves; nada foi assinado. Depois de ligar o Secure Boot pelo Omarchy, rode este script de novo."
  printf '  .efi que serão assinados: %s\n' "${EFIS_ATIVOS[@]}"
fi

echo "Pronto. Escolha \"macOS\" no menu do systemd-boot (com timeout 0 no loader.conf, segure Espaço no boot)."
