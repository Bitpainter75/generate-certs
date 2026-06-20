#!/bin/bash
# generate-certs.sh
# Erzeugt Root CA + ein Wildcard-Zertifikat für eine beliebige Domain mit allen IPs
# Ausführen: bash generate-certs.sh

set -euo pipefail

# ─── Konfiguration ───────────────────────────────────────────────
CA_DAYS=3650     # Root CA: 10 Jahre
CERT_DAYS=1825   # Zertifikat: 5 Jahre
OUT_DIR="./certs"
# ─────────────────────────────────────────────────────────────────

echo ""
echo "╔══════════════════════════════════════════╗"
echo "║        Internal CA Generator             ║"
echo "╚══════════════════════════════════════════╝"
echo ""

# ─── Interaktive Eingaben ─────────────────────────────────────────
read -rp "Organisation (z.B. Bitpainter):  " ORG
read -rp "Domain      (z.B. example.lan):  " DOMAIN
read -rp "E-Mail-Adresse:                  " EMAIL

if [[ -z "$ORG" || -z "$DOMAIN" || -z "$EMAIL" ]]; then
  echo "Fehler: Alle Felder müssen ausgefüllt werden." >&2
  exit 1
fi

CA_SUBJ="/CN=${ORG} Internal CA/O=${ORG}/emailAddress=${EMAIL}/C=DE"

echo ""
echo "IP-Adressen ins Zertifikat aufnehmen (leer lassen zum Beenden):"
IP_LIST=()
IP_LABELS=()
while true; do
  read -rp "  IP-Adresse:              " IP
  [[ -z "$IP" ]] && break
  read -rp "  Bezeichnung (optional):  " LABEL
  IP_LIST+=("$IP")
  IP_LABELS+=("${LABEL:-$IP}")
done

SAN="DNS:*.${DOMAIN},DNS:${DOMAIN}"
for ip in "${IP_LIST[@]}"; do
  SAN+=",IP:${ip}"
done

echo ""

mkdir -p "$OUT_DIR"
cd "$OUT_DIR"

# ═══════════════════════════════════════════
# 1. ROOT CA
# ═══════════════════════════════════════════
echo "▶ [1/2] Generiere Root CA für ${ORG} (${CA_DAYS} Tage = 10 Jahre)..."
openssl genrsa -aes256 -out ca-key.pem 4096
openssl req -new -x509 -sha256 \
  -days "$CA_DAYS" \
  -key ca-key.pem \
  -out ca.pem \
  -subj "$CA_SUBJ"
echo "  ✓ ca.pem + ca-key.pem"

# ═══════════════════════════════════════════
# 2. WILDCARD-Zertifikat + alle IPs
# ═══════════════════════════════════════════
echo ""
echo "▶ [2/2] Generiere Wildcard *.${DOMAIN} mit IPs (${CERT_DAYS} Tage = 5 Jahre)..."

openssl genrsa -out wildcard-key.pem 4096

openssl req -new -sha256 \
  -key wildcard-key.pem \
  -out wildcard.csr \
  -subj "/CN=*.${DOMAIN}"

cat > wildcard-ext.cnf <<EOF
subjectAltName=${SAN}
extendedKeyUsage=serverAuth
EOF

openssl x509 -req -sha256 \
  -days "$CERT_DAYS" \
  -in wildcard.csr \
  -CA ca.pem -CAkey ca-key.pem \
  -out wildcard-cert.pem \
  -extfile wildcard-ext.cnf \
  -CAcreateserial

cat wildcard-cert.pem ca.pem > wildcard-fullchain.pem
echo "  ✓ wildcard-fullchain.pem + wildcard-key.pem"

# ═══════════════════════════════════════════
# Temporäre Dateien aufräumen
# ═══════════════════════════════════════════
echo ""
echo "▶ Räume temporäre Dateien auf..."
rm -f ./*.csr ./*.cnf ./*.srl
echo "  ✓ CSR und Konfigurationsdateien entfernt"

# ═══════════════════════════════════════════
# Übersicht
# ═══════════════════════════════════════════
echo ""
echo "╔══════════════════════════════════════════════════════════════╗"
echo "║                    Erstellte Zertifikate                    ║"
echo "╠══════════════════════════════════════════════════════════════╣"
printf "║  %-58s ║\n" "CA (auf allen Clients importieren):"
printf "║    %-56s ║\n" "ca.pem"
echo "║                                                              ║"
printf "║  %-58s ║\n" "Wildcard (alle Geräte verwenden dieselben Dateien):"
printf "║    %-56s ║\n" "wildcard-fullchain.pem + wildcard-key.pem"
echo "║                                                              ║"
printf "║  %-58s ║\n" "Gültig für:"
printf "║    %-56s ║\n" "*.${DOMAIN}, ${DOMAIN}"
for i in "${!IP_LIST[@]}"; do
  if [[ "${IP_LABELS[$i]}" != "${IP_LIST[$i]}" ]]; then
    printf "║    %-56s ║\n" "${IP_LIST[$i]} (${IP_LABELS[$i]})"
  else
    printf "║    %-56s ║\n" "${IP_LIST[$i]}"
  fi
done
echo "╚══════════════════════════════════════════════════════════════╝"
echo ""
echo "Gültigkeiten:"
echo "  CA:        $(openssl x509 -enddate -noout -in ca.pem | cut -d= -f2)"
echo "  Wildcard:  $(openssl x509 -enddate -noout -in wildcard-cert.pem | cut -d= -f2)"
echo ""
echo "SANs im Zertifikat:"
openssl x509 -noout -ext subjectAltName -in wildcard-cert.pem | grep -v "X509"
echo ""
echo "⚠  ca-key.pem sicher aufbewahren und vom System entfernen!"
echo ""
