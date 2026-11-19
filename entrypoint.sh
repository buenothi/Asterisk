#!/bin/sh
# Gera /etc/asterisk/*.conf a partir de /templates/*.conf.tpl e das variáveis
# de ambiente. Versão "Asterisk sozinho": tronco SIP de operadora + softphones.
set -e

# ---- Obrigatórias ----
for v in SIP_PUBLIC_ADDRESS TRUNK_HOST TRUNK_USER TRUNK_PASSWORD TRUNK_CALLERID AGENTS ARI_PASSWORD; do
  eval "val=\${$v:-}"
  [ -n "$val" ] || { echo "ERRO: variável $v não definida"; exit 1; }
done

# ---- Opcionais (padrões) ----
export SIP_PORT="${SIP_PORT:-5060}"
export LOCAL_NET="${LOCAL_NET:-172.16.0.0/12}"
export TRUNK_NAME="${TRUNK_NAME:-operadora}"
export TRUNK_PORT="${TRUNK_PORT:-5060}"
export TRUNK_REGISTER="${TRUNK_REGISTER:-yes}"
export TRUNK_CALLERID_NAME="${TRUNK_CALLERID_NAME:-Performa}"
export DIAL_PREFIX="${DIAL_PREFIX:-}"
export ARI_USER="${ARI_USER:-n8n}"
export RTP_START="${RTP_START:-10000}"
export RTP_END="${RTP_END:-10050}"
export DIAL_TIMEOUT="${DIAL_TIMEOUT:-45}"
export CODECS="${CODECS:-alaw,ulaw}"
IP_WATCH_INTERVAL="${IP_WATCH_INTERVAL:-300}"

# LOCAL_NET aceita lista separada por vírgula -> várias linhas local_net=
LOCAL_NET_LINES=""
for n in $(echo "$LOCAL_NET" | tr ',' ' '); do
  LOCAL_NET_LINES="${LOCAL_NET_LINES}local_net=${n}
"
done
export LOCAL_NET_LINES

# Só estas variáveis são trocadas; ${EXTEN}, ${DIALSTATUS} etc. ficam intactos.
VARS='$SIP_PUBLIC_ADDRESS $SIP_PORT $LOCAL_NET_LINES $TRUNK_NAME $TRUNK_HOST $TRUNK_PORT $TRUNK_USER $TRUNK_PASSWORD $TRUNK_CALLERID $TRUNK_CALLERID_NAME $DIAL_PREFIX $ARI_USER $ARI_PASSWORD $RTP_START $RTP_END $DIAL_TIMEOUT $CODECS'
for tpl in /templates/*.conf.tpl; do
  out="/etc/asterisk/$(basename "$tpl" .tpl)"
  envsubst "$VARS" < "$tpl" > "$out"
done

PJ=/etc/asterisk/pjsip.conf

# Registro na operadora (a maioria das operadoras BR pede; use "no" se a sua
# autentica por IP).
if [ "$TRUNK_REGISTER" = "yes" ]; then
  cat >> "$PJ" <<REG

[${TRUNK_NAME}-reg]
type=registration
transport=transport-udp
outbound_auth=${TRUNK_NAME}-auth
server_uri=sip:${TRUNK_HOST}:${TRUNK_PORT}
client_uri=sip:${TRUNK_USER}@${TRUNK_HOST}:${TRUNK_PORT}
contact_user=${TRUNK_USER}
retry_interval=60
forbidden_retry_interval=300
REG
fi

# Ramais dos atendentes: AGENTS="1001:senha1,1002:senha2"
count=0
for a in $(echo "$AGENTS" | tr ',' ' '); do
  ext="${a%%:*}"; pass="${a#*:}"
  if [ -z "$ext" ] || [ "$ext" = "$a" ] || [ ${#pass} -lt 12 ]; then
    echo "ERRO: AGENTS mal formado ou senha com menos de 12 caracteres em '$ext'"; exit 1
  fi
  cat >> "$PJ" <<AG

[${ext}](agente-modelo)
auth=${ext}-auth
aors=${ext}
callerid=Ramal ${ext} <${ext}>

[${ext}-auth]
type=auth
auth_type=userpass
username=${ext}
password=${pass}

[${ext}](agente-aor-modelo)
AG
  count=$((count+1))
done

echo "Configs geradas: tronco ${TRUNK_NAME} (${TRUNK_HOST}), ${count} ramal(is), SIP público ${SIP_PUBLIC_ADDRESS}:${SIP_PORT}"

# Vigia de IP dinâmico: se SIP_PUBLIC_ADDRESS for um nome e o IP mudar,
# reinicia o Asterisk quando não houver chamadas (core restart when convenient).
if [ "$IP_WATCH_INTERVAL" -gt 0 ] 2>/dev/null && ! echo "$SIP_PUBLIC_ADDRESS" | grep -Eq '^[0-9.]+$'; then
  (
    last="$(getent hosts "$SIP_PUBLIC_ADDRESS" | awk '{print $1; exit}')"
    while sleep "$IP_WATCH_INTERVAL"; do
      now="$(getent hosts "$SIP_PUBLIC_ADDRESS" | awk '{print $1; exit}')"
      if [ -n "$now" ] && [ "$now" != "$last" ]; then
        echo "IP público mudou ($last -> $now): reiniciando Asterisk quando estiver livre"
        asterisk -rx "core restart when convenient" || true
        last="$now"
      fi
    done
  ) &
fi

exec "$@"
